//
//  NewTripDefaultsSignOutResetTests.swift
//  LicensePlateAppTests
//
//  SRS L108: hard sign-out and account deletion put the phone copy of the account's New
//  Trip/Game Defaults back to the app's standard values, so the next account on this phone
//  neither starts from nor uploads the previous account's values. The three phone-only values
//  (hold to talk, show my active trip on the large / small map) stay.
//

import Foundation
import Testing
@testable import LicensePlateApp

/// Says "no saved defaults" for every account and records what the migrate branch uploads.
@MainActor
private final class NoSavedDefaultsUserRepository: UserRepository {
    private(set) var uploadedGame: [String: GameDefaults] = [:]
    private(set) var uploadedParticipation: [String: ParticipationDefaults] = [:]

    override func fetchGameDefaults(userId: String) async throws -> GameDefaultsFetchResult {
        GameDefaultsFetchResult(defaults: .default, cloudMapPresent: false)
    }

    override func fetchParticipationDefaults(userId: String) async throws -> ParticipationDefaultsFetchResult {
        ParticipationDefaultsFetchResult(defaults: .default, cloudMapPresent: false)
    }

    override func updateGameDefaults(userId: String, defaults: GameDefaults) async throws {
        uploadedGame[userId] = defaults
    }

    override func updateParticipationDefaults(userId: String, defaults: ParticipationDefaults) async throws {
        uploadedParticipation[userId] = defaults
    }
}

@MainActor
struct NewTripDefaultsSignOutResetTests {

    private func phoneCopy() -> (UserDefaults, UserDefaultsNewTripDefaultsStore) {
        let name = "test.L108.signOutReset.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        NewTripDefaultsBootstrap.registerFactoryDefaults(using: defaults)
        return (defaults, UserDefaultsNewTripDefaultsStore(defaults: defaults))
    }

    private static var factory: [String: Bool] {
        NewTripDefaultsBootstrap.factoryRegistration.compactMapValues { $0 as? Bool }
    }

    /// Every registered value set to the opposite of the factory value (account A's choices).
    private func flipEverything(_ defaults: UserDefaults) {
        for (key, value) in Self.factory { defaults.set(!value, forKey: key) }
    }

    private static let phoneOnly: Set<String> = [
        NewTripDefaultsKeys.holdToTalk,
        NewTripDefaultsKeys.showMyActiveTripOnLargeMap,
        NewTripDefaultsKeys.showMyActiveTripOnSmallMap,
    ]

    @Test func theResetPutsTheEightAccountValuesBackAndKeepsThePhoneOnlyThree() {
        let (defaults, store) = phoneCopy()
        #expect(Self.factory.count == 11)
        flipEverything(defaults)

        store.resetAccountDefaultsToFactory()

        for (key, value) in Self.factory {
            if Self.phoneOnly.contains(key) {
                #expect(defaults.bool(forKey: key) == !value, "\(key) is phone-only and keeps the change")
            } else {
                #expect(defaults.bool(forKey: key) == value, "\(key) is back to the factory value")
            }
        }
        #expect(Set(NewTripDefaultsKeys.accountSynced).count == 8)
        #expect(Set(NewTripDefaultsKeys.accountSynced).union(Self.phoneOnly) == Set(Self.factory.keys))
    }

    /// The reset list and the account views (`gameDefaults` / `participationDefaults`) cover the
    /// same values: a key changes an account view exactly when it is on the list. A later account
    /// value read into either view but left off the list fails here.
    @Test func theResetListIsExactlyTheValuesInTheAccountViews() {
        let (_, factoryStore) = phoneCopy()
        let standard = factoryStore.load()
        for (key, value) in Self.factory {
            let (defaults, store) = phoneCopy()
            defaults.set(!value, forKey: key)
            let loaded = store.load()
            let changesAnAccountView = loaded.gameDefaults != standard.gameDefaults
                || loaded.participationDefaults != standard.participationDefaults
            #expect(changesAnAccountView == NewTripDefaultsKeys.accountSynced.contains(key), "\(key)")
        }
    }

    @Test func afterTheResetTheStoreHoldsTheStandardValues() {
        let (defaults, local) = phoneCopy()
        flipEverything(defaults)
        let store = AppPrefsStore(userRepository: NoSavedDefaultsUserRepository(), localDefaultsStore: local)
        #expect(store.gameDefaults != .default, "the store starts from A's phone copy")
        #expect(store.participationDefaults != .default)

        local.resetAccountDefaultsToFactory()
        store.resetToDefaults()

        #expect(store.gameDefaults == .default)
        #expect(store.participationDefaults == .default)
    }

    /// B has no saved defaults: the first load uploads the phone copy, which after A's sign-out
    /// is the standard values, never A's.
    @Test func theNextAccountUploadsTheStandardValuesNotThePreviousAccounts() async {
        let (defaults, local) = phoneCopy()
        flipEverything(defaults)
        let repo = NoSavedDefaultsUserRepository()
        let store = AppPrefsStore(userRepository: repo, localDefaultsStore: local)

        local.resetAccountDefaultsToFactory()
        store.resetToDefaults()
        await store.load(userId: "B")

        #expect(repo.uploadedGame["B"] == .default)
        #expect(repo.uploadedParticipation["B"] == .default)
        #expect(store.gameDefaults == .default)
        #expect(store.participationDefaults == .default)
    }

    @Test func theSignOutPurgeResetsThePhoneCopyBeforeTheInMemoryReset() throws {
        let sources = try EgressTripwireTests.appSources()
        let purge = try #require(sources["Services/LocalUserDataPurgeService.swift"])
        let clear = try #require(SessionEndPathPinTests.functionBody(named: "clearUserScopedUserDefaults", in: purge))
        #expect(clear.contains("UserDefaultsNewTripDefaultsStore(defaults: defaults).resetAccountDefaultsToFactory()"))
        let all = try #require(SessionEndPathPinTests.functionBody(named: "purgeAllLocalUserData", in: purge))
        let clearCall = try #require(all.range(of: "clearUserScopedUserDefaults(oldUserId: oldUserId)"))
        let memoryCall = try #require(all.range(of: "resetInMemoryServices()"))
        #expect(clearCall.upperBound <= memoryCall.lowerBound)
    }
}
