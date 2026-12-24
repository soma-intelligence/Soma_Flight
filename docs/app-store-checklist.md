# Soma Flight: App Store checklist

State on 2026-10-29 (Task 12), re-audited 2026-10-31. Done means in the code on `feat/backend`; open means someone still has to act before submission.

## First release (2026-12-23)

The shortest honest 1.0: free, Sign in with Apple only, no Pro, no email link. Everything below is a switch in
`Apps/*/Config.Release.xcconfig` or a server secret; nothing was removed.

| Switch | Release value | Back on when |
|---|---|---|
| `PRO_ENABLED` | NO: no paywall, no Upgrade, no Pro row, no StoreKit call. The limit of 3 flights stays and says so | the Paid Apps Agreement is signed (FL-30) and the 3 products are attached to the version. P-02, P-03, P-04, P-06 and P-07 first |
| `EMAIL_SIGN_IN_ENABLED` | NO: Sign in with Apple is the one way in. App Review signs in with a password through `somaflight://review` | Supabase has an SMTP server (FL-27) |
| `INSIGHTS_ENABLED` | NO: the arrival forecast and inbound plane need AeroAPI and would always say unavailable | `AEROAPI_KEY` is set (FL-6) |
| `STATUS_PROVIDER`, `BOARD_PROVIDER`, `POSITION_PROVIDER` | must be `licensed` before release; production runs `free` for tests today | see docs/free-providers.md, "The licensed chain" |

Before submitting for review, all of these are true:

1. The Apple agreement is accepted (account holder).
2. `https://somalabs.me/legal/soma-flight-privacy` and `https://somalabs.me/support` answer 200, and the policy
   names the flight data provider in use (it says FlightAware) and the synced travel documents (it says they
   stay in the Keychain).
3. Production runs the `licensed` chain with a paid key.
4. The APNs key is set (FL-7): the listing promises alerts and Live Activity updates.
5. The owner settled the account archive. Delete Account keeps a copy of the account until the person writes to
   ask for its erasure. The policy says so, the dialog in the app does not, and rule 5.1.1(v) expects deletion.
6. The owner confirmed the rights on the airline logos and on the aircraft pictures, which show liveries (FL-8).
7. The owner approved the founder's note (`FounderPostcard.swift`) and the answer to Apple (listing.md, Notes).
8. Screenshots at 6.9 inch iPhone and 13 inch iPad, taken from this build. The iPhone set exists
   (`docs/app-store/screenshots/iphone-6.9-release/`, Release build, real flights); retake it once the paid
   source gives the arrival times, which read "--:--" today. The iPad set waits for an iPad simulator.

Uploaded to App Store Connect: build 202612232251 (2026-12-23, "Upload succeeded"). Not attached to a version and
not submitted. On the simulator, the Release build was walked through with the App Review account: password
sign-in, search, follow, flight, airport, rain, friends, passport, settings and the limit of 3 flights.

## In the app

| Item | State | Where |
|---|---|---|
| Privacy manifest, iOS app | Done. No tracking, no tracking domains. Collected, linked to the account, app function only: email address, user id, other user content (followed flights and flight history), device id (APNs and Live Activity push tokens stored against the user in `push_tokens` by `register-push-token`), product interaction (per-user rate-limit events in `rate_events`: which function was called and when). Searches are not kept per user (`route_cache` is shared, `usage_counters` has no user). Required-reason API: UserDefaults, CA92.1 (own settings and recent searches) and 1C8F.1 (clock setting in the App Group). | `Apps/iOS/PrivacyInfo.xcprivacy` |
| Privacy manifest, macOS app | Done. Same data without device id (the Mac registers no push token: `SupabasePushService.platform` is nil there); UserDefaults CA92.1 only (no App Group on the Mac). | `Apps/macOS/PrivacyInfo.xcprivacy` |
| Privacy manifest, widget extension | Done. Collects nothing; UserDefaults 1C8F.1 (reads the clock from the App Group). | `Apps/Widgets/PrivacyInfo.xcprivacy` |
| Other required-reason APIs | None used by our code: no file timestamp, disk space, boot time or active keyboard APIs (checked by grep on 2026-10-29). Resolved packages, checked in the checkout on 2026-10-29: swift-crypto ships 7 `PrivacyInfo.xcprivacy` files; **supabase-swift 2.55.5 ships none**, nor do swift-asn1, swift-clocks, swift-concurrency-extras, swift-http-types, swift-issue-reporting and xctest-dynamic-overlay. A grep of their sources finds no UserDefaults, file timestamp or uptime call, so our app manifest covers them; supabase-swift is not on Apple's list of SDKs that must carry a signed manifest. The first archive's privacy report (Xcode Organizer, "Generate Privacy Report") decides. | |
| Account deletion path | Done on iOS and macOS: Settings, Account, Delete Account, a confirmation dialog ("Delete your account? Your followed flights and flight history will be removed. This can't be undone."), then `SessionStore.deleteAccount()` (edge function `delete-account`). Success signs out and shows Sign In; failure shows the error and stays signed in. Before erasing, the function keeps an archive of the account (email, a snapshot of every owned table, the photo) in `archive.deleted_accounts`, reachable by the service role only (owner's call, 2026-11-01); the privacy policy must say so. | `SettingsView.swift`, `SessionStore.swift` |
| History export | Done: JSON and CSV built on the device, handed to the share sheet as `soma-flight-history-YYYY-MM-DD.json/.csv`. CSV text cells that start with `=`, `+`, `-`, `@`, TAB or CR get a leading `'` (no formula runs in a spreadsheet). Leftover export files in the temporary folder are deleted at launch and on every account wipe. The CSV starts with a UTF-8 byte order mark so Excel reads non-ASCII airline names (owner ruling). Open: a failed export closes the share sheet without a message. | `PastFlightExport.swift` |
| Alerts | Per-flight Notify Me switch on the flight detail (`follow(_:notify:)`), plus a link to the system notification settings. Per-type filtering is not in v1. | `FlightDetailView.swift` |
| Notification permission text | iOS shows no custom usage string for notifications (the system prompt has none). The permission is asked through the system prompt (Task 10). Nothing to add. | |
| Live Activity | `NSSupportsLiveActivities` is set. There is no usage string for Live Activities; the user controls them in Settings, Soma Flight, Live Activities. | `Apps/iOS/Info.plist` |
| 12 hour clock in the Live Activity | Done through the App Group `group.me.somalabs.flight` (app and extension entitlements). A running activity picks a changed setting up on its next update. | `SharedSettings.swift` |
| Offline cache | SwiftData store at `Application Support/SomaFlight/cache.store`, excluded from iCloud and device backups, wiped on sign-out, account change and deletion. The store earlier builds left at `Application Support/default.store` (and `-wal`, `-shm`) is deleted at launch. | `CacheStore.swift` |
| Export compliance | `ITSAppUsesNonExemptEncryption` = false in all four app Info.plists: HTTPS and Apple's system crypto only, no custom crypto. | `Apps/iOS/Info*.plist`, `Apps/macOS/Info*.plist` |
| Location | Asked while in use only, from the "Leave by" breakdown (MapKit drive time). Never stored or sent to our backend, so not "collected" in the manifest; the privacy policy still names it. | `project.yml` (`NSLocationWhenInUseUsageDescription`, macOS also `NSLocationUsageDescription`) |
| Camera | iOS only: the boarding pass scanner (VisionKit). Frames stay on the device. Photos picker needs no permission. | `Apps/iOS/Info*.plist` (`NSCameraUsageDescription`) |
| Calendar | Full access, asked when Settings > Calendar is turned on. Events stay on the device. | `project.yml` (`NSCalendarsFullAccessUsageDescription`) |
| Display name and category | "Soma Flight" under the icon and in the Mac menu bar (`CFBundleDisplayName`; `PRODUCT_NAME` is `SomaFlight`). `LSApplicationCategoryType` = Travel on both apps; App Store Connect refuses a Mac upload without it. | `project.yml` |
| No fakes in Release | `-useFakes` (seeded flights, fake calendar, fake drive times) works in Debug only (`AppEnvironment.usesFakes`); Release always runs on the backend, which calls the real AeroAPI and fails closed without `AEROAPI_KEY`. | `AppEnvironment.swift` |
| Versions | `MARKETING_VERSION` 1.0, `CURRENT_PROJECT_VERSION` 2026112501 (date and counter, YYYYMMDDNN), set once for every target (app, widgets, watch app, complications must match). Raise the build number before every new upload. | `project.yml` |
| Signing team | `DEVELOPMENT_TEAM` M968YV4J8W (Quentin Caron, where the App Store Connect record lives) in `project.yml`. Change it there if Soma Flight ships under another team. | `project.yml` |
| Device family | iPhone and iPad (`TARGETED_DEVICE_FAMILY` "1,2" on the app, the widgets and the share extension; the Watch untouched). iPad: all four orientations, no `UIRequiresFullScreen`, so Split View, Slide Over and Stage Manager work. A regular width iPad window gets `RegularHomeView` (sidebar-adaptable tabs, the tab in a left panel, the open flight in a right panel when the window is 1,100 pt or wider, the globe between); compact widths keep the iPhone sheet. Apple Vision Pro: the iPad app runs as "Designed for iPad" (`SUPPORTS_XR_DESIGNED_FOR_IPHONE_IPAD` YES); the camera scanner, Live Activities and the Watch link check availability at run time. Open: confirm the Vision Pro availability in App Store Connect (Pricing and Availability), and a real iPad and Vision Pro pass. | `project.yml`, `Apps/iOS/RegularHomeView.swift` |
| Screenshots | Draft set in `docs/screens/final/`: iPhone 17 Pro simulator captures dark and light (`ios/`), key states rendered dark (`rendered/dark/`: my flights offline, flight detail, sparse and canceled, search plan limit, passport, settings, Mac settings page), Live Activity renders (`docs/screens/live-activity-*.png`). The full rendered set and the Mac window captures regenerate on demand (`docs/screens/README.md`). Store screenshots still need the required sizes (6.9 inch iPhone; 13 inch iPad, 2064 x 2752 or 2048 x 2732 portrait (landscape the same turned), the one iPad size App Store Connect requires now that the app runs on iPad, taken on the iPad Pro 13-inch (M5) simulator; Mac 2880 x 1800 or 1440 x 900) and real, not seeded, flights. | |

## Open before submission

1. **Apple developer team and profiles.** App IDs `me.somalabs.flight` and `me.somalabs.flight.widgets` with Sign in with Apple, Push Notifications and the App Group `group.me.somalabs.flight`; provisioning profiles for both targets on iOS and for the Mac app (Sign in with Apple and push; the Mac Debug build signs to run locally without them). Not touched by Task 12.
2. **Blocker: privacy policy and support pages return 404.** Settings links to `https://somalabs.me/legal/soma-flight-privacy` (page written 2026-11-01, live once the landing PR merges) and `https://somalabs.me/support`; on 2026-10-29 both answered **404** (after a redirect to www). Publish both, then enter the privacy policy URL and the support URL in App Store Connect (both are required fields). The policy must cover: email and user id, followed flights and flight history, push tokens, rate-limit records, FlightAware as the data source, deletion and export.
3. **Sign in with Apple token revocation on account deletion: built, waiting on the key.** Settings, Delete Account asks an Apple account to sign in with Apple once more and sends that authorization code to `delete-account`, which exchanges it at `https://appleid.apple.com/auth/token` and revokes the refresh token at `/auth/revoke` before anything is erased (`_shared/apple.ts`). Nothing from Apple is stored. Owner action: create a Sign in with Apple key in the developer account, then set the secrets `APPLE_TEAM_ID`, `APPLE_SIGNIN_KEY_ID` and `APPLE_SIGNIN_PRIVATE_KEY` (the .p8 text; `APPLE_CLIENT_ID` defaults to `me.somalabs.flight`) and deploy `delete-account`. Until the secrets exist the deployed function refuses Apple accounts with 503 rather than skip the revoke; email accounts are unaffected.
4. **App Store Connect privacy answers ("data use disclosure").** Match the manifests: Contact Info, Email Address; Identifiers, User ID; Identifiers, Device ID (iOS push tokens); User Content, Other User Content; Usage Data, Product Interaction (rate-limit records). All linked to the user, none used for tracking, purpose App Functionality. No analytics, no diagnostics SDK.
5. **AeroAPI commercial terms.** The app must ship on the Standard tier (B2C distribution), not Personal. Public pages re-read on 2026-12-12: Standard allows B2C; the AeroAPI data licence (attribution, caching and retention, redistribution) is only shown at purchase. Not subscribed yet, waiting on the owner's yes; switch-on order in `docs/provider-check.md` section 7.
6. **Release configuration.** Release fails closed without `Config.local.xcconfig` (Supabase URL and anon key); create it on the archiving machine, in both `Apps/iOS/` and `Apps/macOS/`. On 2026-10-31 neither file existed in the Mac checkout, so an archive made there would open on "no server configured" and be rejected in review.
6b. **App name.** The App Store name is unique across the whole store. If "Soma Flight" is taken when creating the App Store Connect record, use a subtitle-style name such as "Soma Flight: Flight Tracker"; the name under the icon (`CFBundleDisplayName`) can stay "Soma Flight".
7. **Age rating.** Fill the questionnaire: no objectionable content, no user-to-user communication, no web browsing; expected 4+.
8. **Review notes.** A demo account (email sign-in) with a few followed flights, since every screen needs an account on the backend.
9. **Real-device checks still open from earlier tasks.** Real APNs pushes and Live Activity updates, a cold-start notification tap, Keychain under the Mac sandbox, Sign in with Apple on a device, and real taps on the export and deletion rows (the share sheet and the dialog were not driven in this pass).

## Owner actions for v1.1 (2026-10-29, Task 24)

These block turning production on, not building. Until they are done every v1.1 screen runs on fakes and recorded fixtures, production shows monograms and our own side view renderer, and nothing is bought or signed.

1. **Apple developer agreement.** The account holder accepts the current Program License Agreement in the developer account (and the Paid Apps agreement in App Store Connect if the app ever charges). Until then signed builds, provisioning profiles and uploads are refused.
2. **Logo licence.** Request quotes and sign the logo licence (Airhex, or another provider behind `LogoProvider`); then set `LOGO_PROVIDER` and `AIRHEX_KEY` as Supabase project secrets. The Wikimedia Commons library (`assets/logos/commons`) stands in until then.
3. **Commons logos and trademarks.** The Commons files are public domain or CC licensed as artwork (credited in Acknowledgements; the KLM crown is CC BY-SA 3.0 and our crop of it, a tighter viewBox, carries the same licence), but the marks stay the airlines' trademarks. A copyright licence does not grant trademark use: counsel confirms showing them, or the licensed provider replaces them.
4. **Side view provider.** Choose the source (Logostream API or an Airliners Illustrated direct licence), request quotes and sign; then the concrete `SideViewProvider` adapter is written against its delivery format and `SIDE_VIEW_PROVIDER` is set.
5. **Airline names, logos, colours and liveries.** The providers or counsel confirm that showing them in a commercial app is covered (spec 4.3 legal note). Our renderer never draws a trademark itself (no tail symbol without a licensed or Commons asset).
6. **AeroAPI cost and deploy approval.** Approve the AeroAPI cost of the arrival forecast and the inbound plane chain: both are wired to real data through `flight-insights` (cached, under the daily spend cap), on in Debug and, since the owner's yes on 2026-11-06, in Release too (`INSIGHTS_ENABLED = YES`); until the AeroAPI key is set they answer unavailable and the sections say so, and the history endpoint's price is still to confirm (see `docs/api-contract.md`, flight-insights). Approve the deploy itself: backend plan Task 10 (create or link the Supabase project, set the APNs and AeroAPI keys as secrets, `supabase db push`, `supabase functions deploy`, register the AeroAPI webhook). Nothing paid is created without that yes.
7. **Acknowledgements.** Present in the app (Settings, Acknowledgements): circle-flags (MIT), Natural Earth (public domain), Wikidata (CC0), OurAirports (public domain) and every Commons logo with its author and licence. Check the list again when the licensed providers replace Commons.
8. **Privacy and support pages.** The privacy policy lives at `https://somalabs.me/legal/soma-flight-privacy`; `https://somalabs.me/support` still answers 404 (item 2 above); both URLs are required in App Store Connect. The policy also covers the v1.1 fields (booking code, seat, notes, reason for travel).
9. **Apple token revocation on account deletion.** Still open (item 3 above): `delete-account` must call Apple's revoke endpoint with the Sign in with Apple client secret.
10. **Asiana alliance.** The seed keeps Asiana (OZ) in Star Alliance until 2026-12-16; after its merger into Korean Air it moves to SkyTeam (or its own row ends). Update `supabase/seed/airlines.csv`, regenerate the seed and the app JSON, then ship.
