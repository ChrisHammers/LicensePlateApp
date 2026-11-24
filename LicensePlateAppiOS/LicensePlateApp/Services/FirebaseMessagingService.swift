//
//  FirebaseMessagingService.swift
//  LicensePlateApp
//
//  Step 18 — FCM token registration path. Firestore writes stay in UserRepository.
//
//  COPPA F-29 (FR-73 / v2.1 FR-53): an FCM token is a persistent identifier and therefore
//  personal information. Every path that can MINT or PERSIST one runs through
//  `PushTokenEligibilityPolicy` below.
//

import Foundation
import UIKit
import UserNotifications

#if canImport(FirebaseMessaging)
import FirebaseMessaging
#endif

#if canImport(FirebaseAuth)
import FirebaseAuth
#endif

// MARK: - Who may hold a push token (pure policy)

/// FR-73(a) — the single definition of "this session may hold an FCM token".
///
/// FR-46 deferred SDK startup for AGE-UNRESOLVED sessions and nothing else, so
/// `DeferredSDKStartupPlan.startsMessaging` answers only half the question: a declared child
/// is *resolved* (as `.childDirected`), so the plan starts messaging for them. That is right
/// for a CONSENTED child — FR-38 bounds their reachable push surface to family trips — and
/// wrong for an unconsented one, who has no consent covering any collection at all.
///
/// Both halves are required and neither implies the other:
///  - `startsMessaging` — FR-46's age-resolution gate, computed by `DeferredSDKStartupPolicy`.
///  - `!isUnconsentedChild` — FR-28's consent gate, computed by `ChildRestrictedModeService`.
///
/// Under FR-60's local-first model a never-consented child has no uid and therefore no token
/// document is even possible; what this guard actually protects is the transient redemption
/// window (uid provisioned, family not yet joined) and the sticky post-revocation child
/// (`isChildAccount` still true, family gone). `firestore.rules` carries the same test as the
/// server-side backstop, and `writeChildMembershipRevocation` deletes what already exists.
///
/// `DeferredSDKStartupService` asks this policy BEFORE it enables FCM auto-init or calls
/// `configureForResolvedSession`, and additionally requires positive consent evidence for a
/// `.childDirected` posture (the consent projection reads `.notChild` until RootView
/// configures it). The guards below take the service's applied `isMessagingEnabled` as their
/// `startsMessaging` half, so the explicit refresh paths and rotations inherit that
/// fail-closed evidence instead of re-deriving the plan alone.
enum PushTokenEligibilityPolicy {
    static func allowsTokenRegistration(
        startsMessaging: Bool,
        isUnconsentedChild: Bool
    ) -> Bool {
        startsMessaging && !isUnconsentedChild
    }
}

// MARK: - A push token exists only while notifications are allowed (pure policy)

/// SRS v3 §3.1.1 item 42 (owner D42 = (a), 2026-11-21): the code follows the notice. The
/// Privacy Policy and the parent's consent card say a child's data includes a notification
/// token "if notifications are on"; one rule for every account. "Allowed" has ONE definition,
/// `FirebaseMessagingService.notificationsAllowDelivery`; this policy only combines it.
enum PushTokenNotificationPolicy {
    /// Whether a token may be asked for or stored now: the session may hold one (FR-73 /
    /// FR-46 / the item 38 hold — `isTokenRegistrationAllowed`) AND notifications are allowed.
    static func allowsToken(sessionMayHoldToken: Bool, notificationsAllowDelivery: Bool) -> Bool {
        sessionMayHoldToken && notificationsAllowDelivery
    }

    /// Whether this device's token is released (through the R6 release) because notifications
    /// are not allowed. Only for a signed-in session that may hold a token — an ineligible one
    /// (unconsented child, age-unresolved, a session-end hold) is owned by R6 / FR-73 — and
    /// never while a release runs or a device-token deletion is still tracked: that one is not
    /// disturbed, and a deletion started by this rule stays tracked until a token is next
    /// registered, so a release runs at most once while notifications stay off.
    static func mustReleaseBecauseNotificationsAreOff(
        notificationsAllowDelivery: Bool,
        sessionMayHoldToken: Bool,
        signedInUid: String?,
        isReleaseOrDeletionInFlight: Bool
    ) -> Bool {
        guard !notificationsAllowDelivery, sessionMayHoldToken, !isReleaseOrDeletionInFlight,
              let signedInUid, !signedInUid.isEmpty else { return false }
        return true
    }

    /// FCM auto-init follows what the session asked for, except while notifications are KNOWN
    /// not to be allowed (nil = not looked yet): with auto-init on, the SDK requests a token
    /// on its own (`setAutoInitEnabled` false → true), so it stays off then.
    static func allowsAutoInit(requested: Bool, notificationsAllowDelivery: Bool?) -> Bool {
        requested && notificationsAllowDelivery != false
    }
}

// MARK: - Push routing ends with the account that registered it (pure policy)

/// R6 (owner 2026-11-18): the single definition of "this session change takes the outgoing
/// account's push token with it".
///
/// `users/{uid}/private/fcm` is how the server reaches THIS device for THAT account. When the
/// device stops representing the account — a sign-out, a sign-in to another account, a detach,
/// a transferred-child adoption — the token has to go first, or the old account's family and
/// trip notifications keep arriving for whoever uses the device next. When the session goes on
/// as the SAME uid (a credential linked to the anonymous user) nothing ends, and the token stays.
enum PushTokenSessionEndPolicy {
    /// - Parameters:
    ///   - outgoingUid: the uid Auth represents now; nil when there is no session.
    ///   - incomingUid: the uid the session represents afterwards, when it is known in advance.
    ///     nil for a sign-out, and for a sign-in whose account is only known once it lands —
    ///     both count as the account changing.
    static func mustReleaseToken(outgoingUid: String?, incomingUid: String?) -> Bool {
        guard let outgoingUid, !outgoingUid.isEmpty else { return false }
        return outgoingUid != incomingUid
    }

    /// After a sign-in that may have replaced the session: whether this flow must register a
    /// token itself. `RootView` registers whenever the local player's uid CHANGES, so only the
    /// cases it cannot see are left here — the session that was released and then continued
    /// (the sign-in failed, or named the account already held), and a sign-in back into the
    /// account the local player already names (after a plain sign-out the row keeps its uid).
    static func mustRegisterAfterSignIn(
        liveUid: String?,
        outgoingUid: String?,
        localPlayerUid: String?
    ) -> Bool {
        guard let liveUid, !liveUid.isEmpty else { return false }
        return liveUid == outgoingUid || liveUid == localPlayerUid
    }

    /// SRS v3 §3.1.1 item 38 (R3): after a sign-in that held messaging, whether this flow must
    /// re-apply the posture itself. Only when the OUTGOING account is still the live one (the
    /// sign-in failed, or named the account already held): no Auth change happened, so the
    /// listener will not re-run the routine, and the hold would otherwise outlive the session it
    /// was meant to protect. The re-application re-opens messaging and asks for the token.
    static func mustReapplyPosturesAfterSignIn(
        liveUid: String?,
        outgoingUid: String?,
        heldMessaging: Bool
    ) -> Bool {
        guard heldMessaging, let liveUid, !liveUid.isEmpty else { return false }
        return liveUid == outgoingUid
    }
}

/// R6: what a release does, as injectable operations so the rule is testable without Firebase.
struct PushTokenReleaseOperations {
    /// The uid Auth represents right now.
    var currentAuthUid: () -> String?
    /// This device's current FCM token from the SDK's local cache — no network, never mints.
    /// nil when the device holds no token, in which case there is nothing of ours to release.
    var currentDeviceToken: () -> String?
    /// The `token` field of `users/{uid}/private/fcm` (nil when absent). `cacheOnly` offline.
    var readStoredToken: (_ uid: String, _ cacheOnly: Bool) async throws -> String?
    /// Enqueues the delete of `users/{uid}/private/fcm` AT ONCE — so it is queued under the
    /// session Auth holds now — and reports the server's acknowledgement through the callback.
    /// Rules let only the owner do this.
    var enqueueStoredTokenDelete: (_ uid: String, _ acknowledged: @escaping (Error?) -> Void) -> Void
    /// `Messaging.deleteToken()`: invalidates this device's token at FCM, so a stored copy the
    /// first half could not remove can no longer reach the device either.
    var deleteDeviceToken: () async throws -> Void
    var recordFailure: (Error, String) -> Void
    /// How long an ONLINE sign-out waits on each network step. Sign-out is LOCAL (§3.1.1
    /// item 8): offline it waits on none of them.
    var timeoutSeconds: TimeInterval

    static let live = PushTokenReleaseOperations(
        currentAuthUid: {
            #if canImport(FirebaseAuth)
            return Auth.auth().currentUser?.uid
            #else
            return nil
            #endif
        },
        currentDeviceToken: {
            #if canImport(FirebaseMessaging)
            return Messaging.messaging().fcmToken
            #else
            return nil
            #endif
        },
        readStoredToken: { try await UserRepository.shared.storedFCMToken(userId: $0, cacheOnly: $1) },
        enqueueStoredTokenDelete: { UserRepository.shared.clearFCMToken(userId: $0, acknowledged: $1) },
        deleteDeviceToken: {
            #if canImport(FirebaseMessaging)
            try await Messaging.messaging().deleteToken()
            #endif
        },
        recordFailure: { CrashReportingService.shared.record(error: $0, context: $1) },
        timeoutSeconds: 5
    )
}

/// The exactly-once gate `PushTokenBoundedWait` resumes through. Lock-backed and nonisolated, so
/// it stays correct whichever thread a completion callback arrives on.
nonisolated final class PushTokenOnceLatch: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = true

    /// True for the first caller only.
    func close() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard isOpen else { return false }
        isOpen = false
        return true
    }
}

/// Waits for a piece of work at most `seconds`. The work is not cancelled on timeout — an
/// offline Firestore delete stays queued — the caller simply stops waiting for it.
@MainActor
enum PushTokenBoundedWait {
    enum Outcome<Value> { case finished(Value), failed(Error), timedOut }

    /// `start` runs synchronously, before this call first suspends, so whatever it enqueues is
    /// enqueued under the session the caller holds now. The first of `done` and the deadline
    /// wins, exactly once (a lock-backed latch, so a callback arriving off the main actor cannot
    /// resume twice); the deadline timer is cancelled when `done` wins.
    static func run<Value>(
        seconds: TimeInterval,
        start: (_ done: @escaping (Result<Value, Error>) -> Void) -> Void
    ) async -> Outcome<Value> {
        await withCheckedContinuation { (continuation: CheckedContinuation<Outcome<Value>, Never>) in
            let latch = PushTokenOnceLatch()
            let timer = Task {
                guard (try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))) != nil,
                      latch.close() else { return }
                continuation.resume(returning: .timedOut)
            }
            start { result in
                guard latch.close() else { return }
                timer.cancel()
                switch result {
                case .success(let value): continuation.resume(returning: .finished(value))
                case .failure(let error): continuation.resume(returning: .failed(error))
                }
            }
        }
    }

    static func run<Value>(
        seconds: TimeInterval,
        _ operation: @escaping () async throws -> Value
    ) async -> Outcome<Value> {
        await run(seconds: seconds) { done in
            Task {
                do {
                    done(.success(try await operation()))
                } catch {
                    done(.failure(error))
                }
            }
        }
    }
}

@MainActor
final class FirebaseMessagingService: NSObject {
    static let shared = FirebaseMessagingService()

    /// FR-73(a) seam: whether this session may mint/persist a token right now. Injectable so
    /// the guard is testable without Firebase, the startup service, or a signed-in identity.
    /// Fail-closed default (`false`) — an unwired instance registers nothing.
    private var isTokenRegistrationAllowedProvider: () -> Bool = { false }

    /// R6 seam — see `releaseTokenForEndingSession`.
    private var tokenReleaseOperations = PushTokenReleaseOperations.live
    /// R6: true while `releaseTokenForEndingSession` runs, so a rotation landing mid-release
    /// cannot store a token for the account being released.
    private var isReleasingSession = false
    /// R6: the last `Messaging.deleteToken()`, kept until it is known to have succeeded.
    private(set) var pendingDeviceTokenDeletion: Task<Void, Error>?

    /// Item 38 seam: the one `Messaging.token()` call `refreshAndPersistTokenIfPossible`
    /// makes, injectable so a test can count token requests without Firebase.
    private var requestToken: @MainActor () async throws -> String? = {
        #if canImport(FirebaseMessaging)
        return try await Messaging.messaging().token()
        #else
        return nil
        #endif
    }

    /// Item 39 seams. FCM cannot hand over a token before Apple's (APNs) token is set, so a
    /// request is made only once it is (`isAppleTokenSet`), and Apple's token arriving asks
    /// (`didRegisterForRemoteNotifications`). Registration with Apple is repeated when the
    /// notification answer has changed, or while notifications are allowed and Apple's token
    /// has still not arrived this run (`registerAgainIfNotificationsAllowed`).
    private var isAppleTokenSet: @MainActor () -> Bool = {
        #if canImport(FirebaseMessaging)
        return Messaging.messaging().apnsToken != nil
        #else
        return false
        #endif
    }
    private var setAppleToken: @MainActor (Data) -> Void = { deviceToken in
        #if canImport(FirebaseMessaging)
        Messaging.messaging().apnsToken = deviceToken
        #endif
    }
    private var registerWithApple: @MainActor () -> Void = {
        UIApplication.shared.registerForRemoteNotifications()
    }
    private var notificationsAllowDelivery: @MainActor () async -> Bool = {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        default: return false
        }
    }
    /// The write `persistTokenIfPossible` ends in, after every guard.
    private var storeToken: @MainActor (String) async -> Void = { await FirebaseMessagingService.storeTokenForSignedInAccount($0) }
    private var recordFailure: (Error, String) -> Void = { CrashReportingService.shared.record(error: $0, context: $1) }
    /// Item 39: whether notifications allowed delivery the last time this run registered with
    /// Apple, or looked. nil until known. Registering again is useful when it was not, or
    /// when it was and Apple's token has still not arrived.
    private var lastKnownDeliveryAllowed: Bool?
    /// Item 42 seam: the SDK's auto-init switch. What the session asked for
    /// (`setAutoInitEnabled`) and what was last written are kept apart, because notifications
    /// being off holds it off whatever the session asked (`PushTokenNotificationPolicy`).
    private var setSDKAutoInit: @MainActor (Bool) -> Void = { enabled in
        #if canImport(FirebaseMessaging)
        Messaging.messaging().isAutoInitEnabled = enabled
        #endif
    }
    private var autoInitRequested = false
    private var autoInitWritten: Bool?
    /// Item 42: a token request deferred behind a device-token deletion asks again once that
    /// deletion has finished (at most one waits at a time).
    private var askAgainAfterDeletion: Task<Void, Never>?
    /// Item 42: whether the SDK has handed this run an FCM token that has not been deleted since.
    /// The R6 release reads the SDK's token (`Messaging.fcmToken`), and that read makes the SDK
    /// fetch one when it holds none and Apple's token is set — so the notifications-off release
    /// reads it only when this is true or Apple's token is not set (the SDK then declines).
    private var deviceTokenSeenThisRun = false

    private override init() {
        super.init()
        self.isTokenRegistrationAllowedProvider = {
            PushTokenEligibilityPolicy.allowsTokenRegistration(
                startsMessaging: DeferredSDKStartupService.shared.isMessagingEnabled,
                isUnconsentedChild: ChildRestrictedModeService.shared.isRestrictedUnconsentedChild
            )
        }
    }

    /// Tests only: an instance that shares no state with `shared` — its own eligibility
    /// answer and its own token request — so a test can count `Messaging.token()` requests
    /// while the app host's own instance keeps running untouched. The item 39 seams default
    /// to "Apple's token is set" and to doing nothing with Apple or the notification centre,
    /// so tests written before item 39 keep exercising exactly what they did. Item 42: the
    /// SDK auto-init switch defaults to doing nothing, and the release operations to an
    /// instance with no account and no device token, so a test instance never reaches the
    /// app host's Messaging, Auth or Firestore (`setTokenReleaseOperations` replaces them).
    init(
        tokenRegistrationEligibility: @escaping () -> Bool,
        requestToken: @escaping @MainActor () async throws -> String?,
        isAppleTokenSet: @escaping @MainActor () -> Bool = { true },
        setAppleToken: @escaping @MainActor (Data) -> Void = { _ in },
        registerWithApple: @escaping @MainActor () -> Void = {},
        notificationsAllowDelivery: @escaping @MainActor () async -> Bool = { true },
        storeToken: (@MainActor (String) async -> Void)? = nil,
        recordFailure: ((Error, String) -> Void)? = nil,
        setAutoInit: @escaping @MainActor (Bool) -> Void = { _ in }
    ) {
        super.init()
        self.isTokenRegistrationAllowedProvider = tokenRegistrationEligibility
        self.requestToken = requestToken
        self.isAppleTokenSet = isAppleTokenSet
        self.setAppleToken = setAppleToken
        self.registerWithApple = registerWithApple
        self.notificationsAllowDelivery = notificationsAllowDelivery
        if let storeToken { self.storeToken = storeToken }
        if let recordFailure { self.recordFailure = recordFailure }
        self.setSDKAutoInit = setAutoInit
        self.tokenReleaseOperations = PushTokenReleaseOperations(
            currentAuthUid: { nil },
            currentDeviceToken: { nil },
            readStoredToken: { _, _ in nil },
            enqueueStoredTokenDelete: { _, acknowledged in acknowledged(nil) },
            deleteDeviceToken: {},
            recordFailure: { _, _ in },
            timeoutSeconds: 5
        )
    }

    /// Test seam for R6. Production wiring is `PushTokenReleaseOperations.live`. Swapping the
    /// operations drops any in-flight invalidation started with the previous ones.
    func setTokenReleaseOperations(_ operations: PushTokenReleaseOperations) {
        tokenReleaseOperations = operations
        pendingDeviceTokenDeletion = nil
    }

    /// Test seam (and the shape every other service in this layer uses). Production wiring
    /// happens in `init`; nothing outside tests needs to call this.
    func setTokenRegistrationEligibility(_ provider: @escaping () -> Bool) {
        isTokenRegistrationAllowedProvider = provider
    }

    /// FR-73(a): the one question every mint/persist path asks.
    var isTokenRegistrationAllowed: Bool {
        isTokenRegistrationAllowedProvider()
    }

    /// COPPA F-9 (FR-46): FCM must not register for an age-unresolved session.
    /// `isAutoInitEnabled` PERSISTS in UserDefaults across launches, so the gate sets it
    /// explicitly in both directions rather than turning it off once — otherwise a
    /// previously resolved install would auto-generate a token during the next cold
    /// start's pre-resolution window.
    ///
    /// Item 42: while notifications are known not to be allowed it is held off whatever the
    /// session asked — the SDK requests a token by itself when auto-init turns on — and follows
    /// the session's request again once they are (`PushTokenNotificationPolicy.allowsAutoInit`).
    func setAutoInitEnabled(_ enabled: Bool) {
        autoInitRequested = enabled
        autoInitWritten = nil          // the session's own call always writes, as before
        applyAutoInit()
    }

    /// Writes the effective auto-init switch when it differs from what was last written.
    private func applyAutoInit() {
        let effective = PushTokenNotificationPolicy.allowsAutoInit(
            requested: autoInitRequested,
            notificationsAllowDelivery: lastKnownDeliveryAllowed
        )
        guard effective != autoInitWritten else { return }
        autoInitWritten = effective
        #if DEBUG
        if autoInitRequested && !effective {
            print("[Push] FCM auto-init kept off — notifications are not allowed on this device")
        }
        #endif
        setSDKAutoInit(effective)
    }

    /// FR-46 release point, called by `DeferredSDKStartupService` once the session's age
    /// posture is known AND `PushTokenEligibilityPolicy` allows a token (FR-73: never for an
    /// unconsented child, so nothing is minted for them). For a consented child this
    /// registers exactly what family-trip notifications need: the token is the same device
    /// token, and *which* pushes a child can receive is decided server-side (FR-38 restricts
    /// a child to family trips), so there is no separate client-side registration to narrow.
    func configureForResolvedSession() {
        configure(application: .shared)
    }

    /// Item 39: registers with Apple and asks FCM for NOTHING — FCM cannot answer before
    /// Apple's token is set, which happens later, in `didRegisterForRemoteNotifications`, and
    /// that is where the token is asked for. Item 42: the registration itself waits for the
    /// notification answer (`startMessagingForResolvedSession`).
    func configure(application: UIApplication) {
        #if canImport(FirebaseMessaging)
        Messaging.messaging().delegate = self
        #endif
        Task { await startMessagingForResolvedSession() }
    }

    /// Item 42: registers with Apple only while notifications are allowed. When they are not,
    /// nothing is registered, auto-init is held off, and a token this device may still hold for
    /// the signed-in account (an earlier run's) is released through the R6 release.
    func startMessagingForResolvedSession() async {
        let allowsDelivery = await notificationsAllowDelivery()
        lastKnownDeliveryAllowed = allowsDelivery
        applyAutoInit()
        guard allowsDelivery else {
            #if DEBUG
            print("[Push] messaging started for a resolved session — NOT registering with Apple: notifications are not allowed on this device")
            #endif
            await releaseTokenIfNotificationsAreOff(after: "messaging start")
            return
        }
        registerWithApple()
        #if DEBUG
        print("[Push] messaging started for a resolved session — registered with Apple; the token is asked for when Apple's token arrives")
        #endif
    }

    /// Item 39 (R1): Apple's token has arrived, so FCM can now answer — ask for this session's
    /// token through the one guarded refresh (eligibility, the item 38 hold, the R6 release).
    /// The refresh never registers with Apple, so this cannot loop.
    func didRegisterForRemoteNotifications(deviceToken: Data) async {
        // Item 42: handing Apple's token to FCM is itself enough for the SDK to fetch a token
        // when it holds none (FIRMessagingTokenManager `setAPNSToken:withUserInfo:`), so it is
        // not handed over while notifications are not allowed.
        guard await notificationsAllowDelivery() else {
            lastKnownDeliveryAllowed = false
            applyAutoInit()
            #if DEBUG
            print("[Push] Apple's token arrived while notifications are not allowed — not handed to FCM, no token asked for")
            #endif
            return
        }
        setAppleToken(deviceToken)
        #if DEBUG
        print("[Push] APNs device token set (\(deviceToken.count) bytes)")
        #endif
        guard isTokenRegistrationAllowed else {
            #if DEBUG
            print("[Push] FR-73: Apple's token arrived — no token asked for, session may hold no push token")
            #endif
            return
        }
        #if DEBUG
        print("[Push] Apple's token arrived — asking for this session's token")
        #endif
        await refreshAndPersistTokenIfPossible()
    }

    /// Item 39 (R3): what may have changed the notification answer.
    enum RegistrationTrigger {
        /// The user answered the notification prompt (onboarding or Privacy & Permissions).
        case notificationPromptAnswered
        /// The app came back to the foreground — the user may have changed it in iOS Settings.
        case returnedToForeground
    }

    /// Item 39 (R3): registers with Apple again when notifications now allow delivery AND
    /// either they did not when this run last registered or looked, or Apple's token is still
    /// not set in this run (an earlier registration failed or went unanswered, e.g. offline) —
    /// the one call the views and the foreground hook make. Once Apple's token is set and the
    /// answer is unchanged, it does nothing. Never for a session that may hold no token (an
    /// unconsented child, an age-unresolved session, a session-end hold): the same eligibility
    /// every token path asks, checked before and again after the notification-status read.
    /// Asks for no token itself; Apple's answer does (`didRegisterForRemoteNotifications`).
    @discardableResult
    func registerAgainIfNotificationsAllowed(after trigger: RegistrationTrigger) async -> Bool {
        guard isTokenRegistrationAllowed else {
            #if DEBUG
            print("[Push] FR-73: not registering with Apple again (\(trigger)) — session may hold no push token")
            #endif
            return false
        }
        let allowsDelivery = await notificationsAllowDelivery()
        // Asked again after the suspension: a session can end (and hold messaging) during it.
        guard isTokenRegistrationAllowed else {
            #if DEBUG
            print("[Push] FR-73: not registering with Apple again (\(trigger)) — session became ineligible during the notification-status read")
            #endif
            return false
        }
        let allowedBefore = lastKnownDeliveryAllowed
        lastKnownDeliveryAllowed = allowsDelivery
        applyAutoInit()
        // Item 42: found not allowed — release what this device may still hold (once).
        guard allowsDelivery else {
            await releaseTokenIfNotificationsAreOff(after: "\(trigger)")
            return false
        }
        guard allowedBefore != true || !isAppleTokenSet() else { return false }
        registerWithApple()
        #if DEBUG
        if allowedBefore == false {
            print("[Push] notifications are allowed again (\(trigger)) — registering with Apple; a new token is asked for when Apple's token arrives")
        }
        print("[Push] registered with Apple again (\(trigger)) — notifications are allowed and \(allowedBefore != true ? "were not before" : "Apple's token is not set yet")")
        #endif
        return true
    }

    /// Item 42: notifications were found not allowed (at messaging start, or by the one
    /// foreground / prompt entry point). This device's token goes through THE R6 release —
    /// the stored record is deleted only when it holds this device's token, the device token
    /// is invalidated, and that deletion is tracked as R6 tracks it. Never during a release or
    /// a tracked deletion (including the one this started: it stays tracked until a token is
    /// next registered), so it runs at most once while notifications stay off; never for a
    /// session that may hold no token (the session-end hold, FR-73), which R6 owns.
    private func releaseTokenIfNotificationsAreOff(after reason: String) async {
        let uid = tokenReleaseOperations.currentAuthUid()
        let inFlight = isReleasingSession || pendingDeviceTokenDeletion != nil
        guard PushTokenNotificationPolicy.mustReleaseBecauseNotificationsAreOff(
            notificationsAllowDelivery: false,
            sessionMayHoldToken: isTokenRegistrationAllowed,
            signedInUid: uid,
            isReleaseOrDeletionInFlight: inFlight
        ), let uid else {
            #if DEBUG
            if inFlight {
                print("[Push] notifications are off (\(reason)) — no release: one already ran in this run or a token deletion is in flight")
            }
            #endif
            return
        }
        // Reading the SDK's token would make it fetch a new one while Apple's token is set and
        // it holds none — never create a token in order to release one.
        guard !isAppleTokenSet() || deviceTokenSeenThisRun else {
            #if DEBUG
            print("[Push] notifications are off (\(reason)) — no release: this run holds no FCM token, and reading one with Apple's token set would make the SDK create one")
            #endif
            return
        }
        #if DEBUG
        print("[Push] notifications are off (\(reason)) — releasing this device's push token for \(uid.prefix(8))")
        #endif
        await releaseTokenForEndingSession(outgoingUid: uid)
        #if DEBUG
        print("[Push] notifications are off — release done for \(uid.prefix(8)): \(pendingDeviceTokenDeletion != nil ? "device token deletion started; stored record deleted only if it was this device's (R6 line above)" : "this device held no push token")")
        #endif
        // Notifications were allowed again while the release ran: the token request that came
        // in then was deferred while no deletion was tracked yet, so ask once this one settles.
        if lastKnownDeliveryAllowed == true {
            #if DEBUG
            print("[Push] notifications were allowed again during the release — a new token is asked for once the deletion finishes")
            #endif
            askAgainOnceTheDeletionSettles()
        }
    }

    /// Item 42: a token request deferred behind a device-token deletion still in flight (a
    /// release, then notifications allowed again within seconds, or offline) asks again once
    /// that deletion has succeeded — every guard is asked again then. One waits at a time.
    private func askAgainOnceTheDeletionSettles() {
        guard askAgainAfterDeletion == nil, let deletion = pendingDeviceTokenDeletion else { return }
        askAgainAfterDeletion = Task {
            let succeeded = (try? await deletion.value) != nil
            askAgainAfterDeletion = nil
            guard succeeded else { return }
            #if DEBUG
            print("[Push] the previous token's deletion finished — asking for this session's token again")
            #endif
            await refreshAndPersistTokenIfPossible()
        }
    }

    /// R6 — THE release every session end and account change runs through
    /// (`FirebaseAuthService.releasePushTokenBeforeSessionChange`). Call while Auth still
    /// represents the outgoing account, before it signs out or is replaced.
    ///
    /// Only THIS device's routing goes: `private/fcm` is one document per account (the last
    /// device to register wins), so it is deleted only when it holds this device's token —
    /// another device signed in to the same account keeps receiving.
    ///
    /// Best effort and bounded: it never throws, a failure is recorded and the next half still
    /// runs. Online, each network step is waited on at most `timeoutSeconds`. Offline it waits
    /// on none: the delete is already queued under the outgoing account, and the device-token
    /// invalidation finishes in the background, ahead of any re-registration
    /// (`previousTokenDeletionHasSettled`).
    func releaseTokenForEndingSession(
        outgoingUid: String?,
        incomingUid: String? = nil,
        isOnline: Bool = true
    ) async {
        guard PushTokenSessionEndPolicy.mustReleaseToken(
            outgoingUid: outgoingUid,
            incomingUid: incomingUid
        ), let outgoingUid else { return }
        let operations = tokenReleaseOperations
        guard let deviceToken = operations.currentDeviceToken() else {
            #if DEBUG
            print("[Push] R6: nothing to release for \(outgoingUid.prefix(8)) — this device holds no push token")
            #endif
            return
        }
        isReleasingSession = true
        defer { isReleasingSession = false }

        // Only the owner may delete `private/fcm`, so the stored copy goes only while Auth still
        // represents that account — never a delete aimed at a uid the session no longer holds.
        if operations.currentAuthUid() == outgoingUid {
            let read = await PushTokenBoundedWait.run(seconds: operations.timeoutSeconds) {
                try await operations.readStoredToken(outgoingUid, !isOnline)
            }
            switch read {
            case .finished(let stored) where stored == deviceToken
                && operations.currentAuthUid() == outgoingUid:
                let acknowledgement = await PushTokenBoundedWait.run(
                    seconds: isOnline ? operations.timeoutSeconds : 0
                ) { (done: @escaping (Result<Void, Error>) -> Void) in
                    operations.enqueueStoredTokenDelete(outgoingUid) { error in
                        done(error.map { .failure($0) } ?? .success(()))
                    }
                }
                if case .failed(let error) = acknowledgement {
                    operations.recordFailure(error, "fcm_token_clear")
                }
                #if DEBUG
                switch acknowledgement {
                case .finished: print("[Push] R6: stored token was this device's — delete acknowledged by the server")
                case .timedOut: print("[Push] R6: stored token was this device's — delete queued, not acknowledged in time")
                case .failed(let error): print("[Push] R6: stored token delete FAILED: \(error.localizedDescription)")
                }
                #endif
            case .failed(let error):
                operations.recordFailure(error, "fcm_token_read")
                #if DEBUG
                print("[Push] R6: stored token read FAILED: \(error.localizedDescription)")
                #endif
            default:
                #if DEBUG
                if case .finished(let stored) = read {
                    print("[Push] R6: stored record left as is — \(stored == nil ? "none is stored for this account" : "it holds another device's token")")
                } else {
                    print("[Push] R6: stored record left as is — reading it timed out")
                }
                #endif
                break
            }
        } else {
            #if DEBUG
            print("[Push] R6: Auth no longer holds \(outgoingUid.prefix(8)) — stored record not touched")
            #endif
        }

        invalidateDeviceToken(using: operations)
        if isOnline, let deletion = pendingDeviceTokenDeletion {
            _ = await PushTokenBoundedWait.run(seconds: operations.timeoutSeconds) {
                try await deletion.value
            }
        }
        #if DEBUG
        print("[Push] R6: released push token for ending session \(outgoingUid.prefix(8))")
        #endif
    }

    /// R6 for the LOCAL-ONLY identity detach (`FirebaseAuthService.detachAnonymousIdentityLocally`):
    /// the account is gone server-side, or may hold another person's data, so no Firestore write
    /// is aimed at it — only this device's token is invalidated, which already stops any stored
    /// copy from reaching the device. Runs whether or not Auth still holds the session, and
    /// never waits: the detach is local, and re-registration waits for it instead.
    func releaseDeviceTokenForDetachedIdentity() {
        let operations = tokenReleaseOperations
        guard operations.currentDeviceToken() != nil else { return }
        invalidateDeviceToken(using: operations)
    }

    /// Starts `Messaging.deleteToken()` as the tracked in-flight invalidation.
    private func invalidateDeviceToken(using operations: PushTokenReleaseOperations) {
        deviceTokenSeenThisRun = false
        pendingDeviceTokenDeletion = Task {
            do {
                try await operations.deleteDeviceToken()
            } catch {
                operations.recordFailure(error, "fcm_token_delete_local")
                throw error
            }
        }
    }

    /// R6: no token is minted or stored while a session release is running, or while the
    /// previous session's device-token invalidation is in flight — the token it would read is
    /// about to die, or is the very one being taken away from the old account. A failed
    /// invalidation is retried once here (a registration means the network is back); if it
    /// still has not succeeded, this registration is skipped rather than handing the next
    /// account a token the old account's stored copy may still point at.
    func previousTokenDeletionHasSettled() async -> Bool {
        guard !isReleasingSession else { return false }
        for attempt in 0..<2 {
            guard let deletion = pendingDeviceTokenDeletion else { return true }
            let outcome = await PushTokenBoundedWait.run(seconds: tokenReleaseOperations.timeoutSeconds) {
                try await deletion.value
            }
            switch outcome {
            case .finished:
                if pendingDeviceTokenDeletion == deletion { pendingDeviceTokenDeletion = nil }
                return true
            case .timedOut:
                return false
            case .failed:
                guard attempt == 0, pendingDeviceTokenDeletion == deletion else { return false }
                invalidateDeviceToken(using: tokenReleaseOperations)
            }
        }
        return false
    }

    /// Account deletion: the server already removed users/{uid} and its `private/*` docs
    /// (incl. the `fcm` push-token doc), so
    /// only the device Messaging token is dropped — never a Firestore write that could
    /// resurrect the deleted user doc.
    func deleteDeviceTokenAfterAccountDeletion() async {
        #if canImport(FirebaseMessaging)
        do {
            try await Messaging.messaging().deleteToken()
        } catch {
            CrashReportingService.shared.record(error: error, context: "fcm_token_delete_account_deletion")
        }
        #endif
    }

    /// After guest rebirth / anonymous Auth, attach a fresh token to the new uid.
    ///
    /// FR-73(a) — THE BYPASS CLOSURE. This method has three direct callers that never
    /// consulted the FR-46 startup plan at all: `RootView`'s cloud-channel bring-up and
    /// `FirebaseAuthService`'s two rebirth paths (hard sign-out and post-deletion). Each ran
    /// on an identity whose posture had not necessarily resolved, so `Messaging.token()`
    /// minted a token for age-unknown and rebirth sessions and persisted it — the whole
    /// point of the deferral, routed around. Guarding HERE rather than at the three call
    /// sites is deliberate: a fourth caller inherits the gate instead of re-opening the hole.
    ///
    /// The guard is placed BEFORE `Messaging.token()`, not merely before the write: minting
    /// is itself the act of creating the persistent identifier.
    ///
    /// Item 38: the guard's startup half is a STORED flag, so it is only as fresh as the last
    /// writer. Every session end holds it synchronously
    /// (`DeferredSDKStartupService.holdMessagingForSessionEnd`) before Auth changes, and only a
    /// posture application re-opens it — so a call made between a sign-out and the next
    /// session's posture is refused rather than judged under the previous account.
    func refreshAndPersistTokenIfPossible() async {
        guard isTokenRegistrationAllowed else {
            #if DEBUG
            print("[Push] FR-73: token refresh suppressed — session may hold no push token")
            #endif
            return
        }
        // Item 42: no token is asked for while notifications are not allowed on this device.
        let notificationsAllowed = await notificationsAllowDelivery()
        guard notificationsAllowed else {
            #if DEBUG
            print("[Push] token refresh: no token asked for — notifications are not allowed on this device")
            #endif
            return
        }
        // Item 42: this run last found notifications off (so it did not register with Apple),
        // and they were allowed again where the one foreground / prompt entry point could not
        // act (a session-end hold). A re-open lands here: record the answer, let auto-init
        // follow the session again, and register with Apple if its token is not set yet.
        if lastKnownDeliveryAllowed == false {
            lastKnownDeliveryAllowed = true
            applyAutoInit()
            if !isAppleTokenSet() {
                registerWithApple()
                #if DEBUG
                print("[Push] token refresh: notifications are allowed again — registering with Apple; a new token is asked for when Apple's token arrives")
                #endif
            }
        }
        // Item 39 (R2): before Apple's token is set FCM cannot answer; that is an expected
        // wait, not a failure. Apple's token arriving asks again.
        guard isAppleTokenSet() else {
            #if DEBUG
            print("[Push] token refresh: waiting for Apple's token")
            #endif
            return
        }
        guard await previousTokenDeletionHasSettled() else {
            #if DEBUG
            print("[Push] R6: token refresh deferred — the previous session's token is still being released")
            #endif
            askAgainOnceTheDeletionSettles()
            return
        }
        // Item 38: the wait above suspends, and a session can end (and hold messaging) during
        // it, so eligibility is asked again right before the mint, not only at entry.
        guard PushTokenNotificationPolicy.allowsToken(
            sessionMayHoldToken: isTokenRegistrationAllowed,
            notificationsAllowDelivery: notificationsAllowed
        ) else {
            #if DEBUG
            print("[Push] FR-73: token refresh suppressed — session may hold no push token")
            #endif
            return
        }
        do {
            #if DEBUG
            print("[Push] token refresh: asking FCM for a token")
            #endif
            let token = try await requestToken()
            await persistTokenIfPossible(token)
        } catch {
            recordFailure(error, "fcm_token_refresh")
            #if DEBUG
            print("[Push] FCM token refresh FAILED: \(error.localizedDescription)")
            #endif
        }
    }

    /// FR-73(a), second half of the closure: the LAST gate before a token reaches Firestore.
    ///
    /// `refreshAndPersistTokenIfPossible` covers the three explicit bypass call sites, but it
    /// is not the only way a token arrives — `MessagingDelegate.didReceiveRegistrationToken`
    /// fires on every FCM token ROTATION, unprompted, for as long as the SDK is configured.
    /// A session that was eligible when messaging started and is not eligible now (consent
    /// revoked mid-session, a correction, a rebirth) must not have a rotation write for it.
    /// So eligibility is re-asked at the write, not cached from the start.
    func persistTokenIfPossible(_ token: String?) async {
        guard let token, !token.isEmpty else {
            #if DEBUG
            print("[Push] token persist skipped — FCM handed over no token")
            #endif
            return
        }
        deviceTokenSeenThisRun = true          // item 42: the SDK holds this token now

        guard isTokenRegistrationAllowed else {
            #if DEBUG
            print("[Push] FR-73: token persist suppressed — session may hold no push token")
            #endif
            return
        }
        // Item 42: covers the SDK's own token callback too — nothing is stored while
        // notifications are not allowed on this device.
        let notificationsAllowed = await notificationsAllowDelivery()
        guard notificationsAllowed else {
            #if DEBUG
            print("[Push] token not stored — notifications are not allowed on this device")
            #endif
            return
        }
        guard await previousTokenDeletionHasSettled() else {
            #if DEBUG
            print("[Push] R6: token persist deferred — the previous session's token is still being released")
            #endif
            return
        }
        // Item 38: asked again after the wait, as in `refreshAndPersistTokenIfPossible`.
        guard PushTokenNotificationPolicy.allowsToken(
            sessionMayHoldToken: isTokenRegistrationAllowed,
            notificationsAllowDelivery: notificationsAllowed
        ) else {
            #if DEBUG
            print("[Push] FR-73: token persist suppressed — session may hold no push token")
            #endif
            return
        }
        await storeToken(token)
    }

    /// The live `storeToken`: writes `private/fcm` for the account Auth holds now.
    private static func storeTokenForSignedInAccount(_ token: String) async {
        #if canImport(FirebaseAuth)
        guard let userId = Auth.auth().currentUser?.uid else {
            #if DEBUG
            print("[Push] token persist skipped — no signed-in account")
            #endif
            return
        }
        do {
            try await UserRepository.shared.updateFCMToken(userId: userId, token: token)
            AnalyticsService.shared.log(.fcmTokenRegistered)
            #if DEBUG
            print("[Push] FCM token persisted to private/fcm")
            #endif
        } catch {
            CrashReportingService.shared.record(error: error, context: "fcm_token_register")
            #if DEBUG
            print("[Push] FCM token persist FAILED: \(error.localizedDescription)")
            #endif
        }
        #endif
    }
}

#if canImport(FirebaseMessaging)
extension FirebaseMessagingService: MessagingDelegate {
    nonisolated func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        Task { @MainActor in
            await FirebaseMessagingService.shared.persistTokenIfPossible(fcmToken)
        }
    }
}
#endif
