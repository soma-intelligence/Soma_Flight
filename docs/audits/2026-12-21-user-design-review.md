# User design review, 21 December 2026

Two reviewers looked at the same 15 iPhone screens as a traveler would, without seeing each other's notes: Claude and GPT-6.3 Astra. Scores are out of 10 and describe the app **before** the changes below.

| | Claude | GPT-6.3 Astra |
| --- | ---: | ---: |
| Clarity | 6 | 7 |
| Hierarchy | 5 | 6 |
| Text economy | 4 | 5 |
| Polish | 7 | 8 |

Both said the same thing first: the app repeats itself. A flight's times, its delay and its status were each written two or three times on one screen.

## Changed

- **My Flights**: the countdown shows the time left ("6h 49m"). The status line no longer repeats the times. Section counts are gone.
- **Flight page**: one line under the route. Gate and boarding before departure, arrival gate and belt after. No "Gate --".
- **Friends**: "Arrives 02:50 · 11m late". No "Friends since", no counts.
- **Airport**: short name, local time, one "Updated" line. No "weather is fine" conclusion.
- **Passport**: no "TRAVEL RECORD" heading. Lighter secondary text on the violet and red cards.
- **Aircraft stats**: the ranking's lower rows were dark on dark blue. They now meet 4.5:1.
- **Settings and errors**: shorter labels. "Not saved. Try again." when a save fails.

## The owner's rule on repeats (22 December 2026)

The app has two moments: the trip, then the Passport to remember it. Repeats are fine on the flight pages and nowhere else.

- **Flight page**: each airport shows its own gate, terminal and belt again, even when the top card shows them too.
- **Passport report**: flights, distance, flight time, airports and airlines are given once, on the passport card.
- **Delay report**: the late share is given once, at the top. The number of late arrivals too.
- **Aircraft stats**: the number of types, the number of airframes and the most flown tail are given once.
- **Shared images** keep their total, since they leave the page.

## The owner's go (22 December 2026): nothing lost

- **Colors**: a delay of 1 to 14 minutes is in the plain text color, everywhere a delay is written. "Canceled" is red. On time stays green, 15 minutes and more stay amber then red. This replaces the calls of 18 November 2026. The airport charts keep their hatched gray for cancellations, to read apart from the red of the late flights. Each time takes the color of its own delay: a flight that left 25 minutes late and lands 11 minutes late shows amber, then plain.
- **Aircraft stats**: the class and seat charts are gone, their shares are on the cabin drawing (in the class table, and on each seat). The drawing has its own Share button, so class and seat can still be shared. So does the most flown tail. The trip reason keeps its chart: no drawing shows it. The aircraft type bars stay: they alone show every type, the time and the distance.
- **Put back** after the text cuts, since nothing else said it: "Friends since June 2025" on a friend's page, and the distance in the other unit on the Passport report.

## Added for the second moment

- **This week, years ago**: a past flight whose anniversary is within three days comes back on the Passport, under the passport card. "1 year ago this week, Paris to San Francisco", with its first journal photo. Not shown when there is none.
- **Trip photos**: the travel journal's photos were only inside each flight. The Passport now shows one per flight, with the city. A tap opens the flight. Photos stay on the device; one goes out only on a passport page, film or PDF the traveller shares.

## The Passport like the reference video (22 December 2026)

A first version, a shelf of black booklets, was refused by the owner: "do it like the video I sent you". The second one follows the recording's structure, order and gestures. The name, the words, the emblem and every drawing are ours, as GOAL.md asks.

- **Passport tab**: a banner that opens the year's passport, then the three cards with their title, a Share of their own and an "All ... Stats" bar. Share at the top. Past flights have a search, a compact list and a sort by tail number.
- **The year's passport**, full screen on violet: a night blue cover with gold foil that catches the light. A swipe opens it, the booklet swings a quarter turn, and the world is on the back of the cover, over the page with the bearer and the figures. Then one page each: the distance around a globe, the longest flight against the shortest, the airports, the airlines, the main airport on a compass. It closes on the same spread.
- **Torch**: hidden ink shows where it points, different on every page.
- **Share**: the spread or any page, as a story, a card or a sticker, on four backdrops. Message, Copy, Save, More. Save asks to add to Photos the first time, never to read them. No Instagram button: it needs a Meta app ID.
- **My Flights** offers the passport in December and January. A cross puts it away. A canceled flight, a changed gate or a flight in the air comes before it.

### Made complete (22 December 2026)

The owner asked for whatever was still missing. The order of the video stays; the new pages sit between its own.

- **Five more pages**, each only when the flights can fill it: the days in the air as a diary of dots, a stamp per country (new ones counted apart), the aircraft types as profiles with the plane that came back, every arrival as a bar over or under its time, and the journal photos.
- **Any year, or all of them**: the title is a menu. Another year closes the booklet, then changes its cover. All-Time has its own cover and pages.
- **Share from any page**: Share in the bar opens on the page on show.
- **Film**: the booklet opens and turns by itself, 1080 x 1920, about 25 seconds, made on the device. **PDF**: the whole booklet, one page after another.
- **"Open my passport in Soma Flight"** for Siri, Spotlight and Shortcuts (`somaflight://passport`): the year in season, or the latest one.
- A year that is not over says "That's your 2026 so far", not "That was your 2026".

## Found by the tests

- A quick flick that started on a flight in My Flights did not scroll the page: the row's slide to delete took the touch. Fixed, with a UI test.

## Left to the owner

1. The friend code card sits at the top of Friends, before the friends.
2. The full Passport keeps its machine-readable lines and the airplane ticker.
3. The Settings account header is large.
4. On the flight map, the plane can sit behind the controls.
