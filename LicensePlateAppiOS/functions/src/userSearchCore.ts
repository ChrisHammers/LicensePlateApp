import { auditValueHash } from "./auditRedaction";
import { hasPendingDeletionMarker } from "./accountDeletionCore";
import { isChildAccountUserData } from "./childAccountCore";

// N3 (owner 2026-11-18, "Delete it"): there is no phone modality — no enabled sign-in
// provider supplies a phone number, so the phone lookup index and its search were removed.
export type SearchMatchField = "username" | "email";
export type SearchQueryKind = "email" | "username";

export interface PublicSearchHit {
  userId: string;
  userName: string;
  displayName: string;
  avatarId: string | null;
  /** The ring and the avatar color are drawn wherever the avatar is. null: none picked. */
  equippedRingId: string | null;
  equippedAvatarVariantId: string | null;
  matchedField: SearchMatchField;
}

/** Missing `isRegistered` ⇒ registered (legacy). Explicit `false` ⇒ anonymous / not discoverable. */
export function isRegisteredForSearch(
  data: Record<string, unknown> | undefined | null
): boolean {
  if (!data) return false;
  return data.isRegistered !== false;
}

/**
 * FR-11 (COPPA F-5b): may this user own `usernames` / `user_lookup_email` entries? A child is treated exactly like a non-registered account —
 * the syncers create nothing and remove whatever is there. This is the backstop behind the
 * FR-4 flag-set purge: if the purge fails or is skipped, the next `users/{uid}` write
 * still strips the entries. Provisional children (FR-27) never get any to begin with.
 *
 * P1 (owner 2026-12-06, "Agree with recommendation."): an account that carries a deletion
 * mark (`hasPendingDeletionMarker`) is treated the same way. Any write to a marked
 * `users/{uid}` (the mark itself, or a later stamp) runs `onUserProfileSearchIndexSync`;
 * without this, a late run could write the `usernames` row again after the deletion cleared
 * it, leaving a row that names a deleted account. With it, those runs only delete rows.
 */
export function isSearchIndexEligible(
  data: Record<string, unknown> | undefined | null
): boolean {
  return (
    isRegisteredForSearch(data) &&
    !isChildAccountUserData(data) &&
    !hasPendingDeletionMarker(data)
  );
}

/**
 * Username-modality privacy check (FR-48, COPPA F-11). Lives here — not in
 * `utils/validation.ts` alongside its contact-modality sibling `isContactSearchableFromUserData`
 * — because `userSearchCore.ts` has to stay Firebase-free: `toPublicSearchHit`'s pure unit
 * tests (and every other pure test that imports `auditQueryFingerprint` etc. from this
 * module) rely on that, and `utils/validation.ts` calls `admin.firestore()` at module scope.
 *
 * Opt-OUT model — the inverse default from `isContactSearchableFromUserData`'s contact
 * gate: username is the primary, always-on discovery surface (`usernames/{lower}` exists to
 * make it so), so a missing/non-boolean `privacy.usernameSearchable` means "still
 * searchable" and only an explicit `false` opts a user out. A child is never searchable
 * regardless of the flag (defense-in-depth; `toPublicSearchHit`'s own child check already
 * blocks this upstream, but this predicate stays correct if ever called standalone).
 */
export function isUsernameSearchableFromUserData(
  data: Record<string, unknown> | undefined | null
): boolean {
  if (isChildAccountUserData(data)) {
    return false;
  }
  const doc = data || {};
  const privacy =
    doc.privacy && typeof doc.privacy === "object" && !Array.isArray(doc.privacy)
      ? (doc.privacy as Record<string, unknown>)
      : {};

  if (typeof privacy.usernameSearchable === "boolean") {
    return privacy.usernameSearchable === true;
  }
  return true;
}

export function normalizeEmail(raw: string): string {
  return raw.trim().toLowerCase();
}

export function normalizeUsernameLower(raw: string): string {
  return raw.trim().toLowerCase();
}

/**
 * Classify query for search modality: email if it contains @, otherwise username.
 */
export function classifySearchQuery(query: string): SearchQueryKind {
  if (query.trim().includes("@")) {
    return "email";
  }
  return "username";
}

/** Matches AppUser.displayName on iOS. */
export function buildDisplayName(data: {
  userName?: string;
  firstName?: string | null;
  lastName?: string | null;
}): string {
  const first = (data.firstName || "").trim();
  const last = (data.lastName || "").trim();
  if (first && last) return `${first} ${last}`;
  if (first) return first;
  if (last) return last;
  return (data.userName || "").trim() || "User";
}

export function toPublicSearchHit(
  userId: string,
  data: Record<string, unknown>,
  matchedField: SearchMatchField
): PublicSearchHit | null {
  if (!isRegisteredForSearch(data)) return null;
  // FR-9 (COPPA F-5b): a child never appears in any search result, on any modality.
  // This is the single choke point every `searchUsers` path funnels through — including
  // the raw `userNameLower` prefix scan, which reads user docs directly and so cannot be
  // protected by index removal alone (`syncUsernameSearchIndex` stamps `userNameLower`
  // even for accounts that own no index entries).
  if (isChildAccountUserData(data)) return null;
  // FR-48 (COPPA F-11): username modality honors a per-user searchability opt-out. This
  // has to live here rather than only in `searchByUsername`'s two exact-match branches,
  // for the identical reason FR-9's child check does: the raw `userNameLower` prefix scan
  // reads user docs directly and calls this function too, so it is the only place that
  // covers every username path (exact index, `userNameLower` fallback, prefix scan) at once.
  if (matchedField === "username" && !isUsernameSearchableFromUserData(data)) return null;
  const userName =
    (typeof data.userName === "string" && data.userName) ||
    (typeof data.username === "string" && data.username) ||
    "";
  if (!userName) return null;

  const stringOrNull = (value: unknown): string | null =>
    typeof value === "string" && value.length > 0 ? value : null;

  return {
    userId,
    userName,
    displayName: buildDisplayName({
      userName,
      firstName: typeof data.firstName === "string" ? data.firstName : null,
      lastName: typeof data.lastName === "string" ? data.lastName : null,
    }),
    avatarId: stringOrNull(data.avatarId),
    equippedRingId: stringOrNull(data.equippedRingId),
    equippedAvatarVariantId: stringOrNull(data.equippedAvatarVariantId),
    matchedField,
  };
}

/**
 * Audit-safe stand-in for a search query: the modality plus a truncated SHA-256, never any
 * plaintext. Every modality is hashed — a username query is somebody's username, and an
 * email domain identifies an employer or school.
 */
export function auditQueryFingerprint(
  kind: SearchQueryKind,
  query: string
): string {
  return `${kind}:${auditValueHash(query) ?? "empty"}`;
}
