# Richer Passport Cards Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add one-line facts to the three existing Passport cards (passport, delays, most flown aircraft), from figures the app already has.

**Architecture:** A pure enum, `PassportCardFacts`, turns the store's figures into `[CardFact]`, one function per card. One view, `CardFactList`, draws them inside the existing card faces, only on the Passport tab. The only new calculation is the private flights total in `PassportStore`.

**Tech Stack:** Swift 6, SwiftUI, Swift Testing, `Localizable.xcstrings`.

**Spec:** [2026-12-25-richer-passport-cards-design.md](../specs/2026-12-25-richer-passport-cards-design.md)

## Global Constraints

- Three cards, same order, colours, headline, foot row and page opened. No new card, no change to the flight rows.
- A line whose figure is unknown is left out, never shown as 0. "Twice or more" lines need a count of 2.
- `face(row: false)` (detail pages, shared pictures) shows no fact.
- No change to the Rust core, the server, the web app, the Watch or the widgets.
- Every new string has English and French in `Apps/Shared/Localizable.xcstrings`. No em dash anywhere, comments included.
- Load the `charte-design` skill before Task 4. The number of figures per card is an accepted gap.
- Commit messages start with `FL-49`, with no attribution line. Never `git add -A`. No worktree.
- Run every command from the repo root.

## Review Focus

1. A private flight that lands late has an empty airline key: "Most time lost" must name the next airline, not show a blank (test in Task 2).
2. An airport missing from the directory: the line shows its ICAO code, not an empty side (test in Task 1).
3. Switching year, then back: private flights and every line follow the year (test in Task 1).
4. A long airline name in French, or a very large text size: the value drops under its label, nothing is cut (pictures in Task 4).
5. A history imported with no times, seats or aircraft: the passport card keeps its lines, the others lose theirs with no stray hairline (tests in Tasks 3 and 4).

## Files

| File | Role |
| --- | --- |
| Create `Packages/FlightKit/Sources/FlightKit/UI/Screens/Passport/PassportCardFacts.swift` | `CardFact`, `PassportCardFacts`, `CardFactList` |
| Modify `Packages/FlightKit/Sources/FlightKit/Stores/PassportStore.swift` | `privateFlights` |
| Modify `Packages/FlightKit/Sources/FlightKit/UI/Screens/Passport/PassportCards.swift` | the three cards draw `facts` |
| Modify `Packages/FlightKit/Sources/FlightKit/UI/Screens/PassportView.swift` | builds and passes the facts |
| Modify `Apps/Shared/Localizable.xcstrings` | French |
| Create `Packages/FlightKit/Tests/FlightKitTests/PassportCardFactsTests.swift` | unit tests |
| Create `Packages/FlightKit/Tests/FlightKitTests/PassportCardSnapshotTests.swift` | pictures |

---

### Task 1: Private flights total and the passport card's facts

**Files:** create `PassportCardFacts.swift` and `PassportCardFactsTests.swift`; modify `PassportStore.swift` (`Figures`, `recompute()`, `work(out:)`).

**Interfaces:**
- Consumes: `PassportDetail`, `PastFlight.isPrivate`, `PassportLists.code(_:lookup:)`, `PassportLists.routeLabel(_:lookup:)`, `TravelFacts.distance(_:_:)`, `YearInReviewFacts.times(_:)`, `Format.words(_:)`, `Format.minutes(_:)`.
- Produces:

```swift
struct CardFact: Identifiable, Equatable {
    var id: String      // stable, listed below
    var label: String   // English catalog key, localized by the view
    var value: String   // already localized
}

enum PassportCardFacts {
    static func passport(_ d: PassportDetail, privateFlights: PrivateFlights, units: DistanceUnit,
                         airport: (String) -> Airport?, airline: (String) -> Airline?) -> [CardFact]
}

// PassportStore.swift
public struct PrivateFlights: Equatable, Sendable { public var count: Int; public var minutes: Int }
// on PassportStore
public private(set) var privateFlights: PrivateFlights
```

- [ ] **Step 1: Write the failing tests.** Use a private `HistoryService` returning fixed flights, and a `store(_:)` helper, as `PassportDetailStoreTests.swift` does. Build flights with real ICAO codes. Below, `value(id)` is the value of the fact with that id, nil when absent.

| Test | Flights | Assertions |
| --- | --- | --- |
| `passportFactsOfAFullHistory` | UAL `KSFO`-`LFPG` 8,950 km twice; UAL `KSFO`-`KJFK` 4,150 km once | ids are `["countries", "scope", "longest", "route", "airport", "airline"]`; `countries` "2"; `scope` "1 / 2"; `longest` "SFO → CDG, 8,950 km"; `route` "SFO → CDG, 2 flights"; `airport` "SFO, 3 visits"; `airline` is `ReferenceData.bundled().airline("UAL")!.name + ", 3 flights"` |
| `passportFactsInMiles` | same | `longest` ends with "5,561 mi" |
| `oneFlightHasNoRanking` | one flight | `longest`, `route`, `airport` and `airline` are nil |
| `unknownAirportShowsItsCode` | `ZZZZ`-`KSFO` twice | `route` starts with "ZZZZ → SFO"; `countries` "1"; `scope` nil |
| `emptyHistoryHasNoFact` | none | the list is empty |
| `privateFlightsAddUp` | private: 200 min; no block time; 120 min canceled; plus one UA flight | `store.privateFlights == PrivateFlights(count: 2, minutes: 200)`; `private` "2, 3h 20m" |
| `privateFlightWithoutTimeShowsTheCount` | one private, no block time | `private` "1" |
| `privateFlightsFollowTheYear` | one private in 2025, one UA in 2026 | count is 1 for nil, 1 for 2025, 0 for 2026, 1 back at nil; no `private` fact in 2026 |

- [ ] **Step 2: Run them.** `swift test --package-path Packages/FlightKit --filter PassportCardFactsTests`. Expected: build fails, `PassportCardFacts` not found.

- [ ] **Step 3: Add `privateFlights` to `PassportStore`.** Compute it in `work(out:)` over the year's `kept` rows that are private and not canceled: their count and the sum of their non-nil `blockMinutes`. Keep it in `Figures`, copy it in `recompute()`.

- [ ] **Step 4: Implement `PassportCardFacts.passport`.** Lines in this order:

| id | label | source and condition |
| --- | --- | --- |
| `countries` | `Countries` | `countries.count` > 0 |
| `scope` | `Domestic / International` | `domestic + international` > 0 |
| `longest` | `Longest flight` | `flights` >= 2 and `longestByDistance.distanceKm` > 0 |
| `route` | `Top route` | `routesByFlights.first`, flights >= 2 |
| `airport` | `Top airport` | `airports.first`, visits >= 2 |
| `airline` | `Top airline` | `airlinesByFlights.first`, flights >= 2; reference name, else the key |
| `private` | `Private flights` | `count` > 0; `Format.minutes` appended when `minutes` > 0 |

Routes read "SFO → CDG": the arrow is U+2192 with spaces, not the hyphen `routeLabel` returns. Visits use `Format.words("\(n) visits")`.

- [ ] **Step 5: Run the tests.** Same command. Expected: PASS.

- [ ] **Step 6: Commit** the three files: `FL-49 Passport card facts and the private flights total`.

---

### Task 2: The delays card's facts

**Files:** modify `PassportCardFacts.swift`, `PassportCardFactsTests.swift`.

**Interfaces:**
- Consumes: `CardFact`; `DelayReport` (`count(_:)`, `withTimes`, `worst`, `airlineLosses`, `netMinutes`, `canceled`, `diverted`); `Format.ident(_: PastFlight)`; `UIText.localized(_:)`.
- Produces: `static func delays(_ r: DelayReport, airline: (String) -> Airline?) -> [CardFact]`

- [ ] **Step 1: Write the failing tests**, over `DelayReport.compute(flights, year: nil)`:

| Test | Arrival delays | Assertions |
| --- | --- | --- |
| `onTimeStopsAt14Minutes` | completed: -5, 14, 15, unknown; plus one canceled, one diverted | `onTime` "67%"; `canceled` "1"; `diverted` "1" |
| `worstDelayAndAirline` | AF84 (AFR) 192; UA990 (UAL) 20 | `worst` "AF 84, 3h 12m"; `airline` is AFR's reference name + ", 3h 12m"; `net` "3h 32m late" |
| `privateLossIsSkipped` | private flight 300; UA990 20 | `worst` starts with "Private, "; `airline` names UAL |
| `netEarlyAndZero` | -70 alone; then -10 and 10 | `net` "1h 10m early"; then nil |
| `nothingLate` | 0 alone | ids are `["onTime"]`, value "100%" |

- [ ] **Step 2: Run them.** Same filter. Expected: build fails, no member `delays`.

- [ ] **Step 3: Implement `delays`.** Lines in this order:

| id | label | source and condition |
| --- | --- | --- |
| `onTime` | `On time` | `DelayReport.Share(late: early + onTime counts, of: withTimes).percent`, `withTimes` > 0 |
| `worst` | `Worst delay` | `worst`; `UIText.localized` around the ident, so "Private" reads in French |
| `airline` | `Most time lost` | first of `airlineLosses` whose key is not empty |
| `net` | `Net arrival time` | not 0; the catalog's existing `%@ late` and `%@ early` |
| `canceled` | `Canceled flights` | > 0 |
| `diverted` | `Diverted flights` | > 0 |

- [ ] **Step 4: Run the tests.** Expected: PASS.

- [ ] **Step 5: Commit** both files: `FL-49 Delays card facts`.

---

### Task 3: The aircraft card's facts

**Files:** modify `PassportCardFacts.swift`, `PassportCardFactsTests.swift`.

**Interfaces:**
- Consumes: `CardFact`; `AircraftStats` (`mostFlown`, `totalTypes`, `tails`, `favouriteSeat`, `seatPositions`, `seatClasses`); `SeatClass.title`.
- Produces: `static func aircraft(_ a: AircraftStats, units: DistanceUnit) -> [CardFact]` and `static func wholePercents(_ counts: [Int]) -> [Int]`

- [ ] **Step 1: Write the failing tests** (stats from the `store(_:)` helper):

| Test | Input | Assertions |
| --- | --- | --- |
| `percentsAddUpTo100` | `[1, 1, 1]`, `[2, 0, 1]`, `[0, 0, 0]` | `[34, 33, 33]`, `[67, 0, 33]`, `[0, 0, 0]` |
| `aircraftFactsOfAFullHistory` | B77W `F-GSQA` twice, 640 min and 8,950 km each, seat 23A, position window, economy; one A320, position aisle, no class | ids are `["time", "distance", "types", "tail", "seat", "positions", "class"]`; `time` "21h 20m"; `distance` "17,900 km"; `types` "2"; `tail` "F-GSQA, 2 flights"; `seat` "23A, 2 flights"; `positions` "67% / 0% / 33%"; `class` "Economy" |
| `classTieTakesTheHigher` | one economy, one business | `class` "Business" |
| `bareAircraftHasNoFact` | one B77W, distance 0, nothing else known | the list is empty |

- [ ] **Step 2: Run them.** Same filter. Expected: build fails, no member `aircraft`.

- [ ] **Step 3: Implement both functions.** `wholePercents` floors each share, then gives the missing points to the largest remainders, ties to the earlier index. Lines in this order:

| id | label | source and condition |
| --- | --- | --- |
| `time` | `Time on this type` | `mostFlown.minutes` > 0 |
| `distance` | `Distance on this type` | `mostFlown.distanceKm` > 0 |
| `types` | `Aircraft types` | `totalTypes` >= 2 |
| `tail` | `Most flown tail` | `tails.first`, flights >= 2 |
| `seat` | `Favorite seat` | `favouriteSeat`, flights >= 2 |
| `positions` | `Window / Middle / Aisle` | sum of the three > 0 |
| `class` | `Usual class` | highest count > 0; a tie takes the later of economy, premium economy, business, first, private; `UIText.localized(title)` |

- [ ] **Step 4: Run the tests.** Expected: PASS.

- [ ] **Step 5: Commit** both files: `FL-49 Aircraft card facts`.

---

### Task 4: Draw the facts on the cards, in English and French

**Files:** modify `PassportCardFacts.swift`, `PassportCards.swift`, `PassportView.swift`, `Localizable.xcstrings`, `PassportCardFactsTests.swift`; create `PassportCardSnapshotTests.swift`.

**Interfaces:**
- Consumes: the three fact functions, `store.privateFlights`.
- Produces: `struct CardFactList: View { var facts: [CardFact]; var ink: Color; var soft: Color }`; `PassportCardFacts.spoken(_ facts: [CardFact]) -> String`; `PassportCardFacts.catalogKeys: [String]`; `var facts: [CardFact] = []` on the three cards, declared just before `onOpen`.

- [ ] **Step 1: Write the failing tests** in `PassportCardFactsTests.swift`:
  - `theCatalogHasTheFrenchLines`: every key of `PassportCardFacts.catalogKeys` has a non-empty French value, read as `DelayFactsTests.theCatalogHasTheFrenchLines` does.
  - `spokenReadsLabelThenValue`: two facts (`Countries` "2", `Top airport` "SFO, 3 visits") give "Countries, 2. Top airport, SFO, 3 visits".

- [ ] **Step 2: Write the picture tests** in `PassportCardSnapshotTests.swift`, as an extension of `ComponentSnapshotTests` inside `#if os(macOS)`, using its `render`:
  - `passportCardFacts`: the three cards stacked, with facts from `FakeHistoryService`, to `PassportCardFacts.png`; again in miles; again at `.dynamicTypeSize(.accessibility3)`.
  - `factsStayOffTheSharedFace`: for each card, `face(row: false)` with facts and without gives images of the same height, and `face()` with facts is taller than without.

- [ ] **Step 3: Run them.** `swift test --package-path Packages/FlightKit --filter "PassportCardFacts|passportCardFacts|factsStayOffTheSharedFace"`. Expected: build fails, `facts` is not a member.

- [ ] **Step 4: Implement `CardFactList`.** Nothing when `facts` is empty. Otherwise a 1 pt hairline in `soft` at 25% opacity, then one row per fact, 8 pt apart. Each row is a `ViewThatFits(in: .horizontal)`: label left and value right on one line, else the value under the label. Label: `scaledFont(15)`, `soft`, `UIText.localized`. Value: `scaledFont(15, weight: .semibold)`, `ink`, `monospacedDigit()`, `rollingDigits()`. In the stacked layout the value has `lineLimit(1)` and `minimumScaleFactor(0.7)`.

- [ ] **Step 5: Put it in the cards.** In each `face`, inside `if row`, just above `CardRow`, 16 pt under what precedes. Colours: `PassportCard.ink`/`.soft`; white/`DelaysCard.soft`; `AircraftCard.ink`/`ink.opacity(0.75)`. Append `spoken(facts)` to each button's `accessibilityValue` when it is not empty.

- [ ] **Step 6: Pass the facts in `PassportView.content`.** Add `@Environment(\.reference)`. Use `lookup`, `reference.airline` and `units.distance`. The header's share button and `FullPassportView` stay as they are.

- [ ] **Step 7: Add the strings.** `catalogKeys` holds these new keys plus the reused ones (`Longest flight`, `On time`, `Aircraft types`, `Favorite seat`, `Private`, `%@ late`, `%@ early`, `%lld flights`):

| Key | French |
| --- | --- |
| `Countries` | Pays |
| `Domestic / International` | Intérieurs / internationaux |
| `Top route` | Trajet le plus fréquent |
| `Top airport` | Aéroport le plus fréquenté |
| `Top airline` | Compagnie la plus prise |
| `Private flights` | Vols privés |
| `%lld visits` | %lld passages |
| `Worst delay` | Pire retard |
| `Most time lost` | Plus de temps perdu |
| `Net arrival time` | Bilan à l'arrivée |
| `Canceled flights` | Vols annulés |
| `Diverted flights` | Vols déroutés |
| `Time on this type` | Temps sur ce type |
| `Distance on this type` | Distance sur ce type |
| `Most flown tail` | Avion le plus repris |
| `Window / Middle / Aisle` | Hublot / milieu / couloir |
| `Usual class` | Classe habituelle |
| `Premium Economy` | Économie premium |

- [ ] **Step 8: Run the tests and the string check.** The Step 3 command: PASS. `python3 Scripts/check-strings.py`: reports nothing about these keys.

- [ ] **Step 9: Look at the pictures.** Run the Step 3 command with `SNAPSHOTS=1`. No cut text, no overlap, hairline only above facts, facts readable on all three backgrounds. Measure the soft label colour against the lightest part of each background: at least 4.5:1, else raise its opacity.

- [ ] **Step 10: Commit** the files and the new pictures: `FL-49 Passport cards show their facts, in English and French`.

---

### Task 5: Check in the app and close the card

**Files:** modify `BOARD.md`.

- [ ] **Step 1: Run the whole package.** `swift test --package-path Packages/FlightKit`. Expected: no failure that was not there before Task 1. Compare any failure with a run on the commit before Task 1.

- [ ] **Step 2: Build and run Debug on the `iPhone` simulator** with `-useFakes YES`, through the T3 device tools. On the Passport tab check: all time; a year with few flights; back to all time; each card opens its page; the detail pages show no fact list; the share picture has none.

- [ ] **Step 3: Repeat in French** (`-AppleLanguages "(fr)"`), then at the largest accessibility text size. No English label, no cut text.

- [ ] **Step 4: Shut the simulator down.** Run `board move FL-49 done` when all is well, else `board set FL-49 --reste "<what is left>"`. Then `board lint`.

- [ ] **Step 5: Commit** `BOARD.md`: `FL-49 Board: richer Passport cards`.
