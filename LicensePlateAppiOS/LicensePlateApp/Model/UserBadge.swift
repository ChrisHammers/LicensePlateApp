//
//  UserBadge.swift
//  LicensePlateApp
//
//  The badges a player can wear: id, name, drawings, and how each one is earned. The picked one is
//  `AppUser.equippedBadgeId`; `UserBadgeOwnership` says whether it may be worn.
//  Named UserBadge to avoid conflict with SwiftUI's Badge (numeric tab badge).
//

import Foundation

// MARK: - How a badge is earned

enum UserBadgeSource: Equatable, Sendable {
    /// The same account rule as avatars and license styles of that source.
    case account(AvatarUnlockSource)
    /// A Captain (or the creator) of the player's family.
    case familyCaptain
    /// Only through a rank or an achievement that names it in the progression catalog.
    case catalogOnly
}

// MARK: - Drawings

enum UserBadgeDrawing: Equatable, Sendable {
    /// A tintable image in the asset catalog.
    case asset(String)
    case symbol(String)
}

// MARK: - User Badge Definition

struct UserBadgeDefinition: Identifiable, Equatable, Sendable {
    let id: String
    let source: UserBadgeSource
    /// In lists while the badge is not worn.
    let outline: UserBadgeDrawing
    /// The badge as it is worn.
    let filled: UserBadgeDrawing

    /// Name in the app's language.
    var localizedName: String { "user_badge.\(id).name".localized }

    var itemRef: ProgressionCatalogItemRef { ProgressionCatalogItemRef(kind: .badge, id: id) }
}

// MARK: - Registry

enum UserBadgeCatalog {

    /// The Founder's mark is the flag, as on the Founder license and the unlock tag
    /// (`AvatarUnlockSource.founder`); the star is Gold's (owner 2026-12-30).
    static let founder = drawn("founder", source: .account(.founder))
    static let earlyExplorer = symbol("early_explorer", .catalogOnly, "star.circle")
    static let familyMember = symbol("family_member", .account(.family), "house")
    static let familyCaptain = symbol("family_captain", .familyCaptain, "person.2")

    static let all: [UserBadgeDefinition] = [
        founder, earlyExplorer, familyMember, familyCaptain,
        drawn("compass"),
        drawn("compass_ticks"),
        drawn("compass_rose_ticks"),
        drawn("signpost_double"),
        drawn("shield"),
        drawn("maple_vein"),
        drawn("sun"),
        drawn("flag"),
        drawn("unicorn"),
        drawn("globe"),
    ]

    static func definition(byId id: String) -> UserBadgeDefinition? {
        all.first { $0.id == id }
    }

    private static func symbol(_ id: String, _ source: UserBadgeSource, _ name: String) -> UserBadgeDefinition {
        UserBadgeDefinition(id: id, source: source, outline: .symbol(name), filled: .symbol("\(name).fill"))
    }

    /// Drawings `badge.<id with dots>` and `badge.<id with dots>.fill` in Assets.xcassets/Badges.
    private static func drawn(_ id: String, source: UserBadgeSource = .catalogOnly) -> UserBadgeDefinition {
        let name = "badge." + id.replacingOccurrences(of: "_", with: ".")
        return UserBadgeDefinition(
            id: id, source: source, outline: .asset(name), filled: .asset("\(name).fill")
        )
    }
}
