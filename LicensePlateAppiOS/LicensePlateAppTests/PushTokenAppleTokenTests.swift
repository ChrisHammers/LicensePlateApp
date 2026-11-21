//
//  PushTokenAppleTokenTests.swift
//  LicensePlateAppTests
//
//  SRS v3 §3.1.1 item 39 (D39 = fix before release). Behaviour, on an isolated
//  `FirebaseMessagingService` built with the test-only initializer: no Firebase, no APNs,
//  no UIApplication, no Firestore.
//
//  T1  no Apple token yet → no token request, no failure recorded, quiet wait.
//  T2  Apple's token arrives → exactly one request, its token stored; none when ineligible/held.
//  T3  a real FCM failure with Apple's token present is still recorded.
//  T4  register again after the prompt / on foreground only when messaging is on for the session.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
final class AppleTokenWorld {
    var eligible = true
    var appleToken: Data?
    var requests = 0
    var tokenToHand: String? = "fcm-token-1"
    var requestError: Error?
    var stored: [String] = []
    var failures: [String] = []
    var registrations = 0
    var deliveryAllowed = true

    func makeService(eligibility: (() -> Bool)? = nil) -> FirebaseMessagingService {
        FirebaseMessagingService(
            tokenRegistrationEligibility: eligibility ?? { self.eligible },
            requestToken: {
                self.requests += 1
                if let error = self.requestError { throw error }
                return self.tokenToHand
            },
            isAppleTokenSet: { self.appleToken != nil },
            setAppleToken: { self.appleToken = $0 },
            registerWithApple: { self.registrations += 1 },
            notificationsAllowDelivery: { self.deliveryAllowed },
            storeToken: { self.stored.append($0) },
            recordFailure: { _, context in self.failures.append(context) }
        )
    }
}

private struct FCMBoom: Error {}

// MARK: - T1 / T3: the refresh waits for Apple's token, and still records real failures

@MainActor
struct PushTokenAppleTokenWaitTests {

    @Test func withoutApplesTokenNothingIsRequestedAndNothingIsRecorded() async {
        let world = AppleTokenWorld()
        world.appleToken = nil
        let service = world.makeService()

        await service.refreshAndPersistTokenIfPossible()

        #expect(world.requests == 0, "a token was requested before Apple's token could exist")
        #expect(world.failures.isEmpty, "the expected wait was recorded as a failure")
        #expect(world.stored.isEmpty)
    }

    @Test func aRealFailureWithApplesTokenPresentIsStillRecorded() async {
        let world = AppleTokenWorld()
        world.appleToken = Data([1, 2, 3])
        world.requestError = FCMBoom()
        let service = world.makeService()

        await service.refreshAndPersistTokenIfPossible()

        #expect(world.requests == 1)
        #expect(world.failures == ["fcm_token_refresh"])
        #expect(world.stored.isEmpty)
    }

    @Test func withApplesTokenPresentTheTokenIsStored() async {
        let world = AppleTokenWorld()
        world.appleToken = Data([1])
        let service = world.makeService()

        await service.refreshAndPersistTokenIfPossible()

        #expect(world.requests == 1)
        #expect(world.stored == ["fcm-token-1"])
        #expect(world.failures.isEmpty)
    }
}

// MARK: - T2: Apple's token arriving asks once, behind the same guard

@MainActor
struct PushTokenAppleTokenArrivalTests {

    @Test func arrivalForAnEligibleSessionRequestsOnceAndStoresTheToken() async {
        let world = AppleTokenWorld()
        let service = world.makeService()

        await service.refreshAndPersistTokenIfPossible()          // launch: too early, waits
        #expect(world.requests == 0)

        await service.didRegisterForRemoteNotifications(deviceToken: Data([9, 9]))

        #expect(world.appleToken == Data([9, 9]))
        #expect(world.requests == 1)
        #expect(world.stored == ["fcm-token-1"])
        #expect(world.failures.isEmpty)
        #expect(world.registrations == 0, "a token refresh must not register with Apple again")
    }

    @Test func arrivalForAnIneligibleSessionRequestsNothing() async {
        let world = AppleTokenWorld()
        world.eligible = false
        let service = world.makeService()

        await service.didRegisterForRemoteNotifications(deviceToken: Data([1]))

        #expect(world.appleToken == Data([1]), "Apple's token is still handed to FCM")
        #expect(world.requests == 0)
        #expect(world.stored.isEmpty)
    }

    /// Item 38: Apple's token landing during a session-end hold asks for nothing.
    @Test func arrivalDuringASessionEndHoldRequestsNothing() async {
        let startupWorld = DeferredSDKStartupServiceTests.World()
        startupWorld.hasAPIKey = false
        let startup = startupWorld.makeService()
        startup.installAtLaunch(isFirebaseConfigured: true)
        startupWorld.ageResolved = true
        startupWorld.authUserId = "u1"
        startup.apply(posture: .confirmedNonChild)

        let world = AppleTokenWorld()
        let service = world.makeService(eligibility: {
            PushTokenEligibilityPolicy.allowsTokenRegistration(
                startsMessaging: startup.isMessagingEnabled,
                isUnconsentedChild: false
            )
        })

        startup.holdMessagingForSessionEnd()
        await service.didRegisterForRemoteNotifications(deviceToken: Data([1]))
        #expect(world.requests == 0, "a token was requested during the session-end hold")

        // The next session's posture re-opens it; a refresh now goes through.
        startupWorld.authUserId = "u2"
        startup.apply(posture: .confirmedNonChild)
        await service.refreshAndPersistTokenIfPossible()
        #expect(world.requests == 1)
        #expect(world.stored == ["fcm-token-1"])
    }
}

// MARK: - T4: registering again after the prompt and on foreground

@MainActor
struct PushRegistrationAgainTests {

    @Test func afterThePromptIsAllowedItRegistersAgain() async {
        let world = AppleTokenWorld()
        let service = world.makeService()

        let registered = await service.registerAgainIfNotificationsAllowed(after: .notificationPromptAnswered)

        #expect(registered)
        #expect(world.registrations == 1)
        #expect(world.requests == 0, "registering asks for no token; Apple's answer does")
    }

    @Test func afterThePromptIsDeniedNothingRegisters() async {
        let world = AppleTokenWorld()
        world.deliveryAllowed = false
        let service = world.makeService()

        #expect(!(await service.registerAgainIfNotificationsAllowed(after: .notificationPromptAnswered)))
        #expect(world.registrations == 0)
    }

    /// FR-46 / FR-73: an unconsented child, or an age-unresolved session, never registers.
    @Test func aSessionWithoutMessagingNeverRegisters() async {
        let world = AppleTokenWorld()
        world.eligible = false
        let service = world.makeService()

        #expect(!(await service.registerAgainIfNotificationsAllowed(after: .notificationPromptAnswered)))
        #expect(!(await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground)))
        #expect(world.registrations == 0)
    }

    @Test func anUnconsentedChildNeverRegisters() async {
        let world = AppleTokenWorld()
        let service = world.makeService(eligibility: {
            PushTokenEligibilityPolicy.allowsTokenRegistration(startsMessaging: true, isUnconsentedChild: true)
        })

        #expect(!(await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground)))
        #expect(!(await service.registerAgainIfNotificationsAllowed(after: .notificationPromptAnswered)))
        #expect(world.registrations == 0)
    }

    @Test func duringASessionEndHoldNothingRegisters() async {
        let startupWorld = DeferredSDKStartupServiceTests.World()
        startupWorld.hasAPIKey = false
        let startup = startupWorld.makeService()
        startup.installAtLaunch(isFirebaseConfigured: true)
        startupWorld.ageResolved = true
        startupWorld.authUserId = "u1"
        startup.apply(posture: .confirmedNonChild)

        let world = AppleTokenWorld()
        let service = world.makeService(eligibility: {
            PushTokenEligibilityPolicy.allowsTokenRegistration(
                startsMessaging: startup.isMessagingEnabled,
                isUnconsentedChild: false
            )
        })
        startup.holdMessagingForSessionEnd()

        #expect(!(await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground)))
        #expect(world.registrations == 0)
    }

    /// The user turns notifications on in iOS Settings and comes back: one registration. A
    /// plain foreground with nothing changed registers nothing more.
    @Test func foregroundRegistersOnlyWhenNotificationsBecameAllowed() async {
        let world = AppleTokenWorld()
        world.deliveryAllowed = false
        let service = world.makeService()

        #expect(!(await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground)))
        #expect(world.registrations == 0)

        world.deliveryAllowed = true                       // turned on in iOS Settings
        #expect(await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground))
        #expect(world.registrations == 1)
        world.appleToken = Data([1])                       // Apple answered that registration

        #expect(!(await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground)))
        #expect(world.registrations == 1, "an unchanged foreground registered again")

        world.deliveryAllowed = false                      // off, then on again
        _ = await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground)
        world.deliveryAllowed = true
        #expect(await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground))
        #expect(world.registrations == 2)
    }

    /// Allowed at launch, but Apple delivered no token in this run (registration failed, or
    /// offline): a foreground return registers again rather than waiting for the next launch.
    @Test func allowedBeforeAndNowWithoutApplesTokenRegistersAgain() async {
        let world = AppleTokenWorld()
        world.appleToken = nil
        let service = world.makeService()

        _ = await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground)
        let before = world.registrations

        #expect(await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground))
        #expect(world.registrations == before + 1)
        #expect(world.requests == 0, "registering asks for no token; Apple's answer does")
    }

    /// Allowed before and now, Apple's token set: a foreground return does nothing.
    @Test func allowedBeforeAndNowWithApplesTokenDoesNotRegister() async {
        let world = AppleTokenWorld()
        world.appleToken = nil
        let service = world.makeService()

        _ = await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground)
        world.appleToken = Data([4, 2])
        let before = world.registrations

        #expect(!(await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground)))
        #expect(!(await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground)))
        #expect(world.registrations == before)
        #expect(world.requests == 0)
    }

    /// The session becomes ineligible while the notification status is being read: nothing
    /// registers, with or without Apple's token.
    @Test func becomingIneligibleDuringTheStatusReadDoesNotRegister() async {
        let world = AppleTokenWorld()
        world.appleToken = nil
        let service = FirebaseMessagingService(
            tokenRegistrationEligibility: { world.eligible },
            requestToken: { world.requests += 1; return "t" },
            isAppleTokenSet: { world.appleToken != nil },
            setAppleToken: { world.appleToken = $0 },
            registerWithApple: { world.registrations += 1 },
            notificationsAllowDelivery: {
                world.eligible = false                     // the session ends mid-read
                return true
            }
        )

        #expect(!(await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground)))
        #expect(!(await service.registerAgainIfNotificationsAllowed(after: .notificationPromptAnswered)))
        #expect(world.registrations == 0)
        #expect(world.requests == 0)
    }

    /// The whole first-session path: the prompt is allowed, the service registers again,
    /// Apple's token arrives, and the token is asked for and stored once.
    @Test func promptThenAppleTokenStoresTheTokenOnce() async {
        let world = AppleTokenWorld()
        let service = world.makeService()

        await service.refreshAndPersistTokenIfPossible()          // account bring-up: waits
        _ = await service.registerAgainIfNotificationsAllowed(after: .notificationPromptAnswered)
        await service.didRegisterForRemoteNotifications(deviceToken: Data([7]))

        #expect(world.registrations == 1)
        #expect(world.requests == 1)
        #expect(world.stored == ["fcm-token-1"])
        #expect(world.failures.isEmpty)
    }
}
