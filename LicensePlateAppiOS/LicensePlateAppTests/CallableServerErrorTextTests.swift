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
}
