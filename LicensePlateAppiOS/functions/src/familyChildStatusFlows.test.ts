import { describe, it, expect } from "vitest";
import type * as admin from "firebase-admin";
import { FakeFirestore } from "./testSupport/fakeFirestore";
import {
  applyChildProtectionsAfterFlagSet,
  declareChildRegistrationFlow,
  getParentalConsentStatusFlow,
  requestChildDataDeletionFlow,
  setFamilyMemberChildStatusFlow,
} from "./familyChildStatusFlows";
import {
  CONSENT_NOTICE_TEXT_VERSION,
  CONSENT_POLICY_VERSIONS,
  CONSENT_TEXT_VERSION,
  buildScopeVector,
  consentMetadataPiiViolations,
} from "./childAccountCore";
import { confirmGuardianConsent, LAUNCH_CONSENT_PAYLOAD } from "./testSupport/consentTestHelpers";
import { writeChildMembershipRevocation } from "./childConsent";
import type { ClientMetadata } from "./clientMetadata";
import type { SearchIndexHints } from "./userResidueCleanup";

function asFirestore(db: FakeFirestore): admin.firestore.Firestore {
  return db as unknown as admin.firestore.Firestore;
}

const CLIENT_METADATA: ClientMetadata = {
  phoneModel: "iPhone 16",
  phoneModelIdentifier: "iPhone17,3",
  phoneOSVersion: "19.0",
  clientAppVersion: "1.0",
  clientAppBuild: "42",
};

interface RecordedPurge {
  userId: string;
  hints: SearchIndexHints;
}

function stubDeps(purges: RecordedPurge[]) {
  return {
    clearSearchIndexes: async (
      userId: string,
      hints: { userNameLower?: string | null; emailLower?: string | null }
    ) => {
      purges.push({
        userId,
        hints: {
          userNameLower: hints.userNameLower ?? null,
          emailLower: hints.emailLower ?? null,
        },
      });
    },
  };
}

function auditRows(db: FakeFirestore): Array<Record<string, unknown>> {
  return db
    .docPathsMatching((path) => path.startsWith("audit_logs/"))
    .map((path) => db.store.get(path)!);
}

function auditRowsOfType(db: FakeFirestore, eventType: string) {
  return auditRows(db).filter((row) => row.eventType === eventType);
}

/** A family with a creator, a captain, and the target scout "kid". */
function seedFamily(db: FakeFirestore): void {
  db.seed("families/fam1", { name: "Testers", creatorId: "parent", status: "active" });
  db.seed("families/fam1/members/parent", { role: "creator" });
  db.seed("families/fam1/members/cap", { role: "captain" });
  db.seed("families/fam1/members/kid", { role: "scout" });

  db.seed("users/parent", { activeFamilyId: "fam1", userName: "Parent" });
  db.seed("users/cap", { activeFamilyId: "fam1", userName: "Cap" });
  db.seed("users/kid", {
    activeFamilyId: "fam1",
    userName: "KidUser",
    userNameLower: "kiduser",
    linkedPlatforms: [
      {
        platform: "google",
        platformUserId: "g-kid",
        linkedAt: 1,
        email: "kid@example.com",
        displayName: "Kid",
      },
    ],
  });
  db.seed("users/kid/private/contact", {
    email: "kid@example.com",
    emailLower: "kid@example.com",
    // A stale pre-N3 dev value: no hint and no index is ever derived from it.
    phoneE164: "+15550001111",
  });
  db.seed("users/stranger", { userName: "Stranger", friendCount: 3 });
}

function seedChildSocialResidue(db: FakeFirestore): void {
  // Friend edge with a stranger (FR-36 removes it, decrementing the stranger's count).
  db.seed("friends/edge1", { userA: "kid", userB: "stranger", status: "accepted" });
  // Pending invite from OUTSIDE the family — must expire.
  db.seed("invites/out1", {
    type: "friend",
    fromUserId: "stranger",
    toUserId: "kid",
    status: "pending",
  });
  // Pending invite from INSIDE the family — must stay pending.
  db.seed("invites/in1", {
    type: "family",
    fromUserId: "parent",
    toUserId: "kid",
    status: "pending",
  });
  // Pending trip invite from outside — must expire.
  db.seed("trip_invites/tout1", {
    fromUserId: "stranger",
    toUserId: "kid",
    status: "pending",
  });
  // Already-resolved invite — untouched.
  db.seed("invites/done1", {
    type: "friend",
    fromUserId: "stranger",
    toUserId: "kid",
    status: "declined",
  });
}

describe("setFamilyMemberChildStatusFlow", () => {
  const ATTESTED = (new Date().getUTCFullYear() + 3) * 100 + 7;
  const baseInput = {
    actorId: "parent",
    familyId: "fam1",
    targetUserId: "kid",
    isChild: true as unknown,
    consentAcknowledged: true as unknown,
    guardianAffirmed: true as unknown,
    // Owner ruling 2026-08-28: required for set-true — the only age-out source.
    expectedAgeOutYearMonth: ATTESTED as unknown,
    ...LAUNCH_CONSENT_PAYLOAD,
    clientMetadata: CLIENT_METADATA,
  };

  function consentRequestRows(db: FakeFirestore): Array<Record<string, unknown>> {
    return db
      .docPathsMatching((path) => path.startsWith("consent_requests/"))
      .map((path) => db.store.get(path)!);
  }

  it("rejects non-member and non-manager actors, self-targets, and creator targets", async () => {
    const db = new FakeFirestore();
    seedFamily(db);
    db.seed("families/fam1/members/scout2", { role: "scout" });

    await expect(
      setFamilyMemberChildStatusFlow(asFirestore(db), { ...baseInput, actorId: "nobody" }, stubDeps([]))
    ).rejects.toThrow(/family member/i);

    await expect(
      setFamilyMemberChildStatusFlow(asFirestore(db), { ...baseInput, actorId: "scout2" }, stubDeps([]))
    ).rejects.toThrow(/Captains/i);

    await expect(
      setFamilyMemberChildStatusFlow(
        asFirestore(db),
        { ...baseInput, actorId: "parent", targetUserId: "parent" },
        stubDeps([])
      )
    ).rejects.toThrow(/own child status/i);

    await expect(
      setFamilyMemberChildStatusFlow(
        asFirestore(db),
        { ...baseInput, actorId: "cap", targetUserId: "parent" },
        stubDeps([])
      )
    ).rejects.toThrow(/creator/i);
  });

  it("rejects set-true without both acknowledgments and clear without a valid reason", async () => {
    const db = new FakeFirestore();
    seedFamily(db);

    await expect(
      setFamilyMemberChildStatusFlow(
        asFirestore(db),
        { ...baseInput, guardianAffirmed: false },
        stubDeps([])
      )
    ).rejects.toThrow(/guardianAffirmed/);

    await expect(
      setFamilyMemberChildStatusFlow(
        asFirestore(db),
        { ...baseInput, isChild: false, correctionReason: "felt_like_it" },
        stubDeps([])
      )
    ).rejects.toThrow(/correctionReason/);
  });

  // F-21 (FR-65 / FR-103): the consent text version and scope selection are checked
  // BEFORE any write, and the HttpsError carries details.reason for the client's mapping.
  it.each([
    ["an older consent text version", { consentTextVersion: "1.0.0-2026-08-10" }, "consent_text_outdated"],
    ["no consent text version (a pre-F-21 build)", { consentTextVersion: undefined, consentScopes: undefined }, "consent_text_outdated"],
    ["no scope selection", { consentScopes: undefined }, "consent_scopes_invalid"],
    ["a frozen scope selected", { consentScopes: ["core", "location_family_shared"] }, "consent_scopes_invalid"],
  ])("set-true with %s is refused with details.reason and writes nothing", async (_label, patch, reason) => {
    const db = new FakeFirestore();
    seedFamily(db);
    db.seed("users/parent/private/contact", { email: "parent@example.com" });
    const purges: RecordedPurge[] = [];
    const before = new Map(db.store);

    const error = await setFamilyMemberChildStatusFlow(
      asFirestore(db),
      { ...baseInput, ...patch },
      stubDeps(purges)
    ).catch((e) => e);
    expect(error).toMatchObject({
      code: "failed-precondition",
      message:
        "This version of RoadTrip Royale can't approve a child. Update the app to the latest version and try again.",
      details: { reason },
    });
    expect(db.store).toEqual(before);
    expect(db.writeCount).toBe(0);
    expect(purges).toEqual([]);
  });

  it("set-true stores the scope vector and the version evidence on the member_flag request", async () => {
    const db = new FakeFirestore();
    seedFamily(db);
    db.seed("users/parent/private/contact", { email: "parent@example.com" });
    await setFamilyMemberChildStatusFlow(asFirestore(db), baseInput, stubDeps([]));

    const rows = consentRequestRows(db);
    expect(rows).toHaveLength(1);
    expect(rows[0]).toMatchObject({
      kind: "member_flag",
      scopeVector: buildScopeVector(["core"]),
      consentTextVersion: CONSENT_TEXT_VERSION,
      noticeTextVersion: CONSENT_NOTICE_TEXT_VERSION,
      policyVersions: { ...CONSENT_POLICY_VERSIONS },
    });
  });

  // F-21 slice 6: the captain's app language rides beside the scopes and is stored on the
  // request for the guardian's notices; anything but es / fr is English, never a refusal.
  it.each([
    ["es", "es"],
    ["fr", "fr"],
    ["de", "en"],
    [{ lang: "es" }, "en"],
    [undefined, "en"],
  ] as const)("set-true with noticeLanguage %s stores %s on the member_flag request", async (sent, stored) => {
    const db = new FakeFirestore();
    seedFamily(db);
    db.seed("users/parent/private/contact", { email: "parent@example.com" });
    await setFamilyMemberChildStatusFlow(
      asFirestore(db),
      { ...baseInput, noticeLanguage: sent },
      stubDeps([])
    );

    const rows = consentRequestRows(db);
    expect(rows).toHaveLength(1);
    expect(rows[0]).toMatchObject({ kind: "member_flag", noticeLanguage: stored, childUserName: "KidUser" });
  });

  it("set-true for a member with no name stores a blank name, so each notice uses its own language's fallback", async () => {
    const db = new FakeFirestore();
    seedFamily(db);
    db.seed("users/parent/private/contact", { email: "parent@example.com" });
    db.store.set("users/kid", { ...db.store.get("users/kid")!, userName: undefined });
    await setFamilyMemberChildStatusFlow(asFirestore(db), { ...baseInput, noticeLanguage: "fr" }, stubDeps([]));

    expect(consentRequestRows(db)[0]).toMatchObject({ childUserName: "", noticeLanguage: "fr" });
  });

  it("set-true: FR-4 batch + follow-ons + awaiting email_plus (no inline GRANTED)", async () => {
    const db = new FakeFirestore();
    seedFamily(db);
    seedChildSocialResidue(db);
    db.seed("users/parent/private/contact", { email: "parent@example.com" });
    const purges: RecordedPurge[] = [];

    const result = await setFamilyMemberChildStatusFlow(
      asFirestore(db),
      baseInput,
      stubDeps(purges)
    );
    expect(result.success).toBe(true);
    expect(result.removedFriendEdgeCount).toBe(1);

    // Batch: authoritative flag + member projection + linkedPlatforms strip.
    const kid = db.store.get("users/kid")!;
    expect(kid.isChildAccount).toBe(true);
    expect(kid.linkedPlatforms).toEqual([
      { platform: "google", platformUserId: "g-kid", linkedAt: 1 },
    ]);
    expect(db.store.get("families/fam1/members/kid")!.isChild).toBe(true);

    // Follow-on: search-index purge with resolved hints.
    expect(purges).toEqual([
      {
        userId: "kid",
        hints: {
          userNameLower: "kiduser",
          emailLower: "kid@example.com",
        },
      },
    ]);

    // Follow-on: FR-36 — outside invites expired, in-family invite kept, edges removed.
    expect(db.store.get("invites/out1")!.status).toBe("expired");
    expect(db.store.get("trip_invites/tout1")!.status).toBe("expired");
    expect(db.store.get("invites/in1")!.status).toBe("pending");
    expect(db.store.get("invites/done1")!.status).toBe("declined");
    expect(db.store.has("friends/edge1")).toBe(false);
    expect(db.store.get("users/stranger")!.friendCount).toBe(2);

    // Owner ruling 2026-08-28: NO inline GRANTED — the flag opens an email_plus
    // request (kind member_flag) and the member row carries the awaiting projection.
    expect(auditRowsOfType(db, "AUDIT_PARENTAL_CONSENT_GRANTED")).toHaveLength(0);
    expect(db.store.get("families/fam1/members/kid")!.consentPending).toBe(true);
    const requests = consentRequestRows(db);
    expect(requests).toHaveLength(1);
    expect(requests[0]).toMatchObject({
      kind: "member_flag",
      familyId: "fam1",
      childUserId: "kid",
      guardianUid: "parent",
      guardianEmail: "parent@example.com",
      expectedAgeOutYearMonth: ATTESTED,
      status: "pending",
      method: "email_plus",
    });
    expect(requests[0]).not.toHaveProperty("joinRequestId");

    // The guardian's click writes what flag time withheld: the level-1 record, the
    // attestation stamped as the account's age-out marker, the pending flag cleared.
    const outcome = await confirmGuardianConsent(db, {
      familyId: "fam1",
      childUserId: "kid",
    });
    expect(outcome.committed).toBe(true);

    const granted = auditRowsOfType(db, "AUDIT_PARENTAL_CONSENT_GRANTED");
    expect(granted).toHaveLength(1);
    const metadata = granted[0].metadata as Record<string, unknown>;
    expect(consentMetadataPiiViolations(metadata)).toEqual([]);
    expect(metadata.method).toBe("email_plus");
    expect(metadata.assuranceLevel).toBe(1);
    expect(metadata.ageOutYearMonth).toBe(ATTESTED);
    expect(metadata.expectedAgeOutYearMonth).toBe(ATTESTED);
    expect(metadata).not.toHaveProperty("email");
    expect(metadata).not.toHaveProperty("name");
    expect(metadata).not.toHaveProperty("birthdate");

    expect(db.store.get("users/kid")!.ageOutYearMonth).toBe(ATTESTED);
    expect(db.store.get("families/fam1/members/kid")!.consentPending).not.toBe(true);
    expect(db.store.get("users/kid/private/guardianship")).toMatchObject({
      guardianUid: "parent",
      familyId: "fam1",
      method: "email_plus",
      assuranceLevel: 1,
    });
    // Membership was never re-created — the child was already a member.
    expect(db.store.get("users/kid")!.activeFamilyId).toBe("fam1");
  });

  // SRS L121, point 1 B: the mark removes the place from the member's earlier finds.
  it("set-true removes the place from the marked member's earlier finds and from nobody else's", async () => {
    const db = new FakeFirestore();
    seedFamily(db);
    db.seed("users/parent/private/contact", { email: "parent@example.com" });
    db.seed("trip_sessions/t1", { name: "Summer", canonicalStatus: "ended", canonicalEndedAt: 1 });
    const findBy = (actorId: string) => ({
      sessionId: "t1",
      kind: "region_found",
      actorId,
      payload: {
        regionId: "CA",
        gameInstanceId: "g1",
        participantId: actorId,
        serverCommittedAt: "1680400000",
        locationLatitude: "37.775",
        locationLongitude: "-122.418",
        locationTimestamp: "1680400000",
      },
    });
    db.seed("trip_sessions/t1/activity_events/find-kid", findBy("kid"));
    db.seed("trip_sessions/t1/activity_events/find-cap", findBy("cap"));

    const result = await setFamilyMemberChildStatusFlow(asFirestore(db), baseInput, stubDeps([]));
    expect(result.success).toBe(true);

    expect(db.store.get("trip_sessions/t1/activity_events/find-kid")!.payload).toEqual({
      regionId: "CA",
      gameInstanceId: "g1",
      participantId: "kid",
      serverCommittedAt: "1680400000",
    });
    expect(db.store.get("trip_sessions/t1/activity_events/find-cap")!.payload).toEqual(
      findBy("cap").payload
    );
  });

  it("set-true is retry-safe: a second run finds nothing left to clean and reuses the request", async () => {
    const db = new FakeFirestore();
    seedFamily(db);
    seedChildSocialResidue(db);
    db.seed("users/parent/private/contact", { email: "parent@example.com" });

    await setFamilyMemberChildStatusFlow(asFirestore(db), baseInput, stubDeps([]));
    const second = await setFamilyMemberChildStatusFlow(
      asFirestore(db),
      baseInput,
      stubDeps([])
    );
    expect(second.removedFriendEdgeCount).toBe(0);
    expect(db.store.get("users/kid")!.isChildAccount).toBe(true);
    // Idempotent request reuse: a captain tapping twice must not spam the guardian.
    expect(consentRequestRows(db)).toHaveLength(1);
  });

  // SRS L125: a child's account never holds the month the player turns 18.
  it("set-true deletes the member's private/age record and leaves everyone else's", async () => {
    const db = new FakeFirestore();
    seedFamily(db);
    db.seed("users/parent/private/contact", { email: "parent@example.com" });
    db.seed("users/kid/private/age", { adultYearMonth: 203105 });
    db.seed("users/cap/private/age", { adultYearMonth: 203001 });

    await setFamilyMemberChildStatusFlow(asFirestore(db), baseInput, stubDeps([]));

    expect(db.store.get("users/kid")!.isChildAccount).toBe(true);
    expect(db.store.has("users/kid/private/age")).toBe(false);
    expect(db.store.get("users/kid/private/contact")).toBeDefined();
    expect(db.store.get("users/cap/private/age")).toEqual({ adultYearMonth: 203001 });
  });

  it("set-true for a member with no private/age record still sets the flag", async () => {
    const db = new FakeFirestore();
    seedFamily(db);
    db.seed("users/parent/private/contact", { email: "parent@example.com" });

    const result = await setFamilyMemberChildStatusFlow(asFirestore(db), baseInput, stubDeps([]));

    expect(result.isChildAccount).toBe(true);
    expect(db.store.get("users/kid")!.isChildAccount).toBe(true);
    expect(db.store.has("users/kid/private/age")).toBe(false);
  });

  it("a mail-less captain is refused BEFORE any mutation", async () => {
    const db = new FakeFirestore();
    seedFamily(db);
    seedChildSocialResidue(db);
    // No users/parent/private/contact and no Auth email in this harness.

    await expect(
      setFamilyMemberChildStatusFlow(asFirestore(db), baseInput, stubDeps([]))
    ).rejects.toMatchObject({ code: "failed-precondition" });
    expect(db.store.get("users/kid")!.isChildAccount).not.toBe(true);
    expect(db.store.get("families/fam1/members/kid")!.consentPending).not.toBe(true);
    expect(consentRequestRows(db)).toHaveLength(0);
  });

  it("clear: correction sets both fields false and writes CORRECTED with the reason", async () => {
    const db = new FakeFirestore();
    seedFamily(db);
    db.seed("users/kid", { activeFamilyId: "fam1", isChildAccount: true });
    db.seed("families/fam1/members/kid", { role: "scout", isChild: true });

    const result = await setFamilyMemberChildStatusFlow(
      asFirestore(db),
      {
        ...baseInput,
        actorId: "cap",
        isChild: false,
        correctionReason: "child_turned_13",
      },
      stubDeps([])
    );
    expect(result.isChildAccount).toBe(false);
    expect(db.store.get("users/kid")!.isChildAccount).toBe(false);
    expect(db.store.get("families/fam1/members/kid")!.isChild).toBe(false);

    const corrected = auditRowsOfType(db, "AUDIT_PARENTAL_CONSENT_CORRECTED");
    expect(corrected).toHaveLength(1);
    const metadata = corrected[0].metadata as Record<string, unknown>;
    expect(metadata.reason).toBe("child_turned_13");
    expect(metadata.method).toBe("manager_correction");
    expect(metadata.actorRole).toBe("captain");
    expect(consentMetadataPiiViolations(metadata)).toEqual([]);
  });
});

describe("declareChildRegistrationFlow (FR-27 server half)", () => {
  it("is safe before any profile write exists and writes the uid-only DECLARED record", async () => {
    const db = new FakeFirestore();

    const result = await declareChildRegistrationFlow(asFirestore(db), {
      userId: "newkid",
      clientMetadata: CLIENT_METADATA,
    });
    expect(result).toEqual({ success: true, isChildAccount: true, alreadyDeclared: false });

    // The users doc now exists with ONLY the flag and FR-60(c)'s server-owned
    // redemption-window stamp — nothing else was invented. (`FakeFirestore` JSON-clones, so
    // the `serverTimestamp()` sentinel round-trips as `{}`; its presence is the assertion.)
    expect(db.store.get("users/newkid")).toEqual({
      isChildAccount: true,
      childDeclaredAt: expect.anything(),
    });

    const declared = auditRowsOfType(db, "AUDIT_CHILD_REGISTRATION_DECLARED");
    expect(declared).toHaveLength(1);
    expect(declared[0].actorId).toBe("newkid");
    expect(declared[0].subjectId).toBe("newkid");
    const metadata = declared[0].metadata as Record<string, unknown>;
    expect(consentMetadataPiiViolations(metadata)).toEqual([]);
    expect(metadata.childUserId).toBe("newkid");
    // SRS L121 (2 B): the call carried the phone's device details; the row, which is kept
    // without limit and is written before any parent has agreed, does not keep them.
    expect(CLIENT_METADATA.phoneModel).toBeTruthy();
    expect(declared[0].clientMetadata).toBeUndefined();

    // No search-index entries were created anywhere.
    expect(
      db.docPathsMatching(
        (path) =>
          path.startsWith("usernames/") ||
          path.startsWith("user_lookup_email/") ||
          path.startsWith("user_lookup_phone/")
      )
    ).toEqual([]);
  });

  it("preserves an existing profile via merge and never clears the flag", async () => {
    const db = new FakeFirestore();
    db.seed("users/guest", { userName: "Guesty" });

    await declareChildRegistrationFlow(asFirestore(db), {
      userId: "guest",
      clientMetadata: null,
    });
    expect(db.store.get("users/guest")).toEqual({
      userName: "Guesty",
      isChildAccount: true,
      childDeclaredAt: expect.anything(),
    });
  });

  it("is idempotent: a repeat declaration writes no duplicate DECLARED row", async () => {
    const db = new FakeFirestore();
    await declareChildRegistrationFlow(asFirestore(db), {
      userId: "kid",
      clientMetadata: null,
    });
    const second = await declareChildRegistrationFlow(asFirestore(db), {
      userId: "kid",
      clientMetadata: null,
    });
    expect(second.alreadyDeclared).toBe(true);
    expect(auditRowsOfType(db, "AUDIT_CHILD_REGISTRATION_DECLARED")).toHaveLength(1);
  });

  // SRS L125: a child's account never holds the month the player turns 18.
  it("deletes the player's private/age record and leaves everyone else's", async () => {
    const db = new FakeFirestore();
    db.seed("users/teen", { userName: "Teeny" });
    db.seed("users/teen/private/age", { adultYearMonth: 203105 });
    db.seed("users/teen/private/contact", { email: "teen@example.com" });
    db.seed("users/other/private/age", { adultYearMonth: 203001 });

    const result = await declareChildRegistrationFlow(asFirestore(db), {
      userId: "teen",
      clientMetadata: null,
    });

    expect(result.alreadyDeclared).toBe(false);
    expect(db.store.get("users/teen")!.isChildAccount).toBe(true);
    expect(db.store.has("users/teen/private/age")).toBe(false);
    expect(db.store.get("users/teen/private/contact")).toBeDefined();
    expect(db.store.get("users/other/private/age")).toEqual({ adultYearMonth: 203001 });
  });

  it("a declaration with no private/age record still succeeds", async () => {
    const db = new FakeFirestore();
    db.seed("users/guest", { userName: "Guesty" });

    const result = await declareChildRegistrationFlow(asFirestore(db), {
      userId: "guest",
      clientMetadata: null,
    });

    expect(result).toEqual({ success: true, isChildAccount: true, alreadyDeclared: false });
    expect(db.store.get("users/guest")!.isChildAccount).toBe(true);
    expect(db.store.has("users/guest/private/age")).toBe(false);
  });
});

describe("requestChildDataDeletionFlow (FR-30)", () => {
  function seedFlaggedChild(db: FakeFirestore): void {
    seedFamily(db);
    db.seed("users/kid", {
      activeFamilyId: "fam1",
      isChildAccount: true,
      userName: "KidUser",
      userNameLower: "kiduser",
    });
    db.seed("families/fam1/members/kid", { role: "scout", isChild: true });
    db.seed("user_progression/kid", { totalXp: 100 });
    db.seed("public_lifetime_stats/kid", { platesFound: 5 });
  }

  // FR-63(b) (2026-08-29): deletion is RESUMABLE. The intent marker lands before
  // membership exit; a partial failure leaves it standing; the retry authorizes off
  // it, skips the second revocation row, and finishes the job.
  it("FR-63: a deletion killed mid-flow resumes off the intent marker, idempotently", async () => {
    const db = new FakeFirestore();
    seedFlaggedChild(db);

    // First pass dies INSIDE the deletion machinery (after marker + membership exit).
    const failingDeps = {
      clearSearchIndexes: async () => {
        throw new Error("injected: search-index purge outage");
      },
    };
    await expect(
      requestChildDataDeletionFlow(
        asFirestore(db),
        {
          actorId: "parent",
          familyId: "fam1",
          childUserId: "kid",
          clientMetadata: CLIENT_METADATA,
        },
        failingDeps
      )
    ).rejects.toThrow();

    // The partial-failure shape: marker standing, membership gone, account NOT deleted,
    // exactly one revocation already written.
    const partial = db.store.get("users/kid")!;
    expect(partial.pendingDeletionRequestedBy).toBe("parent");
    expect(db.store.has("families/fam1/members/kid")).toBe(false);
    expect(auditRowsOfType(db, "AUDIT_PARENTAL_CONSENT_REVOKED")).toHaveLength(1);

    // Retry: same parent, healthy deps — and to prove the MARKER is what authorizes,
    // the parent's own membership (and with it the live-manager path) is gone too,
    // and no guardianship record exists in this seed. Only the marker remains.
    db.store.delete("families/fam1/members/parent");
    const purges: RecordedPurge[] = [];
    const retry = await requestChildDataDeletionFlow(
      asFirestore(db),
      {
        actorId: "parent",
        familyId: "fam1",
        childUserId: "kid",
        clientMetadata: CLIENT_METADATA,
      },
      stubDeps(purges)
    );
    expect(retry.success).toBe(true);
    expect(db.store.has("users/kid")).toBe(false); // marker cleaned WITH the account
    expect(auditRowsOfType(db, "AUDIT_PARENTAL_CONSENT_REVOKED")).toHaveLength(1);
    expect(auditRowsOfType(db, "AUDIT_ACCOUNT_DELETED")).toHaveLength(1);
  });

  // R9 / FR-50 (owner 2026-11-19): a parent-directed deletion takes every join-request row
  // the child made, decided or still waiting, in every family; other people's rows stay.
  it("R9: a parent-directed deletion deletes the child's join-request rows, waiting or decided", async () => {
    const db = new FakeFirestore();
    seedFlaggedChild(db);
    db.seed("families/fam1/pending/kid-approved", { userId: "kid", status: "approved" });
    db.seed("families/famThird/pending/kid-waiting", {
      userId: "kid",
      status: "pending",
      userName: "KidUser",
      avatarId: "fox",
    });
    db.seed("families/famFourth/pending/kid-awaiting", {
      userId: "kid",
      status: "awaiting_guardian",
      userName: "KidUser",
    });
    db.seed("families/famOther/pending/kid-declined", {
      userId: "kid",
      status: "declined",
      userName: "KidUser",
    });
    const othersLive = { userId: "stranger", status: "pending", userName: "Stranger" };
    const othersDecided = { userId: "stranger", status: "expired" };
    db.seed("families/fam1/pending/stranger-live", othersLive);
    db.seed("families/famOther/pending/stranger-old", othersDecided);

    const result = await requestChildDataDeletionFlow(
      asFirestore(db),
      { actorId: "parent", familyId: "fam1", childUserId: "kid", clientMetadata: null },
      stubDeps([])
    );

    expect(result.success).toBe(true);
    const kidRows = [...db.store.entries()].filter(
      ([path, data]) => path.includes("/pending/") && data.userId === "kid"
    );
    expect(kidRows).toEqual([]);
    expect(db.store.get("families/fam1/pending/stranger-live")).toEqual(othersLive);
    expect(db.store.get("families/famOther/pending/stranger-old")).toEqual(othersDecided);
  });

  // FR-62 (2026-08-29): parental rights are keyed to DURABLE GUARDIANSHIP. The parent
  // who consented keeps §312.6 review/deletion after the child's removal; a stranger
  // never gains them; ending the guardianship record never deletes it.
  it("FR-62: the recorded guardian keeps deletion + review after the child was removed", async () => {
    const db = new FakeFirestore();
    seedFamily(db);
    // The removed shape: sticky child flag, NO activeFamilyId, NO member doc.
    db.seed("users/kid", {
      isChildAccount: true,
      wasEverInFamily: true,
      userName: "KidUser",
      userNameLower: "kiduser",
    });
    db.seed("users/kid/private/guardianship", {
      guardianUid: "parent",
      familyId: "fam1",
      method: "email_plus",
      assuranceLevel: 1,
      grantedAtMillis: 1_000,
      endedAtMillis: 2_000,
      endedReason: "parent_removed_child",
    });
    db.seed("audit_logs/g1", {
      eventType: "AUDIT_PARENTAL_CONSENT_GRANTED",
      subjectType: "user",
      subjectId: "kid",
      metadata: { method: "email_plus", assuranceLevel: 1 },
    });

    // Review survives removal…
    const status = await getParentalConsentStatusFlow(asFirestore(db), {
      actorId: "parent",
      familyId: "fam1",
      childUserId: "kid",
    });
    expect(status.records.length).toBeGreaterThan(0);

    // …and so does deletion, via the guardianship path (no membership anywhere).
    const purges: RecordedPurge[] = [];
    const result = await requestChildDataDeletionFlow(
      asFirestore(db),
      {
        actorId: "parent",
        familyId: "fam1",
        childUserId: "kid",
        clientMetadata: CLIENT_METADATA,
      },
      stubDeps(purges)
    );
    expect(result.success).toBe(true);
    expect(db.store.has("users/kid")).toBe(false);

    // A never-guardian stranger with no membership gets nothing.
    db.seed("users/victim", { isChildAccount: true, userName: "V" });
    db.seed("users/victim/private/guardianship", {
      guardianUid: "someoneElse",
      familyId: "fam1",
      grantedAtMillis: 1_000,
    });
    await expect(
      getParentalConsentStatusFlow(asFirestore(db), {
        actorId: "stranger",
        familyId: "fam1",
        childUserId: "victim",
      })
    ).rejects.toMatchObject({ code: "permission-denied" });
  });

  it("FR-62: revocation ENDS the guardianship record — first end wins, never deleted", async () => {
    const db = new FakeFirestore();
    db.seed("users/kid", { isChildAccount: true });
    db.seed("users/kid/private/guardianship", {
      guardianUid: "parent",
      familyId: "fam1",
      method: "email_plus",
      grantedAtMillis: 1_000,
    });

    // The writer stages into the caller's transaction (owner order 2026-12-05, L27 (b)).
    const firestore = asFirestore(db);
    await firestore.runTransaction((transaction) => writeChildMembershipRevocation(firestore, transaction, {
      familyId: "fam1",
      childUserId: "kid",
      actorId: "parent",
      actorRole: "creator",
      method: "remove_family_member",
      reason: "parent_removed_child",
      clientMetadata: null,
    }));

    const ended = db.store.get("users/kid/private/guardianship")!;
    expect(typeof ended.endedAtMillis).toBe("number");
    expect(ended.endedReason).toBe("parent_removed_child");
    const firstStamp = ended.endedAtMillis;

    // A second exit path must not restamp — the FIRST end is the historical truth.
    await firestore.runTransaction((transaction) => writeChildMembershipRevocation(firestore, transaction, {
      familyId: "fam1",
      childUserId: "kid",
      actorId: "kid",
      actorRole: "scout",
      method: "leave_family",
      reason: "member_left_family",
      clientMetadata: null,
    }));
    const after = db.store.get("users/kid/private/guardianship")!;
    expect(after.endedAtMillis).toBe(firstStamp);
    expect(after.endedReason).toBe("parent_removed_child");
  });

  it("rejects non-managers, self-targets, and non-child targets", async () => {
    const db = new FakeFirestore();
    seedFlaggedChild(db);
    db.seed("families/fam1/members/scout2", { role: "scout" });

    await expect(
      requestChildDataDeletionFlow(asFirestore(db), {
        actorId: "scout2",
        familyId: "fam1",
        childUserId: "kid",
        clientMetadata: null,
      })
    ).rejects.toThrow(/Captains/i);

    await expect(
      requestChildDataDeletionFlow(asFirestore(db), {
        actorId: "parent",
        familyId: "fam1",
        childUserId: "parent",
        clientMetadata: null,
      })
    ).rejects.toThrow(/own account/i);

    await expect(
      requestChildDataDeletionFlow(asFirestore(db), {
        actorId: "parent",
        familyId: "fam1",
        childUserId: "cap", // not flagged
        clientMetadata: null,
      })
    ).rejects.toThrow(/not marked as a child/i);
  });

  it("removes the member, then deletes the child's data with parent as audit actor", async () => {
    const db = new FakeFirestore();
    seedFlaggedChild(db);
    const purges: RecordedPurge[] = [];

    const result = await requestChildDataDeletionFlow(
      asFirestore(db),
      {
        actorId: "parent",
        familyId: "fam1",
        childUserId: "kid",
        clientMetadata: CLIENT_METADATA,
      },
      stubDeps(purges)
    );
    expect(result.success).toBe(true);

    // Membership and personal data are gone.
    expect(db.store.has("families/fam1/members/kid")).toBe(false);
    expect(db.store.has("users/kid")).toBe(false);
    expect(db.store.has("users/kid/private/contact")).toBe(false);
    expect(db.store.has("user_progression/kid")).toBe(false);
    expect(db.store.has("public_lifetime_stats/kid")).toBe(false);
    expect(purges.map((p) => p.userId)).toEqual(["kid"]);

    // Exactly ONE revocation — parent_requested_deletion — plus the deletion record.
    const revoked = auditRowsOfType(db, "AUDIT_PARENTAL_CONSENT_REVOKED");
    expect(revoked).toHaveLength(1);
    const revokedMetadata = revoked[0].metadata as Record<string, unknown>;
    expect(revokedMetadata.reason).toBe("parent_requested_deletion");
    expect(revoked[0].actorId).toBe("parent");
    expect(revoked[0].subjectId).toBe("kid");
    expect(consentMetadataPiiViolations(revokedMetadata)).toEqual([]);

    const deleted = auditRowsOfType(db, "AUDIT_ACCOUNT_DELETED");
    expect(deleted).toHaveLength(1);
    expect(deleted[0].actorId).toBe("parent");
    expect(deleted[0].subjectId).toBe("kid");

    // The rest of the family is untouched.
    expect(db.store.has("families/fam1/members/parent")).toBe(true);
    expect(db.store.has("users/parent")).toBe(true);
  });
});

describe("getParentalConsentStatusFlow (FR-29)", () => {
  it("is manager-gated and returns only curated consent rows", async () => {
    const db = new FakeFirestore();
    seedFamily(db);
    db.seed("users/kid", { activeFamilyId: "fam1", isChildAccount: true });
    db.seed("families/fam1/members/kid", { role: "scout", isChild: true });
    db.seed("families/fam1/members/scout2", { role: "scout" });

    db.seed("audit_logs/r1", {
      eventType: "AUDIT_CHILD_REGISTRATION_DECLARED",
      actorId: "kid",
      subjectType: "user",
      subjectId: "kid",
      metadata: { childUserId: "kid", method: "self_declared" },
    });
    db.seed("audit_logs/r2", {
      eventType: "AUDIT_PARENTAL_CONSENT_GRANTED",
      actorId: "parent",
      subjectType: "user",
      subjectId: "kid",
      metadata: {
        familyId: "fam1",
        childUserId: "kid",
        actorRole: "creator",
        method: "family_admission",
        guardianAffirmed: true,
        consentTextVersion: "2026-08.1",
        affirmationVersion: "2026-08.1",
        expectedAgeOutYearMonth: 2031,
      },
      clientMetadata: CLIENT_METADATA,
    });
    // Non-consent row about the same subject — must not leak into the response.
    db.seed("audit_logs/r3", {
      eventType: "AUDIT_ACCOUNT_DELETED",
      actorId: "kid",
      subjectType: "user",
      subjectId: "kid",
      metadata: {},
    });

    await expect(
      getParentalConsentStatusFlow(asFirestore(db), {
        actorId: "scout2",
        familyId: "fam1",
        childUserId: "kid",
      })
    ).rejects.toThrow(/Captains/i);

    const result = await getParentalConsentStatusFlow(asFirestore(db), {
      actorId: "parent",
      familyId: "fam1",
      childUserId: "kid",
    });
    expect(result.isChildAccount).toBe(true);
    expect(result.records).toHaveLength(2);
    const granted = result.records.find(
      (r) => r.eventType === "AUDIT_PARENTAL_CONSENT_GRANTED"
    )!;
    expect(granted.method).toBe("family_admission");
    expect(granted.guardianAffirmed).toBe(true);
    expect(granted.expectedAgeOutYearMonth).toBe(2031);
    // Curated shape only — no actor uid, no clientMetadata.
    expect(granted).not.toHaveProperty("actorId");
    expect(granted).not.toHaveProperty("clientMetadata");
  });

  it("rejects when the target is not a flagged child member", async () => {
    const db = new FakeFirestore();
    seedFamily(db);
    await expect(
      getParentalConsentStatusFlow(asFirestore(db), {
        actorId: "parent",
        familyId: "fam1",
        childUserId: "cap",
      })
    ).rejects.toThrow(/not marked as a child/i);
  });
});

describe("getParentalConsentStatusFlow scope status (F-21 / FR-103)", () => {
  const ATTESTED = (new Date().getUTCFullYear() + 3) * 100 + 7;
  const flagInput = {
    actorId: "parent",
    familyId: "fam1",
    targetUserId: "kid",
    isChild: true as unknown,
    consentAcknowledged: true as unknown,
    guardianAffirmed: true as unknown,
    expectedAgeOutYearMonth: ATTESTED as unknown,
    ...LAUNCH_CONSENT_PAYLOAD,
    clientMetadata: CLIENT_METADATA,
  };
  const statusInput = { actorId: "cap", familyId: "fam1", childUserId: "kid" };

  /** Mark as a child, then the guardian confirms by email: the live shape, built by the real flows. */
  async function flagAndConfirm(db: FakeFirestore): Promise<void> {
    await setFamilyMemberChildStatusFlow(asFirestore(db), flagInput, stubDeps([]));
    const outcome = await confirmGuardianConsent(db, { familyId: "fam1", childUserId: "kid" });
    expect(outcome.committed).toBe(true);
  }

  it("live: returns the stored vector as currentScopes, to any captain", async () => {
    const db = new FakeFirestore();
    seedFamily(db);
    db.seed("users/parent/private/contact", { email: "parent@example.com" });
    await flagAndConfirm(db);

    const status = await getParentalConsentStatusFlow(asFirestore(db), statusInput);
    expect(status.scopeStatus).toBe("live");
    expect(status.currentScopes).toEqual(buildScopeVector(["core"]));

    const byCreator = await getParentalConsentStatusFlow(asFirestore(db), {
      ...statusInput,
      actorId: "parent",
    });
    expect(byCreator.scopeStatus).toBe("live");
    expect(byCreator.currentScopes).toEqual(status.currentScopes);
  });

  it("pending: the member_flag window before confirmation returns no scopes", async () => {
    const db = new FakeFirestore();
    seedFamily(db);
    db.seed("users/parent/private/contact", { email: "parent@example.com" });
    await setFamilyMemberChildStatusFlow(asFirestore(db), flagInput, stubDeps([]));

    const status = await getParentalConsentStatusFlow(asFirestore(db), statusInput);
    expect(status.scopeStatus).toBe("pending");
    expect(status).not.toHaveProperty("currentScopes");
  });

  it("pending: a correction then a re-flag, with the old guardianship unended, is pending with no scopes", async () => {
    const db = new FakeFirestore();
    seedFamily(db);
    db.seed("users/parent/private/contact", { email: "parent@example.com" });
    await flagAndConfirm(db);

    await setFamilyMemberChildStatusFlow(
      asFirestore(db),
      { ...flagInput, actorId: "cap", isChild: false, correctionReason: "child_turned_13" },
      stubDeps([])
    );
    await setFamilyMemberChildStatusFlow(asFirestore(db), flagInput, stubDeps([]));

    // The stale shape this guard exists for: the old record is still unended for fam1.
    const guardianship = db.store.get("users/kid/private/guardianship")!;
    expect(guardianship.endedAtMillis).toBeUndefined();
    expect(guardianship.familyId).toBe("fam1");
    expect(db.store.get("families/fam1/members/kid")!.consentPending).toBe(true);

    const status = await getParentalConsentStatusFlow(asFirestore(db), statusInput);
    expect(status.scopeStatus).toBe("pending");
    expect(status).not.toHaveProperty("currentScopes");
  });

  it("ended: an ended guardianship, or one for another family, returns no scopes", async () => {
    const db = new FakeFirestore();
    seedFamily(db);
    db.seed("users/kid", { activeFamilyId: "fam1", isChildAccount: true });
    db.seed("families/fam1/members/kid", { role: "scout", isChild: true });
    db.seed("users/kid/private/guardianship", {
      guardianUid: "parent",
      familyId: "fam1",
      grantedAtMillis: 1_000,
      endedAtMillis: 2_000,
      consentScopes: buildScopeVector(["core"]),
    });
    const ended = await getParentalConsentStatusFlow(asFirestore(db), statusInput);
    expect(ended.scopeStatus).toBe("ended");
    expect(ended).not.toHaveProperty("currentScopes");

    db.seed("users/kid/private/guardianship", {
      guardianUid: "parent",
      familyId: "fam2",
      grantedAtMillis: 1_000,
      consentScopes: buildScopeVector(["core"]),
    });
    const otherFamily = await getParentalConsentStatusFlow(asFirestore(db), statusInput);
    expect(otherFamily.scopeStatus).toBe("ended");
    expect(otherFamily).not.toHaveProperty("currentScopes");

    // Same family on the record, but the child's activeFamilyId has moved on.
    db.seed("users/kid", { activeFamilyId: "fam2", isChildAccount: true });
    db.seed("users/kid/private/guardianship", {
      guardianUid: "parent",
      familyId: "fam1",
      grantedAtMillis: 1_000,
      consentScopes: buildScopeVector(["core"]),
    });
    const movedOn = await getParentalConsentStatusFlow(asFirestore(db), statusInput);
    expect(movedOn.scopeStatus).toBe("ended");
  });

  it("none: a flagged child with no guardianship doc", async () => {
    const db = new FakeFirestore();
    seedFamily(db);
    db.seed("users/kid", { activeFamilyId: "fam1", isChildAccount: true });
    db.seed("families/fam1/members/kid", { role: "scout", isChild: true });

    const status = await getParentalConsentStatusFlow(asFirestore(db), statusInput);
    expect(status.scopeStatus).toBe("none");
    expect(status).not.toHaveProperty("currentScopes");
  });

  it("live: unknown ids and malformed entries in the stored vector are not echoed", async () => {
    const db = new FakeFirestore();
    seedFamily(db);
    db.seed("users/kid", { activeFamilyId: "fam1", isChildAccount: true });
    db.seed("families/fam1/members/kid", { role: "scout", isChild: true });
    db.seed("users/kid/private/guardianship", {
      guardianUid: "parent",
      familyId: "fam1",
      grantedAtMillis: 1_000,
      consentScopes: {
        core: { state: "granted", practiceVersion: 1 },
        analytics_internal: { state: "maybe", practiceVersion: 1 },
        ads_child_directed: { state: "unavailable" },
        location_family_shared: "unavailable",
        legacy_scope: { state: "granted", practiceVersion: 1 },
      },
    });

    const status = await getParentalConsentStatusFlow(asFirestore(db), statusInput);
    expect(status.scopeStatus).toBe("live");
    expect(status.currentScopes).toEqual({ core: { state: "granted", practiceVersion: 1 } });
  });

  it("authorization is unchanged: non-captain members and strangers are refused; the recorded guardian still reads", async () => {
    const db = new FakeFirestore();
    seedFamily(db);
    db.seed("families/fam1/members/scout2", { role: "scout" });
    db.seed("users/kid", { isChildAccount: true, wasEverInFamily: true });
    db.seed("users/kid/private/guardianship", {
      guardianUid: "formerCap",
      familyId: "fam1",
      grantedAtMillis: 1_000,
      endedAtMillis: 2_000,
      consentScopes: buildScopeVector(["core"]),
    });

    await expect(
      getParentalConsentStatusFlow(asFirestore(db), { ...statusInput, actorId: "scout2" })
    ).rejects.toMatchObject({ code: "permission-denied", message: "Only Captains can manage child status" });
    await expect(
      getParentalConsentStatusFlow(asFirestore(db), { ...statusInput, actorId: "stranger" })
    ).rejects.toMatchObject({ code: "permission-denied", message: "Not a family member" });

    // FR-62: the recorded guardian, no longer a member, keeps review — and sees "ended".
    const guardian = await getParentalConsentStatusFlow(asFirestore(db), {
      ...statusInput,
      actorId: "formerCap",
    });
    expect(guardian.scopeStatus).toBe("ended");
    expect(guardian).not.toHaveProperty("currentScopes");
  });
});

describe("applyChildProtectionsAfterFlagSet purge failure (FR-4)", () => {
  it("propagates a purge failure so the callable retries — the syncer exclusion is the backstop", async () => {
    const db = new FakeFirestore();
    seedFamily(db);
    await expect(
      applyChildProtectionsAfterFlagSet(
        asFirestore(db),
        { childUserId: "kid", familyMemberIds: ["parent"], childUserData: {} },
        {
          clearSearchIndexes: async () => {
            throw new Error("index purge unavailable");
          },
        }
      )
    ).rejects.toThrow(/index purge unavailable/);
  });
});

// FR-62 scope (2026-11-17): a LIVE manager's rights reach only a child who is CURRENTLY a
// member of the same family. Before this, the live-manager arm of
// `authorizeParentalRights` never looked at the child at all, so a captain of an
// unrelated family could pass THEIR OWN familyId with any child's uid and read that
// child's consent history, inventory, and run deletion on the account.
describe("FR-62: parental rights are scoped to the child's own family", () => {
  /** fam1 holds the flagged child "kid" (guardian "parent"); famY is unrelated. */
  function seedTwoFamilies(db: FakeFirestore): void {
    seedFamily(db);
    db.seed("users/kid", {
      activeFamilyId: "fam1",
      isChildAccount: true,
      userName: "KidUser",
      userNameLower: "kiduser",
    });
    db.seed("families/fam1/members/kid", { role: "scout", isChild: true });
    db.seed("users/kid/private/guardianship", {
      guardianUid: "parent",
      familyId: "fam1",
      method: "email_plus",
      grantedAtMillis: 1_000,
    });
    db.seed("user_progression/kid", { totalXp: 100 });
    db.seed("audit_logs/g1", {
      eventType: "AUDIT_PARENTAL_CONSENT_GRANTED",
      subjectType: "user",
      subjectId: "kid",
      metadata: { familyId: "fam1", method: "email_plus" },
    });

    db.seed("families/famY", { name: "Elsewhere", creatorId: "yBoss", status: "active" });
    db.seed("families/famY/members/yBoss", { role: "creator" });
    db.seed("families/famY/members/yCap", { role: "captain" });
    db.seed("families/famY/members/yScout", { role: "scout" });
    db.seed("users/yBoss", { activeFamilyId: "famY" });
    db.seed("users/yCap", { activeFamilyId: "famY" });
    db.seed("users/yScout", { activeFamilyId: "famY" });
  }

  const CHILD_PATHS = [
    "users/kid",
    "users/kid/private/guardianship",
    "users/kid/private/contact",
    "families/fam1/members/kid",
    "user_progression/kid",
  ];

  function snapshotChild(db: FakeFirestore): Record<string, unknown> {
    return Object.fromEntries(
      CHILD_PATHS.map((path) => [path, structuredClone(db.store.get(path) ?? null)])
    );
  }

  async function rejectionOf(promise: Promise<unknown>): Promise<{ code: string; message: string }> {
    try {
      await promise;
    } catch (error) {
      const e = error as { code: string; message: string };
      return { code: e.code, message: e.message };
    }
    throw new Error("expected a rejection, but the call succeeded");
  }

  const UNIFORM_DENY = { code: "permission-denied", message: "Not a family member" };

  it("a captain of another family cannot read the child's consent history", async () => {
    const db = new FakeFirestore();
    seedTwoFamilies(db);
    for (const actorId of ["yCap", "yBoss"]) {
      expect(
        await rejectionOf(
          getParentalConsentStatusFlow(asFirestore(db), {
            actorId,
            familyId: "famY",
            childUserId: "kid",
          })
        )
      ).toEqual(UNIFORM_DENY);
    }
  });

  it("a captain of another family cannot delete the child, and nothing about the child changes", async () => {
    const db = new FakeFirestore();
    seedTwoFamilies(db);
    const before = snapshotChild(db);
    const auditCountBefore = auditRows(db).length;
    const purges: RecordedPurge[] = [];

    expect(
      await rejectionOf(
        requestChildDataDeletionFlow(
          asFirestore(db),
          {
            actorId: "yCap",
            familyId: "famY",
            childUserId: "kid",
            clientMetadata: CLIENT_METADATA,
          },
          stubDeps(purges)
        )
      )
    ).toEqual(UNIFORM_DENY);

    expect(snapshotChild(db)).toEqual(before);
    expect(db.store.get("users/kid")).not.toHaveProperty("pendingDeletionRequestedBy");
    expect(auditRows(db)).toHaveLength(auditCountBefore);
    expect(purges).toEqual([]);
  });

  it("the deny for a child of another family is identical to the deny for no such child", async () => {
    const db = new FakeFirestore();
    seedTwoFamilies(db);
    const otherFamilysChild = await rejectionOf(
      getParentalConsentStatusFlow(asFirestore(db), {
        actorId: "yCap",
        familyId: "famY",
        childUserId: "kid",
      })
    );
    const noSuchChild = await rejectionOf(
      getParentalConsentStatusFlow(asFirestore(db), {
        actorId: "yCap",
        familyId: "famY",
        childUserId: "uid-that-does-not-exist",
      })
    );
    expect(otherFamilysChild).toEqual(UNIFORM_DENY);
    expect(noSuchChild).toEqual(otherFamilysChild);

    const deleteOther = await rejectionOf(
      requestChildDataDeletionFlow(asFirestore(db), {
        actorId: "yCap",
        familyId: "famY",
        childUserId: "kid",
        clientMetadata: null,
      })
    );
    const deleteNone = await rejectionOf(
      requestChildDataDeletionFlow(asFirestore(db), {
        actorId: "yCap",
        familyId: "famY",
        childUserId: "uid-that-does-not-exist",
        clientMetadata: null,
      })
    );
    expect(deleteOther).toEqual(UNIFORM_DENY);
    expect(deleteNone).toEqual(deleteOther);
  });

  it("a live non-manager keeps the actionable role answer, and it says nothing about the child", async () => {
    const db = new FakeFirestore();
    seedTwoFamilies(db);
    const ROLE_ANSWER = {
      code: "permission-denied",
      message: "Only Captains can manage child status",
    };
    // Own family's child, another family's child, no such child: one answer, decided by
    // the actor's own membership alone.
    db.seed("families/fam1/members/scout2", { role: "scout" });
    const inOwnFamily = await rejectionOf(
      getParentalConsentStatusFlow(asFirestore(db), {
        actorId: "scout2",
        familyId: "fam1",
        childUserId: "kid",
      })
    );
    const otherFamilysChild = await rejectionOf(
      getParentalConsentStatusFlow(asFirestore(db), {
        actorId: "yScout",
        familyId: "famY",
        childUserId: "kid",
      })
    );
    const noSuchChild = await rejectionOf(
      getParentalConsentStatusFlow(asFirestore(db), {
        actorId: "yScout",
        familyId: "famY",
        childUserId: "uid-that-does-not-exist",
      })
    );
    expect(inOwnFamily).toEqual(ROLE_ANSWER);
    expect(otherFamilysChild).toEqual(ROLE_ANSWER);
    expect(noSuchChild).toEqual(ROLE_ANSWER);
  });

  it("a live captain of the child's own family keeps review + deletion while the child is a member", async () => {
    const db = new FakeFirestore();
    seedTwoFamilies(db);
    const status = await getParentalConsentStatusFlow(asFirestore(db), {
      actorId: "cap", // captain, NOT the recorded guardian
      familyId: "fam1",
      childUserId: "kid",
    });
    expect(status.records.length).toBeGreaterThan(0);

    const result = await requestChildDataDeletionFlow(
      asFirestore(db),
      { actorId: "cap", familyId: "fam1", childUserId: "kid", clientMetadata: null },
      stubDeps([])
    );
    expect(result.success).toBe(true);
    expect(db.store.has("users/kid")).toBe(false);
  });

  it("after removal only the recorded guardian keeps rights — even if they are also a live manager", async () => {
    const db = new FakeFirestore();
    seedTwoFamilies(db);
    // Removal: member doc gone, guardianship ENDED (never deleted), flag sticky.
    db.store.delete("families/fam1/members/kid");
    db.seed("users/kid", { isChildAccount: true, wasEverInFamily: true, userName: "KidUser" });
    db.seed("users/kid/private/guardianship", {
      guardianUid: "parent",
      familyId: "fam1",
      method: "email_plus",
      grantedAtMillis: 1_000,
      endedAtMillis: 2_000,
      endedReason: "parent_removed_child",
    });

    // A live captain of that family who never consented: uniform deny, nothing written.
    const before = snapshotChild(db);
    expect(
      await rejectionOf(
        getParentalConsentStatusFlow(asFirestore(db), {
          actorId: "cap",
          familyId: "fam1",
          childUserId: "kid",
        })
      )
    ).toEqual(UNIFORM_DENY);
    expect(
      await rejectionOf(
        requestChildDataDeletionFlow(asFirestore(db), {
          actorId: "cap",
          familyId: "fam1",
          childUserId: "kid",
          clientMetadata: null,
        })
      )
    ).toEqual(UNIFORM_DENY);
    expect(snapshotChild(db)).toEqual(before);
    expect(db.store.get("users/kid")).not.toHaveProperty("pendingDeletionRequestedBy");

    // The recorded guardian — still a live creator of fam1 — gets through the guardian arm.
    const status = await getParentalConsentStatusFlow(asFirestore(db), {
      actorId: "parent",
      familyId: "fam1",
      childUserId: "kid",
    });
    expect(status.records.length).toBeGreaterThan(0);
    const result = await requestChildDataDeletionFlow(
      asFirestore(db),
      { actorId: "parent", familyId: "fam1", childUserId: "kid", clientMetadata: null },
      stubDeps([])
    );
    expect(result.success).toBe(true);
    expect(db.store.has("users/kid")).toBe(false);
  });

  it("FR-63(b): the marker requester resumes a partly-failed deletion though neither arm would admit them now", async () => {
    const db = new FakeFirestore();
    seedTwoFamilies(db);
    // "cap" (live captain, not the guardian) started a deletion while kid was a member;
    // it died after the marker + membership exit. The child is no longer a member, so
    // the live-manager arm no longer reaches it and cap is not the guardian.
    await expect(
      requestChildDataDeletionFlow(
        asFirestore(db),
        { actorId: "cap", familyId: "fam1", childUserId: "kid", clientMetadata: null },
        {
          clearSearchIndexes: async () => {
            throw new Error("injected: purge outage");
          },
        }
      )
    ).rejects.toThrow(/purge outage/);
    expect(db.store.get("users/kid")!.pendingDeletionRequestedBy).toBe("cap");
    expect(db.store.has("families/fam1/members/kid")).toBe(false);

    const retry = await requestChildDataDeletionFlow(
      asFirestore(db),
      { actorId: "cap", familyId: "fam1", childUserId: "kid", clientMetadata: null },
      stubDeps([])
    );
    expect(retry.success).toBe(true);
    expect(db.store.has("users/kid")).toBe(false);
  });
});
