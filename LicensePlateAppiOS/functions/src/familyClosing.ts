/**
 * Closing a family, and ending one member's membership, in the owner's order
 * (owner 2026-12-05, SRS L27 (b)): "mark family as closed, remove consents, close/remove
 * family, unmark if needed. Delete user stuff" — the user's own data comes after this file's
 * work, in `executeAccountDeletionForUser`.
 *
 *  (0) MARK: `families/{id}.closing` = { startedAtMillis, reason, method, actorId, actorRole,
 *      creatorId }, in a transaction. The status stays "active", so every retry path resolves
 *      the same way (deleteAccount -> inactivate_family, inactivateFamily passes its check,
 *      onAuthUserDeleted's query still finds the family). An existing mark is kept and its
 *      time is not restarted.
 *  (1) REMOVE EACH CHILD'S CONSENT: one transaction per child holds the member-row delete,
 *      the child's leave update (activeFamilyId deleted) and the consent end
 *      (`writeChildMembershipRevocation`: record end, push-token delete, REVOKED row). It
 *      all lands or none of it lands. A gone member row means another runner finished that
 *      child: nothing is written.
 *  (2+3) CLOSE AND UNMARK: one transaction that requires the mark and status "active":
 *      status "inactive", every remaining member row deleted with its leave update, the mark
 *      deleted, and AUDIT_FAMILY_INACTIVATED, so no row says "closed" before it is true. A
 *      child found here (joined during step 1) gets its full consent end in this same write.
 *
 * Audit rows carry the MARK's actorId, actorRole, method and reason (C9): when one path
 * finishes a mark another path started, the rows say who asked first and why. The close
 * SHAPE (clear the name and creator id, or retire join requests) is the finishing path's own,
 * as today; a finisher with no path of its own uses `closeShapeForMethod(mark.method)`.
 *
 * Exported step by step so a later finisher (the nightly job) can call each step with the
 * fields of a mark it finds.
 */

import * as functions from "firebase-functions/v1";
import * as admin from "firebase-admin";
import { hasPendingDeletionMarker } from "./accountDeletionCore";
import { stageAuditLog, type AuditLogData } from "./audit";
import { auditValueHash } from "./auditRedaction";
import type { ClientMetadata } from "./clientMetadata";
import {
  prepareChildMembershipRevocation,
  writeChildMembershipRevocation,
  type ChildMembershipRevocationInput,
} from "./childConsent";
import { sweepLiveTripsAfterFamilyMembershipExit } from "./childTripRosterInvariants";
import {
  JOIN_REQUEST_PENDING_STATUS,
  JOIN_REQUEST_SUPERSEDED_STATUS,
  PENDING_FAMILY_REQUEST_FIELD,
} from "./familyJoinRequestIntegrity";
import { pendingRequestIdentityRemoval } from "./pendingJoinRequestExpiry";
import { familyMembershipLeaveUserUpdate } from "./wasEverInFamilyUserUpdates";

type Firestore = admin.firestore.Firestore;
type Transaction = admin.firestore.Transaction;
type Data = admin.firestore.DocumentData;

/** The family-document map field that marks a close in progress. Server-written only. */
export const FAMILY_CLOSING_FIELD = "closing";

export const FAMILY_CLOSING_METHODS = [
  "inactivate_family",
  "delete_account",
  "auth_user_deleted",
] as const;
export type FamilyClosingMethod = (typeof FAMILY_CLOSING_METHODS)[number];

export interface FamilyClosingMark {
  startedAtMillis: number;
  /** The AUDIT_FAMILY_INACTIVATED reason (creator_inactivated, creator_account_deleted, creator_deleted). */
  reason: string;
  method: FamilyClosingMethod;
  actorId: string;
  actorRole: string;
  creatorId: string;
}

export type FamilyClosingRequest = Omit<FamilyClosingMark, "startedAtMillis">;

/** A well-formed mark, or null. Anything else in the field is treated as no mark. */
export function familyClosingMarkFromData(data: Data | undefined): FamilyClosingMark | null {
  const raw = data?.[FAMILY_CLOSING_FIELD];
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null;
  const mark = raw as Record<string, unknown>;
  if (
    typeof mark.startedAtMillis !== "number" ||
    typeof mark.reason !== "string" ||
    typeof mark.method !== "string" ||
    !(FAMILY_CLOSING_METHODS as readonly string[]).includes(mark.method) ||
    typeof mark.actorId !== "string" ||
    typeof mark.actorRole !== "string" ||
    typeof mark.creatorId !== "string"
  ) {
    return null;
  }
  return {
    startedAtMillis: mark.startedAtMillis,
    reason: mark.reason,
    method: mark.method as FamilyClosingMethod,
    actorId: mark.actorId,
    actorRole: mark.actorRole,
    creatorId: mark.creatorId,
  };
}

/** The REVOKED reason each close method has always written for a child. */
export function revocationReasonForClosing(
  mark: FamilyClosingMark,
  childUserId: string
): string {
  switch (mark.method) {
    case "inactivate_family":
      return "family_inactivated";
    case "auth_user_deleted":
      return "auth_user_deleted";
    case "delete_account":
      return childUserId === mark.creatorId ? "member_account_deleted" : "creator_account_deleted";
  }
}

export interface FamilyCloseShape {
  /** The deletion paths: a closed family keeps no name and no creator id (FR-50). */
  clearIdentity: boolean;
  /** inactivateFamily only (FR-88): undecided join requests are retired in the close. */
  retireJoinRequests: boolean;
}

/** What each path's close has always written beside the status. */
export function closeShapeForMethod(method: FamilyClosingMethod): FamilyCloseShape {
  return method === "inactivate_family"
    ? { clearIdentity: false, retireJoinRequests: true }
    : { clearIdentity: true, retireJoinRequests: false };
}

function consentEndForClosing(
  familyId: string,
  childUserId: string,
  mark: FamilyClosingMark,
  clientMetadata: ClientMetadata | null
): ChildMembershipRevocationInput {
  return {
    familyId,
    childUserId,
    actorId: mark.actorId,
    actorRole: mark.actorRole,
    method: mark.method,
    reason: revocationReasonForClosing(mark, childUserId),
    clientMetadata,
  };
}

/**
 * A mark is proven by server facts only: the family's creator id is the mark's, and that
 * person's member row (server-written only) says "creator". A family document a changed app
 * created can carry a `closing` field, but never a member row.
 */
export async function closingMarkIsProven(
  transaction: Transaction,
  familyRef: admin.firestore.DocumentReference,
  familyData: Data | undefined,
  mark: FamilyClosingMark
): Promise<boolean> {
  if (familyData?.creatorId !== mark.creatorId) return false;
  const creatorRow = await transaction.get(familyRef.collection("members").doc(mark.creatorId));
  return creatorRow.exists && creatorRow.data()?.role === "creator";
}

/**
 * Step (0). Returns the mark in force (a new one, or the one already there), or null when the
 * family is missing or no longer active (nothing to close). An existing mark is kept only when
 * it is proven (`closingMarkIsProven`); an unproven one is replaced by the caller's own, so
 * the audit rows never carry an actor id or reason a client wrote.
 */
export async function markFamilyClosing(
  db: Firestore,
  familyId: string,
  request: FamilyClosingRequest,
  nowMillis: number = Date.now()
): Promise<FamilyClosingMark | null> {
  const familyRef = db.collection("families").doc(familyId);
  return db.runTransaction(async (transaction) => {
    const family = await transaction.get(familyRef);
    if (!family.exists || family.data()?.status !== "active") return null;
    const existing = familyClosingMarkFromData(family.data());
    if (existing && (await closingMarkIsProven(transaction, familyRef, family.data(), existing))) {
      return existing;
    }
    const mark: FamilyClosingMark = { ...request, startedAtMillis: nowMillis };
    transaction.update(familyRef, { [FAMILY_CLOSING_FIELD]: mark });
    return mark;
  });
}

export interface MembershipExitFacts {
  /** The member row read inside the transaction, or null when it is gone. */
  memberData: Data | null;
  /** `users/{memberId}` read inside the transaction, or null when it is gone. */
  userData: Data | null;
}

export interface MembershipExitPlan {
  /** Applied to `users/{memberId}` only when that document exists. */
  leaveUpdate: Record<string, unknown> | null;
  /** The child's consent end, staged in the same write. */
  consentEnd: ChildMembershipRevocationInput | null;
  /** Rows that describe this exit, staged in the same write. */
  auditRows?: AuditLogData[];
  /** Any other write of the same exit (for example the lapsed request's delete). */
  extraWrites?: (transaction: Transaction) => void;
}

/**
 * One membership exit as ONE write (C3): a transaction that reads the member row, the user
 * document and (through the consent end) the guardianship record, then deletes the member
 * row and stages the plan. With `requireMemberRow`, a gone member row writes nothing: that
 * exit already happened. `guard` adds the caller's own proof (read first). A plan of null
 * writes nothing. A failed read or commit leaves everything as it was.
 */
export async function exitFamilyMembershipInOneWrite(
  db: Firestore,
  input: {
    familyId: string;
    memberId: string;
    requireMemberRow: boolean;
    guard?: (transaction: Transaction) => Promise<boolean>;
    plan: (facts: MembershipExitFacts) => MembershipExitPlan | null;
  }
): Promise<{ written: boolean; memberData: Data | null }> {
  const memberRef = db
    .collection("families")
    .doc(input.familyId)
    .collection("members")
    .doc(input.memberId);
  const userRef = db.collection("users").doc(input.memberId);

  return db.runTransaction(async (transaction) => {
    if (input.guard && !(await input.guard(transaction))) {
      return { written: false, memberData: null };
    }
    const member = await transaction.get(memberRef);
    const user = await transaction.get(userRef);
    const memberData = member.exists ? member.data() ?? {} : null;
    if (input.requireMemberRow && memberData === null) {
      return { written: false, memberData: null };
    }
    const userData = user.exists ? user.data() ?? {} : null;
    const plan = input.plan({ memberData, userData });
    if (plan === null) {
      return { written: false, memberData };
    }

    // Last read (the guardianship record), then the consent-end writes.
    if (plan.consentEnd) {
      await writeChildMembershipRevocation(db, transaction, plan.consentEnd);
    }
    transaction.delete(memberRef);
    if (plan.leaveUpdate && userData !== null) {
      transaction.update(userRef, plan.leaveUpdate);
    }
    plan.extraWrites?.(transaction);
    for (const row of plan.auditRows ?? []) {
      stageAuditLog(db, transaction, row);
    }
    return { written: true, memberData };
  });
}

async function sweepAfterExit(
  db: Firestore,
  familyId: string,
  exitingUserId: string
): Promise<void> {
  // COPPA FR-69(b), non-fatal as before: the membership decision has committed.
  try {
    await sweepLiveTripsAfterFamilyMembershipExit(db, exitingUserId);
  } catch (error) {
    functions.logger.error("FR-69(b): live-trip roster sweep after family close failed", {
      familyId,
      exitingUserId,
      error,
    });
  }
}

/**
 * Step (1). Ends every child member of a marked family, one write per child. With
 * `sweepLiveTrips` (inactivateFamily and its finisher, C1) each child's live-trip sweep runs
 * right after that child's own write: CHILDREN FIRST, so the adults' sweeps after the close
 * find nothing to do. Returns the children this run ended.
 */
export async function endChildMembersOfClosingFamily(
  db: Firestore,
  familyId: string,
  mark: FamilyClosingMark,
  options: { clientMetadata: ClientMetadata | null; sweepLiveTrips: boolean }
): Promise<string[]> {
  const members = await db.collection("families").doc(familyId).collection("members").get();
  const endedChildIds: string[] = [];
  for (const member of members.docs) {
    if (member.data()?.isChild !== true) continue;
    const childUserId = member.id;
    const { written } = await exitFamilyMembershipInOneWrite(db, {
      familyId,
      memberId: childUserId,
      requireMemberRow: true,
      // No longer a child by the time of the write: the close handles this member.
      plan: ({ memberData, userData }) =>
        memberData?.isChild !== true
          ? null
          : {
              leaveUpdate: familyMembershipLeaveUserUpdate({
                isRetiredGeneral: !!userData?.isRetiredGeneral,
                isChild: true,
              }),
              consentEnd: consentEndForClosing(
                familyId,
                childUserId,
                mark,
                options.clientMetadata
              ),
            },
    });
    if (!written) continue;
    endedChildIds.push(childUserId);
    if (options.sweepLiveTrips) {
      await sweepAfterExit(db, familyId, childUserId);
    }
  }
  return endedChildIds;
}

export interface FamilyCloseResult {
  /** True only for the run whose write closed the family. */
  closed: boolean;
  mark: FamilyClosingMark | null;
  /** Members that were not children, read in the close write (for the sweep after it). */
  adultMemberIds: string[];
  /** Children found by the close write itself (joined during step 1), ended in it. */
  lateChildIds: string[];
}

const NOT_CLOSED: FamilyCloseResult = {
  closed: false,
  mark: null,
  adultMemberIds: [],
  lateChildIds: [],
};

/**
 * Steps (2) and (3), one transaction. Writes nothing unless the family is "active" AND
 * carries a mark, so under two runners exactly one AUDIT_FAMILY_INACTIVATED row lands.
 */
export async function closeMarkedFamily(
  db: Firestore,
  familyId: string,
  options: { shape: FamilyCloseShape; clientMetadata: ClientMetadata | null }
): Promise<FamilyCloseResult> {
  const familyRef = db.collection("families").doc(familyId);
  const userRef = (uid: string) => db.collection("users").doc(uid);
  const fieldDelete = () => admin.firestore.FieldValue.delete();

  return db.runTransaction(async (transaction) => {
    // ---- Reads (all of them first: a transaction reads before it writes)
    const family = await transaction.get(familyRef);
    const familyData = family.data();
    const mark = familyClosingMarkFromData(familyData);
    if (!family.exists || familyData?.status !== "active" || mark === null) {
      return NOT_CLOSED;
    }

    const members = await transaction.get(familyRef.collection("members"));
    const memberUserData = new Map<string, Data | null>();
    for (const member of members.docs) {
      const user = await transaction.get(userRef(member.id));
      memberUserData.set(member.id, user.exists ? user.data() ?? {} : null);
    }

    // FR-88: a family that stops existing stops deciding. Undecided join requests used to be
    // simply ORPHANED by inactivateFamily — the row survived in a subcollection nobody would
    // ever open again, and the requester (a child, in the case that matters) kept the
    // "waiting for your family's approval" state with no captain left to end it. So the rows
    // go terminal and every requester's server stamp goes with them, in this write.
    //
    // `expired`, not `declined`: no consent decision was ever made, and F-44 already uses
    // exactly this status for a row retired without one. Deliberately no FR-60(c) account
    // cleanup — with no live row left, the FR-77 backstop sweep can now reach a
    // never-consented account on its own schedule, which is the path that exists for it.
    //
    // Resolved together with the members so the two fold into ONE write per user doc. A
    // commit carrying two writes for the same document is rejected outright, and both
    // collisions are reachable on legacy data: F-44 duplicate rows for one uid, and a row
    // left live beside a membership that was granted on its sibling.
    const requests = options.shape.retireJoinRequests
      ? await transaction.get(
          familyRef.collection("pending").where("status", "==", JOIN_REQUEST_PENDING_STATUS)
        )
      : null;
    const requesterIds = new Set<string>();
    for (const request of requests?.docs ?? []) {
      const requesterId = request.data()?.userId;
      if (typeof requesterId === "string" && requesterId.length > 0) {
        requesterIds.add(requesterId);
      }
    }
    // A requester who never became a member: `update` on a missing doc fails the whole
    // write, so the existence check is not optional.
    const outsideRequesterExists = new Map<string, boolean>();
    for (const requesterId of requesterIds) {
      if (memberUserData.has(requesterId)) continue;
      outsideRequesterExists.set(requesterId, (await transaction.get(userRef(requesterId))).exists);
    }

    // A child still a member here joined during step 1: its full consent end goes in this
    // write, so no child is ever closed out without it.
    const lateChildIds: string[] = [];
    const stageLateChildEnds: Array<() => void> = [];
    for (const member of members.docs) {
      if (member.data()?.isChild !== true) continue;
      lateChildIds.push(member.id);
      stageLateChildEnds.push(
        await prepareChildMembershipRevocation(
          db,
          transaction,
          consentEndForClosing(familyId, member.id, mark, options.clientMetadata)
        )
      );
    }

    // ---- Writes
    const familyUpdate: Record<string, unknown> = {
      status: "inactive",
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      [FAMILY_CLOSING_FIELD]: fieldDelete(),
    };
    if (options.shape.clearIdentity) {
      // A closed family keeps no name and no creator id (owner 2026-12-04, FR-50). The
      // audit row below hashes the name from the read.
      familyUpdate.name = fieldDelete();
      familyUpdate.creatorId = fieldDelete();
    }
    transaction.update(familyRef, familyUpdate);

    for (const request of requests?.docs ?? []) {
      transaction.update(request.ref, {
        status: JOIN_REQUEST_SUPERSEDED_STATUS,
        resolvedAt: admin.firestore.FieldValue.serverTimestamp(),
        ...pendingRequestIdentityRemoval(),
      });
    }

    for (const member of members.docs) {
      transaction.delete(member.ref);
      const userData = memberUserData.get(member.id);
      // No user doc to write to at all, membership or otherwise.
      if (!userData) continue;
      // A creator's own account deletion: the creator's users/{uid} gets the leave update
      // (M6) only while it carries a deletion mark (deleteAccount writes one first). Every
      // write to users/{uid} runs the friend-search trigger; on a marked document it only
      // deletes rows (P1). The 36-month sweep deletes an adult WITHOUT a mark, so there the
      // write is skipped, as before L27 (b): a late trigger run could otherwise write the
      // adult's friend-search rows again after the deletion cleared them. The pipeline
      // deletes that document later anyway (pc03).
      if (
        mark.method === "delete_account" &&
        member.id === mark.creatorId &&
        !hasPendingDeletionMarker(userData)
      ) {
        continue;
      }
      const leaveUpdate = familyMembershipLeaveUserUpdate({
        isRetiredGeneral: !!userData.isRetiredGeneral,
        isChild: member.data()?.isChild === true || userData.isChildAccount === true,
      });
      if (requesterIds.has(member.id)) {
        leaveUpdate[PENDING_FAMILY_REQUEST_FIELD] = fieldDelete();
      }
      transaction.update(userRef(member.id), leaveUpdate);
    }
    for (const [requesterId, exists] of outsideRequesterExists) {
      if (exists) {
        transaction.update(userRef(requesterId), {
          [PENDING_FAMILY_REQUEST_FIELD]: fieldDelete(),
        });
      }
    }

    for (const stage of stageLateChildEnds) stage();

    stageAuditLog(db, transaction, {
      eventType: "AUDIT_FAMILY_INACTIVATED",
      actorId: mark.actorId,
      subjectType: "family",
      subjectId: familyId,
      metadata: {
        reason: mark.reason,
        familyNameHash: auditValueHash(familyData?.name),
      },
      clientMetadata: options.clientMetadata,
    });

    return {
      closed: true,
      mark,
      adultMemberIds: members.docs
        .filter((member) => member.data()?.isChild !== true)
        .map((member) => member.id),
      lateChildIds,
    };
  });
}

/**
 * The whole close in the owner's order: mark, each child's consent end, close and unmark.
 * Returns NOT closed when the family was not active (nothing to do) or another runner closed
 * it first. A throw leaves the mark (and every child not yet ended) for a retry.
 */
export async function closeFamilyInOwnerOrder(
  db: Firestore,
  familyId: string,
  request: FamilyClosingRequest,
  options: {
    shape: FamilyCloseShape;
    clientMetadata: ClientMetadata | null;
    sweepLiveTrips: boolean;
  }
): Promise<FamilyCloseResult> {
  const mark = await markFamilyClosing(db, familyId, request);
  if (mark === null) return NOT_CLOSED;

  await endChildMembersOfClosingFamily(db, familyId, mark, {
    clientMetadata: options.clientMetadata,
    sweepLiveTrips: options.sweepLiveTrips,
  });

  const result = await closeMarkedFamily(db, familyId, {
    shape: options.shape,
    clientMetadata: options.clientMetadata,
  });

  // C1: the adults (read by the close write) after the close; a late child first.
  if (options.sweepLiveTrips && result.closed) {
    for (const exitingUserId of [...result.lateChildIds, ...result.adultMemberIds]) {
      await sweepAfterExit(db, familyId, exitingUserId);
    }
  }
  return result;
}
