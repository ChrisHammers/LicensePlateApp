/**
 * SRS L140, proof 6: 3,000 finds for one player on a real Firestore, played twice: once with the
 * thinning on and once with it off. One day passes after each trip of 50 finds. At that pace the
 * cap of 1,000 marks is reached after 20 days, so it is the cap that works here (the 30-day rule
 * has its own tests in `progressRecordThinning.test.ts`).
 *
 * Pinned: the per-find marks on the record never pass the cap, nothing is lost from the total or
 * the payment documents, an old find sent again is not paid, and the thinned record is much
 * smaller.
 *
 * The time per find is printed and only loosely bounded. On a thinned record a find costs one
 * small query more (is this mark in a payment document), asked outside the transaction. The
 * emulator answers a query by reading the whole collection, so there this cost grows with the
 * number of payment documents; the real database answers it from an index (measured on dev, see
 * SRS L140).
 */

import { describe, expect, it } from "vitest";
import { FIND_MARK_THINNING, approximateFirestoreBytes } from "../src/progressRecordThinning";
import { XP_AMOUNTS } from "../src/progressionXpAmounts";
import {
  ageFindMarks,
  find,
  findMarks,
  grants,
  isThinned,
  record,
  seedTrip,
  thinningOff,
  thinningOn,
  unique,
} from "./support";

const TRIPS = 60;
const FINDS_PER_TRIP = 50;
const TOTAL = TRIPS * FINDS_PER_TRIP;

async function play(thin: boolean) {
  if (thin) thinningOn();
  else thinningOff();
  try {
    const uid = unique(thin ? "heavy-thin" : "heavy-full");
    const trips: { uid: string; sessionId: string; gameId: string }[] = [];
    const msPerFind: number[] = [];
    let mostFindMarks = 0;

    for (let t = 0; t < TRIPS; t++) {
      const trip = { uid, sessionId: unique("trip"), gameId: unique("game") };
      trips.push(trip);
      await seedTrip({ ...trip, members: [uid] });
      const started = Date.now();
      for (let n = 0; n < FINDS_PER_TRIP; n++) {
        await find({ ...trip, regionId: `us-r${n}`, dayKey: "2026-06-01" });
      }
      msPerFind.push((Date.now() - started) / FINDS_PER_TRIP);
      mostFindMarks = Math.max(mostFindMarks, findMarks(await record(uid)).length);
      await ageFindMarks(uid, 1); // the next trip is a day later
    }

    const data = await record(uid);
    // Nothing lost: every find is in the total, in the count and in a payment document.
    expect(data.acceptedRegionFindCount).toBe(TOTAL);
    expect(data.totalXp).toBe(
      TOTAL * XP_AMOUNTS.baseDiscoveryXp +
        FINDS_PER_TRIP * XP_AMOUNTS.lifetimeUniqueRegionFindBonusXp +
        XP_AMOUNTS.firstFindOfDayBonusXp
    );
    const docs = await grants(uid);
    expect(docs.filter((g) => g.reason === "region_found_base_discovery")).toHaveLength(TOTAL);
    expect(docs.reduce((sum, g) => sum + g.amount, 0)).toBe(data.totalXp);

    // Finds of the first trips, sent again under new ids: not paid.
    await find({ ...trips[0], regionId: "us-r7", dayKey: "2026-06-01" });
    await find({ ...trips[1], regionId: "us-r49", dayKey: "2026-06-01" });
    expect((await record(uid)).totalXp).toBe(data.totalXp);

    const average = (values: number[]) => values.reduce((a, b) => a + b, 0) / values.length;
    return {
      data,
      mostFindMarks,
      bytes: approximateFirestoreBytes(data),
      firstMs: average(msPerFind.slice(0, 5)),
      lastMs: average(msPerFind.slice(-5)),
    };
  } finally {
    thinningOff();
  }
}

describe("SRS L140 — 3,000 finds", () => {
  it("the thinned record stays small and nothing is lost", async () => {
    const thinned = await play(true);
    const full = await play(false);

    console.log(
      `3,000 finds, thinning ON:  record ~${Math.round(thinned.bytes / 1024)} KB, most per-find marks ${thinned.mostFindMarks}, ` +
        `ms per find ${thinned.firstMs.toFixed(1)} at the start, ${thinned.lastMs.toFixed(1)} at the end\n` +
        `3,000 finds, thinning OFF: record ~${Math.round(full.bytes / 1024)} KB, most per-find marks ${full.mostFindMarks}, ` +
        `ms per find ${full.firstMs.toFixed(1)} at the start, ${full.lastMs.toFixed(1)} at the end`
    );

    // The cap held: a clean-up runs at the first find after a pause (here: of each trip), so the
    // record is never more than one trip of finds above it.
    expect(thinned.mostFindMarks).toBeLessThanOrEqual(FIND_MARK_THINNING.keepAtMost + FINDS_PER_TRIP);
    expect(isThinned(thinned.data)).toBe(true);
    expect(full.mostFindMarks).toBe(TOTAL);
    expect(isThinned(full.data)).toBe(false);
    // Same money, same count, whichever way.
    expect(thinned.data.totalXp).toBe(full.data.totalXp);
    expect(thinned.data.acceptedRegionFindCount).toBe(full.data.acceptedRegionFindCount);
    // The size: the thinned record is well under half of the complete one.
    expect(thinned.bytes).toBeLessThan(full.bytes * 0.5);
    // A guard against something that grows much faster, not a measurement (see the header).
    expect(thinned.lastMs).toBeLessThan(full.lastMs * 3 + 50);
  }, 1_500_000);
});
