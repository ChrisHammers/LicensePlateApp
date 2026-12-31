import * as functions from "firebase-functions/v1";
import * as admin from "firebase-admin";
import { writeAuditLog } from "./audit";
import { normalizeClientMetadata } from "./clientMetadata";
import { enforcedCallable } from "./callableOptions";
import { assertNotUnconsentedChild } from "./callableAuth";
import { achievementCatalogEntry } from "./achievementCatalogCore";
import {
  buildEvaluationContextFromFirestore,
  CandidateWire,
  EntitlementHintsWire,
  evaluateCandidateForSync,
  parseAchievementCandidates,
  planAchievementSyncTransaction,
} from "./syncUserAchievementUnlocksCore";
import { writeXpGrantIfAbsent } from "./xpGrantLedgerCore";
import {
  EVALUATORS_READING_FIND_MARKS,
  evaluateAchievement,
  type AchievementEvaluationContext,
} from "./achievementProgressCore";
import { loadPaidFindMarks, recordIsThinned } from "./progressRecordThinning";

const db = admin.firestore();
const MAX_CANDIDATES = 20;

async function loadEvaluationContext(
  userId: string,
  entitlementHints: EntitlementHintsWire | undefined
) {
  const [progressionSnap, lifetimeSnap, userSnap] = await Promise.all([
    db.collection("user_progression").doc(userId).get(),
    db.collection("public_lifetime_stats").doc(userId).get(),
    db.collection("users").doc(userId).get(),
  ]);

  const progressionData = progressionSnap.data() ?? {};
  return {
    context: buildEvaluationContextFromFirestore(
      progressionData,
      lifetimeSnap.exists,
      lifetimeSnap.data(),
      userSnap.data() ?? {},
      entitlementHints
    ),
    // SRS L140: old per-find marks of this record are only in the payment documents.
    isThinned: recordIsThinned(progressionData),
  };
}

export const syncUserAchievementUnlocks = enforcedCallable(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "User must be authenticated");
  }

  const userId = context.auth.uid;
  await assertNotUnconsentedChild(db, userId); // COPPA FR-28
  const clientMetadata = normalizeClientMetadata(data?.clientMetadata);
  const entitlementHints = (data?.entitlementHints ?? undefined) as EntitlementHintsWire | undefined;
  const rawCandidates = Array.isArray(data?.candidates) ? (data.candidates as CandidateWire[]) : [];

  const parsed = parseAchievementCandidates(rawCandidates, MAX_CANDIDATES);
  if (!parsed.ok) {
    throw new functions.https.HttpsError(
      "invalid-argument",
      `At most ${MAX_CANDIDATES} achievement candidates are allowed`
    );
  }

  if (parsed.deduped.size === 0) {
    return { recordedIds: [], alreadySyncedIds: [], rejectedIds: [] };
  }

  const { context: recordContext, isThinned } = await loadEvaluationContext(userId, entitlementHints);
  /** The record's marks plus every per-find mark of the payment documents; loaded at most once. */
  let completeContext: AchievementEvaluationContext | null = null;
  const recordedIds: string[] = [];
  const alreadySyncedIds: string[] = [];
  const rejectedIds: string[] = [];

  for (const [achievementId, lastProgress] of parsed.deduped.entries()) {
    const achievementRef = db
      .collection("user_achievements")
      .doc(userId)
      .collection("achievements")
      .doc(achievementId);

    // SRS L140, S3. A milestone that counts per-find marks may read too low from a thinned
    // record. The marks only ever grow, so when the record alone reaches the goal nothing more
    // is read (a milestone earned in a current trip: its marks are young and all still there).
    // Below the goal: one that is already recorded stays recorded, is answered at once and costs
    // one read (the phone sends every unlocked milestone at each start); only one that is not
    // recorded yet loads the marks from the payment documents, once per call.
    let evaluationContext = recordContext;
    const findCounting = achievementCatalogEntry(achievementId);
    if (
      isThinned &&
      findCounting &&
      EVALUATORS_READING_FIND_MARKS.has(findCounting.evaluator) &&
      !evaluateAchievement(findCounting, recordContext).unlocked
    ) {
      if (!completeContext && (await achievementRef.get()).exists) {
        alreadySyncedIds.push(achievementId);
        continue;
      }
      completeContext ??= {
        ...recordContext,
        // A set: a mark still on the record is in its payment document as well.
        scopeKeys: [...new Set([...recordContext.scopeKeys, ...(await loadPaidFindMarks(db, userId))])],
      };
      evaluationContext = completeContext;
    }

    const candidate = evaluateCandidateForSync(
      achievementId,
      lastProgress,
      evaluationContext,
      achievementCatalogEntry
    );
    if (candidate.kind === "rejected") {
      rejectedIds.push(achievementId);
      continue;
    }

    const { entry, progressToStore } = candidate;
    const progressionRef = db.collection("user_progression").doc(userId);

    const outcome = await db.runTransaction(async (tx) => {
      const [existingAchievement, progressionDoc] = await Promise.all([
        tx.get(achievementRef),
        tx.get(progressionRef),
      ]);

      const plan = planAchievementSyncTransaction({
        userId,
        achievementId,
        entry,
        progressToStore,
        existingAchievementExists: existingAchievement.exists,
        existingAchievementData: existingAchievement.data(),
        progressionData: (progressionDoc.data() ?? {}) as Record<string, unknown>,
      });

      if (plan.outcome === "already_synced") {
        tx.set(
          achievementRef,
          { lastProgress: plan.achievementWrite.lastProgress },
          { merge: true }
        );
        return "already_synced" as const;
      }

      const achievementWrite: Record<string, unknown> = {
        schemaVersion: 1,
        achievementId: plan.achievementWrite.achievementId,
        unlockedAt: admin.firestore.FieldValue.serverTimestamp(),
        lastProgress: plan.achievementWrite.lastProgress,
        xpReward: plan.achievementWrite.xpReward,
      };

      const progressionWrite: Record<string, unknown> = {
        schemaVersion: 1,
        lastUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
      };

      if (plan.progressionWrite.shouldIncrementXp) {
        progressionWrite.totalXp = admin.firestore.FieldValue.increment(
          plan.progressionWrite.xpReward
        );
        progressionWrite.appliedProgressionScopes = {
          [plan.progressionWrite.scopeKey]: admin.firestore.FieldValue.serverTimestamp(),
        };
        await writeXpGrantIfAbsent(tx, db, userId, {
          grantId: plan.progressionWrite.scopeKey,
          amount: plan.progressionWrite.xpReward,
          reason: "achievement_unlock",
          sourceType: "achievement",
          sourceId: achievementId,
          idempotencyKey: plan.progressionWrite.scopeKey,
          achievementId,
          xpRewardAtGrant: plan.progressionWrite.xpReward,
        });
      }

      tx.set(achievementRef, achievementWrite, { merge: true });
      tx.set(progressionRef, progressionWrite, { merge: true });
      return "recorded" as const;
    });

    if (outcome === "recorded") {
      recordedIds.push(achievementId);
    } else {
      alreadySyncedIds.push(achievementId);
    }
  }

  if (recordedIds.length > 0) {
    await writeAuditLog({
      eventType: "user_achievement_unlocks_synced",
      actorId: userId,
      subjectType: "user",
      subjectId: userId,
      metadata: {
        recordedIds,
        alreadySyncedIds,
        rejectedIds,
      },
      clientMetadata,
    });
  }

  return { recordedIds, alreadySyncedIds, rejectedIds };
});
