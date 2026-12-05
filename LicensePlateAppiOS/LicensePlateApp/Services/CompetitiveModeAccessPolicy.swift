//
//  CompetitiveModeAccessPolicy.swift
//  LicensePlateApp
//
//  Who may pick the Competitive play style when setting up a game.
//

import Foundation

/// The answer for the Competitive play style in game setup.
enum CompetitiveModeAccess: Equatable {
    case allowed
    /// A guest with no signed-in account.
    case needsSignUp
    /// A child with no family consent.
    case needsFamily
}

/// Competitive needs a signed-in account or a child in a family (owner, 2026-12-05).
/// This client check is advisory. A server check may follow after release.
enum CompetitiveModeAccessPolicy {
    /// The child state decides first. A consented child may play Competitive
    /// even though the account itself is guest-like.
    static func access(
        accountState: AccountState,
        childSessionState: ChildRestrictedModeService.ChildSessionState
    ) -> CompetitiveModeAccess {
        switch childSessionState {
        case .consentedChild:
            return .allowed
        case .unconsentedChild:
            return .needsFamily
        case .notChild:
            return accountState == .signedIn ? .allowed : .needsSignUp
        }
    }
}
