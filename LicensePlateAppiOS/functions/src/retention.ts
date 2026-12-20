/**
 * Scheduled retention jobs — COPPA remediation FR-49 (audit G1).
 *
 * Every pass below is deterministic, idempotent, and bounded; each maps to one row of the
 * NP-3 schedule in `RETENTION_POLICY.md`, and `retentionPolicyParity.test.ts` fails the suite
 * if a window here and the written policy ever disagree. Two of them:
 *  - `purgeExpiredInvitesAndCodes` hard-deletes transient invite / share-code / device
 *    transfer-code rows whose expiry passed more than the grace period ago.
 *  - `purgeExpiredAuditLogs` deletes aged `audit_logs` rows except the permanently retained
 *    consent / lifecycle event types.
 *
 * These complement, and do not replace, the every-5-minutes status-flip pass in
 * `expiration.ts`: the UI depends on seeing "expired" invites and revoked share codes, so a
 * record is flipped first and deleted only after the grace period.
 *
 * See `retentionCore.ts` for the policy constants and for why these are jobs rather than
 * Firestore native TTL policies.
 */

import * as functions from "firebase-functions/v1";
import * as admin from "firebase-admin";
import { defineSecret, defineString } from "firebase-functions/params";
import {
  AUDIT_LOG_COLLECTION,
  AUDIT_LOG_RETENTION_MONTHS,
  EXPIRED_RECORD_DELETION_GRACE_DAYS,
  PURGEABLE_EXPIRY_COLLECTIONS,
  PurgeResult,
  auditRetentionCutoffMillis,
  expiredRecordDeletionCutoffMillis,
  isAuditRetentionExempt,
  purgeDocumentsOlderThan,
} from "./retentionCore";
import { currentRevenueCatApiKey } from "./accountDeletion";
import { reconcileConsentRecords, sweepExpiredConsentRequests } from "./consentRequests";
import { purgeFinishedConsentRequests } from "./admissionRequestRetention";
import {
  PROVISIONAL_CHILD_REDEMPTION_WINDOW_DAYS,
  provisionalChildDeletionCutoffMillis,
  sweepExpiredProvisionalChildAccounts,
} from "./provisionalChildAccounts";
import {
  revokedChildDeletionCutoffMillis,
  revokedChildRetentionDays,
  sweepAbandonedRevokedChildAccounts,
} from "./revokedChildRetention";
import {
  inactiveAccountDeletionCutoffMillis,
  inactiveAccountRetentionDays,
  sweepInactiveAccounts,
  sweepUndatedInactiveAccounts,
  undatedInactiveAccountRetentionDays,
} from "./inactiveAccountRetention";
import { finishInterruptedClosingsPass } from "./interruptedClosings";
import { runFounderAtConsentFailuresPassWithinBudget } from "./founderAtConsentFailures";
import { sendTransactionalEmail } from "./utils/email";
import {
  ageLocationPayloadsOnEndedTrips,
  locationPayloadAgingCutoffMillis,
  locationPayloadRetentionDays,
} from "./locationPayloadAging";

const db = admin.firestore();
// The two e-mail secrets, declared exactly as the welcome e-mail declares them.
const resendApiKey = defineSecret("RESEND_API_KEY");
const welcomeEmailFrom = defineSecret("WELCOME_EMAIL_FROM");
const alertEmailEnvLabel = defineString("WELCOME_EMAIL_ENV_LABEL", { default: "" });

// Midnight Pacific (= 3 AM Eastern) — owner-chosen fixed window, 2026-08-10.
const RETENTION_SCHEDULE = "0 0 * * *";
const RETENTION_TIME_ZONE = "America/Los_Angeles";
const RETENTION_TIMEOUT_SECONDS = 540;

/**
 * Hard-delete invites, share codes and device transfer codes (PURGEABLE_EXPIRY_COLLECTIONS)
 * whose `expiresAt` passed more than EXPIRED_RECORD_DELETION_GRACE_DAYS ago.
 */
export const purgeExpiredInvitesAndCodes = functions
  .runWith({ timeoutSeconds: RETENTION_TIMEOUT_SECONDS })
  .pubsub.schedule(RETENTION_SCHEDULE)
  .timeZone(RETENTION_TIME_ZONE)
  .onRun(async () => {
    const cutoffMillis = expiredRecordDeletionCutoffMillis(Date.now());
    const results: PurgeResult[] = [];

    for (const collection of PURGEABLE_EXPIRY_COLLECTIONS) {
      results.push(
        await purgeDocumentsOlderThan(db, {
          collection,
          timestampField: "expiresAt",
          cutoffMillis,
        })
      );
    }

    functions.logger.info("retention: purged expired invites, share codes and transfer codes", {
      graceDays: EXPIRED_RECORD_DELETION_GRACE_DAYS,
      cutoff: new Date(cutoffMillis).toISOString(),
      results,
    });

    return null;
  });

/**
 * COPPA FR-60(c) / FR-77 backstop: delete redemption-window child accounts that neither the
 * decline path nor the invite-expiry path got to, once they are older than
 * PROVISIONAL_CHILD_REDEMPTION_WINDOW_DAYS.
 *
 * The population this catches is small by design — the inline paths handle the normal
 * outcomes — and consists mainly of the "captain never answered" case, plus anything an
 * inline failure left behind.
 *
 * It CANNOT touch a sticky post-revocation child: those accounts lost their `childDeclaredAt`
 * marker at admission and carry `wasEverInFamily: true`, and the sweep requires the marker to
 * even see a document. Their own (12-month, OD-3) retention is a separate FR-77 class.
 */
export const purgeExpiredProvisionalChildAccounts = functions
  .runWith({ timeoutSeconds: RETENTION_TIMEOUT_SECONDS })
  .pubsub.schedule(RETENTION_SCHEDULE)
  .timeZone(RETENTION_TIME_ZONE)
  .onRun(async () => {
    const cutoffMillis = provisionalChildDeletionCutoffMillis(Date.now());

    const result = await sweepExpiredProvisionalChildAccounts(db, {
      cutoffMillis,
      // Uid-only audit actor: no parent or captain authorised this, the schedule did.
      actorId: "system_retention",
      revenueCatApiKey: currentRevenueCatApiKey(),
    });

    functions.logger.info("retention: swept redemption-window child accounts", {
      windowDays: PROVISIONAL_CHILD_REDEMPTION_WINDOW_DAYS,
      cutoff: new Date(cutoffMillis).toISOString(),
      result,
    });

    return null;
  });

/**
 * FR-63(c) / FR-77 second class — OD-3 (owner 2026-08-30): 12 months. Deletes
 * revoked-and-abandoned child accounts (guardianship ENDED longer ago than the window;
 * no live membership, no live join request) through the shared deletion machinery.
 * The parent's own FR-63(a) deletion offer stays the primary path; this is the
 * walked-away backstop §312.10 requires once keep-data exists.
 */
export const purgeAbandonedRevokedChildAccounts = functions
  .runWith({ timeoutSeconds: RETENTION_TIMEOUT_SECONDS })
  .pubsub.schedule(RETENTION_SCHEDULE)
  .timeZone(RETENTION_TIME_ZONE)
  .onRun(async () => {
    const windowDays = revokedChildRetentionDays();
    const cutoffMillis = revokedChildDeletionCutoffMillis(Date.now(), windowDays);

    const result = await sweepAbandonedRevokedChildAccounts(db, {
      cutoffMillis,
      // Uid-only audit actor: no parent authorised this, the OD-3 schedule did.
      actorId: "system_retention",
      revenueCatApiKey: currentRevenueCatApiKey(),
    });

    functions.logger.info("retention: OD-3 swept abandoned revoked child accounts", {
      windowDays,
      cutoff: new Date(cutoffMillis).toISOString(),
      result,
    });

    return null;
  });

/**
 * FR-77 / NP-3 row 11 — OD-3 (owner 2026-08-30): 36 months, ALL AGES. Deletes accounts with
 * no authenticated activity since the window, through the shared deletion machinery. The
 * first sweep skips anything with no login stamp (absent evidence), a parent-directed deletion
 * already in flight, or a live consent decision. See `inactiveAccountRetention.ts` for why the window is
 * measured per ACCOUNT and never per family.
 *
 * A second pass then runs `sweepUndatedInactiveAccounts`: the accounts the first sweep cannot
 * date (a profile with no login stamp, a sign-in record with no profile), measured on the
 * sign-in service's own clock, with a window never shorter than 36 months. It also runs on a
 * night the first sweep threw; that error is logged and is the run's result. If only the
 * second pass throws, the run fails with its error.
 */
export const purgeInactiveAccounts = functions
  .runWith({ timeoutSeconds: RETENTION_TIMEOUT_SECONDS })
  .pubsub.schedule(RETENTION_SCHEDULE)
  .timeZone(RETENTION_TIME_ZONE)
  .onRun(async () => {
    const windowDays = inactiveAccountRetentionDays();
    const cutoffMillis = inactiveAccountDeletionCutoffMillis(Date.now(), windowDays);

    let firstSweepFailure: { error: unknown } | null = null;
    try {
      const result = await sweepInactiveAccounts(db, {
        cutoffMillis,
        // Uid-only audit actor: no parent or user authorised this, the OD-3 schedule did.
        actorId: "system_retention",
        revenueCatApiKey: currentRevenueCatApiKey(),
      });

      functions.logger.info("retention: OD-3 swept inactive accounts", {
        windowDays,
        cutoff: new Date(cutoffMillis).toISOString(),
        result,
      });
    } catch (error) {
      firstSweepFailure = { error };
      functions.logger.error("retention: OD-3 inactive account sweep failed", {
        error: String(error),
      });
    }

    try {
      const undatedWindowDays = undatedInactiveAccountRetentionDays(windowDays);
      const undatedCutoffMillis = inactiveAccountDeletionCutoffMillis(
        Date.now(),
        undatedWindowDays
      );
      const undatedResult = await sweepUndatedInactiveAccounts(db, {
        cutoffMillis: undatedCutoffMillis,
        actorId: "system_retention",
        revenueCatApiKey: currentRevenueCatApiKey(),
      });
      // A pass that could not do its work is logged as an error, so it is not lost among the
      // nightly info lines: the refresh time is not delivered, or an account failed.
      const stuck = undatedResult.refreshTimeUnavailable || undatedResult.failedUids.length > 0;
      (stuck ? functions.logger.error : functions.logger.info)(
        "retention: OD-3 swept undated inactive accounts",
        {
          windowDays: undatedWindowDays,
          cutoff: new Date(undatedCutoffMillis).toISOString(),
          result: undatedResult,
        }
      );
    } catch (error) {
      if (!firstSweepFailure) throw error;
      functions.logger.error("retention: OD-3 undated inactive account pass failed", {
        error: String(error),
      });
    }

    if (firstSweepFailure) throw firstSweepFailure.error;
    return null;
  });

/**
 * FR-77 / NP-3 row 12 — OD-3 (owner 2026-08-30): 36 months. Strips the location payload keys
 * from `activity_events` on trips that ended longer ago than the window. The trip itself —
 * names, discoveries, scores — is retained with the account; only the place-trail ages out,
 * and the FR-28h server-stamped replay bookkeeping is preserved untouched.
 */
export const ageEndedTripLocationPayloads = functions
  .runWith({ timeoutSeconds: RETENTION_TIMEOUT_SECONDS })
  .pubsub.schedule(RETENTION_SCHEDULE)
  .timeZone(RETENTION_TIME_ZONE)
  .onRun(async () => {
    const windowDays = locationPayloadRetentionDays();
    const cutoffMillis = locationPayloadAgingCutoffMillis(Date.now(), windowDays);

    const result = await ageLocationPayloadsOnEndedTrips(db, { cutoffMillis });

    functions.logger.info("retention: OD-3 aged ended-trip location payloads", {
      windowDays,
      cutoff: new Date(cutoffMillis).toISOString(),
      result,
    });

    return null;
  });

/**
 * FR-59.1 / §312.5(c)(1): expire lapsed consent requests — "consent not obtained within a
 * reasonable time." Request deleted, join-request row retired (which lifts the FR-77
 * veto), and the provisional child deleted INLINE (owner ruling 2026-08-27: a
 * refused-by-silence child's footprint does not linger). Daily rather than the 5-minute
 * pass on that pass's own rule — deletion machinery stays out of it; the confirmation
 * endpoint enforces expiry in real time regardless, so the daily lag only delays cleanup,
 * never admits on a stale link.
 *
 * R5 (owner 2026-11-18): the same job then deletes every confirmed-request tombstone whose
 * link has expired, and finishes any final request an inline path left behind
 * (`purgeFinishedConsentRequests`). It runs second, so a request the sweep just expired is
 * already gone.
 */
export const expireLapsedConsentRequests = functions
  .runWith({ timeoutSeconds: RETENTION_TIMEOUT_SECONDS })
  .pubsub.schedule(RETENTION_SCHEDULE)
  .timeZone(RETENTION_TIME_ZONE)
  .onRun(async () => {
    const result = await sweepExpiredConsentRequests(db, Date.now());
    functions.logger.info("retention: expired lapsed consent requests", { result });
    const purge = await purgeFinishedConsentRequests(db, Date.now());
    functions.logger.info("retention: finished consent requests", { result: purge });
    return null;
  });

/**
 * §3.1.2 step 8 / FR-64 + FR-108(f)4: nightly reconcile. Re-derives FR-64's guarantee
 * from stored state — every consented child holds a sufficient consent record and (F-21)
 * a live core-granted guardianship outside the member_flag pending window, no frozen
 * scope is recorded as anything but unavailable, every confirmed email_plus grant got
 * its plus notice. Detection only; a finding is a loud
 * error log with uid/request-id-only payload, and FR-104 owns any enforcement.
 */
export const reconcileParentalConsentRecords = functions
  .runWith({ timeoutSeconds: RETENTION_TIMEOUT_SECONDS })
  .pubsub.schedule(RETENTION_SCHEDULE)
  .timeZone(RETENTION_TIME_ZONE)
  .onRun(async () => {
    const result = await reconcileConsentRecords(db, { nowMillis: Date.now() });
    const findingCount =
      result.missingRecord.length +
      result.belowRequiredLevel.length +
      result.plusNoticeAbandoned.length +
      result.plusNoticeOverdue.length +
      result.missingCoreScope.length +
      result.frozenScopeGranted.length;
    if (findingCount > 0) {
      functions.logger.error(
        "FR-64 reconcile FINDINGS: consented children without sufficient consent records or a live core-granted guardianship, frozen scopes not unavailable, or plus notices that never sent",
        { result }
      );
    } else {
      functions.logger.info("FR-64 reconcile clean", { result });
    }
    return null;
  });

/**
 * Delete `audit_logs` rows older than AUDIT_LOG_RETENTION_MONTHS, preserving the
 * consent / lifecycle event types listed in AUDIT_RETENTION_EXEMPT_EVENT_TYPES forever.
 */
export const purgeExpiredAuditLogs = functions
  .runWith({ timeoutSeconds: RETENTION_TIMEOUT_SECONDS })
  .pubsub.schedule(RETENTION_SCHEDULE)
  .timeZone(RETENTION_TIME_ZONE)
  .onRun(async () => {
    const cutoffMillis = auditRetentionCutoffMillis(Date.now());

    const result = await purgeDocumentsOlderThan(db, {
      collection: AUDIT_LOG_COLLECTION,
      timestampField: "createdAt",
      cutoffMillis,
      isExempt: (data) => isAuditRetentionExempt(data.eventType),
    });

    functions.logger.info("retention: purged aged audit logs", {
      retentionMonths: AUDIT_LOG_RETENTION_MONTHS,
      cutoff: new Date(cutoffMillis).toISOString(),
      result,
    });

    return null;
  });

/**
 * SRS L27 (b), owner 2026-12-05: finish family closings that stopped half-way (a mark older
 * than an hour, proved from server-only facts, finished in the owner's order), report account
 * deletions that stopped more than a day ago (report only: never deletes), and send ONE alert
 * e-mail (counts only) to support@roadtriproyale.com after the first failed night. Logic in
 * `interruptedClosings.ts`. Not part of the detection-only consent check above.
 *
 * SRS L96 (owner 2026-12-16): a SECOND pass, after the closings pass, counts the consents
 * that went through without the Founder decision and sends its own counts-only e-mail, and
 * then deletes the marks whose consent is more than 365 days old, at most 200 a night
 * (founderAtConsentFailures.ts, THE MARK'S END). It runs in `finally`, in its own guard and
 * time budget: it never throws and cannot stop, delay or change the closings pass, and it
 * still runs on a night the closings pass threw (that error is still the run's result).
 */
export const finishInterruptedClosings = functions
  .runWith({
    timeoutSeconds: RETENTION_TIMEOUT_SECONDS,
    secrets: [resendApiKey, welcomeEmailFrom],
  })
  .pubsub.schedule(RETENTION_SCHEDULE)
  .timeZone(RETENTION_TIME_ZONE)
  .onRun(async () => {
    try {
      const result = await finishInterruptedClosingsPass(db, {
        nowMillis: Date.now(),
        envLabel: alertEmailEnvLabel.value(),
        apiKey: resendApiKey.value(),
        from: welcomeEmailFrom.value(),
        sendEmail: (params) => sendTransactionalEmail(params),
      });
      functions.logger.info("retention: interrupted closings pass", {
        finished: result.finishedFamilyIds.length,
        stuckFamilies: result.stuckFamilies.length,
        unproved: result.unprovedFamilyIds.length,
        notAttempted: result.notAttemptedFamilyIds.length,
        stuckAccounts: result.stuckAccounts.length,
        alert: result.alert,
      });
    } finally {
      const founderPass = await runFounderAtConsentFailuresPassWithinBudget(db, () => ({
        nowMillis: Date.now(),
        envLabel: alertEmailEnvLabel.value(),
        apiKey: resendApiKey.value(),
        from: welcomeEmailFrom.value(),
        sendEmail: (params) => sendTransactionalEmail(params),
      }));
      functions.logger.info("retention: founder at consent failures pass", {
        result: founderPass,
      });
    }
    return null;
  });
