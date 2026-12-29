//
//  TripRecapShareServiceTests.swift
//  LicensePlateAppTests
//
//  "This trip's recap was shared": counts on the phone at once, reaches the server once, and waits
//  for a trip end that is still on its way or a parent's consent.
//

import FirebaseFunctions
import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct TripRecapShareServiceTests {

    private let me = "me"

    private final class Server {
        var sent: [String] = []
        var payloads: [[String: Any]] = []
        var failure: Error?
        var scopes: Set<String>? = []
        var isRestricted = false
    }

    private func service(_ ledger: MockXpLedgerRepository, _ server: Server) -> TripRecapShareService {
        TripRecapShareService(
            xpLedger: ledger,
            remoteCall: { payload in
                server.payloads.append(payload)
                server.sent.append(payload["sessionId"] as? String ?? "")
                if let failure = server.failure { throw failure }
                return ["recorded": true]
            },
            isRestrictedUnconsentedChild: { server.isRestricted },
            serverScopeKeys: { _ in server.scopes }
        )
    }

    private func refusal(_ code: FunctionsErrorCode, _ reason: String) -> NSError {
        NSError(domain: FunctionsErrorDomain, code: code.rawValue, userInfo: [FunctionsErrorDetailsKey: ["reason": reason]])
    }

    private func shares(_ ledger: MockXpLedgerRepository) -> Int {
        PlayerScopeFacts(userId: me, ledgerEvents: ledger.stored, serverScopeKeys: []).sharedRecapTripIds.count
    }

    @Test func aShareCountsOncePerTripAndIsSentOnce() async {
        let ledger = MockXpLedgerRepository(), server = Server()
        let service = service(ledger, server)
        let trip = UUID()
        await service.recordShared(sessionId: trip, userId: me)
        await service.recordShared(sessionId: trip, userId: me)
        await service.sendPending(userId: me)

        #expect(shares(ledger) == 1)
        #expect(ledger.stored.map(\.xpDelta) == [0])
        #expect(server.sent == [trip.uuidString])
        #expect(server.payloads.first?["clientMetadata"] != nil)
        #expect(server.payloads.first?.count == 2)

        await service.recordShared(sessionId: UUID(), userId: me)
        #expect(shares(ledger) == 2)
        #expect(server.sent.count == 2)
    }

    @Test func offlineItCountsAndIsSentLater() async {
        let ledger = MockXpLedgerRepository(), server = Server()
        server.failure = URLError(.notConnectedToInternet)
        let trip = UUID()
        await service(ledger, server).recordShared(sessionId: trip, userId: me)
        #expect(shares(ledger) == 1)

        // After a relaunch: a new service, the same ledger.
        server.failure = nil
        server.sent = []
        await service(ledger, server).sendPending(userId: me)
        #expect(server.sent == [trip.uuidString])
    }

    @Test func whatTheServerHasIsNotSentAgain() async {
        let ledger = MockXpLedgerRepository(), server = Server()
        server.scopes = nil
        let trip = UUID()
        await service(ledger, server).recordShared(sessionId: trip, userId: me)
        #expect(server.sent.isEmpty, "the server has not answered yet")

        server.scopes = ["recap_shared|v1|me|\(trip.uuidString)"]
        await service(ledger, server).sendPending(userId: me)
        #expect(server.sent.isEmpty)
    }

    @Test func aRestrictedChildIsNeverSentAndCountsAnyway() async {
        let ledger = MockXpLedgerRepository(), server = Server()
        server.isRestricted = true
        let service = service(ledger, server)
        await service.recordShared(sessionId: UUID(), userId: me)
        #expect(shares(ledger) == 1)
        #expect(server.sent.isEmpty)

        server.isRestricted = false
        await service.sendPending(userId: me)
        #expect(server.sent.count == 1)
    }

    @Test func aTripNotEndedOnTheServerIsTriedAgainAndANonMemberIsNot() async {
        let ledger = MockXpLedgerRepository(), server = Server()
        let service = service(ledger, server)
        server.failure = refusal(.failedPrecondition, "recap_trip_not_ended")
        await service.recordShared(sessionId: UUID(), userId: me)
        await service.recordShared(sessionId: UUID(), userId: me)
        // The second record tried both: one trip that waits does not hold back another.
        #expect(server.sent.count == 3)

        server.failure = refusal(.permissionDenied, "recap_not_trip_member")
        await service.sendPending(userId: me)
        #expect(server.sent.count == 5)
        await service.sendPending(userId: me)
        #expect(server.sent.count == 5)
    }

    @Test func theMarkIsNoXpLineAndNoPendingXp() async {
        let ledger = MockXpLedgerRepository()
        await service(ledger, Server()).recordShared(sessionId: UUID(), userId: me)
        #expect(XpFeedProjectionBuilder.lines(from: ledger.stored, itemTitle: { $0 }).isEmpty)
        #expect(LedgerPendingXpTotals.openProvisionalSum(from: ledger.stored, appliedProgressionEventIds: []) == 0)
    }

    @Test func theRefusalsHaveTheirOwnSentence() {
        for (reason, code) in [("recap_trip_not_ended", FunctionsErrorCode.failedPrecondition), ("recap_not_trip_member", .permissionDenied)] {
            #expect(CallableServerErrorText.messageKey(code: code, reason: reason, callable: .recordTripRecapShared)
                == "callable.error.\(reason)")
        }
    }
}

@MainActor
struct AvatarCustomizationStoreTests {

    private func store() throws -> AvatarCustomizationStore {
        AvatarCustomizationStore(defaults: try #require(UserDefaults(suiteName: "avatar-\(UUID().uuidString)")))
    }

    @Test func onlyAChangeCounts() throws {
        let store = try store()
        store.noteSaved(userId: "u", previousAvatarId: "fox", newAvatarId: "fox")
        store.noteSaved(userId: "u", previousAvatarId: "fox", newAvatarId: nil)
        store.noteSaved(userId: "", previousAvatarId: "fox", newAvatarId: "bear")
        #expect(!store.isCustomized(userId: "u"))
        store.noteSaved(userId: "u", previousAvatarId: "fox", newAvatarId: "bear")
        #expect(store.isCustomized(userId: "u"))
        #expect(!store.isCustomized(userId: "other"))
        #expect(!store.isCustomized(userId: ""))
    }

    @Test func theFlagFollowsTheLocalIdentityAndLeavesWithThePurge() throws {
        let store = try store()
        store.noteSaved(userId: "local", previousAvatarId: nil, newAvatarId: "bear")
        store.rebind(from: "local", to: "uid")
        #expect(store.isCustomized(userId: "uid"))
        #expect(!store.isCustomized(userId: "local"))
        store.reset(userId: "uid")
        #expect(!store.isCustomized(userId: "uid"))
    }
}
