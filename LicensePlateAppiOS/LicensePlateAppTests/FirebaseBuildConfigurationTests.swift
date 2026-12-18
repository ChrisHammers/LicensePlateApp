//
//  FirebaseBuildConfigurationTests.swift
//  LicensePlateAppTests
//

import Foundation
import Testing
@testable import LicensePlateApp

struct FirebaseBuildConfigurationTests {

    @Test func productionProjectIDMatchesReleaseExpectation() {
        #expect(FirebaseBuildConfiguration.productionProjectID == "roadtrip-royale-b694d")
    }

    @Test func isProductionProjectIDAcceptsCurrentProduction() {
        #expect(FirebaseBuildConfiguration.isProductionProjectID("roadtrip-royale-b694d"))
    }

    @Test func isProductionProjectIDRejectsDevelopment() {
        #expect(!FirebaseBuildConfiguration.isProductionProjectID("roadtrip-royale-dev-d2652"))
    }

    @Test func isProductionProjectIDRejectsLegacyBareProductionId() {
        #expect(!FirebaseBuildConfiguration.isProductionProjectID("roadtrip-royale"))
    }

    @Test func isDevelopmentProjectIDAcceptsDev() {
        #expect(FirebaseBuildConfiguration.isDevelopmentProjectID("roadtrip-royale-dev-d2652"))
    }

    @Test func isDevelopmentProjectIDRejectsProduction() {
        #expect(!FirebaseBuildConfiguration.isDevelopmentProjectID("roadtrip-royale-b694d"))
    }

    @Test func projectIDFromPlistReadsPROJECT_IDKey() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FirebaseBuildConfigurationTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let plistURL = directory.appendingPathComponent("test.plist")
        let plist: [String: Any] = ["PROJECT_ID": FirebaseBuildConfiguration.productionProjectID]
        try (plist as NSDictionary).write(to: plistURL)

        #expect(FirebaseBuildConfiguration.projectID(fromPlistAt: plistURL.path) == "roadtrip-royale-b694d")
    }
}

// MARK: - Shipped URL schemes and export compliance (checklist 1.1, 1.3)

/// Unit tests are app-hosted, so `Bundle.main` is the BUILT app: these read the shipped
/// Info.plist after build-setting expansion, not the source copy.
struct ShippedInfoPlistConfigurationTests {

    /// The Firebase config the app itself loads: the expected name, then (Debug only) the
    /// generic fallback, as in `LicensePlateAppApp.initializeFirebase()`.
    static var bundledFirebaseConfigPath: String? {
        if let path = Bundle.main.path(forResource: FirebaseBuildConfiguration.expectedPlistBaseName, ofType: "plist") {
            return path
        }
        #if DEBUG
        return Bundle.main.path(forResource: FirebaseBuildConfiguration.genericPlistBaseName, ofType: "plist")
        #else
        return nil
        #endif
    }

    /// Every scheme of every `CFBundleURLTypes` entry, flattened.
    static func registeredURLSchemes() throws -> [String] {
        let info = try #require(Bundle.main.infoDictionary)
        let types = try #require(info["CFBundleURLTypes"] as? [[String: Any]])
        return types.flatMap { ($0["CFBundleURLSchemes"] as? [String]) ?? [] }
    }

    /// Firebase app-id URL schemes start with this prefix ("app-1-<number>-ios-<hash>").
    static let firebaseAppIDSchemePrefix = "app-1-"

    static func isFirebaseAppIDScheme(_ scheme: String) -> Bool {
        scheme.hasPrefix(firebaseAppIDSchemePrefix)
    }

    /// GoogleSignIn raises an exception when the config's reversed client id is not a
    /// registered scheme: the scheme must come from the same Firebase project as the file.
    @Test(.enabled(if: bundledFirebaseConfigPath != nil, "no Firebase config bundled (fresh clone)"))
    func registeredURLSchemesContainTheBundledFirebaseReversedClientID() throws {
        let path = try #require(Self.bundledFirebaseConfigPath)
        let config = try #require(NSDictionary(contentsOfFile: path) as? [String: Any])
        let reversedClientID = try #require(config["REVERSED_CLIENT_ID"] as? String)
        #expect(try Self.registeredURLSchemes().contains(reversedClientID),
                "the bundled Firebase config's REVERSED_CLIENT_ID must be a registered URL scheme")
    }

    @Test func noURLSchemeIsEmptyOrAnUnexpandedBuildSetting() throws {
        for scheme in try Self.registeredURLSchemes() {
            #expect(!scheme.isEmpty, "a registered URL scheme is empty")
            #expect(!scheme.contains("$("), "a registered URL scheme is an unexpanded build setting")
        }
    }

    /// The old production project's app-id scheme must not come back; no app-id scheme is needed
    /// while the reversed client id is registered.
    @Test func noFirebaseAppIDSchemeIsRegistered() throws {
        for scheme in try Self.registeredURLSchemes() {
            #expect(!Self.isFirebaseAppIDScheme(scheme), "a Firebase app-id URL scheme is registered")
        }
    }

    /// The guard's own negative case, with a dummy literal (never a real id).
    @Test func firebaseAppIDSchemeDetectionRecognizesTheShape() {
        #expect(Self.isFirebaseAppIDScheme("app-1-000-ios-000"))
        #expect(!Self.isFirebaseAppIDScheme("com.googleusercontent.apps.000-dummy"))
        #expect(!Self.isFirebaseAppIDScheme("roadtrip-royale"))
    }

    @Test func deepLinkSchemeStaysRegistered() throws {
        #expect(try Self.registeredURLSchemes().contains("roadtrip-royale"))
    }

    @Test func exportComplianceKeyIsPresentAndFalse() throws {
        let info = try #require(Bundle.main.infoDictionary)
        #expect((info["ITSAppUsesNonExemptEncryption"] as? Bool) == false)
    }
}
