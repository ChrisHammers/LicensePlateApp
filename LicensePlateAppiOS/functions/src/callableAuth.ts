import * as functions from "firebase-functions/v1";
import type * as admin from "firebase-admin";
import { hasPendingDeletionMarker } from "./accountDeletionCore";
import { isChildAccountUserData, isUnconsentedChildUserData } from "./childAccountCore";

type CallableContext = functions.https.CallableContext;

/**
 * The single wording behind every "you need a registered account" refusal.
 *
 * FR-24 indistinguishability: `assertRegisteredAccountOrDeclaredChild` refuses a plain
 * anonymous caller with a reply that must be BYTE-IDENTICAL to `assertRegisteredAccount`'s —
 * same code, same message, no `details`. If the carve-out's refusal read differently, an
 * anonymous caller could diff the two replies and learn whether the uid it is holding is a
 * declared child. Sharing the constant makes that identity structural rather than a
 * copy-paste both sides have to keep in step; `callableAuth.test.ts` pins it field by field.
 */
export const REGISTERED_ACCOUNT_REQUIRED_MESSAGE =
  "A registered account is required for this action";

export function assertAuthenticated(context: CallableContext): string {
  if (!context.auth?.uid) {
    throw new functions.https.HttpsError(
      "unauthenticated",
      "User must be authenticated"
    );
  }
  return context.auth.uid;
}

function registeredAccountRequiredError(): functions.https.HttpsError {
  return new functions.https.HttpsError(
    "failed-precondition",
    REGISTERED_ACCOUNT_REQUIRED_MESSAGE
  );
}

/**
 * Sign-in providers that carry NO credential the holder could reproduce elsewhere.
 *
 * `anonymous` is the original member. `custom` joined it with FR-84 (F-41): parent-initiated
 * device transfer hands a consented child's new device an Admin-minted custom token, because
 * a credential-less child account (FR-60(c)) offers nothing to link. The resulting session
 * reports `sign_in_provider == "custom"`, so a predicate written as "not anonymous" would
 * have quietly reclassified every transferred child as a REGISTERED account — granting the
 * capability set FR-85(a) deliberately withheld from consented children, invisibly, as a side
 * effect of changing devices. Nothing in the product minted a custom token before F-41, so
 * adding it here reclassifies no existing session; it only refuses to let the new one be
 * mistaken for a credentialed adult.
 *
 * Keep this list and `firestore.rules`' `isRegisteredAccount()` in step — they are the two
 * halves of one boundary, and `callableAuth.test.ts` pins this half.
 */
const UNCREDENTIALED_SIGN_IN_PROVIDERS: readonly string[] = ["anonymous", "custom"];

export function isUncredentialedCaller(context: CallableContext): boolean {
  const provider = context.auth?.token?.firebase?.sign_in_provider;
  return typeof provider === "string" && UNCREDENTIALED_SIGN_IN_PROVIDERS.includes(provider);
}

/**
 * SRS L109: the positive test "this session has a sign-in method". Returns the provider only
 * for a non-empty string outside `UNCREDENTIALED_SIGN_IN_PROVIDERS`; null for anonymous,
 * custom, a missing, non-string or empty claim, and no auth. Unlike `isUncredentialedCaller`
 * a missing claim is NOT treated as credentialed: the sign-up date may only be set on proof.
 */
export function credentialedSignInProvider(context: CallableContext): string | null {
  const provider = context.auth?.token?.firebase?.sign_in_provider;
  if (typeof provider !== "string" || provider.length === 0) return null;
  return UNCREDENTIALED_SIGN_IN_PROVIDERS.includes(provider) ? null : provider;
}

/** Rejects credential-less accounts (anonymous, custom); requires email/OAuth-linked sign-in. */
export function assertRegisteredAccount(context: CallableContext): string {
  const userId = assertAuthenticated(context);
  if (isUncredentialedCaller(context)) {
    throw registeredAccountRequiredError();
  }
  return userId;
}

/**
 * COPPA FR-60 (F-18) — the registration carve-out for declared children.
 *
 * Under the local-first model an under-13 player has NO backend identity until the moment
 * they seek consent: share-code entry mints the anonymous uid, binds it, declares it, and
 * only then redeems. That declared-but-anonymous caller has to get through the two consent
 * exits — `redeemShareCode` and `respondToFamilyInvite_UserStep` — or the exits it was
 * provisioned for are closed to the only population that needs them. `assertRegisteredAccount`
 * would dead-end every one of those calls.
 *
 * Passes: any registered (non-anonymous) account, exactly as before; and an anonymous caller
 * whose `users/{uid}.isChildAccount` is true. The flag is read SERVER-SIDE from the user doc
 * — never claimed in the payload — and it is server-written-only (`declareChildRegistration`
 * via the Admin SDK, plus the `firestore.rules` diff-guard), so an anonymous caller cannot
 * mint the credential that lets them through. Fails: every other anonymous caller.
 *
 * The sticky post-revocation child (consented once, revoked, flag still true) reaches the
 * same exit through the same clause — they already hold a uid, and re-admission is their
 * route back.
 *
 * FR-3's standing note about `declareChildRegistration` applies here too: these carve-outs
 * MUST NOT be "hardened" back to registered-only without re-opening CB-2. A hardening pass
 * that reads `assertRegisteredAccountOrDeclaredChild` as a weakened `assertRegisteredAccount`
 * would silently lock every unconsented child out of consent itself.
 */
export async function assertRegisteredAccountOrDeclaredChild(
  db: admin.firestore.Firestore,
  context: CallableContext
): Promise<string> {
  const userId = assertAuthenticated(context);
  if (!isUncredentialedCaller(context)) {
    return userId;
  }
  const snapshot = await db.collection("users").doc(userId).get();
  if (isChildAccountUserData(snapshot.data())) {
    return userId;
  }
  throw registeredAccountRequiredError();
}

/**
 * COPPA FR-28: rejects callers who are UNCONSENTED children — `isChildAccount == true`
 * with no active family (provisional after `declareChildRegistration`, or sticky after a
 * consent revocation). Applied to every state-mutating gameplay callable so cloud
 * collection stops the moment consent is absent; local/offline play is unaffected and
 * the queued events upload once a manager admits the child (deterministic, idempotent).
 *
 * Deliberately NOT applied to `redeemShareCode`, `respondToFamilyInvite_UserStep`, or
 * `deleteAccount` — those are the child's paths back into consented play and out of the
 * system. One `users/{uid}` get per call; a missing doc or missing flag means adult.
 *
 * `details.reason` lets the client distinguish this from other failed-preconditions and
 * show the non-punitive "Ask a parent to add you to their family" state (F-6).
 */
export async function assertNotUnconsentedChild(
  db: admin.firestore.Firestore,
  userId: string
): Promise<void> {
  const snapshot = await db.collection("users").doc(userId).get();
  refuseUnconsentedChild(snapshot.data());
}

function refuseUnconsentedChild(userData: Record<string, unknown> | undefined): void {
  if (isUnconsentedChildUserData(userData)) {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "A parent-managed family is required before this account can sync",
      { reason: "unconsented_child" }
    );
  }
}

/**
 * The guard of the two trip upload callables (`publishTripCanonicalState`,
 * `appendTripActivityEvent`): `assertNotUnconsentedChild`'s refusal, unchanged, and then a
 * refusal while `users/{uid}` carries the deletion mark (`hasPendingDeletionMarker`). Account
 * deletion deletes a trip nobody else played; without this refusal an upload the phone had
 * queued could write that trip, or a member row under the real uid, back while the deletion
 * runs. One `users/{uid}` get per call, as before.
 */
export async function assertMayUploadTripState(
  db: admin.firestore.Firestore,
  userId: string
): Promise<void> {
  const snapshot = await db.collection("users").doc(userId).get();
  const userData = snapshot.data();
  refuseUnconsentedChild(userData);
  if (hasPendingDeletionMarker(userData)) {
    throw new functions.https.HttpsError(
      "permission-denied",
      "This account is being deleted",
      { reason: "account_deletion_pending" }
    );
  }
}
