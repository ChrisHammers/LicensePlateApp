/**
 * SRS L140, S3, on a real Firestore: the six milestones that count per-find marks give the same
 * answer for a thinned record as for a complete one, and a milestone that is already recorded
 * never makes the server read the player's payment documents (the phone sends every unlocked
 * milestone at each start).
 */

import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const spy = vi.hoisted(() => ({ loads: 0 }));

vi.mock("../src/progressRecordThinning", async (importOriginal) => {
  const original = await importOriginal<typeof import("../src/progressRecordThinning")>();
  return {
    ...original,
    loadPaidFindMarks: async (...args: Parameters<typeof original.loadPaidFindMarks>) => {
      spy.loads += 1;
      return original.loadPaidFindMarks(...args);
    },
  };
});

import { achievementCatalogEntry } from "../src/achievementCatalogCore";
import { achievementUnlockScopeKey } from "../src/progressionCore";
import { syncUserAchievementUnlocks } from "../src/syncUserAchievementUnlocks";
import {
  ageFindMarks,
  baseMark,
  db,
  find,
  findMarks,
  grants,
  isThinned,
  record,
  seedBallast,
  seedTrip,
  thinningOff,
  thinningOn,
  unique,
} from "./support";

type SyncResult = { recordedIds: string[]; alreadySyncedIds: string[]; rejectedIds: string[] };

function sync(uid: string, ids: string[]): Promise<SyncResult> {
  return (
    syncUserAchievementUnlocks as unknown as {
      run: (data: unknown, context: unknown) => Promise<SyncResult>;
    }
  ).run({ candidates: ids.map((achievementId) => ({ achievementId, lastProgress: 0 })) }, { auth: { uid } });
}

async function milestoneExists(uid: string, id: string): Promise<boolean> {
  return (await db().collection("user_achievements").doc(uid).collection("achievements").doc(id).get()).exists;
}

/** A trip with plates of three countries and both coasts: Border Run, Passport Stamped, Coast to Coast. */
async function playerWithThreeCountryTrip() {
  const uid = unique("u");
  const trip = { uid, sessionId: unique("trip"), gameId: unique("game") };
  await seedTrip({ ...trip, members: [uid] });
  await seedBallast(uid); // old marks leave in groups of at least 25
  for (const regionId of ["us-nc", "us-ca", "mx-mor", "ca-sk"]) {
    await find({ ...trip, regionId });
  }
  return { uid, trip };
}

/** Makes the marks of that trip old and lets the next find (another trip) take them off the record. */
async function thin(uid: string) {
  await ageFindMarks(uid, 60);
  thinningOn();
  const other = { uid, sessionId: unique("trip"), gameId: unique("game") };
  await seedTrip({ ...other, members: [uid] });
  await find({ ...other, regionId: "us-tx" });
  thinningOff();
  const data = await record(uid);
  expect(isThinned(data)).toBe(true);
  expect(findMarks(data)).toEqual([baseMark(uid, other.sessionId, other.gameId, "us-tx")]);
}

beforeEach(() => {
  spy.loads = 0;
});
afterEach(() => thinningOff());

describe("SRS L140 — the per-find milestones on a thinned record", () => {
  const SIX = ["border_run", "continental", "coast_to_coast", "trip_haul_30", "trip_haul_50", "first_finder_25"];

  it("a record that was never thinned is judged from the record alone, as before", async () => {
    const { uid } = await playerWithThreeCountryTrip();
    const result = await sync(uid, SIX);
    expect(result.recordedIds.sort()).toEqual(["border_run", "coast_to_coast", "continental"]);
    expect(result.rejectedIds.sort()).toEqual(["first_finder_25", "trip_haul_30", "trip_haul_50"]);
    expect(spy.loads).toBe(0);
  });

  it("not recorded yet: the marks come from the payment documents and the milestone is recorded once", async () => {
    const { uid } = await playerWithThreeCountryTrip();
    await thin(uid);
    const before = await record(uid);

    const result = await sync(uid, SIX);
    // The same answer as for the complete record of the test above.
    expect(result.recordedIds.sort()).toEqual(["border_run", "coast_to_coast", "continental"]);
    expect(result.rejectedIds.sort()).toEqual(["first_finder_25", "trip_haul_30", "trip_haul_50"]);
    expect(result.alreadySyncedIds).toEqual([]);
    // One load for the whole call, not one per milestone.
    expect(spy.loads).toBe(1);

    const reward = (id: string) => achievementCatalogEntry(id)!.xpReward;
    const after = await record(uid);
    expect(after.totalXp).toBe(
      before.totalXp + reward("border_run") + reward("continental") + reward("coast_to_coast")
    );
    for (const id of ["border_run", "continental", "coast_to_coast"]) {
      expect(await milestoneExists(uid, id), id).toBe(true);
      expect(Object.keys(after.appliedProgressionScopes)).toContain(achievementUnlockScopeKey(uid, id));
    }
    const docs = await grants(uid);
    expect(docs.reduce((sum, g) => sum + g.amount, 0)).toBe(after.totalXp);
  });

  it("already recorded: answered as recorded, paid nothing, and the payment documents are not read", async () => {
    const { uid } = await playerWithThreeCountryTrip();
    await sync(uid, ["border_run", "continental", "coast_to_coast"]);
    await thin(uid);
    spy.loads = 0;
    const before = await record(uid);

    // What the phone sends at every start: all it holds as unlocked.
    const result = await sync(uid, ["border_run", "continental", "coast_to_coast"]);
    expect(result).toEqual({
      recordedIds: [],
      alreadySyncedIds: ["border_run", "continental", "coast_to_coast"],
      rejectedIds: [],
    });
    expect(spy.loads).toBe(0);
    expect((await record(uid)).totalXp).toBe(before.totalXp);
  });

  it("a mix: the recorded ones cost no load, the one not recorded yet loads once", async () => {
    const { uid } = await playerWithThreeCountryTrip();
    await sync(uid, ["border_run"]);
    await thin(uid);
    spy.loads = 0;

    const result = await sync(uid, ["border_run", "continental", "trip_haul_30"]);
    expect(result.alreadySyncedIds).toEqual(["border_run"]);
    expect(result.recordedIds).toEqual(["continental"]);
    expect(result.rejectedIds).toEqual(["trip_haul_30"]);
    expect(spy.loads).toBe(1);
  });

  it("the marks still on the record reach the goal: recorded without reading the payment documents", async () => {
    const { uid } = await playerWithThreeCountryTrip();
    await thin(uid);
    // A new trip: its marks are young and stay on the record.
    const trip = { uid, sessionId: unique("trip"), gameId: unique("game") };
    await seedTrip({ ...trip, members: [uid] });
    await find({ ...trip, regionId: "us-wa" });
    await find({ ...trip, regionId: "ca-bc" });
    spy.loads = 0;

    const result = await sync(uid, ["border_run"]);
    expect(result).toEqual({ recordedIds: ["border_run"], alreadySyncedIds: [], rejectedIds: [] });
    expect(spy.loads).toBe(0);
  });

  it("a milestone that counts no per-find marks never reads the payment documents", async () => {
    const { uid } = await playerWithThreeCountryTrip();
    await thin(uid);
    spy.loads = 0;
    // First Plate (one find, counted from the states found) and Oh Canada (a Canadian plate).
    const result = await sync(uid, ["first_plate", "canada_first", "mexico_first"]);
    expect(result.rejectedIds).toEqual([]);
    expect(spy.loads).toBe(0);
  });

  it("First Finder: 25 first finds that have all left the record count as 25", async () => {
    const uid = unique("u");
    const trip = { uid, sessionId: unique("trip"), gameId: unique("game") };
    await seedTrip({ ...trip, members: [uid], gameMode: "competitive" });
    for (let n = 0; n < 30; n++) await find({ ...trip, regionId: `us-r${n}` });
    await thin(uid);
    spy.loads = 0;

    // 30 plates in one trip and 30 first finds, none of them on the record any more.
    const result = await sync(uid, ["first_finder_25", "trip_haul_30", "trip_haul_50"]);
    expect(result.recordedIds.sort()).toEqual(["first_finder_25", "trip_haul_30"]);
    expect(result.rejectedIds).toEqual(["trip_haul_50"]);
    expect(spy.loads).toBe(1);
  });

  it("First Finder: a mark that is on the record AND in its payment document counts once", async () => {
    const uid = unique("u");
    const old = { uid, sessionId: unique("trip"), gameId: unique("game") };
    await seedTrip({ ...old, members: [uid] });
    await seedBallast(uid);
    await find({ ...old, regionId: "us-nc" });
    await thin(uid);
    // 24 first finds, young: every one of them is on the record and in a payment document.
    const trip = { uid, sessionId: unique("trip"), gameId: unique("game") };
    await seedTrip({ ...trip, members: [uid], gameMode: "competitive" });
    for (let n = 0; n < 24; n++) await find({ ...trip, regionId: `us-r${n}` });
    spy.loads = 0;

    // 24, not 48: the milestone of 25 is not reached, although the marks were loaded.
    expect(await sync(uid, ["first_finder_25"])).toEqual({
      recordedIds: [],
      alreadySyncedIds: [],
      rejectedIds: ["first_finder_25"],
    });
    expect(spy.loads).toBe(1);

    // The 25th first find: reached from the record alone, nothing is loaded.
    await find({ ...trip, regionId: "us-r24" });
    spy.loads = 0;
    expect((await sync(uid, ["first_finder_25"])).recordedIds).toEqual(["first_finder_25"]);
    expect(spy.loads).toBe(0);
  });

  it("thinned and not reached: still refused", async () => {
    const uid = unique("u");
    const trip = { uid, sessionId: unique("trip"), gameId: unique("game") };
    await seedTrip({ ...trip, members: [uid] });
    await seedBallast(uid);
    await find({ ...trip, regionId: "us-nc" });
    await find({ ...trip, regionId: "us-va" });
    await thin(uid);
    const result = await sync(uid, ["border_run", "coast_to_coast"]);
    expect(result).toEqual({ recordedIds: [], alreadySyncedIds: [], rejectedIds: ["border_run", "coast_to_coast"] });
  });
});
