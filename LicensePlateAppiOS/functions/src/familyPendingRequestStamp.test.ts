/**
 * FR-88 (F-45) — `users/{uid}.pendingFamilyRequest`, the server's answer to "is anyone
 * actually deciding about me?"
 *
 * DEVICE PASS 2026-08-17. "Waiting for your family's approval" was a device guess: a
 * UserDefaults uid written at share-code redemption, cleared in exactly two places — the
 * child stops being a restricted unconsented child (they were approved), and identity detach
 * (the account was deleted). A DECLINE that deletes nothing clears neither, and FR-60(c)
 * deliberately spares a child with `wasEverInFamily === true`. That child sat in front of a
 * screen promising an answer from a captain who had already said no, with no way to check:
 * `firestore.rules` limits `families/{id}/pending` reads to family members, and a pending
 * child is by definition not one.
 *
 * The fix moves the truth onto the one document the child can always read — their own. What
 * is pinned here is the invariant that makes it trustworthy: the stamp and the row it mirrors
 * are written and retired by the SAME batch, on every path either of them can take.
 *
 * `FakeFirestore` stores the delete sentinel verbatim rather than removing the key (the same
 * convention `fr60ConsentExits.test.ts` asserts against for `childDeclaredAt`), so
 * `"__delete__"` in the store IS the field-delete reaching the batch.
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
import { confirmGuardianConsent, LAUNCH_CONSENT_PAYLOAD } from "./testSupport/consentTestHelpers";
import { FakeTransaction, FakeWriteBatch } from "./testSupport/fakeFirestore";
import {
  approveFamilyJoinRequest_CaptainStep,
  createFamily,
  inactivateFamily,
  respondToFamilyInvite_UserStep,
} from "./family";
import { createShareCode, redeemShareCode } from "./shareCodes";
import {
  PENDING_FAMILY_REQUEST_FIELD,
  buildPendingFamilyRequestStamp,
} from "./familyJoinRequestIntegrity";
import { deleteProvisionalChildAccountIfNeverConsented } from "./provisionalChildAccounts";
import { executeAccountDeletionForUser } from "./accountDeletion";
import { expireOutOfFamilyPendingInvitesForChild } from "./userResidueCleanup";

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
  decline: (uid: string, payload: Record<string, unknown>) =>
    (approveFamilyJoinRequest_CaptainStep as unknown as Runnable).run(
      { response: "decline", ...payload },
      context(uid)
    ),
  inactivateFamily: (uid: string, familyId: string) =>
    (inactivateFamily as unknown as Runnable).run({ familyId }, context(uid)),
};

function rowsIn(familyId: string): Array<[string, Record<string, unknown>]> {
  const prefix = `families/${familyId}/pending/`;
  return [...db().store.entries()]
    .filter(([path]) => path.startsWith(prefix))
    .map(([path, data]) => [path.slice(prefix.length), data]);
}

function liveRowsIn(familyId: string): Array<[string, Record<string, unknown>]> {
  return rowsIn(familyId).filter(([, data]) => data.status === "pending");
}

function stampOn(userId: string): unknown {
  return db().store.get(`users/${userId}`)?.[PENDING_FAMILY_REQUEST_FIELD];
}

/**
 * Every document path `body` writes through a batch or a transaction, in order, and the
 * same paths grouped per write (one batch or one transaction).
 *
 * Firestore rejects a commit that carries two writes for the same document, and
 * `FakeFirestore` does not — it applies both and the outcome looks correct. So the
 * one-write-per-doc invariant has to be asserted on the operations themselves.
 */
async function writePathsByCommit(
  body: () => Promise<unknown>
): Promise<{ all: string[]; perWrite: string[][] }> {
  const all: string[] = [];
  const perWrite = new Map<object, string[]>();
  const hooked = [FakeWriteBatch.prototype, FakeTransaction.prototype].map(
    (proto) => proto as unknown as Record<string, any>
  );
  const originals = hooked.map((proto) => ({
    set: proto.set,
    update: proto.update,
    delete: proto.delete,
  }));
  hooked.forEach((proto, index) => {
    for (const op of ["set", "update", "delete"] as const) {
      proto[op] = function (this: object, ref: { path: string }, ...rest: unknown[]) {
        all.push(ref.path);
        perWrite.set(this, [...(perWrite.get(this) ?? []), ref.path]);
        return originals[index][op].call(this, ref, ...rest);
      };
    }
  });
  try {
    await body();
  } finally {
    hooked.forEach((proto, index) => Object.assign(proto, originals[index]));
  }
  return { all, perWrite: [...perWrite.values()] };
}

/** Family + code + one accepted invite: a child with a live request awaiting a captain. */
async function childAwaitingApproval(
  child = "kid"
): Promise<{ familyId: string; requestId: string }> {
  const { familyId } = await run.createFamily("captain", "Hammers");
  const { code } = await run.createShareCode("captain", familyId);
  const { inviteId } = await run.redeemShareCode(child, code);
  await run.acceptInvite(child, inviteId);
  const [requestId] = liveRowsIn(familyId).find(([, row]) => row.userId === child)!;
  return { familyId, requestId };
}

beforeEach(() => {
  db().store.clear();
  db().writeCount = 0;
  holder.deletedAuthUsers.length = 0;

  db().seed("users/captain", { userName: "Captain" });
  // FR-59.1: the guardian's email for the consent-request path.
  db().seed("users/captain/private/contact", { email: "captain@example.com" });
  // The child as the local-first path leaves them: flagged, no family, never in one.
  // `ageOutYearMonth` per FR-110(b): the consent record refuses to commit without it.
  db().seed("users/kid", {
    userName: "Speedy",
    avatarId: "scout_otter",
    isChildAccount: true,
    childDeclaredAt: Date.now(),
    ageOutYearMonth: 203703,
  });
});

// ---------------------------------------------------------------------------
// Creation
// ---------------------------------------------------------------------------

describe("FR-88: accepting an invite stamps the requester's own user doc", () => {
  it("writes familyId + requestId + a server timestamp naming the live row", async () => {
    const { familyId, requestId } = await childAwaitingApproval();

    expect(stampOn("kid")).toEqual(
      buildPendingFamilyRequestStamp({
        familyId,
        requestId,
        createdAt: "__serverTimestamp__",
      })
    );
  });

  /**
   * The row and its shadow are ONE write. Failing the commit is the only way to prove that
   * from outside: a stamp written before the batch would have survived the failure, and one
   * written after it would need code the throw never reaches.
   */
  it("stamp and row are the same batch — a failed commit lands neither", async () => {
    const { familyId } = await run.createFamily("captain", "Hammers");
    const { code } = await run.createShareCode("captain", familyId);
    const { inviteId } = await run.redeemShareCode("kid", code);

    const original = FakeWriteBatch.prototype.commit;
    FakeWriteBatch.prototype.commit = async function failing() {
      throw new Error("commit failed");
    };
    try {
      await expect(run.acceptInvite("kid", inviteId)).rejects.toThrow("commit failed");
    } finally {
      FakeWriteBatch.prototype.commit = original;
    }

    expect(stampOn("kid")).toBeUndefined();
    expect(liveRowsIn(familyId)).toHaveLength(0);
  });

  /**
   * SCOPE. `ChildFamilyPromptPolicy` resolves pending BEFORE its restriction classification,
   * so a stamp on an adult's doc would raise the child's "ask a parent" banner on an adult's
   * home screen — and a consented child's banner is hidden today and must stay hidden.
   */
  it.each([
    ["an adult", { userName: "Grown" }],
    [
      "a consented child already in a family",
      { userName: "Kid", isChildAccount: true, activeFamilyId: "otherFam" },
    ],
  ])("writes no stamp for %s", async (_label, userData) => {
    db().seed("users/joiner", userData);
    const { familyId } = await run.createFamily("captain", "Hammers");
    const { code } = await run.createShareCode("captain", familyId);
    const { inviteId } = await run.redeemShareCode("joiner", code);
    await run.acceptInvite("joiner", inviteId);

    expect(liveRowsIn(familyId)).toHaveLength(1);
    expect(stampOn("joiner")).toBeUndefined();
  });

  it("accepts normally when the requester has no user doc at all", async () => {
    const { familyId } = await run.createFamily("captain", "Hammers");
    const { code } = await run.createShareCode("captain", familyId);
    const { inviteId } = await run.redeemShareCode("kid", code);
    db().store.delete("users/kid");

    await expect(run.acceptInvite("kid", inviteId)).resolves.toMatchObject({
      success: true,
    });
    // A set-merge would have MINTED a user doc holding nothing but the stamp.
    expect(db().store.has("users/kid")).toBe(false);
    expect(liveRowsIn(familyId)).toHaveLength(1);
  });

  /**
   * F-44's dedupe refresh: the second accept reuses the surviving row, so the one stamp must
   * name that row and not the one it superseded.
   */
  it("re-points the stamp at the surviving row on the dedupe-refresh path", async () => {
    const { familyId } = await run.createFamily("captain", "Hammers");
    const { code } = await run.createShareCode("captain", familyId);

    const first = await run.redeemShareCode("kid", code);
    await run.acceptInvite("kid", first.inviteId);
    const second = await run.redeemShareCode("kid", code);
    await run.acceptInvite("kid", second.inviteId);

    const live = liveRowsIn(familyId);
    expect(live).toHaveLength(1);
    expect(stampOn("kid")).toMatchObject({ familyId, requestId: live[0][0] });
  });
});

// ---------------------------------------------------------------------------
// Resolution — every path clears it
// ---------------------------------------------------------------------------

describe("FR-88: every resolution clears the stamp", () => {
  it("approve clears it in the membership batch", async () => {
    const { familyId, requestId } = await childAwaitingApproval();

    await run.approve("captain", {
      familyId,
      requestId,
      isChild: true,
      consentAcknowledged: true,
      guardianAffirmed: true,
      ...LAUNCH_CONSENT_PAYLOAD,
    });
    // FR-59.1: the stamp STAYS through awaiting-guardian — a family is still deciding,
    // and clearing it early would blank the child's "waiting" state mid-consent.
    expect(stampOn("kid")).toMatchObject({ familyId, requestId });

    const outcome = await confirmGuardianConsent(db(), { familyId, childUserId: "kid" });
    expect(outcome.committed).toBe(true);

    expect(stampOn("kid")).toBe("__delete__");
    expect(db().store.get("users/kid")?.activeFamilyId).toBe(familyId);
  });

  /**
   * THE OWNER'S BUG, EXACTLY. A child with `wasEverInFamily === true` is a sticky
   * post-revocation child: FR-60(c) refuses to delete them, so the decline leaves the account
   * standing — and before this field, it left the device's "waiting" flag standing with it,
   * permanently. The account surviving is the point of the test, not an incidental detail.
   */
  it("a decline that does NOT delete the account still clears it", async () => {
    db().seed("users/kid", {
      userName: "Speedy",
      avatarId: "scout_otter",
      isChildAccount: true,
      wasEverInFamily: true,
    });
    const { familyId, requestId } = await childAwaitingApproval();
    expect(stampOn("kid")).toMatchObject({ familyId, requestId });

    await run.decline("captain", { familyId, requestId });

    expect(db().store.has("users/kid")).toBe(true);
    expect(holder.deletedAuthUsers).toEqual([]);
    expect(stampOn("kid")).toBe("__delete__");
  });

  it("a decline that DOES delete the account takes the whole doc with it", async () => {
    const { familyId, requestId } = await childAwaitingApproval();

    await run.decline("captain", { familyId, requestId });

    expect(db().store.has("users/kid")).toBe(false);
    expect(holder.deletedAuthUsers).toEqual(["kid"]);
  });

  it("declines a row whose account is already gone without throwing", async () => {
    const { familyId, requestId } = await childAwaitingApproval();
    db().store.delete("users/kid");

    await expect(
      run.decline("captain", { familyId, requestId })
    ).resolves.toMatchObject({ success: true });
    expect(liveRowsIn(familyId)).toHaveLength(0);
    expect(db().store.has("users/kid")).toBe(false);
  });

  /**
   * F-44 supersede. Two rows for one child were the 2026-08-16 wedge; resolving either one
   * retires both, and the single stamp must go with them whichever row carried the decision.
   */
  it.each([
    ["approve", true],
    ["decline", false],
  ])("clears it when %s retires a duplicate row alongside the decided one", async (
    _label,
    isApprove
  ) => {
    const { familyId, requestId } = await childAwaitingApproval();
    db().seed(`families/${familyId}/pending/legacy-dupe`, {
      userId: "kid",
      status: "pending",
      createdAt: Date.now(),
      origin: "share_code",
      originInviteId: "inv-legacy",
    });

    if (isApprove) {
      await run.approve("captain", {
        familyId,
        requestId,
        isChild: true,
        consentAcknowledged: true,
        guardianAffirmed: true,
        ...LAUNCH_CONSENT_PAYLOAD,
      });
      // The duplicate retires at APPROVE (it is a duplicate of this same decision);
      // the stamp clear rides the guardian confirmation with the admission itself.
      expect(
        db().store.get(`families/${familyId}/pending/legacy-dupe`)?.status
      ).toBe("expired");
      const outcome = await confirmGuardianConsent(db(), {
        familyId,
        childUserId: "kid",
      });
      expect(outcome.committed).toBe(true);
      expect(stampOn("kid")).toBe("__delete__");
    } else {
      await run.decline("captain", { familyId, requestId });
      // The decline deleted this never-consented account outright, stamp included — and
      // with it (R9 / FR-50) every decided row it made, the declined duplicate included.
      expect(db().store.has("users/kid")).toBe(false);
      expect(db().store.has(`families/${familyId}/pending/legacy-dupe`)).toBe(false);
      expect(db().store.has(`families/${familyId}/pending/${requestId}`)).toBe(false);
    }
    expect(liveRowsIn(familyId)).toHaveLength(0);
  });

  /**
   * The expiry half of FR-60(c): a family invite that lapses unaccepted runs this cleanup,
   * and it removes the user document entirely — so there is no stamp left to dangle.
   */
  it("FR-60(c) account cleanup takes the stamp with the document", async () => {
    db().seed("users/kid", {
      userName: "Speedy",
      isChildAccount: true,
      childDeclaredAt: Date.now(),
      [PENDING_FAMILY_REQUEST_FIELD]: buildPendingFamilyRequestStamp({
        familyId: "ghost",
        requestId: "ghost-row",
        createdAt: Date.now(),
      }),
    });

    const result = await deleteProvisionalChildAccountIfNeverConsented(
      db() as never,
      { userId: "kid", actorId: "system_retention", clientMetadata: null },
      {
        deleteAuthUser: async (uid: string) => {
          holder.deletedAuthUsers.push(uid);
        },
      }
    );

    expect(result).toEqual({ deleted: true, reason: "deleted" });
    expect(db().store.has("users/kid")).toBe(false);
  });

  /**
   * A family that stops existing stops deciding. The row used to be simply orphaned in a
   * subcollection nobody would open again — the same stranding as the decline, by a different
   * door — so it is closed the same way and in the same batch.
   */
  it("inactivating a family retires the orphan row and clears the stamp", async () => {
    const { familyId, requestId } = await childAwaitingApproval();
    expect(stampOn("kid")).toMatchObject({ familyId, requestId });

    await run.inactivateFamily("captain", familyId);

    expect(db().store.get(`families/${familyId}/pending/${requestId}`)?.status).toBe(
      "expired"
    );
    expect(liveRowsIn(familyId)).toHaveLength(0);
    expect(stampOn("kid")).toBe("__delete__");
    // The account is left for the FR-77 backstop, which no live row blocks any more.
    expect(db().store.has("users/kid")).toBe(true);
  });

  /**
   * Both collisions are reachable on legacy data — F-44 duplicate rows for one uid, and a row
   * left live beside a membership granted on its sibling — and either one would make the
   * COMMIT invalid rather than merely redundant.
   */
  it("inactivation writes each user doc at most once, duplicates and members included", async () => {
    const { familyId, requestId } = await childAwaitingApproval();
    // A second live row for the same child: the pre-F-44 wedge, seeded directly.
    db().seed(`families/${familyId}/pending/legacy-dupe`, {
      userId: "kid",
      status: "pending",
      createdAt: Date.now(),
      origin: "share_code",
      originInviteId: "inv-legacy",
    });
    // And a live row naming someone who is ALREADY a member — here, the captain.
    db().seed(`families/${familyId}/pending/member-row`, {
      userId: "captain",
      status: "pending",
      createdAt: Date.now(),
      origin: "family_invite",
      originInviteId: "inv-captain",
    });

    // "At most once" now (owner order 2026-12-05, L27 (b)): inactivateFamily is several
    // writes — the mark, one write per child member, then the close. The rule Firestore
    // enforces is per write, and it holds per write. Across the whole call a user doc is
    // written once in this fixture (no child is a member). A child who is a member AND has a
    // live join row would be written twice, once in its own consent-end write and once in
    // the close (the stamp clear): two separate writes, so no commit is refused.
    const { all: paths, perWrite } = await writePathsByCommit(() =>
      run.inactivateFamily("captain", familyId)
    );
    const userWrites = paths.filter((path) => path.startsWith("users/"));

    for (const writePaths of perWrite) {
      expect(writePaths).toEqual([...new Set(writePaths)]);
    }
    expect(userWrites).toEqual([...new Set(userWrites)]);
    expect(db().store.get(`families/${familyId}/pending/${requestId}`)?.status).toBe(
      "expired"
    );
    expect(db().store.get(`families/${familyId}/pending/legacy-dupe`)?.status).toBe(
      "expired"
    );
    expect(liveRowsIn(familyId)).toHaveLength(0);
    expect(stampOn("kid")).toBe("__delete__");
    // The captain's ONE write carried both jobs: the membership exit and the stamp clear.
    expect(stampOn("captain")).toBe("__delete__");
    expect(db().store.get("users/captain")?.activeFamilyId).toBe("__delete__");
  });
});

// ---------------------------------------------------------------------------
// E2 (owner 2026-11-18): a decided request or invite stops keeping the requester's name
// ---------------------------------------------------------------------------

describe("E2: every decision strips the FR-86 identity stamp, lineage kept", () => {
  /** `FakeFirestore` keeps the delete sentinel verbatim, so "__delete__" IS the removal. */
  function expectIdentityStripped(data: Record<string, unknown> | undefined): void {
    expect(data?.userName).toBe("__delete__");
    expect(data?.avatarId).toBe("__delete__");
  }

  function seedAdult(uid: string): void {
    db().seed(`users/${uid}`, { userName: "Grownup", avatarId: "fox" });
  }

  async function adultAwaitingApproval(): Promise<{ familyId: string; requestId: string }> {
    seedAdult("adult");
    return childAwaitingApproval("adult");
  }

  it("the live row and the live invite carry the stamp while the decision is open", async () => {
    const { familyId, requestId } = await childAwaitingApproval();
    expect(db().store.get(`families/${familyId}/pending/${requestId}`)).toMatchObject({
      userName: "Speedy",
      avatarId: "scout_otter",
    });
    await run.approve("captain", {
      familyId,
      requestId,
      isChild: true,
      consentAcknowledged: true,
      guardianAffirmed: true,
      ...LAUNCH_CONSENT_PAYLOAD,
    });
    // awaiting_guardian is still live: the captain's row still names the child.
    expect(db().store.get(`families/${familyId}/pending/${requestId}`)).toMatchObject({
      status: "awaiting_guardian",
      userName: "Speedy",
      avatarId: "scout_otter",
    });
  });

  it("a child approval strips it when the guardian's confirmation commits", async () => {
    const { familyId, requestId } = await childAwaitingApproval();
    const rowPath = `families/${familyId}/pending/${requestId}`;
    const lineage = db().store.get(rowPath)!.originInviteId;
    await run.approve("captain", {
      familyId,
      requestId,
      isChild: true,
      consentAcknowledged: true,
      guardianAffirmed: true,
      ...LAUNCH_CONSENT_PAYLOAD,
    });
    expect((await confirmGuardianConsent(db(), { familyId, childUserId: "kid" })).committed).toBe(
      true
    );

    const row = db().store.get(rowPath)!;
    expect(row.status).toBe("approved");
    expectIdentityStripped(row);
    expect(row.userId).toBe("kid");
    expect(row.originInviteId).toBe(lineage);
  });

  it("an adult approval strips it in the membership batch", async () => {
    const { familyId, requestId } = await adultAwaitingApproval();
    await run.approve("captain", { familyId, requestId });

    const row = db().store.get(`families/${familyId}/pending/${requestId}`)!;
    expect(row.status).toBe("approved");
    expectIdentityStripped(row);
    expect(row.originInviteId).toEqual(expect.any(String));
  });

  it("a decline strips it", async () => {
    const { familyId, requestId } = await adultAwaitingApproval();
    await run.decline("captain", { familyId, requestId });

    const row = db().store.get(`families/${familyId}/pending/${requestId}`)!;
    expect(row.status).toBe("declined");
    expectIdentityStripped(row);
    expect(row.originInviteId).toEqual(expect.any(String));
  });

  it("answering an invite strips the invite's invitee stamp, accept and decline", async () => {
    const { familyId } = await run.createFamily("captain", "Hammers");
    const { code } = await run.createShareCode("captain", familyId);
    const { inviteId } = await run.redeemShareCode("kid", code);
    expect(db().store.get(`invites/${inviteId}`)).toMatchObject({ userName: "Speedy" });
    await run.acceptInvite("kid", inviteId);
    expect(db().store.get(`invites/${inviteId}`)?.status).toBe("accepted");
    expectIdentityStripped(db().store.get(`invites/${inviteId}`));

    seedAdult("adult");
    const second = await run.createShareCode("captain", familyId);
    const { inviteId: declinedId } = await run.redeemShareCode("adult", second.code);
    await (respondToFamilyInvite_UserStep as unknown as Runnable).run(
      { inviteId: declinedId, response: "decline" },
      context("adult")
    );
    expect(db().store.get(`invites/${declinedId}`)?.status).toBe("declined");
    expectIdentityStripped(db().store.get(`invites/${declinedId}`));
  });

  it("accepting an invite retires duplicate live rows with the stamp stripped", async () => {
    const { familyId } = await run.createFamily("captain", "Hammers");
    for (const id of ["dupA", "dupB"]) {
      db().seed(`families/${familyId}/pending/${id}`, {
        userId: "kid",
        status: "pending",
        userName: "Speedy",
        avatarId: "scout_otter",
      });
    }
    const { code } = await run.createShareCode("captain", familyId);
    const { inviteId } = await run.redeemShareCode("kid", code);
    await run.acceptInvite("kid", inviteId);

    const rows = [...db().store.entries()].filter(([path]) =>
      path.startsWith(`families/${familyId}/pending/`)
    );
    const retired = rows.filter(([, row]) => row.status === "expired");
    expect(retired).toHaveLength(1);
    expectIdentityStripped(retired[0][1]);
    expect(retired[0][1].userId).toBe("kid");
    // The surviving row is the live one and still names the requester for the captain.
    expect(rows.filter(([, row]) => row.status === "pending")).toHaveLength(1);
  });

  it("the FR-36 out-of-family invite expiry strips a family invite's invitee stamp", async () => {
    db().seed("invites/outsideFamily", {
      type: "family",
      fromUserId: "stranger",
      toUserId: "kid",
      status: "pending",
      userName: "Speedy",
      avatarId: "scout_otter",
    });
    await expireOutOfFamilyPendingInvitesForChild(db() as never, {
      childUserId: "kid",
      familyMemberIds: ["captain"],
    });
    const invite = db().store.get("invites/outsideFamily");
    expect(invite?.status).toBe("expired");
    expectIdentityStripped(invite);
  });

  it("deleting the requester's account deletes their rows, still waiting or decided (R9)", async () => {
    const { familyId, requestId } = await adultAwaitingApproval();
    db().seed("families/famOld/pending/old-row", {
      userId: "adult",
      status: "declined",
      userName: "Grownup",
      avatarId: "fox",
      originInviteId: "inv-old",
    });

    await executeAccountDeletionForUser(db() as never, {
      userId: "adult",
      actorId: "adult",
      clientMetadata: null,
    });

    expect(db().store.has(`families/${familyId}/pending/${requestId}`)).toBe(false);
    expect(db().store.has("families/famOld/pending/old-row")).toBe(false);
  });
});

// ---------------------------------------------------------------------------
// R9 / FR-50 (owner 2026-11-19): a deleted account's join-request rows are deleted
// ---------------------------------------------------------------------------

describe("R9: account deletion deletes the requester's join-request rows", () => {
  function pendingRows(): Array<[string, Record<string, unknown>]> {
    return [...db().store.entries()].filter(([path]) => /^families\/[^/]+\/pending\//.test(path));
  }

  it("deletes every row the account made, in every family and status; other people's rows are untouched", async () => {
    db().seed("users/adult", { userName: "Grownup", avatarId: "fox" });
    db().seed("families/famA/pending/approved-row", { userId: "adult", status: "approved" });
    db().seed("families/famD/pending/waiting-row", {
      userId: "adult",
      status: "pending",
      userName: "Grownup",
      avatarId: "fox",
    });
    db().seed("families/famB/pending/declined-row", {
      userId: "adult",
      status: "declined",
      userName: "Grownup",
    });
    db().seed("families/famC/pending/expired-row", { userId: "adult", status: "expired" });
    const othersDecided = { userId: "other", status: "declined", originInviteId: "inv-o" };
    const othersLive = {
      userId: "other",
      status: "pending",
      userName: "Other",
      avatarId: "owl",
    };
    const othersAwaiting = { userId: "kid2", status: "awaiting_guardian", userName: "Kid2" };
    db().seed("families/famA/pending/others-decided", othersDecided);
    db().seed("families/famB/pending/others-live", othersLive);
    db().seed("families/famC/pending/others-awaiting", othersAwaiting);

    await executeAccountDeletionForUser(db() as never, {
      userId: "adult",
      actorId: "adult",
      clientMetadata: null,
    });

    expect(pendingRows().filter(([, row]) => row.userId === "adult")).toEqual([]);
    expect(db().store.get("families/famA/pending/others-decided")).toEqual(othersDecided);
    expect(db().store.get("families/famB/pending/others-live")).toEqual(othersLive);
    expect(db().store.get("families/famC/pending/others-awaiting")).toEqual(othersAwaiting);
  });

  it("is idempotent: a second run over the same account changes nothing", async () => {
    db().seed("users/adult", { userName: "Grownup" });
    db().seed("families/famA/pending/approved-row", { userId: "adult", status: "approved" });
    const input = { userId: "adult", actorId: "adult", clientMetadata: null };
    await executeAccountDeletionForUser(db() as never, input);
    const after = pendingRows();
    await executeAccountDeletionForUser(db() as never, input);
    expect(pendingRows()).toEqual(after);
    expect(after).toEqual([]);
  });
});
