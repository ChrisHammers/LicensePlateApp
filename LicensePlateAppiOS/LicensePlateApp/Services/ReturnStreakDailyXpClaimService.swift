//
//  ReturnStreakDailyXpClaimService.swift
//  LicensePlateApp
//
//  Tells the server about every paid return-streak day (streak >= 2).
//
//  The day's local XP ledger row is the queue, as in `TripRecapShareService`: a non-voided
//  `return_streak_daily` row whose `return_streak_daily|v1|<uid>|<dayKey>` is not on the server's
//  progression document still has to be sent. So days played offline, or before a parent consented,
//  all arrive, oldest first: the server counts days in a row for the `return_*` achievements, and one
//  missing day would refuse them for good. It pays each day once, so sending again is harmless.
//

import Combine
import FirebaseFunctions
import Foundation

@MainActor
final class ReturnStreakDailyXpClaimService {

    static let shared: ReturnStreakDailyXpClaimService = {
        let service = ReturnStreakDailyXpClaimService()
        service.sendAgainWhenServerProgressionChanges()
        return service
    }()

    private struct PendingDay {
        var dayKey: String
        var currentStreak: Int
        var scope: String
    }

    /// The server pays from streak day 2.
    private static let minimumStreak = 2

    private let xpLedger: XpLedgerRepositoryProtocol
    /// Performs the `claimReturnStreakDailyXp` call.
    private let remoteCall: ([String: Any]) async throws -> Any?
    /// FR-28: true while this session is a restricted unconsented child.
    private let isRestrictedUnconsentedChild: () -> Bool
    /// The scope keys on the server's progression document; nil until the server has answered, so a
    /// launch does not send again what is already there.
    private let serverScopeKeys: (_ userId: String) -> Set<String>?
    private var cancellable: AnyCancellable?

    private var isSending = false
    /// Answered in this process: paid (the listener may trail the call) or refused for good.
    private var settledScopes: Set<String> = []

    init(
        xpLedger: XpLedgerRepositoryProtocol = XpLedgerRepository.shared,
        remoteCall: (([String: Any]) async throws -> Any?)? = nil,
        isRestrictedUnconsentedChild: (() -> Bool)? = nil,
        serverScopeKeys: ((String) -> Set<String>?)? = nil
    ) {
        self.xpLedger = xpLedger
        self.remoteCall = remoteCall ?? { payload in
            try await AppCheckReadiness.ensureCallablePrerequisites()
            return try await Functions.functions().httpsCallable("claimReturnStreakDailyXp").call(payload).data
        }
        self.isRestrictedUnconsentedChild = isRestrictedUnconsentedChild
            ?? { ChildRestrictedModeService.shared.isRestrictedUnconsentedChild }
        self.serverScopeKeys = serverScopeKeys ?? { userId in
            let repository = UserProgressionRepository.shared
            guard repository.boundUserId == userId, repository.hasReceivedServerSnapshot else { return nil }
            return repository.snapshot?.appliedProgressionScopeKeys ?? []
        }
    }

    /// Sends every paid day the server does not have yet, oldest first. A failure stops the run and
    /// spends nothing: the rows stay, and the next foreground or progression change tries again.
    func sendPending(userId: String) async {
        guard !userId.isEmpty, !isSending else { return }
        isSending = true
        defer { isSending = false }

        while !isRestrictedUnconsentedChild(), let day = nextPending(userId: userId) {
            let payload: [String: Any] = [
                "dayKey": day.dayKey,
                "currentStreak": day.currentStreak,
            ].addingClientMetadata()
            do {
                let response = try await remoteCall(payload) as? [String: Any]
                settledScopes.insert(day.scope)
                AnalyticsService.shared.log(
                    .returnStreakDailyXpClaimSucceeded(
                        dayKey: day.dayKey,
                        currentStreak: day.currentStreak,
                        granted: response?["granted"] as? Bool ?? false,
                        alreadyClaimed: response?["alreadyClaimed"] as? Bool ?? false
                    )
                )
            } catch {
                // A restriction the phone did not know of yet is a hold: silent (FR-21: no
                // child-only analytics on the child's own instance).
                guard !ChildRestrictedModeService.isChildRestrictionRejection(error) else { return }
                AnalyticsService.shared.log(
                    .returnStreakDailyXpClaimFailed(
                        dayKey: day.dayKey,
                        currentStreak: day.currentStreak,
                        errorSummary: String(error.localizedDescription.prefix(120))
                    )
                )
                #if DEBUG
                print("⚠️ claimReturnStreakDailyXp failed: \(error.localizedDescription)")
                #endif
                guard Self.isRefusedForGood(error) else { return }
                // The other days can still go.
                settledScopes.insert(day.scope)
            }
        }
    }

    func resetForSignOut() {
        settledScopes = []
    }

    // MARK: - Private

    /// The server refuses the day itself (`invalid-argument`); the same words would be refused again.
    private static func isRefusedForGood(_ error: Error) -> Bool {
        let error = error as NSError
        return error.domain == FunctionsErrorDomain && error.code == FunctionsErrorCode.invalidArgument.rawValue
    }

    private func nextPending(userId: String) -> PendingDay? {
        guard let onServer = serverScopeKeys(userId) else { return nil }
        let rows = (try? xpLedger.ledgerEvents(userId: userId)) ?? []
        return rows.compactMap { row -> PendingDay? in
            guard row.reasonCode == .returnStreakDaily, row.status != .voided,
                  let streak = row.metadata?[XpLedgerMetadataKey.returnStreakDayCount].flatMap(Int.init),
                  streak >= Self.minimumStreak else { return nil }
            let scope = ReturnStreakXpScopeKey.daily(userId: userId, dayKey: row.itemId)
            guard !onServer.contains(scope), !settledScopes.contains(scope) else { return nil }
            return PendingDay(dayKey: row.itemId, currentStreak: streak, scope: scope)
        }
        .min { $0.dayKey < $1.dayKey }
    }

    /// A new progression snapshot is what follows the first server answer and a child's consent.
    private func sendAgainWhenServerProgressionChanges() {
        let repository = UserProgressionRepository.shared
        cancellable = repository.$snapshot.map { _ in () }
            .merge(with: repository.$hasReceivedServerSnapshot.map { _ in () })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                guard let self, let userId = repository.boundUserId else { return }
                Task { await self.sendPending(userId: userId) }
            }
    }
}
