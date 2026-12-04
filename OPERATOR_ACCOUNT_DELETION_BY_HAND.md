# How to delete a user properly when the request comes by e-mail

For the person who answers `support@roadtriproyale.com`. Today that is the owner. This document covers manual duty B1, and the deletion part of duty B2, in `MANUAL_DUTIES.md`.

**Got a request? Go to the table in section 3.**

Who is who in this document:

- **"You"** is the person who answers the support address.
- **"I" and "me"** is Claude, the AI assistant in Claude Code, which wrote this on 2026-12-03. To ask me something later, open a Claude Code session in this repository, name this file, and ask.
- **"The owner"** is the owner of the app. Some decisions below are his alone.

Everything here was read in the code of the branch `feature/MVPPush` on 2026-12-03. No deletion was run for this document. The two deletions in the app passed on dev devices on earlier builds: a parent deleting a removed child's data on 2026-08-29, and an adult deleting their own account (test step H5) on 2026-11-20. Neither was run again on the current code. Reviewers checked this document against the code on 2026-12-03, and their corrections are in it.

One condition for production: on 2026-12-03 production still ran an older set of server functions from July 2026, and the two deletion functions are not among them. The paths below work on production only after the current server code has been uploaded there (the production deploy). That deploy comes before the first TestFlight build, and production has no accounts until then.

---

## 1. The rule

A deletion is done properly only when **the app's own deletion runs on the server**. That one piece of server code deletes the profile, the private records, the XP and achievements, the friendships, the invitations and the transfer codes. It replaces the person in shared trips with an anonymous placeholder. It writes a deletion record: a line that says the account was deleted, and when.

Today only two people can start it:

- the person themself, signed in, in the app;
- for a child: the adult who created the child's family, in the app.

**You cannot start it for someone else.** No tool for that exists yet (section 8).

So the proper answer to almost every request is: **help the person do it in the app.** Sections 3 to 5 say how.

---

## 2. What you must never do

1. **Never delete the user in the Firebase console** ("Authentication", "Users", "Delete account").
   - The server then only closes the families that the user created. Everything else stays: the profile, the e-mail address, the notification record, XP, friends, invitations, transfer codes, trips.
   - Worse: after that, the person can no longer sign in, so they can no longer delete properly in the app. The data then stays until the automatic deletion 36 months after the last sign-in. Cleaning it up sooner needs the tool of section 8.
   - The Privacy Policy, section 9, would not be true for that account.
2. **Never use "Disable account"** as a deletion. It deletes nothing.
3. **Never delete or change records by hand in Firestore** (the app's database in the Firebase console). A full deletion is about fifteen linked steps. Some of them rewrite the trips of other players. By hand it leaves the person's id in shared data, can break other players' trips, and writes no deletion record.
4. **Never change the e-mail address of an account because an e-mail asks for it.** That gives the account to whoever wrote.
5. **Never ask for a password, and never set one for somebody.**

If one of these has already happened: stop, change nothing more, and tell the owner and me.

---

## 3. Which case is it?

| Who writes | What they want | What you do | Reply (section 9) |
|---|---|---|---|
| An adult with an account | "Delete my account" | Path 1 | Reply 1 |
| An adult who forgot the password, writing from the account's address | "Delete my account" | Path 2, then Path 1 | Reply 2 |
| An adult who forgot the password, writing from another address | "Delete my account" | Path 2, step 1 | Reply 3 |
| The adult who created the family | "Delete my child's data" (the child is in the family) | Path 3 | Reply 4 |
| The adult who created the family | The same, but the child was removed from the family earlier | Path 3, "The child was removed earlier" | Reply 4 |
| The adult who created the family | "Delete my account and my children's data" | Path 3 for each child **first**, then Path 1 | Reply 4, then Reply 1 |
| A parent who did **not** create the family, or who has no account | "Delete my child's data" | Section 8. (If the adult who created the family agrees to do it, that adult uses Path 3.) | Reply 7 |
| Someone aged 13 or over who played without an account (a guest) | "Delete my data" | Path 4 | Reply 5 |
| A parent whose child was never approved | "Delete it" | Nothing by hand: it is deleted automatically (section 6). One exception: a member who was already in the family and was later marked as a child keeps the account (section 6, second point; do not send Reply 6 there). | Reply 6 |
| Someone who cannot use the app at all | Any deletion | Section 8: not possible properly today | Reply 7 |

---

## 4. Do you have to check who is writing?

The Privacy Policy (section 11) says: deletion by e-mail happens "within 30 days of confirming that the request comes from the account's owner or the child's parent", and people are asked to write "from the email address on your account".

- **In Paths 1, 3 and 4 you do not have to prove who is writing.** You only send instructions. The app does the check: the person must sign in, and for "Delete Account" the app asks them to sign in again if their sign-in is older than five minutes.
- **Path 2 is the one exception.** Send the password-reset e-mail only when the request came from the account's own address. The reset e-mail then goes only to that address.
- So the rule is simple: **never do anything to an account because of an e-mail. Only send instructions**, and in Path 2 the reset e-mail.
- A real identity check is needed only in the cases of section 8. See there.

---

## 5. The paths

"Settings" in the app opens from **the profile picture at the top right of the home screen**. There is no gear on the home screen.

### Path 1 — an adult deletes their own account

Send Reply 1. Its steps:

1. Open RoadTrip Royale and sign in.
2. On the home screen tap your profile picture at the top right ("Settings"), then "Profile", then "Delete Account".
3. Read the page. Switch on "I understand my account will be permanently deleted". Tap "Delete My Account".
4. In "Delete your account?" tap "Delete".
5. If the app asks, type your e-mail address and your password and tap "Verify and Delete Account". (The button stays faded until both fields are filled.)
6. The app shows "Your account has been deleted."

What then happens on the server, at once: the account and its data are deleted, and the login entry (the user under "Authentication", "Users") is deleted last. If the person created a family, the family is closed and all its members, children too, are removed from it. **The children's data is not deleted by this** (see "Children first" below).

If the deletion stops half-way, it can still be finished: the sign-in stays until the very end, and the person simply does the steps again. The app may ask them to sign in again.

### Path 2 — the person forgot the password

The app has no "forgot password" link. (Owner, 2026-12-04: "Make forgot password an immediate post MVP fix." It is the first item after the MVP release; `COPPA_SRS_v3.md`, L19. Until then this path is the only way.) You send the reset e-mail from the Firebase console:

1. Check that the request came **from the address of the account**. If it came from another address, send Reply 3 and stop. If they answer that they can no longer use that address, it is a section 8 case.
2. Firebase console, project `roadtrip-royale-b694d`, "Authentication", "Users". Search for that e-mail address.
3. In the row of the user open the menu (three dots) and choose "Reset password". Confirm. Firebase sends an e-mail to the account's address with a link to set a new password.
4. Send Reply 2. Then the person follows Path 1.

Notes:

- The console labels are as I know them. I did not open the console for this document.
- The reset e-mail is Firebase's standard text, in English. Look at it once before launch under "Authentication", "Templates" (sender name and text). The production checklist says no e-mail templates are needed because the app itself sends none; this path is the one place where a Firebase template is used.

### Path 3 — a parent deletes a child's data

A child's account has no e-mail address and no password. The parent's account is the key.

**Who can do it:** the adult who created the family. That adult is also the one who gave the consent for the child. (The server would also accept a "captain" of the family, but this version of the app cannot make anyone a captain.) After a child has been removed from the family, the same adult can still delete the child's data, as long as the family still exists. If the family was closed (by "Delete Family", or because that adult deleted their own account), the app offers no way: it is a section 8 case. (The adult who created a family cannot leave it; they can only close it.)

A parent who did not create the family cannot do it in the app. If the adult who created the family agrees, that adult does the steps. If not, it is a section 8 case.

**The child is in the family.** Send Reply 4. Its steps:

1. Sign in with your own account.
2. Tap your profile picture at the top right of the home screen ("Settings"), then "Family", then the gear at the top ("Family Settings").
3. Under the child's name tap "Remove from family…". (Or swipe the child's row to the left and tap "Remove".)
4. In "Remove Family Member" tap "Remove & delete their data".
5. In "Delete this child's data?" tap "Delete their data permanently". Without this last tap nothing is deleted.

**The child was removed earlier** (with "Remove, keep their data"):

1. Sign in with your own account. Profile picture ("Settings"), "Family", the gear ("Family Settings").
2. Under "Children you've consented for" tap "Delete their data permanently…".
3. In "Delete this child's data?" tap "Delete their data permanently".

What then happens: the child's account and data are deleted on the server at once. Trips the child played stay for the other players and show the child as "Former player".

Also tell the parent:

- The copy on the **child's device** stays until the app is deleted from that device. Ask them to delete the app there.
- If they first want to **see** the data: "Family Settings", under the child's name "Child privacy" (for a child removed earlier: "Child privacy & data"). When the page has loaded, the share icon at the top right exports it.

### Path 4 — a guest (someone aged 13 or over who played without an account)

A guest has no e-mail address on the account, so you cannot find the account, and the app shows no "Delete Account" to a guest. Two honest answers (Reply 5):

- **In the app:** profile picture ("Settings"), "Profile", "Sign In or Create Account", then the link "Don't have an account? Create one". Fill in a username, an e-mail address and a password (at least 8 characters), type the password again under "Confirm Password", and tap "Create Account". That turns the guest into an account with the same data. Then Path 1. (Read in the code; not run for this document.)
- **Or nothing:** an account that is not used for 36 months is deleted automatically. "Used" means: someone signed in, or started the app while the device was online. Deleting the app removes the data from the phone, not from the server.

This path is not for a child. A child's device has no sign-in. For a child in a family use Path 3. For a child who was never approved see section 6.

### Children first

If a parent wants their own account **and** their children's data deleted: Path 3 for each child first, then Path 1.

If the parent deletes their own account first, the family is closed and the children are removed, but each child's data stays on the server until the automatic deletion twelve months later (unless the child joins another family before that). Nobody can delete it sooner in the app, because the parent who could do it no longer exists. (Read in the code; not run.)

---

## 6. What needs no action from you

- **A child who was never approved.** There are two cases:
  - *The family's adult never answered the child's request to join.* No consent e-mail is sent. The request ends after 7 days. The safety-net job (last point of this list) then deletes the child's temporary account on its next nightly run.
  - *The family's adult approved the request, but never confirmed in the consent e-mail.* The link in that e-mail works for 72 hours. On its first run after that, the nightly job deletes the request. If the child was asking to join the family, had never been in a family before, and no other request for the child is still waiting, it also deletes the child's account. (A child who was in a family before keeps the account; the 12-month rule below applies.)
  - The safety net: a separate nightly job deletes any such temporary account that is still there 7 days after the child entered the family code, unless a request for the child is still waiting.
- **A member who was already in the family and was later marked as a child, and whose parent never answered.** Here the job only removes them from the family. The account stays. It is deleted 36 months after the last sign-in that was recorded before the removal, or 12 months after the removal if a parent had given consent for this child before, whichever comes first. If someone wants it deleted sooner: such an account was made as a normal account, with an e-mail address and a password. As far as the code reads, its owner can still sign in and use Path 1. That was never run. If it does not work, ask me before you answer.
- **A child who was removed and whose parent never asks.** The data is deleted 12 months after the removal.
- **An account nobody uses.** It is deleted 36 months after it was last used (a sign-in, or a start of the app while online). Two limits: an account that has no recorded last sign-in date is not reached by this job. And for a child who has no family and no waiting request, a start of the app is not recorded, so the 36 months count from the last date recorded before that.

If someone asks about a child who was never approved, send Reply 6. For the other three, say it in your own words. If they want it faster, use the paths above.

---

## 7. After you sent the steps: check, confirm, file

1. **Before you send the steps, note the account's id.** For an adult: Firebase console, "Authentication", "Users", search the e-mail address, copy the "User UID". After the deletion the address is gone and the id can no longer be looked up. A child has no address: ask the parent for the child's username, and ask me to find the id.
2. **When to check.** When the person writes back that it is done. If you hear nothing, look again 14 days after you sent the steps, and write once more. (The 14 days are my suggestion, not a rule.)
3. **How to check.** For an adult you can look yourself: under "Authentication", "Users" the address is no longer listed. For every case, I can look for the deletion record (its name is `AUDIT_ACCOUNT_DELETED`) with the id you noted, and confirm that the account's records are gone. I may read production without asking the owner first.
4. **Confirm** to the person (Reply 8).
5. **Purchases.** The server has no RevenueCat secret key yet (duty F2), so every deletion skips RevenueCat; the deletion record then shows `revenueCatDeletionOutcome: skipped_no_key`. Today that is harmless: purchases are not switched on, so RevenueCat holds no customer. Once purchases are live and the key is still missing, delete the customer in the RevenueCat dashboard by hand (duty D6).
6. **File.** Keep the e-mail thread and mark it closed with the date. Delete it 12 months after closing, from the deleted-items folder too (duty A1, row 23 of `RETENTION_POLICY.md`).
7. **Time.** The Privacy Policy promises 30 days from the day you know that the request comes from the account's owner or the child's parent. In Paths 1 to 4 count from the day the request came in; that is the safe reading. Send the steps within 7 days (my suggestion). You cannot do the deletion for the person: if they do not do it, your part is the two e-mails of point 2.

**What stays after a proper deletion** (so that your reply is true; Privacy Policy, section 9):

- the record that the account was deleted, and the consent records: account and family ids, dates, the choices made, which wording was shown, the month and year a child turns 13, and technical details such as the phone model and app version; no names and no contact details; kept as long as RoadTrip Royale operates;
- shared trips, with an anonymous placeholder in place of the person;
- other activity records for up to 12 months; server logs for 30 days;
- e-mails the service sent (for example the consent e-mail): 30 days at the mail provider, plus 7 days of backups;
- data that Google keeps on its own schedule: crash reports (90 days, then Google starts deleting them), the identifier of the app install (no end date), analytics data (collected only from players confirmed as 13 or over; user-level and event-level data are deleted after 2 months; Google's summary reports are not covered by that setting);
- the person's account id on already decided join requests of other people whom the person invited;
- the support e-mail thread: 12 months after it is closed;
- the copy on a phone, until the app is deleted there;
- if the person created a family: the record of the closed family, with the family name and the person's account id; no deletion date exists for it;
- if the person gave consent for a child: the person's account id on that child's consent record, until the child's account is deleted;
- small technical markers under the person's account id for trip results that reached the server late (the deletion removes the main statistics record, not these markers).

The last three points were read in the code on 2026-12-03 and not run. The Privacy Policy does not mention them. They are reported to the owner; nothing is decided.

---

## 8. What is missing today

You have no way to run the proper deletion **for** someone. That matters in these cases:

- the person has no iPhone any more, or cannot install the app;
- the person lost the password **and** the access to the e-mail address;
- a parent who has no account of their own, or who did not create the child's family (duty B2), when the adult who created it will not or cannot do it;
- the family was closed (the adult who created it deleted the family, or their own account), and a child that was removed earlier still has data;
- a guest who can no longer open the app;
- an account whose login entry was already deleted in the console by mistake.

For these, **do not improvise**. Send Reply 7, note the date, and tell the owner and me the same day.

**The Privacy Policy promises 30 days. For these cases that promise cannot be kept today.** The only thing that deletes their data is the automatic deletion: 12 months after a child's removal, or 36 months without use. For a child who is still in a family and still plays, neither applies, so there is no end date. What to do about that is the owner's decision.

What is needed is a small operator tool: a script, not a part of the app, that runs the same server code the app uses and deletes the login entry last. It would have a practice run that changes nothing, would ask for a typed confirmation, and would write the deletion record with a name that shows an operator did it. It was designed on 2026-12-03 and is **not built**. Building it is the owner's decision. To run it on production it needs a key for running scripts against production, which only the owner can create. (That key is not the token-creator role of `OPERATOR_TOKEN_CREATOR_ROLE.md`; the two have nothing to do with each other.)

Recommendation: build it before the app has real users.

**Owner's decision, 2026-12-04: build later.** His words: "Build later. We have process. So we can make that a tool easily later." It is on the later list of the SRS (`COPPA_SRS_v3.md`, L20). Until it is built, the cases of this section get Reply 7. What follows from the decision (my note, not his words): the 30 days of the Privacy Policy start on the day such a request arrives, so the tool has to be built and run within those 30 days at the latest.

Also not written down yet: **how a parent is confirmed** in these cases. The child's account has no e-mail address. The only stored link is the account of the adult who gave the consent. Whether matching the sender's address to that account is enough is a question for a lawyer.

---

## 9. Reply texts (English)

The button names are the English ones. The app is also in Spanish and French; for a request in one of those languages, ask me for the same texts with the Spanish or French button names.

**Reply 1 — an adult asks to delete their account**

> Thank you for writing. You can delete your account in the app, and it is deleted from our servers at once:
> 1. Open RoadTrip Royale and sign in.
> 2. On the home screen tap your profile picture at the top right, then "Profile", then "Delete Account".
> 3. Switch on "I understand my account will be permanently deleted", tap "Delete My Account", then "Delete".
> 4. If the app asks, type your e-mail address and your password and tap "Verify and Delete Account".
>
> If you created a family group, it is closed when you delete your account. If you also want the data of a child deleted, please do that first: tap your profile picture, then "Family", then the gear at the top; under the child's name tap "Remove from family…", then "Remove & delete their data", then "Delete their data permanently".
> Please write again if a step does not work.

**Reply 2 — forgot the password (the request came from the account's address)**

> We have sent an e-mail with a link to set a new password to this address. After that, please sign in and follow the steps below. *(then Reply 1)*

**Reply 3 — forgot the password (the request came from another address)**

> For your safety we can only help with an account when the request comes from the e-mail address of that account. Please write to us again from that address.

**Reply 4 — a parent asks to delete a child's data**

> Thank you for writing. You can delete your child's data in the app, and it is deleted from our servers at once:
> 1. Sign in with your own account.
> 2. On the home screen tap your profile picture at the top right, then "Family", then the gear at the top ("Family Settings").
> 3. Under your child's name tap "Remove from family…", then "Remove & delete their data", then "Delete their data permanently".
>
> If your child is no longer in the family: on the same page, under "Children you've consented for", tap "Delete their data permanently…" and confirm.
> These buttons appear only for the adult who created the family. Please write again if you do not see them, or if a step does not work.
> Please also delete the app from your child's device; the copy on that device stays until then.

**Reply 5 — a guest**

> You played without an account, so we cannot find your data from your e-mail address. You can delete it yourself: in the app tap your profile picture at the top right, then "Profile", then "Sign In or Create Account", then "Don't have an account? Create one", and create an account. Your data stays the same. Then tap "Profile", "Delete Account" and follow the steps on the screen. If you do nothing, the data is deleted automatically once the app has not been used for 36 months.

**Reply 6 — a child who was never approved** (not for a member who was marked as a child later; see section 6, second point)

> No action is needed. If nobody approves the request, it ends: after 7 days if the family's adult did not answer it, or after 72 hours if the consent e-mail was not answered. Our nightly clean-up then deletes the child's temporary account. Nothing has to be done in the app.

**Reply 7 — the person cannot use the app, or did not create the family** (a holding reply; it promises no date on purpose, see section 8)

> Thank you for writing. We received your request on *(date)*. We are working on it and will write to you again.

**Reply 8 — after the deletion**

> Your account *(or: your child's data)* has been deleted from our servers. As our Privacy Policy (section 9) describes, we keep a record that the deletion happened, without names or contact details. Trips played with other people stay for them, with an anonymous placeholder in your place *(or: in your child's place)*.

---

## 10. Where this comes from

Server paths below are under `LicensePlateAppiOS/`. App paths (`Views/…`) are under `LicensePlateAppiOS/LicensePlateApp/`. The policy and duty files are at the top of the repository.

- The deletion code: `functions/src/accountDeletion.ts` (`executeAccountDeletionForUser`, and the function `deleteAccount` that the app calls).
- A parent deleting a child's data: `functions/src/familyChildStatus.ts`, `functions/src/familyChildStatusFlows.ts` (`requestChildDataDeletion`); who may do it: `functions/src/childAccountCore.ts`.
- What a console deletion does: `functions/src/auth.ts` (`onAuthUserDeleted`).
- The automatic deletions: `functions/src/retention.ts`, `provisionalChildAccounts.ts`, `revokedChildRetention.ts`, `inactiveAccountRetention.ts`, `consentRequests.ts`.
- The screens: `Views/Home/HomeNavigationToolbar.swift`, `Views/App Settings/DeleteAccountView.swift`, `Views/App Settings/UserProfileView.swift`, `Views/AccountCreation/SignInView.swift`, `Views/Family/FamilyDashboard.swift`, `Views/Family/FamilySettings.swift`, `Views/Family/FamilyChildPrivacyView.swift`.
- The promises: Privacy Policy sections 9, 11 and 12; `RETENTION_POLICY.md` rows 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 14, 15, 19, 21 and 23.
- The duties: `MANUAL_DUTIES.md` rows A1, B1, B2, D6 and F2.
