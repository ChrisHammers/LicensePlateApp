/**
 * L27 (b), COPPA_SRS_v3.md: a creator's account deletion that stops part-way through the
 * family close.
 *
 * Before the owner's order (2026-12-05) one batch closed the family and removed every member
 * first, and the children's consent ends and AUDIT_FAMILY_INACTIVATED came after it as
 * separate writes. A stop in between left the child's record live for good: the retry found
 * no member document for the creator, resolved to "none", and never wrote them.
 *
 * Now (familyClosing.ts): mark the family, end each child's consent in one write per child,
 * then one write closes the family and clears the mark. The status stays "active" until that
 * last write, so the retry resolves to inactivate_family again and finishes.
 *
 * Seam (no production code changed for the test): "./childConsent" is mocked with its real
 * exports, except that writeChildMembershipRevocation is a pass-through spy that can be told
 * to throw on its next call. A throw there stands for any failure at the child's consent end
 * (a crash, a timeout, a thrown error); it happens inside the child's write, so that write
 * lands nothing.
 *
 * guardianUid is deliberately not asserted here: another change is redefining it.
 */

import { describe, it, expect, beforeEach, vi } from "vitest";

const holder = vi.hoisted(() => ({ db: undefined as any, failNextRevocation: false }));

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

vi.mock("./childConsent", async () => {
  const actual = await vi.importActual<typeof import("./childConsent")>("./childConsent");
  return {
    ...actual,
    writeChildMembershipRevocation: vi.fn(
      async (...args: Parameters<typeof actual.writeChildMembershipRevocation>) => {
        if (holder.failNextRevocation) {
          holder.failNextRevocation = false;
          throw new Error("simulated failure at the child's consent end");
        }
        return actual.writeChildMembershipRevocation(...args);
      }
    ),
  };
});

import type { FakeFirestore } from "./testSupport/fakeFirestore";
import { executeAccountDeletionForUser } from "./accountDeletion";
import { sweepAbandonedRevokedChildAccounts } from "./revokedChildRetention";

function db(): FakeFirestore {
  return holder.db as FakeFirestore;
}

const deletionDeps = {
  clearSearchIndexes: async () => undefined,
  deleteRevenueCatCustomer: async () => ({ outcome: "deleted" as const }),
};

const input = { userId: "parent", actorId: "parent", clientMetadata: null };

function auditRows(eventType: string, subjectId: string): Record<string, unknown>[] {
  return db()
    .docPathsMatching((path) => path.startsWith("audit_logs/"))
    .map((path) => db().store.get(path)!)
    .filter((row) => row.eventType === eventType && row.subjectId === subjectId);
}

/** parent created fam1 (active) with one consented child, kid. */
function seedFamily(): void {
  const store = db();
  store.seed("families/fam1", { name: "Testers", creatorId: "parent", status: "active" });
  store.seed("families/fam1/members/parent", { role: "creator" });
  store.seed("families/fam1/members/kid", { role: "scout", isChild: true });
  store.seed("users/parent", { activeFamilyId: "fam1", userName: "Parent" });
  store.seed("users/kid", {
    activeFamilyId: "fam1",
    userName: "KidUser",
    isChildAccount: true,
    lastDateLoggedIn: Date.now(),
  });
  store.seed("users/kid/private/guardianship", {
    guardianUid: "parent",
    familyId: "fam1",
    consentRequestId: "req-kid",
    grantedAtMillis: 1,
    consentScopes: { core: { state: "granted" } },
  });
  store.seed("users/kid/private/fcm", { token: "kid-push-token" });
}

/** The first attempt stops at the child's consent end. */
async function stopAtTheChild(): Promise<void> {
  holder.failNextRevocation = true;
  await expect(
    executeAccountDeletionForUser(db() as any, input, deletionDeps)
  ).rejects.toThrow(/simulated failure/);
}

async function stopThenRetry(): Promise<{ retryFamilyAction: string }> {
  await stopAtTheChild();
  const retry = await executeAccountDeletionForUser(db() as any, input, deletionDeps);
  return { retryFamilyAction: retry.familyAction };
}

beforeEach(() => {
  db().store.clear();
  db().writeCount = 0;
  holder.failNextRevocation = false;
});

describe("L27 (b): a creator's deletion that stops at the child's consent end", () => {
  it("after the stop the family is still active and marked, and nothing of the child is ended", async () => {
    seedFamily();

    await stopAtTheChild();

    const family = db().store.get("families/fam1")!;
    expect(family.status).toBe("active");
    expect(family.closing).toMatchObject({
      method: "delete_account",
      reason: "creator_account_deleted",
      creatorId: "parent",
    });
    expect(db().store.has("families/fam1/members/parent")).toBe(true);
    expect(db().store.has("families/fam1/members/kid")).toBe(true);
    expect(db().store.get("users/kid")?.activeFamilyId).toBe("fam1");
    expect(db().store.get("users/kid/private/guardianship")?.endedAtMillis).toBeUndefined();
    expect(db().store.has("users/kid/private/fcm")).toBe(true);
    expect(auditRows("AUDIT_PARENTAL_CONSENT_REVOKED", "kid")).toHaveLength(0);
    expect(auditRows("AUDIT_FAMILY_INACTIVATED", "fam1")).toHaveLength(0);
    expect(db().store.has("users/parent")).toBe(true);
  });

  it("the retry resolves to inactivate_family again", async () => {
    seedFamily();

    const { retryFamilyAction } = await stopThenRetry();

    expect(retryFamilyAction).toBe("inactivate_family");
    expect(db().store.has("users/parent")).toBe(false);
  });

  it("after the retry the child's record is ended (creator_account_deleted)", async () => {
    seedFamily();

    await stopThenRetry();

    const record = db().store.get("users/kid/private/guardianship")!;
    expect(typeof record.endedAtMillis).toBe("number");
    expect(record.endedReason).toBe("creator_account_deleted");
    expect(record.familyId).toBe("fam1");
  });

  it("after the retry there is exactly one REVOKED row for the child", async () => {
    seedFamily();

    await stopThenRetry();

    expect(auditRows("AUDIT_PARENTAL_CONSENT_REVOKED", "kid")).toHaveLength(1);
  });

  it("after the retry there is exactly one inactivation row", async () => {
    seedFamily();

    await stopThenRetry();

    expect(auditRows("AUDIT_FAMILY_INACTIVATED", "fam1")).toHaveLength(1);
  });

  it("after the retry the child's push routing document is gone and the child is out of the family", async () => {
    seedFamily();

    await stopThenRetry();

    expect(db().store.has("users/kid/private/fcm")).toBe(false);
    expect(db().store.has("families/fam1/members/kid")).toBe(false);
    expect(db().store.get("users/kid")?.activeFamilyId).toBeUndefined();
  });

  it("after the retry the family is closed with no mark, no name and no creator id", async () => {
    seedFamily();

    await stopThenRetry();

    expect(db().store.get("families/fam1")).toEqual({
      status: "inactive",
      updatedAt: "__serverTimestamp__",
    });
  });

  it("after the retry the 12-month sweep can find the ended record", async () => {
    seedFamily();

    await stopThenRetry();

    const deletedAuthUsers: string[] = [];
    const sweep = await sweepAbandonedRevokedChildAccounts(
      db() as any,
      { cutoffMillis: Date.now() + 10 * 365 * 24 * 60 * 60 * 1000, actorId: "system_retention" },
      {
        deleteAuthUser: async (uid: string) => {
          deletedAuthUsers.push(uid);
        },
        accountDeletionDeps: deletionDeps,
      } as any
    );
    expect(sweep.deletedUids).toEqual(["kid"]);
    expect(deletedAuthUsers).toEqual(["kid"]);
  });
});
