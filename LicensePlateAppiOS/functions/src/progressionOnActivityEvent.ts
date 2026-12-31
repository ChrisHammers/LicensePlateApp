/**
 * Firestore trigger: merge per-user progression into `user_progression/{uid}` when canonical
 * activity events that award XP are created. Idempotent via `appliedProgressionEvents` +
 * per-component `appliedProgressionScopes`.
 *
 * SRS L140 (2026-12-30): old per-find marks leave the record after a payment, and are then
 * answered from the payment documents (`progressRecordThinning.ts`).
 */

import * as functions from "firebase-functions/v1";
import * as admin from "firebase-admin";
import { achievementFactsUpdate, FAMILY_TRIP_MIN_MEMBERS } from "./achievementFactsCore";
import { KIND_REGION_FOUND, KIND_DISCOVERY_REJECTED } from "./gameplayEventResolver";
import {
  KIND_GAME_ENDED,
  KIND_GAME_COMPLETED,
  KIND_TRIP_ENDED,
  factGrantsToApply,
  payableMemberIds,
  previewProgressionComponentsForActivityEvent,
} from "./progressionCore";
import {
  activityEventComponentXpGrantId,
  stageXpGrantsIfAbsent,
  type XpGrantWriteInput,
} from "./xpGrantLedgerCore";
import {
  askPaymentDocumentsOrNothing,
  scopesWithPaidMarks,
  thinFindMarksAfterPayment,
  warnIfRecordIsLarge,
} from "./progressRecordThinning";

const db = admin.firestore();

const PROGRESSION_KINDS = new Set([
  KIND_REGION_FOUND,
  KIND_DISCOVERY_REJECTED,
  KIND_GAME_ENDED,
  KIND_GAME_COMPLETED,
  KIND_TRIP_ENDED,
]);

/**
 * Reads `appliedProgressionEvents` / `appliedProgressionScopes` as a string-keyed map.
 * Supports nested maps (preferred) and legacy top-level keys `fieldName.<id>` from older set() encoding.
 */
function getMergedStringKeyMap(
  docData: Record<string, unknown>,
  nestedFieldName: "appliedProgressionEvents" | "appliedProgressionScopes"
): Record<string, unknown> | undefined {
  const nested = docData[nestedFieldName];
  if (nested !== null && nested !== undefined && !Array.isArray(nested) && typeof nested === "object") {
    return nested as Record<string, unknown>;
  }
  const prefix = `${nestedFieldName}.`;
  const synthetic: Record<string, unknown> = {};
  for (const k of Object.keys(docData)) {
    if (k.startsWith(prefix) && k.length > prefix.length) {
      synthetic[k.slice(prefix.length)] = docData[k] as unknown;
    }
  }
  return Object.keys(synthetic).length > 0 ? synthetic : undefined;
}

function eventTimestampSeconds(data: admin.firestore.DocumentData): number | undefined {
  const ts = data.timestamp;
  if (ts && typeof ts.seconds === "number") {
    return ts.seconds + (ts.nanoseconds || 0) / 1e9;
  }
  if (typeof data.timestamp === "number") {
    return data.timestamp;
  }
  return undefined;
}

/**
 * `users/{uid}.activeFamilyId` of each member, for the "family trip" fact. Read only at a trip end
 * with enough members; the field is written by the server only.
 */
async function familyIdsForTripEnd(
  kind: string,
  memberUserIds: string[]
): Promise<Record<string, string>> {
  if (kind !== KIND_TRIP_ENDED || memberUserIds.length < FAMILY_TRIP_MIN_MEMBERS) return {};
  const docs = await Promise.all(
    memberUserIds.map((uid) => db.collection("users").doc(uid).get())
  );
  const out: Record<string, string> = {};
  for (const doc of docs) {
    const familyId = doc.data()?.activeFamilyId;
    if (typeof familyId === "string" && familyId.length > 0) out[doc.id] = familyId;
  }
  return out;
}

export const onActivityEventUpdateUserProgression = functions.firestore
  .document("trip_sessions/{sessionId}/activity_events/{eventId}")
  .onCreate(async (snap, context) => {
    const data = snap.data();
    if (!data) {
      return;
    }
    const kind = data.kind as string;
    if (!PROGRESSION_KINDS.has(kind)) {
      return;
    }

    const sessionId = context.params.sessionId as string;
    const eventId = context.params.eventId as string;
    const sessionRef = db.collection("trip_sessions").doc(sessionId);
    const payload = data.payload as Record<string, unknown> | null | undefined;

    const [membersSnap, gamesSnap, eventsSnap] = await Promise.all([
      sessionRef.collection("members").get(),
      sessionRef.collection("games").get(),
      sessionRef.collection("activity_events").orderBy("timestamp", "asc").get(),
    ]);

    const memberUserIds = membersSnap.docs.map((d) => d.id).sort();
    const componentsByUser = previewProgressionComponentsForActivityEvent({
      kind,
      actorId: data.actorId as string | null | undefined,
      payload,
      memberUserIds,
      sessionId,
      eventTimestampSeconds: eventTimestampSeconds(data),
      // L32 (pc10): the handled event's own commit time decides which event plans Trip victory.
      eventId,
      gameDocs: gamesSnap.docs,
      activityEventDocs: eventsSnap.docs,
      memberJoinedAt: Object.fromEntries(membersSnap.docs.map((d) => [d.id, d.data().joinedAt])),
      familyIdByUserId: await familyIdsForTripEnd(kind, memberUserIds),
    });

    const deltaKeys = Object.keys(componentsByUser).sort();
    // Placeholder rows of deleted accounts count and rank above, but are never paid.
    const uids = payableMemberIds(deltaKeys, memberUserIds);

    if (uids.length === 0) {
      return;
    }

    await Promise.all(
      uids.map(async (uid) => {
        const planned = componentsByUser[uid] || [];
        const plannedKeys = planned.map((c) => c.scopeKey);
        // SRS L140: on a thinned record an old per-find mark is only in its payment document.
        // Asked here, BEFORE the transaction and outside it (see `progressRecordThinning.ts`).
        const answers = await askPaymentDocumentsOrNothing(db, uid, plannedKeys);
        let recordSeen: Record<string, unknown> | undefined;

        await db.runTransaction(async (tx) => {
          const ref = db.collection("user_progression").doc(uid);
          const doc = await tx.get(ref);
          const docData = doc.data() || {};
          const applied = getMergedStringKeyMap(docData as Record<string, unknown>, "appliedProgressionEvents");
          if (applied && applied[eventId] != null) {
            return;
          }
          const scopesMap = scopesWithPaidMarks(
            docData as Record<string, unknown>,
            getMergedStringKeyMap(docData as Record<string, unknown>, "appliedProgressionScopes") || {},
            plannedKeys,
            answers
          );
          recordSeen = docData as Record<string, unknown>;

          const fresh = planned.filter((c) => scopesMap[c.scopeKey] == null);

          const update: Record<string, unknown> = {
            schemaVersion: 1,
            lastUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
            appliedProgressionEvents: {
              [eventId]: admin.firestore.FieldValue.serverTimestamp(),
            },
          };

          const facts = achievementFactsUpdate(
            docData.achievementFacts,
            factGrantsToApply(planned, scopesMap)
          );
          if (facts) update.achievementFacts = facts;

          if (fresh.length === 0) {
            warnIfRecordIsLarge(uid, docData as Record<string, unknown>, [eventId]);
            tx.set(ref, update, { merge: true });
            return;
          }

          let totalXp = 0;
          let acceptedRegionFindCount = 0;
          let competitiveFirstPlaceFinishes = 0;
          let awardEverCompetitiveFirstPlace = false;
          const newScopes: Record<string, admin.firestore.FieldValue> = {};
          const grantInputs: XpGrantWriteInput[] = [];

          for (const c of fresh) {
            totalXp += c.amount;
            acceptedRegionFindCount += c.acceptedRegionFindCount ?? 0;
            competitiveFirstPlaceFinishes += c.competitiveFirstPlaceFinishes ?? 0;
            if (c.awardEverCompetitiveFirstPlace) awardEverCompetitiveFirstPlace = true;
            newScopes[c.scopeKey] = admin.firestore.FieldValue.serverTimestamp();
            grantInputs.push({
              grantId: activityEventComponentXpGrantId(uid, eventId, c.scopeKey),
              amount: c.amount,
              reason: c.reason,
              sourceType: "activity_event",
              sourceId: eventId,
              idempotencyKey: c.scopeKey,
              sessionId,
            });
          }

          // All grant reads must complete before any writes in this transaction.
          await stageXpGrantsIfAbsent(tx, db, uid, grantInputs);

          update.appliedProgressionScopes = newScopes;
          if (totalXp !== 0) {
            update.totalXp = admin.firestore.FieldValue.increment(totalXp);
          }
          if (acceptedRegionFindCount !== 0) {
            update.acceptedRegionFindCount = admin.firestore.FieldValue.increment(acceptedRegionFindCount);
          }
          if (competitiveFirstPlaceFinishes !== 0) {
            update.competitiveFirstPlaceFinishes = admin.firestore.FieldValue.increment(
              competitiveFirstPlaceFinishes
            );
          }
          if (awardEverCompetitiveFirstPlace) {
            update.everCompetitiveFirstPlace = true;
          }

          warnIfRecordIsLarge(uid, docData as Record<string, unknown>, [eventId, ...Object.keys(newScopes)]);
          tx.set(ref, update, { merge: true });
        });

        // After the payment, never part of it: old per-find marks leave the record when a
        // clean-up is due. A failure here is logged and leaves the marks for the next find.
        await thinFindMarksAfterPayment(db, uid, recordSeen, eventId);
      })
    );
  });
