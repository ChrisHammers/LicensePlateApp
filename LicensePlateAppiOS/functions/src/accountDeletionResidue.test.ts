/**
 * Owner decision 2026-12-04 (FR-50): four kinds of records no longer name a deleted account
 * or keep text the person typed.
 *  1. public_lifetime_stats/{uid}/late_replay_applied/* goes with the stats document.
 *  2. A closed family keeps no `name` and no `creatorId` — when the creator's deletion closes
 *     it, when it was closed earlier with inactivateFamily, and when onAuthUserDeleted closes
 *     another active family the creator made. A still-active family is NOT cleared by the
 *     deletion itself: the Auth trigger finds it only through creatorId.
 *  3. A child's guardianship record that names a deleted guardian keeps `guardianUid`, now set
 *     to the deleted-user placeholder (owner 2026-12-05: as long as the family exists the child
 *     stays consented, and the record still names a guardian, known as the deleted user). The
 *     record stays, and the 12-month sweep still finds it.
 *  4. The AUDIT_FAMILY_CREATED row stores a hash of the family name, never the name.
 *
 * `FieldValue.delete()` is mocked to the fake's FAKE_FIELD_DELETE, which `update()` turns
 * into a real field removal, so "absent" below means absent.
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

import type { FakeFirestore } from "./testSupport/fakeFirestore";
import { createFamily, inactivateFamily } from "./family";
import { onAuthUserDeleted } from "./auth";
import { executeAccountDeletionForUser } from "./accountDeletion";
import { sweepAbandonedRevokedChildAccounts } from "./revokedChildRetention";
import { auditValueHash } from "./auditRedaction";
import { deletedUserTombstoneIdFor } from "./accountDeletionDeidentifyCore";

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

async function deleteAccount(uid: string): Promise<void> {
  await executeAccountDeletionForUser(
    db() as any,
    { userId: uid, actorId: uid, clientMetadata: null },
    deletionDeps
  );
}

async function runAuthTrigger(uid: string): Promise<void> {
  await (onAuthUserDeleted as unknown as Runnable).run({ uid }, {});
}

function auditRowsOfType(eventType: string): Record<string, unknown>[] {
  return db()
    .docPathsMatching((path) => path.startsWith("audit_logs/"))
    .map((path) => db().store.get(path)!)
    .filter((row) => row.eventType === eventType);
}

/** parent created fam1 (active) with a consented child; otherParent runs fam-other. */
function seedFamilies(): void {
  const store = db();
  store.seed("families/fam1", { name: "Testers", creatorId: "parent", status: "active" });
  store.seed("families/fam1/members/parent", { role: "creator" });
  store.seed("families/fam1/members/kid", { role: "scout", isChild: true });
  store.seed("users/parent", { activeFamilyId: "fam1", userName: "Parent" });
  store.seed("users/kid", { activeFamilyId: "fam1", userName: "KidUser", isChildAccount: true });
  store.seed("users/kid/private/guardianship", {
    guardianUid: "parent",
    familyId: "fam1",
    consentRequestId: "req-kid",
    grantedAtMillis: 1,
  });

  store.seed("families/fam-other", { name: "Others", creatorId: "otherParent", status: "active" });
  store.seed("families/fam-other/members/otherParent", { role: "creator" });
  store.seed("families/fam-other/members/kid2", { role: "scout", isChild: true });
  store.seed("users/otherParent", { activeFamilyId: "fam-other", userName: "Other" });
  store.seed("users/kid2", { activeFamilyId: "fam-other", userName: "Kid2", isChildAccount: true });
  store.seed("users/kid2/private/guardianship", {
    guardianUid: "otherParent",
    familyId: "fam-other",
    consentRequestId: "req-kid2",
    grantedAtMillis: 1,
  });
}

/**
 * capt created fam-s; guardian2 is an adult member who is not the creator, and the
 * guardian on kidS's consent record. guardian2's deletion leaves the family standing.
 */
function seedSurvivingFamily(): void {
  const store = db();
  store.seed("families/fam-s", { name: "Survivors", creatorId: "capt", status: "active" });
  store.seed("families/fam-s/members/capt", { role: "creator" });
  store.seed("families/fam-s/members/guardian2", { role: "captain" });
  store.seed("families/fam-s/members/kidS", { role: "scout", isChild: true });
  store.seed("users/capt", { activeFamilyId: "fam-s", userName: "Capt" });
  store.seed("users/guardian2", { activeFamilyId: "fam-s", userName: "Guardian2" });
  store.seed("users/kidS", { activeFamilyId: "fam-s", userName: "KidS", isChildAccount: true });
  store.seed("users/kidS/private/guardianship", {
    guardianUid: "guardian2",
    familyId: "fam-s",
    consentRequestId: "req-kidS",
    grantedAtMillis: 1,
  });
}

beforeEach(() => {
  db().store.clear();
  db().writeCount = 0;
});

describe("1. late-sync markers go with the account", () => {
  it("deletes the deleted account's markers and leaves another account's", async () => {
    db().seed("users/adult", {});
    db().seed("public_lifetime_stats/adult", { totalDiscoveries: 3 });
    db().seed("public_lifetime_stats/adult/late_replay_applied/s1", { totalDiscoveries: 1 });
    db().seed("public_lifetime_stats/adult/late_replay_applied/s2", { totalDiscoveries: 2 });
    db().seed("public_lifetime_stats/other/late_replay_applied/s1", { totalDiscoveries: 1 });

    await deleteAccount("adult");

    expect(db().docPathsMatching((path) => path.startsWith("public_lifetime_stats/"))).toEqual([
      "public_lifetime_stats/other/late_replay_applied/s1",
    ]);
  });
});

describe("2. a closed family keeps no name and no creator id", () => {
  it("(a) creator deletes the account with an active family: document stays, inactive, no name, no creatorId; (d) someone else's family untouched", async () => {
    seedFamilies();
    const otherBefore = db().store.get("families/fam-other");

    await deleteAccount("parent");

    // End state only: the later inactive-family sweep would also clear fam1, so this does
    // not tell the inactivate_family batch's own clear apart from that sweep's.
    expect(db().store.get("families/fam1")).toEqual({
      status: "inactive",
      updatedAt: "__serverTimestamp__",
    });
    expect(db().store.get("families/fam-other")).toEqual(otherBefore);
  });

  it("(e) a creator's deletion that fails at the vendor and is retried ends the same way, with one inactivation row", async () => {
    seedFamilies();
    const input = { userId: "parent", actorId: "parent", clientMetadata: null, revenueCatApiKey: "sk_test" };
    const failing = async (): Promise<never> => {
      throw new Error("vendor 500");
    };
    await expect(
      executeAccountDeletionForUser(db() as any, input, { ...deletionDeps, deleteRevenueCatCustomer: failing })
    ).rejects.toThrow(/500/);

    const result = await executeAccountDeletionForUser(db() as any, input, deletionDeps);
    await runAuthTrigger("parent");

    expect(result.familyAction).toBe("none");
    expect(db().store.get("families/fam1")).toEqual({
      status: "inactive",
      updatedAt: "__serverTimestamp__",
    });
    expect(db().store.get("users/kid/private/guardianship")!.guardianUid).toBe(
      deletedUserTombstoneIdFor("parent")
    );
    expect(
      auditRowsOfType("AUDIT_FAMILY_INACTIVATED").filter((row) => row.subjectId === "fam1")
    ).toHaveLength(1);
  });

  it("(b) a family closed earlier with inactivateFamily loses both fields at the creator's deletion; (d) an inactive family of someone else is untouched", async () => {
    seedFamilies();
    db().seed("families/fam-old", { name: "Elsewhere", creatorId: "otherParent", status: "inactive" });
    await (inactivateFamily as unknown as Runnable).run({ familyId: "fam1" }, context("parent"));
    expect(db().store.get("families/fam1")?.name).toBe("Testers");
    expect(db().store.get("users/parent")?.activeFamilyId).toBeUndefined();

    await deleteAccount("parent");

    const fam1 = db().store.get("families/fam1")!;
    expect(fam1.status).toBe("inactive");
    expect("name" in fam1).toBe(false);
    expect("creatorId" in fam1).toBe(false);
    expect(db().store.get("families/fam-old")).toEqual({
      name: "Elsewhere",
      creatorId: "otherParent",
      status: "inactive",
    });
  });

  it("(c) another ACTIVE family the creator made is left for the Auth trigger, which closes and clears it", async () => {
    seedFamilies();
    // A second active family with the same creator, not the creator's activeFamilyId.
    db().seed("families/fam2", { name: "Second", creatorId: "parent", status: "active" });
    db().seed("families/fam2/members/parent", { role: "creator" });
    db().seed("families/fam2/members/aunt", { role: "captain" });
    db().seed("users/aunt", { activeFamilyId: "fam2", userName: "Aunt" });

    await deleteAccount("parent");

    // The deletion must not clear creatorId here: the trigger finds fam2 only through it.
    expect(db().store.get("families/fam2")).toEqual({
      name: "Second",
      creatorId: "parent",
      status: "active",
    });

    await runAuthTrigger("parent");

    expect(db().store.get("families/fam2")).toEqual({
      status: "inactive",
      updatedAt: "__serverTimestamp__",
    });
    expect(db().store.has("families/fam2/members/aunt")).toBe(false);
    expect(db().store.get("families/fam-other")?.creatorId).toBe("otherParent");
    // The inactivation audit row still carries the hash of the name it cleared.
    const rows = auditRowsOfType("AUDIT_FAMILY_INACTIVATED").filter(
      (row) => row.subjectId === "fam2"
    );
    expect(rows).toHaveLength(1);
    expect((rows[0].metadata as Record<string, unknown>).familyNameHash).toBe(
      auditValueHash("Second")
    );
  });
});

describe("3. a child's guardianship record names the deleted guardian by the placeholder", () => {
  it("creator-parent deletion: the child's record stays, ended, with the placeholder as guardianUid; another parent's child is untouched", async () => {
    seedFamilies();
    const kid2Before = db().store.get("users/kid2/private/guardianship");

    await deleteAccount("parent");

    const record = db().store.get("users/kid/private/guardianship");
    expect(record).toBeDefined();
    expect(record!.guardianUid).toBe(deletedUserTombstoneIdFor("parent"));
    expect(record!.guardianUid).not.toBe("parent");
    expect(typeof record!.endedAtMillis).toBe("number");
    expect(record!.endedReason).toBe("creator_account_deleted");
    expect(record!.familyId).toBe("fam1");
    expect(record!.consentRequestId).toBe("req-kid");
    expect(db().store.get("users/kid2/private/guardianship")).toEqual(kid2Before);
  });

  it("the 12-month sweep still finds the ended record that holds the placeholder", async () => {
    seedFamilies();
    await deleteAccount("parent");
    expect(db().store.get("users/kid/private/guardianship")!.guardianUid).toBe(
      deletedUserTombstoneIdFor("parent")
    );

    const deletedAuthUsers: string[] = [];
    const result = await sweepAbandonedRevokedChildAccounts(
      db() as any,
      { cutoffMillis: Date.now() + 24 * 60 * 60 * 1000, actorId: "system_retention" },
      {
        deleteAuthUser: async (uid: string) => {
          deletedAuthUsers.push(uid);
        },
        accountDeletionDeps: deletionDeps,
      } as any
    );

    expect(result.deletedUids).toEqual(["kid"]);
    expect(deletedAuthUsers).toEqual(["kid"]);
    expect(db().store.has("users/kid")).toBe(false);
    // kid2's guardianship is live (not ended), so the sweep never sees it.
    expect(db().store.has("users/kid2")).toBe(true);
  });

  it("only a document named guardianship changes: another private document that holds the uid is untouched", async () => {
    seedFamilies();
    const other = { guardianUid: "parent", note: "not a consent record" };
    db().seed("users/otherParent/private/notGuardianship", other);

    await deleteAccount("parent");

    expect(db().store.get("users/otherParent/private/notGuardianship")).toEqual(other);
    expect(db().store.get("users/kid/private/guardianship")!.guardianUid).toBe(
      deletedUserTombstoneIdFor("parent")
    );
  });

  it("the family survives: a non-creator guardian's deletion leaves the child consented, with the placeholder", async () => {
    seedSurvivingFamily();
    const kidMemberBefore = db().store.get("families/fam-s/members/kidS");
    const kidUserBefore = db().store.get("users/kidS");

    await deleteAccount("guardian2");

    expect(db().store.get("families/fam-s")).toEqual({
      name: "Survivors",
      creatorId: "capt",
      status: "active",
    });
    expect(db().store.has("families/fam-s/members/guardian2")).toBe(false);
    expect(db().store.get("families/fam-s/members/kidS")).toEqual(kidMemberBefore);
    expect(db().store.get("users/kidS")).toEqual(kidUserBefore);
    expect(db().store.get("users/kidS/private/guardianship")).toEqual({
      guardianUid: deletedUserTombstoneIdFor("guardian2"),
      familyId: "fam-s",
      consentRequestId: "req-kidS",
      grantedAtMillis: 1,
    });
  });

  it("a second run of the same deletion changes nothing", async () => {
    seedSurvivingFamily();
    await deleteAccount("guardian2");

    const nonAuditDocs = (): Record<string, unknown> =>
      Object.fromEntries(
        db()
          .docPathsMatching((path) => !path.startsWith("audit_logs/"))
          .map((path) => [path, db().store.get(path)])
      );
    const auditRowsFor = (subjectIds: string[]): Record<string, number> => {
      const counts: Record<string, number> = {};
      for (const path of db().docPathsMatching((p) => p.startsWith("audit_logs/"))) {
        const row = db().store.get(path)!;
        if (!subjectIds.includes(row.subjectId as string)) continue;
        const key = `${row.subjectId}:${row.eventType}`;
        counts[key] = (counts[key] ?? 0) + 1;
      }
      return counts;
    };
    const docsAfterFirst = nonAuditDocs();
    const auditAfterFirst = auditRowsFor(["fam-s", "kidS"]);
    expect(auditAfterFirst["fam-s:AUDIT_FAMILY_MEMBER_REMOVED"]).toBe(1);

    await deleteAccount("guardian2");

    expect(nonAuditDocs()).toEqual(docsAfterFirst);
    expect(auditRowsFor(["fam-s", "kidS"])).toEqual(auditAfterFirst);
    expect(db().store.get("users/kidS/private/guardianship")!.guardianUid).toBe(
      deletedUserTombstoneIdFor("guardian2")
    );
  });
});

describe("4. the family-created audit row holds a hash, not the name", () => {
  it("createFamily writes familyNameHash and no raw name", async () => {
    db().seed("users/captain", { userName: "Captain" });

    const { familyId } = (await (createFamily as unknown as Runnable).run(
      { name: "  Roadsters  " },
      context("captain")
    )) as { familyId: string };

    const rows = auditRowsOfType("AUDIT_FAMILY_CREATED");
    expect(rows).toHaveLength(1);
    expect(rows[0].subjectId).toBe(familyId);
    expect(rows[0].metadata).toEqual({ familyNameHash: auditValueHash("Roadsters") });
    expect(JSON.stringify(rows[0]).toLowerCase()).not.toContain("roadsters");
  });
});
