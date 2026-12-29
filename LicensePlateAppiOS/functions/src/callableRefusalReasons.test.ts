/**
 * Owner 2026-12-03 — "keep the detail of each server refusal". Refusals that no other suite
 * seeds get their `details.reason` pinned here, against the REAL callables with
 * `firebase-admin` replaced by a `FakeFirestore` (same shape as `tripInvitesChildGates.test.ts`).
 * Code and English message are pinned alongside, since both must stay unchanged.
 */

import { describe, it, expect, beforeEach, afterEach, vi } from "vitest";

const holder = vi.hoisted(() => ({ db: undefined as any }));

vi.mock("firebase-admin", async () => {
  const { FakeFirestore } = await import("./testSupport/fakeFirestore");
  holder.db = new FakeFirestore();
  const firestore: any = () => holder.db;
  firestore.FieldValue = {
    serverTimestamp: () => "__serverTimestamp__",
    delete: () => "__delete__",
  };
  firestore.Timestamp = {
    fromMillis: (ms: number) => ({ toMillis: () => ms }),
    fromDate: (date: Date) => ({ toMillis: () => date.getTime() }),
  };
  return { default: { firestore }, firestore };
});

import { FakeDocumentSnapshot, type FakeFirestore } from "./testSupport/fakeFirestore";
import { createFamily, respondToFamilyInvite_UserStep } from "./family";
import { cancelTripInvite, respondToTripInvite } from "./tripInvites";
import {
  ADULT_YEAR_MONTH_INVALID_REASON,
  AGE_GROUP_INVALID_REASON,
  FAMILY_TOO_NEW_FOR_TEEN_CLEAR_REASON,
  MEMBER_IS_CHILD_REASON,
  MEMBER_NOT_CHILD_REASON,
  MEMBER_NOT_TEEN_REASON,
  TEEN_CLEAR_EVIDENCE_REQUIRED_REASON,
  TEEN_CLEAR_REASON_REQUIRED_REASON,
  TEEN_SOURCE_INVALID_REASON,
  TEEN_CANNOT_CREATE_FAMILY_REASON,
  MANAGER_NOT_ADULT_REASON,
  CAPTAIN_CHANGE_CREATOR_ONLY_REASON,
  CAPTAIN_TARGET_IS_CHILD_REASON,
  CAPTAIN_TARGET_IS_TEEN_REASON,
  CAPTAIN_TARGET_NOT_REGISTERED_REASON,
  CAPTAIN_LIMIT_REACHED_REASON,
  MEMBER_IS_CAPTAIN_REASON,
  RECAP_TRIP_NOT_ENDED_REASON,
  RECAP_NOT_TRIP_MEMBER_REASON,
  ALREADY_FRIENDS_REASON,
  ALREADY_IN_FAMILY_REASON,
  CALLABLE_REFUSAL_REASONS,
  INVITE_EXPIRED_REASON,
  INVITE_NOT_PENDING_REASON,
  RECIPIENT_FRIEND_CAP_REACHED_REASON,
  SHARE_CODE_EXPIRED_REASON,
  SHARE_CODE_OWN_REASON,
  TRIP_FAMILY_ONLY_REASON,
  TRIP_INVITE_ALREADY_PARTICIPANT_REASON,
  TRIP_INVITE_FAMILY_ONLY_REASON,
  USER_NAME_TAKEN_REASON,
} from "./callableRefusalReasons";

function db(): FakeFirestore {
  return holder.db as FakeFirestore;
}

type Runnable = { run: (data: unknown, context: unknown) => Promise<unknown> };

function context(uid: string): unknown {
  return { auth: { uid, token: { firebase: { sign_in_provider: "password" } } } };
}

function call(fn: unknown, data: Record<string, unknown>, uid: string) {
  return (fn as Runnable).run(data, context(uid));
}

beforeEach(() => {
  db().store.clear();
  db().writeCount = 0;
  db().seed("users/sender", { userName: "Sender" });
  db().seed("users/recipient", { userName: "Recipient" });
  db().seed("trip_sessions/s1", { name: "Trip", createdBy: "sender" });
  db().seed("trip_sessions/s1/members/sender", { role: "owner" });
});

afterEach(() => {
  vi.restoreAllMocks();
});

describe("the reason list", () => {
  it("lists each reason once, in snake_case", () => {
    expect(new Set(CALLABLE_REFUSAL_REASONS).size).toBe(CALLABLE_REFUSAL_REASONS.length);
    for (const reason of CALLABLE_REFUSAL_REASONS) {
      expect(reason).toMatch(/^[a-z]+(_[a-z]+)*$/);
    }
    expect([...CALLABLE_REFUSAL_REASONS].sort()).toEqual(
      [
        ALREADY_IN_FAMILY_REASON,
        INVITE_EXPIRED_REASON,
        INVITE_NOT_PENDING_REASON,
        SHARE_CODE_EXPIRED_REASON,
        SHARE_CODE_OWN_REASON,
        TRIP_FAMILY_ONLY_REASON,
        RECIPIENT_FRIEND_CAP_REACHED_REASON,
        ALREADY_FRIENDS_REASON,
        TRIP_INVITE_ALREADY_PARTICIPANT_REASON,
        TRIP_INVITE_FAMILY_ONLY_REASON,
        USER_NAME_TAKEN_REASON,
        // SRS L125: the teen group's refusals (pinned against the calls in teenAgeGroup.test.ts).
        ADULT_YEAR_MONTH_INVALID_REASON,
        TEEN_SOURCE_INVALID_REASON,
        AGE_GROUP_INVALID_REASON,
        MEMBER_IS_CHILD_REASON,
        MEMBER_NOT_TEEN_REASON,
        TEEN_CLEAR_REASON_REQUIRED_REASON,
        TEEN_CLEAR_EVIDENCE_REQUIRED_REASON,
        FAMILY_TOO_NEW_FOR_TEEN_CLEAR_REASON,
        MEMBER_NOT_CHILD_REASON,
        // SRS L126: the second Captain and "Adults only" (pinned against the calls in
        // secondCaptain.test.ts).
        TEEN_CANNOT_CREATE_FAMILY_REASON,
        MANAGER_NOT_ADULT_REASON,
        CAPTAIN_CHANGE_CREATOR_ONLY_REASON,
        CAPTAIN_TARGET_IS_CHILD_REASON,
        CAPTAIN_TARGET_IS_TEEN_REASON,
        CAPTAIN_TARGET_NOT_REGISTERED_REASON,
        CAPTAIN_LIMIT_REACHED_REASON,
        MEMBER_IS_CAPTAIN_REASON,
        // Pinned against the call in recordTripRecapShared.test.ts.
        RECAP_TRIP_NOT_ENDED_REASON,
        RECAP_NOT_TRIP_MEMBER_REASON,
      ].sort()
    );
  });

  it("the teen twins are not the child reasons", () => {
    expect(TEEN_CLEAR_EVIDENCE_REQUIRED_REASON).toBe("teen_clear_evidence_required");
    expect(TEEN_CLEAR_EVIDENCE_REQUIRED_REASON).not.toBe("child_clear_evidence_required");
    expect(FAMILY_TOO_NEW_FOR_TEEN_CLEAR_REASON).toBe("family_too_new_for_teen_clear");
    expect(FAMILY_TOO_NEW_FOR_TEEN_CLEAR_REASON).not.toBe("family_too_new_for_child_clear");
  });

  it("the send-path family-only reason is not the accept path's", () => {
    expect(TRIP_INVITE_FAMILY_ONLY_REASON).toBe("trip_invite_family_only");
    expect(TRIP_INVITE_FAMILY_ONLY_REASON).not.toBe(TRIP_FAMILY_ONLY_REASON);
    expect(RECIPIENT_FRIEND_CAP_REACHED_REASON).toBe("recipient_friend_cap_reached");
    expect(ALREADY_FRIENDS_REASON).toBe("already_friends");
    expect(TRIP_INVITE_ALREADY_PARTICIPANT_REASON).toBe("trip_invite_already_participant");
  });
});

describe("createFamily", () => {
  it("a caller already in a family gets already_in_family", async () => {
    db().seed("users/sender", { userName: "Sender", activeFamilyId: "fam1" });
    await expect(call(createFamily, { name: "Second" }, "sender")).rejects.toMatchObject({
      code: "failed-precondition",
      message: "User already has an active family",
      details: { reason: ALREADY_IN_FAMILY_REASON },
    });
    expect(db().docPathsMatching((path) => path.startsWith("families/"))).toEqual([]);
  });
});

describe("respondToFamilyInvite_UserStep", () => {
  it("an invite that is no longer pending gets invite_not_pending", async () => {
    db().seed("invites/fi1", {
      type: "family",
      familyId: "fam1",
      fromUserId: "sender",
      toUserId: "recipient",
      status: "declined",
    });
    await expect(
      call(respondToFamilyInvite_UserStep, { inviteId: "fi1", response: "accept" }, "recipient")
    ).rejects.toMatchObject({
      code: "failed-precondition",
      message: "Invite already responded to",
      details: { reason: INVITE_NOT_PENDING_REASON },
    });
  });
});

describe("respondToTripInvite", () => {
  it("an invite that is no longer pending gets invite_not_pending", async () => {
    db().seed("trip_invites/ti1", {
      tripSessionId: "s1",
      tripName: "Trip",
      fromUserId: "sender",
      toUserId: "recipient",
      status: "accepted",
      method: "search",
    });
    await expect(
      call(respondToTripInvite, { inviteId: "ti1", response: "accept" }, "recipient")
    ).rejects.toMatchObject({
      code: "failed-precondition",
      message: "Invite already responded to",
      details: { reason: INVITE_NOT_PENDING_REASON },
    });
  });

  it("an expired invite gets invite_expired", async () => {
    db().seed("trip_invites/ti2", {
      tripSessionId: "s1",
      tripName: "Trip",
      fromUserId: "sender",
      toUserId: "recipient",
      status: "pending",
      method: "search",
      expiresAt: Date.now() - 1000,
    });
    // `FakeFirestore` JSON-clones every read, so a Timestamp's `toMillis` cannot survive a
    // seed. Hand the callable a Timestamp-shaped `expiresAt` for this one document.
    const originalData = FakeDocumentSnapshot.prototype.data;
    vi.spyOn(FakeDocumentSnapshot.prototype, "data").mockImplementation(function (
      this: FakeDocumentSnapshot
    ) {
      const data = originalData.call(this);
      if (this.ref.path !== "trip_invites/ti2" || !data || typeof data.expiresAt !== "number") {
        return data;
      }
      const ms = data.expiresAt;
      return { ...data, expiresAt: { toMillis: () => ms } };
    });

    await expect(
      call(respondToTripInvite, { inviteId: "ti2", response: "accept" }, "recipient")
    ).rejects.toMatchObject({
      code: "failed-precondition",
      message: "Invite has expired",
      details: { reason: INVITE_EXPIRED_REASON },
    });
    expect(db().store.get("trip_invites/ti2")).toMatchObject({ status: "expired" });
  });
});

describe("cancelTripInvite", () => {
  it("an invite that is no longer pending gets invite_not_pending", async () => {
    db().seed("trip_invites/ti3", {
      tripSessionId: "s1",
      tripName: "Trip",
      fromUserId: "sender",
      toUserId: "recipient",
      status: "declined",
      method: "search",
    });
    await expect(call(cancelTripInvite, { inviteId: "ti3" }, "sender")).rejects.toMatchObject({
      code: "failed-precondition",
      message: "Invite is no longer pending",
      details: { reason: INVITE_NOT_PENDING_REASON },
    });
  });
});
