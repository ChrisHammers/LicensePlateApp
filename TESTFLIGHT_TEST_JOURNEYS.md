# TestFlight test journeys

Revision 4, 2026-12-03. Written from the records and the code; no step in it has been run.

This is the list of tests to run on the first TestFlight build of RoadTrip Royale. The tests are arranged as journeys, in the order a family meets the app. The build is the one archived from branch `feature/MVPPush` (version 0.1; the build number is set at upload). Report each step by its id and a few words, for example "J3-8: looks good" or "J3-8: failed, the page showed an error". Where a step says "note the time", add the clock time to the minute. For a failure, add a screenshot.

The records and the code were read at commit `ac8b99f1`. The transfer code change came later, in commit `1ba13e81` on the same branch.

## Before you start

**Production.** A TestFlight build talks only to the production project, `roadtrip-royale-b694d`. Every test so far used dev. I never deploy to production: that is your own step. The records show no set-up and no deploy there as of 2026-12-03 (question 1).

**Two server changes of 2026-12-03.** Both are on the dev server. Production has neither until your production deploy. The first change deletes every transfer code that names a deleted account, together with that account. It is committed on branch `feature/MVPPush` (commit `1ba13e81`). The second change gives each kind of server refusal its own sentence. It is in your tree, but it is not committed yet. It waits for your look. It has a server part and an app part. The app shows the new sentences only if the archive includes this change and production has its server part.

**Set-up** is in `TESTFLIGHT_PRODUCTION_CHECKLIST.md` (repo root), sections 1 to 5. Three corrections to it:

- Step 3B.1 (the missing index) is done (commit `e062afc0`). It still has to be deployed (step 3B.5).
- Steps 6.2, 3.3 and 1.1 are about Google and Apple sign-in. Both buttons are hidden in this build (you confirmed), so those steps are not needed. Sign-in is by e-mail and password only.
- Step 3B.4 quotes an old founder end date. Seed `2027-08-01T09:59:59Z` (`MANUAL_DUTIES.md` row F15).

**Rank numbers.** You set the rank thresholds, the reward list and the milestones before the release build. Your test thresholds (rank 2 at 100 XP) must not be in the archive. J1-7 checks this.

**You need**

- Two real devices that install from TestFlight: the **parent phone** and the **child device**. A simulator cannot. A Release build installed from Xcode does not count: it uses DeviceCheck, not App Attest, the check every real user goes through (`AppCheckConfigurator.swift:71-81`).
- No older copy of the app on either device.
- One e-mail address that you can read on a phone, for the parent account.
- Both devices added as test devices in AdMob (checklist step 4.2). A Release build asks for real ads. Do not tap an ad.

**Different from your debug builds.** There are no `[Push]`, `[Transfer]` or `[Analytics]` console lines and no debug tools, so the evidence is the screen and the server. This is why the times and the screenshots matter. A Remote Config change can take up to one hour to reach the phone. An adult's ad space may stay empty before the app has a store listing (an inference recorded in checklist step 4.2).

**The parent needs a device after the move.** In J9-1 the parent phone becomes the child's phone. The parent then signs in on another device:

- With a third device: install from TestFlight there, answer the age question as an adult, and tap "Sign In".
- With two devices: reuse the old child device. Delete the app there, install it again, and answer the age question as an adult.

A reused device keeps its old session. The iPhone stores the session in its Keychain, and deleting the app does not remove it (`AgeGateStore.swift:832-835`). The "Account" screen then shows one of two layouts:

- "Sign In", "Create Account" and "Continue as Guest (no sync)". Tap "Sign In". Do not tap the other two. A new account made on a device that was a child's keeps the child's account id (item 36; your ruling: after release).
- The line "We have found the following user, (name)-(e-mail), on this device.", with "Continue as (name)" and "Sign In Using Different Account", and below them "Create Account" and "Continue as Guest (no sync)". Tap "Sign In Using Different Account". Do not tap the other three.

No record shows this reuse tested. Tell me which layout you saw.

A third device can do one of two jobs, not both: the parent's device after the move, or the second child for J8-6 and J13 (question 3).

## How to read the tables

- **Do** is what you do. **Expect on the phone** is what you should see. Words in quotation marks are the English text on the screen.
- **Server check** is what must be true on the server afterwards. Until you tell me that I may read production (question 2), each server cell is a check you do in the Firebase console. After a yes, I read production read-only. A part that starts "You:" is a console page only you can open.
- **Rules for server checks.** A record with an e-mail address is checked for presence only, and the address is never printed. For a notification record (`users/{uid}/private/fcm`) only the creation time is read, never the token. No check exports the Authentication user list, because that would pull e-mail addresses and password hashes. The `users` document and the audit log (`audit_logs`) are used in its place.
- **App Attest.** The code chooses App Attest for an install with a store receipt (`AppCheckConfigurator.swift:71-76, 86-89`). So each server action that succeeds on a TestFlight install is the evidence. The function log should hold no line "Failed to validate AppCheck token" or "Decoding App Check token failed" during the run. The App Check Metrics page covers only Firestore, and only if Firestore enforcement or monitoring is on (an inference).
- **Required** means a COPPA requirement or a basic function that has never run on a Release build against production. It must pass before release. **Watch** means: run it and tell me what you saw. A Watch failure is recorded and judged. It does not hold the release by itself.
- **Source** short names: **Checklist** is a step of `TESTFLIGHT_PRODUCTION_CHECKLIST.md`. **SRS L** is a line of `COPPA_SRS_v3.md` at commit `ac8b99f1`, and **SRS item** is an item of its section 3.1.1. **Duties** is `MANUAL_DUTIES.md`. **Retention row** is a row of `RETENTION_POLICY.md` section 2. **Security 7.2** is that section of `SECURITY_PROGRAM.md`. **Code** is a file in `LicensePlateAppiOS/`. **Change 12-03** is one of the two server changes of 2026-12-03 (see "Before you start"). The transfer code change is committed on `feature/MVPPush`. The change to the refusal sentences is in your tree and is not committed yet. Both are on the dev server. Production has neither until your production deploy.

**Notifications are in English in this build**, also on a phone set to Spanish or French. You decided on 2026-12-03 that the notification language changes after release. An English notification is expected and is not a failure.

**One rule for every journey, on both devices.** If an action stalls, or a message says that the request took too long, or the server rejects it: try the same action again without closing the app. Report how many tries it took and the time. Close and reopen the app only if three tries fail. On an adult's device the rejection reads "The server rejected this request. Sign in and try again." On a child's device it is the general message "The server encountered an error. Try again in a moment." This fault is Bug B (the family-approval stall). Whether it happens on a TestFlight install is not known (SRS L192, L777).

## The two-day plan

| When | Steps | Why then |
|---|---|---|
| Before the first install | J12-1 | Production must be ready before the first user exists. |
| Day 1, morning | J1, J2, J3-1 to J3-8, J4 | Nothing here waits. J3-2 follows J3-1 within 15 minutes. J3-6 starts the 24-hour clock. |
| Day 1, midday | J5, J6, J7-1 to J7-3, J8 | J8 needs the parent phone before the move. |
| Day 1, mid-afternoon | J9-1, J9-2, J9-3 | The move, the first reopening, and the old child device within the hour. |
| Day 1, evening | J9-4, J9-5, J9-6 | More than one hour after the move. Then the restart. Then the parent signs in on a device again. |
| Day 2, morning | J12-2, J7-4 | One night has passed, so the nightly server jobs have run. |
| Day 2, after the follow-up e-mail | J3-9, then J10, then J11 | The e-mail is due 24 hours after J3-6. J11 closes the family, so it is last. |
| After the upload, and after the run | J12-3, J12-4 | They do not depend on a phone. |
| Separate and optional | J13 | It needs 72 hours and one night. |

- With two devices this order needs one reinstall (J9-6). With a third device as the parent's device it needs none.
- J9-7 is optional and is not in the table. If you run it, run it after J9-6 and before J10.
- J8-6 is in the midday row only if a third device is the second child. It then needs a new share code (see J8).
- Do J10 and J11 only after the follow-up e-mail of J3-9 has arrived. Deleting the child's data or the parent's account retires the consent request, so the notice may then never be sent (an inference from `functions/src/admissionRequestRetention.ts`). If you run J13 on TestFlight, J11 waits until J13 is over, for the same reason.

## Journeys

### J1. An adult's first launch and first trip

Purpose: the build reaches production, the server accepts calls from a TestFlight install, and one trip works from start to recap. Device: parent phone.

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J1-1 | Install from TestFlight and open the app. Tap "Get Started". On "Important Safety Notice", check the box and tap "Continue". | The age question "Before we hit the road". Both pickers are empty. "Continue" cannot be tapped until both are chosen. The question cannot be skipped. | Nothing yet. | Required | SRS L294-298; Code `AppLaunchConfiguration.swift:23-27` |
| J1-2 | Choose the month and year that make you 13 last month (in December 2026: November 2013). Tap "Continue". | The "Account" screen with "Sign In", "Create Account" and "Continue as Guest (no sync)". No Google button and no Apple button. The line "Unlocks exclusive Founders Scout avatar" follows a Remote Config value. It does not prove founder status. | Nothing new in the dev project from this device. | Required | Checklist 6.1; SRS L297; Code `SignInView.swift:420-450`, `OnboardingAccountCreationView.swift:189-193` |
| J1-3 | Tap "Create Account". Enter a username, the parent e-mail address and a password, and confirm. Note the time. Then look in the inbox. | The password stays as you typed it. The next screen is "Choose your avatar". A welcome e-mail arrives. Its subject has no label in square brackets at the front. | A new `users` document in production with the founder tag in `entitlementTags`. `users/{uid}/private/contact` exists (presence only). `users/{uid}/private/welcomeEmail` has a sent time. | Required (the account); Watch (the e-mail) | Checklist 6.2; Duties F15, C9; Code `functions/src/welcomeEmail.ts:41-49` |
| J1-4 | On "Choose your avatar", tap "Founder Scout Fox" or "Founder Scout Owl" (the name shows when you tap it). Then tap an avatar with a lock. If its popup reads "Gold member avatar" or "Royale member avatar", tap "Upgrade". Close that screen, choose an avatar and tap "Continue". | The founder avatar can be chosen. If its popup reads "Founder exclusive", founder status has not arrived: tell me. (That this avatar shows founder status is an inference from the code.) The purchase screen shows "Premium benefits coming soon", with no product and no price. | Nothing new. | Watch | Checklist 6.7; Code `AvatarUnlockExplanationSheet.swift:43`, `PaywallView.swift:46-47` |
| J1-5 | On "Create a Family" tap "Maybe Later". On "Permissions" tap "Notifications" and allow them in the iPhone prompt. Tap "Continue", then "Get Started". | The Notifications row reads "Allowed". The home screen opens. | `users/{uid}/private/fcm` exists in production and was created in this first session. | Required | Checklist 6.4; SRS item 39 (L231) |
| J1-6 | Tap "Create Trip". On "New Trip" tap "Next". On "Game Setup" keep "License Plates" chosen (it is the only game in this build), choose at least one country, and tap "Create". Mark three or four plates. Then close the app from the app switcher and open it again. | The ad space on "New Trip" shows an ad or stays empty. The plates show as found. After the reopening: the same account, and the trip is still active with its finds. A new account may show no XP message for its first gains. That is known and left for after release (item 23). | The trip, its game and its find events in production under this account. | Required | Checklist 6.3; Code `GameSetupViewModel.swift:51-53` |
| J1-7 | Tap "End Trip" and confirm. Note the time. Then open Settings, "Profile", "Rank progression". | The trip recap. After one minute online no XP is marked as pending, and no XP number goes down. "Rank progression" shows your XP and a line "(number) XP to (name of rank 2)". The two numbers add up to the rank 2 threshold that you set for release. If they add up to 100, the archive holds your test thresholds: stop. If the screen already shows "RANK 2" or a higher rank after this one trip, the line names a later rank. The archive then probably holds your test thresholds (an inference): stop. | The trip-ended event. The progress record updated by the server. The function log shows the call accepted and no App Check failure line. | Required | Checklist 6.3; Duties F7; Security 7.2 (L365-373); Code `RankProgressionView.swift:116-122` |
| J1-8 | Open "Travel Log" from the home screen and open the trip. | The trip is listed and its summary opens. The ad space shows an ad or stays empty. | You: Google Analytics Realtime shows events from this session within minutes (only if Analytics is linked, question 5). | Watch | Checklist 6.6, 3.5 |

### J2. A child's first launch, before any parent is involved

Purpose: a player under 13 gets no account, no ads, no buy button, no location or notification prompt, and nothing stored on the server. Device: child device.

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J2-1 | Install from TestFlight and open the app. Go through "Get Started" and the safety notice. On the age question choose the month and year that make the player 13 this month (in December 2026: December 2013). Tap "Continue". Note the time. | "You're all set to play", with "Start Playing" and the link "Already have an account on another device?". No "Sign In" and no "Create Account". | No new `users` document at that time. A child has nothing on the server until a family code is entered. | Required | SRS L296; Code `AgeGateStore.swift:594-607` |
| J2-2 | Tap "Start Playing". On "Choose your avatar" tap an avatar with a lock. Then choose an avatar, tap "Continue", and look at "Permissions". | A popup that reads "Gold member avatar" or "Royale member avatar" has no "Upgrade" button. On "Permissions", in place of the Location row: "Location options are turned off for child accounts." In place of the Notifications row: "Notifications turn on once a parent adds you to their family." The iPhone does not ask for location or notifications. | Nothing. | Required | Retention row 16; Code `OnboardingPermissionsView.swift:53-116`, `AvatarUnlockExplanationSheet.swift:205-235` |
| J2-3 | Tap "Continue", then "Get Started". Create a trip and mark some plates. Look at "New Trip" while you create the trip, and at "Travel Log". | Home shows "Ask a parent to add you to their family". On both screens there is no ad and no empty ad space. | You: the AdMob console shows no requests from this device. This check is weak, because AdMob reports are totals and arrive late (an inference). The screen is the main evidence. | Required | Checklist 6.6; Retention row 18; Code `AdBannerView.swift:28-37` |
| J2-4 | Open Settings, then "Profile", then "Friends", then "Help & About". | Profile: the card "Join your family to play together" and the line "Your trips are saved right here on this device." No "Sign In", "Sign Out" or "Delete Account". Friends: "Friends aren't part of child accounts". Help & About: "Ask a parent to contact support." | Nothing. | Watch | SRS L565 (device pass 2026-09-07, debug build) |
| J2-5 | End the trip. Look at the trip summary and use its share control. If the iPhone asks to add to Photos, allow it. Tell me the time. Keep the parent phone's app closed for these minutes. | The summary has no ad and no empty ad space. The share control answers "Saved to Photos". The iPhone share sheet does not open. | Still no `users` document and no `private/fcm` for this device, before the age answer and after it. You: Google Analytics Realtime shows no events while only the child device is in use (question 5). | Required (no ad, nothing on the server); Watch (the share) | Checklist 6.6; Retention rows 10, 16; Security 7.2 (L401-408) |

### J3. The parent makes a family, the child asks to join, the parent consents by e-mail

Purpose: the one full consent run on production, from the share code to the follow-up notice a day later. Devices: both.

If J3-4 answers "To approve a child, first update RoadTrip Royale to the latest version.", stop. The build and the server then carry different labels for the consent text (checklist step 1.7; an inference from the text of that message).

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J3-1 | Parent phone: Settings, "Family", "Create New Family". Give a name and confirm. Then tap "Create Share Code". The screen makes the code as it opens. | The family shows, with no error message. Then "Your Share Code" with a code and a QR code. | The family record with the parent as creator. The share code record. The function log shows both calls accepted. | Required | Duties F7; Checklist 6.3 |
| J3-2 | Do this within 15 minutes of J3-1. A share code works for 15 minutes, and so does the invitation it makes. If the code has expired, make a new one on the parent phone. Child device: Settings, "Profile", "Join a Family". Enter the code and tap "Join". On "Family Invitation" tap "Accept". Leave the parent phone's app in the background. Note the time. | "Waiting for Captain approval". Home shows "Waiting for your family's approval". Profile shows "Waiting on a grown-up". | A new `users` document for the child, marked as a child. The audit row `AUDIT_CHILD_REGISTRATION_DECLARED`. A waiting join request. Still no `private/fcm` for the child. | Required | SRS L301; Retention row 1 |
| J3-3 | Parent phone: look at the lock screen or Notification Center. | A notification "Family Join Request", "Someone wants to join your family". | Nothing. The server keeps no record of a sent notification. | Watch | Checklist 6.4; Code `functions/src/family.ts:684-685` |
| J3-4 | Parent phone: Settings, "Family", "Pending Approvals". On the child's request choose "Yes, under 13". Read the cards under "What you're agreeing to". Under "When they turn 13 (optional)" choose the month in which the child turns 13. With the answer from J2-1 that is the current month (in December 2026: December 2026). Check both boxes. Tap "Approve". Note the time. | The row reads "Confirmation email sent — check your email to finish adding this member." The child is not in the member list. The child device still shows waiting. | A consent request, waiting, with the parent's e-mail address on file (presence only), English as its language, and an expiry 72 hours later. No membership yet. | Required | SRS L302; Checklist 6.5 |
| J3-5 | Parent phone: open the e-mail and tap its button. Do not press anything on the page yet. | Subject: "Confirm your consent for (child) to join (family) on RoadTrip Royale", with no label in square brackets at the front. The button "I consent — activate this account" keeps its words inside one box. The page "One more step" opens, in English, Spanish and French one after the other. Its address begins `us-central1-roadtrip-royale-b694d.cloudfunctions.net`. The child device still shows waiting. | The request carries the e-mail provider's message id. It is still waiting: opening the page changes nothing. | Required | Checklist 6.5; SRS L303, L307; Code `functions/src/consentRequests.ts:356-361, 1036-1066` |
| J3-6 | Press "I consent — activate this account" on the page. Do not open the parent phone's app yet. Note the time. | The page "Consent confirmed". The child device stops waiting without being closed, and its profile reads "Family Account". The child device gets no notification here, because it has no notification record before consent (an inference from Retention row 16). | A consent record with `method: email_plus`, `assuranceLevel: 1` and the month the child turns 13. A guardianship record. The membership. The request marked confirmed. | Required | SRS L303; Checklist 6.5 |
| J3-7 | Parent phone: look at the lock screen or Notification Center. Then open the app. | A notification "Consent Confirmed", "Your player is now part of your family". Tell me whether one came. In the app the child is in the member list with the "Child" badge, with no need to close the app first. | The function log for `confirmParentalConsent` at the time of J3-6. The line "guardian consent push skipped: no deliverable token/prefs" means that the notification was never sent. No such line and no error means that it was sent. | Required (the member list); Watch (the notification) | SRS L307, finding (i), open since 2026-08-28; Code `functions/src/consentRequests.ts:918-926` |
| J3-8 | Open the link in the e-mail again and press the button again. | The page "Already confirmed". Nothing changes in either app. | Still one consent record and one membership. | Required | SRS L304 |
| J3-9 | Day 2, about 24 hours after J3-6: look in the parent inbox. Note the time the e-mail arrived. | A second e-mail. Subject: "Your consent for (child) on RoadTrip Royale — and how to withdraw it". It says how to withdraw consent. It should arrive between 24 hours and about 24 hours 15 minutes after J3-6. If it arrives within minutes, stop and tell me: a test setting meant only for dev is turned on in production. | The request gains `plusNoticeSentAtMillis` and loses the parent's e-mail address. No "consent plus notice ABANDONED" line in the log. The next nightly check logs "FR-64 reconcile clean". | Required | Checklist 6.5; SRS L305; Duties C10, D2; Code `functions/src/consentRequestsCore.ts:149` |

### J4. The child after consent

Purpose: after consent the child plays in the family. Ads, location, friends and purchases stay off. A notification record is stored only now, and only when notifications are allowed. Devices: both.

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J4-1 | Child device: Settings, "Privacy & Permissions". Do not allow notifications yet. Tell me the time. | A "Notifications" row is now there. Location still shows "Location options are turned off for child accounts." | The child still has no `private/fcm`: consent is given, but notifications are not allowed. | Watch | SRS item 42 (L234), last bracket (never run on a device) |
| J4-2 | Child device: tap "Notifications" and allow them. Note the time. | The row reads "Allowed". If it still shows the old state, leave the screen and come back. That fault is known and left for after release (item 43). | The child's `private/fcm` appears now, created after J3-6. | Required | Retention row 16; Checklist 6.4 |
| J4-3 | Child device: look at "New Trip", "Travel Log" and a trip summary. Then Settings, "Profile" and "Friends". Use only the child device for these five minutes and tell me the times. | The same as in J2, now after consent: no ad, no empty ad space, and no screen with a price or a buy button. Profile: "Family Account" and "Accounts are managed by your family captain — you're all set to keep playing." No "Sign In", "Sign Out" or "Delete Account". Friends: "Friends aren't part of child accounts". | You: Google Analytics Realtime shows no events for those minutes (question 5). You: the AdMob console still shows no requests from this device (a weak check, see J2-3). | Required (no ad, no analytics); Watch (the rest) | Checklist 6.6, 6.7; Retention rows 10, 18; SRS L565 |
| J4-4 | Parent phone: Settings, "Family", "Family Settings", the child's row, "Child privacy". | "What a parent agreed to" with five cards: "Family play" reads "Agreed", the other four read "Not available yet". "What we keep" lists the child's data. "Consent history" shows "Parental consent granted". | The audit row `AUDIT_PARENTAL_CONSENT_GRANTED`. | Watch | SRS L414 (step M1 passed in a debug build, 2026-11-19) |

### J5. Notifications

Purpose: real notifications arrive through Apple's production service, and the stored notification record follows the permission. Devices: both, with notifications allowed (J1-5 and J4-2).

Do not change the notification switches in "Privacy & Permissions". If an expected notification does not come, first check that notifications are allowed for the app in iPhone Settings. Then tell me the time and whether the phone was on Wi-Fi or mobile data.

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J5-1 | Put the child device's app in the background. Parent phone: tap "Create Trip", leave "Start Trip right away" on, and under "Invite Passengers" choose the child. Finish creating the trip. Note the time. | Child device: a notification "New trip invite", "You have been invited to a trip". | The trip invitation record. | Required | Checklist 6.4; Code `functions/src/tripInvites.ts:225-226` |
| J5-2 | Child device: tap the notification. Then tap "Accept". | The "Pending Trips" screen opens, with the invitation under "Incoming Invites". After "Accept" the trip is under "Active Trips" on the home screen. | The child is a participant of the trip. | Required | Checklist 6.4; Code `RootView.swift:358-360` |
| J5-3 | Put the child device's app in the background again. Parent phone: mark two or three plates in that trip. Wait up to three minutes. Note the time. Then the other direction: parent phone's app in the background, the child device marks two plates. | Child device: one notification "Plates found", "(number) plates found on (trip name)". The server groups finds for about 90 seconds before it sends. Then the same on the parent phone. | The find events. | Required (to the child device); Watch (to the parent phone) | Checklist 6.4; SRS item 41 (L233); Code `functions/src/plateFoundNotifyCore.ts:59-65` |
| J5-4 | Parent phone: iPhone Settings, RoadTrip Royale, Notifications: switch them off. Return to the app. Tell me the time. Switch them on again, return to the app, and tell me the time. Then do the same on the child device. | "Privacy & Permissions" may show the old state until you leave the screen and come back (item 43, see J4-2). | After "off": that account's `private/fcm` is deleted. After "on": a new `private/fcm` with a new creation time. | Required (parent phone); Watch (child device, a case never run on a device) | SRS item 42 (L234); Retention row 16 |

### J6. Playing a trip together

Purpose: parent and child in one trip see each other's finds, and the trip ends with a recap for both. Devices: both, in the trip from J5.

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
| J7-4 | Day 2: open the app on each device. Then close each from the app switcher and open it again. | Each device shows the account it had the evening before, with its family and trips. No age question and no first-launch screens. | `users/{uid}.lastDateLoggedIn` moved to the time the app was started again after being closed. | Watch | Retention row 11 |

### J8. Languages: Spanish and French

Purpose: the screens a family uses read correctly in both languages in this build. Device: parent phone, before the move in J9.

- Change the language in iPhone Settings, General, Language & Region. Set it back to English at the end.
- Month names are English with a capital, and Spanish and French in lowercase ("enero", "janvier"). You said "Keep it as is for now." Lowercase is correct.
- With the change of 2026-12-03 to the refusal sentences (it must be in the archive and on production, see "Before you start"), each of these server refusals has its own sentence in three languages: a share code that no longer works (expired or cancelled), your own share code, an invitation that is no longer open, a trip invitation that expired, a trip that you cannot join because everyone on it would have to be in one family, and creating a family when you are already in one. A code of the wrong kind also has a new sentence, but the server gives the same sentence to a child who uses a friend code. J8-2 causes one of them.
- Before J8-1, while the phone is still in English, give the active trip a second game. On "Game Setup" this build offers one game only (License Plates), and a free account can have one active trip. So the second game is added inside the trip. On the home screen open the trip from J7-1. Open its game, tap "END" and confirm "End Game". Go back to the trip screen, tap "Add Game", and tap "Add Game" again on "Game Setup". The trip then has two games. Each ended trip in "Travel Log" has one game.
- J8-6 is step B2 (the French consent e-mail on a phone). It needs a second child who has not joined a family. On a third device: install from TestFlight, answer the age question as under 13 and finish the first screens. Then, on the parent phone, make a new code (Settings, "Family", "Create Share Code". The screen makes the code as it opens), and within 15 minutes do J3-2 on the third device with that code. The code from J3-1 has expired by then. With two devices there is no second child. In that case run B2 on dev with a debug build. It does not depend on TestFlight.

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J8-1 | Spanish. Settings, "Family", "Family Settings", the child's row, "Child privacy". Then look at the active trip on the home screen (two games, see above) and at an ended trip in "Travel Log" (one game). | All text is Spanish. The month the child turns 13 is a Spanish month name in lowercase. Nothing is cut off. The counted words are right for one and for more than one. | Nothing. | Watch | SRS L717 (checks T1 and T2, passed in a debug build, commit `1be0d317`); Code `GameType.swift:37-42`, `TripEntitlementGate.swift:49-58`, `TripSessionView.swift:163-173` |
| J8-2 | Spanish. Settings, "Friends", "+", "Enter Share Code". Type a code that does not exist and tap "Send Request". Read the message, tap "OK", and close the screen with "Cancel". Then "+", "Create Share Code". The screen makes a code as it opens. Note the code and tap "Close". Then "+", "Enter Share Code" again, type your own code, and tap "Send Request". (The buttons are in Spanish on the phone.) | Two different Spanish sentences. The first says that the code was not found. The second says that the code is your own. Tell me the words. If the second sentence names two possible causes, either the archive or the production server is older than the change of 2026-12-03 to the refusal sentences (the app needs both). Tell me, and tell me whether you deployed the server part to production. | Nothing. | Watch | SRS L717 (check T3); Change 12-03 (key `callable.error.code_own`); Code `FriendsHub.swift:62-77` |
| J8-3 | Spanish. Settings, "Help & About": open the three links at the bottom (in English they read "Terms", "Safe Driving" and "Privacy"). Then "Profile", "Delete Account": read the sheet and close it without deleting. | All three open in Spanish. The Delete Account sheet is in Spanish. | Nothing. | Watch | SRS L711 (checks S1 and S2, commit `cbf55f0d`) |
| J8-4 | French. Repeat J8-1 to J8-3. | The same, in French. | Nothing. | Watch | SRS L414 (the French pages were not tested by you) |
| J8-5 | English. Read the Privacy Policy sections 8 (ads), 9 (how long we keep data), 11 (deleting) and 12 (children), the Terms and Safe Driving. Read them at your normal text size, then at the iPhone's largest text size. Then read the same sections briefly in Spanish and in French. | The English text is what you approved. Nothing is cut off at the largest size. No English is left in the Spanish and French text. | Nothing. | Required (the English read, from your own list; any build will do); Watch (Spanish and French) | SRS L791 ("Left on this item: his read on a phone"); Duties F9 |
| J8-6 | Only with a second child who is waiting (see above). Parent phone in French: "Pending Approvals", approve as in J3-4. Note the time. Open the e-mail in the mail app on the phone and tap its button. Take a screenshot of the e-mail and of the page. Do not press the button on the page. | Subject begins "Confirmez votre consentement pour que". The button "Je donne mon consentement — activer ce compte" keeps its words inside one box. The page "Encore une étape" opens, together with the English and Spanish versions. | A consent request, waiting, with French as its language and an expiry 72 hours later. | Watch | SRS L414 (step B2: "not tested"), L719; Code `functions/src/consentNoticeStrings.ts:470-513` |

### J9. Moving the child to another device

Purpose: the move works on production, and the child is still the child on that phone after every kind of reopening. Devices: both. Before J9-1, keep the parent phone online for a minute so that nothing is waiting to upload.

**Item 13 (a moved child lost when the parent's phone is reopened).** J9-2, J9-4 and J9-5 are the check for it. It is a Watch by your ruling: "I thought we proved Item 13 was fixed. But yes, I can watch on TestFlight and after release." The evidence so far: the loss was seen once in four reopens, all on debug builds. Of the three later reopens, only one checked the child, and that one was not a clean repeat, because the child's local record was already on the phone (SRS L205 last bracket, L713). The cause was never found. The move in J9-1 is probably a clean case (an inference): this phone has never been signed in as the child. Whether the shared trips left a local record of the child on it is not known. If the child is lost, tell me. The recovery is a second "Move to this device" or a new transfer code. Nothing is lost on the server.

**Transfer codes.** A code is deleted 30 days after it expires (commit `b2261990`). Two more rules were added on 2026-12-03. They are committed on `feature/MVPPush` (commit `1ba13e81`) and are on the dev server. Production has them only after your production deploy. When an account is deleted, every transfer code that names it is deleted at once: as the child, as the parent who made the code, or as the account that used it. When a new device's temporary account is discarded as the code is used, that code is deleted too. Without these two rules on production, a code record stays until 30 days after its expiry.

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J9-1 | Parent phone: Settings, "Family", "Family Settings", the child's row, "Move to this device". Confirm with "Move (child) here". Note the time. | The control reads "Moving to this device…". Then the phone is the child's: the profile shows the child's name and avatar and "Family Account". If you see "Transfers aren't working right now. Nothing was changed — please try again later.", stop: the production permission from checklist step 3B.6 is missing. | The audit rows `AUDIT_CHILD_DEVICE_TRANSFER_ISSUED` and `AUDIT_CHILD_DEVICE_TRANSFER_REDEEMED`. No signing error in the log. The child keeps the same `users` document. One transfer code record, marked as used. With the transfer code change of 2026-12-03 on production, it stays until J10-4 deletes the child's account. Without that change, it stays until 30 days after its expiry. | Required | Checklist 3B.6; Code `functions/src/deviceTransfer.ts:340-348`; Change 12-03 |
| J9-2 | Same phone: switch to another app and back. Then close the app from the app switcher and open it. Note the time. | Still the child, in the family. If you see a new account with no family, take a screenshot of the profile. The switch alone usually does not restart the app (an inference), so it says little. Closing and opening is the real check. | The child's `users` document is unchanged. No new `users` document was created at that time. | Watch | SRS item 13 (L205, last bracket) |
| J9-3 | Old child device: open the app during the next hour. | It is signed out of the child's account within the hour. Tell me what it shows. | Nothing new. | Watch | Code `en.lproj/Localizable.strings:1705` (the app's own text) |
| J9-4 | Phone from J9-1, more than one hour after J9-1: close the app from the app switcher and open it. Note the time. | Still the child, in the family. | The same as J9-2. | Watch | SRS L713 |
| J9-5 | Restart that phone. Open the app. Note the time. | Still the child, in the family. | The same as J9-2. | Watch | SRS L713 |
| J9-6 | After J9-3: get the parent signed in on a device again (see "The parent needs a device after the move"). Tell me what each screen showed. | The parent's account, family and trips are on that device. | If notifications are allowed there: the parent's `private/fcm` has a new creation time. | Watch | SRS item 36 (L228); Code `OnboardingAccountCreationView.swift:110-162` |
| J9-7 | Optional. Only if a device is free that does not hold this child. Never use the parent's device for this: it signs the adult out there. Parent: the child's row, "Move to a new device…", "Create a transfer code". On the other device: Settings, "Profile", then "Already have an account on another device?" (a device answered as under 13) or "Set up this device for a child" (a device signed in as an adult). Enter the code and tap "Move it here". After this step, "the child's device" in J10 is the device you used here. | The other device becomes the child's. The code works for 15 minutes. | A second pair of audit rows. On a device answered as under 13, the temporary account is discarded. With the transfer code change of 2026-12-03 on production, the code record is then deleted at once. Without that change, the record stays, marked as used, until 30 days after its expiry. Report which you saw. On a device signed in as an adult, the code record stays, marked as used. | Watch | Code `FamilySettingsViewModel.swift:472-495`; the three paths passed in debug builds on 2026-09-11; Change 12-03 |

From J9-6 on, "the parent's device" is the device the parent is now signed in on. "The child's device" is the phone the child was moved to in J9-1, or the device from J9-7 if you ran that step.

### J10. The parent looks at, removes and deletes the child's data

Purpose: a parent can review a child's data, end consent, and delete the data. Afterwards the server holds nothing except what the retention policy names. Devices: both. Run it after J3-9.

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J10-1 | Parent's device: "Family Settings", the child's row, "Child privacy". Tap the export icon at the top of the screen (a square with an arrow that points up). Its VoiceOver name is "Export this inventory". | The data list loads: username, avatar, the month they turn 13, trips, events, XP. The export offers a file named "(child) privacy summary.txt". | The function log shows the call accepted. | Required | SRS L384; Duties F7 |
| J10-2 | The child's row, "Remove from family…", then "Remove, keep their data". Note the time. | The child leaves the member list. A section "Children you've consented for" shows the child, with "Child privacy & data" and "Delete their data permanently…". The child's device shows "Family Account Paused". | The audit rows `AUDIT_FAMILY_MEMBER_REMOVED` and `AUDIT_PARENTAL_CONSENT_REVOKED`. The guardianship ended with `endedReason: parent_removed_child`. The child's `users` document still exists. Report whether the child's `private/fcm` remains. | Required | SRS L388, L386; Retention row 3 |
| J10-3 | Child's device: Settings, "Profile". Change the avatar. Tell me the time. | The change is saved with no error message. | `users/{childUid}.activeFamilyId` stays absent after the save, and no new `private/fcm` appears. This is the production check for item 40 (only the server may write a user's family field). | Watch | SRS L232 (item 40, steps V3 and V4 passed on dev) |
| J10-4 | Parent's device, under "Children you've consented for": "Delete their data permanently…". In "Delete this child's data?" tap "Delete their data permanently". Note the time. | The child leaves that section. Trips the child played stay for the parent and show the child as "Former player". | The child's `users` document, its private records and `private/fcm` are gone, and are not created again a few minutes later. The audit row `AUDIT_ACCOUNT_DELETED` is kept. The child's references in shared trips are replaced. The purchase step is logged as `skipped_no_key`, which is expected. Every transfer code that names the child is gone at once, the one from J9-1 among them. This holds only if production has the transfer code change of 2026-12-03. Without it the code record stays until 30 days after its expiry. Report which you saw. | Required | Retention rows 4, 7, 8, 9; SRS L388; SRS item 9 (L197); Change 12-03 |
| J10-5 | Open the app on the device the child used. | No record says what a TestFlight build shows here. Tell me what it shows. | No new `users` document appears for that device. | Watch | Retention row 13; SRS item 9 (L197) |

### J11. The adult deletes their own account

Purpose: an adult can delete their account in the app. Afterwards the server holds nothing except what the retention policy names. Device: the parent's device. Run this last: deleting the creator closes the family.

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J11-1 | Settings, "Profile", "Delete Account". Read the sheet. Check the box "I understand my account will be permanently deleted". Tap "Delete My Account" and confirm "Delete your account?". If the app asks, enter the password and tap "Verify and Delete Account". Note the time. Tell me when ten minutes have passed. | "Your account has been deleted." The app no longer shows the account. | The parent's `users` document and its private records are gone (the notification record and the e-mail address among them), and are not created again ten minutes later. The family is closed (`AUDIT_FAMILY_INACTIVATED`). The account's invitations are gone. Every transfer code that names the parent is gone. This holds only if production has the transfer code change of 2026-12-03. Without it a code record stays until 30 days after its expiry. Report which you saw. `AUDIT_ACCOUNT_DELETED` and the consent records are kept. The purchase step is logged as `skipped_no_key`, which is expected. | Required | Retention rows 4, 6, 7, 9; Duties D6, F2; SRS L719 (step H5 passed on dev); Change 12-03 |

After J11-1, delete the app from every device used in this run.

### J12. Checks with no step on the phone

Purpose: the parts of production that no screen shows.

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J12-1 | Before the first install: tell me that production is deployed. | Nothing. | `app_config/founder_program` exists in production with `enabled: true` and `endsAt` 2027-08-01T09:59:59Z. If it is missing, every adult who registers becomes a founder with no end date. You: the production Remote Config template is empty or matches the app's defaults (`quick_solo_first_session_enabled` off, `founder_program_enabled` on, `ads_enabled_free_tier` on). If the first of these is on, the first screens in J1 and J2 are different. | Required | Duties F15; Checklist 3B.4; Code `RemoteConfigService.swift:21-73` |
| J12-2 | Day 2, morning: tell me the date. | Nothing. | The five-minute job `expireInvitesAndCodes` ran with no "FAILED_PRECONDITION" (the index from commit `e062afc0` is in place). `deliverConsentPlusNotices` (every 15 minutes) and `flushPlateFoundNotifyBuffers` (every minute) ran without an error. Each nightly job finished without an error: `purgeExpiredInvitesAndCodes`, `purgeExpiredProvisionalChildAccounts`, `purgeAbandonedRevokedChildAccounts`, `purgeInactiveAccounts`, `ageEndedTripLocationPayloads`, `expireLapsedConsentRequests`, `reconcileParentalConsentRecords` ("FR-64 reconcile clean"), `purgeExpiredAuditLogs`. | Required | Checklist 6.8, 3B.5; Duties D5; Code `functions/src/retention.ts`, `expiration.ts:68`, `consentRequests.ts:1291`, `plateFoundNotifyMembers.ts:196` |
| J12-3 | After the upload: read the archive's build log for "Crashlytics upload-symbols not found". Tell me of any message from App Store Connect about the build. | Nothing. | You: Crashlytics shows the build, and its symbol files are listed. | Watch | Checklist 5.3 |
| J12-4 | After the whole run: nothing on the phone. | Nothing. | You: the production App Check page lists no debug tokens. | Watch | Duties C7 |

### J13. Optional: a consent e-mail that nobody answers

Purpose: an unanswered request ends by itself after 72 hours, the link stops working, and the child's waiting account is deleted. No record shows this lapse watched from start to finish. No setting shortens the 72 hours, on dev or on production (`functions/src/consentRequestsCore.ts:87`). The nightly clean-up runs at midnight Pacific time, which is 3 a.m. Eastern.

J13 does not fit the two-day plan. There are three ways to do it (question 4). Ways (a) and (b) need the second child of J8-6.

- **(a) On TestFlight, with a third device.** Do J8-6 on day 1. J13-1 then falls on day 4 and J13-2 on the morning of day 5. J11 waits until then.
- **(b) Read from the server.** Do J8-6 on day 1. Skip J13-1 and the phone part of J13-2. On the morning of day 5 only the server cell of J13-2 is checked. J11 waits until then.
- **(c) On dev, with a debug build.** The production nightly job is then seen only through J12-2.

| Step | Do | Expect on the phone | Server check | Required or Watch | Source |
|---|---|---|---|---|---|
| J13-1 | More than 72 hours after the approval in J8-6, and before the next midnight Pacific time: open the link and press the button. Note the time. | The page "Lien expiré". The child is not admitted. If you open the link after that night's clean-up, the page is the three-language "Link not valid" page. That is also correct. | No consent record and no membership. | Required if you choose way (a) in question 4; otherwise leave it out | SRS L304; Retention row 2; Code `functions/src/consentRequestsCore.ts:366-370` |
| J13-2 | The morning after that midnight: parent's device, "Pending Approvals". Then open the app on the second child's device. | The waiting row is gone on the parent's device. The child's device no longer waits. Tell me what it shows. | The consent request is deleted. The waiting child account is deleted (`AUDIT_ACCOUNT_DELETED`). The join request holds no username and no avatar. The log line "retention: expired lapsed consent requests" counts one. | Required if you choose way (a); Watch (the server cell only) if you choose way (b) | Retention rows 1 and 2; Code `functions/src/retention.ts:232-238` |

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
| A new adult account made on a device that was a child's keeps the child's account id (item 36) | 2026-11-20, after release | In this run use "Sign In" on such a device. If you create an account there, tell me. |
| The iPhone does not offer a strong password on "Create Account" | Not verified | Whether it was offered. |
| An empty ad space for an adult | Expected before the store listing exists | Nothing. Do not tap an ad that does show. |
| A crash | TestFlight is the first build whose crashes reach the crash console | The time and what you were doing. |
| The consent e-mail in Gmail dark mode or in Outlook for Windows | Not verified | A screenshot if you open it there. |
| No step covers these: an iPad (portrait and landscape), an iOS 18 device, dark mode, the largest text size and VoiceOver on the consent and family screens, a notification tapped while the app is fully closed, a notification that arrives while the app is open, a first launch with no network, mobile data in place of Wi-Fi, the month names of the age question in Spanish and French | No record of a run on a TestFlight build | If you try one, tell me which and what you saw. |

## Already proven on your phone in debug builds

All of these passed on your phone or a simulator with a debug build against dev. The TestFlight run repeats a part of each only where the Release build differs: App Attest, Apple's production notification service, real ad units, the production server, and an optimized build with no console lines.

- The age question and its three boundary cases (2026-08-27).
- The whole consent method: approve, e-mail, link, confirmation, second click, follow-up notice (2026-08-27; consent text and notices 2026-11-18 and 11-19; the Spanish e-mail button 2026-11-20).
- A parent's rights: remove and keep, remove and delete (2026-08-29; the fix of 2026-11-19).
- What a child can and cannot do: no ads, no purchases, no friends, share saves to Photos (2026-09-07 to 09-09). No analytics for a child (2026-11-17), read from console lines that this build does not print.
- Moving a child's account by all three paths (2026-09-11).
- XP messages, rank banners and the two-device sync fixes (2026-09-18 to 10-06).
- Notifications on Apple's development service, and the record following the permission (2026-11-21 to 11-24).
- The Delete Account sheet, the translated policy names, Safe Driving, the month names, the counted words and the first form of the server error texts (2026-12-02 and 12-03). The change of 2026-12-03 that gives each refusal its own sentence has not been run on a phone.

## Not covered on TestFlight

| What | Why not | Covered by |
|---|---|---|
| The long retention periods: an unused account after 36 months, a removed child after 12 months, find locations and route points after 36 months, audit rows after 12 months, expired invitations and codes (transfer codes among them) after 30 days, an unanswered join request after 7 days | The periods are longer than a test run. Production must not shorten them (Duties C10). | Unit tests, and J12-2 for the jobs running at all. |
| Three checks that need a second captain: step M2 (a second captain's view of "Child privacy"), the captain's view of the parent's rights, and a captain who loses the role while a request waits | This build has no way to make a second captain (`functions/src/family.ts:1532-1539, 835-837`) | Unit tests only. Recorded as not tested (SRS L414, L388, L236). Question 6. |
| Buying anything, and deleting purchase data at the vendor | The build has no purchase key | After release (Duties F2). |
| Sign-in with Google or Apple, linked accounts, and Google Maps | Hidden or never started in this build (you confirmed the sign-in buttons) | Not in this release. |
| Notifications in Spanish or French | English only in this build | After release (your decision of 2026-12-03). |
| Sign Out with finds still waiting to upload (item 26) | You look at it last before release | Not part of this run. |
| Four server refusals: a friend invite to someone who is already a friend, a friend invite to someone whose friend list is full, a trip invite to someone already on the trip, and a trip invite to someone outside the family for a trip with a child | They wait for your answer. Until then each shows a sentence that it shares with other causes | Asked separately. |
| The message a player sees when the app check fails | It cannot be caused on purpose | Unit tests. No record shows this message read on a screen. |
| A child who turns 13, and First Finder waiting for every player to sync (item 32) | Not built | After release (Duties E9; your ruling of 2026-12-03). |
| A find uploaded after a trip ended that reaches a former member (item 41), and a member approved at the moment the family is closed (item 40) | They need exact timing between two devices | Unit tests. Recorded as not run on a device. |
| VoiceOver for creating a trip and for Travel Log cards (items 34 and 35) | Known faults, after release | Not covered. |

## Questions for you

1. **Production.** What has been set up or deployed on production so far? The records I read show nothing as of 2026-12-03. The production deploy is your own step.
2. **Reading production.** May I read production data read-only: Firestore documents, the audit log and the function log? Until you say yes, every server cell is a check you do in the console.
3. **Devices.** How many real devices can install the TestFlight build? Is one of them an iPad, or on iOS 18? No record shows the app run on either.
4. **The 72-hour lapse (J13).** Which way: (a) on TestFlight with a third device, (b) read from the server, or (c) on dev? Ways (a) and (b) both need a third device as the second child, so answer this together with question 3.
5. **Google Analytics.** Is Analytics linked on production for this build (checklist step 3.5)? If it is not, "a child's session sends no analytics" cannot be seen on TestFlight, and J2-5 and J4-3 rest on the debug pass of 2026-11-17 alone.
6. **A second captain.** Three checks need one, and this build cannot make one (see "Not covered on TestFlight"). Do you agree to leave them out of this run?
