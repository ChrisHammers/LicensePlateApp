/**
 * The nightly finisher for closings that stopped half-way (owner 2026-12-05, SRS L27 (b)),
 * run by `finishInterruptedClosings` in retention.ts. Not part of the detection-only consent
 * check (`reconcileParentalConsentRecords`).
 *
 * FAMILIES: a family whose `closing` mark (familyClosing.ts) is older than an hour. A normal
 * close takes seconds, so such a mark means the close stopped and nobody retried it (for
 * example `onAuthUserDeleted`, which no person repeats). Before any write the mark must be
 * PROVED from server-only facts (the fake-mark guard): status "active", `creatorId` equal to
 * the mark's `creatorId`, and the creator's member row with role "creator". No client can
 * write a member row, so a family made by a changed app fails the proof: no write, no e-mail,
 * only its id in one log line. For a proved family the job counts the attempt FIRST (so a
 * time-out still counts), then finishes with part 1's steps in the owner's order: each
 * remaining child's single write, then the close and unmark. The close shape and the audit
 * rows' actor, role, method and reason come from the mark (C9); clientMetadata is null.
 *
 * ACCOUNTS: REPORT ONLY. An account whose "deletion started" mark is older than a day is
 * listed. This job never deletes an account and never deletes an Auth user.
 *
 * THE ALERT E-MAIL to support@roadtriproyale.com: at most one per night, sent after the
 * FIRST failed night, naming only items with no alert stamp yet; after a successful send the
 * items are stamped (`closing.alertSentAtMillis`, `users/{uid}.pendingDeletionAlertSentAtMillis`)
 * and later nights write only the ERROR log line. COUNTS ONLY: no account id, no family id, no
 * name, no address. The ids go to the server log line only (RETENTION_POLICY.md row 21).
 * The log line is written before the send, so a send failure never hides it, and the e-mail
 * goes out as soon as the night's failures are known (C7). Two runs at the same second may
 * send the e-mail twice; that is accepted (V10). The WRITES stay safe under two runners,
 * because every step of part 1 is a guarded transaction (C3).
 */

import * as functions from "firebase-functions/v1";
import * as admin from "firebase-admin";
import {
  FAMILY_CLOSING_FIELD,
  closeFamilyInOwnerOrder,
  closingMarkIsProven,
  closeShapeForMethod,
  familyClosingMarkFromData,
  type FamilyClosingMark,
} from "./familyClosing";
import { applyWelcomeEmailSubjectLabel } from "./welcomeEmailCore";

type Firestore = admin.firestore.Firestore;
type Data = admin.firestore.DocumentData;

export const SUPPORT_ALERT_ADDRESS = "support@roadtriproyale.com";
export const FAMILY_CLOSING_STALE_MILLIS = 60 * 60 * 1000;
export const ACCOUNT_DELETION_STALE_MILLIS = 24 * 60 * 60 * 1000;
export const ACCOUNT_DELETION_ALERT_FIELD = "pendingDeletionAlertSentAtMillis";
/** Families not started after this much of the run wait for the next night (C7). */
export const FAMILY_FINISH_BUDGET_MILLIS = 6 * 60 * 1000;

/** The exact log texts an operator searches for. */
export const STUCK_LOG_TEXT = "L27 interrupted closings: STUCK";
export const UNPROVED_LOG_TEXT = "L27 interrupted closings: unproved closing mark";
export const NOT_ATTEMPTED_LOG_TEXT = "L27 interrupted closings: not attempted tonight";
export const ALERT_NOT_SENT_LOG_TEXT = "L27 interrupted closings: alert e-mail not sent";

export interface StuckFamily {
  familyId: string;
  attempts: number;
  ageMillis: number;
  alerted: boolean;
}

export interface StuckAccount {
  userId: string;
  ageMillis: number;
  alerted: boolean;
}

export interface InterruptedClosingsResult {
  finishedFamilyIds: string[];
  stuckFamilies: StuckFamily[];
  unprovedFamilyIds: string[];
  notAttemptedFamilyIds: string[];
  stuckAccounts: StuckAccount[];
  alert: "none_needed" | "sent" | "missing_secret" | "send_failed";
}

export interface InterruptedClosingsDeps {
  nowMillis: number;
  /** Elapsed-time clock for the family budget; defaults to `Date.now`. */
  clock?: () => number;
  envLabel: string;
  apiKey: string;
  from: string;
  sendEmail: (params: {
    apiKey: string;
    from: string;
    to: string;
    subject: string;
    html: string;
    text: string;
  }) => Promise<unknown>;
  logger?: { info: (...args: unknown[]) => void; error: (...args: unknown[]) => void };
}

/**
 * The proof and the attempt count, in one transaction. Returns the mark when proved (and
 * counts the attempt), or null when the family is not a real stuck close.
 */
async function proveAndCountAttempt(
  db: Firestore,
  familyId: string
): Promise<{ mark: FamilyClosingMark; attempts: number; alerted: boolean } | null> {
  const familyRef = db.collection("families").doc(familyId);
  return db.runTransaction(async (transaction) => {
    const family = await transaction.get(familyRef);
    const data = family.data();
    const mark = familyClosingMarkFromData(data);
    if (!family.exists || mark === null || data?.status !== "active") return null;
    if (!(await closingMarkIsProven(transaction, familyRef, data, mark))) return null;

    const raw = data[FAMILY_CLOSING_FIELD] as Data;
    const attempts = (typeof raw.nightlyAttempts === "number" ? raw.nightlyAttempts : 0) + 1;
    transaction.update(familyRef, { [FAMILY_CLOSING_FIELD]: { ...raw, nightlyAttempts: attempts } });
    return { mark, attempts, alerted: typeof raw.alertSentAtMillis === "number" };
  });
}

function hours(millis: number): number {
  return Math.floor(millis / (60 * 60 * 1000));
}

/** Counts only: no account id, no family id, no name, no address (except the recipient's). */
export function buildInterruptedClosingsAlert(
  families: StuckFamily[],
  accounts: StuckAccount[],
  envLabel: string
): { subject: string; text: string; html: string } {
  const subject = applyWelcomeEmailSubjectLabel(
    "RoadTrip Royale: unfinished family closings or account deletions",
    envLabel
  );
  const lines = [
    "The nightly job finishInterruptedClosings found work that did not finish.",
    "",
    `Family closings still unfinished after the night's attempt: ${families.length}`,
  ];
  if (families.length > 0) {
    lines.push(
      `  Nightly attempts so far, per family: ${families.map((f) => f.attempts).join(", ")}`,
      `  Oldest closing started ${hours(Math.max(...families.map((f) => f.ageMillis)))} hours ago`
    );
  }
  lines.push(`Account deletions started more than a day ago and not finished: ${accounts.length}`);
  if (accounts.length > 0) {
    lines.push(
      `  Oldest deletion started ${hours(Math.max(...accounts.map((a) => a.ageMillis)))} hours ago`,
      "  (The job only reports these. It never deletes an account.)"
    );
  }
  lines.push(
    "",
    "This e-mail holds counts only. The ids are in the server log (Google Cloud Logging, kept 30 days).",
    `Search the log for: "${STUCK_LOG_TEXT}"`,
    "Each item is in this e-mail once. Later nights write the log line only."
  );
  const text = lines.join("\n");
  const escaped = text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
  return { subject, text, html: `<pre>${escaped}</pre>` };
}

export async function finishInterruptedClosingsPass(
  db: Firestore,
  deps: InterruptedClosingsDeps
): Promise<InterruptedClosingsResult> {
  const logger = deps.logger ?? functions.logger;
  const clock = deps.clock ?? Date.now;
  const runStartedAt = clock();
  const result: InterruptedClosingsResult = {
    finishedFamilyIds: [],
    stuckFamilies: [],
    unprovedFamilyIds: [],
    notAttemptedFamilyIds: [],
    stuckAccounts: [],
    alert: "none_needed",
  };

  // ---- Accounts first: one read, report only.
  const accounts = await db
    .collection("users")
    .where("pendingDeletionRequestedAtMillis", "<", deps.nowMillis - ACCOUNT_DELETION_STALE_MILLIS)
    .get();
  for (const user of accounts.docs) {
    const data = user.data() ?? {};
    result.stuckAccounts.push({
      userId: user.id,
      ageMillis: deps.nowMillis - (data.pendingDeletionRequestedAtMillis as number),
      alerted: typeof data[ACCOUNT_DELETION_ALERT_FIELD] === "number",
    });
  }

  // ---- Families: prove, count, finish in the owner's order.
  const families = await db
    .collection("families")
    .where(`${FAMILY_CLOSING_FIELD}.startedAtMillis`, "<", deps.nowMillis - FAMILY_CLOSING_STALE_MILLIS)
    .get();
  for (const family of families.docs) {
    const familyId = family.id;
    if (clock() - runStartedAt > FAMILY_FINISH_BUDGET_MILLIS) {
      result.notAttemptedFamilyIds.push(familyId);
      continue;
    }
    const startedAtMillis = family.data()?.[FAMILY_CLOSING_FIELD]?.startedAtMillis as number;
    let proved: Awaited<ReturnType<typeof proveAndCountAttempt>> = null;
    try {
      proved = await proveAndCountAttempt(db, familyId);
      if (proved === null) {
        result.unprovedFamilyIds.push(familyId);
        continue;
      }
      const { mark } = proved;
      await closeFamilyInOwnerOrder(
        db,
        familyId,
        {
          reason: mark.reason,
          method: mark.method,
          actorId: mark.actorId,
          actorRole: mark.actorRole,
          creatorId: mark.creatorId,
        },
        {
          shape: closeShapeForMethod(mark.method),
          clientMetadata: null,
          // C1: only "Delete family" ran the live-trip sweep; the deletion paths do not (later).
          sweepLiveTrips: mark.method === "inactivate_family",
        }
      );
    } catch (error) {
      logger.error("L27 interrupted closings: finishing a family failed", { familyId, error });
    }
    if (proved === null) {
      // The proof itself threw: the family is not known to be real, so no e-mail for it.
      result.unprovedFamilyIds.push(familyId);
      continue;
    }
    let stillMarked = true;
    try {
      const after = await db.collection("families").doc(familyId).get();
      stillMarked = familyClosingMarkFromData(after.data()) !== null;
    } catch (error) {
      logger.error("L27 interrupted closings: reading a family after its attempt failed", {
        familyId,
        error,
      });
    }
    if (!stillMarked) {
      result.finishedFamilyIds.push(familyId);
    } else {
      result.stuckFamilies.push({
        familyId,
        attempts: proved.attempts,
        ageMillis: deps.nowMillis - startedAtMillis,
        alerted: proved.alerted,
      });
    }
  }

  if (result.unprovedFamilyIds.length > 0) {
    logger.info(`${UNPROVED_LOG_TEXT} (no write, no e-mail)`, {
      familyIds: result.unprovedFamilyIds,
    });
  }
  if (result.notAttemptedFamilyIds.length > 0) {
    logger.error(`${NOT_ATTEMPTED_LOG_TEXT} (time budget; tried again next night)`, {
      familyIds: result.notAttemptedFamilyIds,
    });
  }
  if (result.stuckFamilies.length === 0 && result.stuckAccounts.length === 0) {
    return result;
  }

  // ---- The ERROR log line first (ids here only), then the e-mail (C7).
  logger.error(STUCK_LOG_TEXT, {
    families: result.stuckFamilies,
    accounts: result.stuckAccounts,
  });

  const newFamilies = result.stuckFamilies.filter((f) => !f.alerted);
  const newAccounts = result.stuckAccounts.filter((a) => !a.alerted);
  if (newFamilies.length === 0 && newAccounts.length === 0) {
    return result;
  }
  const apiKey = deps.apiKey.trim();
  const from = deps.from.trim();
  if (!apiKey || !from) {
    result.alert = "missing_secret";
    logger.error(`${ALERT_NOT_SENT_LOG_TEXT}: missing RESEND_API_KEY or WELCOME_EMAIL_FROM`);
    return result;
  }
  const content = buildInterruptedClosingsAlert(newFamilies, newAccounts, deps.envLabel);
  try {
    await deps.sendEmail({ apiKey, from, to: SUPPORT_ALERT_ADDRESS, ...content });
  } catch (error) {
    result.alert = "send_failed";
    logger.error(`${ALERT_NOT_SENT_LOG_TEXT}: the send failed; tried again next night`, { error });
    return result;
  }
  result.alert = "sent";

  // ---- The stamps, only after a successful send. Each only while its mark is still there.
  // A failed stamp only means that item is in the next night's e-mail again.
  const stamp = async (id: string, write: () => Promise<void>) => {
    try {
      await write();
    } catch (error) {
      logger.error("L27 interrupted closings: alert stamp failed", { id, error });
    }
  };
  for (const stuck of newFamilies) {
    const ref = db.collection("families").doc(stuck.familyId);
    await stamp(stuck.familyId, () =>
      db.runTransaction(async (transaction) => {
        const raw = (await transaction.get(ref)).data()?.[FAMILY_CLOSING_FIELD];
        if (!raw || typeof raw !== "object") return;
        transaction.update(ref, {
          [FAMILY_CLOSING_FIELD]: { ...(raw as Data), alertSentAtMillis: deps.nowMillis },
        });
      })
    );
  }
  for (const stuck of newAccounts) {
    const ref = db.collection("users").doc(stuck.userId);
    await stamp(stuck.userId, () =>
      db.runTransaction(async (transaction) => {
        const user = await transaction.get(ref);
        if (!user.exists || user.data()?.pendingDeletionRequestedAtMillis == null) return;
        transaction.update(ref, { [ACCOUNT_DELETION_ALERT_FIELD]: deps.nowMillis });
      })
    );
  }
  return result;
}
