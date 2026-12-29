/**
 * The app reports that the caller shared (a child: saved) the recap of an ended trip. Stores only
 * that it happened and when, once per user and trip; never where it was shared. Pays no XP: the
 * record is the scope key `recap_shared|v1|<uid>|<sessionId>` in `appliedProgressionScopes`.
 */

import * as functions from "firebase-functions/v1";
import * as admin from "firebase-admin";
import { writeAuditLog } from "./audit";
import { normalizeClientMetadata } from "./clientMetadata";
import { enforcedCallable } from "./callableOptions";
import { assertNotUnconsentedChild } from "./callableAuth";
import {
  RECAP_NOT_TRIP_MEMBER_REASON,
  RECAP_TRIP_NOT_ENDED_REASON,
} from "./callableRefusalReasons";
import { normalizeRecapSessionId, planRecapShared } from "./recordTripRecapSharedCore";

const db = admin.firestore();

export const recordTripRecapShared = enforcedCallable(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "User must be authenticated");
  }

  const userId = context.auth.uid;
  await assertNotUnconsentedChild(db, userId); // COPPA FR-28
  const clientMetadata = normalizeClientMetadata(data?.clientMetadata);
  const sessionId = normalizeRecapSessionId(data?.sessionId);
  if (!sessionId) {
    throw new functions.https.HttpsError("invalid-argument", "sessionId is required");
  }

  const sessionRef = db.collection("trip_sessions").doc(sessionId);
  const progressionRef = db.collection("user_progression").doc(userId);

  const recorded = await db.runTransaction(async (tx) => {
    const [sessionDoc, memberDoc, progressionDoc] = await Promise.all([
      tx.get(sessionRef),
      tx.get(sessionRef.collection("members").doc(userId)),
      tx.get(progressionRef),
    ]);
    const plan = planRecapShared({
      userId,
      sessionId,
      isMember: memberDoc.exists,
      canonicalStatus: sessionDoc.data()?.canonicalStatus,
      progressionData: (progressionDoc.data() ?? {}) as Record<string, unknown>,
    });

    if (plan.outcome === "rejected") {
      throw plan.reason === "not_member"
        ? new functions.https.HttpsError("permission-denied", "Not a member of this trip session", {
            reason: RECAP_NOT_TRIP_MEMBER_REASON,
          })
        : new functions.https.HttpsError("failed-precondition", "This trip has not ended", {
            reason: RECAP_TRIP_NOT_ENDED_REASON,
          });
    }
    if (plan.outcome === "already_recorded") return false;

    tx.set(
      progressionRef,
      {
        schemaVersion: 1,
        lastUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
        appliedProgressionScopes: {
          [plan.scopeKey]: admin.firestore.FieldValue.serverTimestamp(),
        },
      },
      { merge: true }
    );
    return true;
  });

  if (recorded) {
    await writeAuditLog({
      eventType: "trip_recap_shared_recorded",
      actorId: userId,
      subjectType: "trip_session",
      subjectId: sessionId,
      metadata: {},
      clientMetadata,
    });
  }

  return { recorded, alreadyRecorded: !recorded };
});
