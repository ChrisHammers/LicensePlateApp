//
//  DeviceTransferViewModels.swift
//  LicensePlateApp
//
//  COPPA v3 FR-84 (F-41) — parent-initiated device transfer for a consented child.
//
//  Two view models, one per side of the same code, kept in one file because neither is
//  meaningful without the other and a reader debugging a transfer needs both in front of them.
//
//  ANALYTICS, FR-21. `IssueDeviceTransferCodeViewModel` runs on the GUARDIAN's own instance
//  and logs a typed event; `AdoptDeviceTransferViewModel` runs on the device becoming the
//  child's and logs NOTHING — no success event, no failure event, no error string. An event
//  that can only fire from a child session is the exact shape FR-21 forbids, and a failure
//  event would be the most tempting one to add. The `.adult` sheet context (a registered
//  adult's device, 2026-09-10) shares the rule: same surface, and on success the session is
//  the child's.
//

import Combine
import Foundation
import os
import SwiftUI
import UIKit

// MARK: - Temporary diagnostics (device transfer, owner device test 2026-09-10)

/// DEBUG-only trace of a transfer: the guardian's mint, the adopting device's redeem →
/// custom-token sign-in → local row → hydrate, and every identity bootstrap that runs
/// meanwhile. `[Transfer]` in the Xcode console; `subsystem com.HammersTech.LicensePlateApp /
/// category Transfer` in Console.app. Remove once the transfer flow is owner-passed.
enum DeviceTransferDiagnostics {
    #if DEBUG
    private static let logger = Logger(subsystem: "com.HammersTech.LicensePlateApp", category: "Transfer")
    #endif

    static func log(_ message: @autoclosure () -> String) {
        #if DEBUG
        let text = message()
        logger.notice("\(text, privacy: .public)")
        print("[Transfer] \(text)")
        #endif
    }
}

// MARK: - Live-code memory (guardian side)

/// The guardian's live code for a child, remembered for the life of the process so the sheet
/// shows the SAME code when it is reopened. Owner device test 2026-09-10: the code vanished on
/// a screen refresh, the guardian minted again, and the two codes confused the redemption.
/// Server truth still wins — a superseded, spent or expired code is refused there — this only
/// stops the app from forgetting a code that is still good.
@MainActor
enum DeviceTransferLiveCodeCache {
    struct Entry: Equatable {
        let code: String
        let expiresAt: Date
    }

    private static var entries: [String: Entry] = [:]

    static func remember(code: String, expiresAt: Date, forChild childUserId: String) {
        entries[childUserId] = Entry(code: code, expiresAt: expiresAt)
    }

    /// The remembered code while it is still live; an expired one is forgotten on read.
    static func liveEntry(forChild childUserId: String, now: Date = .now) -> Entry? {
        guard let entry = entries[childUserId] else { return nil }
        guard entry.expiresAt > now else {
            entries[childUserId] = nil
            return nil
        }
        return entry
    }

    static func forget(child childUserId: String) {
        entries[childUserId] = nil
    }

    static func forgetAll() {
        entries.removeAll()
    }
}

// MARK: - Guardian side

@MainActor
final class IssueDeviceTransferCodeViewModel: ObservableObject {
    @Published private(set) var code: String?
    @Published private(set) var expiresAt: Date?
    @Published private(set) var isGenerating = false
    @Published var errorMessage: String?
    @Published var showError = false
    /// Drives the countdown label; refreshed by the sheet's one-second timer.
    @Published private(set) var now: Date = .now

    let childUserId: String
    let childDisplayName: String
    private let familyId: String
    private let familyRepository: FamilyRepository

    init(
        childUserId: String,
        childDisplayName: String,
        familyId: String,
        familyRepository: FamilyRepository = .shared
    ) {
        self.childUserId = childUserId
        self.childDisplayName = childDisplayName
        self.familyId = familyId
        self.familyRepository = familyRepository
        // Reopening the sheet shows the code that is still good rather than minting another.
        if let live = DeviceTransferLiveCodeCache.liveEntry(forChild: childUserId) {
            code = live.code
            expiresAt = live.expiresAt
        }
    }

    /// Seconds left, floored at zero. `nil` until a code exists.
    var secondsRemaining: Int? {
        guard let expiresAt else { return nil }
        return max(0, Int(expiresAt.timeIntervalSince(now).rounded(.down)))
    }

    var isExpired: Bool {
        guard let secondsRemaining else { return false }
        return secondsRemaining == 0
    }

    var formattedTimeRemaining: String? {
        guard let secondsRemaining else { return nil }
        let minutes = secondsRemaining / 60
        let seconds = secondsRemaining % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    func tickClock() {
        now = .now
    }

    /// Owned here rather than in the view, matching `CreateFamilyShareCodeViewModel.copyCode`
    /// — writing to the pasteboard is a side effect, and views render (CLAUDE.md).
    func copyCode() {
        guard let code else { return }
        UIPasteboard.general.string = code
    }

    func generateCode() {
        guard !isGenerating else { return }
        isGenerating = true
        Task {
            defer { isGenerating = false }
            do {
                let result = try await familyRepository.createDeviceTransferCode(
                    childUserId: childUserId,
                    familyId: familyId
                )
                code = result.code
                expiresAt = result.expiresAt
                now = .now
                DeviceTransferLiveCodeCache.remember(
                    code: result.code,
                    expiresAt: result.expiresAt,
                    forChild: childUserId
                )
                DeviceTransferDiagnostics.log(
                    "mint: child=\(childUserId.prefix(8)) code=\(result.code) expires=\(result.expiresAt)"
                )
                // Guardian's own instance — see the FR-21 note in the file header.
                AnalyticsService.shared.log(.deviceTransferCodeIssued)
            } catch {
                DeviceTransferDiagnostics.log("mint: FAILED — \(error)")
                errorMessage = error.localizedDescription
                showError = true
            }
        }
    }
}

// MARK: - Child side (new device — the child's own, or a registered adult's `.adult` sheet)

@MainActor
final class AdoptDeviceTransferViewModel: ObservableObject {
    @Published var enteredCode: String = ""
    @Published private(set) var isRedeeming = false
    @Published private(set) var didAdopt = false
    @Published var errorMessage: String?
    @Published var showError = false
    /// §3.1.1 item 26: the shared unsynced-play warning (`unsyncedPlayWarning`).
    @Published var isUnsyncedWarningPresented = false

    private weak var authService: FirebaseAuthService?
    /// §3.1.1 item 26 — true only for the `.adult` sheet. A registered adult's queued play is
    /// left behind by the move and can never upload under the child's auth, so they are warned
    /// first (owner ruling 2026-10-06 — warn and allow, never block). A child's or guest's
    /// device moves its local play onto the child's uid, so the child side never asks.
    var guardsUnsyncedPlay = false
    private let unsyncedPlayQueue: UnsyncedPlayQueueAccess

    init(unsyncedPlayQueue: UnsyncedPlayQueueAccess? = nil) {
        self.unsyncedPlayQueue = unsyncedPlayQueue ?? .live
    }

    func configure(authService: FirebaseAuthService, guardsUnsyncedPlay: Bool = false) {
        self.authService = authService
        self.guardsUnsyncedPlay = guardsUnsyncedPlay
    }

    var canSubmit: Bool {
        !enteredCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isRedeeming
    }

    /// Normalizes to the uppercase alphabet the server generates, so a child typing lowercase
    /// is not told their correct code is wrong.
    func normalizeEnteredCode() {
        let uppercased = enteredCode.uppercased()
        if uppercased != enteredCode {
            enteredCode = uppercased
        }
    }

    /// The submit tap. Reads the queue NOW. No analytics on any branch (FR-21, file header).
    func adopt() {
        guard canSubmit else { return }
        if guardsUnsyncedPlay {
            let decision = UnsyncedPlayGuard.decision(reading: unsyncedPlayQueue.nonTerminalGameplaySessionIds)
            DeviceTransferDiagnostics.log("adopt: unsynced-guard decision=\(decision)")
            if decision != .proceed {
                isUnsyncedWarningPresented = true
                return
            }
        }
        redeem()
    }

    /// "Sign out anyway": the adult accepted losing the unsynced play.
    func adoptAnyway() {
        isUnsyncedWarningPresented = false
        redeem()
    }

    /// "Wait for sync": stay signed in, keep the sheet and the code, retry the queue now.
    func waitForSync() async {
        isUnsyncedWarningPresented = false
        await unsyncedPlayQueue.syncNow()
    }

    private func redeem() {
        guard let authService, canSubmit else { return }
        let code = enteredCode.trimmingCharacters(in: .whitespacesAndNewlines)
        isRedeeming = true
        Task {
            defer { isRedeeming = false }
            do {
                _ = try await authService.adoptTransferredChildIdentity(code: code)
                didAdopt = true
            } catch {
                // Surfaced, never logged (FR-21). The server's own wording is already the
                // single indistinguishable refusal — it deliberately does not say WHY, so
                // there is nothing here worth translating into a more specific message.
                errorMessage = error.localizedDescription
                showError = true
            }
        }
    }
}
