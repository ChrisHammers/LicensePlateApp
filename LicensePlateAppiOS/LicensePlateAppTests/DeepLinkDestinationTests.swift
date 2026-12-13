//
//  DeepLinkDestinationTests.swift
//  LicensePlateAppTests
//

import XCTest
@testable import LicensePlateApp

@MainActor
final class DeepLinkDestinationTests: XCTestCase {

    func testIdentifiableIdsAreStable() {
        let a = DeepLinkDestination.friendInvite(inviteId: "abc")
        let b = DeepLinkDestination.familyInvite(inviteId: "x", familyId: "y")
        let c = DeepLinkDestination.familyPendingApprovals(familyId: "fam-1")
        let d = DeepLinkDestination.familyHome(familyId: "fam-1")
        XCTAssertEqual(a.id, "friend-abc")
        XCTAssertEqual(b.id, "family-x-y")
        XCTAssertEqual(c.id, "family-pending-fam-1")
        XCTAssertEqual(d.id, "family-home-fam-1")
    }

    func testNotificationUserInfoPrefersDeepLink() {
        let userInfo: [AnyHashable: Any] = [
            "type": "friend_invite",
            "inviteId": "wrong-id",
            "deepLink": "roadtrip-royale://invite/friend?inviteId=from-link"
        ]
        let destination = DeepLinkHandler.destination(fromNotificationUserInfo: userInfo)
        XCTAssertEqual(destination, .friendInvite(inviteId: "from-link"))
    }

    func testNotificationUserInfoFriendInviteFallback() {
        let userInfo: [AnyHashable: Any] = [
            "type": "friend_invite",
            "inviteId": "friend-1"
        ]
        let destination = DeepLinkHandler.destination(fromNotificationUserInfo: userInfo)
        XCTAssertEqual(destination, .friendInvite(inviteId: "friend-1"))
    }

    func testNotificationUserInfoFamilyInviteFallback() {
        let userInfo: [AnyHashable: Any] = [
            "type": "family_invite",
            "inviteId": "inv-1",
            "familyId": "fam-1"
        ]
        let destination = DeepLinkHandler.destination(fromNotificationUserInfo: userInfo)
        XCTAssertEqual(destination, .familyInvite(inviteId: "inv-1", familyId: "fam-1"))
    }

    func testNotificationUserInfoTripInviteFallback() {
        let userInfo: [AnyHashable: Any] = [
            "type": "trip_invite",
            "inviteId": "trip-inv-1"
        ]
        let destination = DeepLinkHandler.destination(fromNotificationUserInfo: userInfo)
        XCTAssertEqual(destination, .tripInvite(inviteId: "trip-inv-1"))
    }

    func testNotificationUserInfoFamilyJoinRequestFallback() {
        let userInfo: [AnyHashable: Any] = [
            "type": "family_join_request",
            "familyId": "fam-9"
        ]
        let destination = DeepLinkHandler.destination(fromNotificationUserInfo: userInfo)
        XCTAssertEqual(destination, .familyPendingApprovals(familyId: "fam-9"))
    }

    func testNotificationUserInfoFamilyJoinApprovedFallback() {
        let userInfo: [AnyHashable: Any] = [
            "type": "family_join_approved",
            "familyId": "fam-9"
        ]
        let destination = DeepLinkHandler.destination(fromNotificationUserInfo: userInfo)
        XCTAssertEqual(destination, .familyHome(familyId: "fam-9"))
    }

    func testNotificationUserInfoPlateFoundOpensTripSession() {
        let userInfo: [AnyHashable: Any] = [
            "type": "plate_found",
            "tripSessionId": "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"
        ]
        let destination = DeepLinkHandler.destination(fromNotificationUserInfo: userInfo)
        XCTAssertEqual(
            destination,
            .tripSession(tripSessionId: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")
        )
    }

    func testHandleURLTripSession() {
        let dest = DeepLinkHandler.shared.handleURL(
            URL(string: "roadtrip-royale://trip/AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!
        )
        XCTAssertEqual(
            dest,
            .tripSession(tripSessionId: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")
        )
    }

    func testHandleURLFamilyPendingAndHome() {
        let pending = DeepLinkHandler.shared.handleURL(
            URL(string: "roadtrip-royale://family/fam-1/pending")!
        )
        XCTAssertEqual(pending, .familyPendingApprovals(familyId: "fam-1"))

        let home = DeepLinkHandler.shared.handleURL(
            URL(string: "roadtrip-royale://family/fam-1")!
        )
        XCTAssertEqual(home, .familyHome(familyId: "fam-1"))
    }

    // MARK: - Start trip (L73)

    private func startTripSource(_ string: String) -> StartTripLinkSource? {
        DeepLinkHandler.startTripLinkSource(for: URL(string: string)!)
    }

    func testStartTripIdIsStableAndUnique() {
        XCTAssertEqual(DeepLinkDestination.startTrip.id, "start-trip")
        let others: [DeepLinkDestination] = [
            .friendInvite(inviteId: "start-trip"),
            .familyInvite(inviteId: "start", familyId: "trip"),
            .tripInvite(inviteId: "start-trip"),
            .familyPendingApprovals(familyId: "start-trip"),
            .familyHome(familyId: "start-trip"),
            .tripSession(tripSessionId: "start-trip")
        ]
        for other in others {
            XCTAssertNotEqual(other.id, DeepLinkDestination.startTrip.id, "\(other)")
        }
    }

    func testStartTripIsNotARootSheet() {
        XCTAssertFalse(DeepLinkDestination.startTrip.presentsAsRootSheet)
        XCTAssertFalse(DeepLinkDestination.tripSession(tripSessionId: "x").presentsAsRootSheet)
        XCTAssertTrue(DeepLinkDestination.friendInvite(inviteId: "x").presentsAsRootSheet)
        XCTAssertTrue(DeepLinkDestination.familyInvite(inviteId: "x", familyId: "y").presentsAsRootSheet)
        XCTAssertTrue(DeepLinkDestination.tripInvite(inviteId: "x").presentsAsRootSheet)
        XCTAssertTrue(DeepLinkDestination.familyPendingApprovals(familyId: "x").presentsAsRootSheet)
        XCTAssertTrue(DeepLinkDestination.familyHome(familyId: "x").presentsAsRootSheet)
    }

    func testStartTripAcceptsAppLinkForms() {
        XCTAssertEqual(startTripSource("roadtrip-royale://start-trip"), .appLink)
        XCTAssertEqual(startTripSource("roadtrip-royale://start-trip/"), .appLink)
        XCTAssertEqual(startTripSource("roadtrip-royale:/start-trip"), .appLink)
        XCTAssertEqual(startTripSource("roadtrip-royale:/start-trip/"), .appLink)
        XCTAssertEqual(startTripSource("roadtrip-royale://start-trip?x=1#y"), .appLink)
    }

    func testStartTripAcceptsWebLinkForms() {
        for path in ["/start-trip", "/es-419/start-trip", "/fr-CA/start-trip"] {
            XCTAssertEqual(startTripSource("https://roadtriproyale.com\(path)"), .webLink, path)
            XCTAssertEqual(startTripSource("https://roadtriproyale.com\(path)/"), .webLink, path)
            XCTAssertEqual(startTripSource("https://roadtriproyale.com\(path)?utm=mail#top"), .webLink, path)
            XCTAssertEqual(startTripSource("https://RoadTripRoyale.COM\(path)"), .webLink, path)
        }
    }

    func testStartTripRejectsOtherLinks() {
        let rejected = [
            "http://roadtriproyale.com/start-trip",
            "https://www.roadtriproyale.com/start-trip",
            "https://roadtriproyale.com.example.org/start-trip",
            "https://example.org/start-trip",
            "https://evilroadtriproyale.com/start-trip",
            "https://roadtriproyale.com:8443/start-trip",
            "https://user@roadtriproyale.com/start-trip",
            "https://roadtriproyale.com/",
            "https://roadtriproyale.com",
            "https://roadtriproyale.com/start-trip/extra",
            "https://roadtriproyale.com/start-trip//",
            "https://roadtriproyale.com/de/start-trip",
            "https://roadtriproyale.com/fr-ca/start-trip",
            "https://roadtriproyale.com/es-419/fr-CA/start-trip",
            "https://roadtriproyale.com/start-trips",
            "https://roadtriproyale.com/es-419",
            "roadtrip-royale://start-trip/extra",
            "roadtrip-royale://trip/new",
            "roadtrip-royale://start",
            "otherapp://start-trip",
            "mailto:start-trip@roadtriproyale.com"
        ]
        for string in rejected {
            XCTAssertNil(startTripSource(string), string)
        }
    }

    func testHandleURLMapsStartTripLinksAndIgnoresRepeatDelivery() {
        let handler = DeepLinkHandler.shared
        handler.resetStartTripDeliveryHistory()
        defer { handler.resetStartTripDeliveryHistory() }

        XCTAssertEqual(handler.handleURL(URL(string: "roadtrip-royale://start-trip")!), .startTrip)
        // The same tap delivered again (onOpenURL + onContinueUserActivity) is ignored.
        XCTAssertNil(handler.handleURL(URL(string: "https://roadtriproyale.com/start-trip")!))

        handler.resetStartTripDeliveryHistory()
        XCTAssertEqual(handler.handleURL(URL(string: "https://roadtriproyale.com/fr-CA/start-trip")!), .startTrip)
        handler.resetStartTripDeliveryHistory()
        XCTAssertNil(handler.handleURL(URL(string: "https://www.roadtriproyale.com/start-trip")!))
    }

    // Owner 2026-12-13: "if a trip is ACTIVE, I want to open the active trip, not start
    // one they aren't allowed to open."

    func testStartTripTargetWithNoActiveTripIsCreateTrip() {
        XCTAssertEqual(
            DeepLinkHandler.startTripTarget(activeSessionIdsNewestFirst: [], shownSessionIds: []),
            .createTrip
        )
        // A trip screen that is not an active trip changes nothing.
        XCTAssertEqual(
            DeepLinkHandler.startTripTarget(activeSessionIdsNewestFirst: [], shownSessionIds: [UUID()]),
            .createTrip
        )
    }

    func testStartTripTargetOpensTheMostRecentlyStartedActiveTrip() {
        let newest = UUID()
        let older = UUID()
        XCTAssertEqual(
            DeepLinkHandler.startTripTarget(activeSessionIdsNewestFirst: [newest, older], shownSessionIds: []),
            .openTrip(newest)
        )
        // Another (not active) trip on screen: the active trip is still opened.
        XCTAssertEqual(
            DeepLinkHandler.startTripTarget(activeSessionIdsNewestFirst: [newest], shownSessionIds: [UUID()]),
            .openTrip(newest)
        )
    }

    func testStartTripTargetStaysWhenAnActiveTripIsAlreadyOnScreen() {
        let newest = UUID()
        let older = UUID()
        XCTAssertEqual(
            DeepLinkHandler.startTripTarget(activeSessionIdsNewestFirst: [newest], shownSessionIds: [newest]),
            .stayInTrip
        )
        // Any active trip on screen counts, not only the newest.
        XCTAssertEqual(
            DeepLinkHandler.startTripTarget(activeSessionIdsNewestFirst: [newest, older], shownSessionIds: [older]),
            .stayInTrip
        )
    }

    func testMainCoordinatorShownSessionIdsCoverTripAndGameScreens() {
        let coordinator = MainCoordinator()
        XCTAssertEqual(coordinator.shownSessionIds, [])
        let trip = UUID()
        let gameTrip = UUID()
        coordinator.path = [.session(trip), .game(sessionId: gameTrip, gameId: UUID())]
        XCTAssertEqual(coordinator.shownSessionIds, [trip, gameTrip])
    }

    func testStartTripDuplicateWindow() {
        let first = Date(timeIntervalSince1970: 1_000)
        XCTAssertFalse(DeepLinkHandler.isDuplicateStartTripDelivery(at: first, lastDeliveredAt: nil))
        XCTAssertTrue(DeepLinkHandler.isDuplicateStartTripDelivery(at: first, lastDeliveredAt: first))
        XCTAssertTrue(DeepLinkHandler.isDuplicateStartTripDelivery(
            at: first.addingTimeInterval(DeepLinkHandler.startTripDuplicateWindow - 0.01),
            lastDeliveredAt: first
        ))
        XCTAssertFalse(DeepLinkHandler.isDuplicateStartTripDelivery(
            at: first.addingTimeInterval(DeepLinkHandler.startTripDuplicateWindow),
            lastDeliveredAt: first
        ))
        // A clock that moved backwards never suppresses a link.
        XCTAssertFalse(DeepLinkHandler.isDuplicateStartTripDelivery(
            at: first.addingTimeInterval(-5),
            lastDeliveredAt: first
        ))
    }

    func testPendingStartTripDroppedOnlyDuringQuickStartAndOnboarding() {
        XCTAssertTrue(DeepLinkHandler.dropsPendingStartTrip(on: .quickStart))
        XCTAssertTrue(DeepLinkHandler.dropsPendingStartTrip(on: .legacyOnboarding))
        XCTAssertFalse(DeepLinkHandler.dropsPendingStartTrip(on: .splash))
        XCTAssertFalse(DeepLinkHandler.dropsPendingStartTrip(on: .forceUpdate))
        XCTAssertFalse(DeepLinkHandler.dropsPendingStartTrip(on: .main))
    }

    func testDropPendingStartTripLeavesOtherDestinations() {
        let handler = DeepLinkHandler.shared
        defer { handler.clearDestination() }

        handler.destination = .startTrip
        handler.dropPendingStartTripIfNeeded(rootView: .main)
        XCTAssertEqual(handler.destination, .startTrip)
        handler.dropPendingStartTripIfNeeded(rootView: .quickStart)
        XCTAssertNil(handler.destination)

        handler.destination = .familyHome(familyId: "fam-1")
        handler.dropPendingStartTripIfNeeded(rootView: .legacyOnboarding)
        XCTAssertEqual(handler.destination, .familyHome(familyId: "fam-1"))
    }

    func testExistingRoutesUnchangedByStartTrip() {
        let handler = DeepLinkHandler.shared
        XCTAssertEqual(
            handler.handleURL(URL(string: "roadtrip-royale://invite/friend?inviteId=a")!),
            .friendInvite(inviteId: "a")
        )
        XCTAssertEqual(
            handler.handleURL(URL(string: "roadtrip-royale:/invite/family?inviteId=a&familyId=b")!),
            .familyInvite(inviteId: "a", familyId: "b")
        )
        XCTAssertEqual(
            handler.handleURL(URL(string: "roadtrip-royale://invite/trip?inviteId=t")!),
            .tripInvite(inviteId: "t")
        )
        // `trip/new` keeps its existing meaning: a trip-session route with id "new".
        XCTAssertEqual(
            handler.handleURL(URL(string: "roadtrip-royale://trip/new")!),
            .tripSession(tripSessionId: "new")
        )
        XCTAssertNil(handler.handleURL(URL(string: "https://roadtriproyale.com/trip/abc")!))
        XCTAssertNil(handler.handleURL(URL(string: "https://roadtriproyale.com/family/fam-1")!))
    }

    func testNotificationUserInfoIgnoresUnknownType() {
        let userInfo: [AnyHashable: Any] = [
            "type": "milestone",
            "inviteId": "x"
        ]
        XCTAssertNil(DeepLinkHandler.destination(fromNotificationUserInfo: userInfo))
    }
}
