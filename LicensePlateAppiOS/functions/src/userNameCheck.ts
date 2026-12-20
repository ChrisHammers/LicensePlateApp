import * as functions from "firebase-functions/v1";
import * as admin from "firebase-admin";
import { enforcedCallable } from "./callableOptions";
import { assertRegisteredAccount } from "./callableAuth";

const db = admin.firestore();

/** Longer than any user name the app accepts; bounds the work of one call. */
export const USER_NAME_CHECK_MAX_LENGTH = 64;

/**
 * The app's "is this user name taken?" check (`FirebaseAuthService.isUsernameTaken`).
 * Clients may read one user document by id but may not list `users`, so the check runs
 * here. The answer is `{ taken }` and nothing else: no uid, no record, nothing that tells
 * an adult's name from a child's. Same exact spelling as the app's old query.
 *
 * `excludingUserId` is honoured only when it is the caller's own uid (a player keeping
 * their own name); any other value excludes nobody, so the answer cannot link a uid to a
 * name. Registered callers only, the same callers whose old query was answered.
 */
export const isUserNameTaken = enforcedCallable(async (data, context) => {
  const callerId = assertRegisteredAccount(context);
  const userName = typeof data?.userName === "string" ? data.userName.trim() : "";
  if (userName.length === 0 || userName.length > USER_NAME_CHECK_MAX_LENGTH) {
    throw new functions.https.HttpsError("invalid-argument", "A user name is required.");
  }
  const excludeSelf = data?.excludingUserId === callerId;

  const matches = await db.collection("users").where("userName", "==", userName).limit(2).get();
  const taken = matches.docs.some((doc) => !(excludeSelf && doc.id === callerId));
  return { taken };
});
