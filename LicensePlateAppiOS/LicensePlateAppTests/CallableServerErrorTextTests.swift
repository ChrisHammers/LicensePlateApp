//
//  CallableServerErrorTextTests.swift
//  LicensePlateAppTests
//
//  Pre-release (owner, 2026-12-02: "Multi-language support for all features"): the friend,
//  family and trip-invite callables used to pass the server's ENGLISH HttpsError message
//  straight to the screen for every code their mapper did not list. The mapping now goes by
//  the HttpsError code, the callable that failed, and the server's machine-readable
//  `details.reason` — never by the English message text — to a translated message.
//

import Foundation
import FirebaseFunctions
import Testing
@testable import LicensePlateApp

@MainActor
struct CallableServerErrorTextTests {

    typealias Callable = CallableServerErrorText.Callable

    private static func serverError(
        _ code: FunctionsErrorCode,
        message: String = "Some English text from the server",
        reason: String? = nil
    ) -> NSError {
        var userInfo: [String: Any] = [NSLocalizedDescriptionKey: message]
        if let reason {
            userInfo[FunctionsErrorDetailsKey] = ["reason": reason, "retryAfterMs": 1000]
        }
        return NSError(domain: FunctionsErrorDomain, code: code.rawValue, userInfo: userInfo)
    }

    // MARK: - Specific meanings the server gives a stable code (or reason) for

    @Test(arguments: [Callable.sendFriendInvite, .redeemShareCode, .redeemDeviceTransferCode, .sendTripInvite])
    func rateLimitReasonIsTranslatedForEveryRateLimitedCallable(_ callable: Callable) {
        #expect(CallableServerErrorText.messageKey(
            code: .resourceExhausted, reason: "invite_rate_limited", callable: callable
        ) == "callable.error.rate_limited")
    }

    @Test func callableSpecificMeanings() {
        func key(_ code: FunctionsErrorCode, _ callable: Callable) -> String {
            CallableServerErrorText.messageKey(code: code, reason: nil, callable: callable)
        }
        // sendFriendInvite: the only reason-less resource-exhausted is the sender's friend cap.
        #expect(key(.resourceExhausted, .sendFriendInvite) == "callable.error.friend_cap")
        #expect(key(.notFound, .sendFriendInvite) == "User not found.")
        // Share codes: missing vs. expired / own code / revoked.
        #expect(key(.notFound, .redeemShareCode) == "callable.error.code_not_found")
        #expect(key(.invalidArgument, .redeemShareCode) == "callable.error.code_unusable")
        // Device transfer, redeem side.
        #expect(key(.notFound, .redeemDeviceTransferCode) == "callable.error.transfer_code_unavailable")
        #expect(key(.invalidArgument, .redeemDeviceTransferCode) == "callable.error.transfer_code_unavailable")
        // Only the signing probe's reason means "nothing was changed"; any other internal on
        // this callable can come after the code was spent, so it gets the generic message.
        #expect(CallableServerErrorText.messageKey(
            code: .internal, reason: "transfer_signing_failed", callable: .redeemDeviceTransferCode
        ) == "callable.error.transfer_failed")
        #expect(key(.internal, .redeemDeviceTransferCode) == "The server encountered an error. Try again in a moment.")
        // Trip invites: the sender cannot add this player (non-disclosing for a child target).
        #expect(key(.permissionDenied, .sendTripInvite) == "callable.error.trip_invite_not_possible")
        #expect(key(.failedPrecondition, .sendTripInvite) == "callable.error.trip_invite_not_possible")
        // Stale invite / friendship: gone or already handled.
        for callable in [Callable.respondToTripInvite, .cancelTripInvite, .respondToFamilyInviteUserStep] {
            #expect(key(.notFound, callable) == "callable.error.no_longer_available")
            #expect(key(.failedPrecondition, callable) == "callable.error.no_longer_available")
        }
        #expect(key(.notFound, .respondToFriendInvite) == "callable.error.no_longer_available")
        #expect(key(.notFound, .removeFriend) == "callable.error.no_longer_available")
    }

    @Test func codesWithoutASpecificMeaningFallToExistingGenericMessages() {
        func key(_ code: FunctionsErrorCode, _ callable: Callable) -> String {
            CallableServerErrorText.messageKey(code: code, reason: nil, callable: callable)
        }
        #expect(key(.invalidArgument, .createFamily) == "family.child.error.invalid")
        #expect(key(.invalidArgument, .createShareCode) == "family.child.error.invalid")
        #expect(key(.unavailable, .sendTripInvite) == "The server is temporarily unavailable. Try again shortly.")
        #expect(key(.deadlineExceeded, .createFamily) == "The server is temporarily unavailable. Try again shortly.")
        #expect(key(.permissionDenied, .respondToTripInvite) == "callable.error.permission_denied")
        #expect(key(.unauthenticated, .cancelTripInvite) == "The server rejected this request. Sign in and try again.")
        #expect(key(.resourceExhausted, .createShareCode) == "The server encountered an error. Try again in a moment.")
        #expect(key(.unknown, .removeFriend) == "The server encountered an error. Try again in a moment.")
        #expect(key(.internal, .sendTripInvite) == "The server encountered an error. Try again in a moment.")
    }

    // MARK: - Every message the mapping can produce is translated

    @Test func everyMappedMessageExistsInAllThreeLanguages() throws {
        var keys = Set<String>()
        for callable in Callable.allCases {
            for raw in 0...16 {
                guard let code = FunctionsErrorCode(rawValue: raw), code != .OK else { continue }
                keys.insert(CallableServerErrorText.messageKey(code: code, reason: nil, callable: callable))
                keys.insert(CallableServerErrorText.messageKey(
                    code: code, reason: CallableServerErrorText.rateLimitedReason, callable: callable
                ))
            }
        }
        for key in keys {
            for language in ConsentTextBundles.languages {
                let value = try ConsentTextBundles.value(for: key, language: language)
                #expect(!value.isEmpty, "\(language) \(key)")
            }
        }
    }

    // MARK: - The error the screen receives

    @Test func translatesTheMessageAndKeepsCodeAndDetails() {
        let original = Self.serverError(
            .resourceExhausted,
            message: "Too many invites sent recently. Please try again later.",
            reason: "invite_rate_limited"
        )
        let mapped = CallableServerErrorText.localized(original, callable: .redeemShareCode) as NSError
        #expect(mapped.localizedDescription == "callable.error.rate_limited".localized)
        #expect(mapped.domain == FunctionsErrorDomain)
        #expect(mapped.code == FunctionsErrorCode.resourceExhausted.rawValue)
        let details = mapped.userInfo[FunctionsErrorDetailsKey] as? [String: Any]
        #expect(details?["reason"] as? String == "invite_rate_limited")
        // Kept (never shown) so FriendsFamilyInviteAnalytics still classifies the failure.
        #expect(mapped.userInfo[CallableServerErrorText.serverMessageUserInfoKey] as? String
            == "Too many invites sent recently. Please try again later.")
    }

    @Test func englishServerTextNeverDecidesTheMessage() {
        let expired = Self.serverError(.invalidArgument, message: "Code expired")
        let ownCode = Self.serverError(.invalidArgument, message: "Cannot use your own code")
        let a = CallableServerErrorText.localized(expired, callable: .redeemShareCode) as NSError
        let b = CallableServerErrorText.localized(ownCode, callable: .redeemShareCode) as NSError
        #expect(a.localizedDescription == b.localizedDescription)
        #expect(a.localizedDescription != "Code expired")
    }

    @Test func childRestrictionRejectionKeepsTheChildCopy() {
        let child = Self.serverError(.failedPrecondition, message: "child", reason: "child_account")
        let mapped = CallableServerErrorText.localized(child, callable: .respondToTripInvite) as NSError
        #expect(mapped.localizedDescription == FriendsFamilyCallableErrors.childRestrictionMessage)
    }

    @Test func aChildSessionIsNeverToldToSignIn() {
        let rejected = Self.serverError(.unauthenticated, message: "The function must be called while authenticated.")
        let invite = CallableServerErrorText.localized(
            rejected, callable: .respondToFamilyInviteUserStep, isChildSession: true
        ) as NSError
        #expect(invite.localizedDescription == FriendsFamilyCallableErrors.childSetupIncompleteMessage)
        let trip = CallableServerErrorText.localized(
            rejected, callable: .respondToTripInvite, isChildSession: true
        ) as NSError
        #expect(trip.localizedDescription == CallableServerErrorText.genericServerErrorKey.localized)
        let adult = CallableServerErrorText.localized(rejected, callable: .respondToTripInvite) as NSError
        #expect(adult.localizedDescription == "The server rejected this request. Sign in and try again.".localized)
    }

    @Test func analyticsCarryTheServersOwnMessageNotTheTranslation() {
        let original = Self.serverError(.failedPrecondition, message: "Invite has expired")
        let mapped = CallableServerErrorText.localized(original, callable: .respondToTripInvite)
        #expect((mapped as NSError).localizedDescription != "Invite has expired")
        #expect(CallableServerErrorText.analyticsDescription(of: mapped) == "Invite has expired")
        let other = NSError(domain: "ExampleDomain", code: 7, userInfo: [NSLocalizedDescriptionKey: "x"])
        #expect(CallableServerErrorText.analyticsDescription(of: other) == "x")
    }

    @Test func nonFunctionsErrorsPassThroughUnchanged() {
        let other = NSError(domain: "ExampleDomain", code: 7, userInfo: [NSLocalizedDescriptionKey: "x"])
        let mapped = CallableServerErrorText.localized(other, callable: .sendTripInvite) as NSError
        #expect(mapped === other)
    }

    // MARK: - The three repositories route their unlisted codes through the mapping

    @Test func friendshipRepositoryDefaultBranchIsTranslated() {
        let mapped = FriendshipRepository.userFacingCallableError(
            Self.serverError(.resourceExhausted, message: "Friend cap reached (100)"),
            callable: .sendFriendInvite
        ) as NSError
        #expect(mapped.localizedDescription == "callable.error.friend_cap".localized)
    }

    @Test func familyRepositoryDefaultBranchIsTranslated() {
        let mapped = FamilyRepository.userFacingCallableError(
            Self.serverError(.notFound, message: "Code not found"),
            callable: .redeemShareCode
        ) as NSError
        #expect(mapped.localizedDescription == "callable.error.code_not_found".localized)
    }

    @Test func tripInviteRepositoryErrorsAreTranslated() {
        let mapped = TripInviteRepository.userFacingCallableError(
            Self.serverError(.failedPrecondition, message: "Invite has expired"),
            callable: .respondToTripInvite
        ) as NSError
        #expect(mapped.localizedDescription == "callable.error.no_longer_available".localized)
    }

    // MARK: - 2026-12-03: the server's reason decides the sentence before the code does

    /// The reasons the server added on 2026-12-03 (`functions/src/callableRefusalReasons.ts`).
    static let newReasons = [
        "invite_not_pending", "already_in_family", "share_code_expired",
        "share_code_own", "invite_expired", "trip_family_only",
        // Owner 2026-12-03 ("Codes for them make sense."): four refusals when an invite is sent.
        "recipient_friend_cap_reached", "already_friends",
        "trip_invite_already_participant", "trip_invite_family_only",
        // SRS L127 (owner 2026-12-21): a family code under a user name another player holds.
        "user_name_taken",
        // SRS L125 v2 (owner 2026-12-22): the teen group's refusals.
        "adult_year_month_invalid", "teen_source_invalid", "age_group_invalid",
        "member_is_child", "member_not_teen", "teen_clear_reason_required",
        "teen_clear_evidence_required", "family_too_new_for_teen_clear",
        "member_not_child",
        // SRS L126 (owner 2026-12-23): the second Captain, and adults only for creating and
        // managing a family.
        "teen_cannot_create_family", "manager_not_adult", "captain_change_creator_only",
        "captain_target_is_child", "captain_target_is_teen", "captain_target_not_registered",
        "captain_limit_reached", "member_is_captain",
        // recordTripRecapShared (2026-12-29).
        "recap_trip_not_ended", "recap_not_trip_member",
    ]

    private static let allCodes: [FunctionsErrorCode] = (1...16).compactMap(FunctionsErrorCode.init(rawValue:))

    @Test func aReasonBeatsTheByCodeMappingOnRedeemShareCode() {
        let expired = CallableServerErrorText.messageKey(
            code: .invalidArgument, reason: "share_code_expired", callable: .redeemShareCode
        )
        let own = CallableServerErrorText.messageKey(
            code: .invalidArgument, reason: "share_code_own", callable: .redeemShareCode
        )
        let none = CallableServerErrorText.messageKey(
            code: .invalidArgument, reason: nil, callable: .redeemShareCode
        )
        #expect(expired == "callable.error.code_expired")
        #expect(own == "callable.error.code_own")
        #expect(none == "callable.error.code_unusable")
        #expect(Set([expired, own, none]).count == 3)
        #expect(expired.localized != own.localized)
    }

    @Test func aTakenUserNameAtFamilyCodeEntryGetsItsOwnSentence() {
        let key = CallableServerErrorText.messageKey(
            code: .failedPrecondition, reason: "user_name_taken", callable: .redeemShareCode
        )
        #expect(key == "callable.error.user_name_taken")
        #expect(key.localized != key)
        #expect(key.localized != "This username is already taken. Please choose another.".localized)
        // Not mistaken for a child restriction: a child sees the same sentence as an adult.
        let error = NSError(
            domain: FunctionsErrorDomain,
            code: FunctionsErrorCode.failedPrecondition.rawValue,
            userInfo: [FunctionsErrorDetailsKey: ["reason": "user_name_taken"]]
        )
        #expect(!ChildRestrictedModeService.isChildRestrictionRejection(error))
        for isChild in [false, true] {
            let shown = CallableServerErrorText.localized(error, callable: .redeemShareCode, isChildSession: isChild)
            #expect(shown.localizedDescription == key.localized)
        }
    }

    @Test func eachNewReasonGetsItsOwnSentenceOnTheCallableThatSendsIt() {
        func key(_ code: FunctionsErrorCode, _ reason: String, _ callable: Callable) -> String {
            CallableServerErrorText.messageKey(code: code, reason: reason, callable: callable)
        }
        for callable in [Callable.respondToFriendInvite, .respondToFamilyInviteUserStep,
                         .respondToTripInvite, .cancelTripInvite] {
            #expect(key(.failedPrecondition, "invite_not_pending", callable) == "callable.error.invite_not_pending")
        }
        #expect(key(.failedPrecondition, "already_in_family", .createFamily) == "callable.error.already_in_family")
        #expect(key(.failedPrecondition, "invite_expired", .respondToTripInvite) == "callable.error.invite_expired")
        #expect(key(.failedPrecondition, "trip_family_only", .respondToTripInvite)
            == "callable.error.trip_family_only_join")
    }

    // MARK: - 2026-12-03 (third build): four refusals when an invite is sent

    @Test func theFourSendReasonsGetTheirOwnSentences() {
        func key(_ code: FunctionsErrorCode, _ reason: String, _ callable: Callable) -> String {
            CallableServerErrorText.messageKey(code: code, reason: reason, callable: callable)
        }
        #expect(key(.failedPrecondition, "recipient_friend_cap_reached", .sendFriendInvite)
            == "callable.error.recipient_friend_cap")
        #expect(key(.alreadyExists, "already_friends", .sendFriendInvite)
            == "callable.error.already_friends")
        #expect(key(.failedPrecondition, "trip_invite_already_participant", .sendTripInvite)
            == "callable.error.already_on_trip")
        #expect(key(.failedPrecondition, "trip_invite_family_only", .sendTripInvite)
            == "callable.error.trip_family_only_invite")
        // The send-path family-only sentence is not the accept path's (written for the joiner).
        #expect("callable.error.trip_family_only_invite".localized
            != "callable.error.trip_family_only_join".localized)
        // The recipient's cap is not the sender's own cap.
        #expect("callable.error.recipient_friend_cap".localized != "callable.error.friend_cap".localized)
        // Without a reason (an older server) both send callables keep today's by-code sentence.
        #expect(CallableServerErrorText.messageKey(code: .failedPrecondition, reason: nil, callable: .sendTripInvite)
            == "callable.error.trip_invite_not_possible")
    }

    @Test func theFriendMapperShowsTheTwoSendFriendInviteSentences() {
        let cap = FriendshipRepository.userFacingCallableError(
            Self.serverError(.failedPrecondition, message: "Recipient has reached friend cap",
                             reason: "recipient_friend_cap_reached"),
            callable: .sendFriendInvite
        ) as NSError
        #expect(cap.localizedDescription == "callable.error.recipient_friend_cap".localized)
        #expect(cap.code == FunctionsErrorCode.failedPrecondition.rawValue)
        // Analytics keep the server's own message, so the failure is classified by it.
        #expect(CallableServerErrorText.analyticsDescription(of: cap) == "Recipient has reached friend cap")

        let friends = FriendshipRepository.userFacingCallableError(
            Self.serverError(.alreadyExists, message: "Friendship already exists", reason: "already_friends"),
            callable: .sendFriendInvite
        ) as NSError
        #expect(friends.localizedDescription == "callable.error.already_friends".localized)
        #expect(friends.code == FunctionsErrorCode.alreadyExists.rawValue)

        // The same two refusals from an older server (no reason) keep today's sentences.
        let oldCap = FriendshipRepository.userFacingCallableError(
            Self.serverError(.failedPrecondition, message: "Recipient has reached friend cap"),
            callable: .sendFriendInvite
        ) as NSError
        #expect(oldCap.localizedDescription == "Create an account to use Friends & Family features.".localized)
        let oldFriends = FriendshipRepository.userFacingCallableError(
            Self.serverError(.alreadyExists, message: "Friendship already exists"),
            callable: .sendFriendInvite
        ) as NSError
        #expect(oldFriends.localizedDescription == "A friend request already exists for this user.".localized)
    }

    @Test func theTripInviteMapperShowsTheTwoSendTripInviteSentences() {
        let aboard = TripInviteRepository.userFacingCallableError(
            Self.serverError(.failedPrecondition, message: "User is already a participant in this trip",
                             reason: "trip_invite_already_participant"),
            callable: .sendTripInvite
        ) as NSError
        #expect(aboard.localizedDescription == "callable.error.already_on_trip".localized)

        let familyOnly = TripInviteRepository.userFacingCallableError(
            Self.serverError(.failedPrecondition, message: "Trips that include a child are limited to that child's family",
                             reason: "trip_invite_family_only"),
            callable: .sendTripInvite
        ) as NSError
        #expect(familyOnly.localizedDescription == "callable.error.trip_family_only_invite".localized)
        #expect(CallableServerErrorText.analyticsDescription(of: familyOnly)
            == "Trips that include a child are limited to that child's family")

        // A child target is refused with no reason (FR-24): still the non-disclosing sentence.
        let childTarget = TripInviteRepository.userFacingCallableError(
            Self.serverError(.permissionDenied, message: "User is not searchable by this method"),
            callable: .sendTripInvite
        ) as NSError
        #expect(childTarget.localizedDescription == "callable.error.trip_invite_not_possible".localized)
    }

    @Test func anUnknownReasonGivesExactlyTheReasonlessResultForEveryCodeAndCallable() {
        for callable in Callable.allCases {
            for code in Self.allCodes {
                let none = CallableServerErrorText.messageKey(code: code, reason: nil, callable: callable)
                for unknown in ["", "some_future_reason", "child_account", "INVITE_NOT_PENDING"] {
                    #expect(
                        CallableServerErrorText.messageKey(code: code, reason: unknown, callable: callable) == none,
                        "\(code.rawValue) \(callable) \(unknown)"
                    )
                }
            }
        }
    }

    @Test func theTwoOlderReasonsKeepTheirConditionOnTheCode() {
        // Before the table, `invite_rate_limited` counted only on resource-exhausted and
        // `transfer_signing_failed` only on internal from redeemDeviceTransferCode.
        for callable in Callable.allCases {
            for code in Self.allCodes {
                let none = CallableServerErrorText.messageKey(code: code, reason: nil, callable: callable)
                if code != .resourceExhausted {
                    #expect(CallableServerErrorText.messageKey(
                        code: code, reason: CallableServerErrorText.rateLimitedReason, callable: callable
                    ) == none)
                }
                if !(code == .internal && callable == .redeemDeviceTransferCode) {
                    #expect(CallableServerErrorText.messageKey(
                        code: code, reason: CallableServerErrorText.transferSigningFailedReason, callable: callable
                    ) == none)
                }
            }
        }
    }

    @Test func reasonlessPermissionDeniedOnRedeemShareCodeIsNotAboutCreatingACode() {
        #expect(CallableServerErrorText.messageKey(
            code: .permissionDenied, reason: nil, callable: .redeemShareCode
        ) == "callable.error.code_not_usable_here")
    }

    @Test func everyTableKeyExistsAndIsNonEmptyInAllThreeLanguages() throws {
        for key in CallableServerErrorText.reasonMessageKeys.values {
            for language in ConsentTextBundles.languages {
                let value = try ConsentTextBundles.value(for: key, language: language)
                #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(language) \(key)")
                #expect(value != key, "\(language) \(key) is untranslated")
            }
        }
        let codeNotUsableHere = "callable.error.code_not_usable_here"
        for language in ConsentTextBundles.languages {
            #expect(!(try ConsentTextBundles.value(for: codeNotUsableHere, language: language)).isEmpty)
        }
    }

    @Test func tableCoversExactlyTheAgreedReasons() {
        #expect(Set(CallableServerErrorText.reasonMessageKeys.keys)
            == Set(Self.newReasons).union(CallableServerErrorText.codeScopedReasons))
    }

    @Test func noTableSentenceTellsAnyoneToSignInOrCreateAnAccount() throws {
        let forbiddenKeys: Set<String> = [
            "You are not signed in. Sign in and try again.",
            "The server rejected this request. Sign in and try again.",
            "Create an account to use Friends & Family features.",
            "You must be signed in",
            "family.child.error.signed_out",
        ]
        let keys = Set(CallableServerErrorText.reasonMessageKeys.values).union(["callable.error.code_not_usable_here"])
        #expect(keys.isDisjoint(with: forbiddenKeys))
        for key in keys {
            let english = try ConsentTextBundles.value(for: key, language: "en").lowercased()
            for word in ["sign in", "sign up", "register", "account", "log in"] {
                #expect(!english.contains(word), "\(key): \(english)")
            }
        }
    }

    // MARK: - The friend and family mappers try the reason before their fixed sentences

    @Test func friendMapperUsesTheReasonSentenceWhenThereIsOne() {
        let withReason = FriendshipRepository.userFacingCallableError(
            Self.serverError(.failedPrecondition, message: "Invite already responded to", reason: "invite_not_pending"),
            callable: .respondToFriendInvite
        ) as NSError
        #expect(withReason.localizedDescription == "callable.error.invite_not_pending".localized)
        #expect(withReason.code == FunctionsErrorCode.failedPrecondition.rawValue)

        let noReason = FriendshipRepository.userFacingCallableError(
            Self.serverError(.failedPrecondition, message: "Invite already responded to"),
            callable: .respondToFriendInvite
        ) as NSError
        #expect(noReason.localizedDescription == "Create an account to use Friends & Family features.".localized)

        let unknownReason = FriendshipRepository.userFacingCallableError(
            Self.serverError(.failedPrecondition, message: "x", reason: "some_future_reason"),
            callable: .respondToFriendInvite
        ) as NSError
        #expect(unknownReason.localizedDescription == noReason.localizedDescription)

        let alreadyExists = FriendshipRepository.userFacingCallableError(
            Self.serverError(.alreadyExists, message: "Pending invite already exists"),
            callable: .sendFriendInvite
        ) as NSError
        #expect(alreadyExists.localizedDescription == "A friend request already exists for this user.".localized)

        let permission = FriendshipRepository.userFacingCallableError(
            Self.serverError(.permissionDenied, message: "User is not searchable by this method"),
            callable: .sendFriendInvite
        ) as NSError
        #expect(permission.localizedDescription == "You do not have permission to perform this friend action.".localized)
    }

    @Test func familyMapperUsesTheReasonSentenceWhenThereIsOne() {
        let session = ChildRestrictedModeService.shared.isChildAccountSession
        let reasonlessFailedPrecondition = session
            ? FriendsFamilyCallableErrors.childRestrictionMessage
            : "Create an account to use Friends & Family features.".localized

        let already = FamilyRepository.userFacingCallableError(
            Self.serverError(.failedPrecondition, message: "User already has an active family", reason: "already_in_family"),
            callable: .createFamily
        ) as NSError
        #expect(already.localizedDescription == "callable.error.already_in_family".localized)

        let familyInvite = FamilyRepository.userFacingCallableError(
            Self.serverError(.failedPrecondition, message: "Invite already responded to", reason: "invite_not_pending"),
            callable: .respondToFamilyInviteUserStep
        ) as NSError
        #expect(familyInvite.localizedDescription == "callable.error.invite_not_pending".localized)

        let expired = FamilyRepository.userFacingCallableError(
            Self.serverError(.invalidArgument, message: "Code expired", reason: "share_code_expired"),
            callable: .redeemShareCode
        ) as NSError
        let own = FamilyRepository.userFacingCallableError(
            Self.serverError(.invalidArgument, message: "Cannot use your own code", reason: "share_code_own"),
            callable: .redeemShareCode
        ) as NSError
        #expect(expired.localizedDescription == "callable.error.code_expired".localized)
        #expect(own.localizedDescription == "callable.error.code_own".localized)

        let noReason = FamilyRepository.userFacingCallableError(
            Self.serverError(.failedPrecondition, message: "User already has an active family"),
            callable: .createFamily
        ) as NSError
        #expect(noReason.localizedDescription == reasonlessFailedPrecondition)

        let unknownReason = FamilyRepository.userFacingCallableError(
            Self.serverError(.failedPrecondition, message: "x", reason: "some_future_reason"),
            callable: .createFamily
        ) as NSError
        #expect(unknownReason.localizedDescription == reasonlessFailedPrecondition)
    }

    @Test func familyMapperSpeaksOfCreatingAShareCodeOnlyOnCreateShareCode() {
        func text(_ code: FunctionsErrorCode, _ callable: Callable) -> String {
            (FamilyRepository.userFacingCallableError(
                Self.serverError(code, message: "x"), callable: callable
            ) as NSError).localizedDescription
        }
        #expect(text(.permissionDenied, .createShareCode)
            == "You do not have permission to create this share code.".localized)
        #expect(text(.internal, .createShareCode)
            == "The server encountered an error while creating the share code. Try again in a moment.".localized)

        #expect(text(.permissionDenied, .redeemShareCode) == "callable.error.code_not_usable_here".localized)
        #expect(text(.permissionDenied, .createFamily) == "callable.error.permission_denied".localized)
        #expect(text(.permissionDenied, .createDeviceTransferCode) == "callable.error.permission_denied".localized)
        for callable in [Callable.createFamily, .redeemShareCode, .createDeviceTransferCode,
                         .respondToFamilyInviteUserStep, .redeemDeviceTransferCode] {
            #expect(text(.internal, callable) == CallableServerErrorText.genericServerErrorKey.localized)
        }
    }

    @Test func aChildRestrictionRejectionStillGetsTheChildCopyFromTheFamilyMapper() {
        let child = FamilyRepository.userFacingCallableError(
            Self.serverError(.failedPrecondition, message: "child", reason: "child_account"),
            callable: .respondToFamilyInviteUserStep
        ) as NSError
        #expect(child.localizedDescription == FriendsFamilyCallableErrors.childRestrictionMessage)
    }
}
