//
//  EgressRegistry.swift
//  LicensePlateApp
//
//  COPPA F-62 slice S2 (v4 FR-102(a), FR-107): the list of client egress channels, the
//  modules that are deliberately not egress, and which vendor each linked SPM product
//  belongs to.
//
//  `snapshot()` is what the checked-in fixture `LicensePlateAppTests/egressRegistry.v1.json`
//  holds. `EgressRegistryParityTests` compares the two and never writes the file: a change
//  to a channel's declaration or plans is a reviewed fixture diff. `modules`,
//  `exportSourceFiles`, `nonEgressModules` and `productVendor` are not in the fixture; a
//  change to them is a Swift-only diff. Slice S10 copies the fixture into the functions tree
//  for the parental inventory.
//
//  Nothing reads the registry at runtime in this slice.
//

import Foundation

/// One channel as the fixture records it.
nonisolated struct EgressRegistryEntry: Codable, Equatable, Sendable {
    var id: String
    var category: String
    var recipient: String
    /// `PIClass` raw values, sorted.
    var declaredClasses: [String]
    var purposeKey: String
    /// Sorted.
    var sdkProducts: [String]
    /// Context key (`EgressRegistry.snapshotContexts`) → `EgressPlan.fixtureValue`.
    var plans: [String: String]
}

enum EgressRegistry {

    static let channels: [any EgressChannel.Type] = [
        FirebaseInstallationsChannel.self,
        CrashlyticsChannel.self,
        AppCheckChannel.self,
        RemoteConfigChannel.self,
        FirebaseAnalyticsChannel.self,
        AdMobChannel.self,
        RevenueCatClientChannel.self,
        FirebaseMessagingChannel.self,
        FirestoreProfileWritesChannel.self,
        GameplaySyncChannel.self,
        CloudFunctionsCallablesChannel.self,
        UserSearchChannel.self,
        FirebaseAuthSignInChannel.self,
        GoogleMapsChannel.self,
        AppleMapKitChannel.self,
        OnDeviceSpeechChannel.self,
        TripSummaryShareSheetChannel.self,
        TripSummaryPhotoSaveChannel.self,
        FamilyShareCodeExportChannel.self,
        DeviceTransferCodeClipboardChannel.self,
        ChildInventoryExportChannel.self,
        UnmanagedExitsChannel.self,
        ConsentPolicyLinksChannel.self,
        AppUpdateStoreLinkChannel.self,
        DebugXpExportChannel.self,
        OSSettingsLinkChannel.self,
    ]

    static func channel(id: String) -> (any EgressChannel.Type)? {
        channels.first { $0.channelId == id }
    }

    static var coveredSDKProducts: Set<String> {
        channels.reduce(into: Set<String>()) { $0.formUnion($1.sdkProducts) }
    }

    static var coveredModules: Set<String> {
        channels.reduce(into: Set<String>()) { $0.formUnion($1.modules) }
    }

    /// Modules the app imports that send nothing off the device by themselves, each with
    /// the reason. A module that can send belongs to a channel instead.
    static let nonEgressModules: [String: String] = [
        "Foundation": "language and system types; the app sources make no network request of their own (source-pinned by EgressTripwireTests)",
        "SwiftUI": "UI rendering; its share and link controls are pinned per file by the export tripwire",
        "Combine": "in-process publishers",
        "SwiftData": "on-device persistence",
        "UIKit": "UI; its URL-open, clipboard and activity-sheet calls are pinned per file by the export tripwire",
        "CoreLocation": "capture only, no geocoding (source-pinned); egress is gameplay_sync",
        "os": "unified logging on the device",
        "AVFoundation": "on-device camera capture for the QR scanner, audio for speech and sounds, permission status",
        "AudioToolbox": "system sounds and haptics",
        "UniformTypeIdentifiers": "type identifiers for share items",
        "CryptoKit": "on-device hashing (the sign-in nonce)",
        "CoreMotion": "device tilt for an on-device UI effect",
        "CoreImage": "on-device QR rendering",
        "UserNotifications": "local scheduling; APNs registration is firebase_messaging",
        "Network": "NWPathMonitor reachability only (source-pinned: no connection, listener or browser)",
        "DeclaredAgeRange": "reads Apple's age range for the person on the device, where an age law applies; the app hands Apple one number (the age line) and keeps nothing of the answer (source-pinned by AppleAgeWiringPinTests)",
    ]

    /// SPM product → the vendor that receives what it sends. Every product a channel lists
    /// must map to that channel's recipient. Firestore and Functions send to our own
    /// project, so they are filed under it, not under the SDK's author.
    static let productVendor: [String: EgressRecipient] = [
        "FirebaseCore": .google,
        "FirebaseCrashlytics": .google,
        "FirebaseAppCheck": .google,
        "FirebaseRemoteConfig": .google,
        "FirebaseAnalyticsCore": .google,
        "GoogleMobileAds": .google,
        "RevenueCat": .revenueCat,
        "FirebaseMessaging": .google,
        "FirebaseFirestore": .ownProject,
        "FirebaseFirestoreCombine-Community": .ownProject,
        "FirebaseFunctions": .ownProject,
        "FirebaseFunctionsCombine-Community": .ownProject,
        "FirebaseAuth": .google,
        "FirebaseAuthCombine-Community": .google,
        "GoogleSignIn": .google,
        "GoogleSignInSwift": .google,
        "GoogleMaps": .google,
        "GoogleMapsUtils": .google,
    ]

    /// The named contexts each channel's plan is recorded for in the fixture.
    static let snapshotContexts: [(key: String, context: EgressContext)] = [
        ("adult", EgressContext(posture: .confirmedNonChild, scopes: .notAChild, isLocationTrusted: true)),
        ("consented_child", EgressContext(posture: .childDirected, scopes: .child([.core]), isLocationTrusted: false)),
        ("unconsented_child", EgressContext(posture: .childDirected, scopes: .child([]), isLocationTrusted: false)),
        ("ratcheted", EgressContext(posture: .ratchetedAnonymous, scopes: .notAChild, isLocationTrusted: false)),
        ("ratcheted_adult_evidence", EgressContext(posture: .ratchetedAnonymous, scopes: .notAChild, isLocationTrusted: true)),
        ("unresolved", EgressContext(posture: .unresolved, scopes: .notAChild, isLocationTrusted: false)),
        ("unresolved_adult_evidence", EgressContext(posture: .unresolved, scopes: .notAChild, isLocationTrusted: true)),
        ("unresolved_unconsented_child_answer", EgressContext(posture: .unresolved, scopes: .child([]), isLocationTrusted: false)),
    ]

    static func snapshot() -> [EgressRegistryEntry] {
        channels.map { channel in
            EgressRegistryEntry(
                id: channel.channelId,
                category: channel.category.rawValue,
                recipient: channel.recipient.rawValue,
                declaredClasses: channel.declaredClasses.map(\.rawValue).sorted(),
                purposeKey: channel.purposeKey,
                sdkProducts: channel.sdkProducts.sorted(),
                plans: Dictionary(uniqueKeysWithValues: snapshotContexts.map {
                    ($0.key, channel.plan(for: $0.context).fixtureValue)
                })
            )
        }
    }
}
