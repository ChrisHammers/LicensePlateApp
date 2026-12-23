//
//  TeenLocationTests.swift
//  LicensePlateAppTests
//
//  SRS L125 (owner 2026-12-21): a teen's three location switches start off (a value written
//  once); with all three off no position is read and no automatic permission request is
//  made (the player's own tap still asks iOS); a place that says
//  no precise location forces location off; the app's own sign shows while a teen's
//  position is read.
//
//  The one-time write is tested on a store of its own; no test here writes the real keys
//  of the app's own store.
//

import Foundation
import Combine
import CoreLocation
import UIKit
import Testing
@testable import LicensePlateApp

private let teen = TeenRulesPolicy.defaultRules

private func rules(_ change: (inout TeenRules) -> Void) -> TeenRules {
    var value = TeenRulesPolicy.defaultRules
    change(&value)
    return value
}

// MARK: - The reads (pure)

@MainActor
struct TeenLocationReadsTests {
    @Test func onlyATeenSessionStoresTheOffStartingValue() {
        #expect(TeenLocationReads.storesOffStartingValue(teen))
        #expect(!TeenLocationReads.storesOffStartingValue(nil), "an adult or a child: as today")
        #expect(!TeenLocationReads.storesOffStartingValue(rules { $0.locationSwitchesStartOn = true }))
    }

    @Test func onlyThePlayersOwnTapSkipsTheTeenBlock() {
        #expect(TeenLocationReads.allowsPermissionRequest(isTeenBlocked: true, askedByPlayer: true))
        #expect(!TeenLocationReads.allowsPermissionRequest(isTeenBlocked: true, askedByPlayer: false))
        #expect(TeenLocationReads.allowsPermissionRequest(isTeenBlocked: false, askedByPlayer: false))
    }

    @Test func allThreeOffBlocksReadingForATeenOnly() {
        #expect(TeenLocationReads.blocksPositionReading(teen, isAnyLocationSwitchOn: false))
        #expect(!TeenLocationReads.blocksPositionReading(teen, isAnyLocationSwitchOn: true), "one on: as for an adult")
        #expect(!TeenLocationReads.blocksPositionReading(nil, isAnyLocationSwitchOn: false), "an adult: as today")
        #expect(!TeenLocationReads.blocksPositionReading(nil, isAnyLocationSwitchOn: true))
    }

    @Test func aPlaceWithoutPreciseLocationForcesItOff() {
        let noPrecise = rules { $0.preciseLocationAllowed = false }
        #expect(TeenLocationReads.forcesLocationOff(noPrecise))
        #expect(TeenLocationReads.blocksPositionReading(noPrecise, isAnyLocationSwitchOn: true))
        #expect(!TeenLocationReads.forcesLocationOff(teen))
        #expect(!TeenLocationReads.forcesLocationOff(nil))
    }

    @Test func todaysTableForcesNoPlaceOff() {
        for (place, placeRules) in TeenRulesPolicy.rulesByHomeRegionId {
            #expect(!TeenLocationReads.forcesLocationOff(placeRules), "\(place)")
        }
        #expect(!TeenLocationReads.forcesLocationOff(TeenRulesPolicy.defaultRules))
    }

    @Test func theSignShowsOnlyForATeenWhileReading() {
        #expect(TeenLocationReads.showsSignal(teen, isReadingPosition: true))
        #expect(!TeenLocationReads.showsSignal(teen, isReadingPosition: false))
        #expect(!TeenLocationReads.showsSignal(nil, isReadingPosition: true), "never for an adult or a child")
        #expect(!TeenLocationReads.showsSignal(rules { $0.showsLocationSignal = false }, isReadingPosition: true))
    }
}

// MARK: - The one-time write

struct TeenLocationStartingValueTests {
    private let keys = [
        LocationSettingsKeys.saveLocationWhenMarkingPlates,
        LocationSettingsKeys.showMyLocationOnLargeMap,
        LocationSettingsKeys.trackMyLocationDuringTrips
    ]

    /// A store of its own, with today's registered starting value (true) in place.
    private func makeStore() throws -> (UserDefaults, String) {
        let name = "TeenLocationStartingValueTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        LocationSettingsBootstrap.registerFactoryDefaults(using: defaults)
        return (defaults, name)
    }

    @Test func aTeenStartsWithAllThreeOff() throws {
        let (defaults, name) = try makeStore()
        defer { defaults.removePersistentDomain(forName: name) }
        let service = LocationSettingsService(defaults: defaults)
        #expect(service.isAnyLocationSwitchOn, "before the write: the registered true")

        let written = LocationSettingsBootstrap.storeTeenStartingValues(in: defaults, domainName: name)
        #expect(Set(written) == Set(keys))
        #expect(!service.isAnyLocationSwitchOn)
    }

    @Test func theWriteHappensOnceAndKeepsThePlayersChoice() throws {
        let (defaults, name) = try makeStore()
        defer { defaults.removePersistentDomain(forName: name) }
        LocationSettingsBootstrap.storeTeenStartingValues(in: defaults, domainName: name)
        defaults.set(true, forKey: LocationSettingsKeys.showMyLocationOnLargeMap) // the teen's own choice

        #expect(LocationSettingsBootstrap.storeTeenStartingValues(in: defaults, domainName: name).isEmpty)
        #expect(defaults.bool(forKey: LocationSettingsKeys.showMyLocationOnLargeMap))
        #expect(!defaults.bool(forKey: LocationSettingsKeys.saveLocationWhenMarkingPlates))
    }

    @Test func aStoredValueIsNeverOverridden() throws {
        let (defaults, name) = try makeStore()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: LocationSettingsKeys.trackMyLocationDuringTrips)

        let written = LocationSettingsBootstrap.storeTeenStartingValues(in: defaults, domainName: name)
        #expect(!written.contains(LocationSettingsKeys.trackMyLocationDuringTrips))
        #expect(defaults.bool(forKey: LocationSettingsKeys.trackMyLocationDuringTrips))
        #expect(written.count == 2)
    }

    /// The same player, later an adult: no write runs and nothing reads the registration
    /// over the stored false, so nothing turns on by itself.
    @Test func nothingTurnsOnWhenTheTeenBecomesAnAdult() throws {
        let (defaults, name) = try makeStore()
        defer { defaults.removePersistentDomain(forName: name) }
        LocationSettingsBootstrap.storeTeenStartingValues(in: defaults, domainName: name)
        LocationSettingsBootstrap.registerFactoryDefaults(using: defaults) // the next launch
        let service = LocationSettingsService(defaults: defaults)
        #expect(!service.isAnyLocationSwitchOn)
    }

    @Test func anAdultWhoWasNeverATeenKeepsTodaysStartingValue() throws {
        let (defaults, name) = try makeStore()
        defer { defaults.removePersistentDomain(forName: name) }
        let service = LocationSettingsService(defaults: defaults)
        #expect(service.saveLocationWhenMarkingPlates)
        #expect(service.showMyLocationOnLargeMap)
        #expect(service.trackMyLocationDuringTrips)
    }
}

// MARK: - Sign-out puts the three switches back to the starting value

@MainActor
struct TeenLocationSignOutResetTests {
    private let keys = [
        LocationSettingsKeys.saveLocationWhenMarkingPlates,
        LocationSettingsKeys.showMyLocationOnLargeMap,
        LocationSettingsKeys.trackMyLocationDuringTrips
    ]

    private func makeStore() throws -> (UserDefaults, String) {
        let name = "TeenLocationSignOutResetTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        LocationSettingsBootstrap.registerFactoryDefaults(using: defaults)
        return (defaults, name)
    }

    @Test func signOutRemovesTheThreeStoredValuesAndAnAdultStartsOn() throws {
        let (defaults, name) = try makeStore()
        defer { defaults.removePersistentDomain(forName: name) }
        LocationSettingsBootstrap.storeTeenStartingValues(in: defaults, domainName: name)
        defaults.set(false, forKey: LocationSettingsKeys.trackMyLocationDuringTrips) // the player's own choice

        LocationSettingsBootstrap.removeStoredValues(in: defaults)

        let stored = defaults.persistentDomain(forName: name) ?? [:]
        for key in keys { #expect(stored[key] == nil, "\(key)") }
        let service = LocationSettingsService(defaults: defaults)
        #expect(service.saveLocationWhenMarkingPlates)
        #expect(service.showMyLocationOnLargeMap)
        #expect(service.trackMyLocationDuringTrips)
    }

    @Test func aTeenSessionAfterTheResetStoresOffAgain() throws {
        let (defaults, name) = try makeStore()
        defer { defaults.removePersistentDomain(forName: name) }
        LocationSettingsBootstrap.storeTeenStartingValues(in: defaults, domainName: name)
        defaults.set(true, forKey: LocationSettingsKeys.showMyLocationOnLargeMap)
        LocationSettingsBootstrap.removeStoredValues(in: defaults)

        #expect(Set(LocationSettingsBootstrap.storeTeenStartingValues(in: defaults, domainName: name)) == Set(keys))
        #expect(!LocationSettingsService(defaults: defaults).isAnyLocationSwitchOn)
    }

    /// The ending session's answer is cleared before the next posture pass (the month goes
    /// with it, `AgeGateStore.clearAnswer`), and without a month there are no teen rules, so
    /// that pass writes nothing.
    @Test func theEndingTeenSessionDoesNotWriteAfterTheReset() {
        #expect(TeenSessionPolicy.rules(category: nil, adultYearMonth: nil, homeRegionId: "us-ny", currentYearMonth: 202_612) == nil)
        let harness = TeenLocationPostureHarness()
        let coordinator = harness.makeCoordinator()
        harness.teenRules = teen
        coordinator.applyPostures(trigger: .ageResolution)
        #expect(harness.stores == 1)
        harness.teenRules = nil // the answer cleared at sign-out
        coordinator.applyPostures(trigger: .identityTransition)
        #expect(harness.stores == 1)
    }

    /// Both ways an account ends on the phone purge, then clear the answer with no wait in
    /// between, then run the next session's posture pass; the purge removes the three values
    /// next to the New Trip/Game Defaults reset.
    @Test func theResetRunsInThePurgeBeforeTheAnswerIsCleared() throws {
        let purge = try #require(try EgressTripwireTests.appSources()["Services/LocalUserDataPurgeService.swift"])
        let scoped = try #require(SessionEndPathPinTests.functionBody(named: "clearUserScopedUserDefaults", in: purge))
        let tripDefaults = try #require(scoped.range(of: "UserDefaultsNewTripDefaultsStore(defaults: defaults).resetAccountDefaultsToFactory()"))
        let location = try #require(scoped.range(of: "LocationSettingsBootstrap.removeStoredValues(in: defaults)"))
        #expect(tripDefaults.lowerBound < location.lowerBound)

        let auth = try #require(try EgressTripwireTests.appSources()["Services/FirebaseAuthService.swift"])
        for name in ["hardSignOutAndResetToGuest", "finalizeDeletedAccountLocally"] {
            let body = try #require(SessionEndPathPinTests.functionBody(named: name, in: auth), "\(name)")
            let purged = try #require(body.range(of: "try LocalUserDataPurgeService.shared.purgeAllLocalUserData(oldUserId: oldUserId)"), "\(name)")
            let cleared = try #require(body.range(of: "AgeGateStore.shared.clearAnswer()"), "\(name)")
            let posture = try #require(body.range(of: "ChildSessionPostureCoordinator.shared.applyPostures(trigger: .identityTransition)"), "\(name)")
            #expect(purged.lowerBound < cleared.lowerBound, "\(name)")
            #expect(cleared.lowerBound < posture.lowerBound, "\(name)")
            #expect(!body[purged.upperBound..<cleared.lowerBound].contains("await"), "\(name): no wait between the reset and the cleared answer")
        }
    }
}

// MARK: - The location manager

@MainActor
struct TeenLocationManagerTests {
    /// A manager on a phone that already allows location, whose gate is the teen read.
    private func authorizedManager(rules: TeenRules?, anyOn: Bool, child: Bool = false) -> LocationManager {
        let manager = LocationManager()
        manager.childLocationRestrictionProvider = { child }
        manager.teenLocationBlockProvider = {
            TeenLocationReads.blocksPositionReading(rules, isAnyLocationSwitchOn: anyOn)
        }
        manager.systemAuthorizationRequestOverride = {}
        manager.authorizationStatus = .authorizedWhenInUse
        manager.location = CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 41.5, longitude: -93.6),
            altitude: 0, horizontalAccuracy: 10, verticalAccuracy: 10,
            timestamp: Date(timeIntervalSinceNow: -3600)
        )
        return manager
    }

    @Test func aTeenWithAllThreeOffIsNeitherReadNorAsked() {
        let manager = authorizedManager(rules: teen, anyOn: false)
        manager.startUpdatingLocation()
        manager.requestOneShotLocationIfStale(maxAge: 60)
        #expect(manager.updateHolds.isEmpty)
        #expect(!manager.oneShotInFlight)
        #expect(manager.location == nil)
        #expect(!manager.isReadingPosition)

        manager.authorizationStatus = .notDetermined
        manager.requestAuthorization()
        #expect(!manager.didRequestAuthorization, "an automatic request stays blocked")
    }

    @Test func theTeensOwnTapReachesTheRequestAndAChildsDoesNot() {
        var asked = 0
        let teenManager = authorizedManager(rules: teen, anyOn: false)
        teenManager.systemAuthorizationRequestOverride = { asked += 1 }
        teenManager.authorizationStatus = .notDetermined
        teenManager.requestAuthorization(askedByPlayer: true)
        #expect(asked == 1)
        #expect(teenManager.didRequestAuthorization)

        let childManager = authorizedManager(rules: nil, anyOn: false, child: true)
        childManager.systemAuthorizationRequestOverride = { asked += 1 }
        childManager.authorizationStatus = .notDetermined
        childManager.requestAuthorization(askedByPlayer: true)
        #expect(asked == 1, "a child: no request at all, as today")
        #expect(!childManager.didRequestAuthorization)
    }

    @Test func grantingDoesNotStartAReadWhileAllThreeAreOff() {
        let manager = authorizedManager(rules: teen, anyOn: false)
        manager.authorizationStatus = .notDetermined
        manager.requestAuthorization(askedByPlayer: true)
        manager.handleAuthorizationChange(.authorizedWhenInUse)
        #expect(manager.authorizationStatus == .authorizedWhenInUse)
        #expect(manager.updateHolds.isEmpty)
        #expect(!manager.isReadingPosition)
    }

    @Test func grantingStartsTheReadForAnAdultAsToday() {
        let manager = authorizedManager(rules: nil, anyOn: false)
        manager.authorizationStatus = .notDetermined
        manager.requestAuthorization()
        manager.handleAuthorizationChange(.authorizedWhenInUse)
        #expect(manager.updateHolds.count == 1)
        manager.stopUpdatingLocation()
    }

    @Test func aTeenWithOneOnIsReadAsAnAdult() {
        let manager = authorizedManager(rules: teen, anyOn: true)
        manager.startUpdatingLocation()
        #expect(manager.updateHolds.count == 1)
        #expect(manager.isReadingPosition)
        manager.stopUpdatingLocation()
        #expect(!manager.isReadingPosition)
        manager.requestOneShotLocationIfStale(maxAge: 60)
        #expect(manager.isReadingPosition, "a one-time fix counts as reading")
    }

    @Test func aPlaceWithoutPreciseLocationIsNotRead() {
        let manager = authorizedManager(rules: rules { $0.preciseLocationAllowed = false }, anyOn: true)
        manager.startUpdatingLocation()
        #expect(manager.updateHolds.isEmpty)
    }

    @Test func anAdultWithAllThreeOffIsUnchanged() {
        let manager = authorizedManager(rules: nil, anyOn: false)
        manager.startUpdatingLocation()
        #expect(manager.updateHolds.count == 1)
    }
}

// MARK: - The sign's flag ends with every one-time fix, and publishes only changes

@MainActor
struct TeenLocationReadingFlagTests {
    private final class Gate { var blocked = false }

    /// A manager on a phone that allows location, with an hour-old fix, so a one-time fix
    /// is asked for; the teen gate follows `gate`.
    private func managerWithPendingOneShot(_ gate: Gate) -> LocationManager {
        let manager = LocationManager()
        manager.childLocationRestrictionProvider = { false }
        manager.teenLocationBlockProvider = { gate.blocked }
        manager.authorizationStatus = .authorizedWhenInUse
        manager.location = CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 41.5, longitude: -93.6),
            altitude: 0, horizontalAccuracy: 10, verticalAccuracy: 10,
            timestamp: Date(timeIntervalSinceNow: -3600)
        )
        manager.requestOneShotLocationIfStale(maxAge: 60)
        return manager
    }

    @Test func aStopEndsThePendingFix() {
        let manager = managerWithPendingOneShot(Gate())
        #expect(manager.isReadingPosition)
        manager.stopUpdatingLocation()
        #expect(!manager.oneShotInFlight)
        #expect(!manager.isReadingPosition)
    }

    @Test func aFailureEndsThePendingFix() {
        let manager = managerWithPendingOneShot(Gate())
        manager.handleLocationFailure("denied")
        #expect(!manager.isReadingPosition)
    }

    @Test func aFixEndsThePendingFix() {
        let manager = managerWithPendingOneShot(Gate())
        manager.handleLocationUpdate(nil)
        #expect(!manager.isReadingPosition)
    }

    @Test func aSessionThatBecomesBlockedEndsThePendingFix() {
        let gate = Gate()
        let manager = managerWithPendingOneShot(gate)
        manager.endPendingOneShotIfBlocked()
        #expect(manager.isReadingPosition, "not blocked: the fix goes on")
        gate.blocked = true
        manager.endPendingOneShotIfBlocked()
        #expect(!manager.isReadingPosition)
    }

    @Test func aRefusedAskEndsThePendingFix() {
        let gate = Gate()
        let manager = managerWithPendingOneShot(gate)
        gate.blocked = true
        manager.startUpdatingLocation()
        #expect(!manager.isReadingPosition)
    }

    @Test func aBlockNeverStopsUpdatesAHoldOwns() {
        let gate = Gate()
        let manager = managerWithPendingOneShot(gate)
        manager.handleLocationUpdate(nil)
        manager.startUpdatingLocation(hold: "routeTracking")
        gate.blocked = true
        manager.endPendingOneShotIfBlocked()
        #expect(manager.updateHolds == ["routeTracking"])
        #expect(manager.isReadingPosition, "running updates keep the sign up while they run")
    }

    @Test func theFlagPublishesOnlyRealChanges() {
        let manager = LocationManager()
        manager.childLocationRestrictionProvider = { false }
        manager.teenLocationBlockProvider = { false }
        var values: [Bool] = []
        let watch = manager.$isReadingPosition.sink { values.append($0) }
        defer { watch.cancel() }

        manager.stopUpdatingLocation()
        manager.stopUpdatingLocation()
        manager.handleLocationUpdate(nil)
        manager.handleLocationFailure("x")
        #expect(values == [false], "nothing changed: nothing published")

        manager.authorizationStatus = .authorizedWhenInUse
        manager.startUpdatingLocation()
        manager.startUpdatingLocation(hold: "routeTracking")
        manager.handleLocationUpdate(nil)
        #expect(values == [false, true])
        manager.stopUpdatingLocation()
        manager.stopUpdatingLocation(hold: "routeTracking")
        #expect(values == [false, true, false])
    }
}

// MARK: - The posture routine stores the starting value

@MainActor
final class TeenLocationPostureHarness {
    var fresh: Bool? = false
    var teenRules: TeenRules?
    var stores = 0
    var forgotten = 0

    func makeCoordinator() -> ChildSessionPostureCoordinator {
        ChildSessionPostureCoordinator(dependencies: ChildSessionPostureCoordinator.Dependencies(
            currentAuthIdentity: { ("u1", false) },
            freshIsChildAccount: { [unowned self] _ in self.fresh },
            isFreshChildFlagExplicit: { _ in true },
            cachedIsChildAccount: { _ in nil },
            storeCachedIsChildAccount: { _, _, _ in },
            isDeclaredChildIdentity: { _ in false },
            isUnder13FlowAnswer: { false },
            isAgeResolved: { true },
            isDeviceRatcheted: { false },
            engageDeviceRatchet: {},
            clearChildIdentityLineage: { _ in },
            hasAnyCachedChildTrue: { false },
            hasDeclaredChildHistory: { false },
            hasConfirmedChildDeclaration: { _ in false },
            hasOutstandingChildDeclaration: { false },
            liftDeviceChildMarkers: {},
            applyChildDirectedTreatment: { _ in },
            setAdPersonalizationSignalsDisabled: { _ in },
            setLocationForcedOff: { _ in },
            releaseDeferredSDKStartups: { _ in },
            teenRules: { [unowned self] in self.teenRules },
            // As the live seam does: the phone's month goes, so the rules read after it are nil.
            forgetTeenAdultMonth: { [unowned self] _ in
                self.forgotten += 1
                self.teenRules = nil
            },
            storeTeenLocationStartingValues: { [unowned self] in self.stores += 1 }
        ))
    }
}

@MainActor
struct TeenLocationPostureTests {
    @Test func onlyATeenSessionAsksForTheWrite() {
        let harness = TeenLocationPostureHarness()
        let coordinator = harness.makeCoordinator()
        coordinator.applyPostures(trigger: .identityTransition)
        #expect(harness.stores == 0, "an adult: as today")

        harness.teenRules = teen
        coordinator.applyPostures(trigger: .ageResolution)
        #expect(harness.stores == 1, "the write itself skips keys already stored")

        // The month after the 18th birthday month: no write, and nothing is undone.
        harness.teenRules = nil
        coordinator.applyPostures(trigger: .launch)
        #expect(harness.stores == 1)
    }

    /// A player marked as a child while the phone still holds a teen answer and month: the
    /// month is dropped before the rules are read, so the write is never asked for. The
    /// same rules in a session that is not a child's do ask for it.
    @Test func aChildNeverAsksForTheWrite() {
        let harness = TeenLocationPostureHarness()
        harness.fresh = true
        harness.teenRules = teen
        let coordinator = harness.makeCoordinator()
        coordinator.applyPostures(trigger: .profileMerge)
        #expect(coordinator.currentPosture == .childDirected)
        #expect(harness.forgotten == 1)
        #expect(harness.stores == 0, "a child's switches are rewritten off by its own hold")

        let adultSession = TeenLocationPostureHarness()
        adultSession.teenRules = teen
        adultSession.makeCoordinator().applyPostures(trigger: .identityTransition)
        #expect(adultSession.stores == 1, "the same rules write outside a child session")
    }
}

// MARK: - Where it is wired (source pins)

@MainActor
struct TeenLocationWiringPinTests {
    private static func source(_ path: String) throws -> String {
        try #require(try EgressTripwireTests.appSources()[path])
    }

    /// The starting value is stored in the one routine, after the rules are read and before
    /// the postures are published, and only for a teen session.
    @Test func theStartingValueIsStoredInTheRoutine() throws {
        let coordinator = try Self.source("Services/ChildSessionPostureCoordinator.swift")
        let body = try #require(SessionEndPathPinTests.functionBody(named: "applyPostures", in: coordinator))
        let read = try #require(body.range(of: "currentTeenRules = deps.teenRules()"))
        let ask = try #require(body.range(of: "if TeenLocationReads.storesOffStartingValue(currentTeenRules) {\n            deps.storeTeenLocationStartingValues()"))
        let publish = try #require(body.range(of: "currentPosture = posture"))
        #expect(read.lowerBound < ask.lowerBound)
        #expect(ask.lowerBound < publish.lowerBound)
        #expect(coordinator.contains("storeTeenLocationStartingValues: { LocationSettingsBootstrap.storeTeenStartingValues() }"))
        let settings = try Self.source("Services/LocationSettingsService.swift")
        #expect(settings.contains("].filter { stored[$0] == nil }"))
    }

    /// The teen block is read by the automatic requests and by every position read; only
    /// the player's own tap in the two permission rows skips it.
    @Test func theNoReadingGateSitsInTheLocationManager() throws {
        let manager = try Self.source("Services/LocationManager.swift")
        #expect(manager.contains("var teenLocationBlockProvider: () -> Bool = {\n        TeenLocationReads.blocksPositionReading("))
        #expect(manager.contains("isAnyLocationSwitchOn: LocationSettingsService.shared.isAnyLocationSwitchOn"))
        let request = try #require(SessionEndPathPinTests.functionBody(named: "requestAuthorization", in: manager))
        let child = try #require(request.range(of: "guard Self.mayRequestAuthorization(isChildLocationRestricted: childLocationRestrictionProvider()) else {"))
        let teenGate = try #require(request.range(of: "isTeenBlocked: teenLocationBlockProvider(),\n            askedByPlayer: askedByPlayer"))
        #expect(child.lowerBound < teenGate.lowerBound)
        let read = try #require(SessionEndPathPinTests.functionBody(named: "mayAskForPositionNow", in: manager))
        #expect(read.contains("guard Self.mayAskForPosition(isChildLocationRestricted: childLocationRestrictionProvider()),\n              !teenLocationBlockProvider() else {"))

        let sources = try EgressTripwireTests.appSources()
        let taps = sources.filter { $0.value.contains("requestAuthorization(askedByPlayer: true)") }.keys.sorted()
        #expect(taps == ["Views/App Settings/PrivacyPermissionsView.swift", "Views/Onboarding/OnboardingPermissionsView.swift"])

        let resolver = try Self.source("Services/EffectiveSettingsResolver.swift")
        #expect(resolver.contains("|| TeenLocationReads.forcesLocationOff(coordinator.currentTeenRules)"))
    }

    /// The sign is shown by its own window host, installed once at launch, never as an
    /// overlay or inset of a screen (a sheet would hide it); the window takes no touch and
    /// sits under the XP toast and reward pop-up windows.
    @Test func theSignIsShownByItsWindowHostOnce() throws {
        let sources = try EgressTripwireTests.appSources()
        let signFile = "Views/Components/LocationInUseSignal.swift"
        let installs = sources.map { $0.value.components(separatedBy: "LocationSignalWindowHost.shared.install()").count - 1 }
            .reduce(0, +)
        #expect(installs == 1)
        let app = try Self.source("App Shell/LicensePlateAppApp.swift")
        #expect(app.contains("XpGainToastWindowHost.shared.install(service: XpGainToastService.shared)\n                    LocationSignalWindowHost.shared.install()"))
        let elsewhere = sources.filter { $0.key != signFile }
            .filter { $0.value.contains("LocationInUseSignalOverlay()") || $0.value.contains("LocationInUseSignal()") }
            .keys.sorted()
        #expect(elsewhere.isEmpty, "shown only by the window host: \(elsewhere)")
        let content = try Self.source("App Shell/ContentView.swift")
        #expect(!content.contains("safeAreaInset(edge: .top"), "an inset moves the screen")

        let sign = try Self.source(signFile)
        #expect(sign.contains("override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }"))
        #expect(sign.contains("let created = LocationSignalPassthroughWindow(windowScene: scene)"))
        #expect(sign.contains("static let windowLevel = UIWindow.Level.normal + 1"))
        #expect(sign.contains("created.windowLevel = Self.windowLevel"))
        #expect(sign.contains("UIHostingController(rootView: LocationInUseSignalOverlay())"))
        #expect(sign.contains("TeenLocationReads.showsSignal("))
        #expect(sign.contains(".accessibilityLabel(\"Location in use\".localized)"))
        #expect(!sign.contains("accessibilityElementsHidden"))
        #expect(sign.contains("#Preview"))
    }

    /// Below the XP toast and the reward pop-up, above the app's own window.
    @Test func theSignWindowSitsBetweenTheAppAndThePopups() {
        #expect(LocationSignalWindowHost.windowLevel > UIWindow.Level.normal)
        #expect(LocationSignalWindowHost.windowLevel < UIWindow.Level.alert)
    }

    /// Only the derived flag is published; the two stored values are plain.
    @Test func onlyTheDerivedFlagIsPublished() throws {
        let manager = try Self.source("Services/LocationManager.swift")
        #expect(manager.contains("@Published private(set) var isReadingPosition = false"))
        #expect(manager.contains("if isReadingPosition != reading { isReadingPosition = reading }"))
        #expect(!manager.contains("@Published private(set) var updateHolds"))
        #expect(!manager.contains("@Published private(set) var oneShotInFlight"))
    }
}
