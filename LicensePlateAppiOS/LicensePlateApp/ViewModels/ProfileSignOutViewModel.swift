//
//  ProfileSignOutViewModel.swift
//  LicensePlateApp
//
//  §3.1.1 item 26: owns the Profile's Sign Out. The hard sign-out purges the upload queue and
//  the XP ledger, so it first asks `UnsyncedPlayGuard`: with play still waiting to upload the
//  player is warned (owner ruling 2026-10-06 — warn and allow, never block); with a clean
//  queue it signs out at once, as before.
//
//  The button only renders for a registered adult (`showsRegisteredAccountControls`), so the
//  typed choice event never fires from a child session (FR-21).
//

import Foundation
import Combine

@MainActor
final class ProfileSignOutViewModel: ObservableObject {

    static let analyticsSurface = "profile_sign_out"

    @Published var isUnsyncedWarningPresented = false
    @Published private(set) var isSigningOut = false
    @Published var errorMessage: String?

    private let signOut: @MainActor () async throws -> Void
    private let queue: UnsyncedPlayQueueAccess
    private let analytics: AnalyticsLogging

    /// `nil` defaults resolve in the body, on the main actor, rather than in a nonisolated
    /// default-argument context.
    init(
        signOut: @escaping @MainActor () async throws -> Void,
        queue: UnsyncedPlayQueueAccess? = nil,
        analytics: AnalyticsLogging? = nil
    ) {
        self.signOut = signOut
        self.queue = queue ?? .live
        self.analytics = analytics ?? AnalyticsService.shared
    }

    convenience init(authService: FirebaseAuthService) {
        self.init(signOut: { try await authService.hardSignOutAndResetToGuest() })
    }

    /// The Sign Out tap. Reads the queue NOW, not when the screen loaded.
    func requestSignOut() async {
        guard !isSigningOut else { return }
        let decision = UnsyncedPlayGuard.decision(reading: queue.nonTerminalGameplaySessionIds)
        GameplaySyncDiagnostics.log("unsynced-guard surface=\(Self.analyticsSurface) decision=\(decision)")
        switch decision {
        case .proceed:
            await performSignOut()
        case .confirm:
            isUnsyncedWarningPresented = true
        }
    }

    /// "Wait for sync": stay signed in and retry the queue now.
    func waitForSync() async {
        isUnsyncedWarningPresented = false
        analytics.log(.unsyncedPlayWarningChoice(surface: Self.analyticsSurface, choice: UnsyncedPlayGuard.Choice.waitForSync.rawValue))
        await queue.syncNow()
    }

    /// "Sign out anyway": the player accepted the loss.
    func signOutAnyway() async {
        isUnsyncedWarningPresented = false
        analytics.log(.unsyncedPlayWarningChoice(surface: Self.analyticsSurface, choice: UnsyncedPlayGuard.Choice.signOutAnyway.rawValue))
        await performSignOut()
    }

    private func performSignOut() async {
        guard !isSigningOut else { return }
        isSigningOut = true
        defer { isSigningOut = false }
        do {
            try await signOut()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
