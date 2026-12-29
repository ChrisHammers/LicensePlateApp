//
//  SchemaVersions.swift
//  LicensePlateApp
//
//  One schema version, the current one, and no hand-written migration stage.
//
//  Why (found 2026-12-29 on a simulator, a store of the build before opened with this one):
//  the earlier arrangement kept older versions as frozen copies of the user row
//  (`SchemaVersion1.AppUser`, `SchemaVersion2.AppUser`) beside the live `AppUser`. SwiftData
//  resolved all of them to the live class, so every version had the same model and the first
//  real migration stopped the app at launch with "Duplicate version checksums detected".
//  With one version and no stage, SwiftData migrates an older store by itself when a change is
//  an added optional value or a value with a default (checked the same day: the store of the
//  previous build opened and got its two new columns).
//
//  Rule for the next change of a @Model: keep it to an added optional value or one with a
//  default, raise the version number below, and run `.claude/tools/migration_open_check.sh`
//  with a store of the previous build before it reaches a device. Anything else (a rename, a
//  removed value, a changed type) needs a real migration and its own design.
//
//  Version 3 added `AppUser.equippedRingId` and `AppUser.equippedAvatarVariantId`.
//

import Foundation
import SwiftData

// MARK: - Schema Version 3 (equippedRingId and equippedAvatarVariantId on AppUser)

enum SchemaVersion3: VersionedSchema {
    static var versionIdentifier: Schema.Version {
        Schema.Version(3, 0, 0)
    }

    static var models: [any PersistentModel.Type] {
        [
            AppUser.self,
            Friendship.self,
            Invite.self,
            Family.self,
            FamilyMember.self,
            PendingJoinRequest.self,
            ShareCode.self,
            TripSessionEntity.self,
            GameInstanceEntity.self,
            GameScoreSnapshotEntity.self,
            TripInvite.self,
            TripActivityEventEntity.self,
            SyncQueueItemEntity.self,
            RemoteSyncMetadataEntity.self,
            PendingTripLeaveEntity.self,
            UserLifetimeStatsEntity.self,
            PublicLifetimeStatsCacheEntity.self,
            XpLedgerEventEntity.self,
            DiscoveryResolutionEntity.self,
            UserAchievementEntity.self,
            TripRoutePointEntity.self
        ]
    }
}

// MARK: - Migration Plan

enum AppMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [SchemaVersion3.self]
    }

    static var stages: [MigrationStage] {
        []
    }
}

// MARK: - Current Schema

typealias CurrentSchema = SchemaVersion3
