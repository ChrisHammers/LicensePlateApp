/**
 * SRS L96 (owner 2026-12-16): consents that went through without the Founder decision.
 *
 * `commitGuardianConfirmation` (consentRequests.ts) reads the Founder programme record
 * (app_config/founder_program) to decide whether the child also gets the "founder" tag. If
 * that read or its parse fails, the consent still commits, without the tag ("Agreed, founder
 * program can fail."), and support has to add the tag by hand.
 *
 * THE MARK. The same transaction as the consent writes `founder_consent_failures/{id}`, where
 * the id is the consent request id ("Maybe hold it against the consent id"). It holds the
 * consent's time and an error code from a fixed list, nothing else: no account id, no family
 * id, no error text (the text can hold a document path). Not on the consent request document
 * itself: that document is deleted as soon as its follow-up notice has gone out (24 hours
 * after the consent) and its link has lapsed (72 hours after the request), which can be
 * minutes after the nightly e-mail, so the owner could open the console and find nothing.
 * The mark stays until the owner has fixed the child and deletes it. Server-only: no rule in
 * firestore.rules matches the collection, so every client read and write is refused.
 *
 * THE LOG LINE at the failure: the error code and the consent's time only, no id of any kind.
 * The mark in the database is the record.
 *
 * THE NIGHTLY E-MAIL. The scheduled `finishInterruptedClosings` (retention.ts) runs this
 * pass AFTER its closings pass, in its own try/catch and time budget, so it can never stop or
 * delay that pass. The same parts as the closings alert (interruptedClosings.ts): the same
 * address, sender and subject label ("Since we already do email alerts I believe, I would
 * liek to keep that pattern."). COUNTS ONLY: no account id, no family id, no consent id, no
 * name, no address, no error text ("I don't want the account id in the email."). Each mark is
 * in one e-mail only: after a successful send each counted mark is stamped; a failed send
 * leaves them for the next night.
 */

import * as functions from "firebase-functions/v1";
import * as admin from "firebase-admin";
import { SUPPORT_ALERT_ADDRESS } from "./interruptedClosings";
import { applyWelcomeEmailSubjectLabel } from "./welcomeEmailCore";

type Firestore = admin.firestore.Firestore;

export const FOUNDER_CONSENT_FAILURES_COLLECTION = "founder_consent_failures";
/** The consent's own time (the guardian's click), in milliseconds. */
export const FOUNDER_DECISION_FAILED_AT_FIELD = "founderDecisionFailedAtMillis";
/** One of FOUNDER_DECISION_ERROR_CODES. */
export const FOUNDER_DECISION_ERROR_CODE_FIELD = "founderDecisionErrorCode";
/** Stamped after the nightly e-mail that counted this mark went out. */
export const FOUNDER_ALERT_SENT_AT_FIELD = "founderAlertSentAtMillis";

/** The fixed list of codes; never the raw error text. */
export const FOUNDER_DECISION_ERROR_CODES = ["read_failed", "parse_failed"] as const;
export type FounderDecisionErrorCode = (typeof FOUNDER_DECISION_ERROR_CODES)[number];

/** The exact log texts an operator searches for. */
export const FOUNDER_DECISION_FAILED_LOG_TEXT =
  "L96 founder at consent: consent went through without the Founder decision";
export const FOUNDER_FAILURES_FOUND_LOG_TEXT =
  "L96 founder at consent: nightly count of consents without the Founder decision";
export const FOUNDER_FAILURES_ALERT_NOT_SENT_LOG_TEXT =
  "L96 founder at consent: alert e-mail not sent";
export const FOUNDER_FAILURES_PASS_FAILED_LOG_TEXT =
  "L96 founder at consent: nightly pass did not finish";

/** The by-hand duty the e-mail names (proposed for MANUAL_DUTIES.md, section D). */
export const FOUNDER_AT_CONSENT_DUTY_NAME =
  "A consent that went through without the Founder decision";

/** The nightly pass's own budget; the closings pass has already finished when it starts. */
export const FOUNDER_FAILURES_BUDGET_MILLIS = 60 * 1000;

/** The mark's fields, written in the consent's transaction. */
export function founderDecisionFailureMark(
  errorCode: FounderDecisionErrorCode,
  consentAtMillis: number
): Record<string, unknown> {
  return {
    [FOUNDER_DECISION_FAILED_AT_FIELD]: consentAtMillis,
    [FOUNDER_DECISION_ERROR_CODE_FIELD]: errorCode,
  };
}

/** The one log line at the failure: the code and the consent's time, no id. */
export function logFounderDecisionFailedAtConsent(
  errorCode: FounderDecisionErrorCode,
  consentAtMillis: number,
  logger: { error: (...args: unknown[]) => void } = functions.logger
): void {
  logger.error(FOUNDER_DECISION_FAILED_LOG_TEXT, {
    errorCode,
    consentAt: new Date(consentAtMillis).toISOString(),
  });
}

export interface FounderFailuresDeps {
  nowMillis: number;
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

export interface FounderFailuresResult {
  /** Marks with no alert stamp yet, counted tonight. */
  counted: number;
  alert: "none_needed" | "sent" | "missing_secret" | "send_failed";
  stamped: number;
}

interface CountedMark {
  ref: admin.firestore.DocumentReference;
  ageMillis: number;
  errorCode: string;
}

function hours(millis: number): number {
  return Math.floor(millis / (60 * 60 * 1000));
}

function errorCodeTally(marks: Array<{ errorCode: string }>): string {
  const tally = new Map<string, number>();
  for (const mark of marks) tally.set(mark.errorCode, (tally.get(mark.errorCode) ?? 0) + 1);
  return [...tally.entries()]
    .sort(([a], [b]) => a.localeCompare(b))
    .map(([code, count]) => `${code} ${count}`)
    .join(", ");
}

/** Counts only: no account id, no family id, no consent id, no error text. */
export function buildFounderFailuresAlert(
  marks: Array<{ ageMillis: number; errorCode: string }>,
  envLabel: string
): { subject: string; text: string; html: string } {
  const subject = applyWelcomeEmailSubjectLabel(
    "RoadTrip Royale: consents that went through without the Founder decision",
    envLabel
  );
  const lines = [
    "The nightly job finishInterruptedClosings found parental consents that went through",
    "while the Founder programme record could not be read, so the child did not get the",
    '"founder" tag.',
    "",
    `Consents without the Founder decision: ${marks.length}`,
    `  Oldest one went through ${hours(Math.max(...marks.map((m) => m.ageMillis)))} hours ago`,
    `  Error codes: ${errorCodeTally(marks)}`,
    "",
    "This e-mail holds counts only. Each consent has a mark in the database:",
    `  Firestore collection "${FOUNDER_CONSENT_FAILURES_COLLECTION}", one document per consent`,
    `  request (the document id is the consent request id), field "${FOUNDER_DECISION_FAILED_AT_FIELD}".`,
    `What to do: the by-hand duty "${FOUNDER_AT_CONSENT_DUTY_NAME}" in MANUAL_DUTIES.md.`,
    "Each item is in this e-mail once. A mark stays until it is deleted after the fix.",
  ];
  const text = lines.join("\n");
  const escaped = text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
  return { subject, text, html: `<pre>${escaped}</pre>` };
}

export async function alertFounderAtConsentFailuresPass(
  db: Firestore,
  deps: FounderFailuresDeps
): Promise<FounderFailuresResult> {
  const logger = deps.logger ?? functions.logger;
  const result: FounderFailuresResult = { counted: 0, alert: "none_needed", stamped: 0 };

  // The collection holds only marks not yet fixed, so it stays small: read it whole (no index).
  const snapshot = await db.collection(FOUNDER_CONSENT_FAILURES_COLLECTION).get();
  const counted: CountedMark[] = [];
  for (const doc of snapshot.docs) {
    const data = doc.data() ?? {};
    const failedAt = data[FOUNDER_DECISION_FAILED_AT_FIELD];
    if (typeof failedAt !== "number" || typeof data[FOUNDER_ALERT_SENT_AT_FIELD] === "number") {
      continue;
    }
    const code = data[FOUNDER_DECISION_ERROR_CODE_FIELD];
    counted.push({
      ref: doc.ref,
      ageMillis: Math.max(0, deps.nowMillis - failedAt),
      // Only a code from the fixed list goes into the e-mail; anything else is "unknown".
      errorCode: (FOUNDER_DECISION_ERROR_CODES as readonly unknown[]).includes(code)
        ? (code as string)
        : "unknown",
    });
  }
  result.counted = counted.length;
  if (counted.length === 0) return result;

  // The ERROR log line first (counts only, like the e-mail), then the e-mail.
  logger.error(FOUNDER_FAILURES_FOUND_LOG_TEXT, {
    count: counted.length,
    oldestAgeHours: hours(Math.max(...counted.map((m) => m.ageMillis))),
    errorCodes: errorCodeTally(counted),
  });

  const apiKey = deps.apiKey.trim();
  const from = deps.from.trim();
  if (!apiKey || !from) {
    result.alert = "missing_secret";
    logger.error(`${FOUNDER_FAILURES_ALERT_NOT_SENT_LOG_TEXT}: missing RESEND_API_KEY or WELCOME_EMAIL_FROM`);
    return result;
  }
  const content = buildFounderFailuresAlert(counted, deps.envLabel);
  try {
    await deps.sendEmail({ apiKey, from, to: SUPPORT_ALERT_ADDRESS, ...content });
  } catch {
    // No error text: a provider message could echo the content back.
    result.alert = "send_failed";
    logger.error(`${FOUNDER_FAILURES_ALERT_NOT_SENT_LOG_TEXT}: the send failed; tried again next night`);
    return result;
  }
  result.alert = "sent";

  // The stamps, only after a successful send, and only on a mark that is still there. A
  // failed stamp only means that mark is in the next night's e-mail again.
  for (const mark of counted) {
    try {
      const stamped = await db.runTransaction(async (transaction) => {
        const fresh = await transaction.get(mark.ref);
        if (!fresh.exists || typeof fresh.data()?.[FOUNDER_ALERT_SENT_AT_FIELD] === "number") {
          return false;
        }
        transaction.update(mark.ref, { [FOUNDER_ALERT_SENT_AT_FIELD]: deps.nowMillis });
        return true;
      });
      if (stamped) result.stamped += 1;
    } catch {
      logger.error(`${FOUNDER_FAILURES_ALERT_NOT_SENT_LOG_TEXT}: a stamp failed; that mark is sent again`);
    }
  }
  return result;
}

/**
 * The pass as the nightly job runs it: never throws, never waits longer than its budget.
 * `readDeps` is called inside the guard, so a secret that cannot be read only ends this pass.
 * A run cut short by the budget leaves the marks unstamped: they are in the next night's
 * e-mail (at worst once more), never lost.
 */
export async function runFounderAtConsentFailuresPassWithinBudget(
  db: Firestore,
  readDeps: () => FounderFailuresDeps,
  budgetMillis: number = FOUNDER_FAILURES_BUDGET_MILLIS,
  logger: { error: (...args: unknown[]) => void } = functions.logger
): Promise<FounderFailuresResult | "timed_out" | "failed"> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const timedOut = new Promise<"timed_out">((resolve) => {
    timer = setTimeout(() => resolve("timed_out"), budgetMillis);
  });
  try {
    const outcome = await Promise.race([
      Promise.resolve().then(() => alertFounderAtConsentFailuresPass(db, readDeps())),
      timedOut,
    ]);
    if (outcome === "timed_out") {
      logger.error(`${FOUNDER_FAILURES_PASS_FAILED_LOG_TEXT}: time budget`);
    }
    return outcome;
  } catch (error) {
    // The error's kind only: its message can hold a document path (a consent request id).
    logger.error(`${FOUNDER_FAILURES_PASS_FAILED_LOG_TEXT}: error`, {
      errorName: error instanceof Error ? error.name : typeof error,
    });
    return "failed";
  } finally {
    if (timer !== undefined) clearTimeout(timer);
  }
}
