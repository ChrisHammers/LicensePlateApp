//
//  ProgressionCatalogTests.swift
//  LicensePlateAppTests
//

import Foundation
import Testing
import UIKit
@testable import LicensePlateApp

struct ProgressionCatalogTests {

    /// The reason `decode` gives for refusing `data`; nil when it accepts it.
    private func failureReason(_ data: Data) -> String? {
        do {
            _ = try ProgressionCatalogLoader.decode(data)
            return nil
        } catch {
            return (error as? ProgressionCatalogLoadError)?.reason ?? "unexpected error: \(error)"
        }
    }

    /// The shipped file as loose JSON, changed by `edit`, back to data.
    private func shippedJSON(_ edit: (inout [String: Any]) -> Void) throws -> Data {
        let url = try #require(Bundle(for: RemoteConfigService.self).url(
            forResource: ProgressionCatalogLoader.bundledResourceName,
            withExtension: ProgressionCatalogLoader.bundledResourceExtension
        ))
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        var root = try #require(object as? [String: Any])
        edit(&root)
        return try JSONSerialization.data(withJSONObject: root)
    }

    private func editFirstAchievement(_ key: String, _ value: Any) throws -> Data {
        try shippedJSON { root in
            var achievements = root["achievements"] as? [[String: Any]] ?? []
            achievements[0][key] = value
            root["achievements"] = achievements
        }
    }

    // MARK: - The shipped file

    @Test func bundledFileLoadsWithoutTheFallback() throws {
        let catalog = try ProgressionCatalogLoader.loadBundledOrThrow(bundle: Bundle(for: RemoteConfigService.self))
        #expect(!catalog.achievements.isEmpty)
        #expect(catalog.rankLadder.ranks.count == 20)
        #expect(catalog != ProgressionCatalog.bundledDefault)
    }

    @Test func bundledFileRoundTripsThroughJSON() throws {
        let data = try JSONEncoder().encode(ProgressionCatalog.bundledFile)
        #expect(try ProgressionCatalogLoader.decode(data) == ProgressionCatalog.bundledFile)
    }

    @Test func fallbackCatalogIsValid() {
        #expect(ProgressionCatalogValidator.validate(.bundledDefault) == .valid)
    }

    @Test func everyCatalogTextExistsInAllThreeLanguages() throws {
        let catalog = ProgressionCatalog.bundledFile
        var keys: Set<String> = []
        for achievement in catalog.achievements {
            keys.formUnion([achievement.titleKey, achievement.detailKey])
        }
        for rank in catalog.rankLadder.ranks {
            keys.insert(rank.titleKey)
            keys.formUnion(rank.unlocks.map(\.titleKey))
        }
        for language in ConsentTextBundles.languages {
            for key in keys.sorted() {
                let value = try ConsentTextBundles.value(for: key, language: language)
                #expect(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(language) \(key)")
            }
        }
    }

    @Test func everyItemReferenceResolves() {
        let catalog = ProgressionCatalog.bundledFile
        var items: [ProgressionCatalogItemRef] = catalog.achievements.compactMap(\.item)
        for rank in catalog.rankLadder.ranks {
            items.append(contentsOf: rank.unlocks.compactMap(\.item))
        }
        #expect(!items.isEmpty)
        for item in items {
            #expect(ProgressionItemRegistry.exists(kind: item.kind, id: item.id), "\(item.kind.rawValue)/\(item.id)")
        }
    }

    /// A few samples, so each kind can be tried from the rank to the picker.
    @Test func theSampleItemsAreOnTheLadder() {
        let ranks = ProgressionCatalog.bundledFile.rankLadder.ranks
        #expect(ranks.first { $0.level == 4 }?.unlocks.compactMap(\.item) == [.init(kind: .badge, id: "compass")])
        #expect(ranks.first { $0.level == 6 }?.unlocks.isEmpty == true)
        #expect(ranks.first { $0.level == 8 }?.unlocks.compactMap(\.item) == [.init(kind: .ring, id: "teal")])
        #expect(ranks.first { $0.level == 12 }?.unlocks.compactMap(\.item) == [.init(kind: .avatarVariant, id: "steel")])
        #expect(ranks.first { $0.level == 13 }?.unlocks.compactMap(\.item) == [.init(kind: .ring, id: "navy_double")])
        #expect(ranks.first { $0.level == 15 }?.unlocks.compactMap(\.item) == [.init(kind: .licenseStyle, id: "platinum")])
        for unlock in ranks.flatMap(\.unlocks) {
            #expect(UIImage(systemName: unlock.icon) != nil, "\(unlock.icon)")
        }
    }

    @Test func ladderIsConsecutiveAndStrictlyIncreasing() {
        let ranks = ProgressionCatalog.bundledFile.rankLadder.ranks
        #expect(ranks.map(\.level) == Array(1...ranks.count))
        for (lower, higher) in zip(ranks, ranks.dropFirst()) {
            #expect(lower.xpRequired < higher.xpRequired, "rank \(higher.level)")
        }
    }

    // MARK: - A mistake is refused with its reason

    @Test func decodeRejectsBrokenJSON() {
        #expect(failureReason(Data("{ not json }".utf8)) == "decode_failed:")
    }

    @Test func decodeNamesAnUnknownEvaluator() throws {
        let data = try editFirstAchievement("evaluator", "no_such_evaluator")
        #expect(failureReason(data) == "decode_failed:achievements.0.evaluator")
    }

    @Test func decodeNamesAnUnknownUnlockKind() throws {
        let data = try shippedJSON { root in
            var ladder = root["rankLadder"] as? [String: Any] ?? [:]
            var ranks = ladder["ranks"] as? [[String: Any]] ?? []
            ranks[0]["unlocks"] = [["titleKey": "k", "icon": "star", "kind": "no_such_kind"]]
            ladder["ranks"] = ranks
            root["rankLadder"] = ladder
        }
        #expect(failureReason(data) == "decode_failed:rankLadder.ranks.0.unlocks.0.kind")
    }

    @Test func decodeNamesAnUnknownItemKind() throws {
        let data = try editFirstAchievement("item", ["kind": "no_such_kind", "id": "carbon"])
        #expect(failureReason(data) == "decode_failed:achievements.0.item.kind")
    }

    @Test func decodeRejectsAnItemIdThatDoesNotExist() throws {
        let avatar = try editFirstAchievement("item", ["kind": "avatar", "id": "nope"])
        #expect(failureReason(avatar) == "achievement_item_unknown:avatar/nope")
        let style = try editFirstAchievement("item", ["kind": "license_style", "id": "nope"])
        #expect(failureReason(style) == "achievement_item_unknown:license_style/nope")
        let badge = try editFirstAchievement("item", ["kind": "badge", "id": "nope"])
        #expect(failureReason(badge) == "achievement_item_unknown:badge/nope")
        let ring = try editFirstAchievement("item", ["kind": "ring", "id": "nope"])
        #expect(failureReason(ring) == "achievement_item_unknown:ring/nope")
        let variant = try editFirstAchievement("item", ["kind": "avatar_variant", "id": "nope"])
        #expect(failureReason(variant) == "achievement_item_unknown:avatar_variant/nope")
        let background = try editFirstAchievement("item", ["kind": "background", "id": "nope"])
        #expect(failureReason(background) == "achievement_item_unknown:background/nope")
        let blank = try editFirstAchievement("item", ["kind": "ring", "id": " "])
        #expect(failureReason(blank) == "achievement_item_id_empty")
    }

    @Test func validatorRejectsARankItemThatDoesNotExist() {
        var catalog = ProgressionCatalog.bundledFile
        catalog.rankLadder.ranks[1].unlocks = [
            ProgressionCatalogRankUnlock(
                titleKey: "k", icon: "star", kind: .cosmetic,
                item: ProgressionCatalogItemRef(kind: .licenseStyle, id: "nope")
            )
        ]
        #expect(ProgressionCatalogValidator.validate(catalog)
            == .invalid(reason: "rank_unlock_item_unknown:license_style/nope"))
    }

    @Test func validatorRejectsAnUnknownRegion() {
        var catalog = ProgressionCatalog.bundledFile
        catalog.achievements[0].regionIds = ["us-ca", "us-zz"]
        #expect(ProgressionCatalogValidator.validate(catalog) == .invalid(reason: "achievement_region_unknown:us-zz"))
        catalog.achievements[0].regionIds = ["us-ca"]
        #expect(ProgressionCatalogValidator.validate(catalog) == .valid)
    }

    @Test func validatorRejectsEqualRankThresholds() {
        var catalog = ProgressionCatalog.bundledFile
        catalog.rankLadder.ranks[4].xpRequired = catalog.rankLadder.ranks[3].xpRequired
        #expect(ProgressionCatalogValidator.validate(catalog) == .invalid(reason: "rank_xpRequired_not_increasing"))
    }

    @Test func validatorRejectsDuplicateRankLevels() {
        var catalog = ProgressionCatalog.bundledFile
        catalog.rankLadder.ranks[4].level = catalog.rankLadder.ranks[3].level
        #expect(ProgressionCatalogValidator.validate(catalog) == .invalid(reason: "rank_duplicate_level"))
    }

    // MARK: - Hidden and secret

    @Test func activeAchievementsExcludeHidden() {
        var catalog = ProgressionCatalog.bundledFile
        let id = catalog.achievements[0].id
        catalog.achievements[0].hidden = true
        #expect(!catalog.activeAchievements.contains { $0.id == id })
        #expect(catalog.activeAchievements.count == catalog.achievements.count - 1)
    }

    @Test func releaseListIsComplete() {
        let achievements = ProgressionCatalog.bundledFile.achievements
        #expect(achievements.count == 64)
        #expect(achievements.reduce(0) { $0 + $1.xpReward } == 25_650)
        #expect(achievements.allSatisfy { !$0.hidden && $0.item == nil })
        #expect(Set(achievements.filter(\.isSecret).map(\.id)) == [
            "royale", "gold", "night_owl", "early_bird", "long_day", "blink", "photo_finish",
            "streak_5", "comeback", "flawless",
        ])
        // The sweep is everything but the five US territories.
        let sweep = Set(achievements.first { $0.id == "north_american_sweep" }?.regionIds ?? [])
        #expect(LifetimeFoundRegions.catalogRegionIds.subtracting(sweep)
            == ["us-pr", "us-gu", "us-vi", "us-as", "us-mp"])
    }

    @Test func everyIconIsAnSFSymbol() {
        for achievement in ProgressionCatalog.bundledFile.achievements {
            #expect(UIImage(systemName: achievement.icon) != nil, "\(achievement.id) \(achievement.icon)")
        }
    }

    @Test func noTwoAchievementsShareATitleInAnyLanguage() throws {
        let keys = ProgressionCatalog.bundledFile.achievements.map(\.titleKey)
        for language in ConsentTextBundles.languages {
            let titles = try keys.map { try ConsentTextBundles.value(for: $0, language: language) }
            #expect(Set(titles).count == titles.count, "\(language)")
        }
    }

    @Test func secretAchievementIsEvaluatedButListedOnlyOnceEarned() {
        var catalog = ProgressionCatalog.bundledFile
        for index in catalog.achievements.indices { catalog.achievements[index].secret = index == 0 }
        let id = catalog.achievements[0].id

        #expect(catalog.activeAchievements.contains { $0.id == id })
        #expect(ProgressionCatalogProjection.achievements(from: catalog).contains { $0.id == id })
        #expect(!catalog.listedAchievements(earnedIds: []).contains { $0.id == id })
        #expect(catalog.listedAchievements(earnedIds: [id]).contains { $0.id == id })
        #expect(catalog.listedAchievements(earnedIds: []).count == catalog.activeAchievements.count - 1)
    }

    // MARK: - Other catalog rules

    @Test func returnStreakToastGroupRequiresMinStreakTwo() throws {
        let group = try #require(ProgressionCatalog.bundledFile.xpToastGroup(id: "return_streak"))
        #expect(group.xpReward == 15)
        #expect(group.minStreakForXpReward == 2)
    }

    @Test func validatorRejectsInvalidMinStreakForXpReward() {
        var catalog = ProgressionCatalog.bundledFile
        if let index = catalog.xpToast.groups.firstIndex(where: { $0.id == "return_streak" }) {
            catalog.xpToast.groups[index].minStreakForXpReward = 0
        }
        #expect(
            ProgressionCatalogValidator.validate(catalog)
                == .invalid(reason: "xp_toast_group_min_streak_for_xp_reward_out_of_range")
        )
    }

    @Test func validatorRejectsUnsupportedSchemaVersion() {
        var catalog = ProgressionCatalog.bundledFile
        catalog.schemaVersion = 99
        #expect(ProgressionCatalogValidator.validate(catalog) == .invalid(reason: "unsupported_schema_version"))
    }

    @Test func validatorRejectsDuplicateAchievementIds() {
        var catalog = ProgressionCatalog.bundledFile
        catalog.achievements.append(catalog.achievements[0])
        #expect(ProgressionCatalogValidator.validate(catalog) == .invalid(reason: "achievement_duplicate_id"))
    }

    @Test func validatorRejectsInvalidGoal() {
        var catalog = ProgressionCatalog.bundledFile
        catalog.achievements[0].goal = 0
        #expect(ProgressionCatalogValidator.validate(catalog) == .invalid(reason: "achievement_goal_out_of_range"))
    }

    @Test func validatorRejectsOversizedXpReward() {
        var catalog = ProgressionCatalog.bundledFile
        catalog.achievements[0].xpReward = 10_001
        #expect(ProgressionCatalogValidator.validate(catalog) == .invalid(reason: "achievement_xpReward_out_of_range"))
    }

    @Test func validatorChecksWhatAnEvaluatorNeeds() {
        func reason(_ id: String, _ edit: (inout ProgressionCatalogAchievement) -> Void) -> String? {
            var catalog = ProgressionCatalog.bundledFile
            guard let index = catalog.achievements.firstIndex(where: { $0.id == id }) else { return "no \(id)" }
            edit(&catalog.achievements[index])
            if case .invalid(let reason) = ProgressionCatalogValidator.validate(catalog) { return reason }
            return nil
        }
        #expect(reason("night_owl") { $0.hours = [0, 23] } == nil)
        #expect(reason("night_owl") { $0.hours = [23, 24] } == "achievement_hour_out_of_range:24")
        #expect(reason("night_owl") { $0.hours = [-1] } == "achievement_hour_out_of_range:-1")
        #expect(reason("night_owl") { $0.hours = [] } == "achievement_hours_empty")
        #expect(reason("night_owl") { $0.goal = 7 } == "achievement_goal_unreachable")
        #expect(reason("coast_to_coast") { $0.regionGroups = nil } == "achievement_region_groups_missing")
        #expect(reason("coast_to_coast") { $0.regionGroups = [] } == "achievement_region_list_empty")
        #expect(reason("coast_to_coast") { $0.regionGroups = [["us-me"], []] } == "achievement_region_list_empty")
        #expect(reason("coast_to_coast") { $0.regionGroups = [["us-me"], ["us-zz"]] } == "achievement_region_unknown:us-zz")
        #expect(reason("dc") { $0.goal = 2 } == "achievement_goal_unreachable")
        #expect(reason("all_101") { $0.goal = 102 } == "achievement_goal_unreachable")
    }

    @Test func mergeUpdatesPresentationOnly() {
        let overrideJSON = """
        {"achievementsEnabled":false,"rankProgressionEnabled":true}
        """
        let merged = ProgressionCatalogLoader.merge(
            bundled: .bundledFile,
            presentationOverrideJSON: overrideJSON
        )
        #expect(merged.achievements == ProgressionCatalog.bundledFile.achievements)
        #expect(merged.rankLadder == ProgressionCatalog.bundledFile.rankLadder)
        #expect(merged.presentation.achievementsEnabled == false)
        #expect(merged.presentation.rankProgressionEnabled == true)
    }

    @Test func mergeIgnoresInvalidPresentationOverride() {
        let merged = ProgressionCatalogLoader.merge(
            bundled: .bundledFile,
            presentationOverrideJSON: "{ not json }"
        )
        #expect(merged == ProgressionCatalog.bundledFile)
    }

    @Test func mergeIgnoresEmptyOverride() {
        let merged = ProgressionCatalogLoader.merge(
            bundled: .bundledFile,
            presentationOverrideJSON: "   "
        )
        #expect(merged == ProgressionCatalog.bundledFile)
    }

    @Test func providerReturnsBundledCatalog() {
        let provider = ProgressionCatalogProvider()
        #expect(provider.current == ProgressionCatalog.bundledFile)
    }

    @Test func providerRefreshIsIdempotentWithoutOverride() {
        let provider = ProgressionCatalogProvider()
        let before = provider.current
        provider.refresh(presentationOverrideJSON: nil)
        #expect(provider.current == before)
    }

    @Test func providerRefreshAppliesValidPresentationOverride() {
        let provider = ProgressionCatalogProvider()
        provider.refresh(presentationOverrideJSON: """
        {"achievementsEnabled":false,"rankProgressionEnabled":true}
        """)
        #expect(provider.current.presentation.achievementsEnabled == false)
        #expect(provider.current.presentation.rankProgressionEnabled == true)
        #expect(provider.current.achievements == ProgressionCatalog.bundledFile.achievements)
        #expect(provider.current.rankLadder == ProgressionCatalog.bundledFile.rankLadder)
    }

    @Test func providerRefreshIgnoresInvalidPresentationOverride() {
        let provider = ProgressionCatalogProvider()
        provider.refresh(presentationOverrideJSON: "{ not json }")
        #expect(provider.current.presentation == ProgressionCatalog.bundledFile.presentation)
    }

    @Test func mergeUpdatesXpToastOnly() {
        let overrideJSON = """
        {"burstDurationSeconds":6,"groups":[{"id":"discovery","displayOrder":10,"titleKeySingle":"custom.single","titleKeyMulti":"custom.multi","matchers":{"ledgerGrantKinds":["final_discovery_award"]}}]}
        """
        let merged = ProgressionCatalogLoader.merge(
            bundled: .bundledFile,
            presentationOverrideJSON: nil,
            xpToastOverrideJSON: overrideJSON
        )
        #expect(merged.xpToast.burstDurationSeconds == 6)
        #expect(merged.xpToast.groups.count == 1)
        #expect(merged.achievements == ProgressionCatalog.bundledFile.achievements)
    }

    @Test func mergeIgnoresInvalidXpToastOverride() {
        let merged = ProgressionCatalogLoader.merge(
            bundled: .bundledFile,
            presentationOverrideJSON: nil,
            xpToastOverrideJSON: "{ not json }"
        )
        #expect(merged.xpToast == ProgressionCatalog.bundledFile.xpToast)
    }

    @Test func validatorRejectsInvalidXpToastBurstDuration() {
        var xpToast = ProgressionCatalog.bundledFile.xpToast
        xpToast.burstDurationSeconds = 0
        #expect(ProgressionCatalogValidator.validateXpToastOverride(xpToast) == .invalid(reason: "xp_toast_burst_duration_out_of_range"))
    }
}
