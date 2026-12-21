import * as functions from "firebase-functions/v1";
import * as admin from "firebase-admin";
import { enforcedCallable } from "./callableOptions";
import { assertAuthenticated } from "./callableAuth";
import { consumeInviteRateLimit } from "./inviteRateLimit";

const db = admin.firestore();

/** Longer than any user name the app accepts; bounds the work of one call. */
export const USER_NAME_CHECK_MAX_LENGTH = 64;

/**
 * True when an account other than `exceptUserId` holds exactly `userName`. The one definition
 * of "taken", shared by `isUserNameTaken` and the family-code check in `redeemShareCode`.
 */
export async function userNameHeldByAnotherAccount(
  firestore: admin.firestore.Firestore,
  userName: string,
  exceptUserId: string | null
): Promise<boolean> {
  const matches = await firestore.collection("users").where("userName", "==", userName).limit(2).get();
  return matches.docs.some((doc) => doc.id !== exceptUserId);
}

/**
 * The app's "is this user name taken?" check (`FirebaseAuthService.isUsernameTaken`).
 * Clients may read one user document by id but may not list `users`, so the check runs
 * here. The answer is `{ taken }` and nothing else: no uid, no record, nothing that tells
 * an adult's name from a child's. Same exact spelling as the app's old query.
 *
 * `excludingUserId` is honoured only when it is the caller's own uid (a player keeping
 * their own name); any other value excludes nobody, so the answer cannot link a uid to a
 * name. Every signed-in caller is answered, guests and children included (owner
 * 2026-12-20): the sign-up form runs while the player is still a guest, and a guest's or a
 * child's own pick must be checked as well. App Check still applies (`enforcedCallable`).
 * Each account may ask thirty times an hour (`user_name_check` in `inviteRateLimitCore.ts`).
 */
export const isUserNameTaken = enforcedCallable(async (data, context) => {
  const callerId = assertAuthenticated(context);
  const userName = typeof data?.userName === "string" ? data.userName.trim() : "";
  if (userName.length === 0 || userName.length > USER_NAME_CHECK_MAX_LENGTH) {
    throw new functions.https.HttpsError("invalid-argument", "A user name is required.");
  }
  // Thirty checks an hour per account (`user_name_check`), counted only for a well-formed
  // name, before the lookup; over the limit the caller gets `resource-exhausted` with the
  // reason `invite_rate_limited`, which the app turns into "try again later" and treats as
  // a refusal of the name, never as "free" (owner 2026-12-20).
  await consumeInviteRateLimit(db, { scope: "user_name_check", userId: callerId });

  const excludeSelf = data?.excludingUserId === callerId;
  const taken = await userNameHeldByAnotherAccount(db, userName, excludeSelf ? callerId : null);
  return { taken };
});
