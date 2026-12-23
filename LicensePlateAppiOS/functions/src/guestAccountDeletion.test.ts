/**
 * Round 27 (owner 2026-12-05): `deleteGuestAccount` / `runGuestAccountDeletion`.
 *
 * Pins: every refusal writes nothing and never deletes the Auth user; the child refusal is
 * the shared FR-24 refusal (SRS L28), field by field the same as `assertRegisteredAccount`'s;
 * the "deletion started" mark is written before the engine and never overwritten on a
 * repeat; the full cascade runs with actor = subject = the guest; the Auth user goes last;
 * repeats after a half-way stop and after a full success; clientMetadata only as a sibling.
 *
 * Pattern of `accountDeletionResidue.test.ts`: `firebase-admin` mocked onto the shared
 * FakeFirestore; the engine runs for real.
 */

import { describe, it, expect, beforeEach, vi } from "vitest";
import * as functions from "firebase-functions/v1";

const holder = vi.hoisted(() => ({
  db: undefined as any,
  getUser: undefined as any,
  deleteUser: undefined as any,
}));

vi.mock("firebase-admin", async () => {
  const { FakeFirestore, FAKE_FIELD_DELETE } = await import("./testSupport/fakeFirestore");
  holder.db = new FakeFirestore();
  const firestore: any = () => holder.db;
  firestore.FieldValue = {
    serverTimestamp: () => "__serverTimestamp__",
    delete: () => FAKE_FIELD_DELETE,
    arrayUnion: (...values: unknown[]) => ({ __arrayUnion__: values }),
    increment: (n: number) => ({ __increment__: n }),
  };
  // The engine's de-identification pages with orderBy(documentId()); the fake ignores the field.
  firestore.FieldPath = { documentId: () => "__name__" };
  firestore.Timestamp = {
    fromMillis: (ms: number) => ms,
    fromDate: (date: Date) => date.getTime(),
    now: () => Date.now(),
  };
  const auth: any = () => ({
    getUser: (uid: string) => holder.getUser(uid),
    deleteUser: (uid: string) => holder.deleteUser(uid),
  });
  const messaging: any = () => ({ send: async () => "sent" });
  return { default: { firestore, auth, messaging }, firestore, auth, messaging };
});

import type { FakeFirestore } from "./testSupport/fakeFirestore";
import { deleteGuestAccount, runGuestAccountDeletion } from "./guestAccountDeletion";
import { REGISTERED_ACCOUNT_REQUIRED_MESSAGE, assertRegisteredAccount } from "./callableAuth";

const GUEST = "guest_uid_000000000000000000";
const OTHER = "other_uid_000000000000000000";

const CLIENT_METADATA = {
  phoneModel: "iPhone 15",
  phoneModelIdentifier: "iPhone15,4",
  phoneOSVersion: "18.6",
  clientAppVersion: "1.0",
  clientAppBuild: "42",
};

type Runnable = { run: (data: unknown, context: unknown) => Promise<unknown> };

function db(): FakeFirestore {
  return holder.db as FakeFirestore;
}

function snapshotStore(): Record<string, unknown> {
  return Object.fromEntries([...db().store.entries()].map(([k, v]) => [k, JSON.parse(JSON.stringify(v))]));
}

function auditRows(eventType: string): Record<string, unknown>[] {
  return db()
    .docPathsMatching((path) => path.startsWith("audit_logs/"))
    .map((path) => db().store.get(path)!)
    .filter((row) => row.eventType === eventType);
}

function context(uid: string, provider: string): unknown {
  return { auth: { uid, token: { firebase: { sign_in_provider: provider } } } };
}

async function callCallable(data: unknown, ctx: unknown): Promise<unknown> {
  return (deleteGuestAccount as unknown as Runnable).run(data, ctx);
}

async function caught(promise: Promise<unknown>): Promise<functions.https.HttpsError> {
  try {
    await promise;
  } catch (error) {
    return error as functions.https.HttpsError;
  }
  throw new Error("expected a refusal");
}

function authUser(providerCount = 0) {
  return {
    uid: GUEST,
    providerData: Array.from({ length: providerCount }, () => ({ providerId: "password" })),
  };
}

function userNotFound(): Error {
  return Object.assign(new Error("no user"), { code: "auth/user-not-found" });
}

/** An anonymous adult guest with every personal location the engine sweeps, plus a solo trip. */
function seedGuest(): void {
  const s = db();
  s.seed(`users/${GUEST}`, { userName: "GuestRider", lastDateLoggedIn: 1 });
  s.seed(`users/${GUEST}/private/fcm`, { token: "push-token" });
  s.seed(`users/${GUEST}/private/age`, { adultYearMonth: 203105 }); // SRS L125
  s.seed(`user_progression/${GUEST}`, { totalXp: 120 });
  s.seed(`user_progression/${GUEST}/xp_grants/g1`, { xp: 10 });
  s.seed(`user_achievements/${GUEST}`, { count: 1 });
  s.seed(`user_achievements/${GUEST}/achievements/a1`, { unlocked: true });
  s.seed(`public_lifetime_stats/${GUEST}`, { platesFound: 3 });
  s.seed(`public_lifetime_stats/${GUEST}/late_replay_applied/t1`, { at: 1 });
  s.seed("trip_sessions/solo1", {
    name: "Solo drive",
    createdBy: GUEST,
    canonicalEndedBy: GUEST,
    canonicalParticipants: [{ userId: GUEST, role: "owner" }],
  });
  s.seed(`trip_sessions/solo1/members/${GUEST}`, { role: "owner" });
  s.seed("trip_sessions/solo1/activity_events/e1", {
    sessionId: "solo1",
    kind: "region_found",
    actorId: GUEST,
    payload: { gameInstanceId: "g1", regionId: "CA", participantId: GUEST, inputMethod: "list" },
  });
  // An unrelated user the deletion must not touch.
  s.seed(`users/${OTHER}`, { userName: "Other" });
  s.seed(`user_progression/${OTHER}`, { totalXp: 5 });
}

function engineDeps(overrides: Partial<{ clearSearchIndexes: any; nowMillis: () => number }> = {}) {
  return {
    clearSearchIndexes: overrides.clearSearchIndexes ?? (async () => undefined),
    deleteRevenueCatCustomer: async () => ({ outcome: "deleted" as const }),
    nowMillis: overrides.nowMillis ?? (() => 1_000),
  };
}

beforeEach(() => {
  db().store.clear();
  db().writeCount = 0;
  holder.getUser = vi.fn(async () => authUser());
  holder.deleteUser = vi.fn(async () => undefined);
});

describe("deleteGuestAccount — refusals", () => {
  it("no auth → unauthenticated, nothing read or written", async () => {
    seedGuest();
    const before = snapshotStore();
    const error = await caught(callCallable({ confirmed: true }, {}));
    expect(error.code).toBe("unauthenticated");
    expect(holder.getUser).not.toHaveBeenCalled();
    expect(holder.deleteUser).not.toHaveBeenCalled();
    expect(snapshotStore()).toEqual(before);
  });

  type Case = {
    name: string;
    data: unknown;
    provider: string;
    providerCount?: number;
    userDoc?: Record<string, unknown> | null;
    expectReason: string | null; // null = shared child refusal
    expectMessage: string;
    expectNoReads?: boolean;
  };

  const cases: Case[] = [
    {
      name: "confirmed missing",
      data: {},
      provider: "anonymous",
      expectReason: "guest_deletion_confirmation_required",
      expectMessage: "Confirm the deletion first.",
      expectNoReads: true,
    },
    {
      name: "confirmed false, registered caller (confirmation still first)",
      data: { confirmed: false },
      provider: "password",
      expectReason: "guest_deletion_confirmation_required",
      expectMessage: "Confirm the deletion first.",
      expectNoReads: true,
    },
    {
      name: "confirmed missing, child document (confirmation still first)",
      data: { confirmed: "yes" },
      provider: "anonymous",
      userDoc: { isChildAccount: true },
      expectReason: "guest_deletion_confirmation_required",
      expectMessage: "Confirm the deletion first.",
      expectNoReads: true,
    },
    ...["password", "google.com", "apple.com"].map((provider) => ({
      name: `${provider} caller`,
      data: { confirmed: true },
      provider,
      expectReason: "guest_deletion_registered_account",
      expectMessage: "This account has a sign-in. Use Delete Account for a registered account.",
      expectNoReads: true,
    })),
    {
      name: "anonymous token, Auth record has a linked provider",
      data: { confirmed: true },
      provider: "anonymous",
      providerCount: 1,
      expectReason: "guest_deletion_registered_account",
      expectMessage: "This account has a sign-in. Use Delete Account for a registered account.",
    },
    {
      name: "custom (transferred child)",
      data: { confirmed: true },
      provider: "custom",
      userDoc: { isChildAccount: true, activeFamilyId: "fam1" },
      expectReason: null,
      expectMessage: REGISTERED_ACCOUNT_REQUIRED_MESSAGE,
      expectNoReads: true,
    },
    {
      name: "anonymous consented child",
      data: { confirmed: true },
      provider: "anonymous",
      userDoc: { isChildAccount: true, activeFamilyId: "fam1" },
      expectReason: null,
      expectMessage: REGISTERED_ACCOUNT_REQUIRED_MESSAGE,
    },
    {
      name: "anonymous provisional child",
      data: { confirmed: true },
      provider: "anonymous",
      userDoc: { isChildAccount: true },
      expectReason: null,
      expectMessage: REGISTERED_ACCOUNT_REQUIRED_MESSAGE,
    },
  ];

  it.each(cases)("$name → refused, nothing written, Auth user kept", async (c) => {
    seedGuest();
    if (c.userDoc) db().seed(`users/${GUEST}`, { userName: "GuestRider", ...c.userDoc });
    holder.getUser = vi.fn(async () => authUser(c.providerCount ?? 0));
    const before = snapshotStore();
    const writesBefore = db().writeCount;

    const error = await caught(callCallable(c.data, context(GUEST, c.provider)));

    expect(error).toBeInstanceOf(functions.https.HttpsError);
    expect(error.code).toBe("failed-precondition");
    expect(error.message).toBe(c.expectMessage);
    if (c.expectReason === null) {
      expect(error.details).toBeUndefined();
    } else {
      expect(error.details).toEqual({ reason: c.expectReason });
    }
    expect(snapshotStore()).toEqual(before);
    expect(db().writeCount).toBe(writesBefore);
    expect(db().store.get(`users/${GUEST}`)?.pendingDeletionRequestedBy).toBeUndefined();
    expect(auditRows("AUDIT_ACCOUNT_DELETED")).toHaveLength(0);
    expect(holder.deleteUser).not.toHaveBeenCalled();
    if (c.expectNoReads) expect(holder.getUser).not.toHaveBeenCalled();
  });

  it("the child refusal is field-by-field the error assertRegisteredAccount throws for an anonymous caller", async () => {
    db().seed(`users/${GUEST}`, { isChildAccount: true });
    const childError = await caught(callCallable({ confirmed: true }, context(GUEST, "anonymous")));

    let baseline: functions.https.HttpsError;
    try {
      assertRegisteredAccount(context(GUEST, "anonymous") as functions.https.CallableContext);
      throw new Error("expected assertRegisteredAccount to throw");
    } catch (error) {
      baseline = error as functions.https.HttpsError;
    }

    expect(childError.code).toBe(baseline.code);
    expect(childError.message).toBe(baseline.message);
    expect(childError.details).toBe(baseline.details);
    expect(childError.details).toBeUndefined();
    expect(childError.httpErrorCode.status).toBe(baseline.httpErrorCode.status);
    expect(childError.toJSON()).toEqual(baseline.toJSON());
  });

  it("the custom-token child refusal is the same shared refusal", async () => {
    const childError = await caught(callCallable({ confirmed: true }, context(GUEST, "custom")));
    let baseline: functions.https.HttpsError;
    try {
      assertRegisteredAccount(context(GUEST, "custom") as functions.https.CallableContext);
      throw new Error("expected assertRegisteredAccount to throw");
    } catch (error) {
      baseline = error as functions.https.HttpsError;
    }
    expect(childError.toJSON()).toEqual(baseline.toJSON());
  });
});

describe("deleteGuestAccount — full cascade for an anonymous guest", () => {
  it("removes every personal location, deletes the solo trip, writes one audit row, deletes the Auth user last", async () => {
    seedGuest();
    const order: string[] = [];
    holder.deleteUser = vi.fn(async () => {
      order.push(`deleteUser:audit=${auditRows("AUDIT_ACCOUNT_DELETED").length}`);
    });

    const result = await callCallable(
      { confirmed: true, clientMetadata: CLIENT_METADATA },
      context(GUEST, "anonymous")
    );

    expect(result).toEqual({ success: true });
    for (const path of [
      `users/${GUEST}`,
      `users/${GUEST}/private/fcm`,
      `users/${GUEST}/private/age`,
      `user_progression/${GUEST}`,
      `user_progression/${GUEST}/xp_grants/g1`,
      `user_achievements/${GUEST}`,
      `user_achievements/${GUEST}/achievements/a1`,
      `public_lifetime_stats/${GUEST}`,
      `public_lifetime_stats/${GUEST}/late_replay_applied/t1`,
      `trip_sessions/solo1/members/${GUEST}`,
      "trip_sessions/solo1/activity_events/e1",
    ]) {
      expect(db().store.has(path), path).toBe(false);
    }
    // The unrelated user is untouched.
    expect(db().store.get(`users/${OTHER}`)).toEqual({ userName: "Other" });
    expect(db().store.get(`user_progression/${OTHER}`)).toEqual({ totalXp: 5 });

    // Nobody else played the trip, so it is deleted: only the bare marker stays, and no
    // document outside the audit log names the guest.
    expect(db().docPathsMatching((path) => path.startsWith("trip_sessions/solo1"))).toEqual([
      "trip_sessions/solo1",
    ]);
    expect(Object.keys(db().store.get("trip_sessions/solo1") ?? {}).sort()).toEqual([
      "createdBy",
      "tombstone",
    ]);
    const residue = db().docPathsMatching(
      (path, data) =>
        !path.startsWith("audit_logs/") && (path.includes(GUEST) || JSON.stringify(data).includes(GUEST))
    );
    expect(residue).toEqual([]);

    const rows = auditRows("AUDIT_ACCOUNT_DELETED");
    expect(rows).toHaveLength(1);
    expect(rows[0].actorId).toBe(GUEST);
    expect(rows[0].subjectId).toBe(GUEST);
    expect(rows[0].subjectType).toBe("user");
    expect(rows[0].clientMetadata).toEqual(CLIENT_METADATA);
    expect(rows[0].metadata).toMatchObject({ deletedSoloSessionCount: 1 });

    expect(holder.deleteUser).toHaveBeenCalledTimes(1);
    expect(holder.deleteUser).toHaveBeenCalledWith(GUEST);
    expect(order).toEqual(["deleteUser:audit=1"]);
  });
});

describe("runGuestAccountDeletion — the mark", () => {
  it("is written before the engine runs, with by = own uid", async () => {
    seedGuest();
    let seenAtEngine: Record<string, unknown> | undefined;
    const deps = engineDeps({
      clearSearchIndexes: async () => {
        seenAtEngine = db().store.get(`users/${GUEST}`);
      },
      nowMillis: () => 5_000,
    });

    await runGuestAccountDeletion(
      db() as any,
      { getUser: holder.getUser, deleteUser: holder.deleteUser },
      { userId: GUEST, signInProvider: "anonymous", data: { confirmed: true } },
      deps
    );

    expect(seenAtEngine?.pendingDeletionRequestedBy).toBe(GUEST);
    expect(seenAtEngine?.pendingDeletionRequestedAtMillis).toBe(5_000);
    expect(seenAtEngine?.userName).toBe("GuestRider"); // merged, not replaced
  });

  it("a stop half-way keeps the mark and the Auth user; a repeat keeps the FIRST start time and finishes with one audit row", async () => {
    seedGuest();
    const authApi = { getUser: holder.getUser, deleteUser: holder.deleteUser };
    let failOnce = true;
    const markTimesSeen: unknown[] = [];
    const clearSearchIndexes = async () => {
      markTimesSeen.push(db().store.get(`users/${GUEST}`)?.pendingDeletionRequestedAtMillis);
      if (failOnce) {
        failOnce = false;
        throw new Error("search index phase failed");
      }
    };

    await expect(
      runGuestAccountDeletion(
        db() as any,
        authApi,
        { userId: GUEST, signInProvider: "anonymous", data: { confirmed: true } },
        engineDeps({ clearSearchIndexes, nowMillis: () => 1_000 })
      )
    ).rejects.toThrow("search index phase failed");

    const afterStop = db().store.get(`users/${GUEST}`);
    expect(afterStop?.pendingDeletionRequestedBy).toBe(GUEST);
    expect(afterStop?.pendingDeletionRequestedAtMillis).toBe(1_000);
    expect(holder.deleteUser).not.toHaveBeenCalled();
    expect(auditRows("AUDIT_ACCOUNT_DELETED")).toHaveLength(0);

    const result = await runGuestAccountDeletion(
      db() as any,
      authApi,
      { userId: GUEST, signInProvider: "anonymous", data: { confirmed: true } },
      engineDeps({ clearSearchIndexes, nowMillis: () => 9_999 })
    );

    expect(result).toEqual({ success: true });
    expect(markTimesSeen).toEqual([1_000, 1_000]);
    expect(db().store.has(`users/${GUEST}`)).toBe(false);
    expect(auditRows("AUDIT_ACCOUNT_DELETED")).toHaveLength(1);
    expect(holder.deleteUser).toHaveBeenCalledTimes(1);
  });

  it("a guest with NO user document: the mark creates it, the engine deletes it, Auth user deleted", async () => {
    let seenAtEngine: Record<string, unknown> | undefined;
    const result = await runGuestAccountDeletion(
      db() as any,
      { getUser: holder.getUser, deleteUser: holder.deleteUser },
      { userId: GUEST, signInProvider: "anonymous", data: { confirmed: true } },
      engineDeps({
        clearSearchIndexes: async () => {
          seenAtEngine = db().store.get(`users/${GUEST}`);
        },
        nowMillis: () => 7,
      })
    );

    expect(result).toEqual({ success: true });
    expect(seenAtEngine).toEqual({ pendingDeletionRequestedBy: GUEST, pendingDeletionRequestedAtMillis: 7 });
    expect(db().store.has(`users/${GUEST}`)).toBe(false);
    expect(auditRows("AUDIT_ACCOUNT_DELETED")).toHaveLength(1);
    expect(holder.deleteUser).toHaveBeenCalledTimes(1);
  });

  it("KNOWN GAP (review G1): a child whose parent-requested deletion stopped after users/{uid} was deleted is NOT refused", async () => {
    // State: requestChildDataDeletion's engine deleted users/{child} (accountDeletion.ts), then
    // admin.auth().deleteUser failed (familyChildStatus.ts). The child's anonymous token still
    // works. With no users document the server cannot tell this child from a guest that never
    // had one, so the gate allows it; the deletion the parent asked for finishes, and the
    // second AUDIT_ACCOUNT_DELETED row names the child as actor. Accepted for now; this test
    // pins it so a later fix is a deliberate change.
    const CHILD = "child_uid_000000000000000000";
    db().seed("audit_logs/parent-run", { eventType: "AUDIT_ACCOUNT_DELETED", actorId: OTHER, subjectId: CHILD });

    const result = await runGuestAccountDeletion(
      db() as any,
      { getUser: holder.getUser, deleteUser: holder.deleteUser },
      { userId: CHILD, signInProvider: "anonymous", data: { confirmed: true } },
      engineDeps()
    );

    expect(result).toEqual({ success: true });
    expect(holder.deleteUser).toHaveBeenCalledWith(CHILD);
    expect(db().store.has(`users/${CHILD}`)).toBe(false);
    expect(auditRows("AUDIT_ACCOUNT_DELETED").map((row) => row.actorId).sort()).toEqual([CHILD, OTHER].sort());
  });
});

describe("runGuestAccountDeletion — repeats after the Auth user is gone", () => {
  it("after a full success (no Auth user, no document) → success, no work, no second audit row", async () => {
    holder.getUser = vi.fn(async () => {
      throw userNotFound();
    });
    db().seed("audit_logs/earlier", { eventType: "AUDIT_ACCOUNT_DELETED", actorId: GUEST, subjectId: GUEST });
    const writesBefore = db().writeCount;

    const result = await callCallable({ confirmed: true }, context(GUEST, "anonymous"));

    expect(result).toEqual({ success: true });
    expect(auditRows("AUDIT_ACCOUNT_DELETED")).toHaveLength(1);
    expect(db().writeCount).toBe(writesBefore);
    expect(holder.deleteUser).not.toHaveBeenCalled();
  });

  it("Auth user gone but users/{uid} still there → the engine runs, deleteUser not called", async () => {
    seedGuest();
    holder.getUser = vi.fn(async () => {
      throw userNotFound();
    });

    const result = await runGuestAccountDeletion(
      db() as any,
      { getUser: holder.getUser, deleteUser: holder.deleteUser },
      { userId: GUEST, signInProvider: "anonymous", data: { confirmed: true } },
      engineDeps()
    );

    expect(result).toEqual({ success: true });
    expect(db().store.has(`users/${GUEST}`)).toBe(false);
    expect(db().store.has(`user_progression/${GUEST}`)).toBe(false);
    expect(auditRows("AUDIT_ACCOUNT_DELETED")).toHaveLength(1);
    expect(holder.deleteUser).not.toHaveBeenCalled();
  });

  it("a getUser failure other than user-not-found propagates and writes nothing", async () => {
    seedGuest();
    holder.getUser = vi.fn(async () => {
      throw Object.assign(new Error("backend down"), { code: "auth/internal-error" });
    });
    const before = snapshotStore();

    await expect(callCallable({ confirmed: true }, context(GUEST, "anonymous"))).rejects.toBeTruthy();
    expect(snapshotStore()).toEqual(before);
    expect(holder.deleteUser).not.toHaveBeenCalled();
  });

  it("deleteUser racing to user-not-found counts as done", async () => {
    seedGuest();
    holder.deleteUser = vi.fn(async () => {
      throw userNotFound();
    });
    const result = await callCallable({ confirmed: true }, context(GUEST, "anonymous"));
    expect(result).toEqual({ success: true });
  });
});

describe("deleteGuestAccount — clientMetadata is a sibling field only", () => {
  it("metadata nested inside another field is ignored (audit row carries none)", async () => {
    seedGuest();
    await callCallable(
      { confirmed: true, payload: { clientMetadata: CLIENT_METADATA } },
      context(GUEST, "anonymous")
    );
    const rows = auditRows("AUDIT_ACCOUNT_DELETED");
    expect(rows).toHaveLength(1);
    expect(rows[0].clientMetadata).toBeUndefined();
  });

  it("the mark never carries clientMetadata", async () => {
    seedGuest();
    let seenAtEngine: Record<string, unknown> | undefined;
    await runGuestAccountDeletion(
      db() as any,
      { getUser: holder.getUser, deleteUser: holder.deleteUser },
      { userId: GUEST, signInProvider: "anonymous", data: { confirmed: true, clientMetadata: CLIENT_METADATA } },
      engineDeps({
        clearSearchIndexes: async () => {
          seenAtEngine = db().store.get(`users/${GUEST}`);
        },
      })
    );
    expect(seenAtEngine?.clientMetadata).toBeUndefined();
  });
});
