/**
 * Child-status flows — COPPA F-5a (FR-2/FR-4/FR-5, FR-27, FR-29, FR-30).
 *
 * Db-parameterized so `fakeFirestore.ts` tests can pin the batch shapes, follow-ons and
 * consent rows exactly. The callable wiring (App Check, auth guards, clientMetadata
 * normalization) lives in `familyChildStatus.ts`. `applyChildProtectionsAfterFlagSet` is
 * shared with the post-confirmation follow-ups in `consentRequests.ts`.
 *
 * FR-4 write discipline: the flag set itself is ONE batched write
 * (`users/{uid}.isChildAccount` + `members/{uid}.isChild` + linkedPlatforms strip).
 * The follow-ons — search-index purge, out-of-family invite expiry, friend-edge removal,
 * GRANTED record — are deliberately NOT atomic with it; each is idempotent and the
 * F-5b `onUserProfileSearchIndexSync` exclusion is the purge backstop.
 */

import * as functions from "firebase-functions/v1";
import * as admin from "firebase-admin";
import type { ClientMetadata } from "./clientMetadata";
import { clearAllSearchIndexesForUser } from "./userSearchIndex";
import {
  expireOutOfFamilyPendingInvitesForChild,
  removeAllFriendEdgesForUser,
  searchIndexHintsForUser,
} from "./userResidueCleanup";
import {
  CHILD_CONSENT_EVENT_TYPES,
  CHILD_STATUS_MANAGER_ROLES,
  CONSENT_SCOPE_IDS,
  buildScopeVector,
  isChildAccountUserData,
  sanitizedChildLinkedPlatforms,
  validateSetChildStatusInput,
  type ChildStatusRejection,
  type ConsentScopeId,
  type ConsentScopeState,
} from "./childAccountCore";
import {
  writeChildConsentCorrected,
  writeChildRegistrationDeclared,
} from "./childConsent";
import { exitFamilyMembershipInOneWrite } from "./familyClosing";
import {
  createMemberFlagConsentRequest,
  resolveGuardianEmailByUid,
} from "./consentRequests";
import {
  sweepChildTripsAfterFlagSet,
  type ChildTripInvariantSweepResult,
} from "./childTripRosterInvariants";
import { stripLocationFromPlayerEvents } from "./locationPayloadAging";
import { familyMembershipLeaveUserUpdate } from "./wasEverInFamilyUserUpdates";
import {
  executeAccountDeletionForUser,
  type AccountDeletionDeps,
} from "./accountDeletion";
import { CHILD_DECLARED_AT_FIELD } from "./provisionalChildAccounts";
import { resolveConsentNoticeLanguage } from "./consentNoticeStrings";

type Firestore = admin.firestore.Firestore;

export interface ChildStatusFlowDeps {
  clearSearchIndexes: typeof clearAllSearchIndexesForUser;
}

const defaultDeps: ChildStatusFlowDeps = {
  clearSearchIndexes: clearAllSearchIndexesForUser,
};

function throwRejection(rejection: ChildStatusRejection): never {
  throw new functions.https.HttpsError(rejection.code, rejection.message, rejection.details);
}

/**
 * FR-62: parental rights are keyed to DURABLE GUARDIANSHIP, not live membership.
 * Ladder: (1) a live manager of the family authorizes (precedence) — but only over a
 * child who is CURRENTLY a member of that same family; a manager role is authority
 * over one's own roster, never over a uid from elsewhere; (2) otherwise, the actor
 * authorizes as the child's RECORDED guardian for this family — ended or not: the
 * guardian who consented retains §312.6 review/deletion after the child's removal,
 * self-leave, or family inactivation. A live manager whose child is no longer rostered
 * falls through to (2), so a manager who is ALSO the recorded guardian keeps rights.
 * A newer grant supersedes the record wholesale, so the single doc IS the "most recent
 * guardianship". The deny message matches the membership deny (FR-24: no oracle
 * distinguishing "no such family role", "not the recorded guardian", "a child of
 * another family" and "no such child").
 */
export async function authorizeParentalRights(
  db: Firestore,
  input: { actorId: string; familyId: string; childUserId: string }
): Promise<{ actorRole: string; viaGuardianship: boolean }> {
  const members = db.collection(`families/${input.familyId}/members`);
  const actorMemberDoc = await members.doc(input.actorId).get();
  if (actorMemberDoc.exists) {
    const role = actorMemberDoc.data()?.role;
    if (typeof role === "string" && CHILD_STATUS_MANAGER_ROLES.includes(role)) {
      if ((await members.doc(input.childUserId).get()).exists) {
        return { actorRole: role, viaGuardianship: false };
      }
      // Child not on this roster: fall through to the guardianship arm.
    } else {
      // A LIVE member with an insufficient role gets the actionable answer. It is
      // decided by the actor's own membership alone — the child is never read — so it
      // says nothing about the target; only the outside-every-arm deny stays uniform.
      throw new functions.https.HttpsError(
        "permission-denied",
        "Only Captains can manage child status"
      );
    }
  }

  const guardianship = await db
    .collection("users")
    .doc(input.childUserId)
    .collection("private")
    .doc("guardianship")
    .get();
  const data = guardianship.data();
  if (
    guardianship.exists &&
    data?.guardianUid === input.actorId &&
    data?.familyId === input.familyId
  ) {
    return { actorRole: "guardian", viaGuardianship: true };
  }
  throw new functions.https.HttpsError("permission-denied", "Not a family member");
}

async function loadManagerRole(
  db: Firestore,
  familyId: string,
  actorId: string
): Promise<string> {
  const actorMemberDoc = await db
    .collection(`families/${familyId}/members`)
    .doc(actorId)
    .get();
  if (!actorMemberDoc.exists) {
    throw new functions.https.HttpsError("permission-denied", "Not a family member");
  }
  const role = actorMemberDoc.data()?.role;
  return typeof role === "string" ? role : "unknown";
}

/**
 * FR-4 follow-ons, shared by `setFamilyMemberChildStatus` and the guardian's confirmation
 * of a join (`runPostConfirmationFollowUps` in `consentRequests.ts`; a member an adult
 * marks gets them once, at the mark). Runs AFTER the flag-set batch has committed.
 * Idempotent and retry-safe: the purge deletes only entries it owns, the invite expiry
 * skips already-expired rows, the edge removal finds nothing on a re-run, and the location
 * strip writes nothing once the places are gone.
 *
 * FR-69(a) rides here too: pending invites are only half the exposure a flag-set
 * creates — a trip the child is ALREADY playing with non-family participants is the other
 * half, and nothing used to re-check it. Placed after search, invites and friend edges
 * because it is the most expensive (it discovers the child's sessions) and the least urgent
 * of the four: search, invites and friend edges are standing surfaces, a live trip is
 * bounded by the drive. It propagates failure like its siblings — the FR-4 discipline is
 * that the callable retries the whole idempotent block.
 *
 * SRS L121 (1 B) comes last: the place on finds the player uploaded before the mark is
 * removed (`stripLocationFromPlayerEvents`; it cannot be undone). Last, so that it can
 * never stop one of the protections above: at a join confirmation the child has no earlier
 * finds and a failure of this block is only logged there. At a mark a failure propagates
 * like the others and the repeated call runs the step again.
 */
export async function applyChildProtectionsAfterFlagSet(
  db: Firestore,
  input: {
    childUserId: string;
    familyMemberIds: readonly string[];
    childUserData: Record<string, unknown>;
  },
  deps: ChildStatusFlowDeps = defaultDeps
): Promise<{
  removedFriendEdgeCount: number;
  expiredInviteCount: number;
  tripSweep: ChildTripInvariantSweepResult;
}> {
  const hints = await searchIndexHintsForUser(db, input.childUserId, input.childUserData);
  await deps.clearSearchIndexes(input.childUserId, hints);

  const expiredInviteCount = await expireOutOfFamilyPendingInvitesForChild(db, {
    childUserId: input.childUserId,
    familyMemberIds: input.familyMemberIds,
  });

  const removedFriendEdgeCount = await removeAllFriendEdgesForUser(db, input.childUserId);

  const tripSweep = await sweepChildTripsAfterFlagSet(db, input.childUserId);

  await stripLocationFromPlayerEvents(db, input.childUserId);

  return { removedFriendEdgeCount, expiredInviteCount, tripSweep };
}

export interface SetChildStatusResult {
  success: true;
  isChildAccount: boolean;
  removedFriendEdgeCount?: number;
}

/**
 * FR-2 / FR-4 / FR-5: manager sets or corrects an existing member's child status.
 */
export async function setFamilyMemberChildStatusFlow(
  db: Firestore,
  input: {
    actorId: string;
    familyId: string;
    targetUserId: string;
    isChild: unknown;
    correctionReason?: unknown;
    consentAcknowledged?: unknown;
    guardianAffirmed?: unknown;
    expectedAgeOutYearMonth?: unknown;
    /** F-21: required on isChild:true (validated before any write). */
    consentScopes?: unknown;
    consentTextVersion?: unknown;
    /** F-21 slice 6: the captain's app language for the guardian's notices (lenient: anything but es / fr is en). */
    noticeLanguage?: unknown;
    clientMetadata: ClientMetadata | null;
  },
  deps: ChildStatusFlowDeps = defaultDeps
): Promise<SetChildStatusResult> {
  const { actorId, familyId, targetUserId, clientMetadata } = input;

  const actorRole = await loadManagerRole(db, familyId, actorId);

  const targetMemberRef = db.collection(`families/${familyId}/members`).doc(targetUserId);
  const targetMemberDoc = await targetMemberRef.get();
  if (!targetMemberDoc.exists) {
    throw new functions.https.HttpsError("not-found", "Member not found");
  }
  const targetRole = targetMemberDoc.data()?.role;

  const decision = validateSetChildStatusInput({
    actorRole,
    actorUserId: actorId,
    targetUserId,
    targetRole: typeof targetRole === "string" ? targetRole : undefined,
    isChild: input.isChild,
    correctionReason: input.correctionReason,
    consentAcknowledged: input.consentAcknowledged,
    guardianAffirmed: input.guardianAffirmed,
    expectedAgeOutYearMonth: input.expectedAgeOutYearMonth,
    consentScopes: input.consentScopes,
    consentTextVersion: input.consentTextVersion,
    nowYear: new Date().getUTCFullYear(),
  });
  if (decision.kind === "reject") {
    throwRejection(decision);
  }

  const targetUserRef = db.collection("users").doc(targetUserId);
  const targetUserDoc = await targetUserRef.get();
  if (!targetUserDoc.exists) {
    throw new functions.https.HttpsError("not-found", "User not found");
  }
  const targetUserData = targetUserDoc.data() ?? {};

  if (decision.kind === "set") {
    // Owner ruling 2026-08-28: manager_set no longer grants consent inline (the bypass
    // the FR-64 reconcile flags). The guardian's email is resolved BEFORE any mutation
    // so a mail-less captain is refused with nothing half-done — same order as the
    // approve path — and the consent record arrives only through the email_plus
    // confirmation. The PROTECTIONS still apply immediately below: flagging is
    // protective and must not wait on a mail round-trip.
    const guardianEmail = await resolveGuardianEmailByUid(db, actorId);
    if (!guardianEmail) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Add an email address to your account to confirm consent"
      );
    }

    // FR-4: one batched write — authoritative flag + member projection + FR-35(b) strip.
    const userUpdate: Record<string, unknown> = { isChildAccount: true };
    const linkedPlatforms = sanitizedChildLinkedPlatforms(targetUserData.linkedPlatforms);
    if (linkedPlatforms && linkedPlatforms.changed) {
      userUpdate.linkedPlatforms = linkedPlatforms.sanitized;
    }

    const batch = db.batch();
    batch.update(targetUserRef, userUpdate);
    batch.update(targetMemberRef, {
      isChild: true,
      // The client's awaiting badge reads this projection; the confirmation
      // transaction (or the expiry removal) clears it.
      consentPending: true,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    await batch.commit();

    // Non-atomic follow-ons (idempotent; syncer exclusion is the backstop — FR-4).
    const membersSnapshot = await db.collection(`families/${familyId}/members`).get();
    const familyMemberIds = membersSnapshot.docs.map((doc) => doc.id);
    const cleanup = await applyChildProtectionsAfterFlagSet(
      db,
      { childUserId: targetUserId, familyMemberIds, childUserData: targetUserData },
      deps
    );

    // Blank when the member has no name: the notices then say "your family's player" in
    // their own language (consentNoticeStrings `fallback`).
    const targetUserName =
      typeof targetUserData.userName === "string" ? targetUserData.userName : "";
    await createMemberFlagConsentRequest(db, {
      familyId,
      childUserId: targetUserId,
      guardianUid: actorId,
      guardianRole: actorRole,
      guardianEmail,
      childUserName: targetUserName,
      expectedAgeOutYearMonth: decision.expectedAgeOutYearMonth,
      scopeVector: buildScopeVector(decision.consentScopes),
      consentTextVersion: decision.consentTextVersion,
      noticeLanguage: resolveConsentNoticeLanguage(input.noticeLanguage),
    });

    return {
      success: true,
      isChildAccount: true,
      removedFriendEdgeCount: cleanup.removedFriendEdgeCount,
    };
  }

  // Correction (FR-5): clear both fields; search indexes rebuild via the normal
  // profile-sync triggers reacting to the users/{uid} write.
  const batch = db.batch();
  batch.update(targetUserRef, { isChildAccount: false });
  batch.update(targetMemberRef, {
    isChild: false,
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  await batch.commit();

  await writeChildConsentCorrected(db, {
    familyId,
    childUserId: targetUserId,
    actorId,
    actorRole,
    method: "manager_correction",
    reason: decision.correctionReason,
    clientMetadata,
  });

  return { success: true, isChildAccount: false };
}

export interface DeclareChildRegistrationResult {
  success: true;
  isChildAccount: true;
  alreadyDeclared: boolean;
}

/**
 * FR-27 server half: self-declaration in the protective direction ONLY. Sets
 * `isChildAccount = true`; there is no payload that can clear it (clearing requires a
 * parent — FR-26). Uses set-merge so it is safe to call BEFORE any profile write exists,
 * which is exactly how the age gate sequences registration. Idempotent: a repeat call
 * returns without writing a duplicate DECLARED record.
 *
 * FR-60(c): the same write stamps `childDeclaredAt` — a SERVER timestamp that opens the
 * redemption window. Under the local-first model this call happens at share-code entry, so
 * the stamp is the moment consent-seeking began, and it is what the FR-77 backstop sweep
 * ages out. It is deliberately not `createdAt`: that field is client-supplied from the
 * local `AppUser`, which can predate the code entry by months.
 */
export async function declareChildRegistrationFlow(
  db: Firestore,
  input: {
    userId: string;
    clientMetadata: ClientMetadata | null;
    /**
     * AGEOUT FR-110(c): the F-14b device marker, transmitted at declaration so a
     * later-approved child carries it without re-asking. Server-validated shape;
     * stamped onto `users/{uid}` (server-controlled key, rules guard) and onto the
     * DECLARED audit row. Optional at this seam — a pre-F-14b install has none and
     * FR-24 forbids stranding them here — but the FR-59 consent record REQUIRES it,
     * so a marker-less declaration surfaces at the confirmation step (pre-release:
     * dev testers reinstall, which re-runs the gate and recaptures it).
     */
    ageOutYearMonth?: number;
  }
): Promise<DeclareChildRegistrationResult> {
  const userRef = db.collection("users").doc(input.userId);
  const userDoc = await userRef.get();

  if (isChildAccountUserData(userDoc.data())) {
    // Idempotent re-declare: adopt a marker the first declaration lacked, never
    // overwrite one it had (protective: first capture wins).
    if (
      typeof input.ageOutYearMonth === "number" &&
      typeof userDoc.data()?.ageOutYearMonth !== "number"
    ) {
      await userRef.set({ ageOutYearMonth: input.ageOutYearMonth }, { merge: true });
    }
    return { success: true, isChildAccount: true, alreadyDeclared: true };
  }

  const declaration: Record<string, unknown> = {
    isChildAccount: true,
    [CHILD_DECLARED_AT_FIELD]: admin.firestore.FieldValue.serverTimestamp(),
  };
  if (typeof input.ageOutYearMonth === "number") {
    declaration.ageOutYearMonth = input.ageOutYearMonth;
  }
  await userRef.set(declaration, { merge: true });

  // SRS L121 (2 B): a declaration is made before any parent has agreed, and this row is
  // kept without limit, so the phone's device details are not stored on it. The phone still
  // sends them (project rule for cloud calls); they are dropped here.
  await writeChildRegistrationDeclared(db, {
    childUserId: input.userId,
    ageOutYearMonth: input.ageOutYearMonth,
    clientMetadata: null,
  });

  return { success: true, isChildAccount: true, alreadyDeclared: false };
}

export interface RequestChildDataDeletionResult {
  success: true;
  removedFriendEdgeCount: number;
}

/**
 * FR-30: manager-gated remove-and-delete for a flagged child. Removes the membership
 * first (REVOKED `parent_requested_deletion`), then runs the shared account-deletion
 * machinery — which now includes de-identification of shared gameplay residue and
 * active-trip ending via `deidentifyUserResidue` — against the child uid with the
 * parent as audit actor. The caller (wiring layer) deletes the Firebase Auth user last.
 */
export async function requestChildDataDeletionFlow(
  db: Firestore,
  input: {
    actorId: string;
    familyId: string;
    childUserId: string;
    clientMetadata: ClientMetadata | null;
    /** FR-78(a): resolved RevenueCat secret key, or null/omitted when unconfigured. */
    revenueCatApiKey?: string | null;
  },
  deps?: AccountDeletionDeps
): Promise<RequestChildDataDeletionResult> {
  const { actorId, familyId, childUserId, clientMetadata } = input;

  if (actorId === childUserId) {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "Use account deletion to delete your own account"
    );
  }

  // FR-62: live managers and the recorded guardian both authorize — the parent who
  // consented keeps the deletion right after the child leaves the family.
  // FR-63(b): a standing deletion-intent marker ALSO authorizes its own requester —
  // a partial failure may have already ended membership and mangled context, and the
  // marker (server-written, client-unwritable per rules) is the durable proof this
  // exact parent already lawfully asked.
  const existingMarker = (
    await db.collection("users").doc(childUserId).get()
  ).data()?.pendingDeletionRequestedBy;
  let actorRole: string;
  if (existingMarker === actorId) {
    actorRole = "guardian";
  } else {
    actorRole = (
      await authorizeParentalRights(db, { actorId, familyId, childUserId })
    ).actorRole;
  }

  // A LIVE member gets the creator guard; an already-removed child has no member doc
  // and no membership to exit — the batch below no-ops its delete and the deletion
  // machinery runs the same either way (FR-62: rights survive removal).
  const childMemberRef = db.collection(`families/${familyId}/members`).doc(childUserId);
  const childMemberDoc = await childMemberRef.get();
  if (childMemberDoc.exists && childMemberDoc.data()?.role === "creator") {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "The family creator cannot be deleted this way"
    );
  }

  const childUserRef = db.collection("users").doc(childUserId);
  const childUserDoc = await childUserRef.get();
  if (!isChildAccountUserData(childUserDoc.data())) {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "This member is not marked as a child"
    );
  }

  // FR-63(b): the deletion-intent marker lands BEFORE membership exit. If anything
  // below dies, the marker survives on the user doc (deletion removes the whole doc,
  // so success cleans it inherently) and a retry authorizes off it and resumes.
  const memberExistedAtEntry = childMemberDoc.exists;
  await childUserRef.update({
    pendingDeletionRequestedBy: actorId,
    pendingDeletionRequestedAtMillis: Date.now(),
  });

  // Membership exit next, with the FR-30 reason. The deletion machinery below then
  // sees no remaining membership and cannot double-write a generic exit record.
  //
  // Exactly one REVOKED per membership end: only the pass that actually ends a live
  // membership writes it, and since the owner order (2026-12-05, L27 (b)) it lands in the
  // SAME write as the member-row delete and the leave update. A stop can no longer leave the
  // membership ended without its row; a retry (member already gone) and an ex-member
  // deletion (their removal wrote its own row) both skip.
  if (memberExistedAtEntry) {
    await exitFamilyMembershipInOneWrite(db, {
      familyId,
      memberId: childUserId,
      requireMemberRow: true,
      plan: ({ userData }) => ({
        leaveUpdate: familyMembershipLeaveUserUpdate({
          isRetiredGeneral: userData?.isRetiredGeneral === true,
          isChild: true,
        }),
        consentEnd: {
          familyId,
          childUserId,
          actorId,
          actorRole,
          method: "request_child_data_deletion",
          reason: "parent_requested_deletion",
          clientMetadata,
        },
      }),
    });
  } else {
    const batch = db.batch();
    batch.delete(childMemberRef);
    batch.update(
      childUserRef,
      familyMembershipLeaveUserUpdate({
        isRetiredGeneral: childUserDoc.data()?.isRetiredGeneral === true,
        isChild: true,
      })
    );
    await batch.commit();
  }

  const deletion = await executeAccountDeletionForUser(
    db,
    {
      userId: childUserId,
      actorId,
      clientMetadata,
      revenueCatApiKey: input.revenueCatApiKey ?? null,
    },
    deps
  );

  return { success: true, removedFriendEdgeCount: deletion.removedFriendEdgeCount };
}

export interface ParentalConsentStatusRecord {
  eventType: string;
  createdAtMillis: number | null;
  familyId?: string;
  actorRole?: string;
  method?: string;
  reason?: string;
  consentTextVersion?: string;
  affirmationVersion?: string;
  guardianAffirmed?: boolean;
  expectedAgeOutYearMonth?: number;
}

/**
 * F-21 (FR-103): where the child's scope record stands for the requested family.
 * `live` — the guardianship is not ended, its familyId equals the child's
 * activeFamilyId and the requested family, and the member is not consentPending;
 * `pending` — the child's member doc in the requested family is consentPending (the
 * member_flag window; it wins over an unended guardianship left by a correction to
 * adult followed by a re-flag); `ended` — a guardianship exists but is ended, for
 * another family, or the child's activeFamilyId has moved on; `none` — no
 * guardianship doc.
 */
export type ParentalConsentScopeStatus = "live" | "pending" | "ended" | "none";

export type ParentalConsentCurrentScopes = Partial<
  Record<ConsentScopeId, { state: ConsentScopeState; practiceVersion: number }>
>;

export interface ParentalConsentStatusResult {
  isChildAccount: true;
  records: ParentalConsentStatusRecord[];
  scopeStatus: ParentalConsentScopeStatus;
  /** Present only when `scopeStatus` is `live`. */
  currentScopes?: ParentalConsentCurrentScopes;
}

const SCOPE_STATES: readonly string[] = ["granted", "declined", "unavailable"];

/**
 * The stored vector, curated: catalog ids only, each with a known state and a numeric
 * practiceVersion. Anything else is dropped rather than echoed to the client.
 */
function curatedCurrentScopes(consentScopes: unknown): ParentalConsentCurrentScopes {
  const result: ParentalConsentCurrentScopes = {};
  if (typeof consentScopes !== "object" || consentScopes === null) return result;
  const vector = consentScopes as Record<string, unknown>;
  for (const id of CONSENT_SCOPE_IDS) {
    const entry = vector[id];
    if (typeof entry !== "object" || entry === null) continue;
    const { state, practiceVersion } = entry as Record<string, unknown>;
    if (typeof state !== "string" || !SCOPE_STATES.includes(state)) continue;
    if (typeof practiceVersion !== "number") continue;
    result[id] = { state: state as ConsentScopeState, practiceVersion };
  }
  return result;
}

function millisFromTimestampLike(value: unknown): number | null {
  if (
    value &&
    typeof value === "object" &&
    typeof (value as { toMillis?: unknown }).toMillis === "function"
  ) {
    return (value as { toMillis: () => number }).toMillis();
  }
  return null;
}

/**
 * FR-29 (SHOULD): manager-gated read of the child's consent history. `audit_logs`
 * stays fully client-inaccessible; this server-side read returns only the curated,
 * uid-free consent fields. Query is equality-only (subjectType + subjectId — served by
 * merged single-field indexes, no composite needed); event-type filtering and ordering
 * happen in memory because a single child has a handful of lifecycle rows.
 * F-21: also returns `scopeStatus`, and `currentScopes` only when it is `live`.
 */
export async function getParentalConsentStatusFlow(
  db: Firestore,
  input: { actorId: string; familyId: string; childUserId: string }
): Promise<ParentalConsentStatusResult> {
  const { actorId, familyId, childUserId } = input;

  // FR-62: live managers and the recorded guardian both authorize — review survives
  // the child's removal, and a removed child has no member doc to demand.
  await authorizeParentalRights(db, { actorId, familyId, childUserId });

  const childUserDoc = await db.collection("users").doc(childUserId).get();
  const childUserData = childUserDoc.data();
  if (!isChildAccountUserData(childUserData)) {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "This member is not marked as a child"
    );
  }

  const [guardianshipDoc, childMemberDoc] = await Promise.all([
    db.collection("users").doc(childUserId).collection("private").doc("guardianship").get(),
    db.collection(`families/${familyId}/members`).doc(childUserId).get(),
  ]);
  const guardianship = guardianshipDoc.exists ? guardianshipDoc.data() : undefined;
  let scopeStatus: ParentalConsentScopeStatus;
  if (childMemberDoc.data()?.consentPending === true) {
    scopeStatus = "pending";
  } else if (guardianship === undefined) {
    scopeStatus = "none";
  } else if (
    guardianship.endedAtMillis === undefined &&
    guardianship.familyId === familyId &&
    childUserData?.activeFamilyId === familyId
  ) {
    scopeStatus = "live";
  } else {
    scopeStatus = "ended";
  }

  const auditSnap = await db
    .collection("audit_logs")
    .where("subjectType", "==", "user")
    .where("subjectId", "==", childUserId)
    .get();

  const records: ParentalConsentStatusRecord[] = auditSnap.docs
    .map((doc) => doc.data())
    .filter((data) => CHILD_CONSENT_EVENT_TYPES.includes(String(data.eventType)))
    .map((data) => {
      const metadata = (data.metadata ?? {}) as Record<string, unknown>;
      const record: ParentalConsentStatusRecord = {
        eventType: String(data.eventType),
        createdAtMillis: millisFromTimestampLike(data.createdAt),
      };
      if (typeof metadata.familyId === "string") record.familyId = metadata.familyId;
      if (typeof metadata.actorRole === "string") record.actorRole = metadata.actorRole;
      if (typeof metadata.method === "string") record.method = metadata.method;
      if (typeof metadata.reason === "string") record.reason = metadata.reason;
      if (typeof metadata.consentTextVersion === "string") {
        record.consentTextVersion = metadata.consentTextVersion;
      }
      if (typeof metadata.affirmationVersion === "string") {
        record.affirmationVersion = metadata.affirmationVersion;
      }
      if (typeof metadata.guardianAffirmed === "boolean") {
        record.guardianAffirmed = metadata.guardianAffirmed;
      }
      if (typeof metadata.expectedAgeOutYearMonth === "number") {
        record.expectedAgeOutYearMonth = metadata.expectedAgeOutYearMonth;
      }
      return record;
    })
    .sort((a, b) => (a.createdAtMillis ?? 0) - (b.createdAtMillis ?? 0));

  if (scopeStatus === "live") {
    return {
      isChildAccount: true,
      records,
      scopeStatus,
      currentScopes: curatedCurrentScopes(guardianship?.consentScopes),
    };
  }
  return { isChildAccount: true, records, scopeStatus };
}
