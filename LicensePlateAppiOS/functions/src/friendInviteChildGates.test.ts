/**
 * FR-14 / FR-24 (COPPA F-5b) — the `friends.ts` wiring, run against the REAL callables with
 * `firebase-admin` replaced by a `FakeFirestore`.
 *
 * The acceptance cases are the point of this file. `sendFriendInvite` is not the only way an
 * `invites` row of type "friend" comes into existence — `redeemShareCode` mints one too, and
 * FR-24 requires children to keep calling it. So the edge-creating step is gated as well,
 * and these tests pin the two routes that would otherwise produce a child friend edge.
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
import { respondToFriendInvite, sendFriendInvite } from "./friends";
import {
  CHILD_CALLER_NOT_SEARCHABLE_MESSAGE,
  CHILD_TARGET_NOT_SEARCHABLE_MESSAGE,
} from "./childAccountCore";
import { INVITE_NOT_PENDING_REASON } from "./callableRefusalReasons";

function db(): FakeFirestore {
  return holder.db as FakeFirestore;
}

type Runnable = { run: (data: unknown, context: unknown) => Promise<unknown> };

function context(uid: string): unknown {
  return { auth: { uid, token: { firebase: { sign_in_provider: "password" } } } };
}

function send(fromUserId: string, toUserId: string) {
  return (sendFriendInvite as unknown as Runnable).run(
    { toUserId },
    context(fromUserId)
  );
}

function respond(inviteId: string, uid: string, response: string) {
  return (respondToFriendInvite as unknown as Runnable).run(
    { inviteId, response },
    context(uid)
  );
}

function friendEdges(): string[] {
  return db().docPathsMatching((path) => path.startsWith("friends/"));
}

beforeEach(() => {
  db().store.clear();
  db().writeCount = 0;
  db().seed("users/adult", { userName: "Grown" });
  db().seed("users/stranger", { userName: "Stranger" });
  db().seed("users/famkid", {
    userName: "FamKid",
    isChildAccount: true,
    activeFamilyId: "fam1",
  });
  db().seed("users/lonekid", { userName: "LoneKid", isChildAccount: true });
});

describe("FR-14: sendFriendInvite and children", () => {
  it("rejects a child target with the verbatim privacy-opt-out wording", async () => {
    for (const target of ["famkid", "lonekid"]) {
      await expect(send("adult", target)).rejects.toMatchObject({
        code: "permission-denied",
        message: CHILD_TARGET_NOT_SEARCHABLE_MESSAGE,
      });
    }
    expect(db().docPathsMatching((path) => path.startsWith("invites/"))).toEqual([]);
  });

  it("FR-24: rejects a child sender, consented or not", async () => {
    for (const sender of ["famkid", "lonekid"]) {
      await expect(send(sender, "adult")).rejects.toMatchObject({
        code: "permission-denied",
        message: CHILD_CALLER_NOT_SEARCHABLE_MESSAGE,
        details: { reason: "child_account" },
      });
    }
  });

  /**
   * FR-24 names `sendFriendInvite` as an oracle-sensitive surface ("no `details` payload").
   * These refusals stay reason-less until the owner rules; pinned so a change is deliberate.
   */
  it("the recipient's friend cap refusal carries no details", async () => {
    db().seed("users/stranger", { userName: "Stranger", friendCount: 100 });
    const error = await send("adult", "stranger").catch((e) => e);
    expect(error.code).toBe("failed-precondition");
    expect(error.message).toBe("Recipient has reached friend cap");
    expect(error.details).toBeUndefined();
  });

  it("the already-friends refusal carries no details", async () => {
    db().seed("friends/adult_stranger", {
      userA: "adult",
      userB: "stranger",
      status: "accepted",
    });
    const error = await send("adult", "stranger").catch((e) => e);
    expect(error.code).toBe("already-exists");
    expect(error.message).toBe("Friendship already exists");
    expect(error.details).toBeUndefined();
  });

  it("regression: adult to adult still works", async () => {
    const result = (await send("adult", "stranger")) as { inviteId: string };
    expect(db().store.get(`invites/${result.inviteId}`)).toMatchObject({
      type: "friend",
      fromUserId: "adult",
      toUserId: "stranger",
      status: "pending",
    });
  });
});

describe("FR-14: accepting cannot create a child friend edge", () => {
  it("blocks the share-code route — a friend code redeemed BY a child", async () => {
    // Exactly the row `redeemShareCode` writes: creator -> redeemer.
    db().seed("invites/viaCode", {
      type: "friend",
      fromUserId: "stranger",
      toUserId: "famkid",
      status: "pending",
      method: "code",
    });

    await expect(respond("viaCode", "famkid", "accept")).rejects.toMatchObject({
      code: "permission-denied",
      message: CHILD_TARGET_NOT_SEARCHABLE_MESSAGE,
    });
    expect(friendEdges()).toEqual([]);
    expect(db().store.get("invites/viaCode")).toMatchObject({ status: "pending" });
  });

  it("blocks the share-code route — a code the child created before being flagged", async () => {
    db().seed("invites/viaKidCode", {
      type: "friend",
      fromUserId: "famkid",
      toUserId: "stranger",
      status: "pending",
      method: "code",
    });

    await expect(respond("viaKidCode", "stranger", "accept")).rejects.toMatchObject({
      code: "permission-denied",
    });
    expect(friendEdges()).toEqual([]);
  });

  it("blocks a stale in-family invite that predates the flag (FR-36 spares those)", async () => {
    db().seed("invites/inFamily", {
      type: "friend",
      fromUserId: "adult",
      toUserId: "famkid",
      status: "pending",
      method: "search",
    });

    await expect(respond("inFamily", "famkid", "accept")).rejects.toMatchObject({
      code: "permission-denied",
    });
    expect(friendEdges()).toEqual([]);
  });

  it("never blocks a DECLINE — refusing contact is always protective", async () => {
    db().seed("invites/viaCode", {
      type: "friend",
      fromUserId: "stranger",
      toUserId: "famkid",
      status: "pending",
      method: "code",
    });

    await expect(respond("viaCode", "famkid", "decline")).resolves.toMatchObject({
      success: true,
    });
    expect(db().store.get("invites/viaCode")).toMatchObject({ status: "declined" });
    expect(friendEdges()).toEqual([]);
  });

  it("regression: an adult pair still forms an edge and bumps both friendCounts", async () => {
    db().seed("invites/adultPair", {
      type: "friend",
      fromUserId: "adult",
      toUserId: "stranger",
      status: "pending",
      method: "search",
    });

    await expect(respond("adultPair", "stranger", "accept")).resolves.toMatchObject({
      success: true,
    });
    expect(friendEdges()).toEqual(["friends/adult_stranger"]);
    expect(db().store.get("users/adult")).toMatchObject({ friendCount: 1 });
    expect(db().store.get("users/stranger")).toMatchObject({ friendCount: 1 });
  });
});

describe("respondToFriendInvite refusal reasons", () => {
  it("an invite that is no longer pending carries invite_not_pending", async () => {
    db().seed("invites/answered", {
      type: "friend",
      fromUserId: "adult",
      toUserId: "stranger",
      status: "declined",
      method: "search",
    });
    await expect(respond("answered", "stranger", "accept")).rejects.toMatchObject({
      code: "failed-precondition",
      message: "Invite already responded to",
      details: { reason: INVITE_NOT_PENDING_REASON },
    });
    expect(friendEdges()).toEqual([]);
  });

  /**
   * The child-party refusal at accept is merged on purpose with the child-target wording
   * (FR-24): it must stay reason-less whichever party is the child.
   */
  it("the child-party refusal at accept carries no details", async () => {
    db().seed("invites/toKid", {
      type: "friend",
      fromUserId: "stranger",
      toUserId: "famkid",
      status: "pending",
      method: "code",
    });
    db().seed("invites/fromKid", {
      type: "friend",
      fromUserId: "famkid",
      toUserId: "stranger",
      status: "pending",
      method: "code",
    });
    for (const [inviteId, uid] of [
      ["toKid", "famkid"],
      ["fromKid", "stranger"],
    ]) {
      const error = await respond(inviteId, uid, "accept").catch((e) => e);
      expect(error.code).toBe("permission-denied");
      expect(error.message).toBe(CHILD_TARGET_NOT_SEARCHABLE_MESSAGE);
      expect(error.details).toBeUndefined();
    }
  });
});
