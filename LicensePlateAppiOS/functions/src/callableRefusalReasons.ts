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
 * indistinguishability groups) carry NO reason and must not gain one here. One exception by
 * the owner's decision (COPPA, 2026-12-03): on a trip that already holds a child,
 * `sendTripInvite` refuses EVERY outsider — a child as well as an adult — with
 * `trip_invite_family_only`, so that group is merged WITH a reason. See
 * `tripChildParticipation.ts`; do not change.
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

// Owner 2026-12-03 ("Yes that extra detail is good. Codes for them make sense."): four refusals
// on SEND gain a reason. A child target on a trip with no child aboard, and a child caller's
// other refusals, are still refused exactly as before (those guards run earlier and carry no
// reason from here). On a trip that holds a child every outsider, a child target included,
// gets `trip_invite_family_only` (COPPA, 2026-12-03 — see `tripChildParticipation.ts`).

/** `sendFriendInvite`: the person being invited already has the maximum number of friends. */
export const RECIPIENT_FRIEND_CAP_REACHED_REASON = "recipient_friend_cap_reached";

/** `sendFriendInvite`: the two players are already friends. */
export const ALREADY_FRIENDS_REASON = "already_friends";

/** `sendTripInvite`: the person being invited is already on this trip's roster. */
export const TRIP_INVITE_ALREADY_PARTICIPANT_REASON = "trip_invite_already_participant";

/**
 * `sendTripInvite`: a child is on the roster (or is the sender) and the invite would break the
 * family-only rule. Not `trip_family_only`: that one is the accept path's, worded for the joiner.
 */
export const TRIP_INVITE_FAMILY_ONLY_REASON = "trip_invite_family_only";

/**
 * `redeemShareCode` (family code): another player already holds the redeemer's exact user
 * name; the redeemer must change it before joining (SRS L127, owner 2026-12-21).
 */
export const USER_NAME_TAKEN_REASON = "user_name_taken";

// SRS L125 (owner 2026-12-22, "Teen should be similar to child, in terms of how it is set"):
// the refusals of the teen group's three calls, `declareTeenRegistration`,
// `setFamilyMemberChildStatus` (ageGroup) and `approveFamilyJoinRequest_CaptainStep`
// (ageGroup). One reason per distinct refusal (the owner's rule of 2026-12-03).

/**
 * All three calls: the month the player turns 18 (`adultYearMonth`, YYYYMM) is missing, not a
 * whole number with a month of 1 to 12, earlier than this month (UTC), or more than six years
 * ahead.
 */
export const ADULT_YEAR_MONTH_INVALID_REASON = "adult_year_month_invalid";

/** `declareTeenRegistration`: `source` is neither `age_screen` nor `apple`. */
export const TEEN_SOURCE_INVALID_REASON = "teen_source_invalid";

/** `setFamilyMemberChildStatus` and approval: `ageGroup` is neither `teen` nor `adult`. */
export const AGE_GROUP_INVALID_REASON = "age_group_invalid";

/**
 * `setFamilyMemberChildStatus`: "Set as a teen" or "Set as an adult" (ageGroup without
 * isChild) for a member marked as a child. A child is changed by the child correction
 * (`isChild: false`, with ageGroup `teen` or `adult`).
 */
export const MEMBER_IS_CHILD_REASON = "member_is_child";

/** `setFamilyMemberChildStatus`: "Set as an adult" (ageGroup `adult`) for a member who is not a teen. */
export const MEMBER_NOT_TEEN_REASON = "member_not_teen";

/**
 * `setFamilyMemberChildStatus`: the child correction (`isChild: false`) for a member who is
 * not marked as a child. It can no longer rewrite a teen or log a child-consent correction
 * for someone who never was a child.
 */
export const MEMBER_NOT_CHILD_REASON = "member_not_child";

/**
 * `setFamilyMemberChildStatus`: "Set as an adult" for a teen, or "Set as a teen" with a month
 * EARLIER than the stored one (the member becomes older), without a reason in
 * `flag_set_in_error` / `teen_turned_18`.
 */
export const TEEN_CLEAR_REASON_REQUIRED_REASON = "teen_clear_reason_required";

/**
 * Approval: a teen requester set as an adult, or set as a teen with a month EARLIER than the
 * stored one, without both acknowledgements (`consentAcknowledged`, `guardianAffirmed`) or
 * without a reason in `flag_set_in_error` / `teen_turned_18`. The teen twin of
 * `child_clear_evidence_required`.
 */
export const TEEN_CLEAR_EVIDENCE_REQUIRED_REASON = "teen_clear_evidence_required";

/**
 * Approval: a teen requester set as an adult (or given an earlier month) by a family that is
 * too new (the 72-hour rule, `assertGuardianClearSeasoning`). The teen twin of `family_too_new_for_child_clear`.
 */
export const FAMILY_TOO_NEW_FOR_TEEN_CLEAR_REASON = "family_too_new_for_teen_clear";

// SRS L126 (owner 2026-12-23): the second Captain, and "Adults only" for creating and
// managing a family. One reason per distinct refusal (the owner's rule of 2026-12-03).

/**
 * `createFamily`: the CALLER holds a current teen record. A teen can join a family, not
 * create one. (A child caller is refused before this, with FR-24's own wording.)
 */
export const TEEN_CANNOT_CREATE_FAMILY_REASON = "teen_cannot_create_family";

/**
 * The approve path of `approveFamilyJoinRequest_CaptainStep`, `setFamilyMemberChildStatus`,
 * and `changeFamilyMemberRole` when it names a Captain: the CALLER, a creator or captain, is
 * marked as a child or holds a current teen record. These steps admit a member, give a
 * parent's consent or change an age group; only an adult takes them.
 */
export const MANAGER_NOT_ADULT_REASON = "manager_not_adult";

/** `changeFamilyMemberRole`: a Captain tried to give or take back the Captain role. */
export const CAPTAIN_CHANGE_CREATOR_ONLY_REASON = "captain_change_creator_only";

/** `changeFamilyMemberRole`: the member chosen as Captain is marked as a child. */
export const CAPTAIN_TARGET_IS_CHILD_REASON = "captain_target_is_child";

/** `changeFamilyMemberRole`: the member chosen as Captain is marked as a teen. */
export const CAPTAIN_TARGET_IS_TEEN_REASON = "captain_target_is_teen";

/** `changeFamilyMemberRole`: the member chosen as Captain plays without an account. */
export const CAPTAIN_TARGET_NOT_REGISTERED_REASON = "captain_target_not_registered";

/** `changeFamilyMemberRole`: the family already has its one Captain besides the creator. */
export const CAPTAIN_LIMIT_REACHED_REASON = "captain_limit_reached";

/**
 * `setFamilyMemberChildStatus`: the target is a Captain. A Captain is an adult by the
 * creator's word; the creator takes the role back first, then marks the member.
 */
export const MEMBER_IS_CAPTAIN_REASON = "member_is_captain";

// `recordTripRecapShared` (2026-12-29): the app sends it in the background and tries again.

/** The server does not (yet) hold this trip as ended; the app may try again. */
export const RECAP_TRIP_NOT_ENDED_REASON = "recap_trip_not_ended";

/** The caller is not on this trip's roster, or there is no such trip. */
export const RECAP_NOT_TRIP_MEMBER_REASON = "recap_not_trip_member";

/** Every reason this module defines, for parity checks against the app's table. */
export const CALLABLE_REFUSAL_REASONS = [
  INVITE_NOT_PENDING_REASON,
  ALREADY_IN_FAMILY_REASON,
  SHARE_CODE_EXPIRED_REASON,
  SHARE_CODE_OWN_REASON,
  INVITE_EXPIRED_REASON,
  TRIP_FAMILY_ONLY_REASON,
  RECIPIENT_FRIEND_CAP_REACHED_REASON,
  ALREADY_FRIENDS_REASON,
  TRIP_INVITE_ALREADY_PARTICIPANT_REASON,
  TRIP_INVITE_FAMILY_ONLY_REASON,
  USER_NAME_TAKEN_REASON,
  ADULT_YEAR_MONTH_INVALID_REASON,
  TEEN_SOURCE_INVALID_REASON,
  AGE_GROUP_INVALID_REASON,
  MEMBER_IS_CHILD_REASON,
  MEMBER_NOT_TEEN_REASON,
  TEEN_CLEAR_REASON_REQUIRED_REASON,
  TEEN_CLEAR_EVIDENCE_REQUIRED_REASON,
  FAMILY_TOO_NEW_FOR_TEEN_CLEAR_REASON,
  MEMBER_NOT_CHILD_REASON,
  TEEN_CANNOT_CREATE_FAMILY_REASON,
  MANAGER_NOT_ADULT_REASON,
  CAPTAIN_CHANGE_CREATOR_ONLY_REASON,
  CAPTAIN_TARGET_IS_CHILD_REASON,
  CAPTAIN_TARGET_IS_TEEN_REASON,
  CAPTAIN_TARGET_NOT_REGISTERED_REASON,
  CAPTAIN_LIMIT_REACHED_REASON,
  MEMBER_IS_CAPTAIN_REASON,
  RECAP_TRIP_NOT_ENDED_REASON,
  RECAP_NOT_TRIP_MEMBER_REASON,
] as const;
