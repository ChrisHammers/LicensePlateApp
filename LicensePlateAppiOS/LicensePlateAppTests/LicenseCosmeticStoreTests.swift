//
//  LicenseCosmeticStoreTests.swift
//  LicensePlateAppTests
//
//  Equipped Explorers license cosmetic persists on AppUser (public profile field).
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct LicenseCosmeticStoreTests {

    /// The shipped catalog's grants at a rank, with nothing earned by achievement.
    private static func grants(rank: Int, known: Bool = true) -> ProgressionItemGrants {
        ProgressionItemGrants(
            catalog: .bundledFile, rankLevel: rank, earnedAchievementIds: [], isProgressionKnown: known
        )
    }

    @Test func equipWritesEquippedLicenseCosmeticIdOntoAppUser() {
        let userId = "license-cosmetic-equip-\(UUID().uuidString)"
        let user = AppUser(id: userId, userName: "Scout")
        let store = LicenseCosmeticStore.shared
        store.configure(user: user, grants: Self.grants(rank: 1))

        store.equip("neon")

        #expect(store.equippedID == "neon")
        #expect(user.equippedLicenseCosmeticId == "neon")
        #expect(LicenseCosmetic.first(user.equippedLicenseCosmeticId ?? "standard").id == "neon")
    }

    @Test func configureHydratesFromAppUserOverUserDefaults() {
        let userId = "license-cosmetic-hydrate-\(UUID().uuidString)"
        let defaultsKey = "licenseCosmetic.equipped.\(userId)"
        defer { UserDefaults.standard.removeObject(forKey: defaultsKey) }

        UserDefaults.standard.set("neon", forKey: defaultsKey)
        let user = AppUser(id: userId, userName: "Scout", equippedLicenseCosmeticId: "midnight")
        let store = LicenseCosmeticStore.shared
        store.configure(user: user, grants: Self.grants(rank: 19))

        #expect(store.equippedID == "midnight")
        #expect(user.equippedLicenseCosmeticId == "midnight")
        #expect(UserDefaults.standard.string(forKey: defaultsKey) == nil)
    }

    @Test func configurePromotesLegacyUserDefaultsOntoAppUser() {
        let userId = "license-cosmetic-promote-\(UUID().uuidString)"
        let defaultsKey = "licenseCosmetic.equipped.\(userId)"
        defer { UserDefaults.standard.removeObject(forKey: defaultsKey) }

        UserDefaults.standard.set("winter", forKey: defaultsKey)
        let user = AppUser(id: userId, userName: "Scout", equippedLicenseCosmeticId: nil)
        let store = LicenseCosmeticStore.shared
        store.configure(user: user, grants: Self.grants(rank: 1))

        #expect(store.equippedID == "winter")
        #expect(user.equippedLicenseCosmeticId == "winter")
        #expect(UserDefaults.standard.string(forKey: defaultsKey) == nil)
    }

    // MARK: Account styles (owner 2026-12-03: the founder tag unlocks the Founder license;
    // other styles tied to sign up / Gold / Royale / family like avatars)

    private static let nothingUnlocked: (AvatarUnlockSource) -> Bool = { _ in false }
    private static func only(_ source: AvatarUnlockSource) -> (AvatarUnlockSource) -> Bool {
        { $0 == source }
    }

    @Test func eachAccountStyleIsOwnedOnlyWithItsSource() {
        let cases: [(id: String, source: AvatarUnlockSource)] = [
            ("summer", .signedUp), ("emerald", .family), ("gold", .gold),
            ("founder", .founder)
        ]
        for (id, source) in cases {
            #expect(LicenseCosmetic.first(id).source.membership == source)
            #expect(LicenseCosmeticStore.computeOwnedIDs(grants: Self.grants(rank: 1), isUnlocked: Self.only(source)).contains(id))
            #expect(!LicenseCosmeticStore.computeOwnedIDs(grants: Self.grants(rank: 1), isUnlocked: Self.nothingUnlocked).contains(id))
        }
    }

    @Test func onlyStarterAndSeasonStylesAreOwnedByEveryone() {
        let owned = LicenseCosmeticStore.computeOwnedIDs(grants: Self.grants(rank: 1), isUnlocked: Self.nothingUnlocked)
        #expect(owned == ["standard", "winter", "neon"])
    }

    // MARK: Styles the progression catalog gives

    @Test func rankStylesAreOwnedFromTheirCatalogRankOn() {
        func owned(_ rank: Int) -> Set<String> {
            LicenseCosmeticStore.computeOwnedIDs(grants: Self.grants(rank: rank), isUnlocked: Self.nothingUnlocked)
        }
        #expect(!owned(4).contains("carbon"))
        #expect(owned(5).contains("carbon"))
        #expect(owned(20).contains("carbon"))
        #expect(!owned(18).contains("midnight"))
        #expect(owned(19).contains("midnight"))
        #expect(!owned(14).contains("platinum"))
        #expect(owned(15).contains("platinum"))
    }

    /// Owner 2026-12-29: Platinum is earned, not paid for.
    @Test func royaleDoesNotGivePlatinum() {
        #expect(LicenseCosmetic.first("platinum").source.membership == nil)
        let owned = LicenseCosmeticStore.computeOwnedIDs(grants: Self.grants(rank: 14), isUnlocked: Self.only(.royale))
        #expect(!owned.contains("platinum"))
    }

    /// Rank styles no rank or achievement names: nobody can get them. The list is today's truth;
    /// when it changes, a style was left out of the catalog or added to it.
    @Test func rankStylesTheCatalogDoesNotName() {
        let grants = Self.grants(rank: 1)
        let unnamed = LicenseCosmetic.catalog.filter { cosmetic in
            guard case .rankUp = cosmetic.source else { return false }
            return grants.requirement(for: ProgressionCatalogItemRef(kind: .licenseStyle, id: cosmetic.id)) == nil
        }
        #expect(unnamed.map(\.id) == [])
    }

    @Test func aRankStyleNoCatalogEntryNamesIsNotOwned() {
        let owned = LicenseCosmeticStore.computeOwnedIDs(
            grants: ProgressionItemGrants(catalog: .bundledDefault, rankLevel: 99, earnedAchievementIds: []),
            isUnlocked: { _ in true }
        )
        #expect(!owned.contains("carbon") && !owned.contains("midnight"))
    }

    @Test func anAccountStyleIsAlsoOwnedWhenTheCatalogGrantsIt() {
        var catalog = ProgressionCatalog.bundledFile
        catalog.achievements[0].item = ProgressionCatalogItemRef(kind: .licenseStyle, id: "gold")
        let id = catalog.achievements[0].id
        func owned(_ earned: Set<String>) -> Set<String> {
            LicenseCosmeticStore.computeOwnedIDs(
                grants: ProgressionItemGrants(catalog: catalog, rankLevel: 1, earnedAchievementIds: earned),
                isUnlocked: Self.nothingUnlocked
            )
        }
        #expect(!owned([]).contains("gold"))
        #expect(owned([id]).contains("gold"))
    }

    @Test func rankUpUnlocksTheStyleWithoutARelaunch() {
        let user = AppUser(id: "license-rankup-\(UUID().uuidString)", userName: "Scout")
        let store = LicenseCosmeticStore.shared
        store.configure(user: user, grants: Self.grants(rank: 4), isUnlocked: Self.nothingUnlocked, entitlementsKnown: true)
        store.equip("carbon")
        #expect(store.equippedID == "standard")

        store.configure(user: user, grants: Self.grants(rank: 5), isUnlocked: Self.nothingUnlocked, entitlementsKnown: true)
        store.equip("carbon")
        #expect(store.equippedID == "carbon")
        #expect(user.equippedLicenseCosmeticId == "carbon")
    }

    @Test func equippedRankStyleSurvivesUntilProgressionIsKnown() {
        let user = AppUser(id: "license-xp-unread-\(UUID().uuidString)", userName: "Scout",
                           equippedLicenseCosmeticId: "carbon")
        let store = LicenseCosmeticStore.shared
        store.configure(user: user, grants: Self.grants(rank: 1, known: false),
                        isUnlocked: Self.nothingUnlocked, entitlementsKnown: true)
        #expect(store.equippedID == "carbon")
        #expect(user.equippedLicenseCosmeticId == "carbon")
        // Only the equipped one is kept.
        #expect(!store.ownedIDs.contains("midnight"))

        store.configure(user: user, grants: Self.grants(rank: 1),
                        isUnlocked: Self.nothingUnlocked, entitlementsKnown: true)
        #expect(store.equippedID == "standard")
        #expect(user.equippedLicenseCosmeticId == "standard")
        #expect(!store.ownedIDs.contains("carbon"))
    }

    @Test func founderCanEquipTheFounderStyle() {
        let user = AppUser(id: "license-founder-\(UUID().uuidString)", userName: "Scout")
        let store = LicenseCosmeticStore.shared
        store.configure(user: user, grants: Self.grants(rank: 1), isUnlocked: Self.only(.founder), entitlementsKnown: true)

        store.equip("founder")

        #expect(store.equippedID == "founder")
        #expect(user.equippedLicenseCosmeticId == "founder")
    }

    @Test func nonMemberCannotEquipAnAccountStyle() {
        let user = AppUser(id: "license-nonmember-\(UUID().uuidString)", userName: "Scout")
        let store = LicenseCosmeticStore.shared
        store.configure(user: user, grants: Self.grants(rank: 1), isUnlocked: Self.nothingUnlocked, entitlementsKnown: true)

        store.equip("founder")
        store.equip("gold")

        #expect(store.equippedID != "founder" && store.equippedID != "gold")
        #expect(user.equippedLicenseCosmeticId != "founder" && user.equippedLicenseCosmeticId != "gold")
    }

    @Test func equippedAccountStyleSurvivesUntilTagsAreRead() {
        let user = AppUser(id: "license-unread-\(UUID().uuidString)", userName: "Scout",
                           equippedLicenseCosmeticId: "founder")
        let store = LicenseCosmeticStore.shared
        store.configure(user: user, grants: Self.grants(rank: 1), isUnlocked: Self.nothingUnlocked, entitlementsKnown: false)

        #expect(store.equippedID == "founder")
        #expect(user.equippedLicenseCosmeticId == "founder")
        // Only the equipped one is kept; other account styles stay locked.
        #expect(!store.ownedIDs.contains("gold"))
    }

    @Test func equippedAccountStyleFallsBackOnceTagsSayNotUnlocked() {
        let user = AppUser(id: "license-revoked-\(UUID().uuidString)", userName: "Scout",
                           equippedLicenseCosmeticId: "founder")
        let store = LicenseCosmeticStore.shared
        store.configure(user: user, grants: Self.grants(rank: 1), isUnlocked: Self.nothingUnlocked, entitlementsKnown: true)

        #expect(store.equippedID == "standard")
        #expect(!store.ownedIDs.contains("founder"))
    }

    @Test func accountStylesAreTheOnesWithAMembership() {
        #expect(LicenseCosmeticStore.isAccountStyle("founder"))
        #expect(LicenseCosmeticStore.isAccountStyle("gold"))
        #expect(!LicenseCosmeticStore.isAccountStyle("neon"))
        #expect(!LicenseCosmeticStore.isAccountStyle("no-such-style"))
    }

    @Test func peerStyleResolvesFromEquippedLicenseCosmeticId() {
        let user = AppUser(id: "peer", userName: "Peer", equippedLicenseCosmeticId: "summer")
        let resolved = LicenseCosmetic.first(user.equippedLicenseCosmeticId ?? "standard")
        #expect(resolved.id == "summer")
        #expect(resolved.id != LicenseCosmetic.first("standard").id)
    }

    @Test func licenseCosmeticEquippedAnalyticsEvent() {
        let event = AnalyticsService.Event.licenseCosmeticEquipped(cosmeticId: "gold", source: "profile")
        #expect(event.name == "license_cosmetic_equipped")
        #expect(event.parameters?["cosmetic_id"] as? String == "gold")
        #expect(event.parameters?["source"] as? String == "profile")
    }
}
