//
//  CallableServerErrorText.swift
//  LicensePlateApp
//
//  Pre-release (owner, 2026-12-02: "Multi-language support for all features"): translated
//  messages for Cloud Functions rejections on the friend, family and trip-invite callables.
//  The repositories' mappers used to hand the server's ENGLISH HttpsError message to the
//  screen for every code they did not list (and the trip-invite calls had no mapper at all).
//
//  The mapping goes by three stable facts only — the HttpsError code, which callable failed,
//  and the server's machine-readable `details.reason` — never by the English message text.
//  2026-12-03 (owner: "Why would we want to lose detail on our errors?"): a reason the server
//  sends decides the sentence first (`reasonMessageKeys`); the by-code mapping is the fallback
//  for a reason-less reply (an older server, or a refusal the server merges on purpose).
//

import Foundation
import FirebaseFunctions

enum CallableServerErrorText {

    /// The callables whose rejections reach the screen through these mappers. Raw values are
    /// the deployed callable names.
    enum Callable: String, CaseIterable, Sendable {
        case sendFriendInvite
        case respondToFriendInvite
        case removeFriend
        case createFamily
        case createShareCode
        case redeemShareCode
        case createDeviceTransferCode
        case redeemDeviceTransferCode
        case respondToFamilyInviteUserStep = "respondToFamilyInvite_UserStep"
        case sendTripInvite
        case respondToTripInvite
        case cancelTripInvite
        /// SRS L126: the creator gives the Captain role to a member or takes it back.
        case changeFamilyMemberRole
        /// The recap of an ended trip was shared. Sent in the background (`TripRecapShareService`).
        case recordTripRecapShared
    }

    /// Where `localized(_:callable:)` keeps the server's own (English) message. Not shown to
    /// anyone: `FriendsFamilyInviteAnalytics` still classifies failures from it.
    static let serverMessageUserInfoKey = "CallableServerErrorText.serverMessage"

    /// `INVITE_RATE_LIMITED_REASON` in `functions/src/inviteRateLimitCore.ts`.
    static let rateLimitedReason = "invite_rate_limited"

    /// `DEVICE_TRANSFER_SIGNING_FAILED_REASON` in `functions/src/deviceTransferCore.ts`: the
    /// signing probe failed before the code was spent, so "nothing was changed" is true. Any
    /// other `internal` on redeemDeviceTransferCode may come after the claim, when it is not.
    static let transferSigningFailedReason = "transfer_signing_failed"

    /// `recordTripRecapShared`: the server does not (yet) hold the trip as ended / the player is not
    /// on it. The first is tried again, the second is not.
    static let recapTripNotEndedReason = "recap_trip_not_ended"
    static let recapNotTripMemberReason = "recap_not_trip_member"

    /// `details.reason` → Localizable key. Mirrors `functions/src/callableRefusalReasons.ts`
    /// (pinned by `CallableRefusalReasonParityTests`). Consulted before the by-code mapping; a
    /// reason that is not listed (or no reason) gives exactly the by-code result, so an older
    /// app and a newer server, or the reverse, keep working.
    static let reasonMessageKeys: [String: String] = [
        rateLimitedReason: "callable.error.rate_limited",
        transferSigningFailedReason: "callable.error.transfer_failed",
        // respondToFriendInvite, respondToFamilyInvite_UserStep, respondToTripInvite,
        // cancelTripInvite: answered, declined, canceled or expired (one server branch each).
        "invite_not_pending": "callable.error.invite_not_pending",
        // createFamily: the caller is already in a family.
        "already_in_family": "callable.error.already_in_family",
        // redeemShareCode: expired or revoked, or a family code whose creator is no longer a
        // manager (the server keeps those two identical on purpose).
        "share_code_expired": "callable.error.code_expired",
        // redeemShareCode: the caller made this code.
        "share_code_own": "callable.error.code_own",
        // respondToTripInvite: past its expiry.
        "invite_expired": "callable.error.invite_expired",
        // respondToTripInvite (accept): joining would mix a child with players outside that
        // child's family.
        "trip_family_only": "callable.error.trip_family_only_join",
        // 2026-12-03 (owner: "Codes for them make sense."): four refusals when an invite is
        // sent. A child target on a trip with no child aboard, and a child caller's other
        // refusals, still carry no reason (FR-24). On a trip that holds a child the server
        // refuses every outsider, child or adult, with `trip_invite_family_only` (COPPA).
        // sendFriendInvite: the person invited already has the maximum number of friends.
        "recipient_friend_cap_reached": "callable.error.recipient_friend_cap",
        // sendFriendInvite: the two players are already friends.
        "already_friends": "callable.error.already_friends",
        // sendTripInvite: the person invited is already on the trip's roster.
        "trip_invite_already_participant": "callable.error.already_on_trip",
        // sendTripInvite: a child is on the trip (or is the sender) and the person invited
        // would break the family-only rule. The accept path's sentence is the one above.
        "trip_invite_family_only": "callable.error.trip_family_only_invite",
        // redeemShareCode (family code): another player already has the redeemer's user name;
        // change it, then enter the code again (SRS L127, owner 2026-12-21).
        "user_name_taken": "callable.error.user_name_taken",
        // SRS L125 v2 (owner 2026-12-22): the teen group's refusals, on declareTeenRegistration,
        // setFamilyMemberChildStatus (ageGroup) and approveFamilyJoinRequest_CaptainStep
        // (ageGroup). The family screens read them through `FamilyChildApprovalRejection`.
        // All three calls: "When they turn 18" missing, passed, or more than six years ahead.
        "adult_year_month_invalid": "callable.error.adult_year_month_invalid",
        // declareTeenRegistration: a source other than age_screen / apple (never shown: the
        // declaration fails silently and is dropped).
        "teen_source_invalid": "callable.error.teen_source_invalid",
        // Settings and approval: an ageGroup other than teen / adult.
        "age_group_invalid": "callable.error.age_group_invalid",
        // Settings: "Set as a teen" / "Set as an adult" for a member marked as a child now.
        "member_is_child": "callable.error.member_is_child",
        // Settings: "Set as an adult" for a member who is not a teen now.
        "member_not_teen": "callable.error.member_not_teen",
        // Settings: "Set as an adult" for a teen without a reason.
        "teen_clear_reason_required": "callable.error.teen_clear_reason_required",
        // Approval: a teen set as an adult without both boxes or a reason.
        "teen_clear_evidence_required": "callable.error.teen_clear_evidence_required",
        // Approval: a teen set as an adult by a family that is too new (the 72-hour rule).
        "family_too_new_for_teen_clear": "callable.error.family_too_new_for_teen_clear",
        // Settings or approval: the child correction sent for a member who is not a child
        // (any more): the screen was out of date.
        "member_not_child": "callable.error.member_not_child",
        // SRS L126 (owner 2026-12-23): the second Captain, and "Adults only" for creating and
        // managing a family.
        // createFamily: the CALLER holds a current teen record.
        "teen_cannot_create_family": "callable.error.teen_cannot_create_family",
        // Approving a join request, marking a member, naming a Captain: the CALLER, a creator
        // or captain, is marked as a child or holds a current teen record.
        "manager_not_adult": "callable.error.manager_not_adult",
        // changeFamilyMemberRole: a Captain tried to give or take back the Captain role.
        "captain_change_creator_only": "callable.error.captain_change_creator_only",
        // changeFamilyMemberRole: the member chosen is marked as a child / as a teen / plays
        // without an account / the family already has its second Captain.
        "captain_target_is_child": "callable.error.captain_target_is_child",
        "captain_target_is_teen": "callable.error.captain_target_is_teen",
        "captain_target_not_registered": "callable.error.captain_target_not_registered",
        "captain_limit_reached": "callable.error.captain_limit_reached",
        // setFamilyMemberChildStatus: the member is a Captain; the role is taken back first.
        "member_is_captain": "callable.error.member_is_captain",
        // recordTripRecapShared.
        recapTripNotEndedReason: "callable.error.recap_trip_not_ended",
        recapNotTripMemberReason: "callable.error.recap_not_trip_member",
    ]

    /// The two reasons that predate the table keep their original condition on the code (and,
    /// for the signing probe, the callable): checked explicitly in `messageKey`, so a stray
    /// reason on another code still gets today's by-code sentence.
    static let codeScopedReasons: Set<String> = [rateLimitedReason, transferSigningFailedReason]

    static let genericServerErrorKey = "The server encountered an error. Try again in a moment."
    static let unavailableKey = "The server is temporarily unavailable. Try again shortly."

    /// The server's machine-readable reason (`HttpsError` details), when it sent one.
    static func reason(of error: Error) -> String? {
        let details = (error as NSError).userInfo[FunctionsErrorDetailsKey] as? [String: Any]
        return details?["reason"] as? String
    }

    /// True when the error carries a `details.reason` that `reasonMessageKeys` has a sentence
    /// for. The repositories' own mappers check this before their fixed by-code sentences.
    static func carriesKnownReason(_ error: Error) -> Bool {
        guard let reason = reason(of: error) else { return false }
        return reasonMessageKeys[reason] != nil
    }

    /// The Localizable key for a rejection. Pure: code, reason and callable decide it.
    static func messageKey(code: FunctionsErrorCode, reason: String?, callable: Callable) -> String {
        if code == .resourceExhausted, reason == rateLimitedReason {
            return "callable.error.rate_limited"
        }
        if let reason, !codeScopedReasons.contains(reason), let key = reasonMessageKeys[reason] {
            return key
        }

        switch (code, callable) {
        case (.resourceExhausted, .sendFriendInvite):
            // friends.ts: the only reason-less resource-exhausted is the sender's friend cap.
            return "callable.error.friend_cap"
        case (.notFound, .sendFriendInvite):
            return "User not found."
        case (.notFound, .redeemShareCode):
            return "callable.error.code_not_found"
        case (.invalidArgument, .redeemShareCode):
            // Reason-less only (an older server, or a blank or malformed request the app never
            // sends): `share_code_expired` and `share_code_own` are caught by the table above.
            return "callable.error.code_unusable"
        case (.permissionDenied, .redeemShareCode):
            // The server merges "wrong kind of code" with "a child with a friend code" on purpose
            // (FR-24 / FR-67, no `details`), so one sentence for both; the player is redeeming,
            // never creating a code.
            return "callable.error.code_not_usable_here"
        case (.notFound, .redeemDeviceTransferCode), (.invalidArgument, .redeemDeviceTransferCode):
            return "callable.error.transfer_code_unavailable"
        case (.internal, .redeemDeviceTransferCode) where reason == transferSigningFailedReason:
            // deviceTransfer.ts: the signing probe failed and nothing was changed. A bare
            // internal (no reason) falls to the generic message below.
            return "callable.error.transfer_failed"
        case (.permissionDenied, .sendTripInvite), (.failedPrecondition, .sendTripInvite):
            // Non-member sender, child target (deliberately non-disclosing), the relationship
            // gate; and, from an older server with no reason, already on the trip and
            // child-family-only trip (a current server sends a reason for those two).
            return "callable.error.trip_invite_not_possible"
        // Gone, or a failed-precondition with no reason: an older server, or a refusal that
        // carries none on purpose (the registered-account refusal and a missing familyId on
        // respondToFamilyInvite_UserStep). `invite_not_pending`, `invite_expired` and
        // `trip_family_only` are caught by the table above.
        case (.notFound, .respondToTripInvite), (.failedPrecondition, .respondToTripInvite),
             (.notFound, .cancelTripInvite), (.failedPrecondition, .cancelTripInvite),
             (.notFound, .respondToFamilyInviteUserStep), (.failedPrecondition, .respondToFamilyInviteUserStep),
             (.notFound, .respondToFriendInvite), (.notFound, .removeFriend):
            return "callable.error.no_longer_available"
        default:
            break
        }

        switch code {
        case .unauthenticated:
            return "The server rejected this request. Sign in and try again."
        case .permissionDenied:
            return "callable.error.permission_denied"
        case .invalidArgument:
            return "family.child.error.invalid"
        case .unavailable, .deadlineExceeded:
            return unavailableKey
        default:
            return genericServerErrorKey
        }
    }

    static func message(for error: Error, callable: Callable) -> String? {
        let nsError = error as NSError
        guard nsError.domain == FunctionsErrorDomain,
              let code = FunctionsErrorCode(rawValue: nsError.code) else {
            return nil
        }
        return messageKey(code: code, reason: reason(of: error), callable: callable).localized
    }

    /// The text analytics carry for a failure: the server's own message when a mapper replaced
    /// it with translated copy, so one failure is one string whatever the player's language.
    static func analyticsDescription(of error: Error) -> String {
        let nsError = error as NSError
        return (nsError.userInfo[serverMessageUserInfoKey] as? String) ?? nsError.localizedDescription
    }

    /// The same error with a translated message: domain, code and details (the `reason` other
    /// code reads) are kept. A child-restriction rejection keeps the child copy (F-6 / FR-28).
    /// On a child session an `unauthenticated` rejection never says "Sign in": FR-60(e), a
    /// child has no sign-in to go to (the same rule `FamilyRepository.userFacingCallableError`
    /// applies). Errors that are not Cloud Functions errors pass through unchanged.
    static func localized(_ error: Error, callable: Callable, isChildSession: Bool = false) -> Error {
        let nsError = error as NSError
        guard nsError.domain == FunctionsErrorDomain, FunctionsErrorCode(rawValue: nsError.code) != nil else {
            return error
        }
        let text: String
        if ChildRestrictedModeService.isChildRestrictionRejection(error) {
            text = FriendsFamilyCallableErrors.childRestrictionMessage
        } else if isChildSession, nsError.code == FunctionsErrorCode.unauthenticated.rawValue {
            text = callable == .respondToFamilyInviteUserStep
                ? FriendsFamilyCallableErrors.childSetupIncompleteMessage
                : genericServerErrorKey.localized
        } else {
            guard let mapped = message(for: error, callable: callable) else { return error }
            text = mapped
        }
        var userInfo = nsError.userInfo
        userInfo[serverMessageUserInfoKey] = nsError.userInfo[serverMessageUserInfoKey]
            ?? nsError.localizedDescription
        userInfo[NSLocalizedDescriptionKey] = text
        return NSError(domain: nsError.domain, code: nsError.code, userInfo: userInfo)
    }
}
