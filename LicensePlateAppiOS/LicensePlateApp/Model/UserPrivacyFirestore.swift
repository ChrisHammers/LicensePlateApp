//
//  UserPrivacyFirestore.swift
//  LicensePlateApp
//
//  Firestore privacy envelope shared by profile write/read paths.
//  Search + Cloud Functions read `privacy.emailSearchable` / `phoneSearchable`.
//

import Foundation
import FirebaseFirestore

enum UserPrivacyFirestore {
    static func encode(isEmailPublic: Bool, isPhonePublic: Bool) -> [String: Bool] {
        [
            "emailSearchable": isEmailPublic,
            "phoneSearchable": isPhonePublic
        ]
    }

    /// Prefer `privacy.*`; fall back to legacy top-level `isEmailPublic` / `isPhonePublic`.
    static func decode(from data: [String: Any]) -> (isEmailPublic: Bool, isPhonePublic: Bool) {
        let privacy = data["privacy"] as? [String: Any]
        let isEmailPublic = privacy?["emailSearchable"] as? Bool
            ?? data["isEmailPublic"] as? Bool
            ?? false
        let isPhonePublic = privacy?["phoneSearchable"] as? Bool
            ?? data["isPhonePublic"] as? Bool
            ?? false
        return (isEmailPublic, isPhonePublic)
    }
}

/// The list of linked sign-in services is owner-only (FR-43 / audit E1; SRS L123, owner
/// 2026-12-19: "push to private").
///
/// `users/{uid}` is peer-readable, so the list is not stored there: every profile save
/// removes the field. The whole list (platform, the account id, the link date and the
/// provider-supplied `email` / `displayName`) lives under
/// `users/{uid}/private/contact.linkedPlatforms`, which only the owner can read.
/// The local SwiftData `LinkedPlatform` struct is unchanged; this is serialization-only.
///
/// N3 (owner 2026-11-18, "Delete it"): `phoneNumber` is never written or merged back; the
/// field stays on `LinkedPlatform` only because it is part of the stored SwiftData shape.
enum LinkedPlatformFirestore {
    /// Owner-only rows for `users/{uid}/private/contact.linkedPlatforms`: one per platform.
    /// - Returns: `nil` when there is no linked platform (nothing to write).
    static func privateContactEntries(from platforms: [LinkedPlatform]) -> [[String: Any]]? {
        guard !platforms.isEmpty else { return nil }
        return platforms.map { platform in
            var entry: [String: Any] = [
                "platform": platform.platform.rawValue,
                "platformUserId": platform.platformUserId,
                "linkedAt": Timestamp(date: platform.linkedAt)
            ]
            if let email = platform.email, !email.isEmpty {
                entry["email"] = email
            }
            if let displayName = platform.displayName, !displayName.isEmpty {
                entry["displayName"] = displayName
            }
            return entry
        }
    }

    /// The owner's list, from the owner-only rows.
    ///
    /// `platforms` is what an earlier build left on the peer-readable document (empty once a
    /// save of this build has removed it). Those entries are kept and get their contact from
    /// the matching row; a row with no entry there is added. Values already present locally
    /// win (never downgrade a fresher local link).
    static func merging(
        _ platforms: [LinkedPlatform],
        privateEntries: [[String: Any]]?
    ) -> [LinkedPlatform] {
        guard let privateEntries, !privateEntries.isEmpty else { return platforms }

        var contactByPlatform: [String: [String: Any]] = [:]
        for entry in privateEntries {
            guard let key = entry["platform"] as? String else { continue }
            contactByPlatform[key] = entry
        }

        var result: [LinkedPlatform] = platforms.map { platform in
            guard let entry = contactByPlatform[platform.platform.rawValue] else { return platform }
            var merged = platform
            if merged.email == nil, let email = entry["email"] as? String, !email.isEmpty {
                merged.email = email
            }
            if merged.displayName == nil, let name = entry["displayName"] as? String, !name.isEmpty {
                merged.displayName = name
            }
            return merged
        }

        for entry in privateEntries {
            guard let key = entry["platform"] as? String,
                  let platformType = LinkedPlatform.PlatformType(rawValue: key),
                  let platformUserId = entry["platformUserId"] as? String,
                  !result.contains(where: { $0.platform == platformType }) else {
                continue
            }
            let email = entry["email"] as? String
            let displayName = entry["displayName"] as? String
            result.append(LinkedPlatform(
                platform: platformType,
                platformUserId: platformUserId,
                linkedAt: (entry["linkedAt"] as? Timestamp)?.dateValue() ?? .now,
                email: (email?.isEmpty == false) ? email : nil,
                displayName: (displayName?.isEmpty == false) ? displayName : nil
            ))
        }
        return result
    }
}
