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

## Found by the tests

- A quick flick that started on a flight in My Flights did not scroll the page: the row's slide to delete took the touch. Fixed, with a UI test.

## Left to the owner

1. Small delays stay green and "Canceled" stays grey (decisions of 18 November 2026). Both reviewers ask for a neutral color on small delays and a stronger one on cancellations.
2. The friend code card sits at the top of Friends, before the friends.
3. The full Passport keeps its machine-readable lines and the airplane ticker.
4. The Settings account header is large.
5. On the flight map, the plane can sit behind the controls.
6. On Aircraft stats, class and seat counts show on the blueprint and again in the charts, and the five most flown types show as pictures and again as bars.
