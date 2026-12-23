//
//  LocationManager.swift
//  LicensePlateApp
//
//  Created by Christopher Hammers on 11/11/25.
//

import Foundation
import CoreLocation
import Combine

/// App-wide location source (GPS Step 2). One CLLocationManager for all views;
/// later steps (location-at-find, route tracking) read the shared cached fix.
/// When-In-Use only — never auto-prompts for Always.
/// Privacy: coordinates stay in-process; never log them or pass them to AnalyticsService.
@MainActor
class LocationManager: NSObject, ObservableObject {
    static let shared = LocationManager()

    @Published var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published var location: CLLocation?
    @Published var errorMessage: String?

    private let locationManager = CLLocationManager()
    /// True while an authorization prompt we triggered is outstanding, so the delegate
    /// starts updates on grant (keeps the map dot appearing mid-flow) without turning
    /// GPS on every time the singleton observes an already-authorized status.
    /// Internal-read for tests (COPPA FR-33 prompt-gate pin).
    private(set) var didRequestAuthorization = false

    /// COPPA F-7 (FR-33): every location feature is forced off for child sessions, so
    /// the OS location prompt is never triggered for one — from any surface
    /// (onboarding permissions, settings, trip/gameplay onAppear). Injectable for tests.
    var childLocationRestrictionProvider: () -> Bool = {
        ChildSessionPostureCoordinator.shared.isLocationRestrictedForCurrentFlow
    }
    /// SRS L125: true for a teen with all three location switches off, or whose place says
    /// no precise location: no position read and no automatic prompt. A prompt the teen
    /// asks for with their own tap still goes through (`requestAuthorization(askedByPlayer:)`).
    /// One switch on, and a teen is asked and read as an adult. Injectable for tests.
    var teenLocationBlockProvider: () -> Bool = {
        TeenLocationReads.blocksPositionReading(
            ChildSessionPostureCoordinator.shared.currentTeenRules,
            isAnyLocationSwitchOn: LocationSettingsService.shared.isAnyLocationSwitchOn
        )
    }
    /// Test seam for the iOS permission request; nil asks iOS.
    var systemAuthorizationRequestOverride: (() -> Void)?
    /// Update requests are ref-counted by named holds so route tracking (GPS Step 6)
    /// survives a map's onDisappear stop. Views keep calling the default-"map" methods.
    /// Internal-read for tests (the child position gate below).
    ///
    /// SRS L125: plain stored values; only the derived `isReadingPosition` is published, and
    /// only when it changes, so a fix or a repeated stop republishes nothing for anyone.
    private(set) var updateHolds: Set<String> = [] {
        didSet { refreshIsReadingPosition() }
    }
    private(set) var oneShotInFlight = false {
        didSet { refreshIsReadingPosition() }
    }
    /// SRS L125: true while the app holds position updates or waits for a one-time fix;
    /// the teen's "Location in use" sign reads it (`LocationInUseSignal`).
    @Published private(set) var isReadingPosition = false
    private var blockObservers = Set<AnyCancellable>()
    private static let mapHold = "map"
    private static let routeTrackingHold = "routeTracking"

    /// Internal (not private) so tests can pin the child prompt gate on a fresh
    /// instance; production code uses `shared`.
    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        authorizationStatus = locationManager.authorizationStatus
        // SRS L125: a session that becomes blocked (a posture run: age answer, month, sign-in
        // or sign-out; or a teen switching the last location switch off) ends a pending
        // one-time fix at once, so the sign does not stay up waiting for it.
        ChildSessionPostureCoordinator.shared.objectWillChange
            .merge(with: NotificationCenter.default
                .publisher(for: UserDefaults.didChangeNotification, object: UserDefaults.standard)
                .map { _ in () })
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.endPendingOneShotIfBlocked() }
            .store(in: &blockObservers)
    }

    private func refreshIsReadingPosition() {
        let reading = !updateHolds.isEmpty || oneShotInFlight
        if isReadingPosition != reading { isReadingPosition = reading }
    }

    /// Ends a pending `requestLocation()`. Stopping updates cancels it with no callback, so
    /// the flag is cleared here; never while a hold owns running updates.
    private func endPendingOneShot() {
        guard oneShotInFlight, updateHolds.isEmpty else { return }
        locationManager.stopUpdatingLocation()
        oneShotInFlight = false
    }

    /// Internal for tests. SRS L125: a child session, or a teen with all three switches off.
    func endPendingOneShotIfBlocked() {
        guard childLocationRestrictionProvider() || teenLocationBlockProvider() else { return }
        endPendingOneShot()
    }

    var isAuthorizedForLocation: Bool {
        authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways
    }

    /// Pure gate (COPPA FR-33): child sessions/flows never see the OS location prompt.
    static func mayRequestAuthorization(isChildLocationRestricted: Bool) -> Bool {
        !isChildLocationRestricted
    }

    /// Request When In Use authorization. No-op for child sessions (FR-33): requesting
    /// a permission every dependent feature is forced off for is never done.
    /// SRS L125: `askedByPlayer` is true only for the player's own tap on the location
    /// permission row (onboarding, Privacy & Permissions); it skips the teen block only.
    func requestAuthorization(askedByPlayer: Bool = false) {
        guard Self.mayRequestAuthorization(isChildLocationRestricted: childLocationRestrictionProvider()) else {
            return
        }
        guard TeenLocationReads.allowsPermissionRequest(
            isTeenBlocked: teenLocationBlockProvider(),
            askedByPlayer: askedByPlayer
        ) else {
            return
        }
        didRequestAuthorization = true
        if let systemAuthorizationRequestOverride {
            systemAuthorizationRequestOverride()
        } else {
            locationManager.requestWhenInUseAuthorization()
        }
    }

    /// Pure gate (COPPA FR-33; owner 2026-12-20): a child session never asks iOS for the
    /// position. The prompt gate above is not enough: on a phone that allowed location
    /// before the player was marked as a child, no prompt is needed for the ask to succeed.
    static func mayAskForPosition(isChildLocationRestricted: Bool) -> Bool {
        !isChildLocationRestricted
    }

    /// False for a child session; a fix cached before the restriction is dropped on each
    /// refused ask. Not covered here: updates that were already running when the restriction
    /// switched on keep running until their owner stops them (the large map closing).
    private func mayAskForPositionNow() -> Bool {
        // SRS L125: a teen with all three switches off is not read either.
        guard Self.mayAskForPosition(isChildLocationRestricted: childLocationRestrictionProvider()),
              !teenLocationBlockProvider() else {
            if location != nil { location = nil }
            endPendingOneShot()
            return false
        }
        return true
    }

    func startUpdatingLocation(hold: String = LocationManager.mapHold) {
        guard mayAskForPositionNow() else { return }
        guard isAuthorizedForLocation else { return }
        updateHolds.insert(hold)
        locationManager.startUpdatingLocation()
    }

    func stopUpdatingLocation(hold: String = LocationManager.mapHold) {
        updateHolds.remove(hold)
        if updateHolds.isEmpty {
            locationManager.stopUpdatingLocation()
            // SRS L125: the stop also cancels a pending one-time fix, with no callback.
            if oneShotInFlight { oneShotInFlight = false }
        }
    }

    /// One-shot fix to warm the cached `location` when nothing is feeding it continuously
    /// (used so "Save location when marking plates" works without a map or route tracking).
    /// No-op when continuous updates are running, a fresh-enough fix is cached, or a
    /// one-shot is already in flight.
    func requestOneShotLocationIfStale(maxAge: TimeInterval) {
        guard mayAskForPositionNow() else { return }
        guard isAuthorizedForLocation else { return }
        guard updateHolds.isEmpty else { return }
        guard !oneShotInFlight else { return }
        if let location, Date.now.timeIntervalSince(location.timestamp) <= maxAge {
            return
        }
        oneShotInFlight = true
        locationManager.requestLocation()
    }
}

// MARK: - RouteTrackingLocationSource (GPS Step 6)

extension LocationManager: RouteTrackingLocationSource {
    var locationPublisher: AnyPublisher<CLLocation?, Never> {
        $location.eraseToAnyPublisher()
    }

    var locationAuthorizationPublisher: AnyPublisher<Bool, Never> {
        $authorizationStatus
            .map { $0 == .authorizedWhenInUse || $0 == .authorizedAlways }
            .eraseToAnyPublisher()
    }

    /// Automotive tuning while a trip tracks; restored to map-grade defaults when it stops.
    /// GPS Step 8 — background updates stay on only while tracking, with the visible
    /// indicator for user trust. Requires the `location` UIBackgroundMode (Info.plist);
    /// When-In-Use suffices because the session always starts foregrounded (trip start tap).
    func beginRouteTracking() {
        locationManager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        locationManager.distanceFilter = 50
        locationManager.activityType = .automotiveNavigation
        locationManager.pausesLocationUpdatesAutomatically = true
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.showsBackgroundLocationIndicator = true
        startUpdatingLocation(hold: Self.routeTrackingHold)
    }

    func endRouteTracking() {
        stopUpdatingLocation(hold: Self.routeTrackingHold)
        locationManager.allowsBackgroundLocationUpdates = false
        locationManager.showsBackgroundLocationIndicator = false
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = kCLDistanceFilterNone
        locationManager.activityType = .other
    }
}

extension LocationManager: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            handleLocationUpdate(locations.last)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            handleLocationFailure(error.localizedDescription)
        }
    }

    /// Internal for tests. A fix ends a one-time request.
    func handleLocationUpdate(_ fix: CLLocation?) {
        location = fix
        if oneShotInFlight { oneShotInFlight = false }
    }

    /// Internal for tests. A failure ends a one-time request too.
    func handleLocationFailure(_ message: String) {
        errorMessage = message
        if oneShotInFlight { oneShotInFlight = false }
    }
    
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            handleAuthorizationChange(manager.authorizationStatus)
        }
    }

    /// Internal for tests. A grant does not bypass the position gate: `startUpdatingLocation`
    /// still refuses a child, and a teen with all three switches off (SRS L125).
    func handleAuthorizationChange(_ newStatus: CLAuthorizationStatus) {
        authorizationStatus = newStatus
        // Start updates only when a grant lands for a prompt we triggered — open maps
        // have no explicit hook for this transition and rely on it for the location dot.
        if didRequestAuthorization,
           newStatus == .authorizedWhenInUse || newStatus == .authorizedAlways {
            didRequestAuthorization = false
            startUpdatingLocation()
        }
    }
}

