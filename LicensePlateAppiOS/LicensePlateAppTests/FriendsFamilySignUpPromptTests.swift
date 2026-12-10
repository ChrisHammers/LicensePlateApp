//
//  FriendsFamilySignUpPromptTests.swift
//  LicensePlateAppTests
//
//  L38 (2026-12-05): the Friends & Family gate says "Create a free account", so its
//  button must open the CREATE form, presented by the gate itself.
//

import Testing
@testable import LicensePlateApp

@MainActor
struct FriendsFamilySignUpPromptTests {

    @Test func gateButtonOpensTheCreateAccountForm() {
        #expect(FriendsFamilySignUpPrompt.accountFormInitialMode == .createAccount)
    }

    @Test func gateHasItsOwnDeferredSetupTouchSource() {
        #expect(FriendsFamilySignUpPrompt.deferredSetupTouchSource == "friends_family")
    }
}
