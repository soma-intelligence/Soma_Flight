# Soma Flight iOS premium recheck (2026-12-07)

Checklist: `Soma_Tools/penpot-lab/docs/ios-premium-checklist.md`. Baseline: `docs/audits/2026-12-06-premium-review.md` (base commit `b703582d`, 55 findings).

Scope and method:

- `git log b703582d..HEAD` is empty: no commit has landed since the baseline. Everything new is in the working tree, uncommitted.
- The FL-31 fixes in the working tree touch `Purchases/PaywallView.swift`, `Purchases/ProStore.swift`, `UI/ErrorBanner.swift`, `UI/Screens/SettingsView.swift`, `UI/Screens/SignInView.swift`, `Stores/SessionStore.swift`, `Apps/Shared/Localizable.xcstrings` (+5 keys) and the new `Tests/FlightKitTests/PremiumReviewFixTests.swift`. The FL-29 Live Activity files of the other session were not read or touched.
- Each of the 55 findings was re-read in the current code. Files outside the diff are unchanged since `b703582d`, so their baseline line numbers still hold; lines in the five changed files are given as they are now.
- `swift test --filter "PremiumReviewFixTests|ProPurchaseTests"` on the macOS host: FlightKit builds for macOS, 30 tests in 4 suites pass. The Mac app target (`Apps/macOS`) and the iOS app were not built.
- `Scripts/check-strings.py`: 11 keys missing from the catalog (was 12), 0 without French. All 5 new FL-31 strings have French.
- **No simulator visual pass was possible**: no simulator named "iPhone" exists on this Mac (only "iPhone Duo"), and the rules forbid creating one. Dynamic Type, contrast and VoiceOver statements below come from code reading only.

Paths are relative to `Packages/FlightKit/Sources/FlightKit/` unless stated.

## Summary

| Status | P0 | P1 | P2 | P3 | Total |
|---|---|---|---|---|---|
| Fixed | 2 (S3, B1) | 1 (F4) | 0 | 0 | 3 |
| Partly fixed | 1 (S4) | 0 | 1 (F5) | 0 | 2 |
| Open | 3 | 23 | 15 | 9 | 50 |
| Regressed | 0 | 0 | 0 | 0 | 0 |
| **Baseline total** | 6 | 24 | 16 | 9 | **55** |
| New findings | 0 | 3 | 4 | 3 | 10 |

Still open P0s:

- **S1**: deleting a just-landed flight from the Passport does nothing, silently.
- **S2**: Undo still shown after the removal was sent on backgrounding.
- **B2**: deleting a status goal has no confirmation and no Undo.
- **S4** (partly): the main follow path now syncs instead of looping, but a purchase tied to another account, the connection card and the boarding pass import still dead-end (S15, S16).

Release note: board card FL-1 says version 1.0 points at build 202612062130. The fixed files were saved between 21:36 and 21:41 on 2026-12-06 and are still uncommitted, so that build very likely does not carry S3, S4, F4 or B1. A new build is needed before the App Review submission if these fixes are meant to ship.

Verdict: the four submission blockers are done in their main path and tested at store level. The fix for S4 is narrower than the problem (one banner, one Settings footer), and the sign-in fixes bring three small new issues (password copy for non-password errors, banner returning while retyping, Google button losing its VoiceOver name). Everything else from the baseline is untouched.

## Status of the 55 baseline findings

### P0

| ID | Status | Evidence now |
|---|---|---|
| S3 | Fixed | `Purchases/PaywallView.swift:97` hides `actionArea` when `store.isPro` (device or account), matching the Pro card condition at `:82`. `ProStore.isPro` at `Purchases/ProStore.swift:48`. Residual: until the first sync answers (`serverPlan` nil: launch offline, new device), an account-only Pro user still sees the buy button. Low risk, StoreKit blocks a duplicate on the same Apple Account. Test `proOnTheAccountCountsAsPro` covers the store, not the view condition. |
| S4 | Partly fixed | `ProStore.swift:45` `syncFailed`, `:52` `proNotOnAccount`, `:235`; `UI/ErrorBanner.swift:80-92` swaps Upgrade for a resync Retry, then retries the follow; `UI/Screens/SettingsView.swift:475-481` footer. Works for the Search follow banner (`SearchView.swift:225-230`). Gaps: S14 (no progress or failure feedback), S15 (`.rejected` purchase loops on Retry), S16 (connection card, pass import, search-level banner not covered), and the Settings footer has no Retry action (the baseline asked for "Pro not synced yet · Retry"). |
| S1 | Open | `Stores/PassportStore.swift:58` still reads `all` only; `App/HomeModel.swift:862` guard unchanged. |
| S2 | Open | `UI/Shell/ShellChrome.swift:488` sends on `.background`; the toast is not dismissed. |
| B1 | Fixed | `Stores/SessionStore.swift:163` `signingIn`, guards at `:172-174` and `:187-189` (double taps run on the main actor, the second call returns). `UI/Screens/SignInView.swift:158-173` Google spinner and `.disabled(providerBusy)`, `:385-394` Apple overlay spinner and disable, `:50` and `:54` email and password buttons wait too. Strings "In progress" and "Signing in with Apple" have French. New side issues: X17, B21, S17. |
| B2 | Open | `UI/Screens/Passport/PassportTools.swift:88-91`: `store.remove` then `dismiss()`. |

### P1

| ID | Status | Evidence now |
|---|---|---|
| B10 | Open | `App/HomeModel.swift:763-784` unchanged. |
| X1 | Open | `HomeModel.swift:105` fixed 5 s, `:775` announcement without Undo. |
| S7 | Open | `HomeModel.swift:893`, `:909`. |
| B11 | Open | `ShellChrome.swift:488`; `Apps/macOS/SomaFlightMacApp.swift:11`. |
| S6 | Open | `ShellChrome.swift:488`, plain `Task`. |
| S5 | Open | `Services/Supabase/SupabaseHistoryService.swift:130`. |
| B12 | Open | `Passport/PastFlightEditor.swift:421-435`. |
| S8 | Open | `HomeModel.swift:533-538`, `PassportStore.swift:162-177`. |
| S9 | Open | `Friends/FriendsView.swift:109`. |
| S10 | Open | `UI/ErrorBanner.swift:40` `hasContent` still defaults to true; `FriendParts.swift:233, 256`, `SettingsView.swift:235`. |
| S11 | Open | `Apps/Widgets/FlightWidgets.swift`. |
| F3 | Open | `UI/DelayColor.swift:42` copy unchanged next to Upgrade (`ErrorBanner.swift:90`). |
| F4 | Fixed | `SignInView.swift:15` `passwordFailed`, `:139-142` copy, `:237-243` message under the field, `:325`; banner suppressed at `:151`; French present. Test `passwordFailureSaysPasswordNotLink`. New side issues: F14, B20. |
| B7 | Open | `SignInView.swift:151-154` banner plus `:214-225` field message on the link path; extended to the password path by B20. |
| B8 | Open | `SignInView.swift:199-213`: no `.submitLabel(.send)`, no hint for an invalid address. |
| B3 | Open | `PassportTools.swift:101-102`. |
| B4 | Open | `FriendsView.swift:416`. |
| B5 | Open | `FriendsView.swift:429-438`, `:387`. |
| B6 | Open | `FriendCodeRow.swift:90`. |
| B9 | Open | `SearchView.swift:641-668`. |
| B13 | Open | `FriendsView.swift:370` and the seven Done sheets. |
| F11 | Open | "Sign in" now at `SettingsView.swift:506, 515`. |
| F8 | Open | No `.github/` directory. |
| F9 | Open | New FL-31 code adds more literal radii (`cornerRadius: 14` at `SignInView.swift:387`) and `scaledFont(13)` literals. |

### P2

| ID | Status | Evidence now |
|---|---|---|
| X2 | Open | One more instance: the new password message uses `Theme.veryLate` as text (`SignInView.swift:240`), beside `:178` and `:218`. |
| X3 | Open | `Theme.swift:37`. |
| X4 | Open | `Passport/DelayReportParts.swift:215-239`. |
| X5 | Open | `ErrorBanner.swift:48-65`, pill `.fixedSize()` at `:193`. Worse for S4: the new 110-character message (`:71`) sits beside the fixed pill. |
| X6 | Open | `PaywallView.swift:400-419`. |
| X7 | Open (not verified) | `PaywallView.swift:95-99`, `:239-261`. |
| X8 | Open | `SheetHeader` `lineLimit(1)` unchanged. |
| X9 | Open | `FriendsView.swift:119-123`. |
| X10 | Open (not verified) | `project.yml:66-71`. |
| F5 | Partly fixed | "Password" added. 11 still missing (`check-strings.py`): `DelayReportParts.swift:201, 219, 245, 247`, `PassportSections.swift:276, 307, 308`, `DelayChart.swift:69`, `DelayTrendChart.swift:165-167`. |
| F6 | Open | `DelayChart.swift:150, 188, 189, 215-225`. |
| F7 | Open | `Passport/PastFlightEditor.swift:327, 488`. |
| F10 | Open | Paywall still absent from `ComponentGallery` and snapshots; no specimen for the new S4 banner state either. |
| S13 | Open | `SearchView.swift:419-432`. |
| B14 | Open | `PassportSections.swift:36, 196`, `PassportCards.swift:317`, `DelayReportParts.swift:352`. |
| B17 | Open (not verified) | `TravelDocumentsView.swift:420`, `SuggestFeatureSheet.swift:36`. |

### P3

| ID | Status | Evidence now |
|---|---|---|
| B18 | Open | `Shared/SwipeToDelete.swift:49`, `MyFlightRow.swift:446`. |
| B19 | Open | `PassportTools.swift:52`, `ProfileRows.swift:20`, `TravelJournalCard.swift:53`. |
| X11 | Open | `HomeModel.swift:775`, `:949`, `PassportView.swift:90`. |
| X12 | Open | `WatchFlightScreen.swift:138`. |
| X13 | Open | `ShellChrome.swift:201, 213`, `StatusLine.swift:86`, `OfflineBanner.swift:114`. |
| X14 | Open | `CardStack.swift:73-75`, `CardZoom.swift:25, 132`. |
| X15 | Open | No `accessibilityIgnoresInvertColors` anywhere. |
| X16 | Open | `PaywallView.swift:168-171`. |
| F13 | Open | No product with a period above 1. |

## New findings (code changed since b703582d)

### P1

**S14. The S4 resync pill gives no feedback.** `UI/ErrorBanner.swift:83-88`.
- Tapping Retry starts `pro.refresh(forceSync: true)` in a detached `Task`. The pill shows no spinner and stays enabled; each tap starts another sync.
- If the sync fails again (still offline), nothing changes on screen: same message, same pill, no haptic. The user cannot tell a tap happened.
- Fix: keep a `syncing` flag in `ProStore` (or local state), show the pill as loading and disabled while it runs, and on failure show the offline copy or an error haptic.

**S15. A purchase tied to another account loops on Retry.** `Purchases/ProStore.swift:52`, `:235`; `UI/ErrorBanner.swift:80`.
- When the server rejects the transaction (`.rejected`, the purchase belongs to another Soma account), `syncIssue` is set and `serverPlan` stays free, so `proNotOnAccount` is true.
- The banner then says "Your Soma Flight Pro purchase hasn't reached your account yet. Retry to sync it" and Retry can never succeed. The real reason only appears in the Settings footer.
- Fix: when `syncIssue` is set, the banner shows `syncIssue.message` (who owns the purchase, what to do) with no Retry, or Contact Support.

**S16. Other follow paths still hit the old dead end.** The S4 fix lives only in `ErrorBanner`.
- Connection card: `UI/Detail/ConnectionCard.swift:50-53` shows a "Could Not Follow" alert with the free-limit copy (`ConnectionStore.swift:130-134`); Try Again hits the limit again.
- Boarding pass import: `App/HomeModel+BoardingPass.swift:91-95` shows `error.message` ("Remove one to follow another") with no sync.
- Search-level banner (`SearchView.swift:239`): `retryAction` (`:319-321`) gives no retry for `.planLimit`. After a successful resync the banner flips back to the free-limit copy with Upgrade, which opens a paywall that now (S3) has no buy button. The error stays until the next search.
- Fix: one helper, for example `ProStore.resolvePlanLimit(retry:)`, used by every follow path; clear the search error once the plan is Pro.

### P2

**F14. The password message blames the password for every failure.** `UI/Screens/SignInView.swift:139-142`, `:151`, `:325`.
- Any failure while online becomes "Wrong email or password", including `.rateLimited` and server errors. The banner that would have said "Too many tries" or offered Contact Support is suppressed by `emailState != .passwordFailed`.
- The App Review account is the only user of this path, so a server outage during review reads as a wrong demo password.
- Fix: pick the copy from `session.error`: `.unauthorized` gives the password copy, others reuse `failureMessage(_:)` (with Contact Support when `offersSupport`).

**B20. Retyping the password brings the banner back.** `SignInView.swift:151`, `:236`; `Stores/SessionStore.swift:209-217`.
- `onChange(of: password)` returns `emailState` to `.idle`, but `session.error` is never cleared, so the top banner ("That sign-in didn't go through...") reappears at the first keystroke and stays while the user types. Same pattern as B7, now on the password path.
- Fix: clear `session.error` when the password or email changes, or keep the banner off for errors raised by the email and password paths.

**X17. The Google button loses its name while in progress.** `SignInView.swift:158-173`.
- The `Label("Continue with Google")` is replaced by a bare `ProgressView`, so VoiceOver reads the spinner plus the value "In progress", without saying which button.
- The Apple spinner is an overlay with its own element (`:385-394`) above the dimmed system button: VoiceOver finds two elements, "Sign in with Apple, dimmed" and "Signing in with Apple".
- Fix: `.accessibilityLabel(Text("Continue with Google"))` on the Google button; on Apple, hide the underlying button from accessibility while the overlay shows.

**X18. Sign-in progress and failures are not announced.** `SignInView.swift:214-225`, `:237-243`, `:158-173`, `:385-394`.
- The password and link failure messages appear under the field with no `AccessibilityNotification.Announcement`; a VoiceOver user who tapped Sign In hears nothing. The provider spinners are not announced either.
- Fix: announce the failure text when `emailState` turns `.failed` or `.passwordFailed`, and announce "Signing in" when `signingIn` is set.

### P3

**S17. The provider buttons come back for a moment after sign-in.** `Stores/SessionStore.swift:174`, `:189`, `:70-86`.
- `signingIn` resets as soon as the auth call returns, but the session is published only after the async `handOver` wipe. In that gap the spinner disappears and the Apple and Google buttons are enabled again before the screen changes; a tap can start a second flow.
- Fix: keep `signingIn` until the session arrives (clear it in `follow(_:)`) or until the call fails.

**B21. Apple and Google stay enabled while the email link or password is sending.** `SignInView.swift:172`, `:394` only check `providerBusy`, not `emailState == .sending`.
- Fix: one `busy` flag covering all three ways in.

**F15. The FL-31 tests stop at the store.** `Tests/FlightKitTests/PremiumReviewFixTests.swift`.
- Nothing covers the paywall's action-area condition (S3), the banner's `syncsPro` choice and its retry (S4), the `SignInView` states (F4), or a second sign-in call while one is in flight (B1, the guard itself).
- Fix: expose the conditions as static functions (as `passwordFailedMessage` is) and test them; add a snapshot of the S4 banner and the paywall with account-only Pro (with F10).

## Updated fix order

1. **Before the App Review submission (FL-1, FL-30)**: commit FL-31, then S15, S16 and S14 (the S4 loop is gone only on one path), then F14 and B20 (the reviewer uses the password path). Then a new build: 202612062130 predates these fixes.
2. **Remaining P0s**: S1, S2, B2.
3. **Toast system, in one pass**: B10, X1, S7, B11, S6, B12, X11.
4. **Consistent offline**: S8, S9, S10, S11, S5, S13.
5. **Forms and buttons**: B3, B4 to B9, B13, B14, B21, S17, F3, F11.
6. **CI**: F8, then F5 (11 left), F6, F7, F10, F15.
7. **Adaptation**: X17, X18, X2 to X10, F9 on the paywall and sign-in.
8. **Signature**: P3 list (B18, B19, X12 to X16, F13).

Still to do for this review: the simulator visual pass (light, dark, French, AX5, Increase Contrast, VoiceOver) to confirm X4 to X10, X17, B17, and the paywall with account-only Pro.
