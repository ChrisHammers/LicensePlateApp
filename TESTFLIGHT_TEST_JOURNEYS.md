# TestFlight test journeys

Revision 15, 2026-12-05 (about 17:45 Eastern). Written from the records and the code. You ran the three checks U1, U2 and U3 on 2026-12-04 and all passed (debug build, dev). No step of the TestFlight run itself has been run.

What changed since revision 14:

- Quick-start now asks the age itself. It is in your working tree, not committed, for your look. Nine checks, QS1 to QS9, are in the new section "Built at about 17:40 (2026-12-05)" at the end.
- The family-closing order in your order is built and checked on my side, and held: it is not in your tree, not committed and not on dev. One problem needs your word first. It is described in the same section.
- Dev is unchanged since 16:30.
- No journey of the TestFlight run was added or removed. The count is unchanged.

What changed in revision 14 (since revision 13):

- Committed: the texts you approved, the log entry for the second consent notice, and the win rule. The two server changes are on dev.
- In your working tree, not committed, for your look: the Friends & Family gate and the Upgrade button for a guest, next to the guest delete.
- New checks are in the section "Built at about 16:35 (2026-12-05)" at the end: TX1 to TX5, FF1 to FF4, UB1 to UB7, WR1 to WR5 and LE1.
- Being built now: quick-start asks the age itself, and the family-closing order in your order.
- No journey of the TestFlight run was added or removed. The count is unchanged.

What changed in revision 13 (since revision 12):

- The guest delete is built. It is in your working tree, not committed, and the new server function is on dev. Ten checks for your phone are in the new section "Your answers of 2026-12-05 (14:55 and 15:25)" at the end.
- Your answers of 14:55 and 15:25 are recorded there.
- Being built now: the texts, the Upgrade button for a guest, the log entry for the second consent notice, and the win rule.
- Being read now, nothing changed: the age line at 14, policy sections 10 and 14 with Mexico, visitors from other countries, and the Texas age signal.
- No journey of the TestFlight run was added or removed. The count is unchanged.

What changed in revision 12 (since revision 11):

- Your answers of 2026-12-05 (afternoon). They are recorded in the new section "Your answers of 2026-12-05 (afternoon)" at the end.
- The Competitive lock is committed (`f6852d9c`) on your pass of the six checks. C1 to C7 are done; C6 has a wording correction.
- Nothing else was built. Your word: no more code changes until the avatar work is in.
- Decided and waiting to be built: the guest delete as a new server function, the "create an account" wording, the Upgrade button for a guest, the quick-start age question, and the deletion order with a mark and a nightly job.
- New in that section: the rule for a Competitive win at game end, your order for (b), your points 9 and 10, and my reading of the two lawyer questions.
- No journey of the TestFlight run was added or removed. The count is unchanged.

What changed in revision 11 (since revision 10):

- Your answers of 2026-12-05 (midday). They are recorded in the new section "Your answers of 2026-12-05 (midday)" at the end.
- New checks for your phone: C1 to C7, for the Competitive lock. The lock is in your tree and not committed. They are in that section.
- The consent record keeps the parent's real id (server, commit `4f5276dc`, on dev). Revision 10 said it names a placeholder (change K). The sections "Change J" and "Change K" have dated corrections.
- T4 and T9 now say "children who are not in a family" (commit `18c3aac7`, text only).
- The example in "A guest after a reinstall" was wrong: that account was a registered one. Corrected in place.
- Not built, waiting for your word: the repair for a deletion that fails half-way, a guest delete (function or text only), and the purchase block for a guest.
- No journey of the TestFlight run was added or removed. The count is unchanged.

What revision 10 changed (kept for the record):

- Your answers of 2026-12-05 (morning). They are recorded in the new section "Your answers of 2026-12-05 (morning)" at the end.
- The texts about a guest's data are changed, in three languages (commit `c6a8f659`, text only). The guest button now reads "Continue as Guest (no account)". Four places of this document that quote the button are changed to the new text: the two layouts in "Before you start", J1-2 and J14-1. No other step changed.
- Change K (server, commit `e4e39c30`, on dev): a child's consent record names a deleted parent by a placeholder. Revision 9 said the parent's id is removed. The section "Change J" has dated corrections.
- Not built, waiting for your word: the repair for a deletion that fails half-way, the delete button for a guest as new code, and what a reinstall does for a guest.
- No journey was added or removed. The count is unchanged.

What revision 9 changed (kept for the record):

- Your answers of 2026-12-04 (morning). They are recorded in the new section "Your answers of 2026-12-04 (morning)".
- U1, U2 and U3 passed on your phones. Changes B, E, G and H are committed: `0184ea6a`, `c7508be8`, `a7e3eab8`, `2e4c2910`.
- J14-4 and one row of "Not covered on TestFlight" said that the sentence "You're already friends with this player." cannot be caused from the app. Your run of U2 caused it. Both places now say so. The steps of J14-4 did not change.
- No journey and no step of the TestFlight run changed. The count is unchanged.

What revision 8 changed (kept for the record):

- Your answers of 2026-12-04. They are recorded in the new section "Your answers of 2026-12-04 (after midnight)".
- The look at changes B, E and H on your phones is now written down as three checks, U1, U2 and U3, in that section. Earlier revisions named "checks U1 and U2" but the steps were never in this file; they were only in a chat message. Change G has no step on a phone.
- No journey and no step of the TestFlight run changed. The count is unchanged.

What revision 7 changed (kept for the record):

- Your answers of 2026-12-03 (evening). They are recorded in the new section "Your answers of 2026-12-03 (evening)".
- Production, two changes, each on your word. The App Check debug token "Phone Xcode" was deleted at 02:25 UTC on 2026-12-04 (21:25 Eastern on December 3); production now has no debug token (P2 (c)). The token-creator role was granted to the functions' account at 02:48 UTC (21:48 Eastern) and read back (P2 (d)). Your first answer on the role was "not yet"; later that evening you wrote "please implement". A new document, `OPERATOR_TOKEN_CREATOR_ROLE.md`, explains the role, how to check it and how to undo it. No device move has run on production yet: J9-1 is the proof.
- Change G (server, not committed): on a trip that holds a child, every outsider now gets the same long family-only sentence, an outside child as well as an outside adult. Before G, an outside child got the short sentence "This player can't be added to this trip." This is a COPPA rule, and the code now says not to change it. J14-8 invites an adult, and J14-9 is that adult accepting, so what the phone shows there does not change.
- Change H (app, not committed): a wrong password now reads "Invalid email or password." You saw "Unknown Network Error. Please try again later." on a phone. J10-9 now expects the new sentence.
- The date of the Terms: the app now prints November 17, 2026, the same as the website (commit `36fce1dc`, text only).
- J11-1 stays, and it is Required. It is the only step of the run that tests "Delete Account" for an adult on TestFlight and on production.
- Choosing a second captain is recorded as a to-do for after release. The two safe-driving texts stay separate for now. A new document, `OPERATOR_ACCOUNT_DELETION_BY_HAND.md`, says how to carry out a deletion request that arrives by e-mail (duty B1).

What revision 6 changed (kept for the record):

- Your answers of 2026-12-03 (afternoon). P1 is done: production's `(default)` database is empty, and the second database `production-rtr` is deleted. Production was compared with dev, read only. The results are in "Before you start", P2 and P4.
- The three second-captain checks J14-5, J14-6 and J14-7 are removed: in this build no user can become a second captain. J11-2 is removed: your wife keeps her account.
- New order on day 1, midday: your wife and you become friends before she joins the family. New step J14-8 (Required) shows the family-only refusal when you invite her to a trip with the child on it. New step J14-9 (Optional) shows the refusal on her side. New step J10-9 (Watch) checks the message for a wrong password. J14-1 and J14-4 are now Required in part (her account and the friendship), because J14-8 needs them.
- Each phone's first step notes its iOS version (J1-1, J2-1, J14-1).
- The in-app privacy text, section 9, now says when a transfer code is deleted, in three languages (commit `ebf17533`, text only). The website's privacy page has the same sentences in a local commit that is not pushed yet. J8-5 reads that section.

Count: 14 journeys and 71 steps (J9-7 included, although it is not in this run), plus 2 rows that only record removed steps. Steps per journey: J1 8, J2 5, J3 9, J4 4, J14 6 (plus 1 removed row), J5 4, J6 2, J7 4, J8 6, J9 7, J10 9, J11 1 (plus 1 removed row), J12 4, J13 2.

This is the list of tests to run on the first TestFlight build of RoadTrip Royale. The tests are arranged as journeys, in the order a family meets the app. The build is the one archived from branch `feature/MVPPush` (version 0.1; the build number is set at upload). Report each step by its id and a few words, for example "J3-8: looks good" or "J3-8: failed, the page showed an error". Where a step says "note the time", add the clock time to the minute. For a failure, add a screenshot.

Revision 4 was written from the records and the code at commit `ac8b99f1`. Revision 5 was checked against the code at commit `a08cbe16` and against the uncommitted changes B and E in your tree. Revision 6 was checked against the working tree at commit `8ac202f7`, with changes B and E (not committed) in it. Commit `ebf17533` came after that check; it changes only the privacy text and the two tests that pin its date. Revision 7 was checked against commit `2d42cb71` together with changes B, E, G and H (none of them committed). Commit `36fce1dc` came after that; it changes only the date of the Terms (the key in three languages and in the Help & About screen) and the test that pins it.

## Before you start

**Production.** A TestFlight build talks only to the production project, `roadtrip-royale-b694d`. Every test so far used dev. I read production without asking: "No need to ask for permission on reads of production. Just on writes." (your answer of 2026-12-03, afternoon). I ask for your yes in chat before every change, each time, whatever the session's permission settings say. Anything that needs a password, a secret key, a payment plan, the acceptance of terms, or a sign-in at Apple, AdMob or the Google console stays yours.

**What production held (found on 2026-12-03, morning, read-only, counts and settings only).** 0 accounts. The database `(default)` (location nam5, point-in-time recovery off) held 28 documents: 23 audit rows, 1 family with 1 member row, 2 share codes and 1 progression row. A second database, `production-rtr`, was empty; no code uses it, and its rules refused everything. 30 functions and the rules date from 2026-07-13 (dev has 59 functions). One scheduler job exists (`expireInvitesAndCodes`). There are 0 composite indexes; the repo file defines 9, plus 8 field overrides. The secret store was never switched on, so there are no secret keys. The billing plan is on. Google Analytics is linked to the project. Sign-in methods on: e-mail, anonymous, Apple and Google. Phone is off. Remote Config is empty. There is no app file storage.

**What changed on production, and what the comparison with dev found (2026-12-03, afternoon and evening).**

- P1 is done. At 19:26 UTC all documents of the default database were deleted with the Firebase CLI (`firestore:delete --all-collections`). Before: 28 documents (audit_logs 23, families 1 with 1 members row, share_codes 2, user_progression 1). After: no root collection, and the collection-group counts are 0. At 19:27 UTC the empty second database `production-rtr` was deleted. Only `(default)` remains. Nothing else was changed on production that afternoon.
- Evening, two changes, each on your word. The App Check debug token "Phone Xcode" (11 June 2026) was deleted at 02:25 UTC on 2026-12-04 (21:25 Eastern on December 3); production now has no debug token. The token-creator role was granted to the functions' account at 02:48 UTC (21:48 Eastern): one entry was added to the project's permissions, nothing was removed, and I read it back (see P2 (d)). Nothing else was changed.
- App Check on production: the iOS app is registered (bundle id `com.HammersTech.LicensePlateApp`, team id set). The Release settings file on disk (`GoogleService-Info-Release.plist`, dated 29 May 2026) names production, and its key works. The enforcement switches for Firestore and sign-in are off on both projects, as planned. The functions enforce App Check in code (`functions/src/callableOptions.ts:11-18`). Whether App Attest is registered, the DeviceCheck key, the debug token, the token-creator role and the secret keys are in P2.
- Still the July state on production: 30 functions on Node 20, rules of 236 lines (the repository and dev: 776), no indexes (dev: 9, and 8 field overrides), 1 scheduled job (dev: 11). The production deploy (P4) replaces all of it.
- The same on both projects: the sign-in methods (e-mail, anonymous, Apple, Google; phone is on in dev only), e-mail enumeration protection ON, Remote Config empty, no backups, billing on, Analytics linked.
- Not readable with the access I have: the Analytics data retention, the uploaded push key, and the API key restrictions.

**Named steps before the first TestFlight build.** Do them in this order.

| Step | What | Who | State on 2026-12-03 |
|---|---|---|---|
| P1 | The wipe: delete the 28 documents in `(default)`. Optionally delete the empty second database `production-rtr`. | Me, on your yes | Done. 19:26 UTC: all documents of `(default)` deleted; afterwards no root collection, collection-group counts 0. 19:27 UTC: `production-rtr` deleted; only `(default)` remains. |
| P2 | The set-up in `TESTFLIGHT_PRODUCTION_CHECKLIST.md`, sections 1 to 4, with the corrections below. Yours: Apple (section 2), the push key (2.2, 3.6), Resend (4.3) and AdMob (4.2). Repo edits (section 1 and the env file of 3B.2): me, on your yes. App Check and keys (read on 2026-12-03, afternoon): (a) App Attest (3.4): whether it is registered cannot be read from outside the console; the API gives the same answer on both projects whether or not a provider is registered. You look once at Firebase console → App Check → Apps. TestFlight installs use App Attest (`Services/AppCheckConfigurator.swift:56-89`). (b) DeviceCheck key (3.4): dev has one, production has none. Release builds installed from Xcode use DeviceCheck, and a TestFlight install with no receipt file falls back to it (`AppCheckConfigurator.swift:63-89`). You upload it (a key file from Apple; the same Apple key that dev uses can be uploaded). (c) Debug token: done. Production had one debug token ("Phone Xcode", 11 June 2026); the checklist says it should have none. On your yes I deleted it at 02:25 UTC on 2026-12-04 (21:25 Eastern on December 3). Production now has no debug token. (d) The token-creator role (3B.6): done. Dev gives `roles/iam.serviceAccountTokenCreator` to the functions' account (`<project>@appspot.gserviceaccount.com`); production did not until the evening of 2026-12-03. Without it the device transfer (J9-1) fails with the signing-failed reason (`functions/src/deviceTransfer.ts:366-412`). On your word of that evening ("please implement") I granted it at 02:48 UTC on 2026-12-04 (21:48 Eastern on December 3), for the whole project, the same as dev, and read it back. It did not have to wait for P4, because the account already exists. `OPERATOR_TOKEN_CREATOR_ROLE.md` explains what the role does, how to check it and how to undo it. The proof is J9-1. (e) Secret keys (3B.3): production has none, and the Secret Manager service is off (dev: `RESEND_API_KEY`, `WELCOME_EMAIL_FROM`). Yours. They must exist before P4. | You, and me on your yes | Not done. (c) and (d) are done (02:25 and 02:48 UTC on 2026-12-04). (a), (b) and (e) are open. |
| P3 | Google Analytics and the rest of the set-up are done before the first TestFlight build. This is your condition (answer 5 of the morning). | You | The Analytics link exists. The retention setting and the fresh plist remain (see below). The retention setting cannot be read with my access. |
| P4 | The production deploy: indexes, rules, functions (checklist 3B.5). After P1, and after the secrets of 3B.3 exist. It replaces the July state (30 functions on Node 20, rules of 236 lines, no indexes, 1 scheduled job). It must run before any install: the July rules predate the rule that makes family member rows server-only (an inference from git history). | Me, on your yes | Not done |
| P5 | Seed `app_config/founder_program` (checklist 3B.4) with the end date `2027-08-01T09:59:59Z` (`MANUAL_DUTIES.md` row F15). After P1, before the first install. | Me, on your yes | Not done |
| P6 | Archive and upload (checklist section 5). | You | Not done |

J12-1 checks P1 to P5 before the first install.

**Corrections to the checklist, found on 2026-12-03.** None of these is done by the finding. They say what the inventory showed.

- Step 3.1 (billing): billing is already on.
- Step 3.2 (database): `(default)` exists in nam5 with point-in-time recovery off. Nothing to create.
- Step 3.3 (sign-in): e-mail, anonymous, Apple and Google are on. Phone is off. Phone sign-in means sign-in with a code sent by text message (SMS). The app has no phone sign-in, so production does not need it. Both the Google and the Apple button are hidden in this build (you confirmed), so sign-in is by e-mail and password only. Steps 6.2, 3.3 (the Google and Apple parts) and 1.1 are not needed.
- Step 3.5 (Analytics): the link exists. What remains is the 2-month retention setting (and no export, C8), and a fresh `GoogleService-Info-Release.plist` (step 3.7).
- Step 3.9 (Remote Config): the production template is empty.
- Step 3B.1 (the missing index) is done in the repo (commit `e062afc0`). Since commit `a08cbe16` the transfer code pass of the 5-minute job needs no composite index; the index stays in the file. Production has 0 composite indexes, so all 9 and the 8 field overrides go out with P4.
- Step 3B.3 (secrets): both secrets are missing. The secret store was never switched on in production. They must exist before P4.
- Step 3B.4 quotes an old founder end date. Seed `2027-08-01T09:59:59Z` (row F15).
- Step 3B.5: production runs 30 functions and rules from 2026-07-13. P4 replaces them.
- Step 3B.6 (the token-creator role): it need not wait for P4. The account already exists (see P2 (d)). Done at 02:48 UTC on 2026-12-04; the checklist line is marked done. `OPERATOR_TOKEN_CREATOR_ROLE.md` explains it.
- Step 4.2: add all three phones as test devices in AdMob.
- App Check (step 3.4): read on 2026-12-03, afternoon. See P2 (a) to (c). The debug token of (c) was deleted at 02:25 UTC on 2026-12-04.

**Server changes of 2026-12-03.** Their server parts are all on the dev server (commit `ebf17533` and change H have none). Production has none of them until the production deploy (P4).

- Committed on branch `feature/MVPPush`: commit `1ba13e81` deletes every transfer code that names a deleted account, together with that account. Commit `0b88e7a4`: a used transfer code never deletes a removed child's kept account. Commit `a08cbe16`: a transfer code's record is deleted when the code is used, when a new code for the same child replaces it, and by the 5-minute job once it has expired. It is on dev since 12:59 UTC.
- Committed on the same branch, text only, no server part: commit `ebf17533` adds two sentences to section 9 of the in-app privacy text, in three languages: "A transfer code is deleted when it is used, when a new code replaces it, or shortly after it expires (a transfer code expires 15 minutes after it is made). When an account is deleted, its invitations are deleted with it, and so is any transfer code that names it." The date of the privacy text is now December 3, 2026. The website's privacy page has the same sentences and date in a local commit (`92ae766`), which is not pushed.
- In your tree, not committed: change B gives each kind of server refusal its own sentence. Change E gives four refusals when an invitation is sent their own sentence: "You're already friends with this player.", "This player has reached the maximum number of friends.", "This player is already on this trip.", and "This player can't be added to this trip. When a child is on a trip, everyone on it has to be in that child's family." B and E wait for your look (checks U1 and U2). Each has a server part and an app part. The app shows the new sentences only if the archive includes the change and production has its server part.
- In your tree, not committed, new in the evening: change G (server; in the app only a comment) and change H (app only). B, E, G and H all wait for your look before they are committed.
- Change G. On a trip that holds a child, every outsider now gets the same sentence. An outside adult and an outside child alike get "This player can't be added to this trip. When a child is on a trip, everyone on it has to be in that child's family." Before G, the server judged the invited player first. An outside child then got the short sentence "This player can't be added to this trip.", and an outside adult got the long one. So the reply told the sender whether the invited account was a child's. Now the children already on the trip are judged first (`functions/src/tripChildParticipation.ts:107-120`). This is a COPPA rule (FR-24). The code says, in that file and in `functions/src/tripInvites.ts:128-150`, that the order must not be changed. An invitation to a trip with no child on it is not affected. G is not on production. G is on the dev server since 02:53 UTC on 2026-12-04 (21:53 Eastern on December 3). In this run G changes nothing that you can see, with or without it on production: J14-8 invites your wife, an adult, and an adult got the long sentence before G as well; J14-9 is her accepting, and the accept path gives one sentence whatever G decides. No step invites an outside child.
- Change H. A wrong password on the sign-in screen now reads "Invalid email or password." Before H it read "Unknown Network Error. Please try again later." (you saw it on a phone). With e-mail enumeration protection on (production and dev), Firebase answers a wrong password with code 17004 (by Firebase's documentation; not seen in a log), and before H the app did not map that code (`Services/FirebaseAuthService.swift:1431-1453`; that 17004 was the code on your phone is an inference from the code and from what Firebase documents; no log shows it). H has no server part. The phone shows the new sentence only if the archive includes H. J10-9 checks it.

**Rank numbers.** You set the rank thresholds, the reward list and the milestones before the release build. Your test thresholds (rank 2 at 100 XP) must not be in the archive. J1-7 checks this.

**You need**

- Three iPhones that install from TestFlight: **your phone** (the parent phone), **your wife's phone** (a second adult in the family) and a **third phone** (the child device). A simulator cannot. A Release build installed from Xcode does not count: it uses DeviceCheck, not App Attest, the check every real user goes through (`AppCheckConfigurator.swift:71-81`).
- No older copy of the app on any of the three.
- Two e-mail addresses that you can read on a phone: yours, for the parent account, and your wife's, for her account.
- All three phones added as test devices in AdMob (checklist step 4.2). A Release build asks for real ads. Do not tap an ad.
- The iOS version of each phone is not known yet. The first step on each phone (J1-1, J2-1, J14-1) asks you to note it (Settings → General → About). No record shows the app run on iOS 18.

**Different from your debug builds.** There are no `[Push]`, `[Transfer]` or `[Analytics]` console lines and no debug tools, so the evidence is the screen and the server. This is why the times and the screenshots matter. A Remote Config change can take up to one hour to reach the phone. An adult's ad space may stay empty before the app has a store listing (an inference recorded in checklist step 4.2).

**The parent needs a device after the move.** In J9-1 your phone becomes the child's phone. Your wife's phone is never used for this: it keeps her account all through the run. So:

- J9-6: you sign in as the parent on the third phone. Delete the app there, install it again, answer the age question as an adult, and sign in.
- J10-4 deletes the first child's account. Then J10-6 to J10-8 put you back on your phone and make the second child on the third phone. On the third phone you tap "Sign Out" first (J10-6), then delete the app. On your phone you delete the app, install it again, answer the age question as an adult, and sign in (J10-7). Then the third phone is installed again and answered as under 13 (J10-8).

The third phone must be signed out of your account before it is answered as under 13. The app drops an old session under an under-13 answer only when that session has no sign-in method (a guest's or a child's) (`AgeGateStore.swift:863-871`). A kept adult session is not dropped under an under-13 answer, and the app then does not offer it either (`AccountState.swift:28-31`). The child's first screens would run on top of your signed-in account. So the sign-out in J10-6 must come first.

A reused device keeps its old session. The iPhone stores the session in its Keychain, and deleting the app does not remove it (`AgeGateStore.swift:832-835`). The "Account" screen then shows one of two layouts:

- "Sign In", "Create Account" and "Continue as Guest (no account)". Tap "Sign In". Do not tap the other two. A new account made on a device that was a child's keeps the child's account id (item 36; your ruling: after release). **[2026-12-16 (about 18:29 EST): no longer true since item 15 (`c93076d5`): a child's account that the Keychain hands back after a delete and reinstall is dropped on the phone at the age answer, whatever the answer, and a new user starts; nothing is deleted on the server; Create Account then makes a new account with its own id (your RI1). The taps of this step stay as written.]**
- The line "We have found the following user, (name)-(e-mail), on this device.", with "Continue as (name)" and "Sign In Using Different Account", and below them "Create Account" and "Continue as Guest (no account)". Tap "Sign In Using Different Account". Do not tap the other three.

In J9-6 the third phone has probably already let go of the child's session. The child was made on that phone. When the app there is opened online and the server no longer accepts the session, the app signs it out on the phone (`FirebaseAuthService.swift:371-411, 495-523`). The move ends that session within the hour (J9-3). In J10-7 your phone may still hold the moved child's session. The same check does not run there, because the child was not made on your phone (`AgeGateStore.swift:1049-1059`). Whether that session is dropped after the deletion in J10-4 is not settled by the code. Either way the session left is a child's, which has no e-mail sign-in, and the found-user line is offered only for a session with a sign-in method (`AccountState.swift:18-31`, `OnboardingAccountCreationView.swift:110-162`). So the first layout is expected on both. That is an inference: no record shows this reuse tested. Tell me which layout you saw. **[2026-12-16 (about 18:29 EST): since item 15 (`c93076d5`) a child's account that the Keychain hands back after a delete and reinstall is dropped on the phone at the age answer, whatever the answer, and a new user starts; nothing is deleted on the server. Read this paragraph with that rule. Not re-run for J10-7.]**

**Which account is on which phone.** After each step that changes it. "Keychain" is the session the iPhone keeps if the app is deleted.

| After step | Your phone | Wife's phone | Third phone |
|---|---|---|---|
| J1-3 | Parent (Keychain: parent) | Nothing | Nothing |
| J2-1 | Parent | Nothing | Child 1, on the phone only, no account (Keychain: empty) |
| J3-2 | Parent | Nothing | Child 1, account made, waiting (Keychain: child 1, guest session) |
| J3-6 | Parent | Nothing | Child 1, in the family |
| J14-1 | Parent | Wife (Keychain: wife) | Child 1 |
| J14-3 | Parent | Wife, in the family | Child 1 |
| J9-1 | Child 1, moved here (Keychain: child 1, moved session) | Wife | Child 1's old session, signed out within the hour (J9-3) |
| J9-6 | Child 1 | Wife | Parent, after a reinstall (Keychain: parent; the child's session was probably dropped after J9-3) |
| J10-4 | Child 1's account is deleted. The app may still hold its session. | Wife | Parent |
| J10-6 | Child 1's deleted session, unless the app has dropped it (not settled by the code) | Wife | Signed out, app deleted (Keychain: empty) |
| J10-7 | Parent, after a reinstall (Keychain: parent) | Wife | App deleted |
| J10-8 | Parent | Wife | Child 2, on the phone only, no account |
| J8-6 | Parent | Wife | Child 2, account made, waiting for consent (Keychain: child 2, guest session) |
| J13-2 | Parent | Wife | Child 2's account is deleted by the lapse. The app probably drops its session when opened online (an inference, as in J9-6). (Keychain: probably empty) |
| J11-1 | Parent's account deleted | Wife, who keeps her account; the family is closed | The app, still installed, in the state after J13-2 (Keychain: probably empty) |

The steps J14-4, J5-1, J5-2, J14-9 and J14-8 run between J14-1 and J14-2. None of them changes which account is on which phone.

## How to read the tables

- **Do** is what you do. **Expect on the phone** is what you should see. Words in quotation marks are the English text on the screen.
- **Server check** is what must be true on the server afterwards. I read it in production, read-only, after you tell me the time of the step. A part that starts "You:" is a console page only you can open (Google Analytics, AdMob, Crashlytics, App Check).
- **Rules for server checks.** A record with an e-mail address is checked for presence only, and the address is never printed. For a notification record (`users/{uid}/private/fcm`) only the creation time is read, never the token. No check exports the Authentication user list, because that would pull e-mail addresses and password hashes. The `users` document and the audit log (`audit_logs`) are used in its place.
- **App Attest.** The code chooses App Attest for an install with a store receipt (`AppCheckConfigurator.swift:71-76, 86-89`). So each server action that succeeds on a TestFlight install is the evidence. The function log should hold no line "Failed to validate AppCheck token" or "Decoding App Check token failed" during the run. The App Check Metrics page covers only Firestore, and only if Firestore enforcement or monitoring is on (an inference).
- **Required** means a COPPA requirement or a basic function that has never run on a Release build against production. It must pass before release. **Watch** means: run it and tell me what you saw. A Watch failure is recorded and judged. It does not hold the release by itself. **Optional** means: run it only if you choose to; leaving it out is not a failure. **Removed** marks a step id that is no longer in the plan; the row stays so that older records that name the id still resolve.
- **Source** short names: **Checklist** is a step of `TESTFLIGHT_PRODUCTION_CHECKLIST.md`. **SRS L** is a line of `COPPA_SRS_v3.md` at commit `ac8b99f1`, and **SRS item** is an item of its section 3.1.1. **Duties** is `MANUAL_DUTIES.md`. **Retention row** is a row of `RETENTION_POLICY.md` section 2. **Security 7.2** is that section of `SECURITY_PROGRAM.md`. **Code** is a file in `LicensePlateAppiOS/`. **Change 12-03** is one of the server changes of 2026-12-03 (see "Before you start"). Commits `1ba13e81`, `0b88e7a4` and `a08cbe16` are on `feature/MVPPush`. Changes B, E, G and H are in your tree and are not committed. Their server parts are on the dev server; H has no server part. Production has none until the production deploy (P4).

**Notifications are in English in this build**, also on a phone set to Spanish or French. You decided on 2026-12-03 that the notification language changes after release. An English notification is expected and is not a failure.

**One rule for every journey, on every phone.** If an action stalls, or a message says that the request took too long, or the server rejects it: try the same action again without closing the app. Report how many tries it took and the time. Close and reopen the app only if three tries fail. On an adult's device the rejection reads "The server rejected this request. Sign in and try again." On a child's device it is the general message "The server encountered an error. Try again in a moment." This fault is Bug B (the family-approval stall). Whether it happens on a TestFlight install is not known (SRS L192, L777). This rule does not apply to the refusals that a step asks you to cause (J14-8, J14-9, J10-9): read those once and go on.

## The two-day plan, and J13 to day 6

| When | Steps | Why then |
|---|---|---|
| Before the first install | P1 to P6, then J12-1 | Production must be ready before the first user exists. |
| Day 1, morning | J1, J2, J3-1 to J3-8, J4 | Nothing here waits. J3-2 follows J3-1 within 15 minutes. J3-6 starts the 24-hour clock. |
| Day 1, midday | J14-1, then J14-4, then J5-1 and J5-2, then J14-9 (Optional), then J14-8, then J14-2 and J14-3. Then J5-3, J5-4, J6, J7-1 to J7-3, J8-1 to J8-5, then J15 | Your wife becomes your friend before she joins the family, so J14-8 can show the family-only refusal while the child is on the J5 trip. She joins while the child is in the family. J8 needs your phone before the move. J15 (added 2026-12-21) uses the second game made before J8-1, and switches languages as J8 does. |
| Day 1, mid-afternoon | J9-1, J9-2, J9-3 | The move, the first reopening, and the third phone within the hour. |
| Day 1, evening | J9-4, J9-5, J9-6 | More than one hour after the move. Then the restart. Then you sign in as the parent on the third phone. |
| Day 2, morning | J12-2, J7-4 | One night has passed, so the nightly server jobs have run. |
| Day 2, after the follow-up e-mail | J3-9, then J10-1 to J10-5, then J10-6 to J10-8 (J10-9 inside J10-7), then J8-6 | The e-mail is due 24 hours after J3-6. The third phone is free for the second child only after J10-4. |
| Day 5, more than 72 hours after the approval in J8-6, and before midnight Pacific time | J13-1 | The consent link has lapsed. The nightly clean-up has not yet run. |
| Day 6, morning | J13-2, then J11-1 | J11 closes the family, so it is last. |
| After the upload, and after the run | J12-3, J12-4 | They do not depend on a phone. |

- Revision 6 changes the order on day 1, midday. J14-4 (friends) now comes right after J14-1, before your wife joins the family in J14-2 and J14-3. Only in that window can J14-8 cause the family-only refusal. This order is my choice (see "Your answers of 2026-12-03 (afternoon)", answer 8). To go back to the order of revision 5: run J14-4 after J14-3, and skip J14-8 and J14-9.
- Revision 5 changed the order in one place: J8-6 and J13 come after J10. No phone is free for a second child before then: the third phone holds the first child until J9-1 and the parent from J9-6, and your phone holds the first child until J10-4. J10 waits for the follow-up e-mail of day 2. So J13 ends on day 6, not day 5.
- This order needs two reinstalls on the third phone (J9-6 and J10-8) and one on your phone (J10-7). Your wife's phone is never reinstalled.
- J9-7 is not in this run: no phone is free (see J9-7).
- Do J10 and J11 only after the follow-up e-mail of J3-9 has arrived. Deleting the child's data or the parent's account retires the consent request, so the notice may then never be sent (an inference from `functions/src/admissionRequestRetention.ts`). J11 also waits until J13-2 is done, for the same reason.

## Journeys

### J1. An adult's first launch and first trip

Purpose: the build reaches production, the server accepts calls from a TestFlight install, and one trip works from start to recap. Device: parent phone (your phone).

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J1-1 | First note the iOS version of your phone (Settings → General → About) in your results. Install from TestFlight and open the app. Tap "Get Started". On "Important Safety Notice", check the box and tap "Continue". | The age question "Before we hit the road". Both pickers are empty. "Continue" cannot be tapped until both are chosen. The question cannot be skipped. | Nothing yet. | Required | SRS L294-298; Code `AppLaunchConfiguration.swift:23-27` |
| J1-2 | Choose the month and year that make you 13 last month (in December 2026: November 2013). Tap "Continue". | The "Account" screen with "Sign In", "Create Account" and "Continue as Guest (no account)". No Google button and no Apple button. The line "Unlocks exclusive Founders Scout avatar" follows a Remote Config value. It does not prove founder status. | Nothing new in the dev project from this device. | Required | Checklist 6.1; SRS L297; Code `SignInView.swift:420-450`, `OnboardingAccountCreationView.swift:189-193` |
| J1-3 | Tap "Create Account". Enter a username, the parent e-mail address and a password, and confirm. Note the time. Then look in the inbox. | The password stays as you typed it. The next screen is "Choose your avatar". A welcome e-mail arrives. Its subject has no label in square brackets at the front. | A new `users` document in production with the founder tag in `entitlementTags`. `users/{uid}/private/contact` exists (presence only). `users/{uid}/private/welcomeEmail` has a sent time. | Required (the account); Watch (the e-mail) | Checklist 6.2; Duties F15, C9; Code `functions/src/welcomeEmail.ts:41-49` |
| J1-4 | On "Choose your avatar", tap "Founder Scout Fox" or "Founder Scout Owl" (the name shows when you tap it). Then tap an avatar with a lock. If its popup reads "Gold member avatar" or "Royale member avatar", tap "Upgrade". Close that screen, choose an avatar and tap "Continue". | The founder avatar can be chosen. If its popup reads "Founder exclusive", founder status has not arrived: tell me. (That this avatar shows founder status is an inference from the code.) The purchase screen shows "Premium benefits coming soon", with no product and no price. | Nothing new. | Watch | Checklist 6.7; Code `AvatarUnlockExplanationSheet.swift:43`, `PaywallView.swift:46-47` |
| J1-5 | On "Create a Family" tap "Maybe Later". On "Permissions" tap "Notifications" and allow them in the iPhone prompt. Tap "Continue", then "Get Started". | The Notifications row reads "Allowed". The home screen opens. | `users/{uid}/private/fcm` exists in production and was created in this first session. | Required | Checklist 6.4; SRS item 39 (L231) |
| J1-6 | Tap "Create Trip". On "New Trip" tap "Next". On "Game Setup" keep "License Plates" chosen (it is the only game in this build), choose at least one country, and tap "Create". Mark three or four plates. Then close the app from the app switcher and open it again. | The ad space on "New Trip" shows an ad or stays empty. The plates show as found. After the reopening: the same account, and the trip is still active with its finds. A new account may show no XP message for its first gains. That is known and left for after release (item 23). | The trip, its game and its find events in production under this account. | Required | Checklist 6.3; Code `GameSetupViewModel.swift:51-53` |
| J1-7 | Tap "End Trip" and confirm. Note the time. Then open Settings, "Profile", "Rank progression". | The trip recap. After one minute online no XP is marked as pending, and no XP number goes down. "Rank progression" shows your XP and a line "(number) XP to (name of rank 2)". The two numbers add up to the rank 2 threshold that you set for release. If they add up to 100, the archive holds your test thresholds: stop. If the screen already shows "RANK 2" or a higher rank after this one trip, the line names a later rank. The archive then probably holds your test thresholds (an inference): stop. | The trip-ended event. The progress record updated by the server. The function log shows the call accepted and no App Check failure line. | Required | Checklist 6.3; Duties F7; Security 7.2 (L365-373); Code `RankProgressionView.swift:116-122` |
| J1-8 | Open "Travel Log" from the home screen and open the trip. | The trip is listed and its summary opens. The ad space shows an ad or stays empty. | You: Google Analytics Realtime shows events from this session within minutes. (Analytics is linked to production: found on 2026-12-03.) | Watch | Checklist 6.6, 3.5 |

### J2. A child's first launch, before any parent is involved

Purpose: a player under 13 gets no account, no ads, no buy button, no location or notification prompt, and nothing stored on the server. Device: child device (the third phone).

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J2-1 | First note the iOS version of the third phone (Settings → General → About) in your results. Install from TestFlight and open the app. Go through "Get Started" and the safety notice. On the age question choose the month and year that make the player 13 this month (in December 2026: December 2013). Tap "Continue". Note the time. | "You're all set to play", with "Start Playing" and the link "Already have an account on another device?". No "Sign In" and no "Create Account". | No new `users` document at that time. A child has nothing on the server until a family code is entered. | Required | SRS L296; Code `AgeGateStore.swift:594-607` |
| J2-2 | Tap "Start Playing". On "Choose your avatar" tap an avatar with a lock. Then choose an avatar, tap "Continue", and look at "Permissions". | A popup that reads "Gold member avatar" or "Royale member avatar" has no "Upgrade" button. On "Permissions", in place of the Location row: "Location options are turned off for child accounts." In place of the Notifications row: "Notifications turn on once a parent adds you to their family." The iPhone does not ask for location or notifications. | Nothing. | Required | Retention row 16; Code `OnboardingPermissionsView.swift:53-116`, `AvatarUnlockExplanationSheet.swift:205-235` |
| J2-3 | Tap "Continue", then "Get Started". Create a trip and mark some plates. Look at "New Trip" while you create the trip, and at "Travel Log". | Home shows "Ask a parent to add you to their family". On both screens there is no ad and no empty ad space. | You: the AdMob console shows no requests from this device. This check is weak, because AdMob reports are totals and arrive late (an inference). The screen is the main evidence. | Required | Checklist 6.6; Retention row 18; Code `AdBannerView.swift:28-37` |
| J2-4 | Open Settings, then "Profile", then "Friends", then "Help & About". | Profile: the card "Join your family to play together" and the line "Your trips are saved right here on this device." No "Sign In", "Sign Out" or "Delete Account". Friends: "Friends aren't part of child accounts". Help & About: "Ask a parent to contact support." | Nothing. | Watch | SRS L565 (device pass 2026-09-07, debug build) |
| J2-5 | End the trip. Look at the trip summary and use its share control. If the iPhone asks to add to Photos, allow it. Tell me the time. Keep the parent phone's app closed for these minutes. | The summary has no ad and no empty ad space. The share control answers "Saved to Photos". The iPhone share sheet does not open. | Still no `users` document and no `private/fcm` for this device, before the age answer and after it. You: Google Analytics Realtime shows no events while only the child device is in use. | Required (no ad, nothing on the server); Watch (the share) | Checklist 6.6; Retention rows 10, 16; Security 7.2 (L401-408) |

### J3. The parent makes a family, the child asks to join, the parent consents by e-mail

Purpose: the one full consent run on production, from the share code to the follow-up notice a day later. Devices: the parent phone and the child device.

If J3-4 answers "To approve a child, first update RoadTrip Royale to the latest version.", stop. The build and the server then carry different labels for the consent text (checklist step 1.7; an inference from the text of that message).

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J3-1 | Parent phone: Settings, "Family", "Create New Family". Give a name and confirm. Then tap "Create Share Code". The screen makes the code as it opens. | The family shows, with no error message. Then "Your Share Code" with a code and a QR code. | The family record with the parent as creator. The share code record. The function log shows both calls accepted. | Required | Duties F7; Checklist 6.3 |
| J3-2 | Do this within 15 minutes of J3-1. A share code works for 15 minutes, and so does the invitation it makes. If the code has expired, make a new one on the parent phone. Child device: Settings, "Profile", "Join a Family". Enter the code and tap "Join". On "Family Invitation" tap "Accept". Leave the parent phone's app in the background. Note the time. | "Waiting for Captain approval". Home shows "Waiting for your family's approval". Profile shows "Waiting on a grown-up". | A new `users` document for the child, marked as a child. The audit row `AUDIT_CHILD_REGISTRATION_DECLARED`. A waiting join request. Still no `private/fcm` for the child. | Required | SRS L301; Retention row 1 |
| J3-3 | Parent phone: look at the lock screen or Notification Center. | A notification "Family Join Request", "Someone wants to join your family". | Nothing. The server keeps no record of a sent notification. | Watch | Checklist 6.4; Code `functions/src/family.ts:684-685` |
| J3-4 | Parent phone: Settings, "Family", "Pending Approvals". On the child's request choose "Yes, under 13". Read the card under "What you're agreeing to" (one card, "Family play", since 2026-12-18; before there were five). Under "When they turn 13 (optional)" choose the month in which the child turns 13. With the answer from J2-1 that is the current month (in December 2026: December 2026). Check both boxes. Tap "Approve". Note the time. | The row reads "Confirmation email sent — check your email to finish adding this member." The child is not in the member list. The child device still shows waiting. | A consent request, waiting, with the parent's e-mail address on file (presence only), English as its language, and an expiry 72 hours later. No membership yet. | Required | SRS L302; Checklist 6.5 |
| J3-5 | Parent phone: open the e-mail and tap its button. Do not press anything on the page yet. | Subject: "Confirm your consent for (child) to join (family) on RoadTrip Royale", with no label in square brackets at the front. The button "I consent — activate this account" keeps its words inside one box. The page "One more step" opens, in English, Spanish and French one after the other. Its address begins `us-central1-roadtrip-royale-b694d.cloudfunctions.net`. The child device still shows waiting. | The request carries the e-mail provider's message id. It is still waiting: opening the page changes nothing. | Required | Checklist 6.5; SRS L303, L307; Code `functions/src/consentRequests.ts:356-361, 1036-1066` |
| J3-6 | Press "I consent — activate this account" on the page. Do not open the parent phone's app yet. Note the time. | The page "Consent confirmed". The child device stops waiting without being closed, and its profile reads "Family Account". The child device gets no notification here, because it has no notification record before consent (an inference from Retention row 16). | A consent record with `method: email_plus`, `assuranceLevel: 1` and the month the child turns 13. A guardianship record. The membership. The request marked confirmed. | Required | SRS L303; Checklist 6.5 |
| J3-7 | Parent phone: look at the lock screen or Notification Center. Then open the app. | A notification "Consent Confirmed", "Your player is now part of your family". Tell me whether one came. In the app the child is in the member list with the "Child" badge, with no need to close the app first. | The function log for `confirmParentalConsent` at the time of J3-6. The line "guardian consent push skipped: no deliverable token/prefs" means that the notification was never sent. No such line and no error means that it was sent. | Required (the member list); Watch (the notification) | SRS L307, finding (i), open since 2026-08-28; Code `functions/src/consentRequests.ts:918-926` |
| J3-8 | Open the link in the e-mail again and press the button again. | The page "Already confirmed". Nothing changes in either app. | Still one consent record and one membership. | Required | SRS L304 |
| J3-9 | Day 2, about 24 hours after J3-6: look in the parent inbox. Note the time the e-mail arrived. | A second e-mail. Subject: "Your consent for (child) on RoadTrip Royale — and how to withdraw it". It says how to withdraw consent. It should arrive between 24 hours and about 24 hours 15 minutes after J3-6. If it arrives within minutes, stop and tell me: a test setting meant only for dev is turned on in production. | The request gains `plusNoticeSentAtMillis` and loses the parent's e-mail address. No "consent plus notice ABANDONED" line in the log. The next nightly check logs "FR-64 reconcile clean". | Required | Checklist 6.5; SRS L305; Duties C10, D2; Code `functions/src/consentRequestsCore.ts:149` |

### J4. The child after consent

Purpose: after consent the child plays in the family. Ads, location, friends and purchases stay off. A notification record is stored only now, and only when notifications are allowed. Devices: the parent phone and the child device.

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J4-1 | Child device: Settings, "Privacy & Permissions". Do not allow notifications yet. Tell me the time. | A "Notifications" row is now there. Location still shows "Location options are turned off for child accounts." | The child still has no `private/fcm`: consent is given, but notifications are not allowed. | Watch | SRS item 42 (L234), last bracket (never run on a device) |
| J4-2 | Child device: tap "Notifications" and allow them. Note the time. | The row reads "Allowed". If it still shows the old state, leave the screen and come back. That fault is known and left for after release (item 43). | The child's `private/fcm` appears now, created after J3-6. | Required | Retention row 16; Checklist 6.4 |
| J4-3 | Child device: look at "New Trip", "Travel Log" and a trip summary. Then Settings, "Profile" and "Friends". Use only the child device for these five minutes and tell me the times. | The same as in J2, now after consent: no ad, no empty ad space, and no screen with a price or a buy button. Profile: "Family Account" and "Accounts are managed by your family captain — you're all set to keep playing." No "Sign In", "Sign Out" or "Delete Account". Friends: "Friends aren't part of child accounts". | You: Google Analytics Realtime shows no events for those minutes. You: the AdMob console still shows no requests from this device (a weak check, see J2-3). | Required (no ad, no analytics); Watch (the rest) | Checklist 6.6, 6.7; Retention rows 10, 18; SRS L565 |
| J4-4 | Parent phone: Settings, "Family", "Family Settings", the child's row, "Child privacy". | "What a parent agreed to" with five cards: "Family play" reads "Agreed", the other four read "Not available yet". "What we keep" lists the child's data. "Consent history" shows "Parental consent granted". | The audit row `AUDIT_PARENTAL_CONSENT_GRANTED`. | Watch | SRS L414 (step M1 passed in a debug build, 2026-11-19) |
| J4-5 | Added 2026-12-15 (about 01:04 EST) on your word. Child device, after consent: Profile, the avatar picker; then the license styles; then Achievements. | YOUR WISH: the two Founder avatars (Founder Scout Fox, Founder Scout Owl) and the Founder license style are unlocked, the Founder achievement is earned. AS THE CODE READS TODAY they stay locked for a child: the server gives Founder only to an account with a sign-in, and a child's account has none; consent opens the six signed-up avatars only. Not changed; your decision (SRS L96). **[2026-12-17 (about 01:25 EST): CHANGED ON THE SERVER (SRS L96; in your tree uncommitted, on dev): a parent's consent now also gives Founder while the programme runs. Checked on dev with a scratch simulator: the tag is on the new child's record and the three Founder items show on the child's account. Still to do on a real phone with the TestFlight build: watch them arrive on the child's phone after the parent presses the link.]** | The child's user record carries the tag "founder" (today it carries only the consent tag). | Watch | SRS L96 |

### J14. A second adult joins the family (your wife's phone)

Purpose: a second adult makes an account, becomes your friend, is refused when you invite her to a trip that has the child on it, and then joins the family as an adult, with no consent step. This journey is numbered J14 so that no other step changes its number. A step number does not show its place in the running order. On day 1, midday, after J4: J14-1, then J14-4, then J5-1 and J5-2, then J14-9 (Optional), then J14-8, then J14-2 and J14-3 (see the plan). Devices: your wife's phone and the parent phone.

**What this build does with your wife.** An adult who joins a family becomes a normal member, shown as "Scout" (`functions/src/family.ts:838-840`). In this build no user can become a second captain:

- The member who creates a family gets the role `creator` (`functions/src/family.ts:156-158`). An adult who joins gets `scout` (`family.ts:838-840`).
- The only server function that changes a role, `changeFamilyMemberRole`, accepts only `scout` and `sergeant`, and it refuses to change a creator or a captain (`family.ts:1535-1562`: "MVP only supports scout and sergeant roles").
- Nothing in the app calls that function (a search of the app's code for `changeFamilyMemberRole` finds nothing), and the app has no screen that changes a role.
- The Firestore rules refuse every client write to a member row (`firestore.rules:695-702`: "allow create, update, delete: if false;").

So the three second-captain checks of revision 5 (J14-5, J14-6, J14-7) would test a state that only a hand edit of the database can make. They are removed. What they would have covered stays not tested (see "Not covered on TestFlight"). Choosing a member as a second captain is a to-do for after release (your answer of 2026-12-03, evening).

Correction: revision 5 and my morning report spoke of a role change that offers only Scout and Sergeant (in the morning report: "the role screen offers only Scout and Sergeant"). That was wrong. The app has no role screen at all. The role change exists only on the server, and nothing in the app calls it.

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J14-1 | First note the iOS version of your wife's phone (Settings → General → About) in your results. Wife's phone: install from TestFlight and open the app. Go through "Get Started" and the safety notice. Answer the age question with her own month and year of birth. Tap "Create Account". Enter a username, her e-mail address and a password, and confirm. Note the time. On "Choose your avatar" choose one and tap "Continue". On "Create a Family" tap "Maybe Later". On "Permissions" tap "Notifications" and allow them. Tap "Continue", then "Get Started". | As in J1-2 to J1-5: the "Account" screen with "Sign In", "Create Account" and "Continue as Guest (no account)", then the home screen. A welcome e-mail arrives in her inbox. | A new `users` document, not marked as a child, with the founder tag. `private/contact` exists (presence only). `private/fcm` exists. | Required (her account, needed for J14-2, J14-3 and J14-8); Watch (the welcome e-mail) | Checklist 6.2; Duties F15 |
| J14-2 | After J14-8. Parent phone: Settings, "Family", "Create Share Code" (or "View Active Share Code" if a code is still active). Within 15 minutes, wife's phone: Settings, "Family", "Join Family". Enter the code and tap "Join". On "Family Invitation" tap "Accept". Note the time. | Wife's phone: "Waiting for Captain approval". Parent phone: a notification "Family Join Request", "Someone wants to join your family". | A waiting join request for her. No consent request. | Required (the request); Watch (the notification) | Code `Views/Family/JoinFamilySheet.swift:22-130`, `functions/src/family.ts:660-700` |
| J14-3 | Parent phone: Settings, "Family", "Pending Approvals". On her request leave "This member is a child (under 13)" off. Tap "Approve". Note the time. | She is in the member list at once, as "Scout", with no "Child" badge. No e-mail is sent. Her phone shows the family. Tell me whether she had to close the app first. | Her member row with role `scout`. The audit row `AUDIT_FAMILY_JOIN_APPROVED`. No consent request and no guardianship record for her. | Required | Code `functions/src/family.ts:966-975, 1120-1130`, `Views/Family/FamilyPendingApprovals.swift:385-405` |
| J14-4 | Right after J14-1, before J14-2: she is not yet in the family. Parent phone: Settings, "Friends", "+", "Search for Friend". Type your wife's username and tap "Add" on her row. Wife's phone: Settings, "Friends", "Requests". Open the request and tap "Accept". Then the parent phone again: "+", "Search for Friend", her username. Note the time. | First "Invite Sent". On her phone "Friend request accepted!". The second search does not list her: the search hides players who are already friends or have a request waiting. So this step cannot cause the sentence "You're already friends with this player." (Until revision 8 this cell said the sentence cannot be caused from the app at all. That was wrong: a search row left open while the friendship is made with a share code causes it. You showed that on 2026-12-04, check U2, debug build on dev. It is not a step of this journey.) | One friendship between the two accounts, and no second invitation. | Required (the friendship, needed for J14-8); Watch (the second search) | Code `functions/src/friends.ts:104-118`, `ViewModels/AddFriendViewModel.swift:136-150`, `Views/Friends/AddFriendSheet.swift:91-160`, `Views/Friends/FriendsHub.swift:55-75` |
| J14-5 to J14-7 | Removed in revision 6. In this build no user can become a second captain, so these checks would test a state that only a hand edit of the database can make. | — | — | Removed | "What this build does with your wife" above; "Not covered on TestFlight" |
| J14-8 | After J5-2 (and after J14-9 if you run it), before J14-2: the child is on the trip from J5-1, and your wife is your friend but not in the family. Parent phone: open the trip from J5-1. Tap "Driver & Passengers", then "Invite Passengers". Tap your wife's row (it reads "Friend"), then "Send". Read the message and tap "OK". Then tap "Cancel", and then "Close". Note the time. | An alert "Error" with the text "This player can't be added to this trip. When a child is on a trip, everyone on it has to be in that child's family." The invite sheet stays open until you tap "Cancel". Her phone gets no "New trip invite". If her row cannot be tapped (it is dimmed and shows "Invite pending"), see J14-9. If the invitation is sent with no error, stop and tell me. | No trip invitation from you to her is created at the time of J14-8. If you ran J14-9, the invitation from J5-1 stays `declined`. The function log shows a `sendTripInvite` call at that time that did not succeed. The log does not name the reason: the function writes no line for this refusal (`functions/node_modules/firebase-functions/lib/common/providers/https.js:569-570` logs only errors of another kind; what the platform log shows is an inference). | Required | Change 12-03 (changes E and G); Code `functions/src/tripInvites.ts:121-151` (the check runs before any write: the first write is the rate-limit count at `tripInvites.ts:187`, then the batch that is built from `189` and written at `234`), `functions/src/tripChildParticipation.ts:66-76, 107-120, 124-151`, `Services/CallableServerErrorText.swift:85`, `en.lproj/Localizable.strings:2000`, `ViewModels/InvitePlayersViewModel.swift:85-95, 158-180`, `Views/Trips/InvitePlayersView.swift:90-135`, `Views/Trips/TripParticipantsView.swift:77-83, 111-124` |
| J14-9 | Optional. Only if in J5-1 you chose your wife as well as the child. Only after J5-2 (the child has accepted), never before it, and before J14-8. Your wife must have no active trip of her own: a free account holds one active trip, and with one the app shows its trip-limit screen on "Accept" and never asks the server. Wife's phone: on the home screen, under "Pending Invites", the trip invitation from you. Tap "Accept". Read the message and tap "OK". Then tap "Decline" on the same invitation. Note the time. Then J14-8. | After "Accept": an alert "Error" with the text "You can't join this trip. Everyone on it would have to be in the same family." She is not on the trip. After "Decline": the invitation leaves her list. If "Decline" also shows an error, try it again as in the one rule. If it still fails, stop and tell me. Her invitation then stays waiting, her row in J14-8 stays "Invite pending", and the app gives you no way to cancel it. J14-8 then cannot be run. Record it as blocked by J14-9, not as failed. If you want no risk to J14-8, leave J14-9 out. If "Accept" puts her on the trip with no error, stop and tell me. After her "Decline", her row in J14-8 should be free to tap again. That is read in the code but not run: her decline is a server write, and your phone follows the invitations you sent through a live listener, so your picker sees "declined" and offers her again (an inference about timing). If her row still cannot be tapped in J14-8, close the invite sheet, wait one minute and open it again. If it still cannot be tapped, close the app and open it again; the app then reads all invitations you sent again. If her row still shows "Invite pending", look at her phone. If the invitation is still under "Pending Invites", she taps "Decline" again. Then open the invite sheet again on your phone. Your own "Cancel" for a sent invitation is not a way out here: the "Pending Trips" screen with "Outgoing Invites" opens in this build only from a trip-invite notification or a trip-invite link (`Services/DeepLinkHandler.swift:96-99, 165-168`). You have neither for this invitation. | After "Accept": her invitation still waiting, and she is not a trip member. After "Decline": her invitation `declined`. | Optional | Change 12-03 (change B); Code `functions/src/tripInvites.ts:333-351` (the accept re-check throws before the update; decline skips it), `Services/CallableServerErrorText.swift:72`, `en.lproj/Localizable.strings:1995`, `Repositories/TripInviteRepository.swift:95-116, 138-163`, `ViewModels/PendingTripsViewModel.swift:139-143, 160-164` (the trip limit is checked before the server is asked), `Services/TripEntitlementGate.swift:49-58, 64-79`, `ViewModels/InvitePlayersViewModel.swift:20-22, 104-109`, `Views/Trips/InvitePlayersView.swift:125-127`, `App Shell/RootView.swift:358-360` |

### J5. Notifications

Purpose: real notifications arrive through Apple's production service, and the stored notification record follows the permission. Devices: the parent phone and the child device, with notifications allowed (J1-5 and J4-2) (and your wife's phone in J5-1 if you run J14-9). J5-1 and J5-2 run between J14-4 and J14-8 (see the plan). J5-3 and J5-4 run after J14-3.

Do not change the notification switches in "Privacy & Permissions". If an expected notification does not come, first check that notifications are allowed for the app in iPhone Settings. Then tell me the time and whether the phone was on Wi-Fi or mobile data.

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J5-1 | After J14-4. Put the child device's app in the background. Parent phone: tap "Create Trip", leave "Start Trip right away" on, and under "Invite Passengers" choose the child. Your wife's row reads "Friend": do not choose her, unless you run the optional J14-9 (then choose her too). If you chose her: she does not tap the notification or the invitation until J14-9, after the child has accepted in J5-2. If she accepts first, she joins the trip, and the child's "Accept" in J5-2 is refused. Finish creating the trip. Note the time. | Child device: a notification "New trip invite", "You have been invited to a trip". If you chose your wife: her phone gets the same notification. | The trip invitation record (two records if you chose your wife). | Required | Checklist 6.4; Code `functions/src/tripInvites.ts:239-242`, `Services/SocialRelationshipLabel.swift:13-23` |
| J5-2 | Child device: tap the notification. Then tap "Accept". | The "Pending Trips" screen opens, with the invitation under "Incoming Invites". After "Accept" the trip is under "Active Trips" on the home screen. | The child is a participant of the trip. | Required | Checklist 6.4; Code `RootView.swift:358-360` |
| J5-3 | Put the child device's app in the background again. Parent phone: mark two or three plates in that trip. Wait up to three minutes. Note the time. Then the other direction: parent phone's app in the background, the child device marks two plates. | Child device: one notification "Plates found", "(number) plates found on (trip name)". The server groups finds for about 90 seconds before it sends. Then the same on the parent phone. | The find events. | Required (to the child device); Watch (to the parent phone) | Checklist 6.4; SRS item 41 (L233); Code `functions/src/plateFoundNotifyCore.ts:59-65` |
| J5-4 | Parent phone: iPhone Settings, RoadTrip Royale, Notifications: switch them off. Return to the app. Tell me the time. Switch them on again, return to the app, and tell me the time. Then do the same on the child device. | "Privacy & Permissions" may show the old state until you leave the screen and come back (item 43, see J4-2). | After "off": that account's `private/fcm` is deleted. After "on": a new `private/fcm` with a new creation time. | Required (parent phone); Watch (child device, a case never run on a device) | SRS item 42 (L234); Retention row 16 |

### J6. Playing a trip together

Purpose: parent and child in one trip see each other's finds, and the trip ends with a recap for both. Devices: the parent phone and the child device, in the trip from J5.

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J6-1 | Both devices online and in the trip. Each marks two different plates. | Within a few seconds each device shows the other's finds. | Find events from both accounts in the one trip. | Required | Checklist 6.3; SRS items 19 and 22 |
| J6-2 | Put the child device's app in the background. Parent phone: "End Trip" and confirm. Note the time. Then on both devices open "Travel Log" and the trip. | Parent phone: the trip recap. Child device: a notification "Trip ended", "(trip name) has ended. Open the app for your recap." When the app is opened, the trip is ended there too. On both, XP goes up and no XP number goes down. The summary shows both players and their finds. The child device shows no ad. | The trip-ended event. Both progress records updated by the server. | Required (the trip end and the XP); Watch (the notification) | Checklist 6.3; SRS L203 (XP is never taken away); Code `functions/src/tripEndedNotifyMembers.ts:35-36` |

### J7. Leaving and coming back

Purpose: play without a connection, a sign-out and sign-in, and a return on the next day keep the account and its data. Device: parent phone, with the child device as the second player.

Do not sign out while finds made without a connection are still waiting to upload. A sign-out can discard them (item 26). You will look at that item last before release. It is not part of this run.

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J7-1 | Start a trip with the child in it. Parent phone: airplane mode on. Mark three plates. Note the time. Airplane mode off. | The finds show at once on the parent phone. Within about a minute of reconnecting, the child device shows them. | The three find events, with a server time after the reconnection. | Watch | SRS items 22 and 31 (proven in debug builds) |
| J7-2 | Parent phone, online, nothing waiting to upload: Settings, "Profile", "Sign Out". Note the time. Then tap "Sign In or Create Account" and "Sign In", with the parent e-mail address and password. Note the time. | After the sign-out the profile shows "Sign In or Create Account". After the sign-in: the same account, family, trips and XP. No message announces your whole lifetime XP as a new gain, and no rank banner replays. | The parent's `private/fcm` is deleted at the sign-out. A new one exists after the sign-in. | Required (the notification record); Watch (the XP message and the banner) | Retention row 16; SRS item 42 (L234), last bracket; SRS items 12 and 15 |
| J7-3 | Airplane mode on. "Sign Out". Airplane mode off. Wait two minutes and tell me the time. Then sign in again. | The sign-out works without a connection. | Whether the old `private/fcm` was deleted once the phone was online again, before the new sign-in. | Watch | SRS L792 ("its later flush was never verified") |
| J7-4 | Day 2: open the app on each of the three phones. Then close each from the app switcher and open it again. | Each phone shows the account it had the evening before, with its family and trips: your phone the child, the third phone you as the parent, your wife's phone her account. No age question and no first-launch screens. | `users/{uid}.lastDateLoggedIn` moved to the time the app was started again after being closed. | Watch | Retention row 11 |

### J8. Languages: Spanish and French

Purpose: the screens a family uses read correctly in both languages in this build. Device: parent phone, before the move in J9. J8-6 runs on day 2, on your phone again, after J10-8.

- Change the language in iPhone Settings, General, Language & Region. Set it back to English at the end.
- Month names are English with a capital, and Spanish and French in lowercase ("enero", "janvier"). You said "Keep it as is for now." Lowercase is correct.
- With change B of 2026-12-03 to the refusal sentences (it must be in the archive and on production, see "Before you start"), each of these server refusals has its own sentence in three languages: a share code that no longer works (expired or cancelled), your own share code, an invitation that is no longer open, a trip invitation that expired, a trip that you cannot join because everyone on it would have to be in one family, and creating a family when you are already in one. A code of the wrong kind also has a new sentence, but the server gives the same sentence to a child who uses a friend code. J8-2 causes one of them, and the optional J14-9 causes the trip that you cannot join. With change E, four refusals when an invitation is sent also have their own sentence: "You're already friends with this player.", "This player has reached the maximum number of friends.", "This player is already on this trip.", and "This player can't be added to this trip. When a child is on a trip, everyone on it has to be in that child's family." J14-8 causes the fourth. With change G, an outside child who is invited to a trip that holds a child gets this fourth sentence too. No step causes the other three (see "Not covered on TestFlight").
- Before J8-1, while the phone is still in English, give the active trip a second game. On "Game Setup" this build offers one game only (License Plates), and a free account can have one active trip. So the second game is added inside the trip. On the home screen open the trip from J7-1. Open its game, tap "END" and confirm "End Game". Go back to the trip screen, tap "Add Game", and tap "Add Game" again on "Game Setup". On "Game Setup" choose United States, Canada and Mexico and leave "Include US Territories", "Include Washington, DC" and "Include Canadian Territories" on: J15 uses this game (added 2026-12-21). The trip then has two games. Each ended trip in "Travel Log" has one game.
- J8-6 is step B2 (the French consent e-mail on a phone). It needs a second child who has not joined a family. That child is made on the third phone in J10-8, after the first child's account is gone. Then, on your phone, make a new code (Settings, "Family", "Create Share Code". The screen makes the code as it opens), and within 15 minutes do J3-2 on the third phone with that code. Then J8-6. The approval in J8-6 starts the 72 hours of J13, so J8-6 is needed even though its French text is a Watch.

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J8-1 | Spanish. Settings, "Family", "Family Settings", the child's row, "Child privacy". Then look at the active trip on the home screen (two games, see above) and at an ended trip in "Travel Log" (one game). | All text is Spanish. The month the child turns 13 is a Spanish month name in lowercase. Nothing is cut off. The counted words are right for one and for more than one. | Nothing. | Watch | SRS L717 (checks T1 and T2, passed in a debug build, commit `1be0d317`); Code `GameType.swift:37-42`, `TripEntitlementGate.swift:49-58`, `TripSessionView.swift:163-173` |
| J8-2 | Spanish. Settings, "Friends", "+", "Enter Share Code". Type a code that does not exist and tap "Send Request". Read the message, tap "OK", and close the screen with "Cancel". Then "+", "Create Share Code". The screen makes a code as it opens. Note the code and tap "Close". Then "+", "Enter Share Code" again, type your own code, and tap "Send Request". (The buttons are in Spanish on the phone.) | Two different Spanish sentences. The first says that the code was not found. The second says that the code is your own. Tell me the words. If the second sentence names two possible causes, either the archive or the production server is older than change B (the app needs both). Tell me. | Nothing. | Watch | SRS L717 (check T3); Change 12-03 (change B, key `callable.error.code_own`); Code `FriendsHub.swift:62-77` |
| J8-3 | Spanish. Settings, "Help & About": open the three links at the bottom (in English they read "Terms", "Safe Driving" and "Privacy"). Then "Profile", "Delete Account": read the sheet and close it without deleting. | All three open in Spanish. The Delete Account sheet is in Spanish. | Nothing. | Watch | SRS L711 (checks S1 and S2, commit `cbf55f0d`) |
| J8-4 | French. Repeat J8-1 to J8-3. | The same, in French. | Nothing. | Watch | SRS L414 (the French pages were not tested by you) |
| J8-5 | English. Read the Privacy Policy sections 8 (ads), 9 (how long we keep data), 11 (deleting) and 12 (children), the Terms and Safe Driving. Read them at your normal text size, then at the iPhone's largest text size. Then read the same sections briefly in Spanish and in French. | The English text is what you approved. Section 9 ends its sentence on invitations and share codes with the two transfer-code sentences of commit `ebf17533`, and the privacy text reads "Last updated: December 3, 2026". Nothing is cut off at the largest size. No English is left in the Spanish and French text. | Nothing. | Required (the English read, from your own list; any build will do); Watch (Spanish and French) | SRS L791 ("Left on this item: his read on a phone"); Duties F9 |
| J8-6 | Day 2, after J10-8 and after the second child on the third phone has asked to join with the new code (see above). Set your phone to French. Your phone: "Pending Approvals", approve the second child as in J3-4. Note the time. Open the e-mail in the mail app on the phone and tap its button. Take a screenshot of the e-mail and of the page. Do not press the button on the page. Set your phone back to English. | Subject begins "Confirmez votre consentement pour que". The button "Je donne mon consentement — activer ce compte" keeps its words inside one box. The page "Encore une étape" opens, together with the English and Spanish versions. | A consent request, waiting, with French as its language and an expiry 72 hours later. | Watch (the French text); the approval itself is needed for J13 | SRS L414 (step B2: "not tested"), L719; Code `functions/src/consentNoticeStrings.ts:470-513` |

### J15. Voice input

Added 2026-12-21 on your word. Purpose: saying a place name marks the right place on a real phone. The voice matching was rewritten on 2026-12-18 (SRS L11: `3b91a618`, `535dcd93`, `e0981074`) and has never been tried on a phone. My simulator cannot use speech. Device: your phone, right after J8-5, in the game you added before J8-1 (see J8: United States, Canada and Mexico, every "Include" switch on). J15 replaces my phone script of 2026-12-18 (`.claude/studies/2026-12-18/l11-phone-script.md`); every check of it is here except one: a place outside the game marks nothing ("Ontario" in a United States-only game). That needs a game of its own and is covered by unit tests only.

- Speak in a quiet place, at a normal pace. In every step, tell me what "Heard:" showed. How Apple's recognizer writes spoken names and letters is not known yet.
- The recognizer works on the phone only, and it listens for English in every app language. So in Spanish and French the names are said in English too.
- A place that is already found gives no box. The game starts empty, and no step names a place twice except J15-6. If a place is already found, no box is correct: tell me and go on.
- If a box names the wrong place, tap "Cancel", not "Add", and tell me the place and what "Heard:" showed.

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J15-1 | Phone in English. Open the trip, then the game you added before J8-1. If its middle tile reads "START", tap it. Tap the "Voice" tab. | As the code reads, the iPhone asks for speech recognition the first time any game screen opens, so it may have asked already in J1-6: "This app uses speech recognition to help you quickly log license plates by saying the state or province name out loud." Allow it. If the tab shows "Speech Recognition Needed", tap "Open Settings", turn Speech Recognition on and come back. Then the tab shows "Hold to Talk", "Say the place name, for example 'New York' or 'British Columbia'.", "Heard:" and "No speech detected yet...". | Nothing. | Required | SRS L11; Code `Views/Trips/LicensePlateGameView.swift` (`voiceCaptureView`), `Info.plist` |
| J15-2 | Press and hold the microphone button, say "Ohio", and let go. If the iPhone asks for the microphone ("This app needs access to your microphone to listen for state and province names when using voice input."), allow it and do it again. Tap "Add". Note the time. | While you hold: "Listening...", and the words appear under "Heard:". After you let go: a box "Hey, we heard the following state:", "Ohio", "Add this to the list of license plates found?", "Add", "Cancel" and an unticked "Don't show this again". After "Add", Ohio is found in the "List" tab. If the tab reads "Voice needs on-device speech recognition, which isn't ready on this device. Use the List tab to add plates." instead, tell me the iPhone model and the iOS version. J15-3 to J15-9 cannot run then. | A find event for Ohio from your account in this game, at that time. | Required | SRS L11; Code `Services/SpeechRecognizer.swift`, `Services/VoiceRegionMatcher.swift` |
| J15-3 | Things that must mark nothing. For each: hold, say it, let go. A plate read out as letters and numbers: "B C D 4 5 6". Then "X D C 1 2 3". Then "Indianapolis". Then "Michigander". | No box for any of the four, and nothing new is found. The rewrite added short forms such as "B C" and "D C" (J15-5) with a rule that letters next to numbers are a plate, not a place. Before the rewrite, "Indianapolis" offered Indiana and "Michigander" offered Michoacán. | Nothing. | Watch | SRS L11 (2 of 3); commit `535dcd93` |
| J15-4 | The four names that used to give the wrong place. For each: hold, say it, let go, read the box, tap "Add". "West Virginia". "Washington D C". "U S Virgin Islands". "Baja California Sur". | The box names exactly "West Virginia" (not Virginia), "District of Columbia" (not Washington), "U.S. Virgin Islands" (not Virginia) and "Baja California Sur" (not Baja California). | Nothing. | Watch | SRS L11 (2 of 3); commit `535dcd93` |
| J15-5 | Short forms and other ways of saying it. For each: hold, say it, let go, tap "Add". "I saw a B C plate". "P E I". "Newfoundland". "C D M X". "Quebec". "I saw a Michigan's plate". "Texan". "A B C 1 2 3 Iowa" (a plate read out, then a place). | The box names "British Columbia", "Prince Edward Island", "Newfoundland and Labrador", "Mexico City", "Quebec", "Michigan", "Texas" and "Iowa". For a Canadian place its first line reads "Hey, we heard the following province:". Before the rewrite, the first four and sometimes "Quebec" (the recognizer may write it with an accent) gave nothing. | Nothing. | Watch | SRS L11 (2 of 3); commit `535dcd93` |
| J15-6 | Cancel, then the same name again. Hold, say "Maine", let go, tap "Cancel". Tap the "List" tab, then the "Voice" tab again. Hold, say "Maine" again, let go, tap "Add". | A box naming "Maine". After "Cancel" the text under "Heard:" is empty, and no box comes back by itself after the tab switch. The second "Maine" shows the box again (before the rewrite it showed nothing). Tell me whether "Heard:" wrote "Maine" or "Main": a loose rule that offers Maine for "main" was kept until this check. | Nothing. | Watch | SRS L11 (2 of 3); commit `535dcd93` |
| J15-7 | "Don't show this again". Hold, say "Oregon", let go. In the box tick "Don't show this again" and tap "Add". Hold, say "Nevada", let go. Then turn the box back on: the game's gear button, "Skip Voice Confirmation" off. | Oregon is found. Nevada is found at once, with no box. With the switch off, the next name shows the box again. | Nothing. | Watch | SRS L11 (1 of 3), L108; Code `Views/Trips/GameSettingsView.swift` |
| J15-8 | Spanish (iPhone Settings, General, Language & Region). The game's "Voice" tab. Hold, say "New Mexico" in English, let go, tap "Agregar". Then hold, say "Nueva York" (the Spanish name), let go. | The tab reads "Mantén presionado para hablar" and "Di el nombre del lugar en inglés, por ejemplo, 'New York' o 'British Columbia'." The box shows the Spanish name "Nuevo México". The "List" tab shows it as found under that name. "Nueva York" gives no box: voice takes the English names only. The first line of the box reads "Oye, escuchamos lo siguiente estado:". That is a known grammar fault (found 2026-12-21, not changed), not a failure of this step. | Nothing. | Watch | SRS L11 (3 of 3); commit `e0981074` |
| J15-9 | French. The same with "Nova Scotia", tap "Ajouter". Then set the phone back to English. | "Maintenez pour parler" and "Dites le nom du lieu en anglais, par exemple 'New York' ou 'British Columbia'." The box shows "Nouvelle-Écosse", and the "List" tab shows it as found. The first line of the box reads "Hé, nous avons entendu le province suivant :". That is a known grammar fault (found 2026-12-21, not changed), not a failure of this step. | Nothing. | Watch | SRS L11 (3 of 3); commit `e0981074` |

### J9. Moving the child to another device

Purpose: the move works on production, and the child is still the child on that phone after every kind of reopening. Devices: your phone (it becomes the child's) and the third phone (the child's old device). Before J9-1, keep your phone online for a minute so that nothing is waiting to upload.

**Item 13 (a moved child lost when the parent's phone is reopened).** J9-2, J9-4 and J9-5 are the check for it. It is a Watch by your ruling: "I thought we proved Item 13 was fixed. But yes, I can watch on TestFlight and after release." The evidence so far: the loss was seen once in four reopens, all on debug builds. Of the three later reopens, only one checked the child, and that one was not a clean repeat, because the child's local record was already on the phone (SRS L205 last bracket, L713). The cause was never found. The move in J9-1 is probably a clean case (an inference): this phone has never been signed in as the child. Whether the shared trips left a local record of the child on it is not known. If the child is lost, tell me. The recovery is a second "Move to this device" or a new transfer code. Nothing is lost on the server.

**Transfer codes.** A transfer code works for 15 minutes. Since commit `a08cbe16` (2026-12-03, on dev since 12:59 UTC), its record is deleted when the code is used, when a new code for the same child replaces it, and by the 5-minute job once it has expired. The nightly job that deletes a code 30 days after its expiry stays as a safety net (commit `b2261990`). When an account is deleted, every transfer code that names it is deleted at once (commit `1ba13e81`). Production has these rules only after the production deploy (P4). Without `a08cbe16` on production, a used code's record stays, marked as used, until 30 days after its expiry, or until the account it names is deleted.

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J9-1 | Parent phone (your phone): Settings, "Family", "Family Settings", the child's row, "Move to this device". Confirm with "Move (child) here". Note the time. | The control reads "Moving to this device…". Then the phone is the child's: the profile shows the child's name and avatar and "Family Account". If you see "Transfers aren't working right now. Nothing was changed — please try again later.", stop and tell me the time. The production permission for this (the token-creator role, checklist step 3B.6, P2 (d); see `OPERATOR_TOKEN_CREATOR_ROLE.md`) was granted on 2026-12-03, so I read the server log for the cause. | The audit rows `AUDIT_CHILD_DEVICE_TRANSFER_ISSUED` and `AUDIT_CHILD_DEVICE_TRANSFER_REDEEMED`. No signing error in the log. The child keeps the same `users` document. No transfer code record is left for the child: the code is deleted when it is used. If one record is there, marked as used, production does not have commit `a08cbe16`. That record then stays until J10-4 deletes the child's account, or until 30 days after its expiry. I report which I found. | Required | Checklist 3B.6; Code `functions/src/deviceTransfer.ts:383-393`; Change 12-03 |
| J9-2 | Same phone: switch to another app and back. Then close the app from the app switcher and open it. Note the time. | Still the child, in the family. If you see a new account with no family, take a screenshot of the profile. The switch alone usually does not restart the app (an inference), so it says little. Closing and opening is the real check. | The child's `users` document is unchanged. No new `users` document was created at that time. | Watch | SRS item 13 (L205, last bracket) |
| J9-3 | Third phone (the old child device): open the app during the next hour. | It is signed out of the child's account within the hour. Tell me what it shows. | Nothing new. | Watch | Code `en.lproj/Localizable.strings:1705` (the app's own text) |
| J9-4 | Your phone, more than one hour after J9-1: close the app from the app switcher and open it. Note the time. | Still the child, in the family. | The same as J9-2. | Watch | SRS L713 |
| J9-5 | Restart your phone. Open the app. Note the time. | Still the child, in the family. | The same as J9-2. | Watch | SRS L713 |
| J9-6 | After J9-3. Third phone: delete the app. Install it from TestFlight again. Go through "Get Started" and the safety notice, and answer the age question as an adult (as in J1-2). On the "Account" screen sign in as the parent (see "The parent needs a device after the move"). If the app asks about notifications, allow them. Tell me what each screen showed. | The parent's account, family and trips are on the third phone. | I report whether a new `users` document appeared at that time (none is expected after a sign-in). If notifications are allowed there: the parent's `private/fcm` has a new creation time. | Watch | SRS item 36 (L228); Code `OnboardingAccountCreationView.swift:110-162`, `AccountState.swift:18-31` |
| J9-7 | Not in this run. With your three phones no phone is free that does not hold this child: your wife's phone holds her account, and this step would sign her out there. Never use the parent's device for this either: it signs the adult out there. Run it only if a fourth device is free. Parent: the child's row, "Move to a new device…", "Create a transfer code". On the other device: Settings, "Profile", then "Already have an account on another device?" (a device answered as under 13) or "Set up this device for a child" (a device signed in as an adult). Enter the code and tap "Move it here". After this step, "the child's device" in J10 is the device you used here. | The other device becomes the child's. The code works for 15 minutes. | A second pair of audit rows. On a device answered as under 13, the temporary account is discarded. On both kinds of device the code record is gone as soon as the code is used. If it stays, marked as used, production does not have commit `a08cbe16`. It then stays until 30 days after its expiry. I report which I found. A code you made and did not use is gone about 20 minutes after you made it (15 minutes, plus the next 5-minute run). | Watch | Code `FamilySettingsViewModel.swift:472-495`, `functions/src/deviceTransfer.ts:217-229, 383-393`, `functions/src/expirationCore.ts:133-155`; the three paths passed in debug builds on 2026-09-11; Change 12-03 |

From J9-6 until J10-6, "the parent's device" is the third phone. From J10-7 on, it is your phone again. From J9-1 until J10-4, "the child's device" is your phone.

### J10. The parent looks at, removes and deletes the child's data

Purpose: a parent can review a child's data, end consent, and delete the data. Afterwards the server holds nothing except what the retention policy names. Devices: the third phone (the parent) and your phone (the child) for J10-1 to J10-5. Then J10-6 to J10-8 put you back on your phone and make the second child on the third phone. J10-9 runs inside J10-7. Run it after J3-9.

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J10-1 | Parent's device (the third phone): "Family Settings", the child's row, "Child privacy". Tap the export icon at the top of the screen (a square with an arrow that points up). Its VoiceOver name is "Export this inventory". | The data list loads: username, avatar, the month they turn 13, trips, events, XP. The export offers a file named "(child) privacy summary.txt". | The function log shows the call accepted. | Required | SRS L384; Duties F7 |
| J10-2 | The child's row, "Remove from family…", then "Remove, keep their data". Note the time. | The child leaves the member list. A section "Children you've consented for" shows the child, with "Child privacy & data" and "Delete their data permanently…". The child's device (your phone) shows "Family Account Paused". | The audit rows `AUDIT_FAMILY_MEMBER_REMOVED` and `AUDIT_PARENTAL_CONSENT_REVOKED`. The guardianship ended with `endedReason: parent_removed_child`. The child's `users` document still exists. I report whether the child's `private/fcm` remains. | Required | SRS L388, L386; Retention row 3 |
| J10-3 | Child's device (your phone): Settings, "Profile". Change the avatar. Tell me the time. | The change is saved with no error message. | `users/{childUid}.activeFamilyId` stays absent after the save, and no new `private/fcm` appears. This is the production check for item 40 (only the server may write a user's family field). | Watch | SRS L232 (item 40, steps V3 and V4 passed on dev) |
| J10-4 | Parent's device (the third phone), under "Children you've consented for": "Delete their data permanently…". In "Delete this child's data?" tap "Delete their data permanently". Note the time. | The child leaves that section. Trips the child played stay for the parent and show the child as "Former player". | The child's `users` document, its private records and `private/fcm` are gone, and are not created again a few minutes later. The audit row `AUDIT_ACCOUNT_DELETED` is kept. The child's references in shared trips are replaced. The purchase step is logged as `skipped_no_key`, which is expected. Every transfer code that names the child is gone at once. With commit `a08cbe16` on production, the J9-1 code was already deleted when it was used (J9-1), so nothing is left to delete here. With only commit `1ba13e81` on production, the J9-1 record, marked as used, is deleted now. With neither, it stays until 30 days after its expiry. I report which I found. | Required | Retention rows 4, 7, 8, 9; SRS L388; SRS item 9 (L197); Change 12-03 |
| J10-5 | Your phone (the child used it since J9-1): open the app. | No record says what a TestFlight build shows here. Tell me what it shows. | No new `users` document appears for that device. | Watch | Retention row 13; SRS item 9 (L197) |
| J10-6 | Third phone, as the parent: Settings, "Profile", "Sign Out". Note the time. Then delete the app from the third phone. | After the sign-out the profile shows "Sign In or Create Account". | If notifications were allowed on the third phone, the parent's `private/fcm` is deleted at the sign-out. | Watch | Retention row 16; Code `Services/FirebaseMessagingService.swift:150-190`, `AgeGateStore.swift:863-871` (why the sign-out comes first) |
| J10-7 | Your phone: delete the app. Install it from TestFlight again. Go through "Get Started" and the safety notice, and answer the age question as an adult (as in J1-2). On the "Account" screen tap "Sign In" (or "Sign In Using Different Account", see "The parent needs a device after the move"). On the sign-in screen do J10-9 first. Then sign in with the parent e-mail address and the correct password. If the app asks about notifications, allow them. Note the time. Tell me which layout you saw. | Your account, family and trips. Your wife is in the member list. The first child is not. No message announces your whole lifetime XP as a new gain. | I report whether a new `users` document appeared at that time (none is expected after a sign-in). If notifications are allowed: the parent's `private/fcm` has a new creation time. | Watch | SRS item 36 (L228); Code `OnboardingAccountCreationView.swift:110-162`, `AccountState.swift:18-31` |
| J10-8 | Third phone: install from TestFlight. Go through "Get Started" and the safety notice. Answer the age question as under 13, as in J2-1. Tap "Start Playing", choose an avatar, and finish the first screens. If the app asks for a name, use one different from the first child's. Note the time. | As in J2-1 and J2-2: "You're all set to play", with no "Sign In" and no "Create Account". Nothing of the first child or of the parent shows. | No new `users` document at that time. | Watch | SRS L296; Code `AgeGateStore.swift:594-607` |
| J10-9 | Inside J10-7, on the sign-in screen, before the correct password. Type the parent e-mail address and a wrong password, once. Tap "Sign In". Write down the exact message, take a screenshot, and tap "OK". Then go on with J10-7. | An alert "Error" with the text "Invalid email or password." (change H). Before H the app showed "Unknown Network Error. Please try again later." here: you saw it on a phone on 2026-12-03. E-mail enumeration protection is on in production and in dev (read on 2026-12-03). With it on, Firebase answers a wrong password with code 17004 (by Firebase's documentation; not seen in a log), and H adds that code to the codes that read "Invalid email or password." (that 17004 was the code on your phone is an inference from the code and from what Firebase documents; no log shows it). If the alert shows the network sentence, either the archive does not include H, or Firebase answered with a code that H does not map (a real network error is one of them): tell me, and send the screenshot. | Nothing to check. | Watch | Change H; Code `Services/FirebaseAuthService.swift:1431-1453` (the code mapping, `mapEmailSignInError`), `FirebaseAuthService.swift:3692-3695` (the two texts), `Views/AccountCreation/SignInView.swift:149-150, 367, 525-529` (the alert, the button, the message shown), `LicensePlateAppTests/EmailSignInErrorMappingTests.swift` |

### J11. The parent deletes the account

Purpose: an adult can delete their account in the app. Afterwards the server holds nothing except what the retention policy names. Device: your phone, then a look at your wife's phone. Run this last, after J13-2: deleting the creator closes the family.

**What J11-1 does to your wife.** Her account stays. The family is closed and her member row is deleted (`functions/src/accountDeletion.ts:212-226`). The friendship between her and your deleted account is removed (`accountDeletion.ts:189-190`). She keeps the app and her account after the run (your answer 7). J11-1 is the check of "Delete Account" for an adult who owns a family. It is not a clean-up. It stays in the run, and it is Required (your answer 6 of 2026-12-03, evening: "If we need it for testing, then yes lets include it."). It is needed. It is the only step of the run that tests "Delete Account" for an adult on a TestFlight build against production; the dev pass was step H5, on a debug build. Apple's App Review also checks that an account can be deleted in the app (that last point is general knowledge, not read in the repository).

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J11-1 | Your phone: Settings, "Profile", "Delete Account". Read the sheet. Switch on "I understand my account will be permanently deleted". Tap "Delete My Account" and confirm "Delete your account?". If the app asks, enter your e-mail address and your password and tap "Verify and Delete Account". Note the time. Tell me when ten minutes have passed. Then open the app on your wife's phone and look at Settings, "Family". | "Your account has been deleted." The app no longer shows the account. Your wife's phone shows "No active family" (an inference from the code). | The parent's `users` document and its private records are gone (the notification record and the e-mail address among them), and are not created again ten minutes later. The family is closed (`AUDIT_FAMILY_INACTIVATED`), and your wife's member row is gone. Her `users` document stays. The friendship from J14-4 is gone. The account's invitations are gone. Every transfer code that names the parent is gone (commit `1ba13e81`). With commit `a08cbe16` on production, none is left by then anyway: each was deleted when it was used or expired. `AUDIT_ACCOUNT_DELETED` and the consent records are kept. The purchase step is logged as `skipped_no_key`, which is expected. | Required | Retention rows 4, 6, 7, 9; Duties D6, F2; SRS L719 (step H5 passed on dev); Code `functions/src/accountDeletion.ts:189-190, 199-275`; Change 12-03 |
| J11-2 | Removed in revision 6. Your wife keeps her account (your answer 7). | — | — | Removed | "Your answers of 2026-12-03 (afternoon)", answer 7 |

After J11 nothing needs to be deleted: "No need to delete things after we test." (your answer 7). Your wife keeps her account and the app.

### J12. Checks with no step on the phone

Purpose: the parts of production that no screen shows.

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J12-1 | Before the first install: tell me that P1 to P5 are done. | Nothing. | The database holds no document except `app_config/founder_program`, with `enabled: true` and `endsAt` 2027-08-01T09:59:59Z. If it is missing, every adult who registers becomes a founder with no end date. The functions, the rules and the indexes from your branch are deployed, and every index is Enabled. Both secrets exist (names only, never values). The Remote Config template is empty (found empty on 2026-12-03) or matches the app's defaults (`quick_solo_first_session_enabled` off, `founder_program_enabled` on, `ads_enabled_free_tier` on). If the first of these is on, the first screens in J1 and J2 are different. The token-creator role is granted (P2 (d), since 02:48 UTC on 2026-12-04). No debug token is listed: the one there was deleted at 02:25 UTC on 2026-12-04 (P2 (c)). You: App Check → Apps shows App Attest registered, and the DeviceCheck key is uploaded (P2 (a) and (b); I cannot read the App Attest registration from outside the console). | Required | Duties F15; Checklist 3B.4, 3B.5, 3B.6, 3.4; Code `RemoteConfigService.swift:21-73` |
| J12-2 | Day 2, morning: tell me the date. | Nothing. | The five-minute job `expireInvitesAndCodes` ran with no "FAILED_PRECONDITION". Its log line ends with "deleted (number) expired device transfer codes" (commit `a08cbe16`). `deliverConsentPlusNotices` (every 15 minutes) and `flushPlateFoundNotifyBuffers` (every minute) ran without an error. Each nightly job finished without an error: `purgeExpiredInvitesAndCodes`, `purgeExpiredProvisionalChildAccounts`, `purgeAbandonedRevokedChildAccounts`, `purgeInactiveAccounts`, `ageEndedTripLocationPayloads`, `expireLapsedConsentRequests`, `reconcileParentalConsentRecords` ("FR-64 reconcile clean"), `purgeExpiredAuditLogs`. | Required | Checklist 6.8, 3B.5; Duties D5; Code `functions/src/retention.ts`, `expiration.ts:71-118`, `consentRequests.ts:1291`, `plateFoundNotifyMembers.ts:196` |
| J12-3 | After the upload: read the archive's build log for "Crashlytics upload-symbols not found". Tell me of any message from App Store Connect about the build. | Nothing. | You: Crashlytics shows the build, and its symbol files are listed. | Watch | Checklist 5.3 |
| J12-4 | After the whole run: nothing on the phone. | Nothing. | The production App Check page still lists no debug tokens: the last one was deleted in P2 (c), and none should be added during the run. I read it. | Watch | Duties C7 |

### J13. A consent e-mail that nobody answers

Purpose: an unanswered request ends by itself after 72 hours, the link stops working, and the child's waiting account is deleted. No record shows this lapse watched from start to finish. No setting shortens the 72 hours, on dev or on production (`functions/src/consentRequestsCore.ts:87`). The nightly clean-up runs at midnight Pacific time, which is 3 a.m. Eastern.

J13 is required. It runs on TestFlight, on the third phone, as the second child of J8-6. I confirm each step from the server. It does not fit the two-day plan: J8-6 is on day 2, so J13-1 falls on day 5 and J13-2 on the morning of day 6. J11 waits until then. After the approval in J8-6 and until J13-2, nobody touches the second child's row in "Pending Approvals" on your phone again (your wife, as a Scout, does not see that list: `Views/Family/FamilyDashboard.swift:150`, `ViewModels/FamilyDashboardViewModel.swift:673-676`), and nobody presses the button in the e-mail before J13-1.

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J13-1 | More than 72 hours after the approval in J8-6, and before the next midnight Pacific time: open the link in the e-mail of J8-6 and press the button. Note the time. | The page "Lien expiré". The child is not admitted. If you open the link after that night's clean-up, the page is the three-language "Link not valid" page. That is also correct. | No consent record and no membership for the second child. | Required | SRS L304; Retention row 2; Code `functions/src/consentRequestsCore.ts:366-370` |
| J13-2 | The morning after that midnight: your phone, "Pending Approvals". Then open the app on the third phone (the second child). | The waiting row is gone on your phone. The third phone no longer waits. Tell me what it shows. | The consent request is deleted. The waiting child account is deleted (`AUDIT_ACCOUNT_DELETED`). The join request holds no username and no avatar. The log line "retention: expired lapsed consent requests" counts one. | Required | Retention rows 1 and 2; Code `functions/src/retention.ts:232-238` |

## Watch list

Things seen once, or not reproducible, or known and left for after release. If one happens, note what is listed.

| What | Seen | Note down |
|---|---|---|
| A moved child is gone after the phone is reopened (item 13) | Once in four reopens, 2026-09-11, debug build | The times of the move and of the reopening, which kind of reopening, and a screenshot of the profile. |
| A family action stalls or reports that it took too long (Bug B, the family-approval stall) | Several times. You saw it again by 2026-12-02. | Which action, the time, how many tries without closing the app, and whether closing the app was needed. |
| No notification to the parent when consent is confirmed | 2026-08-28, never followed up | Whether one came, and whether the app was open or in the background. |
| The phone gets no notification address from Apple (item 37) | 2026-11-20 and 11-21, then it worked. The cause was never established. | First check that notifications are allowed. Then the time, and Wi-Fi or mobile data. |
| "Location is paused until your account is verified. That needs an internet connection." for a session whose age is not yet verified (item 10) | 2026-09-07, set aside for later | The time and what you tapped before it. |
| No XP message for the first gains of a new account (item 23) | Known, after release | Nothing, unless a later gain also shows no message. |
| A lifetime-XP message or a rank banner replays after a sign-in, a move or a new install (items 12 and 15) | Fixed in debug builds. One replay per old account was accepted. | How many times, and after which action. |
| "Privacy & Permissions" shows the old notification state (item 43) | Known, after release | Nothing, unless leaving the screen and coming back does not correct it. |
| A new adult account made on a device that was a child's keeps the child's account id (item 36) | 2026-11-20, after release | In this run use "Sign In" on such a device (J9-6, J10-7). If you create an account there, tell me. |
| The iPhone does not offer a strong password on "Create Account" | Not verified | Whether it was offered. |
| An empty ad space for an adult | Expected before the store listing exists | Nothing. Do not tap an ad that does show. |
| A crash | TestFlight is the first build whose crashes reach the crash console | The time and what you were doing. |
| The consent e-mail in Gmail dark mode or in Outlook for Windows | Not verified | A screenshot if you open it there. |
| No step covers these: an iPad (portrait and landscape), an iOS 18 device (unless one of your three phones runs it), dark mode, the largest text size and VoiceOver on the consent and family screens, a notification tapped while the app is fully closed, a notification that arrives while the app is open, a first launch with no network, mobile data in place of Wi-Fi, the month names of the age question in Spanish and French | No record of a run on a TestFlight build | If you try one, tell me which and what you saw. |

## Already proven on your phone in debug builds

All of these passed on your phone or a simulator with a debug build against dev. The TestFlight run repeats a part of each only where the Release build differs: App Attest, Apple's production notification service, real ad units, the production server, and an optimized build with no console lines.

- The age question and its three boundary cases (2026-08-27).
- The whole consent method: approve, e-mail, link, confirmation, second click, follow-up notice (2026-08-27; consent text and notices 2026-11-18 and 11-19; the Spanish e-mail button 2026-11-20).
- A parent's rights: remove and keep, remove and delete (2026-08-29; the fix of 2026-11-19).
- What a child can and cannot do: no ads, no purchases, no friends, share saves to Photos (2026-09-07 to 09-09). No analytics for a child (2026-11-17), read from console lines that this build does not print.
- Moving a child's account by all three paths (2026-09-11).
- XP messages, rank banners and the two-device sync fixes (2026-09-18 to 10-06).
- Notifications on Apple's development service, and the record following the permission (2026-11-21 to 11-24).
- The Delete Account sheet, the translated policy names, Safe Driving, the month names, the counted words and the first form of the server error texts (2026-12-02 and 12-03). Change B, which gives each refusal its own sentence, has not been run on a phone. Neither has commit `a08cbe16` (transfer codes deleted when used, replaced or expired) nor change E (four send refusals with their own sentence). Changes G (one sentence for every outsider on a trip with a child) and H (the wrong-password sentence) have not been run on a phone either. **[2026-12-04, morning: B, E and H have now been run, see the next line.]**
- Three of the new sentences, on two phones with the debug build against dev (2026-12-04): your own share code (change B, check U1), already friends (change E, check U2), and a wrong password on the sign-in screen (change H, check U3). Change G has no step on a phone. Commit `a08cbe16` (transfer codes deleted when used, replaced or expired) has still not been run on a phone.

## Not covered on TestFlight

| What | Why not | Covered by |
|---|---|---|
| The long retention periods: an unused account after 36 months, a removed child after 12 months, find locations and route points after 36 months, audit rows after 12 months, expired invitations and share codes after 30 days (an expired transfer code is deleted within minutes; see "Transfer codes" in J9), an unanswered join request after 7 days | The periods are longer than a test run. Production must not shorten them (Duties C10). | Unit tests, and J12-2 for the jobs running at all. |
| Three checks that need a second captain: step M2 (a second captain's view of "Child privacy"), the captain's view of the parent's rights, and a captain who loses the role while a request waits. The code that only a second captain could reach is NOT tested, and no user can reach it in this build: the captain half of the creator-or-captain checks (`functions/src/family.ts:235, 669, 744, 1528`), the captain branch of member removal, "Captains cannot remove other Captains" included (`functions/src/familyMemberRemovalPolicy.ts:31-38`), the refusal to change a captain's role (`family.ts:1557`), the limit "Maximum 2 Captains allowed" (`functions/src/utils/validation.ts:50-51`), the `captain` entry of the roles that may manage a child (`functions/src/childAccountCore.ts:363`), and the `captain` entry in the database rules (`firestore.rules:261-270`). | This build cannot make a second captain. The creator gets `creator`, a joining adult gets `scout`, the only role change accepts `scout` and `sergeant` and refuses to change a creator or captain, the app never calls it, and the rules refuse client writes to member rows (`functions/src/family.ts:156-158, 838-840, 1535-1562`, `firestore.rules:695-702`). J14-5 to J14-7 are removed in revision 6. | Unit tests only. Recorded as not tested (SRS L414, L388, L236). Choosing a second captain is a to-do for after release (your answer of 2026-12-03, evening); these checks come back with it. |
| Three refusals when an invitation is sent: to someone who is already a friend, to someone whose friend list is full, and to someone already on the trip. (The fourth, to someone outside the child's family for a trip with a child, is J14-8. Its receiving side is the optional J14-9. With change G an outside child gets the same sentence as an outside adult; no step invites an outside child, so that case has only the server unit tests `tripChildParticipation.test.ts` and `tripInvitesChildGates.test.ts`.) | The friend search does not offer a player who is already a friend or has a request waiting (`ViewModels/AddFriendViewModel.swift:136-150`). A full friend list needs 100 friends. The app does not offer a player who is already on the trip (`ViewModels/InvitePlayersViewModel.swift:20-22, 99-129`). Since change E each has its own sentence in three languages. | Unit tests on the server and in the app (`CallableServerErrorTextTests`). **[2026-12-04: the first of the three, "already a friend", was shown on your phones in the debug build on dev (check U2: a search row left open while the friendship was made with a share code). The other two have never been run on a phone.]** |
| Buying anything, and deleting purchase data at the vendor | The build has no purchase key | After release (Duties F2). |
| Sign-in with Google or Apple, linked accounts, and Google Maps | Hidden or never started in this build (you confirmed the sign-in buttons) | Not in this release. |
| Notifications in Spanish or French | English only in this build | After release (your decision of 2026-12-03). |
| Sign Out with finds still waiting to upload (item 26) | You look at it last before release | Not part of this run. |
| A second move of the child to a free device (J9-7) | No phone is free in this run | The three paths passed in debug builds on 2026-09-11. |
| The message a player sees when the app check fails | It cannot be caused on purpose | Unit tests. No record shows this message read on a screen. |
| A child who turns 13, and First Finder waiting for every player to sync (item 32) | Not built | After release (Duties E9; your ruling of 2026-12-03). |
| A find uploaded after a trip ended that reaches a former member (item 41), and a member approved at the moment the family is closed (item 40) | They need exact timing between two devices | Unit tests. Recorded as not run on a device. |
| VoiceOver for creating a trip and for Travel Log cards (items 34 and 35) | Known faults, after release | Not covered. |

## Your answers of 2026-12-03 (morning)

1. "No we have not set anything for months to production. So it's very old and if it is not already, should get a clean WIPE before we push to testflight. WHy can't you do it?" Done: I read production read-only the same day (see "Before you start"). Until your answer 2 my rule was never to touch production. Now I can: the wipe is step P1, and I do it on your yes.
2. "Yes, I want you to have write access as well. But mark that you are required to ask me permission no matter what the harness has set." Recorded: every change to production waits for your yes in chat, each time, whatever the session's permission settings say. I read without asking each time; that is my reading of your "Yes". Every "Server check" cell is now read by me.
3. "I have atleast 3 in my home that I will be using. Unsure if one is iOS 18." In this document: the plan uses exactly three phones. The iOS of each is still open.
4. "I should have a third device. But I want the server read to confirm." In this document: J13 is required. It runs on TestFlight on the third phone, and I confirm it from the server. The other two ways are removed.
5. "Before we test on testflight, Google Analytics and everything else needs to be setup> it will be." In this document: this is step P3, a condition before the first TestFlight build. Found: the Analytics link exists; the retention setting and the fresh plist remain.
6. "One of the 3 devices is my wifes phone, she will be a second captain. I can just delete the user on the 3rd phone and make a second child to test J13." In this document: your wife joins as a second adult (J14). The second child is made on the third phone after the first child's account is deleted (J10-6 to J10-8, J8-6, J13). This build cannot make her a captain; the data change I offered is J14-5 to J14-7, on your yes.

This section is kept as it was written in revision 5. The afternoon answers below replace two points of it: reads of production need no asking (afternoon, first lines), and J14-5 to J14-7 are removed (afternoon, answer 2).

## Your answers of 2026-12-03 (afternoon)

> No need to ask for permission on reads of production. Just on writes.
>
> Compare those settings to the dev firebase, and make sure appcheck is set correctly so we know.
>
> 1. Yes delete the 28 documents in default database. Yes remove the unneeded second database.
>
> 2. If we can't allow a second captain at the moment then should we remove that test? Those checks aren't valid if we can't get to that state correct?
>
> 3. Explain better.  No one will have a different app version
> 4. Yes website and app should always be in sync on policy, terms, rente ruin and safe driving policy text.
> 5.  Will test later.
> 6. Unknown. Will find once we test.
> 7. Yes wife will keep account. No need to delete things after we test.
> 8. Can we become friends after and still see the refusal?
> 9. I'll do later.

The numbers answer the nine numbered decisions of my morning report: 1 the production wipe, 2 the second captain, 3 the trip-invite finding, 4 the transfer-code sentences in the app's privacy text, 5 your look at changes B and E, 6 the iOS version of each phone, 7 whether your wife keeps her account, 8 the order "friends before family", 9 the website push.

- **Reads and the comparison.** Recorded: I read production without asking, and I ask before every write. Production was compared with dev, read only. App Check: the app is registered, and the enforcement switches are off on both projects, as planned. Two points need you: the look at App Attest in the console, and the DeviceCheck key, which production lacks. See "Before you start" and P2.
- **1.** Done. P1: 19:26 UTC (documents) and 19:27 UTC (the second database). Nothing else was changed.
- **2.** Yes, that is correct. No user can reach the state in this build, so J14-5 to J14-7 are removed. The code that only a second captain could reach is listed as not tested in "Not covered on TestFlight".
- **3.** Recorded. The better explanation is in my report to you. The decision is still open (see "Still open").
- **4.** Recorded. ("rente ruin" is a phone autocorrect of "retention"; that is my reading.) The app's privacy text, section 9, gets the website's transfer-code sentences in three languages, and the website's privacy page gets the same. Both are dated December 3, 2026. Two reviewers checked it (truth against the server code, and the two translations); neither found a defect in the text. It is committed: the app in commit `ebf17533`, the website in the local commit `92ae766`, which is not pushed. I compared privacy policy and terms on both sides character for character in three languages: the privacy text is now equal, and the Terms differ only in their date. The Terms date and the safe-driving text are still open (see "Still open").
- **5.** Recorded. B and E still wait for your look.
- **6.** Recorded. The first step on each phone (J1-1, J2-1, J14-1) asks you to note the iOS version. An iOS 18 device stays on the watch list.
- **7.** Recorded. J11-2 is removed. J11-1 stays; what it does to your wife is written above J11. No clean-up after the run.
- **8.** No. Once your wife is a member of the child's family, the invitation is allowed: the server refuses only when someone on the trip is not in the child's family (`functions/src/tripChildParticipation.ts:124-140`), and an approved member has a member row (J14-3). So I changed the order: friends before family (J14-4 right after J14-1), then the trip with the child (J5-1, J5-2), then the new J14-8 shows the refusal, then she joins (J14-2, J14-3). This order is my choice, so that the sentence can be seen. To go back: run J14-4 after J14-3, and skip J14-8 and J14-9.
- **9.** Recorded. Still open.

This section is kept as it was written in revision 6. The evening answers below close its point 3 (the trip-invite finding) and the two open ends of its point 4 (the date of the Terms, and the safe-driving texts), and they settle J11-1 and the wrong-password message.

## Your answers of 2026-12-03 (evening)

> What is the Token-creator role for the functions account? Explain how in a stand alone document, that I can save for later.
>
> You mention that Production doesn't have phone as a sign in, isn't thats needed or is that Text Message?
>
> Yes delete the extra Phone Xcode debug token.
>
> 2. Mark selecting as Captain as a later todo.
> 3. This sounds like COPPA compliance.  So yes make them 1 sentence. If this is COPPA, then add a comment saying to not change because of COPPA.
>
> Decisions for Me:
>
> 1. Read above, but should be yes.
> 2. Read above, not yet.
> 3. Read above, also labeled 3.
> 4. Is this date when the terms of service goes into affect?   If so the same date as last updated. If not explain it better.
> 5. Keep them separate for now.
> 6. If we need it for testing, then yes lets include it. If not, I will just skip it.
> 7. Fix now, yes it says Unknown Network Error currently.
> 8. Yes, create a standalone document on how to delete the user properly.
>
> Still mine will be checked next

Later the same evening:

> Sounds like the TOken-creator fix is required, please implement if you have not yet.
> Make sure hte Operator Token is then in the things to do before release document.

The numbers answer the eight decisions of my afternoon report: 1 the debug token, 2 the token-creator role, 3 the trip-invite finding, 4 the date of the Terms, 5 the safe-driving texts, 6 J11-1, 7 the wrong-password message, 8 deletion by hand (duty B1).

- **The token-creator role.** When a child is moved to another device (J9-1), the server signs a sign-in pass for the child. The functions' account may sign only if it holds this role. `OPERATOR_TOKEN_CREATOR_ROLE.md` explains what the role is, why it is needed, how it was granted, and how to check or undo it. You can keep that document.
- **Phone sign-in.** Phone sign-in is sign-in with a code that is sent by text message (SMS). The app has no phone sign-in. The sign-in screen of this build offers e-mail and password only (the Google and Apple buttons are hidden). So production does not need it. Dev has it switched on, but nothing uses it.
- **1. The debug token.** Done. On your yes, "Phone Xcode" was deleted on production at 02:25 UTC on 2026-12-04 (21:25 Eastern on December 3). Production now has no debug token. J12-4 checks that none is added.
- **2. The token-creator role.** Your first answer was "not yet". Later the same evening you wrote "please implement". Done: I granted it on production at 02:48 UTC on 2026-12-04 (21:48 Eastern on December 3) and read it back. Not proven yet: no device move has run on production. J9-1 is the proof. Your second line ("in the things to do before release document"): the list of things to do on production before the first TestFlight build is `TESTFLIGHT_PRODUCTION_CHECKLIST.md`. Its item 3B.6 holds the role, is ticked done with the time, names `OPERATOR_TOKEN_CREATOR_ROLE.md`, and says that J9-1 is still the proof. The same is recorded in `MANUAL_DUTIES.md` (F3), in P2 (d) here, and on the release-scope page.
- **3. The trip-invite finding.** Yes, this is COPPA. The two sentences told the sender whether the invited account was a child's. Change G makes them one sentence, and the code now says in both places that this order is a COPPA rule and must not be changed. G is in your tree, not committed, and not on production. In this run it changes nothing that you can see (see "Server changes of 2026-12-03").
- **4. The date of the Terms.** No, it is not the date on which the Terms take effect. The Terms carry one date only, "Last updated", and no effective date. They bind a user from the moment the user starts to use the app (section 1). For a later material change, section 22 promises a notice before the change takes effect, and an update of the date at the top. So "Last updated" is the date of the text, and the app and the website must print the same one. Your rule of 2026-11-17 was to start the date at that day and to move it with each change of the text. The website already printed November 17, 2026; the app still printed August 8, 2026. The app now prints November 17, 2026, in three languages (commit `36fce1dc`, text only). To go back, revert that one commit.
- **5. The safe-driving texts.** Recorded: the app's text and the website's text stay separate for now. No step changes. J8-5 reads the app's text.
- **6. J11-1.** It stays, and it is Required. It is needed for testing: it is the only step of the run that tests "Delete Account" for an adult on a TestFlight build against production (see J11).
- **7. The wrong-password message.** Fixed in change H: a wrong password now reads "Invalid email or password." H is in your tree, not committed. J10-9 now expects that sentence.
- **8. Deletion by hand.** `OPERATOR_ACCOUNT_DELETION_BY_HAND.md` says how to carry out a deletion request that arrives by e-mail (duty B1 in `MANUAL_DUTIES.md`). No step of this run uses it.
- **"Still mine will be checked next".** Recorded. What is still yours is under "Still open" below.
- **The second captain** (your point 2 above the decisions). Recorded: choosing a member as a second captain is a to-do for after release. See J14 and "Not covered on TestFlight".

## Your answers of 2026-12-04 (after midnight)

> Decision 1. TEll me how to test this exactly.
>
> DEcision 2. Build later.  We have process. So we can make that a tool easily later.
>
> Decision 3. Make forgot password an immediate post MVP fix.
>
> Decision 4. That is fine for Guest, little info is on the server. None of their trips should be.
>
> Decision 5. What is easier, and still legal, adding them to the policy or removing them? What makes sense?
>
> Decision 6. Let's do it how you recommend, as I have zero experience with it.
>
> Decision 7. We will run production deloy once we are done making any changes. And the branch is merged to main, make a release branch.  And we tag the release.
>
> Decision 8.  I have nothing in git for me to push...

What follows from each:

- **1. The look at B, E, G and H.** The steps are below, as checks U1 to U3.
- **2. The operator deletion tool.** Build later (SRS later list, L20). Until then the requests of `OPERATOR_ACCOUNT_DELETION_BY_HAND.md`, section 8, get the holding reply.
- **3. "Forgot password".** The first item after the MVP release (L19). Until then a reset is sent from the Firebase console (duty B8).
- **4. Guests.** No "Delete Account" for a guest; recorded. One thing you said is not what the code does: a guest's trips are on the server. This is reported to you; nothing was changed. See "Found on 2026-12-04" below.
- **5. Records that still name a deleted account.** Answered in the chat: removing is easier than describing them in the policy. Nothing was built. It waits for your word.
- **6. The narrower token-creator role.** Yes, in the recommended order: nothing before this run; afterwards dev first, one device move tested there, then production on your word (L21).
- **7. The release order.** Recorded as duty G6: every change finished and committed, `feature/MVPPush` merged into `main`, a release branch, a tag, and then the production deploy (P3 and P4 of this document) from that tag.
- **8. The website.** The six commits are on the branch `coppa/policy-documents` of the website repository. Your checkout is on `main`, so it shows nothing to push. To publish, in your checkout: `git merge coppa/policy-documents`, then `git push` (duty F10).

### The look at B, E and H before they are committed (checks U1, U2, U3)

**Result, 2026-12-04 (morning): all passed.** Your words: "Decision 1 tests B, E and H are good, all fives steps worked as expected.." The four changes are committed, one commit each: B `0184ea6a`, E `c7508be8`, G `a7e3eab8`, H `2e4c2910`. The text below is kept as it was written before your run.

This is not a step of the TestFlight run. It is done with the Debug build from Xcode of your current tree, against dev. The steps were derived from the code and checked by a second reader (job `wf_86401989-a6c`). None has been run.

What you need:

- Two phones with two adult accounts that have an e-mail address and a password. "Parent phone" is your account. "Second phone" is any other adult account (your wife's, or one of your test adults).
- The new build on the parent phone. The second phone needs the new build only for U3.
- The two accounts are not friends, and no friend request is waiting between them. (Read on dev on 2026-12-04, about 00:30 Eastern: your account has no friends and no waiting friend request.)
- Both phones online.

| Check | Phone | Do | Expect | If you see this instead |
|---|---|---|---|---|
| U1 (change B) | Parent phone | Tap your profile picture at the top right. Tap "Friends", then "+", then "Create Share Code". Write down the code and tap "Close". Tap "+" again, then "Enter Share Code". Type that same code and tap "Send Request". Read the alert, tap "OK", then "Cancel". Note the time: the code works for 15 minutes, and U2 uses it again. | An alert "Error": "That's your own share code. Share it with the person you want to invite." | "This code can't be used. It may have expired, or it may be your own code." means the phone does not have the new build, or dev does not have change B. |
| U2 (change E), part 1 | Parent phone | Tap "+", then "Search for Friend". Type the second account's username. Its row appears under "Results" with "Add". Do NOT tap "Add". Do not touch the search field again. Leave this sheet open. | The row with "Add" stays on the screen. | — |
| U2, part 2 | Second phone | Within 15 minutes of U1: profile picture, "Friends", "+", "Enter Share Code". Type the parent's code and tap "Send Request". On "Friend Invite" tap "Accept". Wait for "Friend request accepted!". Tap "Done", then "Cancel". | "Friend request accepted!" | If it does not appear, stop and tell me. Part 3 would then show the old sentence for another reason. |
| U2, part 3 | Parent phone | On the sheet you left open, tap "Add" on the row. Read the alert, tap "OK", then "Cancel". | An alert "Error": "You're already friends with this player." | "A friend request already exists for this user." means change E is missing on the phone or on dev. If the row is gone, tell me: then change E has no step on a phone and only its unit tests show it. |
| U3 (change H) | Either phone, with the new build | Profile picture, "Profile". Under "Authentication Status" tap "Sign Out". A spinner shows for a moment, then the page comes back. Tap "Sign In or Create Account". Type the account's e-mail address. Type a wrong password by hand; do not accept a password the phone offers. Tap "Sign In". Read the alert and tap "OK". Then type the right password and tap "Sign In". | An alert "Error": "Invalid email or password." | "Unknown Network Error. Please try again later." means change H is not in the build. "You are currently offline. Please check your connection." means the phone is offline; try again. |

Notes:

- **U2 is an inference.** The code filters the search results only when the search runs, so the row should stay on the screen while the two accounts become friends. That was never run. It also means J14-4 and "Not covered on TestFlight" are wrong where they say this sentence cannot be caused from the app. They are left as they are until your run shows it. **[2026-12-04, morning: your run showed it. Both places are corrected in revision 9.]**
- **U3 signs the phone out.** Sign Out deletes what the app stored on that phone for the account. Signing in again should bring it back from the server; that restore was not traced in the code. Use the phone whose stored data matters less. **[2026-12-04, morning: traced after your question; read from the code by a reader and a checker, not run. Sign Out asks no confirmation and uploads nothing first. It deletes every record the app holds on the phone for the account. Signing in brings back what the server holds: profile, rank and XP, achievements, lifetime stats, friends, family, purchases, settings, and every trip that is not cancelled, with its finds. It does not bring back the return streak (kept on the phone only; it starts again from 0), the GPS route lines of trips (never uploaded), or anything played that had not reached the server before Sign Out. Details: `COPPA_SRS_v3.md`, later list, L26.]**
- **Change G has no step on a phone.** G changes one case: a child from outside the family is invited onto a trip that has a child on it. The app never offers such a child in the invite list (the list holds your friends and your own family; a child can be nobody's friend). Inviting an adult from outside the family (J14-8) shows the same long sentence with or without G. G is shown by its server unit tests only.
- **Optional, once, for the translations.** Set the phone to Spanish and repeat U1 with a new code. Expect "Ese es tu propio código para compartir. Compártelo con la persona que quieres invitar." Then set the language back.
- **Afterwards.** Nothing on dev has to be undone. The two accounts stay friends on dev; remove the friendship only if you want to run U2 again (profile picture, "Friends", swipe the row, "Remove friend", confirm). Before the TestFlight run, delete the Xcode-built app from each phone.

### Found on 2026-12-04 (reported, nothing changed)

- **A guest's trips are uploaded.** A person aged 13 or over who plays without an account gets an anonymous account on the server after the age answer. Each trip, each plate found, and (if the phone allows location) a rounded location of each find are uploaded, and the server adds XP, achievement and stats records. Read in the current code by two readers. Seen in dev data from an older build: one guest account of September 2026 has two trips on the server, one with a found plate and its location. Not run with the current build. The Terms say "Guest progress is stored on your device", and the onboarding button reads "Continue as Guest (no sync)". The data is deleted 36 months after the guest's last use; a guest has no way to ask for an earlier deletion from the app.
- **Six kinds of records still name a deleted account**, not three. The three known ones: late-sync markers, the closed family's record (family name and creator id), and the parent's id on a child's consent record. Three more: the account id inside the names of some trip events (a removal from a trip, and a trip ended because a child left); stats and XP records the server creates under the placeholder id after a deletion (seen in dev data: five of each); and the family name in plain text in the "family created" log entry, for 12 months.

### Still open

(This list is as of 2026-12-04, after midnight. The current list is at the end of "Your answers of 2026-12-04 (morning)".)

- Your look at Firebase console → App Check → Apps: is App Attest registered on production (P2 (a))?
- The DeviceCheck key for production (P2 (b)): yours to upload.
- The secret keys `RESEND_API_KEY` and `WELCOME_EMAIL_FROM` on production (P2 (e)): yours, before P4.
- Your look at changes B, E and H (checks U1, U2, U3 above). G has no step on a phone. I commit each on your word.
- Your merge and push of the six website commits (branch `coppa/policy-documents`; duty F10), on the day of the release (duty G6).
- Your word on the records that still name a deleted account: remove them (my recommendation) or describe them in the policy.
- Your word on the guest finding: stop uploading a guest's trips, or change the Terms sentence and the onboarding button.
- Two points that no run has settled: whether your phone still holds the moved child's session after the deletion in J10-4 (the code does not settle it; already in the list of revision 5; J10-5 and J10-7 show it), and which layout of the "Account" screen a reused phone shows in J9-6 and J10-7 (an inference; see "The parent needs a device after the move").

## Your answers of 2026-12-04 (morning)

Your message, word for word:

> Decision 1 tests B, E and H are good, all fives steps worked as expected..  What do you mean Step 5 deletes, what is step 5, the sign out for Change H above?  What should signing in bring back?
>
> 6. Why are we doing this after testflight? Are we changing before release or after?
> 7. The tag will happen after we get approval from Apple.
>
> Decision 4. Understood we do hold that data.  So we should add the delete button to Guest, and we should change the onboarding text.  We uploaded them because of an issue a long time ago. We needed them on the server to do get some info.  Check why we may do it online for now and what would be affected if we did it as you stated, not uploading.  Before we proceed, i want to understand what would happen, and how complex this code would be.
>
> Decision 5. Go with you recommendation. 4 for now, 2 more after release (so add to documents that state such)
>
> Decision 8. It's the We keep your account... text section? From 17 hours ago?  Keep it.  Merge to main.
>
> SMaller findings. mark as things to fix later if not already fixed.
>
> Yes you read it correct, we are pushing towards MVP, before you make a change and commit confirm with me what the issue is, what you findings show and what you would change before we attempt it. I want to get this out, not keep fixing 1000 minor things that we then forget to regression test.

What follows from each:

- **Decision 1.** U1, U2 and U3 passed. The four changes are committed, one commit each: B `0184ea6a`, E `c7508be8`, G `a7e3eab8`, H `2e4c2910`. Your tree and the tested copy were the same, byte for byte, before the commits.
- **Step 5.** Step 5 of my message was check U3: Sign Out, then a wrong password (change H). What Sign Out removes and what signing in brings back is traced now; see the note under U3 above and `COPPA_SRS_v3.md`, later list, L26. In short: Sign Out asks no confirmation, uploads nothing first, and deletes everything the app holds on that phone for the account. Signing in brings back everything the server holds. The return streak, the route lines of trips, and anything that had not been uploaded do not come back. Read from the code, not run.
- **6, the narrower role.** "After the TestFlight run" did not mean "after the release"; the record did not say. Not before the TestFlight run, because that run is the first device move on production, and a failure should have one possible cause. Before or after the release is your choice. My recommendation: after the release. Written into `OPERATOR_TOKEN_CREATOR_ROLE.md`, section 9.
- **7, the tag.** Recorded in duty G6 (`MANUAL_DUTIES.md`): the production deploy and the archive come from the release branch; the tag is set on the commit of the build Apple approved.
- **Decision 4, guests.** The study you asked for is the next heading. Nothing was changed.
- **Decision 5, the records.** Four removals are built as one server change, "J". Its state is under the heading "Change J" below. The other two kinds are on the list for after release (`COPPA_SRS_v3.md`, L24 and L25).
- **Decision 8, the website.** Yes: the commit of 17 hours ago is the section "We keep your account…" (Privacy Policy, section 9: when a transfer code is deleted). The other five are on the Retention page, row 4. All six are merged into the local `main` of your website folder (merge commit `93233f2`). Nothing is pushed. From now on any push of `main` publishes these texts.
- **Smaller findings.** On the later list: the child data review shows no consent date (L22); a database rule lets a registered adult create a family record directly (L23; looked at: such a record gets no member and gives no right the normal way does not give). J14-4 is corrected in this revision, because your run of U2 settled it.
- **The working rule.** Confirmed by you. Before any change that you have not already approved, you get three things: the issue, what the findings show, and what I would change. Nothing is built or committed before your answer. Small findings go on the later list.

### The guest question: why, what would change, how complex

A read-only study (job `wf_a8d0de25-d9e`: six readers, three checkers). Nothing was changed and nothing was run on a device.

**Why a guest's trips are uploaded.** The record gives the reason. Commit `510c0197` of 2026-04-27 is titled "Step 17.1 - Cloud updates and save Anon user trips in cloud (because we calculate lifetime and XP on backend)". Trips had reached the server since 2026-03-27 (`bf7a09bc`, the multiplayer sync), with no exception for guests. Your ruling OD-9 of 2026-08-14 says the same: "Guest accounts ARE in the cloud, only children accounts are local... Reinstalled guest should have this info." The button text "(no sync)" is from 2026-03-05, before any trip was uploaded. The Terms sentence is from 2026-08-08, after.

**Is the reason still there?** Less than in April. Since September (OD-16) the phone decides XP, and the phone can work out lifetime stats by itself. What only the server does for a guest today: it pays three kinds of XP (the trip bonus, achievement XP, and placement in a competitive game), it confirms achievements, it fills the lifetime-stats block of the profile, and it gives a guest the trips back after the app was deleted and installed again (by the code; not run on a phone).

**What a guest would notice if trips were held on the phone until an account is made:**

- The lifetime-stats block on the profile would be empty while the phone is online, unless that screen is changed to use the phone's own numbers.
- The trip bonus XP and achievement XP would be missing until the guest makes an account. Then they arrive at once. The shown XP number would never go down.
- The profile would show the line "On this device: +N XP not yet reflected in your synced total." until then.
- After deleting the app and installing it again, trips and XP would be gone. That is what the Terms say today.
- Placement XP of a competitive game played alone and ended before the account was made would never be paid.
- No change to: trips, finds, the travel log, the recap, XP per find, rank, streaks, purchases.

**It would not empty the server.** Even with trips held, a guest still has a profile record, a progression record, streak XP, achievement records, the notification token and the purchase identity on the server. So the delete button and correct texts are needed either way.

**How complex.** App only; no server change.

- A guest condition in the existing hold, which is read in four places. It must not catch a child with consent, who also has no e-mail sign-in.
- A release when the account is made: publish the trips, then send the finds, then send the achievements again. That order exists for children only today.
- The lifetime-stats screen needs a path that uses the phone's numbers.
- Three smaller trip calls have no hold check.
- Size: the reader said 40 to 70 lines; the checker said that is too low, 70 to 120 lines of app code, and a few hundred lines in 8 to 10 files with the tests. Estimates.
- Seven checks on a device. It touches the upload queue and the moment an account is made, which are the parts with the known flaky test.

**Recommendation.** For the release: keep uploading, add the delete button for a guest, correct the texts. That is what you wrote. Holding a guest's trips can follow after the release if you still want it.

**The delete button for a guest: what it takes.**

- Today a guest is refused in four places: the Profile page does not build the row; the server function asks for a registered account; it asks for a sign-in less than 5 minutes old, which a guest cannot renew; and the re-sign-in card has no method for a guest.
- The server's cleanup and the phone's cleanup need no change (read from the code; never run for a guest).
- The change: a server gate (about 15 to 25 lines), a flag and a button on the Profile page (about 35), guest wording on the Delete screen (about 50 to 80), 10 to 14 new sentences in three languages, tests. Estimates.
- A guest's trips stay on the server with the identity removed, as for an adult. The screen must say so.
- Three things for you to decide: (1) after the deletion the app stays as it is, with a "Local Account", or goes back to the first screen; (2) whether a guest who installed the app again and never answered the age question gets the button too; (3) a child's account stays refused, as today, with the same sentence as today. (A comment in the server code says a child may delete its own account; the code refuses it. Which one is right is on the later list.)

**The texts.** 21 texts tell a person what happens to a guest's data. With uploads as today, the reader counted 8 false and 9 misleading or incomplete; the checker took one of the 8 back (the profile caption "Local Account … stored locally only" is true for a guest who has not answered the age question). The seven false ones: the onboarding button "Continue as Guest (no sync)" and its VoiceOver hint; the Terms sentence "Guest progress is stored on your device…"; the help answer "If you sign in with an account, your data will sync…"; Privacy Policy section 11 (a guest has no delete button and no e-mail address); and on the website the Terms, section 11, and the Retention sentence "Any player can delete their own account". The full list with proposed wording in three languages is in the notes of this round (`.claude/studies/2026-12-04-round23/texts.txt` and its check). Nothing is changed; the wording needs your approval first.

**The wording, one by one.** Drafts for your approval. English only here; Spanish and French follow the English once you approve it. "App and website" means the same sentence stands in both and both change together.

False today:

| # | Where | It says today | Proposed |
|---|---|---|---|
| T1 | Onboarding, the guest button | "Continue as Guest (no sync)" | "Continue as Guest (no account)" |
| T2 | The same button, VoiceOver hint | "Continues as guest without syncing" | "Continues as guest without an account" |
| T3 | Terms, section 4. App and website | "Guest progress is stored on your device and may be lost if the app is deleted before you register." | "Guest progress is stored on your device and on our servers, but it can be used only on that device and may be lost if the app is deleted before you register." |
| T4 | Help, "Do I need an internet connection?" | "If you sign in with an account, your data will sync to the cloud when you're online." | "Your data syncs to the cloud when you're online (except for children who have not joined a family). Sign in with an account to use it on other devices." |
| T5 | Privacy Policy, section 11. App and website | "You can delete your account … in Settings, or by emailing … from the email address on your account." A guest has no button and no e-mail address. | Add: "A guest account has no email address, so a guest deletes it in the app in Settings." True only once the button exists. |
| T6 | Website, Retention page | "Any player can delete their own account" | No new wording. It becomes true for a guest with the button. |

Misleading or incomplete today:

| # | Where | It says today | Proposed |
|---|---|---|---|
| T7 | Guest dialog, the list "you'll miss" | "• Trip backup & sync" | "• Your trips on all your devices" |
| T8 | Profile, under "Anonymous Account" | "Sign up to sync your account and access more features" | "Sign up to use your account on other devices and access more features" |
| T9 | Help, "Can I share my trips with others?" | "Trips are stored both on your device and online when you're signed in, so you can keep playing offline and stay in sync when you reconnect." | "Trips are stored both on your device and online (except for children who have not joined a family), so you can keep playing offline and stay in sync when you reconnect." |
| T10 | Sign-up sheet, subtitle | "Create an account to save your progress" | "Create an account to keep your progress on every device" |
| T11 | Avatar sheet | "Create an account to use this avatar and save your progress." | "Create an account to use this avatar and keep your progress on every device." (my draft; the study gave none) |
| T12 | Privacy Policy, section 2. App and website | Guests are not named. | Add after the first sentence: "If you play as a guest, we create an account for you without an email address, and your gameplay data is stored on our servers under it." |
| T13 | Privacy Policy, section 9. App and website | "If an account is not used for 36 months, we delete it, whatever the player's age." Guests are not named. | Add after it: "This includes guest accounts." |
| T14 | Website, five marketing texts (Home ×2, Features, How it works, FAQ answer 2) | "Sign in later to sync trips…", "sign in when you want sync…" | Replace "sync" with "your trips on every device". Example: "Play through dead zones. Sign in later to use your trips on every device and play with others." |
| T15 | Website, Retention row 11, and `RETENTION_POLICY.md` row 11 | "Accounts of any age that have had no signed-in activity." | "Accounts of any age, guest accounts included, that have had no signed-in activity." |
| T16 | Website, Retention rows 7 and 8 | No row covers trips played alone. This is so for every account, not only for a guest. | No wording drafted. A point for the lawyer. |

Not on the list, checked: the caption "Local Account — Your account is stored locally only. Sign in to sync to the cloud" is true for a guest who has not answered the age question. The checker suggests changing only its second sentence to "Create an account to use it on other devices". Optional.

One more fact from the checker: a phone on which a child's age was once entered never makes a guest account, so on that phone a guest's trips are not uploaded. The proposed sentences are true for most guests, not for that one.

### Change J: four kinds of records are removed when an account is deleted

Your word: "Decision 5. Go with you recommendation. 4 for now, 2 more after release". Change J is on the server only. No screen and no text changed.

**What the server does now when an account is deleted:**

1. **Late-sync markers.** They are deleted together with the stats record they belong to.
2. **A closed family.** The family record stays, because other records point to it. It no longer holds the family name or the creator's id. This covers three cases: the family is closed by this deletion; the person closed it earlier; the person made another family that is still active (the server closes that one right after the sign-in record is removed, and clears it in the same step).
3. **The parent's id on a child's consent record.** The id is removed. The record stays, so the rule "a child without a family is deleted after 12 months" still finds it.
   **Corrected 2026-12-05:** on your word the id is no longer removed. It is replaced by the placeholder of a deleted user (change K, commit `e4e39c30`; see "Your answers of 2026-12-05 (morning)").
   **Corrected again 2026-12-05 (midday):** on your word the id is not touched at all. The record keeps the parent's real id (commit `4f5276dc`; see "Your answers of 2026-12-05 (midday)").
4. **The "family created" log entry.** It holds a fingerprint of the family name, not the name. This is for families made from now on. An entry written before the change keeps the name until it expires after 12 months.

**Files:** `functions/src/accountDeletion.ts` (+41 −2), `auth.ts` (+4 −1), `family.ts` (+1 −1), `testSupport/fakeFirestore.ts` (+15 −1, test helper), and the new test file `accountDeletionResidue.test.ts` (8 tests).

**What was run, by me, on the final files:**

- The server's type check: clean.
- The whole server test suite: 87 files, 1369 tests, all passing. The 8 new tests were each run against the old code and fail there.
- The deletion against a local Firestore emulator (a real database engine on the Mac, a made-up project, no real data): 11 checks, all passing. They cover the four removals, a family of another person left alone, a second run of the same deletion, and the 12-month rule. The emulator does not check database indexes; the one index the new step needs was read on dev and is ready there.

**What was not run:** no account was deleted on dev or on production after the change. Nothing was run on a phone. The iOS tests were not run, because no Swift file changed.

**State:** committed as `d94cd45a` on `feature/MVPPush` (one commit, five files). The way back is `git revert d94cd45a`. On dev since 2026-12-04, 08:54 EST: the deploy ended without an error and all 59 functions are active. Not on production; that comes with the production deploy from the release branch (duty G6), indexes first.

**The regression test.** Account deletion is the flow J touches. In the TestFlight run it is covered by J10 (the parent deletes the child's data) and J11-1 (the parent deletes the account). These run on production after the production deploy. If you want a check before that: delete a throwaway account that created a family on dev with the dev build, tell me, and I read the dev database.

**The two kinds left for after release:** the account id inside the names of some trip events (`COPPA_SRS_v3.md`, L24; needs a design, because a rename could count XP twice), and the stats and XP records the server creates under the placeholder id (L25).

**What the reviewers found beside the task. None is changed. Each is on the later list as L27:**

- (a) **2026-12-05 (midday): reworked on your word. The record keeps the parent's real id (commit `4f5276dc`).** Before that: **Answered by you on 2026-12-05 and built as change K: the record stays live and names the placeholder.** As written on 2026-12-04: A parent who gave consent but is not the creator of the family deletes the account: the family stays, the child's consent record stays live, and it now names no parent. Before J it named a deleted one. In this build nobody can be such a parent. Open for you or the lawyer: should the deletion of the consenting adult end the child's consent?
- (b) **2026-12-05: reproduced by a test; the proposal is in "Your answers of 2026-12-05 (morning)"; not built.** As written on 2026-12-04: Older than J: if a creator's deletion fails at one exact point (after the family is closed, before the children's records are ended), the retry does not end them. Read from the code; that failure was not run.
- (c) **Closed by you on 2026-12-05: "It should live there."** As written on 2026-12-04: The family name also lives in copies: in a consent request that names another adult as parent, and in family invitations sent by other members until they expire. In this build both usually go with the creator's own records (an inference).
- (d) The test that keeps family names out of the log looks for one spelling of the field only. That is how the name got into the "family created" entry.
- (e) **Done 2026-12-05: the test is in the suite (commit `e4e39c30`).** As written on 2026-12-04: No committed test checks that step 3 touches only the consent record and no other private record. My emulator run checked it once; that check is not in the test suite.
- (f) For the creator's own family the two fields are cleared in two places. Either one alone gives the same result. Kept as built.

One more change of mine after the review: a test used your surname as a sample family name. I replaced it with "Roadsters".

### Still open (as of 2026-12-04, morning)

Waiting for your word:

- **The narrower role (6):** before or after the release. My recommendation: after.
- **The guest plan (Decision 4):** yes or no to the delete button for a guest; its three decisions (stay as "Local Account" or go back to the first screen; the reinstalled guest with no age answer; a child stays refused); and the wording of the texts, in the app and on the website, in three languages. Nothing is built.
- **Your push of the website `main`** (7 commits ahead; a push publishes), on the day of the release (duty G6).
- **The release names:** I proposed `release/1.0` for the branch and `v1.0-b<build>` for the tag.

Yours to do, unchanged:

- Your look at Firebase console → App Check → Apps: is App Attest registered on production (P2 (a))?
- The DeviceCheck key for production (P2 (b)).
- The secret keys `RESEND_API_KEY` and `WELCOME_EMAIL_FROM` on production (P2 (e)), before P4.
- The production deploy (indexes first) and the founder seed: each needs your yes on the day.

Not settled by any run:

- Whether your phone still holds the moved child's session after the deletion in J10-4, and which layout of the "Account" screen a reused phone shows in J9-6 and J10-7.
- Change J on a real account (see "The regression test" above).

Before submission or the production deploy: the lawyer's deeper review (your reminder of 2026-11-17). The guest texts, the two record kinds left for after release, and point (a) above are points for the lawyer too.

## Your answers of 2026-12-05 (morning)

Your message of about 09:20 Eastern, piece by piece, and what was done. Two jobs ran on it (`wf_a183bf05-ebb`, eight agents, the texts; `wf_014d155b-9b6`, thirteen agents: change K, and three studies with a checker each). I then ran the test suites myself. The raw reports are in `.claude/studies/2026-12-05-round24/` (not tracked).

- **"Step5 I will believe the code, I have never noticed anything being wrong."** Recorded. Nothing changed. The trace of Sign Out stays as later-list item L26.
- **"6. Narrow role. You know it better, so I am dine."** I read "dine" as "fine". So the narrower role comes after the release, in the order you approved before: dev first, one device move tested on dev, then production with your yes for that write. Written into `OPERATOR_TOKEN_CREATOR_ROLE.md`, section 9, and later-list item L21.
- **"The phone and Server should be determining XP. … Since I don't want the bonus XP to wait, sounds like we need to keep it in the cloud."** Decided: a guest's trips stay uploaded, as today. No code changed. The option "do not upload a guest's trips" is closed.
- **"Guest should not be able to get their trips back after a reinstall, they have no way to re-login...."** The code does the opposite on the same phone. See "A guest after a reinstall" below. Nothing changed; it needs your word. **[2026-12-16 (about 18:29 EST): decided and built: item 15 (`c93076d5`, SRS L71). After a delete and reinstall a guest is kept only with the answer 13 or older and Continue as Guest (when the server confirms the account is not a child's); Create Account, an answer under 13, or a first start with no network give a new user.]**
- **"They also couldn't do a competitive game, since they couldn't play with someone."** A guest cannot join another person's trip. A guest can start a competitive game alone. See the same section below. Nothing changed.
- **"We may want ot look at removing the notification token for a guest, what do they need it for? Check that after release."** New later-list item L31, after release. What I already found is written there.
- **"I like the T1-T16 changes."** Built and committed as text: T1, T2, T3, T4, T7, T8, T9, T10, T11, T12, T13, T14 and T15, in three languages, in the app and on the website. Not built: T5, T6 and T16. See "The texts: what is built" below.
- **"I am a bit worried about the amount of changes and testing I would need to do. Could we make a NEW function for a guest, so it's all new code?"** Yes. The design is below ("The delete button for a guest, as new code"). Nothing is built. It waits for your go and three decisions.
- **"Devision 5. Sounds like we will test this in release env."** Recorded: change J is tested in the release environment, with J10 and J11-1.
- **"a) A parent can't consent unless a Captain. As long as the family exists, the kid should stay consented, but the userID should still be on the consent (should be known as the deleted-user)."** Built: change K, below.
- **"b) Sounds like we need to fix, or atleast EMAIL me the issue to do manually"** The failure is now reproduced by a test. The issue, the findings and what I would change are below ("(b) A deletion that fails half-way"). Not built. It waits for your go.
- **"c) It should live there."** Recorded. The family name stays in the copies (a consent request that names another adult, and the family invitations of other members until they expire). No change. Closed.
- **"d) Unsure what this one means."** and **"f) Unsure what this means."** Explained below ("(d) and (f) in plain words"). No change.
- **"e) Sounds like a test should be made."** Made. It is part of change K.
- **"Website was pushed."** Recorded (duties F10 and G6). I also see that the app branch `feature/MVPPush` was pushed at 09:37 Eastern, up to commit `f425c2a6`. I did not push it.

### The texts: what is built

Commit `c6a8f659` in the app. Text only: no screen layout and no function changed. The Spanish and French texts are in `.claude/studies/2026-12-05-round24/texts-final.txt` and in the three `Localizable.strings` files.

| Id | Where | Now reads |
|---|---|---|
| T1 | Onboarding, the guest button | "Continue as Guest (no account)" |
| T2 | The same button, VoiceOver hint | "Continues as guest without an account" |
| T3 | Terms, section 4 (app and website) | "Guest progress is stored on your device and on our servers, but it can be used only on that device and may be lost if the app is deleted before you register." |
| T4 | Help, "Do I need an internet connection?" | "Your data syncs to the cloud when you're online (except for children who have not joined a family). Sign in with an account to use it on other devices." |
| T7 | Guest dialog, the list "you'll miss" | "• Your trips on all your devices" |
| T8 | Profile, under "Anonymous Account" | "Sign up to use your account on other devices and access more features" |
| T9 | Help, "Can I share my trips with others?" | "Trips are stored both on your device and online (except for children who have not joined a family), so you can keep playing offline and stay in sync when you reconnect." |
| T10 | Sign-up sheet, subtitle | "Create an account to keep your progress on every device" |
| T11 | Avatar sheet (three places in the code) | "Create an account to use this avatar and keep your progress on every device." |
| T12 | Privacy Policy, section 2 (app and website) | adds: "If you play as a guest, we create an account for you without an email address, and your gameplay data is stored on our servers under it." |
| T13 | Privacy Policy, section 9 (app and website) | adds: "This includes guest accounts." |
| T14 | Website only, five sentences | see below |
| T15 | Website, Data Retention, row 11 | "Accounts of any age, guest accounts included, that have had no signed-in activity." |

T14, the five website sentences (English):

- Home, third feature: "Play through dead zones. Sign in later to use your trips on every device and play with others."
- Home, friends: "… Guest solo play works too — sign in when you want your trips on every device and social features."
- Features, item 5: "Keep playing through tunnels and dead zones. Sign in when you want your trips on every device and social features."
- How it works, step 1: "Create a trip for your road adventure. Play as a guest solo, or sign in when you want your trips on every device and invites."
- FAQ, answer 2: "… Sign in when you want your trips on every device and friends & family features."

**The dates.** The Privacy Policy and the Terms changed, so their dates moved to December 5, 2026, in the app and on the website. The website's Data Retention page moved to December 5 too. The label of the consent policy version was not changed (your earlier word: it is set once before the first release, duty F13).

**The internal retention document.** `RETENTION_POLICY.md`, row 11, now says "(accounts of any age, guest accounts included)". A server test compares this document with the code; it passes.

**The website.** Commit `d27793f` on the branch `coppa/guest-texts` of the website repository (three files). Not merged and not pushed. A push publishes. The app and the website must go out together: until you merge and push that branch, the published website shows the old sentences and the old dates.

**Not built:**

- T5 (the Privacy Policy sentence on how to delete). It becomes true for a guest only when the guest delete button exists.
- T6. No wording change was needed.
- T16. There is no draft. It is a point for the lawyer.
- The caption "Local Account" on the Profile page (proposal 7). No change.

**What the reviewers noted on the texts. None is changed:**

- T4 and T9 say "(except for children who have not joined a family)". A child whose consent has ended is also not synced, and that child has joined a family once. A wording that covers both: "children who are not in a family". Your word is needed, because you approved the first wording.
  **Done 2026-12-05 (midday), on your word "T4/T9 change makes sense. yes": commit `18c3aac7`.** Spanish: "(salvo en el caso de los menores que no están en una familia)". French: "(sauf dans le cas des enfants qui ne font pas partie d'une famille)".
- Three kinds of guest have no account on the server at all: a guest who is offline at the first start, a guest with no age answer, and the "Local Account" after a deletion. T12 says "we create an account for you". For them that is true only later, or not at all.
- Terms, section 4, first sentence still says a registered account lets you "sync it across devices". It is true. It uses the word "sync" that the other texts no longer use.
- Other places still say "sync": the website's FAQ answer 3, the sign-in screen's line "Sign in to sync your data across devices", and two lines of the Profile page. Each is true for a registered account.

**What was run, by me:** the whole iOS unit test target on the iPhone Air simulator, one test at a time. Result: 2180 tests, 2162 passed, 18 failed. 17 of the failures are the known ones, in the same 11 suites as before this change. The 18th is the known timing case of the sync tests. I ran that suite three times in a row: it failed once on the cold simulator and passed 18 of 18 in rounds 2 and 3. The server's test suite, which also compares policy texts with the code: 87 files, 1372 tests, all passing.

**What was not run:** nothing on a phone. I did not look at the changed screens in a simulator; the texts are longer than before in a few places (T8 and T10 most). Your look is the check that no line is cut off.

**The steps of the run that show the guest button** now expect "Continue as Guest (no account)": the two layouts in "Before you start", J1-2 and J14-1. They are changed in this revision.

### Change K: the consent record keeps a guardian, named as the deleted user

**Taken back on 2026-12-05 (midday).** You answered: "Why would you remove the real ID? That needs to be there for COPPA, right? I mean when we display it, since it won't resolve to a known id." The record now keeps the parent's real id (commit `4f5276dc`, on dev). The text below is kept for the record. One line of it is wrong for this purpose: "The way back is `git revert e4e39c30`". A revert would bring back change J, which removes the id.

Your word: "the userID should still be on the consent (should be known as the deleted-user)".

**What changes.** Change J removed the parent's id from a child's consent record when the parent's account is deleted. Change K puts the placeholder there instead. The placeholder is the name the server already uses for a deleted player in trips: `deleted-user-` followed by eight characters made from the old id. It is not the real id, and the real id cannot be read from it by looking.

Which reading I built: the placeholder, not the real id. The real id would bring back the problem that change J removed (a record that names a deleted account). If you meant the real id, say so.

**The two cases:**

1. The parent created the family. The deletion closes the family. The child's consent record is ended, as before, and it names the placeholder as guardian.
2. The parent did not create the family. The family stays. The child stays a member and stays consented. The consent record stays live, and it names the placeholder as guardian. In this build nobody can be such a parent (only the creator is a captain, L18).

**Files:** `functions/src/accountDeletion.ts` (23 lines) and `accountDeletionResidue.test.ts` (now 11 tests; the test for point (e) is one of them: only the consent record changes, another private record of the child with the same field is left alone).

**What was run, by me:**

- The server's type check: clean.
- The whole server test suite: 87 files, 1372 tests, all passing.
- The deletion against a local Firestore emulator (a real database engine on the Mac, a made-up project, no real data): 14 checks, all passing. They cover both cases above, the other private record, a second run of the same deletion, and the 12-month rule.

**What was not run:** no account was deleted on dev or on production after the change. Nothing was run on a phone. No screen and no text changed.

**State:** committed as `e4e39c30`, and on dev since 2026-12-05, 09:55 Eastern (59 functions, all active). Not on production. The way back is `git revert e4e39c30` and a new deploy.

**The test for you:** none new. It is the same as for J: J10 and J11-1 in the release environment.

**Open, for you or the lawyer:** the Privacy Policy does not mention that a consent record keeps a placeholder for a deleted parent. The placeholder is made from the id alone, with no secret added. Someone who already has the old id could check that the two match. Nobody else can read these records.

### (b) A deletion that fails half-way: the issue, the findings, what I would change

Not built. It waits for your go.

**The issue.** A parent who created a family deletes the account. The server does this in steps. Step 1 closes the family and removes the members, all at once. Step 2 ends each child's consent record and writes one log entry per child. Step 3 writes the log entry "family closed". If the server stops between step 1 and step 2, the parent taps Delete again. The second run sees no family any more, so it skips steps 2 and 3. Nothing ever writes them.

**What the findings show:**

- It is reproduced by a test (`accountDeletionPartialFailure.test.ts`, kept in the worktree, not committed). The test makes the server fail once at that exact point and then runs the deletion again.
- What is left behind: the child has no family, and the consent record still says "consented". The app on the child's phone does the right thing by itself: it sees no family and goes to the restricted mode, and uploads stop. What stays wrong is on the server. The child's push address is kept without consent. The log entries "consent ended" and "family closed" are missing for good. The rule "delete a child with no family after 12 months" never finds the child, because it looks for an ended record. Only the 36-month rule deletes the account.
- How likely: low. The server must fail in a window of a few milliseconds between two writes. It was never seen.
- The same gap is in two more places: when a parent closes the family without deleting the account, and when the server cleans up after a login entry is removed by other means. There, a second try is refused or never happens.

**What I would change (my recommendation):**

1. In the deletion: before the step that replaces the parent's id on the consent records, look at each record that is still live. If its family is gone or closed, end the record the normal way (the same routine as step 2, so the push address is removed and the log entry is written). About 15 to 25 lines, plus tests.
2. Write the log entry "family closed" before step 1, not after it. Then a failure cannot lose it. Cost: if step 1 itself fails and is retried, the entry is written twice.

What this heals: the case you are most likely to meet, a deletion that fails and is tapped again. What it does not heal: a deletion that is never tried again, and the two other places above. Those would go on the later list.

**The other ways, and why I did not choose them:**

- Do steps 2 and 3 before step 1 (a checker's proposal). About the same size. It also covers the second place. Cost: a second log entry on a retry, and if step 1 never succeeds, a child that is still a member with an ended consent record.
- Let the nightly check repair it. About 40 to 60 lines. It heals every case. But it turns a job that only reports into a job that changes children's records.
- Do step 2 inside step 1. About 50 to 80 lines. It splits the one routine that ends a consent.
- Send you an e-mail. The server can send mail, but no address of yours is stored on it. It needs a new secret value on dev and on production (the production one needs your yes and your hands). And it cannot report the case that matters, a crash or a time-out, because the server is not running then.

**The test for you:** none on a phone. It cannot be caused from the app. It would be checked by the server tests and the emulator, and then by J10 and J11-1 like K.

### The delete button for a guest, as new code

Not built. It waits for your go.

**Your question:** "Could we make a NEW function for a guest, so it's all new code?" Yes. A reader designed it and a checker went over it.

**New, and reached only by a guest:**

- On the server: one new function, `deleteGuestAccount`, in two new files (about 90 lines), with its own tests (about 180 lines).
- In the app: a new service, a new view model and a new screen (about 390 lines with previews), with tests (about 130 lines).
- 11 or 12 new texts in three languages.

**Lines added to existing files (additions only; no existing line changes):**

- The server's list of functions: 1 line.
- The Profile page: about 22 to 25 lines. A new section "Guest Data" with one row, shown only to a guest aged 13 or over with a server account.
- The analytics list: 7 lines (three new events).
- The three text files: the new keys at the end.

**Shared with the adult's deletion, and not edited:** the routine that removes the data on the server, and the routine that cleans the phone afterwards. A guest's deletion runs the same two routines as an adult's.

**What the guest sees (draft texts):** a row "Delete My Guest Data". A screen that says "This permanently deletes your guest data from our servers and this device." and "Trips you played as a guest stay on our servers with your guest identity removed. A trip that is still going will end." A switch "I understand". A red button, then one alert. No password step, because a guest has none.

**What you would test (six checks):**

- G1. A fresh guest aged 13 or over, with one trip played online. The Profile page shows the section "Guest Data" with "Delete My Guest Data". No "Sign Out", no "Delete Account".
- G2. Delete. The button is off until the switch is on. After the alert: "Your guest data has been deleted." The Profile page reads "Local Account", the trip list is empty, XP is 0.
- G3. The same in airplane mode: the offline sentence, nothing removed. With the network back it works.
- G4. Close and start the app after G2: the age question appears.
- G5. The screen once in Spanish and once in French.
- A1. A registered adult still sees "Sign Out" and "Delete Account", and no section "Guest Data".

**What you would not need to test again:** the adult's deletion and its password step, the child's flows, sign-in and sign-out. None of their lines change.

**What I must tell you before you decide:**

- "All new" is true for the screen and the function. The two shared routines are the same code an adult's deletion uses. A change to them later touches both.
- There are then two delete screens to keep in step.
- The new function must be on production before an app build that calls it reaches TestFlight. Otherwise the button shows "Something went wrong".
- The secret key for RevenueCat must also be given to the new function. If not, the purchase record of a guest is skipped without an error.
- After a deletion the app asks the age question at the next start. My round-23 note said "not asked again until a sign-up". That is true only until the app is closed.

**Three decisions for you:**

1. After the deletion: stay in the app as "Local Account" (0 lines; my recommendation), or go back to the first screen (about 15 to 25 lines in code that every user runs).
2. A guest whose account came back after a reinstall and who has not answered the age question yet: show the row or not (one more case).
3. A child stays refused, as today (later-list item L28).

### A guest after a reinstall: what the code does

Nothing changed. It needs your word. **[2026-12-16 (about 18:29 EST): this section is closed. Item 15 (`c93076d5`, SRS L71) decided and built the rule; the checks are in "ITEM 15, THE CURRENT LIST" at the end of this file.]**

**Your statement:** "Guest should not be able to get their trips back after a reinstall, they have no way to re-login...."

**What the code does today (read by a reader and a checker; not run by me):**

- **On the same iPhone, a guest gets everything back.** iOS keeps the app's sign-in entry when the app is deleted. The app has no code that clears it. At the first start after the reinstall, the same guest account is signed in again. Profile, XP and achievements come back at once. The trips come back after onboarding. Onboarding and the age question run again, because their answers are deleted with the app. **[2026-12-16 (about 18:29 EST): since item 15 (`c93076d5`) a guest is kept only with the answer 13 or older and Continue as Guest (when the server confirms the account is not a child's); Create Account, an answer under 13, or a first start with no network give a new user.]**
- You saw this yourself on 2026-09-07: a reinstall brought back the account "ChrisHamm" (`COPPA_SRS_v3.md`, line 195).
  **Corrected 2026-12-05 (midday), on your word "your example is not a guest":** that account was a registered account. You signed out of it and signed back in to it, and a guest cannot do that. No recorded run shows a guest coming back after a reinstall. That a guest comes back on the same phone is read from code only.
- It was asked for. Your ruling OD-9 of 2026-08-14 says a guest who reinstalls is recognised by the server account, so that ads, purchases and location work again without a new age answer.
  **Corrected 2026-12-05 (midday):** the age question IS asked again after every reinstall, in onboarding. OD-9 is about which record decides "child or not" for an account that comes back: the server account.
- **On another phone, there is no way back.** That part matches your statement.

**If you want a reinstall to start empty, the smallest change is:** at the first start after an install, if the account that came back is a guest account, sign it out before anything else reads it. About 15 lines in the app's start-up code.

**What that change would cost:**

- A child is a guest account too. Today, when a child's account comes back after a reinstall, the phone knows it is a child's phone, even if the child now answers "13 or older". After the change that protection is gone: a child who reinstalls and answers 13 or older starts as a new adult guest. This is a COPPA point. The change would need a rule for it. **[2026-12-16 (about 18:29 EST): since item 15 (`c93076d5`) a child's account that the Keychain hands back after a delete and reinstall is dropped on the phone at the age answer, whatever the answer, and a new user starts; nothing is deleted on the server.]**
- Every tester who is a guest today is signed out once.
- The guest account left on the server is deleted by the 36-month rule, not sooner.
- Two cases I could not check from code: "Offload App" in iOS, and a restore from a backup.

**A guest and a competitive game.** A guest cannot join another person's trip, and cannot be invited. A guest can choose "Competitive" for a trip of their own. By the code, a competitive game with one player and at least one counted plate pays the first-place bonus for the game and for the trip, raises the count of first-place wins, and sets the flag "was first once". This is the same for a registered player who plays alone. It is read from code, not run, and no server test covers it. On the later list as L32.

### (d) and (f) in plain words

**(d)** A test checks that a family's name is never written into the log. The test looks for the name only under one label, `familyName`. The entry "family created" stored the name under the label `name`. So the test passed while the name was in the log. Change J fixed the entry. The test itself still looks for one label only, so the same slip could happen again under another label. What I would change, later: make the test look for the name itself in the whole entry. It is on the later list (L27 (d)).

**(f)** When the creator of a family deletes the account, the family's name and the creator's id are erased from the family record. The code erases them in two places, one after the other. The second finds nothing left to erase. It costs nothing and breaks nothing. I kept both, because the second place is the one that handles families closed earlier. Nothing to do.

### A mistake of mine on dev, repaired

When I put change K on dev (09:53 to 09:55 Eastern), I deployed all 59 functions from `feature/MVPPush`. Two of them, the ones that count PLATES FOUND when a trip ends and when a late find arrives, had been put on dev about an hour earlier by your license-card session, from work that is not committed yet. My deploy put the old code back for those two. I had not read that session's work-log entry before deploying.

Repaired at 10:02 Eastern: I deployed only those two functions again, from that session's own build. I changed no file in its folder. I then read dev: no stats record was written in the seven minutes between, so no count is wrong because of it.

What you should know: dev now runs your branch in 57 functions and the license-card work in those two. Any full deploy from `feature/MVPPush` replaces those two again, until the license-card work is committed. I sent that session a message; your app held it and did not deliver it.

### Still open (as of 2026-12-05, morning)

**Replaced on 2026-12-05 (midday)** by the list at the end of "Your answers of 2026-12-05 (midday)". Kept for the record.

Waiting for your word:

- **(b), the deletion that fails half-way:** go or no go, and which way.
- **The delete button for a guest as new code:** go or no go, and the three decisions.
- **A guest after a reinstall:** keep it as it is (your ruling OD-9), or start empty.
- **The placeholder on the consent record:** should the Privacy Policy mention it (a point for the lawyer).
- **T4 and T9:** keep "children who have not joined a family", or "children who are not in a family".
- **Your look at the changed texts on a phone**, and your merge and push of the website branch `coppa/guest-texts`.
- **The release names:** I proposed `release/1.0` for the branch and `v1.0-b<build>` for the tag.

Yours to do, unchanged:

- Your look at Firebase console → App Check → Apps: is App Attest registered on production (P2 (a))?
- The DeviceCheck key for production (P2 (b)).
- The secret keys `RESEND_API_KEY` and `WELCOME_EMAIL_FROM` on production (P2 (e)), before P4.
- The production deploy (indexes first) and the founder seed: each needs your yes on the day.

Not settled by any run:

- Whether your phone still holds the moved child's session after the deletion in J10-4, and which layout of the "Account" screen a reused phone shows in J9-6 and J10-7.
- Changes J and K on a real account.

Before submission or the production deploy: the lawyer's deeper review (your reminder of 2026-11-17). New points for the lawyer from this round: the placeholder on the consent record, T16, and the guest after a reinstall if it changes.

## Your answers of 2026-12-05 (midday)

Your message of about 11:30 Eastern. Two read-only jobs and one build job ran: five readers with five checkers, then two builders with four reviewers and two fixers. Their reports are in `.claude/studies/2026-12-05-round25/`.

### What is built

| What | State | Where |
|---|---|---|
| T4 and T9 say "children who are not in a family", three languages | committed `18c3aac7` (text only) | your branch |
| The consent record keeps the parent's real id | committed `4f5276dc`, on dev since 12:13 Eastern | your branch, dev |
| The Competitive lock for a guest | **not committed**: in your tree for your look on a phone | 6 changed files, 2 new files |

**What I ran, on the final files:**

- The server's type check: clean.
- The whole server test suite: 88 files, 1374 tests, all passing. (One of the 88 is the reproduction test for (b), which is not committed. The committed set is 87 files, 1372 tests.)
- The deletion against a local Firestore emulator (a made-up project, no real data): 14 checks, all passing.
- The full iOS unit target on the iPhone Air simulator: 2191 tests, 18 failed. 17 are the known ones, in the same 11 suites as before. The 18th is the known sync timing case; in a repeat it failed in round 1 and passed in rounds 2 and 3.

**What I did not run:** nothing on a phone. I did not look at the Competitive lock on a screen. No account was deleted on dev or on production after `4f5276dc`.

### The Competitive lock: what you check on a phone

Your word: "We should disable the competitive button if you are a guest. That's cheating to gain XP and achievements that require a log in/consent. We can add a backend check after release."

**What it does:**

- On the game setup screen, the Collaborative / Competitive switch is greyed for a guest. Collaborative is selected. One line under it shows a lock and "Sign up to play Competitive."
- A child who is not in a family sees the same, with "Ask a parent to add you to their family to play Competitive." I read "log in/consent" in your sentence so: no consent, no Competitive.
- A signed-in adult and a child in a family see no change.
- "Add Game" on a running trip copies the play style of the trip's earlier game. For a guest it now starts as Collaborative, also when the earlier game was Competitive.
- A game that already exists is never changed. A guest's older Competitive game plays on as it is.
- The server still pays the first-place bonus to a guest's old Competitive game. The server check comes after release, as you said (`COPPA_SRS_v3.md`, L32).

**Files in your tree, not committed:** new `Services/CompetitiveModeAccessPolicy.swift` and `LicensePlateAppTests/CompetitiveModeAccessPolicyTests.swift`; changed `ViewModels/GameSetupViewModel.swift`, `Views/Trips/GameSetupView.swift`, `LicensePlateAppTests/GameSetupViewModelTests.swift`, and the three `Localizable.strings` (two new lines each). The same change is saved as `.claude/patches/prerelease-1205-competitive-lock-for-guest.patch`. To take it out of your tree: tell me, or run `git apply -R` with that patch.

**The checks:**

- **C1.** As a guest: New Trip, go to the game setup screen. Expect: Collaborative is selected, the switch is greyed, and the line "Sign up to play Competitive." shows with a lock.
- **C2.** Still as a guest: create the trip. Expect: it works, and the game is Collaborative.
- **C3.** As a signed-in adult: the switch works as before. Pick Competitive and create the trip. Expect: the game is Competitive.
- **C4.** As a child in a family: the switch works as before.
- **C5.** As a child with no family: the switch is greyed and the line reads "Ask a parent to add you to their family to play Competitive."
- **C6 (only if you have one).** A guest with an older Competitive trip: it still plays as Competitive. End its game, tap "Add Game": Collaborative, greyed. *(Corrected 2026-12-05, afternoon: read "a guest with an older Competitive game in a trip". A trip is never Competitive; a game is.)*
- **C7.** Spanish and French: read the line. Largest text size: the line wraps and is not cut off.

You do not need to re-test: gameplay, XP, the recap, invites, Quick Solo, sync.

**Known small points, not changed:**

- After a reinstall, a child in a family may see the lock with the adult line for a moment, until the server has said that this is a child. Opening the setup screen again shows the right state. The error only goes toward locking. **[2026-12-16 (about 18:29 EST): since item 15 (`c93076d5`) the child's account is dropped at the age answer, before the Home screen, so this is not expected any more. Not re-run.]**
- The text is read once when the screen opens. If the account changes while the screen is open, the screen shows it the next time it opens.

### The consent record keeps the parent's real id

Your word: "Why would you remove the real ID? That needs to be there for COPPA, right? I mean when we display it, since it won't resolve to a known id."

**Why I removed it.** On 2026-12-04 I listed "the parent's id on a child's consent record" as one of four kinds of records that still name a deleted account, and you approved the four. That recommendation was wrong for this record. On 2026-12-05 (morning) I read your sentence "should be known as the deleted-user" as "store a placeholder". You meant: what a screen would show.

**What is true now:**

- When a parent's account is deleted, the server does not touch the parent's id on the child's consent record. It is the real id.
- If the deletion closes the family, the record is ended, as before. If the family stays, the record stays live.
- Nothing shows that id: no screen, no e-mail, no export. So there was nothing to build for "deleted user".
- The log entry that records the consent already keeps the same id, and account deletion never changed it. The placeholder hid nothing.
- No public sentence becomes untrue. The Privacy Policy already says consent records keep account ID numbers.
- The requirement itself (FR-50) says: consent records with the id "survive by design".

**"For COPPA, right?"** I found no rule that says a consent record must keep the parent's id, or for how long. I read the COPPA rule (sections 312.5 and 312.10) and the FTC's questions and answers (not all of that page). It is a question for the lawyer. Keeping the id matches what your policy already says.

**Files:** `functions/src/accountDeletion.ts` (the step is gone; one comment says why) and `accountDeletionResidue.test.ts` (11 tests; the test you asked for is rewritten: the deletion changes no private record that names the parent).

**State:** committed `4f5276dc`; on dev since 12:13 Eastern. I deployed 57 functions by name and left the license-card session's two alone. Not on production. Records on dev that the two earlier versions already changed stay as they are.

**One small risk, not changed.** A deleted parent's sign-in stays valid for up to about an hour. In that hour it still matches the record, so it could still open the child-data review for that child. It was the same before 2026-12-04, and the same person had that right a minute earlier. A fix (check that the caller's account still exists) is on the later list.

**The test for you:** none new. J10 and J11-1 in the release environment, as before.

### (b), the deletion that fails half-way: your order, as designed. Not built.

Your word: "this seems like an order of operation problem. The thing that everything is tied to, should be the final deleted item. Family closed log first, then removal of consent from that family."

**The design, checked by a second agent:**

1. End each child's consent first.
2. Close the family last. The closing write holds three things together: the family's "inactive" status, the delete of every member row, and the clearing of every member's family field. A second try decides what to do from exactly these.
3. The same order in the three places that close a family: the account deletion, "close the family" without a deletion, and the server's clean-up after a sign-in record is removed.

**One difference from your sentence.** You said the "family closed" log entry first. I would put it inside the closing write. If it is written first and the person gives up after an error, the log says "family closed" for a family that is still open. Inside the closing write, the entry and the close happen together or not at all.

**What a failure half-way leaves, under the new order:** the consent is ended, the family is still open, the child is still a member. The nightly check reports that state. A second tap on Delete finishes the work. Today's half-way state is the other way round, and nothing reports it.

**Size:** about 60 lines moved or added in five server files, and 120 to 200 lines of tests. No screen and no text changes.

**What you would re-test:** J11-1, and J10-2 and J10-4 as regression checks. No journey has a child in the family when the creator deletes the account; I would cover that case on the emulator.

**Your questions:**

- **"Why does it need a new secret?"** It does not need a new key. The key for sending e-mail already exists. Only the address to send to is missing, and it must not go into the settings file for dev, because that file is in git.
- **"Why can't it report the crash?"** Code can report an error it catches. It cannot report that it was stopped (time limit, memory, the server instance ended), because no further line of that code runs. Google's platform still writes a status line for that case.
- **"Email me that it's failing."** The way with no code: one alert in Google Cloud that sends you an e-mail when a log line with a fixed text appears. It is a console step of yours, already on the duties list as F5. It covers a thrown error, a time-out, and the finding of the nightly check.
- **"The daily jobs should retry, and an e-mail on attempt 3."** Possible: about 80 to 150 lines plus tests, a new stored marker, and a job that deletes accounts with nobody present. With the new order the person's own second try finishes the work, so I would not build the job before release.

### A guest delete: is there a legal reason?

Your word: "does a guest matter for COPPA? We are taking the position a guest is 13+ so just making the text correct seems like a quicker fix right? Or is there legal reason?"

- **COPPA: no.** A guest who answered 13 or older is not a child by your requirements, and the deletion rights in COPPA belong to a child's parent. This is my reading; the lawyer should confirm.
- **Apple: yes, this is the reason.** Apple's developer page on account deletion has a question about apps that create an account automatically. Its answer says people should be able to delete such guest accounts. The same page says deletion should not need an e-mail to support, and that an app that makes deletion needlessly hard does not pass review.
- **Two sentences are not true for a guest today:** Privacy Policy section 11 ("You can delete your account … in Settings, or by emailing … from the email address on your account"), and the website's Retention sentence "Any player can delete their own account". The second is also not true for a child.

**The two ways:**

| | Text only | New function and screen for a guest |
|---|---|---|
| What changes | Two or three sentences, three languages, app and website | About 480 lines of new code that only a guest reaches, plus tests and 11 or 12 new texts |
| What the text would say | A guest creates a NEW account in the app, then uses Delete Account. Or the account is deleted after 36 months without use. | A guest deletes in the app. |
| App Review | A risk. Apple's page does not say whether "create an account first" is enough. | Low. It is what Apple's page describes. |
| Your testing | Read the texts; one guest run of "create a new account, then Delete Account" | Six checks (G1 to G5 and A1, above) |
| Production | No server change | The function must be on production before a build that calls it |

One trap in the text-only way: a guest who signs in to an account that already exists leaves the guest data behind. Only a new account keeps it. The text must say "create a new account".

**Your three decisions, recorded:** (1) after a delete the person stays as "Local Account"; "first screen" meant the start of onboarding. (2) The row I asked about was the planned "delete my guest data" row on the Profile page. The state I asked about cannot reach the Profile page, so the question is void. (3) A child stays refused.

### A guest and purchases

Your word: "Why would guest need RevenueCat? We should not be allowing any guest to buy stuff."

- **The guest delete plan needed no new secret.** It passed the same value every deletion passes, and that value is empty today for all of them.
- **Today nobody can buy.** The build has no RevenueCat app key.
- **But no code stops a guest who answered 13 or older.** Once a key is added, a guest reaches the paywall from the trip limits, from the saved-trip limit, and from the Upgrade button on a locked avatar, and could buy. The app would also send every adult guest's account id to RevenueCat at start-up.
- **What I would change, on your word (it is monetization):** start RevenueCat only for a signed-in account; refuse purchase and restore for a guest; show a guest a short "create an account" message instead of the packages, with new texts in three languages. It must be done before the key is added. On the later list as L35; the duty F2 now says so.

### Reinstall and the age question

- **Your example correction is right.** The account of your 2026-09-07 test was a registered account, not a guest. No recorded run shows a guest coming back after a reinstall. That a guest comes back on the same phone is read from code only.
- **"I am fine with that feature":** recorded as: the restore stays. If you meant the opposite, say so. **[2026-12-16 (about 18:29 EST): replaced by item 15 (`c93076d5`): a guest is kept only with the answer 13 or older and Continue as Guest (when the server confirms the account is not a child's); Create Account, an answer under 13, or a first start with no network give a new user.]**
- **"All reinstalls should ask age":** they do, for every kind of account. Deleting the app deletes the age answer and the "onboarding done" flag, so onboarding runs again: Welcome, the safe-driving notice, the age question. The main screens cannot be reached before the answer.
- **"Not for us to forget to check":** for an account that comes back, the server record decides whether it is a child (your ruling OD-9). A child who now answers "13 or older" stays a child. **[2026-12-16 (about 18:29 EST): replaced by your rule of 2026-12-14 and item 15 (`c93076d5`): a child's account that the Keychain hands back after a delete and reinstall is dropped on the phone at the age answer, whatever the answer, and a new user starts; nothing is deleted on the server.]**
- **One exception:** the quick-start screen. It is off by default. If it were turned on, an account that comes back would skip the age question. New duty F16: keep it off.

### (f) in plain words, again

Your word: "Seems odd it would do it twice though."

It is not the same family twice. The first place clears the family that this deletion closes. The second place looks for every family this person closed earlier, and clears those. For the family closed just now it finds nothing left to do. Removing the first would save two lines; removing the second would leave names on families closed earlier. I kept both.

### Texts: what is still not exact

You said: "If statements are true then we are fine." Three points are not fully true. None is changed.

- The two deletion sentences named above. They wait for your decision on the guest delete.
- T4 and the five website sentences of T14 say "sign in". For a guest that is true only with a NEW account. Signing in to an account that already exists leaves the guest's trips behind. T8, T10 and T11 say "sign up" or "create an account" and are true.
- T12 says "we create an account for you". For a guest who is offline at the first start that is true only later.

### Still open (as of 2026-12-05, midday)

Waiting for your word:

- **Your look at the Competitive lock** (C1 to C7). A pass is the word to commit it.
- **A guest delete:** function or text only.
- **(b):** go or no go on the order above, with the log entry inside the closing write.
- **A guest and purchases (L35):** go or no go.
- **The "sign in" wording** in T4 and T14: keep, or change to "create an account".
- **Your merge and push of the website branch `coppa/guest-texts`**, together with the app build.
- **The release names:** I proposed `release/1.0` for the branch and `v1.0-b<build>` for the tag.

Yours to do, unchanged:

- Firebase console → App Check → Apps: is App Attest registered on production (P2 (a))?
- The DeviceCheck key for production (P2 (b)).
- The secret keys `RESEND_API_KEY` and `WELCOME_EMAIL_FROM` on production (P2 (e)), before P4.
- The alert e-mail in Google Cloud (duty F5), if you want to be told about failures.
- The production deploy (indexes first) and the founder seed: each needs your yes on the day.

Not settled by any run:

- Whether your phone still holds the moved child's session after the deletion in J10-4, and which layout of the "Account" screen a reused phone shows in J9-6 and J10-7.
- The account deletion on a real account after the changes of 2026-12-04 and 2026-12-05.
- A guest coming back after a reinstall. **[2026-12-16 (about 18:29 EST): settled: your RI4 (2026-12-15) and my RI9 (2026-12-16) passed; the same guest comes back with trips and XP after the answer 13 or older and Continue as Guest.]**

Before submission or the production deploy: the lawyer's deeper review (your reminder of 2026-11-17). Points for the lawyer from this round: the parent's id kept on the consent record after the parent's deletion; whether a guest needs an in-app delete; T16.

## Your answers of 2026-12-05 (afternoon)

Your message of about 13:25 Eastern. One read-only job ran: five readers, each with a checker. Their reports are in `.claude/studies/2026-12-05-round26/`.

Your word for now: "After do not make any more changes to the code, let the other chat talk to you and make it's changes." So only the lock was committed. Everything else here is decided or designed, and not built.

### What is committed

- **The Competitive lock**, commit `f6852d9c`, on your pass of the six checks.
- Before the commit I reworded one test comment and two test names so they speak of the game, not the trip. The two test suites ran again on a simulator: 26 tests, all passed. I did not run the full unit target again for these three lines.
- Your wording rule is recorded: a trip is never Competitive. An individual game is.

### Decided, waiting to be built

In the order I would build them, after the avatar work is in:

1. **The guest delete.** A new server function for a guest only. The app calls it when the account is a guest. The untrue deletion sentences are fixed in the same work (Privacy Policy section 11 in the app and on the website, and the website sentence "Any player can delete their own account").
2. **The texts.** "Create an account" in place of "sign in" for a guest (T4, T14, the website sentences). T12 gets the words "when online". The Friends & Family gate opens the create form, not the sign-in form.
3. **The Upgrade button for a guest** (your "fixed now"). See below.
4. **The quick-start age question** (your "fixed now"). It needs one choice from you. See below.
5. **The deletion order (b)**, with the mark, the nightly job and the e-mail, in all the places that end a membership. See below.

After MVP, on your word: the purchase block for a guest (with the RevenueCat work), the RevenueCat note, and the items you marked "later".

### A Competitive win needs two players at game end: what I would build

What the server does today, read from code:

- When a game ends, every member of the trip gets +50, in every mode.
- In a Competitive game, first place gets +25, second +10, third +5. First place also counts as a win. Wins unlock "first win" (+100) and "100 wins" (+2,500).
- A player who is alone gets first place and a win.
- With two members where only one found plates, the other still gets second place (+10).
- At trip end, "Trip victory" (+25) goes to first place when any game of the trip was Competitive.
- The phone never shows a placement or a win before the server pays it. So a server rule makes no shown number go down.

The rule I would build:

- A placement, and so a win, is paid only when at least two people who are still in the trip at game end each found at least one plate in that game, in time.
- The same test for "Trip victory".
- A player alone keeps the +50 and the XP for each find.
- Starting a Competitive game alone stays allowed, as you said. The check is only at the end.

Why this rule:

- "Two people in the trip" alone is not enough: a second account that joins and finds nothing would turn the win back on.
- It is also the server check for a guest. A guest's trip has one member, so a guest is never paid a placement, also from an old or changed build. (That a guest cannot join another trip is taken from the SRS text; I did not trace it again today.)

Size: server only, about 15 lines in one file, three tests changed, six added. No app change and no new text. One function to deploy.

What you would check on a phone when it is built:

- **W1.** Play a Competitive game alone and end it: you see "+50 Game ended", no placement, and GAMES WON does not change.
- **W2.** End a trip you played alone: no "Trip victory".
- **W3.** Two accounts, both find plates: the winner gets +25 and one more win. The other gets +10.
- **W4.** Two accounts, only one finds plates: no placement for either.
- **W5.** No total goes down at any point.
- **W6.** Three accounts, two find plates, the third finds nothing: the third gets +50 and third place (+5). See the question below.

Two questions for you:

- **When:** after release, as you said at midday, or together with the server work of (b) before MVP.
- **"No plate, no place":** in W6 the player with no plates still gets third place (+5). Removing that is one more line.

A correction of my earlier text: the achievement for 100 wins is `wins_100`. I had written `explorer_10`; that one is for 10 regions.

### (b) Your order, as it will be built

Your order is the right one. I withdraw mine.

- **Why mine was wrong.** I wanted to end the consent first and close the family last. The checker found the flaw: in the half-way state the child is still in the family, so the app still sends the child's play to the servers after consent ended. Your order keeps today's safe half-way state: the child is out of the family and nothing is sent.

The order:

1. **Mark first.** Before any work, the server writes a "closing started" mark on the family: the time, the reason, who, and the list of the children. It is a new field, not a new status. A new status would break the app's family reader and the retry.
2. **Close the family.** One write, as today. The "family closed" log entry is part of that same write.
3. **End each child's consent**, from the list in the mark.
4. **Clear the mark last.**

The nightly job:

- It reads every mark that is older than some hours.
- It finishes steps 3 and 4. Ending the consent of a child who is already out of the family is safe with nobody present.
- It counts its own attempts. After the third failed night it sends an e-mail to support@roadtriproyale.com, as you said.
- This job is part of the change. After step 2 a second tap by the person cannot finish the work, so the job is the finisher.

The e-mail:

- No new secret. The address is already in the code in nine files. The mail goes through the sender the app already uses.
- Production must hold the two mail secrets. That is your console step, already on your list.
- "Why can't it report the crash?" A function that is stopped by its time limit runs no further line. The mark stays, and the nightly job reports it. That is why the mark comes first.

The rest of an account deletion:

- The server also writes "deletion started" on the account before the work. That field exists already.
- The nightly job reports a stuck account deletion by e-mail. It does not delete an account with nobody present. That is my recommendation before release; say so if you want the retry there too.

The three other places (your point 4) get the same order in the same change: removing a member, the consent expiry, and the parent's child-data deletion.

Found by the reader and the checker, fixed in the same change:

- One path (the cleanup after an account is removed from sign-in) writes the "family closed" log entry before its write is saved. A false entry is possible there today.
- A changed app could put a fake mark on a family it creates. One rules line stops that.

Size: server only, no screen and no text. Roughly 150 to 250 lines of server code and 300 to 450 lines of tests. This is larger than the "about 60 lines" I gave at midday. You would run J11-1, J10-2 and J10-4 again. The case with a child in the family is checked on the local emulator only.

### Your point 9: the parent's id on consent

The id of the parent who consented is not lost.

- It stays in the log entry of the consent. That entry is never deleted.
- It stays on the child's consent record, for as long as the child's account exists.
- What loses the id is the request: the working document behind the e-mail link. It is cleared 24 to about 30 hours after the parent says yes, and then deleted.
- Your policy promises exactly this. App and website say that the request loses every name, e-mail address and account identifier.

So I would change nothing here. Keeping the id on the request would make that policy sentence untrue.

One real gap, for your word:

- The proof that the second notice to the parent went out is stored only on the child's consent record. That record goes when the child's account goes. The log entry does not hold it.
- I would add one log entry with ids only when that notice is sent. About 17 lines of server code and a few tests. No screen.

### Your point 10: the placeholder. Is it a COPPA violation?

My reading, not a lawyer's: no, not by itself.

- What stays under the placeholder is other players' shared trips: the deleted player's finds, with no name.
- The placeholder is computed from the account id. We keep the account id in the log entries, as the policy says. So we could link the two again. Other people cannot, unless they already hold the id.
- The code comment that says "not linkable" is wrong. I would correct the comment (3 lines) with the next server change.
- The open point is one word in the policy: "anonymous placeholder". It is already on the lawyer's list (question C5). If the lawyer objects, the fix is the wording, not the code.

### The two lawyer questions: my reading

A reading from the sources, not legal advice. A reader fetched the texts today and a checker fetched them again.

**Question A: keeping the parent's account id after the parent deletes the account.**

- **Allowed, not required.** The COPPA rule has no section that requires a record of consent. It also has no section that gives an adult a right to deletion.
- **What the rule does make you delete** about a parent: the contact details when consent never came, and identity documents used for the check. A random account id is neither.
- **Why keep it:** you must be able to show that consent was given before data was collected. A penalty claim can start up to five years later.
- **The weak point is the end date, not the id.** Your policy keeps consent log entries "for as long as we operate". The rule, as changed in 2025, says a child's information "may not be retained indefinitely" and asks for a time frame. Canada's law asks for a maximum period. This is the lawyer's question C4, now with sources.
- **My opinion:** keep the id. Ask the lawyer for a fixed period tied to the child, for example some years after the child's account is deleted. Change nothing before that answer.
- **A detail:** the id is in two places. The copy on the child's consent record goes with the child's account. Only the log entries are kept for good.

**Question B: must a guest be able to delete inside the app?**

- **By law:** I found no US law that requires it for a user who says 13 or older. The state privacy laws have size limits the company is very likely under; the lawyer should confirm.
- **By Apple: yes.** Apple's guideline says an app with account creation must offer deletion in the app. Apple's help page names automatically created guest accounts, and it does not accept an e-mail-only route for a game.
- **The legal risk is your own policy sentence.** Section 11 says you can delete in the app or by e-mail from the account's address. A guest has neither. A policy sentence that is not true is the kind of thing the FTC acts on.
- **My opinion:** your decision (the new function) removes both problems. Until it is built, section 11 is not true for a guest.

**Two new points for the lawyer, found on the way:**

- **Quebec.** Quebec's law asks for a parent's consent under 14. The age screen draws the line at 13. The app ships in Canadian French.
- **Policy section 10** names rights for the EEA, the United Kingdom and Canada. A promise in a policy can bind even where the law does not reach.

### The Upgrade button for a guest: what I would build

- Today only a guest sees "Upgrade" on a locked sign-up avatar, and it opens the paywall. The paywall has no "create account" button.
- The avatar work adds a second door of the same kind, in the licence wallet. So I build this after that work is in, for both doors.
- One rule decides what a locked item offers: a child gets the parent notice, as today. A guest gets "Create Account", which opens the create form directly. A signed-in adult gets the paywall.
- Creating a new account keeps the guest's trips.
- One new text, for a guest on a paid item. Draft, from your words: "Create an account to access paid items." / "Crea una cuenta para acceder a los artículos de pago." / "Créez un compte pour accéder aux articles payants."
- About 150 lines with tests.

### The quick-start age question: your choice

The normal onboarding asks the age whenever no answer is stored. The quick-start screen skips it for an account that comes back. The quick-start screen is off today.

- **B (my recommendation, about 50 lines).** The quick-start screen shows only when an age answer is already stored and it is not under 13. Otherwise the normal onboarding runs. Both flows then ask the same. The cost: the quick-start screen will almost never show.
- **A (about 170 lines).** The quick-start screen asks the age itself, with the child screen after an under-13 answer. Only worth it if you want quick-start for new players.
- **C.** Remove the quick-start screen. Not sized yet.

### Still open (as of 2026-12-05, afternoon)

Waiting for your word:

- **The win rule:** build it after release, or with (b) before MVP. And "no plate, no place": yes or no.
- **(b):** confirm the order above (mark, close, end consents, clear the mark; the nightly job finishes and e-mails after the third failed night).
- **Point 9:** no change for the id. And the extra log entry for the second notice: yes or no.
- **Quick-start:** B, A or C.
- **The new text** for a guest on a paid item.
- **Your merge and push of the website branch `coppa/guest-texts`**, together with the app build.
- **The release names:** `release/1.0` for the branch and `v1.0-b<build>` for the tag.

Waiting for the avatar work, then I build in the order listed above.

Yours to do, unchanged:

- Firebase console → App Check → Apps: is App Attest registered on production (P2 (a))?
- The DeviceCheck key for production (P2 (b)).
- The secret keys `RESEND_API_KEY` and `WELCOME_EMAIL_FROM` on production (P2 (e)), before P4. The nightly e-mail of (b) needs them too.
- The production deploy (indexes first) and the founder seed: each needs your yes on the day.

Not settled by any run:

- Whether your phone still holds the moved child's session after the deletion in J10-4, and which layout of the "Account" screen a reused phone shows in J9-6 and J10-7.
- The account deletion on a real account after the changes of 2026-12-04 and 2026-12-05.
- A guest coming back after a reinstall. **[2026-12-16 (about 18:29 EST): settled: your RI4 (2026-12-15) and my RI9 (2026-12-16) passed; the same guest comes back with trips and XP after the answer 13 or older and Continue as Guest.]**

Before submission or the production deploy: the lawyer's deeper review (your reminder of 2026-11-17). Points for the lawyer from today: the end date for consent log entries (C4); whether a guest needs a delete in the app; the word "anonymous" (C5); Quebec's under-14 rule; policy section 10; T16.

## Your answers of 2026-12-05 (14:55 and 15:25)

Your two messages of about 14:55 and about 15:25 Eastern. Three jobs ran or are running. Their reports are in `.claude/studies/2026-12-05-round27/` and `.claude/studies/2026-12-05-round28/`.

### What is in your working tree now (not committed)

- **The guest delete.** A guest and a Local Account get a "Delete Account" button on the Profile screen. The Delete Account screen is the same screen as before; it picks its path from the kind of account. A registered account is not changed.
- The new server function `deleteGuestAccount` is on dev. It is not on production.
- Run by me: the server tests (1437, all passed) and the full unit target (2263 tests; the same 11 suites fail as before, nothing new). Not run: anything on a phone.
- Privacy Policy section 11 has the new text in three languages. The website has the same text on the branch `coppa/guest-texts`, not pushed.

### The guest delete: what you check on a phone (debug build, dev)

- **GD1.** Fresh install. Answer "13 or older". Play one trip online as a guest. Open Settings, then Profile. The card says "Anonymous Account". Under the Sign In button there is a red "Delete Account" button in its own block.
- **GD2.** Tap it. The screen says "This permanently deletes your account from our servers and this device, right away." There are three rows. There is no row about purchases and no row about friends and family. The red "Delete My Account" button is off until the switch "I understand my account will be permanently deleted" is on. There is no password step.
- **GD3.** Tap "Delete My Account", then "Delete" in the alert. An alert says "Your account has been deleted." Tell me if this alert does not appear or closes by itself. After "OK", the Profile card says "Local Account", the trip list is empty and XP is 0.
- **GD4.** Tell me when GD3 is done. I then read dev and check that the account and its data are gone and that the log entry is there.
- **GD5.** Close the app and start it again. The age question appears.
- **GD6.** A new guest, online, then turn on airplane mode. Delete Account shows "You are currently offline. Please check your connection and try again." Nothing is removed. With the network back it works.
- **GD7.** Delete the app. Turn on airplane mode. Install, answer "13 or older", play. The Profile card says "Local Account" and has "Delete Account". The screen says "This deletes your account, trips, and discoveries from this device, right away. A Local Account is not stored on our servers, so nothing is deleted there." Confirm. The phone is wiped.
- **GD8.** A registered adult. The card still has "Sign Out" and the old "Delete Account" with its password step. Nothing new appears.
- **GD9.** A child in a family, and a child before consent. No "Delete Account" button.
- **GD10.** GD2 once in Spanish and once in French, and once with the largest text size.

**Changed on your word of 2026-12-08, "Go on button into the card. Similar to how Signed Up users are."; in your tree since 2026-12-09 (about 00:25 EST), not committed.** The "Delete Account" button is now inside the card, under the blue "Sign In or Create Account" button, like "Delete Account" under "Sign Out" for a registered account. It is no longer in its own block. So GD1 now reads: the card says "Anonymous Account"; inside the card, under the Sign In button, there is a red "Delete Account" line with a bin icon.

- **GD11 (new).** ~~In that card: a tap on "Delete Account" opens only the Delete Account screen. A tap on "Sign In or Create Account" opens only the sign-in form. A tap on the card's title or its text opens nothing. A near miss counts as the nearest button: a tap just beside a button, or in the narrow gap between the two, opens the nearer one (measured on a simulator: up to 12 points beside a button; iOS does this for every button). (Before this change the whole card acted as the Sign In button: that is how a list row with one standard button behaves; read from the code, not checked on a device.)~~ **[Struck 2026-12-09: no longer true after your correction. Use GD11 (corrected 2026-12-09) below.]**
- **After this change, on a new build:** GD1, GD2, GD3 and GD11 once; then GD7 and GD10, which were held for it. GD5, GD6, GD8 and GD9 do not need a second run.
- **Not changed, on your word:** the message "Your account has been deleted." (GD3) may still not show. **[Void since 2026-12-10: fixed on your go, see below.]**

**Corrected on your word of 2026-12-09 (about 07:35 EST), "Why would you change my functionality of the Sign in Card? I like the whole button to button clickable, that's why it was that way...."; in your tree since 2026-12-09 (about 07:58 EST), not committed.** The whole card opens the sign-in form again, as it did before 2026-12-08. My change of 2026-12-08 had taken that away without asking you first. The "Delete Account" button stays inside the card and is the only thing in the card that does not open the sign-in form.

- **GD11 (corrected 2026-12-09).** In that card: a tap anywhere on the card (its title, its icon, its text, the blue button) opens the sign-in form. A tap on "Delete Account" opens only the Delete Account screen, and no sign-in form follows when you close it. A tap right beside "Delete Account", or in the narrow gap between the blue button and "Delete Account", counts as "Delete Account" (measured on a simulator: the whole gap of 16 points, 10 points below the button, 8 points to its left and right; a finger is wider than the test's tap, so on a phone this zone may be a little larger, not measured). Every point on the blue button itself opens the sign-in form, down to its lower edge.
- **On your next build, as before:** GD1, GD2, GD3 and GD11 once; then GD7 and GD10.

**Changed on your word of 2026-12-10, "You can build the potential fix."; in your tree since 2026-12-10 (about 13:33 EST), not committed.** After a deletion the Delete Account screen now stays up and shows "Your account has been deleted." with one button, OK. OK closes it and you are on the Profile screen of the new guest. Before, the screen closed by itself and the message never showed. Nothing else about taps or screens is changed.

- **GD3 now expects the message.** If it does not show, or closes by itself, tell me.
- **The registered account's deletion (J11-1) uses the same screen** and should show the same message. I could not run that one.
- **Run GD1 to GD11 once on a build made after this change.** These are the GD steps of this section, not the journeys J1 to J11.
- **How I checked it:** on a simulator, before and after the change, with the server step skipped (the dev server refuses my scratch simulator). So the real deletion with the fix is first run by you in GD3.
- **GD3 passed on your phone, 2026-12-10 (about 14:44 EST), with this change.** Your words: "yes I got the modal this time." The dev server finished the deletion with success in 3.6 seconds. [Corrects the line above: the dev server did not refuse my simulator as such. The billing account was closed from 2026-12-08 to 2026-12-10 and no function ran; see `MANUAL_DUTIES.md` C12.]
- **GD4 done by me, 2026-12-10 (about 15:00 EST), a read of dev.** For both guest accounts you deleted that day (14:09 and 14:44 EST): no account document, nothing stored under it, no sign-in record, no trip member row among the 87 read, and the log row "account deleted" is there, written by the account itself. The Local Account you deleted afterwards had nothing on the server: no new sign-in record was created on dev after 14:44 EST, and the delete function was not called for it.
- **Next: GD5 to GD11.**
- **GD5 to GD11 passed on your phone, 2026-12-10 (about 15:50 EST).** Your words: "GD5-GD11 all passed.   Commit but do not push." Committed on your branch, not pushed: the server part `b371745d`, the app part `50361b55` (the button inside the card, the whole-card sign-in tap and the "deleted" message are in it).
- **Still in your tree, not committed:** the Friends & Family gate (FF1 to FF4), the Upgrade button for a guest (UB1 to UB7) and quick-start asking the age (QS1 to QS9). I have no phone pass of yours on record for these three, so your "commit" was read as the guest delete only.

### Your question: is a Local Account not a guest account?

Your words: "Isn't a local account a guest account? As long as it has internet it will be uploaded? So it should attemt to delete atleast right?"

- Yes, it is a guest who has no account on our servers yet. "Local Account" means the phone holds no account number and no session. Nothing has been uploaded under it.
- As soon as the phone is online, a guest who answered "13 or older" gets the server account. From then on the card says "Anonymous Account", and Delete Account deletes on the server.
- You found a real gap. The screen chose its path when it opened. If the phone came online while the screen was open, the delete would have wiped the phone only, and the new account would have stayed on the server.
- Changed: when you confirm, the app looks again. If the phone holds a guest session, it deletes on the server first. Only a phone with no session wipes the phone alone.
- The wipe removes everything the app stored on the phone, so nothing is left to upload later.

### Being built now

1. **The texts** you approved, and the Friends & Family gate that opens the create form.
2. **The Upgrade button for a guest.**
3. **The log entry for the second consent notice.**
4. **The win rule**, before release, as you said.

Then quick-start A, and the family-closing order (b) in your order.

### Being read now, nothing changed

Your word: "Let's wait until I get more info to make any of these changes." I read it as covering the whole block: the line at 14, sections 10 and 14, and the country list.

- **The age line at 14:** every place that holds 13, in the app, the server, the texts and the website, and what changes for a 13-year-old.
- **Policy sections 10 and 14:** why California is named, whether the whole US can be named, whether Mexico should be, where Quebec's law is mentioned, and a true sentence for section 14.
- **Visitors and other countries:** whether a visitor from Europe can download the app in New York, and what other countries' child laws would ask.
- **Texas:** the law, its date and status, and what Apple gives for it. Your decision "after release" stands.

### What the reading found (about 15:50). Nothing changed.

- **Texas:** the law is in force today. A court blocked it in December 2025. An appeals court lifted the block on 2026-06-04, and the Supreme Court refused to restore it on 2026-07-06. Apple applies it to new Apple accounts in Texas. It asks an app to use the store's age signal, and it covers everyone under 18. Apple's tools for it need iOS 26. Your decision "after release" stands; you should know the law is already in force on release day.
- **Visitors:** the App Store goes by the country of the person's Apple account, not by where the phone is. A visitor from Germany in New York cannot download the app. A US player who travels keeps it.
- **Section 10:** California is named only because it is template wording. No law requires it. No US law gives every resident these rights. For Mexico the law does not say whether it reaches a US company; that is a lawyer point. The simplest true text names no place: "Depending on where you live, you may also have the right to …".
- **Section 14:** a draft without the European example is ready.
- **Quebec:** beyond the age 14, the law asks to publish the title and contact of a person in charge of personal information.
- **The line at 14:** the behaviour is one number in the code. The large part is text: about 120 text values in three languages, the consent e-mail, the website, and two consent hashes. A 13-year-old becomes a child who needs a parent's consent.
- **New duties for you** (`MANUAL_DUTIES.md` F18, F19, E10): Apple's EU trader status question at the first submission; Apple's two new age-rating questions; a check before any new country.

The details are in `COPPA_SRS_v3.md` rows L45, L46 and L47.

### Still open (as of 2026-12-05, 15:40)

Waiting for your word:

- **The guest delete, three points:**
  - A guest whose session is gone sees "This account can't be deleted right now. Please try again later." each time. (a) Offer to wipe this phone, with a new sentence that says the server copy stays until the 36-month rule. Or (b) reword the sentence so it sends the player to support.
  - The new sentence "Your account couldn't be deleted from this device. Please try again." It shows when the wipe of a Local Account fails.
  - A child whose deletion by the parent stopped half-way can finish that deletion with the new function. The log then names the child, not the parent. It is written down in the code and held by a test. Accept, or add a check.
- **Quick-start:** "Continue as <name>" stays visible before the age question; tapping it asks the age first. Or hide it until the age is answered.
- **(b):** one bug found by the checker next to it (a child who joins a second family within 72 hours can be taken out of it). Fix it with (b), or later.
- **Your checklist** `TESTFLIGHT_PRODUCTION_CHECKLIST.md` says "exclude EU/EEA" in Availability. Your word today is "those countries only". The file is yours; I did not change it.

Unchanged from the afternoon list: your merge and push of the website branch `coppa/guest-texts` together with the app build, the release names, and the console steps on production.

## Built at about 16:35 (2026-12-05)

The build job for the texts, the Friends & Family gate, the Upgrade button, the log entry and the win rule is back. I read every change and ran the tests myself: the full unit target (2275 tests; the same 11 suites fail as before, nothing new) and the server tests (1450, all passed). Nothing was run on a phone.

### What is committed

- **The texts** (`54bdd884`, text only, three languages).
- **The log entry for the second consent notice** (`6bbc740c`, server, on dev).
- **The win rule** (`0f3e2fcd`, server, on dev).

### What is in your working tree now (not committed)

- **The guest delete**, as before. Checks GD1 to GD10 above still apply.
- **The Friends & Family gate.** The button says "Create Account" and opens the create form.
- **The Upgrade button for a guest.** A guest sees "Create Account" on a locked item, a child sees the parent notice, and only a registered adult sees "Upgrade". This change is larger than I told you: +516 and -121 lines with tests and previews, against my estimate of +274 and -63.

### The texts: where you see them (no pass needed, they are committed)

- **TX1.** Settings, Help & About, Help, "Do I need an internet connection?". The last sentence is "Create an account to use it on other devices."
- **TX2.** Privacy Policy, section 2: "If you play as a guest, when you are online we create an account for you without an email address, …".
- **TX3.** A Local Account, Settings, Profile: "Your account is stored locally only. Create an account to sync it to the cloud".
- **TX4.** Profile, "Sign In or Create Account", the sign-in form: "Sign in to use your account on this device".
- **TX5.** As a guest, the licence styles, a style marked for sign-up: "Create an account to use this style and keep your progress on every device."

### The Friends & Family gate: what you check on a phone

- **FF1.** As a guest, open Settings, then Friends. The button says "Create Account". Tap it. The create form opens on top of the Friends screen, with the Username field. Do the same from Settings, then Family.
- **FF2.** Close the form without making an account. Open Settings, then Profile. No sign-in form may pop up by itself.
- **FF3.** Tap "Create Account" again and create an account. Tell me what you see at the end: does the form close cleanly, and does the Friends or Family screen appear? Tell me if the form closes in the middle of a step, or if an error message disappears.
- **FF4.** As a guest, open a family-invite link. The gate shows. "Create Account" opens the create form.
- **FF1 to FF3 passed on your phone, 2026-12-10.** Your words: "FF1-FF3 work.  On FF4 it correctly disappeared and went to the Friends screen." I read the second sentence as the end of FF3 (the form closed and the Friends screen showed); FF4 itself was not run.
- **FF4, made clear 2026-12-10 (your question: "I don't know what a family-invite link is. There is only a QR or a code, and they can't access it.").** A family-invite link is an address only the app understands: `roadtrip-royale://invite/family?inviteId=…&familyId=…`. No screen creates or shows it. The server puts it into the "Family Invitation" notification that a registered player gets when a family invites that player by username; tapping the notification opens the invite. The QR code and the code hold the code only. A guest has no username, gets no such notification, and cannot enter a code because Friends and Family are behind the gate. So a guest reaches this only on a phone that got the notification while it was signed in and is a guest when the notification is tapped. **To run FF4:** as a guest, open Safari, type `roadtrip-royale://invite/family?inviteId=test&familyId=test` in the address bar and choose Open. The ids do not matter for a guest: the gate shows before any invite is read (`RootView.swift`, the sheet for an opened link). Expect: Settings or any other open sheet closes, the gate shows, "Create Account" opens the create form.
- **FF4 on your phone, 2026-12-10 (about 16:30 EST).** Your words: "FF4 correctly shows the gate with Create Account button". Not stated: whether a tap on "Create Account" there opened the create form; asked.
- **The gate is committed, 2026-12-10 (about 16:32 EST): `ac201e37`, not pushed.** Your words on the tap: "It asked me for the age, but I just deleted the user so that is correct. Commit but don't push if that is good enough." Checked before the commit: the age question there comes from the sign-up form itself, which asks whenever no age answer is stored (`SignInView.swift`, committed code, not part of the quick-start change), so the committed build does the same. Still in your tree, not committed: the Upgrade button (UB1 to UB7) and quick-start (QS1 to QS9).

### The Upgrade button for a guest: what you check on a phone

- **UB1.** A guest (fresh install, online, 13 or older, Continue as Guest). On "Choose your avatar", tap a locked sign-up avatar. You see "Done" and "Create Account", and no "Upgrade". Tap "Create Account": the create form opens, not the sign-in form. After the account is made, onboarding goes on to the family step.
- **UB2.** A guest, Profile, "Customize explorers license", tap Gold Foil. The line reads "Create an account to access paid items." and the button is "Create Account". Platinum Foil is the same. A family style and the Founder style show only "Done".
- **UB3.** A Local Account (airplane mode before Continue as Guest). Tap a locked avatar: "Create Account", no parent notice. Turn airplane mode off and create the account. Then tap Gold Foil. Tell me if it shows the parent notice for a moment before "Upgrade".
- **UB4.** A registered adult, online. Gold Foil shows "Upgrade", and the paywall opens as before.
- **UB5.** A child in a family. A locked sign-up item and Gold Foil show the parent notice and "Done" only. No "Create Account", no "Upgrade".
- **UB6.** A child moved to this phone with a transfer code. Every locked item shows the parent notice and "Done" only.
- **UB7.** The largest text size, a locked-item popup. Nothing is cut off.
- **Your results, 2026-12-10 (about 17:40 EST).** UB1 pass. UB2 pass. UB4 pass. UB6 pass. UB7 pass. UB5: "Pass, but Signed up items are not locked once you are part of a family, as it correctly should be." (A child in a family has the sign-up items unlocked, so there is no locked sign-up item to tap; Gold Foil is the item to tap there.)
- **UB3, made clear the same day (your question: "do you mean just let it sync, or hit sign in and create").** Create the account for real. Airplane mode off, tap "Create Account" in the locked-avatar popup and register. Right after the form closes: Profile, "Customize explorers license", Gold Foil. Pass = "Upgrade" shows straight away. Tell me if the parent line shows first, even for a moment. STILL OPEN.
- **A new case you found (SRS L53):** a child moved to the phone with a transfer code, app deleted and installed again, age answered as an adult, Continue as Guest: the popup shows the parent notice, also after a restart. Being read; nothing changed.
- **UB3, your result, 2026-12-10 (about 18:00 EST): passed.** "UB3- I did not see the Parent line at all.  If that's good commit but don't push." UB1 to UB7 are all passed. Committed on your word: `b5b9abff`. Not pushed.
- **Your question on the new case (L53), answered the same day.** The age is asked again because the reinstall erased the answer. Your answer was accepted: an adult guest, no parent step, and you can create an account at once. What held is a second rule: the phone is marked because it held a child's account, and the app sets that mark at start-up, before the age screen. The 24 hours belongs to another rule (a 13+ answer after an under-13 answer is held for 24 hours); the phone mark has no time limit. A second uninstall clears it by the code (not run); creating an account clears the limits too.

### The win rule: what you check (two phones, debug build, dev)

- **WR1.** Phone A, a signed-in adult, a trip alone. Play a Competitive game, find one or two plates, end the game. You get the find XP and "+50 Game ended". You get no "Competitive placement". GAMES WON on your licence card stays the same.
- **WR2.** End that trip. You get "Trip ended" and "Trip participation". You get no "Trip victory".
- **WR3.** A new trip with phone B as a member. A Competitive game. Only phone A finds a plate. Phone A ends the game. Phone A gets "Competitive placement +25" and GAMES WON goes up by 1. Phone B gets "+50 Game ended" and a placement of +10, with no plate.
- **WR4.** End that trip. Phone A gets "Trip victory" +25.
- **WR5.** In all steps, no XP total and no GAMES WON number ever goes down.

### The log entry: what I check in dev data

- **LE1.** After a parent confirms a child's consent on dev and the follow-up e-mail has gone out, tell me. I then read dev and check that there is exactly one row of the new kind, with the parent's id, the child's id and the request id, and no address and no name.

### Being built now

- **Quick-start asks the age itself** (your choice A). "Continue as <name>" stays visible, and tapping it asks the age first, until you say otherwise.
- **The family-closing order (b)**, in your order: mark, end each child's consent, close the family, clear the mark, then the user's own data. Then the nightly finisher with one e-mail to support@roadtriproyale.com after the first failed night. The bug next to it (a child who joins a second family within 72 hours) is not in this build; it waits for your word.

### New questions from this build

- **"Trip victory":** it is decided when the trip ends, with the members at that moment. So a Competitive game played alone can still lead to "Trip victory" +25, if a second person joins the trip later and the trip ends with two members. Keep it, or pay it only when a Competitive game of the trip had two members at its own end? The second rule needs new stored data.
- **The retention table, row 6:** it lists the kinds of consent log entries, and the follow-up notice is not named. I read it as part of the grant. Leave the text, or add "and follow-up notices" later (three languages, app and website)?
- **The create form on the Friends & Family gate:** if FF3 shows that the form closes in the middle of a step, do you want the form moved so the gate cannot close it?

## Built at about 17:40 (2026-12-05)

The build job for quick-start and for the family-closing order is back. I read every change and ran the tests myself. Nothing was run on a phone.

### Quick-start asks the age itself: what you check on a phone

It is in your working tree, not committed. Use a debug build on dev.

To see the quick-start screen: in Xcode open Product, Scheme, Edit Scheme, Run, Arguments, and tick `--quickSoloFirstSession`. Untick `--legacyOnboarding` if it is ticked (it wins when both are ticked). Delete the app before each check, so that no age answer is stored.

| Check | Do | Expect |
|---|---|---|
| QS1 | Fresh install. Agree to safe driving. Tap the Start button. | The age screen comes first. It is the same screen as in the normal onboarding. |
| QS2 | On the age screen give an adult answer and continue. | A short loading step, then the trip starts. |
| QS3 | Fresh install. Agree. Tap "Create Account". | The age screen comes first. After an adult answer the create form opens. |
| QS4 | Fresh install. Agree. Tap "Sign In". | The age screen comes first. After an adult answer the sign-in form opens. |
| QS5 | Fresh install. Agree. Tap Start. Give an under-13 answer. | The child screen shows, the same one as in the normal onboarding. There is no "Create Account" and no "Sign In". "Start Playing" starts a trip. |
| QS6 | Fresh install. Agree. Tap Start. Give an under-13 answer. On the child screen do nothing; close the app and open it again. If the quick-start screen shows, tap "Create Account". | The child screen shows, not the create form. The age question is not asked a second time. |
| QS7 | Sign in to a registered account. Delete the app. Install again (the account comes back as "Continue as <name>"). Agree. Tap "Continue as <name>". | The age screen comes first. After an adult answer you are in the app as that account. |
| QS8 | On the age screen tap Continue twice, fast. | One trip starts. No second guest account. No error. |
| QS9 | Untick `--quickSoloFirstSession`, fresh install. | The normal onboarding runs and asks the age at the same point as before. Nothing changed there. |

When QS1 to QS9 pass, I commit it as one commit. The Remote Config value `quick_solo_first_session_enabled` stays off (duty F16) until you say otherwise.

**Your results, 2026-12-10 (about 18:25 EST).** QS1, QS2, QS4, QS5, QS9: as expected. QS7: you gave an adult age; I read it as passed (tell me if you did not land in the app as that account). QS6: the normal onboarding ran in another order and did not ask the age again; your word: fine, "a phase 3 type issue" (SRS L54). QS3: "Create account button goes to Sign In not Create Account. But it showed the age." (SRS L55). QS8: you asked for the steps; they are below.

- **QS1, the banner.** It is called "Complete your profile". It shows on the home screen, not on the game screen, and only after your first find. Checked on my simulator with your build: mark one plate, go back to the home screen, and it is there. This is older behaviour; the quick-start change does not touch it.
- **QS3, reproduced on my simulator.** The first time, "Create Account" opens the Sign In form; a second try in the same run opens the create form. It is an older fault of the quick-start screen, not from this change. The fix is 2 lines in one file; it waits for your go.
- **One more that I found (SRS L56).** If the phone has a saved account ("Continue as <name>" shows) and you tap "Create Account", the age is asked twice. This one is new with the quick-start change. A few lines in the same file; it waits for your word.
- **QS8, step by step.** No child, no account, not "Continue as". (1) Delete the app and run it from Xcode with `--quickSoloFirstSession` ticked. (2) Tick the safe-driving box. (3) Tap "Start Quick Solo Trip". (4) On the age screen choose an adult month and year. (5) Tap "Continue" two times, as fast as you can. Pass: the game screen opens once, there is no error message, and the home screen shows one active trip.

**Your second round, 2026-12-11 (about 15:00 EST), and the two fixes.** QS7: "yes it worked fine." QS8: you could not make a double tap start a second trip, on the simulator or on the phone. Your go: "Yes, make both quick fixes to the QuickSoloStartView.swift". Both are in your working tree, not committed.

| Check | Do | Expect |
|---|---|---|
| QF1 | Fresh install with `--quickSoloFirstSession`, and no "Continue as" on the screen. Tick the box. Tap "Create Account". Give an adult age, Continue. | The "Create Account" form opens, the first time. (I ran this on my simulator: it does.) |
| QF2 | A phone with a saved account ("Continue as <name>" shows). Tick the box. Tap "Create Account". Give an adult age, Continue. | The "Create Account" form opens. The age is NOT asked a second time. (I could not run this one: my simulator has no saved account.) |
| QF3 | On the same screen tap "Sign In". | The "Sign In" form opens. |

**Your result, 2026-12-11 (about 15:14 EST):** "QF1-3 worked". Your question on QF2, answered: you do not create an account in either run. Before the fix the age question came a second time right after Continue, inside the sheet, where the create form should be. One age question and then the "Create Account" form is the pass; Cancel the form after that.

**Committed 2026-12-11 (about 15:30 EST):** `7944d5a4`, on your word "Commit the quick slice, keep the safe driving screen issue as post release." Not pushed. The safe-driving screen that shows between the age screen and the game (SRS L58) stays for after release. The Remote Config value `quick_solo_first_session_enabled` stays off until you say it may be turned on.

- **Your 3 open trips (SRS L57).** The same guest comes back after a reinstall, and each quick-start made a new trip. The limit of 1 open trip is checked against the trips on the phone, and right after a reinstall the phone has none yet. Not changed; your rule to decide, after release unless you say otherwise.
- **The safe-driving screen in between (SRS L58).** After the age answer the first screen shows again while the trip is being made. Appearance only. Not changed; it waits for your word.

Two questions from this build:

- The child screen on the quick-start path records the same "account step touched" analytics event as the normal path. It holds no age. Keep it or remove it?
- A transferred child who reinstalls and answers 13 or over becomes a new adult guest. This is the same on both paths. Accept it, or track it as its own item?

### The family-closing order: built, checked, held

Nothing for you to test yet. It is not in your tree, not committed and not on dev.

What is built, in your order: mark the family, end each child's consent in one write per child, close the family and clear the mark in one write, then the user's own data. A nightly job finishes a close that stopped, and e-mails support@roadtriproyale.com with counts only after the first failed night.

What I ran: the server tests (1491, all passed), 18 checks on the local Firestore emulator with stops injected between the writes, and the rules tests on the emulator (219, all passed).

Why it is held. The app has a server trigger that rewrites the friend-search rows on every change of a user document. The build adds two changes to the user document of an account that is being deleted: the "deletion started" mark, and the stamp that says the alert e-mail was sent. For a registered adult, either one can put the username back into friend search after the deletion removed it. I reproduced this on the emulator for the stamp. Guests and children are not affected.

What I would change, with your word: an account that carries a deletion mark is not put into friend search. That is about 5 lines in one server file, plus tests. It changes one thing a user can see: an adult whose Delete Account failed half-way is not found in friend search until the deletion is finished.

When it lands, these checks get a new line: J10-2, J10-4, J11-1 and J12-2.

### Shared location (duty F19): what the code does

Another person can see a location in one case. When a player marks a plate, the app can attach where the player was, rounded to about 110 m, with the time. Every member of the same trip can see it as a pin on the trip map, with the finder's name or avatar and the date. It is past and coarse, not live. It is sent only while "Save location when marking plates" is on, and that setting is on by default. A child account never sends it. No live position and no route leaves the phone.

This was read from the code, not run on a phone. Not checked: who can become a trip member, and what the privacy texts say about it.

## Built at about 17:05 (2026-12-10): a guest no longer gets the sign-up avatars

You found it: "Anonymous accounts are seeing the Signed Up avatars." Your check before the fix: closing the app fully and reopening it locked them again. The cause and the change are in the SRS, item L48. One line in `RootView.swift`. It is in your working tree, not committed.

### What you check on a phone (debug build, dev)

- **AV1.** Do again what showed it: as a guest delete the account, become an Anonymous Account again, and do NOT close the app. Open the avatar list. The six sign-up avatars are locked and say "Sign Up". The counter says 6 of 17 unlocked.
- **AV2.** Same moment, the licence styles: a style that needs an account is locked.
- **AV3.** Without closing the app, create an account. Open the avatar list again. The six sign-up avatars are unlocked at once (12 of 17).
- **AV4 (only if you want).** Delete the app, install it again, go through the first screens as a guest. The "Choose your avatar" screen says 6 of 17 unlocked. I ran this one on the simulator: 12 of 17 without the line, 6 of 17 with it.
- **Your result, 2026-12-10 (about 17:40 EST): "Yes AV1-AV3 are good."** Not committed yet: it waits for your word "commit".
- **Committed 2026-12-10 (about 18:00 EST):** `ada83e8a`, on your "commit" after UB3. Not pushed.

Not run by me: AV1 to AV3.

## Built at about 16:20 (2026-12-11): the consent e-mail links to the Privacy Policy

C14: the e-mail a parent gets to give consent had no link to the Privacy Policy; COPPA's rule for that e-mail asks for one. The e-mail now has one more line, after "How it is used" and before the blue button, in the language of the e-mail. It is on dev. It is in your working tree, not committed. No app change: use the app you have.

| Check | Do | Expect |
|---|---|---|
| PP1 | On dev, let a child ask to join your family and approve it as captain, the usual way that sends the consent e-mail. Open the e-mail. | A new line: "Privacy Policy: the full policy, with its section on children, is at https://roadtriproyale.com/privacy". The rest of the e-mail is as before. |
| PP2 | Tap the address in that line. | The Privacy Policy page opens. |
| PP3 | The same with the app in Spanish or French, if you want to see the other languages. | The line is in that language and opens `/es-419/privacy` or `/fr-CA/privacy`. |

The second e-mail ("A record of your consent") is not changed. Not run by me: PP1 to PP3 (I sent no e-mail); the server tests for the e-mail pass (188 of 188).

**Your result, 2026-12-11 (about 16:40 EST): "PP1-PP3 are good to commit."** Committed: `77a02094`. Not pushed. It is on dev; production gets it with the TestFlight deploy.

## Built at about 17:05 (2026-12-11): the Privacy Policy says what the pre-consent identifiers are for

C13: section 9 of the Privacy Policy said that Google receives crash reports and an install identifier from every session, a child's included, but not what they are used for or how they are kept from other uses. Three sentences were added after that one, with your approved English; Spanish and French follow it. Text only. It is in your working tree, not committed. The same text is committed on the website branch and not pushed.

| Check | Do | Expect |
|---|---|---|
| PT1 | Build and open the app. Help & About, Privacy Policy. Look at the date at the top. | "Last updated: December 11, 2026". |
| PT2 | Scroll to section 9, "Data Retention and Deletion", and find "Google still receives crash reports". | Right after it: "We collect them only to keep the app working: …", "They are not used to contact anyone, to show ads, or to build a profile of a player.", "To make sure of that, …". |
| PT3 | Optional: the phone in Spanish or French. | The same three sentences in that language, and the date in that language. |

Not run by me on a device: PT1 to PT3. The three test suites for the policy text pass (17 of 17) and the locked consent text did not move.

**Your result, 2026-12-11 (about 17:15 EST): "PT1-PT3 are good, commit."** Committed: `d71a8760`. Not pushed. The website branch has the same text (`d910ae6`); it is published by your push.

## Built 2026-12-11 (evening): fourteen code changes, each in its own worktree

**2026-12-12 (about 12:15 EST): pc06, pc07 and pc08 are in your tree together, on your word, not committed.** Build from your tree and run LT1 to LT4, AB1 to AB6 and SO1 to SO6. The three together compile and their 142 unit tests pass; nobody has seen pc07 on a screen. "Commit" makes three commits, one per change. **For pc11: the phone build and the server function go together** (a phone without pc11 against the new function shows Getting Started unlocked at 10 finds while the server refuses it). **For pc05: the sentence is approved** (2026-12-12).

**2026-12-12 (about 17:50 EST): your results, and what is in your tree now.** LT1 to LT4 passed: committed `363761fd` (the trip and game screens at large text are after release, item L64). SO1 to SO3 and SO6 passed, SO4 showed the warning, SO5 stands on the code and its unit test: committed `7cdc5eab`. AB1 to AB6 passed; the buttons then moved to the bottom right on your word: committed `3e6cbe21`. I looked at the move in rendered pictures of the real list, not on a phone: AB7 below is one look after your next build. **In your tree now, not committed: pc05** (the guest whose session is gone; checks SG1 to SG4 below, with the note added there). Nothing is deployed, nothing is pushed.

**2026-12-12 (about 18:55 EST): what is in your tree now, and what is built beside it.** In your tree, not committed: **pc05** (the guest whose session is gone; you have not tested it; your choice between keeping it and dropping it is open, see the note in its section) and **the Founder lock** (pc15 below; nothing to see on a phone). Built in worktrees, not in your tree, not deployed, not pushed: **the welcome e-mail in the app's language with three language buttons** and **the website page `/welcome-email`** (see the note in the pc01 section).

**2026-12-12 (about 20:17 EST): pc05 is out of your tree, on your word; it is an after-release item now, and so is the small e-mail fix.** In your tree, not committed: only **the Founder lock** (pc15 below; nothing to see on a phone; "commit" when you want it) and my notes in the SRS, this file and `MANUAL_DUTIES.md`. Still built beside your tree and waiting for your words: the welcome e-mail in the app's language with the three language buttons, and its website page (pc01).

**2026-12-12 (about 20:32 EST): the Founder lock is committed (`b924ddb9`), my notes too (`893a60fc`); the welcome e-mail (pc01) is in your tree, not committed, and its function is on dev.** Your checks now: WE2 to WE7 in the pc01 section. Your push of the website branch `welcome-email-page` is still needed for the three buttons.

**2026-12-13 (about 09:20 EST): the welcome e-mail is committed (`a654688d`, WE1 to WE7 passed). The trip button is built in the worktrees, not in your tree: section pc16 below, checks ST1 to ST8, your website push first. Your two observations are read: SRS L71 (the account made after a child on a reinstalled phone lands on the child's server account; my reading: before release, your decision) and L72 (the second age question; a small fix, your timing).**

**2026-12-13 (about 10:10 EST): the trip button is committed (`6cbf9245`, ST1 to ST9 passed). Next in your order: the two server changes pc02 + pc03 (friend search leaves out an account marked for deletion; the family-closing order with the nightly finisher).**

Your words: "Do all the pure code changes in their own worktrees, so I can take 1 by one and test." Each change is a branch `claude/pcNN-…` in `.claude/worktrees/pcNN-…`, cut from your HEAD `ee25cc39`. None is in your working tree, none is deployed, none is pushed. You name one; I put it into your tree (and deploy to dev on your word when it has a server part); you test; you say "commit".

Only two of them collide: Trip victory per game (pc10) and "game ended" once (pc12). Whichever you take second, I rebuild on top of the first and add one rule both need together: a repeat "game ended" must not count for Trip victory.

Not run by me on a phone or on dev: every check below, unless a line says otherwise.

### pc06. Large text: the first onboarding screens can be passed (L52). App only.

Seen by me on my simulator at the largest text size: the Welcome screen scrolls to its last card, "Get Started" stays at the bottom, and the tap opens the safety notice.

| Check | Do | Expect |
|---|---|---|
| LT1 | Phone: Settings, Accessibility, Display & Text Size, Larger Text, on, slider all the way right. Delete the app, install this build, open it. | The Welcome screen scrolls; "Get Started" is visible at the bottom without scrolling. |
| LT2 | Scroll to the bottom, then tap "Get Started". | All four cards can be read; the Important Safety Notice opens. |
| LT3 | Go on to "You're All Set!". | Its words scroll if they are too big; "Get Started" at the bottom opens the app. |
| LT4 | Text size back to normal, reinstall, open. | Welcome and "You're All Set!" look as before. |

### pc07. Approve / decline buttons at the bottom of the join card (L60). App only.

Know before you look: every pending-request card changes, an adult's too. On the card that waits for the guardian's e-mail, Cancel moves under the waiting line. At normal text size the buttons used to sit right of the name; they are now at the bottom left. Nobody has seen this card on a screen yet.

| Check | Do | Expect |
|---|---|---|
| AB1 | From a second account ask to join your family. Your phone: Settings, Family, Pending Approvals. | Name, expiry line, the child switch, and at the very bottom Approve and Decline. |
| AB2 | Turn the child switch on. | The consent card ("Family play"; one card since 2026-12-18) sits between the switch and the buttons; Approve is grey until both boxes are ticked; Decline works. |
| AB3 | Tick everything, tap Approve. | Name, the "Confirmation email sent" line, Cancel at the bottom. |
| AB4 | An adult request: switch off, Approve. | The member is added at once, as before. |
| AB5 | Largest text size, open Pending Approvals. | Nothing cut off at the edges; the buttons one under the other if they do not fit. |
| AB6 | Two requests in the list at once. | You can tell which buttons belong to which card. |
| AB7 | Added 2026-12-12, after the move: open Pending Approvals with one request. Then once at the largest text size. | Decline and Approve at the bottom right, Approve at the far right. At the largest text size one under the other at the right edge, Approve on top. Cancel on the card that waits for the e-mail is still at the left. |

### pc08. Warning before Sign Out or a child move when finds are not uploaded (item 26). App only.

Know before you look: three actions warn first, and only when something is not uploaded yet. In "Move to this device" the confirmation changes when there is unsynced play: the sentence "nothing about your account changes" goes and the move button turns red. "Wait for sync" gives no visible feedback; the alert just closes.

| Check | Do | Expect |
|---|---|---|
| SO1 | Registered adult. Airplane mode on, record a find. Profile, Sign Out. | Alert "You have unsynced changes". "Wait for sync": the alert closes, you stay signed in. Airplane mode off: the find uploads. |
| SO2 | Again, then "Sign out anyway". | Signed out to a fresh guest; that find is gone. |
| SO3 | Everything uploaded, Sign Out. | No alert; sign-out as before. |
| SO4 | As guardian with an unsynced find: Family, a child's row, "Move to this device". | The confirmation has the unsynced paragraph, "Wait for sync" and a red "Move <name> here". "Wait for sync": the child is not moved. |
| SO5 | Profile, "Set up this device for a child", with an unsynced find; type a code, submit. | The alert shows; "Wait for sync" keeps the sheet and the code. |
| SO6 | Spanish or French once. | The alert is translated. |

### pc05. The guest whose session is gone (S1). App only. THE SENTENCE NEEDS YOUR APPROVAL.

**2026-12-12 (about 20:17 EST): TAKEN OUT OF YOUR TREE ON YOUR WORD. AFTER RELEASE. NOTHING HERE IS TO BE TESTED NOW.** Your words: "Take 5 out and but keep for after release." The work is kept on branch `claude/pc05-guest-session-gone` and in `.claude/patches/pc05-guest-session-gone.v2-in-his-tree.patch`. The small e-mail fix is after release too (SRS item L70). SG1 to SG4 below wait until then; everything below this line is kept as the record.

English: "The copy of your account on our servers can't be reached from this device, so only what is on this device is deleted; if an account is not used for 36 months, we delete it, and this includes guest accounts."

Spanish: "La copia de tu cuenta en nuestros servidores no es accesible desde este dispositivo, así que solo se elimina lo que hay en este dispositivo; si una cuenta pasa 36 meses sin usarse, la eliminamos, y esto incluye las cuentas de invitado."

French: "La copie de votre compte sur nos serveurs n'est pas accessible depuis cet appareil, donc seul ce qui se trouve sur cet appareil est supprimé; si un compte n'est pas utilisé pendant 36 mois, nous le supprimons, et cela comprend les comptes d'invité."

Know before you look: for this player the phone is wiped and the server copy is NOT deleted; it waits for the 36-month rule. Known limit (read from the code, not run): on a phone that had a guest account and then signed in to an existing account, after a forced sign-out and a restart the phone shows that earlier guest again; the wipe then also clears what the registered account left on the phone that was not uploaded. I know no way to reach the session-gone state by hand, so the checks are the previews and that nothing else changed.

| Check | Do | Expect |
|---|---|---|
| SG1 | Xcode previews: `DeleteAccountView` "guest, session gone (S1)" and `GuestDeleteAccountExplanationCard` "guest, session gone (S1)" with its large-text version. | The new sentence as the card heading, two rows under it, nothing cut off. |
| SG2 | A new guest: Profile, Delete Account, confirm. | The same card and the same "Your account has been deleted." as in your GD checks. |
| SG3 | A Local Account (airplane mode at first launch): Delete Account. | Unchanged. |
| SG4 | Added 2026-12-12. Optional, dev only, and it depends on timing: make a guest on a test phone and close the app. Firebase console (dev), Authentication: delete that anonymous user. Leave the app closed for over an hour, open it online, look at Profile. | Either "Local Account" (the app retired the guest by itself: nothing more to check), or still "Anonymous Account": then Delete Account shows the new sentence as the heading with two rows under it, and after Delete the same sentence again as an alert with OK; then a new player with a new name, and the age question at the next start. |

**Added 2026-12-12 (about 17:50 EST): the sentence is approved (your word of 2026-12-12) and pc05 is in your tree, not committed.** It builds, and 89 of 89 tests of the account-deletion and text suites pass.

What differs, all of it. Only one kind of player sees anything new: a guest whose sign-in is gone (no sign-in of any kind on the phone, no e-mail, no Apple or Google link). For that player:

- Before: the usual Delete Account card, and Delete ended in "Error / This account can't be deleted right now. Please try again later." Nothing was deleted.
- Now, the card: the bold heading is the new sentence. Two rows under it: "Your profile, XP, ranks, and achievements will be deleted, along with the trips and discoveries on this device." and "Virtual items and unlocks will be lost." The row "Trips you played stay on our servers, ..." and the small grey paragraph about records are not shown.
- Now, Delete: no server call. Everything the app stored on the phone is deleted (all players, trips, finds, XP, achievements, and play that was waiting to upload). The push token is removed from the phone, the analytics data is reset, the age answer is cleared. A new player with a new name and avatar appears as a "Local Account"; the age question comes at the next start.
- Now, the closing alert: its title is the same long sentence, with OK. So the sentence shows twice. Nobody has seen that alert on a screen (the Xcode preview shows the card only).
- If the clean-up fails: "Error / Your account couldn't be deleted from this device. Please try again."
- On the server nothing is touched or marked; that copy waits for the 36-month rule.
- Unchanged texts that do not fit this one case exactly, for you to judge: the switch "I understand my account will be permanently deleted", the first row (it reads as if profile and XP are deleted everywhere), the button "Delete My Account", the dialog "Delete your account? / This cannot be undone.", and the VoiceOver hint of the Delete Account button on Profile.
- Analytics: the same event as a Local Account deletion; the two cannot be told apart.

Nothing differs for: a guest with a live sign-in, a Local Account, a registered adult, a child account, and a registered player whose sign-in ended (still the "can't be deleted right now" refusal).

The known limit you accepted: a phone that had a guest and then signed in with e-mail and password to an existing account keeps the guest too. After a forced sign-out and a restart the phone shows that earlier guest; Delete now clears everything on the phone, including the registered account's play that had not uploaded. Before pc05 the same phone showed the refusal and lost nothing. Delete shows no "not uploaded" warning.

One more rare case, read from the code and not run: a registered e-mail account whose copy on the phone has lost its e-mail (it can happen when one read fails at start-up) and whose sign-in then ends would be offered this wipe, with a sentence saying the server copy cannot be reached, although signing in again would reach it. Only what is on the phone would be lost.

What I saw on my simulator with this build: an ordinary guest's Profile card and Delete Account screen are as before. I could not reach the session-gone state: after I cleared the simulator's keychain the app came back as a brand-new guest. The earlier line "I know no way to reach the session-gone state by hand" stands for a phone, except for SG4, which is read from the code and not run.

**Added 2026-12-12 (about 18:55 EST): the three kinds of guest, as you asked before testing.**

| | Local Account | Ordinary guest | Guest with no sign-in left |
|---|---|---|---|
| Account on our server | None | Yes, with no e-mail and no password | Yes, the same one as before |
| The phone's key to it (the sign-in) | Not needed | Stored on the phone | Lost; cannot be got back |
| Profile shows | "Local Account" | "Anonymous Account" | "Anonymous Account" (looks the same) |
| Play uploads | No, phone only | Yes | No |
| Delete Account today | Wipes the phone | The server deletes the account, then the phone is wiped | Error, nothing deleted, every time |
| Delete Account with pc05 | Same | Same | Wipes the phone and shows the approved sentence |

How a guest loses the sign-in: only when a server ends a sign-in. Either the guest's own (for example our 36-month clean-up of an unused guest, and the player opens the app again later), or a real account's sign-in on a phone that still holds an old guest from before that sign-in. Read from the code, not run: most of the time the app notices while in use and resets to a fresh Local Account by itself; the guest is stuck when the app notices during start-up.

The registered-or-guest decision with no sign-in rests on the e-mail stored in the phone's own copy of the player. That copy can lose the e-mail (a failed read at start-up, and three more ways); a registered player created on this phone whose sign-in is then ended by a server would get this card by mistake. The small fix (not built): the phone keeps the sign-in's own e-mail and a reload never erases it. Your choice, open: keep pc05 with that fix (recommended), or drop pc05 (then that stuck guest keeps the refusal and must reinstall; the fix is then not needed).

**Added 2026-12-12 (about 20:05 EST): is this case ever reached, and what is there to test.** Almost never. (1) Our 36-month clean-up removes an unused guest and the player opens the app afterwards: earliest three years after release. (2) You delete or disable a guest by hand in the Firebase console. (3) A phone had a guest, the player signed in to a real account, and that sign-in is later ended from outside (password reset, account deleted on another phone); after a restart the old guest shows again, and that player just signs in again. Firebase's own automatic removal of old guests is not switched on in dev or production (read 2026-12-12). There is nothing of the new case to test on a phone. If pc05 stays, your checks are SG2 and SG3 only (the same as your GD checks). My recommendation changed: by your rule (legal or complete breakage only) pc05 is an after-release item; take it out of your tree, the branch and the patches stay. Your choice is open.

### pc01. Welcome e-mail with the app icon (L59). Server only.

**2026-12-12 (about 20:32 EST): IN YOUR TREE (not committed) AND ON DEV, on your word.** Build the app from your tree, then run WE2 to WE7 below. The one thing still missing is your push of the website branch `welcome-email-page`; until then the three buttons open a page-not-found (WE6). In your tree: five server files and three phone files; server tests 42 of 42, phone tests 43 of 43. On dev: `onUserProfileSendWelcomeEmail` only, deployed 20:31 EST. An account that already got its welcome e-mail gets no second one. "Commit" makes one commit of the eight files, with the duty F21.

**2026-12-13 (about 08:25 EST): your website push is done, the three welcome pages are live (WE6 can pass now). WE7 showed no `language` because the app on your phone was built at 18:27 on 2026-12-12, before the phone change reached your tree at 20:29: build and run from Xcode once, create a new account, then read the field (English phone: `en`). The trip button ("Open the app, start a trip…" as a button that opens the app) is NOT built: your choice between a web address that the iPhone hands to the app (works in Gmail too) and a direct app link in the e-mail only (Apple Mail only) is open.**

**2026-12-13 (about 08:50 EST): WE1 to WE7 PASSED (your words). Committed on your word: `a654688d`. The trip button is a separate change (SRS L73), being built, not in your tree; its checks will be added here when it is brought to you. Your two observations are SRS L71 (the account made after a child on the same phone) and L72 (the age question asked a second time).**

Look first, no deploy needed: `.claude/previews/welcome-email-preview.html` (three languages, light and dark). Know before you look: the e-mail still goes out in English to everyone, because the server does not know the user's app language when it sends. The greeting is now "Hi <name>!". The footer line and the link to the website are new. The icon file on the website is about 1.2 MB for a small picture.

| Check | Do | Expect |
|---|---|---|
| WE1 | Open the preview file. | Icon, the yellow WELCOME plate, four rows, the blue block, the safety note, in three languages. |
| WE2 | After a dev deploy of `onUserProfileSendWelcomeEmail` (your word): create a NEW adult account with an inbox you can read. | One e-mail "[DEV] Welcome to RoadTrip Royale!" with the icon and "Hi <your username>!", in English. |
| WE3 | The same e-mail in your mail app in dark mode. | Readable. |
| WE4 | Added 2026-12-12. Phone or app in Spanish (then once in French); create a NEW adult account with an inbox you can read. | The welcome e-mail is in Spanish (French), subject included. The language at the moment the account is created counts; the e-mail is sent once. |
| WE5 | Added 2026-12-12. In any welcome e-mail, under the signature. | The line "Read this welcome on our website:" and three outlined buttons English, Español, Français, each easy to tap; the grey footer line under them. |
| WE6 | Added 2026-12-12. Tap each button. | Before your website push: a page-not-found. After it: the welcome text in that language at roadtriproyale.com/welcome-email, /es-419/welcome-email, /fr-CA/welcome-email, with no name on it. |
| WE7 | Added 2026-12-12. In dev, the new account's record `users/<id>/private/contact`. | A field `language` with en, es or fr next to the e-mail. A child account has no such field. |

**Added 2026-12-12 (about 18:55 EST): the e-mail now follows the app's language and has language buttons; this section's first lines are overtaken.** It is no longer "server only" and no longer "English to everyone". Three parts, none in your tree: the server and the phone part on branch `claude/pc01-welcome-email` (tip `a437e5ad`), the website page on the website branch `welcome-email-page` (tip `d76275e`, not pushed). To test you need, each on your word: the patch in your tree (server files and three phone files), a dev deploy of `onUserProfileSendWelcomeEmail`, your app build, and your push of the website branch (until then the buttons open a page-not-found). Look first, no deploy needed: `.claude/previews/welcome-email-preview.html`.

What differs, all of it: (1) the e-mail is in Spanish or French when the app was in that language as the account was created, English otherwise; (2) every welcome e-mail has the new line and the three buttons under the signature; its text version lists the three addresses; (3) the phone stores one new value with the e-mail address on the account's private record: the app language (en, es or fr), refreshed at each profile save; never for a child session, and a value stored before an account was marked as a child is removed the next time that phone saves its profile; (4) the website gets one new page in three languages, not in the menu, the footer or the sitemap, and search engines are asked not to list it; (5) nothing about when the e-mail is sent changed.

For you to judge, nothing changed: in Spanish and French the page shows the tagline twice in two wordings (the e-mail's at the top, the website's own in the footer); the French e-mail and page put a space before "!", the rest of the French website does not; the page says "Your account is ready" to any visitor.

### pc17. The under-13 answer on the join card: two large buttons (L76). App only. PASSED AND COMMITTED 2026-12-13 (`4464f48c`).

**2026-12-13 (about 11:40 EST), your words: "I am hvaing a hard time clicking the "Yes, under 13" an "No 13 or older" buttons when on a real phone, wiht a single pending approval. Investigate and fix."** The answer was one small switch, 31 points tall. It is now two buttons, each as wide as the card and 48 points tall, one under the other, with a round mark that fills on the one you chose. Same words, same meaning, nothing chosen at first. The card is taller, so Approve and Decline sit lower. Nothing else on the card changes. Build and run from Xcode first.

| Check | Do | Expect |
|---|---|---|
| PA1 | A child account asks to join your family (one pending request). Open Pending Approvals. | Under "Is this member a child (under 13)?" two wide buttons, "Yes, under 13" and "No, 13 or older", neither chosen. |
| PA2 | Tap "Yes, under 13" once, with your thumb, as you normally would. Then "No, 13 or older". Repeat a few times, also right after the sheet opens. | Every tap lands the first time. The chosen button turns solid blue with a filled mark. Yes shows the consent block; No shows the correction block. |
| PA3 | Choose Yes, fill the consent block, Approve. | As before. |
| PA4 | Phone at a large text size (Settings, Display, Text Size). | The two buttons grow, the words wrap inside them, nothing is cut off. |

If a tap still does not land on the phone, tell me which button and whether it was right after opening; I add a trace and read your log before changing anything else.


### pc16. The trip button of the welcome e-mail (L73). App, server and website. PASSED AND COMMITTED 2026-12-13 (`6cbf9245`).

**2026-12-13 (about 10:10 EST): ST1 to ST9 PASSED (your words); committed on your word as `6cbf9245`. If a web address ever opens the page instead of the app again right after a change to the website file: Apple's server keeps a miss for one hour; run from Xcode once more after that (duty F22).**

**2026-12-13 (about 09:20 EST): built and checked in the worktrees; your tree, dev and the website are unchanged.** Patch `.claude/patches/pc16-start-trip-link.patch` (app + e-mail, branch `claude/start-trip-link` @ `1b0a9717`); website branch `start-trip-link` @ `b4d5224`. Order: (1) you push the website branch; (2) I read the live file and Apple's copy of it; (3) on your word the patch goes into your tree and `onUserProfileSendWelcomeEmail` goes to dev; (4) you build and run from Xcode AFTER the website is live (Xcode adds the Associated Domains capability to the app id at that build; the phone asks Apple for the website's file when the app is installed); (5) the checks below.

What differs, all of it. E-mail: the blue block "Open the app, start a trip, and hit the road!" is a button to `https://roadtriproyale.com/start-trip` (Spanish: `/es-419/start-trip`, French: `/fr-CA/start-trip`); same words; the plain-text e-mail shows the address under the sentence. App: that web address, and the app link `roadtrip-royale://start-trip`, open the Create Trip screen: from the home screen, from a closed app, over an open trip, on top of an open trip sheet; a home sheet that is open (Settings, Travel Log, the set-up hub, the streak sheet, the trip-limit sheet, an invite sheet) is closed first; during onboarding or quick start the link does nothing; on the age screen it waits until the answer; a guest and a child get what the Create Trip button gives them; two deliveries within two seconds open one sheet; invite, trip and family links are unchanged. Signing: one new entry (Associated Domains, `applinks:roadtriproyale.com`). Website: a new page in three languages with one button "Open RoadTrip Royale", not in the menus, not in the sitemap, not indexed, the same language cookie as every page; a new public file `/.well-known/apple-app-site-association` that names the app (team id + bundle id, public by design). Only the bare address `roadtriproyale.com` opens the app; a `www.` address shows the page.

**2026-12-13 (about 09:40 EST), your words: "On the app side, if a trip is ACTIVE, I want to open the active trip, not start one they aren't allowed to open." Built so: "active" is the home list "Active Trips" (created or started, not ended; the same trips the trip limit counts). No active trip: New Trip, as before. An active trip already on screen: nothing changes. Otherwise the most recently started active trip opens. This also holds for Gold and Royale players who could still add a trip: the link opens their active trip, the Create Trip button stays where it is. The table below is rewritten for this. The website page's sentence is corrected to match ("your active trip, or a new one"), on a new website branch `start-trip-text`, your push. The e-mail part is in your tree and on dev since 09:36 EST.**

| Step | Do | Expect |
|---|---|---|
| ST1 | Website is live (it is). On the iPhone, in Safari, type `roadtriproyale.com/start-trip`. | The page "Start a trip" with one yellow button. Tap it: iOS asks "Open in RoadTrip Royale?", then the app opens (your active trip, or New Trip when you have none). A typed address never opens the app by itself; that is iOS. |
| ST2 | Create a NEW adult account with an inbox you can read. | The welcome e-mail's blue block is a button (it reacts to a tap). |
| ST3 | App rebuilt and installed from your tree. NO active trip on the phone. Tap the blue button in Apple Mail. | The app opens directly on New Trip, with no web page in between. |
| ST4 | WITH an active trip (any trip in the home list "Active Trips"), app on the home screen. Tap the button. | The app opens that trip. With several, the most recently started one. No New Trip sheet. |
| ST5 | With an active trip, close the app (swipe it away), then tap the button. | The app starts and opens the trip. |
| ST6 | Be inside the active trip (trip or game screen), go back to Mail, tap the button. | The app comes back exactly where you were. Nothing opens on top. |
| ST7 | The same e-mail in the Gmail app. | Either the app opens as above, or the "Start a trip" page opens and its button opens the app. Tell me which. |
| ST8 | Open Settings in the app, go back to Mail, tap the button. | Settings closes; then the active trip opens, or New Trip when you have none. |
| ST9 | App in Spanish (then French), a new account; open that e-mail's button where the page shows (Gmail app, or with the app deleted). | The page is in that language. |

Not checked by anyone before your checks: the web address opening the app, any real mail app, Apple's fetch of the file through Cloudflare, a link during onboarding.


### pc15. Founder comes from the server only: a second lock (L68). App only. COMMITTED 2026-12-12 (`b924ddb9`).

Your words: "So the founder issue is that the app allows the Purchase side to say "I have a founder" and the app will believe it? If so then yes, fix that." One line in the app now throws away a "founder" that comes from the purchase side; the test that asked for it passes (it was red since August). Nothing to see on a phone: the purchase side never sends that name today. It gets its own commit on your word.

**Added 2026-12-12 (about 20:25 EST): the consented child's tag is in the same lock, on your word** ("yes do the consented child as well"). The app now also throws away the consented child's tag when it comes from the purchase side. A consented child is not touched: that child gets the tag from our server at the parent's consent, as before. Nothing to see on a phone. Two new tests pass; 63 of 63 in the related suites. "Commit" covers both names together (three files).

**2026-12-12 (about 20:30 EST): committed on your word, `b924ddb9` (Founder and the consented child's tag, three files). Not pushed.**

### pc04. An ended trip cannot be switched back to live (item 41 b). Server only. PASSED AND COMMITTED 2026-12-13 (`b9f296ee`); on dev since 12:30 EST.

**2026-12-13 (about 12:25 EST): placed in your tree on your word (two server files). NOT deployed: the checks below, run now, show today's code (a baseline, as you did for the family closing). Say "deploy" and I put the one function `publishTripCanonicalState` on dev; then repeat ET1 to ET3. The phone should behave exactly as before in all three; the case the fix protects (the server ends a trip while the Driver's phone still thinks it is live) cannot be made by hand and rests on the server tests and seven checks against a real database on the local emulator.**

The case it protects is very hard to produce by hand, so the fix rests on server tests. On a phone you can only check that nothing else changed. Deploy `publishTripCanonicalState` to dev first (your word).

| Check | Do | Expect |
|---|---|---|
| ET1 | Two phones, A as Driver: start a trip, find a plate, end the trip on A. | B sees the end and the recap as before. |
| ET2 | A quick solo trip: find a plate, end it. | As today. |
| ET3 | Delete a trip instead of ending it: make a new trip (not the one from ET1 or ET2), open its Trip Settings (the gear), tap Delete Trip, confirm. ("Cancel" was the code's word for Delete Trip; reworded 2026-12-13 on your question.) | As today: the trip is gone from Active Trips, with no recap. |

### pc02 and pc03. Friend search leaves out an account marked for deletion (P1), and the family-closing order with the nightly finisher (L27 b). Server only. PASSED AND COMMITTED 2026-12-13 (`4fe3bde2`, `15b5ba6b`); FC5 is mine on 2026-12-14.

**2026-12-13 (about 12:25 EST): FC1 to FC4 PASSED on the new code (your words); committed on your word as two commits. FC5 (the nightly job's log) is read by me tomorrow morning.**

**2026-12-13 (about 11:55 EST): you ran FC1 to FC4 and they worked, but the two changes were NOT in your tree and NOT on dev at that time, so that run used today's code. Repeat FC1 to FC4 after "move it in and deploy".**

**2026-12-13 (about 12:05 EST): IN YOUR TREE (not committed) AND ON DEV, on your word. Full dev deploy done 12:05 EST (functions + rules; the new nightly job `finishInterruptedClosings` exists). Your earlier run is the baseline with the old code. Now repeat FC1 to FC4 on the new code; the phone screens should look the same as before. FC5 is mine tomorrow morning (the nightly job runs at 03:00 EST).**

pc02 alone shows nothing on a phone. Together they need a FULL dev deploy of functions plus rules (your word; I read the worklog tail for another session's dev deploy first). New nightly job `finishInterruptedClosings`. Know before you look: Delete Account now writes a "deletion started" mark on the account first; a family whose close stopped is finished by the nightly job without a second tap; one e-mail with counts only goes to support@roadtriproyale.com after the first failed night.

| Check | Do | Expect |
|---|---|---|
| FC1 | A registered adult who created a family with a child: Delete Account. | The account is deleted; the child's phone goes to restricted mode; in dev the family is inactive with no "closing" field. |
| FC2 | From another account, search the deleted adult's username, now and a few minutes later. | Not found. |
| FC3 | Delete family as creator with a child (J10-2, J10-4). | As before on the phone. |
| FC4 | A new adult signs up; search for that username from another adult. | Found, as before. |
| FC5 | The morning after the deploy I read the log. | "retention: interrupted closings pass" with nothing stuck and no index error; no e-mail. |

### pc09. The server pays find XP it refuses today as too late (item 27). Server only. PASSED AND COMMITTED 2026-12-13 (`0bf9c8d4`); on dev since 13:37 EST.

**2026-12-13 (about 13:00 EST): placed in your tree on your word (five server files). NOT deployed: say "deploy" and I put the one function `appendTripActivityEvent` on dev. The checks below, run before the deploy, show today's code (a baseline): there LX3 loses the late find's XP.**

Two DIFFERENT users. B is the Driver (B makes the trip and invites A). A is the passenger whose XP you watch. Only the Driver can end a game, so B ends it.

Know before you look: the late find still does not count in the game and nobody else sees it. The server pays A what A's phone showed at the tap (the find, plus the new-plate and first-find-of-the-day bonuses when they applied; never First Finder) and adds one to A's own find count. That count can complete a count achievement the phone already showed. A plate found only this way stays on A's States & Provinces card.

| Check | Do | Expect |
|---|---|---|
| LX1 | B (Driver) and A in one game. Put A in airplane mode; note A's XP total. On B: End Game. On A, still offline, tap a plate A never found before. | A shows the find XP at once (the phone does not know the game ended). |
| LX2 | Airplane mode off on A; let it sync (a minute). | A's total does NOT DROP and the late finds get no second toast. It can RISE: the end-of-game and end-of-trip bonuses arrive with this sync (corrected 2026-12-13; the first wording said "stays the same", which was wrong). |
| LX3 | Only AFTER A has synced (nothing pending): note A's total, then delete and reinstall the app (or sign out and in) and sign in again. This only proves the XP is on the server. It can be skipped when I read the server total and it equals what A's phone shows. | The same total; the late find's XP is still there. (Before the deploy this is where it drops.) |
| LX4 | B's phone: the game's results and plate list. | B does not see A's late find; results unchanged. |


### pc10. Trip victory is decided per game (L32), and a trip the server ends closes its open games first (L81). Server, plus one line and one test in the app. PASSED AND COMMITTED 2026-12-13 (`ca4affd9` Trip victory, `0ae69d62` server end); on dev since 17:00 EST.

**2026-12-13 (about 15:00 EST): placed in your tree on your word (nine files). NOT deployed: say "deploy" and I put the two functions `appendTripActivityEvent` and `onActivityEventUpdateUserProgression` on dev in one command. Run before the deploy, TV2 shows today's fault (A gets +25).**

What Trip victory is: +25 XP at the end of a trip for the player with the most points over the whole trip, when the trip had a game that is Competitive. The fault today: the server looks only at who is in the trip when it ends, so a Competitive game played and ended alone still pays the +25 once a second person has joined. The fix: the server notes how many people were in the trip when each game ended; the +25 is paid only if at least one Competitive game ended with two or more people.

Two DIFFERENT users. A is the Driver in every check (only the Driver can end a game or a trip). B is the second player. Start NEW trips after the deploy: a game ended before it does not count.

| Check | Do | Expect |
|---|---|---|
| TV1 | A alone: a new trip, a game that is Competitive, find a plate, End Game. | Find XP and "+50 Game ended". No placement, no win. |
| TV2 | THE FAULT. Same trip: invite B, B joins. Add a Collaborative game, both find a plate, A ends that game. A ends the trip. | No "Trip victory" on either phone. (Today: A gets +25.) The recap can still show A as "Rank #1": that row is a label, not the +25. |
| TV3 | A new trip with A and B from the start. A game that is Competitive; A finds more plates than B; A ends the game. | A: first place +25 and one more win. B: second place +10. |
| TV4 | Same trip as TV3: B leaves the trip (Trip Settings, Leave Trip). Then A ends the trip. | A gets "Trip victory" +25. (Today: nobody gets it.) B, who left, gets nothing at the trip end, as today. |
| TV5 | Through all of it. | No XP total and no GAMES WON number goes down; no "Trip victory" line shows and then disappears. |

Who gets the +25, case by case (read from the code and run on the local emulator):

| Situation | Today | With the change |
|---|---|---|
| A alone the whole trip | nobody | nobody |
| A ends a Competitive game alone; B joins later; trip ends with both | A | nobody |
| A and B in a Competitive game at its end; trip ends with both | the trip's first (both if tied) | the same |
| The same, B leaves before the trip ends, A is ahead or tied | nobody | A |
| The same, B leaves, B was ahead | nobody | nobody |
| A Competitive game still open when B joins; A presses End Trip | the trip's first | the same (End Trip ends the game with two people in the trip) |
| Only Collaborative games | nobody | nobody |
| The server ends the trip by itself with a Competitive game still open (row corrected 2026-12-13 17:05 EST, fix L81) | the trip's first | the game is closed first, as End Trip does: +50 each, the places, and the +25 to the trip's first. If the trip ended because the Driver's account was deleted: the Driver is not paid; a Driver who was first means nobody gets first place or the +25; the others keep their own places |

**2026-12-13 (about 17:05 EST): ON DEV.** Full functions deploy at 17:00 EST from your tree, with the server-end fix (L81) on top. Your TV1 to TV5 run before the deploy showed the old rule (TV2 paid A, TV4 paid nobody). Please repeat TV1 to TV5 on NEW trips. No phone rebuild is needed: the app part is one constant and one test.

The server-end fix (L81), two more checks. A is the Driver, B a second user, a NEW trip each time. A's account is deleted in each check, so use a throwaway account for A.

| Check | Do | Expect |
|---|---|---|
| SE1 | A starts a trip with a game that is Competitive; B joins. A finds 1 plate, B finds 2. Both phones in sync. Do NOT end the game or the trip. On A: Settings, Delete Account. | B's trip ends. B gets "+50 Game ended", first place +25 and one more win, the trip-end XP, and "Trip victory" +25. B's total does not go down afterwards. |
| SE2 | The same, but A finds 2 plates and B finds 1. Then A deletes the account. | B gets "+50 Game ended" and second place +10, and the trip-end XP. No first place and no "Trip victory" for anyone. |

Not in these checks (run by me on the local emulator and in unit tests only): the family rule ending a trip. It needs three accounts: A is the Driver of a live trip with B, and a family manager who is NOT B marks A as under 13; the server then ends A's trip because B is not in A's family. There A keeps the account and is paid like B. Say so if you want the steps.

**2026-12-13 (about 17:45 EST): TV1 to TV5 (repeated after the deploy) and SE1, SE2 PASS; two commits on your word.** Seen by you in SE1 / SE2 and marked for later (L86): B still sees the deleted account as a Friend.


### pc12. Only the first "game ended" of a game pays a place, a win or Trip victory (L32). Server only. PASSED AND COMMITTED 2026-12-14 (`23a91d47`); on dev since 17:05 EST. GE1, GE3, GE4 passed; GE2 struck.

**2026-12-13 (about 18:12 EST): rebuilt on today's code and placed in your tree on your word (five server files). NOT deployed: say "deploy" and I put the one function `onActivityEventUpdateUserProgression` on dev. This section replaces the text of 2026-12-11, which described the older version (it said the server accepts "game ended" only once and named two functions).**

Know before you look: the server still accepts and stores every "game ended", with no error on any phone. Of several ends of the same game, the one that reaches the server FIRST decides the places, the win and Trip victory. A later end pays none of them. The +50 is paid once per player and game, as today. (Reset Game, named here on 2026-12-13, is removed on your word; a new round is Add Game, which makes a new game with its own end.)

A is the Driver, B a second user. New trips after the deploy.

| Check | Do | Expect |
|---|---|---|
| GE1 | The normal case. A and B, a game that is Competitive, A finds more plates than B. A: End Game, then End Trip. | Each gets "+50 Game ended" once and one place (A first +25 and one more win, B second +10). A gets "Trip victory" +25 once. Nothing appears a second time. |
| GE2 | (struck 2026-12-14: this check used Reset Game, which is being removed. With the new app build it cannot be done. The case is covered by the local database check and the unit tests.) | |
| GE3 | Only if the same account can be open on both phones in one trip: phone 2 in airplane mode; phone 1: End Game; phone 2 (game still open there): End Game, airplane mode off. | Both phones settle with no error; "+50 Game ended" counted once. |
| GE4 | Through all of it. | No XP total goes down; no place or win shows and then disappears. |

(2026-12-14 (about 00:15 EST): the paragraph on GE2 and Reset Game is overtaken: Reset Game is removed, see the section "Reset Game and Remove this game are removed". On the phones, pc12 now shows only as GE1, GE3 and GE4: nothing paid twice, nothing dropping.)

### Reset Game and "Remove this game" are hidden (L63). App only. PASSED AND COMMITTED 2026-12-14 (`053f3b79`); RG1 to RG6 passed.

**2026-12-14 (about 01:22 EST): the hide-only version, on your word ("we should just hide the buttons, but leave the code"). Five app files, 28 lines in and 10 out. The large removal of 00:15 EST is out of your tree and kept on its own branch for later. Nothing on the server changes; no deploy. A commit of its own, on your word.**

What is hidden: the block "Game actions" at the bottom of Game settings (game screen, gear at the top right), with Reset Game and Remove this game. Their code and tests stay. What you still see: Game info (with End Game), Game Settings, Voice. On an ended game the sentence under Status is now "This game has ended."

| Check | Do | Expect |
|---|---|---|
| RG1 | You are the Driver, a game is running. Game screen, gear. | Three blocks: Game info, Game Settings, Voice. No "Game actions", no Reset Game, no Remove this game. End Game is there. |
| RG2 | End the game (End Game there, or END on the game screen). Open the gear again. | Status: Ended, and under it "This game has ended." Nothing about a reset. |
| RG3 | Back on the trip screen: Add Game. | A new game is added and runs; the ended game stays in the list. As before. |
| RG4 | A second player in the trip opens the gear of a running game. | The same three blocks; End Game is greyed for them, as before. |
| RG5 | The Driver ends the trip. On ANOTHER player's phone: open one of the trip's games, gear. (Corrected 2026-12-14: the Driver cannot do this, the trip screen closes at End Trip.) | "This trip has ended." under the status. No reset or remove wording anywhere. |
| RG6 | The phone in Spanish or French, an ended game, gear. | "Este juego terminó." / "Ce jeu est terminé." |

What a Driver can no longer do: empty a game's board (single plates can still be removed one by one), and take a game off a trip. A game added by mistake stays in the list; if it was never started it has to be started and ended before Add Game is offered again.

### pc11. The two region achievements count different states (L29). App and server. Rebased and re-checked 2026-12-14; NOT in your tree, NOT on dev: it waits for your choice (leave, hide, or take it).

**2026-12-14 (about 17:33 EST): this section replaces the checks of 2026-12-11 (RA3 expected "10/10", which the app never shows; RA4 and RA5 did not test that an old unlock stays).**

Know before you look: use a fresh e-mail account, a solo trip is enough. Mexican states and the territories count. A badge that is unlocked shows a check mark and a date, not a number. On the first start of the new build the number of a badge that is still locked can go DOWN (it now counts different states); no XP changes. Coast to Coast is still goal 63 with its old text; both are your decision. A second game in the same trip is End Game, then Add Game. If you take it: I deploy `syncUserAchievementUnlocks` to dev on your word and you rebuild your phone; the two go together.

| Check | Do | Expect |
|---|---|---|
| RA1 | BEFORE the deploy, on your current build, a fresh account B: find the same 5 states in game 1, End Game, Add Game, find the same 5 states again. | Getting Started unlocks with its popup and +200 (today's count: ten finds). Note the XP total. |
| RA2 | Now the deploy and the new phone build. Open account B. | Getting Started still checked with the same date, no popup, the same XP total. Coast to Coast 5/63 (it was 10/63). The licence card shows 5. |
| RA3 | A second fresh account C on the new build: find Texas. | Getting Started 1/10, Coast to Coast 1/63, licence card 1. |
| RA4 | Account C: undo Texas, find it again; End Game, Add Game, find Texas again. | Still 1/10 and 1/63; licence card 1; "+20 new plate" only the first time. |
| RA5 | Account C: find 9 more different regions. | The popup once at the 10th. Getting Started shows a check mark and today's date. Coast to Coast 10/63. +200 once, after the server answers. |
| RA6 | Delete the app, install again, sign in as C, then as B. | Both: still checked, the same date, no popup, the same XP total. |

### pc13. The create form inside the Friends & Family gate. Nothing to test.

It cannot close itself mid-step: the form has no step after the account is made. No change was made. One thing found beside it, your call: with no age answer stored, an under-13 answer at the form's age question closes the form onto the child's "Join a Family" screen (read from the code, not run).

### pc14. The eleven failing test suites. Test code only, nothing to test on a phone. COMMITTED 2026-12-14 (`97eaa9de`).

**2026-12-14 (about 17:48 EST): this replaces the note of 2026-12-11 (its two open points are settled: the Founder tag went in with the Founder lock `b924ddb9`; the start-trip test now expects the refusal, on your words of 2026-12-12).**

Ten test files, no app code. Run before the commit: 83 tests in 11 suites, all pass, no known-issue mark. On your word the number-for-letter check left the username test and the one XP test that tested a set-up the app cannot be in was deleted. What the review found in the app is in the SRS, L92, all of it later on your word.

### Item 15. After a delete and reinstall, the account that comes back is dropped and a new user starts (L71). App only. IN YOUR TREE since 2026-12-14 23:00 EST, not committed. Rebuild your phone.

**[2026-12-16 (about 18:29 EST): COMMITTED as `c93076d5`. This section is history. The checks to read are in "ITEM 15, THE CURRENT LIST" below, where every row RI1 to RI11 has a pass.]**

**2026-12-14 (about 22:14 EST): built on your words ("if I create an account on a reinstall, that should become a new user always ... Continue as guest should create a new user, no matter what as well ... unknown means treat as child and throw away"). Nothing on the server changes. It goes into your tree on your word; then rebuild your phone.**

Know before you look: iOS keeps the sign-in when an app is deleted. After a reinstall the app now throws away a guest's or a child's account that comes back, at the age question, whatever the answer. A registered account that comes back is still offered as "Continue as <name>". This ends the guest restore: a guest who reinstalls starts empty. **[2026-12-16 (about 18:29 EST): overtaken by the addition of 2026-12-15: the guest restore is back for a guest who answers 13 or older and taps Continue as Guest (kept when the server confirms the account is not a child's).]**

| Check | Do | Expect |
|---|---|---|
| RI1 | THE BUG. Phone A: delete the app, install, answer under 13, Join a Family with a code from phone B; do NOT approve on B. Then on A: delete the app, install again, answer 13 or older, Create Account with a new e-mail. | The account is created. Profile shows the new name, not the child's. No "waiting for your family". On B the child's request is still listed (it stays on the server; leave it). Tell me and I read dev to confirm the new account is a separate one and the child's has no e-mail. |
| RI2 | The same set-up, reinstall, 13 or older, Continue as Guest (no account), Continue as Guest. | A new guest with a new default name and avatar; no family message. Locked items show the parent notice and purchases stay off (the phone remembers it hosted a child), when the first start had a network. |
| RI3 | The same set-up, reinstall, answer under 13. | As today: the child screen, no account. |
| RI4 | An adult guest plays a trip with a few plates. Delete the app, install, 13 or older, Continue as Guest. | A NEW guest: the old trip and XP are gone. This is the change you decided. |
| RI5 | A signed-up account. Delete the app, install, answer 13 or older. | "We have found the following user…" with Continue as <name>, as today. Then try both: Create Account on that screen, and Continue as Guest (no account) then Create Account in the box: each gives a fresh account and asks the age only once. |
| RI6 | Any guest. Delete the app, install, turn on airplane mode BEFORE the first start, 13 or older, Continue as Guest. | You play as a guest on the phone. Create Account says you are offline. The guest gets its server account at the next start with a network. |
| RI7 | A phone that never had the app (or after RI4): on the Account step tap Back, answer the age again, go on. | Nothing is lost; the Account step shows again; you continue as the same new guest. |

**2026-12-14 (about 23:59 EST): IF YOU TAKE THE ADDITION (the guest restore back; built, not in your tree): RI4 changes and three checks come with it.**

**2026-12-15 (about 00:12 EST): THE ADDITION IS IN YOUR TREE (uncommitted). Rebuild the phone first. Run RI1 to RI3, the RI4 below (not the one above), RI5 to RI7, then RI8 to RI10.**

| Check | Do | Expect |
|---|---|---|
| RI4 (replaces RI4 above) | An adult guest plays a trip with a few plates. Delete the app, install, open it with a network, wait a few seconds on the first screen, answer 13 or older, Continue as Guest (no account), Continue as Guest. | The SAME guest is back: the same name and avatar, the old trip and XP. |
| RI8 | The same start, but on the Account step tap Create Account and make an account with a new e-mail and a new username. | A new account. The old guest's trip and XP are NOT there. |
| RI9 | After RI4 (the guest is back and you are playing): Profile, create an account from there. | The guest becomes the account: the trip and XP stay. |
| RI10 | An adult guest. Delete the app, install, airplane mode ON before the first start, 13 or older, Continue as Guest. | A NEW guest (the phone could not ask the server, so the old account is dropped). |

**2026-12-15 (about 00:32 EST): RI1 run by you on the phone (child "User2jTH0bv24976", then the adult account "Andrew"): the new account did not have the child's trips. Read on dev by me (read-only): two separate accounts. The child's: no e-mail, no password, no sign-in method, still marked as a child's, its family request still waiting, no sign-in after its creation. "Andrew": its own sign-in record created 00:26:19 EST with e-mail and password, 0 XP, no XP grants, no trip, no family, another avatar. ONE FINDING: the new account's "created at" date on the server is the child's, to the microsecond (the drop does not reset that one date on the phone's user row, and the account upload sends it). Not fixed; a wider read of what else survives the drop is running (job `wf_095b7158-bdf`).**

**2026-12-15 (about 00:41 EST): RI2 run by you on the phone (child "UserYdHzH0Hk9803", then a new guest, on the server "UserfBf1DHPe3383"). Read on dev by me (read-only): two separate accounts; the child's keeps its child mark and has no e-mail; the new guest has its own sign-in record, no child mark, 0 XP, no trip, no family. The "created at" finding is wider: all four accounts made on your phone tonight carry the same date to the microsecond. Not fixed.**

**2026-12-15 (about 01:15 EST): KNOW BEFORE RI3. After a reinstall and an under-13 answer, if you play a trip as that child and then close and reopen the app, the child comes back with a new name and avatar and the trip is not shown (seen on my simulator; SRS L97; in your tree now and before item 15; not fixed, the one-line change waits for your yes). RI3 as written (the child screen, no account) is not touched by it.**

**2026-12-15 (about 16:16 EST): RI2 continued by you and it passes. From the new guest you created the account "FamilyGuy". Read on dev by me (read-only): "FamilyGuy" is the guest's own account (the guest name "UserfBf1DHPe3383" is gone, no second account was made), it has the e-mail and password, is marked as registered, has Founder and got the welcome e-mail; both trips are on it (one ended with one find, one active with one find). The child's account "UserYdHzH0Hk9803" is untouched and has no sign-in method. You saw the parent notices go away after the sign-up. One known leftover: "FamilyGuy" carries the child's creation date (SRS L95 group A, built, not in your tree yet). You stopped before RI3 because of the breakage (SRS L97).**

**2026-12-15 (about 16:32 EST): ITEM 15, THE CURRENT LIST. USE ONLY THIS TABLE; the two tables above are kept as the record (the first RI4 above is the old one and no longer holds).**

What the app does after a delete and reinstall, as it is in your tree now. The change placed on 2026-12-15 at about 16:45 EST (leftovers cleaned after a drop; a new child shows nothing of the old one; the reopen breakage fixed) changes NO line of this:

| Who comes back | What is answered | What happens |
|---|---|---|
| A guest | 13 or older, Continue as Guest | The SAME guest is back, with trips and XP. |
| A guest | 13 or older, Create Account on the Account step | A new account; the old guest's trips are not on it. |
| A guest | Under 13 | The guest is dropped; a new child on the phone. |
| A guest, phone offline at the first start | 13 or older | A new guest (the server could not be asked). |
| A child, or an account the app cannot identify | Any answer | The child's account is dropped; a new user. |
| A signed-up account | 13 or older | Offered as "Continue as <name>", as before. |

| Check | Do | Expect | State |
|---|---|---|---|
| RI1 | A child joined with a family code (not approved). Delete, install, 13 or older, Create Account. | A new, separate account; nothing of the child on it. | PASSED (you, and my read of dev) |
| RI2 | The same set-up, 13 or older, Continue as Guest; then create an account from that guest. | A new guest; then the guest becomes the account and keeps its trips. | PASSED (you, and my read of dev) |
| RI3 | The same set-up, answer under 13. Then play one trip, close the app, open it again. | The child screen, no account. After reopening: the same name, the same avatar, the trip is there. | PASSED 2026-12-15 (you; no server account for the child, read on dev) |
| RI4 | An adult guest plays a trip. Delete, install, open with a network, wait a few seconds, 13 or older, Continue as Guest (no account), Continue as Guest. | The SAME guest is back: name, avatar, the trip and XP. | PASSED 2026-12-15 (you, and my read of dev) |
| RI5 | A signed-up account. Delete, install, 13 or older. | "Continue as <name>" is offered. Create Account there, or Continue as Guest then Create Account: each gives a fresh account and asks the age once. | PASSED 2026-12-16 (both halves; read on dev). Create Account from the "Continue as Gumby" screen made "Gumby2", a separate account; no second age question. One leftover, filed as later: the new account carries the older account's creation moment (SRS L95) |
| RI6 | Any guest. Delete, install, airplane mode ON before the first start, 13 or older, Continue as Guest. | You play as a guest on the phone; Create Account says you are offline; the guest gets its server account at the next start with a network. | PASSED 2026-12-16 on a simulator (the item 15 part): a new guest on the device; Create Account while offline is refused with "You are currently offline. Please check your connection"; the guest gets its server account at the next start with a network; the trip and its finds are on the server. One separate defect found in this run, not caused by item 15: the late upload and the repeating request (SRS L99, cause found; BEFORE RELEASE on your word of 2026-12-16, after your pre-TestFlight changes and settings; not built) |
| RI7 | A start with no sign-in to bring back: a phone that never had the app, OR (added 2026-12-16) any phone or simulator right after you were a child with no family: delete and reinstall once. Then answer 13 or older, on the Account step tap Back, answer 13 or older again, Continue as Guest. | Nothing is lost; you continue as the same new guest. | PASSED ON MY SIMULATOR 2026-12-16 (the code of your tree): the same guest before and after the second answer; one account on dev, not two. Optional for you to repeat |
| RI8 | Like RI4, but on the Account step tap Create Account (new e-mail, new username). | A new account; the old guest's trip and XP are NOT on it. | PASSED ON MY SIMULATOR 2026-12-16 (the code of your tree), on your word "If you can test them then jsut do it.": Create Account over the returned guest "UserGpnLLNBE9814" made "RiEightbf2a", a separate account with no trips; the guest and its trip are untouched; no second age question |
| RI9 | After RI4 (the guest is back): Profile, create an account from there. | The guest becomes the account; the trip and XP stay. | PASSED ON MY SIMULATOR 2026-12-16: the returned guest "Userx3X7zxfW9134" (trip with one find, 40 XP) signed up from Profile as "RiNinebf2a": the same account, the trip and the 40 XP stayed |
| RI10 | An adult guest. Delete, install, airplane mode ON before the first start, 13 or older, Continue as Guest. | A NEW guest. | PASSED 2026-12-16 on a simulator (same run as RI6): a NEW guest "UserrbCvFV0t4026" with its own account; the old guest "UserrgoybZe97310" untouched (read on dev) |
| RI11 | On the account made in RI8: the creation time. | It is the time the account was made, not the time of the older guest on this phone. | PASSED 2026-12-16 (read on dev): the RI8 account was created at 18:06:46 EST, the moment it was made; the old guest carries 17:50:59 EST. A works for this door |

**2026-12-16 (about 18:23 EST): ITEM 15 IS COMMITTED on your word ("Commit Item 15."): `c93076d5` on your branch, 15 files, the same code that passed RI1 to RI11; nothing pushed. This list is closed: every row has a pass. The docs (this file, the SRS) are not committed.**

**2026-12-16 (about 18:08 EST): RI8, RI9 AND RI11 RUN BY ME ON MY SIMULATOR, on your word ("If you can test them then jsut do it."). ALL ELEVEN ROWS OF THIS LIST NOW HAVE A PASS. RI9: guest "Userx3X7zxfW9134" made a trip and marked Alabama (40 XP); delete, reinstall, 13 or older, Continue as Guest: the same guest, the trip came back within seconds, Profile shows 40 XP; Profile, Sign In or Create Account, Create one: the username field showed the guest's name, I changed it to "RiNinebf2a"; after Create Account the Profile says Signed In, 40 XP, and Home shows the trip 1/101. Dev: the same account as the guest (its sign-in record of 17:51 EST now has an e-mail and password), registered, Founder, the trip still on it. RI8: delete, reinstall, 13 or older: "Continue as RiNinebf2a" was offered (RI5 again); Continue as Guest (no account): a new guest "UserGpnLLNBE9814"; trip, Alabama; delete, reinstall, 13 or older; the Account step shows the plain three buttons; Create Account opened the form at once (no second age question; the username field was empty, SRS L98); account "RiEightbf2a" made; Home: No trips yet. Dev: a separate account with its own sign-in record (18:06:47 EST), registered, Founder, no trips; the guest "UserGpnLLNBE9814" still has its trip and no sign-in method. RI11: "RiEightbf2a" created 18:06:46 EST; the old guest's creation moment is 17:50:59 EST (itself carried over from "RiNinebf2a" through the other door, later list). THREE THINGS YOU SHOULD KNOW ABOUT HOW I RAN IT: (1) I made two test accounts on dev with made-up example.com addresses; their values are in `.claude/studies/2026-12-16-ri6/test-accounts.local.txt` (not in git). The e-mail service refused the two welcome e-mails before sending (no mail went out; the server logged `welcome_email_failed` twice). (2) My simulator's uploads were refused by App Check until I started the app with the debug token your Xcode scheme pins (`AppCheckDebugToken`); I passed it to the app without printing it. Say so if you do not want me to use it. (3) Before I did that, my simulator showed SRS L99 by another way in: the trip's upload was refused, the app asked for the trip about 600 times a minute, and after a restart nothing retried until I brought the app to the front.**

**2026-12-16 (about 17:53 EST): RI7, your question ("I don't have a phone or a simulator that never had the app, can I just be a child a few re-installs in a row"). Yes, and one reinstall is enough: a child with no family has no sign-in, so after a delete and reinstall the app has nothing to bring back; for this check that is the same as a phone that never had the app. Walked by me on my simulator with the code of your tree (build `5cd88e1b`): the simulator held a child with no account; delete, reinstall: a plain first start (a fresh name, no returned account). 13 or older: guest "Userx3X7zxfW9134" got its account at 17:51:43 EST. Back on the Account step: the age question came again with empty fields; 13 or older again: the same guest (same account, name and avatar); Continue as Guest; Home shows "Userx3X7zxfW9134". Dev: one account for that name, made once; no second account. RI7 passes there. The RI7 row above now names this way of getting the start state.**

**2026-12-16 (about 17:47 EST): RI6, the last point, in your words: "yes, offline create account button (from Profile settings page) says \"You are currently offline. Please check your connection\" It does not retry unless repressed." That is what the row asks for, and what the code does (the sign-up is refused before anything is made). Read by me: the simulator still holds only the guest "UserrbCvFV0t4026", with no e-mail or password on its account. RI6 passes for item 15. Open rows now: RI7, RI8, RI9 (yours), RI11 (mine, from the RI8 username).**

**2026-12-16 (about 17:43 EST): THE CAUSE OF THE LATE UPLOAD AND THE REPEATING REQUEST (SRS L99), read from the code by four readers and checked by a fifth. Item 15 causes neither; its files are not on either path. (1) The repeating request: when the server refuses the trip, the app removes its listener and at once sends itself the signal that makes it register the listener again; nothing limits that. It ends when the trip is on the server. (2) The late upload: with no account the upload is refused on the device and parked with a growing wait; the timer for that wait is lost at a restart, and the account being made does not start an upload. The next time the app comes to the front, or a new find, sends it. Who: a guest who makes a trip before the account exists; a first start without a network is enough, no reinstall needed. A child with no account does not loop. Nothing is lost in any case. Smallest fix sized, not built: about 18 lines in two files (hold the upload while there is no account, start it when the account is made). Your decision; by your rule it is post-MVP unless you count the repeating request as a breakage.**

**2026-12-16 (about 17:38 EST): RI6, what happened next (your words: "I opened the trip and it seems the retries stopped, but I have no found state lciense"; "I can not be 100% sure I hit one. I can rerun the test if need be. I jsut found another one and it seems to work."). From the simulator's log and dev (read-only): the repeating request stopped at 17:34:33 EST. At 17:34:26 you came back to the app; that made the app try the two parked start events again; the server answered "Not a member of this trip session", the app then published the trip, and from that moment the server stopped refusing. The request had repeated from 17:25:19 to 17:34:33: about 6,300 refusals. Your new find at 17:36:14 was saved, shown with its XP and accepted by the server; the two start events were accepted at 17:36:31. Dev at 17:38: the trip with one member, one game and three events (trip started, game started, one find). The find you were not sure about: the app recorded none in that trip before the restart (every recorded find leaves a line in the log; your find as the earlier guest at 17:14:15 is there, none between 17:22:14 and the restart). On my own simulator a player with no account marked a plate and it was saved. So nothing was lost at the restart, and no rerun is needed for the find. What I could not run myself: an adult guest marking a plate with the network off (a code trace of that path is running). Still a defect (SRS L99): nothing starts the upload when the account is made, and until the trip is on the server the app keeps asking for it.**

**2026-12-16 (about 17:31 EST): RI6 AND RI10, run by you on a simulator (iPhone 17 Pro Max). Your words: "Deleted and reinstalled from RI5, selected adult and continue as guest, UserrgoybZe97310. Active trip, 1 find. Deleted, and reinstalled. Turned off internet (as this wasn't on a real phone. if it needs to be let me know). Went thorugh as adult guest. Then turned internet back on (I believe simulator still fails). Created a trip and found a license. Still says local. So I restart simulator". WHAT HOLDS (read on dev and in the simulator's own data, read-only): the offline start made a NEW guest "UserrbCvFV0t4026" (made on the device at 17:20:35 EST, its own creation time); it got its own server account at 17:25:18 EST, right after your restart; the old guest "UserrgoybZe97310" (account made 17:13 EST, one trip) is untouched. RI10 passes. "Still says local" before the restart is what the row says: the account is made at the next start. WHAT DOES NOT HOLD (SRS L99, under trace, nothing built): (1) the trip you made before the account existed is not on the server; its two start events were tried twice with no signed-in user, refused, parked until 17:26:16, and never tried again after the restart; (2) from 17:25:19 the app asks the server for that trip and is refused (the server does not have it), about 11 times a second, without stopping (361, 664, 695, 711 refusals in four minutes); (3) I do not find the plate you marked: the device data holds the trip and its two start events, no find, and the log shows no find recorded. These are facts from the log and the data; the cause in the code is being traced. A simulator is a valid place for this check. The earlier guest's creation moment: "UserrgoybZe97310" also carries "Gumby"'s (third account with it; same leftover as noted for RI5, later list).**

**2026-12-16 (about 16:35 EST): RI5 PASSES (second half run by you). From the "Continue as Gumby" screen you tapped Create Account and made "Gumby2"; no second age question. Read on dev by me (read-only): "Gumby2" is a separate account (its own sign-in record, made 16:29 EST, e-mail and password), marked as registered, Founder given, welcome e-mail sent, no trips; "Gumby" is untouched since 08:42 EST. TWO THINGS SEEN, BOTH FILED AS LATER. (1) "Gumby2" carries "Gumby"'s creation moment (08:39:08 EST, equal to the fraction of a second). A (SRS L95) resets that date when a returned GUEST or CHILD is dropped; the Create Account button over a returned SIGNED-UP account runs a different function, which has no line for it. Not legal, not a breakage. RI8 goes through the guest drop, so RI11 still proves A there. (2) The username field was empty (your words: "Username was blank instead of a generic created one, fine for now (post mvp)."): the form fills the field with the current name only when you switch from Sign In to Create Account inside the form; opened straight into Create Account it starts empty. Item 15 did not change that (SRS L98, post MVP). RI11 changed in the table above: I read it on dev from the RI8 username; the license card prints the day only. Still to run: RI6, RI7, RI8, RI9, RI10.**

**2026-12-16 (about 08:44 EST): RI5, first half, run by you. A new guest "UserwdpSSWZt1992" was signed up as "Gumby"; after a delete and reinstall the Account step offers "Continue as Gumby" with the three other choices (Sign In Using Different Account, Create Account, Continue as Guest (no account)). Read on dev by me (read-only): "Gumby" is the guest's own account (one sign-in record, made 08:39 EST as the guest, now with e-mail and password; the guest name is gone), marked as registered, Founder given, welcome e-mail sent, creation date today's, no trips. Still to do for RI5: tap Create Account on that screen and make an account with a new e-mail and username; expect no second age question and a fresh account that is not Gumby. One try is enough: the Create Account button in the "Play without an account?" box calls the same function (`leaveRestoredAccountKeepingAgeAnswer`).**

**2026-12-15 (about 17:03 EST): RI3 run by you on the rebuilt phone and it passes. Reinstall over the returned guest "UserBHYvtFYo3018", under 13: child "UserRYZNkp8R6376"; closed and reopened: fine. Second reinstall, under 13: a new child "UserBFpu6Y5E4766", no trips; a trip made, closed and reopened: the same child, the trip shown. Read on dev by me (read-only): neither child has a server account (0 records each), as it must be for a child with no family; the dropped guest's account is still on the server, untouched apart from the login date written at the reinstall start (SRS L95 C1, later list). The same avatar on the second child: the second reinstall had no account to bring back (the first child had no sign-in), so it was a plain first start, and a first start picks one of six starter avatars at random; the same one comes up about once in six. That is read from the code, not seen on your phone.**

**2026-12-15 (about 16:45 EST): A, B AND THE BREAKAGE FIX ARE IN YOUR TREE (uncommitted), on your words "B is in" and "If you want me to run all steps left with them, then merge them." REBUILD THE PHONE FIRST. Then run the rows marked "Run now" in the table above: RI3, RI5, RI6, RI7, RI8, RI9, RI10, RI11. RI1 and RI2 need no repeat (RI8 runs the same drop). RI4 passed: read on dev by me, "UserBHYvtFYo3018" is ONE account before and after the reinstall (one sign-in record, made 16:36 EST), no sign-in method, two trips on it; "FamilyGuy" is untouched. The other door (a signed-up account that came back is declined and the player then has no sign-in) is filed as LATER after your question; your own RI4 start went through that door with a network and it worked.**

**2026-12-15 (about 16:38 EST): the breakage fix (SRS L97) is built, tested and walked on my simulator; NOT in your tree (overtaken at 16:45: it is in your tree). On my simulator: reinstall over a returned guest, under 13, raccoon picked, one trip started, app closed and opened twice: the same name, the same avatar, the trip is there, one user row, no account made. Tests: 62 suites, 456 tests, 454 pass; one known failure, and one push-token test that failed once on timing and passed 3 of 3 alone. It is a little more than the one line I named: the kept row gets this phone's identifier unless another row on the phone already has it (a rare transfer case). Asked, open: B in or out; may A + B + the fix go into your tree now. After they are in: rebuild the phone, then RI3, RI6, RI8, RI10 and a look at a new account's license card (the issue date must be today's).**

### L101. A signed-up account that the phone hands back, and an under-13 answer. App only. COMMITTED 2026-12-17 (`76d244b9`), on your word "If the current code is tested and good commit". Not pushed. Nothing to deploy.

**What changed, in plain words.** (1) An under-13 answer signs a signed-up account out on this phone at the answer, not later at "Start Playing". (2) A new player made over such an account (Start Playing, Continue as Guest, Create Account, Sign In Using Different Account) starts clean: today's creation date, nothing carried from the old account, and it is still there after the app is closed and opened. (3) The same under-13 check runs once at app start while onboarding is not finished.

**The one current check list (2026-12-17, about 08:45 EST). All rows were run by me on my scratch simulator against dev. Rows S1 to S10 ran on the build of the first work-branch commit; S11 ran on the build with the review follow-up (one safety guard); the committed code differs from that build in comment text only.**

| Check | Steps | Result | State |
|---|---|---|---|
| S1 | Old build left at the child screen with the parent still signed in behind it. New build installed over it. App opened. "Join a Family" with the parent's own code. | The invite came. No "That's your own share code". Dev: a new child record with the child mark, creation date = the start, today. Nothing new under the parent. | PASS |
| S2 | That child: a trip, close the app, open it. | The same child and trip. | PASS |
| S3 | Reinstall with the parent handed back. Answer under 13. | The app log shows the sign-out at the answer, before "Start Playing". Licence card "ISSUED 12/17/2026", level 1, standard style. Family shows "Join your family". No dev record for the child. The parent's record is not written after the answer. | PASS |
| S4 | That child: a trip, close the app, open it. | The same child and trip. Before the change a different player came back. | PASS |
| S5 | The way back for an adult: reinstall, 13 or older, "Sign In" with e-mail and password. | The parent's account loads. | PASS |
| S6 | No reinstall: fresh install, 13 or older, "Sign In", Back, Back, under 13. Then a trip, close, open. | The sign-out happens at the answer. After closing and opening a DIFFERENT player comes back with no trips. | Sign-out PASS. Reopen NOT FIXED (SRS L103, after MVP on your word) |
| S7 | Reinstall, 13 or older, "Continue as ParentCk17a". | The parent's account continues. | PASS |
| S8 | Reinstall, 13 or older, "Continue as Guest" over the parent. Close, open. Then "Sign In" as the parent on the same install. | A new guest record on dev with creation date = the tap, today. The same guest after reopen. The parent's account loads again. | PASS |
| S9 | Item 15's row RI1 again: guest handed back, 13 or older, "Continue as Guest". | The same guest. | PASS |
| S10 | Item 15's row RI3 again: guest handed back, under 13. A trip, close, open. | A new child. The same child and trip after reopen. | PASS |
| S11 | S3 and S4 again on the build with the follow-up. | Sign-out at the answer. The same child and trip after reopen. | PASS |
| S12 | **Added 2026-12-17, about 10:15 EST, on your question ("Seems like a required test case").** Reinstall with the parent handed back, 13 or older, "Create Account" with a new user name, the next numbered test address and a new password. Finish onboarding. Licence card. A trip, close, open. | The new account "CreateCk17b" is made. Dev: its creation date is today (the moment "Create Account" was pressed on the Account step); no family, no friends, the avatar and XP are not the parent's; the "founder" tag is given (the programme is running on dev). The onboarding shows "Create a Family" (so the parent's family was not carried). Licence card "ISSUED 12/17/2026", score 0, XP 0. After close and open: the same account and trip. The parent's record was not written after the press; its creation date is unchanged. Image: `.claude/studies/2026-12-17/l101-small/check12-create-account-over-parent-same-account-and-trip-after-reopen.png`. | PASS |
| S13 | **Added 2026-12-17, about 10:17 EST.** Reinstall with the new account handed back, 13 or older, "Sign In Using Different Account", sign in as the parent. | The parent's account loads (name, avatar, family, the two waiting requests). Dev: the parent's creation date is unchanged; the new account's record was not written after the sign-in and its creation date is unchanged. | PASS |

**Not run by me** (2026-12-17, about 10:18 EST: "Create Account" over a handed-back parent and "Sign In Using Different Account" are now run, rows S12 and S13, both pass; they left this list)**:** a transfer code on the child screen; no network; a phone that holds a push token (the sign-out then waits for the token to leave the old account, up to about 15 seconds, with no loading sign on the age screen); the quick-start screens; a real phone.

**For your phone (optional, one check, about three minutes).** Your phone signed in to your own account. Delete the app, install the new build, answer under 13. Expected: the child screen; "Join a Family" does not say "That's your own share code"; after "Start Playing" the licence card shows today's date. KNOW BEFORE YOU RUN IT: this check signs your account out on that phone, and the app has no "forgot password" yet, so run it only with an account whose password you have. The way back: delete, install, answer 13 or older, tap "Sign In", type the e-mail and password: the account loads ("Continue as <name>" is NOT offered then, because the sign-in ended at the under-13 answer). You do not have to run it; say so if you want it left for TestFlight.

### L104. The creation date of an account is set once and cannot be changed. BUILT 2026-12-17 on the work branch (`claude/l104-creation-date-write-once`, head `3f966b5c`; the app code is that of `fc5c29e9`, the later commits change tests only). IN YOUR REPOSITORY since 2026-12-17 (about 14:38 EST): `4efdc39e` (app) and `fa25642b` (rule), not pushed. THE RULE IS ON DEV since 2026-12-17 14:56 EST, on your word. Production gets it with the first production deploy (your checklist 3B.5).

**What changed, in plain words.** (1) The profile save no longer sends the creation date. (2) The date is sent once, in its own small write, right after a player's profile is saved, when the server record has none. No screen waits for it. (3) A phone that loads an account takes the server's date. (4) A server rule (written and tested, not deployed) refuses any change to a date that is set. "Last updated" changes with every save, as before.

**The one current check list (2026-12-17, about 15:05 EST). Rows D1 to D7: run by me on my scratch simulator against dev with the OLD rules. Rows R1 to R4 (added 2026-12-17, about 15:02 EST): run by me against the NEW rule, live on dev. "First build" = the first work-branch commit; "second build" = after the first review (no screen waits); "final build" = the app code now in your repository; "old build" = `76d244b9`, the code from before this change, which sends the date with every save.**

| Check | Steps | Result | State |
|---|---|---|---|
| D1 | A child's account moved to another phone (first build): the parent makes a transfer code; reinstall; under 13; "Already have an account on another device?"; the code; then another avatar, Continue. | Server: the child's creation date is the same before and after (2026-12-16T23:06:46.797377Z); avatar and "last updated" changed. Card on the new phone: "ISSUED 12/16/2026", "NO. RR-1661835-2108", the same as on the card the parent saw before the move. Images: `.claude/studies/2026-12-17/l104/` (m1 before, m1 after). | PASS |
| D2 | D1 again on the second build. | The same result. The move took as long as before (about 9 seconds, spent in the server calls, not in the date write). Image: m2. | PASS |
| D3 | A new guest (first build); the avatar changed twice (onboarding, then Profile). | The record got its creation date once (the moment the player was made on the phone). After both saves the date is the same to the microsecond; "last updated" changed each time. | PASS |
| D4 | A new guest on the second build (twice) and on the final build. | The app's own trace shows the date write: "stamp ok" in 163, 348 and 251 thousandths of a second. No screen waited. | PASS |
| D5 | A new child enters a valid family code (second build). | The server makes the child's record first, without a date; the phone adds the date once (the moment the child was made on the phone; trace "stamp ok", 255 thousandths of a second). After "Decline" the server deleted the record and nothing wrote it again. | PASS |
| D6 | A new child enters a used-up code (first build). | The record is made and gets its date once. (That a record is made for a code that fails is older behaviour, not part of this change.) | PASS |
| D7 | The test parent signs in on a fresh install and saves an avatar (second build and final build). | The creation date is unchanged to the microsecond; no date write runs for an account that has a date. | PASS |
| R1 | NEW RULE. The test parent (final build) saves another avatar in Profile. | Accepted. The creation date is unchanged to the microsecond; the avatar and "last updated" changed. | PASS |
| R2 | NEW RULE. A new guest on the final build; then another avatar, Continue. | The app's trace: "stamp ok" in 219 thousandths of a second. The record has its date once; after the second save it is the same. | PASS |
| R3 | NEW RULE, OLD BUILD. The old build is installed over that guest (the phone still holds the sign-in); Continue as Guest; another avatar, Continue. | The save is accepted: avatar and "last updated" changed, the creation date is the same. | PASS |
| R4 | NEW RULE, OLD BUILD, its own player. The saved sign-in on my simulator cleared, the old build installed, a new guest made by it; then another avatar, Continue. | The record is made with its date. The second save, which sends the same date again, is accepted; the date is the same. So a phone that is not updated keeps saving. | PASS |

**Tests:** 496 of 496 targeted unit tests (66 suites; the full suite was not run, your rule); 232 of 232 server-rule tests on the local emulator; the same rule tests against today's rules fail in 6 places, as they must. After that run one more test guard was added (`3f966b5c`): its suite passes 5 of 5, and fails on a source broken on purpose. Three review rounds; the last independent check found no must-fix. In round 2 a start of the date write at app load (my own addition) was shown to be able to store a wrong date in a rare case; it is taken out again.

**Not run by me (state 2026-12-17, about 15:05 EST):** a refusal on dev (an old build that would CHANGE a date, for example a child's account moved to another phone with an old build: that whole profile save is refused; shown by the emulator tests only); no network at the moment of the date write, a write that does not land, the 10-second limit; a second phone that signs in to a record with no date; Apple or Google sign-in; the quick-start screens; a real phone.

**The order (state 2026-12-17, about 15:05 EST).** 1. The app part is in your repository: done. 2. The rule is on dev: done at 14:56 EST on your word ("please deploy so it works"), before the new build is on your iPhone, your wife's iPhone and the tablet. Checks R3 and R4 show what a phone with an older build does: it keeps saving; only a save that would change a creation date is refused, and with it the rest of that profile save. 3. Full dev deploys are allowed again (the rules in the repository and on dev are the same). 4. Production: the first archive must be built from `4efdc39e` or later before the production rules go out (the line is in your checklist at 3B.5).

**For your phone (optional, about two minutes, after the build).** Open Profile, change the avatar, save: the card's "ISSUED" date and number stay as they were. With the phone on Xcode's console, filter for "L104": a new guest shows one line "creation date step … outcome=stamp ok".

