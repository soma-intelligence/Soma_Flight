# Flight Quality Lab

Use the **Soma Flight** iPhone simulator and the `SomaFlight-iOS` Debug scheme. In Xcode, pass `-useFakes YES -qualityLab normal` as launch arguments. Tap the test tubes next to the profile picture. The menu exists only in Debug with fake services and the explicit lab flag. The sample flights and cache are in memory. Relaunch to restore the seed.

## Try it by hand

1. Open My Flights, check AF 84’s arrival and the gate on UA 1527. Choose **Offline**. The existing list should stay visible with its age. Open AF 84: the offline label must appear before the times. Check that the estimated route is identified as such.
2. Open Passport, then return to My Flights. Choose **Online**. The reconnect handler should refresh saved data, clear the offline notices and keep the same flight visible. Check Passport again.
3. Choose **Slow response · 15s**. The list should remain usable while the refresh is pending. Open Passport or Friends and go back. The delay applies to flight lookup, list and detail requests. It does not throttle the whole simulator.
4. Try **Server unavailable** and **Rate limit**. The messages must differ from an offline failure. Retry while the fault is active, then choose **Online** to restore service.
5. Choose **Missing flight updates** and open a flight. The flight must stay readable even though its events cannot load.
6. In **Online**, change UA 1527’s gate to G42, then cancel the flight. These are local events sent through the fake update stream. The flight moves to **Needs attention**. Check that F11 is struck through and G42 highlighted, then that cancellation replaces the gate with a link to the rebooking options. Relaunch to reset the demo.

## Startup scenarios

Replace `normal` in the launch arguments with one value:

| Value | Starting state |
| --- | --- |
| `coldOffline` | No saved list, request fails offline. Tap Try again and check feedback. Choose Online to recover. |
| `offline` | Saved flights and Passport history, requests fail offline. |
| `coldSlow` | No cache; first flight response takes 15 seconds. |
| `slow` | Same delay, with an immediate saved copy. |
| `server` / `rateLimit` | Saved data, unavailable service or too many requests. |
| `partial` | Flight events fail separately from the flight. |
| `stale` | Flight timestamps four hours old, no position. Open AF 84 and check the estimate and age. |
| `memories` | A flight flown one year ago today and drawn journal photos on five flights, for the Passport's memory card and photo strip. |
| `saveFails` | Everything loads; every save (note, booking details, past flight) is refused. What was typed must stay. |

The lab injects errors into the fake flight, history, airport and Friends services. It does not change Wi-Fi, force map tiles offline, simulate a real push delivery or exercise the production backend. `-fakeOffline` by itself only changes the connectivity signal. To simulate missing airport boards separately, add `-fakeNoProvider YES`.

## Run the tests

Run `xcodegen generate` at the repository root. Use the local simulator ID below or substitute the ID of the dedicated device on your Mac.

```sh
swift test --package-path Packages/FlightKit --filter QualityLabTests

xcodebuild test -project SomaFlight.xcodeproj -scheme SomaFlight-iOS \
  -configuration Debug -parallel-testing-enabled NO \
  -destination 'platform=iOS Simulator,id=0A879E00-A0A7-4894-8D0F-89EDB3E108C9' \
  -only-testing:SomaFlight-iOSUITests/QualityLabUITests \
  -only-testing:SomaFlight-iOSUITests/QualityRequirementsUITests
```

`QualityRequirementsUITests` checks the interface requirements on every tab: a first load says what it is doing, content stays through a failure, saved data gives its age, a refused save keeps what was typed, nothing ends under the tab bar, and a flick that starts on a flight scrolls the page. `AccessibilityAuditUITests` runs Apple's audit. It also reports text under the tab bar and on hidden tabs, so read its findings against the screenshots.

Open the test result in Xcode for the named screenshot attachments. The scrolling test uses three measurements and records the duration of the gesture and deceleration. Compare runs with the same simulator, OS and velocity. Duration is **not** frame rate or input latency. For frame drops, use Instruments’ Animation Hitches on a physical iPhone. Repeat the tab changes and back gesture with Reduce Motion enabled.

## Repeat the home-screen performance checks

```sh
swift test --package-path Packages/FlightKit --no-parallel \
  --filter 'largeListMatches|repeatedOfflineGlobeReads|bulkQueueKeeps|activeCancellationsLead|changedGatesAndCancellationsSurviveOfflineRestart'
```

Local Swift Debug measurements, 20 December 2026. Median of five samples per operation, timed with `ContinuousClock` in the same test environment. Tests verify results and a bound on airport lookups rather than requiring fixed timings on different Macs.

| Operation | Before | After | Speedup |
| --- | ---: | ---: | ---: |
| Add 500 distinct flight IDs to the in-memory follow-later queue, including duplicate input | 538.159 ms | 0.882 ms | 610× |
| Group 200 followed and 301 planned flights with one duplicate | 331.359 ms | 2.525 ms | 131× |
| Read the already-built offline globe 100 times | 2.505 ms | 0.080 ms | 31× |

The grouping sample made 200 airport lookups instead of 60,001. Queue timings exclude persistence. Globe timings exclude initial route building and map drawing. These numbers do not measure a full app launch, server response time, or end-to-end rendering on iPhone.

### Passport, dates and search

```sh
cd Packages/FlightKit && SOMA_BENCH=1 swift test --no-parallel --filter HotPathBenchmarks
```

Local Swift Debug measurements, 21 December 2026, CPU time, 1000 past flights.

| Operation | Before | After | Speedup |
| --- | ---: | ---: | ---: |
| Return to a year already opened on the Passport | 13.2 ms | 0.003 ms | about 4,400× |
| Emissions and Schengen facts, second read | 2.34 ms | 0.0008 ms | about 2,900× |
| Format 1000 local times | 86.7 ms | 1.25 ms | 69× |
| Passport refresh that brings nothing new | 25.1 ms | 0.48 ms | 52× |
| Most delayed flights and ranks | 2.2 ms | 1.05 ms | 2× |
| Open a year for the first time | 13 ms | 13 ms | none |
| Search, per keystroke (off the main thread) | 5 to 19 ms | 5 to 19 ms | none |

The two largest figures come from keeping a result instead of computing it again. They are not the speed of the whole app.

### Network waits, launch and globe

Changed on 22 December 2026. What a screen waits for on a phone is mostly round trips to the server, so those are counted rather than timed. `LoadWavesTests` fails if one of the first four comes back.

| Screen | Before | After |
| --- | --- | --- |
| Open a flight: flight, alerts, booking details, updates | 4 round trips, one after another | 1, all together |
| Open an airport | 10 calls together, then 1 more | 11 together |
| Open an airport while one source is slow | waits for the slowest | shows after 3 s at most, the slow part joins later |
| First launch on a phone, account with a photo | home waits for the photo's download | home opens on the profile's answer |
| Friends' photos | one after another | together |

CPU time of the launch and globe work, same Mac:

| Operation | Before | After |
| --- | ---: | ---: |
| Read the airport list at launch, optimised build | 17.3 ms | 2.5 ms |
| Airport labels on one globe redraw, 82 airports, Debug | 2.5 ms | 0.37 ms |
| Airport labels on one globe redraw, 1,743 airports, Debug | 957 ms | 125 ms |

The 1,743 airports are a worst case built for the test (1,000 past flights, no route flown twice). In an optimised build the same pass takes 0.5 ms.

At launch the airport and airline lists are now read at the same time as the cache opens, and the flight page's tables wait until the home is up.

A simulator cannot judge a launch. Profiled on 22 December 2026 (Debug), 2,085 ms of the 2,284 ms spent on the main thread were the simulator's own library loader (`dyld_sim`), which works differently on a phone. The app's startup took 197 ms, UIKit included, and its own initialisers about 10 ms. `QualityLabUITests/testColdLaunchTime` measures the launch and runs on a real iPhone only.

### Download sizes and the database

Changed on 22 December 2026. The Rust core's WebAssembly package now holds only the calls its side makes (features `passport` and `service` in `core/flightcore-wasm/Cargo.toml`). The travel record brings the time zone tables, which no edge function reads.

| Package | Before | After |
| --- | ---: | ---: |
| Edge functions | 1,283 kB | 220 kB |
| Web app | 1,283 kB (312 kB gzip) | 1,185 kB (278 kB gzip) |

Loading the smaller package in Deno on a Mac takes about as long as before (9 ms): the gain is the weight of each function, not its speed once warm.

On the web, the airport table (121 kB gzip) downloads with the page instead of after the session is read, and the route data loads next to MapKit instead of after it. Neither was timed in a browser.

Tried and not kept:

- **Database changes.** With 200,000 flights and 500,000 past flights in the local database, every read the apps make took under 11 ms, and the poll that looks for flights to refresh 15 ms. No index or policy was missing.
- **Airport labels by latitude band.** Twenty times faster in Debug on 1,743 airports, but in an optimised build 0.09 ms against 0.50 ms, and slightly slower on the 82 airports of a normal history.
- **Fewer time zones in the web package.** It would save more, but an old zone name would then silently count in UTC.
