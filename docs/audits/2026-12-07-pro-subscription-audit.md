# Soma Flight Pro: in-app purchase audit (2026-12-07)

Read-only audit of the Pro offer (annual with a 1-week free trial, monthly, lifetime) as the working tree stands on 2026-12-07, uncommitted S3 and S4 fixes included. Scope: FlightKit `Purchases/`, Settings, ErrorBanner, the iOS and Mac shells, `Apps/StoreKit/SomaFlight.storekit`, Supabase `appstore-sync`, `appstore-notifications`, migration `20261206000001_app_store_purchases.sql`, the follow limit (`try_follow`, `plan_follow_allowed`), `delete-account`, `docs/app-store/listing.md`, `BOARD.md`. Nothing was built or run; no sandbox purchase was made. Guideline numbers are the App Store Review Guidelines; where the exact wording could not be confirmed from code, the finding says so.

## Summary

| Severity | Count |
|---|---|
| Blocker | 2 |
| P1 | 5 |
| P2 | 4 |
| P3 | 9 |
| Total | 20 |

Fix first:

1. **P-01** Terms of Use (EULA) link missing from the App Store metadata (3.1.2).
2. **P-02** The three products, the notification URL and billing grace are not set up in App Store Connect yet; the products must go to review with the binary (2.1).
3. **P-03** Refunds, revocations and billing grace reach the server only through App Store Server Notifications; without them a refunded lifetime stays Pro for good and a subscriber in grace hits the 3-flight limit.
4. **P-05** Delete Account says nothing about an active subscription (5.1.1(v)).
5. **P-06** Review notes say nothing about Pro: where it is, how to buy, the sandbox (2.1).

## Findings

### P-01 Blocker: no Terms of Use (EULA) link in App Store metadata
- Evidence: `docs/app-store/listing.md:30-55` (description) has no Terms of Use link and the file names no EULA field; the app links Apple's standard EULA at `PaywallView.swift:69` and `:315`.
- Wrong: 3.1.2 asks for a functional link to the Terms of Use (EULA) and the Privacy Policy in the binary and in the App Store Connect metadata. The binary has both; the metadata has the Privacy Policy URL only (`listing.md:20`). Missing EULA in metadata is a frequent 3.1.2 rejection.
- Fix: add a last line to the description, for example "Terms of Use: https://www.apple.com/legal/internet-services/itunes/dev/stdeula/" (or `https://somalabs.me/legal/terms`, which answers 200, if that page covers Soma Flight and the app links the same one). Keep the App Store Connect "License Agreement" field on Apple's standard EULA, or paste the custom one there. Push via `Scripts/asc/push_listing.py`.

### P-02 Blocker: products, notifications and grace not configured; products must ship with the binary
- Evidence: `BOARD.md:17` ("En attente de Quentin : créer dans App Store Connect les 3 produits ..., activer la période de grâce, mettre l'URL des notifications v2"). `ProStore.swift:132` sets `catalog = .failed` when no product loads, and the paywall then shows only "Couldn't load the prices" (`PaywallView.swift:172-173`, `:463`).
- Wrong: under 2.1, a binary whose purchases cannot be loaded in review is incomplete. New in-app purchases and the first subscription must be submitted together with an app version, each with a review screenshot and review notes. Until then every reviewer sees the failure card.
- Board conflict (checked 2026-12-07): card FL-1 (`BOARD.md:8`), written later, says the three Pro products are already in submission draft fd1143f7. So product creation is likely done and FL-30's line is stale. Billing Grace Period and the v2 notification URL are not confirmed anywhere: check them in App Store Connect before submitting.
- Fix: in App Store Connect create `me.somalabs.flight.pro.monthly`, `.annual` (free trial 1 week), `.lifetime` in group "Soma Flight Pro", localized EN and FR, review screenshot of the paywall, attach all three to the version being submitted. Turn on Billing Grace Period. Set the v2 notification URL for Production and Sandbox (`docs/api-contract.md:1469-1471`). Paid Apps agreement, tax and banking active.

### P-03 P1: refunds, revocations and billing grace depend entirely on server notifications
- Evidence: the client sends only `Transaction.currentEntitlements` JWS (`ProStore.swift:198-216`); a refunded or revoked purchase drops out of that list, so the next sync sends `[]`. The server keeps the stored row as it was (`appstore-sync/handler.ts:88-96`, migration lines 129-151: plan from rows, `revoked_at` written only by a transaction that carries it). Grace: the client reads `gracePeriodExpirationDate` (`ProStore.swift:206-209`) but never sends the renewal info; the server writes `grace_expires_at` only from notifications (`appstore-notifications/handler.ts:90-105`).
- Wrong: (a) without a REFUND or REVOKE notification a refunded lifetime stays Pro on the account forever, and the client keeps showing Pro because `isPro` ORs `serverPlan` (`ProStore.swift:48`). (b) A subscriber in Apple's billing grace period, whom Apple expects to keep served, is free on the server one hour after the period end (`plan_follow_allowed`, migration line 164), while the device shows Pro: the follow fails, and the S4 Retry (`ErrorBanner.swift:80-89`) syncs and gets free again. That is a paying user without Pro.
- Fix: set the notification URL (P-02) and verify a TEST notification lands. Then make the server not depend on it: send each subscription's `renewalInfo` JWS with the transactions and let `appstore-sync` verify it with `parseRenewalInfo` and write `grace_expires_at`; and add a periodic App Store Server API check (Get All Subscription Statuses, Get Transaction Info) for rows that are Pro, which also catches refunds missed while the endpoint was down.

### P-04 P1: Sandbox purchases unlock Pro on the production account
- Evidence: `_shared/appstore.ts:209-212` accepts `Production` and `Sandbox` alike; the row and plan do not care (migration 141-146). Release builds take `SUPABASE_URL` from the build settings (`Apps/iOS/Config.Release.xcconfig`), so TestFlight builds very likely talk to production.
- Wrong: TestFlight purchases are free sandbox purchases. Anyone on the public TestFlight link can buy the lifetime product for nothing and get permanent Pro on their real account, which then carries to the App Store build. Accepting Sandbox is right for App Review (review buys in sandbox against the production server), so the fix cannot be a plain refusal.
- Fix: keep accepting Sandbox but cap it: a Sandbox row gives Pro for at most N days (for example 7) from `purchased_at`, lifetime included, or only for accounts flagged as testers or the review account. Store the cap in `apply_app_store_entitlement` and mirror it in `entitlementFrom`. Log Sandbox grants.

### P-05 P1: account deletion is silent about an active subscription
- Evidence: `SettingsView.swift:71-72` (`deleteMessage`) lists flights, history, friends, documents, photo, Live Activities; nothing on Pro. `delete-account` removes the purchase rows with the auth user (cascade, migration line 16).
- Wrong: 5.1.1(v) requires in-app deletion (done). Apple's account deletion guidance also asks apps with auto-renewing subscriptions to tell users that billing continues through Apple and how to cancel it. A subscriber deleting the account keeps being charged.
- Fix: when `pro.access.subscribedProduct != nil`, add to the dialog: "Your Soma Flight Pro subscription keeps renewing until you cancel it in your Apple Account subscriptions." and offer Manage Subscription (the paywall's `manage()`) before Delete. Localize in FR.

### P-06 P1: review notes do not cover Pro, and the sign-in statement is stale
- Evidence: `docs/app-store/listing.md:64-75` (notes name sign-in, location, camera, deletion; nothing on Pro). `listing.md:67` says no demo account, while the working tree adds an App Review password account (`SignInView.swift:52`, `SupabaseAuthService.swift:104-106`, `store/review/`). The whole app is behind sign-in (`AppEnvironment.swift:179`, `requiresSignIn: true`).
- Wrong: under 2.1 the reviewer must be able to find and buy every in-app purchase; "we couldn't locate the in-app purchase" is a common rejection. The free limit is 3 flights, so a reviewer will not meet the paywall by chance.
- Fix: add to the notes: "Soma Flight Pro: Settings, Upgrade to Pro (or follow a 4th flight). Three products: annual with a 1-week free trial, monthly, lifetime. Purchases work with a sandbox account. Restore Purchases and Terms of Use are on the same screen." Decide between "own Apple ID" and the review account, update `listing.md:67` and the App Store Connect sign-in fields to match. Purchase needing an account: justify in one line (flights, alerts and Pro live on the account so they follow the user to every device). I cannot confirm from code that Apple would accept the whole-app sign-in under 5.1.1(v); the account-based features make it defensible.

### P-07 P1: purchase records not declared in privacy label, manifest or policy
- Evidence: the server stores product, transaction ids and dates per user (`app_store_purchases`, migration 14-30). `Apps/iOS/PrivacyInfo.xcprivacy` and `Apps/macOS/PrivacyInfo.xcprivacy` have no purchase entry (0 matches). `listing.md:77-91` App Privacy table has no Purchases row. The live policy at `somalabs.me/legal/soma-flight-privacy` (200) has no mention of purchases or the App Store (checked by text search of the page, 2026-12-07).
- Wrong: App Privacy details must match what is collected and linked to the user; I cannot cite a single guideline number for the label with certainty (5.1.1 and 5.1.2 cover data collection and disclosure).
- Fix: add Purchases, Purchase History, linked, App Functionality, not tracking, in App Store Connect and `NSPrivacyCollectedDataTypePurchaseHistory` in both manifests; add a paragraph to the policy (what is kept: product, transaction id, dates, refund state; why; deleted with the account).

### P-08 P2: purchase tied to another account (sibling recheck S15)
- Evidence: `APIError.swift:14` "This purchase is already linked to another Soma Flight account. Pro stays on this device."; `ProStore.swift:52` (`proNotOnAccount` true in that case), `ProStore.swift:235` (`.rejected` goes to `syncIssue`, `syncFailed` stays false); `ErrorBanner.swift:80-89`; `SettingsView.swift:474-481`.
- Wrong: "Pro stays on this device" is false: every Pro benefit is the server's follow limit, so this account stays limited to 3 while Settings and the paywall say "You have Soma Flight Pro". The follow-limit banner offers Retry, which syncs, gets 409 again, and loops (S15); the reason shows only in the Settings footer.
- Fix: when `syncIssue` is set, `proNotOnAccount` should not drive a Retry; the banner should show the linked-elsewhere message with no action (or Contact Support). Change the copy to "This purchase is linked to another Soma Flight account. Sign in to that account to use Pro." Settings row: do not show "Soma Flight Pro" status for device-only Pro that the server refused. Optional: use `appAccountToken` (P-13) to tell the user which sign-in method owns it.

### P-09 P2: annual card gives the monthly equivalent the same weight as the billed price
- Evidence: `PaywallView.swift:205-206` builds "$34.99 per year, $2.91 a month" as one string in one style (`:422`, `.label`).
- Wrong: 3.1.2 and Apple's subscription guidance want the billed amount to be the clearest price; a per-month figure for an annual plan must be subordinate. Same font, same colour, same line is borderline.
- Fix: two `Text`s: "$34.99 per year" in `.label` primary, "$2.91 a month" smaller and secondary, or drop the monthly figure while the trial badge is showing.

### P-10 P2: benefit rows read as if alerts and Live Activities were Pro-only
- Evidence: `PaywallView.swift:149-156`: "Alerts for each one", "On your Lock Screen and Watch", "Still private".
- Wrong: free users get alerts, Live Activities, widgets and the Watch for their 3 flights; the only Pro difference is the count. 3.1.2(c) asks for a clear description of what the user gets for the price; overstating it is a review and refund risk. "Still private" is not something Pro gives.
- Fix: lead with the one real difference and tie the others to it ("Alerts, Live Activities and the Watch for every one of them, not just 3"). Replace "Still private" with a supporting line outside the benefits list, or drop it.

### P-11 P2: other follow paths miss the S4 sync and Upgrade (sibling recheck S16)
- Evidence: per S16, a follow from the connection card (`UI/Detail/ConnectionCard.swift:56`, copy `ConnectionCopy.followFailed`) or a boarding-pass import (`HomeModel+BoardingPass.swift:89`) shows the old limit message without the `syncsPro` Retry or the Upgrade pill that `ErrorBanner` gives.
- Wrong: a Pro user whose sync failed gets a plain "3 flights" message with no way out; a free user gets no path to the paywall from these entries.
- Fix: route every `.planLimit` through one helper that applies `ErrorBanner`'s rules (sync when `proNotOnAccount`, Upgrade when a paywall host exists).

### P-12 P3: subscription levels equal in the StoreKit file
- Evidence: `SomaFlight.storekit:57` and `:84`, both `groupNumber: 1`.
- Wrong: same level means monthly to annual is a crossgrade that waits for the next renewal instead of an immediate upgrade with prorated credit. Only the local file is visible; App Store Connect decides.
- Fix: rank annual above monthly in App Store Connect and mirror it in the `.storekit` file.

### P-13 P3: `appAccountToken` set but never used
- Evidence: `ProStore.swift:150` sets it to the user id; `parseTransaction` (`appstore.ts:200-240`) ignores it; notifications for a never-synced purchase are dropped (`appstore-notifications/handler.ts:115-117`).
- Fix: read `appAccountToken` on the server: attribute a notification to that user when no row exists, and use it to explain P-08.

### P-14 P3: no in-app offer code redemption
- Evidence: no `offerCodeRedemption` in the sources. Codes redeemed in the App Store still arrive through `Transaction.updates` (`ProStore.swift:88-92`).
- Fix: optional, a "Redeem Code" link under Restore Purchases (`.offerCodeRedemption(isPresented:)`) if offer codes are planned.

### P-15 P3: only free-trial intro offers are disclosed; eligibility read once
- Evidence: `PaywallCopy.swift:111-114` (`freeTrialLength` only for `.freeTrial`); `ProStore.swift:131` sets `trialEligible` at product load only.
- Wrong: if App Store Connect gets a pay-as-you-go or pay-up-front intro offer, StoreKit applies it but the paywall shows the full price with no intro terms (3.1.2). A trial taken on another device in the same session leaves the badge stale.
- Fix: describe any `introductoryOffer` (price, periods, then renewal price); re-read eligibility when the paywall appears.

### P-16 P3: "Cancel anytime in Settings" on the Mac
- Evidence: `PaywallCopy.swift:48`, used on both platforms.
- Fix: on macOS say "in the App Store, under your account" or neutral "Cancel anytime in your Apple Account subscriptions."

### P-17 P3: friend cap reported as the follow limit
- Evidence: `friends/handler.ts:101` maps `friend_limit` (cap 500, `20261031000022_friends.sql:110`, `:147`) to `plan_limit`; the client copy is "You already follow 3 flights" (`DelayColor.swift:42`) and `ErrorBanner` may offer Upgrade.
- Wrong: Pro does not lift this cap; Upgrade here would sell nothing.
- Fix: map `friend_limit` to its own code and message.

### P-18 P3: renewal terms at 12 pt secondary
- Evidence: `PaywallView.swift:250-255`, `.themeFont(.axis)` (12 pt, caption-relative, `Theme.swift:151`), `Theme.secondary`.
- Wrong: it scales with Dynamic Type, but 12 pt grey for the price and renewal terms is the weakest text on the screen; reviewers check legibility of these terms.
- Fix: `.label` or at least 13 pt, primary colour for the price part.

### P-19 P3: server JWS checks lighter than Apple's library in production
- Evidence: `appstore.ts:72-171` checks the chain at `signedDate` with no online revocation (OCSP) and no `appAppleId` check on notifications.
- Fix: check `data.appAppleId` against the app's Apple ID for Production notifications; OCSP optional.

### P-20 P3: Pro granted by hand is lost once a purchase row exists
- Evidence: migration lines 129-151: a user with any row gets plan from rows only; a granted Pro becomes free when that purchase ends.
- Fix: a separate `plan_granted_until` (or flag) that `apply_app_store_entitlement` ORs in.

## Compliant

- 3.1.1: purchases only through StoreKit 2; no external purchase link; Upgrade absent from the web app.
- Restore Purchases on the paywall (`PaywallView.swift:297-305`), `AppStore.sync()`, clear restored and nothing-found messages.
- 3.1.2 in the binary: plan name, price per period from `Product.displayPrice`, trial length and what it renews to ("Free for 1 week, then $34.99 per year."), auto-renew and cancel terms under the button before purchase, Terms of Use and Privacy Policy links (both answer 200).
- Buy button hidden when the account already has Pro (S3), so no second subscription; Manage Subscription (`manageSubscriptionsSheet` on iOS, App Store link on Mac).
- StoreKit 2: `Transaction.updates` listener started at launch on iOS and Mac (`SomaFlightApp.swift:121-123`, `SomaFlightMacApp.swift:110-112`), `Transaction.unfinished` drained, verified transactions finished, unverified refused, Ask to Buy as pending, cancel silent, `canMakePayments` respected, revoked and upgraded transactions ignored, grace period honoured on the device, refresh on foreground, resync on account change.
- Server: JWS verified against Apple Root CA G3 (pinned, fingerprint tested), ES256, three-cert chain, Apple OIDs, bundle id, known products, environment, transaction type; notifications v2 verified the same way; out-of-order transactions never roll back a renewal; one purchase per account with `purchase_owned_elsewhere`; rate limit; no JWS or id logged.
- Follow limit enforced on the server only, under a per-user lock (`try_follow`, `20261028000003_functions_support.sql:52-69`); clients have no insert on `user_flights`; a lapsed Pro counts as free at follow time; existing follows are kept when Pro ends.
- Sync failure while the device has Pro: Settings footer and follow-limit Retry (S4).
- 5.1.1(v): in-app account deletion with Sign in with Apple token revocation; purchase rows freed for a new account.
- French: every paywall, Settings and error string checked is in `Localizable.xcstrings` with an FR value; prices and durations come from StoreKit and Foundation in the user's locale.
- Accessibility: scaled fonts, plan cards with selected trait, buy button label and "In progress" value, purchase success announced, 44 pt links, one-column layout capped at 520 pt.
- Family Sharing off on all three products in the `.storekit` file; revocation handled if turned on.

## To verify by hand

1. App Store Connect: three products created, localized EN and FR, review screenshot, attached to the version; subscription group levels (P-12); Family Sharing choice; intro offer is a free trial of 1 week on annual only.
2. App Store Connect: Billing Grace Period on; v2 notification URL for Production and Sandbox; send a TEST notification and see `appstore notification ignored reason=no_transaction` in the function logs.
3. Paid Apps agreement, tax and banking active.
4. App Store Connect metadata: EULA link in the description (P-01), License Agreement field, Privacy Policy URL, App Privacy Purchases row (P-07), review notes (P-06), sign-in fields.
5. Which backend TestFlight builds use (P-04).
6. Sandbox run on a device, iOS and Mac: buy each plan, trial eligibility and wording, Ask to Buy, cancel, restore on a second device, crossgrade monthly to annual, refund from the sandbox account settings (check REFUND reaches the server and the plan drops), billing retry and grace with an accelerated sandbox renewal, expiry, sign out and sign in with another Soma account on the same Apple ID (P-08).
7. Mac: `manageSubscriptionsSheet` is iOS only in the code; confirm the App Store link opens the subscription page on macOS.
8. Dynamic Type at the largest accessibility sizes on iPhone SE size: the pinned action area plus terms must leave the plans visible and the terms readable.
9. Whether the iOS and Mac apps are one App Store Connect record (universal purchase) so the same products serve both.
