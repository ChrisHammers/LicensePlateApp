//
//  UserBadgeTests.swift
//  LicensePlateAppTests
//
//  Badges: every one has a name and two drawings, only an owned one is worn, and the picker says
//  how to earn the others.
//

import FirebaseFirestore
import Foundation
import Testing
import UIKit
@testable import LicensePlateApp

@MainActor
struct UserBadgeTests {

    /// The shipped catalog: rank 4 gives the compass.
    static func grants(rank: Int, known: Bool = true) -> ProgressionItemGrants {
        ProgressionItemGrants(
            catalog: .bundledFile, rankLevel: rank, earnedAchievementIds: [], isProgressionKnown: known
        )
    }

    static func ownership(
        rank: Int = 1,
        known: Bool = true,
        familyId: String? = nil,
        role: String? = nil,
        tagsKnown: Bool = true,
        unlocked: Set<AvatarUnlockSource> = []
    ) -> UserBadgeOwnership {
        UserBadgeOwnership(
            grants: grants(rank: rank, known: known),
            entitlement: EntitlementState(
                userTier: .signedUp, familyId: familyId, wasEverInFamily: familyId != nil,
                familyRole: role, tags: [], creatorTierForFamily: nil
            ),
            tagsKnown: tagsKnown,
            isUnlocked: { unlocked.contains($0) }
        )
    }

    private func badge(_ id: String) throws -> UserBadgeDefinition {
        try #require(UserBadgeCatalog.definition(byId: id))
    }

    // MARK: - Registry

    @Test func everyBadgeHasItsOwnIdANameAndTwoDrawings() throws {
        #expect(Set(UserBadgeCatalog.all.map(\.id)).count == UserBadgeCatalog.all.count)
        for badge in UserBadgeCatalog.all {
            #expect(badge.outline != badge.filled, "\(badge.id)")
            for drawing in [badge.outline, badge.filled] {
                switch drawing {
                case .asset(let name):
                    let image = try #require(UIImage(named: name), "\(name)")
                    #expect(image.renderingMode == .alwaysTemplate, "\(name)")
                case .symbol(let name):
                    #expect(UIImage(systemName: name) != nil, "\(name)")
                }
            }
            for language in ConsentTextBundles.languages {
                let name = try ConsentTextBundles.value(for: "user_badge.\(badge.id).name", language: language)
                #expect(!name.isEmpty, "\(language) \(badge.id)")
            }
        }
        #expect(ProgressionItemRegistry.exists(kind: .badge, id: "compass"))
        #expect(!ProgressionItemRegistry.exists(kind: .badge, id: "nope"))
    }

    /// Owner 2026-12-30: the Founder's mark is the flag; the star is Gold's.
    @Test func theFounderBadgeIsTheFlagNotTheStar() throws {
        let founder = try badge("founder")
        #expect(founder.outline == .asset("badge.founder"))
        #expect(founder.filled == .asset("badge.founder.fill"))
        #expect(founder.source == .account(.founder))
        #expect(AvatarUnlockSource.founder.lockIconName == "flag.fill")
        #expect(AvatarUnlockSource.gold.lockIconName == "star.fill")
    }

    // MARK: - Ownership

    @Test func aCatalogBadgeIsOwnedFromItsRankOn() throws {
        let compass = try badge("compass")
        #expect(!Self.ownership(rank: 3).owns(compass))
        #expect(Self.ownership(rank: 4).owns(compass))
        // Another badge of the same kind, which nothing names.
        let globe = try badge("globe")
        #expect(!Self.ownership(rank: 20).owns(globe))
    }

    @Test func accountBadgesFollowTheAccount() {
        #expect(Self.ownership(unlocked: [.founder]).owns(UserBadgeCatalog.founder))
        #expect(!Self.ownership().owns(UserBadgeCatalog.founder))
        #expect(Self.ownership(unlocked: [.family]).owns(UserBadgeCatalog.familyMember))
        for (role, isCaptain) in [("captain", true), ("creator", true), ("sergeant", false), ("scout", false)] {
            #expect(Self.ownership(familyId: "f", role: role).owns(UserBadgeCatalog.familyCaptain) == isCaptain, "\(role)")
        }
        #expect(!Self.ownership(role: "captain").owns(UserBadgeCatalog.familyCaptain))
    }

    @Test func aWornBadgeStaysUntilItIsKnownNotToBeTheirs() {
        #expect(Self.ownership(known: false).shownBadgeId(equippedId: "compass") == "compass")
        #expect(Self.ownership().shownBadgeId(equippedId: "compass") == nil)
        #expect(Self.ownership(tagsKnown: false).shownBadgeId(equippedId: "founder") == "founder")
        #expect(Self.ownership().shownBadgeId(equippedId: "founder") == nil)
        // The family is on the profile, its members have not loaded.
        #expect(Self.ownership(familyId: "f").shownBadgeId(equippedId: "family_captain") == "family_captain")
        #expect(Self.ownership(familyId: "f", role: "scout").shownBadgeId(equippedId: "family_captain") == nil)
        #expect(Self.ownership(rank: 20, known: false).shownBadgeId(equippedId: "no_such_badge") == nil)
        #expect(Self.ownership(rank: 20).shownBadgeId(equippedId: nil) == nil)
    }

    @Test func reconcileTakesOffOnlyABadgeThatIsNotTheirs() {
        let user = AppUser(userName: "Scout", equippedBadgeId: "compass")
        #expect(!Self.ownership(known: false).reconcile(user))
        #expect(!Self.ownership(rank: 4).reconcile(user))
        #expect(user.equippedBadgeId == "compass")
        #expect(Self.ownership(rank: 3).reconcile(user))
        #expect(user.equippedBadgeId == nil)
        #expect(!Self.ownership(rank: 3).reconcile(user))
    }

    // MARK: - License card and profile record

    @Test func theWornBadgeIsTheStampOnTheFrontOfTheLicense() throws {
        let user = AppUser(userName: "Scout", equippedBadgeId: "compass")
        let name = "user_badge.compass.name".localized
        // Another player: as their profile gives it.
        let stamp = try #require(UserDriversLicenseBuilder.licenseStamp(for: user))
        #expect(stamp.drawing == .asset("badge.compass.fill"))
        #expect(stamp.text == name.uppercased())
        #expect(stamp.badgeName == name)
        // The card's own accent color, so the stamp reads on every license style.
        #expect(stamp.color == nil)
        #expect(UserDriversLicenseBuilder.licenseStamp(for: user, ownership: Self.ownership(rank: 4)) != nil)
        #expect(UserDriversLicenseBuilder.licenseStamp(for: user, ownership: Self.ownership(rank: 3)) == nil)
        user.equippedBadgeId = "no_such_badge"
        #expect(UserDriversLicenseBuilder.licenseStamp(for: user) == nil)
    }

    /// Owner 2026-12-30: the back of the license is for achievement icons later, not the worn badge.
    @Test func theBackOfTheLicenseShowsNoWornBadge() {
        let user = AppUser(userName: "Scout", equippedBadgeId: "compass")
        let license = UserDriversLicenseBuilder.make(from: ProfileLicenseInputs(user: user))
        #expect(license.badges.isEmpty)
        #expect(license.stamp?.badgeName == "user_badge.compass.name".localized)
        #expect(UserDriversLicenseBuilder.make(from: ProfileLicenseInputs(user: AppUser(userName: "Scout"))).stamp == nil)
    }

    @Test func theFrontHasOneStamp_theWornBadgeBeforeTheStylesOwn() throws {
        var license = UserDriversLicenseBuilder.make(from: ProfileLicenseInputs(user: AppUser(userName: "Scout")))
        #expect(license.frontStamp(for: .standard) == nil)
        #expect(license.frontStamp(for: .founder)?.text == "license_card.stamp.founder".localized)
        license.stamp = UserDriversLicenseBuilder.stamp(for: try badge("compass"))
        #expect(license.frontStamp(for: .standard)?.badgeName == "user_badge.compass.name".localized)
        #expect(license.frontStamp(for: .founder)?.badgeName == "user_badge.compass.name".localized)
    }

    /// Owner 2026-12-30: not on the profile picture for now; rings and frames will carry icons.
    @Test func theWornBadgeIsNotDrawnOnTheProfilePicture() {
        #expect(!AvatarBadgeView.drawsWornBadge)
    }

    @Test func noBadgeIsSentAsARemoval() {
        let auth = FirebaseAuthService()
        let user = AppUser(userName: "Scout", equippedBadgeId: "compass")
        #expect(auth.firestoreDataFromAppUser(user)["equippedBadgeId"] as? String == "compass")
        user.equippedBadgeId = nil
        #expect(auth.firestoreDataFromAppUser(user)["equippedBadgeId"] is FieldValue)
    }

    // MARK: - Picker

    private func picker(
        _ user: AppUser, _ ownership: UserBadgeOwnership, _ analytics: ItemPickerAnalyticsSpy? = nil
    ) -> BadgePickerViewModel {
        BadgePickerViewModel(user: user, grants: ownership.grants, analytics: analytics ?? ItemPickerAnalyticsSpy()) { _, grants in
            UserBadgeOwnership(
                grants: grants, entitlement: ownership.entitlement,
                tagsKnown: ownership.tagsKnown, isUnlocked: ownership.isUnlocked
            )
        }
    }

    @Test func thePickerListsOnlyBadgesWithAWayToGetThem() {
        let tiles = picker(AppUser(userName: "Scout"), Self.ownership(rank: 1)).tiles
        #expect(Set(tiles.map(\.id)) == ["founder", "family_member", "family_captain", "compass"])
        #expect(tiles.filter(\.isLocked).count == tiles.count)
    }

    @Test func aLockedBadgeExplainsItselfAndIsNotPicked() throws {
        let analytics = ItemPickerAnalyticsSpy()
        let user = AppUser(userName: "Scout")
        let viewModel = picker(user, Self.ownership(rank: 3), analytics)
        let compass = try #require(viewModel.tiles.first { $0.id == "compass" })
        let expected = Self.grants(rank: 3).lockText(for: .init(kind: .badge, id: "compass"))
        #expect(compass.lock?.label == expected.label)
        #expect(compass.lock?.instruction == expected.instruction)

        viewModel.tap(compass)

        #expect(viewModel.explained == compass)
        #expect(viewModel.pickedId == nil)
        #expect(!viewModel.apply())
        #expect(analytics.names == ["badge_locked_tapped"])
    }

    @Test func pickingAndTakingOffABadge() throws {
        let analytics = ItemPickerAnalyticsSpy()
        let user = AppUser(userName: "Scout")
        let viewModel = picker(user, Self.ownership(rank: 4), analytics)
        let first = try #require(viewModel.tiles.first)
        #expect(first.id == "compass", "owned badges come first")

        viewModel.tap(first)
        #expect(viewModel.tiles.filter(\.isPicked).map(\.id) == ["compass"])
        #expect(user.equippedBadgeId == nil, "nothing is written before Save")
        #expect(viewModel.apply())
        #expect(user.equippedBadgeId == "compass")

        viewModel.pickNone()
        #expect(viewModel.tiles.filter(\.isPicked).isEmpty)
        #expect(viewModel.apply())
        #expect(user.equippedBadgeId == nil)
        #expect(analytics.names == ["badge_equipped", "badge_equipped"])
    }

    @Test func aRankUpUnlocksTheBadgeWhileThePickerIsOpen() {
        let viewModel = picker(AppUser(userName: "Scout"), Self.ownership(rank: 3))
        #expect(viewModel.tiles.first { $0.id == "compass" }?.isLocked == true)
        viewModel.refresh(grants: Self.grants(rank: 4))
        #expect(viewModel.tiles.first { $0.id == "compass" }?.isLocked == false)
    }

    @Test func theWornBadgeStaysPickedUntilProgressionIsKnown() {
        let user = AppUser(userName: "Scout", equippedBadgeId: "compass")
        let viewModel = picker(user, Self.ownership(rank: 1, known: false))
        #expect(viewModel.pickedId == "compass")
        #expect(viewModel.tiles.first { $0.id == "compass" }?.isLocked == false)
        viewModel.refresh(grants: Self.grants(rank: 1))
        #expect(viewModel.pickedId == nil)
        #expect(viewModel.tiles.first { $0.id == "compass" }?.isLocked == true)
    }
}

@MainActor
final class ItemPickerAnalyticsSpy: AnalyticsLogging {
    private(set) var names: [String] = []
    func log(_ event: AnalyticsService.Event) { names.append(event.name) }
    func setUserProperty(_ value: String?, forName name: String) {}
}
