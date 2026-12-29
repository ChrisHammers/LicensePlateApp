//
//  AuthProfileSyncPolicy.swift
//  LicensePlateApp
//
//  Pure rules for auth session restore: hydrate-before-login-track (A),
//  login-timestamp-only cloud writes (B), and create-only-when-absent (D).
//  Contact null-safety (C) lives in ContactSearchNormalization.privateContactMergeFields.
//

import Foundation

enum AuthProfileSyncPolicy {

    /// Result of reading `users/{uid}` (distinct from thrown transport errors).
    enum DocumentLoadStatus: Equatable {
        case found
        case notFound
        case failed
    }

    /// Next step after Auth resolves a UID. Encodes hydrate-before-track ordering.
    enum BootstrapAction: Equatable {
        /// Local row exists; apply cloud profile, then login-track.
        case applyCloudThenTrackLogin
        /// No local row; insert cloud profile, then login-track.
        case insertCloudThenTrackLogin
        /// No local row and cloud doc confirmed absent; create local + save, then login-track.
        case createLocalThenTrackLogin
        /// Local row exists but cloud read failed; keep local, then login-track (timestamps only).
        case keepLocalThenTrackLogin
        /// No local row and cloud read failed; do not invent a guest profile or full-save.
        case abortWithoutCreate
    }

    /// Fields allowed on the login-tracking Firestore write (B).
    /// Identity, contact, and location must never appear here — login captures no coordinates.
    static let loginTimestampFieldKeys: Set<String> = [
        "lastDateLoggedIn",
        "lastUpdated",
    ]

    static func bootstrapAction(
        hasLocalUser: Bool,
        load: DocumentLoadStatus
    ) -> BootstrapAction {
        if hasLocalUser {
            switch load {
            case .found:
                return .applyCloudThenTrackLogin
            case .notFound, .failed:
                // Missing cloud doc with a local row: keep local (do not recreate).
                // Failed read: keep local; never overwrite cloud with a guessed guest profile.
                return .keepLocalThenTrackLogin
            }
        } else {
            switch load {
            case .found:
                return .insertCloudThenTrackLogin
            case .notFound:
                return .createLocalThenTrackLogin
            case .failed:
                return .abortWithoutCreate
            }
        }
    }

    /// Applies cloud identity onto local SwiftData (session restore / hydrate).
    ///
    /// `serverCreatedAt` is the record's own `createdAt`, or nil when the record has none
    /// (SRS L104). It is passed apart from `cloud` because the decoded `cloud.createdAt` is
    /// "now" when the record has no date.
    static func applyCloudProfile(
        _ cloud: AppUser,
        to local: AppUser,
        isAnonymous: Bool,
        syncedAt: Date = .now,
        serverCreatedAt: Date? = nil,
        keepsHeldLocalValues: Bool = false
    ) {
        adoptServerCreationDate(serverCreatedAt, to: local)
        local.userName = cloud.userName
        // firstName/lastName are never hydrated: real names are not collected (F-6 rework).
        if !isAnonymous {
            local.email = cloud.email
        }
        // N3: no phone path exists — clear any value a pre-removal build kept locally.
        local.phoneNumber = nil
        local.linkedPlatforms = cloud.linkedPlatforms
        local.avatarId = cloud.avatarId
        // SRS L121, point 2 B: a child's row that still owes its full profile to the server
        // keeps the values the server record does not hold yet, and stays marked.
        if !keepsHeldLocalValues {
            local.equippedLicenseCosmeticId = cloud.equippedLicenseCosmeticId
            local.equippedBadgeId = cloud.equippedBadgeId
            local.equippedRingId = cloud.equippedRingId
            local.equippedAvatarVariantId = cloud.equippedAvatarVariantId
        }
        local.wasEverInFamily = cloud.wasEverInFamily
        local.activeFamilyId = cloud.activeFamilyId
        local.friendCount = cloud.friendCount
        local.isRetiredGeneral = cloud.isRetiredGeneral
        if !keepsHeldLocalValues {
            local.isUsernameManuallyChanged = cloud.isUsernameManuallyChanged
        }
        local.isEmailPublic = cloud.isEmailPublic
        local.isPhonePublic = cloud.isPhonePublic
        local.lastSyncedToFirebase = syncedAt
        if !keepsHeldLocalValues {
            local.needsSync = false
        }
    }

    // MARK: - SRS L104 creation date (set once, never changed)

    /// The local row takes the server's creation date when the record has one. With no
    /// date on the server the local date stays as it is (it must not become "now").
    static func adoptServerCreationDate(_ serverCreatedAt: Date?, to local: AppUser) {
        guard let serverCreatedAt, local.createdAt != serverCreatedAt else { return }
        local.createdAt = serverCreatedAt
    }

    /// What the date step after a profile save does (SRS L104).
    enum CreationDateStep: Equatable {
        /// The record has a date: the local row takes it.
        case adopt(Date)
        /// The record exists and has no `createdAt`: send the local row's date once.
        case stamp
        /// Record missing, or `createdAt` is there but is not a date: do nothing.
        case leave
    }

    /// - Parameters:
    ///   - recordExists: `users/{uid}` exists on the server.
    ///   - fieldPresent: the record has a `createdAt` field of any type.
    ///   - serverDate: that field as a date, or nil when it is missing or not a date.
    static func creationDateStep(
        recordExists: Bool,
        fieldPresent: Bool,
        serverDate: Date?
    ) -> CreationDateStep {
        guard recordExists else { return .leave }
        if let serverDate { return .adopt(serverDate) }
        return fieldPresent ? .leave : .stamp
    }
}
