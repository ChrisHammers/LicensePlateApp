//
//  UserDriversLicenseBuilder.swift
//  LicensePlateApp
//
//  Maps profile / progression / lifetime stats into a `UserDriversLicense` for `UserDriversLicenseCard`.
//

import Foundation
import SwiftUI

struct ProfileLicenseInputs {
    let user: AppUser
    var lifetimeStats: UserLifetimeStats?
    var totalXp: Int = 0
    /// Different states and provinces found (`LifetimeFoundRegions`) — never a count of finds.
    /// Nil for another user's card: no per-region data for them reaches this device.
    var uniqueRegionCount: Int?
    var competitiveFirstPlaceFinishes: Int = 0
    var isRoyale: Bool = false
    /// For this phone's own player: only a badge they have is drawn. Nil for another user, whose
    /// badge is drawn as their profile gives it.
    var badgeOwnership: UserBadgeOwnership?
}

enum UserDriversLicenseBuilder {

    static func make(
        from inputs: ProfileLicenseInputs,
        catalogProvider: ProgressionCatalogProviding = ProgressionCatalogProvider.shared
    ) -> UserDriversLicense {
        let stats = inputs.lifetimeStats
        let xp = max(0, inputs.totalXp)
        let ladder = ProgressionCatalogProjection.rankLadder(from: catalogProvider.current)
        let rank = ladder.currentRank(xp: xp)
        let discoveries = stats?.totalDiscoveries ?? 0
        let regionTotal = LifetimeFoundRegions.catalogRegionIds.count
        // Another user's card keeps its earlier estimate until a per-region field reaches it.
        let regions = min(inputs.uniqueRegionCount ?? min(discoveries, 63), regionTotal)
        let isFamily = inputs.user.activeFamilyId != nil || inputs.user.wasEverInFamily

        return UserDriversLicense(
            holderName: inputs.user.displayName,
            userName: inputs.user.userName,
            issueDate: inputs.user.createdAt,
            rankLevel: rank.level,
            rankTitle: rank.title,
            statesProvincesFound: max(0, regions),
            totalStatesProvinces: regionTotal,
            platesFound: max(0, discoveries),
            tripsTaken: max(0, stats?.totalCompletedTrips ?? 0),
            gamesPlayed: max(0, stats?.totalGamesPlayed ?? 0),
            gamesWon: max(0, inputs.competitiveFirstPlaceFinishes),
            xp: xp,
            score: Int((stats?.totalWeightedScore ?? 0).rounded()),
            isRoyale: inputs.isRoyale,
            isFamilyMember: isFamily,
            stamp: licenseStamp(for: inputs.user, ownership: inputs.badgeOwnership),
            photoRing: AvatarRingCatalog.drawn(id: inputs.user.equippedRingId)
        )
    }

    /// The worn badge as the stamp on the front of the card (owner 2026-12-30). With `ownership`
    /// (this phone's own player) a badge that is not theirs gives none.
    static func licenseStamp(for user: AppUser, ownership: UserBadgeOwnership? = nil) -> LicenseStamp? {
        let shownId = ownership.map { $0.shownBadgeId(equippedId: user.equippedBadgeId) } ?? user.equippedBadgeId
        return shownId.flatMap { UserBadgeCatalog.definition(byId: $0) }.map(stamp(for:))
    }

    /// In the card's own accent color, so it reads on every license style.
    static func stamp(for badge: UserBadgeDefinition) -> LicenseStamp {
        LicenseStamp(
            text: badge.localizedName.uppercased(),
            drawing: badge.filled,
            color: nil,
            badgeName: badge.localizedName
        )
    }
}
