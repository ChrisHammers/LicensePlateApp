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
        let background = ProgressionItemRegistry.presentation(for: .init(kind: .background, id: "characters"))
        #expect(background?.name == "Characters".localized)
        #expect(background?.picture == .background(.characters))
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

    /// Owner 2026-12-29: "Just saying steel is confusing, what is it? All should say it."
    @Test func theRewardLineSaysWhatKindOfItemItIs() throws {
        let steel = try #require(ProgressionItemRegistry.presentation(for: .init(kind: .avatarVariant, id: "steel")))
        #expect(steel.fullName == "reward.item.full.avatar_variant".localized(steel.name))
        #expect(steel.fullName != steel.name)
        #expect(steel.unlocksText.contains(steel.fullName))

        let compass = try #require(ProgressionItemRegistry.presentation(for: .init(kind: .badge, id: "compass")))
        #expect(compass.fullName == "reward.item.full.badge".localized(compass.name))
        let style = try #require(ProgressionItemRegistry.presentation(for: carbon))
        #expect(style.fullName == "reward.item.full.license_style".localized(style.name))

        // A ring's own name says "ring" already.
        let ring = try #require(ProgressionItemRegistry.presentation(for: .init(kind: .ring, id: "teal")))
        #expect(ring.fullName == ring.name)

        for kind in ["avatar", "license_style", "badge", "background", "avatar_variant"] {
            for language in ["en", "es", "fr"] {
                let format = try ConsentTextBundles.value(for: "reward.item.full.\(kind)", language: language)
                #expect(format.contains("%@") && format != "%@", "\(kind) \(language)")
            }
        }
    }

    @Test func theRewardLineNamesTheItemInEveryLanguage() throws {
        let style = try #require(ProgressionItemRegistry.presentation(for: carbon))
        #expect(style.unlocksText == "reward.row.unlocks".localized(style.fullName))
        for (language, text) in [("en", "Unlocks: X"), ("es", "Desbloquea: X"), ("fr", "Débloque\u{00A0}: X")] {
            #expect(String(format: try ConsentTextBundles.value(for: "reward.row.unlocks", language: language), "X") == text)
        }
    }

    @Test func everyKindOfItemHasItsOwnIcon() {
        let pictures: [ProgressionItemPresentation.Picture?] = [
            .avatar(id: "a"), .licenseStyle(id: "a"), .badge(id: "a"), .background(.paths), .ring(id: "a"),
            .avatarVariant(id: "a"), nil,
        ]
        let icons = pictures.map { ProgressionItemPresentation(name: "", kindLabel: "", picture: $0).kindIcon }
        #expect(Set(icons).count == pictures.count)
        for icon in icons { #expect(UIImage(systemName: icon) != nil, "\(icon)") }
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

    /// Contrast of black at 85 % (`Rank.onAccent`) and of white on a color.
    private func contrast(on color: Color) -> (dark: Double, white: Double) {
        let base = UIColor(color)
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        base.getRed(&red, green: &green, blue: &blue, alpha: nil)
        let dark = components(Color(red: red * 0.15, green: green * 0.15, blue: blue * 0.15)).luminance
        let luminance = components(color).luminance
        return ((luminance + 0.05) / (dark + 0.05), 1.05 / (luminance + 0.05))
    }

    /// The crown is kept for Royale, Gold and Founder (owner rule).
    @Test func ranksHaveFiveLooksAndNoCrown() {
        let ranks = (1...20).map { rank($0) }
        #expect(ranks.allSatisfy { !$0.icon.contains("crown") })
        #expect(rank(20).icon == "trophy.fill")
        #expect(Set(ranks.map(\.icon)).count == 5)
        #expect(Set(ranks.map { components($0.accent).luminance }).count == 5)
        for rank in ranks {
            #expect(UIImage(systemName: rank.icon) != nil)
            #expect(contrast(on: rank.accent).dark >= 4.5, "rank \(rank.level)")
            #expect(RewardEvent.rankUp(rank).onColor == Rank.onAccent)
        }
    }

    /// Gold and royal purple on a milestone are kept for the membership ones.
    @Test func earnedMilestonesUseNoPaidLookAndWhiteTextIsReadable() {
        for rarity in LicenseRarity.allCases {
            let event = RewardEvent.achievement(achievement(rarity))
            #expect((90...240).contains(components(event.color).hue), "\(rarity): neither gold nor purple")
            #expect(contrast(on: event.color).white >= 4.5, "\(rarity): white text")
        }
        #expect(RewardEvent.achievement(achievement(.epic, isMembership: true)).color == LicenseRarity.epic.color)
        let crowned = ProgressionCatalog.bundledFile.achievements.filter { $0.icon.contains("crown") }.map(\.id)
        #expect(Set(crowned).isSubset(of: ["royale", "gold", "founder"]))
    }
}
