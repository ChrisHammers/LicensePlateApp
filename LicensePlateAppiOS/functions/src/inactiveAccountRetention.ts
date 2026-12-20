/**
 * FR-77 / NP-3 row 11 — OD-3 DECIDED 2026-08-30 (owner): 36 months, ALL AGES.
 *
 * §312.10 forbids keeping personal information "indefinitely". Every other retention class
 * in this program is anchored on an EVENT (a declaration, a revocation, an expiry); this one
 * is anchored on the absence of one. An account nobody has authenticated into for three years
 * has outlived the purpose it was collected for, so it is deleted through the same machinery
 * a parent's or a user's own deletion uses (`executeAccountDeletionForUser` — idempotent,
 * Auth user last, retry-safe).
 *
 * WHY ALL AGES, AND WHY THIS LONG (owner ruling, recorded in RETENTION_POLICY.md row 11)
 * -------------------------------------------------------------------------------------
 * Road-trip play is episodic: a year between family trips is normal use, not abandonment.
 * Children are the likeliest returners, so a shorter child window would delete exactly the
 * accounts most likely to come back, and it would delete a child's side of a family's shared
 * trip history while the parent's review and deletion rights (FR-62) are live the whole time.
 * Equal windows, deliberately long, revisitable downward later.
 *
 * PER-ACCOUNT, NOT PER-FAMILY — a decision, not an oversight (FR-77, 2026-08-30)
 * -----------------------------------------------------------------------------
 * The window is measured on THIS account's own `lastDateLoggedIn` and nothing else. An
 * inactive member of a family that is otherwise busy is still deleted, because the policy
 * text says "no authenticated activity" for the ACCOUNT — a relative's play is not this
 * person's use of the service, and reading a family's recency as consent-to-retain would
 * make the window unbounded for anyone who shares a household with an active player. That is
 * exactly the indefinite retention §312.10 prohibits.
 *
 * The converse interplay is intended, not a side effect: deleting a family CREATOR takes the
 * family down with it (`executeAccountDeletionForUser`'s inactivate-family branch). A family
 * whose creator has not signed in for three years has no one left holding the parental
 * controls, and the remaining members' own accounts are untouched and keep their history.
 *
 * WHAT THE FIRST SWEEP DELIBERATELY DOES NOT DO
 * ----------------------------------------------
 * `sweepInactiveAccounts` does not touch an account with NO `lastDateLoggedIn` at all. A
 * missing timestamp is absent evidence, not evidence of absence, and that sweep never deletes
 * on absent evidence. The two populations that legitimately lack one — the redemption-window
 * child and the sticky post-revocation child — have their own event-anchored sweeps
 * (`provisionalChildAccounts.ts`, `revokedChildRetention.ts`).
 *
 * THE SECOND PASS: ACCOUNTS THE FIRST SWEEP CANNOT SEE
 * ----------------------------------------------------
 * Two kinds of account carry no date the first sweep can read: a profile with no readable
 * `lastDateLoggedIn`, and a sign-in record whose profile never reached the server.
 * `sweepUndatedInactiveAccounts` reaches both. Its evidence of use is not in Firestore; it is
 * the sign-in service's own clock (creation, last sign-in, last token refresh), which only
 * that service writes. An account the first sweep can date is left to the first sweep.
 */

import * as admin from "firebase-admin";
import { executeAccountDeletionForUser } from "./accountDeletion";
import {
  ProvisionalChildCleanupDeps,
  hasLiveJoinRequest,
  liveProvisionalChildCleanupDeps,
} from "./provisionalChildAccounts";

type Firestore = admin.firestore.Firestore;

// P1 (2026-12-11): the deletion marker moved to the Firebase-free `accountDeletionCore.ts`
// so friend search (`userSearchCore.ts`) can read it; re-exported for the existing importers.
export {
  PENDING_DELETION_MARKER_FIELDS,
  hasPendingDeletionMarker,
} from "./accountDeletionCore";

const MS_PER_DAY = 24 * 60 * 60 * 1000;

/**
 * The only "authenticated activity" signal the server holds. Written by the iOS login patch
 * (`FirebaseAuthService.updateLoginTimestampsInFirestore`) as a Firestore `Timestamp`, and
 * listed in `AuthProfileSyncPolicy.loginTimestampFieldKeys` so nothing else may ride along
 * with it. It is the sweep's cursor field. Since 2026-12-02 the server also sets it once, when
 * it is missing, at profile set-up (`stampMissingLastSignInDate` below).
 */
export const LAST_AUTHENTICATED_ACTIVITY_FIELD = "lastDateLoggedIn";

/** OD-3 (owner, 2026-08-30): 36 months, implemented as days for millis math. */
export const INACTIVE_ACCOUNT_RETENTION_DAYS_DEFAULT = 1095;

/**
 * Dev knob, same pattern as REVOKED_CHILD_RETENTION_DAYS: set
 * INACTIVE_ACCOUNT_RETENTION_DAYS in the functions env to shrink the window for a live
 * verification (0 = every account with a login stamp qualifies immediately — deliberately
 * NOT set in the dev env file; setting it is a conscious destructive-test act).
 */
export function inactiveAccountRetentionDays(): number {
  // An unset/empty knob must fall to the OD-3 default — `Number("")` is 0, and a 0-day
  // default would delete every account on the first nightly run. Pinned by test.
  const raw = process.env.INACTIVE_ACCOUNT_RETENTION_DAYS;
  if (raw === undefined || raw.trim() === "") {
    return INACTIVE_ACCOUNT_RETENTION_DAYS_DEFAULT;
  }
  const parsed = Number(raw);
  return Number.isFinite(parsed) && parsed >= 0
    ? parsed
    : INACTIVE_ACCOUNT_RETENTION_DAYS_DEFAULT;
}

export function inactiveAccountDeletionCutoffMillis(
  nowMillis: number,
  windowDays: number = inactiveAccountRetentionDays()
): number {
  return nowMillis - windowDays * MS_PER_DAY;
}

/**
 * The window of the second pass (`sweepUndatedInactiveAccounts`): the larger of the configured
 * window and the 36-month default, so it is never shorter than 36 months. The dev knob may
 * shrink the first sweep's window for a live check (0 is allowed there), but it must not shrink
 * this one: with a 0-day window every undated or profile-less account, in use or not, would
 * qualify.
 */
export function undatedInactiveAccountRetentionDays(
  configuredDays: number = inactiveAccountRetentionDays()
): number {
  return Number.isFinite(configuredDays)
    ? Math.max(configuredDays, INACTIVE_ACCOUNT_RETENTION_DAYS_DEFAULT)
    : INACTIVE_ACCOUNT_RETENTION_DAYS_DEFAULT;
}

export const INACTIVE_ACCOUNT_SWEEP_MAX_DELETES = 25;
export const INACTIVE_ACCOUNT_SWEEP_MAX_SCANNED = 500;
export const INACTIVE_ACCOUNT_SWEEP_PAGE_SIZE = 50;

/**
 * Millis for a stored activity stamp, or `null` when the field is not one.
 *
 * Two representations are recognised, and only two: a Firestore `Timestamp` (what the login
 * patch writes in production) and a raw millis number (what the FakeFirestore harness stores
 * — it JSON-clones every value, so a `Timestamp` there comes back as a method-less map; the
 * convention is recorded in `provisionalChildAccounts.test.ts`). Anything else — a map, a
 * string, `null`, a missing field — reads as NO evidence of activity and is never deleted on.
 *
 * The numeric branch is not a safety hole: `lastDateLoggedIn` lives on the account's own user
 * doc, so a client forging a number there can only shorten its OWN window, never anyone
 * else's, and the caller still re-verifies the value against the cutoff.
 */
export function lastAuthenticatedActivityMillis(
  data: Record<string, unknown> | undefined | null
): number | null {
  const value = data?.[LAST_AUTHENTICATED_ACTIVITY_FIELD];
  if (typeof value === "number") {
    return Number.isFinite(value) ? value : null;
  }
  if (
    value &&
    typeof value === "object" &&
    typeof (value as { toMillis?: unknown }).toMillis === "function"
  ) {
    const millis = (value as { toMillis: () => number }).toMillis();
    return Number.isFinite(millis) ? millis : null;
  }
  return null;
}

export type MissingSignInDateStampOutcome = "stamped" | "already_dated" | "no_user_document";

/**
 * Server-set sign-in date (owner, 2026-12-02: "so in production we never have this situation
 * with no date"). Called by `ensureUserProgressionDocument`, which the app calls right after
 * it saves a profile, AFTER that callable's unconsented-child refusal.
 *
 * The app's own login patch is a separate write after the profile, and on dev it sometimes
 * never landed — leaving an account this sweep can never reach. This closes that gap from the
 * server, and nothing more:
 *  - "no date" is decided by `lastAuthenticatedActivityMillis`, the sweep's own reader, so the
 *    two cannot disagree about which accounts lack one;
 *  - it writes with `update`, never `set` / merge, inside a transaction that first saw the
 *    document — it can never CREATE a users document;
 *  - it never replaces a date the sweep can read, and writes no other field.
 * A server timestamp resolves to a Firestore `Timestamp`, the type the sweep reads.
 */
export async function stampMissingLastSignInDate(
  db: Firestore,
  userId: string,
  stampValue: unknown = admin.firestore.FieldValue.serverTimestamp()
): Promise<MissingSignInDateStampOutcome> {
  const ref = db.collection("users").doc(userId);
  return db.runTransaction(async (tx) => {
    const snapshot = await tx.get(ref);
    if (!snapshot.exists) return "no_user_document";
    if (lastAuthenticatedActivityMillis(snapshot.data()) !== null) return "already_dated";
    tx.update(ref, { [LAST_AUTHENTICATED_ACTIVITY_FIELD]: stampValue });
    return "stamped";
  });
}

/**
 * C6 (2026-12-05): true only when a PARENT asked for this account's deletion, that is when
 * `pendingDeletionRequestedBy` is set and is not the account's own uid. A mark the account
 * wrote for its own deletion (`deleteAccount`, `runGuestAccountDeletion`) does not count: a
 * self-deletion that stopped half-way is finished by this sweep at 36 months like any other
 * inactive account, so RETENTION_POLICY.md row 11 stays true for it. The nightly
 * `finishInterruptedClosings` reports such a stuck deletion long before that.
 */
export function hasParentDirectedDeletionMarker(
  data: Record<string, unknown> | undefined | null,
  userId: string
): boolean {
  const requestedBy = data?.pendingDeletionRequestedBy;
  return typeof requestedBy === "string" && requestedBy.length > 0 && requestedBy !== userId;
}

export interface InactiveAccountSweepResult {
  scanned: number;
  deleted: number;
  /** uid-only, matching the FR-64 reconcile's logging discipline. */
  deletedUids: string[];
  skipped: {
    missingTimestamp: number;
    notInactive: number;
    pendingDeletion: number;
    liveJoinRequest: number;
  };
  truncated: boolean;
}

/**
 * Delete accounts with no authenticated activity since `cutoffMillis`. Every skip fails safe
 * toward retention:
 *  - no usable `lastDateLoggedIn`  → absent evidence; this sweep never deletes on it. (In
 *    production the range filter already hides a missing field; the re-check also catches the
 *    real-Firestore case where an explicit `null` sorts BELOW a Timestamp and so is returned
 *    by a `<` query it has no business matching.)
 *  - stamp not actually older      → the account signed in between the page read and here.
 *  - parent-directed deletion mark → FR-63(b): a parent already lawfully asked, and that
 *    cascade owns this account. Racing it would re-attribute that deletion to the schedule and
 *    split one deletion's audit lineage across two actors. The account's OWN mark (a person's
 *    or a guest's own deletion that stopped) is NOT a skip (C6, 2026-12-05): the sweep
 *    finishes that deletion, so a stuck self-deletion is never kept beyond the window.
 *  - live join request             → a consent decision is in flight (`hasLiveJoinRequest`
 *    honors BOTH live statuses incl. awaiting_guardian — the child whose guardian's
 *    confirmation email sits unread is the last account any sweep may touch).
 */
export async function sweepInactiveAccounts(
  db: Firestore,
  options: {
    cutoffMillis: number;
    actorId: string;
    revenueCatApiKey?: string | null;
    maxDeletes?: number;
    maxScanned?: number;
    pageSize?: number;
  },
  deps: ProvisionalChildCleanupDeps = liveProvisionalChildCleanupDeps
): Promise<InactiveAccountSweepResult> {
  const maxDeletes = options.maxDeletes ?? INACTIVE_ACCOUNT_SWEEP_MAX_DELETES;
  const maxScanned = options.maxScanned ?? INACTIVE_ACCOUNT_SWEEP_MAX_SCANNED;
  const pageSize = options.pageSize ?? INACTIVE_ACCOUNT_SWEEP_PAGE_SIZE;
  const cutoff = admin.firestore.Timestamp.fromMillis(options.cutoffMillis);

  const result: InactiveAccountSweepResult = {
    scanned: 0,
    deleted: 0,
    deletedUids: [],
    skipped: {
      missingTimestamp: 0,
      notInactive: 0,
      pendingDeletion: 0,
      liveJoinRequest: 0,
    },
    truncated: false,
  };
  let cursor: admin.firestore.QueryDocumentSnapshot | undefined;

  for (;;) {
    if (result.deleted >= maxDeletes || result.scanned >= maxScanned) {
      result.truncated = true;
      break;
    }

    // Single-field inequality + `orderBy` on the same field, so Firestore serves it from the
    // automatic single-field index — no composite index to deploy. Oldest first, so a
    // truncated run always makes progress from the far end of the backlog.
    let query: admin.firestore.Query = db
      .collection("users")
      .where(LAST_AUTHENTICATED_ACTIVITY_FIELD, "<", cutoff)
      .orderBy(LAST_AUTHENTICATED_ACTIVITY_FIELD, "asc")
      .limit(pageSize);
    if (cursor) {
      query = query.startAfter(cursor);
    }

    const snapshot = await query.get();
    if (snapshot.empty) {
      break;
    }
    cursor = snapshot.docs[snapshot.docs.length - 1];
    result.scanned += snapshot.size;

    for (const doc of snapshot.docs) {
      if (result.deleted >= maxDeletes) {
        result.truncated = true;
        break;
      }

      const data = doc.data() ?? {};
      const activeAt = lastAuthenticatedActivityMillis(data);
      if (activeAt === null) {
        result.skipped.missingTimestamp += 1;
        continue;
      }
      if (activeAt >= options.cutoffMillis) {
        result.skipped.notInactive += 1;
        continue;
      }
      if (hasParentDirectedDeletionMarker(data, doc.id)) {
        result.skipped.pendingDeletion += 1;
        continue;
      }
      if (await hasLiveJoinRequest(db, doc.id)) {
        result.skipped.liveJoinRequest += 1;
        continue;
      }

      await executeAccountDeletionForUser(
        db,
        {
          userId: doc.id,
          actorId: options.actorId,
          clientMetadata: null,
          revenueCatApiKey: options.revenueCatApiKey ?? null,
        },
        deps.accountDeletionDeps
      );
      await deps.deleteAuthUser(doc.id);
      result.deleted += 1;
      result.deletedUids.push(doc.id);
    }
  }

  return result;
}

export const UNDATED_ACCOUNT_SWEEP_MAX_PAGES = 50;
export const UNDATED_ACCOUNT_SWEEP_MAX_IDLE = 2000;
export const UNDATED_ACCOUNT_SWEEP_MAX_FAILURES = 25;

/** The part of a sign-in record the second pass reads (times as the sign-in service gives them). */
export interface AuthUserRecordLike {
  uid: string;
  metadata: {
    creationTime?: string | null;
    lastSignInTime?: string | null;
    lastRefreshTime?: string | null;
  };
}

/** One page of sign-in records, and the token of the next page when there is one. */
export type ListAuthUsers = (
  pageToken?: string
) => Promise<{ users: AuthUserRecordLike[]; pageToken?: string }>;

export const liveListAuthUsers: ListAuthUsers = async (pageToken) => {
  const page = await admin.auth().listUsers(1000, pageToken);
  return { users: page.users, pageToken: page.pageToken };
};

function parsedAuthTimeMillis(value: string | null | undefined): number | null {
  if (typeof value !== "string") return null;
  const millis = Date.parse(value);
  return Number.isFinite(millis) ? millis : null;
}

export interface UndatedInactiveAccountSweepResult {
  listed: number;
  idle: number;
  deleted: number;
  /** uid-only, matching the first sweep's logging discipline. */
  deletedUids: string[];
  failedUids: string[];
  skipped: {
    noAuthDate: number;
    dated: number;
    pendingDeletion: number;
    liveJoinRequest: number;
  };
  truncated: boolean;
  /** No listed record carried a last-refresh time: nothing was deleted. */
  refreshTimeUnavailable: boolean;
}

/**
 * The second pass: delete accounts the first sweep cannot date, once the sign-in service has
 * seen no use of them since `cutoffMillis`. Use is the latest of the sign-in record's creation,
 * last sign-in and last token refresh, so any sign-in or token refresh the sign-in service saw
 * counts as use. An account used only offline is not seen as used, as in the first sweep. A
 * child's own sweeps act earlier (7 days, 12 months); for a child this pass is only their
 * backstop.
 *
 * Every skip fails safe toward retention:
 *  - no parseable time on the sign-in record → never deleted;
 *  - not one listed record carries a last-refresh time → the field is not being delivered, and
 *    an anonymous user's times stay at the install day; nothing is deleted;
 *  - `users/{uid}` carries a date the first sweep reads → the first sweep governs it;
 *  - a parent-directed deletion mark or a live join request → the first sweep's two vetoes.
 * A failure for one account is counted and the pass goes on; it stops after `maxFailures`.
 */
export async function sweepUndatedInactiveAccounts(
  db: Firestore,
  options: {
    cutoffMillis: number;
    actorId: string;
    revenueCatApiKey?: string | null;
    maxDeletes?: number;
    maxPages?: number;
    maxIdle?: number;
    maxFailures?: number;
  },
  deps: ProvisionalChildCleanupDeps & { listAuthUsers?: ListAuthUsers } =
    liveProvisionalChildCleanupDeps
): Promise<UndatedInactiveAccountSweepResult> {
  const maxDeletes = options.maxDeletes ?? INACTIVE_ACCOUNT_SWEEP_MAX_DELETES;
  const maxPages = options.maxPages ?? UNDATED_ACCOUNT_SWEEP_MAX_PAGES;
  const maxIdle = options.maxIdle ?? UNDATED_ACCOUNT_SWEEP_MAX_IDLE;
  const maxFailures = options.maxFailures ?? UNDATED_ACCOUNT_SWEEP_MAX_FAILURES;
  const listAuthUsers = deps.listAuthUsers ?? liveListAuthUsers;
  // Every comparison with a cutoff that is not a time is false, which would call every
  // account idle.
  if (!Number.isFinite(options.cutoffMillis)) {
    throw new Error("sweepUndatedInactiveAccounts: cutoffMillis is not a finite time");
  }

  const result: UndatedInactiveAccountSweepResult = {
    listed: 0,
    idle: 0,
    deleted: 0,
    deletedUids: [],
    failedUids: [],
    skipped: { noAuthDate: 0, dated: 0, pendingDeletion: 0, liveJoinRequest: 0 },
    truncated: false,
    refreshTimeUnavailable: false,
  };

  const idleUids: string[] = [];
  let anyRefreshTime = false;
  let pageToken: string | undefined;
  let pages = 0;
  do {
    if (pages >= maxPages) {
      result.truncated = true;
      break;
    }
    const page = await listAuthUsers(pageToken);
    pages += 1;
    pageToken = page.pageToken;
    for (const user of page.users) {
      result.listed += 1;
      const refreshedAt = parsedAuthTimeMillis(user.metadata.lastRefreshTime);
      if (refreshedAt !== null) anyRefreshTime = true;
      const times = [
        parsedAuthTimeMillis(user.metadata.creationTime),
        parsedAuthTimeMillis(user.metadata.lastSignInTime),
        refreshedAt,
      ].filter((millis): millis is number => millis !== null);
      if (times.length === 0) {
        result.skipped.noAuthDate += 1;
        continue;
      }
      if (Math.max(...times) >= options.cutoffMillis) continue;
      if (idleUids.length >= maxIdle) {
        result.truncated = true;
        continue;
      }
      idleUids.push(user.uid);
    }
  } while (pageToken);
  result.idle = idleUids.length;

  if (result.listed > 0 && !anyRefreshTime) {
    result.refreshTimeUnavailable = true;
    return result;
  }

  for (let index = 0; index < idleUids.length; index += 1) {
    if (result.deleted >= maxDeletes || result.failedUids.length >= maxFailures) {
      result.truncated = true;
      break;
    }
    const uid = idleUids[index];
    try {
      const snapshot = await db.collection("users").doc(uid).get();
      const data = snapshot.data();
      if (snapshot.exists && lastAuthenticatedActivityMillis(data) !== null) {
        result.skipped.dated += 1;
        continue;
      }
      if (hasParentDirectedDeletionMarker(data, uid)) {
        result.skipped.pendingDeletion += 1;
        continue;
      }
      if (await hasLiveJoinRequest(db, uid)) {
        result.skipped.liveJoinRequest += 1;
        continue;
      }

      await executeAccountDeletionForUser(
        db,
        {
          userId: uid,
          actorId: options.actorId,
          clientMetadata: null,
          revenueCatApiKey: options.revenueCatApiKey ?? null,
        },
        deps.accountDeletionDeps
      );
      await deps.deleteAuthUser(uid);
      result.deleted += 1;
      result.deletedUids.push(uid);
    } catch (error) {
      result.failedUids.push(uid);
      console.error(`FR-77: undated inactive account ${uid} was not deleted`, error);
    }
  }

  return result;
}
