//
//  XpProgressViewModel.swift
//  LicensePlateApp
//
//  Profile: server progression XP + open provisional ledger (settlement-aware).
//

import Foundation
import Combine

@MainActor
final class XpProgressViewModel: ObservableObject {
    @Published private(set) var serverFinalXp: Int?
    @Published private(set) var verifiedServerXp: Int?
    @Published private(set) var isXpGrantLedgerVerified: Bool = false
    @Published private(set) var ledgerProvisionalPending: Int = 0
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var lastError: String?

    /// Set by `refresh()` from the same resolve as `ledgerProvisionalPending`, so view bodies read
    /// it without a ledger fetch and the headline always agrees with its sub-lines (§3.1.1 item 29c).
    @Published private(set) var displayedTotalXp: Int = 0

    /// The license card's STATES & PROVINCES: different regions ever found (`LifetimeFoundRegions`),
    /// from the same ledger rows and server snapshot as `displayedTotalXp`, so it moves with the XP.
    @Published private(set) var foundRegionCount: Int = 0

    /// The uid whose server XP `displayedTotalXp` already includes; nil until the server answered
    /// (a cached or missing document alone does not count). Set in the same `refresh()`.
    @Published private(set) var serverConfirmedUserId: String?

    var isUsingLocalFallback: Bool {
        UserProgressionRepository.shared.snapshot == nil
    }

    private let userId: String
    private let xpLedger: XpLedgerRepositoryProtocol
    private let snapshotProvider: () -> Int?
    private let verifiedProvider: () -> (verified: Int?, matchesServerTotal: Bool)
    private let appliedScopeKeysProvider: () -> Set<String>
    private let serverConfirmedUserIdProvider: () -> String?
    private var cancellables = Set<AnyCancellable>()

    init(
        userId: String,
        xpLedger: XpLedgerRepositoryProtocol = XpLedgerRepository.shared,
        snapshotProvider: (() -> Int?)? = nil,
        verifiedProvider: (() -> (verified: Int?, matchesServerTotal: Bool))? = nil,
        appliedScopeKeysProvider: (() -> Set<String>)? = nil,
        serverConfirmedUserIdProvider: (() -> String?)? = nil,
        wiresLiveUpdates: Bool = true
    ) {
        self.userId = userId
        self.xpLedger = xpLedger
        self.snapshotProvider = snapshotProvider ?? { UserProgressionRepository.shared.snapshot?.totalXp }
        self.appliedScopeKeysProvider = appliedScopeKeysProvider ?? {
            UserProgressionRepository.shared.snapshot?.appliedProgressionScopeKeys ?? []
        }
        self.serverConfirmedUserIdProvider = serverConfirmedUserIdProvider ?? {
            let repo = UserProgressionRepository.shared
            return repo.hasReceivedServerSnapshot ? repo.boundUserId : nil
        }
        self.verifiedProvider = verifiedProvider ?? {
            let repo = XpGrantRemoteRepository.shared
            guard repo.hasReceivedInitialSnapshot else {
                return (nil, false)
            }
            let verified = repo.verifiedTotalXp
            let serverTotal = UserProgressionRepository.shared.snapshot?.totalXp ?? 0
            let matches = verified == serverTotal
            // Audit only — never override mismatched progression totals.
            return (matches || serverTotal == 0 ? verified : nil, matches)
        }
        refresh()
        if wiresLiveUpdates {
            subscribeToLiveUpdates()
        }
    }

    private func subscribeToLiveUpdates() {
        UserProgressionRepository.shared.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)

        XpGrantRemoteRepository.shared.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)

        if let ledger = xpLedger as? XpLedgerRepository {
            ledger.objectWillChange
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.refresh() }
                .store(in: &cancellables)
        }
    }

    func refresh() {
        let snapshot = UserProgressionRepository.shared.snapshot
        serverFinalXp = snapshotProvider() ?? snapshot?.totalXp
        let verified = verifiedProvider()
        verifiedServerXp = verified.verified
        isXpGrantLedgerVerified = verified.matchesServerTotal
        let events: [XpLedgerEvent]
        do {
            events = try xpLedger.ledgerEvents(userId: userId)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
            events = []
        }
        let totals = ProgressionDisplayTotalsResolver.resolve(
            userId: userId,
            ledgerEvents: events,
            serverSnapshot: snapshot,
            verifiedGrantSum: verified.verified,
            hasReceivedGrantSnapshot: XpGrantRemoteRepository.shared.hasReceivedInitialSnapshot
        )
        ledgerProvisionalPending = totals.openProvisionalXp
        displayedTotalXp = totals.displayedTotalXp
        serverConfirmedUserId = serverConfirmedUserIdProvider()
        foundRegionCount = LifetimeFoundRegions.regionIds(
            userId: userId,
            ledgerEvents: events,
            appliedProgressionScopeKeys: appliedScopeKeysProvider()
        ).count
        lastUpdated = Date()
    }
}
