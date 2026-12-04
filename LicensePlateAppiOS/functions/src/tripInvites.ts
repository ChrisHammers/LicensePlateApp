/**
 * Trip invites — server-authoritative (Step 08).
 *
 * Trust model: invites are restricted to accounts the sender already has a relationship with
 * (accepted friendship or shared active family) and are rate limited per sender — FR-47
 * (COPPA F-10), which closed the two step-08 hardening TODOs that used to sit here. The
 * FR-13/24/38 child rules remain stricter and run first. A sender must also already be
 * aboard the trip they are inviting to (or be creating it) — see the sender-membership gate
 * in `sendTripInvite`. Captcha remains unimplemented.
 * Share/QR flows should mirror friend/family: joining is not assumed until the server records accept.
 */

import * as functions from "firebase-functions/v1";
import * as admin from "firebase-admin";
import { writeAuditLog } from "./audit";
import { getFCMTokenForPush, sendPushNotification } from "./utils/notifications";
import { KIND_PARTICIPANT_INVITED, KIND_PARTICIPANT_JOINED, PK } from "./gameplayEventResolver";
import { syncCanonicalParticipantsFromMembers } from "./tripSessionCanonical";
import { tripMemberDocFields } from "./tripRosterWrites";
import { normalizeClientMetadata } from "./clientMetadata";
import { enforcedCallable } from "./callableOptions";
import { assertRegisteredAccount } from "./callableAuth";
import {
  loadParticipationDefaultsForUser,
  seedParticipantPrefsIfNeeded,
} from "./tripParticipantPrefs";
import { evaluateTripChildParticipation } from "./tripChildParticipation";
import {
  CHILD_FAMILY_ONLY_TRIP_MESSAGE,
  CHILD_TARGET_NOT_SEARCHABLE_MESSAGE,
} from "./childAccountCore";
import { assertTripInviteRelationship } from "./inviteRelationshipGate";
import { consumeInviteRateLimit } from "./inviteRateLimit";
import {
  INVITE_EXPIRED_REASON,
  INVITE_NOT_PENDING_REASON,
  TRIP_FAMILY_ONLY_REASON,
  TRIP_INVITE_ALREADY_PARTICIPANT_REASON,
  TRIP_INVITE_FAMILY_ONLY_REASON,
} from "./callableRefusalReasons";

const db = admin.firestore();

const DEFAULT_INVITE_DAYS = 7;

export const sendTripInvite = enforcedCallable(async (data, context) => {
  // FR-13 (COPPA F-5b): trip invites were the last invite callable accepting a bare
  // anonymous session. Anonymous accounts can no longer initiate contact.
  const fromUserId = assertRegisteredAccount(context);

  const { toUserId, tripSessionId, tripName, method, expiresAtMs } = data;
  const clientMetadata = normalizeClientMetadata(data?.clientMetadata);

  if (!toUserId || typeof toUserId !== "string") {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "toUserId is required"
    );
  }
  if (!tripSessionId || typeof tripSessionId !== "string") {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "tripSessionId is required"
    );
  }
  if (!tripName || typeof tripName !== "string") {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "tripName is required"
    );
  }

  if (toUserId === fromUserId) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "Cannot invite yourself"
    );
  }

  // Sender-membership gate (found during F-10, fixed separately): every check below this
  // point reads target- or roster-specific state, so an outsider must be refused before any
  // of them run. Without this, the "already a participant" branch below was a roster oracle —
  // any registered user could probe an arbitrary (tripSessionId, toUserId) pair and learn
  // whether that user is aboard that trip — and the FR-38 branch leaked "a child is aboard"
  // the same way. Two creation-flow shapes stay allowed, and neither reveals anything about
  // an existing roster:
  //   - the session doc does not exist yet (first invite creates the trip; the sender is
  //     seeded as owner below);
  //   - the session doc exists with `createdBy == sender` but the owner member doc has not
  //     been seeded yet — the same client/sync race `tripSessionCanonical.ts` tolerates —
  //     which the owner-seeding write below repairs.
  // The rejection is byte-identical to the membership refusal every other trip callable
  // throws, and it is target-independent (thrown before any target read), so it cannot be
  // diffed across targets into a child- or roster-detector (FR-24 discipline).
  const sessionRef = db.collection("trip_sessions").doc(tripSessionId);
  const [senderMemberSnap, sessionSnap] = await Promise.all([
    sessionRef.collection("members").doc(fromUserId).get(),
    sessionRef.get(),
  ]);
  if (
    !senderMemberSnap.exists &&
    sessionSnap.exists &&
    sessionSnap.data()?.createdBy !== fromUserId
  ) {
    throw new functions.https.HttpsError(
      "permission-denied",
      "Not a member of this trip session"
    );
  }

  const recipientMemberRef = sessionRef.collection("members").doc(toUserId);
  const recipientMemberSnap = await recipientMemberRef.get();
  if (recipientMemberSnap.exists) {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "User is already a participant in this trip",
      { reason: TRIP_INVITE_ALREADY_PARTICIPANT_REASON }
    );
  }

  // FR-13 / FR-24 / FR-38: a child plays only in trips whose every participant is in the
  // child's family — enforced in both directions and for a child sender.
  const childRejection = await evaluateTripChildParticipation(db, {
    tripSessionId,
    joiningUserId: toUserId,
    additionalParticipantIds: [fromUserId],
  });
  if (childRejection) {
    if (childRejection.kind === "child_joiner") {
      // The target is the child, and no child already on this roster is violated (those are
      // judged first — COPPA, see `tripChildParticipation.ts`; do not change that order):
      // reuse the wording the FR-47 relationship gate below gives an adult stranger (it is
      // also the privacy-opt-out wording elsewhere), so the sender cannot tell "is a child"
      // from "no relationship" (FR-24 / FR-47).
      throw new functions.https.HttpsError(
        "permission-denied",
        CHILD_TARGET_NOT_SEARCHABLE_MESSAGE
      );
    }
    // The child is already on this roster, so the sender is either that child or one of
    // their family members — the explicit reason discloses nothing new. COPPA (FR-24), do
    // not change: on such a trip EVERY outsider lands here, an outside child as well as an
    // outside adult, so the reply never says which of the two the invited account is
    // (owner 2026-12-03: "make them 1 sentence"). 2026-12-03 (owner):
    // the send-path reason, not the accept path's `trip_family_only`.
    throw new functions.https.HttpsError(
      "failed-precondition",
      CHILD_FAMILY_ONLY_TRIP_MESSAGE,
      { reason: TRIP_INVITE_FAMILY_ONLY_REASON }
    );
  }

  // FR-47 (COPPA F-10): strangers cannot be invited at all. Placed AFTER the FR-13/24/38
  // checks above so those keep precedence — a child-target or family-only-trip rejection
  // always wins, whatever the sender's relationship or remaining budget. The gate throws the
  // child-target error verbatim so the two are indistinguishable; see
  // `inviteRelationshipGate.ts` for why that matters.
  await assertTripInviteRelationship(db, fromUserId, toUserId);

  let expiresAt: admin.firestore.Timestamp;
  if (typeof expiresAtMs === "number" && expiresAtMs > Date.now()) {
    expiresAt = admin.firestore.Timestamp.fromMillis(expiresAtMs);
  } else {
    const d = new Date();
    d.setDate(d.getDate() + DEFAULT_INVITE_DAYS);
    expiresAt = admin.firestore.Timestamp.fromDate(d);
  }

  const existingPending = await db
    .collection("trip_invites")
    .where("tripSessionId", "==", tripSessionId)
    .where("fromUserId", "==", fromUserId)
    .where("toUserId", "==", toUserId)
    .where("status", "==", "pending")
    .limit(1)
    .get();

  if (!existingPending.empty) {
    const doc = existingPending.docs[0];
    return { inviteId: doc.id };
  }

  // FR-47: per-sender rate limit. Consumed here — after the duplicate short-circuit above,
  // immediately before the invite is created — so budget is spent only on genuinely NEW
  // invites: an offline client replaying a queued send re-hits that short-circuit and is
  // still idempotent. Spam is the creation of new invites, which is exactly what this counts.
  await consumeInviteRateLimit(db, { scope: "trip_invite", userId: fromUserId });

  const batch = db.batch();

  batch.set(
    sessionRef,
    {
      name: tripName,
      createdBy: fromUserId,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    },
    { merge: true }
  );

  const ownerMemberRef = sessionRef.collection("members").doc(fromUserId);
  if (!senderMemberSnap.exists) {
    batch.set(ownerMemberRef, tripMemberDocFields({ userId: fromUserId, role: "owner" }));
  }

  const inviteRef = db.collection("trip_invites").doc();
  const inviteMethod = typeof method === "string" ? method : "search";
  batch.set(inviteRef, {
    tripSessionId,
    tripName,
    fromUserId,
    toUserId,
    status: "pending",
    method: inviteMethod,
    expiresAt,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  const invEvRef = sessionRef.collection("activity_events").doc(`inv_${inviteRef.id}`);
  batch.set(invEvRef, {
    sessionId: tripSessionId,
    kind: KIND_PARTICIPANT_INVITED,
    timestamp: admin.firestore.FieldValue.serverTimestamp(),
    actorId: fromUserId,
    payload: {
      [PK.fromUserId]: fromUserId,
      [PK.toUserId]: toUserId,
      [PK.inviteId]: inviteRef.id,
      [PK.inviteMethod]: inviteMethod,
    },
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  await batch.commit();
  await syncCanonicalParticipantsFromMembers(tripSessionId);

  const fcmToken = await getFCMTokenForPush(toUserId, "tripInvite");
  if (fcmToken) {
    await sendPushNotification(
      fcmToken,
      "New trip invite",
      "You have been invited to a trip",
      {
        type: "trip_invite",
        inviteId: inviteRef.id,
        tripSessionId,
        deepLink: `roadtrip-royale://invite/trip?inviteId=${inviteRef.id}`,
      }
    );
  }

  await writeAuditLog({
    eventType: "AUDIT_TRIP_INVITE_SENT",
    actorId: fromUserId,
    subjectType: "invite",
    subjectId: inviteRef.id,
    metadata: { toUserId, tripSessionId, method: method || "search" },
    clientMetadata,
  });

  return { inviteId: inviteRef.id };
});

export const respondToTripInvite = enforcedCallable(
  async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError(
        "unauthenticated",
        "User must be authenticated"
      );
    }

    const userId = context.auth.uid;
    const { inviteId, response } = data;
    const clientMetadata = normalizeClientMetadata(data?.clientMetadata);

    if (!inviteId || !response) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "inviteId and response are required"
      );
    }

    if (response !== "accept" && response !== "decline") {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "Response must be 'accept' or 'decline'"
      );
    }

    const inviteRef = db.collection("trip_invites").doc(inviteId);
    const inviteDoc = await inviteRef.get();

    if (!inviteDoc.exists) {
      throw new functions.https.HttpsError("not-found", "Invite not found");
    }

    const inviteData = inviteDoc.data()!;

    if (inviteData.toUserId !== userId) {
      throw new functions.https.HttpsError(
        "permission-denied",
        "Not authorized to respond to this invite"
      );
    }

    if (inviteData.status !== "pending") {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Invite already responded to",
        { reason: INVITE_NOT_PENDING_REASON }
      );
    }

    const exp = inviteData.expiresAt as admin.firestore.Timestamp | undefined;
    if (exp && exp.toMillis() < Date.now()) {
      await inviteRef.update({
        status: "expired",
        respondedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Invite has expired",
        { reason: INVITE_EXPIRED_REASON }
      );
    }

    // FR-38 re-verification: the roster can change between send and accept (participants
    // join, a family membership ends, a parent flags someone as a child), so acceptance is
    // re-checked against the roster as it stands now — a stale invite cannot launder a
    // mixed trip. Declining is always allowed. The actor here IS the joiner, so the
    // explicit family-only reason is the right one in both child cases.
    if (response === "accept") {
      const childRejection = await evaluateTripChildParticipation(db, {
        tripSessionId: inviteData.tripSessionId as string,
        joiningUserId: userId,
      });
      if (childRejection) {
        throw new functions.https.HttpsError(
          "failed-precondition",
          CHILD_FAMILY_ONLY_TRIP_MESSAGE,
          { reason: TRIP_FAMILY_ONLY_REASON }
        );
      }
    }

    const batch = db.batch();
    batch.update(inviteRef, {
      status: response === "accept" ? "accepted" : "declined",
      respondedAt: admin.firestore.FieldValue.serverTimestamp(),
    });

    if (response === "accept") {
      const tripSessionId = inviteData.tripSessionId as string;
      const sessionDocRef = db.collection("trip_sessions").doc(tripSessionId);
      const memberRef = sessionDocRef.collection("members").doc(userId);
      batch.set(memberRef, tripMemberDocFields({ userId, role: "member" }));
      batch.update(sessionDocRef, {
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      const joinEvRef = sessionDocRef.collection("activity_events").doc(`join_${inviteId}`);
      batch.set(joinEvRef, {
        sessionId: tripSessionId,
        kind: KIND_PARTICIPANT_JOINED,
        timestamp: admin.firestore.FieldValue.serverTimestamp(),
        actorId: userId,
        payload: {
          [PK.participantId]: userId,
          [PK.inviteId]: inviteId,
          [PK.fromUserId]: inviteData.fromUserId as string,
        },
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      const joinerDefaults = await loadParticipationDefaultsForUser(db, userId);
      await seedParticipantPrefsIfNeeded(batch, sessionDocRef, userId, joinerDefaults);
    }

    await batch.commit();
    if (response === "accept") {
      await syncCanonicalParticipantsFromMembers(inviteData.tripSessionId as string);
    }

    await writeAuditLog({
      eventType:
        response === "accept"
          ? "AUDIT_TRIP_INVITE_ACCEPTED"
          : "AUDIT_TRIP_INVITE_DECLINED",
      actorId: userId,
      subjectType: "invite",
      subjectId: inviteId,
      metadata: { fromUserId: inviteData.fromUserId },
      clientMetadata,
    });

    return { success: true };
  }
);

export const cancelTripInvite = enforcedCallable(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError(
      "unauthenticated",
      "User must be authenticated"
    );
  }

  const userId = context.auth.uid;
  const { inviteId } = data;
  const clientMetadata = normalizeClientMetadata(data?.clientMetadata);

  if (!inviteId || typeof inviteId !== "string") {
    throw new functions.https.HttpsError(
      "invalid-argument",
      "inviteId is required"
    );
  }

  const inviteRef = db.collection("trip_invites").doc(inviteId);
  const inviteDoc = await inviteRef.get();

  if (!inviteDoc.exists) {
    throw new functions.https.HttpsError("not-found", "Invite not found");
  }

  const inviteData = inviteDoc.data()!;

  if (inviteData.fromUserId !== userId) {
    throw new functions.https.HttpsError(
      "permission-denied",
      "Only the sender can cancel this invite"
    );
  }

  if (inviteData.status !== "pending") {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "Invite is no longer pending",
      { reason: INVITE_NOT_PENDING_REASON }
    );
  }

  await inviteRef.update({
    status: "canceled",
    respondedAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  await writeAuditLog({
    eventType: "AUDIT_TRIP_INVITE_CANCELED",
    actorId: userId,
    subjectType: "invite",
    subjectId: inviteId,
    metadata: { toUserId: inviteData.toUserId },
    clientMetadata,
  });

  return { success: true };
});
