//
//  AchievementUnlockSyncService.swift
//  LicensePlateApp
//
//  Syncs client-computed unlock candidates to the server-authoritative store.
//

import FirebaseFunctions
import Foundation

struct AchievementUnlockSyncCandidate: Sendable {
    var achievementId: String
    var lastProgress: Int
}

struct AchievementUnlockSyncResult: Sendable {
    var recordedIds: [String]
    var alreadySyncedIds: [String]
    var rejectedIds: [String]
}

/// What one sync attempt cost. `heldForChildRestriction` is the FR-28 case: nothing was
/// delivered, but nothing was spent either — the batch waits for consent.
/// `rejectedPendingServerCatchUp` is the same shape for a different wait: the call succeeded but
/// the server could not yet verify the unlock, so the batch waits for server progression.
enum AchievementUnlockSyncAttempt: Equatable, Sendable {
    case succeeded
    case heldForChildRestriction
    case rejectedPendingServerCatchUp
    case failed
}

@MainActor
final class AchievementUnlockSyncService {

    static let shared = AchievementUnlockSyncService()

    /// Performs the `syncUserAchievementUnlocks` call. Injectable so the FR-28 hold
    /// behaviour is testable without Firebase.
    private let remoteCall: ([String: Any]) async throws -> Any?
    /// FR-28: true while this session is a restricted unconsented child. Injectable.
    private var isRestrictedUnconsentedChild: () -> Bool
    private let isAvatarCustomized: (AppUser) -> Bool
    private var pendingCandidates: [AchievementUnlockSyncCandidate] = []
    private var pendingUser: AppUser?
    private var pendingEntitlement: EntitlementState?
    private var pendingRetryCount = 0
    private let maxRetryAttempts = 3
    /// Separate budget from `pendingRetryCount`: a server rejection is not a failure, it is a
    /// "not yet". It must not consume the transport-failure budget, but it still needs a ceiling so
    /// a genuine client/server disagreement cannot recheck forever. Counted per achievement: one the
    /// server never confirms must not use up the rechecks of the others.
    private var recheckCounts: [String: Int] = [:]
    private let maxRecheckAttempts = 6

    /// The server refuses a call with more entries (`syncUserAchievementUnlocks`: "At most 20
    /// achievement candidates are allowed"). It counts the raw array, before it drops duplicates.
    static let maxCandidatesPerCall = 20

    static func batches(_ candidates: [AchievementUnlockSyncCandidate]) -> [[AchievementUnlockSyncCandidate]] {
        stride(from: 0, to: candidates.count, by: maxCandidatesPerCall).map {
            Array(candidates[$0..<min($0 + maxCandidatesPerCall, candidates.count)])
        }
    }

    /// True while a batch is parked (transport failure, child-restriction hold, or a server
    /// rejection waiting on progression to catch up).
    var hasPendingCandidates: Bool { !pendingCandidates.isEmpty }

    init(
        functions: Functions? = nil,
        remoteCall: (([String: Any]) async throws -> Any?)? = nil,
        isRestrictedUnconsentedChild: (() -> Bool)? = nil,
        isAvatarCustomized: ((AppUser) -> Bool)? = nil
    ) {
        self.remoteCall = remoteCall ?? { payload in
            try await AppCheckReadiness.ensureCallablePrerequisites()
            let fn = (functions ?? Functions.functions()).httpsCallable("syncUserAchievementUnlocks")
            return try await fn.call(payload).data
        }
        self.isRestrictedUnconsentedChild = isRestrictedUnconsentedChild
            ?? { ChildRestrictedModeService.shared.isRestrictedUnconsentedChild }
        self.isAvatarCustomized = isAvatarCustomized
            ?? { AvatarCustomizationStore.shared.isCustomized(userId: $0.firebaseUID ?? $0.id) }
    }

    func configureRestrictionProvider(_ provider: @escaping () -> Bool) {
        isRestrictedUnconsentedChild = provider
    }

    /// Sends the candidates in calls of at most `maxCandidatesPerCall`. Stops at the first call that
    /// does not get through and keeps everything not yet settled for a retry.
    @discardableResult
    func syncUnlocks(
        user: AppUser,
        entitlement: EntitlementState,
        candidates: [AchievementUnlockSyncCandidate]
    ) async -> AchievementUnlockSyncAttempt {
        guard !candidates.isEmpty else { return .succeeded }
        // FR-28 pre-emptive hold: the server would reject this anyway, and every rejection
        // used to spend one of three retries — so a child who unlocked achievements before
        // consent arrived with the budget gone and the batch discarded. Remember the
        // candidates, spend nothing, log nothing (FR-21: no child-only analytics on the
        // child's own instance).
        guard !isRestrictedUnconsentedChild() else {
            storePendingRetry(user: user, entitlement: entitlement, candidates: candidates)
            return .heldForChildRestriction
        }

        var outcome = AchievementUnlockSyncAttempt.succeeded
        let batches = Self.batches(candidates)
        for (index, batch) in batches.enumerated() {
            switch await syncBatch(user: user, entitlement: entitlement, candidates: batch) {
            case .succeeded:
                break
            case .rejectedPendingServerCatchUp:
                outcome = .rejectedPendingServerCatchUp
            case .failed where hasGivenUp(on: batch):
                // Refused for good, not a lost connection: the rest can still go.
                if outcome == .succeeded { outcome = .failed }
            case let stopped:
                storePendingRetry(
                    user: user,
                    entitlement: entitlement,
                    candidates: batches[(index + 1)...].flatMap { $0 }
                )
                return stopped
            }
        }
        return outcome
    }

    /// True when nothing of `batch` waits for another try.
    private func hasGivenUp(on batch: [AchievementUnlockSyncCandidate]) -> Bool {
        let pendingIds = Set(pendingCandidates.map(\.achievementId))
        return pendingIds.isDisjoint(with: batch.map(\.achievementId))
    }

    private func syncBatch(
        user: AppUser,
        entitlement: EntitlementState,
        candidates: [AchievementUnlockSyncCandidate]
    ) async -> AchievementUnlockSyncAttempt {
        let payload: [String: Any] = [
            "candidates": candidates.map {
                [
                    "achievementId": $0.achievementId,
                    "lastProgress": $0.lastProgress
                ] as [String: Any]
            },
            "entitlementHints": entitlementHintsPayload(user: user, entitlement: entitlement)
        ].addingClientMetadata()

        do {
            let data = try await remoteCall(payload)
            let parsed = parseSyncResponse(data)
            AnalyticsService.shared.log(
                .achievementUnlockSyncSucceeded(
                    recordedCount: parsed.recordedIds.count,
                    alreadySyncedCount: parsed.alreadySyncedIds.count,
                    rejectedCount: parsed.rejectedIds.count
                )
            )
            // Do not claw back local unlocks or show "removed" UI on rejectedIds.
            // Achievements stay unlocked locally unless removed from the backend.
            //
            // But a rejection is not a settled outcome either. The server re-evaluates every
            // candidate against ITS OWN `user_progression` doc, which trails the client's
            // locally-computed totals by however long the gameplay event takes to reach
            // `onActivityEventUpdateUserProgression`. "Plate Spotter" (`explorer_10`) unlocks the
            // instant the 10th different plate commits locally, so the sync that fires with the popup
            // routinely arrives before the server has counted it and comes back rejected — no
            // `user_achievements` row, no XP. Discarding the batch here (the old behaviour) meant
            // nothing retried until the next cold start resent it from the achievement baseline,
            // which is exactly the "XP only appears after a restart" report. `family` is
            // unaffected because `activeFamilyId` is already server truth when the client sees it.
            // Keep the unverified candidates queued and let a fresh progression snapshot settle them.
            let rejected = Set(parsed.rejectedIds)
            let unverified = candidates.filter { rejected.contains($0.achievementId) }
            let recheckable = unverified.filter { recheckCounts[$0.achievementId, default: 0] < maxRecheckAttempts }
            let checksSoFar = recheckCounts
            // The call got through. Only THIS batch is settled: another one may still be waiting.
            pendingRetryCount = 0
            settle(candidates)
            for candidate in recheckable {
                recheckCounts[candidate.achievementId] = checksSoFar[candidate.achievementId, default: 0] + 1
            }
            if !recheckable.isEmpty {
                storePendingRetry(user: user, entitlement: entitlement, candidates: recheckable)
            }
            if recheckable.count < unverified.count {
                AnalyticsService.shared.log(
                    .achievementUnlockSyncFailed(
                        candidateCount: unverified.count - recheckable.count,
                        errorSummary: "server_rejected_recheck_limit"
                    )
                )
            }
            if !recheckable.isEmpty { return .rejectedPendingServerCatchUp }
            return unverified.isEmpty ? .succeeded : .failed
        } catch {
            storePendingRetry(user: user, entitlement: entitlement, candidates: candidates)
            // A restriction rejection that raced the pre-emptive check is still a hold, not
            // a failure: keep the batch, spend nothing, stay silent (FR-21).
            guard !ChildRestrictedModeService.isChildRestrictionRejection(error) else {
                return .heldForChildRestriction
            }
            AnalyticsService.shared.log(
                .achievementUnlockSyncFailed(
                    candidateCount: candidates.count,
                    errorSummary: String(error.localizedDescription.prefix(120))
                )
            )
            #if DEBUG
            print("⚠️ syncUserAchievementUnlocks failed: \(error.localizedDescription)")
            #endif
            return .failed
        }
    }

    func syncUnlockedStatuses(
        user: AppUser,
        entitlement: EntitlementState,
        statuses: [String: AchievementStatus]
    ) async {
        let candidates = statuses.compactMap { id, status -> AchievementUnlockSyncCandidate? in
            // The server evaluates again and would refuse one that only a saved record keeps unlocked.
            guard status.isUnlocked, !status.isUnlockedByRecordOnly else { return nil }
            return AchievementUnlockSyncCandidate(achievementId: id, lastProgress: status.progress)
        }
        await syncUnlocks(user: user, entitlement: entitlement, candidates: candidates)
    }

    func retryPendingIfNeeded(user: AppUser, entitlement: EntitlementState) async {
        guard !pendingCandidates.isEmpty else { return }
        guard pendingUser?.id == user.id || pendingUser?.firebaseUID == user.firebaseUID else { return }
        // FR-28: while restricted the call cannot succeed, so trying is pure cost. Hold the
        // batch and spend nothing — this is what keeps the budget intact until consent.
        guard !isRestrictedUnconsentedChild() else { return }
        guard pendingRetryCount < maxRetryAttempts else {
            AnalyticsService.shared.log(
                .achievementUnlockSyncFailed(
                    candidateCount: pendingCandidates.count,
                    errorSummary: "retry_limit_reached"
                )
            )
            clearPendingRetryState()
            return
        }
        let spent = pendingRetryCount + 1
        pendingRetryCount = spent
        let attempt = await syncUnlocks(user: user, entitlement: entitlement, candidates: pendingCandidates)
        switch attempt {
        case .heldForChildRestriction:
            // The restriction landed between the guard above and the call. Refund: a policy
            // hold must never move the budget.
            pendingRetryCount = max(0, spent - 1)
        case .rejectedPendingServerCatchUp:
            // A "not yet" from the server is not a transport failure. `syncUnlocks` already reset
            // the transport budget and charged the recheck budgets instead; leave it that way.
            break
        case .succeeded, .failed:
            break
        }
    }

    /// COPPA FR-28 consent resume: restores the full retry budget. A batch that survived
    /// the restricted period must not arrive at consent one failure from being discarded.
    func resetRetryBudgetAfterConsent() {
        pendingRetryCount = 0
        recheckCounts = [:]
    }

    /// Durable recovery (idempotent): re-sends locally-unlocked achievements as candidates,
    /// rather than just whatever survives in `pendingCandidates`.
    ///
    /// The in-memory pending batch is lost on app restart, so a child who unlocked
    /// achievements before consent and relaunched has nothing left to retry — the local
    /// `user_achievements` rows are the only durable record. The server dedupes by
    /// returning `alreadySyncedIds` and grants no XP for an already-recorded unlock, so
    /// re-sending is safe and repeatable.
    func resendAllLocallyUnlockedAchievements(
        user: AppUser,
        entitlement: EntitlementState,
        candidates: [AchievementUnlockSyncCandidate]
    ) async {
        guard !candidates.isEmpty else { return }
        await syncUnlocks(user: user, entitlement: entitlement, candidates: candidates)
    }

    func resetForSignOut() {
        clearPendingRetryState()
    }

    private func storePendingRetry(
        user: AppUser,
        entitlement: EntitlementState,
        candidates: [AchievementUnlockSyncCandidate]
    ) {
        guard !candidates.isEmpty else { return }
        pendingUser = user
        pendingEntitlement = entitlement
        var merged = Dictionary(uniqueKeysWithValues: pendingCandidates.map { ($0.achievementId, $0) })
        for candidate in candidates {
            merged[candidate.achievementId] = candidate
        }
        // Stable order, so the calls are cut the same way every time.
        pendingCandidates = merged.values.sorted { $0.achievementId < $1.achievementId }
    }

    /// Takes the candidates of an answered call off the list.
    private func settle(_ candidates: [AchievementUnlockSyncCandidate]) {
        let ids = Set(candidates.map(\.achievementId))
        pendingCandidates.removeAll { ids.contains($0.achievementId) }
        for id in ids { recheckCounts[id] = nil }
        if pendingCandidates.isEmpty { clearPendingRetryState() }
    }

    private func clearPendingRetryState() {
        pendingCandidates = []
        pendingUser = nil
        pendingEntitlement = nil
        pendingRetryCount = 0
        recheckCounts = [:]
    }

    private func parseSyncResponse(_ data: Any?) -> AchievementUnlockSyncResult {
        guard let dict = data as? [String: Any] else {
            return AchievementUnlockSyncResult(recordedIds: [], alreadySyncedIds: [], rejectedIds: [])
        }
        return AchievementUnlockSyncResult(
            recordedIds: stringArray(dict["recordedIds"]),
            alreadySyncedIds: stringArray(dict["alreadySyncedIds"]),
            rejectedIds: stringArray(dict["rejectedIds"])
        )
    }

    private func stringArray(_ value: Any?) -> [String] {
        guard let array = value as? [Any] else { return [] }
        return array.compactMap { $0 as? String }
    }

    private func entitlementHintsPayload(user: AppUser, entitlement: EntitlementState) -> [String: Any] {
        [
            "isRoyale": entitlement.effectiveTier >= .royale,
            "isGold": entitlement.effectiveTier >= .gold,
            "avatarCustomized": isAvatarCustomized(user)
        ]
    }
}
