/**
 * The passes of `expireInvitesAndCodes` (`expiration.ts`), and the runner that keeps them
 * independent.
 *
 * WHY A RUNNER (2026-12-02)
 * -------------------------
 * The job used to `await` its five passes one after another, so the first one to throw ended
 * the run. On dev the device-transfer-code pass threw FAILED_PRECONDITION on every run — its
 * composite index was never declared in `firestore.indexes.json` — and so the pass after it,
 * `sweepUnansweredJoinRequests`, never ran at all: join requests older than 7 days kept the
 * child's nickname and avatar, against Privacy Policy section 9 and RETENTION_POLICY.md row 4.
 *
 * The passes are independent: each selects its own rows by its own query, none needs another
 * to have run first, and every write is idempotent (a row already flipped is outside every
 * pass's filter). So `runExpiryPasses` runs every pass, collects each failure, and reports them
 * all at the end — one missing index can no longer silence the others.
 *
 * 2026-12-03 (owner: "Delete when used or expired."): device transfer codes are no longer
 * flipped. Their pass DELETES every row past `expiresAt`, whatever `isRevoked` says, with a
 * single-field range query (no composite index). The composite index the old flip used stays
 * declared in `firestore.indexes.json`, unused.
 *
 * This module never calls `admin.firestore()` at load time, so it is unit-testable with
 * `testSupport/fakeFirestore.ts`.
 */

import * as admin from "firebase-admin";
import {
  pendingRequestIdentityRemoval,
  sweepUnansweredJoinRequests,
  unansweredJoinRequestCutoffMillis,
} from "./pendingJoinRequestExpiry";
import {
  EXPIRY_FLIP_MAX_PER_RUN,
  EXPIRY_FLIP_PAGE_SIZE,
  ExpiryFlipOptions,
  flipExpiredDocuments,
  purgeDocumentsOlderThan,
} from "./retentionCore";
import { DEVICE_TRANSFER_CODE_COLLECTION } from "./deviceTransferCore";

type Firestore = admin.firestore.Firestore;

export interface ExpiryFlipSpec {
  name: string;
  options: ExpiryFlipOptions;
}

/**
 * The three status flips, exactly as the job runs them. Each is a
 * `match ==` + `timestampField <` + `orderBy(timestampField)` query, which needs a composite
 * index `(match.field ASC, timestampField ASC)` on the collection;
 * `expireInvitesAndCodesPasses.test.ts` fails if `firestore.indexes.json` lacks one.
 */
export function expiryFlipSpecs(cutoff: unknown): ExpiryFlipSpec[] {
  return [
    {
      // Every invite type carries a finite expiry — friend invites included, see
      // FRIEND_INVITE_EXPIRY_DAYS in retentionCore.ts (FR-49b) — so this does not filter by
      // type. E2: a lapsed family invite no longer renders anywhere, so its FR-86 invitee
      // stamp goes with the flip (a no-op on the other invite types, which carry none).
      name: "invites",
      options: {
        collection: "invites",
        match: { field: "status", value: "pending" },
        timestampField: "expiresAt",
        cutoff,
        update: { status: "expired", ...pendingRequestIdentityRemoval() },
      },
    },
    {
      name: "trip_invites",
      options: {
        collection: "trip_invites",
        match: { field: "status", value: "pending" },
        timestampField: "expiresAt",
        cutoff,
        update: {
          status: "expired",
          respondedAt: admin.firestore.FieldValue.serverTimestamp(),
        },
      },
    },
    {
      // Share codes are marked revoked.
      name: "share_codes",
      options: {
        collection: "share_codes",
        match: { field: "isRevoked", value: false },
        timestampField: "expiresAt",
        cutoff,
        update: { isRevoked: true },
      },
    },
  ];
}

export interface ExpiryPassReport {
  name: string;
  /** Rows flipped, retired or deleted by this pass; 0 when it failed. */
  changed: number;
  truncated: boolean;
}

export interface ExpiryPassFailure {
  name: string;
  error: unknown;
}

export interface ExpiryPassesResult {
  reports: ExpiryPassReport[];
  failures: ExpiryPassFailure[];
}

export interface ExpiryPass {
  name: string;
  run: () => Promise<{ changed: number; truncated: boolean }>;
}

/** Every pass of the job, in the order it runs them. */
export function expiryPasses(
  db: Firestore,
  now: { cutoff: unknown; nowMillis: number }
): ExpiryPass[] {
  const flips: ExpiryPass[] = expiryFlipSpecs(now.cutoff).map((spec) => ({
    name: spec.name,
    run: async () => {
      const result = await flipExpiredDocuments(db, spec.options);
      return { changed: result.flipped, truncated: result.truncated };
    },
  }));

  // FR-84 (F-41), 2026-12-03 (owner: "Delete when used or expired."): an expired device
  // transfer code is DELETED, whatever `isRevoked` says. That also clears rows the old
  // behaviour left (flipped, replaced, used): all are past expiry within 15 minutes of being
  // made. Redemption does not depend on this pass; `evaluateDeviceTransferRedemption` refuses
  // a lapsed code by `expiresAtMillis` whether or not it has run. Same page size and per-run
  // bound as the flips; `expiresAt <` + `orderBy(expiresAt)` uses the automatic single-field
  // index. A row with no `expiresAt` Timestamp is invisible to it (every mint writes one).
  const transferCodes: ExpiryPass = {
    name: DEVICE_TRANSFER_CODE_COLLECTION,
    run: async () => {
      const result = await purgeDocumentsOlderThan(db, {
        collection: DEVICE_TRANSFER_CODE_COLLECTION,
        timestampField: "expiresAt",
        cutoffMillis: now.nowMillis,
        batchSize: EXPIRY_FLIP_PAGE_SIZE,
        maxDeletes: EXPIRY_FLIP_MAX_PER_RUN,
        maxScanned: EXPIRY_FLIP_MAX_PER_RUN,
      });
      return { changed: result.deleted, truncated: result.truncated };
    },
  };

  // Unanswered join requests, on their own 7-day clock. Deliberately NOT followed by an
  // inline FR-60(c) cleanup of the children whose rows just retired: `inactivateFamily` set
  // the precedent for exactly this case and left those accounts to the daily FR-77 backstop,
  // which picks them up on its next run because retiring the row is what lifts the
  // `hasLiveJoinRequest` veto. Keeping the deletion machinery out of this job also keeps
  // this pass bounded.
  const joinRequests: ExpiryPass = {
    name: "unanswered_join_requests",
    run: async () => {
      const result = await sweepUnansweredJoinRequests(db, {
        cutoffMillis: unansweredJoinRequestCutoffMillis(now.nowMillis),
      });
      return { changed: result.retired, truncated: result.truncated };
    },
  };

  return [...flips, transferCodes, joinRequests];
}

/**
 * Run every pass, whatever happens to the others, and report all failures at the end. The
 * caller decides what a failure means for the run (`expiration.ts` logs each one and then
 * fails the run, so the scheduler's history still shows it).
 */
export async function runExpiryPasses(passes: readonly ExpiryPass[]): Promise<ExpiryPassesResult> {
  const reports: ExpiryPassReport[] = [];
  const failures: ExpiryPassFailure[] = [];
  for (const pass of passes) {
    try {
      const outcome = await pass.run();
      reports.push({ name: pass.name, ...outcome });
    } catch (error) {
      failures.push({ name: pass.name, error });
      reports.push({ name: pass.name, changed: 0, truncated: false });
    }
  }
  return { reports, failures };
}
