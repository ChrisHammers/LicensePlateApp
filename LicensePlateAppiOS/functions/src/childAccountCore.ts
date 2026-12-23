/**
 * Child-signal core — COPPA remediation F-5a (FR-1…FR-6, FR-25…FR-28, FR-31, §11).
 *
 * Pure decision logic and consent-record builders for the per-child family-member signal.
 * No Firebase imports at all, so every rule here is unit-testable. The Firestore wiring
 * lives in `familyChildStatusFlows.ts` / `familyChildStatus.ts` / `childConsent.ts`.
 *
 * Vocabulary (§4 of the SRS):
 *  - `users/{uid}.isChildAccount == true` — the authoritative child flag. Missing ⇒ NOT a
 *    child (matches the missing-`isRegistered`-⇒-registered convention).
 *  - "Unconsented child" — flag true and no active family (provisional after
 *    `declareChildRegistration`, or post-revocation sticky). Restricted state: cloud
 *    gameplay collection stops (FR-28).
 *  - "Correction" clears the flag because the person is not / no longer under 13.
 *    "Revocation" ends consent for someone who is still a child — the flag stays true.
 */

import {
  CONSENT_SCOPES_INVALID_MESSAGE,
  CONSENT_TEXT_OUTDATED_MESSAGE,
} from "./consentNoticeStrings";
import {
  ADULT_YEAR_MONTH_INVALID_REASON,
  AGE_GROUP_INVALID_REASON,
  MEMBER_IS_CAPTAIN_REASON,
  TEEN_CLEAR_EVIDENCE_REQUIRED_REASON,
  TEEN_CLEAR_REASON_REQUIRED_REASON,
} from "./callableRefusalReasons";

// ---------------------------------------------------------------------------
// Consent-record constants (§11.1) — event types MUST match the retention
// exemption list in `retentionCore.ts` so these rows survive the audit-log
// retention job forever (G-7). `childAccountCore.test.ts` pins the match.
// ---------------------------------------------------------------------------

export const AUDIT_PARENTAL_CONSENT_GRANTED = "AUDIT_PARENTAL_CONSENT_GRANTED";
export const AUDIT_PARENTAL_CONSENT_CORRECTED = "AUDIT_PARENTAL_CONSENT_CORRECTED";
export const AUDIT_PARENTAL_CONSENT_REVOKED = "AUDIT_PARENTAL_CONSENT_REVOKED";
export const AUDIT_CHILD_REGISTRATION_DECLARED = "AUDIT_CHILD_REGISTRATION_DECLARED";
/** L41: the email_plus follow-up notice was sent or given up (ids only; admissionRequestRetention.ts). */
export const AUDIT_PARENTAL_CONSENT_PLUS_NOTICE = "AUDIT_PARENTAL_CONSENT_PLUS_NOTICE";
/**
 * SRS L125: a change of a player's age group to or from "teen" made by a decision (the
 * player's own answer or Apple's at the age screen, a creator or a captain). Uid-only
 * (`buildAgeGroupChangedMetadata`), never the month. NOT a consent record: not in
 * CHILD_CONSENT_EVENT_TYPES (so not in the parent's consent history) and not
 * retention-exempt (a general audit row, purged after AUDIT_LOG_RETENTION_MONTHS).
 */
export const AUDIT_AGE_GROUP_CHANGED = "age_group_changed";

export const CHILD_CONSENT_EVENT_TYPES: readonly string[] = [
  AUDIT_CHILD_REGISTRATION_DECLARED,
  AUDIT_PARENTAL_CONSENT_GRANTED,
  AUDIT_PARENTAL_CONSENT_CORRECTED,
  AUDIT_PARENTAL_CONSENT_REVOKED,
];

/**
 * Versions stamped on every consent capture (FR-31). These are the durable
 * evidence of exactly which wording a parent consented to, so the DISCIPLINE
 * matters more than the format: ANY edit to the consent copy, the guardian
 * affirmation sentence, ToS §2, or Privacy Policy §12 MUST bump the matching
 * constant in the same commit. Policy versions pin the git commit that last
 * touched the legal text in HelpAboutView.swift (owner-maintained; no external
 * counsel pre-launch per owner decision 2026-08-10 — see SRS OQ-2).
 * A date+slug version ("YYYY-MM-DD.slug") is acceptable when the wording change
 * lands in the same change as the bump — the change itself is the pin.
 *
 * 2026-12-20, THE OWNER'S RULE (it replaces the formats above and every "pre-release
 * exception" note below): each label is the plain date, "YYYY-MM-DD", of the day its
 * text last changed, and it is set in the same commit as the text change. One value in
 * the code, so dev and production carry the same label once the same code is deployed
 * to both. That day the policy
 * wording pass changed the consent cards, the consent e-mail and pages, the Privacy
 * Policy and the Terms, so every label below became "2026-12-20"; the guardian sentence
 * did not change and takes the same date on his word ("the current version is what all
 * of them should be changed to"). The app sends CONSENT_TEXT_VERSION and is refused when
 * it differs (`checkConsentCapture`), so a new label needs the app build and the
 * functions deploy together.
 * A second change of a text on the same day keeps that day's label; the owner accepted
 * that two wordings of one day share a label ("Yes that's fine. We won't have a new app
 * version to change the number they saw. Unless we do remote config later").
 * `consentLabelDateGuard.test.ts` reads this file's history and fails while a label is
 * older than the last change of its text (a hash below that moved); setting the label to
 * the current day puts it right.
 */
export const CONSENT_TEXT_VERSION = "2026-12-23";
export const AFFIRMATION_VERSION = "2026-12-20";

/**
 * SHA-256 hex digest of `JSON.stringify([en, es, fr])` for the localized
 * `family.child.guardian_affirmation` string (the sentence AFFIRMATION_VERSION pins —
 * see the header comment in `FamilyChildConsentBlock.swift`). Recorded here, alongside
 * the version, as a machine-checkable lock: `affirmationTextLock.test.ts` recomputes
 * this hash from the live `en/es/fr.lproj/Localizable.strings` files on every run and
 * fails if it drifts. If you're updating this constant because the wording
 * intentionally changed, bump BOTH `AFFIRMATION_VERSION` and `CONSENT_TEXT_VERSION`
 * above in the SAME commit — do not update the hash alone.
 */
export const AFFIRMATION_TEXT_HASH =
  "1051f1534c0e6029d739bfef368462797e7108318abee57517d84307e8b70466";

export const CONSENT_POLICY_VERSIONS: Readonly<Record<string, string>> = {
  // 2026-12-20: sections 2, 4 and 15, the French name and the date changed with the policy
  // wording pass; the label is that date (the owner's rule above).
  termsOfService: "2026-12-20",
  // 2026-11-17 (F-21 slice 2): §12 rewritten — the intro plus the per-scope subsections
  // 12.1–12.5 the consent cards link to, and the "Last updated" date.
  // 2026-11-19: §7 and §10 no longer mention phone-number discovery (removed by N3), and
  // the "Last updated" date moved with them (owner rule: the date changes with the text).
  // 2026-11-24 and 2026-12-01 (NP-2): §4, §9, §11, §12.1 and §12.5 text changed and the
  // "Last updated" date moved to 2026-12-01. The label was KEPT on the owner's word of
  // 2026-12-01 (nothing is released); it is set once before the first release
  // (MANUAL_DUTIES.md F13).
  // 2026-12-20: the exception ended. The policy wording pass changed section 12 and other
  // sections that day and the label is that date (the owner's rule above).
  privacyPolicy: "2026-12-23",
};

/**
 * SRS L133: the policy dates a consent record carries. The app can show a Privacy Policy or
 * Terms of Service published in Remote Config after this build (`LegalDocumentProvider`),
 * and sends the dates of the texts its device shows as `shownPolicyVersions`. A date is
 * taken only when it is a real `YYYY-MM-DD` day, not older than the label above (a
 * published text is always newer than the compiled one) and not later than tomorrow (UTC;
 * the phone's day can be ahead of the server's). Anything else, a missing value included,
 * keeps the label above: lenient on purpose, a consent is never refused over this field.
 * Pure.
 */
export function resolveConsentPolicyVersions(
  shown: unknown,
  nowMillis: number
): Record<string, string> {
  const resolved: Record<string, string> = { ...CONSENT_POLICY_VERSIONS };
  if (typeof shown !== "object" || shown === null || Array.isArray(shown)) return resolved;
  const latest = new Date(nowMillis + 24 * 60 * 60 * 1000).toISOString().slice(0, 10);
  for (const key of Object.keys(CONSENT_POLICY_VERSIONS)) {
    const value = (shown as Record<string, unknown>)[key];
    if (typeof value !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(value)) continue;
    const parsed = new Date(`${value}T00:00:00Z`);
    if (Number.isNaN(parsed.getTime()) || parsed.toISOString().slice(0, 10) !== value) continue;
    if (value < CONSENT_POLICY_VERSIONS[key] || value > latest) continue;
    resolved[key] = value;
  }
  return resolved;
}

/**
 * SHA-256 hex digests of the live Terms of Service and Privacy Policy text in English,
 * Spanish and French (`policyTextLock.test.ts` says exactly which strings). The test
 * recomputes them on every run, so no sentence of either policy can change unnoticed.
 * When one moves, the matching label in CONSENT_POLICY_VERSIONS above and the policy's
 * "Last updated" line become that day's date in the same commit;
 * `consentLabelDateGuard.test.ts` stays red while the label is older than the change.
 * Not read by the functions.
 */
export const TERMS_OF_SERVICE_TEXT_HASH =
  "1b1e080e5029efbe61fbf42958094dbd931b87731edaa99699203cf1f82f37f3";
export const PRIVACY_POLICY_TEXT_HASH =
  "2b1e828d16b34bd79d5c3112f845ad5c059172f3009cfc493d613af5e5c5c29c";

/**
 * SHA-256 hex digest of the app-shown consent text that CONSENT_TEXT_VERSION covers
 * (F-21 / FR-103): the values of `CONSENT_TEXT_KEYS` in `consentTextLock.test.ts`, in
 * that fixed order, for en, es and fr. The test recomputes it from the live
 * `Localizable.strings` files on every run, so changing any of those strings without
 * bumping CONSENT_TEXT_VERSION (and the fixture + Swift constant with it) fails the
 * suite. Update the hash only together with a version bump.
 * 2026-12-01 (pre-release exception, owner's word): §12.1 and the cross-family card text
 * changed and this hash moved WITHOUT a version bump, because nothing is released; the
 * label is set once before the first release (MANUAL_DUTIES.md F13).
 * 2026-12-20 (the same pre-release exception; owner's word "Fix all that is needed"): the
 * policy wording pass changed the consent card and section 12 texts (what is sent before
 * a parent agrees, the home state or province, who can read it, the marked player's
 * account), and this hash moved WITHOUT a version bump.
 * 2026-12-20, later that day: the exception ended. CONSENT_TEXT_VERSION was set to that
 * date (the owner's rule at the top of this block of constants), so label and text agree.
 */
export const CONSENT_TEXT_HASH =
  "16c1626b14a514aafd583334038619b94cae7df9513cf2cdd02897f8df297fdd";

/**
 * Version of the server-only consent notice text (F-21 versionBump, counter 2): every
 * word of the request email, the confirmation link's pre-button page, the endpoint's
 * result pages (confirmed, already confirmed, expired, not valid, error and each
 * permanent failure), the plus notice and the two rejection messages, in English,
 * Spanish and French — all in `consentNoticeStrings.ts`. Stamped on every consent
 * request at creation and copied into the GRANTED row. Never sent by or compared with
 * the client, so a notice-text fix needs no app release.
 * notice-v1 (slice 2) predates the restatements; notice-v2 (slice 3) adds them in
 * English; notice-v3 (slice 6) moves the rest of the notice text into the module and
 * adds es-419 and fr-CA.
 * 2026-12-20: plain date of the last text change (the owner's rule at the top); the
 * policy wording pass changed the request e-mail, the pages and the follow-up notice.
 */
export const CONSENT_NOTICE_TEXT_VERSION = "2026-12-23";

/**
 * SHA-256 hex digest of `consentNoticeTextHashInput()` (every string in
 * `consentNoticeStrings.ts`, every language). `consentNoticeTextLock.test.ts` recomputes
 * it on every run, so changing that text without bumping CONSENT_NOTICE_TEXT_VERSION
 * fails the suite. Update the hash only together with a version bump.
 * 2026-12-01 (pre-release exception, owner's word): the request email's "Who can see it"
 * line (en / es / fr) changed and this hash moved WITHOUT a version bump, because nothing
 * is released; the label is set once before the first release (MANUAL_DUTIES.md F13).
 * 2026-12-11 (the same pre-release exception; owner approved the wording that day): the
 * request email gained its Privacy Policy line with the link to the online notice
 * (C14, 16 CFR 312.4(c)(1); en / es / fr), and this hash moved WITHOUT a version bump.
 * 2026-12-20 (the same pre-release exception; owner's word "Fix all that is needed"): the
 * policy wording pass changed the request email, the consent page, the follow-up notice
 * and the result pages (en / es / fr), and this hash moved WITHOUT a version bump.
 * 2026-12-20, later that day: the exception ended. CONSENT_NOTICE_TEXT_VERSION was set to
 * that date (the owner's rule above CONSENT_TEXT_VERSION), so label and text agree.
 * 2026-12-20, the Quebec texts (SRS L110, way A): the join and member-flag ledes name
 * both age lines, for everyone (the server never uses a member's home place: the e-mail
 * leaves the app before consent), and every list of what is saved says
 * "13 (14 in Quebec)", en / es / fr. The label stays "2026-12-20": the text changed that
 * same day (the owner's rule).
 */
export const CONSENT_NOTICE_TEXT_HASH =
  "c2378613136f9c80784a0f45e8d36fa66cc08f495e13be7d6805a19ce9550456";

// ---------------------------------------------------------------------------
// Consent scope catalog (v3 FR-65 / v4 FR-103, F-21 slice 1)
//
// One closed list of consent scopes, in display order. Lattice precedent: the
// Swift `ConsentScopeCatalog` mirrors these constants, and the test-only fixture
// `consentScopeCatalog.v1.json` (byte-identical to the copy in LicensePlateAppTests/)
// pins both sides — `consentScopeParity.test.ts` here, `ConsentScopeCatalogParityTests`
// in Swift. Nothing loads the JSON at runtime.
//
// Both child-consent entry points validate a selection with `validateConsentScopeSelection`;
// the request stores `buildScopeVector`'s result; both FR-64 commits re-check it with
// `validateStoredConsentEvidence` before recording it.
// ---------------------------------------------------------------------------

export const CONSENT_SCOPE_IDS = [
  "core",
  "analytics_internal",
  "ads_child_directed",
  "location_family_shared",
  "cross_family_visibility",
] as const;

export type ConsentScopeId = (typeof CONSENT_SCOPE_IDS)[number];

/**
 * `required`: always part of a consent; `frozen`: not offered at launch, recorded as
 * `unavailable`; `optional`: exists in the type only — no scope uses it at launch.
 */
export type ConsentScopeAvailability = "required" | "optional" | "frozen";

export interface ConsentScopeCatalogEntry {
  id: ConsentScopeId;
  availability: ConsentScopeAvailability;
  /** In-app Privacy Policy anchor for this scope (`rtr-legal://<policyAnchor>`). */
  policyAnchor: string;
}

export const CONSENT_SCOPE_CATALOG: readonly ConsentScopeCatalogEntry[] = [
  { id: "core", availability: "required", policyAnchor: "privacy-children-core" },
  {
    id: "analytics_internal",
    availability: "frozen",
    policyAnchor: "privacy-children-analytics",
  },
  { id: "ads_child_directed", availability: "frozen", policyAnchor: "privacy-children-ads" },
  {
    id: "location_family_shared",
    availability: "frozen",
    policyAnchor: "privacy-children-location",
  },
  {
    id: "cross_family_visibility",
    availability: "frozen",
    policyAnchor: "privacy-children-cross-family",
  },
];

/** Per-scope practice version (FR-104): a positive integer, bumped only on a material change. */
export const CONSENT_SCOPE_PRACTICE_VERSIONS: Readonly<Record<ConsentScopeId, number>> = {
  core: 1,
  analytics_internal: 1,
  ads_child_directed: 1,
  location_family_shared: 1,
  cross_family_visibility: 1,
};

export type ConsentScopeState = "granted" | "declined" | "unavailable";

/** Always carries all five keys. */
export type ConsentScopeVector = Record<
  ConsentScopeId,
  { state: ConsentScopeState; practiceVersion: number }
>;

export type ConsentScopeSelectionRejectionReason =
  | "not_an_array"
  | "unknown_scope"
  | "duplicate_scope"
  | "required_scope_missing"
  | "frozen_scope_selected";

export type ConsentScopeSelectionResult =
  | { ok: true; selection: ConsentScopeId[] }
  | { ok: false; reason: ConsentScopeSelectionRejectionReason };

function isConsentScopeId(value: unknown): value is ConsentScopeId {
  return (
    typeof value === "string" && (CONSENT_SCOPE_IDS as readonly string[]).includes(value)
  );
}

/**
 * Validates a client-sent scope selection. Checks run in this order, and the first
 * failure is the reason: an array; of known ids; with no duplicates; every required
 * scope present; no frozen scope. At launch the only valid selection is ["core"].
 * The selection comes back in catalog order.
 */
export function validateConsentScopeSelection(raw: unknown): ConsentScopeSelectionResult {
  if (!Array.isArray(raw)) return { ok: false, reason: "not_an_array" };
  if (!raw.every(isConsentScopeId)) return { ok: false, reason: "unknown_scope" };
  const ids = raw as ConsentScopeId[];
  if (new Set(ids).size !== ids.length) return { ok: false, reason: "duplicate_scope" };
  for (const entry of CONSENT_SCOPE_CATALOG) {
    if (entry.availability === "required" && !ids.includes(entry.id)) {
      return { ok: false, reason: "required_scope_missing" };
    }
  }
  for (const entry of CONSENT_SCOPE_CATALOG) {
    if (entry.availability === "frozen" && ids.includes(entry.id)) {
      return { ok: false, reason: "frozen_scope_selected" };
    }
  }
  return {
    ok: true,
    selection: CONSENT_SCOPE_CATALOG.map((entry) => entry.id).filter((id) => ids.includes(id)),
  };
}

/**
 * Builds the full vector for a selection that passed `validateConsentScopeSelection`:
 * frozen scopes are `unavailable`, selected scopes `granted`, any other scope `declined`,
 * each at its current practice version. With the launch selection ["core"] this gives
 * core = granted@1 and the other four = unavailable@1.
 */
export function buildScopeVector(selection: readonly ConsentScopeId[]): ConsentScopeVector {
  const vector = {} as ConsentScopeVector;
  for (const entry of CONSENT_SCOPE_CATALOG) {
    const state: ConsentScopeState =
      entry.availability === "frozen"
        ? "unavailable"
        : selection.includes(entry.id)
          ? "granted"
          : "declined";
    vector[entry.id] = { state, practiceVersion: CONSENT_SCOPE_PRACTICE_VERSIONS[entry.id] };
  }
  return vector;
}

export type StoredScopeVectorRejectionReason =
  | "not_an_object"
  | "missing_scope"
  | "unknown_scope"
  | "malformed_scope_entry"
  | "invalid_state"
  | "required_scope_not_granted"
  | "frozen_scope_not_unavailable"
  | "optional_scope_unavailable"
  | "practice_version_mismatch";

export type StoredScopeVectorResult =
  | { ok: true; vector: ConsentScopeVector }
  | { ok: false; reason: StoredScopeVectorRejectionReason };

const CONSENT_SCOPE_STATES: readonly string[] = ["granted", "declined", "unavailable"];

/**
 * Re-checks a vector read back from storage before it is committed as evidence:
 * exactly the catalog's keys, each an object with no field besides `state` and
 * `practiceVersion`; every required scope `granted`; every frozen scope
 * `unavailable`; an optional scope `granted` or `declined`; and every practiceVersion
 * equal to the current one (a drift means the request predates a material change).
 * On success the vector returned is a fresh object rebuilt from the checked fields.
 */
export function validateStoredScopeVector(
  vector: unknown,
  catalog: readonly ConsentScopeCatalogEntry[] = CONSENT_SCOPE_CATALOG,
  practiceVersions: Readonly<Record<ConsentScopeId, number>> = CONSENT_SCOPE_PRACTICE_VERSIONS
): StoredScopeVectorResult {
  if (typeof vector !== "object" || vector === null || Array.isArray(vector)) {
    return { ok: false, reason: "not_an_object" };
  }
  const record = vector as Record<string, unknown>;
  const catalogIds: readonly string[] = catalog.map((entry) => entry.id);
  if (Object.keys(record).some((key) => !catalogIds.includes(key))) {
    return { ok: false, reason: "unknown_scope" };
  }
  const checked = {} as ConsentScopeVector;
  for (const entry of catalog) {
    const value = record[entry.id];
    if (value === undefined) {
      return { ok: false, reason: "missing_scope" };
    }
    if (
      typeof value !== "object" ||
      value === null ||
      Array.isArray(value) ||
      Object.keys(value).some((key) => key !== "state" && key !== "practiceVersion")
    ) {
      return { ok: false, reason: "malformed_scope_entry" };
    }
    const { state, practiceVersion } = value as Record<string, unknown>;
    if (typeof state !== "string" || !CONSENT_SCOPE_STATES.includes(state)) {
      return { ok: false, reason: "invalid_state" };
    }
    if (entry.availability === "required" && state !== "granted") {
      return { ok: false, reason: "required_scope_not_granted" };
    }
    if (entry.availability === "frozen" && state !== "unavailable") {
      return { ok: false, reason: "frozen_scope_not_unavailable" };
    }
    if (entry.availability === "optional" && state === "unavailable") {
      return { ok: false, reason: "optional_scope_unavailable" };
    }
    if (practiceVersion !== practiceVersions[entry.id]) {
      return { ok: false, reason: "practice_version_mismatch" };
    }
    checked[entry.id] = {
      state: state as ConsentScopeState,
      practiceVersion: practiceVersions[entry.id],
    };
  }
  return { ok: true, vector: checked };
}

/** FR-2: the only reasons a manager may CLEAR the flag (corrections, not withdrawals). */
export const CHILD_STATUS_CORRECTION_REASONS: readonly string[] = [
  "flag_set_in_error",
  "child_turned_13",
];

/**
 * FR-6 / §8.3: reasons a REVOKED record may carry. One per membership-exit path.
 * `member_left_family` covers the self-leave branch of `removeFamilyMember`, which the
 * SRS's enumeration missed but FR-6's "membership ends by any path" requires.
 */
export const CHILD_CONSENT_REVOCATION_REASONS: readonly string[] = [
  "parent_removed_child",
  "member_left_family",
  "family_inactivated",
  "creator_account_deleted",
  "member_account_deleted",
  "auth_user_deleted",
  "parent_requested_deletion",
  // Owner ruling 2026-08-28: a mid-membership child flag whose email_plus request
  // lapsed unconfirmed — refusal by silence removes the member (account survives).
  "consent_not_obtained",
];

export type ChildConsentRevocationReason =
  (typeof CHILD_CONSENT_REVOCATION_REASONS)[number];

/** Roles allowed to set/clear child status and request child data deletion (OQ-1). */
export const CHILD_STATUS_MANAGER_ROLES: readonly string[] = ["creator", "captain"];

/**
 * expectedAgeOutYearMonth sanity window (FR-26): a child is younger than the age line of
 * their home place, so they reach it within that many years. One window for every place,
 * as wide as the highest line: 14 (Quebec, SRS L110; the app's `AgeLinePolicy`). The app's
 * `ExpectedAgeOutYearOptions.maxYearsAhead` is the same number and an app test reads this
 * line to hold the two together.
 */
const MAX_AGE_OUT_YEARS_AHEAD = 14;

// ---------------------------------------------------------------------------
// Flag / state predicates
// ---------------------------------------------------------------------------

/** Authoritative child check on a `users/{uid}` snapshot. Missing flag ⇒ not a child. */
export function isChildAccountUserData(
  data: Record<string, unknown> | undefined | null
): boolean {
  return data?.isChildAccount === true;
}

function hasActiveFamily(data: Record<string, unknown> | undefined | null): boolean {
  const familyId = data?.activeFamilyId;
  return typeof familyId === "string" && familyId.length > 0;
}

/**
 * FR-28: an unconsented child (provisional or post-revocation) has no gameplay or
 * profile-enriching cloud collection. `activeFamilyId` is the server-managed consent
 * proxy: it is set exactly when a manager admits the child and cleared on every exit.
 */
export function isUnconsentedChildUserData(
  data: Record<string, unknown> | undefined | null
): boolean {
  return isChildAccountUserData(data) && !hasActiveFamily(data);
}

/**
 * FR-15: a child who is already in a parent-managed family. A *new* family may not invite
 * them (their consenting manager would silently change); an UNCONSENTED child stays
 * invitable because family admission is exactly the path back to consented play.
 */
export function isChildWithActiveFamilyUserData(
  data: Record<string, unknown> | undefined | null
): boolean {
  return isChildAccountUserData(data) && hasActiveFamily(data);
}

// ---------------------------------------------------------------------------
// SRS L125 — the teen group, set the way a child is set (owner 2026-12-22)
//
// child = `users/{uid}.isChildAccount == true`; teen = `users/{uid}/private/age` holds an
// integer `adultYearMonth` (YYYYMM, the month the player turns 18) that is this month (UTC)
// or later; adult = neither. Child always wins. The record is written by the server only
// (`declareTeenRegistration`, `setFamilyMemberChildStatus`, the join approval); the owner may
// delete it once its month has passed (`firestore.rules`). The family's copy is
// `families/{id}/members/{uid}.isTeen`, server-written, never the month.
// ---------------------------------------------------------------------------

export type AgeGroup = "child" | "teen" | "adult";

/** What a parent may send as `ageGroup` (a child is set with `isChild`). */
export const PARENT_AGE_GROUPS: readonly string[] = ["teen", "adult"];

/** Where the player's own teen answer came from (`declareTeenRegistration`). */
export const TEEN_DECLARATION_SOURCES: readonly string[] = ["age_screen", "apple"];

/** The only reasons a parent may set a teen as an adult (the teen twin of the child list). */
export const TEEN_STATUS_CORRECTION_REASONS: readonly string[] = [
  "flag_set_in_error",
  "teen_turned_18",
];

/**
 * How far ahead the month the player turns 18 may lie: a player of 13 turns 18 within five
 * years; one more year of room.
 */
const MAX_ADULT_YEARS_AHEAD = 6;

/** This month as YYYYMM, in UTC. */
export function utcYearMonth(now: Date): number {
  return now.getUTCFullYear() * 100 + now.getUTCMonth() + 1;
}

/**
 * A month the player turns 18 that may be stored: a whole number YYYYMM with a month of 1 to
 * 12, not earlier than this month (UTC), and a year at most MAX_ADULT_YEARS_AHEAD ahead.
 */
export function isValidAdultYearMonth(value: unknown, now: Date): value is number {
  if (typeof value !== "number" || !Number.isInteger(value)) return false;
  const month = value % 100;
  const year = Math.floor(value / 100);
  return (
    month >= 1 &&
    month <= 12 &&
    value >= utcYearMonth(now) &&
    year <= now.getUTCFullYear() + MAX_ADULT_YEARS_AHEAD
  );
}

/** The stored month of a teen record, or null when the record is missing or has none. */
export function storedAdultYearMonth(
  ageRecord: Record<string, unknown> | undefined | null
): number | null {
  const value = ageRecord?.adultYearMonth;
  return typeof value === "number" && Number.isInteger(value) ? value : null;
}

/** A teen record whose month is this month (UTC) or later. A passed month is an adult. */
export function isCurrentTeenRecord(
  ageRecord: Record<string, unknown> | undefined | null,
  now: Date
): boolean {
  const stored = storedAdultYearMonth(ageRecord);
  return stored !== null && stored >= utcYearMonth(now);
}

/** The player's group from `users/{uid}` and `users/{uid}/private/age`. Child always wins. */
export function ageGroupOf(input: {
  userData: Record<string, unknown> | undefined | null;
  ageRecord: Record<string, unknown> | undefined | null;
  now: Date;
}): AgeGroup {
  if (isChildAccountUserData(input.userData)) return "child";
  return isCurrentTeenRecord(input.ageRecord, input.now) ? "teen" : "adult";
}

/** The record a parent's decision writes (family settings or the join approval). */
export function buildParentTeenRecord(input: {
  adultYearMonth: number;
  setByRole: string;
  setAt: unknown;
}): Record<string, unknown> {
  return {
    adultYearMonth: input.adultYearMonth,
    setBy: "parent",
    setByRole: input.setByRole,
    setAt: input.setAt,
  };
}

/** The record the player's own answer writes (`declareTeenRegistration`). */
export function buildSelfTeenRecord(input: {
  adultYearMonth: number;
  source: string;
  setAt: unknown;
}): Record<string, unknown> {
  return {
    adultYearMonth: input.adultYearMonth,
    setBy: "self",
    source: input.source,
    setAt: input.setAt,
  };
}

/** `setBy` on the change-log row for a manager's decision. */
export function ageGroupSetByForRole(actorRole: string): "creator" | "captain" {
  return actorRole === "creator" ? "creator" : "captain";
}

/**
 * When a decision writes an AUDIT_AGE_GROUP_CHANGED row: a move to or from the teen group.
 * Child-to-adult and adult-to-child keep their consent rows (CORRECTED, DECLARED, GRANTED)
 * and get no second row. A passed month is time, not a decision, and is never logged.
 */
export function changesTeenGroup(fromGroup: AgeGroup, toGroup: AgeGroup): boolean {
  return fromGroup !== toGroup && (fromGroup === "teen" || toGroup === "teen");
}

/**
 * A "Set as a teen" on a member who is already a teen, with another month. An EARLIER month
 * makes the member older: it is a clear toward older and follows the teen-clear rules (a
 * reason; at approval also both acknowledgements and the 72-hour rule). A later month is the
 * protective direction. Both write a change-log row that names the direction, never the month.
 */
export type TeenMonthChange = "month_earlier" | "month_later";

export function teenMonthChange(
  fromGroup: AgeGroup,
  storedMonth: number | null,
  newMonth: number
): TeenMonthChange | undefined {
  if (fromGroup !== "teen" || storedMonth === null || newMonth === storedMonth) return undefined;
  return newMonth < storedMonth ? "month_earlier" : "month_later";
}

// ---------------------------------------------------------------------------
// Rejection messages (FR-13/14/15/24/38)
// ---------------------------------------------------------------------------

/**
 * FR-24: child-target rejections reuse the EXACT wording of the existing privacy opt-out
 * rejection (`friends.ts` / `family.ts`), so a sender can never distinguish "this person is
 * a child" from "this person turned contact search off", and the sender-side analytics
 * mapping (`FriendsFamilyInviteAnalytics.swift` — `lower.contains("not searchable")`)
 * already classifies it without any new event.
 */
export const CHILD_TARGET_NOT_SEARCHABLE_MESSAGE =
  "User is not searchable by this method";

/**
 * FR-24 actor side. Same "not searchable" family of wording (so it lands on the same
 * client mapping and no analytics event exists that fires only for child sessions —
 * adults hitting a privacy opt-out emit the same one), with `details.reason` for the
 * client to key its non-punitive copy off, mirroring `unconsented_child`.
 */
export const CHILD_CALLER_NOT_SEARCHABLE_MESSAGE =
  "This account is not searchable and cannot start new connections";

export const CHILD_CALLER_REJECTION_REASON = "child_account";

/**
 * FR-38: family-only trips. Used only where the actor is either the child themselves or an
 * existing participant of a child-containing trip (who is therefore already in that
 * child's family), so the wording may be explicit without disclosing anything new.
 */
export const CHILD_FAMILY_ONLY_TRIP_MESSAGE =
  "Trips that include a child are limited to that child's family";

// ---------------------------------------------------------------------------
// Payload validation
// ---------------------------------------------------------------------------

export interface ChildStatusRejection {
  kind: "reject";
  code: "invalid-argument" | "failed-precondition" | "permission-denied" | "not-found";
  message: string;
  /** Passed through as the HttpsError's `details`; the client keys its copy off `reason`. */
  details?: { reason: string };
}

function reject(
  code: ChildStatusRejection["code"],
  message: string,
  details?: { reason: string }
): ChildStatusRejection {
  return details ? { kind: "reject", code, message, details } : { kind: "reject", code, message };
}

/** `details.reason` when the client sent a consent text version other than CONSENT_TEXT_VERSION. */
export const CONSENT_TEXT_OUTDATED_REASON = "consent_text_outdated";
/** `details.reason` when the client's scope selection fails `validateConsentScopeSelection`. */
export const CONSENT_SCOPES_INVALID_REASON = "consent_scopes_invalid";
/**
 * `details.reason` on the two refusals of the approval-time clear of a child-marked target
 * (`evaluateApprovalChildDeclaration`: acknowledgments missing, or correctionReason missing).
 * SRS L102: the phone keys off it to put the card in its child state instead of raising an
 * alert with the English message.
 */
export const CHILD_CLEAR_EVIDENCE_REQUIRED_REASON = "child_clear_evidence_required";
// Their HttpsError messages live in `consentNoticeStrings.ts` (notice.reject.*), under
// CONSENT_NOTICE_TEXT_VERSION.

export type ConsentCaptureCheck =
  | { ok: true; consentScopes: ConsentScopeId[]; consentTextVersion: string }
  | { ok: false; rejection: ChildStatusRejection };

/**
 * F-21 (FR-65 / FR-103): the consent-text and scope gate shared by both child-consent
 * entry points. The text version is checked first: a build that shows other wording is
 * refused even when its selection happens to be valid, so no request is ever stamped
 * with a version the captain did not see.
 */
export function checkConsentCapture(input: {
  consentScopes?: unknown;
  consentTextVersion?: unknown;
}): ConsentCaptureCheck {
  if (input.consentTextVersion !== CONSENT_TEXT_VERSION) {
    return {
      ok: false,
      rejection: reject("failed-precondition", CONSENT_TEXT_OUTDATED_MESSAGE, {
        reason: CONSENT_TEXT_OUTDATED_REASON,
      }),
    };
  }
  const selection = validateConsentScopeSelection(input.consentScopes);
  if (!selection.ok) {
    return {
      ok: false,
      rejection: reject("failed-precondition", CONSENT_SCOPES_INVALID_MESSAGE, {
        reason: CONSENT_SCOPES_INVALID_REASON,
      }),
    };
  }
  return { ok: true, consentScopes: selection.selection, consentTextVersion: CONSENT_TEXT_VERSION };
}

export type ExpectedAgeOutYearResult =
  | { ok: true; yearMonth: number | undefined }
  | { ok: false; message: string };

/**
 * Optional, parent-supplied, MONTH + YEAR as one comparable integer `YYYYMM` (owner
 * ruling 2026-08-27: "year they turn 13 should now have the full month and year").
 * Supersedes the year-only form outright (pre-release delete rule; AGEOUT's naming note
 * forbids month-granular data hiding in a "...Year" field). Distinct from the
 * device-derived `ageOutYearMonth` by name AND provenance: this one is guardian-typed
 * attestation, that one is gate-derived protection state — never conflate them.
 */
export function validateExpectedAgeOutYearMonth(
  value: unknown,
  nowYear: number
): ExpectedAgeOutYearResult {
  if (value === undefined || value === null) {
    return { ok: true, yearMonth: undefined };
  }
  const month = typeof value === "number" ? value % 100 : 0;
  const year = typeof value === "number" ? Math.floor(value / 100) : 0;
  if (
    typeof value !== "number" ||
    !Number.isInteger(value) ||
    month < 1 ||
    month > 12 ||
    year < nowYear ||
    year > nowYear + MAX_AGE_OUT_YEARS_AHEAD
  ) {
    return {
      ok: false,
      message: `expectedAgeOutYearMonth must be YYYYMM with a year between ${nowYear} and ${
        nowYear + MAX_AGE_OUT_YEARS_AHEAD
      }`,
    };
  }
  return { ok: true, yearMonth: value };
}

export type SetChildStatusDecision =
  | ChildStatusRejection
  // Required, not optional (owner ruling 2026-08-28): the attestation is the only
  // possible age-out source for a mid-membership child — the validator enforces it.
  | {
      kind: "set";
      expectedAgeOutYearMonth: number;
      consentScopes: ConsentScopeId[];
      consentTextVersion: string;
    }
  // SRS L125: the child correction may also set the teen group (`ageGroup: "teen"`).
  | { kind: "clear"; correctionReason: string; teenAdultYearMonth?: number }
  // SRS L125: `isChild` absent. The flow refuses a child target for both (`member_is_child`)
  // and a target that is not a teen for `clear_teen` (`member_not_teen`). `set_teen` carries
  // the reason when a valid one was sent: the flow requires it when the month is earlier than
  // the stored one (`teenMonthChange`; refused with `teen_clear_reason_required`).
  | { kind: "set_teen"; adultYearMonth: number; correctionReason?: string }
  | { kind: "clear_teen"; correctionReason: string };

function invalidAdultYearMonth(): ChildStatusRejection {
  return reject(
    "invalid-argument",
    "adultYearMonth must be YYYYMM, this month or later and at most six years ahead",
    { reason: ADULT_YEAR_MONTH_INVALID_REASON }
  );
}

function invalidAgeGroup(): ChildStatusRejection {
  return reject("invalid-argument", "ageGroup must be teen or adult", {
    reason: AGE_GROUP_INVALID_REASON,
  });
}

function isAbsent(value: unknown): boolean {
  return value === undefined || value === null;
}

/**
 * FR-2 gate for `setFamilyMemberChildStatus`: manager-only, no self-targets, no creator
 * targets; set-true is a consent capture and requires both acknowledgments (FR-31);
 * clear requires an enumerated correction reason (withdrawal is never expressed here).
 *
 * SRS L125 adds `ageGroup` ("teen" | "adult") and `adultYearMonth`, under the same role
 * checks. `isChild: true` ignores both (as before). `isChild: false` (the child correction)
 * with `ageGroup: "teen"` also sets the teen group. `isChild` absent: `ageGroup: "teen"` sets
 * the teen group (no reason: the protective direction; but an earlier month for a teen needs
 * one, checked by the flow against the stored month), `ageGroup: "adult"` sets a teen as an
 * adult and requires a reason in TEEN_STATUS_CORRECTION_REASONS.
 */
export function validateSetChildStatusInput(input: {
  actorRole: string | undefined;
  actorUserId: string;
  targetUserId: string;
  targetRole: string | undefined;
  isChild: unknown;
  correctionReason: unknown;
  consentAcknowledged: unknown;
  guardianAffirmed: unknown;
  expectedAgeOutYearMonth: unknown;
  /** F-21: required on isChild:true, ignored otherwise. */
  consentScopes?: unknown;
  consentTextVersion?: unknown;
  nowYear: number;
  /** SRS L125. */
  ageGroup?: unknown;
  adultYearMonth?: unknown;
  /** SRS L125: the clock for `adultYearMonth` (defaults to now). */
  now?: Date;
}): SetChildStatusDecision {
  if (!input.actorRole || !CHILD_STATUS_MANAGER_ROLES.includes(input.actorRole)) {
    return reject("permission-denied", "Only Captains can manage child status");
  }
  if (input.actorUserId === input.targetUserId) {
    return reject("failed-precondition", "You cannot change your own child status");
  }
  if (input.targetRole === "creator") {
    return reject(
      "failed-precondition",
      "The family creator cannot be marked as a child"
    );
  }
  // SRS L126 (owner 2026-12-23): a Captain is an adult by the creator's word and can give a
  // parent's consent. A child or teen mark on a Captain would leave a manager who is not an
  // adult; the creator takes the role back first.
  if (input.targetRole === "captain") {
    return reject(
      "failed-precondition",
      "A Captain cannot be marked as a child or a teen; take the Captain role away first",
      { reason: MEMBER_IS_CAPTAIN_REASON }
    );
  }
  const now = input.now ?? new Date();
  // SRS L125: `isChild` absent with an `ageGroup` is a teen or adult decision.
  if (isAbsent(input.isChild) && !isAbsent(input.ageGroup)) {
    if (input.ageGroup === "teen") {
      if (!isValidAdultYearMonth(input.adultYearMonth, now)) {
        return invalidAdultYearMonth();
      }
      return typeof input.correctionReason === "string" &&
        TEEN_STATUS_CORRECTION_REASONS.includes(input.correctionReason)
        ? {
            kind: "set_teen",
            adultYearMonth: input.adultYearMonth,
            correctionReason: input.correctionReason,
          }
        : { kind: "set_teen", adultYearMonth: input.adultYearMonth };
    }
    if (input.ageGroup === "adult") {
      if (
        typeof input.correctionReason !== "string" ||
        !TEEN_STATUS_CORRECTION_REASONS.includes(input.correctionReason)
      ) {
        return reject(
          "invalid-argument",
          `Setting a teen as an adult requires correctionReason in [${TEEN_STATUS_CORRECTION_REASONS.join(
            ", "
          )}]`,
          { reason: TEEN_CLEAR_REASON_REQUIRED_REASON }
        );
      }
      return { kind: "clear_teen", correctionReason: input.correctionReason };
    }
    return invalidAgeGroup();
  }
  if (typeof input.isChild !== "boolean") {
    return reject("invalid-argument", "isChild must be true or false");
  }

  if (input.isChild) {
    if (input.consentAcknowledged !== true || input.guardianAffirmed !== true) {
      return reject(
        "failed-precondition",
        "Marking a member as a child requires consentAcknowledged and guardianAffirmed"
      );
    }
    const capture = checkConsentCapture(input);
    if (!capture.ok) {
      return capture.rejection;
    }
    const yearMonth = validateExpectedAgeOutYearMonth(
      input.expectedAgeOutYearMonth,
      input.nowYear
    );
    if (!yearMonth.ok) {
      return reject("invalid-argument", yearMonth.message);
    }
    // Owner ruling 2026-08-28 (manager_set → email_plus): a mid-membership child never
    // passed the age gate, so the guardian's turns-13 attestation is the ONLY possible
    // age-out source — without it the consent record could never satisfy FR-110(b) and
    // the AGEOUT machinery could never release them. Required here; the join-approve
    // path keeps it optional (there the gate-derived marker exists).
    if (yearMonth.yearMonth === undefined) {
      // SRS L110: both age lines. The server does not use the member's home place: a
      // place is not sent anywhere for a child before a parent consents.
      return reject(
        "invalid-argument",
        "Marking an existing member as a child requires the month and year they turn 13 (14 in Quebec)"
      );
    }
    return {
      kind: "set",
      expectedAgeOutYearMonth: yearMonth.yearMonth,
      consentScopes: capture.consentScopes,
      consentTextVersion: capture.consentTextVersion,
    };
  }

  if (
    typeof input.correctionReason !== "string" ||
    !CHILD_STATUS_CORRECTION_REASONS.includes(input.correctionReason)
  ) {
    return reject(
      "invalid-argument",
      `Clearing child status requires correctionReason in [${CHILD_STATUS_CORRECTION_REASONS.join(
        ", "
      )}]`
    );
  }
  // SRS L125: the child correction may name the group the member moves to. Absent or
  // "adult" is the correction as before.
  if (isAbsent(input.ageGroup) || input.ageGroup === "adult") {
    return { kind: "clear", correctionReason: input.correctionReason };
  }
  if (input.ageGroup !== "teen") {
    return invalidAgeGroup();
  }
  if (!isValidAdultYearMonth(input.adultYearMonth, now)) {
    return invalidAdultYearMonth();
  }
  return {
    kind: "clear",
    correctionReason: input.correctionReason,
    teenAdultYearMonth: input.adultYearMonth,
  };
}

export type ApprovalChildDecision =
  | ChildStatusRejection
  | { kind: "none" }
  | {
      kind: "grant";
      expectedAgeOutYearMonth: number | undefined;
      consentScopes: ConsentScopeId[];
      consentTextVersion: string;
    }
  // SRS L125: a child set as a teen also carries the month the teen record gets.
  | { kind: "clear_new_guardian"; correctionReason: string; teenAdultYearMonth?: number }
  // SRS L125: a requester who is not a child set as a teen (protective; no acknowledgements).
  // `correctionReason` is present only for a teen given an EARLIER month than the stored one:
  // a clear toward older, so the caller pairs it with `assertGuardianClearSeasoning`.
  | { kind: "set_teen"; adultYearMonth: number; correctionReason?: string }
  // SRS L125: a teen requester set as an adult. The caller pairs it with
  // `assertGuardianClearSeasoning`, exactly as for `clear_new_guardian`.
  | { kind: "clear_teen"; correctionReason: string };

/**
 * SRS L125: the evidence a teen's clear toward older carries at approval, the same a child's
 * clear carries (FR-66(b)), in the same order: both acknowledgements, then a reason.
 */
function teenClearEvidence(
  input: { consentAcknowledged: unknown; guardianAffirmed: unknown; correctionReason: unknown },
  action: string
): ChildStatusRejection | { kind: "ok"; correctionReason: string } {
  if (input.consentAcknowledged !== true || input.guardianAffirmed !== true) {
    return reject(
      "failed-precondition",
      `${action} on approval requires consentAcknowledged and guardianAffirmed`,
      { reason: TEEN_CLEAR_EVIDENCE_REQUIRED_REASON }
    );
  }
  if (
    typeof input.correctionReason !== "string" ||
    !TEEN_STATUS_CORRECTION_REASONS.includes(input.correctionReason)
  ) {
    return reject(
      "invalid-argument",
      `${action} requires correctionReason in [${TEEN_STATUS_CORRECTION_REASONS.join(", ")}]`,
      { reason: TEEN_CLEAR_EVIDENCE_REQUIRED_REASON }
    );
  }
  return { kind: "ok", correctionReason: input.correctionReason };
}

/**
 * SRS L125: the teen half of the approval decision, for a requester who is not a child.
 * No `ageGroup` (or "adult" for a requester who is not a teen) changes nothing. A teen given
 * an earlier month than the stored one (`targetAdultYearMonth`) is a clear toward older.
 */
function evaluateApprovalTeenDeclaration(input: {
  ageGroup: unknown;
  adultYearMonth: unknown;
  consentAcknowledged: unknown;
  guardianAffirmed: unknown;
  correctionReason: unknown;
  targetIsTeen: boolean;
  targetAdultYearMonth: number | null;
  now: Date;
}): ApprovalChildDecision {
  if (isAbsent(input.ageGroup)) {
    return { kind: "none" };
  }
  if (input.ageGroup === "teen") {
    if (!isValidAdultYearMonth(input.adultYearMonth, input.now)) {
      return invalidAdultYearMonth();
    }
    const change = teenMonthChange(
      input.targetIsTeen ? "teen" : "adult",
      input.targetAdultYearMonth,
      input.adultYearMonth
    );
    if (change !== "month_earlier") {
      return { kind: "set_teen", adultYearMonth: input.adultYearMonth };
    }
    const evidence = teenClearEvidence(input, "Giving a teen an earlier month");
    if (evidence.kind === "reject") {
      return evidence;
    }
    return {
      kind: "set_teen",
      adultYearMonth: input.adultYearMonth,
      correctionReason: evidence.correctionReason,
    };
  }
  if (input.ageGroup !== "adult") {
    return invalidAgeGroup();
  }
  if (!input.targetIsTeen) {
    return { kind: "none" };
  }
  const evidence = teenClearEvidence(input, "Setting a teen as an adult");
  if (evidence.kind === "reject") {
    return evidence;
  }
  return { kind: "clear_teen", correctionReason: evidence.correctionReason };
}

/**
 * FR-1 / FR-25 gate for `approveFamilyJoinRequest_CaptainStep`:
 *  - sticky targets (flag already true) demand an EXPLICIT `isChild` — absent ⇒ rejected,
 *    so a flag is never silently laundered through re-admission;
 *  - `isChild: true` is a consent capture ⇒ both acknowledgments required (FR-31);
 *  - `isChild: false` on a sticky target is the new-guardian correction.
 *
 * FR-66(b): that last branch used to be ATTESTATION-FREE — a bare `isChild: false` cleared a
 * sticky flag with no reason and no acknowledgment, which is strictly weaker than the
 * in-family clear (`validateSetChildStatusInput`) that has always demanded an enumerated
 * `correctionReason`. It was the middle link of the self-made-captain laundering chain: mint
 * a throwaway adult account, found a family, arrive from the real flagged account, approve
 * yourself as "not a child". It now requires an enumerated reason AND both acknowledgments,
 * so a clear carries at least as much evidence as a grant does. The caller pairs this with
 * `assertGuardianClearSeasoning` (`familyJoinRequestIntegrity.ts`), which additionally
 * refuses brand-new single-adult families — evidence alone cannot fix a fabricated guardian.
 */
export function evaluateApprovalChildDeclaration(input: {
  payloadIsChild: unknown;
  consentAcknowledged: unknown;
  guardianAffirmed: unknown;
  correctionReason: unknown;
  expectedAgeOutYearMonth: unknown;
  /** F-21: required on isChild:true, ignored otherwise. */
  consentScopes?: unknown;
  consentTextVersion?: unknown;
  targetIsChildAccount: boolean;
  nowYear: number;
  /**
   * SRS L125: "teen" | "adult" (ignored on `isChild: true`), the month for "teen", whether the
   * requester holds a current teen record and its stored month, and the clock for the month
   * (defaults to now).
   */
  ageGroup?: unknown;
  adultYearMonth?: unknown;
  targetIsTeen?: boolean;
  targetAdultYearMonth?: number | null;
  now?: Date;
}): ApprovalChildDecision {
  const { payloadIsChild } = input;
  const now = input.now ?? new Date();
  const teenDecision = (): ApprovalChildDecision =>
    evaluateApprovalTeenDeclaration({
      ageGroup: input.ageGroup,
      adultYearMonth: input.adultYearMonth,
      consentAcknowledged: input.consentAcknowledged,
      guardianAffirmed: input.guardianAffirmed,
      correctionReason: input.correctionReason,
      targetIsTeen: input.targetIsTeen === true,
      targetAdultYearMonth: input.targetAdultYearMonth ?? null,
      now,
    });

  if (payloadIsChild === undefined || payloadIsChild === null) {
    if (input.targetIsChildAccount) {
      return reject(
        "failed-precondition",
        "This member is marked as a child; approval must explicitly declare isChild"
      );
    }
    return teenDecision();
  }

  if (typeof payloadIsChild !== "boolean") {
    return reject("invalid-argument", "isChild must be true or false");
  }

  if (payloadIsChild) {
    if (input.consentAcknowledged !== true || input.guardianAffirmed !== true) {
      return reject(
        "failed-precondition",
        "Approving a child requires consentAcknowledged and guardianAffirmed"
      );
    }
    const capture = checkConsentCapture(input);
    if (!capture.ok) {
      return capture.rejection;
    }
    const yearMonth = validateExpectedAgeOutYearMonth(
      input.expectedAgeOutYearMonth,
      input.nowYear
    );
    if (!yearMonth.ok) {
      return reject("invalid-argument", yearMonth.message);
    }
    return {
      kind: "grant",
      expectedAgeOutYearMonth: yearMonth.yearMonth,
      consentScopes: capture.consentScopes,
      consentTextVersion: capture.consentTextVersion,
    };
  }

  if (!input.targetIsChildAccount) {
    return teenDecision();
  }

  // FR-66(b): the new-guardian clear is a consent-affecting decision, so it carries the same
  // evidence a capture does. Acknowledgments first, mirroring the `isChild: true` branch
  // above, so the two paths reject in the same order for the same shape of missing input.
  if (input.consentAcknowledged !== true || input.guardianAffirmed !== true) {
    return reject(
      "failed-precondition",
      "Clearing a child flag on approval requires consentAcknowledged and guardianAffirmed",
      { reason: CHILD_CLEAR_EVIDENCE_REQUIRED_REASON }
    );
  }
  if (
    typeof input.correctionReason !== "string" ||
    !CHILD_STATUS_CORRECTION_REASONS.includes(input.correctionReason)
  ) {
    return reject(
      "invalid-argument",
      `Clearing child status requires correctionReason in [${CHILD_STATUS_CORRECTION_REASONS.join(
        ", "
      )}]`,
      { reason: CHILD_CLEAR_EVIDENCE_REQUIRED_REASON }
    );
  }
  // SRS L125: the cleared child may be set as a teen. Absent or "adult" is the clear as before.
  if (isAbsent(input.ageGroup) || input.ageGroup === "adult") {
    return { kind: "clear_new_guardian", correctionReason: input.correctionReason };
  }
  if (input.ageGroup !== "teen") {
    return invalidAgeGroup();
  }
  if (!isValidAdultYearMonth(input.adultYearMonth, now)) {
    return invalidAdultYearMonth();
  }
  return {
    kind: "clear_new_guardian",
    correctionReason: input.correctionReason,
    teenAdultYearMonth: input.adultYearMonth,
  };
}

// ---------------------------------------------------------------------------
// linkedPlatforms minimization (FR-35b, part of the FR-4 batch)
// ---------------------------------------------------------------------------

const PUBLIC_SAFE_LINKED_PLATFORM_KEYS = ["platform", "platformUserId", "linkedAt"];

export interface SanitizedLinkedPlatforms {
  changed: boolean;
  sanitized: Array<Record<string, unknown>>;
}

/**
 * Strips contact subfields (email / phoneNumber / displayName / anything else) from a
 * child's `linkedPlatforms` entries, keeping only the identity keys the peer-readable
 * rules sanitizer allows. Returns `changed: false` when there is nothing to rewrite,
 * so the FR-4 batch stays idempotent and minimal.
 */
export function sanitizedChildLinkedPlatforms(value: unknown): SanitizedLinkedPlatforms | null {
  if (!Array.isArray(value)) {
    return null;
  }
  let changed = false;
  const sanitized: Array<Record<string, unknown>> = [];
  for (const entry of value) {
    if (!entry || typeof entry !== "object" || Array.isArray(entry)) {
      changed = true; // malformed entry dropped
      continue;
    }
    const record = entry as Record<string, unknown>;
    const kept: Record<string, unknown> = {};
    for (const key of PUBLIC_SAFE_LINKED_PLATFORM_KEYS) {
      if (key in record) {
        kept[key] = record[key];
      }
    }
    if (Object.keys(record).some((key) => !PUBLIC_SAFE_LINKED_PLATFORM_KEYS.includes(key))) {
      changed = true;
    }
    sanitized.push(kept);
  }
  return { changed, sanitized };
}

// ---------------------------------------------------------------------------
// Consent-record metadata (§11.1) — uid-only, NO PII EVER
// ---------------------------------------------------------------------------

/**
 * Keys that must never appear in consent metadata. Consent rows are retained forever
 * (G-7) and survive account deletion; with FR-35 landed, a uid-only row genuinely
 * de-identifies once `users/{uid}` is gone. A name / email / birthdate here would make
 * the record permanent PII (§16).
 */
export const FORBIDDEN_CONSENT_METADATA_KEYS: readonly string[] = [
  "name",
  "firstName",
  "lastName",
  "displayName",
  "userName",
  "userNameLower",
  "familyName",
  "email",
  "emailLower",
  "toEmail",
  "fromEmail",
  "contactEmail",
  "phone",
  "phoneNumber",
  "phoneE164",
  "birthdate",
  "birthDate",
  "dateOfBirth",
  "age",
];

/**
 * Returns every PII violation in a metadata object: a forbidden key, or any string
 * value that looks like an email address. Empty array ⇒ safe to persist.
 */
export function consentMetadataPiiViolations(
  metadata: Record<string, unknown>
): string[] {
  const violations: string[] = [];
  for (const [key, value] of Object.entries(metadata)) {
    if (FORBIDDEN_CONSENT_METADATA_KEYS.includes(key)) {
      violations.push(`forbidden key: ${key}`);
    }
    if (typeof value === "string" && value.includes("@")) {
      violations.push(`email-like value under key: ${key}`);
    }
  }
  return violations;
}

function pruneUndefined(record: Record<string, unknown>): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  for (const [key, value] of Object.entries(record)) {
    if (value !== undefined) {
      out[key] = value;
    }
  }
  return out;
}

export interface ConsentGrantedMetadataInput {
  familyId: string;
  childUserId: string;
  actorRole: string;
  method: string;
  expectedAgeOutYearMonth?: number;
  removedFriendEdgeCount?: number;
  /** FR-59.2/FR-108: the assurance level of the method that produced this capture. */
  assuranceLevel?: number;
  /** AGEOUT FR-110(b): the FR-64 transactions refuse to commit without it. */
  ageOutYearMonth: number;
  /**
   * F-21 (FR-65 / FR-103) evidence, all copied from the consent request the FR-64
   * transaction re-read (`validateStoredConsentEvidence`), never from current constants.
   */
  consentScopes: ConsentScopeVector;
  consentTextVersion: string;
  noticeTextVersion: string;
  policyVersions: Readonly<Record<string, string>>;
  consentRequestId: string;
}

export interface StoredConsentEvidence {
  consentScopes: ConsentScopeVector;
  consentTextVersion: string;
  noticeTextVersion: string;
  policyVersions: Record<string, string>;
}

function isNonEmptyString(value: unknown): value is string {
  return typeof value === "string" && value.length > 0;
}

/**
 * F-21: re-checks the evidence a consent request stored at creation before an FR-64
 * transaction records it. The vector must pass `validateStoredScopeVector` (so a frozen
 * scope granted, a missing core or a practice-version drift all fail), both text
 * versions must be non-empty strings and policyVersions a non-empty map of strings.
 * The text versions are NOT compared with today's constants: the record states what the
 * captain was shown when the request was made. Pure; `null` means refuse.
 */
export function validateStoredConsentEvidence(
  requestData: Record<string, unknown> | undefined | null
): StoredConsentEvidence | null {
  if (!requestData) return null;
  const vector = validateStoredScopeVector(requestData.scopeVector);
  if (!vector.ok) return null;
  const { consentTextVersion, noticeTextVersion, policyVersions } = requestData;
  if (!isNonEmptyString(consentTextVersion) || !isNonEmptyString(noticeTextVersion)) {
    return null;
  }
  if (
    typeof policyVersions !== "object" ||
    policyVersions === null ||
    Array.isArray(policyVersions)
  ) {
    return null;
  }
  const policyEntries = Object.entries(policyVersions as Record<string, unknown>);
  if (policyEntries.length === 0 || !policyEntries.every(([, value]) => isNonEmptyString(value))) {
    return null;
  }
  return {
    consentScopes: vector.vector,
    consentTextVersion,
    noticeTextVersion,
    policyVersions: Object.fromEntries(policyEntries) as Record<string, string>,
  };
}

/** GRANTED — a verifiable-parental-consent capture (FR-1 / FR-2 set-true / FR-25). */
export function buildConsentGrantedMetadata(
  input: ConsentGrantedMetadataInput
): Record<string, unknown> {
  return pruneUndefined({
    familyId: input.familyId,
    childUserId: input.childUserId,
    actorRole: input.actorRole,
    consentScopes: input.consentScopes,
    policyVersions: { ...input.policyVersions },
    consentTextVersion: input.consentTextVersion,
    noticeTextVersion: input.noticeTextVersion,
    consentRequestId: input.consentRequestId,
    affirmationVersion: AFFIRMATION_VERSION,
    guardianAffirmed: true,
    method: input.method,
    expectedAgeOutYearMonth: input.expectedAgeOutYearMonth,
    removedFriendEdgeCount: input.removedFriendEdgeCount,
    assuranceLevel: input.assuranceLevel,
    ageOutYearMonth: input.ageOutYearMonth,
  });
}

export interface ConsentCorrectedMetadataInput {
  familyId: string;
  childUserId: string;
  actorRole: string;
  method: string;
  reason: string;
}

/** CORRECTED — the person is not / no longer under 13; protections lift (FR-5 / FR-25). */
export function buildConsentCorrectedMetadata(
  input: ConsentCorrectedMetadataInput
): Record<string, unknown> {
  return {
    familyId: input.familyId,
    childUserId: input.childUserId,
    actorRole: input.actorRole,
    policyVersions: { ...CONSENT_POLICY_VERSIONS },
    method: input.method,
    reason: input.reason,
  };
}

export interface ConsentRevokedMetadataInput {
  familyId: string;
  childUserId: string;
  actorRole: string;
  method: string;
  reason: ChildConsentRevocationReason;
}

/** REVOKED — consent ended while still a child; flag stays true, collection stops (FR-6). */
export function buildConsentRevokedMetadata(
  input: ConsentRevokedMetadataInput
): Record<string, unknown> {
  return {
    familyId: input.familyId,
    childUserId: input.childUserId,
    actorRole: input.actorRole,
    policyVersions: { ...CONSENT_POLICY_VERSIONS },
    method: input.method,
    reason: input.reason,
  };
}

/** DECLARED — self-declaration at the neutral age screen (FR-27); protective only. */
export function buildChildRegistrationDeclaredMetadata(input: {
  childUserId: string;
  /** AGEOUT FR-110(c): the F-14b marker rides the declaration row when the client has it. */
  ageOutYearMonth?: number;
}): Record<string, unknown> {
  const metadata: Record<string, unknown> = {
    childUserId: input.childUserId,
    policyVersions: { ...CONSENT_POLICY_VERSIONS },
    method: "self_declared",
  };
  if (typeof input.ageOutYearMonth === "number") {
    metadata.ageOutYearMonth = input.ageOutYearMonth;
  }
  return metadata;
}

/**
 * SRS L125: the change-log row of a change to or from the teen group. Built from these keys
 * only, so the month the player turns 18 (and any name) cannot reach the row; the writer
 * runs `consentMetadataPiiViolations` over it as well.
 */
export interface AgeGroupChangedMetadataInput {
  memberUserId: string;
  familyId?: string;
  fromGroup: AgeGroup;
  toGroup: AgeGroup;
  setBy: "self" | "creator" | "captain";
  source: "age_screen" | "apple" | "family_settings" | "join_approval";
  reason?: string;
  /** A teen given another month (fromGroup and toGroup both "teen"): the direction only. */
  change?: TeenMonthChange;
}

export function buildAgeGroupChangedMetadata(
  input: AgeGroupChangedMetadataInput
): Record<string, unknown> {
  return pruneUndefined({
    memberUserId: input.memberUserId,
    familyId: input.familyId,
    fromGroup: input.fromGroup,
    toGroup: input.toGroup,
    setBy: input.setBy,
    source: input.source,
    reason: input.reason,
    change: input.change,
  });
}
