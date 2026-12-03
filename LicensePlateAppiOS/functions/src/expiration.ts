import * as functions from "firebase-functions/v1";
import * as admin from "firebase-admin";
import { expiryPasses, runExpiryPasses } from "./expirationCore";
import { DEVICE_TRANSFER_CODE_COLLECTION } from "./deviceTransferCore";

const db = admin.firestore();

/**
 * REMOVED 2026-08-17 — `cleanUpProvisionalChildrenForExpiredInvites`.
 *
 * This pass used to delete a provisional child's whole ACCOUNT the moment their family invite
 * lapsed on its 15-minute TTL. In the field that fired 15 minutes after a captain handed out a
 * share code: the child redeemed it (which mints the invite) and had not yet tapped Accept, so
 * no pending row existed, `hasLiveJoinRequest` correctly found nothing to veto, and the sweep
 * deleted a live, reachable child mid-flow.
 *
 * It is the same category error `pendingJoinRequestExpiry.ts` was written to correct, applied
 * one layer down. The 15 minutes is a REDEMPTION window — it bounds how long a short,
 * human-typed secret stays usable. It is not, and never was, a statement about how long the
 * human being holding the phone has to finish. Deleting the account on it destroys the very
 * thing the longer clock exists to protect, and it does so silently, before anyone has decided
 * anything.
 *
 * The correct reaper is already in place and is the one wave 6 chose for exactly this case:
 * FR-77's daily backstop (`retention.ts` → `sweepProvisionalChildAccounts`, on
 * `PROVISIONAL_CHILD_REDEMPTION_WINDOW_DAYS = 7`), vetoed by `hasLiveJoinRequest`. The comment
 * beside the join-request sweep below already stated that policy — this deletion was the last
 * caller contradicting it.
 *
 * Deleting rather than gating (pre-release rule, 2026-08-10): an inline account-deletion in a
 * 5-minute cron with no clock of its own has no correct configuration.
 */

/**
 * Scheduled function to expire invites and share codes
 * Runs every 5 minutes
 *
 * WHY NOT ONCE A DAY (owner asked, 2026-12-02; kept at 5 minutes). Accepting a family or
 * friend invite, the duplicate-invite checks on family, friend and trip invites, and the app's
 * own invite lists all go by `status == "pending"`, not by `expiresAt`, so this flip is what
 * ends a lapsed invite: daily, a 15-minute family invite could still be accepted, and could
 * block the captain from inviting that person again, for up to a day. RETENTION_POLICY.md row 4 also names
 * this job as "every 5 minutes", and Privacy Policy section 9 promises the 7-day join-request
 * clean-up "as soon as" the request has waited 7 days. Each run is a handful of mostly-empty
 * queries.
 *
 * For invites and share codes this job only flips status fields — the UI relies on seeing
 * "expired" invites and revoked share codes. Hard deletion happens later, in the daily
 * retention jobs in `retention.ts` (FR-49), once the grace period has elapsed.
 *
 * One exception since 2026-12-03 (owner: "Delete when used or expired."): an expired device
 * transfer code is DELETED here, not flipped. Nothing shows a transfer-code row, so it has no
 * use once expired. The nightly purge stays as a safety net.
 *
 * It no longer deletes any account. It used to: an inline FR-60(c) account deletion
 * on invite expiry — and deleting a live child 15 minutes after a captain shared a code is
 * what it actually did; see the note at the top of this file.
 *
 * Device pass 2026-08-17: this job also owns the fourth clock — unanswered join requests. It
 * does NOT retire a pending row because that row's invite lapsed; see
 * `pendingJoinRequestExpiry.ts` for why the redemption window is the wrong clock for a decision
 * awaiting a human. What it guarantees is that every pending row has exactly ONE owner of its
 * terminal state, so none is left orphaned by the invite sweep above.
 *
 * FR-77 (closes audit L-7), 2026-08-30: all the status flips now go through
 * `flipExpiredDocuments`, so each is paged and bounded like every `retentionCore` sweep. They
 * used to be unbounded `.get()`s staged into a single `WriteBatch` — which is capped at 500
 * operations, so the 501st expired row would have thrown and wedged the whole pass. See that
 * function for the self-quenching argument.
 */
export const expireInvitesAndCodes = functions.pubsub
  .schedule("every 5 minutes")
  .onRun(async () => {
    const now = admin.firestore.Timestamp.now();

    // 2026-12-02: the passes are independent (none needs another to have run first), so each
    // one runs whatever happens to the others; see `expirationCore.ts`.
    // Before this, one missing index (`device_transfer_codes`) failed every run at its own
    // pass and the join-request sweep after it never ran.
    const { reports, failures } = await runExpiryPasses(
      expiryPasses(db, { cutoff: now, nowMillis: now.toMillis() })
    );

    const changed = (name: string) => reports.find((r) => r.name === name)?.changed ?? 0;
    const truncated = reports.some((r) => r.truncated);
    console.log(
      `Expired ${changed("invites")} invites, ${changed("trip_invites")} trip invites, ` +
        `${changed("share_codes")} codes, and ${changed("unanswered_join_requests")} unanswered ` +
        `join requests; deleted ${changed(DEVICE_TRANSFER_CODE_COLLECTION)} expired device ` +
        `transfer codes` +
        `${truncated ? " (truncated; next run resumes)" : ""}`
    );

    if (failures.length > 0) {
      for (const failure of failures) {
        console.error(`expireInvitesAndCodes: pass "${failure.name}" failed`, failure.error);
      }
      // Fail the run AFTER every pass has had its turn, so the scheduler history still shows
      // it as failed. No retry policy is set on this job; the next run is the retry.
      throw new Error(
        `expireInvitesAndCodes: ${failures.length} pass(es) failed: ` +
          failures.map((f) => f.name).join(", ")
      );
    }

    return null;
  });
