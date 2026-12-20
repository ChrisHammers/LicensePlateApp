/**
 * SRS L121 (4 B): while `users/{uid}` carries the deletion mark, the two trip upload callables
 * (`publishTripCanonicalState`, `appendTripActivityEvent`) refuse the caller and write nothing,
 * so an upload the phone had queued cannot write a member row or an event under the real uid
 * while the trip is being deleted. After the account's own document is gone the mark is gone
 * too; from then on the bare marker a deleted solo trip leaves refuses the same uploads. The
 * unconsented-child refusal in front of it is unchanged.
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
    fromMillis: (ms: number) => ({
      toMillis: () => ms,
      seconds: Math.floor(ms / 1000),
      nanoseconds: 0,
    }),
    fromDate: (date: Date) => ({
      toMillis: () => date.getTime(),
      seconds: Math.floor(date.getTime() / 1000),
      nanoseconds: 0,
    }),
    now: () => ({ toMillis: () => 1_800_000_000_000, seconds: 1_800_000_000, nanoseconds: 0 }),
  };
  firestore.FieldPath = { documentId: () => "__documentId__" };
  return { default: { firestore }, firestore };
});

import type { FakeFirestore } from "./testSupport/fakeFirestore";
import { appendTripActivityEvent, publishTripCanonicalState } from "./tripSessionCanonical";

const USER = "uid_player_0000000000000000";
const CREATED_AT = 1_700_000_000;
const DELETION_MARK = {
  pendingDeletionRequestedBy: USER,
  pendingDeletionRequestedAtMillis: 1_000,
};

type Runnable = { run: (data: unknown, context: unknown) => Promise<unknown> };

function db(): FakeFirestore {
  return holder.db as FakeFirestore;
}

function context(uid: string): unknown {
  return { auth: { uid, token: { firebase: { sign_in_provider: "anonymous" } } } };
}

function publish(): Promise<unknown> {
  return (publishTripCanonicalState as unknown as Runnable).run(
    {
      tripSessionId: "solo",
      session: { id: "solo", createdAt: CREATED_AT, status: "active", createdBy: USER, name: "Solo" },
      games: [],
    },
    context(USER)
  );
}

function append(): Promise<unknown> {
  return (appendTripActivityEvent as unknown as Runnable).run(
    {
      tripSessionId: "solo",
      event: {
        id: "ev-1",
        sessionId: "solo",
        kind: "trip_started",
        timestamp: CREATED_AT,
        actorId: USER,
      },
    },
    context(USER)
  );
}

function snapshotStore(): string {
  return JSON.stringify([...db().store.entries()].sort((a, b) => a[0].localeCompare(b[0])));
}

const callables: { name: string; call: () => Promise<unknown>; seedTrip: boolean }[] = [
  { name: "publishTripCanonicalState", call: publish, seedTrip: false },
  // The parent doc exists with createdBy = the caller and no member row: the path that
  // would otherwise re-create members/{uid} (`ensureOwnerMemberIfTripDocCreatedByMatches`).
  { name: "appendTripActivityEvent", call: append, seedTrip: true },
];

function seedTripParent(): void {
  db().seed("trip_sessions/solo", { name: "Solo", createdBy: USER, canonicalStatus: "active" });
}

beforeEach(() => {
  db().store.clear();
  db().writeCount = 0;
});

describe.each(callables)("$name and the deletion mark", ({ call, seedTrip }) => {
  it("refuses a caller whose users document carries the mark, and writes nothing", async () => {
    db().seed(`users/${USER}`, { userName: "Rider", ...DELETION_MARK });
    if (seedTrip) seedTripParent();
    const before = snapshotStore();

    await expect(call()).rejects.toMatchObject({
      code: "permission-denied",
      message: "This account is being deleted",
      details: { reason: "account_deletion_pending" },
    });
    expect(snapshotStore()).toBe(before);
    expect(db().writeCount).toBe(0);
  });

  it.each([
    { pendingDeletionRequestedAtMillis: 1_000 },
    { pendingDeletionRequestedBy: USER },
  ])("refuses on one marker field alone: %o", async (mark) => {
    db().seed(`users/${USER}`, mark);
    if (seedTrip) seedTripParent();
    await expect(call()).rejects.toMatchObject({
      details: { reason: "account_deletion_pending" },
    });
  });

  it("cannot build a deleted solo trip again once the account's own document is gone", async () => {
    // What `deleteSoloSession` leaves: the bare marker. No users document, so no mark.
    db().seed("trip_sessions/solo", { createdBy: "deleted-user-0a1b2c3d", tombstone: true });
    const before = snapshotStore();

    await expect(call()).rejects.toMatchObject({ code: "permission-denied" });
    expect(snapshotStore()).toBe(before);
    expect(db().writeCount).toBe(0);
  });

  it("accepts a caller without the mark", async () => {
    db().seed(`users/${USER}`, { userName: "Rider" });
    if (seedTrip) seedTripParent();

    await expect(call()).resolves.toMatchObject({ success: true });
    expect(db().store.get(`trip_sessions/solo/members/${USER}`)).toMatchObject({ role: "owner" });
  });

  it("keeps the unconsented-child refusal unchanged, in front of the deletion refusal", async () => {
    db().seed(`users/${USER}`, { isChildAccount: true, ...DELETION_MARK });
    if (seedTrip) seedTripParent();
    const before = snapshotStore();

    let error: any;
    try {
      await call();
    } catch (caught) {
      error = caught;
    }
    expect(error?.code).toBe("failed-precondition");
    expect(error?.message).toBe(
      "A parent-managed family is required before this account can sync"
    );
    expect(error?.details).toEqual({ reason: "unconsented_child" });
    expect(snapshotStore()).toBe(before);
  });
});
