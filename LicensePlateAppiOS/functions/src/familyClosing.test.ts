/**
 * The owner's order for closing a family (owner 2026-12-05, SRS L27 (b)): mark the family,
 * remove each child's consent (one write per child), close the family and clear the mark
 * (one write), then the user's own data. And the single write for one member's exit at the
 * four single-child places.
 *
 * `FakeFirestore.failNextCommit` stands for any stop between two writes (a crash, a time-out,
 * an error): the next batch or transaction commit throws before it applies anything.
 */

import { describe, it, expect, beforeEach, vi } from "vitest";

const holder = vi.hoisted(() => ({ db: undefined as any }));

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
  firestore.Timestamp = {
    fromMillis: (ms: number) => ms,
    fromDate: (date: Date) => date.getTime(),
    now: () => Date.now(),
  };
  const auth: any = () => ({ deleteUser: async () => undefined });
  const messaging: any = () => ({ send: async () => "sent" });
  return { default: { firestore, auth, messaging }, firestore, auth, messaging };
});

import { FakeTransaction, type FakeFirestore } from "./testSupport/fakeFirestore";
import { executeAccountDeletionForUser } from "./accountDeletion";
import { inactivateFamily, removeFamilyMember } from "./family";
import { onAuthUserDeleted } from "./auth";
import { sweepExpiredConsentRequests } from "./consentRequests";
import { CONSENT_REQUESTS_COLLECTION } from "./consentRequestsCore";
import { requestChildDataDeletionFlow } from "./familyChildStatusFlows";
import {
  closeFamilyInOwnerOrder,
  closeMarkedFamily,
  closeShapeForMethod,
  endChildMembersOfClosingFamily,
  markFamilyClosing,
  type FamilyClosingRequest,
} from "./familyClosing";

function db(): FakeFirestore {
  return holder.db as FakeFirestore;
}

type Runnable = { run: (data: unknown, context: unknown) => Promise<unknown> };

function context(uid: string): unknown {
  return { auth: { uid, token: { firebase: { sign_in_provider: "password" } } } };
}

const deletionDeps = {
  clearSearchIndexes: async () => undefined,
  deleteRevenueCatCustomer: async () => ({ outcome: "deleted" as const }),
};

const PARENT = "parent";
const AUNT = "aunt";

function deleteParentAccount() {
  return executeAccountDeletionForUser(
    db() as any,
    { userId: PARENT, actorId: PARENT, clientMetadata: null },
    deletionDeps
  );
}

function seedChild(familyId: string, kid: string): void {
  const store = db();
  store.seed(`families/${familyId}/members/${kid}`, { role: "scout", isChild: true });
  store.seed(`users/${kid}`, {
    activeFamilyId: familyId,
    userName: `User${kid}`,
    isChildAccount: true,
  });
  store.seed(`users/${kid}/private/guardianship`, {
    guardianUid: PARENT,
    familyId,
    grantedAtMillis: 1,
  });
  store.seed(`users/${kid}/private/fcm`, { token: `${kid}-push-token` });
}

/** PARENT created `familyId` (active) with AUNT (captain) and the given children. */
function seedFamily(familyId = "fam1", kids = ["kid1", "kid2"]): void {
  const store = db();
  store.seed(`families/${familyId}`, { name: "Testers", creatorId: PARENT, status: "active" });
  store.seed(`families/${familyId}/members/${PARENT}`, { role: "creator" });
  store.seed(`families/${familyId}/members/${AUNT}`, { role: "captain" });
  store.seed(`users/${PARENT}`, { activeFamilyId: familyId, userName: "Parent" });
  store.seed(`users/${AUNT}`, { activeFamilyId: familyId, userName: "Aunt" });
  for (const kid of kids) seedChild(familyId, kid);
}

function rows(eventType: string, subjectId?: string): Record<string, unknown>[] {
  return db()
    .docPathsMatching((path) => path.startsWith("audit_logs/"))
    .map((path) => db().store.get(path)!)
    .filter((row) => row.eventType === eventType)
    .filter((row) => subjectId === undefined || row.subjectId === subjectId);
}

function family(familyId = "fam1"): Record<string, unknown> | undefined {
  return db().store.get(`families/${familyId}`);
}

function expectChildUntouched(kid: string, familyId = "fam1"): void {
  expect(db().store.has(`families/${familyId}/members/${kid}`)).toBe(true);
  expect(db().store.get(`users/${kid}`)?.activeFamilyId).toBe(familyId);
  expect(db().store.get(`users/${kid}/private/guardianship`)?.endedAtMillis).toBeUndefined();
  expect(db().store.has(`users/${kid}/private/fcm`)).toBe(true);
  expect(rows("AUDIT_PARENTAL_CONSENT_REVOKED", kid)).toHaveLength(0);
}

function expectChildEnded(kid: string, reason: string, familyId = "fam1"): void {
  expect(db().store.has(`families/${familyId}/members/${kid}`)).toBe(false);
  expect(db().store.get(`users/${kid}`)?.activeFamilyId).toBeUndefined();
  const record = db().store.get(`users/${kid}/private/guardianship`)!;
  expect(typeof record.endedAtMillis).toBe("number");
  expect(record.endedReason).toBe(reason);
  expect(db().store.has(`users/${kid}/private/fcm`)).toBe(false);
  const revoked = rows("AUDIT_PARENTAL_CONSENT_REVOKED", kid);
  expect(revoked).toHaveLength(1);
  expect((revoked[0].metadata as Record<string, unknown>).reason).toBe(reason);
}

beforeEach(() => {
  db().store.clear();
  db().writeCount = 0;
});

/** Makes every transaction read of `kid`'s guardianship record fail; returns the undo. */
function failGuardianshipRead(kid: string): () => void {
  const proto = FakeTransaction.prototype as unknown as Record<string, any>;
  const originalGet = proto.get;
  proto.get = function (ref: { path?: string }) {
    if (ref.path === `users/${kid}/private/guardianship`) {
      return Promise.reject(new Error("guardianship read failed"));
    }
    return originalGet.call(this, ref);
  };
  return () => {
    proto.get = originalGet;
  };
}

describe("a creator's account deletion closes the family in the owner's order", () => {
  it("the mark lands first, before any child write, and the status stays active until the close", async () => {
    seedFamily();
    const atEachCommit: Array<{ marked: boolean; status: unknown; kidMembers: number }> = [];
    const store = db() as any;
    const original = store.consumeCommitFailure.bind(store);
    store.consumeCommitFailure = () => {
      atEachCommit.push({
        marked: typeof family()?.closing === "object",
        status: family()?.status,
        kidMembers: ["kid1", "kid2"].filter((kid) => store.store.has(`families/fam1/members/${kid}`))
          .length,
      });
      original();
    };
    try {
      await deleteParentAccount();
    } finally {
      delete store.consumeCommitFailure;
    }

    // Commit 1 is the mark: nothing marked, both children still members.
    expect(atEachCommit[0]).toEqual({ marked: false, status: "active", kidMembers: 2 });
    // Commit 2 is the first child's write: the mark is there, the family still active.
    expect(atEachCommit[1]).toEqual({ marked: true, status: "active", kidMembers: 2 });
    expect(atEachCommit[2]).toEqual({ marked: true, status: "active", kidMembers: 1 });
    // Commit 4 is the close: no child is left to close out.
    expect(atEachCommit[3]).toEqual({ marked: true, status: "active", kidMembers: 0 });
    expect(family()).toEqual({ status: "inactive", updatedAt: "__serverTimestamp__" });
  });

  it("each child's write is all or nothing: a failed write ends nothing for that child", async () => {
    seedFamily();
    db().failNextCommit({ skip: 1 }); // the mark lands, the first child's write fails

    await expect(deleteParentAccount()).rejects.toThrow(/simulated commit failure/);

    expectChildUntouched("kid1");
    expectChildUntouched("kid2");
    expect(family()?.status).toBe("active");
    expect(family()?.closing).toMatchObject({
      method: "delete_account",
      reason: "creator_account_deleted",
      actorId: PARENT,
      actorRole: "creator",
      creatorId: PARENT,
    });
    expect(rows("AUDIT_FAMILY_INACTIVATED")).toHaveLength(0);
    // The user's own data comes last: nothing of it is gone yet.
    expect(db().store.has(`users/${PARENT}`)).toBe(true);
  });

  it("a stop after the first child, then the retry: one REVOKED per child, one INACTIVATED, no mark", async () => {
    seedFamily();
    db().failNextCommit({ skip: 2 }); // mark, first child, then the second child fails

    await expect(deleteParentAccount()).rejects.toThrow(/simulated commit failure/);
    expectChildEnded("kid1", "creator_account_deleted");
    expectChildUntouched("kid2");
    expect(family()?.status).toBe("active");
    const firstMark = family()?.closing as Record<string, unknown>;

    // A second start keeps the first mark and its time.
    const kept = await markFamilyClosing(
      db() as any,
      "fam1",
      {
        reason: "creator_inactivated",
        method: "inactivate_family",
        actorId: PARENT,
        actorRole: "creator",
        creatorId: PARENT,
      },
      firstMark.startedAtMillis as number + 60_000
    );
    expect(kept).toEqual(firstMark);

    const retry = await deleteParentAccount();

    expect(retry.familyAction).toBe("inactivate_family");
    expectChildEnded("kid1", "creator_account_deleted");
    expectChildEnded("kid2", "creator_account_deleted");
    const inactivated = rows("AUDIT_FAMILY_INACTIVATED", "fam1");
    expect(inactivated).toHaveLength(1);
    expect(inactivated[0].actorId).toBe(PARENT);
    expect((inactivated[0].metadata as Record<string, unknown>).reason).toBe(
      "creator_account_deleted"
    );
    expect(family()).toEqual({ status: "inactive", updatedAt: "__serverTimestamp__" });
    expect(db().store.has(`families/fam1/members/${AUNT}`)).toBe(false);
    expect(db().store.get(`users/${AUNT}`)?.activeFamilyId).toBeUndefined();
    expect(db().store.has(`users/${PARENT}`)).toBe(false);
  });

  it("the user's own data comes after the family: a stop in the family part leaves the friend edges (C8)", async () => {
    seedFamily();
    db().seed("friends/edge1", { userA: PARENT, userB: "pal" });
    db().seed("users/pal", { friendCount: 1 });
    db().failNextCommit({ skip: 1 });

    await expect(deleteParentAccount()).rejects.toThrow(/simulated commit failure/);

    expect(db().store.has("friends/edge1")).toBe(true);
    expect(db().store.get("users/pal")?.friendCount).toBe(1);
  });

  it("two runners at once: one REVOKED per child and one INACTIVATED", async () => {
    seedFamily();
    const request: FamilyClosingRequest = {
      reason: "creator_account_deleted",
      method: "delete_account",
      actorId: PARENT,
      actorRole: "creator",
      creatorId: PARENT,
    };
    const options = {
      shape: closeShapeForMethod("delete_account"),
      clientMetadata: null,
      sweepLiveTrips: false,
    };

    const results = await Promise.all([
      closeFamilyInOwnerOrder(db() as any, "fam1", request, options),
      closeFamilyInOwnerOrder(db() as any, "fam1", request, options),
    ]);

    expect(results.filter((result) => result.closed)).toHaveLength(1);
    expectChildEnded("kid1", "creator_account_deleted");
    expectChildEnded("kid2", "creator_account_deleted");
    expect(rows("AUDIT_FAMILY_INACTIVATED", "fam1")).toHaveLength(1);
    expect(family()?.status).toBe("inactive");
    expect(family()?.closing).toBeUndefined();
  });

  it("a child who joins during the child step gets its full consent end in the close write", async () => {
    seedFamily("fam1", ["kid1"]);
    const request: FamilyClosingRequest = {
      reason: "creator_account_deleted",
      method: "delete_account",
      actorId: PARENT,
      actorRole: "creator",
      creatorId: PARENT,
    };
    const mark = await markFamilyClosing(db() as any, "fam1", request);
    expect(mark).not.toBeNull();
    await endChildMembersOfClosingFamily(db() as any, "fam1", mark!, {
      clientMetadata: null,
      sweepLiveTrips: false,
    });
    expectChildEnded("kid1", "creator_account_deleted");

    seedChild("fam1", "late"); // joined after the child step read the members
    db().failNextCommit(); // the close is one write: a failure lands nothing of it
    await expect(
      closeMarkedFamily(db() as any, "fam1", {
        shape: closeShapeForMethod("delete_account"),
        clientMetadata: null,
      })
    ).rejects.toThrow(/simulated commit failure/);
    expectChildUntouched("late");
    expect(family()?.status).toBe("active");
    expect(rows("AUDIT_FAMILY_INACTIVATED")).toHaveLength(0);

    const result = await closeMarkedFamily(db() as any, "fam1", {
      shape: closeShapeForMethod("delete_account"),
      clientMetadata: null,
    });

    expect(result.closed).toBe(true);
    expect(result.lateChildIds).toEqual(["late"]);
    expectChildEnded("late", "creator_account_deleted");
    expect(rows("AUDIT_FAMILY_INACTIVATED", "fam1")).toHaveLength(1);
  });

  it("a guardianship read failure stops that child and ends nothing for it (C4); the retry finishes", async () => {
    seedFamily("fam1", ["kid1"]);
    const proto = FakeTransaction.prototype as unknown as Record<string, any>;
    const originalGet = proto.get;
    proto.get = function (ref: { path?: string }) {
      if (ref.path === "users/kid1/private/guardianship") {
        return Promise.reject(new Error("guardianship read failed"));
      }
      return originalGet.call(this, ref);
    };
    try {
      await expect(deleteParentAccount()).rejects.toThrow(/guardianship read failed/);
    } finally {
      proto.get = originalGet;
    }

    expectChildUntouched("kid1");
    expect(family()?.status).toBe("active");
    expect(typeof family()?.closing).toBe("object");
    expect(rows("AUDIT_FAMILY_INACTIVATED")).toHaveLength(0);

    await deleteParentAccount();

    expectChildEnded("kid1", "creator_account_deleted");
    expect(rows("AUDIT_FAMILY_INACTIVATED", "fam1")).toHaveLength(1);
  });
});

describe("inactivateFamily in the owner's order", () => {
  const run = (uid: string, familyId: string) =>
    (inactivateFamily as unknown as Runnable).run({ familyId }, context(uid));

  it("a stop after the first child, then the creator's second tap finishes it", async () => {
    seedFamily();
    db().seed("families/fam1/pending/req1", { userId: "asker", status: "pending" });
    db().seed("users/asker", { userName: "Asker", pendingFamilyRequest: { familyId: "fam1" } });
    db().failNextCommit({ skip: 2 });

    await expect(run(PARENT, "fam1")).rejects.toThrow(/simulated commit failure/);
    expectChildEnded("kid1", "family_inactivated");
    expectChildUntouched("kid2");
    expect(family()?.status).toBe("active");
    expect(db().store.get("families/fam1/pending/req1")?.status).toBe("pending");

    await run(PARENT, "fam1");

    expectChildEnded("kid1", "family_inactivated");
    expectChildEnded("kid2", "family_inactivated");
    const inactivated = rows("AUDIT_FAMILY_INACTIVATED", "fam1");
    expect(inactivated).toHaveLength(1);
    expect((inactivated[0].metadata as Record<string, unknown>).reason).toBe(
      "creator_inactivated"
    );
    // inactivateFamily keeps the name and the creator id, and retires the join requests.
    expect(family()).toMatchObject({ status: "inactive", name: "Testers", creatorId: PARENT });
    expect(family()?.closing).toBeUndefined();
    expect(db().store.get("families/fam1/pending/req1")?.status).toBe("expired");
    expect(db().store.get("users/asker")?.pendingFamilyRequest).toBeUndefined();
    expect(db().store.get(`users/${PARENT}`)?.activeFamilyId).toBeUndefined();
  });

  it("a creator's account deletion finishes a stopped 'Delete family' with the mark's who and why (C9)", async () => {
    seedFamily("fam1", ["kid1", "kid2"]);
    db().failNextCommit({ skip: 2 });
    await expect(run(PARENT, "fam1")).rejects.toThrow(/simulated commit failure/);

    await deleteParentAccount();

    expectChildEnded("kid1", "family_inactivated");
    expectChildEnded("kid2", "family_inactivated");
    const inactivated = rows("AUDIT_FAMILY_INACTIVATED", "fam1");
    expect(inactivated).toHaveLength(1);
    expect((inactivated[0].metadata as Record<string, unknown>).reason).toBe(
      "creator_inactivated"
    );
    // The deletion path's own close shape: no name, no creator id.
    expect(family()).toEqual({ status: "inactive", updatedAt: "__serverTimestamp__" });
  });

  it("a guardianship read failure stops that child and ends nothing for it (C4); the second tap finishes", async () => {
    seedFamily("fam1", ["kid1"]);
    const restore = failGuardianshipRead("kid1");
    try {
      await expect(run(PARENT, "fam1")).rejects.toThrow(/guardianship read failed/);
    } finally {
      restore();
    }

    expectChildUntouched("kid1");
    expect(family()?.status).toBe("active");
    expect(family()?.closing).toMatchObject({ method: "inactivate_family" });
    expect(rows("AUDIT_FAMILY_INACTIVATED")).toHaveLength(0);

    await run(PARENT, "fam1");

    expectChildEnded("kid1", "family_inactivated");
    expect(rows("AUDIT_FAMILY_INACTIVATED", "fam1")).toHaveLength(1);
    expect(family()?.closing).toBeUndefined();
  });
});

describe("a mark a changed app wrote is not kept (review: unproven marks)", () => {
  // A registered adult may create a family document with any fields (firestore.rules), but
  // never a member row. Such a document can carry a well-formed `closing` that names someone
  // else as the actor.
  const forgedMark = (creatorId: string) => ({
    startedAtMillis: 1,
    method: "inactivate_family",
    actorId: "victim",
    actorRole: "creator",
    creatorId,
    reason: "any text a changed app likes",
  });

  it("inactivateFamily replaces it with the caller's own mark: the row carries the caller and the fixed reason", async () => {
    db().seed("families/fake", { name: "Fake", creatorId: "attacker", status: "active", closing: forgedMark("attacker") });
    db().seed("users/attacker", { userName: "Attacker" });

    await (inactivateFamily as unknown as Runnable).run({ familyId: "fake" }, context("attacker"));

    const inactivated = rows("AUDIT_FAMILY_INACTIVATED", "fake");
    expect(inactivated).toHaveLength(1);
    expect(inactivated[0].actorId).toBe("attacker");
    expect((inactivated[0].metadata as Record<string, unknown>).reason).toBe("creator_inactivated");
    expect(family("fake")?.status).toBe("inactive");
    expect(family("fake")?.closing).toBeUndefined();
  });

  it("onAuthUserDeleted replaces it too when the deleted person is named as the creator", async () => {
    db().seed("families/fake", { name: "Fake", creatorId: PARENT, status: "active", closing: forgedMark(PARENT) });

    await (onAuthUserDeleted as unknown as Runnable).run({ uid: PARENT }, {});

    const inactivated = rows("AUDIT_FAMILY_INACTIVATED", "fake");
    expect(inactivated).toHaveLength(1);
    expect(inactivated[0].actorId).toBe(PARENT);
    expect((inactivated[0].metadata as Record<string, unknown>).reason).toBe("creator_deleted");
  });

  it("a real family's mark (creator id matches, creator row says creator) is still kept", async () => {
    seedFamily("fam1", []);
    const first = await markFamilyClosing(db() as any, "fam1", {
      reason: "creator_account_deleted",
      method: "delete_account",
      actorId: PARENT,
      actorRole: "creator",
      creatorId: PARENT,
    }, 1_000);
    const again = await markFamilyClosing(db() as any, "fam1", {
      reason: "creator_deleted",
      method: "auth_user_deleted",
      actorId: PARENT,
      actorRole: "system",
      creatorId: PARENT,
    }, 2_000);
    expect(again).toEqual(first);
  });
});

describe("onAuthUserDeleted, one family at a time", () => {
  const runTrigger = (uid: string) =>
    (onAuthUserDeleted as unknown as Runnable).run({ uid }, {});

  it("a family that fails keeps its mark and writes no 'closed' row; the other family still closes", async () => {
    seedFamily("famA", ["kidA"]);
    // A second family by the same creator, with no child.
    db().seed("families/famB", { name: "Second", creatorId: PARENT, status: "active" });
    db().seed(`families/famB/members/${PARENT}`, { role: "creator" });
    db().seed("families/famB/members/cousin", { role: "captain" });
    db().seed("users/cousin", { activeFamilyId: "famB" });
    db().failNextCommit({ skip: 1 }); // famA: the mark lands, kidA's write fails

    await expect(runTrigger(PARENT)).rejects.toThrow(/1 family close/);

    expectChildUntouched("kidA", "famA");
    expect(family("famA")?.status).toBe("active");
    expect(family("famA")?.closing).toMatchObject({
      method: "auth_user_deleted",
      actorRole: "system",
    });
    expect(rows("AUDIT_FAMILY_INACTIVATED", "famA")).toHaveLength(0);
    expect(family("famB")).toEqual({ status: "inactive", updatedAt: "__serverTimestamp__" });
    expect(rows("AUDIT_FAMILY_INACTIVATED", "famB")).toHaveLength(1);
    expect(db().store.get("users/cousin")?.activeFamilyId).toBeUndefined();

    // A second delivery finds famA again (still active, creator id kept) and finishes it.
    await runTrigger(PARENT);

    expectChildEnded("kidA", "auth_user_deleted", "famA");
    expect(family("famA")).toEqual({ status: "inactive", updatedAt: "__serverTimestamp__" });
    expect(rows("AUDIT_FAMILY_INACTIVATED", "famA")).toHaveLength(1);
    expect(rows("AUDIT_FAMILY_INACTIVATED", "famB")).toHaveLength(1);
  });
});

describe("the single-child places: one write per exit", () => {
  it("removeFamilyMember: a failed write removes nothing and writes no row; the retry writes each row once", async () => {
    seedFamily("fam1", ["kid1"]);
    const run = () =>
      (removeFamilyMember as unknown as Runnable).run(
        { familyId: "fam1", memberId: "kid1" },
        context(PARENT)
      );
    db().failNextCommit();

    await expect(run()).rejects.toThrow(/simulated commit failure/);
    expectChildUntouched("kid1");
    expect(rows("AUDIT_FAMILY_MEMBER_REMOVED")).toHaveLength(0);

    await run();

    expectChildEnded("kid1", "parent_removed_child");
    expect(rows("AUDIT_FAMILY_MEMBER_REMOVED", "fam1")).toHaveLength(1);
    // A third tap finds no member: refused, nothing written twice.
    await expect(run()).rejects.toThrow(/Member not found/);
    expect(rows("AUDIT_PARENTAL_CONSENT_REVOKED", "kid1")).toHaveLength(1);
  });

  it("a child deleting its own account: the exit write also clears activeFamilyId (C2)", async () => {
    seedFamily("fam1", ["kid1"]);
    db().failNextCommit({ skip: 1 }); // the exit write lands, the next write fails

    await expect(
      executeAccountDeletionForUser(
        db() as any,
        { userId: "kid1", actorId: "kid1", clientMetadata: null },
        deletionDeps
      )
    ).rejects.toThrow(/simulated commit failure/);

    expectChildEnded("kid1", "member_account_deleted");
    expect(rows("AUDIT_FAMILY_MEMBER_REMOVED", "fam1")).toHaveLength(1);
    expect(family()?.status).toBe("active");
  });

  describe("member-flag consent expiry", () => {
    function seedLapsedFlag(familyId: string): void {
      db().seed(`${CONSENT_REQUESTS_COLLECTION}/mf1`, {
        kind: "member_flag",
        familyId,
        childUserId: "kid1",
        guardianUid: PARENT,
        status: "pending",
        requestedAtMillis: 1_000,
        expiresAtMillis: 5_000,
      });
    }

    it("a failed write keeps the request pending and ends nothing; the next night ends it once", async () => {
      seedFamily("fam1", ["kid1"]);
      seedLapsedFlag("fam1");
      db().failNextCommit();

      // The failure stops this child's write, not the night (R1).
      expect(await sweepExpiredConsentRequests(db() as any, 10_000)).toEqual({ expired: 0 });
      expectChildUntouched("kid1");
      expect(db().store.get(`${CONSENT_REQUESTS_COLLECTION}/mf1`)?.status).toBe("pending");

      await sweepExpiredConsentRequests(db() as any, 10_000);

      expectChildEnded("kid1", "consent_not_obtained");
      expect(db().store.has(`${CONSENT_REQUESTS_COLLECTION}/mf1`)).toBe(false);
      await sweepExpiredConsentRequests(db() as any, 10_000);
      expect(rows("AUDIT_PARENTAL_CONSENT_REVOKED", "kid1")).toHaveLength(1);
    });

    it("a guardianship read failure stops that child only (C4): the other lapsed request is still ended, the night goes on", async () => {
      seedFamily("fam1", ["kid1", "kid2"]);
      for (const [id, kid] of [["mf1", "kid1"], ["mf2", "kid2"]]) {
        db().seed(`${CONSENT_REQUESTS_COLLECTION}/${id}`, {
          kind: "member_flag",
          familyId: "fam1",
          childUserId: kid,
          guardianUid: PARENT,
          status: "pending",
          requestedAtMillis: 1_000,
          expiresAtMillis: 5_000,
        });
      }
      const restore = failGuardianshipRead("kid1");
      let result: { expired: number };
      try {
        result = await sweepExpiredConsentRequests(db() as any, 10_000);
      } finally {
        restore();
      }

      expect(result).toEqual({ expired: 1 });
      expectChildUntouched("kid1");
      expect(db().store.get(`${CONSENT_REQUESTS_COLLECTION}/mf1`)?.status).toBe("pending");
      expectChildEnded("kid2", "consent_not_obtained");
      expect(db().store.has(`${CONSENT_REQUESTS_COLLECTION}/mf2`)).toBe(false);

      // The next night selects the same request again and ends it once.
      await sweepExpiredConsentRequests(db() as any, 10_000);
      expectChildEnded("kid1", "consent_not_obtained");
      expect(db().store.has(`${CONSENT_REQUESTS_COLLECTION}/mf1`)).toBe(false);
    });

    it("M1 (pre-existing, the owner's answer is open): a child now in another family is still taken out of it, as before", async () => {
      // The child left famA (its request for famA still pending) and joined famB.
      seedFamily("famB", ["kid1"]);
      seedLapsedFlag("famA");

      await sweepExpiredConsentRequests(db() as any, 10_000);

      // Unchanged behaviour: activeFamilyId is cleared and a REVOKED row names famA; famB's
      // record names famB, so it is not ended, and famB's member row stays.
      expect(db().store.get("users/kid1")?.activeFamilyId).toBeUndefined();
      const revoked = rows("AUDIT_PARENTAL_CONSENT_REVOKED", "kid1");
      expect(revoked).toHaveLength(1);
      expect((revoked[0].metadata as Record<string, unknown>).familyId).toBe("famA");
      expect(db().store.get("users/kid1/private/guardianship")?.endedAtMillis).toBeUndefined();
      expect(db().store.has("families/famB/members/kid1")).toBe(true);
    });
  });

  it("the parent's child-data deletion: a failed exit write leaves the deletion mark and ends nothing; the retry writes one REVOKED", async () => {
    seedFamily("fam1", ["kid1"]);
    const run = () =>
      requestChildDataDeletionFlow(
        db() as any,
        { actorId: PARENT, familyId: "fam1", childUserId: "kid1", clientMetadata: null },
        deletionDeps
      );
    db().failNextCommit();

    await expect(run()).rejects.toThrow(/simulated commit failure/);
    expectChildUntouched("kid1");
    expect(db().store.get("users/kid1")?.pendingDeletionRequestedBy).toBe(PARENT);

    await run();

    expect(rows("AUDIT_PARENTAL_CONSENT_REVOKED", "kid1")).toHaveLength(1);
    expect(db().store.has("users/kid1")).toBe(false);
  });
});
