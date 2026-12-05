/**
 * R5 and E2 (owner decisions 2026-11-18): family-admission requests keep what identifies a
 * person only while something still reads it.
 *
 * R5 — `consent_requests/{id}`. The legal evidence of consent lives in the GRANTED audit
 * row and `users/{child}/private/guardianship` (both FR-64 commits copy the vector, the
 * text and policy versions and the request id there), so the request document has no
 * purpose once it is final and its last duty is done. `consentRequestRetentionAction`
 * (consentRequestsCore) decides keep / strip / delete; this module applies it:
 *  - `finishConsentRequest` — one document, re-read in a transaction;
 *  - `purgeFinishedConsentRequests` — the nightly pass (run by `expireLapsedConsentRequests`
 *    in retention.ts, after the expiry sweep): deletes tombstones whose link has expired,
 *    and is the backstop for any final document an inline path left behind;
 *  - `retireConsentRequestsForDeletedUser` — the account-deletion phase (FR-50): no request
 *    still carries a deleted child's or guardian's uid.
 *
 * E2 — the FR-86 identity stamp on `families/{id}/pending` rows. Every decision path strips
 * it in its own write (`pendingRequestIdentityRemoval`). Account deletion goes further (R9,
 * 2026-11-19): `retireJoinRequestRowsForDeletedUser` deletes every row the deleted account
 * made, decided or still waiting, so none of them still carries its uid (FR-50).
 */

import * as admin from "firebase-admin";
import {
  CONSENT_REQUESTS_COLLECTION,
  CONSENT_REQUEST_KIND,
  CONSENT_REQUEST_STATUS,
  LIVE_JOIN_REQUEST_STATUSES,
  buildConsentRequestTombstone,
  consentRequestKind,
  consentRequestRetentionAction,
  type ConsentRequestRetentionAction,
} from "./consentRequestsCore";
import { stageJoinRequestRetirement } from "./pendingJoinRequestExpiry";
import { AUDIT_PARENTAL_CONSENT_PLUS_NOTICE } from "./childAccountCore";
import { AUDIT_LOG_COLLECTION } from "./retentionCore";

type Firestore = admin.firestore.Firestore;
type DocumentReference = admin.firestore.DocumentReference;
type Transaction = admin.firestore.Transaction;

/** The two final plus-notice stamps — the email_plus method's second step, done or not. */
const PLUS_NOTICE_OUTCOME_FIELDS = ["plusNoticeSentAtMillis", "plusNoticeAbandonedAtMillis"] as const;

/**
 * The plus notice's outcome outlives the request (review fix, 2026-11-18): the request is
 * deleted at its link expiry, so the stamp that says the method's second notice went out
 * — or was abandoned — is copied, uid-free, onto the durable record this request produced,
 * `users/{child}/private/guardianship`, in the same transaction as the strip. Only the
 * guardianship whose `consentRequestId` is this request is stamped; a later grant's record
 * is never touched. Reads only (a transaction reads before it writes); returns the ref to
 * stamp, or null.
 */
async function guardianshipFromRequest(
  tx: Transaction,
  db: Firestore,
  requestRef: DocumentReference,
  data: Record<string, unknown>
): Promise<DocumentReference | null> {
  if (typeof data.childUserId !== "string" || data.childUserId.length === 0) return null;
  const ref = db
    .collection("users")
    .doc(data.childUserId)
    .collection("private")
    .doc("guardianship");
  const snapshot = await tx.get(ref);
  return snapshot.exists && snapshot.data()?.consentRequestId === requestRef.id ? ref : null;
}

/**
 * L41 (owner 2026-12-05): the guardianship stamp dies with the child's account and is
 * overwritten by a new grant, so the plus notice's outcome is also written as one consent
 * audit row, kept for the life of the service (`retentionCore.ts` exemption list). Ids
 * only: no address, no name, no free text. Staged in the caller's transaction, and only
 * when the request read in that transaction had no outcome stamp yet, so a repeated pass
 * never writes a second row for one notice.
 */
function stagePlusNoticeAuditRow(
  tx: Transaction,
  db: Firestore,
  requestId: string,
  data: Record<string, unknown>,
  reason: "plus_notice_sent" | "plus_notice_abandoned"
): void {
  if (typeof data.childUserId !== "string" || data.childUserId.length === 0) return;
  tx.set(db.collection(AUDIT_LOG_COLLECTION).doc(), {
    eventType: AUDIT_PARENTAL_CONSENT_PLUS_NOTICE,
    actorId: typeof data.guardianUid === "string" ? data.guardianUid : "system_consent_plus_notice",
    subjectType: "user",
    subjectId: data.childUserId,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
    metadata: { consentRequestId: requestId, method: "email_plus", reason },
  });
}

function plusNoticeOutcome(source: Record<string, unknown>): Record<string, unknown> {
  const outcome: Record<string, unknown> = {};
  for (const field of PLUS_NOTICE_OUTCOME_FIELDS) {
    if (typeof source[field] === "number") outcome[field] = source[field];
  }
  return outcome;
}

/**
 * Applies retention to one request inside a transaction, so a concurrent write (an
 * attempt counted by the endpoint) is never lost under the tombstone. `patch` is merged
 * over the fresh read first — the caller's own final stamps (plus notice sent / abandoned)
 * land in the same write as the strip, and on the guardianship record the request
 * produced. A `keep` verdict writes the patch alone.
 */
export async function finishConsentRequest(
  db: Firestore,
  ref: DocumentReference,
  input: { nowMillis: number; patch?: Record<string, unknown> }
): Promise<ConsentRequestRetentionAction | "missing"> {
  return db.runTransaction(async (tx) => {
    const fresh = await tx.get(ref);
    if (!fresh.exists) return "missing";
    const stored = fresh.data() ?? {};
    const data = { ...stored, ...(input.patch ?? {}) };
    const outcome = plusNoticeOutcome(input.patch ?? {});
    const guardianshipRef =
      Object.keys(outcome).length > 0 ? await guardianshipFromRequest(tx, db, ref, data) : null;
    if (guardianshipRef) tx.update(guardianshipRef, outcome);
    if (Object.keys(outcome).length > 0 && Object.keys(plusNoticeOutcome(stored)).length === 0) {
      const sent = typeof outcome.plusNoticeSentAtMillis === "number";
      stagePlusNoticeAuditRow(tx, db, ref.id, data, sent ? "plus_notice_sent" : "plus_notice_abandoned");
    }
    const action = consentRequestRetentionAction(data, input.nowMillis);
    if (action === "delete") {
      tx.delete(ref);
    } else if (action === "strip") {
      tx.set(ref, buildConsentRequestTombstone(data, input.nowMillis));
    } else if (input.patch && Object.keys(input.patch).length > 0) {
      tx.update(ref, input.patch);
    }
    return action;
  });
}

export interface FinishedConsentRequestPurgeResult {
  stripped: number;
  deleted: number;
}

/**
 * The nightly pass. Reads every non-pending status by one equality filter each (no
 * composite index) and applies `consentRequestRetentionAction`: a tombstone whose link
 * has expired is deleted, a confirmed request still waiting for its plus notice is left
 * alone, and a final document some inline path failed to finish is finished here. Pending
 * requests are never read: the expiry sweep owns them.
 */
export async function purgeFinishedConsentRequests(
  db: Firestore,
  nowMillis: number
): Promise<FinishedConsentRequestPurgeResult> {
  const result: FinishedConsentRequestPurgeResult = { stripped: 0, deleted: 0 };
  for (const status of [
    CONSENT_REQUEST_STATUS.confirmed,
    CONSENT_REQUEST_STATUS.superseded,
    CONSENT_REQUEST_STATUS.expired,
  ]) {
    const snapshot = await db
      .collection(CONSENT_REQUESTS_COLLECTION)
      .where("status", "==", status)
      .get();
    for (const doc of snapshot.docs) {
      if (consentRequestRetentionAction(doc.data(), nowMillis) === "keep") continue;
      const action = await finishConsentRequest(db, doc.ref, { nowMillis });
      if (action === "strip") result.stripped += 1;
      if (action === "delete") result.deleted += 1;
    }
  }
  return result;
}

export interface DeletedUserConsentRequestResult {
  deleted: number;
  stripped: number;
  expired: number;
}

/**
 * FR-50 for `consent_requests`: after this, no request names `userId`.
 *
 *  - As the CHILD: every request is deleted. Nothing is owed to a deleted child's
 *    request — a live link would only refuse (`child_gone`), and an unsent plus notice
 *    would describe consent for an account that no longer exists. A PENDING join request's
 *    `awaiting_guardian` row is retired in the same batch, exactly as the expiry sweep
 *    would have: that sweep (and a decline) are the only paths that retire such a row, and
 *    the request they key off is gone.
 *  - As the GUARDIAN, a PENDING request: the guardian's uid, address, any unsent link
 *    nonce and the provider message id are removed and its expiry is brought forward to
 *    now, so the link answers "expired" and the expiry sweep runs its refusal-by-silence path (join row retired and
 *    provisional child deleted, or the member_flag child removed) on its next pass —
 *    consent can no longer come from an account that does not exist. The request then
 *    names only the child, until that sweep deletes it.
 *  - As the GUARDIAN, a confirmed request whose plus notice has not gone out: the notice
 *    is abandoned (its address belonged to the deleted account) and the request is
 *    stripped or deleted like any other finished request. Any other guardian-side request
 *    is finished the same way.
 *
 * Tombstones carry no uid, so neither query finds one; they are left to the nightly pass.
 */
export async function retireConsentRequestsForDeletedUser(
  db: Firestore,
  userId: string,
  nowMillis: number
): Promise<DeletedUserConsentRequestResult> {
  const result: DeletedUserConsentRequestResult = { deleted: 0, stripped: 0, expired: 0 };
  const requests = db.collection(CONSENT_REQUESTS_COLLECTION);
  const [asChild, asGuardian] = await Promise.all([
    requests.where("childUserId", "==", userId).get(),
    requests.where("guardianUid", "==", userId).get(),
  ]);

  const childPaths = new Set<string>();
  for (const doc of asChild.docs) {
    childPaths.add(doc.ref.path);
    const data = doc.data() ?? {};
    const batch = db.batch();
    batch.delete(doc.ref);
    if (
      data.status === CONSENT_REQUEST_STATUS.pending &&
      consentRequestKind(data.kind) === CONSENT_REQUEST_KIND.joinAdmission &&
      typeof data.familyId === "string" &&
      typeof data.joinRequestId === "string"
    ) {
      const rowDoc = await db
        .collection(`families/${data.familyId}/pending`)
        .doc(data.joinRequestId)
        .get();
      if (rowDoc.exists && LIVE_JOIN_REQUEST_STATUSES.includes(rowDoc.data()?.status)) {
        await stageJoinRequestRetirement(db, batch, [
          rowDoc as admin.firestore.QueryDocumentSnapshot,
        ]);
      }
    }
    await batch.commit();
    result.deleted += 1;
  }

  for (const doc of asGuardian.docs) {
    if (childPaths.has(doc.ref.path)) continue;
    const outcome = await db.runTransaction(async (tx) => {
      const fresh = await tx.get(doc.ref);
      if (!fresh.exists) return "missing" as const;
      const data = fresh.data() ?? {};
      if (data.status === CONSENT_REQUEST_STATUS.pending) {
        const expiresAtMillis =
          typeof data.expiresAtMillis === "number"
            ? Math.min(data.expiresAtMillis, nowMillis)
            : nowMillis;
        tx.update(doc.ref, {
          guardianUid: admin.firestore.FieldValue.delete(),
          guardianEmail: admin.firestore.FieldValue.delete(),
          pendingLinkNonce: admin.firestore.FieldValue.delete(),
          "emailDelivery.providerMessageId": admin.firestore.FieldValue.delete(),
          expiresAtMillis,
        });
        return "expired" as const;
      }
      const finished: Record<string, unknown> = { ...data };
      if (
        data.status === CONSENT_REQUEST_STATUS.confirmed &&
        data.plusNoticeSentAtMillis === undefined &&
        data.plusNoticeAbandonedAtMillis === undefined
      ) {
        finished.plusNoticeAbandonedAtMillis = nowMillis;
        const guardianshipRef = await guardianshipFromRequest(tx, db, doc.ref, data);
        if (guardianshipRef) {
          tx.update(guardianshipRef, { plusNoticeAbandonedAtMillis: nowMillis });
        }
        stagePlusNoticeAuditRow(tx, db, doc.ref.id, data, "plus_notice_abandoned");
      }
      // Never `keep`: the document still names the guardian, so it is not a tombstone,
      // and a confirmed one now carries a final plus-notice stamp.
      if (consentRequestRetentionAction(finished, nowMillis) === "strip") {
        tx.set(doc.ref, buildConsentRequestTombstone(finished, nowMillis));
        return "stripped" as const;
      }
      tx.delete(doc.ref);
      return "deleted" as const;
    });
    if (outcome !== "missing") result[outcome] += 1;
  }
  return result;
}

// ---------------------------------------------------------------------------
// E2 — join-request rows naming a deleted requester
// ---------------------------------------------------------------------------

/**
 * Every status a `families/{id}/pending` row can hold: the client's four-case enum plus
 * `awaiting_guardian`. One `(userId, status)` collection-group query per status — the
 * composite index `hasLiveJoinRequest` already uses — because a single-field
 * collection-group filter on `userId` has no index.
 */
const JOIN_REQUEST_ROW_STATUSES = [
  "pending",
  "awaiting_guardian",
  "approved",
  "declined",
  "expired",
] as const;

/** Every join-request row, in any family and any status, whose requester is `userId`. */
export async function findJoinRequestRowsForUser(
  db: Firestore,
  userId: string
): Promise<admin.firestore.QueryDocumentSnapshot[]> {
  const snapshots = await Promise.all(
    JOIN_REQUEST_ROW_STATUSES.map((status) =>
      db
        .collectionGroup("pending")
        .where("userId", "==", userId)
        .where("status", "==", status)
        .get()
    )
  );
  return snapshots.flatMap((snapshot) => snapshot.docs);
}

export interface DeletedUserJoinRequestResult {
  /** Rows deleted: every one the account made, in any family and any status. */
  deleted: number;
}

/**
 * The account-deletion phase for `families/{id}/pending` rows whose requester is `userId`:
 * every one is deleted outright — R9 / FR-50 (owner 2026-11-19): no document still carries
 * a deleted account's uid.
 *
 *  - A DECIDED row (approved, declined, expired): nothing reads it (the app lists only live
 *    ones).
 *  - A row still WAITING (pending): the request is void once its requester is gone. Left in
 *    place it would later be decided or expire and keep the uid for good. The captain's
 *    list drops a row that vanishes; a decline of the missing row succeeds and an approve
 *    is refused as not found (family.ts).
 *
 * Runs after `retireConsentRequestsForDeletedUser`, which has already retired an
 * `awaiting_guardian` row and its consent request. Time-based purging of decided rows for
 * accounts that still exist is not done here (R9, deferred). Idempotent: a re-run finds no
 * row.
 */
export async function retireJoinRequestRowsForDeletedUser(
  db: Firestore,
  userId: string
): Promise<DeletedUserJoinRequestResult> {
  const rows = await findJoinRequestRowsForUser(db, userId);
  for (let start = 0; start < rows.length; start += 450) {
    const batch = db.batch();
    for (const doc of rows.slice(start, start + 450)) {
      batch.delete(doc.ref);
    }
    await batch.commit();
  }
  return { deleted: rows.length };
}
