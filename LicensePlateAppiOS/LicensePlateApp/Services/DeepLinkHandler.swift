//
//  DeepLinkHandler.swift
//  LicensePlateApp
//
//  Created for Friends & Family MVP
//

import Foundation
import SwiftUI
import Combine

enum DeepLinkDestination: Hashable, Identifiable {
    case friendInvite(inviteId: String)
    case familyInvite(inviteId: String, familyId: String)
    case tripInvite(inviteId: String)
    /// Creator/captain inbox: pending join requests for a family.
    case familyPendingApprovals(familyId: String)
    /// Open Family dashboard (e.g. after join approved).
    case familyHome(familyId: String)
    /// Open an existing trip session (plate-found / trip-ended pushes).
    case tripSession(tripSessionId: String)
    /// The welcome e-mail's button (`roadtrip-royale://start-trip` or
    /// `https://roadtriproyale.com[/es-419|/fr-CA]/start-trip`): the player's active trip,
    /// or the Create Trip sheet when there is none (`DeepLinkHandler.startTripTarget`).
    /// Not a RootView sheet: ContentView opens the trip or presents its own Create Trip
    /// sheet, as the home screen does.
    case startTrip

    /// True for the destinations RootView presents in its `.sheet(item:)`. The trip
    /// session and start-trip routes are handled by ContentView instead.
    var presentsAsRootSheet: Bool {
        switch self {
        case .friendInvite, .familyInvite, .tripInvite, .familyPendingApprovals, .familyHome:
            return true
        case .tripSession, .startTrip:
            return false
        }
    }

    var id: String {
        switch self {
        case .friendInvite(let inviteId):
            return "friend-\(inviteId)"
        case .familyInvite(let inviteId, let familyId):
            return "family-\(inviteId)-\(familyId)"
        case .tripInvite(let inviteId):
            return "trip-\(inviteId)"
        case .familyPendingApprovals(let familyId):
            return "family-pending-\(familyId)"
        case .familyHome(let familyId):
            return "family-home-\(familyId)"
        case .tripSession(let tripSessionId):
            return "trip-session-\(tripSessionId)"
        case .startTrip:
            return "start-trip"
        }
    }
}

/// Which link form carried a start-trip request.
enum StartTripLinkSource: String, Equatable {
    /// `roadtrip-royale://start-trip`
    case appLink = "app_link"
    /// `https://roadtriproyale.com/start-trip` (and the es-419 / fr-CA paths): a universal link.
    case webLink = "web_link"
}

/// What a start-trip link opens. Owner 2026-12-13: "if a trip is ACTIVE, I want to open
/// the active trip, not start one they aren't allowed to open."
enum StartTripLinkTarget: Equatable {
    /// The player has no active trip: the Create Trip sheet.
    case createTrip
    /// The app already shows one of the player's active trips: it stays as it is.
    case stayInTrip
    /// Open this active trip (the most recently started one).
    case openTrip(UUID)
}

@MainActor
class DeepLinkHandler: ObservableObject {
    @Published var destination: DeepLinkDestination?
    
    static let shared = DeepLinkHandler()
    
    private init() {}

    func clearDestination() {
        destination = nil
    }

    // MARK: - Start trip

    /// The one web host whose start-trip paths the app claims (Associated Domains
    /// `applinks:roadtriproyale.com`). `www.` and every other host are refused.
    static let startTripWebHost = "roadtriproyale.com"
    /// English, Spanish (Latin America) and French (Canadian) pages of the same link.
    static let startTripWebPaths: Set<String> = ["/start-trip", "/es-419/start-trip", "/fr-CA/start-trip"]
    /// One tap can reach the app more than once (`onOpenURL`, `onContinueUserActivity`,
    /// the app delegate). A second start-trip delivery inside this window is the same tap
    /// and is ignored, so the sheet never opens twice or reopens after the user closed it.
    static let startTripDuplicateWindow: TimeInterval = 2

    private var lastStartTripDeliveryAt: Date?

    /// Pure parse: is `url` a start-trip link, and which form? Query and fragment are ignored.
    static func startTripLinkSource(for url: URL) -> StartTripLinkSource? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased() else {
            return nil
        }
        let path = components.path
        let trimmedPath = (path.count > 1 && path.hasSuffix("/")) ? String(path.dropLast()) : path
        switch scheme {
        case "roadtrip-royale":
            // `roadtrip-royale://start-trip[/]` (host form) or `roadtrip-royale:/start-trip[/]` (path form).
            let host = components.host ?? ""
            if host == "start-trip", path.isEmpty || path == "/" {
                return .appLink
            }
            if host.isEmpty, trimmedPath == "/start-trip" {
                return .appLink
            }
            return nil
        case "https":
            guard components.host?.lowercased() == startTripWebHost,
                  components.port == nil,
                  components.user == nil,
                  components.password == nil,
                  startTripWebPaths.contains(trimmedPath) else {
                return nil
            }
            return .webLink
        default:
            return nil
        }
    }

    /// Pure: a start-trip delivery at `now` repeats one made at `lastDeliveredAt`.
    static func isDuplicateStartTripDelivery(at now: Date, lastDeliveredAt: Date?) -> Bool {
        guard let lastDeliveredAt else { return false }
        let elapsed = now.timeIntervalSince(lastDeliveredAt)
        return elapsed >= 0 && elapsed < startTripDuplicateWindow
    }

    /// Quick start ends by opening the trip it just created and onboarding is the first
    /// run, so a start-trip link that is pending while either is on screen is dropped
    /// rather than put the Create Trip sheet over that trip afterwards. Splash, forced
    /// update and the main screen (including its session-start age screen) keep it
    /// pending: ContentView consumes it when the home screen appears.
    static func dropsPendingStartTrip(on rootView: AppCoordinator.RootView) -> Bool {
        switch rootView {
        case .quickStart, .legacyOnboarding:
            return true
        case .splash, .forceUpdate, .main:
            return false
        }
    }

    /// Pure rule for what a start-trip link opens. "Active" is the home screen's Active
    /// Trips list: every trip of the player that is created or started and not ended, the
    /// same trips the active-trip limit counts (`TripEntitlementGate`).
    /// - Parameters:
    ///   - activeSessionIdsNewestFirst: that list in its own order, most recently started first.
    ///   - shownSessionIds: the trips whose screens the navigation stack shows right now.
    static func startTripTarget(
        activeSessionIdsNewestFirst: [UUID],
        shownSessionIds: [UUID]
    ) -> StartTripLinkTarget {
        guard let newest = activeSessionIdsNewestFirst.first else { return .createTrip }
        if shownSessionIds.contains(where: { activeSessionIdsNewestFirst.contains($0) }) {
            return .stayInTrip
        }
        return .openTrip(newest)
    }

    func dropPendingStartTripIfNeeded(rootView: AppCoordinator.RootView) {
        guard destination == .startTrip, Self.dropsPendingStartTrip(on: rootView) else { return }
        destination = nil
    }

    /// Test seam: forget the last start-trip delivery.
    func resetStartTripDeliveryHistory() {
        lastStartTripDeliveryAt = nil
    }

    /// Single delivery point for `onOpenURL` and `onContinueUserActivity`: sets the
    /// destination only for a recognised link.
    func open(_ url: URL) {
        if let destination = handleURL(url) {
            self.destination = destination
        }
    }

    /// Parse a deep link URL
    func handleURL(_ url: URL) -> DeepLinkDestination? {
        if Self.startTripLinkSource(for: url) != nil {
            let now = Date()
            guard !Self.isDuplicateStartTripDelivery(at: now, lastDeliveredAt: lastStartTripDeliveryAt) else {
                return nil
            }
            lastStartTripDeliveryAt = now
            // The link form is not sent: `source` is not an allowed deep-link analytics
            // key (AnalyticsService `deepLinkAllowedParamKeys`).
            AnalyticsService.shared.log(.deepLinkOpened(type: "start_trip", params: [:]))
            return .startTrip
        }

        guard url.scheme == "roadtrip-royale" else {
            return nil
        }
        
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let host = components?.host ?? ""
        let path = components?.path ?? ""
        let queryItems = components?.queryItems ?? []
        
        // Parse query parameters
        var params: [String: String] = [:]
        for item in queryItems {
            if let value = item.value {
                params[item.name] = value
            }
        }

        // Normalize `roadtrip-royale://invite/friend` (host+path) and `roadtrip-royale:/invite/friend` (path only).
        let routePath: String = {
            if path.hasPrefix("/invite/") || path.hasPrefix("/family/") || path.hasPrefix("/trip/") {
                return path
            }
            if !host.isEmpty {
                let suffix = (path == "/" || path.isEmpty) ? "" : path
                return "/\(host)\(suffix)"
            }
            return path
        }()
        
        // Handle invite paths
        if routePath.hasPrefix("/invite/friend") {
            if let inviteId = params["inviteId"] {
                AnalyticsService.shared.log(.deepLinkOpened(type: "friend", params: params))
                return .friendInvite(inviteId: inviteId)
            }
        } else if routePath.hasPrefix("/invite/family") {
            if let inviteId = params["inviteId"],
               let familyId = params["familyId"] {
                AnalyticsService.shared.log(.deepLinkOpened(type: "family", params: params))
                return .familyInvite(inviteId: inviteId, familyId: familyId)
            }
        } else if routePath.hasPrefix("/invite/trip") {
            if let inviteId = params["inviteId"] {
                AnalyticsService.shared.log(.deepLinkOpened(type: "trip", params: params))
                return .tripInvite(inviteId: inviteId)
            }
        } else if routePath.hasPrefix("/trip/") {
            let segments = routePath
                .split(separator: "/")
                .map(String.init)
            // ["trip", "{tripSessionId}"]
            guard segments.count >= 2, segments[0] == "trip" else { return nil }
            let tripSessionId = segments[1]
            guard !tripSessionId.isEmpty else { return nil }
            AnalyticsService.shared.log(.deepLinkOpened(type: "trip_session", params: ["tripSessionId": tripSessionId]))
            return .tripSession(tripSessionId: tripSessionId)
        } else if routePath.hasPrefix("/family/") {
            let segments = routePath
                .split(separator: "/")
                .map(String.init)
            // ["family", "{familyId}"] or ["family", "{familyId}", "pending"]
            guard segments.count >= 2, segments[0] == "family" else { return nil }
            let familyId = segments[1]
            guard !familyId.isEmpty else { return nil }
            if segments.count >= 3, segments[2] == "pending" {
                AnalyticsService.shared.log(.deepLinkOpened(type: "family_pending", params: ["familyId": familyId]))
                return .familyPendingApprovals(familyId: familyId)
            }
            AnalyticsService.shared.log(.deepLinkOpened(type: "family_home", params: ["familyId": familyId]))
            return .familyHome(familyId: familyId)
        }
        
        return nil
    }

    /// Route a push/local notification payload into `destination` when it carries an invite deep link.
    /// Prefer `deepLink`; fall back to `type` + ids for older payloads. Non-invite payloads are ignored.
    func applyNotificationUserInfo(_ userInfo: [AnyHashable: Any]) {
        if let destination = Self.destination(fromNotificationUserInfo: userInfo) {
            self.destination = destination
        }
    }

    /// Pure parse of FCM / UNNotification `userInfo` into an invite destination (or nil).
    static func destination(fromNotificationUserInfo userInfo: [AnyHashable: Any]) -> DeepLinkDestination? {
        if let deepLink = stringValue(userInfo["deepLink"]) ?? stringValue(userInfo["deep_link"]),
           let url = URL(string: deepLink),
           let destination = DeepLinkHandler.shared.handleURL(url) {
            return destination
        }

        let type = stringValue(userInfo["type"])
        let inviteId = stringValue(userInfo["inviteId"]) ?? stringValue(userInfo["invite_id"])
        let familyId = stringValue(userInfo["familyId"]) ?? stringValue(userInfo["family_id"])

        switch type {
        case "friend_invite":
            guard let inviteId else { return nil }
            AnalyticsService.shared.log(.deepLinkOpened(type: "friend", params: ["inviteId": inviteId, "source": "notification"]))
            return .friendInvite(inviteId: inviteId)
        case "family_invite":
            guard let inviteId,
                  let familyId else {
                return nil
            }
            AnalyticsService.shared.log(.deepLinkOpened(
                type: "family",
                params: ["inviteId": inviteId, "familyId": familyId, "source": "notification"]
            ))
            return .familyInvite(inviteId: inviteId, familyId: familyId)
        case "trip_invite":
            guard let inviteId else { return nil }
            AnalyticsService.shared.log(.deepLinkOpened(type: "trip", params: ["inviteId": inviteId, "source": "notification"]))
            return .tripInvite(inviteId: inviteId)
        case "family_join_request":
            guard let familyId else { return nil }
            AnalyticsService.shared.log(.deepLinkOpened(
                type: "family_pending",
                params: ["familyId": familyId, "source": "notification"]
            ))
            return .familyPendingApprovals(familyId: familyId)
        case "family_join_approved":
            guard let familyId else { return nil }
            AnalyticsService.shared.log(.deepLinkOpened(
                type: "family_home",
                params: ["familyId": familyId, "source": "notification"]
            ))
            return .familyHome(familyId: familyId)
        case "family_consent_confirmed":
            // The guardian's out-of-band confirmation landed; tapping opens the family
            // they just admitted the player into.
            guard let familyId else { return nil }
            AnalyticsService.shared.log(.deepLinkOpened(
                type: "family_home",
                params: ["familyId": familyId, "source": "notification"]
            ))
            return .familyHome(familyId: familyId)
        case "plate_found", "trip_ended":
            let tripSessionId = stringValue(userInfo["tripSessionId"]) ?? stringValue(userInfo["trip_session_id"])
            guard let tripSessionId, !tripSessionId.isEmpty else { return nil }
            AnalyticsService.shared.log(.deepLinkOpened(
                type: type ?? "trip_session",
                params: ["tripSessionId": tripSessionId, "source": "notification"]
            ))
            return .tripSession(tripSessionId: tripSessionId)
        default:
            return nil
        }
    }

    private static func stringValue(_ any: Any?) -> String? {
        if let string = any as? String, !string.isEmpty { return string }
        if let number = any as? NSNumber { return number.stringValue }
        return nil
    }
    
    /// Generate deep link URL for friend invite
    static func friendInviteURL(inviteId: String) -> URL {
        var components = URLComponents()
        components.scheme = "roadtrip-royale"
        components.path = "/invite/friend"
        components.queryItems = [URLQueryItem(name: "inviteId", value: inviteId)]
        return components.url!
    }
    
    /// Generate deep link URL for family invite
    static func familyInviteURL(inviteId: String, familyId: String) -> URL {
        var components = URLComponents()
        components.scheme = "roadtrip-royale"
        components.path = "/invite/family"
        components.queryItems = [
            URLQueryItem(name: "inviteId", value: inviteId),
            URLQueryItem(name: "familyId", value: familyId)
        ]
        return components.url!
    }

    /// Generate deep link URL for trip invite
    static func tripInviteURL(inviteId: String) -> URL {
        var components = URLComponents()
        components.scheme = "roadtrip-royale"
        components.path = "/invite/trip"
        components.queryItems = [URLQueryItem(name: "inviteId", value: inviteId)]
        return components.url!
    }

    /// Pending join approvals for a family (creator/captain).
    static func familyPendingApprovalsURL(familyId: String) -> URL {
        var components = URLComponents()
        components.scheme = "roadtrip-royale"
        components.path = "/family/\(familyId)/pending"
        return components.url!
    }

    /// Family home / dashboard deep link.
    static func familyHomeURL(familyId: String) -> URL {
        var components = URLComponents()
        components.scheme = "roadtrip-royale"
        components.path = "/family/\(familyId)"
        return components.url!
    }

    /// Open a trip session (plate found / trip ended).
    static func tripSessionURL(tripSessionId: String) -> URL {
        var components = URLComponents()
        components.scheme = "roadtrip-royale"
        components.path = "/trip/\(tripSessionId)"
        return components.url!
    }
}
