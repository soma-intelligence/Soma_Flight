# Soma Flight: App Store listing

Text for App Store Connect, version 1.0, English (U.S.): free, Sign in with Apple only, no Pro (docs/app-store-checklist.md, "First release"). Limits are Apple's; `Scripts/asc/push_listing.py` checks them and pushes this file.

## App information

- **Name** (30): Soma Flight - Travel Smarter
- **Subtitle** (30): Live flight status and log
- **Bundle ID**: me.somalabs.flight
- **SKU**: set when the record was created
- **Primary category**: Travel
- **Secondary category**: Navigation
- **Content rights**: the app shows third-party content (flight data, airline names and marks, aircraft pictures). The answer "Yes, and I have the rights" is the owner's to give: see the checklist, "First release", before ticking it.
- **Age rating**: 4+. Every questionnaire answer is None or No: no violence, no mature themes, no gambling, no contests, no unrestricted web access, no user-generated content shown to strangers (friends see only flights they were invited to see), no medical content.
- **Copyright**: 2026 Quentin Caron
- **Price**: Free, all territories, no in-app purchase in 1.0.
- **Release**: manual, after approval.

## URLs

- **Privacy Policy URL**: https://somalabs.me/legal/soma-flight-privacy
- **License Agreement**: Apple's standard EULA (https://www.apple.com/legal/internet-services/itunes/dev/stdeula/).
- **Support URL**: https://somalabs.me/support
- **Marketing URL**: https://somalabs.me

Both pages redirect to `www.somalabs.me`, which did not answer on 2026-12-23. Check both with a real request before submitting.

## Promotional text (170)

Know where your flight is, when it boards and which gate before the screen at the airport changes. Every trip lands in your Passport. No ads, no tracking, ever.

## Description (4000)

Soma Flight follows your flights for you, from booking to baggage claim, and keeps a record of every trip you take.

FOLLOW ANY FLIGHT
Search by flight number, route or airport and follow it in one tap. Departure and arrival times, gates, terminals and delays update on their own, and Soma Flight tells you when something changes.

ON YOUR LOCK SCREEN
A Live Activity shows the countdown to departure, the time left in the air and your arrival gate, on the Lock Screen and in the Dynamic Island. Widgets keep your next flight on the Home Screen, and the Apple Watch app puts it on your wrist.

LEAVE ON TIME
See when to leave for the airport, based on the drive and the time you like to arrive early.

YOUR PASSPORT
Flights you take land in your Passport: a map of every route, the distance you have flown, the hours in the air, the airports, airlines and aircraft you have used. Import past trips from a file, a boarding pass or a confirmation email you share with the app.

TRAVEL WITH FRIENDS
Invite friends with a link and see their upcoming flights next to yours. You choose what they see.

YOUR DOCUMENTS IN ONE PLACE
Keep loyalty numbers and passport details in the app. They are encrypted on your iPhone before they sync, so nobody else can read them.

PRIVATE BY DESIGN
No ads. No analytics. No tracking. Soma Flight never reads your mailbox or your contacts. Your data is used to run the app and nothing else, and you can export it or delete your account from Settings at any time.

FREE
Soma Flight is free and has nothing to buy. You can follow up to 3 flights at a time.

Terms of Use: https://www.apple.com/legal/internet-services/itunes/dev/stdeula/
Privacy Policy: https://somalabs.me/legal/soma-flight-privacy

Flight times come from commercial flight data providers and can change without notice. Flight data from Avinor at Norwegian airports. Check your airline before you travel.

## Keywords (100)

flight,tracker,status,delay,gate,boarding,airport,airline,arrival,departure,live,trip,log,plane,map

## What's New (version 1.0)

First release.

## App Review information

- **Sign-in required**: checked. Demo account appreview@somalabs.me (prod, follows UA1, BA286 and DL1 since 2026-12-12: follow fresh flights just before submitting). Its password is in `store/review/demo-account.local` (not in git) and goes in the Sign-in information fields (`ASC_DEMO_USER`, `ASC_DEMO_PASSWORD` for `push_listing.py`). The first release shows no email form: `somaflight://review` opens the password form (`FlightLink.reviewSignInURL`).
- **Contact**: Quentin Caron, quentin@somalabs.me, phone set in App Store Connect.
- **Notes**: the same text answers the request of 2026-11-27 (Guideline 2.1, Information Needed). Quentin reads it before it is sent.

  1. Screen recording. Attached to our reply: recorded on an iPhone 18 Pro Max with the current iOS, from launch, with sign-up, sign-in, following a flight, friends, and account deletion. Version 1.0 has no paid content.

  2. Purpose. Soma Flight follows flights for travelers and the people waiting for them. You search a flight, follow it, and see its times, gate, terminal, delay and place on the map, with a Live Activity on the day. Flights you take are kept in a personal log (Passport). It replaces looking the same flight up again and again.

  3. Access. With no account, tap Sign in with Apple: the account is created on first sign-in and starts empty. For the demo account, which already follows flights, open Safari on the device, type somaflight://review in the address bar and tap Open. Sign In then shows an email and password form: use the credentials in Sign-in information. This link only opens that form, for you; everyone else signs in with Apple. To follow a flight, tap Search, type a flight number, route or airport (for example SFO AUS) and tap Add. To delete an account: Settings, Account, Delete Account.

  4. External services. Supabase (our backend: accounts, database, server functions). Sign in with Apple. Flight data: AeroDataBox and Avinor. Airport weather and delays: NOAA aviationweather.gov and the FAA. Rain on the globe: Environment and Climate Change Canada. Apple MapKit (map, drive time for Leave By). Apple Push Notification service. No AI service, no analytics, no advertising, no payment processor.

  5. Regions. The app works the same everywhere. Flight coverage depends on the data providers.

  6. Regulated industry and third-party material. Soma Flight shows public flight information. It is not an airline, a travel agency or a booking service, and is not for operational use. Airline names and logos only identify the airline of a flight. Logo files come from Wikimedia Commons, with author and license in Settings, Acknowledgements. The aircraft pictures were made for the app with an image generator. The app claims no link with any airline.

  Friends. There is no public content and no search for people. Two people become friends only when one sends a private invitation and the other accepts. Friends see each other's name, photo and the flights each chooses to share. On a friend's page, Remove Friend ends this at once for both, and Report This Person writes to our support with the account it is about.

  Permissions. Location is asked only from Leave By, for the drive time, and never leaves the device. The camera scans boarding passes and takes a profile photo. Calendar access is asked only when Calendar is turned on in Settings.

## App Privacy (data use disclosure)

Published in App Store Connect on 2026-11-05. Matches `Apps/iOS/PrivacyInfo.xcprivacy`. Tracking: No. Every type below is linked to the user and used for App Functionality only.

| Category | Type |
|---|---|
| Contact Info | Name (display name shown to friends) |
| Contact Info | Email Address |
| Identifiers | User ID |
| Identifiers | Device ID (push tokens) |
| User Content | Photos or Videos (profile photo) |
| User Content | Other User Content (followed flights, flight history, travel documents, sealed) |
| Usage Data | Product Interaction (rate-limit records) |

## Screenshots

For 1.0, not uploaded yet: `docs/app-store/screenshots/iphone-6.9-release/` (1320 x 2868), real flights in the Release
build, framed by `Scripts/asc/frame_shots.py`. They replace the set below, which shows sample flights.

Uploaded 2026-11-05 to the "iPhone with Dynamic Island (medium display)" slot (APP_IPHONE_61, 1206 x 2622) from `docs/app-store/screenshots/iphone-6.3/`; App Store Connect scales them to the other iPhone sizes. Sources at 1320 x 2868 in `iphone-6.9/`. Mac (2880 x 1800) later, with the Mac version.
