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

    @Test func equipWritesEquippedLicenseCosmeticIdOntoAppUser() {
        let userId = "license-cosmetic-equip-\(UUID().uuidString)"
        let user = AppUser(id: userId, userName: "Scout")
        let store = LicenseCosmeticStore.shared
        store.configure(user: user, rankLevel: 1)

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
        store.configure(user: user, rankLevel: 1)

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
        store.configure(user: user, rankLevel: 1)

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
            ("platinum", .royale), ("founder", .founder)
        ]
        for (id, source) in cases {
            #expect(LicenseCosmetic.first(id).source.membership == source)
            #expect(LicenseCosmeticStore.computeOwnedIDs(rankLevel: 1, isUnlocked: Self.only(source)).contains(id))
            #expect(!LicenseCosmeticStore.computeOwnedIDs(rankLevel: 1, isUnlocked: Self.nothingUnlocked).contains(id))
        }
    }

    @Test func starterRankAndSeasonStylesStayOwnedDuringTheTryout() {
        let owned = LicenseCosmeticStore.computeOwnedIDs(rankLevel: 1, isUnlocked: Self.nothingUnlocked)
        let free = LicenseCosmetic.catalog.filter { $0.source.membership == nil }.map(\.id)
        #expect(!free.isEmpty)
        #expect(Set(free) == owned)
    }

    @Test func founderCanEquipTheFounderStyle() {
        let user = AppUser(id: "license-founder-\(UUID().uuidString)", userName: "Scout")
        let store = LicenseCosmeticStore.shared
        store.configure(user: user, rankLevel: 1, isUnlocked: Self.only(.founder), entitlementsKnown: true)

        store.equip("founder")

        #expect(store.equippedID == "founder")
        #expect(user.equippedLicenseCosmeticId == "founder")
    }

    @Test func nonMemberCannotEquipAnAccountStyle() {
        let user = AppUser(id: "license-nonmember-\(UUID().uuidString)", userName: "Scout")
        let store = LicenseCosmeticStore.shared
        store.configure(user: user, rankLevel: 1, isUnlocked: Self.nothingUnlocked, entitlementsKnown: true)

        store.equip("founder")
        store.equip("platinum")

        #expect(store.equippedID != "founder" && store.equippedID != "platinum")
        #expect(user.equippedLicenseCosmeticId != "founder" && user.equippedLicenseCosmeticId != "platinum")
    }

    @Test func equippedAccountStyleSurvivesUntilTagsAreRead() {
        let user = AppUser(id: "license-unread-\(UUID().uuidString)", userName: "Scout",
                           equippedLicenseCosmeticId: "founder")
        let store = LicenseCosmeticStore.shared
        store.configure(user: user, rankLevel: 1, isUnlocked: Self.nothingUnlocked, entitlementsKnown: false)

        #expect(store.equippedID == "founder")
        #expect(user.equippedLicenseCosmeticId == "founder")
        // Only the equipped one is kept; other account styles stay locked.
        #expect(!store.ownedIDs.contains("platinum"))
    }

    @Test func equippedAccountStyleFallsBackOnceTagsSayNotUnlocked() {
        let user = AppUser(id: "license-revoked-\(UUID().uuidString)", userName: "Scout",
                           equippedLicenseCosmeticId: "founder")
        let store = LicenseCosmeticStore.shared
        store.configure(user: user, rankLevel: 1, isUnlocked: Self.nothingUnlocked, entitlementsKnown: true)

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
