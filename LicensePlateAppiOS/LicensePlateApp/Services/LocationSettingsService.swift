//
//  LocationSettingsService.swift
//  LicensePlateApp
//
//  GPS Step 1 — Device privacy kill switches (Privacy & Permissions).
//  Trip-scoped personal prefs are resolved via EffectiveSettingsResolver + participant_prefs.
//

import Foundation
import Combine

// MARK: - Keys

/// Global (app-wide) location toggle keys, owned by the Privacy & Permissions screen.
/// Distinct from account `participationDefaults` / per-trip `participant_prefs`.
enum LocationSettingsKeys {
    static let saveLocationWhenMarkingPlates = "saveLocationWhenMarkingPlates"
    static let showMyLocationOnLargeMap = "showMyLocationOnLargeMap"
    static let trackMyLocationDuringTrips = "trackMyLocationDuringTrips"
}

// MARK: - Bootstrap

/// Registers factory defaults (all true) for the global keys so `UserDefaults.bool` readers
/// see the same unset-value semantics as the `@AppStorage(..., default: true)` bindings
/// in PrivacyPermissionsView. `register` never overwrites values the user has set.
enum LocationSettingsBootstrap {
    static func registerFactoryDefaults(using defaults: UserDefaults = .standard) {
        defaults.register(defaults: [
            LocationSettingsKeys.saveLocationWhenMarkingPlates: true,
            LocationSettingsKeys.showMyLocationOnLargeMap: true,
            LocationSettingsKeys.trackMyLocationDuringTrips: true
        ])
    }

    /// SRS L125 (owner 2026-12-21): a teen's three switches start off. In a teen session,
    /// each switch with no stored value (neither the player nor the app stored one) gets
    /// `false` stored, once; from then on it is an ordinary stored value, which the player
    /// can change and which stays as it is when the player becomes an adult. A value
    /// already stored is never touched. `domainName` is the store's own domain (the app's
    /// bundle id for `.standard`), read so the registered `true` does not count as stored.
    /// Returns the keys written.
    @discardableResult
    static func storeTeenStartingValues(
        in defaults: UserDefaults = .standard,
        domainName: String? = Bundle.main.bundleIdentifier
    ) -> [String] {
        guard let domainName else { return [] }
        let stored = defaults.persistentDomain(forName: domainName) ?? [:]
        let unset = [
            LocationSettingsKeys.saveLocationWhenMarkingPlates,
            LocationSettingsKeys.showMyLocationOnLargeMap,
            LocationSettingsKeys.trackMyLocationDuringTrips
        ].filter { stored[$0] == nil }
        for key in unset {
            defaults.set(false, forKey: key)
        }
        return unset
    }

    /// SRS L125 (owner 2026-12-22: "I want the sign out to clear it and make it the default
    /// settings (so depends on the new user)"): sign-out and account deletion remove the
    /// three stored values, for every player, so the registered starting value (on) applies
    /// again and the next session decides as at first launch: a teen session stores off once,
    /// an adult starts on, a child is held off by its posture (whose rewrite runs again at
    /// once while that hold is still on).
    static func removeStoredValues(in defaults: UserDefaults = .standard) {
        for key in [
            LocationSettingsKeys.saveLocationWhenMarkingPlates,
            LocationSettingsKeys.showMyLocationOnLargeMap,
            LocationSettingsKeys.trackMyLocationDuringTrips
        ] {
            defaults.removeObject(forKey: key)
        }
    }
}

// MARK: - Providing

/// Read-only effective location settings for consumers that do not yet have a trip context.
/// Prefer `EffectiveSettingsResolver` / `SessionBoundLocationSettings` inside an active trip.
protocol LocationSettingsProviding: AnyObject {
    var saveLocationWhenMarkingPlates: Bool { get }
    var showMyLocationOnLargeMap: Bool { get }
    var trackMyLocationDuringTrips: Bool { get }
}

/// Device privacy kill switches only. Trip participation prefs are AND-ed in
/// `EffectiveSettingsResolver`, not here — so editing trip settings cannot mutate account defaults.
///
/// Privacy: this type deals only in booleans. It must never read, hold, or log coordinates,
/// and no location-derived value may reach AnalyticsService from here.
final class LocationSettingsService: LocationSettingsProviding, ObservableObject {

    static let shared = LocationSettingsService()

    private let defaults: UserDefaults
    private var defaultsCancellable: AnyCancellable?
    private var reapplyCancellable: AnyCancellable?

    /// COPPA F-7 (FR-33 amended): while true, ALL THREE flags read false and any
    /// stored true value is rewritten to false — including on later flag flips (the
    /// didChange re-apply below). Set only by `ChildSessionPostureCoordinator` at the
    /// FR-23 seam; adult sessions are never forced (owner decision D-11).
    ///
    /// COPPA F-31 (FR-75): this is the DURABLE half of the kill switch, and it is fed by
    /// the narrow `ChildSessionPosture.rewritesStoredLocationFlagsOff` (a real child
    /// signal) precisely because the rewrite destroys the value it overwrites. It is no
    /// longer the enforcement layer: `EffectiveSettingsResolver` ANDs the child signal in
    /// directly, so a restricted session is denied location whether or not this ever ran.
    private(set) var isChildSessionForcedOff = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // FR-33 re-apply, synchronous on the writing thread: a flag flipped back on
        // under a child session is forced off again immediately at the single source
        // of truth (self-terminating: only true values are rewritten).
        reapplyCancellable = NotificationCenter.default
            .publisher(for: UserDefaults.didChangeNotification, object: defaults)
            .sink { [weak self] _ in
                self?.forceStoredFlagsOffIfNeeded()
            }
        defaultsCancellable = NotificationCenter.default
            .publisher(for: UserDefaults.didChangeNotification, object: defaults)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
    }

    func setChildSessionForcedOff(_ forced: Bool) {
        guard isChildSessionForcedOff != forced else { return }
        isChildSessionForcedOff = forced
        forceStoredFlagsOffIfNeeded()
        objectWillChange.send()
    }

    /// Writes false only for keys currently true (also prevents didChange loops).
    private func forceStoredFlagsOffIfNeeded() {
        guard isChildSessionForcedOff else { return }
        for key in [
            LocationSettingsKeys.saveLocationWhenMarkingPlates,
            LocationSettingsKeys.showMyLocationOnLargeMap,
            LocationSettingsKeys.trackMyLocationDuringTrips
        ] where defaults.bool(forKey: key) {
            defaults.set(false, forKey: key)
        }
    }

    var saveLocationWhenMarkingPlates: Bool {
        !isChildSessionForcedOff && defaults.bool(forKey: LocationSettingsKeys.saveLocationWhenMarkingPlates)
    }

    var showMyLocationOnLargeMap: Bool {
        !isChildSessionForcedOff && defaults.bool(forKey: LocationSettingsKeys.showMyLocationOnLargeMap)
    }

    var trackMyLocationDuringTrips: Bool {
        !isChildSessionForcedOff && defaults.bool(forKey: LocationSettingsKeys.trackMyLocationDuringTrips)
    }

    /// SRS L125: with all three off a teen's position is never read (`LocationManager`).
    var isAnyLocationSwitchOn: Bool {
        saveLocationWhenMarkingPlates || showMyLocationOnLargeMap || trackMyLocationDuringTrips
    }
}
