/**
 * SRS §3.1.1 item 27, cases 1 and 2 — owner ruling 2026-11-16 ("a for case 1,2").
 *
 * A `region_found` the resolver refuses as TOO LATE — its timestamp is outside the game's played
 * window (`replay outside game window`), or a multiplayer game ended more than 14 days before it
 * arrived (`replay horizon expired`) — still had its XP shown on the device at tap time. OD-16/17:
 * the device decides and shows, the server reconciles, a shown number never goes down. So the
 * server pays that find XP into the ledger while the refusal itself stands:
 *
 * - The game is untouched: no `region_found`, no rejection document, nothing any device pulls,
 *   no change to who found the plate, the duplicate rules, results or placements.
 * - The phone gets the SAME refusal as before (`failed-precondition` + the same message), so its
 *   sync classifies the row exactly as before. No app change.
 * - Only the XP the device showed is paid (`shownFindXpComponentsForRefusedLateFind`):
 *   base + new plate + first of the day, never the +5; nothing when the find carries no device day.
 * - Exactly once per award: the same `appliedProgressionScopes` keys the activity-event trigger
 *   uses, so a retry, a second device or a later accepted find never pays an award twice.
 * - `appliedProgressionEvents[<client event id>]` is stamped in the same transaction that moves
 *   `totalXp`, which is the join the phone retires its own rows for this find on
 *   (`LedgerPendingXpTotals`, join 1) — the payment lands and the provisional rows leave together.
 * - The base award also carries `acceptedRegionFindCount` +1, as the activity-event trigger does:
 *   the phone counted the find locally and stops once the event id is stamped, so without it the
 *   shown find count (Explorer, Coast to Coast) would drop by one.
 *
 * Writes `user_progression/{uid}` and its `xp_grants` only — never `users/{uid}`, and no trigger
 * listens on `user_progression`.
 *
 * Cases 3 and 4 (game never on the server; permission denied, invalid data, trip gone) stay
 * unpaid, as ruled.
 */

import * as admin from "firebase-admin";
import * as functions from "firebase-functions/v1";
import {
  KIND_REGION_FOUND,
  MESSAGE_REPLAY_OUT_OF_WINDOW,
  MESSAGE_REPLAY_HORIZON_EXPIRED,
  resolveGameplayAppendTransaction,
  type GameplayAppendCallableResult,
  type WireEventInput,
} from "./gameplayEventResolver";
import { achievementFactsUpdate } from "./achievementFactsCore";
import { isChildAccountUserData } from "./childAccountCore";
import { PK } from "./payloadKeys";
import { factGrantsToApply, shownFindXpComponentsForRefusedLateFind } from "./progressionCore";
import {
  activityEventComponentXpGrantId,
  stageXpGrantsIfAbsent,
  type XpGrantWriteInput,
} from "./xpGrantLedgerCore";
import { askPaymentDocuments, scopesWithPaidMarks, warnIfRecordIsLarge } from "./progressRecordThinning";

/** The two permanent "too late" verdicts of `evaluateReplayAdmission` (cases 1 and 2). */
export function isTooLateFindRefusal(error: unknown): boolean {
  return (
    error instanceof functions.https.HttpsError &&
    error.code === "failed-precondition" &&
    (error.message === MESSAGE_REPLAY_OUT_OF_WINDOW || error.message === MESSAGE_REPLAY_HORIZON_EXPIRED)
  );
}

/**
 * `appendTripActivityEvent`'s resolver call, plus the item 27 payment. The resolver only throws a
 * too-late verdict after it has checked that the caller is a member, that `participantId` is the
 * caller, and that the game exists with a game and region id — so the payment needs no checks of
 * its own beyond "was it shown".
 *
 * When the payment itself fails (a Firestore error), that error goes back instead of the refusal:
 * the phone treats it as transient and retries, the retry is refused again and the payment is
 * attempted again (idempotent), so the refusal is only ever delivered once the shown XP is paid.
 */
export async function appendGameplayEventPayingShownLateFindXp(
  db: admin.firestore.Firestore,
  tripSessionId: string,
  userId: string,
  event: WireEventInput
): Promise<GameplayAppendCallableResult> {
  try {
    return await resolveGameplayAppendTransaction(db, tripSessionId, userId, event);
  } catch (error) {
    if (event.kind === KIND_REGION_FOUND && isTooLateFindRefusal(error)) {
      await payShownXpForRefusedLateFind(db, {
        userId,
        sessionId: tripSessionId,
        eventId: event.id,
        payload: event.payload,
      });
    }
    throw error;
  }
}

/** Same reader as `progressionOnActivityEvent.ts` (nested map, or legacy dotted top-level keys). */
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

async function payShownXpForRefusedLateFind(
  db: admin.firestore.Firestore,
  input: {
    userId: string;
    sessionId: string;
    eventId: string;
    payload: Record<string, unknown> | null | undefined;
  }
): Promise<void> {
  // This payload never went through the resolver's sanitize pass: strip a child's hour here too.
  const payload = { ...(input.payload ?? {}) };
  if (payload[PK.xpLocalHour] !== undefined) {
    const user = await db.collection("users").doc(input.userId).get();
    if (isChildAccountUserData(user.data())) delete payload[PK.xpLocalHour];
  }
  const planned = shownFindXpComponentsForRefusedLateFind({
    uid: input.userId,
    sessionId: input.sessionId,
    payload,
  });
  if (planned.length === 0) {
    return; // never shown on the device: nothing to honour
  }

  // SRS L140: on a thinned record an old per-find mark is only in its payment document. Asked
  // here, BEFORE the transaction and outside it (see `progressRecordThinning.ts`).
  const plannedKeys = planned.map((c) => c.scopeKey);
  const answers = await askPaymentDocuments(db, input.userId, plannedKeys);

  await db.runTransaction(async (tx) => {
    const ref = db.collection("user_progression").doc(input.userId);
    const doc = await tx.get(ref);
    const docData = (doc.data() || {}) as Record<string, unknown>;
    const applied = getMergedStringKeyMap(docData, "appliedProgressionEvents");
    if (applied && applied[input.eventId] != null) {
      return; // this refused find was already reconciled (a retry)
    }
    const scopesMap = scopesWithPaidMarks(
      docData,
      getMergedStringKeyMap(docData, "appliedProgressionScopes") || {},
      plannedKeys,
      answers
    );
    const fresh = planned.filter((c) => scopesMap[c.scopeKey] == null);

    const update: Record<string, unknown> = {
      schemaVersion: 1,
      lastUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
      appliedProgressionEvents: {
        [input.eventId]: admin.firestore.FieldValue.serverTimestamp(),
      },
    };

    if (fresh.length > 0) {
      let totalXp = 0;
      let acceptedRegionFindCount = 0;
      const newScopes: Record<string, admin.firestore.FieldValue> = {};
      const grantInputs: XpGrantWriteInput[] = [];
      for (const c of fresh) {
        totalXp += c.amount;
        acceptedRegionFindCount += c.acceptedRegionFindCount ?? 0;
        newScopes[c.scopeKey] = admin.firestore.FieldValue.serverTimestamp();
        grantInputs.push({
          grantId: activityEventComponentXpGrantId(input.userId, input.eventId, c.scopeKey),
          amount: c.amount,
          reason: c.reason,
          sourceType: "activity_event",
          sourceId: input.eventId,
          idempotencyKey: c.scopeKey,
          sessionId: input.sessionId,
        });
      }
      // All grant reads complete before any write in this transaction.
      await stageXpGrantsIfAbsent(tx, db, input.userId, grantInputs);
      update.appliedProgressionScopes = newScopes;
      update.totalXp = admin.firestore.FieldValue.increment(totalXp);
      if (acceptedRegionFindCount !== 0) {
        update.acceptedRegionFindCount = admin.firestore.FieldValue.increment(acceptedRegionFindCount);
      }
      const facts = achievementFactsUpdate(
        docData.achievementFacts,
        factGrantsToApply(planned, scopesMap)
      );
      if (facts) update.achievementFacts = facts;
    }

    warnIfRecordIsLarge(input.userId, docData, [input.eventId, ...fresh.map((c) => c.scopeKey)]);
    tx.set(ref, update, { merge: true });
  });
}
