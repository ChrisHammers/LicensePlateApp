//
//  LifetimeFoundRegions.swift
//  LicensePlateApp
//
//  The states and provinces a user has found at least once, ever: the explorers license's
//  STATES & PROVINCES. Owner 2026-12-03: the card read 726/101 because it was fed
//  `user_progression.acceptedRegionFindCount`, which grows by one for every find.
//
//  No new store. This is the set the +20 XP "new plate" bonus is already paid from, once per
//  region for the life of the account, read the same local-first way as the XP total (OD-16):
//    * device: the `lifetime_unique_region` ledger row written at the find
//      (`XpReconciliationService.appendLocalFindBonusesIfAbsent`), so the count moves during a trip
//      and works offline and for a child who never reaches the server;
//    * server: the `lifetime_unique_region|v1|<uid>|<regionId>` keys of
//      `user_progression.appliedProgressionScopes`, so it follows the account across reinstalls.
//  Those rows are never voided (every outcome keeps the find), so an undone find stays counted, as
//  its XP does (OD-17).
//

import Foundation

enum LifetimeFoundRegions {

    /// Every region the card can count (`PlateRegion.all`, 101).
    static let catalogRegionIds: Set<String> = Set(PlateRegion.all.map(\.id))

    /// The user's found regions: their own non-voided device rows plus the server keys that name
    /// them, catalog regions only. A region counts once however many times or places it was found.
    static func regionIds(
        userId: String,
        ledgerEvents: [XpLedgerEvent],
        appliedProgressionScopeKeys: Set<String>,
        catalogRegionIds: Set<String> = LifetimeFoundRegions.catalogRegionIds
    ) -> Set<String> {
        guard !userId.isEmpty else { return [] }
        var found = Set<String>()
        for row in ledgerEvents
        where row.userId == userId && row.reasonCode == .lifetimeUniqueRegion && row.status != .voided {
            found.insert(row.itemId)
        }
        for key in appliedProgressionScopeKeys {
            if let regionId = XpServerScopeKey.regionId(fromLifetimeUniqueScope: key, userId: userId) {
                found.insert(regionId)
            }
        }
        return found.intersection(catalogRegionIds)
    }
}
