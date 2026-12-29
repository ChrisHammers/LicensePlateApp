//
//  AchievementFactsLocalBuilderTests.swift
//  LicensePlateAppTests
//
//  The phone's own achievement facts, from hand-built trips. Same cases as
//  `functions/src/achievementFactsCore.test.ts` and `achievementFactsTrigger.test.ts`.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct AchievementFactsLocalBuilderTests {

    private typealias Builder = AchievementFactsLocalBuilder
    private typealias PK = TripActivityEventPayloadKey

    private let me = "me"
    private let session = UUID()
    private let g1 = UUID()
    private let g2 = UUID()
    private static let start = Date(timeIntervalSince1970: 1_786_700_000)
    private static let minute: TimeInterval = 60
    private static let hour: TimeInterval = 3600

    private func at(_ seconds: TimeInterval) -> Date { Self.start.addingTimeInterval(seconds) }

    private func event(
        _ kind: TripActivityEventKind,
        _ seconds: TimeInterval,
        game: UUID? = nil,
        actor: String = "me",
        id: String = UUID().uuidString,
        _ extra: [String: String] = [:]
    ) -> TripActivityEvent {
        var payload = extra
        if let game { payload[PK.gameInstanceId] = game.uuidString }
        return TripActivityEvent(id: id, sessionId: session, kind: kind, timestamp: at(seconds), actorId: actor, payload: payload)
    }

    private func find(
        _ region: String,
        _ seconds: TimeInterval,
        by user: String = "me",
        game: UUID? = nil,
        id: String = UUID().uuidString,
        _ extra: [String: String] = [:]
    ) -> TripActivityEvent {
        event(.regionFound, seconds, game: game ?? g1, actor: user, id: id,
              extra.merging([PK.regionId: region, PK.participantId: user]) { given, _ in given })
    }

    private func people(_ ids: String...) -> [TripParticipant] {
        ids.map { TripParticipant(userId: $0, role: $0 == me ? .owner : .member, joinedAt: at(-1000)) }
    }

    private func build(
        _ events: [TripActivityEvent],
        people: [TripParticipant]? = nil,
        games: [Builder.Game]? = nil,
        isCancelled: Bool = false,
        family: [String: Date] = [:]
    ) -> AchievementFacts {
        Builder.build(
            userId: me,
            trips: [Builder.Trip(
                isCancelled: isCancelled,
                participants: people ?? self.people("me"),
                games: games ?? [Builder.Game(id: g1, mode: .competitive)],
                events: events
            )],
            familyJoinedAt: family
        )
    }

    // MARK: - Finds

    @Test func voiceFindsCountEachPlateOfAGameOnce() {
        let voice = [PK.inputMethod: "voice"]
        let facts = build([
            find("us-tx", 0, voice),
            find("us-tx", 5, voice),
            find("us-tx", 6, game: g2, voice),
            find("us-ok", 7, [PK.inputMethod: "list"]),
            find("us-la", 8, by: "pal", voice),
        ])
        #expect(facts.voiceFinds == 2)
    }

    @Test func anUndoneFindStaysCounted() {
        let facts = build([
            find("us-tx", 0, id: "f1", [PK.inputMethod: "voice", PK.xpLocalHour: "23"]),
            event(.regionRemoved, 5, game: g1, [PK.regionId: "us-tx", PK.removedDiscoveryEventId: "f1"]),
        ])
        #expect(facts.voiceFinds == 1)
        #expect(facts.hoursSeen == [23])
    }

    @Test func aFindTheServerRefusedButPaidCounts() {
        func rejected(_ reason: DiscoveryRejectionReason) -> Int {
            build([event(.discoveryRejected, 0, game: g1, [
                PK.regionId: "us-tx", PK.participantId: "me", PK.inputMethod: "voice",
                PK.rejectionReason: reason.rawValue,
            ])]).voiceFinds
        }
        #expect(rejected(.serverRejectedLateCompetitive) == 1)
        #expect(rejected(.rejectedDuplicate) == 0)
    }

    @Test func nightIsFrom22To0359AndNeedsADay() {
        let events = (0..<24).map { hour in
            find("r\(hour)", Double(hour), [PK.xpLocalHour: "\(hour)", PK.xpDayKey: String(format: "2026-08-%02d", hour + 1)])
        }
        let facts = build(events)
        #expect(facts.hoursSeen == Set(0...23))
        #expect(facts.nightDays == ["2026-08-01", "2026-08-02", "2026-08-03", "2026-08-04", "2026-08-23", "2026-08-24"])

        let badDay = build([find("a", 0, [PK.xpLocalHour: "23", PK.xpDayKey: "2026-8-14"])])
        #expect(badDay.hoursSeen == [23])
        #expect(badDay.nightDays.isEmpty)
        for bad in ["24", "-1", "07", "3.5", "", "x", " 3", "+3"] {
            #expect(build([find("a", 0, [PK.xpLocalHour: bad])]).hoursSeen.isEmpty, "\(bad)")
        }
    }

    // MARK: - Game ends

    @Test func aGameCountsOnlyOnceItEnded() {
        let collab = [Builder.Game(id: g1, mode: .collaborative)]
        let pair = people("me", "pal")
        #expect(build([find("us-tx", 0)], people: pair, games: collab).collabGames == 0)
        let ended = [find("us-tx", 0), event(.gameEnded, 10, game: g1), event(.gameEnded, 20, game: g1, actor: "pal")]
        #expect(build(ended, people: pair, games: collab).collabGames == 1)
        #expect(build(ended, people: pair, games: collab, isCancelled: true).collabGames == 0)
    }

    @Test func aCollaborativeGameNeedsAnotherPlayerAtItsEnd() {
        let collab = [Builder.Game(id: g1, mode: .collaborative)]
        let end = [event(.gameEnded, 10, game: g1)]
        #expect(build(end, games: collab).collabGames == 0, "a solo game")
        #expect(build(end, people: people("me", "a", "b"), games: collab).collabGames == 1)

        var left = people("me", "pal")
        left[1].leftAt = at(5)
        #expect(build(end, people: left, games: collab).collabGames == 0)
        var joinedLater = people("me", "pal")
        joinedLater[1].joinedAt = at(15)
        #expect(build(end, people: joinedLater, games: collab).collabGames == 0)
    }

    @Test func fullCarIsACompetitiveGameWithThreePlayersAtItsEnd() {
        let end = [event(.gameEnded, 10, game: g1)]
        #expect(build(end, people: people("me", "a")).fullCarGames == 0)
        #expect(build(end, people: people("me", "a", "b")).fullCarGames == 1)
        #expect(build(end, people: people("me", "a", "b"), games: [Builder.Game(id: g1, mode: .collaborative)]).fullCarGames == 0)

        var left = people("me", "a", "b")
        left[2].leftAt = at(5)
        #expect(build(end, people: left).fullCarGames == 0)
        var joinedLater = people("me", "a", "b")
        joinedLater[2].joinedAt = at(15)
        #expect(build(end, people: joinedLater).fullCarGames == 0)
    }

    @Test func quickFiveIsFiveOwnFindsWithinTenMinutesBothEndsIncluded() {
        func run(_ last: TimeInterval, by user: String = "me", _ extra: [String: String] = [:]) -> Int {
            let finds = (0..<4).map { find("r\($0)", Double($0) * Self.minute) } + [find("r4", last, by: user, extra)]
            return build(finds + [event(.gameEnded, 5000, game: g1)], people: people("me", "you")).quickFiveGames
        }
        #expect(run(10 * Self.minute) == 1)
        #expect(run(10 * Self.minute + 0.001) == 0)
        #expect(run(5 * Self.minute, by: "you") == 0)
        #expect(run(5 * Self.minute, [PK.lateReplay: "true"]) == 0)
    }

    @Test func aPlateLoggedTwiceCountsOnceAtItsEarliestTime() {
        let finds = [find("r0", 0), find("r0", 60), find("r1", 120), find("r2", 180), find("r3", 240)]
        let facts = build(finds + [event(.gameEnded, 5000, game: g1)])
        #expect(facts.quickFiveGames == 0)
        #expect(facts.bestGameDayHaul == 4)
        // 25 hours after the first log, though only 23 after the second.
        let haul = build([
            find("r0", 0), find("r0", 2 * Self.hour), find("r1", 25 * Self.hour), event(.gameEnded, 100 * Self.hour, game: g1),
        ])
        #expect(haul.bestGameDayHaul == 1)
    }

    @Test func theDayHaulIsTheBestTwentyFourHoursOfOneGame() {
        func haul(_ last: TimeInterval) -> Int {
            build([find("a", 0), find("b", Self.hour), find("c", last), event(.gameEnded, 100 * Self.hour, game: g1)]).bestGameDayHaul
        }
        #expect(haul(24 * Self.hour) == 3)
        #expect(haul(24 * Self.hour + 0.001) == 2)
        // Two games are never added up.
        let two = build(
            [find("a", 0), find("b", 1), find("c", 2, game: g2), event(.gameEnded, 10, game: g1), event(.gameEnded, 10, game: g2)],
            games: [Builder.Game(id: g1, mode: .competitive), Builder.Game(id: g2, mode: .competitive)]
        )
        #expect(two.bestGameDayHaul == 2)
    }

    @Test func anUndoneFindIsNotInTheGamesHaul() {
        let facts = build([
            find("a", 0, id: "f1"), find("b", 1),
            event(.regionRemoved, 2, game: g1, [PK.regionId: "a", PK.removedDiscoveryEventId: "f1"]),
            event(.gameEnded, 10, game: g1),
        ])
        #expect(facts.bestGameDayHaul == 1)
    }

    @Test func aLongDayIsTwelveHoursUnderOneDeviceDay() {
        func long(_ gap: TimeInterval, _ day: String?) -> Int {
            let second = day.map { [PK.xpDayKey: $0] } ?? [:]
            return build([
                find("a", 0, [PK.xpDayKey: "2026-08-14"]), find("b", gap, second), event(.gameEnded, 100 * Self.hour, game: g1),
            ]).longDayGames
        }
        #expect(long(12 * Self.hour, "2026-08-14") == 1)
        #expect(long(12 * Self.hour - 0.001, "2026-08-14") == 0)
        #expect(long(13 * Self.hour, "2026-08-15") == 0)
        #expect(long(13 * Self.hour, nil) == 0)
    }

    // MARK: - Trip end

    @Test func aFamilyTripNeedsThreeOfMyFamilyAtTheEnd() {
        let end = [event(.tripEnded, 100)]
        let long = at(-5000)
        func trips(_ family: [String: Date], events: [TripActivityEvent]? = nil) -> Int {
            build(events ?? end, people: people("me", "a", "b"), family: family).familyTrips
        }
        #expect(trips(["me": long, "a": long, "b": long]) == 1)
        #expect(trips(["me": long, "a": long, "elsewhere": long]) == 0)
        #expect(trips(["a": long, "b": long, "c": long]) == 0)
        #expect(trips(["me": long, "a": long, "b": at(200)]) == 0, "joined the family after the trip")
        #expect(trips(["me": long, "a": long, "b": long], events: []) == 0, "the trip still runs")
    }

    @Test func allClearedNeedsTwoGamesAndEveryOneCleared() {
        let games = [Builder.Game(id: g1, mode: .competitive), Builder.Game(id: g2, mode: .collaborative)]
        let clear1 = event(.gameCompleted, 10, game: g1), clear2 = event(.gameCompleted, 20, game: g2)
        let end = event(.tripEnded, 100)
        #expect(build([clear1, clear2, end], games: games).tripsAllCleared == 1)
        #expect(build([clear1, end], games: games).tripsAllCleared == 0)
        #expect(build([clear1, end], games: [games[0]]).tripsAllCleared == 0)

        var late = people("pal", "me")
        late[1].role = .member
        late[1].joinedAt = at(15)
        #expect(build([clear1, clear2, end], people: late, games: games).tripsAllCleared == 0)
    }

    // MARK: - Results, and the server's copy

    /// The result of a Competitive game is the server's to decide (OD-17), however clear it looks here.
    @Test func competitiveResultsAreNeverWorkedOutOnThePhone() {
        var events: [TripActivityEvent] = []
        var games: [Builder.Game] = []
        for index in 0..<5 {
            let id = UUID()
            games.append(Builder.Game(id: id, mode: .competitive))
            for find in 0..<12 {
                events.append(self.find("r\(find)", Double(index * 1000 + find), game: id))
            }
            events.append(event(.gameEnded, Double(index * 1000 + 500), game: id))
        }
        events.append(event(.tripEnded, 9000))
        let facts = build(events, people: people("me", "you"), games: games)
        #expect(facts.bestGameDayHaul == 12)
        #expect(facts.photoFinishes == 0)
        #expect(facts.comebacks == 0)
        #expect(facts.bestWinStreak == 0)
        #expect(facts.flawlessTrips == 0)
        #expect(facts.gamesWonInTripBest == 0)
    }

    @Test func serverAndPhoneAreMergedSoNothingGoesDown() {
        let server = AchievementFacts(storedMap: [
            "voiceFinds": 7, "bestWinStreak": 3, "currentWinStreak": 9, "bestGameDayHaul": "5",
            "hoursSeen": ["4": true, "24": true, "7": false], "nightDays": ["2026-08-14": true, "junk": true],
        ] as [String: Any])
        #expect(server.bestWinStreak == 3)
        #expect(server.bestGameDayHaul == 0)
        #expect(server.hoursSeen == [4])
        #expect(server.nightDays == ["2026-08-14"])

        var local = AchievementFacts.empty
        local.voiceFinds = 2
        local.collabGames = 1
        local.hoursSeen = [23]
        let merged = server.merged(with: local)
        #expect(merged == local.merged(with: server))
        #expect(merged.voiceFinds == 7)
        #expect(merged.collabGames == 1)
        #expect(merged.bestWinStreak == 3)
        #expect(merged.hoursSeen == [4, 23])
        #expect(AchievementFacts(storedMap: nil) == .empty)
        #expect(AchievementFacts(storedMap: [1, 2]) == .empty)
    }

    @Test func theLocalHourComesFromTheSameCalendarAsTheDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        // 2026-08-14 03:05 UTC is 23:05 the evening before in New York.
        let date = Date(timeIntervalSince1970: 1_786_676_700)
        #expect(LocalHourKey.key(for: date, calendar: calendar) == "23")
        #expect(LocalHourKey.key(for: date.addingTimeInterval(3600), calendar: calendar) == "0")
    }
}
