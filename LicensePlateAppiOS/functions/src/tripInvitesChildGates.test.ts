/**
 * FR-13 / FR-24 / FR-38 (COPPA F-5b) — the `tripInvites.ts` wiring, run against the REAL
 * callables (`Runnable.run` is the raw handler in firebase-functions v1) with
 * `firebase-admin` replaced by a `FakeFirestore`.
 *
 * The rule itself is exhaustively covered in `tripChildParticipation.test.ts`; what this
 * file pins is the part a reviewer has to trust for privacy reasons — WHICH rejection each
 * case produces:
 *   - on a trip with NO child already aboard, a child TARGET is refused with the verbatim
 *     privacy-opt-out wording, so a sender can never use trip invites as a child-detector;
 *   - a child already ON the roster (including a child sender) gets the explicit
 *     family-only reason, which discloses nothing the actor does not already know — and on
 *     such a trip it is the reply for EVERY outsider, child or adult (COPPA, 2026-12-03).
 * Plus FR-13's new `assertRegisteredAccount`, and that a decline is never blocked.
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
  };
  firestore.Timestamp = {
    fromMillis: (ms: number) => ({ toMillis: () => ms }),
    fromDate: (date: Date) => ({ toMillis: () => date.getTime() }),
  };
  return { default: { firestore }, firestore };
});

import type { FakeFirestore } from "./testSupport/fakeFirestore";
import { respondToTripInvite, sendTripInvite } from "./tripInvites";
import {
  CHILD_FAMILY_ONLY_TRIP_MESSAGE,
  CHILD_TARGET_NOT_SEARCHABLE_MESSAGE,
} from "./childAccountCore";
import {
  TRIP_FAMILY_ONLY_REASON,
  TRIP_INVITE_FAMILY_ONLY_REASON,
} from "./callableRefusalReasons";

function db(): FakeFirestore {
  return holder.db as FakeFirestore;
}

type Runnable = { run: (data: unknown, context: unknown) => Promise<unknown> };

function context(uid: string, provider = "password"): unknown {
  return { auth: { uid, token: { firebase: { sign_in_provider: provider } } } };
}

function send(data: Record<string, unknown>, uid: string, provider?: string) {
  return (sendTripInvite as unknown as Runnable).run(data, context(uid, provider));
}

function respond(data: Record<string, unknown>, uid: string) {
  return (respondToTripInvite as unknown as Runnable).run(data, context(uid));
}

beforeEach(() => {
  db().store.clear();
  db().writeCount = 0;

  db().seed("users/parent", { userName: "Parent", activeFamilyId: "fam1" });
  db().seed("users/kid", {
    userName: "Kid",
    isChildAccount: true,
    activeFamilyId: "fam1",
  });
  db().seed("families/fam1/members/parent", { role: "creator" });
  db().seed("families/fam1/members/kid", { role: "scout", isChild: true });

  db().seed("users/stranger", { userName: "Stranger" });

  db().seed("trip_sessions/s1", { name: "Trip", createdBy: "parent" });
  db().seed("trip_sessions/s1/members/parent", { role: "owner" });
});

const BASE = { tripSessionId: "s1", tripName: "Trip" };

describe("FR-13: sendTripInvite requires a registered account", () => {
  it("rejects anonymous senders (previously accepted a bare context.auth)", async () => {
    await expect(
      send({ ...BASE, toUserId: "stranger" }, "anon", "anonymous")
    ).rejects.toMatchObject({
      code: "failed-precondition",
      message: expect.stringMatching(/registered account/i),
    });
  });

  it("still rejects unauthenticated callers", async () => {
    await expect(
      (sendTripInvite as unknown as Runnable).run(
        { ...BASE, toUserId: "stranger" },
        {}
      )
    ).rejects.toMatchObject({ code: "unauthenticated" });
  });
});

describe("FR-13/FR-38: child as the invite target", () => {
  it("refuses a stranger with the verbatim privacy-opt-out wording (non-disclosing)", async () => {
    db().seed("trip_sessions/s1/members/stranger", { role: "member" });
    await expect(send({ ...BASE, toUserId: "kid" }, "stranger")).rejects.toMatchObject({
      code: "permission-denied",
      message: CHILD_TARGET_NOT_SEARCHABLE_MESSAGE,
    });
    expect(db().docPathsMatching((path) => path.startsWith("trip_invites/"))).toEqual([]);
  });

  it("refuses a family sender when a non-family participant is already aboard", async () => {
    db().seed("trip_sessions/s1/members/stranger", { role: "member" });
    await expect(send({ ...BASE, toUserId: "kid" }, "parent")).rejects.toMatchObject({
      code: "permission-denied",
      message: CHILD_TARGET_NOT_SEARCHABLE_MESSAGE,
    });
  });

  it("allows a family sender inviting the child into an all-family trip", async () => {
    const result = (await send({ ...BASE, toUserId: "kid" }, "parent")) as {
      inviteId: string;
    };
    expect(result.inviteId).toBeTruthy();
    expect(db().store.get(`trip_invites/${result.inviteId}`)).toMatchObject({
      toUserId: "kid",
      status: "pending",
    });
  });
});

describe("FR-38: the other direction, and the child as sender", () => {
  beforeEach(() => {
    db().seed("trip_sessions/s1/members/kid", { role: "member" });
  });

  it("refuses pulling a non-family user into a child-containing trip, explicitly", async () => {
    await expect(
      send({ ...BASE, toUserId: "stranger" }, "parent")
    ).rejects.toMatchObject({
      code: "failed-precondition",
      message: CHILD_FAMILY_ONLY_TRIP_MESSAGE,
    });
  });

  /**
   * Owner 2026-12-03 ("Codes for them make sense."): the family-only refusal on SEND carries
   * `trip_invite_family_only` — for an adult sender and for the child sender alike. The child
   * is already on the roster, so the reason tells the sender nothing new. It is NOT the
   * accept path's `trip_family_only` (that sentence is written for the person joining).
   */
  it("the family-only refusal on send carries trip_invite_family_only", async () => {
    const fromAdult = await send({ ...BASE, toUserId: "stranger" }, "parent").catch((e) => e);
    const fromChild = await send({ ...BASE, toUserId: "stranger" }, "kid").catch((e) => e);
    for (const error of [fromAdult, fromChild]) {
      expect(error.code).toBe("failed-precondition");
      expect(error.message).toBe(CHILD_FAMILY_ONLY_TRIP_MESSAGE);
      expect(error.details).toEqual({ reason: TRIP_INVITE_FAMILY_ONLY_REASON });
    }
  });

  it("FR-24: refuses a child sender inviting outside their family, explicitly", async () => {
    await expect(
      send({ ...BASE, toUserId: "stranger" }, "kid")
    ).rejects.toMatchObject({
      code: "failed-precondition",
      message: CHILD_FAMILY_ONLY_TRIP_MESSAGE,
    });
  });
});

/**
 * FR-24 after the 2026-12-03 send reasons: on a trip with no child already aboard, a child
 * TARGET is still refused with the privacy-opt-out wording and no details, and a child
 * CALLER's refusals other than the family-only one (which names a rule the child is already
 * part of) carry no details either. A trip that holds a child: see the COPPA block below.
 */
describe("FR-24: with no child aboard, a child target and a child caller keep the reason-less refusals", () => {
  beforeEach(() => {
    db().seed("users/otherkid", {
      userName: "OtherKid",
      isChildAccount: true,
      activeFamilyId: "fam2",
    });
    db().seed("families/fam2/members/otherkid", { role: "scout", isChild: true });
  });

  it("a child target gets the verbatim privacy-opt-out refusal with no details", async () => {
    // A family sender with an outsider aboard, and a stranger sender: no child is on the
    // roster yet, so both reach the child-joiner branch. (A child sender of another family
    // no longer does — see the COPPA block below.)
    db().seed("trip_sessions/s1/members/stranger", { role: "member" });
    const fromFamily = await send({ ...BASE, toUserId: "kid" }, "parent").catch((e) => e);
    const fromStranger = await send({ ...BASE, toUserId: "kid" }, "stranger").catch((e) => e);
    for (const error of [fromFamily, fromStranger]) {
      expect(error.code).toBe("permission-denied");
      expect(error.message).toBe(CHILD_TARGET_NOT_SEARCHABLE_MESSAGE);
      expect(error.details).toBeUndefined();
    }
  });

  it("a child caller who is not on the trip gets the membership refusal with no details", async () => {
    const error = await send({ ...BASE, toUserId: "stranger" }, "otherkid").catch((e) => e);
    expect(error.code).toBe("permission-denied");
    expect(error.message).toBe("Not a member of this trip session");
    expect(error.details).toBeUndefined();
  });
});

/**
 * COPPA (FR-24) — DO NOT CHANGE. Found 2026-12-03; owner: "make them 1 sentence".
 *
 * On a trip that holds a child, an outsider who is a CHILD and an outsider who is an ADULT
 * must be refused with the same code, the same message and the same details. Until
 * 2026-12-03 the outside child got the short "not searchable" refusal and the outside adult
 * the family-only one, so on such a trip the short reply meant "that account is a child's".
 * The family-only reply tells the sender nothing new: the sender is on the trip with that
 * child, so the sender is the child or one of the child's family.
 */
describe("COPPA FR-24: on a trip that holds a child, every outsider is refused identically", () => {
  beforeEach(() => {
    db().seed("users/otherkid", {
      userName: "OtherKid",
      isChildAccount: true,
      activeFamilyId: "fam2",
    });
    db().seed("families/fam2/members/otherkid", { role: "scout", isChild: true });
    db().seed("users/lonekid", { userName: "Lone", isChildAccount: true }); // no family
  });

  function refusalOf(error: any) {
    return { code: error.code, message: error.message, details: error.details };
  }

  const FAMILY_ONLY_ON_SEND = {
    code: "failed-precondition",
    message: CHILD_FAMILY_ONLY_TRIP_MESSAGE,
    details: { reason: TRIP_INVITE_FAMILY_ONLY_REASON },
  };

  it("an adult sender: outside adult, outside child, unconsented child and unknown id", async () => {
    db().seed("trip_sessions/s1/members/kid", { role: "member" });
    for (const toUserId of ["stranger", "otherkid", "lonekid", "no-such-user"]) {
      const error = await send({ ...BASE, toUserId }, "parent").catch((e) => e);
      expect(refusalOf(error)).toEqual(FAMILY_ONLY_ON_SEND);
    }
    expect(db().docPathsMatching((path) => path.startsWith("trip_invites/"))).toEqual([]);
  });

  it("a child sender: outside adult and a child of another family", async () => {
    db().seed("trip_sessions/s2", { name: "Trip 2", createdBy: "otherkid" });
    db().seed("trip_sessions/s2/members/otherkid", { role: "owner" });
    const trip2 = { tripSessionId: "s2", tripName: "Trip 2" };
    for (const toUserId of ["stranger", "kid", "lonekid"]) {
      const error = await send({ ...trip2, toUserId }, "otherkid").catch((e) => e);
      expect(refusalOf(error)).toEqual(FAMILY_ONLY_ON_SEND);
    }
    expect(db().docPathsMatching((path) => path.startsWith("trip_invites/"))).toEqual([]);
  });

  it("a child sender whose trip does not exist yet (the first invite would create it)", async () => {
    const newTrip = { tripSessionId: "s-new", tripName: "New Trip" };
    for (const toUserId of ["stranger", "kid", "lonekid"]) {
      const error = await send({ ...newTrip, toUserId }, "otherkid").catch((e) => e);
      expect(refusalOf(error)).toEqual(FAMILY_ONLY_ON_SEND);
    }
    expect(db().store.has("trip_sessions/s-new")).toBe(false);
    expect(db().docPathsMatching((path) => path.startsWith("trip_invites/"))).toEqual([]);
  });

  it("a child of the SAME family can still be invited onto that trip", async () => {
    db().seed("trip_sessions/s1/members/kid", { role: "member" });
    db().seed("users/kidsister", {
      userName: "Sis",
      isChildAccount: true,
      activeFamilyId: "fam1",
    });
    db().seed("families/fam1/members/kidsister", { role: "scout", isChild: true });
    const result = (await send({ ...BASE, toUserId: "kidsister" }, "parent")) as {
      inviteId: string;
    };
    expect(result.inviteId).toBeTruthy();
  });
});

describe("FR-38: accept-path re-verification", () => {
  beforeEach(() => {
    db().seed("trip_invites/inv1", {
      tripSessionId: "s1",
      tripName: "Trip",
      fromUserId: "parent",
      toUserId: "stranger",
      status: "pending",
      method: "search",
    });
  });

  it("rejects acceptance once a child has joined the trip", async () => {
    db().seed("trip_sessions/s1/members/kid", { role: "member" });
    await expect(
      respond({ inviteId: "inv1", response: "accept" }, "stranger")
    ).rejects.toMatchObject({
      code: "failed-precondition",
      message: CHILD_FAMILY_ONLY_TRIP_MESSAGE,
      details: { reason: TRIP_FAMILY_ONLY_REASON },
    });
    // The invite is left pending rather than silently consumed.
    expect(db().store.get("trip_invites/inv1")).toMatchObject({ status: "pending" });
    expect(db().store.has("trip_sessions/s1/members/stranger")).toBe(false);
  });

  it("gives the CHILD who accepts the same reply when an outsider is already aboard", async () => {
    db().seed("trip_sessions/s1/members/stranger", { role: "member" });
    db().seed("trip_invites/invKid", {
      tripSessionId: "s1",
      tripName: "Trip",
      fromUserId: "parent",
      toUserId: "kid",
      status: "pending",
      method: "search",
    });
    await expect(
      respond({ inviteId: "invKid", response: "accept" }, "kid")
    ).rejects.toMatchObject({
      code: "failed-precondition",
      message: CHILD_FAMILY_ONLY_TRIP_MESSAGE,
      details: { reason: TRIP_FAMILY_ONLY_REASON },
    });
    expect(db().store.get("trip_invites/invKid")).toMatchObject({ status: "pending" });
    expect(db().store.has("trip_sessions/s1/members/kid")).toBe(false);
  });

  it("never blocks a DECLINE — refusing is always safe", async () => {
    db().seed("trip_sessions/s1/members/kid", { role: "member" });
    await expect(
      respond({ inviteId: "inv1", response: "decline" }, "stranger")
    ).resolves.toMatchObject({ success: true });
    expect(db().store.get("trip_invites/inv1")).toMatchObject({ status: "declined" });
  });
});
