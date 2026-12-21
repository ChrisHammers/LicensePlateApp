# Manual duties — RoadTrip Royale

**What this is.** Every promise or safeguard that only stays true if a person does something
by hand. No code does these today. The owner asked for this list on 2026-11-19 so each one can
be changed or automated later ("like item 23").

**Status:** first version, 2026-11-19. Built from a sweep of `RETENTION_POLICY.md` (rows 1–23),
`SECURITY_PROGRAM.md`, `COPPA_COUNSEL_MEMO.md`, `COPPA_SRS_v3.md`, `COPPA_SRS_v4.md`,
`COPPA_SRS_AGEOUT.md`, the website's Privacy and Retention text, and the functions and app code.
The app has no real users yet, so most duties begin at launch. Not checked from here: any vendor
console value, and whether the website waitlist form is collecting today.

**How to keep it.**
- When a change, a policy row, a vendor choice or a decision leaves work on a person, add an entry
  here in the same session.
- When code takes a duty over, move its line to "Automated since" at the bottom with the date. Do
  not delete it.
- "Starts" says when the duty begins: **Now**, **Launch** (first real users), **Before submission**
  (once), or **On trigger**.

**Who.** The owner holds every duty below (he is the named security coordinator,
`SECURITY_PROGRAM.md` §1).

---

## Best to automate first

| What to build | Duties it removes or shrinks |
|---|---|
| An alert that emails the owner when a function logs an error (one log-based alert in Google Cloud, or a nightly digest email sent by the job itself) | D1–D6 |
| A support-request log (date received, date closed, kind) with a monthly reminder of what is due for deletion or an answer | A1, A2, B1–B3, B5 |
| An operator tool: given an account id, export the data, delete the account, or end consent, writing an audit line | B1, B2, B3 |
| A nightly check of vendor settings through their APIs (GA4 retention, Cloud Logging sinks, Resend domain status, App Check debug tokens) | C1, C2, C7, C8, C9 |
| A guard that refuses a production deploy when a dev-only knob is set or a required secret is empty | C10, F2 |
| A yearly reminder for the review | E1 |

---

## A. Things deleted by hand

### A1 — Support emails, 12 months after the request is closed
- **Do:** delete each email thread sent to the support address 12 months after its request was closed, from the inbox and from its deleted-items folder. Needs a way to know when a request was closed (a label or a log).
- **When:** a monthly sweep is enough.
- **Starts:** Launch (publicly promised once the website's item 23 is published).
- **Source:** `RETENTION_POLICY.md` row 23 ("Manual (owner's duty; no job)"); website Retention item 23; owner decision R10, 2026-11-19.
- **To automate:** a mailbox rule or script (Gmail API / Apps Script, or the mail host's retention rule) that deletes threads carrying a "closed" label older than 12 months; or move support to a helpdesk with a retention setting.

### A2 — Website waitlist sign-ups
- **Do:** delete the sign-up notification emails from the support inbox and its deleted-items folder after the launch announcement is sent, and in any case no later than 12 months after each sign-up. Delete at once when someone asks. Never forward or export them.
- **When:** once after the launch email; until then a monthly check for anything older than 12 months; on each request.
- **Starts:** whenever the waitlist form is live (not confirmed whether it is collecting today).
- **Source:** `RETENTION_POLICY.md` row 20 ("Manual (owner's duty; no job)"); website Retention item 20.
- **To automate:** store sign-ups in a small table with a created date and a scheduled purge (and send the launch email from it), so the inbox holds no copy.

### A3 — A waitlist sign-up that looks like a child's
- **Do:** if a sign-up appears to come from someone under 13, delete it.
- **When:** when reading each notification.
- **Starts:** whenever the waitlist form is live.
- **Source:** the form text ("If you are under 13, please ask a parent to sign up instead", website Retention item 20); the duty list the owner approved 2026-11-19.
- **To automate:** not fully (it is a judgment). The form could ask "Are you 13 or older?" and refuse a no.

---

## B. Requests that arrive outside the app

No tool exists for any of these today: the person answering works in the Firebase console. The
Privacy Policy (section 11) promises an account deletion asked for by email within 30 days of
confirming the request comes from the account's owner or the child's parent (owner, 2026-12-01).

### B1 — Account deletion asked for by email
- **Do:** check the sender's address matches the account's email, delete the account the same way the app does, confirm to the person, keep the request under A1.
- **When:** on each request. **Time limit (2026-12-01):** the Privacy Policy (section 11) now promises deletion within **30 days** of confirming that the request comes from the account's owner or the child's parent (owner: "Yes 30 days is fine.").
- **Starts:** Launch.
- **Source:** in-app Privacy Policy: "You can delete your account … or by emailing support@roadtriproyale.com from the email address on your account."
- **To automate:** the operator tool above; identity check stays with a person unless the request starts from a signed-in web page.
- **Warning (2026-12-03):** deleting only the Authentication user in the Firebase console is NOT "the same way the app does". The trigger that runs then (`functions/src/auth.ts:13-100`) only closes the user's families; invitations, transfer codes, join requests and the rest of the account's data stay, and the Privacy Policy, section 9, would not be true for that account. The deletion must run the server path the app uses (`deleteAccount`, or `requestChildDataDeletion` for a child; both end in `executeAccountDeletionForUser`). Until the operator tool exists, the way to run that path by hand for an email request is not written down. Found by the review of the section 9 text.
- **How (2026-12-03, evening):** the way is now written down: `OPERATOR_ACCOUNT_DELETION_BY_HAND.md` (repo root; owner: "create a standalone document on how to delete the user properly"). In short: the operator never deletes anything in the console. The person runs the app's own deletion, signed in, and the operator sends the steps; for a forgotten password the operator sends Firebase's password-reset e-mail to the account's own address first. This corrects the sentence above: the path can be run by hand only THROUGH the person. For someone who cannot use the app at all there is still no proper way (section 8 of that document): the operator tool is designed, not built, and waits for the owner's word.

### B2 — A parent's request to review, delete, or withdraw consent for a child
- **Do:** verify the person is the child's parent or guardian, then give them the child's information, delete it, or end consent, and confirm back. This covers a parent who has no app, a parent who is no longer a captain (owner decision E4a: handled by hand for now), and a parent who lost access to the email address used for consent (no written process; do not simply change the address — a new consent run is the safe answer).
- **When:** on each request, by email, phone or post. **Time limit (2026-12-01):** a deletion a parent asks for by email is done within **30 days** of confirming the request comes from the child's parent (Privacy Policy section 11).
- **Starts:** Launch.
- **Source:** in-app Privacy Policy §12 (wording of 2026-12-20): "At any time, a parent or guardian can ask us to show them the child's information or delete it, or can withdraw consent, by contacting Hammers Tech LLC, 59 Coventry Lane, Trumbull, CT 06611, 203-268-9171, support@roadtriproyale.com."
- **To automate:** the operator tool (the in-app flows already build the child's inventory, deletion and revocation; wrap them for an operator). Verifying the parent stays by hand.
- **How (2026-12-03, evening):** a parent who has the app and created the family (in this build that adult is also the one who gave the consent) deletes the child's data in the app; the steps and the reply text are in `OPERATOR_ACCOUNT_DELETION_BY_HAND.md` (Path 3, Reply 4). The other cases of this row: a parent without the app or without an account, or who did not create the family (when the creator will not or cannot do it), are section 8 of that document — no proper way yet. A parent who lost the consent e-mail address but can still sign in uses Path 3. Correction to the first sentence, same evening (reviewers): while the child is in the family the server accepts the creator or a captain, and this build cannot make a captain; after removal only the adult who gave the consent, from Family Settings of the same family.

### B3 — General privacy-rights requests (access, copy, correction, objection)
- **Do:** verify the requester, gather the data (there is no export for adult accounts), act, and reply inside the legal time limit for where they live.
- **When:** on each request.
- **Starts:** Launch.
- **Source:** in-app Privacy Policy §10: "To exercise any of these rights, use the in-app controls or contact us at support@roadtriproyale.com."
- **To automate:** a "Download my data" function for any account (the child inventory builder already lists every per-account location).

### B4 — Early or per-person removal from a vendor
- **Do:** when someone needs a crash report or a sent email removed before the vendor's own window ends, send the request to Firebase support (crash reports) or Resend support (sent emails).
- **When:** on each such request.
- **Starts:** Launch.
- **Source:** `RETENTION_POLICY.md` row 14 ("removing one person's reports takes a request to Firebase support") and row 19 ("early removal is by request to Resend support").
- **To automate:** no — neither vendor offers a per-person delete here. Crash reports carry no account id by design.

### B5 — Content, conduct and copyright reports
- **Do:** answer reports sent to the support address; remove an offending name or content by hand (there is no moderation tool).
- **When:** on each report.
- **Starts:** Launch.
- **Source:** in-app Terms: "To report content or conduct, or to submit a claim of copyright infringement … email support@roadtriproyale.com."
- **To automate:** mostly no (judgment). The request log above can track dates.

### B6 — An email to support from a child
- **Do:** answer once if an answer is needed, do not keep the child's address for anything else, and delete the thread.
- **When:** if it happens (the app gives child sessions no email link; a child could still write from a mail app).
- **Starts:** Launch.
- **Source:** `COPPA_SRS_v3.md` F-35 / M-11 (the respond-once rule for a child's direct contact). Low likelihood.
- **To automate:** no.

### B7 — An earlier version of the Privacy Policy or the Terms of Service, on request
- **Do:** keep each superseded version of both documents (app and website, three languages) so it can be sent when someone asks.
- **When:** at each policy change (save the old text); on each request.
- **Starts:** Launch.
- **Source:** in-app Privacy Policy (section 15) and Terms of Service (section 22): "Previous versions are available on request."
- **To automate:** archive each published version on the website with its date.

### B8 — A password reset asked for by email
- **Do:** send the reset e-mail from the Firebase console ("Authentication", "Users", the user's row, the menu with three dots, "Reset password"). Only when the request came from the account's own address; the reset e-mail then goes only to that address. A request from another address gets Reply 3 of `OPERATOR_ACCOUNT_DELETION_BY_HAND.md` and no reset.
- **When:** on each request.
- **Starts:** the first build that other people use (TestFlight testers outside the family, or launch).
- **Source:** the app has no "forgot password" link (searched 2026-12-04); `OPERATOR_ACCOUNT_DELETION_BY_HAND.md`, Path 2.
- **To automate:** the "forgot password" link in the app. Owner 2026-12-04: "Make forgot password an immediate post MVP fix." (`COPPA_SRS_v3.md`, L19). This duty ends when the link ships.

### B9 — Suspending or ending an account
- **Do:** before suspending or ending an account for a breach that is not serious, write to the account holder where the account has an email address (for a child, to the parent), say what the problem is, give a reasonable time to fix it, and record the date and the outcome. For a serious breach, act at once and record why.
- **When:** on each case.
- **Starts:** Launch.
- **Source:** in-app Terms, section 15: "For serious violations we may act immediately; otherwise we will give notice and a reasonable opportunity to fix the problem where practical."
- **To automate:** no (judgment). The server has no call that suspends or disables an account today.

---

## C. Settings that must stay where they are

No test can see these. If one changes, the policy text becomes untrue.

| ID | Keep | Where | Source | Starts | To automate |
|---|---|---|---|---|---|
| C1 | Analytics data retention at **2 months** | Google Analytics property (dev and production) | `RETENTION_POLICY.md` row 10; owner decision 2026-11-17 | Now | Nightly read of the setting through the Analytics Admin API; alert on a difference |
| C2 | Server-log retention at the **30-day default**, with no sinks or exports | Google Cloud Logging, each project | Row 21 | Now | Nightly list of log buckets and sinks; alert on any change |
| C3 | Database backups and point-in-time recovery **off** — or update the policy before turning either on | Firestore, production | Owner answer R11, 2026-11-19 | Now | Same nightly check |
| C4 | Email provider on a **Free, Pro or Scale** plan (30 days of sent mail, 7 days of backups) | Resend | Row 19 | Now | Yearly manual look |
| C5 | Website on **Vercel Hobby**, no log drain, no Observability Plus | Vercel | Row 22; owner answer R11 | Now | Yearly manual look |
| C6 | Personalised ads **off** in the console (a second lock; the app already requests non-personalised ads) | AdMob | `COPPA_SRS_v3.md` §7.1, N2 (kept on the counsel list) | Before submission | Manual |
| C7 | App Attest registered for the production app; **no debug tokens** in the production project | Firebase App Check | Every callable enforces App Check (`callableOptions.ts`); `SECURITY_PROGRAM.md` §4 step 3 | Before submission | Script that lists debug tokens through the App Check API and fails if production has any |
| C8 | No export of analytics or crash data to BigQuery or anywhere else | Firebase / Google Cloud | Rows 10 and 14 name only Google's own windows (inferred duty) | Now | Nightly check of linked exports |
| C9 | Email sending keeps working: the API key and sender address set as secrets, and the sending domain's DNS records (SPF / DKIM) in place so the domain shows as verified | Resend, DNS, Secret Manager | `COPPA_SRS_v3.md` §7.1 ("Resend key + sender + domain verification"); the upkeep itself is not written anywhere | Before submission, then on any DNS change | Nightly call to Resend's domains API; alert unless verified |
| C10 | **Dev-only knobs never set in production:** `CONSENT_PLUS_NOTICE_DELAY_MINUTES`, `REVOKED_CHILD_RETENTION_DAYS`, `INACTIVE_ACCOUNT_RETENTION_DAYS`, `LOCATION_PAYLOAD_RETENTION_DAYS`; `WELCOME_EMAIL_ENV_LABEL` empty | The production functions environment file | Code comments ("Production must never set this"); the values are read with no project guard | Before every production deploy | Make each knob ignore its value on the production project, pinned by a test; or a pre-deploy script that refuses |
| C11 | The app **not offered in the EU / EEA** | App Store Connect, availability | `SECURITY_PROGRAM.md` §7 (accepted risk D-23: no consent flow for EEA ads, so no EU/EEA distribution) | Before submission | Manual |
| C12 | The Google Cloud **billing account open**: a valid payment method, and Google's billing notices (payment failed, account closed) arriving at support@roadtriproyale.com. One account serves dev and production. If it closes, every server function on both projects stops: deleting an account in the app fails ("The server encountered an error", then "You are currently offline"), no consent e-mail is sent and no nightly clean-up job runs. After it is opened again the functions answer and refuse by turns for about 40 minutes while the scheduled runs that queued up are delivered; no redeploy is needed (seen once) | Google Cloud Billing (the owner's console) | Outage 2026-12-08 16:21 EST to 2026-12-10 14:05 EST, why the account closed is not known to the program; owner's yes 2026-12-10; `.claude/WORKLOG.md` of that day | Now | A daily read of the billing account's `open` flag through the Cloud Billing API; e-mail to the same address when it is false |

Also unresolved, not a duty yet: Google Cloud's `_Required` log bucket keeps audit logs 400 days;
whether it holds anything that identifies a user has not been checked (`COPPA_SRS_v3.md` §9).

---

## D. Things only a person reads

The code finds these problems and writes a log line. Nothing tells anyone. Until an alert exists,
somebody has to open the logs. Server logs are kept 30 days (C2), so a weekly read is the minimum.

### D1 — The nightly consent-record check
- **Do:** read the log of `reconcileParentalConsentRecords` after its midnight-Pacific run. For each account it lists, find the cause and fix it by hand (approve the child again, end the membership, or delete). The job only detects.
- **Look for:** `FR-64 reconcile FINDINGS`.
- **Starts:** Now on dev; required from Launch.
- **Open today on dev:** one child consented before slice 2 is flagged every night until approved again or removed from the family (first seen 2026-11-19).
- **Source:** `functions/src/retention.ts`; `SECURITY_PROGRAM.md` §4 step 1 and §7.2 ("Cloud Logging alert … not confirmed configured").
- **To automate:** a log-based alert with an email channel; later, enforcement that acts on findings (FR-104).

### D2 — A follow-up consent notice that was never sent
- **Do:** when the second notice to a parent is abandoned (24 failed tries), either get the notice to the parent another way or end that child's consent. Record what was done.
- **Look for:** `consent plus notice ABANDONED` (also listed by D1 under `plusNoticeAbandoned`).
- **Starts:** Launch.
- **Source:** `functions/src/consentRequests.ts`.
- **To automate:** alert; an operator re-send; or end consent automatically on abandonment.

### D3 — A first consent email that failed to send
- **Do:** the failure is final for that request and the family is not told. Tell the captain to approve again, or fix the email problem.
- **Look for:** `consent email send failed for`, `consent email refused for`.
- **Starts:** Launch.
- **Source:** `functions/src/consentRequests.ts` (the request is marked failed; nothing re-queues it).
- **To automate:** a scheduled retry while the request is still open, and a message to the captain's app.

### D4 — Errors nothing retries
- **Do:** repair by hand when one of these appears: a child left on a live trip roster after leaving the family (`FR-69(b): live-trip roster sweep after … failed`), a guardianship record that was not ended (`FR-62: ending guardianship record failed`), a revoked child's push token not removed (`FR-73: deleting revoked child's push token failed`).
- **Starts:** Launch.
- **Source:** `functions/src/family.ts`, `consentRequests.ts`, `childConsent.ts` (each is logged as non-fatal).
- **To automate:** one alert on function errors; better, add each case to the nightly check so it is found from stored state, not from a log line.

### D5 — The nightly clean-up jobs
- **Do:** check that the retention jobs ran and finished. Watch for runs cut short (`truncated: true`) and for accounts with no last-login date, which the 36-month clean-up never deletes.
- **When:** monthly.
- **Starts:** Launch.
- **Source:** `functions/src/retention.ts`, `inactiveAccountRetention.ts`, `revokedChildRetention.ts`, `locationPayloadAging.ts`.
- **To automate:** each job warns when it truncates or skips; the nightly check lists accounts with no last-login date.

### D6 — Purchases record not deleted with an account
- **Do:** until the production RevenueCat key exists (F2), every account deletion skips the purchases provider; those customer records have to be deleted in the RevenueCat dashboard. After the key exists, a deletion that fails on RevenueCat leaves the sign-in in place until the user tries again — nobody is told.
- **Look for:** `FR-78 RevenueCat deletion skipped`, and the audit field `revenueCatDeletionOutcome: skipped_no_key`.
- **Starts:** Launch, only if the key is still missing (so far this has only happened on dev).
- **Source:** `functions/src/accountDeletion.ts`; `RETENTION_POLICY.md` row 9.
- **To automate:** provision the key (F2); a scheduled retry for skipped or failed deletions.

### D7 — A consent that went through without the Founder decision
- **Do:** (0) First mend `app_config/founder_program`; while it cannot be read, every new child consent adds a mark. (1) In the Firestore console open the collection `founder_consent_failures`: every document in it is a consent still to fix, whether or not it carries `founderAlertSentAtMillis`. The document id is the consent request id. (2) Find the child: in `audit_logs` use the Query builder with two conditions, `eventType == "AUDIT_PARENTAL_CONSENT_GRANTED"` and `metadata.consentRequestId ==` that document id. The row's `subjectId` is the child's account id. (3) Check that the programme was running at the consent's time (`founderDecisionFailedAtMillis`, a number of milliseconds; `new Date(<number>).toString()` in a browser console shows the date). It was running unless the record has `enabled = false`, or an `endsAt` at or before that time; no record, or no `enabled` field, counts as running. (4) If it was running and the child does not have it yet, add `founder` to the array `entitlementTags` in `users/<child id>`; leave the other tags as they are. On production this is a production write: the owner does it, or says yes in chat. (5) Delete the document in `founder_consent_failures`; deleting it is the mark of the fix.
- **Told by:** the nightly e-mail to support@roadtriproyale.com, subject "consents that went through without the Founder decision". It holds counts only and names each case once.
- **Look for:** the collection `founder_consent_failures`; the log text `L96 founder at consent`.
- **When:** at each such e-mail; and once a month check that the collection is empty, because after its one e-mail a mark is not mentioned again. **[2026-12-17: the nightly job now deletes a mark 365 days after its consent, fixed or not (at most 200 a night; committed `9a243ed2` and on dev since 2026-12-17 01:55 EST; Founder for children itself is `f60962a0`). So fix each case within the year: after that an empty collection no longer proves that every child was fixed.]**
- **Starts:** when the change is on a project (dev first; production with the first production deploy).
- **Know:** this can hardly happen. A missing record or an end date the server cannot read is NOT a failure: it counts as "running, no end date" and the child gets Founder, with no mark and no e-mail. After every edit of `app_config/founder_program` check that `enabled` is a true/false value and `endsAt` is a timestamp (F15).
- **Source:** `functions/src/founderAtConsentFailures.ts`, `consentRequests.ts` (`commitGuardianConfirmation`), `retention.ts` (`finishInterruptedClosings`); SRS L96. Added 2026-12-16 (about 23:35 EST), with the change still uncommitted.
- **To automate:** a tool that lists the marks and fixes them. (The job that deletes old marks is built, 2026-12-17: owner, "Yes add the 12 month check to the nightly job.")

---

## E. Reviews, on a date or on a trigger

| ID | Do | When | Source | To automate |
|---|---|---|---|---|
| E1 | Review the security program and the retention policy together, and record the review | Every 12 months (program approved 2026-11-17, so by 2027-11-17). There is no reminder today | `SECURITY_PROGRAM.md` §6; `RETENTION_POLICY.md` §3 | A calendar entry now; later a scheduled reminder |
| E2 | The same review, off-cycle | A new place child data is stored; a new vendor or a vendor changing how it handles data; a change to the consent method; a material change to who can access what; a retention time limit changes; a new type of information is kept (a retention row is added) | `SECURITY_PROGRAM.md` §6; `RETENTION_POLICY.md` §3; the website Retention page ("How we review this policy") | A test that fails when a new SDK or vendor domain appears without a matching policy row |
| E3 | Re-check the vendors' published windows the policy quotes (Google crash data 90 days, Cloud Logging 30 days, Resend 30 + 7 days, Vercel 1 hour) | At E1, and when a vendor announces a change | Rows 14, 19, 21, 22 | No |
| E4 | Decide whether a change is "material"; if so, tell users before it takes effect and change the "Last updated" date | Every change to the Privacy Policy or Terms | In-app Privacy Policy ("we will notify you through the app or by other reasonable means before they take effect") | An in-app "policy updated" notice keyed to a policy version |
| E5 | Before offering any option now marked "Not available yet" to children: update the policy and the consent cards, then ask a captain parent first **[2026-12-18: the approval step no longer shows these options (`ConsentScopeCardPolicy.showsFrozenScopesAtApproval` is false, commit `ca325612`); turn that back on as part of this duty.]** | If such an option is ever switched on | In-app Privacy Policy §12; `functions/src/childAccountCore.ts` (frozen scopes) | The re-consent flow (FR-104) |
| E6 | Keep the in-app policy, the website policy and `RETENTION_POLICY.md` saying the same thing in English, Spanish and French, and keep this file in step | Every policy change | `RETENTION_POLICY.md` status line; NP-2 / NP-3 | Extend `retentionPolicyParity.test.ts`: every row marked Manual or Vendor must have an entry here |
| E7 | Re-review the consent method with counsel before a child can be seen outside the family or be contacted | Before designing any such feature | `COPPA_COUNSEL_MEMO.md` | No |
| E8 | Keep the security-coordinator role named; hand it over if the people change; limit who can open the support inbox and the vendor consoles, and change the keys when someone or some device leaves | When people or devices change | `SECURITY_PROGRAM.md` §1; access control for the inbox is not written anywhere | Yearly list of who has access to the production project |
| E9 | A child who turns 13: handle by hand if a family asks, until the age-out feature is built (until then the child simply stays protected) | On request | `COPPA_SRS_AGEOUT.md` (Phase 2); `COPPA_SRS_v3.md` §7.1 | Build F-71 to F-74 |
| E10 | Before ticking any country other than the United States, Canada and Mexico in App Store Connect: ask the lawyer first, and check for that country the age line, the form of a parent's consent, a local representative, the policy texts in three languages, and the consent screen for ads and analytics. For the EU/EEA the accepted risk D-23 ends, and the consent screen ships in the same release | Before any new country (owner 2026-12-05: "what do I have to do to support othe countries child laws?") | `COPPA_SRS_v3.md` L46; `.claude/studies/2026-12-05-round28/study-visitorsAndOtherCountries.md` | No; a decision |

Wording changes to the consent text and the consent emails are **not** on this list: tests fail
unless the text version is bumped in the same commit.

---

## F. Once, before the first submission or the first production deploy

| ID | Do | Source |
|---|---|---|
| F1 | A deeper counsel review, or a safe-harbour programme. Reminder owed to the owner before submission; counsel has given a quick review only | Owner request 2026-11-17; `SECURITY_PROGRAM.md` §7.2 |
| F2 | Create the RevenueCat secret key on the production project, declare it on the deletion functions, and confirm with a test deletion. Until then row 9 of the policy is not true in production **[2026-11-21, owner: AFTER RELEASE. Read the same day: the app carries no RevenueCat app key, so nothing is sent to RevenueCat and there is no record to delete. CONDITION: the day the app key (`RevenueCatAPIKey`) is added to the build, this secret goes in with it, in the same change — otherwise row 9 becomes untrue.]** **[2026-12-05: two conditions added. (1) Before the RevenueCat APP key goes into a build, guests must be blocked from buying (owner: "We should not be allowing any guest to buy stuff."; `COPPA_SRS_v3.md` L35; not built). (2) "The deletion functions" are eight places, not two: `accountDeletion.ts:472` (`deleteAccount`), `familyChildStatus.ts:110` (`requestChildDataDeletion`), `consentRequests.ts:1651`, `family.ts:633` and `:1363`, `retention.ts:119`, `:150` and `:181`. Declare the secret on every function that reaches them (L36).]** | `functions/src/accountDeletion.ts`; `RETENTION_POLICY.md` row 9 |
| F3 | Production project set-up: the token-creator role for the functions service account; the Resend key, sender and domain; indexes deployed before functions and rules; the owner's approval of the deploy **[2026-12-03, 21:48 EST: the token-creator role is GRANTED on production (`roles/iam.serviceAccountTokenCreator` for `roadtrip-royale-b694d@appspot.gserviceaccount.com`, for the whole project, the same as dev), by Claude on the owner's word ("please implement"), read back: one entry added, nothing removed. What it is, how to check and how to undo: `OPERATOR_TOKEN_CREATOR_ROLE.md`. Still to prove: one device move on the TestFlight build (journeys J9-1). The rest of this row is open.]** | `COPPA_SRS_v3.md` §7.1 ("Console / account work only the owner can do") |
| F4 | Accept Google's data-processing terms for production; save RevenueCat's and Resend's terms; cite them in the security program | `SECURITY_PROGRAM.md` §7.2 ("Vendor data-handling terms not collected") |
| F5 | Set up the alert in D1, or decide to read the log daily **[2026-12-05: the owner asked to be e-mailed when a deletion fails ("I am just saying email me that its failing, so we have action"). This alert is the way that needs no code: one log-based alert per project (dev and production) with an e-mail notification channel; the address then lives in Google Cloud, not in the repository. Filter it on fixed texts, or it is noisy: "Unhandled error" (a function threw), "finished with status" (a time-out or a crash, written by the platform), "FR-64 reconcile FINDINGS" (the nightly consent check). On dev expect one hit every night from the known child of D1.]** **[2026-12-05 (afternoon): the owner named the address: "Use my support@roadtriproyale.com that we use else where. That is the main email." The alert of this duty goes there. Planned and NOT built (SRS L27 (b)): a nightly job that reads a "closing started" mark, finishes the work, and sends an e-mail to that address after the third failed night. When that job exists this duty shrinks to: check that the e-mail arrives once on dev.]** **[2026-12-05 (about 17:40 EST): the nightly job and its e-mail are BUILT (after the FIRST failed night, counts only, to support@roadtriproyale.com) and HELD: not on dev, not committed, one problem open with the owner (`COPPA_SRS_v3.md` L27, P1). When it is on dev, a row "what to do when the alert e-mail arrives" is added to this file.]** | `SECURITY_PROGRAM.md` §7.2 |
| F6 | Read every crash-reporting call site once for identifying text | `SECURITY_PROGRAM.md` §7.2 ("not line-by-line audited") |
| F7 | A TestFlight build with one full consent run. The App Attest path that every real user takes has never been exercised | `SECURITY_PROGRAM.md` §7.2 |
| F8 | App Store Connect: privacy-policy link, privacy answers from `.claude/board/f37-mapping-table.txt`, age rating, not the Kids Category. The "used to track you" answer is No on the app's present set-up, and is on the counsel list (N2) | `COPPA_SRS_v3.md` FR-81 and §7.1 |
| F9 | A native speaker reads the Spanish and French policy, consent and email text | `COPPA_SRS_v3.md` FR-65 and §7.1 |
| F10 | Publish the website policy only when the app build it describes has shipped. Pushing the website branch publishes it **[2026-12-04: six commits wait on the local branch `coppa/policy-documents` of the website repository (`/Users/christopherhammers/Documents/GitHub/RoadTripRoyaleWebsite`; the branch is checked out in a second folder, `.claude/worktrees/website-coppa` of the app repository). The owner's checkout is on `main`, which is why it shows nothing to push. To publish: in his checkout `git merge coppa/policy-documents`, then `git push`. The branch changes only `messages/en.json`, `messages/es-419.json` and `messages/fr-CA.json`; `main` has one commit the branch lacks (`Footer.tsx`), so the two cannot conflict. Part of the release order, G6.]** **[2026-12-04, morning — owner: "Keep it. Merge to main." Done: the branch is merged into the local `main` of his checkout (merge commit `93233f2`, his own author identity, no attribution line; the working folder was clean before). `main` is 7 commits ahead of `origin/main`. NOT pushed. From now on every `git push` of `main` publishes these texts, also a push made for another reason. Until the push, undo with `git reset --hard origin/main` in his checkout; the six commits stay on the branch.]** **[2026-12-05 — owner: "Website was pushed." His `main` was pushed at 08:59 EST up to `93233f2`, so the policy texts of 2026-12-03 are published. NEW AND NOT PUBLISHED: one commit, `d27793f`, on the local branch `coppa/guest-texts` (base `93233f2`; checked out in `.claude/worktrees/website-coppa` of the app repository). It holds the guest texts that the app got in commit `c6a8f659` (Terms section 4, Privacy sections 2 and 9, Retention row 11, five marketing sentences, and the three page dates, December 5, 2026), in three languages. To publish: in his checkout `git merge coppa/guest-texts`, then `git push`. Publish it together with the app build that carries `c6a8f659`: until then the published website and the app disagree on those sentences and dates.]** | `COPPA_SRS_v3.md` NP-2 / NP-3; reading page approved 2026-11-19 |
| F11 | Put the yearly review (E1) in a calendar | `COPPA_SRS_v3.md` §7.1 |
| F12 | Clear test children and families out of the dev project, or accept the standing finding in D1, so a clean nightly log means something | Handoff note 2026-11-19 |
| F13 | Set the three version labels once to the release text: `CONSENT_TEXT_VERSION`, `CONSENT_POLICY_VERSIONS.privacyPolicy` and `CONSENT_NOTICE_TEXT_VERSION` (`functions/src/childAccountCore.ts`), plus the Swift `ConsentScopeCatalog.consentTextVersion`, both `consentScopeCatalog.v1.json` fixtures and every test pin of them. Pre-release wording edits (2026-11-24, 2026-12-01) kept the old labels, so today's labels do not name today's text **[2026-12-11: one more pre-release edit kept the label: the consent request e-mail gained its Privacy Policy line (SRS C14); `CONSENT_NOTICE_TEXT_HASH` moved, `CONSENT_NOTICE_TEXT_VERSION` did not.]** **[2026-12-18: the approval step's layout changed under the same `CONSENT_TEXT_VERSION` label: the four "Not available yet" cards are hidden there (commit `ca325612`); no string and no hash changed. If the intro line or the acknowledgement is reworded, `CONSENT_TEXT_HASH` moves, still with no new label.]** **[2026-12-20: one more pre-release edit kept every label: the Privacy Policy (section 12 and other sections), the consent cards and the consent e-mail and page texts changed with the policy wording of that day; `CONSENT_TEXT_HASH` and `CONSENT_NOTICE_TEXT_HASH` moved, no label did. The same edit changed the Terms of Service (sections 2, 4 and 15, its French name in the title and in section 1, and its date) and kept `CONSENT_POLICY_VERSIONS.termsOfService` ("2026-08-09.c54758ed"); set that label here too, with its pin in `functions/src/childAccountCore.test.ts`.]** **[2026-12-20 (evening): DONE, AND THE DUTY CHANGED on the owner's word ("it should always be by date"; "we should be updating it every time the text changes"): commit `ebab1c71` sets all five labels (`CONSENT_TEXT_VERSION`, `AFFIRMATION_VERSION`, `CONSENT_NOTICE_TEXT_VERSION`, `CONSENT_POLICY_VERSIONS.privacyPolicy` and `.termsOfService`), the Swift constant and both fixtures to `2026-12-20`. WHAT IS LEFT BY HAND, at every later change of a consent or policy text: set the label of that text to that day's date in the same commit (with the Swift constant and both fixtures when it is the consent card text), and ship the app build and the functions deploy together. The lock tests stop a text change from going unnoticed; they do not check the date. **[2026-12-20 (later): now they do. `e3ff7497`: `consentLabelDateGuard.test.ts` stays red while a label is older than the last change of its text, and `policyTextLock.test.ts` locks the sentences of the Privacy Policy and the Terms. Still by hand: running the server tests after an app text change (a text edited and checked only in Xcode turns nothing red), and the website's copy.]**]** | Owner, 2026-12-01: nothing is released, keep the version and change the date; replaced 2026-12-20: the label is the date of the text |
| F15 | Founder program end date. Before the first production user, seed `app_config/founder_program` in production with `enabled: true` and `endsAt: 2027-08-01T09:59:59Z` (the end of July 31, 2027 in Hawaii, so it is still July 31 everywhere in the US and Canada when it ends). Dev was set to this value on 2026-12-03. To end or extend the program later, edit that one field in the Firebase console; no app release and no Remote Config change is needed, because only the server reads it (`functions/src/founderEntitlement.ts`). The Remote Config key `founder_program_enabled` only shows or hides the founder lines in onboarding: turn it off when the program ends | Owner, 2026-12-03: "we should change that date to July 31 2027 in the database then. And move that to production pre-release." |
| F16 | Keep the Remote Config value `quick_solo_first_session_enabled` OFF (its default) on dev and on production. With it on, an account that comes back after a reinstall plays from the quick-start screen with no age question (`COPPA_SRS_v3.md` L40). Turn it on only after a rule asks the question whenever no answer is stored. J12-1 of the test journeys checks that it is off **[2026-12-05 (afternoon): the owner wants the cause fixed before MVP ("both onboarding needs to function the same"); the choices are in SRS L40. Until that is built this duty stands unchanged.]** **[2026-12-05 (about 14:55 EST): the owner chose option A — "Do A.  I want both onboarding paths to operate the same, just one is minimal." The quick-start screen will ask the age itself. This duty stands until that is built and has passed on a phone.]** **[2026-12-05 (about 17:40 EST): BUILT, in the owner’s working tree, not committed. The quick-start screen now asks the age before any of its buttons acts (`COPPA_SRS_v3.md` L40). This duty stands until the owner has passed checks QS1 to QS9 of the test journeys on a phone and says the value may be turned on.]** **[2026-12-11 (about 15:30 EST): THE OWNER'S PHONE CHECKS ARE DONE AND THE CHANGE IS COMMITTED (`7944d5a4`, not pushed). The quick-start screen asks the age, so the age reason for this duty is met. He has not said that the value may be turned on: it stays OFF until he does.]** | Read from code 2026-12-05; owner the same day: "I think all reinstalls should ask age" |
| F17 | In App Store Connect (Pricing and Availability), offer the app only in the United States, Canada and Mexico, and check the list again before each release. After the owner's word of 2026-12-05 the Privacy Policy names rights for those places only (`COPPA_SRS_v3.md` L46); in any other country that country's law would still apply, whatever the policy says. Canada has an open point of its own: Quebec asks for a parent's consent under 14 (`COPPA_SRS_v3.md` L45) **[2026-12-05 (about 15:25 EST): the owner — "F17: Yes, I will add to those countries only to begin (add to the pre-release list)." This section F is that list in this file. He also asked whether a visitor from Europe can download the app and what other countries' child laws would need; that is being read, and no country is added before he has the answers. His own checklist `TESTFLIGHT_PRODUCTION_CHECKLIST.md` (line 91) says "exclude EU/EEA", a different list; it is his file and was not changed.]** **[2026-12-10 (about 15:50 EST): the owner — "Make sure that we have marking the app only for North America and Mexico as a todo before testflight/release. I don't want to deal with European laws yet." It is this row: the United States, Canada and Mexico only. Do it before the first TestFlight build goes to testers, and check it again before the release. Not checked: whether the store's country list also limits who can be a TestFlight tester. His checklist line 91 still says "exclude EU/EEA", which would leave every other country in; told to him the same day.]** | Owner 2026-12-05: "Policy 10 shouldn't name any other country than US, Mexico and Canada." |
| F18 | App Store Connect: declare the EU "trader status" when it asks, at the first app submission. Apple asks every developer, also one that does not offer the app in the EU ("Even if you don't distribute apps in the EU, you'll still need to declare a trader status"). Apple's page says a developer who distributes only outside the EU is not acting as a trader on the App Store; the assessment is the owner's, with the lawyer if unsure | Apple, App Store Connect Help, "Manage European Union Digital Services Act trader requirements" (read 2026-12-05); found by the check of the study of 2026-12-05 |
| F19 | App Store Connect, the age-rating questions: answer the two new ones, "Shared Location" (sharing a real-world location with another person or group) and "Dating and Relationships". In App Store Connect since 2026-11-16; every app must have them by 2027-01-12. NOT CHECKED in the code yet: whether another player can see a player's location (leads: `firestore.rules:556`, location inside gameplay data). Do not answer "Shared Location" before that is checked **[2026-12-05 (about 17:40 EST): CHECKED IN THE CODE (read, not run on a phone; `.claude/studies/2026-12-05-round29/study-sharedLocation.md`). Another person can see a location in one case: a find can carry where the finder was, rounded to about 110 m, with the time; every member of the same trip sees it as a pin with the finder’s name or avatar and the date. Past and coarse, not live. Sent only while "Save location when marking plates" is on (default ON). A child account never sends it. No live position and no route leaves the phone. The answer to Apple’s question is the owner’s; by Apple’s wording ("sharing a real-world location with another person or group") this reads as yes while that setting exists and is on by default. Not checked: who can become a trip member; what the privacy texts say about it.]** | Apple developer news of 2026-11-02 (read 2026-12-05); `COPPA_SRS_v3.md` L47 |
| F20 | App Store Connect: upload the store images and paste the listing text in three languages from `AppStore/LISTING.md` (made 2026-12-12). Before that, settle the five points at the end of that file; the Spanish iPhone images 1 and 3 and the Spanish search image need a new capture once the cut-off "Terminar" button is fixed. **[2026-12-19 (about 10:44 EST): done. The button says FIN; iPhone images 1 and 3 in three languages, Spanish and French image 2, all iPad images and the three search images were captured again (`9290785c`). The listing now ends with seven points; point 1 is closed, points 6 and 7 are new.]** The review contact and the two demo accounts are typed by hand **[2026-12-19 (about 11:08 EST), his answers: point 2, capture image 4 again after he changes the rank progression; point 3, he takes the chance of a first rejection; point 4, a website change after MVP (SRS L120); point 5, kept on purpose. Points 6 and 7 were settled earlier the same day. Only point 2 is left.]** **[2026-12-19 (about 11:25 EST): new store art on his word (no mascots, a family in the car, larger screens; `AppStore/LISTING.md` point 8). It waits for his rank progression change and is done in the same sitting as point 2.]** | Owner request 2026-12-12; `AppStore/LISTING.md` |
| F21 | Publish the three welcome pages of the website (`/welcome-email`, `/es-419/welcome-email`, `/fr-CA/welcome-email`; website branch `welcome-email-page`, not pushed) before the welcome e-mail with the language buttons is deployed to production (`onUserProfileSendWelcomeEmail`). Until the pages are live, the three buttons in every welcome e-mail open a page-not-found. The owner pushes the website branch; then the deploy. The three addresses are final and must keep working for as long as old e-mails exist: never rename or remove them. To automate later: a check in the deploy step that fetches the three addresses and stops when one does not answer 200. | Owner 2026-12-12 ("the webpage address would be final, call it welcome-email or something"); `COPPA_SRS_v3.md` L59 |
| F22 | Publish the website's start-trip page and Apple's app-link file (website branch `start-trip-link`: `/start-trip`, `/es-419/start-trip`, `/fr-CA/start-trip`, `/.well-known/apple-app-site-association`) BEFORE the welcome e-mail with the trip button is deployed to production. Each welcome e-mail is sent once: an e-mail sent before the page is live carries a button that opens a page-not-found, and nobody gets a second one. After the push, check three things: (1) `https://roadtriproyale.com/.well-known/apple-app-site-association` answers 200, `application/json`, with no redirect; (2) Apple's own copy, `https://app-site-association.cdn-apple.com/a/v1/roadtriproyale.com`, shows the same three paths (the site sits behind Cloudflare; if Apple's copy is missing or wrong, add a Cloudflare rule that skips bot and security challenges for that one path); (3) the bare domain `roadtriproyale.com` serves the site itself and does not redirect to `www`. Learned 2026-12-13: Apple's server REMEMBERS A MISS FOR ONE HOUR and a good file for six hours. An app with the Associated Domains entry that is installed anywhere (a phone, a simulator, a test run) before the file is live makes Apple look, find nothing, and answer "not found" to every phone for the next hour; the link then opens the web page instead of the app until the app is installed again after that hour. So: file live first, then the first install; and a change to the file (a new address for another e-mail) reaches phones only after up to six hours plus a new install or update. Check Apple's copy the way a phone asks for it: `curl -sI -H 'Accept-Encoding: gzip, deflate, br' https://app-site-association.cdn-apple.com/a/v1/roadtriproyale.com` (without that header Apple can show a different, fresher answer). The three addresses are final: never rename or remove them. To automate later: the same fetch check in the deploy step as F21. | Owner 2026-12-13 ("Yes I would prefer to support a web page link as well. So we could do it from all emails."); `COPPA_SRS_v3.md` L73 |
| F23 | The app now carries an Associated Domains entry (`applinks:roadtriproyale.com`). At the first signed build after this change (device, TestFlight, App Store) Xcode must be allowed to add the Associated Domains capability to the app id `com.HammersTech.LicensePlateApp` and renew the profiles (signing is automatic; it needs the owner's Apple developer account). On each test phone: install or update the app AFTER the app-link file is live (the phone asks Apple for the file when the app is installed or updated), otherwise the web address opens the page instead of the app. | `COPPA_SRS_v3.md` L73 |
| F24 | Resend dashboard, the sending domain: click tracking must stay OFF. With it on, Resend replaces every link in an e-mail with its own tracking address, and the phone then opens the browser instead of handing the start-trip address to the app. The code sends no tracking option and cannot switch the dashboard setting. Check it on dev's and on production's sending domain. | Found 2026-12-13 while building L73 (read in `functions/src/utils/email.ts`: no tracking field is sent) |
| F26 | The order for the creation-date rule (SRS L104). The Firestore rule that refuses a changed `users/{uid}.createdAt` must reach a project only AFTER every phone that uses that project runs a build with the app part of L104. DEV: the new build on the owner's iPhone, his wife's iPhone and the tablet (and the scratch simulator) first; then `firebase deploy --only firestore:rules` from the owner's checkout, on his word; until then deploy functions BY NAME only, because a full dev deploy carries the rules; after the deploy read the live rules back once and write the commit into the WORKLOG (a later rules deploy from an older worktree would take the rule away without a sign). PRODUCTION: the first TestFlight build must be cut from the commit with the app part, or later, before the production rules go out (`TESTFLIGHT_PRODUCTION_CHECKLIST.md` 3B.5). Why: an older build still sends the date in every profile save, and the rule then refuses the WHOLE save when the value differs (a moved child's phone; about half of the rows built from the server). Starts when L104 is committed; added 2026-12-17 (about 11:36 EST), before the commit | SRS L104; `firestore.rules` `userDocCreatedAtIsWriteOnce`; `.claude/studies/2026-12-17/creation-date-write-once-design.json` **STATE 2026-12-17 (about 15:05 EST): DEV DONE on the owner's word ("please deploy so it works"): the rule went to dev at 14:56 EST, before the three devices had the new build; the live rules were read back equal to `fa25642b`. Checked on the scratch simulator: an older build keeps saving (it sends the same date again); only a save that would change a date is refused. Full dev deploys are allowed again. PRODUCTION STILL OPEN: the first archive from `4efdc39e` or later before the production rules (his checklist 3B.5 has the line).** |
| F27 | The sign-up date (SRS L109). The server sets `users/{uid}.signedUpAt` once; the rules keep every app from setting it. PRODUCTION: nothing by hand beyond the normal first deploy, but the rules and the functions must go out in the SAME sitting, rules first (`TESTFLIGHT_PRODUCTION_CHECKLIST.md` 3B.5 steps 2 and 3): with the functions live and the old rules, an app could write the field itself. After the deploy: sign up one account and read `signedUpAt` on its record once. DEV: done 2026-12-18 (below). Known and accepted: an account that existed before the deploy gets the date of its next online app start, not its real sign-up day (dev only; production has no accounts). A later rules deploy from a work tree older than `6d294bc1` would take the field out of the protected lists without a sign: after any rules deploy read the live rules back | SRS L109; `functions/src/signUpDate.ts`; `firestore.rules` (the two server-controlled lists). **STATE 2026-12-18 (about 08:08 EST): committed `6d294bc1`; dev has the rules and the two functions from the owner's checkout at `7214c9e0` (08:03 EST), live rules read back equal to his file. PRODUCTION OPEN.** |
| F28 | The home state or province (SRS L110, commit `0770e90c`). The app now asks every player for a home country and state or province and saves the state or province on the player's profile record. BY HAND before submission: (1) the App Privacy answers in App Store Connect: my reading is "Coarse Location", purpose "App Functionality", linked to the user; not certain, the owner decides; (2) the same in the app's privacy file (`PrivacyInfo.xcprivacy`), which I change on his word; (3) the App Review note already says "an adult age and a home country and state or province" (`AppStore/LISTING.md`). | SRS L110; `.claude/board/f37-mapping-table.txt`. **STATE 2026-12-19 (about 18:33 EST): app change committed; the three by-hand points OPEN.** **2026-12-20 (about 08:49 EST): CORRECTION of points (1) and (2): the app's privacy file ALREADY declares Coarse Location (linked, not for tracking) for analytics and advertising (`PrivacyInfo.xcprivacy`, since `aa8233c2`). Apple defines Coarse Location as the location of a user or device at lower resolution than three decimal places; a home state is that. So no new entry: ONE more purpose under Coarse Location, "App Functionality", in App Store Connect (by hand) and in the privacy file (one line, on the owner's yes). The owner asked what the question meant; explained in chat; waits for his yes.** **2026-12-20 (about 09:41 EST): THE OWNER SAID YES ("1. Yes to the privacy line."). The privacy file line is DONE, commit `d9c9ae80`. STILL BY HAND: in App Store Connect, App Privacy, under Coarse Location, tick the purpose "App Functionality" as well (the tick list in `.claude/board/f37-mapping-table.txt` shows it).** |
| F29 | Apple's age answer (SRS L47). BY HAND, BEFORE Apple's change reaches the owner's tree: at developer.apple.com, Certificates, Identifiers & Profiles, Identifiers, the app's App ID, Edit, tick "Declared Age Range", Save. The entitlement `com.apple.developer.declared-age-range` is put into the entitlements file by the change itself; do not add the capability in Xcode as well. Without the capability a phone build probably fails to sign (inference; simulator builds and unit tests are not affected). AFTER it: one test on a real iPhone with iOS 26.2 or later and an Xcode build: Developer Mode on, Settings, Developer, Sandbox Apple Account, Age Assurance. | SRS L47; Apple: "Declared Age Range entitlement", "Testing age assurance in sandbox". **STATE 2026-12-19 (about 19:25 EST): capability OPEN; Apple's change is built and HELD as the patch `.claude/patches/l47-apple-age-check.patch`; it goes into his tree when he says the capability is on.** **2026-12-20 (about 08:49 EST): the capability is ON (owner: "1. Done"). Apple's change is in his tree, commit `59fcf3af`, after a clean run of the whole unit target. OPEN: the test on a real iPhone; a signing fault of the phone build would show there first.** **2026-12-20 (about 09:41 EST): SIGNING WORKS: his phone build of the morning carries the entitlement (read from the build product). CORRECTION OF THE PATH (he could not find the setting): Settings, Developer, scroll down to Sandbox Apple Account; sign in with a sandbox tester if none is shown (created in App Store Connect, Users and Access, Sandbox); tap the account; Manage; scroll down; Age Assurance. OPEN: the test itself.** **2026-12-20 (about 10:48 EST): the owner created a sandbox tester; the phone says "cannot connect" and a verification e-mail asks for a sign-in. Apple's pages that could be read do not cover either. Advice given as a reading, not Apple's text: sign in to that e-mail's link with the TESTER'S own address and password (link on apple.com), then sign in on the phone again; the tester's address must not already be an Apple Account (Apple's page). OPEN: the test.** **2026-12-20 (about 12:22 EST): THE TEST, as given to the owner. Apple's page lists six choices under Age Assurance (Under 13; 13 to 15; 16 to 17; three for 18 and older). (1) Choose "Under 13, significant change approved"; delete the app; run from Xcode; on the age screen pick an adult date and a home state; Continue; share on Apple's sheet if shown. Expected: "Please check the month and year you were born.", month and year emptied, Continue off; a date under 13 then goes on as a child. (2) Choose "18+, age confirmed, significant change not applicable": an adult date goes on. (3) Optional: decline on Apple's sheet: goes on. If (1) simply continues, Apple did not report that an age law applies (the page does not say whether the sandbox choice does); send the Xcode console lines with "AgeRange". OPEN: his result. DONE 2026-12-20 (about 13:55 EST), his words: "tested Apple Age gate. I got no sheet asking me to share. But otherwise both tests passes." Tests 1 and 2 pass on his phone; Apple showed no sharing sheet.** |

---

## G. Before each release or deploy

| ID | Do | Source | To automate |
|---|---|---|---|
| G1 | The C10 check | Code comments | The deploy guard |
| G2 | Run the rules tests and deploy to dev before calling a rules or functions change done (there is no CI) | `COPPA_SRS_v3.md` §2; `SECURITY_PROGRAM.md` §4 step 1 | CI |
| G3 | If an SDK, a permission or the privacy manifest changed: redo the App Store privacy answers (F8) | FR-81 | A test that compares the manifest with a saved copy |
| G4 | If policy text changed: website and app go out together (F10), old version saved (B7), E4 decided | NP-2 | — |
| G5 | Website and app say the same: privacy policy, terms, retention and safe driving text, in English, es-419 and fr-CA. Change both sides in the same piece of work, and compare them before each release. On 2026-12-03 the comparison was run by hand with a scratch script (privacy and terms, character for character): privacy equal; terms equal except the date (app August 8, 2026, website November 17, 2026 — owner to decide); safe driving is two different writings on the two sides (owner to decide which is kept) **[2026-12-03, evening: the Terms date is now equal on both sides, November 17, 2026 (app commit `36fce1dc`; the website already had it). Safe driving: owner, "Keep them separate for now." — the two writings stay different on purpose until he says otherwise, and the comparison skips them.]** | Owner 2026-12-03: "website and app should always be in sync on policy, terms, [retention] and safe driving policy text"; `COPPA_SRS_v3.md` §7.1 TWENTIETH ROUND | A script in the repository that reads the app's three `Localizable.strings` and the website's three `messages/*.json` and fails on any difference (skipping the safe-driving texts while the owner keeps them separate, 2026-12-03) |
| G6 | The release order. Owner 2026-12-04: "We will run production deloy once we are done making any changes. And the branch is merged to main, make a release branch. And we tag the release." In steps: (1) every change is finished and committed on `feature/MVPPush`, the four waiting changes B, E, G, H included; (2) `feature/MVPPush` is merged into `main` (on 2026-12-04 `main` had no commit of its own, so this is a fast-forward); (3) a release branch is made from `main`; (4) the release is tagged; (5) the production deploy runs from that tag, indexes first, then functions and rules, each production write on the owner's yes; (6) the TestFlight archive is built from the same tag; (7) the website branch is merged and pushed the same day (F10). Names proposed and not yet confirmed by him: branch `release/1.0`, tag `v1.0-b` plus the build number of the archive **[2026-12-04, morning — the owner moved the tag: "The tag will happen after we get approval from Apple." The order is now: (1) every change finished and committed on `feature/MVPPush` (B, E, G, H are committed: `0184ea6a`, `c7508be8`, `a7e3eab8`, `2e4c2910`); (2) merge into `main`; (3) release branch from `main`; (4) production deploy from the release branch, indexes first, then functions and rules, each production write on his yes; (5) the archive for TestFlight and for the store is built from the same commit of the release branch; (6) submission to Apple; (7) when Apple approves, the tag is set on the commit the approved build was made from; (8) the website is pushed on the release day (F10). A fix after a rejection is committed on the release branch and gets a new build number; the tag goes on the build Apple approved. The automation idea in the last column changes with it: refuse to deploy from anything but the release branch.]** **[2026-12-05 — step (8) changed by what happened: the owner pushed the website `main` on 2026-12-05 ("Website was pushed."), before the release. What is left for the release day is the merge and push of the website branch `coppa/guest-texts` (F10). Step (1) now also holds `e4e39c30` (change K, server) and `c6a8f659` (guest texts). If the guest delete function `deleteGuestAccount` is built (not decided), step (4) must deploy it before any build that calls it reaches TestFlight, and its RevenueCat secret must be bound like `deleteAccount`'s.]** | Owner 2026-12-04; `COPPA_SRS_v3.md` §7.1 TWENTY-SECOND ROUND | A release script that refuses to deploy from anything but a tag |
| G7 | Before EVERY TestFlight or App Store upload: raise the build number (`CURRENT_PROJECT_VERSION`, both configurations of the app target) above every build ever uploaded, whatever the version; set `MARKETING_VERSION` per store version. Today: 1.0 (5). Why: App Store Connect refuses a repeated build number, and the app's own update gate compares the build number by itself (`AppUpdatePolicyEvaluator`), so a number that went down could be blocked by an older floor | Could be automated later with `agvtool` or a build number from CI. Added 2026-12-18 with commit `3836874d` (owner's checklist 1.5) |
| G8 | The check by place (owner 2026-12-21: "any change to the policy and other documents needs a NY, CT, Colorado, etc check"). Before the Privacy Policy, the Terms, the retention policy, a consent card or consent e-mail, a website page or the store listing changes, and before a release that changes what is collected, sent, stored or shown for a player under 18: check the change against Quebec (consent under 14; settings start private), New York, Connecticut and Colorado (players of 13 to 17), Texas and California (the store's age signal), and every place added to the age table since. Once the teen account exists (SRS L125): also review the written risk assessment for minors, which Connecticut and Colorado want reviewed at each material change to what is done with minors' data. | `CLAUDE.md` "Texts and the law by place"; `COPPA_SRS_v3.md` L110, L47, L125, L128, L129 | A test cannot read the law; a checklist line in the release steps |

---

## H. Never-do rules held only by discipline

| ID | Never | What already guards it | What does not |
|---|---|---|---|
| H1 | Attach an account id, a name or custom values to crash reports | A test scans the app source for the three calls | The Firebase console and anything outside the app source |
| H2 | Forward or export waitlist emails | Nothing | — |
| H3 | Write an email address or a name into server or website logs | The consent-email paths strip addresses before logging | Every new log line |
| H4 | Set an analytics user id, or add an event only a child can produce | A test scans the app source for the user-id call | A new child-only event (code review only) |
| H5 | Put back the commented-out sign-in buttons without the age question in front of them | Code review (`SECURITY_PROGRAM.md` §7 risk row) | — |
| H6 | Use crash reports to contact, profile or advertise to anyone | Reports carry no account id or name (H1) | A person reading the Firebase console |

---

## I. If something goes wrong

Follow `SECURITY_PROGRAM.md` §4: **detect** (D1–D6), **assess** against the child-data inventory,
**contain** (rotate the key, lock the rule, revoke a debug token, switch off a job), **bring it to
counsel** if it touches consent, disclosure or the program, and **write it up** in the SRS. The
in-app Privacy Policy also promises: "If a breach affects your personal data, we will notify you as
required by applicable law." All of it is by hand. In force now; real user data from launch.

---

## J. Development chores (dev only, no user is affected)

| ID | Do | To automate |
|---|---|---|
| J1 | After fully deleting the app from a test phone or simulator, register its new App Check debug token in the dev project | A fixed debug token set in the dev scheme |

---

## Looked at and left off

- **Join requests that keep account ids with no deletion date** (owner decision R9, "fix later"): an open build item, not a duty. It is in `COPPA_SRS_v3.md` §7.1.
- **Removing one person's analytics data on request:** nothing promises it; the policy relies on the 2-month window and the reset at deletion.
- **Restoring from a backup:** none is configured and none is promised.

## Automated since

Nothing yet.
