/**
 * FR-59/FR-59.1 email_plus — pure logic for the consent-request lifecycle, and
 * FR-59.2/FR-108's assurance levels (§3.1.2 steps 1–5).
 *
 * Everything here is deterministic and Firestore-free so the vitest suites can pin the
 * whole decision surface. The dangerous parts live here on purpose:
 *
 *  - THE NONCE IS THE ENTIRE AUTH for the confirmation endpoint. It is minted with
 *    `crypto.randomBytes` (128 bits), travels only inside the emailed link, and is stored
 *    HASHED (sha256) — a Firestore read (rules deny clients, but defense in depth) or a
 *    backup never yields a usable link. Comparison is `timingSafeEqual` over digests.
 *
 *  - THE ROW STATUS IS DISPLAY, NEVER AUTHORITY. `firestore.rules` lets a captain's
 *    client write `status` strings onto pending rows (`hasOnly(["status","resolvedAt"])`),
 *    so admission authority lives in the server-only `consent_requests` document alone.
 *    The confirmation transaction re-validates everything from that document.
 *
 * §312.5(c)(1): the guardian's email in the request document is the parent's online
 * contact information collected for the purpose of obtaining consent — permitted
 * pre-consent. It lives ONLY in the server-only request doc (never audit metadata; the
 * `assertUidOnly` interlock would throw) and is purged with the request lifecycle.
 */

import { createHash, randomBytes, timingSafeEqual } from "node:crypto";
import {
  CONSENT_SCOPE_CATALOG,
  buildScopeVector,
  type ConsentScopeVector,
} from "./childAccountCore";
import {
  CONSENT_NOTICE_LANGUAGES,
  consentNoticeStrings,
  formatConsentNoticeList,
  type ConsentNoticeKindVariants,
  type ConsentNoticeLanguage,
  type ConsentNoticeStrings,
} from "./consentNoticeStrings";

// ---------------------------------------------------------------------------
// FR-59.2 / FR-108 — consent assurance levels
// ---------------------------------------------------------------------------

/**
 * The level lattice, pinned as a closed map (v4 FR-108(a); Swift mirror rides the
 * client wave — parity test joins it there). Levels are DATA at MVP: zero user-facing
 * copy. Level 0 is the absence of a sufficient record (FR-60 local-only posture), so it
 * never appears on a record.
 */
export const CONSENT_ASSURANCE_LEVELS = {
  email_plus: 1,
  card_transaction: 2,
  id_verification: 2,
} as const;

export type ConsentMethod = keyof typeof CONSENT_ASSURANCE_LEVELS;

/**
 * Server-owned required level (FR-108(b)). MVP default: 1 for every scope, per the
 * owner's 2026-08-27 ruling (email_plus at Level 1). Raising it later flows through
 * FR-104's re-affirmation pipeline — see FR-108(c); this constant is the compile-time
 * floor, and the runtime knob rides the FR-104 wave.
 */
export const REQUIRED_CONSENT_LEVEL = 1;

export const ConsentAssurancePolicy = {
  level(method: ConsentMethod): number {
    return CONSENT_ASSURANCE_LEVELS[method];
  },
  /** A record below the required level is STALE, not revoked (FR-108(b)). */
  isRecordSufficient(recordLevel: unknown, required: number = REQUIRED_CONSENT_LEVEL): boolean {
    return typeof recordLevel === "number" && recordLevel >= required;
  },
};

// ---------------------------------------------------------------------------
// Consent-request lifecycle
// ---------------------------------------------------------------------------

export const CONSENT_REQUESTS_COLLECTION = "consent_requests";

/**
 * 72 hours. Long enough for a guardian who approves on the road and reads email at
 * night; short enough that "consent not obtained within a reasonable time" (§312.5(c)(1)
 * deletion condition) has a concrete clock. Owner-tunable default (OD-4/OD-5 family);
 * the FR-77 7-day backstop sits behind it regardless.
 */
export const CONSENT_REQUEST_TTL_MS = 72 * 60 * 60 * 1000;

/** Endpoint brute-force bound — attempts are counted on the request document itself. */
export const CONSENT_CONFIRM_MAX_ATTEMPTS = 20;

export const CONSENT_REQUEST_STATUS = {
  pending: "pending",
  confirmed: "confirmed",
  expired: "expired",
  superseded: "superseded",
} as const;

/**
 * Owner ruling 2026-08-28: mid-membership child flagging (`setFamilyMemberChildStatus`)
 * routes through the SAME email_plus machinery instead of granting inline. The request
 * document carries which lifecycle it belongs to:
 *  - `join_admission`: the original shape — confirmation ADMITS (membership + record).
 *  - `member_flag`: the child is ALREADY a member; protections applied at flag time;
 *    confirmation writes the consent record and clears the pending marker; expiry
 *    REMOVES the member (the account survives as a sticky restricted child).
 * Absent field reads as `join_admission` (every pre-existing request).
 */
export const CONSENT_REQUEST_KIND = {
  joinAdmission: "join_admission",
  memberFlag: "member_flag",
} as const;

export type ConsentRequestKind =
  (typeof CONSENT_REQUEST_KIND)[keyof typeof CONSENT_REQUEST_KIND];

export function consentRequestKind(value: unknown): ConsentRequestKind {
  return value === CONSENT_REQUEST_KIND.memberFlag
    ? CONSENT_REQUEST_KIND.memberFlag
    : CONSENT_REQUEST_KIND.joinAdmission;
}

/**
 * The join-request row state while a guardian confirmation is outstanding. The captain
 * ANSWERED (so the 7-day unanswered sweep must not touch it) but admission has not
 * happened (so it is still a LIVE decision every liveness predicate must honor —
 * the FR-77 deletion veto, F-44 dedupe, and cross-family retirement all read it).
 * Old clients parse unknown statuses as `.pending` (fail-open display), which is
 * tolerable precisely because re-approve is idempotent.
 */
export const JOIN_REQUEST_AWAITING_GUARDIAN_STATUS = "awaiting_guardian";

/** Row statuses that mean "a decision about this child is still in flight". */
export const LIVE_JOIN_REQUEST_STATUSES: readonly string[] = [
  "pending",
  JOIN_REQUEST_AWAITING_GUARDIAN_STATUS,
];

// ---------------------------------------------------------------------------
// The "plus" notice (§3.1.2 step 4)
// ---------------------------------------------------------------------------

/**
 * FR-59.1: the second notice sent ≥24h after confirmation, carrying the revocation
 * path. It is what distinguishes email_plus (§312.5(b)(2)(viii)) from a bare email
 * click — REQUIRED for the method's lawfulness, not a courtesy. 24h is the floor;
 * the scheduler's cadence adds at most its own period on top.
 */
export const CONSENT_PLUS_NOTICE_DELAY_MS = 24 * 60 * 60 * 1000;

/**
 * Send-failure bound. Attempts are spaced by the scheduler's cadence, so this is
 * hours of retrying a transient outage, after which the request is marked abandoned
 * (loudly — an unsent plus notice is a lawfulness gap the FR-64 reconcile surfaces)
 * and the guardian's address is purged rather than retained indefinitely.
 */
export const CONSENT_PLUS_NOTICE_MAX_SEND_ATTEMPTS = 24;

/**
 * Dev knob (§3.1.2 checklist item 5): `CONSENT_PLUS_NOTICE_DELAY_MINUTES` in the
 * per-project functions `.env` file shortens the delay so the notice is testable
 * same-day. Anything unset/invalid/non-positive falls back to the 24h default —
 * production, whose env file never sets the knob, keeps the lawfulness floor.
 */
export function resolvePlusNoticeDelayMillis(override: string): number {
  const minutes = Number.parseInt(override, 10);
  if (Number.isInteger(minutes) && minutes > 0) return minutes * 60_000;
  return CONSENT_PLUS_NOTICE_DELAY_MS;
}

/**
 * Reconcile tripwire (§3.1.2 step 8): a confirmed request still unsent this long after
 * confirmation means the delivery job itself is broken (it aims for 24h–24h15m), not
 * merely slow. Knob-independent on purpose — with the dev knob set, notices send in
 * minutes and never come near this line.
 */
export const CONSENT_PLUS_NOTICE_OVERDUE_MS = 48 * 60 * 60 * 1000;

/**
 * Whether a consent-request document is due its plus notice. Confirmed requests only;
 * a sent or abandoned stamp is terminal. The status re-check is deliberate defense —
 * the caller's query already filters on it, but this predicate is the pinned truth.
 */
export function isPlusNoticeDue(
  data: {
    status?: unknown;
    confirmedAtMillis?: unknown;
    plusNoticeSentAtMillis?: unknown;
    plusNoticeAbandonedAtMillis?: unknown;
  },
  nowMillis: number,
  delayMillis: number
): boolean {
  if (data.status !== CONSENT_REQUEST_STATUS.confirmed) return false;
  if (typeof data.confirmedAtMillis !== "number") return false;
  if (data.plusNoticeSentAtMillis !== undefined) return false;
  if (data.plusNoticeAbandonedAtMillis !== undefined) return false;
  return data.confirmedAtMillis + delayMillis <= nowMillis;
}

// ---------------------------------------------------------------------------
// R5 (owner 2026-11-18): a request is kept only while something still reads it
// ---------------------------------------------------------------------------

/**
 * What a request document holds once its last duty is done. The legal evidence of consent
 * is NOT this document: both FR-64 commits copy the scope vector, both text versions, the
 * policy versions and the request id into the GRANTED audit row and
 * `users/{child}/private/guardianship`. After a CONFIRMED request's plus notice is sent
 * (or abandoned), the only remaining reader is the confirmation endpoint answering a
 * re-opened link ("Already confirmed"), and `decideConsentConfirmation` reads exactly
 * status, expiry, attempts and the nonce hash; the page language comes from
 * noticeLanguage. `attempts` stays so a link locked by brute force stays locked. The
 * plus-notice stamps stay so `isPlusNoticeDue` never sees the tombstone as due again.
 * Nothing that names a person or a family survives: no child or family name, no uid, no
 * address, no provider message id, no link nonce, no scope evidence.
 */
export const CONSENT_REQUEST_TOMBSTONE_KEYS: readonly string[] = [
  "status",
  "kind",
  "nonceHash",
  "expiresAtMillis",
  "noticeLanguage",
  "attempts",
  "requestedAtMillis",
  "confirmedAtMillis",
  "plusNoticeSentAtMillis",
  "plusNoticeAbandonedAtMillis",
];

/** Stamped on a tombstone when it is written; part of the tombstone's key set. */
export const CONSENT_REQUEST_STRIPPED_AT_FIELD = "strippedAtMillis";

/** The tombstone for a request: the whitelisted keys it holds, plus the strip stamp. */
export function buildConsentRequestTombstone(
  data: Record<string, unknown>,
  nowMillis: number
): Record<string, unknown> {
  const tombstone: Record<string, unknown> = {};
  for (const key of CONSENT_REQUEST_TOMBSTONE_KEYS) {
    if (data[key] !== undefined) tombstone[key] = data[key];
  }
  tombstone[CONSENT_REQUEST_STRIPPED_AT_FIELD] = nowMillis;
  return tombstone;
}

export type ConsentRequestRetentionAction = "keep" | "strip" | "delete";

/**
 * R5: what retention does with one request document now.
 *
 *  - `pending` → keep. The email trigger, the confirm endpoint, reuse / supersede, the
 *    expiry sweep and the nightly reconcile's pending window all read the live document.
 *  - `confirmed`, plus notice neither sent nor abandoned → keep. The plus-notice job needs
 *    the address, both names, kind, language and vector; the reconcile's overdue check
 *    needs `confirmedAtMillis`.
 *  - `confirmed`, plus notice done → strip to the tombstone while the link could still be
 *    opened (before `expiresAtMillis`); delete once it has expired, or at once when it is
 *    already past expiry. A document that is already a tombstone is kept until then.
 *  - any other status (`superseded`, `expired`, anything unknown) → delete. A superseded
 *    link is refused uniformly, which is exactly what a missing document answers, and
 *    `expired` is only ever written after the expiry has passed.
 */
export function consentRequestRetentionAction(
  data: Record<string, unknown>,
  nowMillis: number
): ConsentRequestRetentionAction {
  if (data.status === CONSENT_REQUEST_STATUS.pending) return "keep";
  if (data.status !== CONSENT_REQUEST_STATUS.confirmed) return "delete";
  if (data.plusNoticeSentAtMillis === undefined && data.plusNoticeAbandonedAtMillis === undefined) {
    return "keep";
  }
  if (typeof data.expiresAtMillis !== "number" || data.expiresAtMillis <= nowMillis) {
    return "delete";
  }
  const isTombstone =
    data[CONSENT_REQUEST_STRIPPED_AT_FIELD] !== undefined &&
    Object.keys(data).every(
      (key) =>
        key === CONSENT_REQUEST_STRIPPED_AT_FIELD || CONSENT_REQUEST_TOMBSTONE_KEYS.includes(key)
    );
  return isTombstone ? "keep" : "strip";
}

// ---------------------------------------------------------------------------
// Nonce + confirmation token
// ---------------------------------------------------------------------------

export function mintConsentNonce(): string {
  return randomBytes(16).toString("hex");
}

export function hashConsentNonce(nonce: string): string {
  return createHash("sha256").update(nonce, "utf8").digest("hex");
}

/** Constant-time comparison of a presented nonce against the stored hash. */
export function consentNonceMatches(presentedNonce: string, storedHash: string): boolean {
  const presented = createHash("sha256").update(presentedNonce, "utf8").digest();
  const stored = Buffer.from(storedHash, "hex");
  return presented.length === stored.length && timingSafeEqual(presented, stored);
}

/** The emailed link's token: `<requestId>.<nonce>`, both URL-safe by construction. */
export function formatConsentToken(requestId: string, nonce: string): string {
  return `${requestId}.${nonce}`;
}

export function parseConsentToken(
  token: unknown
): { requestId: string; nonce: string } | null {
  if (typeof token !== "string" || token.length > 200) return null;
  const separator = token.indexOf(".");
  if (separator <= 0 || separator === token.length - 1) return null;
  const requestId = token.slice(0, separator);
  const nonce = token.slice(separator + 1);
  if (!/^[A-Za-z0-9]{1,40}$/.test(requestId) || !/^[a-f0-9]{32}$/.test(nonce)) return null;
  return { requestId, nonce };
}

// ---------------------------------------------------------------------------
// Validation
// ---------------------------------------------------------------------------

/**
 * FR-110 marker shape: `(birthYear + 13) * 100 + birthMonth`. Plausibility-bounded so a
 * corrupted client cannot stamp garbage the age-out machinery would later act on.
 */
export function isValidAgeOutYearMonth(value: unknown): value is number {
  if (typeof value !== "number" || !Number.isInteger(value)) return false;
  const month = value % 100;
  const year = Math.floor(value / 100);
  return month >= 1 && month <= 12 && year >= 1913 && year <= 2100;
}

export interface ConsentRequestDecisionInput {
  status: string;
  expiresAtMillis: number;
  attempts: number;
  nowMillis: number;
  presentedNonce: string;
  storedNonceHash: string;
}

export type ConsentRequestDecision =
  | { kind: "confirm" }
  | { kind: "already_confirmed" }
  | { kind: "expired" }
  | { kind: "refused" };

/**
 * The endpoint's whole gate as one pure function. Refusals are UNIFORM ("refused") for
 * wrong nonce, superseded requests, and attempt exhaustion — the link is a bearer
 * credential, and differentiated errors are an oracle (FR-24's discipline, applied to
 * the one surface that has no App Check).
 */
export function decideConsentConfirmation(
  input: ConsentRequestDecisionInput
): ConsentRequestDecision {
  if (input.attempts >= CONSENT_CONFIRM_MAX_ATTEMPTS) return { kind: "refused" };
  if (!consentNonceMatches(input.presentedNonce, input.storedNonceHash)) {
    return { kind: "refused" };
  }
  // A correct link is told the truth about its own request's state — the holder proved
  // possession, so state answers are not an oracle to them.
  if (input.status === CONSENT_REQUEST_STATUS.confirmed) return { kind: "already_confirmed" };
  if (input.status === CONSENT_REQUEST_STATUS.expired) return { kind: "expired" };
  if (input.status !== CONSENT_REQUEST_STATUS.pending) return { kind: "refused" };
  if (input.nowMillis > input.expiresAtMillis) return { kind: "expired" };
  return { kind: "confirm" };
}

// ---------------------------------------------------------------------------
// Consent-request email (NP-1 direct notice + confirmation link)
// ---------------------------------------------------------------------------

/** HTML-escapes text placed in an email or page body (also used by the endpoint's notice pages). */
export function escapeHtml(value: string): string {
  return value
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

/**
 * Escapes only `&`, `<` and `>`: enough for text inside an element (never an attribute
 * value). Used for the notice copy that the builders inserted verbatim before slice 6,
 * so the English HTML stays byte-identical while the Spanish and French copy is still
 * escaped; the copy that was `escapeHtml`-ed before keeps `escapeHtml`.
 */
export function escapeHtmlText(value: string): string {
  return value.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

// ---------------------------------------------------------------------------
// F-21: the scope restatement and the notice templates (text in consentNoticeStrings.ts)
// ---------------------------------------------------------------------------

function kindVariant(variants: ConsentNoticeKindVariants, kind: ConsentRequestKind | undefined): string {
  return kind === CONSENT_REQUEST_KIND.memberFlag ? variants.memberFlag : variants.join;
}

type NoticeTemplateValues = Partial<Record<"child" | "family" | "hours", string>>;

/**
 * Fills a notice template's `{child}`, `{family}` and `{hours}` placeholders in one pass
 * (a value that itself contains a placeholder is never re-read). The template's own text
 * goes through `escapeLiteral`; the values are inserted as given, so the caller decides
 * how a name is presented (quoted in text, escaped and bold in HTML).
 */
function fillNoticeTemplate(
  template: string,
  values: NoticeTemplateValues,
  escapeLiteral: (value: string) => string = (value) => value
): string {
  return template
    .split(/(\{(?:child|family|hours)\})/)
    .map((part, index) => {
      if (index % 2 === 0) return escapeLiteral(part);
      const value = values[part.slice(1, -1) as keyof NoticeTemplateValues];
      if (value === undefined) {
        throw new Error(`consent notice: no value for ${part}`);
      }
      return value;
    })
    .join("");
}

/** The names as plain text (the language's quotes) and as HTML (escaped, bold). */
function noticeNames(
  strings: ConsentNoticeStrings,
  familyDisplayName: string,
  childName: string
): { text: NoticeTemplateValues; html: NoticeTemplateValues; bare: NoticeTemplateValues } {
  const quote = (name: string) => `${strings.nameQuote.open}${name}${strings.nameQuote.close}`;
  return {
    text: { family: quote(familyDisplayName), child: quote(childName) },
    html: {
      family: `<strong>${escapeHtml(familyDisplayName)}</strong>`,
      child: `<strong>${escapeHtml(childName)}</strong>`,
    },
    bare: { family: familyDisplayName, child: childName },
  };
}

/** A stored name, or the language's fallback when the request carries none. */
function nameOrFallback(value: string | undefined, fallback: string): string {
  return typeof value === "string" && value.trim().length > 0 ? value : fallback;
}

/** ` lang="es"` on a non-English notice's root element; nothing on English (unchanged markup). */
function langAttribute(language: ConsentNoticeLanguage): string {
  return language === "en" ? "" : ` lang="${language}"`;
}

/**
 * The restatement lines for one vector: the core line only when core is granted, then
 * one sentence listing every scope whose state is `unavailable`, in catalog order
 * (omitted when there is none). Nothing is said about a scope the vector does not grant
 * or list, so the text can never claim more than the record holds.
 */
function scopeRestatementLines(
  vector: ConsentScopeVector,
  coreLine: string,
  unavailable: { prefix: string; suffix: string },
  strings: ConsentNoticeStrings
): string[] {
  const lines: string[] = [];
  if (vector.core?.state === "granted") lines.push(coreLine);
  const names = CONSENT_SCOPE_CATALOG.filter(
    (entry) => vector[entry.id]?.state === "unavailable"
  ).map((entry) => {
    if (entry.id === "core") {
      throw new Error("consent notice: core can never be listed as unavailable");
    }
    return strings.scopeListNames[entry.id];
  });
  if (names.length > 0) {
    lines.push(`${unavailable.prefix}${formatConsentNoticeList(names, strings.list)}${unavailable.suffix}`);
  }
  return lines;
}

export interface ConsentRequestEmailInput {
  /** Named `familyDisplayName` deliberately: the auditRedaction lint bans `familyName:` keys
   * source-wide to keep family names out of audit rows; this one goes into the NP-1 notice
   * email, which is meaningless without it, and never into an audit write. Blank renders
   * as the language's "your family". */
  familyDisplayName: string;
  /** Blank renders as the language's "your family's player". */
  childUserName: string;
  confirmUrl: string;
  envLabel: string;
  ttlHours: number;
  /** Which lifecycle the notice describes; the lede and the refusal consequence differ. */
  kind?: ConsentRequestKind;
  /** F-21: the request's stored vector (validated at claim); the restatement is built from it alone. */
  scopeVector: ConsentScopeVector;
  /** F-21 slice 6: the request's stored noticeLanguage (resolved); English when absent. */
  language?: ConsentNoticeLanguage;
}

/**
 * NP-1 direct notice, verbatim obligations (§312.4(c)(1)): what is collected, that the
 * parent's consent is required for collection/use, how to grant it, the hyperlink to the
 * online notice (the Privacy Policy line, C14), and that the child's information is
 * deleted if consent is not obtained. Every word comes from
 * consentNoticeStrings.ts in the request's language (en / es / fr); the text and HTML
 * parts carry the same lines.
 */
export function buildConsentRequestEmailContent(
  input: ConsentRequestEmailInput
): { subject: string; html: string; text: string } {
  const language = input.language ?? "en";
  const strings = consentNoticeStrings(language);
  const names = noticeNames(
    strings,
    nameOrFallback(input.familyDisplayName, strings.fallback.family),
    nameOrFallback(input.childUserName, strings.fallback.child)
  );
  const subjectPrefix = input.envLabel ? `[${input.envLabel}] ` : "";
  const subject = `${subjectPrefix}${fillNoticeTemplate(
    kindVariant(strings.request.subject, input.kind),
    names.bare
  )}`;

  const lede = kindVariant(strings.request.lede, input.kind);
  const refusalConsequence = kindVariant(strings.request.refusal, input.kind);
  const hours = { hours: String(input.ttlHours) };
  const restatement = scopeRestatementLines(
    input.scopeVector,
    kindVariant(strings.request.scopeCore, input.kind),
    strings.scopesUnavailable,
    strings
  );
  const { notCollected, whoCanSee, howUsed, privacyPolicy } = strings.request;

  const noticeText = [
    fillNoticeTemplate(lede, names.text),
    ``,
    strings.request.scopesHeading,
    ...restatement,
    notCollected,
    `${whoCanSee.label} ${whoCanSee.body}`,
    `${howUsed.label} ${howUsed.body}`,
    // C14 (16 CFR 312.4(c)(1)): the hyperlink to the online notice, the Privacy Policy
    // page in the notice's own language.
    `${privacyPolicy.label} ${privacyPolicy.body} ${privacyPolicy.url}`,
    ``,
    fillNoticeTemplate(strings.request.linkIntro, hours),
    input.confirmUrl,
    ``,
    refusalConsequence,
  ].join("\n");

  const html = [
    `<div${langAttribute(language)} style="font-family:-apple-system,Segoe UI,Roboto,sans-serif;max-width:560px;margin:0 auto;padding:24px;color:#1c1c1e;">`,
    `<h2 style="color:#1d4ed8;">${escapeHtmlText(strings.request.title)}</h2>`,
    `<p>${fillNoticeTemplate(lede, names.html, escapeHtmlText)}</p>`,
    `<p><strong>${escapeHtml(strings.request.scopesHeading)}</strong></p>`,
    ...restatement.map((line) => `<p>${escapeHtml(line)}</p>`),
    `<p>${escapeHtml(notCollected)}</p>`,
    `<p><strong>${escapeHtmlText(whoCanSee.label)}</strong> ${escapeHtmlText(whoCanSee.body)}</p>`,
    `<p><strong>${escapeHtmlText(howUsed.label)}</strong> ${escapeHtmlText(howUsed.body)}</p>`,
    `<p><strong>${escapeHtmlText(privacyPolicy.label)}</strong> ${escapeHtmlText(privacyPolicy.body)} <a href="${escapeHtml(privacyPolicy.url)}" style="color:#1d4ed8;">${escapeHtmlText(privacyPolicy.url)}</a></p>`,
    // A table cell with an inline-block link: a label that wraps (Spanish and French on a
    // phone) stays inside one box. A plain padded <a> is inline, so each wrapped line drew
    // its own box over the other (owner device pass 2026-11-19, Gmail iOS).
    `<table role="presentation" align="center" cellspacing="0" cellpadding="0" border="0" style="margin:32px auto;"><tr><td align="center" bgcolor="#1d4ed8" style="border-radius:10px;"><a href="${escapeHtml(input.confirmUrl)}" style="display:inline-block;background:#1d4ed8;color:#ffffff;padding:12px 24px;border-radius:10px;text-decoration:none;font-weight:600;line-height:1.3;text-align:center;">${escapeHtmlText(strings.consentButton)}</a></td></tr></table>`,
    `<p style="font-size:13px;color:#6b7280;">${fillNoticeTemplate(strings.request.linkExpiry, hours, escapeHtmlText)} ${escapeHtml(refusalConsequence)}</p>`,
    `</div>`,
  ].join("");

  return { subject, html, text: noticeText };
}

// ---------------------------------------------------------------------------
// Confirmation endpoint: method routing + the GET interstitial
// ---------------------------------------------------------------------------

/**
 * Finding 2026-08-28 (live): mail security scanners and preview proxies follow GET
 * links automatically — observed as three valid-link hits in four seconds with no
 * human involved. A consent COMMIT on GET therefore lets a robot grant §312.5
 * consent while the request is pending. The commit moves to POST (scanners follow
 * links; they do not submit forms); GET serves a form and touches NOTHING — no doc
 * read, no attempt count, no state oracle.
 */
export type ConsentEndpointAction = "serve_form" | "process" | "method_not_allowed";

export function consentEndpointAction(method: unknown): ConsentEndpointAction {
  switch (typeof method === "string" ? method.toUpperCase() : "") {
    case "GET":
    case "HEAD":
      return "serve_form";
    case "POST":
      return "process";
    default:
      return "method_not_allowed";
  }
}

const STACKED_SECTION_DIVIDER = `<hr style="border:none;border-top:1px solid #e5e7eb;margin:32px 0;">`;

/**
 * F-21 slice 6: a page whose language is not known — the pre-button page (it reads
 * nothing about the request) and the endpoint pages served before a link is verified —
 * shows its whole content in English, Español and Français, stacked, each section
 * marked with its `lang` and labelled with its language's name. `languageLinks` adds
 * one line of in-page links to the three sections at the top of the page.
 */
export function buildStackedNoticePage(input: {
  /** The page title's text in one language; the three are joined with " · ". */
  title: (strings: ConsentNoticeStrings) => string;
  /** Already-escaped HTML for one language's section. */
  section: (strings: ConsentNoticeStrings, language: ConsentNoticeLanguage) => string;
  titlePrefix?: string;
  languageLinks?: boolean;
}): string {
  const title = CONSENT_NOTICE_LANGUAGES.map((language) =>
    escapeHtmlText(input.title(consentNoticeStrings(language)))
  ).join(" · ");
  const links = CONSENT_NOTICE_LANGUAGES.map(
    (language) =>
      `<a href="#${language}" lang="${language}">${escapeHtmlText(consentNoticeStrings(language).languageName)}</a>`
  ).join(" · ");
  const sections = CONSENT_NOTICE_LANGUAGES.map(
    (language) =>
      `<section id="${language}" lang="${language}"><p style="font-size:12px;font-weight:600;color:#6b7280;margin:0;">${escapeHtmlText(consentNoticeStrings(language).languageName)}</p>${input.section(consentNoticeStrings(language), language)}</section>`
  );
  return [
    `<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${input.titlePrefix ?? ""}${title}</title></head>`,
    `<body style="font-family:-apple-system,Segoe UI,Roboto,sans-serif;max-width:560px;margin:48px auto;padding:0 24px;color:#1c1c1e;">`,
    input.languageLinks ? `<p style="font-size:14px;">${links}</p>` : ``,
    sections.join(STACKED_SECTION_DIVIDER),
    `</body></html>`,
  ].join("");
}

/**
 * The interstitial is deliberately GENERIC: it is served for any shape-valid token
 * WITHOUT verifying the nonce (verification costs an attempt and answers questions —
 * both belong to the POST), so it must not read the request document or name the
 * child or family. The guardian just read those names in the email that carried the
 * link; this page only asks for the human act the method requires.
 *
 * F-21: it is also where the consent act happens, so it restates the terms before the
 * button — kind-neutral, and derived from CONSENT_SCOPE_CATALOG alone (the vector every
 * request carries at launch: required scopes granted, frozen ones unavailable), never
 * from the request. Once a scope becomes optional this needs a carrier that is not a
 * document read, for example a selection digest in the signed token.
 *
 * Slice 6: not reading the request also means not knowing its noticeLanguage, so the
 * page is trilingual — English, Español, Français stacked — and each language's section
 * restates the terms before its own button (all three post the same token).
 */
export function buildConsentInterstitialPage(input: {
  token: string;
  envLabel: string;
}): string {
  const prefix = input.envLabel ? `[${input.envLabel}] ` : "";
  const catalogVector = buildScopeVector(
    CONSENT_SCOPE_CATALOG.filter((entry) => entry.availability === "required").map(
      (entry) => entry.id
    )
  );
  const token = escapeHtml(input.token);
  return buildStackedNoticePage({
    titlePrefix: prefix,
    title: (strings) => strings.interstitial.pageTitle,
    languageLinks: true,
    section: (strings) => {
      const restatement = scopeRestatementLines(
        catalogVector,
        strings.interstitial.scopeCore,
        strings.scopesUnavailable,
        strings
      );
      return [
        `<h2 style="color:#1d4ed8;">${escapeHtmlText(strings.interstitial.title)}</h2>`,
        `<p>${escapeHtmlText(strings.interstitial.intro)}</p>`,
        `<p><strong>${escapeHtml(strings.interstitial.scopesHeading)}</strong></p>`,
        ...restatement.map((line) => `<p>${escapeHtml(line)}</p>`),
        `<form method="post"><input type="hidden" name="t" value="${token}">`,
        `<button type="submit" style="background:#1d4ed8;color:#ffffff;padding:12px 24px;border-radius:10px;border:none;font-size:16px;font-weight:600;cursor:pointer;">${escapeHtmlText(strings.consentButton)}</button>`,
        `</form>`,
        `<p style="font-size:13px;color:#6b7280;margin-top:24px;">${escapeHtmlText(strings.interstitial.footer)}</p>`,
      ].join("");
    },
  });
}

// ---------------------------------------------------------------------------
// The "plus" notice email (delayed confirmation + revocation path)
// ---------------------------------------------------------------------------

export interface ConsentPlusNoticeEmailInput {
  /** See `ConsentRequestEmailInput.familyDisplayName` for the naming rationale. Blank
   * renders as the language's "your family". */
  familyDisplayName: string;
  /** Blank renders as the language's "your family's player". */
  childUserName: string;
  envLabel: string;
  /** Selects the kind-specific "What you agreed to" line. */
  kind?: ConsentRequestKind;
  /** F-21: the vector retained on the confirmed request; the restatement is built from it alone. */
  scopeVector: ConsentScopeVector;
  /** F-21 slice 6: the request's stored noticeLanguage (resolved); English when absent. */
  language?: ConsentNoticeLanguage;
}

/**
 * The §312.5(b)(2)(viii) delayed confirmatory notice: a record of the consent the
 * guardian gave, and the standing path to withdraw it (Family settings in the app).
 * Deliberately dateless — the guardian's local date can differ from any timestamp we
 * would print, and "recently" is the truthful framing at every delay setting. Written
 * in the request's language (en / es / fr), like the NP-1 email.
 */
export function buildConsentPlusNoticeEmailContent(
  input: ConsentPlusNoticeEmailInput
): { subject: string; html: string; text: string } {
  const language = input.language ?? "en";
  const strings = consentNoticeStrings(language);
  const names = noticeNames(
    strings,
    nameOrFallback(input.familyDisplayName, strings.fallback.family),
    nameOrFallback(input.childUserName, strings.fallback.child)
  );
  const subjectPrefix = input.envLabel ? `[${input.envLabel}] ` : "";
  const subject = `${subjectPrefix}${fillNoticeTemplate(strings.plus.subject, names.bare)}`;
  const restatement = scopeRestatementLines(
    input.scopeVector,
    kindVariant(strings.plus.scopeCore, input.kind),
    strings.plus.scopesUnavailable,
    strings
  );
  const { withdraw, notYou } = strings.plus;

  const text = [
    fillNoticeTemplate(strings.plus.intro, names.text),
    ``,
    strings.plus.scopesHeading,
    ...restatement,
    ``,
    `${withdraw.label} ${withdraw.body}`,
    ``,
    notYou,
  ].join("\n");

  const html = [
    `<div${langAttribute(language)} style="font-family:-apple-system,Segoe UI,Roboto,sans-serif;max-width:560px;margin:0 auto;padding:24px;color:#1c1c1e;">`,
    `<h2 style="color:#1d4ed8;">${escapeHtmlText(strings.plus.title)}</h2>`,
    `<p>${fillNoticeTemplate(strings.plus.intro, names.html, escapeHtmlText)}</p>`,
    `<p><strong>${escapeHtml(strings.plus.scopesHeading)}</strong></p>`,
    ...restatement.map((line) => `<p>${escapeHtml(line)}</p>`),
    `<p><strong>${escapeHtmlText(withdraw.label)}</strong> ${escapeHtmlText(withdraw.body)}</p>`,
    `<p style="font-size:13px;color:#6b7280;">${escapeHtmlText(notYou)}</p>`,
    `</div>`,
  ].join("");

  return { subject, html, text };
}
