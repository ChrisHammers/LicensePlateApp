# Decisions made for you before TestFlight

Started 2026-12-18 (about 08:19 EST) on your word: "Any decisions you make should be written to a new document informing me of the question, the options, which you choose and why."

How to read it: one entry per decision, newest at the bottom. Each has the question, the options, what I chose, why, and how to undo it. An entry marked **ASK** is one I did not decide: it waits for you. Nothing here is pushed, and nothing here touched production.

| # | Item | Decision in one line | State |
|---|---|---|---|
| 1 | All commits today | "Full tests" = the whole iOS unit target plus the whole server and rule suites before a commit goes into your tree | in force |
| 2 | Approval sheet (L102) | Two wording improvements in Spanish and French taken into the commit | committed `4ffe0b33` |
| 3 | Dev | After each commit that changes the server, dev gets the same code from your checkout, by name | in force |
| 4 | Location defaults (L108) | Taken up today as a seventh item, before TestFlight | committed, see entry 13 |
| 5 | A unit test that failed since 12 December | Fixed in the test's own table; no app code changed | committed `e6e7a3c4` |
| 6 | Old family trip (L105) | Two small side effects accepted; committed without a second-device walk | committed `2f6b5de9` |
| 7 | Project fixes before the first archive | Nine choices made; the public-repo question answered by you | committed `cf91f27f`, `3836874d` |
| 8 | Location defaults (L108) | Answered by you: no hide; the New Trip switches are passed in the create call; defaults fetched at sign-in | committed, see entry 13 |
| 9 | The age line (L110) | **ASK**: the study is written; the decision is yours | paper ready |
| 11 | Policy wording (children's text and the known changes) | **ASK**: your word on the English; seven points at the top of the review document | list ready, nothing applied |
| 12 | Voice input and place names (L11) | Nine choices made; the ASK is answered (2026-12-18): the rest of the non-UI code moves out of the views after MVP | committed `3b91a618`, `535dcd93`, `e0981074` |
| 13 | Location defaults (L108), as built | Twelve choices made. Answered by you (2026-12-18): the sign-out reset to the standard values is agreed; the four trip switches stay per player | committed, ten commits `6e7fd374` to `e01755ca` |
| 14 | The Sign Out button, then "Set up this device for a child" | The whole outlined shape takes the tap, on both | committed `cce6b26e`, `22af3ca5` |
| 15 | Labels that are cut (your wrap question) | Answered by you (2026-12-18): END becomes FIN; one word shrinks, several words wrap; all three places; then the sweep | committed `7f02383e`, `e2c4efd0`, `362fe50c`; the sweep list is written |
| 16 | The three tiles on the trip and game screens | Answered by you (2026-12-18): shrink support, and a size that is static per screen. Five choices made inside it | committed `37d7ea51` |

---

## 1. What "running full tests" means before I commit

**Question.** You wrote: "You have my permission to commit once you have run tests that make you confident in the code. That means knowing all edge cases, running full tests and trusting the code." On 2026-12-10 you had told me not to run the full unit suite, only the targeted suites. Which holds for today's commits?

**Options.**
- A. Targeted suites only, as before.
- B. The whole iOS unit target, the whole server suite and the whole rule suite before every commit that goes into your tree.
- C. B once at the end of the day only.

**Chosen: B.** Commits that land together as one stack share one full run on the stacked state.

**Why.** You are not reviewing each commit today, so the run has to catch what a targeted list would miss. Targeted suites are still what I run while building. One known flake stays as before: `SyncCoordinatorTests` is read from rounds 2 and 3 of a three-round run, not from a cold first round.

**How to undo.** Tell me "targeted only" and I go back to A.

## 2. Approval sheet: two wording changes in Spanish and French

**Question.** You approved the English and asked for the other languages. They were already in the change. A wording check proposed two improvements. Take them?

**Options.** Keep the first translations, or take the reviewer's.

**Chosen: take both.**
- Spanish, the "family too new" sentence: "Tu familia es demasiado nueva para indicar que este jugador tiene 13 años o más. Mejor apruébalo como menor, o dale un nuevo código para compartir cuando tu familia cumpla 3 días."
- French, a title that only shows if the "only Yes or Decline" mode is ever switched on: "Ce joueur est marqué comme ayant moins de 13 ans".

**Why.** Same meaning as the English; the Spanish reads naturally and no longer drops "instead"; the French now uses the same word ("marqué") as its neighbours. Your rule: the other languages follow the English without a separate round.

**How to undo.** The two lines are in `es.lproj` and `fr.lproj`, keys `family.child.error.family_too_new` and `family.child.declared_notice_title`.

## 3. Dev follows your tree after each server commit

**Question.** After a commit that changes functions or rules, does dev get it at once?

**Options.** Leave dev on the work-tree version it was tested with; or deploy the same names from your checkout.

**Chosen: deploy from your checkout, by name, then read the live rules back.** Done at 08:03 EST for the sign-up date and the approval sheet (rules and three functions).

**Why.** Dev should never run code your tree does not have. A deploy by name does not replace another session's functions.

**How to undo.** Deploy the same names from an older commit.

## 4. The location defaults that are not used (L108): taken up today

**Question.** This morning I found that my earlier line on L108 ("errs on the private side") was wrong. A location choice switched off only on the "New Trip/Game Defaults" screen is not used for new trips: the app saves it under a field name nobody reads, the server gives every new trip its own values (all three location switches on), and the phone takes those. With "save location with a find" on, a rough spot (about 110 m) goes to the server with each find and the trip's members can read it. Privacy & Permissions and the phone's location permission still stop it. Children are not affected. It was on the later list on my wrong sentence. Fix it today, or leave it?

**Options.**
- A. Leave it on the later list.
- B. Fix the field name only (two lines in the app, one rule test).
- C. B plus the two neighbours found in the same place: the location switches on the New Trip screen are thrown away, and a trip that has just started checks route recording before its own settings are loaded.

**Chosen: fix it today, before TestFlight. B for certain; C only if its design stays small.** I will write the outcome here.

**Why.** It is a privacy choice the app shows and does not keep, and a sentence on the screen ("default for new trips") that is not true. That is the second point in your order of importance. It is not one of the six, so I am telling you here instead of doing it silently.

**How to undo.** Tell me to stop and it goes back to the later list; nothing is committed for it yet.

## 5. A unit test that has failed since 12 December

**Question.** The first full run of the unit tests since 10 December (2,428 tests, on your branch as of this morning) showed two failures. What to do with each?
- `AnalyticsParameterClassTests`: the analytics value "choice" (sent since the sign-out warning of 12 December, commit `7cdc5eab`) was missing from the table that classes every analytics value by kind.
- `SyncCoordinatorTests`, one timing test: it passed in all three rounds when the suite ran alone.

**Options.** For the first: add the value to the table as game content (like `surface`, its neighbour in the same event), class it as something stricter, or remove the value from the event. For the second: treat it as the known timing flake, or dig.

**Chosen (08:37 EST).** The value goes into the table as game content; commit `e6e7a3c4`, test file only. The timing test is treated as the known flake.

**Why.** "choice" is one of a few fixed words from the code (which button was pressed), not something a player types and not an identifier, so it is the same kind as its neighbour. The timing test is the one you already know about; three clean rounds alone is the rule we use for it.

**How to undo.** One word in `AnalyticsParameterClassTests.swift`.

**What it tells us.** Targeted suites missed this for six days. That is the reason for decision 1.

## 6. The old-family-trip part of "no request without a sign-in" (L105)

**Question.** A player whose sign-in ended but who still has a family trip on the phone kept asking the server for that trip (two live listeners, one read, one call); the server refused each. Stopping those requests has two side effects. Accept them, or build around them?

**The side effects** (read from the code and the way the Firebase library works; not run):
1. When such a trip is opened signed out, the phone's stored server copy is no longer laid over the local trip, and the screen reloads once less. In a rare case (another player ended the trip, the phone stored that but never applied it) the end of the trip shows at the next sign-in instead of at once.
2. Offline and signed out, a fairness banner that was already dismissed on another device of the same account could show once.

**Options.**
- A. Accept both: one check before the listeners start, one before the read and the call.
- B. Keep the replay of the stored copy with the method the first part of L105 uses. The planner's checker found that it can loop here: the replay triggers a reload, the reload starts the listeners again.
- C. For the banner: read the stored copy only (a few more lines).

**Chosen (08:59 EST): A.** Commit `2f6b5de9`.

**Why.** Both effects only exist while nobody is signed in, and neither changes a game rule: who found what, duplicates and attribution are untouched, and finds made signed out still go up after the next sign-in. B carries a real risk for a small gain. C can be added later in a few lines if you see the banner case.

**What I did not do.** I did not walk it on a simulator: the state needs a second device (a parent removing a child from a family while the child holds a family trip). The proof is tests: nine deliberate breakages of the change were each caught, and the whole unit target passed with the change on your branch (2,435 of 2,436, 1 skipped by design).

**How to undo.** Revert `2f6b5de9`; it touches three app files (16 lines) and two test files.

## 7. Project fixes before the first production archive (your checklist 1.1, 1.2, 1.3, 1.5)

Built and checked in a work tree as two commits; not in your tree yet because of the one **ASK** below. The plan with all the reasons: `.claude/studies/2026-12-18/plan-project-fixes.md`.

| Question | Options | Chosen | Why |
|---|---|---|---|
| Keep the two old "app-1-…" URL schemes? | keep; drop the old-project one; drop both | Drop both | Firebase uses the Google scheme when it is there; the others were only a fallback for sign-ins that are hidden |
| Where does the dev value live? | project file; `Debug.xcconfig` | Project file, Debug only | Same place as your AdMob ids; the xcconfig is the App Check token wiring |
| How to keep the dev and example Firebase files out of the Release app? | delete the files; a Release-only rule in the project | A Release-only rule: only `GoogleService-Info-Release.plist` ships | No file on your disk is deleted; Debug is unchanged; a stray download cannot ship either |
| The old-project file in git | remove from git; keep | Removed from git | Your checklist asks for it; its key stays live until you delete it in the console (0B.1) |
| Google Maps files in Release | keep; leave out | Left out | A Release build never starts Google Maps |
| Export compliance | set the key to "no"; answer by hand for each build | Key set to "no" | The app only uses standard HTTPS and one hash for Apple sign-in |
| Version and build | 1.0 (1); 0.1 (5); 1.0 (5) | **1.0 (5)** | Builds 1 to 4 of 0.1 and build 1 of 0.6 were uploaded before (your local archive records); the app's update gate compares the build number by itself, so it should only ever go up |
| Commits | one; two | Two: project config; version | The version is the one you may want to change |
| A duty row for the build number | yes; no | Yes, G7 | Every upload needs a higher build number |

**ASK (not decided): the production Google sign-in client name in the public repo.**
- The fix writes one setting per configuration into the project file, so the Release app registers the production sign-in link and the old one is gone. The production value (it contains the production project's number) would then be in a tracked file, and public once you push.
- It is not a password: it is in every copy of the app anyone downloads, the dev one has been in the repo for a year, and your production AdMob ids are already in the same file.
- Option A (built): put it in the project file. Option B: keep it out of git in a local file like the App Check token; more wiring, and it has to be built around your uncommitted project edits.
- "Sign in with Google" is hidden for the MVP, so nothing depends on this for TestFlight; the fix prevents a crash the day the button returns.
- I recommend A. I ask because it puts something new about production into a public repository.

**Checked.** Debug build and tests; a Release build for the simulator set up so that nothing could be sent to production (the crash-symbol upload step was shown to be skipped); the Release app holds one Google file and the production link; version 1.0 (5). The whole unit target: 2,440 of 2,442 passed, 1 skipped by design, 1 timing test failed (see entry 10). Not provable without your real archive: signing, the phone build's file list, App Store Connect accepting it, the crash-symbol upload.

## 8. Location defaults (L108): two things to answer

**ASK 1.** Parts 1 and 2 (the save goes where it is read; a trip with nothing loaded uses your defaults): go? Shown to you with three pictures on 2026-12-18 about 09:15 EST.

**ASK 2.** The six switches on the New Trip screen are ignored when the trip is created. Hide them (code kept; my recommendation), make them work for that trip (about 30 lines; a rare case where a failed upload lets the server's values win), or leave them?

## 9. The age line, 18 instead of 13 (L110)

**ASK.** The study is in `.claude/studies/2026-12-18/age-line-18-study.md`. It is not legal advice. Short answer: 18 is not what Quebec (14) or Texas (read Apple's age signal) ask of this app. Its recommendation: keep 13 for TestFlight and decide the rest with your lawyer before release. The questions for you and for counsel are at its end.

## 10. A second timing test that fails under load

**Question.** `SyncCoordinatorTests.aParkedUploadRetriesOnItsOwnWakeUpWhileTheMonitorStaysOffline` failed once in a whole-target run and once in three rounds alone, on a change that touches no app code. The Mac's load average was about 80 at the time (three builds and several readers at once). Fix the test, or treat it like the known one?

**Chosen (09:41 EST).** Treated as a second timing flake of the same suite; not fixed today. I run fewer things at once, and before each commit I run that suite again when the Mac is quieter.

**Why.** It passes when run alone on a quiet machine and the changes under test do not touch the sync code. Fixing timing tests is its own piece of work. It is on the later list.

## 8 (answered 09:59 EST). Location defaults (L108): your direction

You wrote: each settings screen must be consistent with itself and work as stated; the defaults must come down when you log in on a new device; and "instead of the server using its settings the call to create the trip/game should PASS what is set … I would rather make sure the settings are passed to the server when we create a trip."

So the hide is dropped, and L108 is five parts:
1. The defaults save goes where it is read.
2. A trip with nothing loaded uses your defaults, not "all on".
3. The New Trip screen's switches are applied to the trip on the phone at Create (online or offline) and passed in the create call. The server stores what it is given; it uses your saved defaults only when nothing is passed (an older build).
4. A per-trip choice the server does not have yet is kept on the phone and uploaded.
5. The defaults and the notification switches are fetched at sign-in.

**Choices I made inside it** (tell me if you want any changed):
- The two "Show my active trip on the large/small map" switches on the New Trip screen will do at Create what the same switches do on the Trip settings screen (they are phone-wide display settings today).
- Joining a trip by invite is not changed: there is no New Trip screen there, so the server uses the joiner's own saved defaults.
- The notification switches get the same "fetch at sign-in" as the defaults, because it is the same gap and one line.

## 7 (answered and committed, 10:20 EST). Project fixes

You wrote: "Is the Google sign-in client name a secret? If it is then no we can't put it in the project. If it's not a secret then I am fine with it there."

It is not a secret. It is a public client identifier: it sits in plain text in the app's Info.plist in every downloaded copy, and this kind of client has no secret attached. So the fix is committed as built: `cf91f27f` (project config) and `3836874d` (version 1.0, build 5). Your own uncommitted project edits were left untouched and unstaged.

The whole unit target ran twice on it: 2,440 of 2,442 passed both times, 1 skipped by design, and 1 sync timing test failed each time (a different one each time, under load; see entry 10). The change touches no app code, only the project file, Info.plist, one test file and a setup document.

**How to undo the public value before you push:** tell me; the commit is not pushed, so it can still be redone with the value in a local file.

## 11. Policy wording: brought to you, not applied

**Question.** The children's wording in the Privacy Policy and the known policy changes are 49 changes in 336 places (app, website, consent e-mails, retention policy; three languages). You told me to ask for wording when I am not confident. Apply it on my own, or bring it to you?

**Chosen (11:04 EST): bring it to you.** Review document: `.claude/studies/2026-12-18/policy-changes-for-review.md`.

**Why.** Three separate checks against the code each found sentences that were not true in every case (10, then 14, then 5). The last corrections were read again and came back clean, so I think the list is true now. But it changes what a parent reads in the consent texts, and seven points are choices between two policies, not wordings. Those are yours, and some are for your lawyer.

**Choices I made inside the list** (each can be reversed; each is "say what the code does today", with the code change as the other option): what is sent before a parent agrees; the player marked as under 13 whose adult never confirms; trips that stay after an account is deleted; the two kinds of record no automatic deletion reaches; the consent version labels stay and only the two text hashes move; one date everywhere, December 18, 2026; the Terms section 2 is changed now although the age line may still move.

**Where I said less on purpose** (the promise was only wrong in a rare case): "We do not collect a child's location" (see point 1 of the review document: I recommend the code change instead, so the stronger sentence can stay); the in-app right of the adult who gave consent after the child has left; "never deleted partway through its consent process" on the Retention page.

## 12. Voice input and place names (L11)

Committed 11:11 EST as three commits: `3b91a618` (the voice logic out of the game screen, no visible change), `535dcd93` (the English wrong matches fixed), `e0981074` (place names in the app language). The whole unit target passed on them: 2,516 of 2,517, 1 skipped by design. Voice can only be tried on your phone: `.claude/studies/2026-12-18/l11-phone-script.md`.

| Question | Options | Chosen | Why |
|---|---|---|---|
| How much moves out of the game screen in the first commit? | the voice part only; everything that is not UI | The voice part only | See the ASK below |
| A phrase holds a full place name and a short form ("Ohio … D C") | list order decides; the full name wins | The full name wins | A said name is the stronger signal |
| Plate letters read aloud ("B C D 4 5 6", "X D C 1 2 3", "BC 1234") | they mark BC or DC (how the first build behaved); they mark nothing | They mark nothing | Letters off a plate are not a place. "D C", "B C" and "I saw a B C plate" still work |
| "Michigander" was offered as Michoacán | leave it; offer Michigan; offer nothing | Offer nothing | Never the wrong place. Offering Michigan would bring back "Indianapolis offers Indiana" |
| After Cancel | block the same phrase (old behaviour); allow it again | Allow it again, and Cancel empties the heard text | The old block was a bug; emptying the text stops a cancelled phrase from coming back by itself |
| The loose four-letter rule ("the main one" offers Maine) | tighten now; keep until a phone trial | Keep | Nobody knows yet how the phone writes what it hears |
| Spanish and French names where two forms are in use | see the list | The Academy forms in Spanish, Canadian usage in French | Listed in `.claude/studies/2026-12-18/l11-place-name-picks.md`; each is a one-line change |
| The help line on the Voice tab | none; one line | One line; Spanish and French say "in English" | The list now shows Spanish and French names while voice takes English ones |
| Long names on the trip summary | cut in the middle (as before); wrap | Wrap to two lines; at the largest text sizes the name sits above "Found by" | "Terre-Neuve-et-Labrador" lost its middle |

**ASK (does not block).** On 2026-12-16 you wrote: "Let's include moving anything else that shouldn't be in UI code out." I moved the voice part. What is left is about 90 lines in the game screen, among them the code that marks a plate found, and about 920 lines in 12 other files. That is a large refactor of working code right before TestFlight, so I did not do it on my own. Now, or after TestFlight? I recommend after.

**Not built on purpose:** voice in Spanish and French (after your phone trial); a switch to keep English names (only if you ask).

## 13. Location defaults (L108), as built

Committed 12:01 EST as ten commits, `6e7fd374` to `e01755ca`. What you asked for is in: the New Trip screen's switches are the trip's settings from the first second and are passed in the create call; a trip with nothing saved uses your defaults; the defaults come down when you sign in on a phone. Tests on the final stack: whole unit target 2,578 of 2,579 passed, 1 skipped by design, 0 failed; server 1,761 of 1,761; rules 240 of 240. Walked on my simulator against dev; the pictures are in `.claude/studies/2026-12-18/l108/` (6 to 12). Not walked: quick solo, a trip created offline, a guest whose player id changes, two real phones.

| Question | Options | Chosen | Why |
|---|---|---|---|
| **After a sign-out, what do the New Trip/Game Defaults show?** | the previous player's values (as today); the app's standard values | **The standard values.** Signing in brings the account's own values back. The three phone-only switches (hold to talk, the two "show my active trip on the map") stay | Found by the final review: since L108 the phone's copy is what a trip uses and what is uploaded for an account that has none saved. Without this, account B on the same phone used account A's values and got them written into its own account. Seen on the simulator: B now gets the standard values, A's record is untouched |
| The source written on the server record made from the passed values | `user_edit`; a new value; "seeded" | `user_edit` | Nothing reads the source to decide anything; no new value to teach every reader |
| Pass the switches for a child too? | pass as they are; force location off; do not pass | Pass as they are | They are four on/off values, no location. The child protections on the phone and the server strip location whatever the switches say |
| The two "Show my active trip on the large/small map" switches on the New Trip screen | write them phone-wide at Create (as the Trip settings screen does); hide them; make them per trip | Phone-wide at Create | You asked that switches work and are not hidden. Side effect: every active trip's map and the next New Trip screen follow that choice |
| A setting changed while the phone is offline | lose it at the next load (as before); keep it and upload it | Keep it, marked "not uploaded yet", and upload it | Otherwise an offline change silently flips back |
| The same trip setting changed offline on two phones of one account | the last upload wins; compare times | The last upload wins | Rare; comparing times needs a new server field |
| The app sends switches the server cannot read (a broken or older build) | ignore them and use the saved defaults; refuse the whole publish | Ignore them | Refusing would also drop the game data the same call carries |
| Two loads of the account's settings at once (Home and sign-in) | the last one started wins; no guard | The last one started wins; a load for an account that is no longer signed in does nothing | A late answer for the signed-out account must not reach the next account. The second half is the review's first finding, fixed in `f03669fe` |
| A guest's or child's player id changes (a child's share code, a sign-up that gets a new id) | the trip's settings start again from the defaults; they follow the player | They follow the player | A trip made with "save location" off must not turn it on by itself. Sixth part, `ec4a0666` |
| Joining a trip by invite | unchanged (the server uses the joiner's own saved defaults); pass the Driver's | Unchanged | There is no New Trip screen for a joiner. See the ASK below |
| Quick solo | the phone's copy of your defaults | The phone's copy of your defaults | There is no screen to choose on |
| The notification switches | fetch at sign-in too; leave | Fetch at sign-in too | The same gap and one line |

**Undo for the first row:** one line in `LocalUserDataPurgeService.clearUserScopedUserDefaults` (commit `e01755ca`). I would then also have to stop the upload into an account with nothing saved, or the screen and the server disagree again.

**Known limits I left (later list, none is new with L108 unless marked):**
- A trip setting changed while an older read of the same setting is still on its way can flip back. Before L108 every load did this; now only this narrow case.
- Two quick changes of a trip setting can reach the server out of order; the server keeps the later arrival.
- A setting changed offline after the trip was first published reaches the server only when a trip screen loads again. The phone itself keeps using it.
- A passenger's phone, or your second phone, uses its own account defaults for the moment before the trip's record arrives.
- An unconsented child who changed the defaults and then signs out starts again from the standard values (the child's values were never uploaded; the sign-out wipes the child's trips as well). New with the first row.
- Settings saves by a player with no sign-in still go out and are refused (already "later" on your word in L105).

**Dev devices:** every phone that uses dev needs the new build. An older build still saves the defaults to the old place; once a new build has saved the account's defaults, the older build takes those again at its next load, so a change made on the older build does not stick. Nothing else breaks.

**ASK (does not block).** You wrote: "If I am joining a trip why do my settings matter? Only the driver can create a game." Today the four switches are per player: they decide what that player's own phone records and shows (location with that player's finds, that player's route on that player's phone, that player's dot, that player's voice confirmation). The Driver's choice does not switch a passenger's location on or off. Keep it per player (as built), or should the Driver's choice apply to everyone on the trip? I recommend per player: a passenger's location should be the passenger's (or the passenger's parent's) choice.

## 12 and 13 (answered 2026-12-18, about 12:45 EST)

You wrote:
- "Yes those should be per user, not part of the document. The trip/game should only use the one that make all players equals like game settings. Individual settings should be individually applied using their default". So the four switches stay per player, as built: each player's own record, started from that player's own defaults. The trip and the game hold only what is the same for everybody. (Read in the code the same hour: the trip and game records hold none of the four values.)
- "I agree signing out should default to the apps standard settings." The reset stays.
- "The 2 rare cases can be post mvp." The two ways a trip setting can flip back go after MVP.
- "Same with the none UI code moved out of views. Post mvp."
- "Yes add the sign out button fix. The whole shape should work. Separate commit though." See entry 14.
- The policy wording and the age line: you will look at them soon. Nothing is applied until then.

## 14. The Sign Out button: the whole shape takes the tap

On your word of 2026-12-18. Its own commit: `cce6b26e` (12:53 EST). Whole unit target 2,579 of 2,580 passed, 1 skipped by design.

Tried on my simulator in the real Profile screen: a tap in the middle of Sign Out signs out (before the change two taps there did nothing). The middle of Delete Account, and the gap between Sign Out and Delete Account, open Delete Account's own sheet. A tap about 8 points above the Sign Out outline also signs out; the untouched "Sign In or Create Account" button reacts at the same point, so that small reach is the phone's own behaviour for every button.

"Set up this device for a child", the button above it, still has a dead gap between its words and its arrow (tried: no reaction). Same one-line change if you want it.

| Question | Options | Chosen | Why |
|---|---|---|---|
| Which buttons | Sign Out only; also "Set up this device for a child" above it, which is built the same way | Sign Out only | That is the one you named. The other one is reported to you, not changed |
| A test for it | none (a tap area cannot be unit-tested); a test that reads the screen's source and checks the line | The source check | It is cheap and it fails if a later edit drops the line |

## 15. Labels that are cut (your wrap question)

You wrote: "The buttons should have text wrap support since we can't do dynamic sizing in case large text accessibility is turned on. Unless there is another solution?" It ends in a question, so nothing is built.

What I read in the code (2026-12-18):
- A one-word label cannot wrap. "TERMINAR" / "TERMINER" on the START/END tile (trip screen and game screen) is cut to "TE…"; the French tab "Progression" is split with a hyphen.
- The Settings list rows cut their titles in English at normal text size ("Privacy & Permissio…", "New Trip/Game Def…"; picture `.claude/studies/2026-12-18/buttons/1-…png`). The title may wrap; it loses the width to the empty space beside it. One shared row (`SettingNavigationRow`) draws all of them.
- For size: 23 single-line limits in 10 view files; 16 places already shrink text; 24 places already change layout or pick what fits.

| Option | What it does | Where it fits |
|---|---|---|
| Wrap | the label takes a second line and the button grows taller | every label with more than one word (my recommendation as the default) |
| Shrink before cutting | the text may get down to about 70% of its size | one-word labels on tiles with a fixed size |
| A shorter word | "FIN" for the END tile in Spanish and French | one-word labels |
| Change the layout at the large accessibility sizes | side by side becomes stacked | rows with two things next to each other (the trip summary rows do this since `e0981074`) |
| Icon only at the largest sizes | the word goes, the VoiceOver label stays | last resort for small tiles |

**ASK.** Which do you want: (a) the three known places now (the shared Settings row; the START/END tiles; the game-screen tab labels), (b) a sweep at the largest text size in the three languages that gives you a list first and changes nothing, (c) both, or (d) later.

## 14 and 15 (answered 2026-12-18, about 13:15 EST)

You wrote: "I agree with changing the translation to FIN but then allowing shrinking for single word and wrap for multiple words. All 3 places. And the sweep to test." and "Fix the same fault for the 'set up this device for a child' button. Is it a single modifier like fix? If so don't test. If more then test."

- **"Set up this device for a child":** yes, a single modifier, the same line as on Sign Out. Committed as `22af3ca5` (13:16 EST) with no test run, on your word. It is compiled and run with the label change that follows.
- **The three places:** being built with one shared rule (one word: one line, may shrink to 70%; several words: wrap). "END" becomes "FIN" in Spanish and French; "START" and "ENDED" keep their words and may shrink.
- **One thing I got wrong in my answer:** the tab "Progress" on the game screen exists only in development builds. A TestFlight build has two tabs, "List" and "Voice", so nobody outside development would have seen "Progres-sion". The tab titles still get the rule (it costs one line).
- **Correction to the picture I sent you.** My simulator was set one text size below the phone default ("medium") when I took the picture of the cut Settings titles. I then looked at the phone default ("large") with the same build: there the two titles wrap onto two lines and nothing is cut (picture `.claude/studies/2026-12-18/buttons/2-…png`). So the cut shows for a player who chose a smaller text size, not at the default. I first wrote here that the default was at least as bad; that was a guess and it was wrong. The change is still right: the title then wraps at every size.
- **The sweep:** a list first, nothing changed beyond the three places.

## 16. The three tiles on the trip and game screens (found in the sweep)

**Found (2026-12-18, my simulator, iPhone 17e):** in Spanish at the phone's default text size the trip screen and the game screen are laid out wider than the display. Cause: the two count tiles take the full width of "ENCONTRADAS" / "RESTANTES", cannot shrink and are forced to the same width, so the row needs more than the display; the END button in the middle gets what is left. At the largest text size it happens in French too, much worse. "FIN" alone does not cure it.

**You wrote (about 13:38 EST):** "Yes the tiles should have shrink support. I also think a min width for the end button makes sense here or some other way to not allow the size to change. It should be static per screen size."

| Question | Options | Chosen | Why |
|---|---|---|---|
| How to make the size static | a minimum width only for the END button; three tiles of equal width | Three tiles of equal width, each a third of the row | The size then depends on the screen only, never on the words or the language, which is what you asked for. A minimum for one tile still lets the other two push the row wider |
| The space between and inside the tiles | as today (24 points between, 16 inside); a little tighter | A little tighter (12 between, 8 inside) | With today's spacing "ENCONTRADAS" would need to shrink below the 70% limit on a small iPhone and be cut. English: the END button gets narrower than today and the two count tiles wider |
| The numbers | as today (one line, cut when too wide); may shrink like a word | May shrink like a word | A four-digit number at a large text size |
| The largest accessibility sizes | cap the text size of these tiles; let it shrink to 70% and then cut | Shrink, then cut | Your rule as you wrote it. What it looks like at the largest size is in the sweep list |

| The row's height | set by the tallest tile (a caption of two lines made the whole row taller in that state; the first build did this); set by the two count tiles only | Set by the two count tiles only | You asked that the size not change. The middle tile takes that size and a caption of two lines ("Trip not started", "JUEGO TERMINADO") gets a little smaller to fit |

**Committed 14:14 EST as `37d7ea51`.** Whole unit target 2,589 of 2,590 passed, 1 skipped by design, 0 failed.

Seen on my simulator (iPhone 17e) in English, Spanish and French at the default text size: both screens fit the display; the three tiles are the same size in every language and in every state I could reach (END / FIN, game ended, trip not started); a tap in a corner of the END tile opens its dialog. Pictures: `.claude/studies/2026-12-18/buttons/` 3 and 4 before, 20 to 26 after.

**What you will notice in English:** the END button is narrower than before and the two count tiles wider; the gaps are tighter.

**Known limit (my fourth choice above):** at the largest accessibility text size the screen now fits the display, and the numbers are whole, but the three words under the tiles are cut ("ENC…", "TOT…"). Picture 27. Capping the text size of these three tiles would cure it; say so if you want it.

Not seen: the START state (a trip started with a game not started), a Competitive game, an iPad, a real phone.

## 15 (committed 13:49 EST). The three places

`7f02383e` (the shared rule and the Settings rows), `e2c4efd0` (the START / END / ENDED tile, END = FIN in Spanish and French), `362fe50c` (the game screen's tab titles).

Tests: whole unit target 2,586 of 2,588 passed, 1 skipped by design, 1 failed: a sync timing test that is known to fail when the Mac is busy (it was; the load came from other work on the Mac). The sync suite run alone three times passed whole in rounds 2 and 3. The change touches no sync code.

Seen on my simulator (iPhone 17e) in English, Spanish and French: Settings titles wrap and the descriptions are whole (default size, one size smaller, and the largest size); "FIN" is whole on both screens; English looks as before.

| Question | Options | Chosen | Why |
|---|---|---|---|
| A caption of several words in a tile of a fixed height | let it grow (it drew outside the tile in Spanish, seen); at most two lines and it may shrink | At most two lines, may shrink | The tile cannot grow. It never draws outside its tile now |
| The Settings row's description | leave it (it was cut once the title wrapped, seen); it takes the height it needs | It takes the height it needs | The row cuts whichever text is allowed to be cut |
| A one-word title in a Settings row | merely "may shrink" (the row then shrank "Profile" with room to spare, seen); keeps its line height and shrinks only when the width is too small | Keeps its line height | Same cause |
| START and ENDED in Spanish and French | new shorter words; keep the words and let them shrink | Keep the words | You approved FIN only |

Three builds were needed; each fault was found by looking at the screen, not by the tests. The pictures are in `.claude/studies/2026-12-18/buttons/` (1 to 19).

**The sweep list:** `.claude/studies/2026-12-18/buttons/SWEEP_LIST.md`. Nine things seen at the default text size; 61 places read in the code (not tried on a screen, and one group of them is probably a false alarm: see the note in the list).

## 17. The words in the three tiles are never cut (your option A)

**You wrote (2026-12-18, about 15:50 EST):** "Let's do A so it still hits the maximum size it can.  I may actually never want C because the buttons being below will mess the game screen up but we can review it post mvp."

**Committed 16:28 EST as `dddd1e35`.** Whole unit target 2,594 of 2,595 passed, 1 skipped by design, 0 failed.

| Question | Options | Chosen | Why |
|---|---|---|---|
| How far a word in a tile may shrink | a lower fixed limit (for example 40%); no practical limit (10%) | No practical limit | "Never cut", as you wrote. A word shrinks only as far as its tile needs, so the limit matters only for a word that would otherwise be cut |
| The numbers in the two count tiles | leave them at 70%; the same as the words | The same as the words | A three-digit number at the largest text size |
| The row's height at the large text sizes | let it follow the words (the first build did this: a tile whose word shrinks came out lower, so the Spanish game screen's row was lower than the trip screen's and the middle tile's words became tiny; pictures 28 and 29); one height per screen and text size | One height per screen and text size | Your rule of about 13:38 EST: "It should be static per screen size." The two count tiles now take their height from a hidden number and caption that never shrink |
| The Settings rows and the game screen's tab titles | give them the same "never cut"; leave them at 70% | Left at 70% | You approved A for the three tiles. See ASK |

**What you will notice.** At the default text size: nothing. At the accessibility text sizes: no word is cut; a long word is smaller than a short one (ENCONTRADAS next to TOTAL, picture 30); the row is a little taller than this morning (about 13 points at the largest size on an iPhone 17e), because it is now as tall as when nothing has to shrink.

**Seen on my simulator (iPhone 17e)**, English, Spanish and French, at the default text size and at the largest, trip screen and game screen: nothing is cut; the row has the same height on both screens and in the three languages (measured on the pictures); "Viaje no iniciado", "GAME ENDED" and "JEU TERMINÉ" are whole and wrap at the space; END / FIN is whole; a tap in a corner of the END tile opens its dialog. English also at one size smaller and at a middle accessibility size. Pictures: `.claude/studies/2026-12-18/buttons/` 28 and 29 (first build), 30 to 37 (final).

**Not seen:** the START tile (a game added to a started trip starts at once; I found no way to reach that state), an iPad, a real phone.

**Option C (the tiles under each other at the accessibility sizes):** not built. Your word is noted at SRS L64: you may never want it; a look after the MVP.

**Found on the way, older than today's work: YOUR DECISION where it goes (SRS L114).** In a Competitive game the game screen is taller than the display. French at the default text size: the title and the date lie over the map and the tab bar is pushed partly off the bottom (picture 38). The build of this morning from before the tile change shows the same (picture 40), so it is not from today's tile work. English at the default size: the same, smaller: the title touches the top of the map (picture 41). At the largest text size nothing of that screen can be read (picture 39). Cause as read in the code: the standings block keeps room for four rows, and a row that wraps onto two lines counts double. Spanish was not looked at. Not designed, not built.

**ASK.**
1. The Settings rows and the tab titles: do you want "never cut" there too? A one-word title would then shrink further at the large sizes instead of ending in "…".
2. The Competitive game screen (L114): before TestFlight or later? My reading: the default-size part is worth fixing before your family plays a Competitive game in French or Spanish; the largest-size part belongs with L64 (after release on your word).

## 18. The Competitive game screen fits the display again (SRS L114)

**You wrote (2026-12-18, about 16:55 EST):** "Yes let's fix this now."

**Committed 17:51 EST as `96131dab`.** Whole unit target 2,600 of 2,601 passed, 1 skipped by design, 0 failed.

**What was wrong.** Two things together made the screen taller than the display in a Competitive game. (1) The Voice tab stays in the layout while another tab is shown, and it could never get shorter than about 319 points. (2) The standings block was four times the measured height of one row, so a row that wraps onto two lines (French, Spanish) doubled it.

**A correction to what I told you.** I wrote that the fault "is not from today". That was too strong. The picture I compared with was taken with a build that already held today's place-name hint on the Voice tab (L11, `e0981074`), and that hint raised the Voice tab's minimum height by about 44 points. By the study's arithmetic the screen was already too tall before today (about 21 points in English, about 72 in French), but nobody saw that on a screen. So: an older fault that my L11 commit of today made larger.

| Question | Options | Chosen | Why |
|---|---|---|---|
| The Voice tab when the screen is too short for it | cut it off at the bottom (hides "Heard:", speech errors and, with speech turned off, the Open Settings button); let the whole tab scroll (a moving finger on the microphone could scroll instead of record); let only the part below the microphone scroll | Only the part below the microphone scrolls, and only when it does not fit | Nothing is cut and the press-and-hold on the microphone is untouched. When there is room the tab looks as before (compared on the simulator with the build before) |
| The height of the standings block | four times the measured row (doubles when a row wraps); one fixed height | One fixed height: four one-line rows | Your own design made the block a fixed size; it now is one in every language. A row that wraps keeps wrapping and scrolls inside the block; no word is cut, nothing shrinks |
| How tall that fixed height is | room for exactly four rows with their gaps (taller than English had); the height English had (about three rows show) | The height English had | English looks exactly as before, and the plate list keeps as much room as possible |
| Before the standings have loaded | nothing, then a jump (as before); an empty band of the fixed height | An empty band | The screen no longer jumps |

**What you will notice.** A Competitive game's screen fits in English, Spanish and French (pictures 47, 50, 51; before: 38, 41). On a small phone the plate list of a Competitive game is short: about two rows show under the header. That is the room that is left; it was hidden before because the screen ran off both ends. If you want more list there, the standings block or the map would have to give some height: your choice, nothing built.

**Seen on my simulator (iPhone 17e):** default text size, Competitive game, English, Spanish, French: the card starts under the title bar, the tab bar is whole, the card is the same height in the three languages. Voice tab of the Competitive game with speech turned off (French): the lower part scrolls and Open Settings can be reached (picture 48). Voice tab of an ordinary game: identical to the build before (picture 52). Largest text size, Competitive game: readable again (picture 49; it was an empty card, picture 39).

**Not seen:** the Voice tab with speech permission on (my simulator cannot grant it), so the hint, "Heard:" and a recording were not looked at; a game with several players; an iPad; a real phone.

## 19. The approval sheet shows only the Family play card

**You wrote (2026-12-18, about 17:06 EST):** "The approval sheet, currently has a few extra cards that show a switch that is disabled. I did that for future releases (as the thing the switches would change are not in place) and for the parents to know what was coming.  But it's too big and makes it confusing.  Lets remove the ones we can not toggle."

**Committed 18:00 EST as `ca325612`.** Whole unit target 2,604 of 2,605 passed, 1 skipped by design, 0 failed.

**Checked before the build, because this is a consent screen** (a reader and a second reader who tried to prove the first wrong): none of the four hidden parts happens for a child today. Usage analytics never start for a child, ads show for confirmed adults only, location is off for every child, and a child cannot be found by other families. So no card that told a parent something true about today is hidden. The one fact on the "Seen by other families" card (the captains of a family the child asks to join see the nickname and avatar) is also on the Family play card.

| Question | Options | Chosen | Why |
|---|---|---|---|
| Which cards go | the four with a switch that cannot be used; also the Family play card (it has a lock, no switch) | The four with the switch | Family play is the consent itself and its disclosure |
| Hide or delete | hide (code, texts and tests kept); delete the four parts everywhere (server, e-mails, Privacy Policy section 12, about 600 lines) | Hide | Your rule for before release. One line turns them back on when a part becomes real |
| Where it is decided | in the screen; in the rule that says which cards exist | In the rule (`ConsentScopeCardPolicy.showsFrozenScopesAtApproval`) | Screens only draw. The five-card path stays tested |
| The parent's later "Child privacy" screen | hide them there too; leave it | Left as it is (five cards) | You named the approval sheet. That screen shows what the stored record holds. Say so if you want it shorter too |
| The consent text label and its hash | new label; keep | Kept | No word changed. The server stores the four parts as "not available" by itself, whatever the phone shows |
| The words around the card | reword them now; leave them and ask you | Left, and asked (below) | Consent wording is yours |

**What you will notice.** After "Yes, under 13" the sheet is about two and a half screens long instead of about seven: the Family play card, the links, the two boxes, the month and year, Decline and Approve. Pictures: `.claude/studies/2026-12-18/approval/` 1 and 2 before, 3 and 4 after.

**Seen on my simulator (iPhone 17e, English)** as the test parent on a waiting request: one card; at the largest text size Approve and Decline can be reached. I neither approved nor declined. **Not seen:** Spanish and French on screen (no word changed), "Mark as a child", the "Child privacy" screen, a real phone.

**ASK: three sentences now speak of several cards.** Each is consent wording, in three languages, so I changed none.
1. Above the card. Today: "Each card is one part of your consent. Family play is required. The other four aren't available yet, and nothing is collected for them." My proposal: "Family play is the only part of your consent today, and it is required. No other part is available yet, and nothing is collected for any other part."
2. The first box. Today: "I've read the cards above, Terms of Service section 2, and Privacy Policy section 12, and I consent on this child's behalf to Family play." My proposal: the same with "the card above".
3. Privacy Policy section 12, first paragraph. Today: "The parent approves the child in the app, where each part of the consent is shown as a separate card, and then confirms by email." My proposal: "...where the consent is shown on a card, and then confirms by email." This one also changes the website and the policy date, so it would go with the policy wording you are reading tonight.

**Also on that sheet, seen again, not changed:** the label "When they turn 13 (optional)" is drawn three times (picture 3). It is on the later list (SRS L102).

## 20. A trip the server does not have (SRS L99)

**You wrote (2026-12-18, about 16:55 EST):** "Do item 1, L99, as well as the item 6, Spanish app Store images.   You should be able to update the document and commit the other without me needing to inform"

**Committed 18:54 EST as `30a58b68`.** Whole unit target 2,629 of 2,630 passed, 1 skipped by design, 0 failed. App only; nothing on the server changed, no deploy.

**What was wrong, seen again today before the fix** (a fresh guest on my simulator whose trip the server refused): the app asked the server for that trip 541 times in 76 seconds, each refusal starting the next request, for as long as the app was open. And the trip itself went up only when the app was next brought to the front or a plate was marked.

| Question | Options | Chosen | Why |
|---|---|---|---|
| How to stop the loop | ask again only when the refusal really was a removal from the trip; also publish the trip from the refusal (a second way into the publish) | Ask again only after a real removal | One way into the publish stays one way. The trip still goes up through the upload queue |
| A refusal that arrives late, after the trip was published | accept that the trip may stay unwatched until the app is next opened; give every registration a number and ignore refusals for an older one, and register fresh listeners after a publish | Numbers, and fresh listeners after a publish | Otherwise the fix would trade a loop for a trip that silently stops updating on a family trip |
| Fresh listeners after EVERY publish | always (a guest's trip with many finds would re-open its listeners once per find when the account appears); only while the server has not yet answered the current ones | Only while the server has not answered | Same safety, no burst of re-opens. Seen on the simulator: the second publish kept the listeners |
| A player with no sign-in | keep trying and spending attempts on a refusal the phone makes itself (the waits then grow to an hour); hold the queue until there is a sign-in, then send at once | Hold, then send at once | Nothing was ever sent in that state anyway; now nothing is used up either |
| After the app is closed and opened again | waiting rows start again only at the next foreground or find; the app sets its timer again from the stored rows | Timer from the stored rows | This is what made the trip go up by itself in my check |

**What you will notice.** Nothing on screen. A guest's trip made before the account exists, or a trip the server refused, goes up without you doing anything, and the phone stops hammering the server meanwhile.

**Seen on my simulator (iPhone 17e, dev), same install before and after:** with the server still refusing, 5 refused requests in two minutes and no storm (before: 541 in 76 seconds). Then started again with a working App Check token and not touched: the app set its timer from the stored rows ("in 226 s"), and when it ran the trip was published; I read the trip's record on the dev database, created at that second. Eight minutes later, again by itself, the trip's two waiting events were accepted; I read them on the dev database too.

**Side effects, none of them on gameplay or XP:**
- Rows the server will never accept (a player removed from a trip, an account deleted on another phone) are tried again after a relaunch too, as they already were within one run: at most one refused call per row every 15 minutes while the app is open.
- A cancelled trip that never reached the server gets there, as cancelled, sooner than before.
- After a real removal from a trip the Travel Log refreshes once, not twice.

**Not fixed, for your later list:** a trip created with "Start Trip right away" turned off puts nothing in the upload queue until it is started. If its first upload fails, it goes up only when it is started. It no longer loops while it waits.

**Not seen:** a first start with no network at all (my simulator cannot switch the network off), two phones, a removal from a trip, a real phone.

**Also found:** the sync timing tests are still unreliable on a busy Mac (two failed in round 1 of 3 when run alone, all passed in the whole run). The change adds no test that waits.

## 17 to 19 (answered 2026-12-19 (about 10:07 EST))

You wrote: "1. I don't want text to change for hte approval sheet.  It's not worth it. 2. I agree C for hte full wrap. 3. I am fine with the tiles staying small text. 4. Yes, do whatever you need for the pictures. 5. Mark as post MVP to maybe have a swipe up to small header."

- **Approval sheet wording (entry 19):** no text changes. The three sentences stay as they are. Closed.
- **Settings titles (entry 17, the ASK):** choice C: a title in a row that can grow keeps its full size and wraps; nothing shrinks there. Being finished with tests; I ask you once more before it is committed, as you said.
- **The three tiles (entry 17):** the small text of a long word at the largest sizes stays. No two-line try. Closed.
- **App Store pictures:** your go. Two scratch simulators, one at a time, deleted after the shoot.
- **Competitive game on a small phone (entry 18):** post MVP on your word, with your idea: swipe up to a small header. SRS L116.

## 21. App Store pictures, captured again (2026-12-19 (about 10:43 EST))

Your go: "Yes, do whatever you need for the pictures." Committed as `9290785c` (40 pictures and `AppStore/LISTING.md`). Your private store-kit page shows the new set.

**Which pictures to replace.** Options: (a) only the three the listing named (Spanish iPhone 1 and 3, the Spanish search image); (b) every picture whose screen really changed; (c) all 68. **I chose (b).** I captured all seven screens again in three languages and compared each with the picture of 2026-12-12:
- Image 1 and 3 changed in every language (the three tiles have one size now; the red tile says FIN in Spanish and French).
- Image 2 changed in Spanish and French: the place names on the map are now in the app's language ("Dakota del Norte", "Californie").
- Images 4 to 7 and the English image 2 differ only in made-up dates and a made-up licence number, so the iPhone pictures of 2026-12-12 stay.
- **iPad: all seven per language are new.** The iPad's status bar shows the date of the capture; a partly replaced set would mix "Dec 12" and "Dec 19".
- The three search images are new (they hold the game screen). The header and the universal image hold no screen and stay.

**How.** Scratch simulators one at a time, each deleted after its shoot: an iPhone 17 Pro Max, then an iPad. I first used the 13-inch iPad by mistake (the pictures of 2026-12-12 came from the 12.9-inch one, a few points smaller); those captures were not used and I shot again on the 12.9-inch model. The demo build is today's code without the sync change of yesterday evening (L99), which shows nothing on these screens.

**Found on the way, written into the listing as points 6 and 7 (yours to decide):**
- French iPhone image 3: in the trip leaderboard the first player's name is cut in the middle ("Case…Vous]" for "Casey [Vous]"). It is in the app at the default text size, and it was already in the picture of 2026-12-12. On the sweep list.
- Every iPad image has an English status bar ("9:41 AM  Sat Dec 19"), also the Spanish and French ones. It comes from the simulator's own language. Small.

I did not check points 2 to 5 of the listing again.

## 22. Settings titles, choice C: built and tested, NOT committed (2026-12-19 (about 10:43 EST))

**ASK: commit?** You chose C ("I agree C for hte full wrap.") and asked to approve before the commit.

**What is in it** (work tree branch `claude/labels-wrap` at `baf97bc9`; patch `.claude/patches/labels-wrap-C.on-9290785c.patch`; five files):
1. A title in a Settings row (the Settings list, Help & About, the two rows on the Profile) keeps its full size and wraps onto more lines, one word or several. Nothing shrinks there any more.
2. The game screen's tab titles stay on one line and shrink as far as needed (until now they stopped at 70 % and then ended in "…").
3. The shared shrink limit is "no practical limit" instead of 70 %. Only the tab titles use it; the three tiles already had it.

**Checked.** Label suites 145 of 145. Whole unit target 2,630 tests, 2,629 passed, 0 failed, 1 skipped by design. One reviewer read it: no fault, five small points, all applied (tests and comments). Simulator (iPhone 17e): Settings, Help & About and the game tabs in English, Spanish and French at the default size, one smaller, the largest ordinary size and the largest size. Not seen: iPad, a real phone, the Profile's two rows.

**What you should look at before you say yes** (pictures 53 to 58 in `.claude/studies/2026-12-18/buttons/`):
- At the default size and one smaller, nothing changes: every title is on one line in all three languages (picture 55).
- At the largest ordinary size a long word now breaks with a hyphen at full size: "Acknowledge-ments", "Reconocimien-tos", "Remercie-ments" (picture 56). Today "Acknowledgements" is on one line there, smaller than the other titles (picture 58, seen in English).
- **At the largest size "Friends" becomes "Friend" and an "s" alone on the next line (picture 53).** Today it is whole on one line, a little smaller. The system finds no hyphen point in "Friends", so it breaks before the last letter. "Amigos" breaks as "Ami-gos"; "Profile", "Family", "Perfil", "Profil", "Amis", "FAQ" stay whole.
- "Acknowledgements" at the largest size is "Ac-knowl-edge-ments" on four lines at full size (picture 54); today it ends in "Ackno…".
- Tabs: whole in all three languages at every size; at the largest size "Progression" (the third tab, test builds only) is small (picture 57).

**A choice you have not seen (not built):** shrink a title a little first, down to 70 %, and wrap at full size only when that is not enough. "Friends" would then stay whole as today, and "Acknowledgements" would wrap as in C. It needs more code than C.

**Seen on the way, not part of this (on the sweep list):** at the largest size the first-find hint on the game screen is cut: "Touchez une plaque pour enregistrer v…".

## 21 and 22 (answered 2026-12-19 (about 10:58 EST))

You wrote: "Commit C as it is.   We can look at it later if we get complaints, but mark choice D, a combo, as the potential change later." and "App Store: Mark a post MVP item to maybe remove the first finds wording, as the points at the end tells you that. The english status bar is fine." and "Label and button sweep: no more before release. Relooking at this post MVP list please."

- **Choice C: committed, `fafb6a0f`.** Your tree holds exactly the tested tree. Closed.
- **Choice D** (shrink a little first, then wrap): post MVP, a possible later change. SRS L117.
- **"First finds" wording in a leaderboard row:** post MVP, maybe remove it. SRS L118. Listing point 6 points to it.
- **English status bar on the iPad pictures:** fine as it is. Listing point 7 closed.
- **The sweep list:** nothing more before release. Looking at it again is post MVP. SRS L119.

## Your answers on the policy wording and the age line (2026-12-19 (about 11:10 EST))

Not decisions of mine: your words and what I found are in the SRS, L121 (policy) and L110 / L47 (age line). Nothing was applied or built. Two things are open for you there: the wording is app text, so it needs a second TestFlight build; and the age line itself, 14 or 18.


## Your message on the policy changes, the timing and the age line (2026-12-19 (about 14:26 EST))

Not decisions of mine. Nothing was built or applied. Your words and what the readers found are in the SRS: L110 (age line), L47 (Texas), L121 (policy wording and timing), L122 (change list), L123 (sign-in services readable by other players).

- **Age line:** you named the number: "Lets change the age line to 18". The scope with every side effect is in `.claude/studies/2026-12-19/age-18-and-texas-design.md`, section A. It waits for your yes. Size: 8 to 12 working days.
- **Texas:** "Yes, I want the texas support in now. But we need to design it first." The design is section B of the same file, checked against the law, Apple's documents and the code. Four choices are yours (T1 to T4). Size: 6 to 9 working days for the app, 1 to 2 days on your iPhone.
- **Timing of the policy wording:** open again on your question. One push (everything first) or the first TestFlight now with today's build.
- **Change list:** your new standing rule. Design in SRS L122. One choice of mine there: the app shows one line that points to the website's list, so the list exists once.
- **Sign-in services:** an easy fix (app only, about 20 to 30 lines). It waits for your go, because it is app code.

**Choices of mine inside these proposals (they take effect only with your yes):**

| Question | Options | I chose | Why |
|---|---|---|---|
| The stored reason code `child_turned_13` at an 18 line | keep the name and change only the shown text / rename it | rename it | a consent record should not say 13 when the line is 18; under half a day |
| The change list inside the app | one line pointing to the website's list / the same list in the app | one line | your words name the web page; a second list would be six copies of every sentence and would lag every build |
| Where consent e-mail changes are listed | their own list / on the Privacy page under section 12 | Privacy section 12 | a parent sees no separate page for them |
| Texas: where the phone's memory of "child path" lives | a new record for Apple's answer / the one age record the app already has | the one age record | one source of truth; nothing Apple sent is kept |


## Your message on the sign-in list, the one push, 13 with a home state, and Apple's path (2026-12-19 (about 17:17 EST))

Your decisions, in your words: "Sign in list: yes, push to private instead." "I want whatever is left to build before we push." "Let's go with 13 as the default … Lets instead make a way to support it by location. To accomplish we must Home State/Province, when we ask Age. That info I want saved on the Profile … State should be included when profile is saved on our servers. Lets use apples code path now." And your new standing rule: "Everything going forward should use the minimal amount of changes to get the job done."

- **The 18 line is off.** Nothing of it was built. No wipe of users is needed.
- **Home state and Apple's path:** the smallest design is in `.claude/studies/2026-12-19/home-state-and-apple-path-design.md`. Nothing is built. It waits for your yes and four answers (SRS L110, L47).
- **The reason sentence and the child-voice texts:** with the line at 13 they stay as they are.

**Choices of mine inside the design (they take effect only with your yes):**

| Question | Options | I chose | Why |
|---|---|---|---|
| Where the home state is kept on the phone | on the saved player record (a new data version, over 100 lines) / next to the age answer | next to the age answer | the age is asked before an account exists; no data version change |
| A table now, or only store the place | store only / one table where every place gives 13 | the table | your words: "a way to support it by location"; about 25 lines; nothing visible changes |
| When the place is cleared | it stays on the phone after sign-out / it is cleared with the age answer and carried at three spots | cleared with the age answer | a shared phone starts empty, and account deletion leaves nothing behind; 6 lines |
| A member who is marked as a child later | leave the place on the server / the phone removes it at its next profile save / the server removes it | the phone removes it | no server change; the surer server delete can ride with your 1 B change |
| When Apple is asked | when the age screen appears / at Continue | at Continue, only for a pick of 13 or older, with a time limit | fewer system sheets; Apple can never block the screen |
| Apple says under 13 but the pick was older | record "under 13" directly / refuse the pick and ask again / change the server | refuse the pick and ask again | a child answer without the month they turn 13 can never be approved by a parent; no server change |

## Sign-in list to private (SRS L123), built and committed (2026-12-19 (about 17:20 EST))

Your go: "Sign in list: yes, push to private instead." Commit `5685071a`. App code only; no server change, no deploy. The whole unit target passed (2,634 tests, 0 failed).

| Question | Options | I chose | Why |
|---|---|---|---|
| The old reader of the public copy | delete it (pre-release rule allows) / leave it | leave it | zero lines changed there, and an entry an earlier build wrote is kept and moved at the next save |
| The three helpers that built the public copy | keep unused / remove | remove | nothing uses them now; leaving them invites writing the public copy again |
| An empty list | delete the private rows on every save / write nothing, as before | write nothing | a delete on every save would also run for guests and would wipe the list if a save ever ran right after a local reset |
| Unlinking the last service comes back at the next load | fix now / fix with the linking feature | with the linking feature | the same flaw existed before; linking is hidden, so no one can reach it; smallest change |
| Commit without asking | ask / commit after the whole unit target | commit | your permission of 2026-12-18 for my before-TestFlight items, and your yes on this fix |
| A check of the rules | trust the reading / run it | ran it on the local emulator | a refused profile save would break every account's save; 7 cases, all passed |

## Home state question (SRS L110), built and committed (2026-12-19 (about 18:33 EST))

Your go: "Yes build", with your four answers. Commit `0770e90c`. App code only; no server change, no deploy. The whole unit target passed (2,660 tests, 0 failed). Pictures: `.claude/studies/2026-12-19/home-state-shots/`.

| Question | Options | I chose | Why |
|---|---|---|---|
| The two labels | "Country" and "State or province" / "Home country" and "Home state or province" | the "Home" ones | a family on a road trip must not pick the state the car is in; "home state" is your own word |
| "Somewhere else" | save nothing / save the value `other` | save `other` | it tells an answered question from one never asked; it names no country |
| When a child's place is sent | at any child save / only when the phone sees the child in its family | in its family | your word: "if consent is given"; the phone already uses this test for a consented child |
| When the place goes up | only with a profile save / also at app start | also at app start | a reviewer found that no profile save follows consent, the end of the 24-hour hold, or a sign-in to an existing account; without it the place would stay on the phone |
| A device set up for another child | keep the place answered on that phone / drop it | drop it | that place was chosen by someone else; the adopted child keeps the place its own answer gave |
| The table of age lines | store the place only / one table where every place gives 13 | the table | your words: "so we can then change the age-line by the location"; about 25 lines |
| The two new rows at large text | the system picker (long names were cut) / a row that wraps | the row that wraps | you do not want text cut; checked in three languages at the largest size |
| The two existing rows (month, year) | fix them with the same helper / leave them | left them | it changes how they look, and you said no more label work before release; it waits for your word |
| A check of the rules | trust the reading / run it | ran it on the local emulator | 9 cases; it also showed the list problem named below |

**New English texts on the age screen (Spanish and French follow them):**
- Under the title: "Select the month and year you were born, and where you live."
- Labels: "Home country", "Home state or province". Placeholders: "Select country", "Select state or province". Last country row: "Somewhere else".
- Note: "Your birth month and year are used only to set up your experience. We never ask for your full birthday. Your home state or province is saved with your profile."

**Required before release, not built (legal):**
- The parent's review of a child's data must show the home state (one server line, one app row, a deploy).
- The parent e-mail, the consent card and Privacy section 12 must name it; "We do not collect a child's location" must be reworded.
- The list of player records: on the local emulator any registered account could list records by home state, a child's included. This is finding R-1 of today's security report. The fix is a rules change.

## Apple's age check (SRS L47), built and HELD (2026-12-19 (about 19:25 EST))

Your go: "Yes build", "at age screen only", "indicate the error if contradictions happen". The change is ready as a patch (`.claude/patches/l47-apple-age-check.patch`) and is NOT in your tree. It goes in when you tell me the "Declared Age Range" capability is ticked on the App ID (duty F29). I run the whole unit target again that day.

| Question | Options | I chose | Why |
|---|---|---|---|
| How long to wait for Apple | one limit on everything (the design said "a few seconds") / a limit only on Apple's silent first question | 5 seconds on the silent question, none on Apple's own sheet | a limit on the sheet would move the app on underneath a sheet the person is still reading, and the next screen could then fail to open |
| The player leaves the screen while Apple is asked | record the answer when Apple replies / record nothing | record nothing | before this change Back or Cancel recorded nothing; it stays that way |
| What a contradiction clears | month, year and place / month and year | month and year | the place was not contradicted |
| How the line looks | red error text / the brown of the note with a symbol | brown with a symbol | the app has no error colour; a state must not be shown by colour alone; VoiceOver reads it out |
| The existing `submit()` | make it wait for Apple / leave it and add a step before it | left it | the debug switch and every existing test keep working unchanged |
| An iPad app on Apple Vision Pro | ask Apple there / skip | skip | Apple's framework is marked unavailable there; not verified, one line |
| Landing | commit now / hold | hold | without the capability your phone build probably fails to sign (my inference) |

**The whole unit target on the patch:** 2,679 tests, 1 failed. The failure is in the sync suite known to depend on timing; alone it passed three times in a row, and this change does not touch sync.

**Changed from the design you saw:** the time limit (first row).

## Apple's age check landed; the two older rows fixed (SRS L47, L110) (2026-12-20 (about 08:49 EST))

**Your words:** "1. Done" (the capability). "2. Yes fix the row with the helper." "3. Unsure what you are asking here." "4. I will do that in that chat window."

**In your tree:** `59fcf3af` Apple's age check (the held patch, unchanged). `5d6c3caa` the birth month and birth year rows (two files: the screen and one guard test).

| Question | Options | My choice | Why |
|---|---|---|---|
| Land Apple's change on the earlier test run, or run again | the earlier run (one failure in the timing-sensitive sync test) / a new whole run | a new whole run on the exact tree | I had said I would; it passed: 2,679 tests, 0 failed, 1 skipped by design |
| The small inset at the right of each choice | keep / remove | keep | removing it would move the country and state rows you already have; you did not ask for that |
| A guard test for the rows | none / one that reads the screen's code | one, with three checks | it fails when a row goes back to the system picker (tried twice); a fourth check that depended on indentation was dropped on a reviewer's note |
| Uneven rows in Spanish and French at the default size (see below) | leave / one rule for the whole card | leave | nothing is cut; one rule would also change the two rows you already have: your word |
| Two comments that still said "pickers" or pointed at the old rows | leave / correct | corrected | they would have been untrue after the change |

**What the two rows look like now:** the same as the home country row. English at the default size: label on the left, choice on the right, as before. At the largest text size: label on top, choice under it, each row as tall as its text. Before and after pictures: `.claude/studies/2026-12-20/age-rows-shots/`.

**Seen, not changed, for your word (not urgent):**
- Each row decides for itself whether the choice stands beside the label or under it. In Spanish at the default size the month row is stacked while the year and country rows are side by side with the choice on two lines. In French all rows start stacked and a row moves beside its label once a short value is picked. Nothing is cut. One rule for the whole card (side by side at ordinary sizes, stacked at the large ones) is about 6 lines and changes all four rows.
- Older than this work: at the largest text size the Back button of the first-run screens floats over the scrolled content.

**Your question 3, the App Privacy answer, in plain words:** in App Store Connect there is a form called App Privacy where you tick what the app collects (it becomes the privacy label on the store page). The app carries a file that says the same. Both already say "Coarse Location", because analytics and ads see a rough location. The home state is also a rough location of the player, so it needs no new entry: only one more tick under Coarse Location, the purpose "App Functionality". If you say yes, I add that one line to the app's file, and you tick the same box when you fill in the form (your hand list, 2.5b). Yesterday I wrote this as if it were a new entry; that was wrong.

**Tests:** Apple's change alone: whole unit target 2,679 tests, 0 failed. With the rows: targeted 109 tests passed; whole unit target 2,680 tests, 0 failed (run on the exact tree that landed). Three reviewers on the rows: nothing blocking. Simulator: English, Spanish and French at the default and the largest size, English also one size smaller; the year list scrolls and a year far down can be chosen; Apple's real call still runs and the flow goes on. Not run: a real phone.

## The privacy line, one layout for the age card, the home state in the parent's review (2026-12-20 (about 09:41 EST))

**Your words:** "1. Yes to the privacy line." "2. I like that, either all are stacked or a row.  Do it." "3. I can't find that setting but I have pushed up a new build." "4. Build."

**In your tree:** `d9c9ae80` the privacy line. `cd0ae451` one layout for all four rows of the age card. `219b3d2b` the parent's review shows the home state (server and app). The function `getChildDataInventory` is deployed to dev.

| Question | Options | My choice | Why |
|---|---|---|---|
| Where "large" starts for the age card | at the accessibility text sizes / earlier | at the accessibility sizes | at the largest ordinary size the longest French row still reads side by side (picture); this is the system's own line between ordinary and large |
| What decides the layout | what fits, for the whole card / the text size | the text size | "what fits" would flip the whole card each time a value is picked or the state row appears |
| The parent's label in Spanish and French | reuse the age screen's label ("…donde vives", "…où vous habitez": addressed to the player) / a new one | new: "Estado o provincia de residencia", "État ou province de résidence" | a parent reads about the child, not about themselves |
| "Somewhere else" on the parent's screen | show the stored word `other` / the age screen's "Somewhere else" | "Somewhere else" | the stored word means nothing to a parent |
| A limit on the value's length on the server | add one / none | none | it is treated like the name and the avatar beside it; a check of what may be stored belongs to the rules work |
| The export file | leave it / add the line | added | the export says what the screen says (the file's own rule) |
| The inset at the right of each choice | keep / remove | keep | unchanged from this morning |

**The new texts (your eye, please):** "Home state or province" / "Estado o provincia de residencia" / "État ou province de résidence".

**Your decision, found on the way:** the parent's review screen ends its "What we keep" section with "No ads, no location collection, no search visibility, and no friends. Child accounts play only inside your family." The home state row now stands directly above that sentence (picture `parent-review-en-default-sample-data.png`). Options: (A) change that one sentence now, in three languages, to "No ads, no GPS location, no search visibility, and no friends." (my wording, yours to change); (B) leave it for the wording pass after the first TestFlight push, as your rule says. My recommendation: A, because the two lines contradict each other on one screen a parent reads for exactly this purpose; it is one sentence in three languages, no code.

**Point 3, the setting:** the path I gave you was two levels short. Settings, Developer, Sandbox Apple Account (sign in with a sandbox tester if none is shown; one is created in App Store Connect, Users and Access, Sandbox), tap the account, Manage, scroll down, Age Assurance. Your phone build of this morning is signed with the capability, so signing works.

**Tests:** whole unit target on each of the three exact trees (2,680, 2,681, 2,685 tests, 0 failed); server 1,761 passed, rules 240 passed; eight mutations caught; three reviewers, nothing blocking. Looked at on my simulator in three languages. Not run: the row with a real child's home state from a second device; a real phone.

## 1 B built (SRS L121); the sentence on the parent's review changed (2026-12-20 (about 10:48 EST))

**Your words:** "1. Yes to 1B scope." "2. It is not directly under home state. It's below the card that includes it.  Yes, approve the change." (You are right: the sentence stands below the card, not under the row. Corrected in the records.)

**In your tree:** `9bcdec40` the sentence, three languages. `6db05a50` 1 B, server only. Deployed to dev: `setFamilyMemberChildStatus`, `confirmParentalConsent`.

| Question | Options | My choice | Why |
|---|---|---|---|
| Where the new step runs inside the mark | before the trip check / last | last | a failure of the new step can then never stop another child protection; at a mark a failure shows as an error and the repeated mark runs it again |
| Which finds are read | the player's own (by who uploaded them) / also events that only name the player | the player's own | only a find can carry a place, and the server makes the uploader its owner; the second query would read more and find nothing |
| Spanish and French of your sentence | "sin ubicación GPS", "aucune localisation GPS" / "ubicación precisa", "localisation précise" | GPS, as in your English | your approved wording, word for word |
| A guard against two changes at the same instant | add one / none | none | it needs a deletion or a trip removal of the same player in the same second; the repeated mark repairs it |
| Players already marked on dev | clean them by hand / leave | leave | test data; a hand change of dev data needs your word |

**Changed from the scope you approved:** nothing in what it does. One detail of where it runs (first row).

**Tests:** server 1,767 passed, rules 240 passed; the step also run on the local Firestore emulator through the real server library; seven mutations caught; three reviewers, nothing blocking; whole iOS unit target 2,685 tests, 0 failed, on a quiet machine. Not run: a real mark on dev of a member who has finds with a place (needs two accounts in one family).

**For production (your checklist 3B, unchanged order):** indexes first, then functions. I read that the index this step needs is not on production yet; it comes with the indexes deploy that is already on your list.

**Found on the way:**
- YOUR DECISION (app code): in a child session on a phone where location was already allowed (a member who is marked later), opening the large map still asks iOS for the position. A reviewer read that it is not shown, saved or sent. About three lines in the app would stop the request. My recommendation: do it, since the sentence now says "no GPS location".
- FOR YOUR SECURITY CHAT: one point in the gameplay upload path, sent to you as a separate task; no details in this file because the repository is public. **2026-12-21: fixed on your word ("Land it"): `d68434a1`, deployed to dev by name (`appendTripActivityEvent`); production gets it with its first functions deploy.**

**The sandbox account:** Apple's pages that I could read do not cover the verification e-mail or "cannot connect". My reading: the e-mail is about the tester account, so sign in with the tester's own address and the password you set for it (check the link is on apple.com first); "cannot connect" most likely means it is not verified yet.

## A child session never asks iOS for the position (2026-12-20 (about 12:22 EST))

**Your words:** "Yes block the large and small map asks. We also should disable the toggle switches if a child account. But that is post mvp." "YOU Are always allowed to make a second simulator if needed for a test." "Explain what issue 2b is solving a but more clear so I understand the need."

**In your tree:** `79d12979`, app only, one file and its tests.

| Question | Options | My choice | Why |
|---|---|---|---|
| Where to block | in each map screen / once, in the one place every screen goes through | once | one guard covers the large map, the start after a permission grant, route tracking and the fix used when a find's place is saved; nothing can be forgotten |
| Which sessions count as a child here | only sessions known to be a child / every session where location is held off | every session where location is held off | the same rule every other location switch already uses; it also covers the time before the app knows the answer |
| A position already in memory | keep / drop it at a refused ask | drop | a child session should hold none |
| Updates already running at the moment a member is marked | stop them too (about four more lines and a test that is hard to make steady) / leave | leave, and tell you | it needs the large map to be open at that very moment; the position stays in memory and is not shown, saved or sent; it ends when the map closes |

**What I learned while doing it:** the small map never asked by itself; it only draws what is there. The request without a child check was the large map's.

**One side effect, rare:** while the app does not yet know whether the player is 13 or older (for example the first start after a reinstall while offline), location is held off anyway. In that state the large map no longer fetches the position in the background. If the state clears while the map is open, the blue dot appears only after the map is opened again.

**Tests:** 170 tests in the location suites, four mutations caught, two reviewers (nothing blocking), whole iOS unit target 2,689 tests, 0 failed. Not run: a phone.

**After MVP on your word:** the location switches for a child account (SRS L124).

**2 B:** explained in chat on your request; no yes yet; nothing built.

## 2 B: before consent a child's phone sends nickname and avatar only (SRS L121) (2026-12-20 (about 13:55 EST))

**Your words:** "2B: Lets do the full server and app work. I want to be done." "tested Apple Age gate. I got no sheet asking me to share. But otherwise both tests passes." "Does apple pop-ip list need to come? It seems to be working fine to me."

**In your tree:** the server half, `a0eb9c4a`, deployed to dev. **Not yet in your tree:** the app half (nine files). It is built and tested and waits for one check that needs you: the consent e-mail sent to your +claude2 address at about 13:39 EST. After you press it I read on dev that the child's full profile went up, and then it lands.

| Question | Options | My choice | Why |
|---|---|---|---|
| Which values go up before consent | none / nickname and avatar / everything as before | nickname and avatar | the family's adult must see who is asking; the server needs nothing else of such a child |
| How the phone remembers that the rest is still owed | a new stored flag / the mark the profile row already has (`needsSync`) | the existing mark | no change to stored data, no new schema version |
| When a server copy would overwrite the phone's values | let it / keep the phone's license style and the mark while the rest is owed | keep | otherwise the one value a child can really lose (the license style) is replaced by the server's empty one |
| How to know "this is a child" at app start | the session service / the three stores keyed by the account id | the stores | at app start the session's user is not set yet; my first design used the session service and three checkers showed it fails there |
| When the full profile goes up | first / last in the consent recovery; waited for / started and not waited for | last, not waited for | the gameplay recovery, streak and XP steps must never wait on a slow profile write |
| The older, narrower check in the settings writers | leave both / one check | one | the older one could no longer be reached and its comment was no longer true |
| Device details on a child's log rows | keep / leave out for a child without consent | leave out | these rows are kept without limit |
| The second simulator | wait for your click on a new one / the idle iPad simulator from the store pictures | the iPad simulator | you did not answer the access request; that simulator was already allowed and unused since 12 December. Its old store-picture build is replaced by the test build |
| The captain for the walk | the test parent of the first test family / a second test account with a new family | a new test family ("Walk2B1220") | CORRECTED 2026-12-20 (about 13:56 EST): I first wrote that the first family's captain is your own dev account. That was wrong: it is the test parent on your +claude address; I misread my own accounts note. The new family did no harm and stays on dev |

**What the walk on dev showed (child on the iPad simulator, adult on mine):** after the age screen, the family code and "Accept", the child's record holds the nickname, the avatar and the server's own marks, nothing else; the three log rows carry no device details; restarting the app twice, changing the avatar and flipping two switches while waiting changed only the avatar on the server.

**Side effect found in the walk:** while a child waits, the "Streak Reminders" switch falls back to On at the next start. Its value lives in memory and on the server only, and the server write now waits for consent. A child who plays without a family already had this before today. Reminders are not delivered to a child without consent anyway. After-MVP list; the smallest fix would keep the value on the phone.

**Not covered, your call:** when a child who already has consent moves to a new phone, the row for that step still keeps the new phone's device details.

**Found on the way, older than this work:** while the Family screen is open the app keeps one processor core busy (seen for a captain with one open request; the build from before 2 B does the same). A task chip is waiting for you. UPDATE 2026-12-20 (about 16:35 EST): found and fixed (commit `ade9546d`, one file): the screen created a new sign-in service every time it was rebuilt, and each new service caused the next rebuild. Twelve Family, gate and child-protection suites (114 tests) passed and the measured loop is gone (1,273 rounds in 5 seconds before, 0 after); not run on a real phone. Beside it, in the achievements code (yours, unchanged): the celebration refresh restarts itself about 12 times a second on every screen; a two-line suggestion is with you. UPDATE 2026-12-20 (about 17:10 EST): the achievements refresh is fixed too, on your word (commit `1d985862`, two files): the progress of an unlocked achievement is saved only when it rises. In the real app each saved achievement was written 342 times in 30 seconds before and 0 times after; 151 tests of sixteen suites passed; not run on a real phone. Known side effect, not checked further: the old loop also saved every other pending change in the app about 11 times a second; a change made without its own save now waits for the automatic save. UPDATE 2026-12-20 (about 17:30 EST): the side effect is tested, on your question. Plates, XP and the trip end are saved in the same step: the app was killed about 2 seconds after a find and after End Trip and nothing was lost. Three places change a row without their own save (the license style when the Profile screen opens or a style is tapped without Done; two family flags on your own row when the Family screen finds the family gone; one repeat write of the family name). iOS writes such a change after about 15 seconds, or at once when the app leaves the foreground; only a crash inside that window loses it, and all three come back by themselves. Your call: own saves for these three now, or on the later list. I should have tested this before the commit, not after.

**Tests:** server: types clean, 1,770 unit tests, 240 rules tests. App: whole unit target 2,701 tests, 0 failed, 1 skipped by design. Seventeen deliberate faults (seven server, ten app) were all caught. Four reviewers, nothing blocking. Not run: the consent step on dev (waits for your click), a real phone.

**Added 2026-12-20 (about 14:04 EST): 2 B is finished.** You pressed the consent e-mail at about 14:01. Within about 25 seconds the test child's record on dev went from six keys to the full profile, sent by the child's phone, and the child's screen left the waiting state. After the next start the login date moved and the settings went up again. The app half is now in your tree: `83f6dafa`. On the adult's side the screen "Child privacy" shows the child's home state (Colorado) from real saved data. Not run: a real phone; a decline by the child on dev; a consent that arrives while the child's app is closed (unit tests only).

## 4 B: trips nobody else played are deleted with the account (SRS L121) (2026-12-20 (about 15:13 EST))

**Your words:** "1. Keep it as you recommend 2. Keep it as you recommend. 3. All deletion aths should do this. 4. Change the copy as you suggst." Then: "Mark the consequence as postmvp item." and "The new sentence is good for guest delete."

**In your tree:** server `de232e5a`, app copy `45680bda`. Dev runs it (eleven functions, deployed by name from your tree).

**One thing differs from the scope you read, and you should know it.** The scope said the trip is removed whole. What is built: everything in the trip is removed (games, finds, side records, settings, member rows), and the trip's own record is replaced by an **empty marker**. The marker holds two values: the placeholder id that deleted accounts already leave in shared trips, and a flag. No name, no dates, no finds. Why: two reviewers showed that with the record gone, a phone that is still signed in could upload the trip again under the real account, and nothing would ever delete it. That can be your own phone in the last seconds of the deletion, a second phone, or a child's phone after a parent deleted the child. With the marker the server's existing ownership check refuses that upload. The policy sentence should therefore say "the content of a trip only you played is deleted"; the wording pass gets a note.

| Question | Options | My choice | Why |
|---|---|---|---|
| The trip's own record | remove it / replace it by an empty marker | marker | see above; removing it opens a way for the trip to come back for good |
| Where the upload guard sits | in the "first upload" branch only (the first design) / in the two upload calls, next to the check that already reads the account | the two calls | a reviewer showed the first place missed an upload that still finds the trip |
| What counts as "someone else" | member rows and events only / also settings rows, the roster on the trip, and invite rows | all of them | a cancelled trip loses its events, so a player who left or an open invite was visible only in the other places; this also follows your answer 1 |
| An empty value in an event | counts as another person / does not | does not | otherwise a solo trip with one odd event would survive |
| Side records of games and finds | leave them to the later sweep / delete them with their game or find | with it | the later sweep finds them only if they carry the account id |
| Order inside the delete | watermark rows first / member rows first | member rows first | once the member row is gone the call that writes watermark rows is refused |
| The count in the deletion log row | trips and finds / trips only | trips only | one number is enough; no ids |
| The guest sentence | keep "A trip you started that is still going will end." / drop it | drop | a guest cannot invite, so a trip a guest started is always solo and is deleted, not ended |

**Known narrow gaps, not closed** (each needs a second action in the same fraction of a second, or an account that has been inactive for years):
- The three nightly deletions (36 months inactive, the removed child after 12 months, a child who never got consent) do not set the deletion mark, so the upload guard does not cover them.
- An invite sent, or a fairness acknowledgement written, by the departing account at the very moment its own deletion removes that trip can leave one row under the marker.
- An upload call that began before the deletion started and ends after it finished could write the trip's record again.

**After MVP on your word:** an account whose deletion stopped half way cannot upload trips until the deletion is finished. I told you "cannot upload"; exactly: the phone files the refused finds as refused for good, so finds made in that state never reach the server. Nothing lifts the mark except finishing the deletion.

**One more sentence, your word needed (not changed):** the delete screen for signed-up accounts still says "Trips you played stay on our servers for the other players, with your account replaced by an anonymous placeholder they see as “Former player”. A trip you started that is still going will end." It is true as written (a solo trip has no other players) but does not say that solo trips are deleted. I suggest the same opening, "Trips only you played are deleted.", in three languages.

**Tests:** server: types clean, 1,805 unit tests, 240 rules tests. App: whole unit target 2,701 tests, 0 failed, 1 skipped by design. 26 deliberate faults: 25 caught, one changes nothing observable. Two review rounds. The local database emulator with the real SDK. A real deletion on dev: a new guest with a running solo trip and two finds; after "Delete My Account" only the empty marker is left.

**Not run:** a signed-up account's deletion on dev, a parent deleting a child who has a solo trip, a shared trip on dev, a second device trying to upload after the deletion, the nightly jobs.

**Added 2026-12-20 (about 15:31 EST):** on your word ("YES ADD the one sentence for signed up users.") the delete screen for signed-up accounts now starts with "Trips only you played are deleted." in three languages (`9be74f5d`). I added only that sentence; the rest of the text is unchanged.

## 5 B: the 36-month deletion reaches accounts it could not see (SRS L121) (2026-12-20 (about 16:19 EST))

**Your words:** "Build 5b and the rest in parallel.  Ask me any questions you need." Then your questions whether such records exist at all and whether it could wait; then: "land 5B now then."

**In your tree:** `2ae760b6`, server only. Dev runs it.

**What it does:** the nightly 36-month job has a second step. It goes through the sign-in records and reads the times Firebase itself keeps: when the record was made, the last sign-in, and the last time the app renewed its sign-in. If the latest of these is older than 36 months and the account has no profile, or a profile without a readable last-use date, the normal account deletion runs. Accounts that have a last-use date are handled by the first step exactly as before.

| Question | Options | My choice | Why |
|---|---|---|---|
| Which date to trust | a date the phone sends / a new server stamp on each profile / Firebase's own times | Firebase's own times | only they exist for a sign-in record that has no profile; the phone cannot move them back; no app change, no rules change, no index |
| A new nightly job | new job / second step in the existing one | second step | no new function to deploy or to forget |
| What "used" means for these two kinds | only sign-in and app start (the published wording) / anything Firebase saw, renewals included | anything Firebase saw | it is the only clock there is for them; it keeps such an account longer than the text says, never shorter. Told to you; the wording pass says it |
| If Firebase stops sending the renewal time | go on with the other two times / delete nothing | delete nothing | without it a guest who still plays looks unused since the install day |
| The dev switch that shortens the window | also shortens the second step / never below 36 months | never below 36 months | a zero window would delete every such account, in use or not |
| One account whose deletion fails | stop the run (as the first step does) / go on | go on, at most 25 failures a night | the list comes in the same order every night; one bad account would block all behind it for good |
| The first step fails | skip the second / still run it | still run it | the first step's error is logged and is still the run's result |
| Check the sign-in record once more right before deleting | yes (one more call per deletion) / no | no | the first step has the same gap; it needs a person to return in the very minutes of the nightly run after three years away. Written down as known |

**Seen on dev:** I had the dev scheduler run the nightly job once. The new step listed all 153 sign-in records, the renewal time is delivered, nothing was idle, nothing was deleted, the run ended fine after about 4 seconds.

**Known and left:** a profile whose date is a plain number, or lies in the future, is reached by neither step (the rules let a phone write such a value; the app never does). Beyond 50,000 sign-in records the step needs a stored position.

**Tests:** server types clean, 1,836 unit tests, 240 rules tests; 25 deliberate faults, all caught; three reviewers, nothing blocking. Not run: a real deletion by the new step (no dev account is 36 months old).

## The policy wording pass (SRS L121, L122) (2026-12-20 (about 16:55 EST))

**Your words:** "\"the rest\" meant whatever else is on your list to get done." Your four wording answers. "Gotcha.  Fix all that is needed." "Please make all website changes to the main branch going forward." "Check that all branches of the website changes have been merged to main, so we don't lose any work."

**In your tree:** `815ecd44` (app texts, consent card, consent e-mails and pages, three languages) and `e50ec4c7` (retention policy file, my duty rows). **Website:** `f02f02b` on `main` of your website checkout, not pushed. **Dev:** all functions deployed.

**What you read:** `.claude/studies/2026-12-20/policy-wording-what-changed.md`: only the English that is new or different from what you read on 19 December.

**My choices**

| Point | What I chose | Why |
|---|---|---|
| Who can read a child's home state | One sentence everywhere: family members "can see the nickname, avatar, and scores"; "Their apps can also read the rest of your child's profile, including the home state or province." | Your answer 2: the text must be correct. The screens show it only to the parent, but family members' apps can read the profile record |
| The empty record of a deleted solo trip | "an empty record holding a placeholder in place of the account", without the word "anonymous" in these new sentences | We can trace the placeholder back through our own deletion record. The older "anonymous placeholder" wording is still on your list for the lawyer; the delete screens keep the sentences you approved |
| Device details and children | The texts name the two kept records that hold none (the record that a child asked for consent; the deletion after a child turned down an invitation) | "None for any child without consent" would be untrue: a member an adult marks as under 13 counts as consented on the server until confirmation, and a signed-up child who deletes the account still has them on that record. No code change |
| The 36 months for accounts with no last-use date | Said outright in Privacy section 9: for those, any sign-in or sign-in renewal our sign-in service recorded counts | That is how 5 B measures it; it keeps such an account longer than the old sentence said, never shorter |
| A marked player whose adult never confirms | "deleted 36 months after its last recorded use, or later, unless it is deleted sooner" | Your 3 A; the nightly job handles a limited number a night, and the player or a parent can delete sooner |
| Nightly limit in the Retention page | "a limited number of accounts each night" instead of "at most 25" | With 5 B's second step the number is no longer 25 |
| Apple's age check | Described in section 2 with your purpose, and named in Apple's line in section 7 | Your answer 3 |
| The home state's name | One phrase: "the home state or province given with the age" | Same fact, same words everywhere |
| Dates | December 20, 2026 on Privacy, Terms and Retention, app and website | The day the texts changed |
| Spanish footer label on the website | "Términos de Servicio", as the page title and the app say | It differed in one place |
| Not taken | A sentence on the child-removal dialog; an extra consent-card sentence about a child returning with an older account; a public sentence about records the 36-month check cannot read (it is in the retention policy file) | Smallest change; none of them is needed for the texts to be true |

**Website branches, checked on your word:** every branch of the website repository is contained in `main`. One branch (`start-trip-link`) holds one commit under another id; `main` has the same change as `b4d5224`. No stash, no uncommitted work in the three website work trees.

**Yours to do:** "Push origin" for the website; the production functions deploy carries the consent e-mails; the consent version labels at release (duty F13).

**Not run:** a consent e-mail really sent on dev with the new text, the pages in a browser, a phone.

## Quebec's age line is 14 (SRS L110) (2026-12-20 (about 17:35 EST))

**Your words:** "For now build, test and commit the Quebec 14, and any other ages we need to do different things for."

**In your tree:** `5228a5a6` (8 files). Dev: the two functions that check the parent's date are deployed by name (`approveFamilyJoinRequest_CaptainStep`, `setFamilyMemberChildStatus`).

| Question | My choice | Why |
|---|---|---|
| Other places | None | Only Quebec has a different number in force that the app's own line has to meet. Mexico is an open lawyer's question and would change what players of 13 to 17 may do, so it needs your word |
| The parent's date limit | One limit for every place: 14 years | The server does not know a child's place before consent; one more year in the list harms nobody |
| How the limit follows the table | A fixed number, with a test that fails when the table goes higher | The reviewer's option, computing it from the table, is one more change for no gain today |
| The texts that say 13 | Not changed | Your go was for the line; the texts are wording you have not seen |
| The look on a simulator | Not done | Both simulators I may use were busy with other sessions; the tests go through the real screen model |

**Not run:** a simulator, a phone, Apple's real answer with 14, a call to the two functions after the deploy.

**Yours to decide:** when the Quebec texts are done (required before a public release in Canada; SRS L110 lists the four places where it matters); the lawyer's questions; the teen account (after MVP on your word, SRS L125).

## The consent version labels are dates (duty F13, SRS L121) (2026-12-20 (about 18:31 EST))

**Your words:** "For the consent version it should always be by date. And the current version is what all of them should be changed to. Keep them the same on dev and production as you have been. Yes make the changes now. Commit if you feel the test cases have satisfied that it works. We should be updating it every time the test changes so using old dates is silly. The minimum should be the current dates version, as we are changing the policy text today."

**In your tree:** `ebab1c71`. **Dev:** all functions deployed; one real approval seen with the new labels.

| Question | Options | What I chose | Why |
|---|---|---|---|
| What does "by date" look like | the date alone; the date with a short name after it (as before) | the date alone, `2026-12-20` | Your words "always be by date". Nothing in the code needs the name part |
| Which labels | only the four whose text changed that day; all five | all five, the guardian sentence too | Your words "the current version is what all of them should be changed to". Its text did not change; the label now says the wording in force that day |
| The Terms label | leave (it was never in the old duty); set | set | The Terms changed that day (sections 2, 4, 15) |
| A request that was waiting before the change | refuse it at the parent's click; let it confirm with its own labels | let it confirm (the code already did); one new test holds it | The record must name the wording the parent was actually sent |
| The old literals in the rules-test seed documents | change; leave | left | Nothing compares them, and the security session was editing that file |
| A guard that fails when a text changes without a new label | build now; not now | not built | You named the label change only. The lock tests already stop a text change from going unnoticed; they cannot check the date |

**What it changes for you:** a build from before this commit is refused on dev when a captain approves a child or marks a member as a child ("To approve a child, first update RoadTrip Royale to the latest version."), until that device is rebuilt. Your phone, your wife's phone and the tablet are in that state now. Nothing else is gated by the label.

**Two questions for you, neither urgent**

1. If a text changes twice on one day, both wordings carry the same label. Accept that, or add a suffix for a second change after release?
2. Do you want a test that refuses a text change unless the label changes with it?

**Not run:** a phone; the refusal of an old build on a device (unit-tested only).

## The guard: a text cannot change without its date label (SRS L121) (2026-12-20 (about 19:01 EST))

**Your words:** on two changes in one day: "Yes that's fine. We won't have a new app version to change the number they saw. Unless we do remote config later". On the test: "jf that test can be made then yes add it".

**In your tree:** `e3ff7497`, tests only. Nothing to deploy.

| Question | Options | What I chose | Why |
|---|---|---|---|
| How can a test know a text changed | a hand-kept list of labels and hashes; the repository's own history | the history (the test asks git) | A hand-kept list can be overwritten without anyone noticing. The history cannot |
| What exactly is refused | "the label must move in the same commit as the text"; "the label must not be older than the last change of its text" | the second | With the first, one mistake in the history would keep the test red for ever (my first version did that; the reviewer caught it). With the second, setting the label to the current day puts it right |
| Two changes on one day | refuse; allow | allowed | Your answer |
| The two policies had no recorded hash at all | leave the policies to the date line only; add a lock on their sentences | added the lock (`policyTextLock.test.ts`) | Most text changes are policy sentences. Without it the guard would have covered three labels of five |
| What the policy lock counts as a change | every literal in source order; the set of sentences | the set of sentences, each once, without the shared button word "Done" | So that moving code inside the screen, or a Spanish fix to "Done" somewhere else, does not ask for a new policy date |
| Which day a commit has | the day it was written (author); the day it entered the history (committer) | the author day | A rebase re-stamps the committer day of every commit and would ask for new labels everywhere |
| A guardian sentence change | its own label only; the consent card label too | both | The app sends only the consent card label; the note in the code already said "change both" |

**What it does not do** (yours to know): it speaks only when the server tests are run; it does not check the website; it does not lock the order of the policy sentences or how a screen arranges them.

**Not run:** the whole iOS unit target (no app file changed).

## The Quebec texts, way A (SRS L110) (2026-12-20 (about 19:35 EST))

**Your words:** "Sounds like COPPA requires us to do A." "Go with your text changes proposed for the Quebec policy (just the law, etc)". On the before-consent sentences: "Yes those changes are fine."

**In your tree:** `26f607aa` (25 files). Dev: four functions deployed by name. **Website:** `4902a68` on `main`, not pushed.

**What you can read:** `.claude/studies/2026-12-20/quebec-texts-what-changed.md`: every English sentence that changed, before and after.

| Question | My choice | Why |
|---|---|---|
| The e-mail for a member an adult marks | One sentence for everyone, both numbers; your Quebec sentence is not used | That e-mail goes out before that consent is given, through the mail provider; the Quebec form would have sent a fact about the child's place out first. You can have it back |
| Where the member's number comes from | The adult's phone works it out from the member's saved home place; the server reads no place | Nothing new sent or stored; no server table, no new trigger |
| No place known | The text names both numbers | Never a wrong number |
| Eleven policy sentences not in the file you read | Changed by the patterns you approved | Otherwise the policy stays untrue for Quebec; all of them are in the file above |
| The website's waitlist line | Names both numbers | The Retention page says what that line asks |
| The follow-up notice's first line ("U.S. law (COPPA) requires this second notice") | Not changed | New wording you have not seen; yours to decide |
| A second read of each managed member's record when the family settings sheet opens | Left | One read per member; taking it from the first read is a larger change |
| The look on a simulator | Not done | Both simulators I may use were in use by other sessions |

**Not run:** any screen in any language or text size; a consent e-mail really sent; the consent page in a browser; a phone.

**Yours:** "Push origin" for the website (and the Vercel step); a look at the approval sheet and the member screens on your phone; the follow-up notice's first line; whether the Quebec sentence comes back in the marking e-mail; rebuild the dev phones (the consent card text changed).

## The teen account, built and held for your approval (SRS L125) (2026-12-21 (about 09:00 EST))

**Your words:** "Yes build teen accounts. Do not commit, I need to approve it as it's a large change." Your four answers of the same night (ads on except New York; the streak stays; the month on the server; Apple wins when it says younger).

**Not in your tree.** Patch `.claude/patches/l125-teen-account.patch`, website `.claude/patches/l125-teen-website.patch`; summary `.claude/studies/2026-12-21/teen-account-for-approval.md`.

| Question | My choice | Why |
|---|---|---|
| A new kind of session for a teen, or a small policy beside the child postures | A small policy | A new kind would touch 25 places and 133 tests and switch off purchases and search by accident |
| Where the teen month lives on the server | `users/{uid}/private/age`, owner only | The main record of a player who is not a child can be read by every signed-in player, and the month gives the birth month and year away |
| Which month wins between phone and server | The later one | The protective direction; a save from another phone can never shorten it |
| When the month is read from the server | At every session start, retried until it succeeds | A first version read it only after an unrelated write; a teen could count as an adult for a whole session |
| A teen's own tap on "allow location" while all switches are off | Goes through to iOS; nothing is read until a switch is on | A dead button was worse; the automatic requests stay blocked |
| Location switches a teen never touched, at 18 | Stay off | Stored once as off; nothing switches on by itself |
| Where the sign is shown | Its own window above the app, the XP toast pattern | An overlay on the home screen was hidden by sheets while route tracking read the position |
| Apple's range younger than a teen's own answer | Apple's month, never earlier than the answer's | Your rule: "if apple says otherwise, we go with apple" |
| After the 18th month | The month is deleted at the next use of the app | Kept no longer than needed; the text says when |
| The risk document Connecticut and Colorado ask for | Drafted, not in git; reviewed with each release that changes minors' data (duty G8) | Both laws keep it confidential |

**Not run:** any screen, Apple's real sheet, any dev deploy.
