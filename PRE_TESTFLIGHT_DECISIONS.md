# Decisions made for you before TestFlight

Started 2026-12-18 (about 08:19 EST) on your word: "Any decisions you make should be written to a new document informing me of the question, the options, which you choose and why."

How to read it: one entry per decision, newest at the bottom. Each has the question, the options, what I chose, why, and how to undo it. An entry marked **ASK** is one I did not decide: it waits for you. Nothing here is pushed, and nothing here touched production.

| # | Item | Decision in one line | State |
|---|---|---|---|
| 1 | All commits today | "Full tests" = the whole iOS unit target plus the whole server and rule suites before a commit goes into your tree | in force |
| 2 | Approval sheet (L102) | Two wording improvements in Spanish and French taken into the commit | committed `4ffe0b33` |
| 3 | Dev | After each commit that changes the server, dev gets the same code from your checkout, by name | in force |
| 4 | Location defaults (L108) | Taken up today as a seventh item, before TestFlight | being designed |
| 5 | A unit test that failed since 12 December | Fixed in the test's own table; no app code changed | committed `e6e7a3c4` |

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
