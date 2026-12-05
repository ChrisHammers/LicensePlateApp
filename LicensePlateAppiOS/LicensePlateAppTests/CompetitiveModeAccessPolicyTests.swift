//
//  CompetitiveModeAccessPolicyTests.swift
//  LicensePlateAppTests
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct CompetitiveModeAccessPolicyTests {

    // MARK: - Not a child

    @Test func signedInAdultIsAllowed() {
        #expect(CompetitiveModeAccessPolicy.access(accountState: .signedIn, childSessionState: .notChild) == .allowed)
    }

    @Test func anonymousGuestNeedsSignUp() {
        #expect(CompetitiveModeAccessPolicy.access(accountState: .firebaseAnonymous, childSessionState: .notChild) == .needsSignUp)
    }

    @Test func localGuestNeedsSignUp() {
        #expect(CompetitiveModeAccessPolicy.access(accountState: .localGuest, childSessionState: .notChild) == .needsSignUp)
    }

    // MARK: - Unconsented child (decided before the account state)

    @Test func unconsentedChildNeedsFamilyWhateverTheAccount() {
        for account in [AccountState.localGuest, .firebaseAnonymous, .signedIn] {
            #expect(CompetitiveModeAccessPolicy.access(accountState: account, childSessionState: .unconsentedChild) == .needsFamily)
        }
    }

    // MARK: - Consented child (allowed even on a guest-like account)

    @Test func consentedChildIsAllowedWhateverTheAccount() {
        for account in [AccountState.localGuest, .firebaseAnonymous, .signedIn] {
            #expect(CompetitiveModeAccessPolicy.access(accountState: account, childSessionState: .consentedChild) == .allowed)
        }
    }
}
