//
//  AccountDeletionViewModel.swift
//  LicensePlateApp
//
//  UI state for the in-app account deletion flow (Guideline 5.1.1(v)).
//  Server deletion runs through AccountDeletionService; local teardown through
//  FirebaseAuthService.finalizeDeletedAccountLocally(). Views render phases only.
//

import Foundation
import Combine
import UIKit

@MainActor
final class AccountDeletionViewModel: ObservableObject {

    enum Phase: Equatable {
        case idle
        case deleting
        /// Firebase needs a fresh sign-in before the destructive call succeeds.
        case reauthRequired
        case reauthenticating
        case completed
    }

    @Published private(set) var phase: Phase = .idle
    @Published var hasAcknowledgedConsequences = false
    @Published var errorMessage: String?

    private let authService: FirebaseAuthService
    private let deletionService: AccountDeletionService
    private let analytics: AnalyticsLogging

    /// Which deletion this screen runs (guest delete, owner 2026-12-05). Decided here, not in
    /// the View: `.registered` keeps the `deleteAccount` path below unchanged.
    let route: AccountDeletionRoute
    /// Read again when the player confirms; see `AccountDeletionRoutePolicy.routeAtConfirmation`.
    private let hasLiveAnonymousAuthSession: @MainActor () -> Bool
    private let guestServerDeletion: @MainActor () async throws -> Void
    private let localFinalize: @MainActor () async throws -> Void
    /// The running guest deletion, so a test can await it. Nil on the registered route.
    private(set) var guestDeletionTask: Task<Void, Never>?

    /// The default arguments keep every existing call site on the registered route.
    init(
        authService: FirebaseAuthService,
        deletionService: AccountDeletionService = .shared,
        analytics: AnalyticsLogging = AnalyticsService.shared,
        accountStatus: AuthenticationStatusState = .registeredAdult,
        hasLiveAnonymousAuthSession: (@MainActor () -> Bool)? = nil,
        guestServerDeletion: (@MainActor () async throws -> Void)? = nil,
        localFinalize: (@MainActor () async throws -> Void)? = nil
    ) {
        self.authService = authService
        self.deletionService = deletionService
        self.analytics = analytics
        let liveSession = hasLiveAnonymousAuthSession ?? { deletionService.hasLiveAnonymousAuthSession }
        self.hasLiveAnonymousAuthSession = liveSession
        self.route = AccountDeletionRoutePolicy.route(
            for: accountStatus,
            hasLiveAnonymousAuthSession: AccountDeletionRoutePolicy.needsLiveSessionCheck(accountStatus)
                ? liveSession()
                : false
        )
        self.guestServerDeletion = guestServerDeletion ?? { try await deletionService.deleteGuestAccountOnServer() }
        self.localFinalize = localFinalize ?? { try await authService.finalizeDeletedAccountLocally() }
    }

    var isBusy: Bool {
        phase == .deleting || phase == .reauthenticating
    }

    /// Re-auth options matching the account's linked platforms.
    var reauthMethods: [AccountDeletionPolicy.ReauthMethod] {
        AccountDeletionPolicy.reauthMethods(forProviderIDs: authService.linkedAuthProviderIDs)
    }

    func onAppear() {
        analytics.log(.screenView(screenName: "delete_account", screenClass: "DeleteAccountView"))
    }

    /// Called after the user passed the acknowledgement toggle and the final
    /// destructive confirmation alert.
    func deleteAccountConfirmed() {
        guard !isBusy, phase != .completed else { return }
        if route != .registered {
            confirmGuestDeletion()
            return
        }
        analytics.log(.accountDeletionRequested)
        Task { await performDeletion() }
    }

    // MARK: - Re-authentication

    func reauthenticateWithApple() {
        performReauthentication { [authService] in
            try await authService.reauthenticateWithApple()
        }
    }

    func reauthenticateWithGoogle(presentingViewController: UIViewController) {
        performReauthentication { [authService] in
            try await authService.reauthenticateWithGoogle(presentingViewController: presentingViewController)
        }
    }

    func reauthenticate(email: String, password: String) {
        performReauthentication { [authService] in
            try await authService.reauthenticate(email: email, password: password)
        }
    }

    private func performReauthentication(_ operation: @escaping () async throws -> Void) {
        guard phase == .reauthRequired else { return }
        phase = .reauthenticating
        errorMessage = nil
        Task {
            do {
                try await operation()
                // auth_time is fresh again — retry the deletion the user already confirmed.
                await performDeletion()
            } catch {
                phase = .reauthRequired
                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Deletion

    private func performDeletion() async {
        phase = .deleting
        errorMessage = nil

        do {
            try await deletionService.deleteAccountOnServer()
        } catch let error as AccountDeletionError {
            switch error {
            case .recentLoginRequired:
                analytics.log(.accountDeletionReauthRequired)
                phase = .reauthRequired
            case .offline:
                analytics.log(.accountDeletionFailed(error: "offline"))
                phase = .idle
                errorMessage = error.localizedDescription
            case .serverError:
                analytics.log(.accountDeletionFailed(error: "server_error"))
                phase = .idle
                errorMessage = error.localizedDescription
            }
            return
        } catch {
            analytics.log(.accountDeletionFailed(error: "unknown"))
            phase = .idle
            errorMessage = error.localizedDescription
            return
        }

        // Server-side deletion succeeded — never fall back to a retry state here,
        // and never write to Firestore as the deleted user during teardown.
        do {
            try await authService.finalizeDeletedAccountLocally()
        } catch {
            analytics.log(.accountDeletionFailed(error: "local_finalize_failed"))
        }
        analytics.log(.accountDeletionCompleted)
        phase = .completed
    }

    // MARK: - Guest deletion

    private func confirmGuestDeletion() {
        analytics.log(.guestAccountDeletionRequested)
        // The route the screen opened with, checked again against the session the phone
        // holds NOW: a live guest session always gets the server deletion.
        let routeNow = AccountDeletionRoutePolicy.readsLiveSessionAtConfirmation(route)
            ? AccountDeletionRoutePolicy.routeAtConfirmation(
                openedAs: route,
                hasLiveAnonymousAuthSession: hasLiveAnonymousAuthSession()
            )
            : route
        switch routeNow {
        case .serverGuest, .localGuest:
            // Set before the Task starts: Cancel and swipe-down lock at once, and a second
            // tap meets the `isBusy` guard.
            phase = .deleting
            errorMessage = nil
            let localOnly = routeNow == .localGuest
            guestDeletionTask = Task { await performGuestDeletion(localOnly: localOnly) }
        case .unavailable:
            failGuestDeletion(.unavailable)
        case .notAllowed:
            failGuestDeletion(.notAllowed)
        case .registered:
            return
        }
    }

    private func performGuestDeletion(localOnly: Bool) async {
        if !localOnly {
            do {
                try await guestServerDeletion()
            } catch {
                failGuestDeletion(GuestAccountDeletionPolicy.classify(error))
                return
            }
        }

        // Server guest: the server said success, so a failed local clean-up still finishes.
        // Local guest: no server account exists and the clean-up IS the deletion, so a throw
        // is reported as a failure, never as "deleted".
        do {
            try await localFinalize()
        } catch {
            if localOnly {
                failGuestDeletion(.localCleanUpFailed)
                return
            }
            analytics.log(.guestAccountDeletionFailed(error: "local_finalize_failed"))
        }
        analytics.log(.guestAccountDeletionCompleted(localOnly: localOnly))
        phase = .completed
    }

    private func failGuestDeletion(_ error: GuestAccountDeletionError) {
        analytics.log(.guestAccountDeletionFailed(error: error.analyticsName))
        phase = .idle
        errorMessage = error.localizedDescription
    }
}
