//
//  PushTokenNotificationsOffTests.swift
//  LicensePlateAppTests
//
//  SRS v3 §3.1.1 item 42 (D42 = (a), the code follows the notice): a push token exists only
//  while notifications are allowed on the device — one rule for every account. Behaviour on an
//  isolated `FirebaseMessagingService` built with the test-only initializer (no Firebase, no
//  APNs, no Firestore), plus the pure rule.
//
//  (i)   not allowed at messaging start → no Apple registration, no FCM ask, nothing stored.
//  (ii)  the SDK hands over a token while not allowed → not stored.
//  (iii) allowed → not allowed on a foreground return → released once, the stored record
//        deleted only when it is this device's.
//  (iv)  not allowed at launch with a record left by an earlier run → released.
//  (v)   allowed again → registered and a new token stored, also with a deletion in flight.
//  (vi)  allowed throughout → today's behaviour.
//

import Foundation
import Testing
@testable import LicensePlateApp

// MARK: - The rule

@MainActor
struct PushTokenNotificationPolicyTests {

    @Test func aTokenNeedsBothTheSessionAndTheNotificationPermission() {
        #expect(PushTokenNotificationPolicy.allowsToken(sessionMayHoldToken: true, notificationsAllowDelivery: true))
        #expect(!PushTokenNotificationPolicy.allowsToken(sessionMayHoldToken: true, notificationsAllowDelivery: false))
        #expect(!PushTokenNotificationPolicy.allowsToken(sessionMayHoldToken: false, notificationsAllowDelivery: true))
        #expect(!PushTokenNotificationPolicy.allowsToken(sessionMayHoldToken: false, notificationsAllowDelivery: false))
    }

    private func releases(
        allowed: Bool = false,
        session: Bool = true,
        uid: String? = "uid-a",
        inFlight: Bool = false
    ) -> Bool {
        PushTokenNotificationPolicy.mustReleaseBecauseNotificationsAreOff(
            notificationsAllowDelivery: allowed,
            sessionMayHoldToken: session,
            signedInUid: uid,
            isReleaseOrDeletionInFlight: inFlight
        )
    }

    @Test func notificationsOffReleasesForASignedInSession() {
        #expect(releases())
    }

    @Test func notificationsOnReleasesNothing() {
        #expect(!releases(allowed: true))
    }

    /// An ineligible session (unconsented child, age-unresolved, a session-end hold) is left
    /// to the R6 / FR-73 paths that already own it.
    @Test func anIneligibleSessionIsNotReleasedHere() {
        #expect(!releases(session: false))
    }

    @Test func noAccountMeansNothingToRelease() {
        #expect(!releases(uid: nil))
        #expect(!releases(uid: ""))
    }

    /// A release already running, or a deletion still in flight (including the one this rule
    /// started earlier in the run), is never disturbed or repeated.
    @Test func aReleaseOrDeletionInFlightIsNotRepeated() {
        #expect(!releases(inFlight: true))
    }

    @Test func autoInitStaysOffWhileNotificationsAreKnownToBeOff() {
        #expect(PushTokenNotificationPolicy.allowsAutoInit(requested: true, notificationsAllowDelivery: true))
        #expect(PushTokenNotificationPolicy.allowsAutoInit(requested: true, notificationsAllowDelivery: nil))
        #expect(!PushTokenNotificationPolicy.allowsAutoInit(requested: true, notificationsAllowDelivery: false))
        #expect(!PushTokenNotificationPolicy.allowsAutoInit(requested: false, notificationsAllowDelivery: true))
        #expect(!PushTokenNotificationPolicy.allowsAutoInit(requested: false, notificationsAllowDelivery: nil))
    }
}

// MARK: - Behaviour

@MainActor
final class NotificationsOffWorld {
    let apple = AppleTokenWorld()
    let recorder = PushTokenReleaseRecorder()
    var authUid: String? = "uid-a"
    var deviceToken: String? = "token-this-device"
    var storedToken: String? = "token-this-device"
    var deviceDeleteSeconds: Double = 0
    var storedReadSeconds: Double = 0
    /// Every read of the SDK's token. The live read (`Messaging.fcmToken`) makes the SDK fetch
    /// one when it holds none and Apple's token is set, so each read counts as network work.
    var deviceTokenReads = 0
    var timeout: TimeInterval = 5
    var autoInitWrites: [Bool] = []

    func makeService() -> FirebaseMessagingService {
        let service = FirebaseMessagingService(
            tokenRegistrationEligibility: { self.apple.eligible },
            requestToken: {
                self.apple.requests += 1
                return self.apple.tokenToHand
            },
            isAppleTokenSet: { self.apple.appleToken != nil },
            setAppleToken: { self.apple.appleToken = $0 },
            registerWithApple: { self.apple.registrations += 1 },
            notificationsAllowDelivery: { self.apple.deliveryAllowed },
            storeToken: { self.apple.stored.append($0) },
            recordFailure: { _, context in self.apple.failures.append(context) },
            setAutoInit: { self.autoInitWrites.append($0) }
        )
        service.setTokenReleaseOperations(PushTokenReleaseOperations(
            currentAuthUid: { self.authUid },
            currentDeviceToken: {
                self.deviceTokenReads += 1
                return self.deviceToken
            },
            readStoredToken: { uid, cacheOnly in
                self.recorder.storedReads.append((uid, cacheOnly))
                if self.storedReadSeconds > 0 {
                    try await Task.sleep(nanoseconds: UInt64(self.storedReadSeconds * 1_000_000_000))
                }
                return self.storedToken
            },
            enqueueStoredTokenDelete: { uid, acknowledged in
                self.recorder.storedDeletes.append(uid)
                acknowledged(nil)
            },
            deleteDeviceToken: {
                if self.deviceDeleteSeconds > 0 {
                    try await Task.sleep(nanoseconds: UInt64(self.deviceDeleteSeconds * 1_000_000_000))
                }
                self.recorder.deviceDeletes += 1
                self.deviceToken = nil                 // the SDK drops its cached token
            },
            recordFailure: { _, context in self.recorder.failures.append(context) },
            timeoutSeconds: timeout
        ))
        return service
    }
}

@MainActor
@Suite(.serialized)
struct PushTokenNotificationsOffTests {

    /// Polls (main actor) until `condition` holds or the deadline passes.
    private func eventually(seconds: Double = 3, _ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition() {
            if Date() > deadline { return false }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return true
    }

    // (i)
    @Test func notAllowedAtStartRegistersNothingAsksNothingStoresNothing() async {
        let world = NotificationsOffWorld()
        world.apple.deliveryAllowed = false
        world.apple.appleToken = nil
        world.deviceToken = nil                         // fresh install: nothing held
        let service = world.makeService()

        await service.startMessagingForResolvedSession()
        // Even if Apple's token arrived (a registration from before notifications went off),
        // it is not handed to FCM and nothing is asked for.
        await service.didRegisterForRemoteNotifications(deviceToken: Data([1]))
        await service.refreshAndPersistTokenIfPossible()

        #expect(world.apple.registrations == 0, "registered with Apple while notifications are off")
        #expect(world.apple.appleToken == nil, "Apple's token was handed to FCM while notifications are off")
        #expect(world.apple.requests == 0, "FCM was asked for a token while notifications are off")
        #expect(world.apple.stored.isEmpty)
    }

    // (ii)
    @Test func aTokenTheSDKHandsOverWhileNotAllowedIsNotStored() async {
        let world = NotificationsOffWorld()
        world.apple.deliveryAllowed = false
        let service = world.makeService()

        await service.persistTokenIfPossible("token-from-the-sdk")

        #expect(world.apple.stored.isEmpty, "a token was stored while notifications are off")
    }

    // (iii)
    @Test func turnedOffWhileAwayReleasesOnceAndDeletesThisDevicesRecord() async {
        let world = NotificationsOffWorld()
        world.apple.appleToken = Data([1])
        let service = world.makeService()
        await service.persistTokenIfPossible("token-this-device")   // the SDK handed it over

        _ = await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground)
        #expect(world.recorder.storedReads.isEmpty, "released while notifications are on")

        world.apple.deliveryAllowed = false              // turned off in iOS Settings
        #expect(!(await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground)))
        _ = await service.pendingDeviceTokenDeletion?.result

        #expect(world.recorder.storedDeletes == ["uid-a"])
        #expect(world.recorder.deviceDeletes == 1)
        #expect(world.deviceTokenReads == 1)

        // Later foregrounds while still off: no further network work — not even a read of the
        // SDK's token, which would make it fetch a new one (Apple's token is still set).
        world.deviceToken = "token-the-sdk-would-fetch"
        _ = await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground)
        _ = await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground)
        #expect(world.recorder.storedReads.count == 1, "the release was repeated")
        #expect(world.deviceTokenReads == 1, "the SDK's token was read again")
        #expect(world.recorder.deviceDeletes == 1)
        #expect(world.apple.requests == 0)
        #expect(world.apple.stored == ["token-this-device"])
    }

    @Test func turnedOffNeverDeletesAnotherDevicesRecord() async {
        let world = NotificationsOffWorld()
        world.storedToken = "token-other-device"
        world.apple.deliveryAllowed = false
        let service = world.makeService()

        _ = await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground)
        _ = await service.pendingDeviceTokenDeletion?.result

        #expect(world.recorder.storedReads.count == 1)
        #expect(world.recorder.storedDeletes.isEmpty, "another device's record was deleted")
        #expect(world.recorder.deviceDeletes == 1)
    }

    /// A session-end hold (or any ineligible session) is left to R6: nothing is released here.
    @Test func anIneligibleSessionIsNotReleasedOnForeground() async {
        let world = NotificationsOffWorld()
        world.apple.deliveryAllowed = false
        world.apple.eligible = false
        let service = world.makeService()

        _ = await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground)
        await service.startMessagingForResolvedSession()

        #expect(world.recorder.storedReads.isEmpty)
        #expect(world.recorder.deviceDeletes == 0)
    }

    // (iv)
    @Test func notAllowedAtLaunchReleasesARecordLeftByAnEarlierRun() async {
        let world = NotificationsOffWorld()
        world.apple.deliveryAllowed = false
        world.apple.appleToken = nil
        let service = world.makeService()

        await service.startMessagingForResolvedSession()
        _ = await service.pendingDeviceTokenDeletion?.result

        #expect(world.apple.registrations == 0)
        #expect(world.recorder.storedDeletes == ["uid-a"])
        #expect(world.recorder.deviceDeletes == 1)
        #expect(world.apple.requests == 0)

        // Later foregrounds while still off: the release is not run again (the tracked
        // deletion is the in-flight guard), so the SDK's token is not even read.
        _ = await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground)
        _ = await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground)
        #expect(world.deviceTokenReads == 1, "the release was repeated")
        #expect(world.recorder.storedReads.count == 1)
    }

    // (v)
    @Test func allowedAgainRegistersAndStoresANewToken() async {
        let world = NotificationsOffWorld()
        world.apple.deliveryAllowed = false
        world.apple.appleToken = nil
        let service = world.makeService()
        await service.startMessagingForResolvedSession()
        _ = await service.pendingDeviceTokenDeletion?.result

        world.apple.deliveryAllowed = true               // turned on in iOS Settings
        world.apple.tokenToHand = "token-new"
        #expect(await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground))
        #expect(world.apple.registrations == 1)
        await service.didRegisterForRemoteNotifications(deviceToken: Data([7]))

        #expect(world.apple.requests == 1)
        #expect(world.apple.stored == ["token-new"])
    }

    @Test func allowedAgainStoresANewTokenEvenWhileTheDeletionIsStillInFlight() async {
        let world = NotificationsOffWorld()
        world.apple.appleToken = Data([1])
        world.deviceDeleteSeconds = 0.6
        world.timeout = 0.1
        let service = world.makeService()
        await service.persistTokenIfPossible("token-this-device")   // the SDK handed it over

        world.apple.deliveryAllowed = false
        _ = await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground)
        #expect(world.recorder.deviceDeletes == 0, "the deletion should still be in flight")

        world.apple.deliveryAllowed = true
        world.apple.tokenToHand = "token-new"
        #expect(await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground))
        await service.didRegisterForRemoteNotifications(deviceToken: Data([1]))

        #expect(await eventually { world.apple.stored == ["token-this-device", "token-new"] },
                "no new token was stored once the deletion finished")
        #expect(world.recorder.deviceDeletes == 1)
    }

    /// Allowed again while the release is still RUNNING (waiting on the network, or suspended
    /// in the background): the request deferred then is asked again once the deletion settles.
    @Test func allowedAgainWhileTheReleaseIsStillRunningStoresANewToken() async {
        let world = NotificationsOffWorld()
        world.apple.appleToken = Data([1])
        world.storedReadSeconds = 0.5
        let service = world.makeService()
        await service.persistTokenIfPossible("token-this-device")

        world.apple.deliveryAllowed = false
        let release = Task { await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground) }
        #expect(await eventually { world.recorder.storedReads.count == 1 }, "the release did not start")

        world.apple.deliveryAllowed = true               // back on before the release finished
        world.apple.tokenToHand = "token-new"
        #expect(await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground))
        await service.didRegisterForRemoteNotifications(deviceToken: Data([1]))
        _ = await release.value

        #expect(await eventually { world.apple.stored == ["token-this-device", "token-new"] },
                "no new token was stored in the session after the release finished")
        #expect(world.recorder.storedDeletes == ["uid-a"])
        #expect(world.recorder.deviceDeletes == 1)
    }

    /// The release never creates a token to release it: with Apple's token set and no FCM
    /// token handed over in this run (a fetch failed), reading the SDK's token would make it
    /// fetch one, so the SDK's token is not read.
    @Test func theReleaseDoesNotReadTheSDKTokenWhenThatWouldCreateOne() async {
        let world = NotificationsOffWorld()
        world.apple.appleToken = Data([1])
        let service = world.makeService()

        world.apple.deliveryAllowed = false
        _ = await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground)
        _ = await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground)

        #expect(world.deviceTokenReads == 0, "the SDK's token was read with Apple's token set")
        #expect(world.recorder.storedReads.isEmpty)
        #expect(world.apple.requests == 0)
        #expect(world.apple.stored.isEmpty)
    }

    /// The refresh every other caller uses (RootView, sign-in, the item 38 re-open) asks FCM
    /// for nothing while notifications are off, even with Apple's token set.
    @Test func refreshWithAppleTokenSetAsksNothingWhileNotAllowed() async {
        let world = NotificationsOffWorld()
        world.apple.appleToken = Data([1])
        world.apple.deliveryAllowed = false
        let service = world.makeService()

        await service.refreshAndPersistTokenIfPossible()

        #expect(world.apple.requests == 0, "FCM was asked for a token while notifications are off")
        #expect(world.apple.stored.isEmpty)
        #expect(world.apple.registrations == 0)
    }

    /// Started with notifications off (no Apple registration), then allowed while a
    /// session-end hold stopped the foreground entry point, then a sign-in re-opens messaging
    /// (auto-init back on, then the refresh): Apple is registered and the token stored in
    /// that session, and auto-init follows the session again.
    @Test func reopenAfterAStartWithNotificationsOffRegistersAndStores() async {
        let world = NotificationsOffWorld()
        world.apple.deliveryAllowed = false
        world.apple.appleToken = nil
        world.deviceToken = nil
        let service = world.makeService()
        service.setAutoInitEnabled(true)
        await service.startMessagingForResolvedSession()
        #expect(world.apple.registrations == 0)

        world.apple.eligible = false                     // sign-out: messaging held
        world.apple.deliveryAllowed = true               // turned on in iOS Settings
        #expect(!(await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground)))

        world.apple.eligible = true                      // sign-in: the posture re-opens it
        service.setAutoInitEnabled(true)
        await service.refreshAndPersistTokenIfPossible()
        #expect(world.apple.registrations == 1, "nothing registered with Apple in this session")
        #expect(world.autoInitWrites.last == true, "auto-init stayed off with notifications on")

        await service.didRegisterForRemoteNotifications(deviceToken: Data([9]))
        #expect(world.apple.requests == 1)
        #expect(world.apple.stored == ["fcm-token-1"])
    }

    // (vi)
    @Test func allowedThroughoutIsTodaysBehaviour() async {
        let world = NotificationsOffWorld()
        world.apple.appleToken = nil
        let service = world.makeService()

        await service.startMessagingForResolvedSession()
        #expect(world.apple.registrations == 1)
        await service.didRegisterForRemoteNotifications(deviceToken: Data([3]))
        #expect(world.apple.requests == 1)
        #expect(world.apple.stored == ["fcm-token-1"])

        await service.persistTokenIfPossible("fcm-token-rotated")
        #expect(world.apple.stored == ["fcm-token-1", "fcm-token-rotated"])

        #expect(!(await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground)))
        #expect(world.apple.registrations == 1)
        #expect(world.recorder.storedReads.isEmpty, "a release ran while notifications are on")
        #expect(world.recorder.deviceDeletes == 0)
    }

    /// The SDK cannot mint by itself while notifications are off: auto-init follows the
    /// session's request only while notifications are not known to be off.
    @Test func autoInitIsHeldOffWhileNotificationsAreOff() async {
        let world = NotificationsOffWorld()
        world.deviceToken = nil
        let service = world.makeService()

        service.setAutoInitEnabled(true)
        #expect(world.autoInitWrites.last == true)

        world.apple.deliveryAllowed = false
        await service.startMessagingForResolvedSession()
        #expect(world.autoInitWrites.last == false, "auto-init stayed on while notifications are off")

        service.setAutoInitEnabled(true)                 // a posture re-open while still off
        #expect(world.autoInitWrites.last == false)

        world.apple.deliveryAllowed = true
        _ = await service.registerAgainIfNotificationsAllowed(after: .returnedToForeground)
        #expect(world.autoInitWrites.last == true)

        service.setAutoInitEnabled(false)                // a session-end hold still closes it
        #expect(world.autoInitWrites.last == false)
    }
}
