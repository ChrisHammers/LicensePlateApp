//
//  AvatarExtraTests.swift
//  LicensePlateAppTests
//
//  Rings and avatar colors: every one has a name and no paid color, only an owned one is kept, the
//  picker says how to earn the others, and the picks travel with the profile.
//

import FirebaseFirestore
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import LicensePlateApp

@MainActor
struct AvatarExtraTests {

    /// The shipped catalog: rank 8 gives the teal ring, 12 the steel color, 13 the navy ring.
    private func grants(rank: Int, known: Bool = true) -> ProgressionItemGrants {
        ProgressionItemGrants(
            catalog: .bundledFile, rankLevel: rank, earnedAchievementIds: [], isProgressionKnown: known
        )
    }

    private func ownership(
        rank: Int = 1, known: Bool = true, tagsKnown: Bool = true, unlocked: Set<AvatarUnlockSource> = []
    ) -> AvatarExtraOwnership {
        AvatarExtraOwnership(
            grants: grants(rank: rank, known: known), tagsKnown: tagsKnown, isUnlocked: { unlocked.contains($0) }
        )
    }

    private func ring(_ id: String) throws -> AvatarRing {
        try #require(AvatarRingCatalog.definition(byId: id))
    }

    private func variant(_ id: String) throws -> AvatarVariant {
        try #require(AvatarVariantCatalog.definition(byId: id))
    }

    // MARK: - Registries

    @Test func everyRingAndColorHasItsOwnIdAndANameInEveryLanguage() throws {
        #expect(Set(AvatarRingCatalog.all.map(\.id)).count == AvatarRingCatalog.all.count)
        #expect(Set(AvatarVariantCatalog.all.map(\.id)).count == AvatarVariantCatalog.all.count)
        let keys = AvatarRingCatalog.all.map { "avatar_ring.\($0.id).name" }
            + AvatarVariantCatalog.all.map { "avatar_variant.\($0.id).name" }
        for language in ConsentTextBundles.languages {
            for key in keys {
                #expect(try !ConsentTextBundles.value(for: key, language: language).isEmpty, "\(language) \(key)")
            }
        }
        for ring in AvatarRingCatalog.all {
            #expect(ProgressionItemRegistry.exists(kind: .ring, id: ring.id))
        }
        for variant in AvatarVariantCatalog.all {
            #expect(ProgressionItemRegistry.exists(kind: .avatarVariant, id: variant.id))
        }
        #expect(!ProgressionItemRegistry.exists(kind: .ring, id: "steel"))
        #expect(!ProgressionItemRegistry.exists(kind: .avatarVariant, id: "teal"))
    }

    /// Gold and royal purple are kept for paying customers, and a ring must stay visible on the
    /// app's background in light and dark (3:1).
    @Test func noRingUsesAPaidColorAndEachIsVisible() throws {
        for ring in AvatarRingCatalog.all {
            guard let color = ring.color else { continue }
            for style in [UIUserInterfaceStyle.light, .dark] {
                let traits = UITraitCollection(userInterfaceStyle: style)
                let line = UIColor(color).resolvedColor(with: traits)
                var hue: CGFloat = 0
                line.getHue(&hue, saturation: nil, brightness: nil, alpha: nil)
                #expect((90...240).contains(hue * 360), "\(ring.id)")
                let ground = luminance(UIColor(Color.Theme.background).resolvedColor(with: traits))
                let (high, low) = (max(luminance(line), ground), min(luminance(line), ground))
                #expect((high + 0.05) / (low + 0.05) >= 3, "\(ring.id) \(style.rawValue)")
            }
        }
    }

    private func luminance(_ color: UIColor) -> Double {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: nil)
        func linear(_ value: CGFloat) -> Double {
            let value = Double(value)
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    @Test func aStoredRingIsDrawnOnlyWhenThereIsSomethingToDraw() {
        #expect(AvatarRingCatalog.drawn(id: "teal")?.id == "teal")
        for id in [nil, "none", "no_such_ring"] {
            #expect(AvatarRingCatalog.drawn(id: id) == nil)
        }
    }

    // MARK: - Colors on avatars

    @Test func aColorThatDoesNotWorkOnTheAvatarShowsTheOriginal() {
        #expect(AvatarVariantCatalog.shown(variantId: "steel", onAvatarId: "raccoon").id == "steel")
        #expect(AvatarVariantCatalog.shown(variantId: "steel", onAvatarId: nil) == AvatarVariantCatalog.original)
        #expect(AvatarVariantCatalog.shown(variantId: "nope", onAvatarId: "raccoon") == AvatarVariantCatalog.original)
        #expect(AvatarVariantCatalog.shown(variantId: nil, onAvatarId: "raccoon") == AvatarVariantCatalog.original)

        let drawn = AvatarVariant(id: "drawn", source: .free, art: .drawn(["raccoon": "raccoon_red"]))
        #expect(drawn.applies(toAvatarId: "raccoon"))
        #expect(!drawn.applies(toAvatarId: "dog"))
        #expect(drawn.sampleAvatarId == "raccoon")
        let some = AvatarVariant(id: "some", source: .free, art: .treatment(.steel), avatarIds: ["dog"])
        #expect(some.applies(toAvatarId: "dog"))
        #expect(!some.applies(toAvatarId: "raccoon"))
    }

    @Test func steelIsMadeOncePerAvatarAndLosesTheColors() throws {
        let plain = try #require(AvatarCatalog.image(forAvatarId: "raccoon"))
        let steel = try #require(AvatarCatalog.image(forAvatarId: "raccoon", variantId: "steel"))
        #expect(steel !== plain)
        #expect(AvatarCatalog.image(forAvatarId: "raccoon", variantId: "steel") === steel, "kept, not made again")
        #expect(steel.size.width == steel.size.height)
        #expect(steel.size.width * steel.scale <= 512)
        #expect(maxSaturation(steel) < maxSaturation(plain))
        #expect(maxSaturation(steel) < 0.35)
        // Every avatar can be made, and an unknown color is the plain picture.
        for avatar in AvatarCatalog.allAvatars where UIImage(named: avatar.assetName) != nil {
            #expect(AvatarCatalog.image(forAvatarId: avatar.id, variantId: "steel") != nil, "\(avatar.id)")
        }
        #expect(AvatarCatalog.image(forAvatarId: "raccoon", variantId: "nope")?.size == plain.size)
        #expect(AvatarCatalog.image(forAvatarId: "nobody", variantId: "steel") == nil)
    }

    /// The strongest color among the opaque pixels of a small copy.
    private func maxSaturation(_ image: UIImage) -> Double {
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let source = image.cgImage, let context = CGContext(
            data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return -1 }
        context.draw(source, in: CGRect(x: 0, y: 0, width: side, height: side))
        var strongest = 0.0
        for start in stride(from: 0, to: pixels.count, by: 4) where pixels[start + 3] == 255 {
            let channels = pixels[start..<start + 3].map(Double.init)
            // Near-black pixels have a meaningless saturation.
            guard let high = channels.max(), let low = channels.min(), high > 60 else { continue }
            strongest = max(strongest, (high - low) / high)
        }
        return strongest
    }

    // MARK: - Ownership

    @Test func freeOnesAreEveryonesAndCatalogOnesComeWithTheirRank() throws {
        for extra in [AvatarRingCatalog.none, try ring("blue")] { #expect(ownership().owns(extra)) }
        #expect(ownership().owns(AvatarVariantCatalog.original))
        #expect(try !ownership(rank: 7).owns(ring("teal")))
        #expect(try ownership(rank: 8).owns(ring("teal")))
        #expect(try !ownership(rank: 11).owns(variant("steel")))
        #expect(try ownership(rank: 12).owns(variant("steel")))
        #expect(try !ownership(rank: 12).owns(ring("navy_double")))
        #expect(try ownership(rank: 13).owns(ring("navy_double")))
    }

    @Test func anAccountRingFollowsTheAccount() {
        let founder = AvatarRing(id: "probe", source: .account(.founder), color: .green)
        #expect(ownership(unlocked: [.founder]).owns(founder))
        #expect(!ownership(unlocked: [.gold]).owns(founder))
        #expect(ownership(tagsKnown: false).mayUse(founder, equippedId: "probe"))
        #expect(!ownership(tagsKnown: false).mayUse(founder, equippedId: nil))
        #expect(!ownership().mayUse(founder, equippedId: "probe"))
        #expect(ownership().lock(for: founder).analyticsSource == "founder")
    }

    @Test func reconcileTakesOffOnlyWhatIsKnownNotToBeTheirs() {
        let user = AppUser(userName: "Scout", equippedRingId: "teal", equippedAvatarVariantId: "steel")
        #expect(!ownership(known: false).reconcile(user))
        #expect(!ownership(rank: 12).reconcile(user))
        #expect(user.equippedRingId == "teal")
        #expect(user.equippedAvatarVariantId == "steel")

        #expect(ownership(rank: 8).reconcile(user))
        #expect(user.equippedRingId == "teal")
        #expect(user.equippedAvatarVariantId == nil)
        #expect(ownership(rank: 1).reconcile(user))
        #expect(user.equippedRingId == nil)
        #expect(!ownership(rank: 1).reconcile(user))

        user.equippedRingId = "blue"
        #expect(!ownership(rank: 1).reconcile(user), "a free ring stays")
        user.equippedRingId = "no_such_ring"
        #expect(ownership(rank: 20, known: false).reconcile(user))
        #expect(user.equippedRingId == nil)
    }

    // MARK: - Profile record and license card

    @Test func thePicksAreSentAndNothingPickedIsSentAsARemoval() {
        let auth = FirebaseAuthService()
        let user = AppUser(userName: "Scout", equippedRingId: "teal", equippedAvatarVariantId: "steel")
        var data = auth.firestoreDataFromAppUser(user)
        #expect(data["equippedRingId"] as? String == "teal")
        #expect(data["equippedAvatarVariantId"] as? String == "steel")
        user.equippedRingId = nil
        user.equippedAvatarVariantId = nil
        data = auth.firestoreDataFromAppUser(user)
        #expect(data["equippedRingId"] is FieldValue)
        #expect(data["equippedAvatarVariantId"] is FieldValue)
    }

    @Test func theLicensePhotoHasThePlayersRing() {
        let user = AppUser(userName: "Scout", equippedRingId: "teal")
        #expect(UserDriversLicenseBuilder.make(from: ProfileLicenseInputs(user: user)).photoRing?.id == "teal")
        user.equippedRingId = nil
        #expect(UserDriversLicenseBuilder.make(from: ProfileLicenseInputs(user: user)).photoRing == nil)
    }

    // MARK: - Picker

    private func picker(
        _ user: AppUser, rank: Int, known: Bool = true, _ analytics: ItemPickerAnalyticsSpy? = nil
    ) -> AvatarExtrasPickerViewModel {
        AvatarExtrasPickerViewModel(
            user: user, grants: grants(rank: rank, known: known), analytics: analytics ?? ItemPickerAnalyticsSpy()
        ) { _, grants in
            AvatarExtraOwnership(grants: grants, tagsKnown: true, isUnlocked: { _ in false })
        }
    }

    private func scout(ring: String? = nil, variant: String? = nil) -> AppUser {
        AppUser(userName: "Scout", avatarId: "raccoon", equippedRingId: ring, equippedAvatarVariantId: variant)
    }

    @Test func aNewPlayerSeesTheFreeOnesPickedAndTheOthersLocked() {
        let viewModel = picker(scout(), rank: 1)
        #expect(viewModel.ringTiles.map(\.id) == ["none", "blue", "teal", "navy_double"])
        #expect(viewModel.ringTiles.map(\.isLocked) == [false, false, true, true])
        #expect(viewModel.ringTiles.filter(\.isPicked).map(\.id) == ["none"])
        #expect(viewModel.variantTiles.map(\.id) == ["original", "steel"])
        #expect(viewModel.variantTiles.map(\.isLocked) == [false, true])
        #expect(viewModel.variantTiles.filter(\.isPicked).map(\.id) == ["original"])
        #expect(viewModel.pickedNames(onAvatarId: "raccoon").isEmpty)
        #expect(!viewModel.apply())
    }

    @Test func aLockedOneExplainsItselfAndIsNotPicked() throws {
        let analytics = ItemPickerAnalyticsSpy()
        let user = scout()
        let viewModel = picker(user, rank: 1, analytics)
        let teal = try #require(viewModel.ringTiles.first { $0.id == "teal" })
        let steel = try #require(viewModel.variantTiles.first { $0.id == "steel" })
        #expect(teal.lock?.instruction == grants(rank: 1).lockText(for: .init(kind: .ring, id: "teal")).instruction)

        viewModel.tapRing(teal)
        #expect(viewModel.explained == teal)
        viewModel.tapVariant(steel)
        #expect(viewModel.explained == steel)

        #expect(!viewModel.apply())
        #expect(user.equippedRingId == nil)
        #expect(user.equippedAvatarVariantId == nil)
        #expect(analytics.names == ["ring_locked_tapped", "avatar_variant_locked_tapped"])
    }

    @Test func pickingAndTakingOff() throws {
        let analytics = ItemPickerAnalyticsSpy()
        let user = scout()
        let viewModel = picker(user, rank: 13, analytics)

        viewModel.tapRing(try #require(viewModel.ringTiles.first { $0.id == "teal" }))
        viewModel.tapVariant(try #require(viewModel.variantTiles.first { $0.id == "steel" }))
        #expect(viewModel.ringTiles.filter(\.isPicked).map(\.id) == ["teal"])
        #expect(viewModel.variantTiles.filter(\.isPicked).map(\.id) == ["steel"])
        #expect(viewModel.pickedNames(onAvatarId: "raccoon")
            == ["avatar_variant.steel.name".localized, "avatar_ring.teal.name".localized])
        #expect(user.equippedRingId == nil, "nothing is written before Save")
        #expect(viewModel.apply())
        #expect(user.equippedRingId == "teal")
        #expect(user.equippedAvatarVariantId == "steel")
        #expect(!viewModel.apply(), "nothing new to save")

        viewModel.tapRing(try #require(viewModel.ringTiles.first { $0.id == "none" }))
        viewModel.tapVariant(try #require(viewModel.variantTiles.first { $0.id == "original" }))
        #expect(viewModel.apply())
        #expect(user.equippedRingId == nil)
        #expect(user.equippedAvatarVariantId == nil)
        #expect(analytics.names == [
            "avatar_variant_equipped", "ring_equipped", "avatar_variant_equipped", "ring_equipped",
        ])
    }

    @Test func aRankUpUnlocksWhileThePickerIsOpen() {
        let viewModel = picker(scout(), rank: 7)
        #expect(viewModel.ringTiles.first { $0.id == "teal" }?.isLocked == true)
        viewModel.refresh(grants: grants(rank: 8))
        #expect(viewModel.ringTiles.first { $0.id == "teal" }?.isLocked == false)
    }

    @Test func storedPicksStayUntilProgressionIsKnown() {
        let viewModel = picker(scout(ring: "teal", variant: "steel"), rank: 1, known: false)
        #expect(viewModel.pickedRingId == "teal")
        #expect(viewModel.pickedVariantId == "steel")
        #expect(viewModel.ringTiles.first { $0.id == "teal" }?.isLocked == false)
        viewModel.refresh(grants: grants(rank: 1))
        #expect(viewModel.pickedRingId == "none")
        #expect(viewModel.pickedVariantId == "original")
        #expect(viewModel.ringTiles.first { $0.id == "teal" }?.isLocked == true)
    }

    /// The color works on every avatar the player goes through and stays picked.
    @Test func changingTheAvatarKeepsThePicks() {
        let user = scout(ring: "teal", variant: "steel")
        let viewModel = picker(user, rank: 13)
        viewModel.setAvatar(nil)
        #expect(viewModel.variantTiles.map(\.id) == ["original"], "no avatar, no colors to offer")
        viewModel.setAvatar("dog")
        #expect(viewModel.variantTiles.filter(\.isPicked).map(\.id) == ["steel"])
        #expect(!viewModel.apply())
        #expect(user.equippedAvatarVariantId == "steel")
    }
}
