# Richer Passport cards

Date: 2026-12-25. Owner approved the design in chat the same day. Board: FL-49.

## Why

The Passport tab has three cards (passport, delays, most flown aircraft). The owner wants many more
statistics about the flights they have taken, on these cards, without opening a page. In the owner's words:
no new cards, the same cards with fuller content. Most of the figures are already computed and only shown
on the detail pages.

This serves point 4 of `GOAL.md`, "History people keep". It costs nothing to run: no server change, no
migration, no provider call. The App Store blockers keep priority over it.

## What the traveller sees

The three cards keep their order, colours, headline figures, foot row ("All Flight Stats"...) and the page
they open. Between the headline and the foot row, each card gains a list of facts: one line each, label on
the left, value on the right.

A line shows only when its condition holds. A card with no line looks as it does today.

### Passport card

| Label | Value | Shown when |
| --- | --- | --- |
| Countries | `12` | at least one country is known |
| Domestic / International | `14 / 23` | at least one flight has both countries known |
| Longest flight | `CDG → SFO, 8,970 km` | two flights or more, distance above 0 |
| Top route | `CDG → JFK, 6 flights` | flown twice or more |
| Top airport | `CDG, 31 visits` | visited twice or more |
| Top airline | `Air France, 18 flights` | flown twice or more |
| Private flights | `3, 5h 20m` | at least one private flight |

- Longest flight is by distance, in the traveller's unit.
- Top route is counted per direction, as the Passport page ranks it.
- A private flight is `PastFlight.isPrivate`: no flight number and no airline. Its time is the sum of the
  known block times. With none known, the line shows the count alone.

### Delays card

| Label | Value | Shown when |
| --- | --- | --- |
| On time | `78%` | always (the card itself needs one known arrival time) |
| Worst delay | `AF 84, 3h 12m` | at least one late arrival |
| Most time lost | `Air France, 6h 40m` | at least one late arrival with a known airline |
| Net arrival time | `2h 5m late` or `1h 10m early` | the net is not 0 |
| Canceled flights | `2` | at least one |
| Diverted flights | `1` | at least one |

- On time means early or up to 14 minutes late, the report's existing buckets, over the completed flights
  whose arrival time is known. Canceled and diverted flights are not in that share.
- The headline keeps its own rule (any minute after schedule is lost time), so a flight 5 minutes late is
  on time here and still adds 5 minutes to the time lost.
- Worst delay names a private flight "Private".
- Losses with no airline key (private flights) are skipped when picking the airline.

### Aircraft card

| Label | Value | Shown when |
| --- | --- | --- |
| Time on this type | `42h 10m` | above 0 |
| Distance on this type | `31,400 km` | above 0 |
| Aircraft types | `9` | two or more |
| Most flown tail | `F-GSQA, 3 flights` | flown twice or more |
| Favorite seat | `23A, 4 flights` | sat in twice or more |
| Window / Middle / Aisle | `60% / 10% / 30%` | at least one of the three positions is known |
| Usual class | `Economy` | at least one class is known |

- The percentages are over the flights whose position is window, middle or aisle. They are rounded so that
  they add up to 100 (largest remainder).
- Usual class is the class flown most. On a tie, the higher class of the core's order wins: economy,
  premium economy, business, first, private.

## Rules

1. Every line follows the year chosen at the top, as the headline figures do.
2. Unknown is never shown as 0: the line goes away.
3. Canceled flights count only in the Canceled flights line.
4. The lines appear on the Passport tab only. The detail pages and the shared pictures use the same card
   face and keep today's content, since those pages already show most of these figures in their sections.
5. Charter gap, accepted by the owner on 2026-12-25: `charte-design` advises four figures a card. These
   cards go over it on purpose.

## How it is built

- **`PassportCardFacts`** (new, `UI/Screens/Passport/PassportCardFacts.swift`): a pure enum with one function
  per card. Each takes the figures the store already holds, the units and the lookups for airports and
  airlines, and returns `[CardFact]` (id, label, value). All conditions and wording live here.
- **`CardFactList`** (same file): draws the lines with the card's ink and soft colours. A hairline separates
  the list from the headline.
- **`PassportCard`, `DelaysCard`, `AircraftCard`**: gain `facts: [CardFact] = []`, drawn only when `row` is
  true. Existing callers of `face(row: false)` do not change.
- **`PassportStore`**: gains `privateFlights: (count: Int, minutes: Int)`, computed in `work(out:)` and
  cached with the year's other figures. Canceled flights are left out. It is the only new calculation.
- **`PassportView`**: builds the facts and passes them to the three cards.

The other figures come from `PassportDetail`, `DelayReport` and `AircraftStats`. The Rust core does not
change, so the xcframework is not rebuilt.

Formatting reuses `TravelFacts`, `PassportFacts`, `PassportLists`, `DelayFacts` and `Format.ident`.

## Layout, language and accessibility

- A value stays on one line and shrinks to 70% at most. When label and value do not fit side by side, the
  value goes under the label (`ViewThatFits`), including at accessibility text sizes.
- Digits are monospaced and roll when the year changes, as on the rest of the card.
- Each card stays one button. Its VoiceOver value reads the headline, then each line as "label, value".
- New labels and phrases go in `Apps/Shared/Localizable.xcstrings` in English and French, with plural forms.
- Text contrast on each card's background is at least 4.5:1.

## Tests

- Unit tests for each card's facts: a full history, an empty one, a single flight, unknown countries, seats
  and airlines, and each "twice or more" limit.
- Private flights: count and time, a missing block time, a canceled one, and a year without any.
- On time share with early, 14 minute, 15 minute, canceled and unknown arrivals. Net late, early and zero.
- Seat percentages add up to 100. Class ties.
- `face(row: false)` shows no fact, so pages and shared pictures stay the same.
- Pictures of the three cards in English and French, in miles, and at an accessibility text size.
- A run on the `iPhone` simulator with the seed history, then a year with few flights.

## Out of scope

- New cards, and any change to the rows of the Past Flights list.
- The detail pages, widgets, the Watch and the web app. The iPad and Mac apps share this view and get the
  change.
- Finding and following a private jet by its registration. That is a separate piece of work with its own
  spec, and it needs the owner's addition to `GOAL.md` and a check of the sources' licences.
