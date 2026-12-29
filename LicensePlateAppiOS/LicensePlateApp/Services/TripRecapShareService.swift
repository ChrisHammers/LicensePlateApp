//
//  TripRecapShareService.swift
//  LicensePlateApp
//
//  "This trip's recap was shared" (achievements `share_recap`, `share_recap_10`). Owner 2026-12-29:
//  only that it happened and when, never where it was shared. For a child, saving the card to Photos
//  counts.
//
//  The mark is a 0 XP row in the XP ledger, so it counts at once, offline, survives a relaunch and
//  moves with the local identity. The same row is the queue: a row whose
//  `recap_shared|v1|<uid>|<sessionId>` is not on the server's progression document still has to be
//  sent to `recordTripRecapShared`, which records each trip once, so sending again is harmless.
//

import Combine
import FirebaseFunctions
import Foundation

@MainActor
final class TripRecapShareService {

    static let shared: TripRecapShareService = {
        let service = TripRecapShareService()
        service.sendAgainWhenServerProgressionChanges()
        return service
    }()

    private let xpLedger: XpLedgerRepositoryProtocol
    private let remoteCall: ([String: Any]) async throws -> Any?
    /// FR-28: true while this session is a restricted unconsented child.
    private let isRestrictedUnconsentedChild: () -> Bool
    /// The scope keys on the server's progression document; nil until the server has answered, so a
    /// launch does not send again what is already there.
    private let serverScopeKeys: (_ userId: String) -> Set<String>?
    private var cancellable: AnyCancellable?

    private var isSending = false
    /// Answered in this process: recorded (the listener may trail the call) or refused for good.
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
            return try await Functions.functions().httpsCallable("recordTripRecapShared").call(payload).data
        }
        self.isRestrictedUnconsentedChild = isRestrictedUnconsentedChild
            ?? { ChildRestrictedModeService.shared.isRestrictedUnconsentedChild }
        self.serverScopeKeys = serverScopeKeys ?? { userId in
            let repository = UserProgressionRepository.shared
            guard repository.boundUserId == userId, repository.hasReceivedServerSnapshot else { return nil }
            return repository.snapshot?.appliedProgressionScopeKeys ?? []
        }
    }

    /// Marks the recap as shared on this phone, then tells the server.
    func recordShared(sessionId: UUID, userId: String) async {
        guard !userId.isEmpty else { return }
        let itemId = XpReasonCode.recapShared.rawValue
        let row = XpLedgerEvent(
            userId: userId,
            sessionId: sessionId,
            gameInstanceId: XpLedgerGlobalScope.gameInstanceId,
            sourceEventId: "recap_shared|\(sessionId.uuidString)",
            sourceEventType: XpReasonCode.recapShared.rawValue,
            itemId: itemId,
            grantKind: .milestoneUnlock,
            status: .final,
            xpDelta: 0,
            reasonCode: .recapShared,
            xpUniquenessKey: XpLedgerKeyBuilder.uniquenessKey(
                userId: userId,
                sessionId: sessionId,
                gameInstanceId: XpLedgerGlobalScope.gameInstanceId,
                itemId: itemId,
                xpCategory: .recapShared
            ).storageString
        )
        do {
            _ = try xpLedger.appendIfAbsent(row)
        } catch {
            AnalyticsService.shared.log(
                .persistenceSaveFailed(context: "trip_recap_shared", error: error.localizedDescription)
            )
            return
        }
        await sendPending(userId: userId)
    }

    /// Sends every share the server does not have yet. Nothing is spent by a failure: the rows stay,
    /// and the next foreground or progression change tries again.
    func sendPending(userId: String) async {
        guard !userId.isEmpty, !isSending else { return }
        isSending = true
        defer { isSending = false }

        var tried: Set<String> = []
        while !isRestrictedUnconsentedChild(), let sessionId = nextPending(userId: userId, excluding: tried) {
            let scope = XpServerScopeKey.recapShared(userId: userId, sessionId: sessionId)
            tried.insert(scope)
            do {
                _ = try await remoteCall(["sessionId": sessionId.uuidString].addingClientMetadata())
                settledScopes.insert(scope)
            } catch {
                switch CallableServerErrorText.reason(of: error) {
                case CallableServerErrorText.recapTripNotEndedReason:
                    // The end of the trip has not reached the server yet; the other trips can go.
                    continue
                case CallableServerErrorText.recapNotTripMemberReason:
                    settledScopes.insert(scope)
                    continue
                default:
                    break
                }
                #if DEBUG
                let text = CallableServerErrorText.message(for: error, callable: .recordTripRecapShared)
                print("⚠️ recordTripRecapShared failed: \(text ?? error.localizedDescription)")
                #endif
                return
            }
        }
    }

    func resetForSignOut() {
        settledScopes = []
    }

    private func nextPending(userId: String, excluding tried: Set<String>) -> UUID? {
        guard let onServer = serverScopeKeys(userId) else { return nil }
        let rows = (try? xpLedger.ledgerEvents(userId: userId)) ?? []
        return rows.first { row in
            guard row.reasonCode == .recapShared, row.status != .voided else { return false }
            let scope = XpServerScopeKey.recapShared(userId: userId, sessionId: row.sessionId)
            return !onServer.contains(scope) && !settledScopes.contains(scope) && !tried.contains(scope)
        }?.sessionId
    }

    /// A new progression snapshot is what follows the upload of a trip's end, and a child's consent.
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
