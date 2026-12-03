import * as functions from "firebase-functions/v1";
import * as admin from "firebase-admin";
import { writeAuditLog } from "./audit";
import { normalizeClientMetadata } from "./clientMetadata";
import { buildProgressionBootstrapDefaults } from "./progressionBootstrapCore";
import { enforcedCallable } from "./callableOptions";
import { assertNotUnconsentedChild } from "./callableAuth";
import { stampMissingLastSignInDate } from "./inactiveAccountRetention";

const db = admin.firestore();

export const ensureUserProgressionDocument = enforcedCallable(
  async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError(
        "unauthenticated",
        "User must be authenticated"
      );
    }

    const userId = context.auth.uid;
    await assertNotUnconsentedChild(db, userId); // COPPA FR-28
    const clientMetadata = normalizeClientMetadata(data?.clientMetadata);
    const ref = db.collection("user_progression").doc(userId);

    await db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      const defaults = buildProgressionBootstrapDefaults(snap.data());
      tx.set(
        ref,
        {
          ...defaults,
          lastUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
    });

    // Server-set sign-in date (owner, 2026-12-02). Runs only after the unconsented-child
    // refusal above; stamps `users/{uid}.lastDateLoggedIn` only when that document exists and
    // has no date the inactivity job can read. Best effort: the app's own login write is
    // still the primary path, so a failure here is logged and never fails the bootstrap.
    try {
      await stampMissingLastSignInDate(db, userId);
    } catch (error) {
      console.error(
        `ensureUserProgressionDocument: could not stamp a missing sign-in date for ${userId}`,
        error
      );
    }

    await writeAuditLog({
      eventType: "user_progression_bootstrapped",
      actorId: userId,
      subjectType: "user",
      subjectId: userId,
      clientMetadata,
    });

    return { ok: true };
  }
);
