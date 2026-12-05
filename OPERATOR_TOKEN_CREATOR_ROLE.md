# The token-creator role for the server's account

What it is, why RoadTrip Royale needs it, how it was granted, and how to check or undo it.

Written 2026-12-03 for the owner of the app. Who is who in this document:

- **"You"** is the owner.
- **"I" and "me"** is Claude, the AI assistant in Claude Code, which wrote this. To ask me something later, open a Claude Code session in this repository, name this file, and ask.

The settings of both Firebase projects were read on 2026-12-03. Code references are to the branch `feature/MVPPush`. Reviewers checked this document against the code that day, and their corrections are in it.

---

## 1. The short answer

- The server code of the app (the Cloud Functions) runs under a Google account of its own. Google calls such an account a **service account**. No person signs in with it.
- A **role** is a named set of permissions that is given to an account. **Service Account Token Creator** is one such role in Google Cloud. An account that holds it may ask Google to **sign** something in the name of a service account. To sign means to put a seal on a piece of data, so that Firebase trusts it.
- RoadTrip Royale needs the role for exactly one feature: **moving a child's account to another device**.
- Without the role, every such move fails. It fails with a clear message, and the child's account, the code and the old device are left as they were (section 5).
- The role costs nothing. It needs no password and no key file. It can be removed again (section 8).
- To grant it by hand, for example on a new project: section 6, Way 1, seven clicks.

**State: granted on both projects.**

| Project | Granted | By whom |
|---|---|---|
| Dev (`roadtrip-royale-dev-d2652`) | 2026-09-11 | You, in the Google Cloud console |
| Production (`roadtrip-royale-b694d`) | 2026-12-03, 21:48 Eastern (2026-12-04, 02:48 UTC) | Claude, on your word of that evening ("please implement") |

On production the setting was read back after the change: one entry was added, nothing else in the project's permissions changed.

**Not proven yet on production:** no device move has run there. The proof is step J9-1 of the TestFlight test. One more thing is needed first: production still runs an older set of 30 functions from July 2026, and the function that moves a child is not among them. The current server code has to be uploaded to production (a "deploy"). That has not been done, and it needs your approval.

---

## 2. Why the app needs it

A child's account has no e-mail address and no password. So a new phone cannot sign in as the child in the normal way. The app does this instead:

1. A parent starts the move. There are three ways (below).
2. The server checks the transfer code. Then it makes a short-lived sign-in pass (valid for one hour) for the child's **existing** account. Firebase calls this pass a **custom token**.
3. The receiving phone signs in with the custom token. The account, the XP and the trips come with it, because it is the same account.

The three ways to start a move:

| Way | Who taps what |
|---|---|
| A. One tap, on the phone that becomes the child's | The parent, on that phone: "Family Settings", under the child's name "Move to this device", then "Move (child's name) here". This is step J9-1 of the TestFlight test. |
| B. With a code | The parent: "Family Settings", under the child's name "Move to a new device…", then "Create a transfer code". The code works for 15 minutes. On the new device: open the app and answer the age question with the child's age (under 13). The next screen shows "Already have an account on another device?" (the same link is on the profile screen later). Tap it, type the code, and tap "Move it here". |
| C. Another adult's phone | An adult who is not the parent taps "Set up this device for a child" in their profile and types the code. |

All three end in the same server function, and that function is the one that signs.

To make a custom token, the server must sign it. The functions hold no private key file. That is on purpose: a key that does not exist cannot leak. So the Firebase library asks Google to do the signing in the name of the functions' own account. Google agrees only if the account that asks holds the permission `iam.serviceAccounts.signBlob`. The role "Service Account Token Creator" contains that permission.

In this app the account that asks and the account that signs are the same one: the functions' account signs as itself.

Code: `functions/src/deviceTransfer.ts`, function `redeemDeviceTransferCode` (the two calls to `createCustomToken`). No other feature of the app signs anything. Making a transfer code needs no signing; only using one does.

---

## 3. Which account

| Project | The account the functions run as |
|---|---|
| Dev (`roadtrip-royale-dev-d2652`) | `roadtrip-royale-dev-d2652@appspot.gserviceaccount.com` |
| Production (`roadtrip-royale-b694d`) | `roadtrip-royale-b694d@appspot.gserviceaccount.com` |

The Google Cloud console lists this account under the name "App Engine default service account". Every function of the app runs as this account, on both projects (read on 2026-12-03: 59 functions on dev; 30 on production, the set of July 2026). Nothing in the code or in `firebase.json` names another account, so a new deploy does not change this.

---

## 4. The state today (read on 2026-12-03, after the grant)

| | Dev | Production |
|---|---|---|
| The functions' account holds "Service Account Token Creator" | Yes, for the whole project | Yes, for the whole project |
| The Google service that does the signing (IAM Service Account Credentials API) is switched on | Yes | Yes |
| Other roles of the functions' account | Editor | Editor |

"Editor" is a broad role: it may change almost everything in the project. It does not contain the permission to sign; that is why this extra role is needed.

On both projects a second account, `firebase-adminsdk-fbsvc@…`, also holds the role. Google created that account. The functions do not run as that account, so its role does not make device moves work.

---

## 5. What happens without the role

The device move fails at step 2 of section 2. The receiving phone shows:

> Transfers aren't working right now. Nothing was changed — please try again later.

"Nothing was changed" is true for the child's account. The server tests the signing first, before it uses the code and before it cancels the old device's sign-in. So:

- the transfer code is still good until its 15 minutes are over;
- the child's old device still works;
- the server log has the line `device transfer: custom token signing failed`.

Two small things do change:

- One try is used from a limit: an account may try 10 codes per hour. The try is counted for the account that is signed in on the receiving phone (in Way A that is the parent's own account), and the same limit also covers family codes.
- If the receiving phone had no account at all, the app has made a temporary empty account on it for the attempt. Nobody deletes it at once; the nightly clean-up removes it after 7 days. (Read in the code; never seen happen.)

History: on 2026-09-10 dev did not have the role, and the move failed there. At that time the failure came late: the code was already used. The same day, the signing was moved before the code is used. You granted the role on dev on 2026-09-11, and all three ways passed on your devices that day. Later that day the signing became a separate test at the start, with the real pass made at the end. Way A was run again on dev with that version and passed.

---

## 6. How it was granted on production

I added the functions' account to the project's entry for the role "Service Account Token Creator". This is the same setting dev has had since September.

- Before the change I read the project's permissions (21 role entries).
- The change added exactly one member to one entry: `roadtrip-royale-b694d@appspot.gserviceaccount.com` in the role `roles/iam.serviceAccountTokenCreator`.
- After the change I read the permissions again: one member added, none removed.

### If it ever has to be done by hand (a new project, or after a removal)

**Way 1 — for the whole project (what both projects have now)**

1. Open `https://console.cloud.google.com` and sign in with the Google account that owns the Firebase project.
2. At the top of the page choose the project.
3. Open the menu, then "IAM & Admin", then "IAM".
4. Find the row of `<project-id>@appspot.gserviceaccount.com` ("App Engine default service account"). Click the pencil at the end of the row.
5. Click "Add another role".
6. Type `Service Account Token Creator` in the filter and choose it.
7. Click "Save".

These are the steps of Firebase's own documentation: `https://firebase.google.com/docs/auth/admin/create-custom-tokens`, section "Troubleshooting", "Service account does not have required permissions". The labels in the console can differ a little from this text; Google changes them from time to time.

**Way 2 — narrower (not in use)**

The role is given on the account itself only. The functions' account may then sign as itself and as no other account.

1. Steps 1 and 2 as above.
2. Open the menu, then "IAM & Admin", then "Service Accounts".
3. Click the row `<project-id>@appspot.gserviceaccount.com`.
4. Open the tab "Principals with access" (older versions of the console call it "Permissions").
5. Click "Grant access".
6. In "New principals" paste the same account.
7. In "Select a role" type `Service Account Token Creator` and choose it.
8. Click "Save".

Google documents Way 2 as enough, but it has never been tested with this app. If you want it, the safe order is: dev is changed first, a device move is tested on dev, and only then production is changed. Section 9 says what the difference is.

---

## 7. How to check

1. In the console (`https://console.cloud.google.com`): "IAM & Admin", "IAM". The row of the functions' account shows "Service Account Token Creator". (If Way 2 is ever used instead, the role does not show on that page. Look under "IAM & Admin", "Service Accounts", the account, "Principals with access".)
2. Ask me to read the setting. I may read production without asking you first.
3. The real proof is a device move on the TestFlight build (step J9-1): the phone becomes the child's.

If a move fails with the message of section 5 although the role is there, wait a few minutes and try again. In Way A just tap "Move to this device" again. In Ways B and C use the same code, or a new one if the 15 minutes are over. Each try counts toward the limit of 10 per hour. If it still fails, note the time of the failed move and ask me to read the server log for it.

---

## 8. How to take it away again

Open the same page, remove the role from the row of the functions' account, save. After that, device moves fail again in the clean way of section 5. Nothing else in the app uses the role.

**Do not remove it while people may be moving a child.** The server signs twice in one move: once as a test at the start, and once for the real pass at the end. If the role disappears between the two, the code is already used and the old device's sign-in is already cancelled (it signs out within the hour), but the new device gets no pass. The parent then has to make a new code and move again. (Read in the code; never seen happen.)

---

## 9. What the role allows, and the risk

Google's own description of the role (read from Google on 2026-12-03): "Impersonate service accounts (create OAuth2 access tokens, sign blobs or JWTs, etc)."

It contains nine permissions. Four only read names and lists. The five that matter let the holder, in the name of a service account: sign a piece of data, sign a token, get an access pass, get an identity pass, and pass these rights along a chain of accounts.

What that means here:

- With the role, the server code can make a sign-in pass for **any** account of the app. That is what a custom token is.
- Only code that we deploy runs as the functions' account. Users of the app cannot reach the role.
- Our code makes custom tokens in one function only (`redeemDeviceTransferCode`), and only after these checks: the code exists and is not expired, cancelled or used; the caller is not the child; the child is still a child account whose current family is the family that made the code, with a member record there. Anyone who holds the code can use it; that is how Way C works. So the code itself is the secret, for 15 minutes.
- So the real risk is a mistake in our own server code, or someone who can deploy functions to the project. The role does not add a way in from outside.
- No key file is created. Nothing has to be stored or kept secret.

Way 1 and Way 2 differ in one point. With Way 1 the functions' account may also act in the name of the **other** service accounts of the project (for example `firebase-adminsdk-fbsvc@…`). With Way 2 it may act only as itself. The Editor role does not contain the signing permissions (read from Google on 2026-12-03). It does contain a permission to run things as another service account (`iam.serviceAccounts.actAs`). So Way 1 adds a direct way to act in the name of those accounts, not the first way. Way 2 is the tighter setting. Way 1 was used because it is what dev has and what the device moves were tested with.

Recommendation: after the TestFlight run, change dev to Way 2, test one device move there, then change production the same way. Each of these is a change that needs your word.

**Owner's decision, 2026-12-04: yes, in this order.** His words: "Let's do it how you recommend, as I have zero experience with it." So nothing changes before the TestFlight run. After it: dev is changed to Way 2 and one device move is tested on dev. Only if that passes is production changed the same way, and I ask again before that change, as before every write on production. If the move fails on dev, dev goes back to Way 1 and production is not touched. It is on the later list of the SRS (`COPPA_SRS_v3.md`, L21).

**Owner's question, 2026-12-04 (morning): "Why are we doing this after testflight? Are we changing before release or after?"** The answer given to him:

- "After the TestFlight run" does not mean "after the store release". The record above did not say on which side of the release the change falls.
- Why not before the TestFlight run: Way 1 is the only setting a device move has ever run with, and that was on dev. On production no device move has run yet; the TestFlight run (J9-1) is the first one. If the setting changed before that run and the move failed, the failure would have two possible causes.
- Before or after the release: my recommendation is after the release. Way 2 is a tightening, not a repair: Way 1 opens no way in from outside (see the list above). His rule of 2026-11-21 keeps tightening for after the release, and each change of this setting needs a device move tested on dev and again on production.
- If he wants it before the release instead, the cost is: two settings changes and one device move on dev; then, on his yes, the same two changes on production and one device move with the TestFlight build.

His choice between the two is open. Until he chooses, nothing changes on either project.

**Owner's answer, 2026-12-05 (morning): "Narrow role. You know it better, so I am dine."** ("dine" is read as "fine"; that is my reading.) So the recommendation stands: the narrower role (Way 2) comes **after the release**. Until then nothing changes on either project: both stay on Way 1. After the release the order is as written above: the two settings changes and one device move on dev first; then, on his yes for production, the same two changes there and one device move with the released build. Recorded as later-list item L21 in `COPPA_SRS_v3.md`.

---

## 10. Do not confuse it with

- **An App Check debug token.** That lets a build that is not from the store pass App Check. The one on production ("Phone Xcode") was deleted on 2026-12-03.
- **A service account key file.** A downloaded file with a private key. The app does not use one, and this role does not create one.
- **The key that the planned operator tool for deletions would need** (`OPERATOR_ACCOUNT_DELETION_BY_HAND.md`, section 8). That tool is not built, and it has nothing to do with this role.
- **The role "Service Account User".** A different role, for running things as a service account. Not needed here.
- **The push notification key (APNs).** That is uploaded in the Firebase console under Cloud Messaging and has nothing to do with this role.

---

## 11. Where this is recorded

- `TESTFLIGHT_PRODUCTION_CHECKLIST.md`, item 3B.6: the list of things to do on production before the first TestFlight build. The role is ticked done there, with the time.
- `MANUAL_DUTIES.md`, row F3: the production set-up duties. The role is marked done there.
- `TESTFLIGHT_TEST_JOURNEYS.md`: production step P2 (d), and step J9-1.
- `COPPA_SRS_v3.md`: section 7.1 (console work before submission) and the status of requirement FR-84 (the device transfer).
- `functions/src/deviceTransfer.ts` and `functions/src/deviceTransferCore.ts`: the code and the message.
