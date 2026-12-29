//
//  ProgressionCatalogLoader.swift
//  LicensePlateApp
//
//  Loads bundled progression catalog JSON, validates, and merges presentation overrides.
//

import Foundation
import OSLog

enum ProgressionCatalogValidationResult: Equatable, Sendable {
    case valid
    case invalid(reason: String)
}

enum ProgressionCatalogValidator {

    private static let maxXpReward = 10_000
    private static let maxGoal = 100_000

    static func validate(_ catalog: ProgressionCatalog) -> ProgressionCatalogValidationResult {
        guard ProgressionCatalog.supportedSchemaVersions.contains(catalog.schemaVersion) else {
            return .invalid(reason: "unsupported_schema_version")
        }
        if let reason = validateAchievements(catalog.achievements) { return .invalid(reason: reason) }
        if let reason = validateRankLadder(catalog.rankLadder) { return .invalid(reason: reason) }
        if let reason = validateXpToast(catalog.xpToast) { return .invalid(reason: reason) }
        return .valid
    }

    static func validateXpToastOverride(_ xpToast: ProgressionCatalogXpToast) -> ProgressionCatalogValidationResult {
        if let reason = validateXpToast(xpToast) { return .invalid(reason: reason) }
        return .valid
    }

    private static func validateXpToast(_ xpToast: ProgressionCatalogXpToast) -> String? {
        if xpToast.burstDurationSeconds < 1 || xpToast.burstDurationSeconds > 30 {
            return "xp_toast_burst_duration_out_of_range"
        }
        if xpToast.groups.isEmpty {
            return "xp_toast_groups_empty"
        }
        var seenIds = Set<String>()
        for group in xpToast.groups {
            if group.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "xp_toast_group_id_empty"
            }
            if !seenIds.insert(group.id).inserted {
                return "xp_toast_group_duplicate_id"
            }
            if group.titleKeySingle.isEmpty || group.titleKeyMulti.isEmpty {
                return "xp_toast_group_title_key_empty"
            }
            if let xpReward = group.xpReward, xpReward < 0 || xpReward > 10_000 {
                return "xp_toast_group_xp_reward_out_of_range"
            }
            if let minStreak = group.minStreakForXpReward, minStreak < 1 {
                return "xp_toast_group_min_streak_for_xp_reward_out_of_range"
            }
        }
        return nil
    }

    static func validatePresentationOverride(_ presentation: ProgressionCatalogPresentation) -> ProgressionCatalogValidationResult {
        .valid
    }

    private static func validateAchievements(_ achievements: [ProgressionCatalogAchievement]) -> String? {
        var seenIds = Set<String>()
        for achievement in achievements {
            if achievement.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "achievement_id_empty"
            }
            if !seenIds.insert(achievement.id).inserted {
                return "achievement_duplicate_id"
            }
            if achievement.titleKey.isEmpty || achievement.detailKey.isEmpty {
                return "achievement_localization_key_empty"
            }
            if achievement.icon.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "achievement_icon_empty"
            }
            if achievement.goal < 1 || achievement.goal > maxGoal {
                return "achievement_goal_out_of_range"
            }
            if achievement.xpReward < 0 || achievement.xpReward > maxXpReward {
                return "achievement_xpReward_out_of_range"
            }
            if ProgressionCatalogAchievementEvaluator.deferredEvaluators.contains(achievement.evaluator),
               !achievement.hidden {
                return "achievement_deferred_evaluator_must_be_hidden"
            }
            if let regionIds = achievement.regionIds,
               let unknown = regionIds.first(where: { id in !PlateRegion.all.contains { $0.id == id } }) {
                return "achievement_region_unknown:\(unknown)"
            }
            if let item = achievement.item, let reason = validateItem(item) {
                return "achievement_\(reason)"
            }
        }
        return nil
    }

    private static func validateItem(_ item: ProgressionCatalogItemRef) -> String? {
        if item.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "item_id_empty"
        }
        if !ProgressionItemRegistry.exists(kind: item.kind, id: item.id) {
            return "item_unknown:\(item.kind.rawValue)/\(item.id)"
        }
        return nil
    }

    private static func validateRankLadder(_ ladder: ProgressionCatalogRankLadder) -> String? {
        guard !ladder.ranks.isEmpty else { return "rank_ladder_empty" }

        var seenLevels = Set<Int>()
        var previousThreshold = -1

        for rank in ladder.ranks.sorted(by: { $0.level < $1.level }) {
            if rank.level < 1 {
                return "rank_level_invalid"
            }
            if !seenLevels.insert(rank.level).inserted {
                return "rank_duplicate_level"
            }
            if rank.titleKey.isEmpty {
                return "rank_title_key_empty"
            }
            if rank.xpRequired < 0 {
                return "rank_xpRequired_negative"
            }
            if rank.xpRequired <= previousThreshold {
                return "rank_xpRequired_not_increasing"
            }
            previousThreshold = rank.xpRequired

            for unlock in rank.unlocks {
                if unlock.titleKey.isEmpty {
                    return "rank_unlock_title_key_empty"
                }
                if unlock.icon.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return "rank_unlock_icon_empty"
                }
                if let item = unlock.item, let reason = validateItem(item) {
                    return "rank_unlock_\(reason)"
                }
            }
        }

        guard ladder.ranks.contains(where: { $0.level == 1 && $0.xpRequired == 0 }) else {
            return "rank_level_one_must_start_at_zero_xp"
        }

        return nil
    }
}

/// Why a catalog could not be used, e.g. `decode_failed:achievements.3.evaluator` or a validator reason.
struct ProgressionCatalogLoadError: Error {
    let reason: String
}

enum ProgressionCatalogLoader {

    static let bundledResourceName = "ProgressionCatalog.v1"
    static let bundledResourceExtension = "json"

    private static let logger = Logger(subsystem: "com.HammersTech.LicensePlateApp", category: "ProgressionCatalog")

    /// Loads and validates bundled JSON. On any failure logs the reason, stops a DEBUG build, and
    /// in release falls back to the minimal `bundledDefault`.
    static func loadBundled(bundle: Bundle = .main) -> ProgressionCatalog {
        do {
            return try loadBundledOrThrow(bundle: bundle)
        } catch {
            let reason = (error as? ProgressionCatalogLoadError)?.reason ?? String(describing: error)
            logger.error("bundled catalog rejected, using the minimal fallback: \(reason, privacy: .public)")
            assertionFailure("Bundled progression catalog rejected: \(reason)")
            return .bundledDefault
        }
    }

    /// Loads and validates bundled JSON without the fallback.
    static func loadBundledOrThrow(bundle: Bundle = .main) throws -> ProgressionCatalog {
        guard let url = bundle.url(
            forResource: bundledResourceName,
            withExtension: bundledResourceExtension
        ) else {
            throw ProgressionCatalogLoadError(reason: "file_missing")
        }
        guard let data = try? Data(contentsOf: url) else {
            throw ProgressionCatalogLoadError(reason: "file_unreadable")
        }
        return try decode(data)
    }

    /// Decodes JSON data and validates; throws `ProgressionCatalogLoadError`.
    static func decode(_ data: Data) throws -> ProgressionCatalog {
        let catalog: ProgressionCatalog
        do {
            catalog = try JSONDecoder().decode(ProgressionCatalog.self, from: data)
        } catch {
            throw ProgressionCatalogLoadError(reason: "decode_failed:\(decodingPath(of: error))")
        }
        if case .invalid(let reason) = ProgressionCatalogValidator.validate(catalog) {
            throw ProgressionCatalogLoadError(reason: reason)
        }
        return catalog
    }

    /// Where in the JSON decoding stopped, e.g. `rankLadder.ranks.4.unlocks.0.kind`; empty for the root.
    private static func decodingPath(of error: Error) -> String {
        let path: [CodingKey]
        switch error as? DecodingError {
        case .dataCorrupted(let context)?, .typeMismatch(_, let context)?, .valueNotFound(_, let context)?:
            path = context.codingPath
        case .keyNotFound(let key, let context)?:
            path = context.codingPath + [key]
        default:
            path = []
        }
        return path.map { $0.intValue.map(String.init) ?? $0.stringValue }.joined(separator: ".")
    }

    /// Merges optional presentation-only and xpToast Remote Config JSON into bundled catalog.
    /// Achievements and rank ladder always come from `bundled`; invalid override JSON is ignored.
    static func merge(
        bundled: ProgressionCatalog,
        presentationOverrideJSON: String?,
        xpToastOverrideJSON: String? = nil
    ) -> ProgressionCatalog {
        var merged = mergePresentation(bundled: bundled, presentationOverrideJSON: presentationOverrideJSON)
        merged = mergeXpToast(bundled: merged, xpToastOverrideJSON: xpToastOverrideJSON)
        return merged
    }

    static func merge(
        bundled: ProgressionCatalog,
        presentationOverrideJSON: String?
    ) -> ProgressionCatalog {
        merge(bundled: bundled, presentationOverrideJSON: presentationOverrideJSON, xpToastOverrideJSON: nil)
    }

    private static func mergePresentation(
        bundled: ProgressionCatalog,
        presentationOverrideJSON: String?
    ) -> ProgressionCatalog {
        guard let presentationOverrideJSON,
              !presentationOverrideJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let data = presentationOverrideJSON.data(using: .utf8),
              let override = try? JSONDecoder().decode(ProgressionCatalogPresentation.self, from: data),
              case .valid = ProgressionCatalogValidator.validatePresentationOverride(override)
        else {
            return bundled
        }

        var merged = bundled
        merged.presentation = override
        return merged
    }

    private static func mergeXpToast(
        bundled: ProgressionCatalog,
        xpToastOverrideJSON: String?
    ) -> ProgressionCatalog {
        guard let xpToastOverrideJSON,
              !xpToastOverrideJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let data = xpToastOverrideJSON.data(using: .utf8),
              let override = try? JSONDecoder().decode(ProgressionCatalogXpToast.self, from: data),
              case .valid = ProgressionCatalogValidator.validateXpToastOverride(override)
        else {
            return bundled
        }

        var merged = bundled
        merged.xpToast = override
        return merged
    }
}
