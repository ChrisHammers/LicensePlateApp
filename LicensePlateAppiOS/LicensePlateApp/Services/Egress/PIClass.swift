//
//  PIClass.swift
//  LicensePlateApp
//
//  COPPA F-62 slice S2 (v4 FR-102(a)): the closed list of personal-information classes an
//  egress channel may declare. Raw values are snake_case and are part of the checked-in
//  registry fixture (`LicensePlateAppTests/egressRegistry.v1.json`), so renaming a case is
//  a visible fixture diff.
//

import Foundation

nonisolated enum PIClass: String, CaseIterable, Codable, Sendable {
    /// A stable identifier of a person or account (uid, Firebase installation id, family id).
    case persistentIdentifier = "persistent_identifier"
    /// An address that reaches a person (email, a drafted mail, a sign-in identity).
    case onlineContact = "online_contact"
    /// Device location fine enough to place a street (FR-76's payload coordinates).
    case preciseLocation = "precise_location"
    /// City-level or coarser location, including an IP-derived region.
    case coarseLocation = "coarse_location"
    /// A username or display name.
    case userHandle = "user_handle"
    /// What a player did in the app: finds, trips, scores, catalog choices, and the screens,
    /// settings and counts that describe that use.
    case gameplayContent = "gameplay_content"
    /// Purchases, entitlements and paywall packages.
    case purchaseHistory = "purchase_history"
    /// A device-scoped identifier or fingerprint (app instance, App Attest key, build info).
    case deviceId = "device_id"
    case audio
    case imageOrVideo = "image_or_video"
    /// Text the app did not choose from a closed set (error descriptions, trip and family names).
    case freeText = "free_text"
}
