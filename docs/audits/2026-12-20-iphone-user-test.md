# Soma Flight · iPhone user-journey test

20 December 2026 · iPhone 18 Pro · iOS 27.2 · dedicated simulator **Soma Flight** (`0A879E00-A0A7-4894-8D0F-89EDB3E108C9`).

**Latest result:** 22 XCTest cases passed, 0 failed, 0 skipped in 614 seconds. The connected walkthrough below also reached each expected result. This was a simulator-based review using Debug fakes and a local StoreKit session, not a study with recruited users.

## Network and navigation stress tests

The [Flight Quality Lab](../guides/flight-quality-lab.md) adds ten simulator tests. The set covers startup without a cache, offline access with a cache, automatic recovery, network loss during a session, 15-second cold and warm reads, service failures and rate limits, four-hour-old data, gate changes and cancellations, rapid tab changes, interrupted back navigation and scrolling. The shared package also tests partial event failure and a rejected offline note save followed by retry.

The cold-start capture showed the loading message and a second message after five seconds; both disappeared on successful load. The scroll gesture and deceleration averaged 2.368 seconds over three measurements. This is a simulator reference for the scripted gesture, not a frame-rate or hitch measurement.

## Connected walkthrough

| Journey | Observed result |
| --- | --- |
| My Flights → AF 84 → See what changed | List and detail agreed on 3:56 PM gate arrival, 11 minutes late. Updates listed gate B22, a 16-minute departure delay and gate departure at 1:51 PM. |
| Edit Notes → save → navigate away → reopen AF 84 | The 21-character test note was still present after visiting other tabs. A later visit also showed the last-update age. |
| Search `SFO AUS` → add DL 4022 → decline system notifications | Seven results. UA 1527 was already marked Added. DL 4022 changed to Added and appeared in My Flights. Upcoming grew from two to three. |
| DL 4022 → departure airport → Departures → Arrivals → close twice | The 76-minute delay matched Search. Gate B40 was explicitly predicted. SFO opened; the board changed from To to From and showed arrivals with belt information. Closing returned to the same flight, then home. |
| Friends → Maya | The friend page showed DL 262 and the expected flight information. No invitation or sharing settings changed. |
| Passport → 2026 → full statistics | All-time totals were 41 flights and 170,294 km during this session. The filter and full page both showed 15 flights and 64,842 km, 11 airports and 7 airlines. |
| Settings → 24-Hour → Notifications → relaunch | The notification page explained that system access was off. The clock preference persisted after relaunch. Fake flights reset to the seed, so this does not establish server persistence. |

## Automated coverage

The profile tests opened the account and security controls, checked the copy-ID feedback, and navigated to Travel Documents. Two local StoreKit cases checked annual trial selection, pricing copy, purchase completion and dismissal. The capture test produced 15 PNGs and 15 accessibility trees: two home heights, two flight heights, airport, Friends, friend detail, Passport, full Passport, delay report, aircraft statistics, Search, Settings, Travel Documents and Profile. These visual captures are not 15 independent assertions.

## Follow-up verification

The first follow-up passed **8 of 8 UI tests**. Two tests cover direct airport navigation from a medium sheet and the Notes card’s position and editor after opening Updates. With system permission denied, the bell now read “Alerts off”; tapping it offered Cancel and Open Settings. Cancel returned to the flight. The StoreKit tests now clear local purchases on teardown and both passed twice consecutively before the full rerun.

[TravelerJourneyUITests](../../Apps/iOSUITests/TravelerJourneyUITests.swift) adds four connected journeys starting from My Flights: search SFO → AUS and follow a result, open Maya’s shared DL 262, compare the selected year's Passport totals with the full report, and save a note then reopen AF 84. All four passed independently and in the combined 12-test run. The combined run also produced all 15 image/tree pairs.

## Original observations

- After denying system notifications, flight detail still showed the per-flight alert preference as On. Settings correctly showed system notifications off. Consider surfacing that distinction beside the flight bell.
- With the half-height sheet, the bottom actions overlapped the Notes card and the airport link needed a scroll. The note was editable through its visible text. Neither flow was blocked.
- The automated Search capture includes the first-use iOS keyboard tutorial. The subsequent manual route search worked.
- Real sign-in, paid transactions, live provider events, push delivery, cross-device sync and actual VoiceOver speech were not tested.

## Repeat on this Mac

Generate the Xcode project with `xcodegen generate`, then run from the repository root:

```sh
TEST_RUNNER_BRIDGE_DUMP_DIR="$TMPDIR/opencode/flight-user-captures" \
xcodebuild test -project SomaFlight.xcodeproj -scheme SomaFlight-iOS \
  -configuration Debug -parallel-testing-enabled NO \
  -destination 'platform=iOS Simulator,id=0A879E00-A0A7-4894-8D0F-89EDB3E108C9' \
  -only-testing:SomaFlight-iOSUITests
```
