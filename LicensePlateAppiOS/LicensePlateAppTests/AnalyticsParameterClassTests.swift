//
//  AnalyticsParameterClassTests.swift
//  LicensePlateAppTests
//
//  COPPA F-62 slice S2 (v4 FR-102(f)): an adversarial pin on the firebase_analytics
//  channel's declared classes. Every parameter key `AnalyticsService.Event.parameters` can
//  send (read from the source via #filePath, plus the deep-link allowlist) must appear in
//  this hand-typed table with a PIClass the channel declares. A new key fails until someone
//  classifies it here; a name, username, avatar or email key fails outright.
//
//  Classification: error descriptions and reasons are free text; build info is device
//  data; paywall packages and limits are purchase history; family and invite ids are
//  persistent identifiers; everything else (ids of trips, games and catalog items,
//  counts, flags, screens and settings) describes app use and is gameplay content.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct AnalyticsParameterClassTests {

    static let freeTextKeys: Set<String> = [
        "context", "error", "error_code", "error_domain", "error_summary", "error_type", "reason",
    ]
    static let deviceIdKeys: Set<String> = [
        "app_build", "app_version", "client_compat",
    ]
    static let purchaseHistoryKeys: Set<String> = [
        "active_trip_limit", "package_id", "saved_trip_limit", "tier",
    ]
    static let gameplayContentKeys: Set<String> = [
        "accepted_region_find_count", "achievement_id", "achievements_enabled",
        "active_trip_count", "already_claimed", "already_synced_count", "attempt_count",
        "avatar_id", "avatar_variant_id", "background_id", "badge_id", "candidate_count", "category", "change_surface", "choice", "coalesced",
        "combined_game_count", "combined_game_types", "combined_primary_game_type",
        "competitive_first_place_finishes", "completed_trip_count", "config_lock_reason",
        "config_locked", "cosmetic_id", "current_streak", "day_key", "delta", "discovery_id",
        "dropped_param_count", "edit_policy", "elapsed_ms", "eligible", "entire_family_trip_count",
        "event_id", "event_kind", "event_name", "family_only_trip_count", "feature", "filter_key",
        "filter_value", "flow_variant", "friends_only_trip_count", "game_count",
        "game_instance_id", "game_lifecycle_state", "game_mode", "game_modes",
        "game_order_in_trip", "game_payload_type", "game_payload_version", "game_type",
        "game_types", "gate_kind", "grant_ledger_mismatch", "granted", "group_ids",
        "has_open_provisional", "has_pending_local_progression", "has_received_grant_snapshot",
        "has_teams", "hour", "hours", "input_method", "invite_game_count",
        "invite_trip_id", "kind", "last_step_id", "line_count", "local_only", "lock_reason", "method",
        "mixed_friends_family_trip_count", "mode", "new_value", "offline", "old_value",
        "open_provisional_xp", "outcome", "participant_count", "participant_count_after_join",
        "participant_id_length", "pending_local_xp_delta", "pending_steps", "previous_streak",
        "progress", "progression_trigger_confirmed", "query_type", "rank_level",
        "rank_progression_enabled", "rarity", "recently_accepted_count", "recorded_count",
        "rejected_count", "remaining_game_count", "ring_id", "risk_flags", "saved_trip_count", "screen_class",
        "screen_name", "server_rejection_event_id", "server_total_xp", "session_id", "setting_key",
        "settle_wait_ms", "sort_key", "source", "source_mix", "step_id", "step_index", "surface",
        "target_id", "team_count_after_join", "timeout_seconds", "total_xp",
        "trip_active_game_count", "trip_name_length", "trip_participant_count", "trip_session_id",
        "trip_source", "trip_status", "type", "unlock_source", "user_id_length",
        "verified_grant_sum", "visual_band_size", "xp_per_rank_level",
    ]

    /// The deep-link parameters `deepLinkOpened` forwards (`deepLinkAllowedParamKeys`), and
    /// `invite_id`, the same invite id under its snake-case event key.
    static let persistentIdentifierKeys: Set<String> = ["familyId", "inviteId", "invite_id"]

    static let groups: [(PIClass, Set<String>)] = [
        (.freeText, freeTextKeys),
        (.deviceId, deviceIdKeys),
        (.purchaseHistory, purchaseHistoryKeys),
        (.gameplayContent, gameplayContentKeys),
        (.persistentIdentifier, persistentIdentifierKeys),
    ]

    static var classByKey: [String: PIClass] {
        groups.reduce(into: [:]) { table, group in
            for key in group.1 { table[key] = group.0 }
        }
    }

    /// Keys that name a person or reach one. Compared lowercased with underscores removed.
    static let forbiddenNormalizedKeys: Set<String> = [
        "username", "name", "avatar", "email", "displayname", "firstname", "lastname", "fullname",
        "phone", "phonenumber",
    ]

    static func isForbidden(_ key: String) -> Bool {
        let normalized = key.lowercased().replacingOccurrences(of: "_", with: "")
        return forbiddenNormalizedKeys.contains(normalized) || normalized.contains("email")
    }

    /// Every parameter key the event catalog can send, read from the source.
    static func scannedKeys() throws -> Set<String> {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("LicensePlateApp/Services/AnalyticsService.swift")
        let source = try String(contentsOf: url, encoding: .utf8)
        let start = try #require(source.range(of: "        var parameters: [String: Any]? {"))
        let end = try #require(source.range(of: "// MARK: - Logging", range: start.upperBound..<source.endIndex))
        let region = String(source[start.lowerBound..<end.lowerBound])
        var keys = Set(captures(#"(?:\[|,|^)\s*"([a-z0-9_]+)"\s*:"#, in: region))
        keys.formUnion(captures(#"\["([a-z0-9_]+)"\]\s*="#, in: region))
        // Parameters whose key is a variable: the deep-link pass-through.
        #expect(region.contains("paramsDict[key] = value"), "the deep-link pass-through moved; re-check this scan")
        let allowlist = try #require(
            captures(#"deepLinkAllowedParamKeys: Set<String> = \[([^\]]*)\]"#, in: source).first
        )
        keys.formUnion(captures(#""([A-Za-z0-9_]+)""#, in: allowlist))
        return keys
    }

    static func captures(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range(at: 1), in: text).map { String(text[$0]) }
        }
    }

    @Test func groupsAreDisjoint() {
        let total = Self.groups.reduce(0) { $0 + $1.1.count }
        #expect(Self.classByKey.count == total, "a key is classified twice")
    }

    @Test func everySentKeyIsClassifiedAndNothingElse() throws {
        let scanned = try Self.scannedKeys()
        #expect(scanned.count > 50, "the parameter scan found too few keys; it is broken")
        let classified = Set(Self.classByKey.keys)
        #expect(scanned.subtracting(classified).isEmpty, "unclassified: \(scanned.subtracting(classified).sorted())")
        #expect(classified.subtracting(scanned).isEmpty, "stale: \(classified.subtracting(scanned).sorted())")
    }

    @Test func everyClassIsDeclaredByTheAnalyticsChannel() {
        for (key, piClass) in Self.classByKey {
            #expect(FirebaseAnalyticsChannel.declaredClasses.contains(piClass), "\(key): \(piClass.rawValue)")
        }
    }

    @Test func noKeyNamesOrReachesAPerson() throws {
        for key in try Self.scannedKeys().union(Self.classByKey.keys) {
            #expect(!Self.isForbidden(key), "\(key)")
        }
    }

    @Test func theForbiddenCheckCatchesTheObviousKeys() {
        for key in ["userName", "username", "user_name", "avatar", "email", "parent_email", "name", "display_name"] {
            #expect(Self.isForbidden(key), "\(key)")
        }
        for key in ["avatar_id", "screen_name", "event_name", "trip_name_length"] {
            #expect(!Self.isForbidden(key), "\(key)")
        }
    }

    /// Free-text keys the S1 sanitizer does NOT give the free-text pass: they get only the
    /// structural scrub, on purpose (design risk 10). Pinned so a new free-text key has to
    /// choose one or the other here.
    static let structurallyScrubbedOnlyFreeTextKeys: Set<String> = [
        "context", "error_code", "error_domain", "error_type", "reason",
    ]

    /// Every key the S1 sanitizer treats as free text is classified as free text here, and
    /// every free-text key is either one of those or knowingly structurally scrubbed only.
    @Test func sanitizerFreeTextKeysAreFreeText() {
        for key in EgressTextSanitizer.freeTextParameterKeys {
            #expect(Self.classByKey[key] == .freeText, "\(key)")
        }
        #expect(Self.freeTextKeys.subtracting(EgressTextSanitizer.freeTextParameterKeys) == Self.structurallyScrubbedOnlyFreeTextKeys)
    }
}
