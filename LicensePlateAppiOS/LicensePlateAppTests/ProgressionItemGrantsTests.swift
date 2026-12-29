//
//  ProgressionItemGrantsTests.swift
//  LicensePlateAppTests
//
//  An item named in the progression catalog becomes the player's at its rank or achievement.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct ProgressionItemGrantsTests {

    private let rankItem = ProgressionCatalogItemRef(kind: .avatar, id: "probe_rank")
    private let achievementItem = ProgressionCatalogItemRef(kind: .ring, id: "probe_achievement")
    private let bothItem = ProgressionCatalogItemRef(kind: .badge, id: "probe_both")
    private let unknownItem = ProgressionCatalogItemRef(kind: .avatar, id: "probe_nowhere")

    /// The shipped catalog with its own items removed and the probe items put in:
    /// rank 3 gives `rankItem`, rank 6 `bothItem`; `first_win` gives `achievementItem`, `trips_10` `bothItem`.
    private func catalog() throws -> ProgressionCatalog {
        var catalog = ProgressionCatalog.bundledFile
        for index in catalog.rankLadder.ranks.indices { catalog.rankLadder.ranks[index].unlocks = [] }
        for index in catalog.achievements.indices { catalog.achievements[index].item = nil }
        catalog.rankLadder.ranks[2].unlocks = [unlock(rankItem)]
        catalog.rankLadder.ranks[5].unlocks = [unlock(bothItem)]
        try setItem(achievementItem, on: "first_win", in: &catalog)
        try setItem(bothItem, on: "trips_10", in: &catalog)
        return catalog
    }

    private func unlock(_ item: ProgressionCatalogItemRef) -> ProgressionCatalogRankUnlock {
        ProgressionCatalogRankUnlock(titleKey: "k", icon: "star", kind: .cosmetic, item: item)
    }

    private func setItem(
        _ item: ProgressionCatalogItemRef, on id: String, in catalog: inout ProgressionCatalog
    ) throws {
        let index = try #require(catalog.achievements.firstIndex { $0.id == id })
        catalog.achievements[index].item = item
    }

    private func grants(rank: Int, earned: Set<String> = [], known: Bool = true) throws -> ProgressionItemGrants {
        ProgressionItemGrants(
            catalog: try catalog(), rankLevel: rank, earnedAchievementIds: earned, isProgressionKnown: known
        )
    }

    // MARK: - Grants

    @Test func aRankItemIsGrantedAtItsRankAndAbove() throws {
        #expect(try !grants(rank: 2).isGranted(rankItem))
        #expect(try grants(rank: 3).isGranted(rankItem))
        #expect(try grants(rank: 4).isGranted(rankItem))
    }

    @Test func anAchievementItemIsGrantedOnlyOnceEarned() throws {
        #expect(try !grants(rank: 20).isGranted(achievementItem))
        #expect(try grants(rank: 1, earned: ["first_win"]).isGranted(achievementItem))
    }

    @Test func eitherSourceGrantsAnItemBothName() throws {
        #expect(try !grants(rank: 5).isGranted(bothItem))
        #expect(try grants(rank: 6).isGranted(bothItem))
        #expect(try grants(rank: 1, earned: ["trips_10"]).isGranted(bothItem))
        #expect(try grants(rank: 1).requirement(for: bothItem) == .rank(level: 6))
    }

    @Test func requirementNamesTheRankOrTheAchievement() throws {
        let grants = try self.grants(rank: 1)
        #expect(grants.requirement(for: rankItem) == .rank(level: 3))
        #expect(grants.requirement(for: achievementItem) == .achievement(id: "first_win"))
    }

    @Test func anItemTheCatalogDoesNotNameIsNeitherGrantedNorGoverned() throws {
        let grants = try self.grants(rank: 20, earned: ["first_win", "trips_10"])
        #expect(!grants.isGranted(unknownItem))
        #expect(!grants.isGoverned(unknownItem))
        #expect(grants.requirement(for: unknownItem) == nil)
        #expect(grants.lockText(for: unknownItem) == .unavailable)
        // The same id under another kind is another item.
        #expect(!grants.isGranted(ProgressionCatalogItemRef(kind: .ring, id: rankItem.id)))
    }

    @Test func aCatalogWithoutItemsGrantsNothing() {
        let grants = ProgressionItemGrants(
            catalog: .bundledDefault, rankLevel: 99, earnedAchievementIds: ["first_win"]
        )
        #expect(grants.granted.isEmpty)
        #expect(!grants.isGoverned(rankItem))
    }

    @Test func aSwitchedOffAchievementIsNoRequirementButKeepsWhatItGave() throws {
        var catalog = try self.catalog()
        let index = try #require(catalog.achievements.firstIndex { $0.id == "first_win" })
        catalog.achievements[index].hidden = true
        let grants = ProgressionItemGrants(catalog: catalog, rankLevel: 1, earnedAchievementIds: ["first_win"])
        #expect(grants.requirement(for: achievementItem) == nil)
        #expect(grants.isGoverned(achievementItem))
        #expect(grants.isGranted(achievementItem))
    }

    @Test func equippedItemsAreKeptOnlyWhileProgressionIsUnknown() throws {
        #expect(try grants(rank: 1, known: false).keepsEquipped(rankItem))
        #expect(try !grants(rank: 1, known: false).keepsEquipped(unknownItem))
        #expect(try !grants(rank: 1).keepsEquipped(rankItem))
        #expect(!ProgressionItemGrants.empty.isProgressionKnown)
    }

    // MARK: - Words

    @Test func lockTextSaysWhatToDo() throws {
        let catalog = try self.catalog()
        let grants = try self.grants(rank: 1)

        let rankText = grants.lockText(for: rankItem)
        #expect(rankText.label == "Rank %d".localized(3))
        #expect(rankText.instruction == "Reach Rank %d: %@".localized(3, catalog.rankLadder.ranks[2].titleKey.localized))

        let achievementText = grants.lockText(for: achievementItem)
        let title = "achievement.first_win.title".localized
        #expect(achievementText.label == title)
        #expect(achievementText.instruction.contains(title))
    }

    @Test func lockTextDoesNotNameASecretAchievementBeforeItIsEarned() throws {
        var catalog = try self.catalog()
        let index = try #require(catalog.achievements.firstIndex { $0.id == "first_win" })
        catalog.achievements[index].secret = true
        let title = "achievement.first_win.title".localized

        let locked = ProgressionItemGrants(catalog: catalog, rankLevel: 1, earnedAchievementIds: [])
            .lockText(for: achievementItem)
        #expect(!locked.label.contains(title) && !locked.instruction.contains(title))

        let earned = ProgressionItemGrants(catalog: catalog, rankLevel: 1, earnedAchievementIds: ["first_win"])
            .lockText(for: achievementItem)
        #expect(earned.label == title)
    }

    // MARK: - Avatars

    @Test func aProgressionAvatarIsLockedUntilTheCatalogGrantsIt() throws {
        let avatar = AvatarItem(id: rankItem.id, displayName: "Probe", unlockSource: .progression)
        func item(rank: Int) throws -> AvatarDisplayItem {
            let items = AvatarCatalogService.shared.displayItems(
                for: nil, grants: try grants(rank: rank), avatars: [avatar]
            )
            return try #require(items.first)
        }

        let locked = try item(rank: 2)
        #expect(!locked.isUnlocked)
        #expect(locked.sourceLabel == "Rank %d".localized(3))
        #expect(locked.lockLabel == locked.lockText?.instruction)

        let unlocked = try item(rank: 3)
        #expect(unlocked.isUnlocked)
        #expect(unlocked.lockLabel == "Rank %d".localized(3))
    }

    @Test func anAccountAvatarIsAlsoUnlockedWhenTheCatalogGrantsIt() throws {
        let founder = AvatarItem(id: rankItem.id, displayName: "Probe", unlockSource: .founder)
        let service = AvatarCatalogService.shared
        let locked = service.displayItems(for: nil, grants: try grants(rank: 2), avatars: [founder])
        let unlocked = service.displayItems(for: nil, grants: try grants(rank: 3), avatars: [founder])
        #expect(locked.first?.isUnlocked == false)
        #expect(unlocked.first?.isUnlocked == true)
        #expect(locked.first?.lockText == nil)
    }
}
