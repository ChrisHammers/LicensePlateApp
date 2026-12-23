/**
 * FR-59/FR-59.1 email_plus — the consent-request lifecycle's Firestore/HTTP half
 * (§3.1.2 steps 1–4).
 *
 * Flow: `approveFamilyJoinRequest_CaptainStep` (family.ts) validates everything it
 * always validated, then — for a CHILD grant only — calls `createConsentRequestForApproval`
 * instead of admitting. The onCreate trigger emails the guardian the NP-1 direct notice
 * with a single-use link. `confirmParentalConsent` (this codebase's first `onRequest`)
 * commits the FR-64 single transaction: consent record + guardianship + membership +
 * `activeFamilyId` together, or nothing. ≥24h later, `deliverConsentPlusNotices` sends
 * the method's second notice (the "plus") with the revocation path.
 *
 * AUTHORITY: the server-only `consent_requests` document. Row status is display —
 * clients can write row status strings (rules `hasOnly(["status","resolvedAt"])`), so
 * nothing here ever trusts it.
 *
 * §312.5(c)(1) LIFECYCLE OF THE GUARDIAN'S ADDRESS (decided 2026-08-27): the email is
 * retained THROUGH confirmation and purged when the plus notice sends (or the request
 * expires / is superseded / notice delivery is abandoned). Rationale: the plus notice
 * is part of the email_plus method itself, so the address is still serving its
 * consent purpose until that notice goes out — and it must reach the SAME address
 * that confirmed; re-resolving at send time could deliver the revocation notice to a
 * different inbox than the one that clicked the link.
 *
 * R5 (owner 2026-11-18) extends that to the whole document: once a request is final and
 * its last duty is done, everything that names a person or a family goes with the
 * address. An expired or superseded request is deleted; a confirmed one is stripped to a
 * tombstone after its plus notice (enough for a re-opened link to say "Already
 * confirmed") and deleted once its link has expired. See `consentRequestRetentionAction`
 * (consentRequestsCore) and admissionRequestRetention.ts.
 */

import * as functions from "firebase-functions/v1";
import * as admin from "firebase-admin";
import { defineSecret, defineString } from "firebase-functions/params";
import { sendTransactionalEmail } from "./utils/email";
import { redactEmailAddresses } from "./welcomeEmailCore";
import { AUDIT_LOG_COLLECTION } from "./retentionCore";
import {
  CONSENT_PLUS_NOTICE_MAX_SEND_ATTEMPTS,
  CONSENT_PLUS_NOTICE_OVERDUE_MS,
  CONSENT_REQUESTS_COLLECTION,
  CONSENT_REQUEST_KIND,
  CONSENT_REQUEST_STATUS,
  CONSENT_REQUEST_TTL_MS,
  ConsentAssurancePolicy,
  type ConsentRequestDecision,
  type ConsentRequestKind,
  JOIN_REQUEST_AWAITING_GUARDIAN_STATUS,
  buildConsentInterstitialPage,
  buildConsentPlusNoticeEmailContent,
  buildConsentRequestEmailContent,
  buildStackedNoticePage,
  consentEndpointAction,
  escapeHtml,
  escapeHtmlText,
  consentRequestKind,
  decideConsentConfirmation,
  formatConsentToken,
  hashConsentNonce,
  isPlusNoticeDue,
  isValidAgeOutYearMonth,
  mintConsentNonce,
  parseConsentToken,
  resolvePlusNoticeDelayMillis,
} from "./consentRequestsCore";
import {
  AUDIT_PARENTAL_CONSENT_GRANTED,
  CONSENT_NOTICE_TEXT_VERSION,
  CONSENT_SCOPE_CATALOG,
  resolveConsentPolicyVersions,
  buildConsentGrantedMetadata,
  consentMetadataPiiViolations,
  sanitizedChildLinkedPlatforms,
  validateStoredConsentEvidence,
  validateStoredScopeVector,
  type ConsentScopeVector,
  type StoredConsentEvidence,
} from "./childAccountCore";
import {
  familyMembershipGrantUserUpdate,
  familyMembershipLeaveUserUpdate,
} from "./wasEverInFamilyUserUpdates";
import { exitFamilyMembershipInOneWrite } from "./familyClosing";
import {
  consentNoticeStrings,
  resolveConsentNoticeLanguage,
  type ConsentNoticeLanguage,
  type ConsentNoticePage,
  type ConsentNoticeStrings,
} from "./consentNoticeStrings";
import { CHILD_DECLARED_AT_FIELD, deleteProvisionalChildAccountIfNeverConsented } from "./provisionalChildAccounts";
import { PENDING_FAMILY_REQUEST_FIELD, findLivePendingJoinRequestsInOtherFamilies } from "./familyJoinRequestIntegrity";
import { applyChildProtectionsAfterFlagSet } from "./familyChildStatusFlows";
import { sweepLiveTripsAfterFamilyMembershipExit } from "./childTripRosterInvariants";
import { getFCMTokenForSocialPush, sendPushNotification } from "./utils/notifications";
import { currentRevenueCatApiKey } from "./accountDeletion";
import {
  pendingRequestIdentityRemoval,
  stageJoinRequestRetirement,
} from "./pendingJoinRequestExpiry";
import { finishConsentRequest } from "./admissionRequestRetention";
import { isFounderProgramActive, parseFounderProgramConfig } from "./founderEntitlementCore";
import {
  FOUNDER_CONSENT_FAILURES_COLLECTION,
  founderDecisionFailureMark,
  logFounderDecisionFailedAtConsent,
  type FounderDecisionErrorCode,
} from "./founderAtConsentFailures";

const resendApiKey = defineSecret("RESEND_API_KEY");
const welcomeEmailFrom = defineSecret("WELCOME_EMAIL_FROM");
const consentEmailEnvLabel = defineString("WELCOME_EMAIL_ENV_LABEL", { default: "" });
// Dev knob only (set in the dev project's .env file); unset/invalid keeps the 24h
// floor — see `resolvePlusNoticeDelayMillis`. Production must never set this.
const plusNoticeDelayMinutesOverride = defineString("CONSENT_PLUS_NOTICE_DELAY_MINUTES", {
  default: "",
});

type Firestore = admin.firestore.Firestore;

/**
 * The guardian's reachable address: Auth email, else `users/{uid}/private/contact`.
 * Used at approve time (family.ts, to stamp the request) and by the plus-notice job
 * as the FALLBACK for requests confirmed before the retained-email lifecycle landed
 * (their address was purged at confirm). One implementation on purpose — two
 * resolvers would drift the moment one learns a new contact source.
 */
export async function resolveGuardianEmailByUid(
  db: Firestore,
  guardianUid: string
): Promise<string | null> {
  try {
    const authUser = await admin.auth().getUser(guardianUid);
    if (authUser.email && authUser.email.length > 0) return authUser.email;
  } catch {
    // Fall through to the contact doc — an Auth lookup failure must not block consent.
  }
  const contact = await db
    .collection("users")
    .doc(guardianUid)
    .collection("private")
    .doc("contact")
    .get();
  const email = contact.data()?.email;
  return typeof email === "string" && email.length > 0 ? email : null;
}

// ---------------------------------------------------------------------------
// Step 1 — creation (called from the approve callable)
// ---------------------------------------------------------------------------

export interface CreateConsentRequestInput {
  familyId: string;
  childUserId: string;
  /** join_admission only — a member_flag request has no join-request row. */
  joinRequestId?: string;
  guardianUid: string;
  guardianRole: string;
  guardianEmail: string;
  /** join_admission only. */
  newRole?: string;
  childUserName: string;
  expectedAgeOutYearMonth?: number;
  /** Defaults to join_admission (every pre-existing caller and document). */
  kind?: ConsentRequestKind;
  /**
   * F-21 (FR-65 / FR-103): the vector built from the captain's validated selection, and
   * the consent text version the captain's app sent (already equality-checked). The
   * request also freezes the notice text version and the policy versions at creation.
   */
  scopeVector: ConsentScopeVector;
  consentTextVersion: string;
  /**
   * F-21 slice 6: the language the request email, the POST pages and the plus notice are
   * written in (the captain's app language, already resolved). English when absent.
   */
  noticeLanguage?: ConsentNoticeLanguage;
  /**
   * SRS L133: the policy dates the captain's device showed, as the app sent them
   * (unvalidated; `resolveConsentPolicyVersions` decides). Absent: the server's labels.
   */
  shownPolicyVersions?: unknown;
  nowMillis?: number;
}

/**
 * F-21: a live request is reused only when it carries exactly the evidence a new one
 * would: the same vector, the same consent text version, and the notice text and
 * policy versions current now. Anything else (including a request from before the
 * vector existed) is superseded, so no email ever goes out for terms other than the
 * ones the captain just approved.
 */
export function consentRequestEvidenceMatches(
  existing: Record<string, unknown>,
  expected: {
    scopeVector: ConsentScopeVector;
    consentTextVersion: string;
    noticeTextVersion: string;
    policyVersions: Readonly<Record<string, string>>;
  }
): boolean {
  const stored = validateStoredConsentEvidence(existing);
  if (!stored) return false;
  return (
    canonicalJson(stored.consentScopes) === canonicalJson(expected.scopeVector) &&
    stored.consentTextVersion === expected.consentTextVersion &&
    stored.noticeTextVersion === expected.noticeTextVersion &&
    canonicalJson(stored.policyVersions) === canonicalJson(expected.policyVersions)
  );
}

/** Key-order-independent JSON for deep equality of plain data (Firestore maps are unordered). */
function canonicalJson(value: unknown): string {
  if (Array.isArray(value)) return `[${value.map(canonicalJson).join(",")}]`;
  if (value !== null && typeof value === "object") {
    const record = value as Record<string, unknown>;
    return `{${Object.keys(record)
      .sort()
      .map((key) => `${JSON.stringify(key)}:${canonicalJson(record[key])}`)
      .join(",")}}`;
  }
  return JSON.stringify(value);
}

export interface CreateConsentRequestResult {
  requestId: string;
  reusedExisting: boolean;
}

/**
 * Creates (or, idempotently, reuses) the live consent request for (family, child).
 *
 * Re-approve while a request is live returns the existing request untouched — old
 * clients fail open on the awaiting row status and captains WILL tap approve again;
 * every tap after the first must be a no-op, not a fresh email (spam is its own
 * consent-flow failure). Only an EXPIRED request mints a fresh nonce.
 */
export async function createConsentRequestForApproval(
  db: Firestore,
  input: CreateConsentRequestInput
): Promise<CreateConsentRequestResult> {
  const now = input.nowMillis ?? Date.now();
  const evidence = {
    scopeVector: input.scopeVector,
    consentTextVersion: input.consentTextVersion,
    noticeTextVersion: CONSENT_NOTICE_TEXT_VERSION,
    policyVersions: resolveConsentPolicyVersions(input.shownPolicyVersions, now),
  };

  const live = await db
    .collection(CONSENT_REQUESTS_COLLECTION)
    .where("familyId", "==", input.familyId)
    .where("childUserId", "==", input.childUserId)
    .where("status", "==", CONSENT_REQUEST_STATUS.pending)
    .limit(5)
    .get();

  for (const doc of live.docs) {
    const expiresAtMillis = doc.data().expiresAtMillis;
    if (
      typeof expiresAtMillis === "number" &&
      expiresAtMillis > now &&
      consentRequestEvidenceMatches(doc.data(), evidence)
    ) {
      return { requestId: doc.id, reusedExisting: true };
    }
    // Lapsed but not yet swept, or live with different evidence (F-21): retire it so
    // exactly one live request exists, for the terms just approved. R5: retiring it is
    // DELETING it. A superseded request never sends another notice, its link is refused
    // uniformly — exactly what the endpoint answers for a missing request — and its email
    // trigger, if it has not run yet, finds nothing to claim, so no copy of the address,
    // the names or the raw link nonce outlives this line.
    await doc.ref.delete();
  }

  const nonce = mintConsentNonce();
  // Through the PASSED handle, not `loadFamilyName` (which binds the global
  // `admin.firestore()`): this creator now also runs under db-parameterized flows.
  const familyDoc = await db.collection("families").doc(input.familyId).get();
  const rawFamilyName = familyDoc.data()?.name;
  // Blank when the family has no name: the notices then say "your family" in their own
  // language (consentNoticeStrings `fallback`), not a stored English phrase.
  const noticeFamilyName = typeof rawFamilyName === "string" ? rawFamilyName.trim() : "";
  const kind = input.kind ?? CONSENT_REQUEST_KIND.joinAdmission;

  const requestRef = db.collection(CONSENT_REQUESTS_COLLECTION).doc();
  const requestDoc: Record<string, unknown> = {
    familyId: input.familyId,
    childUserId: input.childUserId,
    guardianUid: input.guardianUid,
    guardianRole: input.guardianRole,
    // §312.5(c)(1): the parent's own contact information, collected to obtain consent.
    // Server-only document (rules deny all client access); never copied into audit rows.
    guardianEmail: input.guardianEmail,
    childUserName: input.childUserName,
    // `noticeFamilyName`, not `familyName`: the auditRedaction lint bans that key
    // source-wide (audit-row protection); this copy exists solely for the NP-1 email.
    noticeFamilyName,
    expectedAgeOutYearMonth: input.expectedAgeOutYearMonth ?? null,
    kind,
    nonceHash: hashConsentNonce(nonce),
    status: CONSENT_REQUEST_STATUS.pending,
    attempts: 0,
    requestedAtMillis: now,
    expiresAtMillis: now + CONSENT_REQUEST_TTL_MS,
    emailDelivery: { state: "queued" },
    method: "email_plus",
    assuranceLevel: ConsentAssurancePolicy.level("email_plus"),
    // The raw nonce is stored TRANSIENTLY for the email trigger only; the trigger
    // deletes it the moment the send is claimed. It never outlives delivery, so no
    // durable copy of the credential exists server-side.
    pendingLinkNonce: nonce,
    // F-21 evidence, frozen at creation and never changed. The FR-64 transaction copies
    // these, re-validated, into the GRANTED row and guardianship — the durable record —
    // so R5 drops them from the request with everything else once it is finished.
    scopeVector: evidence.scopeVector,
    consentTextVersion: evidence.consentTextVersion,
    noticeTextVersion: evidence.noticeTextVersion,
    policyVersions: evidence.policyVersions,
    // F-21 slice 6: what the email, the POST pages and the plus notice are written in.
    // Not evidence and not part of the reuse predicate: a re-approve from a device in
    // another language reuses the live request (and its already-sent email) unchanged.
    noticeLanguage: input.noticeLanguage ?? "en",
  };
  if (kind === CONSENT_REQUEST_KIND.joinAdmission) {
    requestDoc.joinRequestId = input.joinRequestId;
    requestDoc.newRole = input.newRole;
  }
  await requestRef.set(requestDoc);

  return { requestId: requestRef.id, reusedExisting: false };
}

/**
 * Owner ruling 2026-08-28: mid-membership flagging obtains consent through the SAME
 * pipeline. The child is already a member — protections were applied at flag time —
 * so the request carries no join-request row and confirmation writes the record
 * rather than admitting. Idempotent reuse is shared with the join shape: one live
 * request per (family, child), whichever lifecycle opened it.
 */
export async function createMemberFlagConsentRequest(
  db: Firestore,
  input: {
    familyId: string;
    childUserId: string;
    guardianUid: string;
    guardianRole: string;
    guardianEmail: string;
    childUserName: string;
    expectedAgeOutYearMonth: number;
    scopeVector: ConsentScopeVector;
    consentTextVersion: string;
    noticeLanguage?: ConsentNoticeLanguage;
    /** SRS L133: see `CreateConsentRequestInput.shownPolicyVersions`. */
    shownPolicyVersions?: unknown;
    nowMillis?: number;
  }
): Promise<CreateConsentRequestResult> {
  return createConsentRequestForApproval(db, {
    ...input,
    kind: CONSENT_REQUEST_KIND.memberFlag,
  });
}

// ---------------------------------------------------------------------------
// Step 2 — the consent-request email (onCreate trigger, welcomeEmail's claim pattern)
// ---------------------------------------------------------------------------

/** Base URL for the confirmation endpoint; project-derived, no Hosting required. */
function confirmEndpointBaseUrl(): string {
  const projectId =
    process.env.GCLOUD_PROJECT ?? admin.app().options.projectId ?? "unknown-project";
  return `https://us-central1-${projectId}.cloudfunctions.net/confirmParentalConsent`;
}

export type ConsentEmailClaim =
  | { kind: "send"; nonce: string; scopeVector: ConsentScopeVector }
  | { kind: "skipped" }
  | { kind: "refused" };

/**
 * The onCreate trigger's claim, in one transaction (trigger retries must not
 * double-send). The raw nonce is stripped in the same commit — after this, the emailed
 * link is the only copy. Only a `pending` request with a `queued` delivery is claimed:
 * a request superseded before its trigger ran never sends a dead link. F-21: a request
 * with no valid scope vector is never emailed; its delivery is marked failed and the
 * nonce is dropped, so the link the email would have carried never exists anywhere.
 * A claim to send returns the vector this transaction validated; the email restates it.
 */
export async function claimConsentRequestEmail(
  db: Firestore,
  requestRef: admin.firestore.DocumentReference
): Promise<ConsentEmailClaim> {
  return db.runTransaction(async (tx) => {
    const fresh = await tx.get(requestRef);
    if (!fresh.exists) return { kind: "skipped" };
    const data = fresh.data() ?? {};
    if (data.status !== CONSENT_REQUEST_STATUS.pending) return { kind: "skipped" };
    if (data.emailDelivery?.state !== "queued") return { kind: "skipped" };
    const nonce = data.pendingLinkNonce;
    if (typeof nonce !== "string" || nonce.length === 0) return { kind: "skipped" };
    // The delivery map is replaced whole (it was read in this transaction) rather than
    // patched by dotted path.
    const vector = validateStoredScopeVector(data.scopeVector);
    if (!vector.ok) {
      tx.update(requestRef, {
        emailDelivery: { ...data.emailDelivery, state: "failed", failedAtMillis: Date.now() },
        pendingLinkNonce: admin.firestore.FieldValue.delete(),
      });
      return { kind: "refused" };
    }
    tx.update(requestRef, {
      emailDelivery: { ...data.emailDelivery, state: "sending" },
      pendingLinkNonce: admin.firestore.FieldValue.delete(),
    });
    return { kind: "send", nonce, scopeVector: vector.vector };
  });
}

/**
 * The trigger's delivery stamp, written only while the request is still pending. R5: a
 * request superseded or cancelled (deleted) while its email was in flight must not be
 * recreated by this update, and a provider message id must never land on a request that
 * has already been finished.
 */
export async function recordConsentEmailDelivery(
  db: Firestore,
  requestRef: admin.firestore.DocumentReference,
  delivery: Record<string, unknown>
): Promise<void> {
  await db.runTransaction(async (tx) => {
    const fresh = await tx.get(requestRef);
    if (!fresh.exists || fresh.data()?.status !== CONSENT_REQUEST_STATUS.pending) return;
    tx.update(requestRef, delivery);
  });
}

export const onConsentRequestCreatedSendEmail = functions
  .runWith({ secrets: [resendApiKey, welcomeEmailFrom] })
  .firestore.document(`${CONSENT_REQUESTS_COLLECTION}/{requestId}`)
  .onCreate(async (snapshot) => {
    const db = admin.firestore();
    const data = snapshot.data();
    const requestId = snapshot.id;

    const claim = await claimConsentRequestEmail(db, snapshot.ref);
    if (claim.kind === "skipped") {
      functions.logger.info(`consent email not claimed for ${requestId}`);
      return;
    }
    if (claim.kind === "refused") {
      functions.logger.error(
        `consent email refused for ${requestId}: the request carries no valid scope vector`
      );
      return;
    }

    const content = buildConsentRequestEmailContent({
      // Blank or missing names render as the language's "your family" / "your family's player".
      familyDisplayName: typeof data.noticeFamilyName === "string" ? data.noticeFamilyName : "",
      childUserName: typeof data.childUserName === "string" ? data.childUserName : "",
      confirmUrl: `${confirmEndpointBaseUrl()}?t=${encodeURIComponent(
        formatConsentToken(requestId, claim.nonce)
      )}`,
      envLabel: consentEmailEnvLabel.value(),
      ttlHours: Math.round(CONSENT_REQUEST_TTL_MS / 3_600_000),
      kind: consentRequestKind(data.kind),
      scopeVector: claim.scopeVector,
      language: resolveConsentNoticeLanguage(data.noticeLanguage),
    });

    try {
      const result = await sendTransactionalEmail({
        apiKey: resendApiKey.value(),
        from: welcomeEmailFrom.value(),
        to: data.guardianEmail,
        subject: content.subject,
        html: content.html,
        text: content.text,
      });
      await recordConsentEmailDelivery(db, snapshot.ref, {
        "emailDelivery.state": "sent",
        "emailDelivery.sentAtMillis": Date.now(),
        "emailDelivery.providerMessageId": result.providerMessageId ?? null,
      });
    } catch (error) {
      // FR-35(a): no plaintext addresses in Cloud Logging.
      functions.logger.error(
        `consent email send failed for ${requestId}: ${redactEmailAddresses(String(error))}`
      );
      await recordConsentEmailDelivery(db, snapshot.ref, {
        "emailDelivery.state": "failed",
        "emailDelivery.failedAtMillis": Date.now(),
      });
    }
  });

// ---------------------------------------------------------------------------
// Step 3 — confirmation endpoint + the FR-64 single transaction
// ---------------------------------------------------------------------------

/** One result page in one language. `title` and `body` arrive already escaped. */
function htmlPage(title: string, body: string, language: ConsentNoticeLanguage = "en"): string {
  const lang = language === "en" ? "" : ` lang="${language}"`;
  return `<!doctype html><html${lang}><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${title}</title></head><body style="font-family:-apple-system,Segoe UI,Roboto,sans-serif;max-width:560px;margin:48px auto;padding:0 24px;color:#1c1c1e;"><h2 style="color:#1d4ed8;">${title}</h2><p>${body}</p></body></html>`;
}

/**
 * F-21 slice 6: a result page in the request's noticeLanguage, or — when the language is
 * not known because the link has not been verified — in English, Español and Français,
 * stacked. The language is read only from a request whose link the POST verified, so an
 * unverified link learns nothing from the page's language. `escape` keeps each page's
 * pre-slice-6 escaping, so the English bytes are unchanged.
 */
function resultPage(
  language: ConsentNoticeLanguage | undefined,
  pick: (strings: ConsentNoticeStrings) => ConsentNoticePage,
  escape: (value: string) => string = escapeHtmlText
): string {
  if (language) {
    const page = pick(consentNoticeStrings(language));
    return htmlPage(escape(page.title), escape(page.body), language);
  }
  return buildStackedNoticePage({
    title: (strings) => pick(strings).title,
    languageLinks: true,
    section: (strings) =>
      `<h2 style="color:#1d4ed8;">${escape(pick(strings).title)}</h2><p>${escape(pick(strings).body)}</p>`,
  });
}

/** The endpoint's generic pages; no language means the trilingual stacked page. */
export function consentEndpointPage(
  page: keyof ConsentNoticeStrings["pages"],
  language?: ConsentNoticeLanguage
): string {
  return resultPage(language, (strings) => strings.pages[page]);
}

/**
 * F-21: the POST success page restates what was agreed, per kind (consentNoticeStrings,
 * notice.confirmed.*), in the request's language. The text is fixed rather than built
 * from the vector because it is only ever served after a commit whose fresh read passed
 * `validateStoredConsentEvidence`, and at launch exactly one vector passes it: core
 * granted, the four frozen scopes unavailable — which is what this text says. When a
 * scope becomes optional, this page must be built from the committed vector instead.
 */
export function consentConfirmedPage(
  kind: ConsentRequestKind,
  language: ConsentNoticeLanguage = "en"
): string {
  return resultPage(
    language,
    (strings) => ({
      title: strings.confirmed.title,
      body:
        kind === CONSENT_REQUEST_KIND.memberFlag
          ? strings.confirmed.body.memberFlag
          : strings.confirmed.body.join,
    }),
    escapeHtml
  );
}

/**
 * Reason-specific parent-facing copy for a `commitGuardianConfirmation` refusal
 * (`{ committed: false, reason }`). Audit finding 2026-09-07: every refusal reason used to
 * render the generic error page ("try the link again in a moment"), which is actively
 * wrong for a reason that is PERMANENT for that link — a parent retrying
 * `missing_age_out_marker` gets the identical refusal forever, no matter how many "moments"
 * they wait. Each reason below names an unrecoverable-via-retry state and gets its own
 * truthful line, in plain language (no field names, no internal jargon). A reason not
 * listed here falls back to the generic copy in `confirmationFailurePage` — deliberately,
 * for the two reasons noted next:
 *
 *  - `already_member` never reaches this map: the endpoint special-cases it straight to
 *    the already-confirmed page (200) before a failure page would even be chosen — already
 *    correct, left alone.
 *  - `request_not_pending` is omitted on purpose. By the time `commitGuardianConfirmation`
 *    runs, the endpoint's own gate (`decideConsentConfirmation`) has already required the
 *    request to be `pending`, so this reason only fires from a race: a concurrent
 *    confirmation attempt on the SAME link won (or the request lapsed) in the instant
 *    between that check and this transaction's own re-read. The child is therefore already
 *    admitted, or about to be, via the other attempt — "try the link again in a moment" is
 *    actually true here, since a retry lands on the already-confirmed page.
 *
 * F-21 slice 6: the copy lives in consentNoticeStrings (`failure`) under
 * CONSENT_NOTICE_TEXT_VERSION, in English, Spanish and French; the page renders in the
 * request's noticeLanguage. `scope_selection_invalid` (the stored scope vector or its
 * evidence fails the commit's re-check) is permanent for that link too.
 */
const CONFIRMATION_FAILURE_PAGES: Record<
  string,
  { pick: (strings: ConsentNoticeStrings) => ConsentNoticePage; escape: (value: string) => string }
> = {
  scope_selection_invalid: { pick: (s) => s.failure.scopeSelectionInvalid, escape: escapeHtml },
  missing_age_out_marker: { pick: (s) => s.failure.missingAgeOutMarker, escape: escapeHtmlText },
  child_gone: { pick: (s) => s.failure.childGone, escape: escapeHtmlText },
  other_family: { pick: (s) => s.failure.otherFamily, escape: escapeHtmlText },
  row_gone: { pick: (s) => s.failure.rowGone, escape: escapeHtmlText },
  member_gone: { pick: (s) => s.failure.memberGone, escape: escapeHtmlText },
  guardian_not_manager: { pick: (s) => s.failure.guardianNotManager, escape: escapeHtmlText },
};

/**
 * The parent-facing page for a `committed:false` outcome, keyed by `reason`, in the
 * request's language. Falls back to the generic error page for `request_not_pending`,
 * for `already_member` (unreached in practice — see the map's doc comment), and for any
 * future reason this map has not caught up with yet.
 */
export function confirmationFailurePage(
  reason: string | undefined,
  language: ConsentNoticeLanguage = "en"
): string {
  const entry = Object.prototype.hasOwnProperty.call(CONFIRMATION_FAILURE_PAGES, reason ?? "")
    ? CONFIRMATION_FAILURE_PAGES[reason ?? ""]
    : undefined;
  return entry
    ? resultPage(language, entry.pick, entry.escape)
    : consentEndpointPage("error", language);
}

/**
 * F-21: the per-child scope state on `users/{child}/private/guardianship` — the same
 * evidence the GRANTED row carries, written by both FR-64 commits in the same `tx.set`.
 */
function guardianshipConsentEvidence(
  evidence: StoredConsentEvidence,
  consentRequestId: string,
  nowMillis: number
): Record<string, unknown> {
  return {
    consentScopes: evidence.consentScopes,
    consentTextVersion: evidence.consentTextVersion,
    noticeTextVersion: evidence.noticeTextVersion,
    policyVersions: evidence.policyVersions,
    consentScopesUpdatedAtMillis: nowMillis,
    consentRequestId,
  };
}

/**
 * Both FR-64 commits re-check the request they read inside their own transaction: still
 * `pending`, link not lapsed, guardian uid still present. The last two close a race the
 * endpoint's decision transaction cannot see — a link expiring, or the guardian's account
 * being deleted (`retireConsentRequestsForDeletedUser` removes `guardianUid` and brings the
 * expiry to now), between that decision and this commit. Returns the guardian uid to
 * record, taken from this fresh read, or null to refuse.
 */
function committableGuardianUid(
  fresh: Record<string, unknown> | undefined,
  nowMillis: number
): string | null {
  if (fresh?.status !== CONSENT_REQUEST_STATUS.pending) return null;
  if (typeof fresh.expiresAtMillis !== "number" || nowMillis > fresh.expiresAtMillis) return null;
  return typeof fresh.guardianUid === "string" && fresh.guardianUid.length > 0
    ? fresh.guardianUid
    : null;
}

export interface ConfirmableRequest {
  familyId: string;
  childUserId: string;
  /** join_admission only. */
  joinRequestId: string;
  guardianUid: string;
  guardianRole: string;
  newRole: string;
  expectedAgeOutYearMonth: number | null;
  assuranceLevel: number;
  kind: ConsentRequestKind;
}

/**
 * SRS L96 (owner 2026-12-16): is the Founder programme running at the consent's own time
 * ("Fine using the consents time frame, if a child.")? Reads the same record
 * `ensureFounderEntitlementIfEligible` reads, with the same parse and rule (a missing record
 * = running, no end date). Never throws: a failed read or parse comes back as an error
 * code, and the consent then commits without the founder tag ("Agreed, founder program can
 * fail."). Only the fixed code is kept, never the error text: the text can hold a document
 * path (owner 2026-12-16, "I don't want the account id in the email.").
 */
async function readFounderProgramAtConsent(
  db: Firestore,
  tx: admin.firestore.Transaction,
  nowMillis: number
): Promise<{ active: boolean; errorCode: FounderDecisionErrorCode | null }> {
  let snap: admin.firestore.DocumentSnapshot;
  try {
    snap = await tx.get(db.collection("app_config").doc("founder_program"));
  } catch {
    return { active: false, errorCode: "read_failed" };
  }
  try {
    const consentTime = new Date(nowMillis);
    const config = parseFounderProgramConfig(snap.data(), consentTime);
    return { active: isFounderProgramActive(config, consentTime), errorCode: null };
  } catch {
    return { active: false, errorCode: "parse_failed" };
  }
}

/**
 * The FR-64 single transaction. Everything admission means happens here or not at all:
 * consent audit row + guardianship record + member doc + `activeFamilyId` + row
 * approved + request confirmed. AGEOUT FR-110(b): the consent record REQUIRES
 * `ageOutYearMonth` (stamped on `users/{uid}` at declaration); a child doc without one
 * refuses to confirm rather than minting an incomplete record.
 *
 * SRS L96 (owner 2026-12-16): the same commit gives the child the "founder" tag when the
 * Founder programme is running at `nowMillis`. If the programme record cannot be read or
 * parsed, the consent commits without the tag and `founderDecisionError` carries the error
 * code. The same transaction then writes the mark `founder_consent_failures/{request id}`
 * (time and code only; owner 2026-12-16, "Maybe hold it against the consent id"), so the
 * mark exists exactly when such a consent went through; the nightly job
 * `finishInterruptedClosings` counts the marks and e-mails support (founderAtConsentFailures.ts).
 * Only a committed consent carries the code, and one log line with no id is written once,
 * after the commit.
 */
export async function commitGuardianConfirmation(
  db: Firestore,
  requestRef: admin.firestore.DocumentReference,
  request: ConfirmableRequest,
  nowMillis: number
): Promise<{
  committed: boolean;
  reason?: string;
  founderDecisionError?: FounderDecisionErrorCode;
}> {
  if (request.kind === CONSENT_REQUEST_KIND.memberFlag) {
    return commitMemberFlagConfirmation(db, requestRef, request, nowMillis);
  }
  const childRef = db.collection("users").doc(request.childUserId);
  const rowRef = db
    .collection(`families/${request.familyId}/pending`)
    .doc(request.joinRequestId);
  const memberRef = db
    .collection(`families/${request.familyId}/members`)
    .doc(request.childUserId);
  const guardianshipRef = childRef.collection("private").doc("guardianship");
  const auditRef = db.collection("audit_logs").doc();

  const outcome = await db.runTransaction(async (tx) => {
    const [childDoc, rowDoc, freshRequest, founderProgram] = await Promise.all([
      tx.get(childRef),
      tx.get(rowRef),
      tx.get(requestRef),
      readFounderProgramAtConsent(db, tx, nowMillis),
    ]);

    const guardianUid = committableGuardianUid(freshRequest.data(), nowMillis);
    if (guardianUid === null) {
      return { committed: false, reason: "request_not_pending" };
    }
    // SRS L126 (2026-12-23): read here, with the other reads; checked below, after the
    // refusals that say more about the request itself.
    const guardianRole = (
      await tx.get(db.collection(`families/${request.familyId}/members`).doc(guardianUid))
    ).data()?.role;
    if (!childDoc.exists) {
      return { committed: false, reason: "child_gone" };
    }
    const childData = childDoc.data()!;
    const existingFamily = childData.activeFamilyId;
    if (typeof existingFamily === "string" && existingFamily.length > 0) {
      return {
        committed: false,
        reason: existingFamily === request.familyId ? "already_member" : "other_family",
      };
    }
    const rowStatus = rowDoc.data()?.status;
    if (
      !rowDoc.exists ||
      (rowStatus !== JOIN_REQUEST_AWAITING_GUARDIAN_STATUS && rowStatus !== "pending")
    ) {
      return { committed: false, reason: "row_gone" };
    }
    // SRS L126 (2026-12-23): the adult who approved must still be the creator or a captain
    // of this family when the link is used. Until a Captain could be named, only the
    // creator approved, and a creator keeps that role as long as the family exists. A
    // Captain whose role was taken back, or who left the family, cannot complete a consent
    // they started; the creator or a captain does the step again.
    if (guardianRole !== "creator" && guardianRole !== "captain") {
      return { committed: false, reason: "guardian_not_manager" };
    }
    // AGEOUT FR-110(b): required, not optional. Pre-F-14b installs have no marker;
    // pre-release, the fix is reinstalling (the gate re-runs and recaptures it).
    const ageOutYearMonth = childData.ageOutYearMonth;
    if (!isValidAgeOutYearMonth(ageOutYearMonth)) {
      return { committed: false, reason: "missing_age_out_marker" };
    }
    // F-21: the evidence comes from THIS transaction's read of the request, re-checked;
    // anything off refuses before a single write is queued.
    const evidence = validateStoredConsentEvidence(freshRequest.data());
    if (!evidence) {
      return { committed: false, reason: "scope_selection_invalid" };
    }

    const memberData: Record<string, unknown> = {
      role: request.newRole,
      permissions: { canInvite: false, canEditSettings: false },
      joinedAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      isChild: true,
    };

    const grantUpdate = familyMembershipGrantUserUpdate({
      familyId: request.familyId,
      isRetiredGeneral: false,
      isChild: true,
      // L96: Founder at consent, in this same update of users/{child}; no other write.
      founder: founderProgram.active,
    });
    const linkedPlatforms = sanitizedChildLinkedPlatforms(childData.linkedPlatforms);
    if (linkedPlatforms && linkedPlatforms.changed) {
      grantUpdate.linkedPlatforms = linkedPlatforms.sanitized;
    }
    grantUpdate[CHILD_DECLARED_AT_FIELD] = admin.firestore.FieldValue.delete();
    grantUpdate[PENDING_FAMILY_REQUEST_FIELD] = admin.firestore.FieldValue.delete();

    const consentMetadata = buildConsentGrantedMetadata({
      familyId: request.familyId,
      childUserId: request.childUserId,
      actorRole: request.guardianRole,
      method: "email_plus",
      expectedAgeOutYearMonth: request.expectedAgeOutYearMonth ?? undefined,
      assuranceLevel: request.assuranceLevel,
      ageOutYearMonth: ageOutYearMonth as number,
      ...evidence,
      consentRequestId: requestRef.id,
    });
    const piiViolations = consentMetadataPiiViolations(consentMetadata);
    if (piiViolations.length > 0) {
      // The interlock is a bug tripwire, not a flow state — fail the whole commit.
      throw new Error(`consent metadata must be uid-only: ${piiViolations.join("; ")}`);
    }

    tx.set(memberRef, memberData);
    tx.update(childRef, grantUpdate);
    tx.update(rowRef, {
      status: "approved",
      resolvedAt: admin.firestore.FieldValue.serverTimestamp(),
      // E2: decided, so the row's FR-86 identity stamp goes in the same commit.
      ...pendingRequestIdentityRemoval(),
    });
    tx.update(requestRef, {
      status: CONSENT_REQUEST_STATUS.confirmed,
      confirmedAtMillis: nowMillis,
      // The guardian's email is deliberately RETAINED here: the method's ≥24h plus
      // notice must reach the same address that confirmed, so the §312.5(c)(1)
      // purpose is not served until that notice sends. `sendDueConsentPlusNotices`
      // purges it with the send (or on abandonment). See the file header.
    });
    // FR-62 groundwork: the durable guardianship record (uid-only), owner-invisible to
    // clients via the private/{docId} whitelist.
    tx.set(guardianshipRef, {
      guardianUid,
      familyId: request.familyId,
      method: "email_plus",
      assuranceLevel: request.assuranceLevel,
      grantedAtMillis: nowMillis,
      ...guardianshipConsentEvidence(evidence, requestRef.id, nowMillis),
    });
    tx.set(auditRef, {
      eventType: AUDIT_PARENTAL_CONSENT_GRANTED,
      actorId: guardianUid,
      subjectType: "user",
      subjectId: request.childUserId,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
      metadata: consentMetadata,
    });

    if (founderProgram.errorCode === null) return { committed: true };
    // L96 (owner 2026-12-16): the mark, in this same commit, keyed by the request id only.
    tx.set(
      db.collection(FOUNDER_CONSENT_FAILURES_COLLECTION).doc(requestRef.id),
      founderDecisionFailureMark(founderProgram.errorCode, nowMillis)
    );
    return { committed: true, founderDecisionError: founderProgram.errorCode };
  });
  // After the commit, so a retried transaction never logs twice and a refusal never logs.
  if (outcome.founderDecisionError !== undefined) {
    logFounderDecisionFailedAtConsent(outcome.founderDecisionError, nowMillis);
  }
  return outcome;
}

/**
 * The member_flag twin of the FR-64 transaction (owner ruling 2026-08-28). The child is
 * ALREADY a member with protections applied at flag time, so confirmation writes what
 * flag time deliberately withheld: the GRANTED consent record (with the guardian's
 * attestation as the age-out marker — a mid-membership child never passed the age gate,
 * so no gate-derived `ageOutYearMonth` exists or ever will; recorded exception to the
 * AGEOUT never-conflate rule, documented in the SRS) + the guardianship record + the
 * member row's pending marker cleared. No membership creation, no join-row, no
 * cross-family retirement — none of those states exist in this lifecycle.
 */
async function commitMemberFlagConfirmation(
  db: Firestore,
  requestRef: admin.firestore.DocumentReference,
  request: ConfirmableRequest,
  nowMillis: number
): Promise<{ committed: boolean; reason?: string }> {
  const childRef = db.collection("users").doc(request.childUserId);
  const memberRef = db
    .collection(`families/${request.familyId}/members`)
    .doc(request.childUserId);
  const guardianshipRef = childRef.collection("private").doc("guardianship");
  const auditRef = db.collection("audit_logs").doc();

  return db.runTransaction(async (tx) => {
    const [childDoc, memberDoc, freshRequest] = await Promise.all([
      tx.get(childRef),
      tx.get(memberRef),
      tx.get(requestRef),
    ]);

    const guardianUid = committableGuardianUid(freshRequest.data(), nowMillis);
    if (guardianUid === null) {
      return { committed: false, reason: "request_not_pending" };
    }
    // SRS L126 (2026-12-23): read here, with the other reads; checked below, after the
    // refusals that say more about the request itself.
    const guardianRole = (
      await tx.get(db.collection(`families/${request.familyId}/members`).doc(guardianUid))
    ).data()?.role;
    if (!childDoc.exists) {
      return { committed: false, reason: "child_gone" };
    }
    // The membership this consent covers must still exist — a removal between flag
    // and confirmation ends the lifecycle (the stale link refuses; nothing to grant).
    if (!memberDoc.exists || childDoc.data()?.activeFamilyId !== request.familyId) {
      return { committed: false, reason: "member_gone" };
    }
    // SRS L126 (2026-12-23): the adult who approved must still be the creator or a captain
    // of this family when the link is used. Until a Captain could be named, only the
    // creator approved, and a creator keeps that role as long as the family exists. A
    // Captain whose role was taken back, or who left the family, cannot complete a consent
    // they started; the creator or a captain does the step again.
    if (guardianRole !== "creator" && guardianRole !== "captain") {
      return { committed: false, reason: "guardian_not_manager" };
    }
    // The validator made the attestation REQUIRED at flag time; a request without it
    // is corrupt, and a record without an age-out marker violates FR-110(b).
    const attestedAgeOut = request.expectedAgeOutYearMonth;
    if (!isValidAgeOutYearMonth(attestedAgeOut)) {
      return { committed: false, reason: "missing_age_out_marker" };
    }
    // F-21: same evidence gate as the join shape — fresh read, re-checked, no writes on failure.
    const evidence = validateStoredConsentEvidence(freshRequest.data());
    if (!evidence) {
      return { committed: false, reason: "scope_selection_invalid" };
    }

    const consentMetadata = buildConsentGrantedMetadata({
      familyId: request.familyId,
      childUserId: request.childUserId,
      actorRole: request.guardianRole,
      method: "email_plus",
      expectedAgeOutYearMonth: attestedAgeOut,
      assuranceLevel: request.assuranceLevel,
      ageOutYearMonth: attestedAgeOut,
      ...evidence,
      consentRequestId: requestRef.id,
    });
    const piiViolations = consentMetadataPiiViolations(consentMetadata);
    if (piiViolations.length > 0) {
      throw new Error(`consent metadata must be uid-only: ${piiViolations.join("; ")}`);
    }

    tx.update(childRef, { ageOutYearMonth: attestedAgeOut });
    tx.update(memberRef, {
      consentPending: admin.firestore.FieldValue.delete(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    tx.update(requestRef, {
      status: CONSENT_REQUEST_STATUS.confirmed,
      confirmedAtMillis: nowMillis,
      // Retained for the plus notice, exactly like the join shape — see the file header.
    });
    tx.set(guardianshipRef, {
      guardianUid,
      familyId: request.familyId,
      method: "email_plus",
      assuranceLevel: request.assuranceLevel,
      grantedAtMillis: nowMillis,
      ...guardianshipConsentEvidence(evidence, requestRef.id, nowMillis),
    });
    tx.set(auditRef, {
      eventType: AUDIT_PARENTAL_CONSENT_GRANTED,
      actorId: guardianUid,
      subjectType: "user",
      subjectId: request.childUserId,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
      metadata: consentMetadata,
    });

    return { committed: true };
  });
}

/**
 * The guardian's device learns about the confirmation OUT-OF-BAND — the click happened
 * in a mail client — so this push is both the confirmation beat and the client's
 * refresh trigger (owner device pass 2026-08-27). Shared by both request kinds.
 * Deliberately name-free: the child's username stays off the push channel.
 */
async function sendGuardianConfirmationPush(request: ConfirmableRequest): Promise<void> {
  try {
    const guardianToken = await getFCMTokenForSocialPush(request.guardianUid, "family");
    if (!guardianToken) {
      // Owner device passes 2026-08-28: the push was not SEEN on two watched runs and
      // the send is otherwise silent-on-success — this line is the discriminator
      // between never-sent (no token/prefs; logged here) and sent-but-undelivered.
      functions.logger.info("guardian consent push skipped: no deliverable token/prefs", {
        guardianUid: request.guardianUid,
      });
      return;
    }
    await sendPushNotification(
      guardianToken,
      "Consent Confirmed",
      "Your player is now part of your family",
      {
        type: "family_consent_confirmed",
        familyId: request.familyId,
        deepLink: `roadtrip-royale://family/${request.familyId}`,
      }
    );
  } catch (error) {
    functions.logger.error("post-confirmation guardian push failed (non-fatal)", { error });
  }
}

/** Post-commit, non-fatal follow-ups — the admission is already true. */
export async function runPostConfirmationFollowUps(
  db: Firestore,
  request: ConfirmableRequest
): Promise<void> {
  if (request.kind === CONSENT_REQUEST_KIND.memberFlag) {
    // The child was already a member: no invites to expire, no rival rows to retire,
    // no admission push (its copy describes joining). The guardian's beat still fires.
    await sendGuardianConfirmationPush(request);
    return;
  }
  try {
    const batch = db.batch();
    const skip = new Set<string>([db.collection("users").doc(request.childUserId).path]);

    const acceptedInvites = await db
      .collection("invites")
      .where("familyId", "==", request.familyId)
      .where("toUserId", "==", request.childUserId)
      .where("type", "==", "family")
      .where("status", "==", "accepted")
      .limit(5)
      .get();
    for (const inviteDoc of acceptedInvites.docs) {
      skip.add(inviteDoc.ref.path);
      batch.update(inviteDoc.ref, {
        status: "expired",
        respondedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    }

    // Cross-family retirement moved from approve-time to HERE (2026-08-27 design):
    // approve no longer admits, and an expired link must not have already destroyed
    // other captains' answerable rows. Confirmation is the admission moment, so the
    // one-family boundary applies now.
    const stranded = await findLivePendingJoinRequestsInOtherFamilies(db, {
      userId: request.childUserId,
      excludeFamilyId: request.familyId,
    });
    if (stranded.truncated) {
      functions.logger.warn(
        "cross-family retirement at confirmation hit its bound; the sweep retires the rest",
        { familyId: request.familyId, childUserId: request.childUserId }
      );
    }
    await stageJoinRequestRetirement(db, batch, stranded.rows, {
      skipDocumentPaths: skip,
    });
    await batch.commit();
  } catch (error) {
    functions.logger.error("post-confirmation retirement failed (non-fatal)", { error });
  }

  try {
    const membersSnapshot = await db
      .collection(`families/${request.familyId}/members`)
      .get();
    const childDoc = await db.collection("users").doc(request.childUserId).get();
    await applyChildProtectionsAfterFlagSet(db, {
      childUserId: request.childUserId,
      familyMemberIds: membersSnapshot.docs.map((doc) => doc.id),
      childUserData: childDoc.data() ?? {},
    });
  } catch (error) {
    functions.logger.error("post-confirmation child protections failed (non-fatal)", { error });
  }

  try {
    const fcmToken = await getFCMTokenForSocialPush(request.childUserId, "family");
    if (fcmToken) {
      await sendPushNotification(
        fcmToken,
        "Family Request Approved",
        "You've been approved to join the family",
        {
          type: "family_join_approved",
          familyId: request.familyId,
          deepLink: `roadtrip-royale://family/${request.familyId}`,
        }
      );
    }
  } catch (error) {
    functions.logger.error("post-confirmation push failed (non-fatal)", { error });
  }

  await sendGuardianConfirmationPush(request);
}

/**
 * The confirmation endpoint. No App Check by nature (it serves a mail client's browser);
 * the hashed nonce is the entire credential — see `consentRequestsCore` for the
 * uniform-refusal and attempt-bound rationale.
 */
export const confirmParentalConsent = functions.https.onRequest(async (req, res) => {
  // F-21 slice 6: known only once the POST has verified the link; until then every page
  // is the trilingual stacked one.
  let pageLanguage: ConsentNoticeLanguage | undefined;
  try {
    // Finding 2026-08-28: the commit lives on POST only. Mail scanners and preview
    // proxies follow the emailed GET link automatically (observed live: three
    // valid-link hits in four seconds, no human) — a GET commit would let a robot
    // grant consent while a request is pending. GET serves the interstitial and
    // touches NOTHING: no doc read, no attempt count, no state oracle.
    const action = consentEndpointAction(req.method);
    if (action === "method_not_allowed") {
      res.set("Allow", "GET, POST").status(405).send(consentEndpointPage("refused"));
      return;
    }

    const rawToken =
      (req.body && typeof req.body === "object" ? (req.body as Record<string, unknown>).t : undefined) ??
      req.query.t ??
      req.query.token;
    const parsed = parseConsentToken(rawToken);
    if (!parsed) {
      res.status(400).send(consentEndpointPage("refused"));
      return;
    }

    if (action === "serve_form") {
      res.status(200).send(
        buildConsentInterstitialPage({
          token: formatConsentToken(parsed.requestId, parsed.nonce),
          envLabel: consentEmailEnvLabel.value(),
        })
      );
      return;
    }
    const db = admin.firestore();
    const requestRef = db.collection(CONSENT_REQUESTS_COLLECTION).doc(parsed.requestId);

    // Attempt accounting + decision in one transaction so brute force cannot race the
    // counter. The admission commit is a SECOND transaction; the request's `pending`
    // status is re-read there, so a double-confirm race resolves to one winner.
    //
    // The request's noticeLanguage comes back only with a verdict that proved the nonce
    // (already confirmed, expired, confirm): a refused link is answered in all three
    // languages, so the page's language is never an oracle about someone else's request.
    const { decision, noticeLanguage } = await db.runTransaction(async (tx): Promise<{
      decision: ConsentRequestDecision;
      noticeLanguage?: ConsentNoticeLanguage;
    }> => {
      const doc = await tx.get(requestRef);
      if (!doc.exists) return { decision: { kind: "refused" } };
      const data = doc.data()!;
      const verdict = decideConsentConfirmation({
        status: data.status,
        expiresAtMillis: data.expiresAtMillis ?? 0,
        attempts: data.attempts ?? 0,
        nowMillis: Date.now(),
        presentedNonce: parsed.nonce,
        storedNonceHash: data.nonceHash ?? "",
      });
      if (verdict.kind === "refused") {
        tx.update(requestRef, { attempts: admin.firestore.FieldValue.increment(1) });
        return { decision: verdict };
      }
      return { decision: verdict, noticeLanguage: resolveConsentNoticeLanguage(data.noticeLanguage) };
    });
    pageLanguage = noticeLanguage;

    if (decision.kind === "already_confirmed") {
      res.status(200).send(consentEndpointPage("alreadyConfirmed", pageLanguage));
      return;
    }
    if (decision.kind === "expired") {
      res.status(410).send(consentEndpointPage("expired", pageLanguage));
      return;
    }
    if (decision.kind !== "confirm") {
      res.status(400).send(consentEndpointPage("refused"));
      return;
    }

    const requestDoc = await requestRef.get();
    if (!requestDoc.exists) {
      // R5: a supersede, a decline or the child's account deletion DELETES the request; one
      // landing after the decision transaction gets the same answer a superseded request
      // got from the commit's own status re-check.
      res.status(409).send(confirmationFailurePage("request_not_pending", pageLanguage));
      return;
    }
    const data = requestDoc.data()!;
    const request: ConfirmableRequest = {
      familyId: data.familyId,
      childUserId: data.childUserId,
      joinRequestId: data.joinRequestId,
      guardianUid: data.guardianUid,
      guardianRole: data.guardianRole ?? "captain",
      newRole: data.newRole ?? "scout",
      expectedAgeOutYearMonth:
        typeof data.expectedAgeOutYearMonth === "number" ? data.expectedAgeOutYearMonth : null,
      assuranceLevel:
        typeof data.assuranceLevel === "number"
          ? data.assuranceLevel
          : ConsentAssurancePolicy.level("email_plus"),
      kind: consentRequestKind(data.kind),
    };

    const outcome = await commitGuardianConfirmation(db, requestRef, request, Date.now());
    if (!outcome.committed) {
      if (outcome.reason === "already_member") {
        res.status(200).send(consentEndpointPage("alreadyConfirmed", pageLanguage));
        return;
      }
      functions.logger.warn("consent confirmation could not commit", {
        requestId: parsed.requestId,
        reason: outcome.reason,
      });
      res.status(409).send(confirmationFailurePage(outcome.reason, pageLanguage));
      return;
    }

    await runPostConfirmationFollowUps(db, request);
    res.status(200).send(consentConfirmedPage(request.kind, pageLanguage));
  } catch (error) {
    functions.logger.error("confirmParentalConsent failed", {
      error: redactEmailAddresses(String(error)),
    });
    res.status(500).send(consentEndpointPage("error", pageLanguage));
  }
});

// ---------------------------------------------------------------------------
// Step 4 — the "plus": delayed second notice with the revocation path
// ---------------------------------------------------------------------------

export type SendPlusNoticeEmail = (params: {
  to: string;
  subject: string;
  html: string;
  text: string;
}) => Promise<{ providerMessageId: string | null }>;

export interface PlusNoticePassResult {
  sent: number;
  failed: number;
  abandoned: number;
}

/**
 * One pass over confirmed requests: send every due plus notice and stamp
 * `plusNoticeSentAtMillis`. That send is the request's last duty, so the same write
 * finishes it (R5, `finishConsentRequest`): stripped to the tombstone while its link could
 * still be opened, deleted when the link has already expired — the guardian's address,
 * both names, the uids, the vector and every provider message id go (the §312.5(c)(1)
 * purpose ends with this send; the consent evidence lives in the GRANTED row and the
 * guardianship). Failures retry on later passes (the address is kept for exactly that
 * reason) up to CONSENT_PLUS_NOTICE_MAX_SEND_ATTEMPTS, then the request is marked abandoned
 * and finished the same way, loudly — an unsent plus notice is a lawfulness gap, not a
 * hiccup. Both outcomes are also stamped on the child's guardianship record, so the
 * reconcile keeps listing an abandoned notice after the request itself is deleted.
 *
 * Query shape follows the expiry sweep: one equality filter, due-ness decided in
 * code (`isPlusNoticeDue`) — no composite index, and the harness stays faithful.
 */
export async function sendDueConsentPlusNotices(
  db: Firestore,
  input: {
    nowMillis: number;
    delayMillis: number;
    envLabel: string;
    sendEmail: SendPlusNoticeEmail;
  }
): Promise<PlusNoticePassResult> {
  const confirmed = await db
    .collection(CONSENT_REQUESTS_COLLECTION)
    .where("status", "==", CONSENT_REQUEST_STATUS.confirmed)
    .get();

  const result: PlusNoticePassResult = { sent: 0, failed: 0, abandoned: 0 };
  for (const doc of confirmed.docs) {
    const data = doc.data();
    if (!isPlusNoticeDue(data, input.nowMillis, input.delayMillis)) continue;

    try {
      const storedEmail = data.guardianEmail;
      const to =
        typeof storedEmail === "string" && storedEmail.length > 0
          ? storedEmail
          : typeof data.guardianUid === "string"
            ? await resolveGuardianEmailByUid(db, data.guardianUid)
            : null;
      if (!to) throw new Error("no deliverable guardian address");
      // F-21: the notice restates the vector retained on the request. Without a valid one
      // there is nothing truthful to restate, so this takes the retry-then-abandon path.
      const vector = validateStoredScopeVector(data.scopeVector);
      if (!vector.ok) throw new Error(`no valid scope vector (${vector.reason})`);

      const content = buildConsentPlusNoticeEmailContent({
        familyDisplayName: typeof data.noticeFamilyName === "string" ? data.noticeFamilyName : "",
        childUserName: typeof data.childUserName === "string" ? data.childUserName : "",
        envLabel: input.envLabel,
        kind: consentRequestKind(data.kind),
        scopeVector: vector.vector,
        language: resolveConsentNoticeLanguage(data.noticeLanguage),
      });
      await input.sendEmail({
        to,
        subject: content.subject,
        html: content.html,
        text: content.text,
      });
      // R5: the provider message id is not stored; nothing reads it, and the tombstone
      // keeps no provider ids.
      await finishConsentRequest(db, doc.ref, {
        nowMillis: input.nowMillis,
        patch: { plusNoticeSentAtMillis: input.nowMillis },
      });
      result.sent += 1;
    } catch (error) {
      const attempts =
        (typeof data.plusNoticeAttempts === "number" ? data.plusNoticeAttempts : 0) + 1;
      // FR-35(a): no plaintext addresses in Cloud Logging.
      functions.logger.error(
        `consent plus notice send failed for ${doc.id} (attempt ${attempts}/${CONSENT_PLUS_NOTICE_MAX_SEND_ATTEMPTS}): ${redactEmailAddresses(String(error))}`
      );
      if (attempts >= CONSENT_PLUS_NOTICE_MAX_SEND_ATTEMPTS) {
        await finishConsentRequest(db, doc.ref, {
          nowMillis: input.nowMillis,
          patch: { plusNoticeAttempts: attempts, plusNoticeAbandonedAtMillis: input.nowMillis },
        });
        functions.logger.error(
          "consent plus notice ABANDONED — the email_plus record for this grant is missing its second notice; the FR-64 reconcile surfaces it from the guardianship stamp for as long as the child is a member",
          { requestId: doc.id, childUserId: data.childUserId, familyId: data.familyId }
        );
        result.abandoned += 1;
      } else {
        // A request deleted mid-pass (the child's account deletion) has nothing to retry;
        // a plain update would throw NOT_FOUND and end the pass for every later request.
        await db.runTransaction(async (tx) => {
          const fresh = await tx.get(doc.ref);
          if (!fresh.exists) return;
          tx.update(doc.ref, {
            plusNoticeAttempts: attempts,
            plusNoticeLastFailedAtMillis: input.nowMillis,
          });
        });
        result.failed += 1;
      }
    }
  }
  return result;
}

/**
 * Every 15 minutes rather than daily: the notice should land as soon after the ≥24h
 * floor as it can (24h–24h15m), and the cadence is what makes the dev knob usable
 * same-day (delay 1 minute ⇒ notice on the next tick). Each pass is one equality
 * query; the cost is noise.
 */
export const deliverConsentPlusNotices = functions
  .runWith({ secrets: [resendApiKey, welcomeEmailFrom], timeoutSeconds: 300 })
  .pubsub.schedule("every 15 minutes")
  .onRun(async () => {
    const result = await sendDueConsentPlusNotices(admin.firestore(), {
      nowMillis: Date.now(),
      delayMillis: resolvePlusNoticeDelayMillis(plusNoticeDelayMinutesOverride.value()),
      envLabel: consentEmailEnvLabel.value(),
      sendEmail: (params) =>
        sendTransactionalEmail({
          apiKey: resendApiKey.value(),
          from: welcomeEmailFrom.value(),
          ...params,
        }),
    });
    if (result.sent > 0 || result.failed > 0 || result.abandoned > 0) {
      functions.logger.info("consent plus notice pass", { result });
    }
    return null;
  });

// ---------------------------------------------------------------------------
// Step 8 — the nightly FR-64 reconcile (detection, not enforcement)
// ---------------------------------------------------------------------------

export interface ConsentReconcileResult {
  /** How many currently-consented children (isChildAccount + activeFamilyId) were checked. */
  consentedChildren: number;
  /** Child uids with NO AUDIT_PARENTAL_CONSENT_GRANTED row at all. */
  missingRecord: string[];
  /** Child uids whose best grant row is below the required assurance level. */
  belowRequiredLevel: string[];
  /**
   * Consent-request ids whose plus notice was abandoned: from a confirmed request that
   * still exists, or from an active child's guardianship stamp once the request is gone.
   */
  plusNoticeAbandoned: string[];
  /** Consent-request ids confirmed long ago with no plus notice sent — the delivery job is broken. */
  plusNoticeOverdue: string[];
  /**
   * F-21: child uids (isChildAccount + activeFamilyId) whose guardianship record is
   * missing, ended, for another family, or lacks `consentScopes.core.state == "granted"`,
   * and who are NOT inside the member_flag pending window.
   */
  missingCoreScope: string[];
  /**
   * F-21: child uids with a frozen scope in any state other than `unavailable`, on their
   * guardianship record or on any GRANTED row. At launch a frozen scope has one legal state.
   */
  frozenScopeGranted: string[];
}

/** Firestore `getAll` batch size for the reconcile's per-child document reads. */
const RECONCILE_GET_ALL_BATCH_SIZE = 100;

async function getAllInBatches(
  db: Firestore,
  refs: admin.firestore.DocumentReference[]
): Promise<admin.firestore.DocumentSnapshot[]> {
  const snapshots: admin.firestore.DocumentSnapshot[] = [];
  for (let start = 0; start < refs.length; start += RECONCILE_GET_ALL_BATCH_SIZE) {
    const batch = refs.slice(start, start + RECONCILE_GET_ALL_BATCH_SIZE);
    snapshots.push(...(await db.getAll(...batch)));
  }
  return snapshots;
}

/** True when a stored vector carries a frozen scope in any state but `unavailable`. */
function hasNonUnavailableFrozenScope(consentScopes: unknown): boolean {
  if (typeof consentScopes !== "object" || consentScopes === null) return false;
  const vector = consentScopes as Record<string, { state?: unknown } | undefined>;
  return CONSENT_SCOPE_CATALOG.some(
    (entry) => entry.availability === "frozen" && vector[entry.id]?.state !== "unavailable"
  );
}

/**
 * FR-64's guarantee is transactional at grant time; this pass re-derives it nightly
 * from stored state, so a bug anywhere upstream becomes a loud finding instead of
 * silent unlawful collection. Five checks:
 *
 *  1. Every consented child has a GRANTED consent row (the rows are retained forever,
 *     so absence is a defect, never retention).
 *  2. The child's BEST grant row meets the required assurance level (FR-108(b), max
 *     across rows so a sticky FR-28 readmission keeps its original email_plus level).
 *     Grants from paths that never verified (`manager_set`, `family_admission` legacy
 *     shapes) carry no level and flag as 0 — that is the tripwire, not noise. Temporal
 *     revoke→readmit sequencing is FR-104's problem; this pass reads grant rows only.
 *  3. Every confirmed email_plus request got its plus notice: abandoned deliveries and
 *     overdue-unsent ones (CONSENT_PLUS_NOTICE_OVERDUE_MS) both flag.
 *  4. F-21 `missingCoreScope`: every child with an activeFamilyId holds a live
 *     guardianship for that family with core granted — unless inside the member_flag
 *     pending window (member doc `consentPending == true` AND a live pending member_flag
 *     request for that family carrying stored evidence the commit accepts), where collection runs on
 *     the captain's in-app acknowledgment until the parent confirms or the request
 *     expires. A consentPending child with no such request IS flagged.
 *  5. F-21 `frozenScopeGranted`: no guardianship record or GRANTED row holds a frozen
 *     scope in any state but `unavailable`.
 *
 * Detection only — nothing is halted or deleted here (FR-104 owns enforcement).
 * Findings are uid/request-id only, safe for Cloud Logging.
 */
export async function reconcileConsentRecords(
  db: Firestore,
  input: { nowMillis: number }
): Promise<ConsentReconcileResult> {
  const result: ConsentReconcileResult = {
    consentedChildren: 0,
    missingRecord: [],
    belowRequiredLevel: [],
    plusNoticeAbandoned: [],
    plusNoticeOverdue: [],
    missingCoreScope: [],
    frozenScopeGranted: [],
  };
  const frozenScopeChildren = new Set<string>();

  // One pass over the permanently-retained grant rows → best level per child.
  const grantedRows = await db
    .collection(AUDIT_LOG_COLLECTION)
    .where("eventType", "==", AUDIT_PARENTAL_CONSENT_GRANTED)
    .get();
  const bestLevelByChild = new Map<string, number>();
  for (const doc of grantedRows.docs) {
    const data = doc.data();
    if (typeof data.subjectId !== "string" || data.subjectId.length === 0) continue;
    const level = data.metadata?.assuranceLevel;
    const numeric = typeof level === "number" ? level : 0;
    const previous = bestLevelByChild.get(data.subjectId);
    if (previous === undefined || numeric > previous) {
      bestLevelByChild.set(data.subjectId, numeric);
    }
    if (hasNonUnavailableFrozenScope(data.metadata?.consentScopes)) {
      frozenScopeChildren.add(data.subjectId);
    }
  }

  // Owner ruling 2026-08-28: a member_flag child is IN the family (activeFamilyId set)
  // while their consent request is still pending — a designed window, not a defect.
  // The live-request veto spares them from the missing-record flag, exactly like the
  // FR-77 sweep's veto spares awaiting join rows.
  const pendingRequests = await db
    .collection(CONSENT_REQUESTS_COLLECTION)
    .where("status", "==", CONSENT_REQUEST_STATUS.pending)
    .get();
  const pendingMemberFlagChildUids = new Set<string>();
  // F-21: the stricter window for missingCoreScope — unexpired, and carrying evidence
  // (vector, text versions, policy versions) the FR-64 commit would accept. Keyed child
  // uid → the request's familyId(s).
  const liveVectorRequestFamiliesByChild = new Map<string, Set<string>>();
  for (const doc of pendingRequests.docs) {
    const data = doc.data();
    if (
      consentRequestKind(data.kind) === CONSENT_REQUEST_KIND.memberFlag &&
      typeof data.childUserId === "string"
    ) {
      pendingMemberFlagChildUids.add(data.childUserId);
      if (
        typeof data.familyId === "string" &&
        typeof data.expiresAtMillis === "number" &&
        data.expiresAtMillis > input.nowMillis &&
        validateStoredConsentEvidence(data) !== null
      ) {
        const families =
          liveVectorRequestFamiliesByChild.get(data.childUserId) ?? new Set<string>();
        families.add(data.familyId);
        liveVectorRequestFamiliesByChild.set(data.childUserId, families);
      }
    }
  }

  const children = await db
    .collection("users")
    .where("isChildAccount", "==", true)
    .get();
  const activeChildren: Array<{ uid: string; familyId: string }> = [];
  for (const doc of children.docs) {
    const activeFamilyId = doc.data().activeFamilyId;
    if (typeof activeFamilyId !== "string" || activeFamilyId.length === 0) continue;
    activeChildren.push({ uid: doc.id, familyId: activeFamilyId });
    if (pendingMemberFlagChildUids.has(doc.id)) continue;
    result.consentedChildren += 1;
    const best = bestLevelByChild.get(doc.id);
    if (best === undefined) {
      result.missingRecord.push(doc.id);
    } else if (!ConsentAssurancePolicy.isRecordSufficient(best)) {
      result.belowRequiredLevel.push(doc.id);
    }
  }

  // F-21 checks 4 and 5: one guardianship read per active child, batched.
  const guardianships = await getAllInBatches(
    db,
    activeChildren.map(({ uid }) =>
      db.collection("users").doc(uid).collection("private").doc("guardianship")
    )
  );
  const missingCandidates: Array<{ uid: string; familyId: string }> = [];
  // R5 review fix: the request is deleted at its link expiry, so an abandoned plus notice
  // stays a finding through the stamp `finishConsentRequest` copies onto the guardianship.
  const abandonedRequestIds = new Set<string>();
  activeChildren.forEach((child, index) => {
    const guardianship = guardianships[index].data();
    if (hasNonUnavailableFrozenScope(guardianship?.consentScopes)) {
      frozenScopeChildren.add(child.uid);
    }
    if (
      guardianship?.plusNoticeAbandonedAtMillis !== undefined &&
      typeof guardianship.consentRequestId === "string"
    ) {
      abandonedRequestIds.add(guardianship.consentRequestId);
    }
    const coreLive =
      guardianship !== undefined &&
      guardianship.endedAtMillis === undefined &&
      guardianship.familyId === child.familyId &&
      guardianship.consentScopes?.core?.state === "granted";
    if (!coreLive) missingCandidates.push(child);
  });

  // The pending-window skip needs the member doc only for a candidate that has a live
  // vector-carrying request for this family; everyone else is flagged without a read.
  const windowCandidates = missingCandidates.filter((child) =>
    liveVectorRequestFamiliesByChild.get(child.uid)?.has(child.familyId)
  );
  const memberDocs = await getAllInBatches(
    db,
    windowCandidates.map(({ uid, familyId }) =>
      db.collection(`families/${familyId}/members`).doc(uid)
    )
  );
  const inPendingWindow = new Set<string>();
  windowCandidates.forEach((child, index) => {
    if (memberDocs[index].data()?.consentPending === true) inPendingWindow.add(child.uid);
  });
  for (const child of missingCandidates) {
    if (!inPendingWindow.has(child.uid)) result.missingCoreScope.push(child.uid);
  }
  result.frozenScopeGranted = [...frozenScopeChildren];

  const confirmed = await db
    .collection(CONSENT_REQUESTS_COLLECTION)
    .where("status", "==", CONSENT_REQUEST_STATUS.confirmed)
    .get();
  for (const doc of confirmed.docs) {
    const data = doc.data();
    if (data.plusNoticeAbandonedAtMillis !== undefined) {
      abandonedRequestIds.add(doc.id);
      continue;
    }
    if (data.plusNoticeSentAtMillis !== undefined) continue;
    if (
      typeof data.confirmedAtMillis === "number" &&
      data.confirmedAtMillis + CONSENT_PLUS_NOTICE_OVERDUE_MS <= input.nowMillis
    ) {
      result.plusNoticeOverdue.push(doc.id);
    }
  }
  result.plusNoticeAbandoned = [...abandonedRequestIds];

  return result;
}

// ---------------------------------------------------------------------------
// Expiry — "consent not obtained within a reasonable time" (§312.5(c)(1))
// ---------------------------------------------------------------------------

/**
 * Sweeps lapsed consent requests: request DELETED (R5 — it is past its expiry, so no link
 * is owed an answer and nothing else reads it), row (+ FR-88 stamp + origin invite)
 * retired via the shared helper, then FR-60(c) provisional cleanup — same inline-deletion
 * semantics as a decline, because a guardian who let the link lapse has refused by
 * silence and the child's pending footprint has no basis to persist. A link opened after
 * this pass gets the uniform refusal page; before it, the endpoint still answers
 * "expired". Called from retention.ts's `expireLapsedConsentRequests`.
 */
export async function sweepExpiredConsentRequests(
  db: Firestore,
  nowMillis: number
): Promise<{ expired: number }> {
  const lapsed = await db
    .collection(CONSENT_REQUESTS_COLLECTION)
    .where("status", "==", CONSENT_REQUEST_STATUS.pending)
    .get();

  let expired = 0;
  for (const doc of lapsed.docs) {
    const data = doc.data();
    if (typeof data.expiresAtMillis !== "number" || data.expiresAtMillis > nowMillis) {
      continue;
    }
    expired += 1;

    if (consentRequestKind(data.kind) === CONSENT_REQUEST_KIND.memberFlag) {
      // Owner ruling 2026-08-28: refusal-by-silence on a mid-membership flag REMOVES
      // the member — the account survives as a sticky restricted child (protections
      // were applied at flag time and `isChildAccount` never lifts here), matching
      // FR-60(c)'s refusal semantics without deleting an established account.
      //
      // ONE write (owner order 2026-12-05, L27 (b)): the request delete, the member row, the
      // leave update and the consent end land together. The pending request is the mark: if
      // the write fails, the request stays pending and expired and the next night selects it
      // again; read inside the write, so two runners write it once. Today's selection is
      // kept: the member row is not required (SRS L27, check M1 — the owner's answer on that
      // case is still open).
      //
      // A failure stops THIS child's write only (C4), not the night: a failed guardianship
      // read or a failed commit lands nothing, the request stays pending, and the next night
      // selects it again. The other lapsed requests and the purge after this sweep still run.
      let written: boolean;
      try {
        ({ written } = await exitFamilyMembershipInOneWrite(db, {
          familyId: data.familyId,
          memberId: data.childUserId,
          requireMemberRow: false,
          guard: async (transaction) => {
            const request = await transaction.get(doc.ref);
            return request.exists && request.data()?.status === CONSENT_REQUEST_STATUS.pending;
          },
          plan: () => ({
            leaveUpdate: familyMembershipLeaveUserUpdate({ isRetiredGeneral: false }),
            consentEnd: {
              familyId: data.familyId,
              childUserId: data.childUserId,
              actorId: "system_consent_expiry",
              actorRole: "system",
              method: "member_flag_consent_expiry",
              reason: "consent_not_obtained",
              clientMetadata: null,
            },
            extraWrites: (transaction) => {
              transaction.delete(doc.ref);
            },
          }),
        }));
      } catch (error) {
        expired -= 1; // not expired this night: the request is still pending
        functions.logger.error("member_flag consent expiry: the exit write failed; retried next night", {
          childUserId: data.childUserId,
          error,
        });
        continue;
      }
      if (!written) continue;

      // COPPA FR-69(b): refusal-by-silence just ended this child's membership, so the
      // family that made a shared live trip lawful is no longer theirs. Same exit sweep
      // the explicit removal paths run; non-fatal, and the pass continues to the next
      // lapsed request either way.
      try {
        await sweepLiveTripsAfterFamilyMembershipExit(db, data.childUserId);
      } catch (error) {
        functions.logger.error(
          "FR-69(b): live-trip roster sweep after member_flag expiry failed",
          { childUserId: data.childUserId, error }
        );
      }
      continue;
    }

    const batch = db.batch();
    batch.delete(doc.ref);
    const rowRef = db
      .collection(`families/${data.familyId}/pending`)
      .doc(data.joinRequestId);
    const rowDoc = await rowRef.get();
    if (rowDoc.exists) {
      await stageJoinRequestRetirement(
        db,
        batch,
        [rowDoc as admin.firestore.QueryDocumentSnapshot],
        {}
      );
    }
    await batch.commit();

    try {
      await deleteProvisionalChildAccountIfNeverConsented(db, {
        userId: data.childUserId,
        actorId: "system_consent_expiry",
        clientMetadata: null,
        revenueCatApiKey: currentRevenueCatApiKey(),
      });
    } catch (error) {
      functions.logger.error(
        "FR-60(c): provisional cleanup after consent expiry failed; backstop sweep will retry",
        { childUserId: data.childUserId, error }
      );
    }
  }
  return { expired };
}
