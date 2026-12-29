//
//  PlayerScopeFacts.swift
//  LicensePlateApp
//
//  What one player has been credited with, once per thing: which states and provinces, which finished
//  games, full clears, streak days and so on. The set the achievements count from.
//
//  `LifetimeFoundRegions` generalised, with no new store (OD-16, local first):
//    * server: the keys of `user_progression.appliedProgressionScopes`, so it follows the account;
//    * device: the player's own non-voided XP ledger rows, turned into the SAME key the server writes
//      for that award (`XpServerScopeKey.achievementScopes(for:)`), so it moves during a trip, works
//      offline and for a child who never reaches the server. One award on both sides is one key.
//  Swift twin of `functions/src/progressionScopeReaders.ts`; a key of any other shape is ignored.
//
//  Only on the server (no local row, `XpReasonCode.serverDecidedCompletion`): Competitive places and
//  winning the trip. They depend on other players' finds, so they count once the server has decided.
//

import Foundation

struct PlayerScopeFacts: Equatable, Sendable {
    private(set) var foundRegionIds: Set<String> = []
    private(set) var endedGameIds: Set<String> = []
    private(set) var fullClearGameIds: Set<String> = []
    private(set) var wonTripIds: Set<String> = []
    private(set) var sharedRecapTripIds: Set<String> = []
    private(set) var streakDays: Set<String> = []
    private(set) var findDays: Set<String> = []
    private(set) var firstFinderKeys: Set<String> = []
    private(set) var podiumKeys: Set<String> = []
    /// Different regions of each trip.
    private(set) var regionIdsByTrip: [String: Set<String>] = [:]

    static let empty = PlayerScopeFacts()

    private init() {}

    init(userId: String, ledgerEvents: [XpLedgerEvent], serverScopeKeys: Set<String>) {
        guard !userId.isEmpty else { return }
        for key in serverScopeKeys { insert(key, userId: userId) }
        for row in ledgerEvents where row.userId == userId && row.status != .voided {
            for key in XpServerScopeKey.achievementScopes(for: row) { insert(key, userId: userId) }
        }
    }

    private mutating func insert(_ key: String, userId: String) {
        let parts = key.split(separator: "|", omittingEmptySubsequences: false)
        switch parts.count {
        case 4:
            // <name>|v1|<uid>|<value>
            guard parts[1] == "v1", parts[2] == userId, !parts[3].isEmpty else { return }
            let value = String(parts[3])
            switch parts[0] {
            case "lifetime_unique_region": foundRegionIds.insert(value)
            case "game_ended": endedGameIds.insert(value)
            case "game_full_clear": fullClearGameIds.insert(value)
            case "trip_competitive_first": wonTripIds.insert(value)
            case "recap_shared": sharedRecapTripIds.insert(value)
            case "return_streak_daily": streakDays.insert(value)
            case "first_find_of_day": findDays.insert(value)
            default: break
            }
        case 5:
            // competitive_place|<1..3>|v1|<uid>|<gameId>
            guard parts[0] == "competitive_place", ["1", "2", "3"].contains(parts[1]),
                  parts[2] == "v1", parts[3] == userId else { return }
            podiumKeys.insert(key)
        case 7:
            // xp_scope|v1|<uid>|<sessionId>|<gameId>|<regionId>|<kind>
            guard parts[0] == "xp_scope", parts[1] == "v1", parts[2] == userId else { return }
            switch parts[6] {
            case "base_region_discovery":
                regionIdsByTrip[String(parts[3]), default: []].insert(String(parts[5]))
            case "competitive_first_finder":
                firstFinderKeys.insert(key)
            default: break
            }
        default:
            break
        }
    }

    // MARK: - Counted from the keys

    /// How many of `regionIds` the player has found at least once, ever; nil counts every region.
    func foundCount(of regionIds: [String]?) -> Int {
        guard let regionIds else { return foundRegionIds.count }
        return foundRegionIds.intersection(regionIds).count
    }

    /// Most different regions in one trip.
    var bestTripRegionCount: Int {
        regionIdsByTrip.values.map(\.count).max() ?? 0
    }

    /// Most countries in one trip: the prefix of the region id, `us` of `us-ca`.
    var bestTripCountryCount: Int {
        regionIdsByTrip.values.map { regions in
            Set(regions.compactMap { id -> Substring? in
                guard let dash = id.firstIndex(of: "-"), dash != id.startIndex else { return nil }
                return id[..<dash]
            }).count
        }.max() ?? 0
    }

    /// Whether ONE trip has a region of every group.
    func hasTrip(withRegionOfEvery groups: [[String]]) -> Bool {
        guard !groups.isEmpty else { return false }
        return regionIdsByTrip.values.contains { regions in
            groups.allSatisfy { !regions.isDisjoint(with: $0) }
        }
    }

    /// Streak XP is paid from streak day 2, so N paid days in a row are a streak of N + 1.
    var bestReturnStreak: Int {
        let days = Set(streakDays.compactMap(ScopeCalendarDay.dayNumber))
        var best = 0
        for day in days where !days.contains(day - 1) {
            var length = 1
            while days.contains(day + length) { length += 1 }
            best = max(best, length)
        }
        return best > 0 ? best + 1 : 0
    }

    var daysPlayed: Int {
        findDays.filter { ScopeCalendarDay.dayNumber($0) != nil }.count
    }

    /// How many of Dec–Feb, Mar–May, Jun–Aug, Sep–Nov hold at least one find, in any year.
    var seasonsPlayed: Int {
        Set(findDays.compactMap { key -> Int? in
            guard ScopeCalendarDay.dayNumber(key) != nil, let month = Int(key.dropFirst(5).prefix(2)) else { return nil }
            return (month % 12) / 3
        }).count
    }
}

/// `yyyy-MM-dd` day keys as the server reads them.
nonisolated enum ScopeCalendarDay {

    /// Shape only, as `normalizeXpDayKey`.
    static func isWellFormed(_ key: String) -> Bool {
        let bytes = Array(key.utf8)
        guard bytes.count == 10 else { return false }
        return bytes.enumerated().allSatisfy { index, byte in
            index == 4 || index == 7 ? byte == UInt8(ascii: "-") : (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
        }
    }

    /// Days since 1970 of a real calendar day; nil for anything else (`2026-02-30`).
    static func dayNumber(_ key: String) -> Int? {
        guard isWellFormed(key),
              let year = Int(key.prefix(4)),
              let month = Int(key.dropFirst(5).prefix(2)), (1...12).contains(month),
              let day = Int(key.suffix(2))
        else { return nil }
        let isLeap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
        let lengths = [31, isLeap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        guard (1...lengths[month - 1]).contains(day) else { return nil }
        // Days before the year, counted from year 0 with the Gregorian leap rule.
        let before = year - 1
        let yearDays = before * 365 + before / 4 - before / 100 + before / 400
        return yearDays + lengths.prefix(month - 1).reduce(0, +) + day - 719_163
    }
}
