/**
 * SRS L109: the sign-up date. Set ONCE, by the SERVER, the first time an account calls in with
 * a sign-in method that is not anonymous (password, google.com, apple.com; never anonymous or
 * custom). It is never rewritten, whatever the record holds.
 *
 * Where: users/{uid}.signedUpAt = <server time> (owner 2026-12-17: on the main record; it is
 * not private and may be shown to others later). One field, one update, nothing else on the
 * record changes (not lastUpdated either).
 *  - No client can set, change or remove it: firestore.rules lists `signedUpAt` among the
 *    server-controlled fields of users/{userId} (the create and the update lists).
 *  - It is readable like the rest of the profile (the users/{userId} read rule).
 *  - The update runs the users/{userId} trigger (friend-search index sync) once, the same work
 *    an ordinary profile save causes; the field is not one that trigger reads.
 *  - Account deletion removes users/{uid}, and the field with it.
 *
 * Callers (two): `ensureFounderEntitlementIfEligible` (founderEntitlement.ts, seconds after
 * the sign-up; runs before the Founder decision and does not look at the programme) and
 * `reconcileXpGrantLedger` (reconcileXpGrantLedger.ts, the make-up at every online app start).
 * If either call is removed, move the step first.
 */
import * as functions from "firebase-functions/v1";
import * as admin from "firebase-admin";
import { credentialedSignInProvider } from "./callableAuth";
import { isChildAccountUserData } from "./childAccountCore";
import { hasPendingDeletionMarker } from "./accountDeletionCore";

export const SIGN_UP_DATE_FIELD = "signedUpAt";

export type SignUpDateStampOutcome =
  | "stamped"
  | "already_dated"
  | "no_user_document"
  | "child_account"
  | "deletion_started";

export async function stampSignUpDateIfAbsent(
  db: admin.firestore.Firestore,
  userId: string,
  stampValue: unknown = admin.firestore.FieldValue.serverTimestamp()
): Promise<SignUpDateStampOutcome> {
  const userRef = db.collection("users").doc(userId);
  return db.runTransaction(async (tx) => {
    const userSnap = await tx.get(userRef);
    if (!userSnap.exists) return "no_user_document";
    const userData = userSnap.data() ?? {};
    // Never rewritten, whatever it holds (any value, null included).
    if (SIGN_UP_DATE_FIELD in userData) return "already_dated";
    if (isChildAccountUserData(userData)) return "child_account";
    if (hasPendingDeletionMarker(userData)) return "deletion_started";
    tx.update(userRef, { [SIGN_UP_DATE_FIELD]: stampValue });
    return "stamped";
  });
}

/** The one entry point for callables. Never throws. */
export async function stampSignUpDateBestEffort(
  db: admin.firestore.Firestore,
  context: functions.https.CallableContext,
  label: string
): Promise<void> {
  const userId = context.auth?.uid;
  // No read at all for a session with no sign-in method.
  if (!userId || credentialedSignInProvider(context) === null) return;
  try {
    await stampSignUpDateIfAbsent(db, userId);
  } catch (error) {
    console.error(`${label}: could not set the sign-up date for ${userId}`, error);
  }
}
