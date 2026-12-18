import * as functions from "firebase-functions/v1";
import * as admin from "firebase-admin";
import { writeAuditLog } from "./audit";
import { normalizeClientMetadata } from "./clientMetadata";
import { enforcedCallable } from "./callableOptions";
import { isUncredentialedCaller } from "./callableAuth";
import { stampSignUpDateBestEffort } from "./signUpDate";
import {
  FOUNDER_TAG,
  decideFounderGrant,
  parseFounderProgramConfig,
} from "./founderEntitlementCore";

const db = admin.firestore();

/**
 * Founder for accounts with a sign-in method. SRS L96 (owner 2026-12-16): a CHILD gets the
 * "founder" tag at parental consent instead, in `commitGuardianConfirmation`
 * (consentRequests.ts), when the programme is running at the consent's time. Not through this
 * callable: it still refuses callers with no sign-in method (a consented child is anonymous, a
 * transferred child holds a custom token). Both read the same app_config/founder_program
 * record with the same parse and rule.
 *
 * SRS L109: this call also sets the sign-up date (signUpDate.ts), seconds after the sign-up,
 * before the Founder decision and whatever the programme's state. It must stay if the
 * programme ends.
 */
export const ensureFounderEntitlementIfEligible = enforcedCallable(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "User must be authenticated");
  }

  // FR-84 (F-41): `isUncredentialedCaller` counts a custom-token session as uncredentialed
  // alongside anonymous. A transferred child arrives holding a custom token; without this the
  // device swap would have quietly made them founder-eligible. Monetization behavior is
  // therefore UNCHANGED for every population — a child was ineligible before the transfer and
  // stays ineligible after it. The `reason` slug stays "anonymous" so the existing analytics
  // and audit consumers keep classifying this outcome exactly as they do today.
  // L96 (owner 2026-12-16): children now get Founder at consent instead (see the header).
  if (isUncredentialedCaller(context)) {
    return { outcome: "ineligible", reason: "anonymous" };
  }

  const userId = context.auth.uid;
  await stampSignUpDateBestEffort(db, context, "ensureFounderEntitlementIfEligible");
  const clientMetadata = normalizeClientMetadata(data?.clientMetadata);
  const userRef = db.collection("users").doc(userId);
  const configRef = db.collection("app_config").doc("founder_program");

  const outcome = await db.runTransaction(async (tx) => {
    const [userSnap, configSnap] = await Promise.all([tx.get(userRef), tx.get(configRef)]);
    const programConfig = parseFounderProgramConfig(configSnap.data());
    const decision = decideFounderGrant({
      userData: userSnap.data(),
      programConfig,
    });

    if (decision.outcome === "alreadyGranted") {
      return { outcome: "alreadyGranted" as const, reason: "already_granted" };
    }

    if (decision.outcome === "programDisabled") {
      return { outcome: "skipped" as const, reason: "program_disabled" };
    }

    if (decision.outcome === "programEnded") {
      return { outcome: "skipped" as const, reason: "program_ended" };
    }

    tx.set(
      userRef,
      {
        entitlementTags: admin.firestore.FieldValue.arrayUnion(FOUNDER_TAG),
        lastUpdated: admin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true }
    );

    return { outcome: "granted" as const, reason: "granted" };
  });

  if (outcome.outcome === "granted") {
    await writeAuditLog({
      eventType: "founder_entitlement_granted",
      actorId: userId,
      subjectType: "user",
      subjectId: userId,
      clientMetadata,
    });
  }

  return outcome;
});
