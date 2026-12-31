/**
 * SRS L140, stage 1: which marks leave the progress record, and what never does. The pure rules
 * and the failure paths. What needs a real database (the delete inside a merge write, the queries,
 * finds at the same moment) is in `emulatorTests/`: the test fake stores a delete marker as a
 * value and would hide a failure.
 */

import { afterEach, describe, expect, it, vi } from "vitest";
import { visibleAchievementCatalog } from "./achievementCatalogCore";
import { parseAchievementFacts } from "./achievementFactsCore";
import {
  EVALUATORS_READING_FIND_MARKS,
  evaluateAchievement,
  type AchievementEvaluationContext,
} from "./achievementProgressCore";
import {
  FIND_MARK_THINNING,
  RECORD_SIZE_WARNING_BYTES,
  RECORD_SIZE_WARNING_STEP_BYTES,
  approximateFirestoreBytes,
  findMarkThinningIsOn,
  findMarksToThin,
  isFindMark,
  recordIsThinned,
  askPaymentDocuments,
  askPaymentDocumentsOrNothing,
  isForcedCleanUpTurn,
  recordSizeCrossesWarningStep,
  scopesWithPaidMarks,
  thinFindMarksAfterPayment,
  thinFindMarksIfDue,
} from "./progressRecordThinning";
import {
  achievementUnlockScopeKey,
  competitivePlaceScopeKey,
  firstFindOfDayScopeKey,
  gameEndedScopeKey,
  gameFullClearScopeKey,
  lifetimeUniqueRegionScopeKey,
  tripCompetitiveFirstScopeKey,
  tripEndedScopeKey,
  tripParticipationScopeKey,
} from "./progressionCore";
import { XP_AMOUNTS } from "./progressionXpAmounts";

const DAY = 24 * 60 * 60 * 1000;
const NOW = Date.UTC(2026, 11, 30, 12);
const U = "uid1";

const at = (ms: number) => ({ toMillis: () => ms });
const daysAgo = (days: number) => at(NOW - days * DAY);
const base = (n: number, trip = "trip1") => `xp_scope|v1|${U}|${trip}|game1|us-${n}|base_region_discovery`;
const firstFinder = (n: number) => `xp_scope|v1|${U}|trip1|game1|us-${n}|competitive_first_finder`;
const keys = (marks: { key: string }[]) => marks.map((m) => m.key);

describe("SRS L140 — the owner's numbers", () => {
  it("30 days kept, at most 1,000 per-find marks, never one younger than 7 days, 200 per write", () => {
    expect(FIND_MARK_THINNING).toEqual({
      keepDays: 30,
      keepAtMost: 1000,
      neverYoungerThanDays: 7,
      removeAtMostPerWrite: 200,
      examineAtMostPerWrite: 600,
      longestRemovableMark: 300,
      thinWhenDue: 25,
      capSlack: 100,
      quietSeconds: 30,
      forceAboveMarks: 2000,
      forcedOneIn: 8,
    });
  });

  it("a per-find amount is never 0, so every per-find mark has its payment document", () => {
    // `stageXpGrantsIfAbsent` writes no document for an amount of 0. A per-find mark without a
    // document could never leave the record (and is never removed: see the emulator test).
    expect(XP_AMOUNTS.baseDiscoveryXp).toBeGreaterThan(0);
    expect(XP_AMOUNTS.firstFinderBonusXp).toBeGreaterThan(0);
  });
});

describe("SRS L140 — the switch", () => {
  const before = process.env.FIND_MARK_THINNING;
  afterEach(() => {
    if (before === undefined) delete process.env.FIND_MARK_THINNING;
    else process.env.FIND_MARK_THINNING = before;
  });

  it("is off when unset, empty or anything but 'on'", () => {
    for (const value of [undefined, "", " ", "off", "true", "1", "yes"]) {
      if (value === undefined) delete process.env.FIND_MARK_THINNING;
      else process.env.FIND_MARK_THINNING = value;
      expect(findMarkThinningIsOn(), `value ${JSON.stringify(value)}`).toBe(false);
    }
  });

  it("is on for 'on' in any case, with spaces", () => {
    for (const value of ["on", "ON", " On "]) {
      process.env.FIND_MARK_THINNING = value;
      expect(findMarkThinningIsOn()).toBe(true);
    }
  });
});

describe("SRS L140 — what a per-find mark is", () => {
  it("only the two kinds that exist once per find", () => {
    expect(isFindMark(base(1))).toBe(true);
    expect(isFindMark(firstFinder(1))).toBe(true);
    for (const other of [
      lifetimeUniqueRegionScopeKey(U, "us-ca"),
      firstFindOfDayScopeKey(U, "2026-12-30"),
      gameEndedScopeKey(U, "game1"),
      gameFullClearScopeKey(U, "game1"),
      competitivePlaceScopeKey(U, "game1", 1),
      tripEndedScopeKey(U, "trip1"),
      tripParticipationScopeKey(U, "trip1"),
      tripCompetitiveFirstScopeKey(U, "trip1"),
      achievementUnlockScopeKey(U, "border_run"),
      `return_streak_daily|v1|${U}|2026-12-30`,
      `recap_shared|v1|${U}|trip1`,
      `xp_scope|v1|${U}|trip1|game1|us-1|something_else`,
      `xp_scope|v2|${U}|trip1|game1|us-1|base_region_discovery`,
      `xp_scope|v1|${U}|trip1|game1|base_region_discovery`,
      "event-id-1",
    ]) {
      expect(isFindMark(other), other).toBe(false);
    }
  });
});

describe("SRS L140 — which marks leave", () => {
  /** The rule without the grouping, for the tests that look at single marks. */
  const ONE_BY_ONE = { ...FIND_MARK_THINNING, thinWhenDue: 1 };

  it("nothing leaves a record whose marks are all inside the window", () => {
    const scopes = Object.fromEntries([...Array(50).keys()].map((n) => [base(n), daysAgo(29)]));
    expect(findMarksToThin(scopes, NOW)).toEqual([]);
  });

  it("a mark older than 30 days leaves, oldest first; one of exactly 30 days stays", () => {
    const scopes = {
      [base(1)]: daysAgo(31),
      [base(2)]: daysAgo(90),
      [base(3)]: at(NOW - 30 * DAY),
      [base(4)]: daysAgo(29),
      [firstFinder(2)]: daysAgo(90),
    };
    // Same time: the key decides, so the order is the same on every run.
    expect(keys(findMarksToThin(scopes, NOW, ONE_BY_ONE))).toEqual([base(2), firstFinder(2), base(1)]);
  });

  it("old marks leave in groups of at least 25: 24 that are due stay, the 25th takes all of them", () => {
    const due = (count: number) =>
      Object.fromEntries([...Array(count).keys()].map((n) => [base(n), at(NOW - 60 * DAY + n)]));
    expect(findMarksToThin(due(24), NOW)).toEqual([]);
    expect(findMarksToThin(due(25), NOW)).toHaveLength(25);
    // Young marks beside them neither count toward the group nor leave with it.
    const mixed = { ...due(25), [base(900)]: daysAgo(8), [base(901)]: daysAgo(1) };
    expect(findMarksToThin(mixed, NOW)).toHaveLength(25);
  });

  it("no other kind of mark ever leaves, whatever its age", () => {
    const scopes = {
      [lifetimeUniqueRegionScopeKey(U, "us-ca")]: daysAgo(900),
      [firstFindOfDayScopeKey(U, "2024-01-01")]: daysAgo(900),
      [gameEndedScopeKey(U, "game1")]: daysAgo(900),
      [gameFullClearScopeKey(U, "game1")]: daysAgo(900),
      [competitivePlaceScopeKey(U, "game1", 1)]: daysAgo(900),
      [tripEndedScopeKey(U, "trip1")]: daysAgo(900),
      [tripParticipationScopeKey(U, "trip1")]: daysAgo(900),
      [tripCompetitiveFirstScopeKey(U, "trip1")]: daysAgo(900),
      [achievementUnlockScopeKey(U, "border_run")]: daysAgo(900),
      [`return_streak_daily|v1|${U}|2024-01-01`]: daysAgo(900),
      [`recap_shared|v1|${U}|trip1`]: daysAgo(900),
    };
    expect(findMarksToThin(scopes, NOW, ONE_BY_ONE)).toEqual([]);
  });

  it("all that may leave are listed oldest first (one clean-up takes 200 of them: the emulator suite)", () => {
    const scopes = Object.fromEntries([...Array(450).keys()].map((n) => [base(n), at(NOW - 60 * DAY + n)]));
    const leaving = findMarksToThin(scopes, NOW);
    expect(leaving).toHaveLength(450);
    expect(leaving[0].key).toBe(base(0));
    expect(leaving[449].key).toBe(base(449));
  });

  it("exactly 1,000 marks inside the 30 days stay; the 1,001st starts a clean-up down to 900", () => {
    const marks = (count: number) =>
      Object.fromEntries([...Array(count).keys()].map((n) => [base(n), at(NOW - 20 * DAY + n)]));
    expect(findMarksToThin(marks(1000), NOW)).toEqual([]);
    const leaving = findMarksToThin(marks(1001), NOW);
    expect(leaving).toHaveLength(101);
    expect(leaving[0].key).toBe(base(0));
    expect(leaving[100].key).toBe(base(100));
  });

  it("a clean-up for the cap takes every mark older than 30 days with it", () => {
    const old = [...Array(10).keys()].map((n) => [base(n, "old"), at(NOW - 60 * DAY + n)]);
    const recent = [...Array(995).keys()].map((n) => [base(n, "recent"), at(NOW - 20 * DAY + n)]);
    const leaving = findMarksToThin(Object.fromEntries([...old, ...recent]), NOW);
    // 1,005 marks: 5 over, so 105 leave, the 10 old ones first.
    expect(leaving).toHaveLength(105);
    expect(leaving.slice(0, 10).every((m) => m.key.includes("|old|"))).toBe(true);
  });

  it("a mark younger than 7 days never leaves, however many there are", () => {
    const scopes = Object.fromEntries(
      [...Array(3000).keys()].map((n) => [base(n), at(NOW - 6 * DAY + n)])
    );
    expect(findMarksToThin(scopes, NOW)).toEqual([]);
  });

  it("over the cap, the marks under 7 days stay and only the older ones leave", () => {
    const young = [...Array(1050).keys()].map((n) => [base(n, "young"), at(NOW - 2 * DAY + n)]);
    const old = [...Array(40).keys()].map((n) => [base(n, "old"), at(NOW - 10 * DAY + n)]);
    const leaving = findMarksToThin(Object.fromEntries([...young, ...old]), NOW);
    // 1,090 marks are 90 over the cap, but only 40 are old enough to go.
    expect(leaving).toHaveLength(40);
    expect(leaving.every((m) => m.key.includes("|old|"))).toBe(true);
  });

  it("a mark without a readable time and a mark longer than 300 characters never leave", () => {
    const long = `xp_scope|v1|${U}|trip1|${"g".repeat(300)}|us-1|base_region_discovery`;
    const scopes = {
      [base(1)]: "__serverTimestamp__",
      [base(2)]: true,
      [base(3)]: null,
      [base(4)]: { seconds: 1, nanoseconds: 0 },
      [long]: daysAgo(400),
      [base(5)]: daysAgo(400),
    };
    expect(keys(findMarksToThin(scopes, NOW, ONE_BY_ONE))).toEqual([base(5)]);
  });

  it("a long mark still counts toward the 1,000", () => {
    const long = (n: number) => `xp_scope|v1|${U}|trip1|${"g".repeat(300)}${n}|us-1|base_region_discovery`;
    const scopes = Object.fromEntries([
      ...[...Array(1000).keys()].map((n) => [long(n), daysAgo(400)]),
      [base(1), daysAgo(10)],
    ]);
    expect(keys(findMarksToThin(scopes, NOW))).toEqual([base(1)]);
  });
});

describe("SRS L140 — paid once only: what the transaction does with the answers", () => {
  const thinned = { fastMarksPrunedBefore: daysAgo(40) };
  const answers = (asked: string[], paid: string[]) => ({ asked: new Set(asked), paid: new Set(paid) });

  it("a record that was never thinned gets its own map back, whatever the answers", () => {
    const recordScopes = { [base(1)]: daysAgo(1) };
    const planned = [base(1), base(2), firstFinder(2)];
    expect(scopesWithPaidMarks({}, recordScopes, planned, answers([], []))).toBe(recordScopes);
    // Even an answer "paid" changes nothing: this record is read exactly as before the change.
    expect(scopesWithPaidMarks({}, recordScopes, planned, answers(planned, [base(2)]))).toBe(recordScopes);
    expect(recordIsThinned({})).toBe(false);
    expect(recordIsThinned(undefined)).toBe(false);
    expect(recordIsThinned(thinned)).toBe(true);
  });

  it("thinned, asked and paid: the mark counts as there; asked and not paid: it is new", () => {
    const recordScopes = { [base(1)]: daysAgo(1) };
    const planned = [base(1), base(2), firstFinder(2), lifetimeUniqueRegionScopeKey(U, "us-2")];
    const asked = planned.filter(isFindMark);
    const paid = scopesWithPaidMarks(thinned, recordScopes, planned, answers(asked, [base(2)]));
    expect(Object.keys(paid).sort()).toEqual([base(1), base(2)].sort());
    // The record's own map is not changed by that.
    expect(Object.keys(recordScopes)).toEqual([base(1)]);

    expect(scopesWithPaidMarks(thinned, recordScopes, planned, answers(asked, []))).toBe(recordScopes);
  });

  it("thinned: a payment document for a mark that is on the record anyway changes nothing", () => {
    const recordScopes = { [base(1)]: daysAgo(1) };
    expect(scopesWithPaidMarks(thinned, recordScopes, [base(1)], answers([base(1)], [base(1)]))).toBe(recordScopes);
  });

  it("thinned and a per-find mark was never asked about: the payment stops, it is not made blind", () => {
    const recordScopes = { [base(1)]: daysAgo(1) };
    expect(() => scopesWithPaidMarks(thinned, recordScopes, [base(2)], answers([], []))).toThrow();
    // A mark of another kind needs no answer: those never leave the record.
    expect(
      scopesWithPaidMarks(thinned, recordScopes, [lifetimeUniqueRegionScopeKey(U, "us-2")], answers([], []))
    ).toBe(recordScopes);
  });
});

describe("SRS L140 — a failure of this change never costs a payment", () => {
  const before = process.env.FIND_MARK_THINNING;
  afterEach(() => {
    if (before === undefined) delete process.env.FIND_MARK_THINNING;
    else process.env.FIND_MARK_THINNING = before;
    vi.restoreAllMocks();
  });
  /** A database that fails at the first touch. */
  const broken = {
    collection: () => {
      throw new Error("the database is down");
    },
    runTransaction: () => {
      throw new Error("the database is down");
    },
  } as never;

  it("an event that plans no per-find mark asks nothing at all", async () => {
    const answers = await askPaymentDocuments(broken, U, [
      gameEndedScopeKey(U, "game1"),
      tripEndedScopeKey(U, "trip1"),
      lifetimeUniqueRegionScopeKey(U, "us-ca"),
    ]);
    expect(answers.asked.size).toBe(0);
    expect(answers.paid.size).toBe(0);
  });

  it("a question that fails gives the trigger no answers instead of an error", async () => {
    // The refused-late path lets the error through: the phone sends that find again.
    await expect(askPaymentDocuments(broken, U, [base(1), firstFinder(1)])).rejects.toThrow("the database is down");
    const answers = await askPaymentDocumentsOrNothing(broken, U, [base(1), firstFinder(1)]);
    expect(answers.asked.size).toBe(0);
    // A record that was never thinned is then paid exactly as before...
    const recordScopes = { [base(9)]: daysAgo(1) };
    expect(scopesWithPaidMarks({}, recordScopes, [base(1)], answers)).toBe(recordScopes);
    // ...and a thinned one is not paid blind.
    expect(() =>
      scopesWithPaidMarks({ fastMarksPrunedBefore: daysAgo(40) }, recordScopes, [base(1)], answers)
    ).toThrow();
  });

  it("a clean-up that fails is caught: the payment before it stands", async () => {
    process.env.FIND_MARK_THINNING = "on";
    const due = Object.fromEntries([...Array(30).keys()].map((n) => [base(n), at(Date.now() - 60 * DAY + n)]));
    const record = { appliedProgressionScopes: due };
    await expect(thinFindMarksIfDue(broken, U, record, "event-1")).rejects.toThrow("the database is down");
    await expect(thinFindMarksAfterPayment(broken, U, record, "event-1")).resolves.toBeUndefined();
    // Nothing to do, or no record seen: the database is not touched at all.
    await expect(thinFindMarksIfDue(broken, U, {}, "event-1")).resolves.toBe(0);
    await expect(thinFindMarksAfterPayment(broken, U, undefined, "event-1")).resolves.toBeUndefined();
  });

  it("switched off, or a record written a moment ago: the database is not touched", async () => {
    const due = Object.fromEntries([...Array(30).keys()].map((n) => [base(n), at(Date.now() - 60 * DAY + n)]));
    delete process.env.FIND_MARK_THINNING;
    await expect(thinFindMarksIfDue(broken, U, { appliedProgressionScopes: due }, "event-1")).resolves.toBe(0);
    process.env.FIND_MARK_THINNING = "on";
    await expect(
      thinFindMarksIfDue(broken, U, { appliedProgressionScopes: due, lastUpdatedAt: at(Date.now() - 5000) }, "event-1")
    ).resolves.toBe(0);
    // A record with no time of its last write is not held back by the pause rule.
    await expect(thinFindMarksIfDue(broken, U, { appliedProgressionScopes: due }, "event-1")).rejects.toThrow();
  });
});

describe("SRS L140 — a player whose finds only ever arrive in bursts is still cleaned up", () => {
  const before = process.env.FIND_MARK_THINNING;
  afterEach(() => {
    if (before === undefined) delete process.env.FIND_MARK_THINNING;
    else process.env.FIND_MARK_THINNING = before;
  });
  const broken = {
    collection: () => {
      throw new Error("reached the database");
    },
  } as never;
  const marks = (count: number) =>
    Object.fromEntries([...Array(count).keys()].map((n) => [base(n), at(Date.now() - 60 * DAY + n)]));
  // Found by trying: the rule is "the character codes add up to a multiple of 8".
  const TURN = "event-1";
  const NOT_A_TURN = "event-0";

  it("about one event in eight is a turn, and the same event is always the same answer", () => {
    expect(isForcedCleanUpTurn(TURN)).toBe(true);
    expect(isForcedCleanUpTurn(NOT_A_TURN)).toBe(false);
    let turns = 0;
    for (let n = 0; n < 8000; n++) {
      const id = `3f2a${(n * 2654435761).toString(16)}-${n.toString(36)}`;
      if (isForcedCleanUpTurn(id)) turns += 1;
      expect(isForcedCleanUpTurn(id)).toBe(isForcedCleanUpTurn(id));
    }
    expect(turns).toBeGreaterThan(700);
    expect(turns).toBeLessThan(1300);
  });

  it("over 2,000 marks the pause is not waited for, on a turn only", async () => {
    process.env.FIND_MARK_THINNING = "on";
    const justWritten = at(Date.now() - 1000);
    const big = { appliedProgressionScopes: marks(2001), lastUpdatedAt: justWritten };
    const atTheLine = { appliedProgressionScopes: marks(2000), lastUpdatedAt: justWritten };
    // Reaching the database means the clean-up started.
    await expect(thinFindMarksIfDue(broken, U, big, TURN)).rejects.toThrow("reached the database");
    await expect(thinFindMarksIfDue(broken, U, big, NOT_A_TURN)).resolves.toBe(0);
    await expect(thinFindMarksIfDue(broken, U, atTheLine, TURN)).resolves.toBe(0);
  });
});

describe("SRS L140 — the milestones that count per-find marks", () => {
  // A player with every kind of mark, so that an evaluator reading per-find marks shows it.
  const findMarks = [
    ...[...Array(60).keys()].map((n) => `xp_scope|v1|${U}|tripA|game1|us-r${n}|base_region_discovery`),
    `xp_scope|v1|${U}|tripA|game1|us-ca|base_region_discovery`,
    `xp_scope|v1|${U}|tripA|game1|us-ny|base_region_discovery`,
    `xp_scope|v1|${U}|tripA|game1|ca-on|base_region_discovery`,
    `xp_scope|v1|${U}|tripA|game1|mx-mor|base_region_discovery`,
    ...[...Array(30).keys()].map((n) => `xp_scope|v1|${U}|tripA|game1|us-r${n}|competitive_first_finder`),
  ];
  const otherMarks = [
    lifetimeUniqueRegionScopeKey(U, "us-ca"),
    firstFindOfDayScopeKey(U, "2026-12-30"),
    gameEndedScopeKey(U, "game1"),
    gameFullClearScopeKey(U, "game1"),
    competitivePlaceScopeKey(U, "game1", 1),
    tripCompetitiveFirstScopeKey(U, "tripA"),
    `return_streak_daily|v1|${U}|2026-12-29`,
    `recap_shared|v1|${U}|tripA`,
  ];
  const context = (scopeKeys: string[]): AchievementEvaluationContext => ({
    progression: { totalXp: 5000, competitiveFirstPlaceFinishes: 3, everCompetitiveFirstPlace: true },
    lifetimeStats: { totalCompletedTrips: 4, totalDiscoveries: 64 },
    isFamilyMember: true,
    scopeKeys,
    facts: parseAchievementFacts(undefined),
    isRoyale: true,
    isGold: true,
    isAvatarCustomized: true,
    isFounder: true,
  });
  const complete = context([...otherMarks, ...findMarks]);
  const withoutFindMarks = context(otherMarks);

  it("exactly four evaluators read them, for exactly these six milestones", () => {
    const reading = visibleAchievementCatalog().filter(
      (entry) =>
        evaluateAchievement(entry, complete).progress !== evaluateAchievement(entry, withoutFindMarks).progress
    );
    expect(reading.map((e) => e.id).sort()).toEqual(
      ["border_run", "coast_to_coast", "continental", "first_finder_25", "trip_haul_30", "trip_haul_50"].sort()
    );
    expect(new Set(reading.map((e) => e.evaluator))).toEqual(new Set(EVALUATORS_READING_FIND_MARKS));
  });

  it("every other milestone gives the same number without the per-find marks", () => {
    for (const entry of visibleAchievementCatalog()) {
      if (EVALUATORS_READING_FIND_MARKS.has(entry.evaluator)) continue;
      expect(evaluateAchievement(entry, withoutFindMarks), entry.id).toEqual(
        evaluateAchievement(entry, complete)
      );
    }
  });
});

describe("SRS L140 — the size watch", () => {
  it("counts names, strings and times the way Firestore does, near enough", () => {
    expect(approximateFirestoreBytes({ totalXp: 10 })).toBe("totalXp".length + 1 + 8);
    expect(approximateFirestoreBytes({ a: { bb: at(1) } })).toBe(2 + (3 + 8));
    expect(approximateFirestoreBytes({ s: "abc", t: true, n: null })).toBe(2 + 4 + 2 + 1 + 2 + 1);
  });

  it("one find's marks weigh what the scope measured", () => {
    const uid = "u".repeat(28);
    const key = `xp_scope|v1|${uid}|${"t".repeat(36)}|${"g".repeat(36)}|us-ca|base_region_discovery`;
    expect(approximateFirestoreBytes({ [key]: at(1) })).toBe(key.length + 1 + 8);
    expect(key.length + 1 + 8).toBeGreaterThan(140);
    expect(key.length + 1 + 8).toBeLessThan(170);
  });

  it("warns when a write takes the record over 500 KB, then once per further 50 KB", () => {
    const limit = RECORD_SIZE_WARNING_BYTES;
    const step = RECORD_SIZE_WARNING_STEP_BYTES;
    expect(limit).toBe(500 * 1024);
    expect(recordSizeCrossesWarningStep(limit - 300, limit - 100)).toBe(false);
    expect(recordSizeCrossesWarningStep(limit - 100, limit + 100)).toBe(true);
    expect(recordSizeCrossesWarningStep(limit + 100, limit + 300)).toBe(false);
    expect(recordSizeCrossesWarningStep(limit + step - 100, limit + step + 100)).toBe(true);
    // A record that shrinks (thinning) never warns.
    expect(recordSizeCrossesWarningStep(limit + step + 100, limit + step - 100)).toBe(false);
  });
});
