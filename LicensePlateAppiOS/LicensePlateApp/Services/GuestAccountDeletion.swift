//
//  GuestAccountDeletion.swift
//  LicensePlateApp
//
//  In-app deletion for a guest (Apple: an automatically created guest account needs an
//  in-app delete). Owner, 2026-12-05: "Use the new code only on the backend. Frontend would
//  call different delete account if = guest." The SAME Delete Account screen is reused; it
//  gets a route. A registered account keeps the `deleteAccount` path unchanged. A guest with
//  a server account calls the NEW `deleteGuestAccount` callable
//  (functions/src/guestAccountDeletion.ts). A Local Account (no uid) wipes this phone only;
//  if it received its guest account while the screen was open, the server deletion runs too
//  (`AccountDeletionRoutePolicy.routeAtConfirmation`).
//  After either guest deletion the app stays a "Local Account" (the shared local clean-up
//  `FirebaseAuthService.finalizeDeletedAccountLocally()` creates a fresh local guest).
//

import Foundation
import FirebaseAuth
import FirebaseFunctions

// MARK: - Route

/// Which deletion the Delete Account screen runs for the session it was opened for.
enum AccountDeletionRoute: String, Equatable, CaseIterable, Sendable {
    /// Email/Apple/Google account: the existing `deleteAccount` path, unchanged.
    case registered
    /// Anonymous guest with a live anonymous Firebase session: `deleteGuestAccount`.
    case serverGuest
    /// Local Account (no uid): wipe this phone only, no server call.
    case localGuest
    /// A guest state with no live anonymous session to authenticate the call.
    case unavailable
    /// Children, a signed-out registered account, a detached session.
    case notAllowed
}

enum AccountDeletionRoutePolicy {
    /// `AccountState` alone cannot pick the callable: `.firebaseAnonymous` also covers the
    /// FR-84 custom-token (transferred child) session. The Authentication Status state decides
    /// children first, and the live check below is `isAnonymous`, which a custom-token session
    /// never is — so a custom-token session never gets the guest route.
    static func route(
        for state: AuthenticationStatusState,
        hasLiveAnonymousAuthSession: Bool
    ) -> AccountDeletionRoute {
        switch state {
        case .registeredAdult:
            return .registered
        case .anonymousAdult, .unresolvedRestoredSession:
            return hasLiveAnonymousAuthSession ? .serverGuest : .unavailable
        case .localAdultGuest:
            return .localGuest
        case .signedOutRegisteredAdult, .detachedAdultSession,
             .localUnconsentedChild, .transientDeclaredChild, .consentedChild, .postRevocationChild:
            return .notAllowed
        }
    }

    /// Only these two states consult the live Auth session; every other state's route is
    /// fixed, so the readout is never read for them.
    static func needsLiveSessionCheck(_ state: AuthenticationStatusState) -> Bool {
        state == .anonymousAdult || state == .unresolvedRestoredSession
    }

    /// The route at the moment the player confirms (owner 2026-12-05, on a Local Account:
    /// "it should attemt to delete atleast right?"). The screen's route was decided when it
    /// opened. Since then the phone may have come online and received its guest account
    /// (a Local Account with an adult answer gets one as soon as it can), or the session may
    /// have ended. So the live session is read again: whenever the phone holds a live guest
    /// session, the server deletion runs; a wipe of this phone alone would sign that session
    /// out and leave its account on our servers.
    static func routeAtConfirmation(
        openedAs route: AccountDeletionRoute,
        hasLiveAnonymousAuthSession: Bool
    ) -> AccountDeletionRoute {
        switch route {
        case .registered, .notAllowed:
            return route
        case .serverGuest, .unavailable:
            return hasLiveAnonymousAuthSession ? .serverGuest : .unavailable
        case .localGuest:
            return hasLiveAnonymousAuthSession ? .serverGuest : .localGuest
        }
    }

    /// The guest routes read the live session again at confirmation; the others never do.
    static func readsLiveSessionAtConfirmation(_ route: AccountDeletionRoute) -> Bool {
        route == .serverGuest || route == .unavailable || route == .localGuest
    }
}

// MARK: - Errors

/// One translated sentence per case (owner's rule: keep the detail of each error). The raw
/// server message is never shown on the guest route.
enum GuestAccountDeletionError: LocalizedError, Equatable, CaseIterable, Sendable {
    case offline
    /// Server reason `guest_deletion_confirmation_required`.
    case confirmationRequired
    /// Server reason `guest_deletion_registered_account`.
    case registeredAccount
    /// The shared FR-24 refusal (failed-precondition, no reason) and the route `.notAllowed`.
    case notAllowed
    /// The route `.unavailable` (no live guest session).
    case unavailable
    /// Local Account route only: the on-device clean-up threw. There the clean-up IS the
    /// whole deletion, so it must not be reported as done.
    case localCleanUpFailed
    /// Everything else: notFound (function not deployed), internal, unauthenticated, ….
    case serverError

    var messageKey: String {
        switch self {
        case .offline:
            return "You are currently offline. Please check your connection and try again."
        case .confirmationRequired:
            return "Please confirm the deletion, then try again."
        case .registeredAccount:
            return "This account is no longer a guest account. Close this screen, then open Delete Account on the Profile screen again."
        case .notAllowed:
            return "This account can't be deleted on this screen."
        case .unavailable:
            return "This account can't be deleted right now. Please try again later."
        case .localCleanUpFailed:
            return "Your account couldn't be deleted from this device. Please try again."
        case .serverError:
            return CallableServerErrorText.genericServerErrorKey
        }
    }

    var errorDescription: String? { messageKey.localized }

    /// Fixed analytics label; never a server message.
    var analyticsName: String {
        switch self {
        case .offline: return "offline"
        case .confirmationRequired: return "confirmation_required"
        case .registeredAccount: return "registered_account"
        case .notAllowed: return "not_allowed"
        case .unavailable: return "unavailable"
        case .localCleanUpFailed: return "local_finalize_failed"
        case .serverError: return "server_error"
        }
    }
}

// MARK: - Pure policy (unit-tested; no Firebase calls)

enum GuestAccountDeletionPolicy {
    /// Mirrors `GUEST_DELETION_REASONS` in functions/src/guestAccountDeletionCore.ts
    /// (`GuestAccountDeletionReasonParityTests` reads that file and compares).
    static let reasonErrors: [String: GuestAccountDeletionError] = [
        "guest_deletion_confirmation_required": .confirmationRequired,
        "guest_deletion_registered_account": .registeredAccount,
    ]

    static func classify(domain: String, code: Int, reason: String?) -> GuestAccountDeletionError {
        guard domain == FunctionsErrorDomain, let functionsCode = FunctionsErrorCode(rawValue: code) else {
            return .serverError
        }
        switch functionsCode {
        case .unavailable:
            return .offline
        case .failedPrecondition:
            guard let reason else {
                // The shared FR-24 refusal (`REGISTERED_ACCOUNT_REQUIRED_MESSAGE`, no details):
                // a child, or a custom-token session.
                return .notAllowed
            }
            return reasonErrors[reason] ?? .serverError
        default:
            return .serverError
        }
    }

    /// READ (firebase-ios-sdk 12.14.0, `Functions.processedError`): a non-streaming call that
    /// never leaves the phone fails with the raw `NSURLErrorDomain` error, not
    /// `FunctionsErrorCode.unavailable`. Both mean "offline" here.
    static func classify(_ error: Error) -> GuestAccountDeletionError {
        if let known = error as? GuestAccountDeletionError { return known }
        let ns = error as NSError
        if isDeviceOffline(ns) { return .offline }
        let details = ns.userInfo[FunctionsErrorDetailsKey] as? [String: Any]
        return classify(domain: ns.domain, code: ns.code, reason: details?["reason"] as? String)
    }

    private static let offlineURLCodes = [NSURLErrorNotConnectedToInternet, NSURLErrorDataNotAllowed]

    private static func isDeviceOffline(_ ns: NSError) -> Bool {
        if ns.domain == NSURLErrorDomain, offlineURLCodes.contains(ns.code) { return true }
        guard let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError else { return false }
        return underlying.domain == NSURLErrorDomain && offlineURLCodes.contains(underlying.code)
    }
}

// MARK: - Service

extension AccountDeletionService {
    /// A live anonymous Firebase session that can authenticate `deleteGuestAccount`. A
    /// custom-token (transferred child) session is not anonymous, so it is never true for it.
    var hasLiveAnonymousAuthSession: Bool {
        guard let user = Auth.auth().currentUser else { return false }
        return user.isAnonymous && user.providerData.isEmpty
    }

    /// Calls `deleteGuestAccount` with `confirmed: true`; `clientMetadata` rides as a sibling
    /// field (client-metadata-cloud-calls rule). Throws `GuestAccountDeletionError`.
    func deleteGuestAccountOnServer() async throws {
        do {
            let fn = Functions.functions().httpsCallable("deleteGuestAccount")
            _ = try await fn.call((["confirmed": true] as [String: Any]).addingClientMetadata())
        } catch {
            throw GuestAccountDeletionPolicy.classify(error)
        }
    }
}
