/**
 * SRS L108 part 3 — the create call carries the owner's per-trip settings.
 *
 * The phone sends the New Trip screen's four per-trip switches as the sibling field
 * `ownerParticipantPrefs` of `publishTripCanonicalState`. The server writes the owner's
 * `trip_sessions/{sid}/participant_prefs/{uid}` record FROM THEM when none exists yet; only when
 * nothing valid was passed (an older build) does it seed from the account's saved defaults, as
 * before. An existing record is never overwritten.
 */

import { describe, it, expect, beforeEach, vi } from "vitest";

const holder = vi.hoisted(() => ({ db: undefined as any }));

vi.mock("firebase-admin", async () => {
  const { FakeFirestore } = await import("./testSupport/fakeFirestore");
  holder.db = new FakeFirestore();
  const firestore: any = () => holder.db;
  firestore.FieldValue = {
    serverTimestamp: () => "__serverTimestamp__",
    delete: () => "__delete__",
    increment: (n: number) => n,
  };
  firestore.Timestamp = {
    fromMillis: (ms: number) => ({ toMillis: () => ms }),
    fromDate: (date: Date) => ({ toMillis: () => date.getTime() }),
  };
  return { default: { firestore }, firestore };
});

import type { FakeFirestore } from "./testSupport/fakeFirestore";
import { publishTripCanonicalState } from "./tripSessionCanonical";

function db(): FakeFirestore {
  return holder.db as FakeFirestore;
}

type Runnable = { run: (data: unknown, context: unknown) => Promise<unknown> };

function context(uid: string): unknown {
  return { auth: { uid, token: { firebase: { sign_in_provider: "password" } } } };
}

const CREATED_AT = 1_700_000_000;
const PREFS_PATH = "trip_sessions/t1/participant_prefs/owner";

const PASSED = {
  skipVoiceConfirmation: true,
  saveLocationWhenMarkingPlates: false,
  showMyLocationOnLargeMap: false,
  trackMyLocationDuringTrip: false,
};

const ALL_ON = {
  skipVoiceConfirmation: false,
  saveLocationWhenMarkingPlates: true,
  showMyLocationOnLargeMap: true,
  trackMyLocationDuringTrip: true,
};

function publish(extra: Record<string, unknown>, uid = "owner") {
  return (publishTripCanonicalState as unknown as Runnable).run(
    {
      tripSessionId: "t1",
      session: { id: "t1", createdAt: CREATED_AT, createdBy: uid, name: "Trip", status: "active" },
      games: [],
      ...extra,
    },
    context(uid)
  ) as Promise<Record<string, unknown>>;
}

beforeEach(() => {
  db().store.clear();
  db().writeCount = 0;
  // The account's saved defaults (nested, as the app writes them since part 1): all ON.
  db().seed("users/owner", { appPrefs: { participationDefaults: { ...ALL_ON } } });
});

describe("SRS L108 part 3: publishTripCanonicalState writes the owner's record from what was passed", () => {
  it("passed prefs and no record: the record holds the passed values, source user_edit", async () => {
    const result = await publish({ ownerParticipantPrefs: { ...PASSED } });
    expect(result.success).toBe(true);
    expect(result.ownerParticipantPrefsWritten).toBe(true);
    expect(db().store.get(PREFS_PATH)).toMatchObject({
      ...PASSED,
      userId: "owner",
      source: "user_edit",
    });
  });

  it("no field (an older build): seeded from the account's saved defaults, as before", async () => {
    db().seed("users/owner", {
      appPrefs: { participationDefaults: { ...ALL_ON, trackMyLocationDuringTrip: false } },
    });
    const result = await publish({});
    expect(result.success).toBe(true);
    expect(result.ownerParticipantPrefsWritten).toBe(false);
    expect(db().store.get(PREFS_PATH)).toMatchObject({
      ...ALL_ON,
      trackMyLocationDuringTrip: false,
      source: "seeded_from_account_defaults",
    });
  });

  it.each([
    ["a partial map", { skipVoiceConfirmation: true }],
    ["a string", "all off"],
    ["an array", [false, false, false, false]],
    ["a map with a non-boolean value", { ...PASSED, trackMyLocationDuringTrip: "false" }],
  ])("an invalid field (%s) is ignored: seeded from the account's defaults, publish succeeds", async (_label, value) => {
    const result = await publish({ ownerParticipantPrefs: value });
    expect(result.success).toBe(true);
    expect(result.ownerParticipantPrefsWritten).toBe(false);
    expect(db().store.get(PREFS_PATH)).toMatchObject({
      ...ALL_ON,
      source: "seeded_from_account_defaults",
    });
  });

  it.each(["user_edit", "seeded_from_account_defaults"])(
    "an existing record (%s) is never overwritten by a passed value",
    async (source) => {
      const existing = { userId: "owner", ...ALL_ON, source };
      db().seed(PREFS_PATH, existing);
      const result = await publish({ ownerParticipantPrefs: { ...PASSED } });
      expect(result.success).toBe(true);
      expect(result.ownerParticipantPrefsWritten).toBe(false);
      expect(db().store.get(PREFS_PATH)).toEqual(existing);
    }
  );

  it("a first publish without the field, then one with it: the first one's record stays (why every publish carries it)", async () => {
    await publish({});
    const second = await publish({ ownerParticipantPrefs: { ...PASSED } });
    expect(second.ownerParticipantPrefsWritten).toBe(false);
    expect(db().store.get(PREFS_PATH)).toMatchObject({
      ...ALL_ON,
      source: "seeded_from_account_defaults",
    });
  });

  it("a republish with the field after the record was written from it changes nothing", async () => {
    await publish({ ownerParticipantPrefs: { ...PASSED } });
    const again = await publish({ ownerParticipantPrefs: { ...ALL_ON } });
    expect(again.ownerParticipantPrefsWritten).toBe(false);
    expect(db().store.get(PREFS_PATH)).toMatchObject({ ...PASSED, source: "user_edit" });
  });

  it("an unconsented child with the field is refused before any write (no participant_prefs record)", async () => {
    db().seed("users/kid", { isChildAccount: true });
    await expect(
      (publishTripCanonicalState as unknown as Runnable).run(
        {
          tripSessionId: "t2",
          session: { id: "t2", createdAt: CREATED_AT, createdBy: "kid", name: "Trip", status: "active" },
          games: [],
          ownerParticipantPrefs: { ...ALL_ON },
        },
        context("kid")
      )
    ).rejects.toMatchObject({ code: "failed-precondition" });
    expect(db().store.get("trip_sessions/t2/participant_prefs/kid")).toBeUndefined();
    expect(db().store.get("trip_sessions/t2")).toBeUndefined();
  });

  it("the field never writes another player's record: only the caller's own", async () => {
    await publish({ ownerParticipantPrefs: { ...PASSED, userId: "someone-else" } });
    expect(db().docPathsMatching((path) => path.includes("/participant_prefs/"))).toEqual([PREFS_PATH]);
    expect(db().store.get(PREFS_PATH)).toMatchObject({ userId: "owner" });
  });
});
