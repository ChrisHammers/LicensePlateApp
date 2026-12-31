/**
 * SRS L140, stage 1, on a real Firestore (the emulator): old per-find marks leave the progress
 * record, and nothing is paid, counted or recorded twice afterwards.
 *
 * Run through the REAL trigger and the REAL refused-late-find path. The in-memory fake is not
 * used here on purpose: it stores a delete marker as a value (a failed removal would pass) and
 * knows neither a query nor two transactions at the same moment.
 */

import * as admin from "firebase-admin";
import { afterEach, describe, expect, it } from "vitest";
import { KIND_REGION_FOUND, MESSAGE_REPLAY_OUT_OF_WINDOW, PK } from "../src/gameplayEventResolver";
import { THINNED_FIELD } from "../src/progressRecordThinning";
import { firstFindOfDayScopeKey, lifetimeUniqueRegionScopeKey } from "../src/progressionCore";
import { XP_AMOUNTS } from "../src/progressionXpAmounts";
import { appendGameplayEventPayingShownLateFindXp } from "../src/refusedLateFindXp";
import {
  BALLAST_COUNT,
  BALLAST_XP,
  DAY_MS,
  ageFindMarks,
  baseMark,
  db,
  find,
  findMarks,
  fire,
  firstFinderMark,
  grants,
  isThinned,
  pause,
  record,
  scopeKeys,
  seedBallast,
  seedPaidFinds,
  seedTrip,
  thinningOff,
  thinningOn,
  unique,
} from "./support";

const BASE = XP_AMOUNTS.baseDiscoveryXp;
const NEW_PLATE = XP_AMOUNTS.lifetimeUniqueRegionFindBonusXp;
const FIRST_OF_DAY = XP_AMOUNTS.firstFindOfDayBonusXp;
const FIRST_FINDER = XP_AMOUNTS.firstFinderBonusXp;

afterEach(() => thinningOff());

/** One player, one trip, one game; with the ballast that makes a clean-up due (see `seedBallast`). */
async function player(gameMode: "competitive" | "collaborative" = "collaborative", ballast = true) {
  const uid = unique("u");
  const sessionId = unique("trip");
  const gameId = unique("game");
  await seedTrip({ sessionId, gameId, members: [uid], gameMode });
  if (ballast) await seedBallast(uid);
  return { uid, sessionId, gameId };
}

/** Everything that says "this was paid": the total, the counters, the facts and the documents. */
async function paidState(uid: string) {
  const data = await record(uid);
  const docs = await grants(uid);
  return {
    totalXp: data.totalXp ?? 0,
    acceptedRegionFindCount: data.acceptedRegionFindCount ?? 0,
    achievementFacts: data.achievementFacts ?? null,
    grantCount: docs.length,
    grantSum: docs.reduce((sum, g) => sum + g.amount, 0),
  };
}

describe("SRS L140 — old per-find marks leave the record", () => {
  it("switched off, nothing leaves and the record is not marked", async () => {
    const p = await player();
    await find({ ...p, regionId: "us-ca" });
    await ageFindMarks(p.uid, 400);
    await find({ ...p, regionId: "us-ny" });

    const data = await record(p.uid);
    expect(findMarks(data)).toHaveLength(BALLAST_COUNT + 2);
    expect(isThinned(data)).toBe(false);
  });

  it("switched on, a mark older than 30 days leaves; every other mark, the total and the documents stay", async () => {
    const p = await player();
    const firstEvent = await find({ ...p, regionId: "us-ca" });
    await ageFindMarks(p.uid, 31);
    await find({ ...p, regionId: "us-or" });
    await ageFindMarks(p.uid, 29); // us-ca is now 60 days old, us-or 29

    thinningOn();
    const before = await record(p.uid);
    const lastEvent = await find({ ...p, regionId: "us-ny" });
    const data = await record(p.uid);

    // The 60-day mark and the ballast are gone; the 29-day mark and the new one are there.
    expect(findMarks(data)).toEqual(
      [baseMark(p.uid, p.sessionId, p.gameId, "us-or"), baseMark(p.uid, p.sessionId, p.gameId, "us-ny")].sort()
    );
    // The marks that exist once per state and per day are all still there.
    for (const kept of [
      lifetimeUniqueRegionScopeKey(p.uid, "us-ca"),
      lifetimeUniqueRegionScopeKey(p.uid, "us-or"),
      lifetimeUniqueRegionScopeKey(p.uid, "us-ny"),
      firstFindOfDayScopeKey(p.uid, "2026-06-01"),
    ]) {
      expect(scopeKeys(data), kept).toContain(kept);
    }
    // Every event mark is still there: the phone stops counting a find by them.
    expect(Object.keys(data.appliedProgressionEvents)).toContain(firstEvent);
    expect(Object.keys(data.appliedProgressionEvents)).toContain(lastEvent);
    expect(Object.keys(data.appliedProgressionEvents)).toHaveLength(BALLAST_COUNT + 3);
    // The record says it was thinned: the time of the newest mark taken off.
    expect((data[THINNED_FIELD] as admin.firestore.Timestamp).toMillis()).toBe(
      (before.appliedProgressionScopes[baseMark(p.uid, p.sessionId, p.gameId, "us-ca")] as admin.firestore.Timestamp).toMillis()
    );
    // Nothing about the money moved except the new find.
    expect(data.totalXp).toBe(BALLAST_XP + 3 * (BASE + NEW_PLATE) + FIRST_OF_DAY);
    expect(data.acceptedRegionFindCount).toBe(BALLAST_COUNT + 3);
    // A mark that left is still inside its payment document.
    const docs = await grants(p.uid);
    expect(docs.map((g) => g.idempotencyKey)).toContain(baseMark(p.uid, p.sessionId, p.gameId, "us-ca"));
    expect(docs.reduce((sum, g) => sum + g.amount, 0)).toBe(data.totalXp);
  });

  it("fewer than 25 old marks stay where they are (they leave in groups)", async () => {
    const p = await player("collaborative", false);
    for (let n = 0; n < 24; n++) await find({ ...p, regionId: `us-r${n}` });
    await ageFindMarks(p.uid, 60);
    thinningOn();
    await find({ ...p, regionId: "ca-on" });
    let data = await record(p.uid);
    expect(findMarks(data)).toHaveLength(25);
    expect(isThinned(data)).toBe(false);

    // That find gets old too: now 25 are due, and the next find takes all of them.
    await ageFindMarks(p.uid, 60);
    await find({ ...p, regionId: "ca-qc" });
    data = await record(p.uid);
    expect(findMarks(data)).toEqual([baseMark(p.uid, p.sessionId, p.gameId, "ca-qc")]);
    expect(isThinned(data)).toBe(true);
  });

  it("a clean-up steps back when another find of the player was paid beside it", async () => {
    const p = await player("collaborative", false);
    await seedPaidFinds({ ...p, count: 450, ageDays: () => 60 });
    thinningOn();
    // Five finds at the same moment after a pause: each sees a quiet record when it is paid.
    await Promise.all(["ca-on", "ca-qc", "ca-bc", "ca-ab", "ca-mb"].map((regionId) => find({ ...p, regionId })));
    const data = await record(p.uid);
    // All five are paid, and the burst got one clean-up at the most (200 marks), not five.
    expect(data.acceptedRegionFindCount).toBe(455);
    expect([450 + 5, 450 + 5 - 200]).toContain(findMarks(data).length);
  });

  it("a clean-up starts only after a pause of 30 seconds: finds in a row get one, not one each", async () => {
    const p = await player("collaborative", false);
    await seedPaidFinds({ ...p, count: 450, ageDays: () => 60 });
    thinningOn();

    // The first find after the pause cleans up (200 of the 450 leave).
    await find({ ...p, regionId: "ca-on" });
    expect(findMarks(await record(p.uid))).toHaveLength(450 - 200 + 1);
    // The next ones follow at once: the record was just written, so they leave it alone.
    await find({ ...p, regionId: "ca-qc" });
    await find({ ...p, regionId: "ca-bc" });
    expect(findMarks(await record(p.uid))).toHaveLength(450 - 200 + 3);
    // After a pause the next find goes on with it.
    await pause(p.uid);
    await find({ ...p, regionId: "ca-ab" });
    expect(findMarks(await record(p.uid))).toHaveLength(450 - 400 + 4);
  });

  it("a mark whose payment document is missing never leaves", async () => {
    const p = await player();
    await find({ ...p, regionId: "us-ca" });
    await find({ ...p, regionId: "us-or" });
    await ageFindMarks(p.uid, 60);
    const orphan = baseMark(p.uid, p.sessionId, p.gameId, "us-ca");
    const docs = await db().collection("user_progression").doc(p.uid).collection("xp_grants").get();
    await docs.docs.find((d) => d.get("idempotencyKey") === orphan)!.ref.delete();

    thinningOn();
    await find({ ...p, regionId: "us-ny" });
    const data = await record(p.uid);
    expect(findMarks(data)).toEqual([orphan, baseMark(p.uid, p.sessionId, p.gameId, "us-ny")].sort());
    expect(isThinned(data)).toBe(true); // us-or and the ballast did leave
  });

  it("marks without a payment document do not use up a clean-up: the next ones leave instead", async () => {
    const p = await player("collaborative", false);
    const keys = await seedPaidFinds({ ...p, count: 450, ageDays: () => 60 });
    // The 250 oldest lose their payment document (it cannot happen by construction).
    const docs = await db().collection("user_progression").doc(p.uid).collection("xp_grants").get();
    const orphaned = new Set(keys.slice(0, 250));
    const batch = db().batch();
    for (const doc of docs.docs) if (orphaned.has(doc.get("idempotencyKey"))) batch.delete(doc.ref);
    await batch.commit();

    thinningOn();
    await find({ ...p, regionId: "ca-on" });
    const left = findMarks(await record(p.uid));
    // All 250 without a document are still there, and the 200 that can be proven paid are gone.
    for (const key of orphaned) expect(left).toContain(key);
    expect(left).toHaveLength(250 + 1);
  });

  it("one clean-up looks at no more than 600 marks", async () => {
    const p = await player("collaborative", false);
    const keys = await seedPaidFinds({ ...p, count: 700, ageDays: () => 60 });
    const docs = await db().collection("user_progression").doc(p.uid).collection("xp_grants").get();
    const orphaned = new Set(keys.slice(0, 650));
    let batch = db().batch();
    let inBatch = 0;
    for (const doc of docs.docs) {
      if (!orphaned.has(doc.get("idempotencyKey"))) continue;
      batch.delete(doc.ref);
      if (++inBatch === 400) {
        await batch.commit();
        batch = db().batch();
        inBatch = 0;
      }
    }
    await batch.commit();

    thinningOn();
    await find({ ...p, regionId: "ca-on" });
    const data = await record(p.uid);
    // The 600 oldest were looked at, none can leave; the 50 that could are beyond the limit.
    expect(findMarks(data)).toHaveLength(700 + 1);
    expect(isThinned(data)).toBe(false);
    // The find itself is paid as always.
    expect(data.totalXp).toBe(700 * 10 + BASE + NEW_PLATE + FIRST_OF_DAY);
  });

  it("one clean-up removes at most 200, so a large record is thinned over several finds", async () => {
    const p = await player("collaborative", false);
    await seedPaidFinds({ ...p, count: 450, ageDays: () => 60 });
    thinningOn();

    await find({ ...p, regionId: "ca-on" });
    expect(findMarks(await record(p.uid))).toHaveLength(450 - 200 + 1);
    await pause(p.uid);
    await find({ ...p, regionId: "ca-qc" });
    expect(findMarks(await record(p.uid))).toHaveLength(450 - 400 + 2);
    await pause(p.uid);
    await find({ ...p, regionId: "ca-bc" });
    const data = await record(p.uid);
    expect(findMarks(data)).toEqual(
      ["ca-bc", "ca-on", "ca-qc"].map((r) => baseMark(p.uid, p.sessionId, p.gameId, r)).sort()
    );
    // The seeded total plus three new finds: nothing was lost or added by the clean-up.
    expect(data.totalXp).toBe(450 * 10 + 3 * (BASE + NEW_PLATE) + FIRST_OF_DAY);
    expect(await grants(p.uid)).toHaveLength(450 + 3 * 2 + 1);
  });

  it("over 1,000 marks the oldest leave before they are 30 days old, down to 900, but never under 7 days", async () => {
    const p = await player("collaborative", false);
    // 1,100 marks: 900 of 10 days, then 200 of 3 days.
    await seedPaidFinds({ ...p, count: 1100, ageDays: (n) => (n < 900 ? 10 : 3) });
    thinningOn();

    await find({ ...p, regionId: "ca-on" });
    const left = findMarks(await record(p.uid));
    // 100 over the cap: the 200 oldest left (the cap and 100 below it), then the new find came on top.
    expect(left).toHaveLength(900 + 1);
    for (let n = 0; n < 200; n++) {
      expect(left).not.toContain(baseMark(p.uid, p.sessionId, p.gameId, `us-r${n}`));
    }
    expect(left).toContain(baseMark(p.uid, p.sessionId, p.gameId, "us-r200"));
    expect(left).toContain(baseMark(p.uid, p.sessionId, p.gameId, "us-r1099"));

    // All young: over the cap as well, and nothing may leave.
    const q = await player("collaborative", false);
    await seedPaidFinds({ ...q, count: 1100, ageDays: () => 3 });
    await find({ ...q, regionId: "ca-on" });
    const young = await record(q.uid);
    expect(findMarks(young)).toHaveLength(1101);
    expect(isThinned(young)).toBe(false);
  });

  it("the record's 'thinned before' time never goes back", async () => {
    const p = await player("collaborative", false);
    // 30 marks of 90 days whose payment documents are missing for now, and 30 of 40 days.
    const keys = await seedPaidFinds({ ...p, count: 60, ageDays: (n) => (n < 30 ? 90 : 40) });
    const grantsRef = db().collection("user_progression").doc(p.uid).collection("xp_grants");
    const docs = await grantsRef.get();
    const oldest = new Set(keys.slice(0, 30));
    const parked = docs.docs.filter((d) => oldest.has(d.get("idempotencyKey"))).map((d) => ({ id: d.id, data: d.data() }));
    let batch = db().batch();
    for (const doc of parked) batch.delete(grantsRef.doc(doc.id));
    await batch.commit();

    thinningOn();
    await find({ ...p, regionId: "ca-on" });
    const first = await record(p.uid);
    expect(findMarks(first)).toHaveLength(30 + 1); // the 40-day marks left, the 90-day ones stayed
    const firstTime = (first[THINNED_FIELD] as admin.firestore.Timestamp).toMillis();

    // The missing documents are back: the older marks can leave now. Their time is BEFORE the
    // time on the record, which must stay where it is.
    batch = db().batch();
    for (const doc of parked) batch.set(grantsRef.doc(doc.id), doc.data);
    await batch.commit();
    await pause(p.uid);
    await find({ ...p, regionId: "ca-qc" });
    const second = await record(p.uid);
    expect(findMarks(second)).toHaveLength(2);
    expect((second[THINNED_FIELD] as admin.firestore.Timestamp).toMillis()).toBe(firstTime);
  });

  it("a find that pays nothing new still thins, and no other mark is lost in that write", async () => {
    const p = await player();
    await find({ ...p, regionId: "us-ca" });
    await find({ ...p, regionId: "us-or" });
    await ageFindMarks(p.uid, 60);
    const before = await record(p.uid);

    thinningOn();
    // The same plate again under a new event id: every award of it is already paid.
    await find({ ...p, regionId: "us-ca" });
    const data = await record(p.uid);
    expect(findMarks(data)).toEqual([]);
    const slow = scopeKeys(before).filter((k) => !k.startsWith("xp_scope|"));
    expect(slow.length).toBeGreaterThan(0);
    expect(scopeKeys(data)).toEqual(slow);
    expect(data.totalXp).toBe(before.totalXp);
  });

  it("a write with nothing new and nothing to thin keeps every mark", async () => {
    const p = await player();
    await find({ ...p, regionId: "us-ca" });
    await ageFindMarks(p.uid, -85); // the ballast is 5 days old now: nothing is due
    const before = await record(p.uid);
    thinningOn();
    await find({ ...p, regionId: "us-ca" });
    const data = await record(p.uid);
    expect(scopeKeys(data)).toEqual(scopeKeys(before));
    expect(isThinned(data)).toBe(false);
    expect(data.totalXp).toBe(before.totalXp);
  });
});

describe("SRS L140 — nothing is paid twice after a mark has left", () => {
  /** A player whose find of us-ca is paid and whose record no longer holds its marks. */
  async function thinnedPlayer(gameMode: "competitive" | "collaborative" = "collaborative") {
    const p = await player(gameMode);
    await find({ ...p, regionId: "us-ca", inputMethod: "voice" });
    await ageFindMarks(p.uid, 60);
    thinningOn();
    await find({ ...p, regionId: "us-or" });
    const data = await record(p.uid);
    expect(findMarks(data)).not.toContain(baseMark(p.uid, p.sessionId, p.gameId, "us-ca"));
    expect(findMarks(data)).not.toContain(firstFinderMark(p.uid, p.sessionId, p.gameId, "us-ca"));
    expect(isThinned(data)).toBe(true);
    return p;
  }

  it("the same plate under a new event id (second phone, undo and find again, duplicate)", async () => {
    const p = await thinnedPlayer();
    const before = await paidState(p.uid);
    expect(before.achievementFacts).toMatchObject({ voiceFinds: 1 });

    const again = await find({ ...p, regionId: "us-ca", inputMethod: "voice" });

    expect(await paidState(p.uid)).toEqual(before);
    const data = await record(p.uid);
    // Handled once: the phone retires its row on this id.
    expect(Object.keys(data.appliedProgressionEvents)).toContain(again);
    // The mark did not come back onto the record.
    expect(findMarks(data)).not.toContain(baseMark(p.uid, p.sessionId, p.gameId, "us-ca"));
  });

  it("the same event delivered again", async () => {
    const p = await thinnedPlayer();
    const again = await find({ ...p, regionId: "us-ca" });
    const before = await paidState(p.uid);
    await fire(p.sessionId, again);
    await fire(p.sessionId, again);
    expect(await paidState(p.uid)).toEqual(before);
  });

  it("the +5 of a first find in a Competitive game", async () => {
    const p = await thinnedPlayer("competitive");
    const docsBefore = await grants(p.uid);
    expect(docsBefore.filter((g) => g.reason === "competitive_first_finder")).toHaveLength(2);
    const before = await paidState(p.uid);
    expect(before.totalXp).toBe(BALLAST_XP + 2 * (BASE + NEW_PLATE + FIRST_FINDER) + FIRST_OF_DAY);

    await find({ ...p, regionId: "us-ca" });
    await find({ ...p, regionId: "us-ca" });
    expect(await paidState(p.uid)).toEqual(before);
  });

  it("a late Competitive find the server rejects but still pays", async () => {
    const p = await thinnedPlayer("competitive");
    const before = await paidState(p.uid);
    await find({ ...p, regionId: "us-ca", asLateCompetitiveRejection: true });
    await find({ ...p, regionId: "us-ca", asLateCompetitiveRejection: true });
    expect(await paidState(p.uid)).toEqual(before);
  });

  it("a new plate on a thinned record is paid exactly once", async () => {
    const p = await thinnedPlayer();
    const before = await paidState(p.uid);
    const first = await find({ ...p, regionId: "us-ny" });
    const after = await paidState(p.uid);
    expect(after.totalXp).toBe(before.totalXp + BASE + NEW_PLATE);
    expect(after.acceptedRegionFindCount).toBe(before.acceptedRegionFindCount + 1);
    expect(after.grantCount).toBe(before.grantCount + 2);
    expect(findMarks(await record(p.uid))).toContain(baseMark(p.uid, p.sessionId, p.gameId, "us-ny"));

    await fire(p.sessionId, first);
    await find({ ...p, regionId: "us-ny" });
    expect(await paidState(p.uid)).toEqual(after);
  });

  it("three events for one thinned find at the same moment pay nothing", async () => {
    const p = await thinnedPlayer();
    const before = await paidState(p.uid);
    await Promise.all([
      find({ ...p, regionId: "us-ca" }),
      find({ ...p, regionId: "us-ca" }),
      find({ ...p, regionId: "us-ca" }),
    ]);
    expect(await paidState(p.uid)).toEqual(before);
  });

  it("three events for one NEW plate at the same moment pay it once", async () => {
    const p = await thinnedPlayer();
    const before = await paidState(p.uid);
    await Promise.all([
      find({ ...p, regionId: "us-ny" }),
      find({ ...p, regionId: "us-ny" }),
      find({ ...p, regionId: "us-ny" }),
    ]);
    const after = await paidState(p.uid);
    expect(after.totalXp).toBe(before.totalXp + BASE + NEW_PLATE);
    expect(after.acceptedRegionFindCount).toBe(before.acceptedRegionFindCount + 1);
    expect(after.grantCount).toBe(before.grantCount + 2);
    expect(after.grantSum).toBe(after.totalXp);
  });

  it("a find that arrives while the clean-up runs is not paid twice either", async () => {
    // The record is thinned for the first time BY the find that runs beside the re-sent one.
    const p = await player();
    await find({ ...p, regionId: "us-ca" });
    await ageFindMarks(p.uid, 60);
    const before = await paidState(p.uid);
    thinningOn();
    await Promise.all([
      find({ ...p, regionId: "us-or" }), // pays, then cleans up (us-ca's mark leaves)
      find({ ...p, regionId: "us-ca" }), // the old find again, under a new id
      find({ ...p, regionId: "us-ca" }),
    ]);
    const after = await paidState(p.uid);
    expect(after.totalXp).toBe(before.totalXp + BASE + NEW_PLATE);
    expect(after.acceptedRegionFindCount).toBe(before.acceptedRegionFindCount + 1);
    expect(after.grantSum).toBe(after.totalXp);
  });
});

describe("SRS L140 — a trip with several members, and many finds at the same moment", () => {
  it("only the finder is touched, thinned or not", async () => {
    const finder = unique("u");
    const other = unique("u");
    const sessionId = unique("trip");
    const gameId = unique("game");
    await seedTrip({ sessionId, gameId, members: [finder, other], gameMode: "competitive" });
    await seedBallast(finder);
    await find({ uid: finder, sessionId, gameId, regionId: "us-ca" });
    await find({ uid: other, sessionId, gameId, regionId: "us-or" });
    await ageFindMarks(finder, 60);
    await ageFindMarks(other, 60);
    thinningOn();
    await find({ uid: finder, sessionId, gameId, regionId: "us-wa" });

    // The finder's old marks left; the other member's record was not written at all.
    expect(isThinned(await record(finder))).toBe(true);
    const untouched = await record(other);
    expect(isThinned(untouched)).toBe(false);
    expect(findMarks(untouched)).toHaveLength(2);
    const before = { finder: await paidState(finder), other: await paidState(other) };

    // The finder's thinned find again under a new id: nobody is paid.
    await find({ uid: finder, sessionId, gameId, regionId: "us-ca" });
    expect(await paidState(finder)).toEqual(before.finder);
    expect(await paidState(other)).toEqual(before.other);
  });

  // A MEASUREMENT, run on demand (L140_FINDS_AT_ONCE=<n>), not part of the suite: how many finds
  // at the very same moment for one player are all paid. The trigger has no retry of its own, so
  // a transaction that gives up is a find never paid, and this change must not make a burst give
  // up sooner. The emulator gives up after a lock was held 20 seconds ("Transaction lock
  // timeout"), and on a busy machine the result moves from run to run, which is why it is not a
  // test. Measured 2026-12-30, see SRS L140. A phone uploads its finds one after the other, so a
  // real burst on one record is a few at a time; the suite pins three at once above.
  const AT_ONCE = Number(process.env.L140_FINDS_AT_ONCE || 0);
  for (const state of ["thinning on, clean-up due", "thinning on, record already thinned", "thinning off"] as const) {
    it.skipIf(AT_ONCE === 0)(`${AT_ONCE} finds at once on a record with 1,000 old marks are each paid once (${state})`, async () => {
      const p = await player("collaborative", false);
      await seedPaidFinds({ ...p, count: 1000, ageDays: () => 60 });
      if (state !== "thinning off") thinningOn();
      if (state === "thinning on, record already thinned") {
        await find({ ...p, regionId: "us-first" });
        expect(isThinned(await record(p.uid))).toBe(true);
        await pause(p.uid);
      }
      const extra = state === "thinning on, record already thinned" ? 1 : 0;
      const regions = [...Array(AT_ONCE).keys()].map((n) => `ca-r${n}`);
      await Promise.all(regions.map((regionId) => find({ ...p, regionId })));

      const data = await record(p.uid);
      expect(data.totalXp).toBe(1000 * 10 + (AT_ONCE + extra) * (BASE + NEW_PLATE) + FIRST_OF_DAY);
      expect(data.acceptedRegionFindCount).toBe(1000 + AT_ONCE + extra);
      expect(Object.keys(data.appliedProgressionEvents)).toHaveLength(1000 + AT_ONCE + extra);
      const docs = await grants(p.uid);
      expect(docs.reduce((sum, g) => sum + g.amount, 0)).toBe(data.totalXp);
      if (state === "thinning off") expect(isThinned(data)).toBe(false);
      if (state === "thinning on, record already thinned") expect(isThinned(data)).toBe(true);
      if (state !== "thinning off") {
        // At most one clean-up for the whole burst (200 marks), never one for each find: a
        // clean-up steps back when another payment landed beside it.
        const left = findMarks(data).length - AT_ONCE - extra;
        const before = state === "thinning on, clean-up due" ? 1000 : 800;
        expect([before, before - 200]).toContain(left);
      }
    });
  }
});

describe("SRS L140 — a player whose finds only ever arrive in bursts", () => {
  it("over 2,000 marks a clean-up starts without a pause, at about one find in eight", async () => {
    const p = await player("collaborative", false);
    await seedPaidFinds({ ...p, count: 2400, ageDays: () => 60 });
    thinningOn();
    // No pause between these finds. "event-…1" and "…9" are turns (see the unit test), the others are not.
    const run = unique("burst");
    await find({ ...p, regionId: "ca-r0", eventId: `${run}-0` }); // the first find after the seed's pause cleans up anyway
    const afterFirst = findMarks(await record(p.uid)).length;
    expect(afterFirst).toBe(2400 - 200 + 1); // still over 2,000
    const turns = [1, 2, 3, 4, 5, 6, 7, 8].filter((n) => {
      let sum = 0;
      for (const c of `${run}-${n}`) sum += c.charCodeAt(0);
      return sum % 8 === 0;
    });
    expect(turns).toHaveLength(1);
    for (let n = 1; n <= 8; n++) await find({ ...p, regionId: `ca-r${n}`, eventId: `${run}-${n}` });
    // Eight finds in a row, no pause: exactly one of them cleaned up (2,000 marks or fewer: none would).
    expect(findMarks(await record(p.uid))).toHaveLength(afterFirst + 8 - 200);
  });
});

describe("SRS L140 — a find the server refuses as too late (item 27) on a thinned record", () => {
  const STARTED_SEC = 1_786_700_000;
  const ENDED_SEC = STARTED_SEC + 4 * 60 * 60;

  /** A solo trip whose game has ended, so a find stamped after the end is refused as too late. */
  async function endedSoloGame() {
    const uid = unique("u");
    const sessionId = unique("trip");
    const gameId = unique("game");
    const session = db().collection("trip_sessions").doc(sessionId);
    await session.set({ createdBy: uid });
    await session
      .collection("members")
      .doc(uid)
      .set({ role: "owner", joinedAt: new admin.firestore.Timestamp(STARTED_SEC, 0) });
    await session
      .collection("games")
      .doc(gameId)
      .set({
        commonConfigDataBase64: Buffer.from(
          JSON.stringify({ gameMode: "collaborative", lifecycleState: "ended" })
        ).toString("base64"),
        startedAt: new admin.firestore.Timestamp(STARTED_SEC, 0),
        endedAt: new admin.firestore.Timestamp(ENDED_SEC, 0),
      });
    await seedBallast(uid);
    return { uid, sessionId, gameId };
  }

  function lateFind(p: { uid: string; sessionId: string; gameId: string }, regionId: string) {
    return appendGameplayEventPayingShownLateFindXp(db(), p.sessionId, p.uid, {
      id: unique("late"),
      sessionId: p.sessionId,
      kind: KIND_REGION_FOUND,
      timestamp: ENDED_SEC + DAY_MS / 1000,
      actorId: p.uid,
      payload: {
        [PK.regionId]: regionId,
        [PK.gameInstanceId]: p.gameId,
        [PK.participantId]: p.uid,
        [PK.inputMethod]: "list",
        [PK.xpDayKey]: "2026-06-01",
      },
    });
  }

  async function expectTooLate(promise: Promise<unknown>) {
    await expect(promise).rejects.toMatchObject({
      code: "failed-precondition",
      message: MESSAGE_REPLAY_OUT_OF_WINDOW,
    });
  }

  it("is paid once, and not again after its mark has left the record", async () => {
    const p = await endedSoloGame();
    await expectTooLate(lateFind(p, "us-ca"));
    const paid = await paidState(p.uid);
    expect(paid.totalXp).toBe(BALLAST_XP + BASE + NEW_PLATE + FIRST_OF_DAY);

    // Its mark gets old and leaves after the next payment of this player (another trip).
    await ageFindMarks(p.uid, 60);
    thinningOn();
    const other = unique("trip");
    const otherGame = unique("game");
    await seedTrip({ sessionId: other, gameId: otherGame, members: [p.uid] });
    await find({ uid: p.uid, sessionId: other, gameId: otherGame, regionId: "us-or" });
    const thinned = await record(p.uid);
    expect(findMarks(thinned)).not.toContain(baseMark(p.uid, p.sessionId, p.gameId, "us-ca"));
    expect(isThinned(thinned)).toBe(true);
    const before = await paidState(p.uid);

    // The phone sends the refused find again under a new id (a second phone, a re-upload).
    await expectTooLate(lateFind(p, "us-ca"));
    await expectTooLate(lateFind(p, "us-ca"));
    expect(await paidState(p.uid)).toEqual(before);

    // A different plate refused as too late is still paid, once.
    await expectTooLate(lateFind(p, "us-ny"));
    const after = await paidState(p.uid);
    expect(after.totalXp).toBe(before.totalXp + BASE + NEW_PLATE);
    expect(after.acceptedRegionFindCount).toBe(before.acceptedRegionFindCount + 1);
    await expectTooLate(lateFind(p, "us-ny"));
    expect(await paidState(p.uid)).toEqual(after);
  });
});

describe("SRS L140 — two players with the same history end equal, one thinned and one not", () => {
  it("total, counters, facts and payment documents after every find is sent again", async () => {
    const REGIONS = ["us-ca", "us-or", "us-wa", "us-ny", "ca-on", "ca-qc", "mx-mor", "us-tx"];

    async function play(thin: boolean) {
      const uid = unique(thin ? "thin" : "full");
      const tripA = { uid, sessionId: unique("tripA"), gameId: unique("gameA") };
      const tripB = { uid, sessionId: unique("tripB"), gameId: unique("gameB") };
      await seedTrip({ ...tripA, members: [uid], gameMode: "competitive" });
      await seedTrip({ ...tripB, members: [uid], gameMode: "collaborative" });

      thinningOff();
      for (const [n, regionId] of REGIONS.entries()) {
        await find({ ...tripA, regionId, inputMethod: n % 2 === 0 ? "voice" : "list", dayKey: `2026-06-0${1 + (n % 3)}` });
        await find({ ...tripB, regionId, dayKey: "2026-06-05" });
      }
      await find({ ...tripA, regionId: "us-nv", asLateCompetitiveRejection: true });
      await find({ ...tripA, regionId: "us-az" });

      // Time passes for both; only one of them is thinned by the next find. 27 marks are due
      // (16 finds, 9 first finds in the Competitive game, the paid rejection and its find).
      await ageFindMarks(uid, 60);
      if (thin) thinningOn();
      await find({ ...tripB, regionId: "us-fl", dayKey: "2026-08-01" });
      const afterFirstPass = await paidState(uid);

      // Everything is sent again under new event ids, twice.
      for (let round = 0; round < 2; round++) {
        for (const regionId of REGIONS) {
          await find({ ...tripA, regionId, inputMethod: "voice", dayKey: "2026-06-01" });
          await find({ ...tripB, regionId, dayKey: "2026-06-05" });
        }
        await find({ ...tripA, regionId: "us-nv", asLateCompetitiveRejection: true });
        await find({ ...tripA, regionId: "us-az" });
        await find({ ...tripB, regionId: "us-fl", dayKey: "2026-08-01" });
      }
      const data = await record(uid);
      thinningOff();
      return { afterFirstPass, final: await paidState(uid), data, tripA, tripB };
    }

    const thinned = await play(true);
    const full = await play(false);

    // The second and third pass paid nothing, for either player.
    expect(thinned.final).toEqual(thinned.afterFirstPass);
    expect(full.final).toEqual(full.afterFirstPass);
    // And the two players are equal in everything that is paid or counted.
    expect(thinned.final).toEqual(full.final);
    expect(thinned.final.grantSum).toBe(thinned.final.totalXp);

    // They differ only in where the old per-find marks are.
    expect(isThinned(thinned.data)).toBe(true);
    expect(isThinned(full.data)).toBe(false);
    expect(findMarks(full.data)).toHaveLength(27 + 1);
    expect(findMarks(thinned.data)).toEqual([baseMark(thinned.tripB.uid, thinned.tripB.sessionId, thinned.tripB.gameId, "us-fl")]);
    const slow = (data: Record<string, any>) => scopeKeys(data).filter((k) => !k.startsWith("xp_scope|")).length;
    expect(slow(thinned.data)).toBe(slow(full.data));
    expect(Object.keys(thinned.data.appliedProgressionEvents).length).toBe(
      Object.keys(full.data.appliedProgressionEvents).length
    );
  });
});
