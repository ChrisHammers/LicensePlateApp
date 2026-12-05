//
//  AvatarPickerFilterTests.swift
//  LicensePlateAppTests
//
//  The avatar grid (laid out like the explorers license styles screen, 2026-12-03):
//  which cards each filter shows and in what order.
//

import Testing
@testable import LicensePlateApp

@MainActor
struct AvatarPickerFilterTests {

    /// Catalog order with locked and unlocked mixed: guest (unlocked), sign-up (locked),
    /// guest (unlocked), founder (locked), family (unlocked).
    private static let items: [AvatarDisplayItem] = [
        AvatarDisplayItem(from: AvatarItem(id: "a", displayName: "A", unlockSource: .guest), isUnlocked: true),
        AvatarDisplayItem(from: AvatarItem(id: "b", displayName: "B", unlockSource: .signedUp), isUnlocked: false),
        AvatarDisplayItem(from: AvatarItem(id: "c", displayName: "C", unlockSource: .guest), isUnlocked: true),
        AvatarDisplayItem(from: AvatarItem(id: "d", displayName: "D", unlockSource: .founder), isUnlocked: false),
        AvatarDisplayItem(from: AvatarItem(id: "e", displayName: "E", unlockSource: .family), isUnlocked: true)
    ]

    @Test func allPutsUnlockedFirstAndKeepsCatalogOrderInEachGroup() {
        let ids = AvatarPickerView.Filter.all.visibleItems(from: Self.items).map(\.id)
        #expect(ids == ["a", "c", "e", "b", "d"])
    }

    @Test func unlockedShowsOnlyUnlocked() {
        let ids = AvatarPickerView.Filter.unlocked.visibleItems(from: Self.items).map(\.id)
        #expect(ids == ["a", "c", "e"])
    }

    @Test func lockedShowsOnlyLocked() {
        let ids = AvatarPickerView.Filter.locked.visibleItems(from: Self.items).map(\.id)
        #expect(ids == ["b", "d"])
    }

    @Test func everyAvatarAppearsExactlyOnceUnderAll() {
        let catalog = AvatarCatalog.allAvatars.enumerated().map { index, item in
            AvatarDisplayItem(from: item, isUnlocked: index.isMultiple(of: 2))
        }
        let ids = AvatarPickerView.Filter.all.visibleItems(from: catalog).map(\.id)
        #expect(ids.sorted() == catalog.map(\.id).sorted())
        #expect(Set(ids).count == ids.count)
    }

    // MARK: Rarity (owner 2026-12-03: the card label is the rarity, as on the license cards)

    @Test func displayItemCarriesTheCatalogRarity() {
        for avatar in AvatarCatalog.allAvatars {
            #expect(AvatarDisplayItem(from: avatar, isUnlocked: true).rarity == avatar.rarity)
        }
    }

    @Test func founderAvatarsAreMythicAndGuestAvatarsCommon() {
        #expect(AvatarCatalog.founderAvatars.allSatisfy { $0.rarity == .mythic })
        #expect(AvatarCatalog.guestAvatars.allSatisfy { $0.rarity == .common })
    }
}
