/**
 * SRS v3 §3.1.1 item 40 — `users/{uid}.activeFamilyId` is server-only.
 *
 * Since item 40 the rules refuse any client change to the field and the app no longer sends
 * it, so every flow a family needs must get its value from the server alone. Most flows were
 * already pinned elsewhere (consent grant, consent expiry, data-deletion exit, the inactivate
 * batch, device transfer); this file pins, through the real callable bodies, the four that
 * the app used to ALSO write or clear from the device and that had no flow-level assertion
 * on the user doc: create, adult approval, self-leave, and a captain removing a child — plus
 * inactivation for every member. No server write was added by item 40; these are parity pins.
 *
 * `FakeFirestore` stores the delete sentinel verbatim, so `"__delete__"` IS the field-delete
 * reaching the batch (the convention `wasEverInFamilyUserUpdates.test.ts` asserts against).
 */

import { describe, it, expect, beforeEach, vi } from "vitest";

const holder = vi.hoisted(() => ({
  db: undefined as any,
  deletedAuthUsers: [] as string[],
}));

vi.mock("firebase-admin", async () => {
  const { FakeFirestore } = await import("./testSupport/fakeFirestore");
  holder.db = new FakeFirestore();
  const firestore: any = () => holder.db;
  firestore.FieldValue = {
    serverTimestamp: () => "__serverTimestamp__",
    delete: () => "__delete__",
    arrayUnion: (...values: unknown[]) => ({ __arrayUnion__: values }),
    increment: (n: number) => ({ __increment__: n }),
  };
  firestore.Timestamp = {
    fromMillis: (ms: number) => ms,
    fromDate: (date: Date) => date.getTime(),
    now: () => Date.now(),
  };
  const auth: any = () => ({
    deleteUser: async (uid: string) => {
      holder.deletedAuthUsers.push(uid);
    },
  });
  const messaging: any = () => ({ send: async () => "sent" });
  return { default: { firestore, auth, messaging }, firestore, auth, messaging };
});

import type { FakeFirestore } from "./testSupport/fakeFirestore";
import {
  approveFamilyJoinRequest_CaptainStep,
  createFamily,
  inactivateFamily,
  removeFamilyMember,
  respondToFamilyInvite_UserStep,
} from "./family";
import { createShareCode, redeemShareCode } from "./shareCodes";
import { onAuthUserDeleted } from "./auth";
import { executeAccountDeletionForUser } from "./accountDeletion";

function db(): FakeFirestore {
  return holder.db as FakeFirestore;
}

type Runnable = { run: (data: unknown, context: unknown) => Promise<unknown> };

function context(uid: string): unknown {
  return { auth: { uid, token: { firebase: { sign_in_provider: "password" } } } };
}

const run = {
  createFamily: (uid: string, name: string) =>
    (createFamily as unknown as Runnable).run({ name }, context(uid)) as Promise<{
      familyId: string;
    }>,
  createShareCode: (uid: string, familyId: string) =>
    (createShareCode as unknown as Runnable).run(
      { type: "family", familyId },
      context(uid)
    ) as Promise<{ codeId: string; code: string }>,
  redeemShareCode: (uid: string, code: string) =>
    (redeemShareCode as unknown as Runnable).run(
      { code, expectedType: "family" },
      context(uid)
    ) as Promise<{ inviteId: string }>,
  acceptInvite: (uid: string, inviteId: string) =>
    (respondToFamilyInvite_UserStep as unknown as Runnable).run(
      { inviteId, response: "accept" },
      context(uid)
    ),
  approve: (uid: string, payload: Record<string, unknown>) =>
    (approveFamilyJoinRequest_CaptainStep as unknown as Runnable).run(
      { response: "approve", ...payload },
      context(uid)
    ),
  removeFamilyMember: (uid: string, familyId: string, memberId: string) =>
    (removeFamilyMember as unknown as Runnable).run({ familyId, memberId }, context(uid)),
  inactivateFamily: (uid: string, familyId: string) =>
    (inactivateFamily as unknown as Runnable).run({ familyId }, context(uid)),
};

function activeFamilyIdOf(uid: string): unknown {
  return db().store.get(`users/${uid}`)?.activeFamilyId;
}

/** A seeded family: parent (creator) + aunt (captain) + a consented child. */
function seedFamily(): void {
  const store = db();
  store.seed("families/fam1", { name: "Testers", creatorId: "parent", status: "active" });
  store.seed("families/fam1/members/parent", { role: "creator" });
  store.seed("families/fam1/members/aunt", { role: "captain" });
  store.seed("families/fam1/members/kid", { role: "scout", isChild: true });
  store.seed("users/parent", { activeFamilyId: "fam1", userName: "Parent" });
  store.seed("users/aunt", { activeFamilyId: "fam1", userName: "Aunt" });
  store.seed("users/kid", { activeFamilyId: "fam1", userName: "KidUser", isChildAccount: true });
}

beforeEach(() => {
  db().store.clear();
  db().writeCount = 0;
  holder.deletedAuthUsers.length = 0;
});

describe("item 40: the server writes activeFamilyId on every flow a family needs", () => {
  it("(a) createFamily sets the creator's own field", async () => {
    db().seed("users/captain", { userName: "Captain" });
    const { familyId } = await run.createFamily("captain", "Hammers");
    expect(activeFamilyIdOf("captain")).toBe(familyId);
  });

  it("(b) a captain approving an adult's join request sets the adult's field", async () => {
    db().seed("users/captain", { userName: "Captain" });
    db().seed("users/adult", { userName: "Grownup", avatarId: "fox" });
    const { familyId } = await run.createFamily("captain", "Hammers");
    const { code } = await run.createShareCode("captain", familyId);
    const { inviteId } = await run.redeemShareCode("adult", code);
    await run.acceptInvite("adult", inviteId);
    const requestId = [...db().store.entries()]
      .filter(([path]) => path.startsWith(`families/${familyId}/pending/`))
      .find(([, row]) => row.userId === "adult" && row.status === "pending")![0]
      .split("/")
      .pop()!;
    expect(activeFamilyIdOf("adult")).toBeUndefined();

    await run.approve("captain", { familyId, requestId });

    expect(activeFamilyIdOf("adult")).toBe(familyId);
  });

  it("(d) a member leaving clears their own field", async () => {
    seedFamily();
    await run.removeFamilyMember("aunt", "fam1", "aunt");
    expect(activeFamilyIdOf("aunt")).toBe("__delete__");
    expect(db().store.get("users/aunt")?.wasEverInFamily).toBe(true);
  });

  it("(e)/(f) a captain removing a child clears the child's field (the consent withdrawal)", async () => {
    seedFamily();
    await run.removeFamilyMember("parent", "fam1", "kid");
    expect(activeFamilyIdOf("kid")).toBe("__delete__");
    expect(db().store.get("users/kid")?.isChildAccount).toBe(true);
  });

  it("(g) inactivating the family clears every member's field", async () => {
    seedFamily();
    await run.inactivateFamily("parent", "fam1");
    expect(activeFamilyIdOf("parent")).toBe("__delete__");
    expect(activeFamilyIdOf("aunt")).toBe("__delete__");
    expect(activeFamilyIdOf("kid")).toBe("__delete__");
  });
});

/**
 * Item 40 review follow-up: `isRetiredGeneral` is client-writable and is never written by
 * the server, and the leave helper skips the `activeFamilyId` delete for a retired general.
 * A child's device that set it could therefore stop every exit path from removing the
 * consent proxy. A child is never a retired general for membership exit: these pin that the
 * field is cleared regardless of what the child's own user doc claims.
 */
describe("item 40: a child's client-written isRetiredGeneral cannot keep the consent proxy", () => {
  function seedFamilyWithRetiredGeneralKid(): void {
    seedFamily();
    db().seed("users/kid", {
      activeFamilyId: "fam1",
      userName: "KidUser",
      isChildAccount: true,
      isRetiredGeneral: true,
    });
  }

  it("removeFamilyMember (consent withdrawal) still clears the child's field", async () => {
    seedFamilyWithRetiredGeneralKid();
    await run.removeFamilyMember("parent", "fam1", "kid");
    expect(activeFamilyIdOf("kid")).toBe("__delete__");
  });

  it("inactivateFamily still clears the child's field", async () => {
    seedFamilyWithRetiredGeneralKid();
    await run.inactivateFamily("parent", "fam1");
    expect(activeFamilyIdOf("kid")).toBe("__delete__");
  });

  it("the creator's account deletion still clears the child's field", async () => {
    seedFamilyWithRetiredGeneralKid();
    await executeAccountDeletionForUser(
      db() as any,
      { userId: "parent", actorId: "parent", clientMetadata: null },
      { clearSearchIndexes: async () => undefined }
    );
    expect(activeFamilyIdOf("kid")).toBe("__delete__");
  });

  it("onAuthUserDeleted for the creator still clears the child's field", async () => {
    seedFamilyWithRetiredGeneralKid();
    await (onAuthUserDeleted as unknown as Runnable).run({ uid: "parent" }, {});
    expect(activeFamilyIdOf("kid")).toBe("__delete__");
  });

  it("an adult retired general keeps the pre-existing behaviour (field untouched)", async () => {
    seedFamily();
    db().seed("users/aunt", { activeFamilyId: "fam1", userName: "Aunt", isRetiredGeneral: true });
    await run.removeFamilyMember("aunt", "fam1", "aunt");
    expect(activeFamilyIdOf("aunt")).toBe("fam1");
  });
});
