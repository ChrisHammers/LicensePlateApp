/**
 * Device transfer codes are deleted with the account they name (owner, 2026-12-03).
 *
 * A row names an account when the uid is in any of `DEVICE_TRANSFER_CODE_UID_FIELDS`: the
 * child, the parent who made the code, or the account that used it. Called from
 * `executeAccountDeletionForUser` (every account deletion) and from the provisional-account
 * discard in `redeemDeviceTransferCode`. Codes of living accounts are deleted when used, when
 * replaced, or by the 5-minute `expireInvitesAndCodes` once expired (2026-12-03; the nightly
 * 30-day purge is the safety net). A used row written before 2026-12-03 can still name the
 * account that used it until that job has run.
 *
 * Its own module on purpose: `accountDeletion.ts` cannot import `deviceTransfer.ts` without
 * an import cycle (deviceTransfer → familyChildStatusFlows → accountDeletion). This file
 * imports only firebase-admin types and the pure core.
 */

import type * as admin from "firebase-admin";
import {
  DEVICE_TRANSFER_CODE_COLLECTION,
  DEVICE_TRANSFER_CODE_UID_FIELDS,
} from "./deviceTransferCore";

type Firestore = admin.firestore.Firestore;
type QueryDocumentSnapshot = admin.firestore.QueryDocumentSnapshot;

const DELETE_BATCH_LIMIT = 450; // stay under Firestore's 500-op batch cap

/**
 * Every transfer-code row naming `userId` in any account-id field, once each. A row can name
 * the same account twice (a parent who made a code and used it on their own device), so the
 * three query results are de-duplicated by path.
 */
export async function findDeviceTransferCodesNamingUser(
  db: Firestore,
  userId: string
): Promise<QueryDocumentSnapshot[]> {
  const snapshots = await Promise.all(
    DEVICE_TRANSFER_CODE_UID_FIELDS.map((field) =>
      db.collection(DEVICE_TRANSFER_CODE_COLLECTION).where(field, "==", userId).get()
    )
  );
  const byPath = new Map<string, QueryDocumentSnapshot>();
  for (const snapshot of snapshots) {
    for (const doc of snapshot.docs) {
      byPath.set(doc.ref.path, doc);
    }
  }
  return [...byPath.values()];
}

/**
 * Deletes every transfer-code row that names `userId`. Idempotent: a second run finds no row
 * and writes nothing. No try/catch: a failure throws to the caller, like the other steps of
 * the account deletion, so the deletion stays retryable.
 */
export async function deleteDeviceTransferCodesForDeletedUser(
  db: Firestore,
  userId: string
): Promise<{ deleted: number }> {
  const rows = await findDeviceTransferCodesNamingUser(db, userId);
  for (let start = 0; start < rows.length; start += DELETE_BATCH_LIMIT) {
    const batch = db.batch();
    for (const doc of rows.slice(start, start + DELETE_BATCH_LIMIT)) {
      batch.delete(doc.ref);
    }
    await batch.commit();
  }
  return { deleted: rows.length };
}
