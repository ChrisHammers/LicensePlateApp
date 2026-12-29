//
//  ProgressionItemPresentationTests.swift
//  LicensePlateAppTests
//
//  What the unlock popup says and shows about the item, and in which colors.
//

import Foundation
import SwiftUI
import Testing
import UIKit
@testable import LicensePlateApp

@MainActor
struct ProgressionItemPresentationTests {

    private let carbon = ProgressionCatalogItemRef(kind: .licenseStyle, id: "carbon")
    private let raccoon = ProgressionCatalogItemRef(kind: .avatar, id: "raccoon")

    private func achievement(
        _ rarity: LicenseRarity = .common, item: ProgressionCatalogItemRef? = nil, isMembership: Bool = false
    ) -> Achievement {
        Achievement(id: "x", title: "Title", detail: "Detail.", icon: "star", rarity: rarity,
                    category: .milestones, xpReward: 50, item: item, isMembership: isMembership)
    }

    private func rank(_ level: Int, unlock: RankUnlock? = nil) -> Rank {
        Rank(level: level, title: "Title \(level)", xpRequired: level, unlocks: [unlock].compactMap { $0 })
    }

    @Test func theRegistryNamesAndPicturesAnItem() {
        let style = ProgressionItemRegistry.presentation(for: carbon)
        #expect(style?.name == LicenseCosmetic.first("carbon").localizedName)
        #expect(style?.picture == .licenseStyle(id: "carbon"))
        let avatar = ProgressionItemRegistry.presentation(for: raccoon)
        #expect(avatar?.name == AvatarCatalog.avatar(byId: "raccoon")?.localizedDisplayName)
        #expect(avatar?.picture == .avatar(id: "raccoon"))
        let badge = ProgressionItemRegistry.presentation(for: .init(kind: .badge, id: "compass"))
        #expect(badge?.name == "user_badge.compass.name".localized)
        #expect(badge?.picture == .badge(id: "compass"))
        let background = ProgressionItemRegistry.presentation(for: .init(kind: .background, id: "paths_blue"))
        #expect(background?.name == "background.paths_blue.name".localized)
        #expect(background?.picture == .background(.bluePaths))
        let ring = ProgressionItemRegistry.presentation(for: .init(kind: .ring, id: "teal"))
        #expect(ring?.name == "avatar_ring.teal.name".localized)
        #expect(ring?.picture == .ring(id: "teal"))
        let variant = ProgressionItemRegistry.presentation(for: .init(kind: .avatarVariant, id: "steel"))
        #expect(variant?.name == "avatar_variant.steel.name".localized)
        #expect(variant?.picture == .avatarVariant(id: "steel"))
        for kind in ProgressionCatalogItemKind.allCases {
            #expect(ProgressionItemRegistry.presentation(for: .init(kind: kind, id: "nothing")) == nil, "\(kind.rawValue)")
        }
    }

    @Test func anUnlockWithoutAnItemHasItsOwnNameAndNoPicture() {
        let unlock = RankUnlock(title: "Something", icon: "star", kind: .cosmetic)
        #expect(rank(2, unlock: unlock).itemPresentations == [ProgressionItemRegistry.nameOnly("Something")])
        #expect(ProgressionItemRegistry.nameOnly("Something").picture == nil)
    }

    @Test func thePopupShowsTheItemOfARankAndOfAnAchievement() throws {
        let rank5 = try #require(ProgressionCatalogProjection.rankLadder(from: .bundledFile).ranks.first { $0.level == 5 })
        #expect(RewardEvent.rankUp(rank5).items.map(\.picture) == [.licenseStyle(id: "carbon")])
        #expect(RewardEvent.rankUp(rank(6)).items.isEmpty)
        #expect(RewardEvent.achievement(achievement(item: raccoon)).items.map(\.picture) == [.avatar(id: "raccoon")])
        #expect(RewardEvent.achievement(achievement()).items.isEmpty)
    }

    @Test func theAnnouncementSaysEverythingThePopupShows() {
        let unlock = RankUnlock(title: "Carbon", icon: "star", kind: .cosmetic, item: carbon)
        let merged = RewardEvent.ranksUp([rank(4), rank(5, unlock: unlock), rank(6)])
        for text in ["Title 4", "Title 5", "Title 6", LicenseCosmetic.first("carbon").localizedName] {
            #expect(merged.announcement.contains(text))
        }
        let earned = RewardEvent.achievement(achievement(item: raccoon)).announcement
        #expect(earned.contains("Title. Detail. "))
        #expect(earned.contains("50"))
        #expect(!earned.contains(".."))
    }

    @Test func theCatalogsItemAndMembershipReachTheModels() {
        let achievements = ProgressionCatalogProjection.achievements(from: .bundledFile)
        #expect(Set(achievements.filter(\.isMembership).map(\.id)) == ["royale", "gold", "founder"])
        var entry = ProgressionCatalog.bundledFile.achievements[0]
        entry.item = raccoon
        #expect(ProgressionCatalogProjection.achievement(from: entry).item == raccoon)
    }

    // MARK: - Colors

    private func components(_ color: Color) -> (hue: CGFloat, luminance: Double) {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, hue: CGFloat = 0
        let color = UIColor(color)
        color.getRed(&red, green: &green, blue: &blue, alpha: nil)
        color.getHue(&hue, saturation: nil, brightness: nil, alpha: nil)
        func linear(_ value: CGFloat) -> Double {
            let value = Double(value)
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return (hue * 360, 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue))
    }

    /// Crown, gold and royal purple are kept for paying customers (owner rule).
    @Test func earnedPopupsUseNoPaidLookAndWhiteTextIsReadable() {
        let events = (1...20).map { RewardEvent.rankUp(rank($0)) }
            + LicenseRarity.allCases.map { RewardEvent.achievement(achievement($0)) }
        for event in events {
            let (hue, luminance) = components(event.color)
            #expect((90...240).contains(hue), "\(event.id): neither gold nor purple")
            #expect(1.05 / (luminance + 0.05) >= 4.5, "\(event.id): white text")
            #expect(event.icon != "crown.fill")
        }
        #expect(Set((1...20).map { rank($0).icon }).count == 5)
        #expect(Set((1...20).map { components(rank($0).accent).luminance }).count == 5)
        #expect(RewardEvent.achievement(achievement(.epic, isMembership: true)).color == LicenseRarity.epic.color)
    }
}
