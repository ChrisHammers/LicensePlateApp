import { beforeEach, describe, expect, it, vi } from "vitest";

const holder = vi.hoisted(() => ({ db: undefined as any }));

vi.mock("firebase-admin", async () => {
  const { FakeFirestore } = await import("./testSupport/fakeFirestore");
  holder.db = new FakeFirestore();
  const firestore: any = () => holder.db;
  firestore.FieldValue = { serverTimestamp: () => "__serverTimestamp__" };
  firestore.Timestamp = {
    fromMillis: (ms: number) => ({ seconds: Math.floor(ms / 1000), nanoseconds: 0 }),
    fromDate: (date: Date) => ({ seconds: Math.floor(date.getTime() / 1000), nanoseconds: 0 }),
    now: () => ({ seconds: 1_786_755_660, nanoseconds: 0 }),
  };
  return { default: { firestore }, firestore };
});

import type { FakeFirestore } from "./testSupport/fakeFirestore";
import { recordTripRecapShared } from "./recordTripRecapShared";
import {
  normalizeRecapSessionId,
  planRecapShared,
  recapSharedScopeKey,
} from "./recordTripRecapSharedCore";

const U = "u-me";
const TRIP = "trip-1";
const db = () => holder.db as FakeFirestore;
const call = (data: unknown, uid: string | null = U) =>
  (recordTripRecapShared as unknown as {
    run: (data: unknown, context: unknown) => Promise<unknown>;
  }).run(data, uid ? { auth: { uid, token: {} } } : {});
const auditRows = () =>
  [...db().store.entries()].filter(([path]) => path.startsWith("audit_logs/")).map(([, d]) => d);

beforeEach(() => {
  db().store.clear();
  db().seed(`trip_sessions/${TRIP}`, { canonicalStatus: "ended" });
  db().seed(`trip_sessions/${TRIP}/members/${U}`, { role: "member" });
});

describe("planRecapShared", () => {
  const plan = (overrides: Partial<Parameters<typeof planRecapShared>[0]> = {}) =>
    planRecapShared({
      userId: U,
      sessionId: TRIP,
      isMember: true,
      canonicalStatus: "ended",
      progressionData: {},
      ...overrides,
    });

  it("records once per user and trip, for a member, after the end", () => {
    const scopeKey = recapSharedScopeKey(U, TRIP);
    expect(scopeKey).toBe("recap_shared|v1|u-me|trip-1");
    expect(plan()).toEqual({ outcome: "record", scopeKey });
    expect(
      plan({ progressionData: { appliedProgressionScopes: { [scopeKey]: "ts" } } })
    ).toEqual({ outcome: "already_recorded", scopeKey });
    expect(plan({ isMember: false })).toEqual({ outcome: "rejected", reason: "not_member" });
    for (const canonicalStatus of ["active", "created", "cancelled", undefined]) {
      expect(plan({ canonicalStatus })).toEqual({ outcome: "rejected", reason: "trip_not_ended" });
    }
  });

  it("refuses ids that are not one document id or would break the scope key", () => {
    for (const bad of ["", "a/b", "a|b", 7, null, undefined]) {
      expect(normalizeRecapSessionId(bad)).toBeNull();
    }
    expect(normalizeRecapSessionId(TRIP)).toBe(TRIP);
  });
});

describe("recordTripRecapShared", () => {
  it("writes the scope and no XP, keeps the other scopes, audits once with the client metadata", async () => {
    db().seed(`user_progression/${U}`, { totalXp: 50, appliedProgressionScopes: { other: "ts" } });
    const data = { sessionId: TRIP, clientMetadata: { clientAppVersion: "1.0" } };
    expect(await call(data)).toEqual({ recorded: true, alreadyRecorded: false });
    const stored = JSON.stringify(db().store.get(`user_progression/${U}`));
    expect(await call(data)).toEqual({ recorded: false, alreadyRecorded: true });
    expect(JSON.stringify(db().store.get(`user_progression/${U}`))).toBe(stored);

    const progression = db().store.get(`user_progression/${U}`)!;
    expect(progression.totalXp).toBe(50);
    expect(Object.keys(progression.appliedProgressionScopes as object).sort()).toEqual([
      "other",
      recapSharedScopeKey(U, TRIP),
    ]);
    expect(auditRows()).toHaveLength(1);
    expect(auditRows()[0]).toMatchObject({ clientMetadata: { clientAppVersion: "1.0" } });
  });

  it("refuses signed-out, unconsented child, non-member, live trip and bad input; writes nothing", async () => {
    await expect(call({ sessionId: TRIP }, null)).rejects.toMatchObject({ code: "unauthenticated" });
    await expect(call({})).rejects.toMatchObject({ code: "invalid-argument" });
    for (const [sessionId, uid] of [[TRIP, "stranger"], ["no-such-trip", U]]) {
      await expect(call({ sessionId }, uid)).rejects.toMatchObject({
        code: "permission-denied",
        details: { reason: "recap_not_trip_member" },
      });
    }
    db().seed(`trip_sessions/${TRIP}`, { canonicalStatus: "active" });
    await expect(call({ sessionId: TRIP })).rejects.toMatchObject({
      code: "failed-precondition",
      details: { reason: "recap_trip_not_ended" },
    });
    db().seed(`users/${U}`, { isChildAccount: true });
    await expect(call({ sessionId: TRIP })).rejects.toMatchObject({
      details: { reason: "unconsented_child" },
    });
    expect(db().store.has(`user_progression/${U}`)).toBe(false);
    expect(auditRows()).toEqual([]);
  });
});
