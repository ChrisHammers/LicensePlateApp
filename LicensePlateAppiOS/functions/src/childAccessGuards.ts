/**
 * Child access guards — COPPA F-5b (FR-13, FR-14, FR-15, FR-24).
 *
 * The callable-side half of the enforcement sweep: one shared place that answers
 * "is this uid a child?" and throws the agreed, non-disclosing rejection.
 *
 * Two axes, deliberately distinct from F-5a's `assertNotUnconsentedChild`:
 *  - **Actor** (FR-24): `assertCallerIsNotChild` rejects EVERY child caller — consented or
 *    not. Stranger-contact initiation is outside `consentScope` even with a parent's
 *    consent, so this is strictly wider than the FR-28 unconsented-child gate and the two
 *    are layered, not substituted.
 *  - **Target** (FR-14): `assertTargetIsNotChild` rejects invites *aimed at* a child,
 *    reusing the privacy-opt-out wording verbatim so a sender learns nothing about the
 *    target. FR-15's narrower family-invite variant is applied inline in `family.ts`,
 *    where the target's user doc is already loaded (see `isChildWithActiveFamilyUserData`).
 *
 * Db-parameterized (like `assertNotUnconsentedChild`) so the whole matrix is unit-testable
 * against `testSupport/fakeFirestore.ts`. One `users/{uid}` read per guard; a missing doc
 * or missing flag means adult (§4).
 */

import * as functions from "firebase-functions/v1";
import type * as admin from "firebase-admin";
import {
  ageGroupOf,
  CHILD_CALLER_NOT_SEARCHABLE_MESSAGE,
  CHILD_CALLER_REJECTION_REASON,
  CHILD_TARGET_NOT_SEARCHABLE_MESSAGE,
  isChildAccountUserData,
  isCurrentTeenRecord,
  type AgeGroup,
} from "./childAccountCore";
import {
  MANAGER_NOT_ADULT_REASON,
  TEEN_CANNOT_CREATE_FAMILY_REASON,
} from "./callableRefusalReasons";

type Firestore = admin.firestore.Firestore;

async function loadUserData(
  db: Firestore,
  userId: string
): Promise<Record<string, unknown> | undefined> {
  const snapshot = await db.collection("users").doc(userId).get();
  return snapshot.data() as Record<string, unknown> | undefined;
}

/** `users/{uid}.isChildAccount == true`. Missing doc / missing flag ⇒ false. */
export async function isChildAccount(
  db: Firestore,
  userId: string
): Promise<boolean> {
  return isChildAccountUserData(await loadUserData(db, userId));
}

/**
 * FR-24: rejects a child CALLER on the stranger-contact callables
 * (`sendFriendInvite`, `sendFamilyInvite`, `createFamily`, `createShareCode`).
 *
 * Never applied to `redeemShareCode`, `respondToFamilyInvite_UserStep` or `deleteAccount`
 * — those are a child's path back into consented play and out of the system.
 */
export async function assertCallerIsNotChild(
  db: Firestore,
  userId: string
): Promise<void> {
  if (await isChildAccount(db, userId)) {
    throw new functions.https.HttpsError(
      "permission-denied",
      CHILD_CALLER_NOT_SEARCHABLE_MESSAGE,
      { reason: CHILD_CALLER_REJECTION_REASON }
    );
  }
}

/**
 * FR-14: rejects a child TARGET outright (`sendFriendInvite`). Friendship is stranger
 * contact by definition — there is no family carve-out that makes it acceptable.
 */
export async function assertTargetIsNotChild(
  db: Firestore,
  userId: string
): Promise<void> {
  if (await isChildAccount(db, userId)) {
    throw new functions.https.HttpsError(
      "permission-denied",
      CHILD_TARGET_NOT_SEARCHABLE_MESSAGE
    );
  }
}

/**
 * SRS L126 (owner 2026-12-23, "Adults only"): the player's group from `users/{uid}` and
 * `users/{uid}/private/age`. Child wins; a teen record whose month has passed is an adult;
 * a missing row or record means adult (§4).
 */
export async function loadAgeGroup(
  db: Firestore,
  userId: string,
  now: Date = new Date()
): Promise<AgeGroup> {
  const userRef = db.collection("users").doc(userId);
  const [userDoc, ageDoc] = await Promise.all([
    userRef.get(),
    userRef.collection("private").doc("age").get(),
  ]);
  return ageGroupOf({
    userData: userDoc.data() as Record<string, unknown> | undefined,
    ageRecord: ageDoc.data() as Record<string, unknown> | undefined,
    now,
  });
}

/**
 * SRS L126 (owner 2026-12-23, "Adults only"): a teen can join a family, not create one.
 * Rejects a CALLER who holds a current teen record on `createFamily`.
 *
 * It reads the teen record only: `createFamily` refuses a child caller first, with FR-24's
 * own wording (`assertCallerIsNotChild`), and this guard must not replace that one. The
 * caller learns only their own group, which the app already shows them.
 */
export async function assertCallerIsNotTeen(
  db: Firestore,
  userId: string,
  now: Date = new Date()
): Promise<void> {
  const ageDoc = await db
    .collection("users")
    .doc(userId)
    .collection("private")
    .doc("age")
    .get();
  if (isCurrentTeenRecord(ageDoc.data() as Record<string, unknown> | undefined, now)) {
    throw new functions.https.HttpsError(
      "permission-denied",
      "Only an adult can create a family",
      { reason: TEEN_CANNOT_CREATE_FAMILY_REASON }
    );
  }
}

/**
 * SRS L126 (owner 2026-12-23, "Adults only"): the steps that admit a member, give a parent's
 * consent, change an age group or name a Captain are an adult's. Rejects a CALLER who is
 * marked as a child or holds a current teen record. Called AFTER the caller's manager role
 * is established, so a member without that role keeps the answer they always had.
 *
 * Child as well as teen: a manager's role is not proof of age (the CB-7 shape), and a
 * manager who is refused as a teen must not get through by declaring themselves younger.
 * The caller learns only their own group.
 */
export async function assertManagerIsAdult(
  db: Firestore,
  userId: string,
  now: Date = new Date()
): Promise<void> {
  if ((await loadAgeGroup(db, userId, now)) !== "adult") {
    throw new functions.https.HttpsError(
      "permission-denied",
      "Only an adult can manage a family",
      { reason: MANAGER_NOT_ADULT_REASON }
    );
  }
}
