//
//  AchievementFacts.swift
//  LicensePlateApp
//
//  `user_progression/{uid}.achievementFacts`: what an achievement needs that neither a counter nor
//  an `appliedProgressionScopes` key already says. Swift twin of `AchievementFacts` in
//  `functions/src/achievementFactsCore.ts`. The server's copy and the one this phone works out from
//  its own trips (`AchievementFactsLocalBuilder`) are merged so that no number ever goes down (OD-17).
//

import Foundation

struct AchievementFacts: Equatable, Sendable {
    var voiceFinds = 0
    var photoFinishes = 0
    var comebacks = 0
    var fullCarGames = 0
    var collabGames = 0
    var quickFiveGames = 0
    var longDayGames = 0
    var flawlessTrips = 0
    var familyTrips = 0
    var tripsAllCleared = 0
    var bestGameDayHaul = 0
    var gamesWonInTripBest = 0
    var bestWinStreak = 0
    /// Phone-local hours 0...23 with at least one find.
    var hoursSeen: Set<Int> = []
    /// Device day keys with at least one find in a night hour.
    var nightDays: Set<String> = []

    static let empty = AchievementFacts()

    private static let numbers: [(name: String, path: WritableKeyPath<AchievementFacts, Int>)] = [
        ("voiceFinds", \.voiceFinds),
        ("photoFinishes", \.photoFinishes),
        ("comebacks", \.comebacks),
        ("fullCarGames", \.fullCarGames),
        ("collabGames", \.collabGames),
        ("quickFiveGames", \.quickFiveGames),
        ("longDayGames", \.longDayGames),
        ("flawlessTrips", \.flawlessTrips),
        ("familyTrips", \.familyTrips),
        ("tripsAllCleared", \.tripsAllCleared),
        ("bestGameDayHaul", \.bestGameDayHaul),
        ("gamesWonInTripBest", \.gamesWonInTripBest),
        ("bestWinStreak", \.bestWinStreak),
    ]

    /// Highest of each number, union of each set.
    func merged(with other: AchievementFacts) -> AchievementFacts {
        var out = self
        for (_, path) in Self.numbers {
            out[keyPath: path] = max(self[keyPath: path], other[keyPath: path])
        }
        out.hoursSeen.formUnion(other.hoursSeen)
        out.nightDays.formUnion(other.nightDays)
        return out
    }

    // MARK: - The stored map

    /// Absent or malformed fields read as zero / empty.
    init(storedMap raw: Any?) {
        self.init()
        guard let data = raw as? [String: Any] else { return }
        for (name, path) in Self.numbers {
            self[keyPath: path] = max(0, (data[name] as? NSNumber)?.intValue ?? 0)
        }
        hoursSeen = Set(Self.markedKeys(data["hoursSeen"]).compactMap(LocalHourKey.hour(from:)))
        nightDays = Set(Self.markedKeys(data["nightDays"]).filter(ScopeCalendarDay.isWellFormed))
    }

    init() {}

    private static func markedKeys(_ raw: Any?) -> [String] {
        guard let map = raw as? [String: Any] else { return [] }
        return map.filter { ($0.value as? Bool) == true }.map(\.key)
    }
}

/// The phone's local hour as the `xpLocalHour` payload value: "0"..."23", no leading zero. Mirrors
/// `normalizeXpLocalHour` in `functions/src/xpDayKey.ts`.
nonisolated enum LocalHourKey {
    static func key(for date: Date, calendar: Calendar = .current) -> String {
        String(calendar.component(.hour, from: date))
    }

    static func hour(from key: String) -> Int? {
        guard let hour = Int(key), (0...23).contains(hour), String(hour) == key else { return nil }
        return hour
    }
}
