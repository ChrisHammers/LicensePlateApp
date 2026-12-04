/**
 * Stable `details.reason` values that the friend, family, share-code and trip-invite callables
 * attach to some of their refusals, so the app can show one translated sentence per refusal.
 *
 * The code and the English message of each throw are unchanged; the reason is an addition in
 * the third argument of `HttpsError`. The app maps a known reason to its own sentence and
 * falls back to its by-code sentence for no reason or an unknown one, so deploy order does
 * not matter.
 *
 * Pure module: no firebase imports. Refusals that are merged on purpose (FR-24 and the other
 * indistinguishability groups) carry NO reason and must not gain one here.
 */

/** The invite was answered, canceled or expired before this call (respond / cancel paths). */
export const INVITE_NOT_PENDING_REASON = "invite_not_pending";

/** `createFamily`: the caller already belongs to an active family. */
export const ALREADY_IN_FAMILY_REASON = "already_in_family";

/** `redeemShareCode`: the code is expired, revoked, or its family minter is no longer a manager. */
export const SHARE_CODE_EXPIRED_REASON = "share_code_expired";

/** `redeemShareCode`: the caller tried to redeem a code they created themselves. */
export const SHARE_CODE_OWN_REASON = "share_code_own";

/** `respondToTripInvite`: the trip invite passed its expiry before it was answered. */
export const INVITE_EXPIRED_REASON = "invite_expired";

/**
 * `respondToTripInvite` accept path: joining would put a child on a trip with someone outside
 * that child's family (the joiner may be that child).
 */
export const TRIP_FAMILY_ONLY_REASON = "trip_family_only";

/** Every reason this module defines, for parity checks against the app's table. */
export const CALLABLE_REFUSAL_REASONS = [
  INVITE_NOT_PENDING_REASON,
  ALREADY_IN_FAMILY_REASON,
  SHARE_CODE_EXPIRED_REASON,
  SHARE_CODE_OWN_REASON,
  INVITE_EXPIRED_REASON,
  TRIP_FAMILY_ONLY_REASON,
] as const;
