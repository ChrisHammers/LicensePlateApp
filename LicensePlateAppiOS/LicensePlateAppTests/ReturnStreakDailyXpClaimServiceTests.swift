//
//  ReturnStreakDailyXpClaimServiceTests.swift
//  LicensePlateAppTests
//
//  Every paid streak day reaches the server, oldest first, however long it had to wait: the server
//  counts days in a row, so one lost day would refuse the return achievements for good.
//

import FirebaseFunctions
import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct ReturnStreakDailyXpClaimServiceTests {

    private let me = "me"

    private final class Server {
        var sent: [String] = []
        var streaks: [Int] = []
        var payloads: [[String: Any]] = []
        var failures: [String: Error] = [:]
        var failure: Error?
        var scopes: Set<String>? = []
        var isRestricted = false
        /// Runs while a call is on its way.
        var duringCall: (() -> Void)?
    }

    private func service(_ ledger: MockXpLedgerRepository, _ server: Server) -> ReturnStreakDailyXpClaimService {
        ReturnStreakDailyXpClaimService(
            xpLedger: ledger,
            remoteCall: { payload in
                let day = payload["dayKey"] as? String ?? ""
                server.payloads.append(payload)
                server.sent.append(day)
                server.streaks.append(payload["currentStreak"] as? Int ?? 0)
                server.duringCall?()
                if let failure = server.failures[day] ?? server.failure { throw failure }
                return ["granted": true, "alreadyClaimed": false]
            },
            isRestrictedUnconsentedChild: { server.isRestricted },
            serverScopeKeys: { _ in server.scopes }
        )
    }

    private func row(_ day: String, _ streak: Int, status: XpLedgerStatus = .final, user: String = "me") -> XpLedgerEvent {
        XpLedgerEvent(
            userId: user,
            sessionId: XpLedgerGlobalScope.sessionId,
            gameInstanceId: XpLedgerGlobalScope.gameInstanceId,
            sourceEventId: "return_streak|\(day)",
            sourceEventType: "return_streak",
            itemId: day,
            grantKind: .milestoneUnlock,
            status: status,
            xpDelta: 15,
            reasonCode: .returnStreakDaily,
            xpUniquenessKey: "\(user)|\(day)",
            metadata: [XpLedgerMetadataKey.returnStreakDayCount: "\(streak)"]
        )
    }

    private func ledger(_ rows: XpLedgerEvent...) -> MockXpLedgerRepository {
        let ledger = MockXpLedgerRepository()
        ledger.stored = rows
        return ledger
    }

    private func refusal(_ code: FunctionsErrorCode, _ details: [String: Any] = [:]) -> NSError {
        NSError(domain: FunctionsErrorDomain, code: code.rawValue, userInfo: [FunctionsErrorDetailsKey: details])
    }

    @Test func everyDayPlayedOfflineIsSentOldestFirstWithItsOwnStreak() async {
        let server = Server()
        let service = service(ledger(row("2026-08-12", 4), row("2026-08-10", 2), row("2026-08-11", 3)), server)
        await service.sendPending(userId: me)
        await service.sendPending(userId: me)

        #expect(server.sent == ["2026-08-10", "2026-08-11", "2026-08-12"])
        #expect(server.streaks == [2, 3, 4])
        #expect(server.payloads.allSatisfy { $0["clientMetadata"] != nil && $0.count == 3 })
    }

    @Test func aFailureSpendsNothingAndTheDaysSurviveARelaunch() async {
        let server = Server()
        let ledger = ledger(row("2026-08-10", 2), row("2026-08-11", 3))
        let first = service(ledger, server)
        server.failure = URLError(.notConnectedToInternet)
        for _ in 0..<10 { await first.sendPending(userId: me) }
        #expect(server.sent == Array(repeating: "2026-08-10", count: 10), "never past a day that failed")

        server.failure = nil
        server.sent = []
        await service(ledger, server).sendPending(userId: me)
        #expect(server.sent == ["2026-08-10", "2026-08-11"])
        #expect(ledger.stored.map(\.xpDelta) == [15, 15], "the shown XP does not move")
    }

    @Test func onlyWhatTheServerLacksIsSent() async {
        let server = Server()
        let ledger = ledger(
            row("2026-08-10", 2),
            row("2026-08-11", 3),
            row("2026-08-12", 4, status: .voided),
            row("2026-08-13", 1),
            row("2026-08-14", 5, user: "other")
        )
        server.scopes = nil
        await service(ledger, server).sendPending(userId: me)
        #expect(server.sent.isEmpty, "the server has not answered yet")

        server.scopes = [ReturnStreakXpScopeKey.daily(userId: me, dayKey: "2026-08-10")]
        await service(ledger, server).sendPending(userId: me)
        #expect(server.sent == ["2026-08-11"])
    }

    /// COPPA FR-28: the days wait for the parent's consent, all of them.
    @Test func aRestrictedChildsDaysAreHeldAndAllSentAtConsent() async {
        let server = Server()
        server.isRestricted = true
        let service = service(ledger(row("2026-08-10", 2), row("2026-08-11", 3)), server)
        for _ in 0..<20 { await service.sendPending(userId: me) }
        #expect(server.sent.isEmpty)

        server.isRestricted = false
        await service.sendPending(userId: me)
        #expect(server.sent == ["2026-08-10", "2026-08-11"])
    }

    @Test func aRestrictionTheServerAnswersWithIsAHold() async {
        let server = Server()
        let service = service(ledger(row("2026-08-10", 2), row("2026-08-11", 3)), server)
        server.failure = refusal(.failedPrecondition, ["reason": "child_account"])
        await service.sendPending(userId: me)
        #expect(server.sent == ["2026-08-10"])

        server.failure = nil
        await service.sendPending(userId: me)
        #expect(server.sent == ["2026-08-10", "2026-08-10", "2026-08-11"])
    }

    @Test func aDayTheServerRefusesForGoodDoesNotHoldBackTheOthers() async {
        let server = Server()
        server.failures["2026-08-10"] = refusal(.invalidArgument)
        let service = service(ledger(row("2026-08-10", 2), row("2026-08-11", 3)), server)
        await service.sendPending(userId: me)
        await service.sendPending(userId: me)
        #expect(server.sent == ["2026-08-10", "2026-08-11"])
    }

    @Test func aDayEarnedWhileSendingGoesInTheSameRun() async {
        let server = Server()
        let ledger = ledger(row("2026-08-10", 2))
        let later = row("2026-08-11", 3)
        server.duringCall = { if ledger.stored.count == 1 { ledger.stored.append(later) } }
        await service(ledger, server).sendPending(userId: me)
        #expect(server.sent == ["2026-08-10", "2026-08-11"])
    }
}
