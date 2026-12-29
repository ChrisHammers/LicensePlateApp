//
//  AchievementFactsLocalBuilder.swift
//  LicensePlateApp
//
//  Works out this player's achievement facts from the trips stored on this phone, so they count
//  offline and for a child who never reaches the server. Pure. Rule by rule the same as
//  `findFacts`, `gameEndFacts` and `tripEndFacts` in `functions/src/achievementFactsCore.ts`; the
//  result is merged with the server's facts and never replaces them.
//
//  NOT worked out here: photo finishes, comebacks, the win streak, flawless trips and games won in a
//  trip. They need the RESULT of a Competitive game, and this phone cannot know it: another player's
//  finds may still be waiting on that player's phone. Competitive results are server-decided
//  (§3.1.1 item 25, OD-17: withheld until decided, never shown and then refused), like `first_win`.
//

import Foundation

enum AchievementFactsLocalBuilder {

    struct Game: Sendable {
        var id: UUID
        var mode: GameMode
    }

    struct Trip: Sendable {
        var isCancelled: Bool
        var participants: [TripParticipant]
        var games: [Game]
        var events: [TripActivityEvent]
    }

    static let quickFiveFinds = 5
    static let quickFiveWindowMs = 10 * 60 * 1000
    static let dayHaulWindowMs = 24 * 60 * 60 * 1000
    static let longDayGapMs = 12 * 60 * 60 * 1000
    static let fullCarMinMembers = 3
    /// A solo game is collaborative too, and nobody was there to play with.
    static let collabMinMembers = 2
    static let familyTripMinMembers = 3
    static let allClearedMinGames = 2
    /// 22:00 to 03:59, phone time.
    static let nightHours: Set<Int> = [22, 23, 0, 1, 2, 3]

    /// - Parameter familyJoinedAt: when each member of the player's family (the player included) joined it.
    static func build(
        userId: String,
        trips: [Trip],
        familyJoinedAt: [String: Date] = [:]
    ) -> AchievementFacts {
        var facts = AchievementFacts.empty
        guard !userId.isEmpty else { return facts }
        for trip in trips {
            let events = trip.events.sorted {
                $0.timestamp != $1.timestamp ? $0.timestamp < $1.timestamp : $0.id < $1.id
            }
            addFinds(userId: userId, events: events, to: &facts)
            guard !trip.isCancelled else { continue }
            addGameEnds(userId: userId, trip: trip, events: events, to: &facts)
            addTripEnd(userId: userId, trip: trip, events: events, familyJoinedAt: familyJoinedAt, to: &facts)
        }
        return facts
    }

    // MARK: - Finds

    /// One fact per paid find: the first of each plate in each game. An undone find stays counted.
    private static func addFinds(userId: String, events: [TripActivityEvent], to facts: inout AchievementFacts) {
        var paid = Set<String>()
        for event in events {
            guard event.kind == .regionFound
                    || (event.kind == .discoveryRejected && ProgressionLocalEngine.serverRejectionPaysFind(event)),
                  let payload = event.payload,
                  (payload[TripActivityEventPayloadKey.participantId] ?? event.actorId) == userId,
                  let gameId = payload[TripActivityEventPayloadKey.gameInstanceId],
                  let regionId = payload[TripActivityEventPayloadKey.regionId], !regionId.isEmpty,
                  paid.insert("\(gameId)|\(regionId)").inserted
            else { continue }

            if payload[TripActivityEventPayloadKey.inputMethod] == FoundRegion.InputMethod.voice.rawValue {
                facts.voiceFinds += 1
            }
            if let hour = payload[TripActivityEventPayloadKey.xpLocalHour].flatMap(LocalHourKey.hour(from:)) {
                facts.hoursSeen.insert(hour)
                if nightHours.contains(hour), let day = dayKey(of: payload) {
                    facts.nightDays.insert(day)
                }
            }
        }
    }

    private static func dayKey(of payload: [String: String]?) -> String? {
        guard let day = payload?[TripActivityEventPayloadKey.xpDayKey], ScopeCalendarDay.isWellFormed(day) else {
            return nil
        }
        return day
    }

    // MARK: - Game ends

    private static func addGameEnds(
        userId: String,
        trip: Trip,
        events: [TripActivityEvent],
        to facts: inout AchievementFacts
    ) {
        // Only the first end of a game counts.
        var endByGame: [UUID: Date] = [:]
        for event in events where event.kind == .gameEnded {
            guard let gameId = gameId(of: event), endByGame[gameId] == nil else { continue }
            endByGame[gameId] = event.timestamp
        }
        guard !endByGame.isEmpty else { return }

        let discoveries = TripActivityEventDiscoveryReplay.replay(events: events, gameInstanceFilter: nil).discoveries
        let dayKeyByEventId = Dictionary(
            events.lazy.filter { $0.kind == .regionFound }.map { ($0.id, dayKey(of: $0.payload)) },
            uniquingKeysWith: { first, _ in first }
        )

        for game in trip.games {
            guard let endedAt = endByGame[game.id] else { continue }
            let members = memberIds(of: trip, at: endedAt)
            guard members.contains(userId) else { continue }

            if game.mode == .collaborative, members.count >= collabMinMembers { facts.collabGames += 1 }
            if game.mode == .competitive, members.count >= fullCarMinMembers { facts.fullCarGames += 1 }

            // `discoveries` is in discovery order, so a plate logged twice keeps its earliest time.
            // A late find (FR-28h) is no part of the game's outcome; one after the end will be late.
            var seen = Set<String>()
            let own = discoveries.filter {
                $0.gameInstanceId == game.id && $0.participantId == userId && !$0.isLateReplay
                    && $0.discoveredAt <= endedAt && seen.insert($0.targetId).inserted
            }
            let times = own.map { milliseconds($0.discoveredAt) }
            if mostFinds(in: times, windowMs: quickFiveWindowMs) >= quickFiveFinds { facts.quickFiveGames += 1 }
            facts.bestGameDayHaul = max(facts.bestGameDayHaul, mostFinds(in: times, windowMs: dayHaulWindowMs))

            var firstOfDay: [String: Int] = [:]
            let hasLongDay = zip(own, times).contains { find, time in
                guard let day = dayKeyByEventId[find.id] ?? nil else { return false }
                guard let first = firstOfDay[day] else {
                    firstOfDay[day] = time
                    return false
                }
                return time - first >= longDayGapMs
            }
            if hasLongDay { facts.longDayGames += 1 }
        }
    }

    /// Most finds in any window of `windowMs`, both ends included. `times` ascending.
    static func mostFinds(in times: [Int], windowMs: Int) -> Int {
        var best = 0
        var start = 0
        for end in times.indices {
            while times[end] - times[start] > windowMs { start += 1 }
            best = max(best, end - start + 1)
        }
        return best
    }

    // MARK: - Trip end

    private static func addTripEnd(
        userId: String,
        trip: Trip,
        events: [TripActivityEvent],
        familyJoinedAt: [String: Date],
        to facts: inout AchievementFacts
    ) {
        guard let endedAt = events.first(where: { $0.kind == .tripEnded })?.timestamp else { return }
        let members = memberIds(of: trip, at: endedAt)
        guard members.contains(userId) else { return }

        // Someone who joined the family after the trip was no relative at its end.
        let relatives = members.filter { familyJoinedAt[$0].map { $0 <= endedAt } ?? false }
        if relatives.contains(userId), relatives.count >= familyTripMinMembers { facts.familyTrips += 1 }

        // A member who joined after a game was completed was not paid for it and does not have it.
        let cleared = Set(events.filter {
            $0.kind == .gameCompleted && memberIds(of: trip, at: $0.timestamp).contains(userId)
        }.compactMap { gameId(of: $0) })
        if trip.games.count >= allClearedMinGames, trip.games.allSatisfy({ cleared.contains($0.id) }) {
            facts.tripsAllCleared += 1
        }
    }

    // MARK: - Helpers

    /// Who was on the trip at `date`. The owner made the trip, whatever clock wrote `joinedAt`.
    private static func memberIds(of trip: Trip, at date: Date) -> Set<String> {
        Set(trip.participants.filter { participant in
            (participant.role == .owner || participant.joinedAt <= date)
                && (participant.leftAt.map { $0 > date } ?? true)
        }.map(\.userId))
    }

    private static func gameId(of event: TripActivityEvent) -> UUID? {
        event.payload?[TripActivityEventPayloadKey.gameInstanceId].flatMap(UUID.init(uuidString:))
    }

    /// Whole milliseconds, as the server compares them. The small addend keeps x.005 s at 5 ms.
    private static func milliseconds(_ date: Date) -> Int {
        Int((date.timeIntervalSince1970 * 1000 + 0.001).rounded(.down))
    }
}
