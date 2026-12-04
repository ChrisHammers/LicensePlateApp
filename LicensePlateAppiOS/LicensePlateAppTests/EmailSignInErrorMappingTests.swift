//
//  EmailSignInErrorMappingTests.swift
//  LicensePlateAppTests
//
//  Owner, on device, 2026-12-03: a wrong password on the sign-in screen read
//  "Unknown Network Error. Please try again later." instead of "Invalid email or password."
//
//  Cause: e-mail enumeration protection is on in dev and in production. With it on, Firebase
//  answers a wrong password — and an e-mail address with no account — with 17004
//  (`invalidCredential`), not with the older 17009 / 17011. The sign-in mapping listed only
//  17008–17011, so 17004 fell into the network message.
//
//  This suite pins the code-to-message mapping of `FirebaseAuthService.signIn(email:password:)`.
//

import Foundation
import Testing
import FirebaseAuth
@testable import LicensePlateApp

struct EmailSignInErrorMappingTests {

    private func firebaseError(_ code: Int) -> NSError {
        NSError(domain: "FIRAuthErrorDomain", code: code)
    }

    private func isInvalidCredentials(_ error: AuthError) -> Bool {
        if case .invalidCredentials = error { return true }
        return false
    }

    private func isNetworkError(_ error: AuthError) -> Bool {
        if case .networkError = error { return true }
        return false
    }

    /// The defect: 17004 is the code a wrong password produces today.
    @Test func invalidCredentialCodeReadsAsInvalidEmailOrPassword() {
        let mapped = FirebaseAuthService.mapEmailSignInError(firebaseError(17004))
        #expect(isInvalidCredentials(mapped))
        #expect(AuthErrorCode.invalidCredential.rawValue == 17004)
    }

    /// The codes that already read "Invalid email or password." keep doing so. 17010 (too many
    /// attempts) is among them today; whether it gets a sentence of its own is the owner's
    /// decision and is not changed by this fix.
    @Test(arguments: [17008, 17009, 17010, 17011])
    func earlierCredentialCodesAreUnchanged(code: Int) {
        #expect(isInvalidCredentials(FirebaseAuthService.mapEmailSignInError(firebaseError(code))))
    }

    /// Everything else stays the network message: a real network failure (17020), a code this
    /// list does not know, and an error that is not Firebase's at all.
    @Test(arguments: [17020, 17999, 0])
    func otherCodesStayTheNetworkMessage(code: Int) {
        #expect(isNetworkError(FirebaseAuthService.mapEmailSignInError(firebaseError(code))))
    }

    @Test func aNonFirebaseErrorStaysTheNetworkMessage() {
        #expect(isNetworkError(FirebaseAuthService.mapEmailSignInError(URLError(.timedOut))))
        #expect(isNetworkError(FirebaseAuthService.mapEmailSignInError(AuthError.offline)))
    }

    /// The sentence itself, in the three languages of the app.
    @Test func theSentenceExistsInAllThreeLanguages() throws {
        #expect(try ConsentTextBundles.value(for: "Invalid email or password.", language: "en")
            == "Invalid email or password.")
        #expect(try ConsentTextBundles.value(for: "Invalid email or password.", language: "es")
            == "Correo o contraseña no válidos.")
        #expect(try ConsentTextBundles.value(for: "Invalid email or password.", language: "fr")
            == "Courriel ou mot de passe invalide.")
    }
}
