//
//  PushRegistrationPinTests.swift
//  LicensePlateAppTests
//
//  SRS v3 §3.1.1 item 39 (D39 = fix before release), T5: SOURCE PINS for the parts that
//  cannot run in a unit test — `configure(application:)` needs a live UIApplication and
//  Messaging, the views' prompt handlers need the system alert, and the foreground hook needs
//  a scene. Behaviour is covered by `PushTokenAppleTokenTests.swift`. Read via #filePath, like
//  `SessionEndPathPinTests`.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct PushRegistrationPinTests {

    private static func source(_ relativePath: String) throws -> String {
        try String(
            contentsOf: EgressTripwireTests.appDir.appendingPathComponent(relativePath),
            encoding: .utf8
        )
    }

    private static let messagingService = "Services/FirebaseMessagingService.swift"
    private static let foregroundCall = "registerAgainIfNotificationsAllowed(after: .returnedToForeground)"
    private static let promptCall = "registerAgainIfNotificationsAllowed(after: .notificationPromptAnswered)"

    /// R2: the start of messaging registers with Apple and asks FCM for nothing — a token
    /// request there cannot succeed before Apple's token arrives.
    /// Item 42 (deliberate change): `configure` hands the registration to
    /// `startMessagingForResolvedSession`, which registers (through the `registerWithApple`
    /// seam, whose live value is `registerForRemoteNotifications()`) only after the
    /// notification answer allows it. Behaviour: `PushTokenNotificationsOffTests`.
    @Test func configureRegistersWithAppleAndAsksForNoToken() throws {
        let source = try Self.source(Self.messagingService)
        let body = try #require(SessionEndPathPinTests.functionBody(named: "configure", in: source))
        #expect(body.contains("startMessagingForResolvedSession()"))
        #expect(!body.contains("registerForRemoteNotifications()"), "configure registers before the notification answer")
        #expect(!body.contains("Messaging.messaging().token"), "configure still asks FCM for a token")
        #expect(!body.contains("notificationDeliveryFailed"), "configure still records the expected failure")
        let start = try #require(SessionEndPathPinTests.functionBody(
            named: "startMessagingForResolvedSession", in: source
        ))
        let read = try #require(start.range(of: "notificationsAllowDelivery()"))
        let register = try #require(start.range(of: "registerWithApple()"))
        #expect(read.lowerBound < register.lowerBound, "registers with Apple before the notification answer")
        #expect(!start.contains("Messaging.messaging().token"))
        #expect(!start.contains("requestToken()"))
        #expect(source.contains("UIApplication.shared.registerForRemoteNotifications()"))
    }

    /// R1: Apple's token arriving goes through the one guarded refresh.
    @Test func appleTokenArrivalAsksThroughTheGuardedRefresh() throws {
        let source = try Self.source(Self.messagingService)
        let body = try #require(SessionEndPathPinTests.functionBody(
            named: "didRegisterForRemoteNotifications", in: source
        ))
        #expect(body.contains("refreshAndPersistTokenIfPossible()"))
        let appDelegate = try Self.source("App Shell/LicensePlateAppApp.swift")
        #expect(appDelegate.contains(
            "await FirebaseMessagingService.shared.didRegisterForRemoteNotifications(deviceToken: deviceToken)"
        ))
    }

    /// R3(i): both notification prompts call the one service method after the user answers,
    /// and the views hold no registration logic of their own.
    @Test func bothPromptsRegisterAgainThroughTheService() throws {
        for path in [
            "Views/Onboarding/OnboardingPermissionsView.swift",
            "Views/App Settings/PrivacyPermissionsView.swift",
        ] {
            let source = try Self.source(path)
            let body = try #require(
                SessionEndPathPinTests.functionBody(named: "handleNotificationTap", in: source),
                "\(path): missing handleNotificationTap"
            )
            let prompt = try #require(body.range(of: "requestAuthorization("), "\(path): no prompt")
            let call = try #require(body.range(of: Self.promptCall), "\(path): does not register again")
            #expect(prompt.lowerBound < call.lowerBound, "\(path): registers before the prompt is answered")
            #expect(!source.contains("registerForRemoteNotifications"), "\(path): a view registers itself")
        }
    }

    /// R3(ii): the foreground hook exists in exactly one place — RootView's scenePhase handler,
    /// after the `.active` guard.
    @Test func theForegroundHookExistsOnce() throws {
        let sources = try EgressTripwireTests.appSources()
        let hits = sources.filter { $0.value.contains(Self.foregroundCall) }
        #expect(hits.keys.sorted() == ["App Shell/RootView.swift"])
        let root = try #require(sources["App Shell/RootView.swift"])
        #expect(root.components(separatedBy: Self.foregroundCall).count == 2)
        let scene = try #require(root.range(of: ".onChange(of: scenePhase)"))
        let active = try #require(root.range(of: "guard newPhase == .active else { return }"))
        let call = try #require(root.range(of: Self.foregroundCall))
        #expect(scene.lowerBound < active.lowerBound && active.lowerBound < call.lowerBound)
    }

    /// Registration with Apple happens only inside the messaging service (configure, and the
    /// guarded register-again path) — never from a view or another service.
    @Test func onlyTheMessagingServiceRegistersWithApple() throws {
        let sources = try EgressTripwireTests.appSources()
        let hits = sources.filter { $0.value.contains("registerForRemoteNotifications()") }
        #expect(hits.keys.sorted() == [Self.messagingService])
    }
}
