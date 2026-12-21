//
//  UsernameCheckRateLimitTests.swift
//  LicensePlateAppTests
//
//  Owner, 2026-12-20: the server's user-name check has an hourly limit per account, and past
//  it "I want a message when the limit is hit and I want the app to not treat this failure as
//  free but as taken". `FirebaseAuthService.isUsernameTaken` throws
//  `AuthError.usernameCheckRateLimited` for that one refusal (the name is refused, sign-up and
//  the profile rename show the error's text); every other failure keeps today's answer.
//

import Foundation
import Testing
import FirebaseFunctions
@testable import LicensePlateApp

struct UsernameCheckRateLimitTests {

    private func functionsError(_ code: FunctionsErrorCode, reason: String?) -> NSError {
        var info: [String: Any] = [NSLocalizedDescriptionKey: "server text"]
        if let reason { info[FunctionsErrorDetailsKey] = ["reason": reason] }
        return NSError(domain: FunctionsErrorDomain, code: code.rawValue, userInfo: info)
    }

    @Test func theServersLimitRefusalIsRecognised() {
        let error = functionsError(.resourceExhausted, reason: "invite_rate_limited")
        #expect(FirebaseAuthService.isUsernameCheckRateLimited(error))
    }

    @Test func otherFailuresAreNotTheLimit() {
        #expect(!FirebaseAuthService.isUsernameCheckRateLimited(functionsError(.resourceExhausted, reason: nil)))
        #expect(!FirebaseAuthService.isUsernameCheckRateLimited(functionsError(.resourceExhausted, reason: "other")))
        #expect(!FirebaseAuthService.isUsernameCheckRateLimited(functionsError(.unavailable, reason: "invite_rate_limited")))
        #expect(!FirebaseAuthService.isUsernameCheckRateLimited(functionsError(.unauthenticated, reason: nil)))
        let foreign = NSError(domain: NSURLErrorDomain, code: FunctionsErrorCode.resourceExhausted.rawValue)
        #expect(!FirebaseAuthService.isUsernameCheckRateLimited(foreign))
    }

    @Test func theMessageIsTheTranslatedTryAgainLaterSentence() {
        let text = AuthError.usernameCheckRateLimited.errorDescription
        #expect(text == "callable.error.rate_limited".localized)
        #expect(text != "callable.error.rate_limited")
        #expect(text != AuthError.usernameTaken.errorDescription)
    }

    @Test func allThreeLanguagesHaveTheSentence() throws {
        for language in ["en", "es", "fr"] {
            let path = try #require(Bundle(for: FirebaseAuthService.self).path(forResource: language, ofType: "lproj"))
            let bundle = try #require(Bundle(path: path))
            let text = bundle.localizedString(forKey: "callable.error.rate_limited", value: nil, table: nil)
            #expect(text != "callable.error.rate_limited", "missing in \(language)")
        }
    }
}
