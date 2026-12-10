//
//  AccountState.swift
//  LicensePlateApp
//
//  Centralized account-state classification for entitlement and UI-access policy.
//

import Foundation
import FirebaseAuth

/// Item 11 of SRS 3.1.1 (2026-09-11): the ONE client answer to "does this session have
/// credentials its owner can sign back in with?". A session is credentialed only when it is
/// non-anonymous AND has at least one provider. A CUSTOM-TOKEN session — the FR-84 transferred
/// child — is non-anonymous with NO provider, and every site that read `!isAnonymous` as
/// "registered" showed that child a Signed-In adult's profile and offered their account as a
/// saved user after a reinstall. This is the boundary `firestore.rules`' `isRegisteredAccount()`
/// and `callableAuth.ts` already draw (anonymous and custom are both uncredentialed there).
enum SessionCredentialPolicy {
    static func isCredentialed(isAnonymous: Bool, providerCount: Int) -> Bool {
        !isAnonymous && providerCount > 0
    }
}

/// Whether onboarding may offer the session restored from the Keychain as "Continue as <name>".
/// Only a credentialed session is anybody's to continue (item 11), and never under an under-13
/// device answer (owner 2026-09-12: "putting a child date still shows the old user as
/// something you can select") — OD-9(iv): device child history overrides.
enum SavedAccountOfferPolicy {
    static func mayOfferRestoredAccount(isCredentialedSession: Bool, deviceAnswer: AgeGateCategory?) -> Bool {
        isCredentialedSession && deviceAnswer != .under13
    }
}

/// What a locked avatar or licence style offers besides "Done" (SRS L37).
enum LockedItemOffer: Equatable, CaseIterable {
    /// The item cannot be bought or earned by an account: the popup only explains.
    case explainOnly
    /// A guest is sent to the create-account form, never to the paywall.
    case createAccount
    /// The parent notice (COPPA F-7, FR-34): a child never sees a purchase or sign-up button.
    case childNotice
    /// A registered adult whose posture allows purchases opens the paywall.
    case paywall
}

/// SRS L37 (owner 2026-12-05): the ONE rule for the button on a locked paid item. Every popup
/// (avatar, licence style, and the unused avatar sheet) shows what this returns.
/// - A guest (no Firebase user, or an anonymous one) gets `.createAccount`, never the paywall.
/// - A child posture gets `.childNotice`. A custom-token session (a transferred child) is not an
///   anonymous guest and has no credentials: it ALWAYS gets `.childNotice` (check M3).
/// - Only a registered adult whose posture allows purchases gets `.paywall`.
enum LockedItemOfferPolicy {
    /// The guest's line on a Gold or Royale item, in place of the "Upgrade to …" line.
    static let guestPaidItemNoteKey = "Create an account to access paid items."

    static func offer(
        source: AvatarUnlockSource,
        isAnonymousOrLocalGuest: Bool,
        isCredentialed: Bool,
        posture: ChildSessionPosture
    ) -> LockedItemOffer {
        switch source {
        case .signedUp, .gold, .royale: break
        default: return .explainOnly
        }
        if posture.childDirectedTreatment { return .childNotice }
        if isAnonymousOrLocalGuest { return .createAccount }
        guard isCredentialed else { return .childNotice }
        return posture.suppressesPurchases ? .childNotice : .paywall
    }

    /// The text key that replaces the item's message for a guest on a Gold or Royale item; nil otherwise.
    static func guestNoteKey(source: AvatarUnlockSource, offer: LockedItemOffer) -> String? {
        guard offer == .createAccount, source == .gold || source == .royale else { return nil }
        return guestPaidItemNoteKey
    }
}

enum AccountState: Equatable {
    case localGuest
    /// A cloud identity without credentials: an anonymous guest OR a custom-token
    /// (transferred child) session. Guest-like for every entitlement/UI-access decision.
    case firebaseAnonymous
    case signedIn

    var isGuestLike: Bool {
        switch self {
        case .localGuest, .firebaseAnonymous:
            return true
        case .signedIn:
            return false
        }
    }

    /// True when the user upgraded from guest/anonymous to a registered account.
    static func shouldReportAuthSuccess(from previous: AccountState, to current: AccountState) -> Bool {
        previous.isGuestLike && current == .signedIn
    }
}

@MainActor
protocol AccountStateProviding: AnyObject {
    func currentAccountState(for user: AppUser?) -> AccountState
}

@MainActor
final class FirebaseAccountStateProvider: AccountStateProviding {
    static let shared = FirebaseAccountStateProvider()

    private init() {}

    func currentAccountState(for user: AppUser?) -> AccountState {
        guard let firebaseUser = Auth.auth().currentUser else {
            return .localGuest
        }
        return SessionCredentialPolicy.isCredentialed(
            isAnonymous: firebaseUser.isAnonymous,
            providerCount: firebaseUser.providerData.count
        ) ? .signedIn : .firebaseAnonymous
    }

    /// SRS L37: no Firebase user, or an anonymous one. A custom-token session (a transferred
    /// child) is NOT included, unlike `AccountState.isGuestLike`.
    func isAnonymousOrLocalGuest() -> Bool {
        guard let firebaseUser = Auth.auth().currentUser else { return true }
        return firebaseUser.isAnonymous
    }
}
