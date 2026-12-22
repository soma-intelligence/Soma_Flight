# Soma Flight · Design and interface audit

20 December 2026 · Revision `b1cfbcf0` · iPhone and Mac first

**Follow-up:** The findings below describe the original revision. The local remediation covers all ten areas and the P3 layout changes. The Apple Debug builds and 1,643 Swift tests passed, including the reviewed 2× component baselines. Web checks covered seven routes at 320, 390, 768 and 1440 px, keyboard entry and return, and the map-failure retry at all three sheet heights. Sign-off on physical devices, VoiceOver and live provider behavior is still outstanding.

**Keep the globe, the flight sheet and the Passport. Fix what the times mean.** The strongest interaction is following a route from a map to a compact record. The weakest is comparing that record with another screen: a flight can leave the gate, be described as airborne, then show a gate ETA as its landing time. That matters more to a traveler than any change of typeface or corner radius.

## Evidence and limits

- **Rendered now:** local development web app with `?fakes=1` in Chromium. Home at 1440, 768 and 390 px. Additional passes at 390 × 740 light and 320 × 740 dark with reduced motion: My Flights → UA 85, Friends, Passport, Search (`UA85`), Airports and Settings. Inspected accessible names, keyboard entry and control bounds. No signed-in production or live map test.
- **Apple:** current Swift source plus [stored phone captures](../app-store/screenshots/iphone-6.9/raw), [earlier Mac windows](../screens/mac), [state renders](../screens/screens) and [component baselines](../../Packages/FlightKit/Tests/FlightKitTests/Snapshots/__Snapshots__). These span revisions: the newer home row has a status footer absent from earlier captures. Source takes precedence for current behavior. Watch review is source-only. No fresh native build, VoiceOver session, device or notification-delivery test.
- **Checks:** `npm test` in `Apps/Web`: 331 passed, 3 failed, all in theme parity. Design Taste source lint: 11 failures, 17 warnings; home inspector: 3 failures, 4 warnings. These are heuristics, not defect counts. The floating panel shadow and bottom fade serve real layering functions; the reported covered mobile title was visible in the captures. The map fallback, by contrast, was reproducibly obscured. Contrast below uses sRGB relative luminance, normal appearance, 4.5:1 target for normal text.

## P1 · Resolve before relying on these views for travel decisions

### 1. Distinguish leaving the gate, taking off, landing and arriving at the gate

**Source.** `Stores/MyFlightsStore.swift:92` and `UI/Screens/MyFlightsView.swift:145` place `.departed` in “In the Air.” `UI/Detail/DetailHero.swift:86` calls that same state “left the gate.” Friends (`FriendParts.swift:74`), Live Activity (`FlightActivityDisplay.swift:57`) and web (`groups.ts:12`) also group the phases. `FlightStatusSummary.swift:88–92` says “lands” using `bestIn`, which selects gate times (`DepartArrive.swift:93`). The timetable explicitly separates Land, Taxi and Gate Arrival (`Timetable.swift:62–64`).

**Change:** use “In progress” for the mixed section, “Left gate” before takeoff and “In the air” after it. Use “Arrives at gate” for `In` times; reserve “Lands” for `On` times. If only the schedule is available, say “Scheduled arrival.” Align spoken labels, shared views and countdowns.

**Pass:** with gate out 10:00, takeoff 10:25, touchdown 12:05 and gate in 12:22, no surface says airborne at 10:10 or “lands 12:22.” Repeat with no touchdown estimate.

### 2. Make the arrival date and time zone unambiguous before Add

**Capture + source.** [Search](../app-store/screenshots/iphone-6.9/raw/03-search.png) shows evening departures followed by `01:30` or `01:23` without the arrival day. `SearchView.swift:625–636` formats just the departure date, even when the displayed estimate moves to another day. `MyFlightRow.swift:281–287` already computes the day change. Missing airport data falls back to GMT in Search and the detailed timetable, device time in the home row and browser time on web (`ui/format.ts:13`). These can be different clocks with identical labels.

**Change:** calculate day changes from the displayed pair using the existing day-marker rule. Speak “next day” or “previous day.” Use one explicitly labeled UTC fallback or withhold local times until resolved.

**Pass:** an overnight route, a date-line crossing, a delay past midnight and an unknown airport agree from Search through detail with the device set to a third zone.

### 3. Keep prediction and delay text readable

**Source + baselines.** `DetailHero.swift:230–235` uses `Theme.late` for 13-point “Predicted” and “Estimated” captions, limits them to one line and allows shrinking to 80%. Amber on white is **2.35:1**. `MyFlightRow.swift:268–272` returns `status.tone` for changed times; `FriendsView.swift:329–335` uses the dot color for the status text too. Green on the light page is **3.07:1**. A [light row baseline](../../Packages/FlightKit/Tests/FlightKitTests/Snapshots/__Snapshots__/RefinedSnapshotTests/specimen-_.MyFlightRow-large-light.png) shows how the smaller status line can be more legible than the time.

**Change:** `Theme.late` → `Theme.lateText` for captions; `status.tone` → `status.textTone` for text. Keep the brighter colors for marks. Let confidence wrap; keep the solid yellow badge exclusive to a posted gate. In Search, pair the only delay cue, a 7-point dot (`SearchView.swift:600–604`), with a short text delta or status.

**Pass:** distinguish predicted, confirmed and missing gates in grayscale, in French and at the largest accessibility size. Verify normal text against the actual rendered surface in both appearances.

### 4. Give the current delay priority over the original departure delay

**Source + browser.** `FlightStatusSummary.swift:92–103` prioritizes any positive departure delay and uses that delay to color the status. An aircraft departing 2 minutes late but expected 55 minutes late can still get a green summary. Web does the opposite: `screens/flight/facts.ts:108–113` maps **one minute** late to `very-late`. UA 85 showed a red “Arrives in 2h 36m” with no reason; its timetable showed 13:13 scheduled and 13:19 estimated. The light red headline on its tinted ground is about 3.1:1 (`Header.tsx:56–71`); the subtitle uses still lower opacity.

**Change:** in flight, lead with the destination ETA and signed arrival change, e.g. “Gate arrival 13:19 · 6 min late.” Use the shared delay bands for urgency and accessible text colors. Move departure history to the timetable. Show the local ETA and gate before the persistent “Stop Following” action.

**Pass:** test delays of 1, 14, 15, 44 and 45 minutes, a recovered departure delay and a growing arrival delay. The same flight must communicate the same urgency on every surface.

### 5. Tell people when the clock is advancing without new data

**Source.** The native detail headline has a freshness badge and the Live Activity has a stale note. The Watch list shows snapshot age, but `Apps/Watch/WatchFlightScreen.swift:12–60` recalculates the countdown every minute without showing that age. `WatchFlightsModel.swift:51–61` already has the timestamp. Web My Flights shows query errors but no age on retained rows; the estimate warning lives inside flight detail (`Progress.tsx:24–53`).

**Change:** put “Last update 14:05 · estimated” beside aging status on these surfaces. Distinguish provider update time from phone sync time. Keep the last known gate visible and label it accordingly.

**Pass:** disconnect after opening a flight, advance beyond the freshness threshold, then reconnect. A ticking clock must never be the only cue for whether the data is live.

## P2 · Remove interaction friction

### 6. Restore information lost in accessible flight-row names

**Browser + source.** Chromium exposed “UA 85, San Francisco to New York, Sun, Dec 20, 2h left.” The visible 05:19 and 13:19 were missing. `ui/FlightRow.tsx:53–80` replaces all descendant content with a shorter label. Native `MyFlightRow.swift:97–98,360–369` also ignores the children and omits the explicit time pair and day marker. A status sentence sometimes supplies one time.

**Change:** construct a localized summary from the displayed times, day change, gate and status. Omit repeated times. On web, move focus to the newly opened heading and restore the initiating row on close: Enter left focus on `body`, though Tab correctly reached Close. Preserve the keyboard-adjustable sheet and inert covered cards.

**Pass:** a screen-reader user can compare two departures without opening either. Check overnight, canceled and diverted examples and back navigation.

### 7. Keep map recovery in the visible map area

**Browser.** The desktop and tablet fallback is a dark field with a faint “Retry” and active Labels control. At both tested phone widths the center of Retry hit the sheet’s “In the Air” heading instead. `app/globe/Globe.tsx:144–158` centers it in the whole window. Fakes intentionally skip map loading; this verifies the failure layout, not a production outage.

**Change:** anchor “Map unavailable · Retry” to the exposed region, hide Labels while unavailable and expand the usable list if no map can be shown. Keep Airports available.

**Pass:** force a map failure at each sheet height and verify pointer, keyboard and touch recovery without dragging the sheet.

### 8. Increase touch targets without enlarging the artwork

**Browser + source.** Web control heights: sheet slider 22 px, Passport Delete 33, Friends copy 35, Search day buttons 37. The native Search Add capsule has a 30-point minimum and sits inside a row with a separate open gesture (`SearchView.swift:613–616,658–666`). White on the normal blue Add fill is 4.02:1 light and 3.65:1 dark.

**Change:** extend hit areas to 44 points or CSS pixels where space allows, especially Add and the grabber. Make the row and Add separate controls. Use a darker fill for white small text. This is a touch comfort target, not a claim that every sub-44 control violates WCAG.

**Pass:** taps around Add never open the detail by mistake. Check the 320 px layout with one hand and the keyboard visible.

### 9. Make Passport fit the history it contains

**Browser + source.** At 320 px, `55,555 km` wraps the unit to its own line. The fixed 28 px values in `Passport.tsx:201–225` compete with the long uppercase title. The empty state mentions import but only offers Add Past Flight (`:313–316`); the delete confirmation asks about “this flight” without identifying it (`:279–293`).

**Change:** use one full-width distance row when needed, keep value and unit together, point to the actual import surface, and name the flight, route and date in the confirmation. Keep the year switch and travel-record styling.

**Pass:** test zero flights, six-digit distances, miles, and two instances of the same flight number on different days.

### 10. Restore the web theme contract

**Test + source.** `Apps/Web/src/ui/theme.test.ts:40` fails for `gateBadge`, `gateInk`, `sheetGrabber`. `Theme.swift:98–102` defines them; `theme.css` lacks the corresponding entries. Web gates currently use plain primary text (`Timetable.tsx:85`). The test failures identify missing definitions, not three invisible controls.

**Change:** mirror the tokens in each appearance and use them for the posted departure gate and handle. Extend parity checks to the readable status text colors as well.

**Pass:** all parity cases pass and a confirmed gate remains distinct from a prediction in light and dark.

## P3 · Composition and navigation

- **Mac:** the globe and persistent search work well for orientation. `RootSidebarView.swift:20–32,106` fixes the working panel at 360 points from a 900-point minimum window upward. Try a resizable panel with the current width as default. Verify long city pairs and 12-hour clocks at minimum size before expanding it. Earlier Mac screenshots are insufficient to claim current clipping.
- **Flight detail:** keep the compact headline, freshness and gate grid. `FlightDetailView.swift:324–380` can place forecast, aircraft, sun, seat and landmarks before the detailed timetable and update history. For a disruption, offer “See what changed” from the headline and put the next useful action ahead of optional reading. Measure whether someone can find the changed gate and previous time without searching the page.
- **Friends and Airports:** at 320 px the friend’s destination and airport names truncate. Preserve both airport codes in the compact line, let the city names wrap if needed and make the full route accessible. Keep the friend-code expiry explanation beside sharing controls.
- **Settings and motion:** native notification categories explain what each switch does. Keep destructive account actions separate. Preserve Search’s reduced-motion cross-fade and web sheet keyboard controls. Test focus return, large text and long translated notification labels on device.
- **Widgets and Live Activity:** keep the route, changed time and gate as the visual core. Carry corrected event vocabulary and freshness through compact presentations. Validate stale, canceled and diverted states on a real lock screen and the smallest supported Watch before sign-off.

## Recommended order

1. **One flight, one story:** settle event names, date boundaries, delay priority and freshness using the same itinerary across surfaces.
2. **One glance:** correct contrast and spoken time pairs, then test Search → Add → gate change → arrival with large text and VoiceOver.
3. **One recovery path:** verify map failure, disconnected Watch and web, then finish theme parity and the compact layouts.

The release check is simple: show a traveler one screen for five seconds. Ask **“What changed, when do you arrive, and how current is that?”** Repeat on another surface. The answers should agree.
