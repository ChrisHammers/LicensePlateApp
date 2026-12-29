//
//  FirebaseAuthService.swift
//  LicensePlateApp
//
//  Created by Christopher Hammers on 11/11/25.
//

import Foundation
import Combine
import SwiftData
import UIKit
import FirebaseAuth
import FirebaseFirestore
import FirebaseCore
import FirebaseFunctions
import AuthenticationServices
import GoogleSignIn
import Network
import CryptoKit

/// Network monitoring for offline detection
@MainActor
class NetworkMonitor: ObservableObject {
    @Published var isConnected = true
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "NetworkMonitor")

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            // Read `path` only inside the handler (NWPath lifetime).
            let satisfied = path.status == .satisfied
            Task { @MainActor in
                self?.isConnected = satisfied
            }
        }
        monitor.start(queue: queue)
    }
}

/// Firebase Authentication Service - Simplified flow
/// 1. On app startup: Create default user, sign in anonymously if online
/// 2. User can upgrade anonymous account by linking credentials (email/password, OAuth)
@MainActor
/// §3.1.1 item 7 (2026-08-28): classifies a TOKEN REFRESH failure. A refresh consults
/// the Auth server (unlike the stateless ID-token JWT, which keeps authenticating for
/// its remaining hour after a server-side deletion), so these few codes are a definitive
/// verdict that the identity no longer exists or can never sign in again — for an
/// ANONYMOUS session there is no re-authentication, so all four are terminal. Everything
/// else (network, throttling, internal) is indistinguishable from offline and must never
/// cost a session.
enum IdentityRefreshVerdict {
    nonisolated static let definitiveDeathCodes: Set<Int> = [
        AuthErrorCode.userNotFound.rawValue,      // deleted server-side
        AuthErrorCode.userDisabled.rawValue,      // administratively dead
        AuthErrorCode.userTokenExpired.rawValue,  // refresh token invalidated
        AuthErrorCode.invalidUserToken.rawValue,
    ]

    nonisolated static func isDefinitiveIdentityDeath(domain: String, code: Int) -> Bool {
        domain == AuthErrorDomain && definitiveDeathCodes.contains(code)
    }
}

class FirebaseAuthService: ObservableObject {
    @Published var currentUser: AppUser?
    @Published var isAuthenticated = false
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var showUsernameConflictDialog = false
    
    // Track active linking operations to prevent multiple simultaneous calls
    private var isLinking = false
    @Published var conflictDialogMessage = ""
    @Published var conflictDialogNewUsername = ""
    @Published var showSignInSheet = false
    
    // Callback for username conflict resolution
    var usernameConflictResolver: ((String?) -> Void)?
    
    // Firebase instances
    private let auth = Auth.auth()
    private let db = Firestore.firestore()
    
    private var modelContext: ModelContext?
    private weak var syncCoordinator: SyncCoordinatorProtocol?
    private var authStateListener: AuthStateDidChangeListenerHandle?
    private let networkMonitor = NetworkMonitor()
    private var networkReachabilityCancellables = Set<AnyCancellable>()
    private var progressionBootstrapAttemptedUserIds: Set<String> = []
    private var founderEntitlementAttemptedUserIds: Set<String> = []
    /// SRS L104: uids whose date step is not needed again this run: a load read a date from
    /// the server (not from the local cache, no pending writes of this phone), or the date
    /// step read such a date, read a `createdAt` that is not a date, or wrote the date.
    /// Memory only.
    private var creationDateConfirmedUserIds: Set<String> = []
    /// SRS L104: uids whose date step is running now, so a second start does nothing.
    /// Memory only.
    private var creationDateStepRunningUserIds: Set<String> = []
    /// When false, unsatisfied→satisfied transitions do not schedule gameplay sync (avoids flushing before `RootView` wires repos + `setSyncCoordinator`).
    private var gameplaySyncFlushOnReachabilityRegainedEnabled = false

    /// Published mirror of reachability so SwiftUI can react when connectivity returns.
    @Published private(set) var isNetworkReachable: Bool

    // Track last login tracking time to prevent duplicates
    private var lastLoginTrackingTime: Date?

    /// F-6 (FR-27, identity-epoch rule): true when the CURRENT identity is an
    /// unprovisioned guest with no age answer for this identity epoch. Sign-out and
    /// account deletion clear the epoch — no NEW anonymous uid is ever provisioned
    /// unanswered, and a stored answer never carries across identities. During onboarding
    /// the age question is asked whenever no answer is stored, on both paths
    /// (`OnboardingAgeStepPolicy`, SRS L40); sign-up asks in its form; a post-sign-out reborn
    /// guest is never prompted — it stays a restricted local guest (option B). This
    /// property itself has no app caller since L40; tests still pin the rule it composes.
    var requiresAgeGateForGuestProvisioning: Bool {
        guard let user = currentUser else { return false }
        return GuestProvisioningPolicy.requiresAgeGate(
            hasFirebaseUid: user.firebaseUID != nil,
            isResolved: AgeGateStore.shared.isResolved
        )
    }

    /// FR-74(b′) / OD-9(ii): whether THIS session must be asked the neutral age question
    /// at session start, before the first interactive frame.
    ///
    /// D-17's incident was the 10–20-second LAZY ask, not the ask — a post-sign-out
    /// rebirth reached gameplay UI age-unasked, and option B then left it that way for
    /// the whole session. OD-9 supersedes that: the immediate ask at session start IS the
    /// sanctioned boundary, and D-17's no-mid-session-prompt rule is preserved by WHERE
    /// this is called, not by what it answers — `RootView` evaluates it exactly once, at
    /// the splash→root transition. A hard sign-out mid-session must never raise the
    /// screen under the player's hands.
    ///
    /// Every input is device-local and synchronous, so the answer is available before the
    /// first frame with no network and no await.
    func requiresSessionStartAgeAsk(hasCompletedOnboarding: Bool) -> Bool {
        let store = AgeGateStore.shared
        let cache = ChildSignalCache.shared
        // OD-9(iv): "device child history overrides in all cases" — the same union
        // `ChildLocationTrustPolicy.hasDeviceChildHistory` uses, plus FR-74's own marker,
        // which is exactly the residue an under-13 answer leaves after its epoch ends.
        let hasDeviceChildHistory = cache.isDeviceRatcheted
            || cache.hasAnyCachedChildTrue
            || store.hasDeclaredChildHistory
            || store.hasOutstandingChildDeclaration
            || store.isUnder13RetryCooldownActive()
        return AgeGateSessionStartPolicy.requiresImmediateAsk(
            hasCompletedOnboarding: hasCompletedOnboarding,
            isAgeAnswered: store.isResolved,
            hasProvisionedIdentity: currentUser?.firebaseUID != nil,
            hasLiveAuthSession: auth.currentUser != nil,
            isRegisteredIdentity: currentUser.map {
                !$0.linkedPlatforms.isEmpty || $0.email != nil
            } ?? false,
            hasDeviceChildHistory: hasDeviceChildHistory
        )
    }

    /// FR-74(d′): an UNBOUND age answer does not survive a return to onboarding start.
    ///
    /// Composed here, beside `requiresSessionStartAgeAsk`, because "is there a provisioned
    /// identity?" is this service's knowledge and nothing else's. `AgeGateOnboardingRestartPolicy`
    /// owns the rule; `AgeGateStore` owns the write.
    ///
    /// Called exactly once per process, from `RootView`'s splash transition, BEFORE
    /// `transitionFromSplash` picks an onboarding entry point — so both quick-start's
    /// ask (before any of its buttons acts) and legacy onboarding's `.ageVerification` step see the cleared state,
    /// and neither one can be re-entered mid-session by a reactive re-evaluation.
    ///
    /// - Returns: true when the stale answer was cleared and the flow will ask again.
    @discardableResult
    func clearUnboundAgeAnswerAtOnboardingStartIfNeeded(hasCompletedOnboarding: Bool) -> Bool {
        AgeGateStore.shared.clearUnboundAnswerAtOnboardingStartIfNeeded(
            hasCompletedOnboarding: hasCompletedOnboarding,
            hasProvisionedIdentity: currentUser?.firebaseUID != nil
        )
    }

    init() {
        isNetworkReachable = networkMonitor.isConnected
        // Observe auth state changes
        authStateListener = auth.addStateDidChangeListener { [weak self] auth, user in
            Task { @MainActor in
                await self?.handleAuthStateChange(user)
            }
        }
        networkMonitor.$isConnected
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] connected in
                guard let self else { return }
                let wasReachable = self.isNetworkReachable
                self.isNetworkReachable = connected
                GameplaySyncDiagnostics.log(
                    "reachability online=\(wasReachable ? 1 : 0)→\(connected ? 1 : 0) flushArmed=\(self.gameplaySyncFlushOnReachabilityRegainedEnabled ? 1 : 0)"
                )
                guard self.gameplaySyncFlushOnReachabilityRegainedEnabled else { return }
                if !wasReachable && connected {
                    SyncCoordinator.shared.scheduleDebouncedGameplaySyncFlushIfOnline()
                }
            }
            .store(in: &networkReachabilityCancellables)
    }
    
    deinit {
        if let listener = authStateListener {
            auth.removeStateDidChangeListener(listener)
        }
    }
    
    func setModelContext(_ context: ModelContext) {
        self.modelContext = context
    }

    func setSyncCoordinator(_ coordinator: SyncCoordinatorProtocol) {
        self.syncCoordinator = coordinator
        gameplaySyncFlushOnReachabilityRegainedEnabled = true
    }
    
    // MARK: - Network Status

    /// Same as `isNetworkReachable`; kept for existing call sites (`isOnline` reads).
    var isOnline: Bool { isNetworkReachable }
    
    /// Returns info about a restored Firebase user (from Keychain) if they exist and are not anonymous.
    /// Use this on onboarding to offer "Sign in as existing user" when a previous session was restored.
    var restoredUserInfo: (userName: String, email: String)? {
        guard let firebaseUser = auth.currentUser,
              SavedAccountOfferPolicy.mayOfferRestoredAccount(
                  isCredentialedSession: Self.isCredentialedSession(firebaseUser),
                  deviceAnswer: AgeGateStore.shared.category
              ) else { return nil }
        let userName = currentUser?.userName ?? firebaseUser.displayName ?? "User"
        let email = firebaseUser.email ?? ""
        return (userName, email)
    }
    
    // MARK: - Initialization
    
    /// SRS L71: the Keychain-restored check of `initializeAuthState` has run in this process.
    private static var didEvaluateKeychainRestoredSession = false

    /// Initialize authentication state (call on app startup)
    func initializeAuthState(modelContext: ModelContext) async {
        self.modelContext = modelContext
        
        // Check if Firebase Auth already has a user (persisted session)
        if let firebaseUser = auth.currentUser {
            // SRS L71 (item 15, owner 2026-12-14): the Keychain survives an app delete and
            // UserDefaults / SwiftData do not. A credential-less session with no local row is
            // an account a deleted install left behind; it is marked here so the next age
            // answer drops it (`RestoredIdentityAgeAnswerPolicy`). This MUST run before the
            // first await: until then nothing on the MainActor can insert a row for this uid
            // (the auth listener's bootstrap returns while `modelContext` is nil, and this
            // method is what sets it). A fetch error counts as no copy (unknown = throw away).
            // Only the FIRST call after process start may mark: a later call (the root view
            // appearing again) could otherwise see a guest of THIS install between its
            // creation and the save of its local row.
            let isFirstEvaluationThisProcess = !Self.didEvaluateKeychainRestoredSession
            Self.didEvaluateKeychainRestoredSession = true
            let restoredUid = firebaseUser.uid
            let localCopyCount = (try? modelContext.fetchCount(
                FetchDescriptor<AppUser>(
                    predicate: #Predicate<AppUser> {
                        $0.firebaseUID == restoredUid || $0.id == restoredUid
                    }
                )
            )) ?? 0
            if isFirstEvaluationThisProcess,
               RestoredIdentityAgeAnswerPolicy.marksKeychainRestoredSession(
                isUncredentialedSession: Self.isUncredentialedSession(firebaseUser),
                hasLocalCopy: localCopyCount > 0
            ) {
                AgeGateStore.shared.markKeychainRestoredSession(userId: restoredUid)
            }

            // Firebase has a user, load it
            await loadUserFromFirebase(firebaseUser)
        } else {
            // No Firebase user, check for local user by device
            let deviceId = DeviceIdentifier.getDeviceIdentifier()
            let descriptor = FetchDescriptor<AppUser>(
                predicate: #Predicate<AppUser> { $0.deviceIdentifier == deviceId }
            )
            
            if let existingUser = try? modelContext.fetch(descriptor).first {
                // Found existing user, set as current
                currentUser = existingUser
                isAuthenticated = true
                
                // If online and user has firebaseUID, try to restore Firebase session.
                // §3.1.1 item 7 (2026-08-28): never for a DETACHED uid — the hydration is
                // served from the Firestore CLIENT CACHE (rules are not re-checked for
                // cache reads), so it re-writes the pre-deletion row back over the residue
                // teardown, resurrecting the retired identity every launch. The residue
                // sweep below converges the row instead.
                if isOnline, let firebaseUID = existingUser.firebaseUID,
                   !AgeGateStore.shared.isIdentityDetached(firebaseUID) {
                    // Try to load from Firestore
                    Task {
                        try? await loadUserDataFromFirestore(userId: firebaseUID)
                    }
                } else if isOnline, existingUser.firebaseUID == nil {
                    // User exists locally but no Firebase account - sign in anonymously.
                    // (Existing local guest ⇒ not a genuine first launch; never gated.)
                    Task {
                        try? await signInAnonymously()
                    }
                }
            } else {
                // No user exists, create default user
                try? await createDefaultUser()
            }
        }
        // FR-60(c) eager verification (device pass 2026-08-16, bug 1). `loadUserFromFirebase`
        // above already detaches on a confirmed-absent bootstrap read, but that read is the
        // cache-tolerant `getDocument()` — an offline or cache-served launch reports the
        // document present and the one-shot check is spent. This forces the `.server` read on
        // session restore, so a deletion that landed while the app was closed is caught before
        // any writer can paper over it. Costs one extra document read per launch, and only for
        // an anonymous session this device DECLARED as a child — every other session is
        // refused by `requiresVerification` before any network happens.
        await verifyAnonymousChildIdentityIfNeeded(force: true)

        // COPPA F-7 (FR-23): the auth listener may have fired before `modelContext`
        // existed; this is the same identity-transition seam, re-run now that the
        // session is fully bootstrapped.
        ChildSessionPostureCoordinator.shared.applyPostures(trigger: .identityTransition)
    }
    
    // MARK: - Default User Creation
    
    /// Create default user with device-based username
    private func createDefaultUser() async throws {
        try createFreshLocalGuestUser()

        // F-6 (FR-27): anonymous provisioning (auth account + first users/{uid} write)
        // waits for this identity epoch's age answer. If it already exists (QA
        // `--skipOnboarding` seeding), provision immediately.
        if isOnline, AgeGateStore.shared.isResolved {
            Task {
                try? await signInAnonymously()
            }
        }
    }

    /// F-6 (FR-27): called when a guest age step completes (first launch or rebirth).
    /// Performs the deferred anonymous sign-in; an under-13 answer is declared inside
    /// `signInAnonymously` for exactly the uid it creates, before its first profile write.
    ///
    /// F-18 follow-up (FR-60(a), FR-74(d′) spirit): the answer is applied to the IDENTITY
    /// first. A reinstall restores the Keychain's anonymous uid before the age screen is ever
    /// shown, and an under-13 answer that lands on such a session produces the chimera
    /// `RestoredIdentityAgeAnswerPolicy` documents — half the app treating it as a child, the
    /// other half writing a flagless `users/{uid}` for one. Detaching first makes the deferred
    /// provisioning below correct by construction: the session is a clean, uid-less
    /// local-first child, exactly as a genuine first install would be.
    ///
    /// SRS L71 (item 15, owner 2026-12-14): a credential-less account the Keychain handed
    /// back after a reinstall is dropped at a 13+ answer too, unless this session's server
    /// read says it is not a child's; when dropped, the guest minted below is a NEW user.
    func completeDeferredGuestProvisioningIfNeeded() async {
        await applyRecordedAgeAnswerToRestoredIdentity()

        guard AgeGateStore.shared.isResolved,
              let user = currentUser,
              user.firebaseUID == nil,
              isOnline else {
            return
        }
        try? await signInAnonymously()
    }

    /// FR-60(a) / FR-74(d′) spirit: drop a restored credential-less identity that the age
    /// answer just recorded does not own. LOCAL ONLY — the account may hold another person's
    /// data, and deleting it server-side is never this device's call.
    ///
    /// SRS L71 (item 15, owner 2026-12-14): an account the Keychain handed back after a
    /// reinstall (`AgeGateStore.isKeychainRestoredSession`) is dropped at a 13+ answer when
    /// the server marks it as a child's OR this session has no server answer ("unknown means
    /// treat as child and throw away"); it is KEPT when this session's server read says it is
    /// not a child's ("bring back the continue as guest"). The device cache never counts.
    /// A guest of THIS install is never marked, so it is kept.
    ///
    /// Called from every surface that presents the age screen. Three of them (legacy
    /// onboarding's `OnboardingContainerView`, `QuickSoloStartView` and `RootView`'s
    /// session-start ask) reach it through `completeDeferredGuestProvisioningIfNeeded`;
    /// `SignInView`'s in-form ask calls it directly, because that flow deliberately does not
    /// provision a guest.
    ///
    /// SRS L101 (2026-12-17): since then, an under-13 answer over a SIGNED-UP sign-in first
    /// ends that sign-in (`leaveCredentialedSessionKeepingUnder13Answer`). That path is a real
    /// sign-out, not local only: it releases the push token (a bounded network wait when the
    /// phone holds one).
    func applyRecordedAgeAnswerToRestoredIdentity() async {
        guard let firebaseUser = auth.currentUser else { return }
        let store = AgeGateStore.shared
        let uid = firebaseUser.uid
        // SRS L101 (owner 2026-12-17): an under-13 answer over a signed-up sign-in leaves it.
        if RestoredIdentityAgeAnswerPolicy.leavesCredentialedSession(
            category: store.category,
            isCredentialedSession: Self.isCredentialedSession(firebaseUser)
        ) {
            await leaveCredentialedSessionKeepingUnder13Answer()
            return
        }
        guard RestoredIdentityAgeAnswerPolicy.requiresLocalDetach(
            category: store.category,
            isAnonymousSession: Self.isUncredentialedSession(firebaseUser),
            isBoundToCurrentAnswer: store.isPendingDeclaration(userId: uid)
                || store.isDeclaredChildUserId(uid),
            isKeychainRestoredSession: store.isKeychainRestoredSession(uid),
            serverResolvedIsChild: RestoredIdentityAgeAnswerPolicy.serverAnswerForRestoredSession(
                thisSessionsRead: UserRepository.shared.isChildAccount(for: uid),
                hadNoServerRecordAtLaunch: store.keychainRestoredSessionHadNoServerRecord
            )
        ) else { return }

        let reason = RestoredIdentityAgeAnswerPolicy.detachReason(for: store.category)
        await detachAnonymousIdentityLocally(uid: uid, reason: reason)
    }

    /// SRS L101 (2026-12-17): the same leave once per process at app start, while onboarding
    /// is not finished. Called from `RootView`'s splash transition beside
    /// `clearUnboundAgeAnswerAtOnboardingStartIfNeeded`. The check is device-local and
    /// synchronous; only a phone in the leave state waits (for the sign-out).
    func leaveCredentialedSessionForStoredUnder13AnswerAtStartIfNeeded(hasCompletedOnboarding: Bool) async {
        guard let firebaseUser = auth.currentUser,
              RestoredIdentityAgeAnswerPolicy.leavesCredentialedSessionAtStart(
                  category: AgeGateStore.shared.category,
                  isCredentialedSession: Self.isCredentialedSession(firebaseUser),
                  hasCompletedOnboarding: hasCompletedOnboarding
              ) else { return }
        await leaveCredentialedSessionKeepingUnder13Answer()
    }

    /// SRS L101 (owner 2026-12-17, "under 13 answer = clear adult and child"): ends a
    /// signed-up sign-in on this phone and starts the clean local player, keeping the
    /// under-13 answer just given (`signOut()` clears it; the same carry as
    /// `signOutAndCreateAnonymous()`). Not through `signOutAndCreateAnonymous()`: that one
    /// ends by asking for a new guest account, and it makes no local player when none was
    /// loaded (first start offline). No account is made for the child, and the account's id
    /// is NOT marked as dropped (`markIdentityDetached`): its owner must be able to sign in
    /// again on this install.
    private func leaveCredentialedSessionKeepingUnder13Answer() async {
        let store = AgeGateStore.shared
        let answerToCarry = store.category
        let ageOutMarkerToCarry = store.ageOutYearMonth
        let homeRegionToCarry = store.homeRegionId
        let adultMonthToCarry = store.adultYearMonth
        let adultMonthSourceToCarry = store.adultYearMonthSource
        try? await signOut()
        // SRS L101 (2026-12-17): `signOut()` swallows a failed Firebase sign-out (rare, a
        // Keychain error) and still clears the answer. While the signed-up sign-in is still
        // live, the local row is not reset or made and no posture is applied; only the answer
        // is written back. That state (under-13 answer, live signed-up sign-in, onboarding not
        // finished) is the one the start check retries at the next start.
        if auth.currentUser != nil {
            if let answerToCarry, !store.isResolved {
                store.recordAnswer(answerToCarry, ageOutYearMonth: ageOutMarkerToCarry, homeRegionId: homeRegionToCarry, adultYearMonth: adultMonthToCarry, adultYearMonthSource: adultMonthSourceToCarry)
            }
            return
        }
        if currentUser != nil {
            try? resetLocalUserToGuest()
        } else {
            try? createFreshLocalGuestUser()
        }
        if let answerToCarry, !store.isResolved {
            store.recordAnswer(answerToCarry, ageOutYearMonth: ageOutMarkerToCarry, homeRegionId: homeRegionToCarry, adultYearMonth: adultMonthToCarry, adultYearMonthSource: adultMonthSourceToCarry)
        }
        // The child posture for the session that follows (no id, under-13 answer), as the
        // guest door does at its end.
        ChildSessionPostureCoordinator.shared.applyPostures(trigger: .identityTransition)
    }

    /// FR-60(c) EAGER detection (device pass 2026-08-16, bug 1). Verifies that the anonymous
    /// identity this session is running on still exists server-side, and detaches it the
    /// moment it is confirmed gone.
    ///
    /// Wave 1 only looked on identity EDGES — the auth-state bootstrap, share-code redemption,
    /// and Firebase's own force-sign-out. A captain's remove-and-delete produces none of them
    /// on the child's device: the account disappears while the app sits in the foreground, and
    /// the cached ID token keeps authenticating reads and writes for the rest of its hour.
    ///
    /// The window is self-sealing, which is what made it stick: the first self-doc write inside
    /// it (`saveUserDataToFirestore` from an avatar edit) RECREATES `users/{uid}` with
    /// `setData(merge: true)`, so the next launch's bootstrap reads `.present`, the detach never
    /// fires, and the device settles into a permanent half-state — a live-looking anonymous uid
    /// whose account is gone. Checking on foreground and on session restore closes it before a
    /// write can.
    ///
    /// Debounced, because `scenePhase` flips on every notification-centre pull. A read failure
    /// is never actionable (`.unknown`), so an offline foreground costs nothing but a no-op.
    func verifyAnonymousChildIdentityIfNeeded(force: Bool = false) async {
        // §3.1.1 item 7 (2026-08-28): converge residue from a prior detach that ran
        // without `modelContext` — checked before everything, because a wedged device
        // has no auth session and no verification to run, only state to finish tearing
        // down. Both callers of this method run after context exists, which is the
        // property the original detach lacked.
        await enforceDetachedIdentityResidueTeardownIfNeeded()

        // Device pass 2026-08-17 (bug 1): the no-session case is checked FIRST, because it used
        // to be the early return. `guard let firebaseUser = auth.currentUser else { return }`
        // reads as "nothing to verify", but a local player still naming a uid with no Auth
        // session is the one state that most needs settling — and the one neither this check
        // nor `releaseVanishedAnonymousIdentityIfNeeded` could ever reach after a relaunch.
        await settleSessionlessChildIdentityIfNeeded()

        guard let firebaseUser = auth.currentUser else { return }
        let uid = firebaseUser.uid
        let store = AgeGateStore.shared

        guard DetachedIdentityDetectionPolicy.requiresVerification(
            hasFirebaseUid: true,
            isAnonymousSession: Self.isUncredentialedSession(firebaseUser),
            wasDeclaredByThisDevice: store.isDeclaredChildUserId(uid),
            isAlreadyDetached: store.isIdentityDetached(uid),
            isOnline: isOnline
        ) else { return }

        if !force, let last = lastIdentityVerificationAt,
           Date().timeIntervalSince(last) < Self.identityVerificationDebounce {
            return
        }
        lastIdentityVerificationAt = .now

        let status = await selfUserDocumentStatus(userId: uid)
        guard DetachedIdentityDetectionPolicy.requiresDetach(
            isAnonymousSession: Self.isUncredentialedSession(firebaseUser),
            documentStatus: status,
            wasDeclaredByThisDevice: store.isDeclaredChildUserId(uid)
        ) else { return }

        await detachAnonymousIdentityLocally(uid: uid, reason: .serverDeletedIdentity)
    }

    /// §3.1.1 item 7 (2026-08-28, wedged-simulator forensics): the detach teardown is a
    /// STATE, not an event. The ratchet said "detached" while the row still carried the
    /// retired firebaseUID + activeFamilyId and the local family rows survived — because
    /// the original detach fired before `modelContext` existed and every row mutation
    /// was a silent `try?` no-op. Re-running the full teardown here is safe (all of it
    /// is idempotent: re-mark, sign-out already-signed-out, nil nils, purge empties) and
    /// converges the device no matter which build the one-shot originally fired on.
    private func enforceDetachedIdentityResidueTeardownIfNeeded() async {
        guard let user = currentUser else { return }
        let store = AgeGateStore.shared
        let candidates = [user.firebaseUID, user.id].compactMap { $0 }
        guard let retiredUid = candidates.first(where: { store.isIdentityDetached($0) }) else {
            return
        }
        let familyRowCount =
            (try? modelContext?.fetchCount(FetchDescriptor<Family>())) ?? 0
        guard DetachedIdentityDetectionPolicy.requiresResidueTeardown(
            isDetachedUid: true,
            rowFirebaseUidPresent: user.firebaseUID != nil,
            rowActiveFamilyIdPresent: user.activeFamilyId != nil,
            hasLocalFamilyRows: familyRowCount > 0
        ) else { return }

        // The sweep can run at bootstrap, before any ViewModel has injected contexts
        // into the social repositories — and their `deleteAllLocal` degrades to a
        // published-state-only reset without one, leaving the DISK rows to re-render
        // next launch. Wire this service's context in first so the purge is durable.
        if let context = modelContext {
            FamilyRepository.shared.setModelContext(context)
            InviteRepository.shared.setModelContext(context)
            FriendshipRepository.shared.setModelContext(context)
            TripInviteRepository.shared.setModelContext(context)
        }

        await detachAnonymousIdentityLocally(uid: retiredUid, reason: .residualStateAfterDetach)
    }

    /// Foreground checks must not turn a notification-centre pull into a Firestore read storm.
    private static let identityVerificationDebounce: TimeInterval = 30
    private var lastIdentityVerificationAt: Date?

    /// FR-60(c), third detection (device pass 2026-08-17, bug 1): the local player names a uid
    /// and Firebase Auth holds no session at all.
    ///
    /// Wave 1 detected the deletion on identity EDGES; wave 3b added an eager server read. Both
    /// need a session to look at. This state has none — Firebase force-signed-out the deleted
    /// anonymous account and the app was killed before `releaseVanishedAnonymousIdentityIfNeeded`
    /// could act, or that handler bailed on its own `let user = currentUser` pre-guard during the
    /// launch window. On the next launch `lastObservedAnonymousUid` is nil (this process never
    /// saw the signed-in event), so nothing arms, and the device settles into the hybrid that
    /// produced BOTH reported symptoms: `requiresProvisioning` reads `hasFirebaseUid: true` and
    /// skips the mint, so the consent exit answers "You are not signed in" to a child who cannot;
    /// and the uid never enters `detachedIdentityUserIds`, so every wave-3b write hold is inert.
    ///
    /// No network: an anonymous session has no credentials, so a lost one is lost permanently,
    /// and the `.server` self-read the other detector uses cannot even be authorized here.
    private func settleSessionlessChildIdentityIfNeeded() async {
        guard let user = currentUser, let uid = user.firebaseUID else { return }
        guard DetachedIdentityDetectionPolicy.requiresLocalOnlyDetach(
            hasLocalFirebaseUid: true,
            hasLiveAuthSession: auth.currentUser != nil,
            isRegisteredIdentity: !user.linkedPlatforms.isEmpty || user.email != nil,
            wasDeclaredByThisDevice: AgeGateStore.shared.isDeclaredChildUserId(uid)
        ) else { return }

        await detachAnonymousIdentityLocally(uid: uid, reason: .sessionLostBeforeRedemption)
    }

    /// The one teardown both zombie paths share: end the Auth session, retire the uid so no
    /// `users/{uid}` writer can address it again, and leave the device as an UNPROVISIONED
    /// local-first player.
    ///
    /// Local gameplay rows are deliberately untouched and `AppUser.id` deliberately keeps the
    /// retired uid, so `firebaseUID ?? id` still resolves every trip, discovery and XP row the
    /// player already has — and the next provisioning rebinds them onto the new uid through
    /// FR-60(d)'s existing pass. EXCEPT `IdentityDetachReason.startsFreshLocalIdentity`
    /// (SRS L71, a 13+ answer or a first-run Create Account over a Keychain-restored
    /// account; SRS L95, owner 2026-12-15, an under-13 answer over one too): those rows
    /// are not this player's, so the row gets a fresh local id and nothing of the old uid
    /// is rebound.
    /// The device ratchet (`declaredChildUserIds`, `ChildSignalCache`, the epoch answer) is
    /// preserved: the FR-60(c) cleanup preserves it deliberately, and
    /// nothing here is a correction.
    ///
    /// Deliberately logs NO analytics: both callers are child-session paths on a child's own
    /// device, which is the case the taxonomy must never carry (FR-21 / SRS §12).
    private func detachAnonymousIdentityLocally(uid: String, reason: IdentityDetachReason) async {
        // Re-entrancy guard: the `auth.signOut()` below fires the auth-state listener, whose
        // `releaseVanishedAnonymousIdentityIfNeeded` now routes back into this same teardown.
        // One settle per uid — the outer call finishes it.
        guard detachesInFlightUids.insert(uid).inserted else { return }
        defer { detachesInFlightUids.remove(uid) }

        AgeGateStore.shared.markIdentityDetached(userId: uid)
        // COPPA F-28 (FR-72(d)): a parent's deletion of the child's data reaches this device
        // here, not through `finalizeDeletedAccountLocally`, so the device analytics data
        // (and app-instance id) is reset on this path too. A reset, not a log.
        if reason == .serverDeletedIdentity {
            AnalyticsService.shared.resetAnalyticsData()
        }
        // Device pass 2026-08-16 (bug 1): the detach has to settle the WHOLE session, not
        // just the uid. A "waiting for your family's approval" flag that outlives the
        // identity it was recorded for is one half of a hybrid — the screen would keep
        // promising an answer from a captain who is looking at nothing.
        ChildRestrictedModeService.shared.clearFamilyApprovalPending()

        // R6: a detach ends the session too, so this device's token is invalidated first — even
        // when Auth no longer holds the session (the vanished and session-lost cases). LOCAL ONLY
        // like the rest of the detach: no `private/fcm` write is aimed at the detached account.
        // Item 38 (R1): messaging is held first; the posture applied at the end re-opens it.
        DeferredSDKStartupService.shared.holdMessagingForSessionEnd()
        FirebaseMessagingService.shared.releaseDeviceTokenForDetachedIdentity()

        do {
            try auth.signOut()
        } catch {
            #if DEBUG
            print("⚠️ Local detach sign-out failed for \(uid): \(error)")
            #endif
        }
        // The auth-state listener runs as its own MainActor task; let it settle before the
        // local user is put back into its unprovisioned shape, so its `isAuthenticated = false`
        // cannot land after this method's own state.
        await Task.yield()

        UserRepository.shared.clearEntitlementTags(for: uid)

        // `currentUser` is nil on the launch path (the auth listener reaches here before the
        // bootstrap publishes anyone), so the row is resolved by uid as well.
        let existingRow = currentUser ?? modelContext.flatMap { context in
            try? context.fetch(
                FetchDescriptor<AppUser>(
                    predicate: #Predicate<AppUser> { $0.id == uid || $0.firebaseUID == uid }
                )
            ).first
        }

        if let user = existingRow {
            user.firebaseUID = nil
            user.email = nil
            user.linkedPlatforms = []
            user.activeFamilyId = nil
            user.lastDateLoggedIn = nil
            user.needsSync = false
            user.lastUpdated = .now
            // Device pass 2026-08-17 (bug 3). A RESTORED identity's profile is not this
            // player's to keep. The launch bootstrap hydrates `users/{uid}` from the
            // Keychain-restored uid long before the age screen is shown, so by the time the
            // age answer (under-13, or since SRS L71 a 13+ answer or a first-run Create
            // Account over a Keychain-restored account) detaches that identity the
            // local row is already wearing the
            // other account's username and avatar — which is how a delete-and-reinstall came
            // back as the previous child's name with no way to challenge it. Dropping the uid
            // and keeping the name is exactly the hybrid FR-60(a) exists to prevent; the
            // sanctioned recovery for a real account is FR-84's parent-issued transfer code.
            //
            // The deleted-account detaches do the opposite, deliberately: there the row IS
            // this player's, and their profile and history stay untouched.
            if reason.discardsInheritedProfile {
                Self.discardInheritedProfile(of: user)
            }
            // SRS L71 (item 15, owner 2026-12-14): a 13+ answer, or a first-run Create
            // Account, over a Keychain-restored account starts a NEW user. SRS L95 (owner
            // 2026-12-15): so does an under-13 answer over one; a child again after a
            // reinstall is always a new child. Same reassignment
            // as `resetLocalUserToGuest()`: an id equal to the old uid stays addressable by peer-cache upserts, and it is the
            // "from" of the next rebind (`signInAnonymously`'s `previousLocalId`,
            // `createAccount`'s `previousPlayIdentity`), which would carry the old account's
            // local rows onto the new user. With a fresh id those rows are left behind.
            if reason.startsFreshLocalIdentity {
                user.id = UUID().uuidString
                user.lastLoginLocation = []
            }
            // SRS L97 (owner 2026-12-15): every kept row is tied to this phone, whatever the
            // reason. A row the launch hydrated from `users/{uid}` has no device identifier
            // (the server record never holds one), and the next start with no sign-in looks
            // the player up by device identifier only, so it would make a second row.
            Self.bindKeptRowToThisDevice(user, in: modelContext)
            try? modelContext?.save()
            currentUser = user
            isAuthenticated = true
        } else {
            // Nothing local to keep (reinstall): start the unprovisioned local-first session
            // the FR-60 model expects instead of leaving the app with no user at all.
            try? createFreshLocalGuestUser()
        }

        // §3.1.1 item 7 (2026-08-28, owner device pass): the row reset above is not
        // enough — the local FAMILY projection and every uid-keyed cloud listener
        // survive it, so the app kept rendering "part of the team" from local rows and
        // re-bouncing dead-uid channels off rules, launch after launch. The projections
        // and channels die WITH the identity; gameplay rows stay (FR-28h).
        LocalUserDataPurgeService.shared.purgeSocialStateForDetachedIdentity()

        #if DEBUG
        print("F-18: detached local identity \(uid) (\(reason))")
        #endif
        ChildSessionPostureCoordinator.shared.applyPostures(trigger: .identityTransition)
    }

    /// The dropped account's profile fields that the launch hydrated onto the local row
    /// (`IdentityDetachReason.discardsInheritedProfile`). A static seam so the reset is
    /// unit-tested without Firebase Auth.
    ///
    /// SRS L95 (owner 2026-12-15): a phone run showed the hydrated `createdAt` uploaded
    /// under the NEW account (four accounts on one phone, one date); the other fields below
    /// are the dropped account's too, so none of them may stay on the row.
    static func discardInheritedProfile(of user: AppUser, now: Date = .now) {
        let deviceId = DeviceIdentifier.getDeviceIdentifier()
        user.userName = DeviceIdentifier.generateDefaultUsername(deviceId: deviceId)
        user.isUsernameManuallyChanged = false
        user.avatarId = AvatarCatalog.randomGuestAvatarId()
        user.userImageURL = nil
        user.firstName = nil
        user.lastName = nil
        user.phoneNumber = nil
        user.createdAt = now
        user.wasEverInFamily = false
        user.equippedLicenseCosmeticId = nil
        user.equippedBadgeId = nil
        user.equippedRingId = nil
        user.equippedAvatarVariantId = nil
        user.isEmailPublic = false
        user.isPhonePublic = false
        user.isRetiredGeneral = false
        user.friendCount = 0
    }

    /// The local row a drop keeps gets this phone's device identifier, so the launch lookup
    /// with no sign-in (`initializeAuthState`, `deviceIdentifier == deviceId`) finds it again.
    /// A static seam so it is unit-tested without Firebase Auth. Local only: the field is
    /// never uploaded.
    ///
    /// SRS L97 (owner 2026-12-15): a simulator run showed a child dropped after a reinstall
    /// come back at the next start as a new name and avatar with "No trips yet".
    ///
    /// Not when ANOTHER row already holds this phone's identifier (a child's account that
    /// was moved onto a signed-up adult's phone and moved away again: the adult's row is
    /// kept beside the child's). The launch lookup takes the first match with no order, so
    /// two rows under one identifier would let it pick either; the row it found before
    /// this change stays the one it finds.
    static func bindKeptRowToThisDevice(
        _ user: AppUser,
        in modelContext: ModelContext?,
        deviceId: String = DeviceIdentifier.getDeviceIdentifier()
    ) {
        let keptRowId = user.id
        let otherHolders = (try? modelContext?.fetchCount(
            FetchDescriptor<AppUser>(
                predicate: #Predicate<AppUser> {
                    $0.deviceIdentifier == deviceId && $0.id != keptRowId
                }
            )
        )) ?? 0
        guard otherHolders == 0 else { return }
        user.deviceIdentifier = deviceId
    }

    /// SRS L103 (owner 2026-12-17, "major breakage"): clears this phone's device identifier on
    /// every row other than `user`, so `bindKeptRowToThisDevice` can then tie `user`. Only for
    /// `resetLocalUserToGuest`: a sign-in to an existing account made earlier in the same first
    /// run left the first guest row holding the identifier, and the next start with no sign-in
    /// showed that empty guest instead of the player who left the sign-in. Local only: the field
    /// is never uploaded. The drop path does not call it.
    static func releaseThisDeviceFromOtherRows(
        keeping user: AppUser,
        in modelContext: ModelContext?,
        deviceId: String = DeviceIdentifier.getDeviceIdentifier()
    ) {
        let keptRowId = user.id
        let otherHolders = (try? modelContext?.fetch(
            FetchDescriptor<AppUser>(
                predicate: #Predicate<AppUser> {
                    $0.deviceIdentifier == deviceId && $0.id != keptRowId
                }
            )
        )) ?? []
        for other in otherHolders {
            other.deviceIdentifier = nil
        }
    }

    /// The bootstrap read's outcome, in the vocabulary the detach decision speaks. A FAILED
    /// read is `.unknown`, never absence — an offline relaunch must never cost a live account
    /// its session.
    private static func selfDocumentStatus(
        for load: AuthProfileSyncPolicy.DocumentLoadStatus
    ) -> DetachedIdentityDetectionPolicy.SelfDocumentStatus {
        switch load {
        case .found: return .present
        case .notFound: return .confirmedAbsent
        case .failed: return .unknown
        }
    }

    /// Fresh SERVER read of the caller's own `users/{uid}`, reduced to the states the
    /// detach decision needs. `.server` on purpose: the offline cache would happily report a
    /// document that the server deleted, and a stale "present" is the failure this whole
    /// guard exists to end. A read failure is `.unknown` (never actionable) — EXCEPT when
    /// the follow-up probe gets a definitive death verdict from the Auth server.
    private func selfUserDocumentStatus(
        userId: String
    ) async -> DetachedIdentityDetectionPolicy.SelfDocumentStatus {
        guard isOnline else { return .unknown }
        do {
            let snapshot = try await db.collection("users").document(userId)
                .getDocument(source: .server)
            return snapshot.exists ? .present : .confirmedAbsent
        } catch {
            #if DEBUG
            print("⚠️ Self user-document read failed for \(userId): \(error)")
            #endif
            // §3.1.1 item 7 (2026-08-28, owner device pass): once a server-deleted
            // identity's JWT lapses, EVERY doc read lands here — the SDK's silent token
            // refresh fails against the Auth server and surfaces as a read failure
            // indistinguishable from a network blip, so `.unknown` becomes a permanent
            // limbo that relaunch cannot escape. The probe asks the Auth server directly;
            // only its definitive death codes act, so offline still reads `.unknown`.
            if auth.currentUser?.uid == userId, await confirmedIdentityDeathBySelfProbe() {
                return .deadIdentity
            }
            return .unknown
        }
    }

    /// Forces a token refresh and answers whether the Auth server DEFINITIVELY declared
    /// the current identity dead. Unlike the stateless ID-token JWT (which authenticates
    /// for its remaining hour after a server-side deletion), a refresh consults the Auth
    /// server itself. False on success and on anything network-shaped — the `.unknown`
    /// discipline, applied to the probe.
    private func confirmedIdentityDeathBySelfProbe() async -> Bool {
        guard let firebaseUser = auth.currentUser else { return false }
        do {
            _ = try await firebaseUser.getIDTokenResult(forcingRefresh: true)
            return false
        } catch {
            let nsError = error as NSError
            return IdentityRefreshVerdict.isDefinitiveIdentityDeath(
                domain: nsError.domain,
                code: nsError.code
            )
        }
    }

    /// F-6 (FR-27): binds the current epoch's under-13 answer to `flowUid` — a uid this
    /// flow just created or upgraded — and delivers `declareChildRegistration`.
    /// EVERY uid an under-13 epoch provisions is bound, so a second provisioning inside
    /// one epoch cannot slip through undeclared. Binding is scoped to the CURRENT
    /// epoch's answer, so a stored answer still cannot declare a pre-existing account
    /// (incident-1 regression).
    /// - Returns: false while a declaration for `flowUid` is still outstanding (the
    ///   caller must hold that uid's first profile write).
    private func ensureFlowChildDeclaration(flowUid: String) async -> Bool {
        let store = AgeGateStore.shared
        guard store.bindAndCheckDeclarationOutstanding(forFlowUserId: flowUid) else { return true }
        guard isOnline, auth.currentUser?.uid == flowUid else { return false }
        do {
            try await UserRepository.shared.declareChildRegistration()
            store.markChildDeclarationSent(userId: flowUid)
            return true
        } catch {
            #if DEBUG
            print("⚠️ declareChildRegistration failed; profile write stays held: \(error)")
            #endif
            return false
        }
    }

    /// SRS L125 v2 (owner 2026-12-22): the teen twin of `ensureFlowChildDeclaration`. Sends
    /// the 13-to-17 answer bound to `flowUid` at sign-up (`AgeGateStore.bindTeenDeclaration`)
    /// once. A pre-existing account is never bound, so a stored answer never declares it.
    /// The profile write is not held. The send and the reply are `TeenAgeRecordSync`'s
    /// (it also sends again at the next start while the declaration has not landed).
    private func ensureFlowTeenDeclaration(flowUid: String) async {
        guard AgeGateStore.shared.pendingTeenDeclaration(forUserId: flowUid) != nil else { return }
        guard isOnline, auth.currentUser?.uid == flowUid else { return }
        await TeenAgeRecordSync.shared.declarePending(uid: flowUid)
    }

    /// F-18 (FR-60(b)/(d)): moves local play history from the device-local play identity onto
    /// the uid that has just been minted. Best-effort by design — a failure here must not
    /// abort provisioning, because an un-provisioned child cannot seek consent at all, and a
    /// history that stayed under the old id is recoverable while a blocked consent path is
    /// not. Logged loudly in DEBUG.
    private func rebindLocalPlayIdentity(from previousUserId: String, to newUserId: String) {
        guard LocalPlayIdentityRebindPolicy.shouldRebind(
            previousUserId: previousUserId,
            newUserId: newUserId
        ) else { return }
        // §3.1.1 item 15: the celebration marks are UserDefaults keyed by uid, so they are orphaned
        // by the rebind the same way the streak is — and an orphaned mark means the rank banner and
        // the unlock popups the player already saw replay under the new uid. Deliberately ABOVE the
        // `do`: it depends on nothing SwiftData does, and the one failure that matters (the
        // `rebindLocalPlayIdentity` throw, e.g. `noModelContext`) would otherwise skip it and leave
        // exactly the orphaned marks this line exists to prevent. Moving marks is harmless.
        RewardDeliveryOutbox.shared.rebind(from: previousUserId, to: newUserId)
        // SRS L108 part 6: the per-trip settings (UserDefaults keyed by trip and player id) follow
        // the player the same way, so a trip made with a switch off keeps it under the new id.
        TripParticipantPrefsStore.shared.rebind(from: previousUserId, to: newUserId)
        AvatarCustomizationStore.shared.rebind(from: previousUserId, to: newUserId)
        AppBackgroundStore.shared.rebind(from: previousUserId, to: newUserId)
        do {
            // Same `ModelContext` this service saves the `AppUser` through, so the rebind and
            // the identity swap share one transaction boundary — and so the rebind still
            // works on paths that run before `RootView` has wired the repositories.
            if let modelContext {
                LocalPlayIdentityRepository.shared.setModelContext(modelContext)
            }
            let summary = try LocalPlayIdentityRepository.shared.rebindLocalPlayIdentity(
                from: previousUserId,
                to: newUserId
            )
            ReturnStreakService.shared.rebindLocalState(from: previousUserId, to: newUserId)
            #if DEBUG
            print("F-18: rebound \(summary.totalRowsRewritten) local rows onto \(newUserId)")
            #endif
        } catch {
            #if DEBUG
            print("⚠️ F-18: local play identity rebind failed: \(error)")
            #endif
        }
    }

    /// F-18 (FR-60(b)) — the ONE provisioning moment for an under-13 player.
    ///
    /// Share-code entry is the act of seeking parental consent, so it is the only place a
    /// child acquires a backend identity. Runs FR-60(b)'s sequence in order:
    ///
    ///   mint anonymous uid → bind (before `currentUser` publishes) → declareChildRegistration
    ///
    /// and leaves `redeemShareCode` to the caller, which must run LAST. `signInAnonymously`
    /// owns the first three steps and already enforces FR-27's bind-before-publish ordering;
    /// this method exists to name the moment, pass the consent-seeking override, and refuse to
    /// hand back a uid whose declaration never landed.
    ///
    /// - Throws: `AuthError.offline` when there is no network (the code cannot be redeemed
    ///   offline either), and `AuthError.childDeclarationPending` when the uid was minted but
    ///   `declareChildRegistration` did not land. The uid stays BOUND in that case — its
    ///   profile write is held by `UserDocumentWritePolicy`, so no flagless `users/{uid}` can
    ///   appear — and a retry re-enters `ensureFlowChildDeclaration` for the same uid.
    ///   Redemption must not proceed: the server carve-out admits an anonymous caller only on
    ///   a declared `isChildAccount`, and a captain approving an undeclared account would
    ///   admit a child as an adult.
    func provisionIdentityForConsentSeekingRedemptionIfNeeded() async throws {
        guard currentUser != nil else { throw AuthError.noUser }
        let store = AgeGateStore.shared

        // Device pass 2026-08-17 (bug 1), ahead of the server-verified guard below because it
        // needs no network and the server read below cannot succeed in this state anyway (no
        // session ⇒ no token ⇒ rules refuse ⇒ `.unknown` ⇒ no detach ⇒ the skip below wins).
        // A uid with no Auth session behind it is not an identity, it is the residue of one.
        await settleSessionlessChildIdentityIfNeeded()

        // FR-60(c) zombie guard, BEFORE the "already has a uid ⇒ skip" shortcut below.
        // A declined or removed-and-deleted child still holds the dead uid in the Keychain,
        // and skipping on its strength is what made every subsequent share code fail as
        // "unregistered". Verified against a fresh SERVER read; an unreadable server leaves
        // the session exactly as it was.
        if let existingUid = currentUser?.firebaseUID,
           ChildConsentRedemptionPolicy.requiresIdentityVerification(
               hasFirebaseUid: true,
               category: store.category
           ) {
            let status = await selfUserDocumentStatus(userId: existingUid)
            if DetachedIdentityDetectionPolicy.requiresDetach(
                isAnonymousSession: isAnonymousUser,
                documentStatus: status,
                wasDeclaredByThisDevice: store.isDeclaredChildUserId(existingUid)
            ) {
                await detachAnonymousIdentityLocally(uid: existingUid, reason: .serverDeletedIdentity)
            }
        }

        // Everything above this line can END THE SESSION, and the decision below has to be
        // taken on the session that exists NOW. That is not defensive coding: the read above
        // is the attempt's first network I/O, so it is precisely where a remove-and-delete
        // shows itself — the deleted anonymous user's token refresh fails, Firebase
        // force-signs-out underneath us, and the read comes back `.unknown` (so no detach
        // fires) leaving a uid whose session is gone. Re-reading `currentUser` and
        // `auth.currentUser` here is what stops that from being read as "nothing to do".
        try await resolveConsentSeekingIdentity(store: store)
    }

    /// The consent exit's identity decision, applied. One `switch` over
    /// `ChildConsentRedemptionPolicy.Resolution`, so the rule lives in a pure policy a test can
    /// enumerate and this method is only its effects.
    ///
    /// FR-26/FR-28f (device pass 2026-08-17, wave 8) — WHY THIS IS A SWITCH AND NOT A GUARD.
    /// The old shape was `guard requiresProvisioning else { assert-session; publish; return }`,
    /// which has exactly one dead end in it and a sticky post-revocation child walks straight
    /// into it: they hold a uid, so the mint is skipped; if the session behind that uid is gone
    /// the assert throws `child_gate.join.setup_incomplete`; and NOTHING in the method could
    /// then mint, because the only mint sat behind the `requiresProvisioning` guard that had
    /// already sent them here. Same error on every code, forever, worded as though a retry
    /// would help. FR-26 names re-admission as one of the two exits this population must always
    /// have, so a terminal state on it is a contract violation, not a papercut.
    private func resolveConsentSeekingIdentity(store: AgeGateStore) async throws {
        // Read the classification ONCE, here, while the uid is still on the row. It is
        // uid-bound — `childSessionState` resolves the server signal through
        // `currentUser?.firebaseUID` — so re-reading it after a detach would ask about a
        // session that no longer names anyone and get `.notChild` back. Carrying the value
        // forward is what lets the recovery below still know it is serving a child.
        let isChildSession = ChildRestrictedModeService.shared.isChildAccountSession
        let resolution = ChildConsentRedemptionPolicy.resolution(
            hasFirebaseUid: currentUser?.firebaseUID != nil,
            hasLiveAuthSession: auth.currentUser != nil,
            isChildSession: isChildSession,
            category: store.category
        )

        switch resolution {
        case .passThrough:
            return

        case .redeemWithExistingIdentity:
            // Device pass 2026-08-17 (captain report: "Pending Users has no user info").
            //
            // The child ALREADY has a uid, so this path skips the one write FR-60(b) sanctions.
            // `UnconsentedChildCloudWritePolicy` holds every ordinary profile write for an
            // unconsented child, so a child who provisioned in an EARLIER session and enters a
            // code now would reach the captain with a `users/{uid}` carrying no `userName` and
            // no `avatarId`.
            //
            // That is not cosmetic. `respondToFamilyInvite_UserStep` takes ONE read of this
            // document and uses it twice: FR-86's identity stamp on the pending row, and FR-88's
            // pending-state stamp written back. `buildPendingRequestIdentity` omits absent
            // fields, so the row is stamped with nothing and the captain is asked to affirm
            // "I am THIS CHILD's parent or legal guardian" about a bare uid — the exact thing
            // FR-86 exists to prevent.
            await publishConsentSeekingProfileIfNeeded()

        case .settleThenProvision:
            guard let staleUid = currentUser?.firebaseUID else { return }
            // The scope widens here, deliberately, and only here.
            // `settleSessionlessChildIdentityIfNeeded` restricts itself to
            // `declaredChildUserIds` because it runs unprompted on every foreground and must
            // never settle an adult's session out from under them. At the consent exit we are
            // already inside a child session that is actively asking to join a family, and the
            // fact in hand is not in doubt: an ANONYMOUS Auth session has no credentials, so
            // one that is gone is gone permanently. A sticky child whose declaration this
            // device never recorded — declared on another device, or a reinstall that kept the
            // Keychain uid and lost UserDefaults — is exactly the child the narrower scope was
            // stranding.
            guard let user = currentUser, user.linkedPlatforms.isEmpty, user.email == nil else {
                // A registered identity can sign back in; its uid is not residue. Nothing to
                // settle, and nothing this method can do — the exit's ordinary gates apply.
                return
            }
            await detachAnonymousIdentityLocally(uid: staleUid, reason: .sessionLostBeforeRedemption)
            try await provisionFreshConsentSeekingIdentity(store: store, isChildSession: isChildSession)

        case .provision:
            try await provisionFreshConsentSeekingIdentity(store: store, isChildSession: isChildSession)
        }
    }

    /// FR-60(b)'s mint → bind → declare, plus the two post-conditions the caller depends on.
    ///
    /// - Parameter isChildSession: captured by the caller BEFORE any detach, for the reason
    ///   given there — after the settle there is no uid left to classify.
    private func provisionFreshConsentSeekingIdentity(
        store: AgeGateStore,
        isChildSession: Bool
    ) async throws {
        guard isOnline else { throw AuthError.offline }

        // FR-27 forbids minting without an answer for the epoch, and `bindPendingDeclaration`
        // refuses to bind one — so a child whose epoch answer was cleared (reinstall, hard
        // reset, post-deletion) could not be re-provisioned at all, and the mint's own gate
        // would refuse them. Both failure modes end in a locked-out child: no uid, no
        // declaration, no way into a family.
        //
        // Re-asserting the answer is the protective direction and nothing else. This is NOT the
        // incident-1 shape ("a stored answer declares a pre-existing account") — it is the
        // opposite: the session is ALREADY known to be a child (`isChildAccountSession`, which
        // needs server truth or this device's own declared lineage), no account exists yet, and
        // the answer is what makes the uid we are about to create bindable and declarable.
        // `recordAnswer` never downgrades, so it cannot erase anything.
        if isChildSession, store.category != .under13 {
            store.recordAnswer(.under13)
        }

        try await signInAnonymously(isConsentSeekingRedemption: true)

        let uid = currentUser?.firebaseUID
        guard ChildConsentRedemptionPolicy.mayRedeem(
            hasFirebaseUid: uid != nil,
            isDeclarationOutstanding: store.isPendingDeclaration(userId: uid)
        ) else {
            throw AuthError.childDeclarationPending
        }
        try assertConsentExitSessionReady()
    }

    /// Publishes an already-provisioned consent-seeking child's profile inside FR-60(b)'s
    /// sanctioned window — the mint path's missing twin for a uid that already existed.
    /// Nothing new reaches the server: it is the identical `saveUserDataToFirestore` the mint
    /// would have performed, just for the child who did not need minting.
    ///
    /// Best-effort: a failure must not block the consent exit. The child's route into a family
    /// is worth more than a name on a pending row.
    private func publishConsentSeekingProfileIfNeeded() async {
        guard isOnline,
              let user = currentUser,
              let uid = user.firebaseUID,
              auth.currentUser != nil,
              ChildRestrictedModeService.shared.isRestrictedUnconsentedChild else {
            return
        }
        // Enrol only — `withConsentSeekingRedemption` closes the window when the whole attempt
        // ends. Closing it here (the wave-7 shape) shut it before the redeem call it exists to
        // serve, which is why widening the exemption alone was never going to be the fix.
        AgeGateStore.shared.beginConsentSeeking(userId: uid)
        try? await saveUserDataToFirestore(user)
    }

    /// FR-60(b)/(d) + FR-26: runs one whole share-code attempt inside the consent-seeking
    /// window — provision (or recover) the identity, then `body`, which is the redeem call.
    ///
    /// The window is what `UnconsentedChildCloudWritePolicy` opens on, and its meaning is
    /// **"this child is pursuing admission right now"**. That is a property of the ATTEMPT, so
    /// it is scoped to the attempt: both consent-exit surfaces call this instead of pairing
    /// `provision…()` with a bare redeem, and neither can forget to close it.
    ///
    /// Closing with `endAllConsentSeeking()` is deliberate — the uid can CHANGE mid-attempt
    /// (settle → fresh mint), and closing "the uid we opened with" would leave the other one
    /// latched open for the life of the process, which is the cloud-footprint bug again.
    @discardableResult
    func withConsentSeekingRedemption<T>(_ body: () async throws -> T) async throws -> T {
        let store = AgeGateStore.shared
        if let uid = currentUser?.firebaseUID {
            store.beginConsentSeeking(userId: uid)
        }
        defer { store.endAllConsentSeeking() }

        try await provisionIdentityForConsentSeekingRedemptionIfNeeded()

        if let uid = currentUser?.firebaseUID {
            store.beginConsentSeeking(userId: uid)
        }
        return try await body()
    }

    // MARK: - Device transfer adoption (FR-84 / F-41)

    /// Adopt a consented child's EXISTING account on this device, using a code their guardian
    /// minted. Returns the adopted uid.
    ///
    /// This is the sanctioned recovery `detachAnonymousIdentityLocally`'s comment has pointed
    /// at since F-18 — the answer to "a new device strands the account permanently" — and it is
    /// the only place in the app that acts on a custom token.
    ///
    /// ORDER IS LOAD-BEARING, and every step below is a hazard this app has already been bitten
    /// by once:
    ///
    ///  1. REDEEM INSIDE `withConsentSeekingRedemption`. Under FR-60 this device is a
    ///     local-first child with no Firebase account, and the callable needs one; that wrapper
    ///     is the mint→bind→declare sequence, reused rather than restated. The provisional uid
    ///     it creates is thrown away server-side by the transfer itself.
    ///  2. WRITE THE LOCAL CHILD EVIDENCE **BEFORE** SIGNING IN. Firebase fires the auth-state
    ///     listener the instant the custom token lands, and `loadUserFromFirebase` refuses any
    ///     uid in `detachedIdentityUserIds` outright, while the next launch would run
    ///     `RestoredIdentityAgeAnswerPolicy` over an anonymous-shaped session under an under-13
    ///     answer that does not own it — the one detach reason that also WIPES the profile.
    ///     Landing the bookkeeping first is the same "bind before publishing" invariant
    ///     `signInAnonymously` states at its own mint, for the same reason.
    ///  3. CLAIM THE UID against the listener while the local row is repointed, exactly as
    ///     `signInAnonymously` and `bindLocalIdentityToRegisteredAccount` do — otherwise the
    ///     bootstrap builds a SECOND `AppUser` and the device ends up with two rows for one
    ///     player (owner device pass 2026-08-15).
    ///  4. HYDRATE FROM THE CLOUD, NEVER PUSH TO IT. The local row here wears this device's
    ///     generated guest name; the child's real username and avatar live in
    ///     `users/{childUid}`. Calling `saveUserDataToFirestore` anywhere in this flow would
    ///     overwrite a real child's profile with a throwaway one — the transfer's most
    ///     expensive possible bug, and the exact inverse of the FR-60(a) discard.
    ///
    /// Emits NO analytics: this surface exists only on a child's device (FR-21). The guardian's
    /// side is where the typed event belongs.
    @discardableResult
    func adoptTransferredChildIdentity(code: String) async throws -> String {
        guard isOnline else { throw AuthError.offline }

        // The session about to be REPLACED decides the shape of the adoption. A registered adult
        // setting up a hand-me-down phone from their own account (owner ruling 2, 2026-09-09)
        // keeps everything that is theirs: no provisional mint, no local-play rebind, no
        // repointed row — the ordinary bootstrap inserts the child's real profile as its own
        // row. A local-first child's device goes through the consent-seeking wrapper exactly as
        // before, and its own row becomes the child's.
        let preRedeemSession = auth.currentUser
        let preRedeemSessionIsRegistered = preRedeemSession.map {
            Self.isCredentialedSession($0)
        } ?? false
        DeviceTransferDiagnostics.log(
            "adopt: start session=\(Self.describeSession(preRedeemSession)) registered=\(preRedeemSessionIsRegistered) "
            + "localRow=\(currentUser.map { "\($0.id.prefix(8))/\($0.firebaseUID?.prefix(8) ?? "-") name=\($0.userName) family=\($0.activeFamilyId ?? "-")" } ?? "nil")"
        )

        let transfer: (customToken: String, childUserId: String, familyId: String)
        do {
            if preRedeemSessionIsRegistered {
                transfer = try await FamilyRepository.shared.redeemDeviceTransferCode(code: code)
            } else {
                transfer = try await withConsentSeekingRedemption {
                    try await FamilyRepository.shared.redeemDeviceTransferCode(code: code)
                }
            }
        } catch {
            DeviceTransferDiagnostics.log("adopt: redeem FAILED — \(error)")
            throw error
        }
        let childUserId = transfer.childUserId
        DeviceTransferDiagnostics.log(
            "adopt: redeemed → child=\(childUserId.prefix(8)) family=\(transfer.familyId.prefix(8)) sessionNow=\(Self.describeSession(auth.currentUser))"
        )

        // Already signed in as this child — the code was spent, but there is nothing to move.
        // Running the adoption anyway would sign the device out of the session it is holding.
        guard DeviceTransferAdoptionPolicy.mayAdopt(
            transferredUserId: childUserId,
            currentUserId: auth.currentUser?.uid
        ) else {
            DeviceTransferDiagnostics.log("adopt: already this child — nothing to move")
            return childUserId
        }

        // The play identity the device holds NOW. Captured here, after the wrapper above may have
        // minted the provisional uid and rebound local play onto it — an earlier capture named
        // an id no row carried any more, so the rebind below moved nothing.
        let previousPlayIdentity = currentUser.map { $0.firebaseUID ?? $0.id }

        // Step 2 — before any await that could let the listener see the new uid.
        AgeGateStore.shared.adoptTransferredChildIdentity(userId: childUserId)

        // Step 3.
        uidsBeingProvisionedLocally.insert(childUserId)
        var stillClaimed = true
        defer { if stillClaimed { uidsBeingProvisionedLocally.remove(childUserId) } }

        let adopted: User
        do {
            // R6: the session about to be replaced — a registered adult's, on a hand-me-down
            // phone — must not keep routing that adult's notifications to the child's device.
            adopted = try await replacingSession(knownIncomingUid: childUserId) {
                try await auth.signIn(withCustomToken: transfer.customToken).user
            }
        } catch {
            DeviceTransferDiagnostics.log("adopt: custom-token sign-in FAILED — \(error)")
            throw error
        }
        DeviceTransferDiagnostics.log("adopt: signed in as \(Self.describeSession(adopted))")

        // FR-60(b)/(d): carry whatever this device played locally before the transfer onto the
        // adopted uid, so the child's own trips and XP are not filtered out the moment a view
        // re-reads `firebaseUID ?? id`. Same call, same reason, as the anonymous mint — and
        // never for a registered adult's own play.
        if let previousPlayIdentity,
           DeviceTransferAdoptionPolicy.rebindsLocalPlay(
               preRedeemSessionIsRegistered: preRedeemSessionIsRegistered,
               previousPlayIdentity: previousPlayIdentity,
               adoptedUserId: childUserId
           ) {
            rebindLocalPlayIdentity(from: previousPlayIdentity, to: childUserId)
        }

        if !preRedeemSessionIsRegistered, let modelContext, let localUser = currentUser {
            if localUser.id != childUserId {
                localUser.localIDBeforeFirebase = localUser.id
                localUser.id = childUserId
            }
            localUser.firebaseUID = childUserId
            // Deliberately NOT `needsSync = true`: a sync would push this row's throwaway
            // profile over the child's real one. The hydrate below is the only direction of
            // travel this flow permits.
            localUser.needsSync = false
            localUser.lastUpdated = .now
            try? modelContext.save()
            currentUser = localUser
            isAuthenticated = true
            DeviceTransferDiagnostics.log("adopt: local row repointed to \(childUserId.prefix(8))")
        } else {
            DeviceTransferDiagnostics.log("adopt: registered session — the adult's row is left alone; bootstrap inserts the child's")
        }

        uidsBeingProvisionedLocally.remove(childUserId)
        stillClaimed = false

        // Step 4 — the ordinary bootstrap, which reads `users/{childUid}` and merges the real
        // profile back onto the row (or inserts it, for a registered adult's device). It also
        // refuses detached uids, which is why step 2 had to release the ratchet first.
        await loadUserFromFirebase(adopted)
        DeviceTransferDiagnostics.log(
            "adopt: after hydrate currentUser=\(currentUser.map { "\($0.id.prefix(8)) name=\($0.userName) family=\($0.activeFamilyId ?? "-")" } ?? "nil") authenticated=\(isAuthenticated)"
        )

        // The device now hosts a child. Re-run the seam so ads, purchases, location and the
        // unmanaged-exit gates all re-derive before anything renders.
        ChildSessionPostureCoordinator.shared.applyPostures(trigger: .identityTransition)

        #if DEBUG
        print("F-41: adopted transferred child identity \(childUserId)")
        #endif

        return childUserId
    }

    private static func describeSession(_ user: User?) -> String {
        guard let user else { return "none" }
        return "\(user.uid.prefix(8)) anonymous=\(user.isAnonymous) providers=\(user.providerData.count)"
    }

    /// The post-condition `provisionIdentityForConsentSeekingRedemptionIfNeeded` owes its
    /// callers: after it returns, a child session HAS a live Firebase session.
    ///
    /// FR-60(b)'s ordering (provision → bind → declare → validate → redeem) was previously
    /// carried by nothing but a comment at two call sites, and `signInAnonymously` swallows a
    /// failed mint by design (it must not break local play). So "provisioned" and "returned
    /// without throwing" were not the same thing, and the gap surfaced two layers away as an
    /// adult-shaped rejection. Adults are untouched: an adult guest legitimately reaches the
    /// exit without a session and is still refused there, by the gate, as before.
    private func assertConsentExitSessionReady() throws {
        guard auth.currentUser == nil else { return }
        guard ChildRestrictedModeService.shared.isChildAccountSession else { return }
        throw AuthError.childDeclarationPending
    }

    /// Inserts a new local guest `AppUser` with device default username. Does not touch Auth.
    private func createFreshLocalGuestUser() throws {
        guard let modelContext = modelContext else {
            throw AuthError.noModelContext
        }

        let deviceId = DeviceIdentifier.getDeviceIdentifier()
        let defaultUsername = DeviceIdentifier.generateDefaultUsername(deviceId: deviceId)

        let localID = UUID().uuidString
        let newUser = AppUser(
            id: localID,
            userName: defaultUsername,
            deviceIdentifier: deviceId,
            isUsernameManuallyChanged: false,
            needsSync: true
        )
        let randomAvatarId = AvatarCatalog.randomGuestAvatarId()
        newUser.avatarId = randomAvatarId

        modelContext.insert(newUser)
        try modelContext.save()

        currentUser = newUser
        isAuthenticated = true
    }

    // MARK: - Anonymous Authentication

    /// Sign in anonymously (creates Firebase anonymous account and links to local user)
    ///
    /// - Parameter isConsentSeekingRedemption: F-18 (FR-60(b)). The ONE caller allowed to
    ///   provision an under-13 identity — share-code entry, which is the act of seeking
    ///   parental consent. Every other caller leaves it false and an under-13 epoch stays
    ///   local-only, with no Firebase account and no `users/{uid}` document.
    func signInAnonymously(isConsentSeekingRedemption: Bool = false) async throws {
        guard let modelContext = modelContext,
              let localUser = currentUser else {
            throw AuthError.noUser
        }

        // If user already has firebaseUID, don't create new anonymous account
        if localUser.firebaseUID != nil {
            return
        }

        // F-6 (FR-27, identity-epoch rule): a NEW anonymous uid is never created
        // without an age answer for the current epoch — first launch and post-sign-out
        // guest rebirth alike. The gate UI re-invokes provisioning after the answer.
        //
        // F-18 (FR-60(a)): and an under-13 answer no longer provisions at all. This is the
        // single choke point all five provisioning call sites funnel through, so the rule
        // holds for relaunch, first launch, the deferred post-age-gate path, sign-out and
        // post-deletion rebirth without any of them restating it.
        //
        // Device pass 2026-08-17 (bug 2): the epoch answer alone was not enough. It is
        // clearable (`clearAnswer()` at sign-out / hard reset / post-deletion), and once
        // cleared the age screen becomes re-presentable — so a `teenAdult` answer, or
        // `AppCoordinator`'s `--skipOnboarding` auto-answer, re-opened this gate on a device
        // still carrying a retired child lineage and minted a BRAND-NEW anonymous uid. Every
        // FR-60(c) hold keys on the RETIRED uid, so none of them saw the new one, and the
        // child's next avatar edit published a fresh `users/{uid}`. The declared-child history
        // is the ratchet FR-74(d′)/OD-9(iv) already require: device child history overrides.
        guard GuestProvisioningPolicy.mayCreateAnonymousIdentity(
            category: AgeGateStore.shared.category,
            isConsentSeekingRedemption: isConsentSeekingRedemption,
            hasDeclaredChildHistory: AgeGateStore.shared.hasDeclaredChildHistory
        ) else {
            localUser.needsSync = true
            try? modelContext.save()
            return
        }

        isLoading = true
        defer { isLoading = false }

        guard isOnline else {
            // Offline - mark for sync later
            localUser.needsSync = true
            try? modelContext.save()
            return
        }
        
        do {
            // R6: Firebase hands back the SAME user when the live session is already anonymous
            // (nothing ends, the token stays); any other live session is replaced.
            let liveAnonymousUid = auth.currentUser.flatMap { $0.isAnonymous ? $0.uid : nil }
            let result = try await replacingSession(knownIncomingUid: liveAnonymousUid) {
                try await auth.signInAnonymously()
            }
            let firebaseUID = result.user.uid

            // This flow owns the uid from here until it publishes. Without this the
            // auth-state listener bootstraps the brand-new uid in parallel, finds no local
            // row yet, and replaces the local player with a default-named, avatar-less
            // `AppUser` — which is how the redemption-provisioned child lost the avatar and
            // username they had picked (owner device pass 2026-08-15).
            uidsBeingProvisionedLocally.insert(firebaseUID)
            defer { uidsBeingProvisionedLocally.remove(firebaseUID) }

            // FR-60(b) sanctioned window: this uid's FIRST profile write is part of the
            // consent-seeking sequence (FR-83/FR-86 need the name and avatar to tell two
            // pending children apart), and it necessarily runs before any pending row exists —
            // so it is exempt from `UnconsentedChildCloudWritePolicy`, which holds every
            // LATER write until a family is actually deciding. Since SRS L121, point 2 B, this
            // write sends the nickname and the avatar only.
            //
            // Wave 8: the window is NOT closed here any more. It used to be `defer`-scoped to
            // this method, which meant it was shut before the redeem call it exists to serve
            // even ran. `withConsentSeekingRedemption` owns the close now, around the whole
            // attempt; this call just enrols the uid the mint has produced.
            if isConsentSeekingRedemption {
                AgeGateStore.shared.beginConsentSeeking(userId: firebaseUID)
            }

            // F-6 (FR-27) — BIND BEFORE PUBLISHING, same invariant as the
            // `createNewUserFromFirebase` choke point: synchronous, no await, ahead of
            // `localUser.firebaseUID` below. The moment this uid is observable on
            // `currentUser`, SwiftUI can run `handleHomeOnAppear` (or, since SRS L108 part 5,
            // `handleCurrentUserIdChange`) → `AppPrefsStore.load`
            // → a `users/{uid}` writer that decides whether it is held by consulting
            // `pendingDeclarationUserIds`. Binding after the declaration's `await` would
            // leave that window unguarded by construction, not just by timing.
            AgeGateStore.shared.bindPendingDeclaration(toUserId: firebaseUID)
            // SRS L125 v2: the teen twin, at the same moment (a 13-to-17 answer only).
            AgeGateStore.shared.bindTeenDeclaration(toUserId: firebaseUID, currentYearMonth: TeenDeclarationPolicy.currentYearMonth())

            // F-18 (FR-60(b)/(d)): under the local-first model this uid can arrive after
            // days of local play, so the play identity changes under an existing history.
            // Carry that history onto the new uid BEFORE `currentUser` publishes it —
            // otherwise the first view to re-read `firebaseUID ?? id` filters the child's
            // own trips and XP out, and FR-28h late-replay has nothing correct to upload.
            // A no-op for the ordinary guest case, where `previousLocalId == firebaseUID`
            // is impossible but the local id has no rows attached to it yet either.
            let previousLocalId = localUser.id
            rebindLocalPlayIdentity(from: previousLocalId, to: firebaseUID)

            // Link local user to Firebase anonymous account
            localUser.firebaseUID = firebaseUID
            localUser.id = firebaseUID // Update ID to Firebase UID
            localUser.localIDBeforeFirebase = previousLocalId
            localUser.needsSync = false

            try modelContext.save()

            // F-6 (FR-27): an under-13 answer from this flow binds to the uid the flow
            // just created and is declared BEFORE the first users/{uid} write. On
            // failure the profile write stays held (queued; choke point retries).
            guard await ensureFlowChildDeclaration(flowUid: firebaseUID) else {
                localUser.needsSync = true
                try? syncCoordinator?.enqueueUserProfileSync(userId: firebaseUID)
                try? modelContext.save()
                currentUser = localUser
                isAuthenticated = true
                return
            }
            // SRS L125 v2: the teen twin. Never holds the profile write.
            await ensureFlowTeenDeclaration(flowUid: firebaseUID)

            // Save to Firestore
            try await saveUserDataToFirestore(localUser)

            currentUser = localUser
            isAuthenticated = true

            // COPPA F-7 (FR-19): a brand-new uid has no fresh `users/{uid}` READ yet,
            // so the ads/posture hold would otherwise persist all session. One fresh
            // read through the sanctioned merge path resolves it (and posts
            // `.userProfilesMerged`, which re-runs the posture seam).
            await UserRepository.shared.refreshUsersFromFirestoreIfPresent(userIds: [firebaseUID])
        } catch {
            print("⚠️ Anonymous sign-in failed: \(error)")
            // Continue with local user
            localUser.needsSync = true
            try? modelContext.save()
        }
    }
    
    // MARK: - Username Uniqueness Checking
    
    func isUsernameTakenLocally(_ username: String, excludingUserId: String? = nil) async throws -> Bool {
        guard let modelContext = modelContext else { return false }
        let descriptor = FetchDescriptor<AppUser>(
            predicate: #Predicate<AppUser> { $0.userName == username }
        )
        let users = try? modelContext.fetch(descriptor)
        
        guard let users = users, !users.isEmpty else {
            return false
        }
        
        if let excludingID = excludingUserId {
            let otherUsers = users.filter { $0.id != excludingID && $0.firebaseUID != excludingID }
            return !otherUsers.isEmpty
        }
        
        return true
    }
    
    func isUsernameTaken(_ username: String, excludingUserId: String? = nil) async throws -> Bool {
        // Check local first
        if try await isUsernameTakenLocally(username, excludingUserId: excludingUserId) {
            return true
        }
        
        // Check Firebase if online
        guard isOnline else {
            return false
        }

        // SRS L105: with no sign-in the server refuses the query (today's answer: false), so the
        // typed name is not sent; the local check above stays.
        guard SignedInCloudAccess.decision(.any, key: nil, signedInUid: auth.currentUser?.uid) else {
            SignedInCloudAccess.traceSkip(place: "username_check", check: .any)
            return false
        }
        
        // Clients never list `users`: the server answers taken or free and nothing else. It
        // honours `excludingUserId` only when it is this caller's own uid.
        do {
            var payload: [String: Any] = ["userName": username]
            if let excludingUserId {
                payload["excludingUserId"] = excludingUserId
            }
            let result = try await Functions.functions()
                .httpsCallable("isUserNameTaken")
                .call(payload.addingClientMetadata())
            return (result.data as? [String: Any])?["taken"] as? Bool ?? false
        } catch {
            // Past the server's hourly limit the name is refused, never read as free (owner
            // 2026-12-20): a "free" answer here would let a taken name through.
            if Self.isUsernameCheckRateLimited(error) {
                throw AuthError.usernameCheckRateLimited
            }
            print("⚠️ Firebase username check failed: \(error)")
            return false
        }
    }

    /// The server's refusal past the name-check limit: `resource-exhausted` with the reason
    /// `invite_rate_limited` (`user_name_check` in `functions/src/inviteRateLimitCore.ts`).
    nonisolated static func isUsernameCheckRateLimited(_ error: Error) -> Bool {
        let ns = error as NSError
        return ns.domain == FunctionsErrorDomain
            && ns.code == FunctionsErrorCode.resourceExhausted.rawValue
            && CallableServerErrorText.reason(of: error) == CallableServerErrorText.rateLimitedReason
    }
    
    // MARK: - Authentication Status
    
    /// Item 11 of SRS 3.1.1: "registered" means credentialed — non-anonymous AND
    /// provider-backed. A custom-token session (FR-84 transferred child) is neither anonymous
    /// nor registered; it is uncredentialed, exactly as the rules and callables treat it.
    nonisolated static func isCredentialedSession(_ user: User) -> Bool {
        SessionCredentialPolicy.isCredentialed(
            isAnonymous: user.isAnonymous,
            providerCount: user.providerData.count
        )
    }

    nonisolated static func isUncredentialedSession(_ user: User) -> Bool {
        !isCredentialedSession(user)
    }

    /// Non-anonymous with no provider: the FR-84 transferred child's session. Distinct from
    /// `isAnonymousUser` where the distinction matters — a restored custom-token session may
    /// never be continued as a guest. A Keychain-restored anonymous one is dropped at the age
    /// answer after a reinstall unless this session's server read says it is not a child's
    /// (SRS L71, owner 2026-12-14); a kept one is continued as a guest.
    var isCustomTokenSession: Bool {
        guard let firebaseUser = auth.currentUser else { return false }
        return !firebaseUser.isAnonymous && firebaseUser.providerData.isEmpty
    }

    var isTrulyAuthenticated: Bool {
        guard let firebaseUser = auth.currentUser else {
            return false
        }
        return Self.isCredentialedSession(firebaseUser)
    }
    
    var isAnonymousUser: Bool {
        guard let firebaseUser = auth.currentUser else {
            return currentUser?.firebaseUID != nil && !isTrulyAuthenticated
        }
        return Self.isUncredentialedSession(firebaseUser)
    }

    /// FR-60(c): true when the identity this session would address has been retired by this
    /// device. Exposed so UI-side write triggers can decline before calling a writer, rather
    /// than relying on each writer's own hold — same answer, but the surface can also stop
    /// telling the player the edit was published.
    var isCurrentIdentityDetached: Bool {
        let store = AgeGateStore.shared
        if let uid = auth.currentUser?.uid, store.isIdentityDetached(uid) { return true }
        guard let user = currentUser else { return false }
        return store.isIdentityDetached(user.firebaseUID ?? user.id)
    }
    
    var wasPreviouslySignedIn: Bool {
        guard let user = currentUser else { return false }
        return user.firebaseUID != nil && !isAuthenticated && !isAnonymousUser
    }

    /// Firebase Auth provider IDs linked to the signed-in account
    /// (e.g. "password", "apple.com", "google.com"). Empty when signed out.
    var linkedAuthProviderIDs: [String] {
        guard let firebaseUser = auth.currentUser else { return [] }
        return firebaseUser.providerData.map { $0.providerID }
    }

    // MARK: - Sign In / Create Account
    
    /// Sign in with email and password
    func signIn(email: String, password: String) async throws {
        isLoading = true
        defer { isLoading = false }
        
        guard isOnline else {
            throw AuthError.offline
        }
        
        do {
            // R6: signing in replaces whatever session is live (a guest's anonymous uid, or
            // another account), so the outgoing account's push token goes first.
            try await replacingSession {
                let result = try await auth.signIn(withEmail: email, password: password)
                await loadUserFromFirebase(result.user)
                // updateLoginTracking is called in loadUserFromFirebase
            }
        } catch {
            throw Self.mapEmailSignInError(error)
        }
    }

    /// The text the sign-in screen shows for a failed e-mail sign-in.
    ///
    /// 17004 (`invalidCredential`) is what Firebase answers for a wrong password, and for an
    /// e-mail address with no account, while e-mail enumeration protection is on — and it is
    /// on in dev and in production. The older 17009 (`wrongPassword`) and 17011
    /// (`userNotFound`) then no longer arrive from the server. Until 2026-12-03 this list had
    /// no 17004, so a wrong password read "Unknown Network Error. Please try again later."
    /// (owner, on device).
    /// The same code is already mapped in `mapReauthenticationError`.
    nonisolated static func mapEmailSignInError(_ error: Error) -> AuthError {
        switch (error as NSError).code {
        case 17004, 17008, 17009, 17010, 17011:
            // invalidCredential, invalidEmail, wrongPassword, tooManyRequests, userNotFound
            return .invalidCredentials
        default:
            return .networkError
        }
    }
    
    /// Create account with email and password (upgrades anonymous if exists).
    /// Real names are never collected (owner decision, F-6 rework): registration takes
    /// username + email + password only.
    func createAccount(
        email: String,
        password: String,
        userName: String
    ) async throws {
        isLoading = true
        defer { isLoading = false }
        
        guard isOnline else {
            throw AuthError.offline
        }
        
        guard modelContext != nil, self.currentUser != nil else {
            throw AuthError.noUser
        }

        // SRS L71 (item 15, owner 2026-12-14): "We can't convert accounts, other than Guest to
        // a Signed Up user". COPPA: an e-mail and password are never put on, and a new account
        // is never made out of, a credential-less session (anonymous or transfer-code) that
        // the server marks as a child. Checked here, before the `do` below, whose catch would
        // turn this refusal into a network error.
        if let firebaseUser = auth.currentUser,
           ChildAccountCredentialLinkPolicy.refusesLink(
               isUncredentialedSession: Self.isUncredentialedSession(firebaseUser),
               serverResolvedIsChild: UserRepository.shared.isChildAccount(for: firebaseUser.uid),
               cachedIsChild: ChildSignalCache.shared.cachedIsChildAccount(for: firebaseUser.uid)
           ) {
            throw AuthError.childAccountCannotTakeCredentials
        }

        let trimmedUserName = UsernameValidation.trimmed(userName)
        if let failure = UsernameValidation.failure(for: trimmedUserName) {
            throw AuthError.usernameValidationFailure(failure)
        }

        // SRS L71 (owner 2026-12-14): "Create Account doesn't care about the guest account at
        // onboarding/fresh install". While the first run of a reinstall is not finished (the
        // marker is cleared when onboarding completes), the Keychain-restored session is
        // dropped HERE, when the account is created (not when the form opens), with the same
        // local drop as the age answer: fresh local id, nothing of the old uid rebound. The
        // `do` below then finds no session and creates a NEW user. Everything that reads the
        // local player (the username exclusion, `previousPlayIdentity`) is read AFTER this.
        var restoredSessionToDrop: String?
        if let firebaseUser = auth.currentUser {
            let store = AgeGateStore.shared
            let uid = firebaseUser.uid
            if RestoredIdentityAgeAnswerPolicy.dropsBeforeCreatingAccount(
                isUncredentialedSession: Self.isUncredentialedSession(firebaseUser),
                isBoundToCurrentAnswer: store.isPendingDeclaration(userId: uid)
                    || store.isDeclaredChildUserId(uid),
                isKeychainRestoredSession: store.isKeychainRestoredSession(uid)
            ) {
                restoredSessionToDrop = uid
            }
        }

        // Username uniqueness FIRST, so "that name is taken" is shown while a returned guest
        // is still there. A guest of this install excludes itself, as before; a returned
        // guest about to be dropped excludes nobody (its old name stays with the old account).
        let excludingId: String? = restoredSessionToDrop == nil
            ? (self.currentUser?.firebaseUID ?? self.currentUser?.id)
            : nil
        guard try await !isUsernameTaken(trimmedUserName, excludingUserId: excludingId) else {
            throw AuthError.usernameTaken
        }

        if let uid = restoredSessionToDrop {
            await detachAnonymousIdentityLocally(uid: uid, reason: .restoredIdentityAdultAnswer)
            // A drop of the same account already in flight returns at once. Never go on to the
            // link below with the returned account still live.
            guard auth.currentUser?.uid != uid else {
                throw AuthError.networkError
            }
        }

        guard let currentUser = self.currentUser else {
            throw AuthError.noUser
        }

        // The identity every local gameplay row is keyed to right now (`firebaseUID ?? id`,
        // the app's play-identity resolution). Captured BEFORE anything touches Auth so the
        // rebind below has a truthful "from" even on the paths that replace the session.
        let previousPlayIdentity = currentUser.firebaseUID ?? currentUser.id

        do {
            // v2.1 §11.4: a guest becomes a registered user by LINKING, not by registering a
            // second account. The uid is the whole point — it is what keeps this device's
            // trips, XP and achievements owned by the same player and what lets the server
            // accept `createdBy` on the next publish.
            if let firebaseUser = auth.currentUser, firebaseUser.isAnonymous {
                let credential = EmailAuthProvider.credential(withEmail: email, password: password)

                // ONLY the link call is guarded. Everything after a successful link (profile
                // save, declaration, Firestore write) used to sit inside this `do`, so a
                // Firestore failure on an ALREADY-LINKED account fell into the fallback,
                // signed the linked session out and registered a second account behind the
                // user's back — the "it made a new user instead of converting" report.
                var linkedUser: User?
                do {
                    linkedUser = try await firebaseUser.link(with: credential).user
                } catch let linkError as NSError
                    where AnonymousUpgradePolicy.shouldFallBackToFreshAccount(
                        linkErrorCode: linkError.code
                    ) {
                    // The email belongs to another account; a fresh account is the only
                    // thing that could resolve it. Every other failure (network, App Check,
                    // backend) is transient — it rethrows and the anonymous session survives
                    // for the retry instead of being forked.
                    linkedUser = nil
                }

                if let linkedUser {
                    // uid preserved. The rebind is a no-op in the normal case and repairs the
                    // desynced case where the local `AppUser` never took the anonymous uid.
                    await bindLocalIdentityToRegisteredAccount(
                        linkedUser,
                        email: email,
                        userName: trimmedUserName,
                        previousPlayIdentity: previousPlayIdentity
                    )
                } else {
                    // FR-60(d): the stale anonymous session is abandoned client-side (it keeps
                    // no local data — the rebind moves all of it — and server-side it is an
                    // unreferenced anonymous account, swept by the FR-60(c) backstop when it
                    // is a declared child). `createUser` replaces the session itself, so it is
                    // NOT signed out first: a `createUser` failure then leaves the anonymous
                    // session intact rather than stranding the user with no session at all.
                    // R6: the uid changes here, so the anonymous uid's push token goes first
                    // (re-registered for it if `createUser` fails and it stays live).
                    let result = try await replacingSession {
                        try await auth.createUser(withEmail: email, password: password)
                    }
                    await bindLocalIdentityToRegisteredAccount(
                        result.user,
                        email: email,
                        userName: trimmedUserName,
                        previousPlayIdentity: previousPlayIdentity
                    )
                }
            } else {
                // No anonymous session to upgrade (registration straight from an
                // unprovisioned local guest). The local play history still has to follow the
                // player onto the uid this creates. R6: any non-anonymous session still live
                // here (e.g. a transferred child's custom-token session) is replaced, so its push
                // token goes first; with no session the release is a no-op.
                let result = try await replacingSession {
                    try await auth.createUser(withEmail: email, password: password)
                }
                await bindLocalIdentityToRegisteredAccount(
                    result.user,
                    email: email,
                    userName: trimmedUserName,
                    previousPlayIdentity: previousPlayIdentity
                )
            }
            await updateLoginTracking()
        } catch {
            if let error = error as NSError? {
                switch error.code {
                case 17007:
                    throw AuthError.emailAlreadyInUse
                case 17008:
                    throw AuthError.invalidCredentials
                default:
                    throw AuthError.networkError
                }
            }
            throw AuthError.networkError
        }
    }

    /// Settles the device's local identity onto the uid a registration flow just produced —
    /// whether that uid came from a link (unchanged) or from a fresh account (changed).
    ///
    /// This is the seam Bug 2 came through. Before FR-60 the two could not diverge in any way
    /// that mattered: a guest's local `AppUser.id` was a UUID for milliseconds, so a fresh
    /// registration account "orphaned" nothing. Under the local-first model a player can hold
    /// days of trips, discoveries and XP under the previous identity, and every one of those
    /// rows resolves through `firebaseUID ?? id`. Leaving them behind is invisible locally
    /// (the fetch predicates simply stop matching) and fatal in the cloud:
    /// `ensureOwnerMemberIfCreatorPayload` declines to seed `members/{uid}` when the payload's
    /// `createdBy` is not the caller, and `assertTripOwner` then rejects the publish.
    ///
    /// FR-27 ordering is preserved: the uid is bound SYNCHRONOUSLY before `currentUser`
    /// publishes it, exactly as `signInAnonymously` / `createNewUserFromFirebase` do.
    private func bindLocalIdentityToRegisteredAccount(
        _ firebaseUser: User,
        email: String,
        userName: String,
        previousPlayIdentity: String
    ) async {
        guard let modelContext else { return }
        let newUid = firebaseUser.uid

        // Same ownership claim as `signInAnonymously`: the auth-state listener must not
        // bootstrap this uid in parallel and publish a default profile over the one this
        // flow is about to write.
        uidsBeingProvisionedLocally.insert(newUid)
        defer { uidsBeingProvisionedLocally.remove(newUid) }

        // FR-60(d): carry this device's local play history onto the registered uid FIRST, so
        // it is already correct by the time any view re-reads the play identity.
        if AnonymousUpgradePolicy.requiresLocalPlayIdentityRebind(
            previousPlayIdentity: previousPlayIdentity,
            registeredUid: newUid
        ) {
            rebindLocalPlayIdentity(from: previousPlayIdentity, to: newUid)
        }

        // FR-27 BIND BEFORE PUBLISHING — synchronous, no await, ahead of `currentUser`.
        AgeGateStore.shared.bindPendingDeclaration(toUserId: newUid)
        // SRS L125 v2: the teen twin, never for an account the server already knows: a guest
        // upgraded in place keeps its uid (and its group, which a parent may have changed).
        if newUid != previousPlayIdentity {
            AgeGateStore.shared.bindTeenDeclaration(toUserId: newUid, currentYearMonth: TeenDeclarationPolicy.currentYearMonth())
        }

        // `AppUser.id` is `@Attribute(.unique)`, so a row already holding this uid — the
        // auth-state listener can reach `createNewUserFromFirebase` first — is ADOPTED rather
        // than collided with. Otherwise the row that carried the previous play identity is
        // REPOINTED rather than shadowed by a second one, so the ordinary path cannot leave
        // the device with an empty duplicate `AppUser` for a later device-identifier lookup
        // to resolve to instead.
        let existingForNewUid = try? modelContext.fetch(
            FetchDescriptor<AppUser>(
                predicate: #Predicate<AppUser> { $0.id == newUid || $0.firebaseUID == newUid }
            )
        ).first
        let carrier = existingForNewUid
            ?? currentUser.flatMap { ($0.firebaseUID ?? $0.id) == previousPlayIdentity ? $0 : nil }

        guard let user = carrier else {
            // No local row to carry: fall back to the shared provisioning choke point.
            await createNewUserFromFirebase(firebaseUser, email: email, userName: userName)
            return
        }

        if user.id != newUid {
            user.localIDBeforeFirebase = user.id
            user.id = newUid
        }
        user.firebaseUID = newUid
        user.email = email
        user.userName = userName
        user.isUsernameManuallyChanged = true
        user.lastUpdated = .now
        user.needsSync = true
        try? modelContext.save()

        currentUser = user
        isAuthenticated = true

        // F-6 (FR-27): an under-13 answer from THIS flow is declared for the uid the flow
        // settled on, before its first profile write (the choke point holds the write while
        // the declaration is outstanding).
        _ = await ensureFlowChildDeclaration(flowUid: newUid)
        // SRS L125 v2: the teen twin. Never holds the profile write.
        await ensureFlowTeenDeclaration(flowUid: newUid)

        do {
            try await saveUserDataToFirestore(user)
            // COPPA F-7 (FR-19): resolve the child projection from a fresh server read.
            await UserRepository.shared.refreshUsersFromFirestoreIfPresent(userIds: [newUid])
        } catch {
            // The Auth account exists — a Firestore hiccup is a sync problem, not a failed
            // registration, and must never be answered by creating a second account.
            user.needsSync = true
            try? syncCoordinator?.enqueueUserProfileSync(userId: newUid)
            try? modelContext.save()
            #if DEBUG
            print("⚠️ Registered profile write failed for \(newUid); queued for sync: \(error)")
            #endif
        }
    }

    // MARK: - Push routing follows the account (R6)

    /// R6 (owner 2026-11-18) — every path that ends this session's account, or replaces it with
    /// another, calls this exactly once, while Auth still represents the outgoing account (only
    /// the owner may delete `private/fcm`). The rule itself lives in
    /// `PushTokenSessionEndPolicy`; the release is best effort and bounded (offline it waits on
    /// no network call), so it never blocks the sign-out that follows it. The local-only detach
    /// is the one exception: it invalidates only the device token
    /// (`releaseDeviceTokenForDetachedIdentity`).
    ///
    /// Item 38 (R1): when the session ends or its account changes, push messaging is HELD
    /// first — synchronously, before any await and before Auth changes — so no token can be
    /// requested or written under the outgoing session's posture. Only the next posture
    /// application re-opens it. A same-uid continuation ends nothing and holds nothing.
    ///
    /// - Parameter incomingUid: the uid the session will represent afterwards when known in
    ///   advance (the same uid means nothing ends and the token stays).
    /// - Returns: whether the session ends or changes account (the R6 rule) — the hold was
    ///   raised, even if messaging was already closed and it wrote nothing.
    @discardableResult
    private func releasePushTokenBeforeSessionChange(incomingUid: String? = nil) async -> Bool {
        let outgoingUid = auth.currentUser?.uid
        let sessionEnds = PushTokenSessionEndPolicy.mustReleaseToken(
            outgoingUid: outgoingUid,
            incomingUid: incomingUid
        )
        if sessionEnds {
            DeferredSDKStartupService.shared.holdMessagingForSessionEnd()
        }
        await FirebaseMessagingService.shared.releaseTokenForEndingSession(
            outgoingUid: outgoingUid,
            incomingUid: incomingUid,
            isOnline: isOnline
        )
        return sessionEnds
    }

    /// R6 for the paths that REPLACE the session by signing in, where the next account is only
    /// known once Firebase answers: release the outgoing account's token, run the sign-in, then
    /// register a token for the live session in the cases `RootView` cannot see
    /// (`PushTokenSessionEndPolicy.mustRegisterAfterSignIn`) — including a failed sign-in that
    /// left the released session in place. Registration stays behind FR-73's eligibility gate.
    private func replacingSession<T>(
        knownIncomingUid: String? = nil,
        _ signIn: () async throws -> T
    ) async throws -> T {
        let outgoingUid = auth.currentUser?.uid
        let localPlayerUid = currentUser.map { $0.firebaseUID ?? $0.id }
        if outgoingUid == nil {
            // Item 38: Auth holds no account, so an earlier hold has nothing left to protect —
            // its account already left Auth. Cleared so a sign-in back into that same account
            // is not taken for it (the listener run for the empty session may not have landed).
            DeferredSDKStartupService.shared.cancelSessionEndHold()
        }
        let sessionEnded = await releasePushTokenBeforeSessionChange(incomingUid: knownIncomingUid)
        let result: Result<T, Error>
        do {
            result = .success(try await signIn())
        } catch {
            result = .failure(error)
        }
        // Item 38 (R3): the release held messaging. When the outgoing account is still the live
        // one (the sign-in failed), no Auth change will re-run the routine, so the hold is
        // cancelled and the posture re-applied here — which re-opens messaging and asks for
        // the token. Otherwise the listener applies
        // the incoming account's posture, and that application is what re-opens it.
        if PushTokenSessionEndPolicy.mustReapplyPosturesAfterSignIn(
            liveUid: auth.currentUser?.uid,
            outgoingUid: outgoingUid,
            heldMessaging: sessionEnded
        ) {
            #if DEBUG
            print("[Push] R6: after sign-in — the previous session continues; re-applying its posture")
            #endif
            DeferredSDKStartupService.shared.cancelSessionEndHold()
            ChildSessionPostureCoordinator.shared.applyPostures(trigger: .identityTransition)
            return try result.get()
        }
        let registersHere = PushTokenSessionEndPolicy.mustRegisterAfterSignIn(
            liveUid: auth.currentUser?.uid,
            outgoingUid: outgoingUid,
            localPlayerUid: localPlayerUid
        )
        #if DEBUG
        print("[Push] R6: after sign-in — this flow registers a token: \(registersHere) (live \(auth.currentUser?.uid.prefix(8) ?? "none"), outgoing \(outgoingUid?.prefix(8) ?? "none"), local player \(localPlayerUid?.prefix(8) ?? "none"))")
        #endif
        if registersHere {
            await FirebaseMessagingService.shared.refreshAndPersistTokenIfPossible()
        }
        return try result.get()
    }

    /// Sign out (keeps local user, clears Firebase auth)
    func signOut() async throws {
        guard let modelContext = modelContext else {
            throw AuthError.noModelContext
        }

        // R6: the account's push token goes before its session does.
        await releasePushTokenBeforeSessionChange()

        // §3.1.1 item 8 (2026-09-07): Firebase sign-out is LOCAL — never gate it on
        // connectivity, or an offline sign-out leaves the session to be re-adopted on relaunch.
        do {
            do {
                try auth.signOut()
            } catch {
                print("⚠️ Firebase sign out failed: \(error)")
            }
        }

        if let userId = currentUser?.firebaseUID ?? currentUser?.id {
            UserRepository.shared.clearEntitlementTags(for: userId)
        }
        founderEntitlementAttemptedUserIds.removeAll()

        // F-6 (identity-epoch rule): the answer belongs to the identity that gave it.
        // Clearing on sign-out ends the epoch — the next registration flow asks fresh
        // (incident-2 regression), and any future guest rebirth must pass the age
        // screen before its new uid is provisioned.
        AgeGateStore.shared.clearAnswer()

        // Keep user data, just mark as signed out
        if let user = currentUser {
            user.linkedPlatforms.removeAll()
            user.needsSync = false
            // Keep firebaseUID for future sign-in
            try modelContext.save()
        }
        
        isAuthenticated = false
    }

    /// Profile Sign Out: wipe all local user-associated data, then recreate a device-username guest.
    /// Does not cancel remote multiplayer trips. When online, signs in anonymously afterward.
    func hardSignOutAndResetToGuest() async throws {
        guard modelContext != nil else {
            throw AuthError.noModelContext
        }
        guard let user = currentUser else {
            throw AuthError.noUser
        }

        let oldUserId = user.firebaseUID ?? user.id
        // Release profile bindings before SwiftData rows are deleted; keep settings sheet open.
        NotificationCenter.default.post(name: .accountWillHardSignOut, object: nil)
        currentUser = nil
        isAuthenticated = false
        try await Task.yield()

        // R6: clear push routing while Auth still matches the signed-out account — here rather
        // than beside `auth.signOut()` below, so a purge failure cannot leave the token behind.
        await releasePushTokenBeforeSessionChange()

        // §3.1.1 item 22: the purge suspends the gameplay queue. A throw anywhere below used
        // to leave it suspended — silently, for the rest of the process — so no find could
        // upload until relaunch. `defer` makes the resume unconditional; the explicit call
        // further down keeps the success-path ordering (resume before the notification).
        defer { SyncCoordinator.shared.resumeProcessingAfterPurge() }
        try LocalUserDataPurgeService.shared.purgeAllLocalUserData(oldUserId: oldUserId)

        founderEntitlementAttemptedUserIds.removeAll()
        // F-6 (identity-epoch rule, option B): hard sign-out ends the epoch. The
        // replacement guest below stays UNPROVISIONED (`signInAnonymously` self-defers)
        // and is never prompted — it lives as a restricted, age-unknown local guest
        // behind the standard guest gates until a sign-up flow answers or the user
        // signs in to an existing account.
        AgeGateStore.shared.clearAnswer()

        // §3.1.1 item 8 (2026-09-07): Firebase sign-out is LOCAL — never gate it on
        // connectivity, or an offline sign-out leaves the session to be re-adopted on relaunch.
        // (R6: the push token was already released above — once per session end.)
        do {
            do {
                try auth.signOut()
            } catch {
                print("⚠️ Firebase sign out failed during hard sign-out: \(error)")
            }
        }
        // Item 38 (R2): the release above held messaging; the next session's posture is
        // applied HERE, synchronously, before this function asks for a token below — the
        // detach path's precedent. It reads what the listener's deferred run would read (no
        // Auth user, the answer cleared), so it only brings that run forward.
        ChildSessionPostureCoordinator.shared.applyPostures(trigger: .identityTransition)
        GIDSignIn.sharedInstance.signOut()
        await RevenueCatEntitlementBridge.shared.identify(userId: nil)

        try createFreshLocalGuestUser()
        if isOnline {
            try await signInAnonymously()
            await FirebaseMessagingService.shared.refreshAndPersistTokenIfPossible()
        }
        SyncCoordinator.shared.resumeProcessingAfterPurge()
        NotificationCenter.default.post(name: .accountDidHardSignOut, object: nil)
    }

    /// Account deletion: local teardown after `deleteAccount` removed the Auth user and
    /// cloud data. Mirrors `hardSignOutAndResetToGuest()` but never writes to Firestore
    /// as the deleted user (a merge write would resurrect the deleted users/{uid} doc).
    func finalizeDeletedAccountLocally() async throws {
        guard modelContext != nil else {
            throw AuthError.noModelContext
        }
        guard let user = currentUser else {
            throw AuthError.noUser
        }

        let oldUserId = user.firebaseUID ?? user.id
        // Release profile bindings before SwiftData rows are deleted; keep settings sheet open.
        NotificationCenter.default.post(name: .accountWillHardSignOut, object: nil)
        currentUser = nil
        isAuthenticated = false
        try await Task.yield()

        // Item 38 (R1): the session is ending — hold push messaging before anything awaits or
        // Auth changes. This path does not run through `releasePushTokenBeforeSessionChange`.
        DeferredSDKStartupService.shared.holdMessagingForSessionEnd()
        // Server already deleted users/{uid} (incl. fcmToken); drop only the device token.
        await FirebaseMessagingService.shared.deleteDeviceTokenAfterAccountDeletion()
        // COPPA F-28 (FR-72(d)): the account is gone server-side, so the device analytics
        // data is reset here — before the throwing purge, so a purge failure cannot skip it.
        AnalyticsService.shared.resetAnalyticsData()

        // §3.1.1 item 22: the purge suspends the gameplay queue. A throw anywhere below used
        // to leave it suspended — silently, for the rest of the process — so no find could
        // upload until relaunch. `defer` makes the resume unconditional; the explicit call
        // further down keeps the success-path ordering (resume before the notification).
        defer { SyncCoordinator.shared.resumeProcessingAfterPurge() }
        try LocalUserDataPurgeService.shared.purgeAllLocalUserData(oldUserId: oldUserId)

        founderEntitlementAttemptedUserIds.removeAll()
        // F-6 (identity-epoch rule, option B): account deletion ends the epoch; the
        // replacement guest stays unprovisioned and unprompted (standard guest gates)
        // until a sign-up flow answers or the user signs in.
        AgeGateStore.shared.clearAnswer()

        // The Auth session is invalid server-side; always clear the local Keychain session.
        do {
            try auth.signOut()
        } catch {
            print("⚠️ Firebase sign out failed after account deletion: \(error)")
        }
        // Item 38 (R2): as in `hardSignOutAndResetToGuest` — the next session's posture is
        // applied synchronously before this function asks for a token below.
        ChildSessionPostureCoordinator.shared.applyPostures(trigger: .identityTransition)
        GIDSignIn.sharedInstance.signOut()
        await RevenueCatEntitlementBridge.shared.identify(userId: nil)

        try createFreshLocalGuestUser()
        if isOnline {
            try await signInAnonymously()
            await FirebaseMessagingService.shared.refreshAndPersistTokenIfPossible()
        }
        SyncCoordinator.shared.resumeProcessingAfterPurge()
        NotificationCenter.default.post(name: .accountDidHardSignOut, object: nil)
    }

    /// Resets the current local user to default guest values. Call when switching to a fresh guest experience.
    /// Single place to clear local user profile data for reuse elsewhere (e.g., sign out and switch account).
    ///
    /// SRS L95 / L97 / L101 (owner 2026-12-17, "Lets do the small change"): this is the exit
    /// used in onboarding and quick start whenever a signed-up sign-in, or a moved child's
    /// sign-in, is left for a new player (the child screen's Start Playing, Continue as Guest,
    /// Create Account, Sign In Using Different Account, quick start, and the under-13 answer's
    /// own leave), whether the account was handed back after a reinstall or signed in earlier
    /// in this onboarding. Profile sign-out and account deletion do not use it. It now makes the same clean start as the guest
    /// door (`detachAnonymousIdentityLocally`). On a simulator (2026-12-17) the new player kept
    /// the old account's creation date and profile fields, and a different player came back
    /// after closing and opening. That the old account's local family, friends and invite rows
    /// stayed on the phone was read in the code, not seen. Name, avatar, creation date and
    /// the other inherited fields are reset by `discardInheritedProfile` (a fresh guest gets a
    /// fresh name and avatar, §3.1.1 item 8), the row is tied to this phone by
    /// `bindKeptRowToThisDevice`, and `purgeSocialStateForDetachedIdentity` removes the local
    /// family, family member, join request, share code, friend, invite and trip invite rows
    /// and stops the cloud listeners; they start again for the next player.
    ///
    /// SRS L103 (2026-12-17): the reset takes this phone's identifier from every other row
    /// (`releaseThisDeviceFromOtherRows`), so it is for first-run callers only:
    /// `OnboardingAccountCreationView` (Sign In Using Different Account),
    /// `QuickSoloStartView.openAuthSheet(mode:)`, the under-13 leave (`leaveCredentialedSessionKeepingUnder13Answer`),
    /// `leaveRestoredAccountKeepingAgeAnswer` and `signOutAndCreateAnonymous`. Do not call it
    /// on a phone whose earlier player must stay the one found at start.
    func resetLocalUserToGuest() throws {
        guard let user = currentUser, let modelContext = modelContext else { return }

        Self.discardInheritedProfile(of: user)
        user.email = nil
        user.firebaseUID = nil
        // §3.1.1 item 8 ROOT CAUSE (2026-09-07): cloud-backed rows carry `id == firebaseUID`.
        // Stripping the row in place left it addressable by the OLD account's uid, and
        // `UserRepository.cacheUsers` upserts by id — so the next peer-profile refresh that
        // included that account (a family roster, a trip's participants) rewrote this
        // "fresh guest" back into the account it had just declined. A fresh guest gets a
        // fresh local id, exactly as `createFreshLocalGuestUser` mints one; the old uid is
        // then only ever a peer-cache row again. (Same reassignment `signInAnonymously`
        // performs when a uid lands.)
        user.id = UUID().uuidString
        user.linkedPlatforms = []
        user.lastDateLoggedIn = nil
        user.lastLoginLocation = []
        user.activeFamilyId = nil
        user.lastUpdated = .now
        // SRS L97 (2026-12-17): after the new id, before the save, as the guest door does.
        // SRS L103 (2026-12-17): first take the identifier from any other row (the first
        // guest of this run), so the bind below is not refused.
        Self.releaseThisDeviceFromOtherRows(keeping: user, in: modelContext)
        Self.bindKeptRowToThisDevice(user, in: modelContext)

        try modelContext.save()
        // §3.1.1 item 7 / SRS L101 (2026-12-17): the old account's local family and friends
        // rows and its uid-keyed cloud channels end with it; gameplay rows stay.
        LocalUserDataPurgeService.shared.purgeSocialStateForDetachedIdentity()
    }
    
    /// SRS L72 / L56 (item 15, owner 2026-12-14): leaves a restored REGISTERED account before
    /// the create-account form opens, and carries the age answer just given across the
    /// sign-out, so the form does not ask the age a second time. Same carry as
    /// `signOutAndCreateAnonymous()` and `QuickSoloStartView.openAuthSheet(mode:)`. A no-op
    /// when no restored account is offered (`restoredUserInfo == nil`).
    func leaveRestoredAccountKeepingAgeAnswer() async {
        guard restoredUserInfo != nil else { return }
        let store = AgeGateStore.shared
        let answerToCarry = store.category
        let ageOutMarkerToCarry = store.ageOutYearMonth
        let homeRegionToCarry = store.homeRegionId
        let adultMonthToCarry = store.adultYearMonth
        let adultMonthSourceToCarry = store.adultYearMonthSource
        try? await signOut()
        try? resetLocalUserToGuest()
        if let answerToCarry, !store.isResolved {
            store.recordAnswer(answerToCarry, ageOutYearMonth: ageOutMarkerToCarry, homeRegionId: homeRegionToCarry, adultYearMonth: adultMonthToCarry, adultYearMonthSource: adultMonthSourceToCarry)
        }
    }

    /// Sign out and create a fresh anonymous account. Use when user chooses "Continue as Guest" over a restored account.
    /// No-ops when the current session is already guest-like so trips/XP keyed by UID are not orphaned.
    func signOutAndCreateAnonymous() async throws {
        let accountState = FirebaseAccountStateProvider.shared.currentAccountState(for: currentUser)
        guard GuestContinuationPolicy.shouldCreateFreshAnonymousSession(
            accountState: accountState,
            isCustomTokenSession: isCustomTokenSession
        ) else {
            return
        }
        // Item 11 follow-up (owner T10, 2026-09-14). `signOut()` ends the age-answer epoch —
        // right for a Profile sign-out, wrong HERE: the answer being ended was given moments
        // ago by the person now continuing as a guest, for the guest identity about to be
        // minted, not by the restored account being left. Dropping it left the new guest
        // unprovisioned (a "Local Account") on a device whose child history also suppresses
        // the session-start re-ask. Carry the answer — and its FR-110 age-out marker — across
        // the sign-out so the guest is provisioned exactly as on a fresh device.
        let store = AgeGateStore.shared
        let answerToCarry = store.category
        let ageOutMarkerToCarry = store.ageOutYearMonth
        let homeRegionToCarry = store.homeRegionId
        let adultMonthToCarry = store.adultYearMonth
        let adultMonthSourceToCarry = store.adultYearMonthSource
        try await signOut()
        try resetLocalUserToGuest()
        if let answerToCarry, !store.isResolved {
            store.recordAnswer(answerToCarry, ageOutYearMonth: ageOutMarkerToCarry, homeRegionId: homeRegionToCarry, adultYearMonth: adultMonthToCarry, adultYearMonthSource: adultMonthSourceToCarry)
        }
        try await signInAnonymously()
    }
    
    // MARK: - OAuth Sign In
    
    /// Sign in with Google
    func signInWithGoogle(presentingViewController: UIViewController) async throws {
        guard isOnline else {
            throw AuthError.offline
        }
        
        guard let modelContext = modelContext else {
            throw AuthError.noModelContext
        }
        
        isLoading = true
        defer { isLoading = false }
        
        do {
            guard let clientID = FirebaseApp.app()?.options.clientID else {
                throw AuthError.notImplemented
            }
            
            let config = GIDConfiguration(clientID: clientID)
            GIDSignIn.sharedInstance.configuration = config
            
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presentingViewController)
            let googleUser = result.user
            guard let idToken = googleUser.idToken?.tokenString else {
                throw AuthError.networkError
            }
            
            let credential = GoogleAuthProvider.credential(withIDToken: idToken, accessToken: googleUser.accessToken.tokenString)
            
          // Check if anonymous, link if so
                     if let firebaseUser = auth.currentUser, firebaseUser.isAnonymous {
                         let result = try await firebaseUser.link(with: credential)
                         await updateUserFromOAuth(result.user, email: googleUser.profile?.email, displayName: googleUser.profile?.name)
                         // Update login tracking
                         await updateLoginTracking()
                     } else {
                // R6: a sign-in (not a link) replaces the live session's account.
                try await replacingSession {
                    let authResult = try await auth.signIn(with: credential)
                    await loadUserFromFirebase(authResult.user)
                    // updateLoginTracking is called in loadUserFromFirebase
                }
            }
        } catch {
            if let error = error as NSError? {
                switch error.code {
                case 17020:
                    throw AuthError.emailAlreadyInUse
                default:
                    throw AuthError.networkError
                }
            }
            throw AuthError.networkError
        }
    }
    
    /// Sign in with Apple
    func signInWithApple() async throws {
        guard isOnline else {
            throw AuthError.offline
        }
        
        guard let modelContext = modelContext else {
            throw AuthError.noModelContext
        }
        
        isLoading = true
        defer { isLoading = false }
        
        let appleIDProvider = ASAuthorizationAppleIDProvider()
        let request = appleIDProvider.createRequest()
        request.requestedScopes = Self.appleSignInScopes
        let nonce = Self.randomNonceString()
        request.nonce = Self.sha256(nonce)

        let authorizationController = ASAuthorizationController(authorizationRequests: [request])

        do {
            let result = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<ASAuthorization, Error>) in
                authorizationController.delegate = AppleSignInDelegate(continuation: continuation)
                authorizationController.presentationContextProvider = AppleSignInPresentationContextProvider()
                authorizationController.performRequests()
            }

            guard let appleIDCredential = result.credential as? ASAuthorizationAppleIDCredential,
                  let identityToken = appleIDCredential.identityToken,
                  let idTokenString = String(data: identityToken, encoding: .utf8) else {
                throw AuthError.networkError
            }

            // N1: no name is requested, so none is passed on.
            let credential = OAuthProvider.appleCredential(withIDToken: idTokenString, rawNonce: nonce, fullName: nil)

            let email = appleIDCredential.email

          // Check if anonymous, link if so
                     if let firebaseUser = auth.currentUser, firebaseUser.isAnonymous {
                         let result = try await firebaseUser.link(with: credential)
                         await updateUserFromOAuth(result.user, email: email, displayName: nil)
                         // Update login tracking
                         await updateLoginTracking()
                     } else {
                // R6: a sign-in (not a link) replaces the live session's account.
                try await replacingSession {
                    let authResult = try await auth.signIn(with: credential)
                    await loadUserFromFirebase(authResult.user)
                    // updateLoginTracking is called in loadUserFromFirebase
                }
            }
        } catch {
            if let error = error as NSError? {
                switch error.code {
                case 17020:
                    throw AuthError.emailAlreadyInUse
                default:
                    throw AuthError.networkError
                }
            }
            throw AuthError.networkError
        }
    }
    
    // MARK: - Re-authentication (account deletion)

    // Firebase requires a recent sign-in for destructive account operations. These
    // refresh the token's auth_time by re-authenticating the signed-in user with a
    // credential from one of their linked providers, then the caller retries.

    /// Re-authenticate with the account's email and password.
    func reauthenticate(email: String, password: String) async throws {
        guard isOnline else {
            throw AuthError.offline
        }
        guard let firebaseUser = auth.currentUser, isTrulyAuthenticated else {
            throw AuthError.noUser
        }

        isLoading = true
        defer { isLoading = false }

        let credential = EmailAuthProvider.credential(withEmail: email, password: password)
        do {
            _ = try await firebaseUser.reauthenticate(with: credential)
        } catch {
            throw Self.mapReauthenticationError(error)
        }
    }

    /// Re-authenticate with Sign in with Apple.
    func reauthenticateWithApple() async throws {
        guard isOnline else {
            throw AuthError.offline
        }
        guard let firebaseUser = auth.currentUser, isTrulyAuthenticated else {
            throw AuthError.noUser
        }

        isLoading = true
        defer { isLoading = false }

        let appleIDProvider = ASAuthorizationAppleIDProvider()
        let request = appleIDProvider.createRequest()
        // N1: re-authentication proves who the user is; it needs no shared data at all.
        request.requestedScopes = []
        let nonce = Self.randomNonceString()
        request.nonce = Self.sha256(nonce)

        let authorizationController = ASAuthorizationController(authorizationRequests: [request])

        let result = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<ASAuthorization, Error>) in
            authorizationController.delegate = AppleSignInDelegate(continuation: continuation)
            authorizationController.presentationContextProvider = AppleSignInPresentationContextProvider()
            authorizationController.performRequests()
        }

        guard let appleIDCredential = result.credential as? ASAuthorizationAppleIDCredential,
              let identityToken = appleIDCredential.identityToken,
              let idTokenString = String(data: identityToken, encoding: .utf8) else {
            throw AuthError.networkError
        }

        let credential = OAuthProvider.appleCredential(withIDToken: idTokenString, rawNonce: nonce, fullName: nil)
        do {
            _ = try await firebaseUser.reauthenticate(with: credential)
        } catch {
            throw Self.mapReauthenticationError(error)
        }
    }

    /// Re-authenticate with Google.
    func reauthenticateWithGoogle(presentingViewController: UIViewController) async throws {
        guard isOnline else {
            throw AuthError.offline
        }
        guard let firebaseUser = auth.currentUser, isTrulyAuthenticated else {
            throw AuthError.noUser
        }

        isLoading = true
        defer { isLoading = false }

        guard let clientID = FirebaseApp.app()?.options.clientID else {
            throw AuthError.notImplemented
        }

        let config = GIDConfiguration(clientID: clientID)
        GIDSignIn.sharedInstance.configuration = config

        let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presentingViewController)
        let googleUser = result.user
        guard let idToken = googleUser.idToken?.tokenString else {
            throw AuthError.networkError
        }

        let credential = GoogleAuthProvider.credential(withIDToken: idToken, accessToken: googleUser.accessToken.tokenString)
        do {
            _ = try await firebaseUser.reauthenticate(with: credential)
        } catch {
            throw Self.mapReauthenticationError(error)
        }
    }

    private static func mapReauthenticationError(_ error: Error) -> Error {
        let nsError = error as NSError
        switch nsError.code {
        case 17004, 17008, 17009: // invalidCredential, invalidEmail, wrongPassword
            return AuthError.invalidCredentials
        case 17024: // userMismatch — re-authenticated with a different account
            return AuthError.reauthAccountMismatch
        default:
            return AuthError.networkError
        }
    }

    // MARK: - Platform Linking (for existing authenticated users)

    func linkGoogleAccount(presentingViewController: UIViewController) async throws {
        guard !isLinking else {
            throw AuthError.networkError // Already linking
        }
        
        guard let user = currentUser, isTrulyAuthenticated else {
            throw AuthError.noUser
        }
        
        guard isOnline else {
            throw AuthError.offline
        }
        
        isLinking = true
        isLoading = true
        defer { 
            isLinking = false
            isLoading = false 
        }
        
        print("🔗 Attempting to link Google account...")
        
        guard let clientID = FirebaseApp.app()?.options.clientID else {
            throw AuthError.notImplemented
        }
        
        let config = GIDConfiguration(clientID: clientID)
        GIDSignIn.sharedInstance.configuration = config
        
        do {
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presentingViewController)
            let googleUser = result.user
            guard let idToken = googleUser.idToken?.tokenString else {
                throw AuthError.networkError
            }
            
            let credential = GoogleAuthProvider.credential(withIDToken: idToken, accessToken: googleUser.accessToken.tokenString)
            print("🔗 Google credential received, provider: \(credential.provider)")
            
            try await linkPlatformCredential(credential, platform: .google, email: googleUser.profile?.email, displayName: googleUser.profile?.name)
        } catch {
            print("❌ Google linking failed: \(error.localizedDescription)")
            throw error
        }
    }
    
    func linkAppleAccount() async throws {
        guard !isLinking else {
            throw AuthError.networkError // Already linking
        }
        
        guard let user = currentUser, isTrulyAuthenticated else {
            throw AuthError.noUser
        }
        
        guard isOnline else {
            throw AuthError.offline
        }
        
        isLinking = true
        isLoading = true
        defer { 
            isLinking = false
            isLoading = false 
        }
        
        print("🔗 Attempting to link Apple account...")
        
        let appleIDProvider = ASAuthorizationAppleIDProvider()
        let request = appleIDProvider.createRequest()
        request.requestedScopes = Self.appleSignInScopes
        let nonce = Self.randomNonceString()
        request.nonce = Self.sha256(nonce)

        let authorizationController = ASAuthorizationController(authorizationRequests: [request])

        // Store delegate and controller to prevent deallocation
        var storedDelegate: AppleSignInDelegate?
        
        do {
            let result = try await withTaskCancellationHandler(operation: {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<ASAuthorization, Error>) in
                    let signInDelegate = AppleSignInDelegate(continuation: continuation)
                    storedDelegate = signInDelegate
                    authorizationController.delegate = signInDelegate
                    authorizationController.presentationContextProvider = AppleSignInPresentationContextProvider()
                    authorizationController.performRequests()
                }
            }, onCancel: {
                // If cancelled, ensure continuation resumes
                if let delegate = storedDelegate, !delegate.hasResumed {
                    print("⚠️ Apple Sign-In was cancelled, resuming continuation with error")
                    // The delegate will handle the cancellation error
                }
            })
            
            guard let appleIDCredential = result.credential as? ASAuthorizationAppleIDCredential,
                  let identityToken = appleIDCredential.identityToken,
                  let idTokenString = String(data: identityToken, encoding: .utf8) else {
                throw AuthError.networkError
            }
            
            // N1: no name is requested, so none is passed on.
            let credential = OAuthProvider.appleCredential(withIDToken: idTokenString, rawNonce: nonce, fullName: nil)
            print("🔗 Apple credential received, provider: \(credential.provider)")

            let email = appleIDCredential.email

            try await linkPlatformCredential(credential, platform: .apple, email: email, displayName: nil)
        } catch {
            print("❌ Apple linking failed: \(error.localizedDescription)")
            // Ensure delegate is cleaned up
            storedDelegate = nil
            throw error
        }
    }
    
    func linkMicrosoftAccount(presentingViewController: UIViewController) async throws {
        guard !isLinking else {
            throw AuthError.networkError // Already linking
        }
        
        guard currentUser != nil, isTrulyAuthenticated else {
            throw AuthError.noUser
        }
        
        guard isOnline else {
            throw AuthError.offline
        }
        
        isLinking = true
        isLoading = true
        defer { 
            isLinking = false
            isLoading = false 
        }
        
        print("🔗 Attempting to link Microsoft account...")
        
        // Create a dedicated view controller that conforms to AuthUIDelegate
        let authViewController = AuthUIDelegateViewController()
        
        // Present it first so OAuth can use it
        await MainActor.run {
            presentingViewController.present(authViewController, animated: true)
        }
        
        let provider = OAuthProvider(providerID: "microsoft.com")
        provider.scopes = ["openid", "email", "profile"]
        
        do {
            // Get credential - this will present the Microsoft OAuth flow
            print("🔗 Getting Microsoft credential with provider ID: microsoft.com")
            let credential = try await provider.credential(with: authViewController)
            print("🔗 Microsoft credential received, provider: \(credential.provider)")
            
            // Dismiss the view controller
            await MainActor.run {
                authViewController.dismiss(animated: true)
            }
            
            try await linkPlatformCredential(credential, platform: .microsoft, email: nil, displayName: nil)
        } catch {
            print("❌ Microsoft linking failed: \(error.localizedDescription)")
            await MainActor.run {
                authViewController.dismiss(animated: true)
            }
            throw error
        }
    }
    
    func linkYahooAccount(presentingViewController: UIViewController) async throws {
        guard !isLinking else {
            throw AuthError.networkError // Already linking
        }
        
        guard currentUser != nil, isTrulyAuthenticated else {
            throw AuthError.noUser
        }
        
        guard isOnline else {
            throw AuthError.offline
        }
        
        isLinking = true
        isLoading = true
        defer { 
            isLinking = false
            isLoading = false 
        }
        
        print("🔗 Attempting to link Yahoo account...")
        
        // Create a dedicated view controller that conforms to AuthUIDelegate
        let authViewController = AuthUIDelegateViewController()
        
        // Present it first so OAuth can use it
        await MainActor.run {
            presentingViewController.present(authViewController, animated: true)
        }
        
        let provider = OAuthProvider(providerID: "yahoo.com")
        provider.scopes = ["openid", "email", "profile"]
        
        do {
            // Get credential - this will present the Yahoo OAuth flow
            print("🔗 Getting Yahoo credential with provider ID: yahoo.com")
            let credential = try await provider.credential(with: authViewController)
            print("🔗 Yahoo credential received, provider: \(credential.provider)")
            
            // Dismiss the view controller
            await MainActor.run {
                authViewController.dismiss(animated: true)
            }
            
            try await linkPlatformCredential(credential, platform: .yahoo, email: nil, displayName: nil)
        } catch {
            print("❌ Yahoo linking failed: \(error.localizedDescription)")
            await MainActor.run {
                authViewController.dismiss(animated: true)
            }
            throw error
        }
    }
    
    
    // MARK: - Helper method for Google Sign-In (finds UIViewController automatically)
    func linkGoogleAccount() async throws {
        guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let rootViewController = windowScene.windows.first?.rootViewController else {
            throw AuthError.notImplemented
        }
        
        try await linkGoogleAccount(presentingViewController: rootViewController)
    }
    
    // MARK: - Unlink Platform
    func unlinkPlatform(_ platform: LinkedPlatform.PlatformType) async throws {
        guard let firebaseUser = auth.currentUser, isTrulyAuthenticated else {
            throw AuthError.noUser
        }
        
        guard let user = currentUser, let modelContext = modelContext else {
            throw AuthError.noUser
        }
        
        guard isOnline else {
            throw AuthError.offline
        }
        
        isLoading = true
        defer { isLoading = false }
        
        // Map platform type to provider ID
        let providerID: String
        switch platform {
        case .google:
            providerID = "google.com"
        case .apple:
            providerID = "apple.com"
        case .microsoft:
            providerID = "microsoft.com"
        case .yahoo:
            providerID = "yahoo.com"
        case .facebook:
            providerID = "facebook.com"
        case .twitter:
            providerID = "twitter.com"
        case .instagram:
            providerID = "instagram.com"
        }
        
        // Prevent unlinking if it's the only provider (user needs at least one way to sign in)
        if firebaseUser.providerData.count <= 1 {
            throw AuthError.cannotUnlinkLastProvider
        }
        
        do {
            try await firebaseUser.unlink(fromProvider: providerID)
            
            // Remove from local user's linked platforms
            user.linkedPlatforms.removeAll { $0.platform == platform }
            user.needsSync = true
            
            try modelContext.save()
            
            // Sync to Firestore
            if isOnline {
                try? await saveUserDataToFirestore(user)
            }
        } catch {
            throw AuthError.networkError
        }
    }
    
  private func linkPlatformCredential(_ credential: AuthCredential, platform: LinkedPlatform.PlatformType, email: String?, displayName: String?) async throws {
         guard let firebaseUser = auth.currentUser, isTrulyAuthenticated else {
             throw AuthError.noUser
         }
         
         guard let user = currentUser, let modelContext = modelContext else {
             throw AuthError.noUser
         }
         
         print("🔗 Linking platform: \(platform.rawValue), credential provider: \(credential.provider)")
         
         // Map platform to expected provider ID
         let expectedProviderID: String
         switch platform {
         case .google:
             expectedProviderID = "google.com"
         case .apple:
             expectedProviderID = "apple.com"
         case .microsoft:
             expectedProviderID = "microsoft.com"
         case .yahoo:
             expectedProviderID = "yahoo.com"
         case .facebook:
             expectedProviderID = "facebook.com"
         case .twitter:
             expectedProviderID = "twitter.com"
         case .instagram:
             expectedProviderID = "instagram.com"
         }
         
         // Verify credential provider matches expected platform
         guard credential.provider == expectedProviderID else {
             print("❌ Provider mismatch: Expected \(expectedProviderID) for platform \(platform.rawValue), but got \(credential.provider)")
             throw AuthError.networkError
         }
         
         print("✅ Provider verified: \(credential.provider) matches \(platform.rawValue)")
         
         do {
             let result = try await firebaseUser.link(with: credential)
             let linkedUser = result.user
             
             var platformEmail = email
             // Provider display names are discarded — real names are never stored
             // locally or in Firestore (owner decision, F-6 rework).
             _ = displayName

             // Extract provider data - look for the provider we just linked. N3: a provider's
             // phone number is never copied (no phone path exists; owner "Delete it").
             for providerData in linkedUser.providerData {
                 if providerData.providerID == expectedProviderID {
                     platformEmail = platformEmail ?? providerData.email
                     break
                 }
             }
             
             // Check username conflict (only if username wasn't manually changed)
             if !user.isUsernameManuallyChanged {
                 let excludingId = user.firebaseUID ?? user.id
                 if try await isUsernameTaken(user.userName, excludingUserId: excludingId) {
                     await showUsernameConflictDialogForLinking(platform: platform)
                     try? await firebaseUser.unlink(fromProvider: expectedProviderID)
                     return
                 }
             }
             
             // The entry stays local + private/contact; nothing of it is serialized to the
             // peer-readable users/{uid} doc (LinkedPlatformFirestore, SRS L123).
             let platformInfo = LinkedPlatform(
                 platform: platform,
                 platformUserId: linkedUser.uid,
                 linkedAt: .now,
                 email: platformEmail,
                 displayName: nil
             )

             if !user.linkedPlatforms.contains(where: { $0.platform == platform }) {
                 user.linkedPlatforms.append(platformInfo)
             }

             if let email = platformEmail, user.email == nil {
                 user.email = email
             }
             
             try modelContext.save()
             try await saveUserDataToFirestore(user)
         } catch {
             throw AuthError.networkError
         }
     }
     
     /// Show username conflict dialog during linking
     private func showUsernameConflictDialogForLinking(platform: LinkedPlatform.PlatformType) async {
         guard let user = currentUser else { return }
         
         conflictDialogMessage = "Your username '%@' is already taken. Please choose a new username to link your %@ account.".localized(user.userName, platform.rawValue)
         conflictDialogNewUsername = ""
         showUsernameConflictDialog = true
         
         await withCheckedContinuation { continuation in
             usernameConflictResolver = { newUsername in
                 continuation.resume()
                 self.usernameConflictResolver = nil
                 
                 if let username = newUsername {
                     Task { @MainActor in
                         do {
                             try await self.updateUserName(username)
                             // Retry linking after username update
                             // Note: This would need to be handled by the caller
                         } catch {
                             self.errorMessage = error.localizedDescription
                         }
                     }
                 } else {
                     Task { @MainActor in
                         self.errorMessage = "Account linking cancelled.".localized
                     }
                 }
             }
         }
     }
    // MARK: - User Management
    
    func updateUserName(_ newName: String) async throws {
        guard let user = currentUser else {
            throw AuthError.noUser
        }
        
        let trimmedName = UsernameValidation.trimmed(newName)
        if let failure = UsernameValidation.failure(for: trimmedName) {
            throw AuthError.usernameValidationFailure(failure)
        }
        
        guard trimmedName != user.userName else {
            return
        }
        
        let excludingId = user.firebaseUID ?? user.id
        guard try await !isUsernameTaken(trimmedName, excludingUserId: excludingId) else {
            throw AuthError.usernameTaken
        }
        
        user.updateUserName(trimmedName, isManual: true)
        user.needsSync = true
        
        if let modelContext = modelContext {
            try modelContext.save()
        }
        
        if isOnline {
            Task {
                try? await saveUserDataToFirestore(user)
            }
        }
    }
  
  /// Resolve username conflict
     func resolveUsernameConflict(newUsername: String?) {
         usernameConflictResolver?(newUsername)
     }
    
    /// Update login tracking (login timestamps only — never location).
    private func updateLoginTracking() async {
        guard let user = currentUser,
              let modelContext = modelContext else {
            return
        }
        
        // Debounce: Only track if it's been more than 5 seconds since last tracking
        if let lastTracking = lastLoginTrackingTime,
           Date().timeIntervalSince(lastTracking) < 5.0 {
            // Too soon since last tracking, skip
            return
        }
        
        // Update last tracking time
        lastLoginTrackingTime = .now
        
        // Always update last login date
        let loginDate = Date()
        user.lastDateLoggedIn = loginDate
        user.lastUpdated = loginDate
        
        // Login never captures location (COPPA: silent login-location flow removed).
        // The stored property survives only because the SwiftData schema is frozen; scrub
        // any coordinates a pre-removal build persisted locally.
        if !user.lastLoginLocation.isEmpty {
            user.lastLoginLocation = []
        }

        try? modelContext.save()

        // Login tracking must not full-profile sync (avoids overwriting username/contact
        // with stale local SwiftData before Firestore hydrate).
        // F-6 (FR-27): the merge write could create a skeleton users/{uid} doc for a
        // flow-created uid awaiting its declaration, so it honors the same hold
        // (best-effort; next login re-stamps). No other account is ever held.
        // FR-60(c): a detached uid is held here too. This exact write — `lastDateLoggedIn` +
        // `lastUpdated`, `setData(merge: true)` — is what resurrected a deleted child's
        // document on the next relaunch.
        // FR-60(b)/(d): and an unconsented child with nobody deciding about them writes
        // nothing at all — a login timestamp is a server footprint like any other, and this
        // exact merge is what the FR-60(c) note below is about.
        let ageGateAllowsWrite = !AgeGateProfileWritePolicy.isProfileWriteHeld(
            userUid: user.firebaseUID,
            pendingDeclarationUserIds: AgeGateStore.shared.pendingDeclarationUserIds,
            detachedIdentityUserIds: AgeGateStore.shared.detachedIdentityUserIds
        ) && !UnconsentedChildCloudWritePolicy.isWriteHeld(
            isUnconsentedChild: ChildRestrictedModeService.shared.isRestrictedUnconsentedChild,
            isFamilyApprovalPending: ChildRestrictedModeService.shared.isFamilyApprovalPending,
            // The store is the authority (same read every other hold uses). Since SRS L121,
            // point 2 B, this term no longer opens anything here: the last term below holds
            // the login date for every child without consent, the consent attempt included.
            isSeekingConsentNow: AgeGateStore.shared.isSeekingConsent(userId: user.firebaseUID)
        ) && !UnconsentedChildCloudWritePolicy.isUnresolvedAnonymousLaunchWriteHeld(
            // SRS §3.1.1 item 5: a reinstall restores the Keychain uid with every device
            // child marker wiped, so the hold above can be blind on the process's first
            // answer. Tri-state server resolution is the backstop — an anonymous session
            // nobody has classified yet writes nothing (FR-19: nil is never "not child").
            isAnonymousSession: auth.currentUser.map(Self.isUncredentialedSession) ?? false,
            resolvedIsChildAccount: user.firebaseUID.flatMap {
                UserRepository.shared.isChildAccount(for: $0)
            }
        )
        // SRS L121, point 2 B: no login date before a parent has confirmed, also while a
        // family decides. The full save at consent carries the date.
        && !ChildRestrictedModeService.shared.isRestrictedUnconsentedChild
        if isOnline, ageGateAllowsWrite, let firebaseUID = user.firebaseUID {
            Task {
                do {
                    try await updateLoginTimestampsInFirestore(userId: firebaseUID, loginDate: loginDate)
                } catch {
                    #if DEBUG
                    print("⚠️ Failed to update login timestamps: \(error)")
                    #endif
                }
            }
        }
    }

    /// Patches only login timestamps — never identity or private contact.
    ///
    /// SRS L110: and the home state or province, when `HomeRegionUploadPolicy` allows it. It
    /// is the answer the player gave on the age screen, not a place captured at login. This
    /// write runs at every session start behind the holds of the profile save (and, since
    /// SRS L121 point 2 B, not at all for a child without consent), so a place that could
    /// not go with an earlier save (the 24-hour hold, a sign-in to an existing account)
    /// goes up at the next start. A child's place goes up with the full save at consent.
    private func updateLoginTimestampsInFirestore(userId: String, loginDate: Date) async throws {
        var data: [String: Any] = [
            "lastDateLoggedIn": Timestamp(date: loginDate),
            "lastUpdated": Timestamp(date: loginDate),
        ]
        assert(
            Set(data.keys) == AuthProfileSyncPolicy.loginTimestampFieldKeys,
            "Login tracking must only write AuthProfileSyncPolicy.loginTimestampFieldKeys"
        )
        if let homeRegionId = HomeRegionUploadPolicy.homeRegionIdToSendNow() {
            data[HomeRegion.profileFieldKey] = homeRegionId
        }
        try await db.collection("users").document(userId).setData(data, merge: true)
    }
    
    // MARK: - Helper Methods
    
    private func handleAuthStateChange(_ user: User?) async {
        // SRS L99: read BEFORE the load below. A provisioning flow owns its uid until it has
        // rebound local play to it; its own identity change triggers the flush (RootView, when
        // the device reads online; offline, the reachability-edge flush sends the rows).
        let provisioningUid = user.map { uidsBeingProvisionedLocally.contains($0.uid) } ?? true
        if let firebaseUser = user {
            // Uncredentialed, not merely anonymous: a transferred child's revoked session
            // (their OLD device after a transfer) vanishes the same way and must settle the
            // same way, instead of leaving a sessionless child row behind.
            lastObservedAnonymousUid = Self.isUncredentialedSession(firebaseUser) ? firebaseUser.uid : nil
            lastObservedUncredentialedSessionWasCustomToken = !firebaseUser.isAnonymous && firebaseUser.providerData.isEmpty
            await loadUserFromFirebase(firebaseUser)
        } else {
            // Firebase signed out
            isAuthenticated = false
            await releaseVanishedAnonymousIdentityIfNeeded()
        }
        // COPPA F-7 (FR-23 trigger 1 of 2): every identity transition re-applies the
        // child session postures (ads config, analytics, location, paywall) AFTER the
        // fresh `users/{uid}` read above resolved the projection. The second trigger
        // is the coordinator's own `.userProfilesMerged` observer.
        ChildSessionPostureCoordinator.shared.applyPostures(trigger: .identityTransition)
        // SRS L99: gameplay rows held because Firebase had no user yet (restored after the launch
        // flush, same uid) go up now, with no foreground and no new find. A no-op unless the last
        // drain was held for exactly that reason. After the postures, so the FR-28 hold is current.
        let reportedUid = user?.uid
        if GameplaySyncOnSignInPolicy.flushesHeldNoSignInRowsWhenFirebaseReportsUser(
            reportedUid: reportedUid,
            wasBeingProvisionedAtStart: provisioningUid,
            currentAuthUid: auth.currentUser?.uid,
            isIdentityDetached: reportedUid.map { AgeGateStore.shared.isIdentityDetached($0) } ?? false
        ) {
            await SyncCoordinator.shared.flushGameplayHeldForNoSignIn()
        }
    }
    
    /// FR-60(c) zombie guard. The uid of the last ANONYMOUS session this service observed.
    ///
    /// When Firebase's own token refresh discovers the Auth user is gone it force-signs-out,
    /// and the listener fires with `nil` — the only notice the client ever gets. An anonymous
    /// uid has no credentials, so a session lost that way is unrecoverable by construction:
    /// keeping it on `AppUser.firebaseUID` only blocks re-provisioning forever, because both
    /// `signInAnonymously` and `ChildConsentRedemptionPolicy.requiresProvisioning`
    /// short-circuit on a non-nil uid.
    private var lastObservedAnonymousUid: String?
    /// Whether `lastObservedAnonymousUid` was a custom-token (transferred child) session. A
    /// vanished one is the OLD device after a transfer: the profile it wears belongs to the
    /// account that moved, and goes with it (`IdentityDetachReason.transferredAwayIdentity`).
    private var lastObservedUncredentialedSessionWasCustomToken = false

    /// Uids a provisioning flow in THIS service is currently attaching to the local player.
    ///
    /// Firebase fires the auth-state listener the moment a uid exists — before the flow has
    /// had a chance to write it onto the local `AppUser`. The listener's bootstrap then sees
    /// "brand-new uid, no local row, no cloud doc" and does the one thing that is right for a
    /// genuine new account and catastrophic here: it builds a SECOND `AppUser` with a
    /// device-default username and no avatar, publishes it as `currentUser`, and saves it to
    /// Firestore over the profile the flow was about to write.
    ///
    /// The flow owns the uid until it says otherwise: it does its own bind, profile write and
    /// fresh read, so the bootstrap has nothing to add and every reason to stay out.
    private var uidsBeingProvisionedLocally: Set<String> = []

    /// Uids whose local detach is mid-flight — see `detachAnonymousIdentityLocally`.
    private var detachesInFlightUids: Set<String> = []

    // The consent-seeking window used to live here, as a private `Set<String>` scoped by
    // `defer` to whichever method opened it. It now lives on `AgeGateStore`
    // (`beginConsentSeeking` / `isSeekingConsent`) because both write choke points have to
    // read the same answer and the repository layer cannot see a private field on this
    // service — see `UnconsentedChildCloudWritePolicy.isWriteHeld(isSeekingConsentNow:)`.

    /// Returns the device to an unprovisioned local-first session after an anonymous Auth
    /// session vanished underneath it. Deliberate sign-outs cannot reach the body: they
    /// either clear `currentUser` first (`hardSignOutAndResetToGuest`,
    /// `finalizeDeletedAccountLocally`) or apply only to registered accounts (`signOut`).
    private func releaseVanishedAnonymousIdentityIfNeeded() async {
        guard let uid = lastObservedAnonymousUid else { return }
        lastObservedAnonymousUid = nil
        let wasCustomToken = lastObservedUncredentialedSessionWasCustomToken
        lastObservedUncredentialedSessionWasCustomToken = false
        guard auth.currentUser == nil,
              let user = currentUser,
              user.firebaseUID == uid else { return }

        // Device pass 2026-08-16 (bug 1): ONE teardown for both zombie paths. This used to
        // retire the uid and stop there, leaving `activeFamilyId`, `email`, `linkedPlatforms`
        // and the pending-approval flag pointing at an account that no longer exists — a
        // session that is uid-less by one measure and still in a family by another. Every
        // surface that mixes those two reads renders a hybrid. `detachAnonymousIdentityLocally`
        // is the settle; the redundant `signOut()` inside it is a no-op here (Firebase already
        // signed this session out, which is why the listener fired at all).
        await detachAnonymousIdentityLocally(
            uid: uid,
            reason: wasCustomToken ? .transferredAwayIdentity : .vanishedAnonymousSession
        )
    }

    private func loadUserFromFirebase(_ firebaseUser: User) async {
        guard let modelContext = modelContext else { return }

        let firebaseUID = firebaseUser.uid

        // Owner device pass 2026-08-15: the redemption-provisioned child lost their chosen
        // avatar and username. This is the race that ate them. `signInAnonymously` mints the
        // uid, and Firebase fires the auth-state listener for it BEFORE the flow has written
        // that uid onto the local `AppUser` — so this bootstrap finds no local row for a
        // brand-new uid, resolves `.createLocalThenTrackLogin`, and builds a SECOND `AppUser`
        // with a device-default username and no avatar, publishes it as `currentUser`, and
        // saves THAT to Firestore. The flow's own profile write then has nothing left to
        // carry. Under FR-60 the stakes changed: the local player now holds a real, chosen
        // profile for days before the uid exists.
        guard !uidsBeingProvisionedLocally.contains(firebaseUID) else { return }

        // FR-60(c) one-way ratchet (device pass 2026-08-16, bug 1). A uid this device retired
        // is never adopted again, whatever the server currently shows. The check below only
        // detaches on a CONFIRMED-ABSENT document, and a resurrection write puts a document
        // back — so without this the ratchet could be un-ratcheted by the very write it exists
        // to prevent, and the session would settle back onto the dead identity for good.
        if AgeGateStore.shared.isIdentityDetached(firebaseUID) {
            await detachAnonymousIdentityLocally(uid: firebaseUID, reason: .alreadyDetachedIdentity)
            return
        }

        // Check if user exists locally
        let descriptor = FetchDescriptor<AppUser>(
            predicate: #Predicate<AppUser> { $0.firebaseUID == firebaseUID || $0.id == firebaseUID }
        )

        var existingUser = try? modelContext.fetch(descriptor).first

        let loadStatus: AuthProfileSyncPolicy.DocumentLoadStatus
        var loadedCloudUser: AppUser?
        var loadedServerCreatedAt: Date?
        var loadedFromServer = false
        do {
            if let loaded = try await loadUserDataFromFirestore(userId: firebaseUID) {
                loadStatus = .found
                loadedCloudUser = loaded.user
                loadedServerCreatedAt = loaded.serverCreatedAt
                loadedFromServer = loaded.isFromServer
            } else {
                loadStatus = .notFound
                // SRS L71: no server record for an account the Keychain handed back. The
                // bootstrap below creates one without a child mark; that must not read as
                // "not a child's" at the age answer.
                if AgeGateStore.shared.isKeychainRestoredSession(firebaseUID) {
                    AgeGateStore.shared.markKeychainRestoredSessionHadNoServerRecord()
                }
            }
        } catch {
            loadStatus = .failed
            #if DEBUG
            print("⚠️ Failed to load user \(firebaseUID) from Firestore: \(error)")
            #endif
        }
        
        // FR-60(c) zombie guard, ahead of every branch below. A uid this device DECLARED has
        // a `users/{uid}` by construction — the declaration is a server write — so a
        // CONFIRMED absence can only mean the account was deleted (captain decline, or
        // remove-and-delete). Left alone, `.keepLocalThenTrackLogin` runs
        // `updateLoginTracking()` on the way out and RESURRECTS the document as a flagless
        // `{lastDateLoggedIn, lastUpdated}` create — a deleted child reappearing server-side,
        // reading back as an adult because rules forbid `isChildAccount` on create.
        //
        // Only ABSENCE acts. A present-but-flagless document is deliberately not treated as
        // deletion: that is also what a manager CORRECTION leaves behind, and detaching an
        // anonymous session is irreversible.
        if DetachedIdentityDetectionPolicy.requiresDetach(
            isAnonymousSession: Self.isUncredentialedSession(firebaseUser),
            documentStatus: Self.selfDocumentStatus(for: loadStatus),
            wasDeclaredByThisDevice: AgeGateStore.shared.isDeclaredChildUserId(firebaseUID)
        ) {
            await detachAnonymousIdentityLocally(uid: firebaseUID, reason: .serverDeletedIdentity)
            return
        }

        // Re-sample after the network wait. The first read happened BEFORE the Firestore
        // await, and a provisioning flow can attach this uid to the local player during it —
        // acting on the stale sample is what creates the duplicate, default-profile `AppUser`.
        existingUser = (try? modelContext.fetch(descriptor).first) ?? existingUser

        let action = AuthProfileSyncPolicy.bootstrapAction(
            hasLocalUser: existingUser != nil,
            load: loadStatus
        )
        DeviceTransferDiagnostics.log(
            "bootstrap uid=\(firebaseUID.prefix(8)) anonymous=\(firebaseUser.isAnonymous) localRow=\(existingUser != nil) load=\(loadStatus) action=\(action) "
            + "cloudName=\(loadedCloudUser?.userName ?? "-") cloudFamily=\(loadedCloudUser?.activeFamilyId ?? "-")"
        )

        switch action {
        case .applyCloudThenTrackLogin:
            guard let existingUser, let cloud = loadedCloudUser else { return }
            if existingUser.id != firebaseUID {
                existingUser.id = firebaseUID
            }
            existingUser.firebaseUID = firebaseUID
            // SRS L104: the row takes the server's creation date (a moved child's row still
            // holds this phone's date here).
            AuthProfileSyncPolicy.applyCloudProfile(
                cloud,
                to: existingUser,
                isAnonymous: Self.isUncredentialedSession(firebaseUser),
                serverCreatedAt: loadedServerCreatedAt,
                keepsHeldLocalValues: UnconsentedChildCloudWritePolicy.keepsHeldLocalValuesNow(
                    of: existingUser, userId: firebaseUID
                )
            )
            try? modelContext.save()
            // SRS L104: no date step at a load. A sign-in runs the load twice, so this row
            // may have been built a moment ago from a record without a date (its date is
            // "now"); the step starts only after a profile save.
            if loadedServerCreatedAt != nil, loadedFromServer {
                creationDateConfirmedUserIds.insert(firebaseUID)
            }
            currentUser = existingUser
            isAuthenticated = true
            await updateLoginTracking()
            
        case .keepLocalThenTrackLogin:
            guard let existingUser else { return }
            if existingUser.id != firebaseUID {
                existingUser.id = firebaseUID
            }
            existingUser.firebaseUID = firebaseUID
            try? modelContext.save()
            currentUser = existingUser
            isAuthenticated = true
            if loadStatus == .failed {
                AnalyticsService.shared.log(.authProfileHydrateFailed(outcome: "keep_local"))
            }
            await updateLoginTracking()
            
        case .insertCloudThenTrackLogin:
            guard let cloud = loadedCloudUser else { return }
            if Self.isUncredentialedSession(firebaseUser) {
                cloud.email = nil
            }
            // SRS L104: no date step at a load (it starts only after a profile save); this
            // row was just built from the server record.
            if loadedServerCreatedAt != nil, loadedFromServer {
                creationDateConfirmedUserIds.insert(firebaseUID)
            }
            modelContext.insert(cloud)
            try? modelContext.save()
            currentUser = cloud
            isAuthenticated = true
            await updateLoginTracking()
            
        case .createLocalThenTrackLogin:
            let email = Self.isUncredentialedSession(firebaseUser) ? nil : firebaseUser.email
            await createNewUserFromFirebase(firebaseUser, email: email, userName: nil)
            await updateLoginTracking()

        case .abortWithoutCreate:
            AnalyticsService.shared.log(.authProfileHydrateFailed(outcome: "abort_no_create"))
            // Do not invent a guest username or full-save over a possibly existing cloud doc.
        }
    }

    /// Real names are never collected (owner decision, F-6 rework).
    ///
    /// F-6 (FR-27): this is the ONE choke point that provisions a brand-new
    /// `users/{uid}` — reached both from the explicit registration call and from the
    /// auth-state-listener bootstrap (`AuthProfileSyncPolicy.createLocalThenTrackLogin`,
    /// which only fires when the cloud doc is CONFIRMED ABSENT, i.e. never for a
    /// pre-existing account). It binds and delivers the under-13 declaration itself, so
    /// the declare-before-write ordering no longer depends on which task gets here first.
    private func createNewUserFromFirebase(_ firebaseUser: User, email: String?, userName: String?) async {
        guard let modelContext = modelContext else { return }

        let firebaseUID = firebaseUser.uid
        let deviceId = DeviceIdentifier.getDeviceIdentifier()

        // FR-60(b) promotion: when this uid is being minted for the device's own
        // UNPROVISIONED local player, the profile they already chose comes with them.
        // Defence in depth behind `uidsBeingProvisionedLocally` — that guard keeps this path
        // out of the provisioning race entirely, but if anything else ever reaches here for a
        // local-first player, defaults must not be what gets published to their new family.
        let localPlayer = LocalPlayerPromotionPolicy.carriesLocalProfile(
            isAnonymousSession: Self.isUncredentialedSession(firebaseUser),
            localPlayerHasFirebaseUid: currentUser?.firebaseUID != nil
        ) ? currentUser : nil

        let defaultUsername = userName
            ?? localPlayer?.userName
            ?? DeviceIdentifier.generateDefaultUsername(deviceId: deviceId)
        let carriedAvatarId = localPlayer?.avatarId
        let carriedRingId = localPlayer?.equippedRingId
        let carriedAvatarVariantId = localPlayer?.equippedAvatarVariantId
        let carriedManualUsername = userName != nil
            || (localPlayer?.isUsernameManuallyChanged ?? false)
        let previousPlayIdentity = localPlayer.map { $0.firebaseUID ?? $0.id }

        // F-6 (FR-27) — BIND BEFORE PUBLISHING. Synchronous, no await, and ahead of
        // `currentUser` below: the moment this uid becomes observable, SwiftUI can run
        // `handleHomeOnAppear` (or, since SRS L108 part 5, `handleCurrentUserIdChange`)
        // → `AppPrefsStore.load` → `updateGameDefaults`, and every
        // `users/{uid}` writer decides whether it is held by consulting
        // `pendingDeclarationUserIds`. Binding after the `await` on the declaration
        // would leave a window in which those writers see an unbound uid and create a
        // FLAGLESS document for a child. The network half runs below.
        AgeGateStore.shared.bindPendingDeclaration(toUserId: firebaseUID)
        AgeGateStore.shared.bindTeenDeclaration(toUserId: firebaseUID, currentYearMonth: TeenDeclarationPolicy.currentYearMonth())

        // FR-60(d): the promoted player's local history follows them onto the new uid,
        // before `currentUser` publishes it.
        if let previousPlayIdentity {
            rebindLocalPlayIdentity(from: previousPlayIdentity, to: firebaseUID)
        }

        let newUser = AppUser(
            id: firebaseUID,
            userName: defaultUsername,
            email: email,
            deviceIdentifier: deviceId,
            isUsernameManuallyChanged: carriedManualUsername,
            firebaseUID: firebaseUID
        )
        newUser.avatarId = carriedAvatarId
        newUser.equippedRingId = carriedRingId
        newUser.equippedAvatarVariantId = carriedAvatarVariantId
        newUser.localIDBeforeFirebase = previousPlayIdentity

        modelContext.insert(newUser)
        try? modelContext.save()

        currentUser = newUser
        isAuthenticated = true

        // F-6 (FR-27) declare-before-write, at the provisioning choke point itself.
        // No-op unless this identity epoch answered under-13; on failure the write
        // below stays held (queued; the choke point retries).
        _ = await ensureFlowChildDeclaration(flowUid: firebaseUID)
        // SRS L125 v2: the teen twin. Never holds the profile write.
        await ensureFlowTeenDeclaration(flowUid: firebaseUID)

        do {
            try await saveUserDataToFirestore(newUser)
            // COPPA F-7 (FR-19): fresh-read the just-created doc so the child
            // projection resolves this session (see signInAnonymously note).
            await UserRepository.shared.refreshUsersFromFirestoreIfPresent(userIds: [firebaseUID])
        } catch {
            #if DEBUG
            print("⚠️ Failed to save new user \(firebaseUID) to Firestore: \(error)")
            #endif
        }
    }
    
    /// Real names are never collected (owner decision, F-6 rework): the provider's
    /// display name is discarded — never split into first/last, never stored locally
    /// or in Firestore.
    private func updateUserFromOAuth(_ firebaseUser: User, email: String?, displayName: String?) async {
        guard let modelContext = modelContext,
              let user = currentUser else { return }

        // Update user info from OAuth
        if let email = email, user.email == nil {
            user.email = email
        }

        _ = displayName // provider names are intentionally dropped

        try? modelContext.save()
        try? await saveUserDataToFirestore(user)
    }
    
    // MARK: - Firestore Serialization
    
    /// Loads `users/{userId}` (+ own `private/contact` when applicable).
    /// - Returns: profile when the document exists; `nil` only when it is confirmed absent.
    ///   `serverCreatedAt` is the record's own `createdAt`, nil when it has none (SRS L104;
    ///   the decoded profile says "now" then). `isFromServer` is false when the snapshot came
    ///   from the local cache or carries this phone's writes the server has not yet accepted.
    /// - Throws: on Firestore/network/read failures (callers must not treat throws as "missing").
    private func loadUserDataFromFirestore(userId: String) async throws -> (user: AppUser, serverCreatedAt: Date?, isFromServer: Bool)? {
        // §3.1.1 item 7 (2026-08-28): entry-level twin of the bootstrap gate — this read
        // is cache-tolerant, and the client cache still holds the pre-deletion document
        // for a retired identity. Hydrating from it resurrects the row the residue
        // teardown just converged. All callers refuse a detached uid here.
        guard !AgeGateStore.shared.isIdentityDetached(userId) else { return nil }
        let docRef = db.collection("users").document(userId)
        let document = try await docRef.getDocument()
        
        guard document.exists, let data = document.data() else {
            return nil
        }

        UserRepository.shared.ingestEntitlementTags(
            userId: userId,
            tags: UserRepository.parseEntitlementTags(from: data)
        )
        // COPPA §7.1 projection (F-7): fresh-read resolution of the server-owned
        // child flag. Never mirrored into AppUser/SwiftData (§7.4). FR-19: only a
        // server-resolved snapshot may confirm not-child; a cached or
        // pending-write snapshot leaves the projection nil (held).
        if ChildFlagIngestPolicy.mayIngest(
            isFromCache: document.metadata.isFromCache,
            hasPendingWrites: document.metadata.hasPendingWrites
        ) {
            UserRepository.shared.ingestChildAccountResolution(
                userId: userId,
                UserRepository.parseChildAccountResolution(from: data)
            )
            // COPPA FR-88: this session's first server-resolved answer to "is a family still
            // deciding about me?". It is the read that unsticks a device whose optimistic
            // "waiting for approval" flag outlived a decline — see
            // `FamilyApprovalPendingPolicy`. Same provenance gate as the child flag.
            UserRepository.shared.ingestPendingFamilyRequest(
                userId: userId,
                isPresent: UserRepository.parsePendingFamilyRequestPresence(from: data)
            )
        }
        var user = appUserFromFirestoreData(data, id: userId)

        // Own contact may live only under private/contact after PII strip.
        if userId == Auth.auth().currentUser?.uid {
            let contactSnap = try? await docRef.collection("private").document("contact").getDocument()
            if let contact = contactSnap?.data() {
                if let email = contact["email"] as? String, !email.isEmpty {
                    user.email = email
                }
                // N3: a phone number is never read back (a stale dev `phoneNumber` here is ignored).
                // The linked-platform list is owner-only too (SRS L123: read from here).
                user.linkedPlatforms = LinkedPlatformFirestore.merging(
                    user.linkedPlatforms,
                    privateEntries: contact["linkedPlatforms"] as? [[String: Any]]
                )
            }
        }

        return (
            user,
            (data["createdAt"] as? Timestamp)?.dateValue(),
            !document.metadata.isFromCache && !document.metadata.hasPendingWrites
        )
    }
    
    func saveUserDataToFirestore(_ user: AppUser, extraFields: [String: Any] = [:]) async throws {
        let syncUserId = user.firebaseUID ?? user.id

        // F-6 (FR-27, flow-scoped): the ONLY profile writes ever held are the uids a
        // registration flow provisioned while their under-13 declaration is outstanding
        // — retried here (declaration first, then the write). Existing accounts are
        // never held, and a stored answer can never declare a pre-existing uid.
        // FR-60(c): a DETACHED uid is held permanently and is never queued for retry — the
        // account behind it is gone, there is no declaration left to deliver, and the write
        // would recreate the very document the server deleted.
        //
        // Both id fields are checked, not just `firebaseUID ?? id`: a detach nils `firebaseUID`
        // and deliberately leaves the retired uid on `id` (so `firebaseUID ?? id` still resolves
        // the player's local rows), and a row can reach here from either direction.
        let store = AgeGateStore.shared
        if store.isIdentityDetached(syncUserId)
            || store.isIdentityDetached(user.firebaseUID)
            || store.isIdentityDetached(user.id) {
            user.needsSync = false
            try? modelContext?.save()
            return
        }

        // §3.1.1 item 7 (2026-08-28): the resurrection seal. A captain's remove-and-delete
        // happens OUT-OF-BAND on this device — the two holds around this line can't see it
        // (the uid is not yet detached and the client still believes itself consented), and
        // the stateless JWT keeps authenticating, so this very write would RECREATE the
        // `users/{uid}` the server just deleted, reaper-proof. A forced refresh consults
        // the Auth server; a definitive death verdict routes to the detach instead of the
        // write. Scoped to declared-child anonymous sessions — the only population an
        // out-of-band deletion can orphan — so every other save pays nothing.
        if auth.currentUser.map(Self.isUncredentialedSession) == true,
           auth.currentUser?.uid == syncUserId,
           store.isDeclaredChildUserId(syncUserId),
           await confirmedIdentityDeathBySelfProbe() {
            await detachAnonymousIdentityLocally(uid: syncUserId, reason: .serverDeletedIdentity)
            return
        }

        // FR-60(b)/(d) (device pass 2026-08-17, bug 2). The two holds above cover a uid that
        // OWES a declaration and a uid that is DEAD. Neither covers the population in between:
        // a child who provisioned at share-code entry and whose redemption then went nowhere —
        // wrong code, throttle, or a decline that spared the account. They hold a live
        // anonymous uid with no consent and nobody deciding, and this writer treated them as
        // an ordinary account: one avatar change published a child's name and avatar to a
        // server holding no consent for either. FR-60(d) puts the profile write AFTER consent;
        // FR-88's server-truth pending projection is what makes the window's END observable.
        //
        // Held, not failed: the edit stays local and applies in full, exactly as the FR-28
        // gameplay-sync pause already behaves for this same session.
        if UnconsentedChildCloudWritePolicy.isWriteHeld(
            isUnconsentedChild: ChildRestrictedModeService.shared.isRestrictedUnconsentedChild,
            isFamilyApprovalPending: ChildRestrictedModeService.shared.isFamilyApprovalPending,
            isSeekingConsentNow: store.isSeekingConsent(userId: syncUserId)
        ) {
            // Dirty, not discarded — unlike the detached branch above, this hold can LIFT
            // (consent arrives, or a new code is entered), and FR-28h late-replay carries the
            // local history across that boundary. Deliberately NOT enqueued: a queued job
            // would come straight back here and burn retries against a hold that only a
            // captain can release.
            user.needsSync = true
            try? modelContext?.save()
            return
        }

        if AgeGateProfileWritePolicy.isProfileWriteHeld(
            userUid: syncUserId,
            pendingDeclarationUserIds: AgeGateStore.shared.pendingDeclarationUserIds
        ) {
            guard await ensureFlowChildDeclaration(flowUid: syncUserId) else {
                user.needsSync = true
                try? syncCoordinator?.enqueueUserProfileSync(userId: syncUserId)
                try? modelContext?.save()
                return
            }
        }

        guard isOnline else {
            user.needsSync = true
            try? syncCoordinator?.enqueueUserProfileSync(userId: syncUserId)
            try? modelContext?.save()
            return
        }

        // SRS L125 v2: the retry of a teen declaration that has not landed (offline at
        // sign-up). Only an account bound at sign-up has one; the write is never held.
        if AgeGateStore.shared.pendingTeenDeclaration(forUserId: syncUserId) != nil {
            await ensureFlowTeenDeclaration(flowUid: syncUserId)
        }
        
        guard let firebaseUID = user.firebaseUID else {
            user.needsSync = true
            try? syncCoordinator?.enqueueUserProfileSync(userId: syncUserId)
            try? modelContext?.save()
            return
        }
        
        let docRef = db.collection("users").document(firebaseUID)
        var data = firestoreDataFromAppUser(user)
        for (key, value) in extraFields {
            data[key] = value
        }
        // COPPA §7.4 write guard: the child flag is server-owned (FR-7); no client
        // profile write may ever carry it.
        assert(data["isChildAccount"] == nil, "isChildAccount is server-owned (COPPA FR-7); never written by the client")
        data["isChildAccount"] = nil
        // SRS v3 item 40: same for the consent proxy — the rules refuse any change to it.
        assert(data["activeFamilyId"] == nil, "activeFamilyId is server-owned (SRS v3 item 40); never written by the client")
        data["activeFamilyId"] = nil
        // SRS L104: same for the creation date — it is set once, by the date step, and the
        // rules refuse any change to it.
        assert(data["createdAt"] == nil, "the creation date is set once by the date step (SRS L104); never written by the profile save")
        data["createdAt"] = nil
        // SRS L121, point 2 B (owner 2026-12-20): a child without a parent's consent sends
        // the nickname and the avatar and nothing else, in every state this save can run in
        // (the code-entry attempt, a family deciding, the wait for the e-mail). The row stays
        // marked, and the full profile goes up once consent is given
        // (`ChildRestrictedDataRecoveryService`). No date step, no contact record, no
        // progression call and no home state before that.
        if ChildRestrictedModeService.shared.isRestrictedUnconsentedChild {
            let sentBeforeConsent = UnconsentedChildCloudWritePolicy.profileSentBeforeConsent(from: data)
            try await docRef.setData(sentBeforeConsent, merge: true)
            user.needsSync = true
            try? modelContext?.save()
            return
        }
        // SRS L110 (owner 2026-12-19): the home state or province chosen with the age answer
        // rides this save when `HomeRegionUploadPolicy` allows it (a child's only once consent
        // is given). Otherwise the field is left out, never deleted.
        if let homeRegionId = HomeRegionUploadPolicy.homeRegionIdToSendNow() {
            data[HomeRegion.profileFieldKey] = homeRegionId
        }
        try await docRef.setData(data, merge: true)
        // SRS L104: the date step starts here, after the profile write, and is not awaited.
        startCreationDateStep(userId: firebaseUID)
        try await savePrivateContact(for: user, userId: firebaseUID)
        await ensureUserProgressionDocumentIfPossible(userId: firebaseUID)
        await ensureFounderEntitlementIfPossible(userId: firebaseUID)
        
        user.lastSyncedToFirebase = .now
        user.needsSync = false
        try? modelContext?.save()
    }

    /// Writes normalized contact under users/{uid}/private/contact for search indexes,
    /// plus the owner-only linked-platform rows (FR-43; the whole list since SRS L123).
    /// Non-destructive: a missing local email is omitted (never cleared with null).
    /// N3: no phone number is ever written.
    private func savePrivateContact(for user: AppUser, userId: String) async throws {
        var contact: [String: Any] = ContactSearchNormalization.privateContactMergeFields(
            email: user.email
        ) ?? [:]

        if let platformContacts = LinkedPlatformFirestore.privateContactEntries(from: user.linkedPlatforms) {
            contact["linkedPlatforms"] = platformContacts
        }

        guard !contact.isEmpty else { return }
        // L59: the welcome e-mail follows the app's language; never stored for a child
        // session. Only rides on a write that happens anyway (after the guard above).
        switch WelcomeEmailLanguagePolicy.decision(
            writeCarriesEmail: contact["email"] != nil,
            isChildSession: ChildRestrictedModeService.shared.isChildAccountSession,
            appLocalization: FamilyChildStatusPayload.appLocalization
        ) {
        case .write(let language):
            contact[WelcomeEmailLanguagePolicy.languageField] = language
        case .remove:
            contact[WelcomeEmailLanguagePolicy.languageField] = FieldValue.delete()
        case .leaveAlone:
            break
        }
        contact["updatedAt"] = FieldValue.serverTimestamp()
        try await db.collection("users").document(userId)
            .collection("private").document("contact")
            .setData(contact, merge: true)
    }

    private func ensureFounderEntitlementIfPossible(userId: String?) async {
        guard isOnline,
              let userId,
              !userId.isEmpty,
              Auth.auth().currentUser?.uid == userId,
              !isAnonymousUser,
              !founderEntitlementAttemptedUserIds.contains(userId)
        else { return }

        founderEntitlementAttemptedUserIds.insert(userId)
        let outcome = await FounderEntitlementService.shared.ensureIfPossible(isAnonymous: false)
        guard outcome == .granted || outcome == .alreadyGranted else { return }

        try? await refreshCurrentUserFromFirestore()
    }

    /// SRS L104: the creation date is set once and never changed. The first date always
    /// comes from this phone (the local row's `createdAt`); the profile save does not send
    /// it. This step reads `users/{uid}` once from the server: a record with a date gives
    /// it to the local row; a record without one gets the local date in one small write.
    ///
    /// Started in its own Task and never awaited, so no screen and no save waits for it.
    /// Its only start is `saveUserDataToFirestore`, after a profile write has landed (never
    /// at a load: a row built from a record without a date holds "now"). One run per uid at
    /// a time; none once the uid is confirmed; none while that uid's profile write would be
    /// held. The Task stops waiting after 10 seconds; a write already sent by then can still
    /// land. A snapshot with this phone's pending writes gives its date but never confirms.
    private func startCreationDateStep(userId: String) {
        guard !creationDateConfirmedUserIds.contains(userId),
              !creationDateStepRunningUserIds.contains(userId),
              auth.currentUser?.uid == userId,
              !isCreationDateWriteHeld(userId: userId)
        else { return }
        creationDateStepRunningUserIds.insert(userId)
        let started = Date()
        Task { [self] in
            let outcome = (try? await SyncCoordinator.withRemoteTimeout(nanoseconds: 10_000_000_000) { [self] in
                await self.readAndSetCreationDate(userId: userId)
            }) ?? "timeout"
            creationDateStepRunningUserIds.remove(userId)
            DeviceTransferDiagnostics.log(
                "L104 creation date step uid=\(userId.prefix(8)) outcome=\(outcome) ms=\(Int(Date().timeIntervalSince(started) * 1000))"
            )
        }
    }

    /// The same holds as the profile write (detached uid, a child without consent and
    /// nobody deciding, an outstanding under-13 declaration). The step starts only after a
    /// profile write that passed these holds; this second check (in the starter and again
    /// just before the date write) covers a hold that begins in between.
    private func isCreationDateWriteHeld(userId: String) -> Bool {
        let store = AgeGateStore.shared
        return store.isIdentityDetached(userId)
            || UnconsentedChildCloudWritePolicy.isWriteHeld(
                isUnconsentedChild: ChildRestrictedModeService.shared.isRestrictedUnconsentedChild,
                isFamilyApprovalPending: ChildRestrictedModeService.shared.isFamilyApprovalPending,
                isSeekingConsentNow: store.isSeekingConsent(userId: userId)
            )
            || AgeGateProfileWritePolicy.isProfileWriteHeld(
                userUid: userId,
                pendingDeclarationUserIds: store.pendingDeclarationUserIds
            )
    }

    /// The body of `startCreationDateStep`, run inside its time bound. Returns the outcome
    /// for the DEBUG trace (no uid, no error text).
    private func readAndSetCreationDate(userId: String) async -> String {
        let docRef = db.collection("users").document(userId)
        let snapshot: DocumentSnapshot
        do {
            snapshot = try await docRef.getDocument(source: .server)
        } catch {
            return "leave (read failed code=\((error as NSError).code))"
        }
        guard !Task.isCancelled else { return "leave (cancelled)" }
        let data = snapshot.data()
        let step = AuthProfileSyncPolicy.creationDateStep(
            recordExists: snapshot.exists,
            fieldPresent: data?["createdAt"] != nil,
            serverDate: (data?["createdAt"] as? Timestamp)?.dateValue()
        )
        switch step {
        case .adopt(let serverDate):
            if let row = localUserRow(firebaseUID: userId) {
                let before = row.createdAt
                AuthProfileSyncPolicy.adoptServerCreationDate(serverDate, to: row)
                if row.createdAt != before {
                    try? modelContext?.save()
                }
            }
            // Confirmed only from the server's own data, not from this phone's pending write.
            guard !snapshot.metadata.hasPendingWrites else { return "adopt (pending, not confirmed)" }
            creationDateConfirmedUserIds.insert(userId)
            return "adopt"
        case .stamp:
            // updateData on purpose: unlike setData(merge:) it cannot re-create a record
            // the server deleted.
            guard let row = localUserRow(firebaseUID: userId),
                  auth.currentUser?.uid == userId,
                  !isCreationDateWriteHeld(userId: userId)
            else { return "leave (no row, other uid or held)" }
            do {
                try await docRef.updateData(["createdAt": Timestamp(date: row.createdAt)])
                creationDateConfirmedUserIds.insert(userId)
                return "stamp ok"
            } catch {
                return "stamp failed code=\((error as NSError).code)"
            }
        case .leave:
            // A `createdAt` that is not a date: the rules refuse any change, so it is not
            // read again this run. A missing record is not confirmed.
            guard snapshot.exists else { return "leave (no record)" }
            guard !snapshot.metadata.hasPendingWrites else { return "leave (not a date, pending)" }
            creationDateConfirmedUserIds.insert(userId)
            return "leave (not a date)"
        }
    }

    /// The local row that still belongs to this uid (`firebaseUID`, not `id`: a detach keeps
    /// the retired uid on `id`).
    private func localUserRow(firebaseUID uid: String) -> AppUser? {
        try? modelContext?.fetch(
            FetchDescriptor<AppUser>(predicate: #Predicate<AppUser> { $0.firebaseUID == uid })
        ).first
    }

    private func ensureUserProgressionDocumentIfPossible(userId: String?) async {
        guard isOnline,
              let userId,
              !userId.isEmpty,
              Auth.auth().currentUser?.uid == userId,
              !progressionBootstrapAttemptedUserIds.contains(userId)
        else { return }

        do {
            let fn = Functions.functions().httpsCallable("ensureUserProgressionDocument")
            _ = try await fn.call(([:] as [String: Any]).addingClientMetadata())
            progressionBootstrapAttemptedUserIds.insert(userId)
        } catch {
            #if DEBUG
            print("⚠️ Failed to ensure user_progression document: \(error)")
            #endif
        }
    }
    
    /// Refresh current user data from Firestore (useful after Cloud Function updates)
    func refreshCurrentUserFromFirestore() async throws {
        guard let firebaseUID = currentUser?.firebaseUID ?? Auth.auth().currentUser?.uid else {
            throw NSError(domain: "FirebaseAuthService", code: 401, userInfo: [NSLocalizedDescriptionKey: "No authenticated user"])
        }
        
        guard let modelContext = modelContext else {
            throw NSError(domain: "FirebaseAuthService", code: -1, userInfo: [NSLocalizedDescriptionKey: "Model context not set"])
        }
        
        // Load latest data from Firestore
        guard let loaded = try await loadUserDataFromFirestore(userId: firebaseUID) else {
            return
        }
        let firestoreUser = loaded.user
        if loaded.serverCreatedAt != nil, loaded.isFromServer {
            creationDateConfirmedUserIds.insert(firebaseUID)
        }

        // Find existing user in SwiftData
        let descriptor = FetchDescriptor<AppUser>(
            predicate: #Predicate<AppUser> { $0.firebaseUID == firebaseUID || $0.id == firebaseUID }
        )
        
        if let existingUser = try? modelContext.fetch(descriptor).first {
            // Merge all fields from Firestore (names are never stored — F-6 rework)
            // SRS L104: the server's creation date, when the record has one.
            AuthProfileSyncPolicy.adoptServerCreationDate(loaded.serverCreatedAt, to: existingUser)
            existingUser.userName = firestoreUser.userName
            existingUser.email = firestoreUser.email
            existingUser.phoneNumber = nil // N3: never kept (scrubs a pre-removal local value)
            existingUser.linkedPlatforms = firestoreUser.linkedPlatforms
            // SRS L121, point 2 B: read before anything below changes the row.
            let keepsHeld = UnconsentedChildCloudWritePolicy.keepsHeldLocalValuesNow(
                of: existingUser, userId: firebaseUID
            )
            existingUser.avatarId = firestoreUser.avatarId
            if !keepsHeld {
                existingUser.equippedLicenseCosmeticId = firestoreUser.equippedLicenseCosmeticId
                existingUser.equippedBadgeId = firestoreUser.equippedBadgeId
                existingUser.equippedRingId = firestoreUser.equippedRingId
                existingUser.equippedAvatarVariantId = firestoreUser.equippedAvatarVariantId
            }
            existingUser.wasEverInFamily = firestoreUser.wasEverInFamily
            // Friends & Family fields
            existingUser.activeFamilyId = firestoreUser.activeFamilyId
            existingUser.friendCount = firestoreUser.friendCount
            existingUser.isRetiredGeneral = firestoreUser.isRetiredGeneral
            existingUser.lastSyncedToFirebase = .now
            if !keepsHeld {
                existingUser.needsSync = false
            }
            
            try? modelContext.save()
            
            // Update published property
            currentUser = existingUser
            NotificationCenter.default.post(
                name: .userProfilesMerged,
                object: nil,
                userInfo: ["userIds": [firebaseUID]]
            )
        } else {
            // User doesn't exist locally, insert it
            modelContext.insert(firestoreUser)
            try? modelContext.save()
            currentUser = firestoreUser
            NotificationCenter.default.post(
                name: .userProfilesMerged,
                object: nil,
                userInfo: ["userIds": [firebaseUID]]
            )
        }
    }
    
    /// Internal (not private) so `ActiveFamilyIdServerOnlyTests` can assert the outgoing keys.
    func firestoreDataFromAppUser(_ user: AppUser) -> [String: Any] {
        var data: [String: Any] = [
            "userName": user.userName,
            "userNameLower": ContactSearchNormalization.userNameLower(user.userName),
            // No "createdAt" here (SRS L104): it is set once, by `startCreationDateStep`.
            "lastUpdated": Timestamp(date: user.lastUpdated),
            "isUsernameManuallyChanged": user.isUsernameManuallyChanged,
            "privacy": UserPrivacyFirestore.encode(
                isEmailPublic: user.isEmailPublic,
                isPhonePublic: user.isPhonePublic
            )
        ]
        
        // Real names are never collected (owner decision, F-6 rework); purge any
        // existing dev-doc values on sync (same migration pattern as email/phone).
        data["firstName"] = FieldValue.delete()
        data["lastName"] = FieldValue.delete()
        // Email lives on private/contact only (not peer-readable public profile). A phone
        // number is never stored (N3); the delete strips one an old dev document still carries.
        data["email"] = FieldValue.delete()
        data["phoneNumber"] = FieldValue.delete()
        // No profile-image feature exists (F-37 / FR-81(d)); strip any dev-doc value.
        data["userImageURL"] = FieldValue.delete()
        if let avatarId = user.avatarId {
            data["avatarId"] = avatarId
        }
        // "No badge", "no ring" and "original" are picks too: they take the old one off the record.
        data["equippedBadgeId"] = user.equippedBadgeId.map { $0 as Any } ?? FieldValue.delete()
        data["equippedRingId"] = user.equippedRingId.map { $0 as Any } ?? FieldValue.delete()
        data["equippedAvatarVariantId"] = user.equippedAvatarVariantId.map { $0 as Any } ?? FieldValue.delete()
        if let equippedLicenseCosmeticId = user.equippedLicenseCosmeticId {
            data["equippedLicenseCosmeticId"] = equippedLicenseCosmeticId
        }
        // wasEverInFamily is server-owned (set on family join/leave); never overwrite from client.
        data["deviceIdentifier"] = FieldValue.delete()
        // Soft-retire legacy avatar identity (catalog avatarId is source of truth).
        data["avatarColor"] = FieldValue.delete()
        data["avatarType"] = FieldValue.delete()
        // Align with search/functions: privacy.* only (drop top-level legacy keys).
        data["isEmailPublic"] = FieldValue.delete()
        data["isPhonePublic"] = FieldValue.delete()
        if let lastDateLoggedIn = user.lastDateLoggedIn {
            data["lastDateLoggedIn"] = Timestamp(date: lastDateLoggedIn)
        }
        data["lastLoginLocation"] = FieldValue.delete()
        // Push routing lives at users/{uid}/private/fcm; strip any legacy peer-readable copy.
        data["fcmToken"] = FieldValue.delete()
        data["fcmTokenUpdatedAt"] = FieldValue.delete()

        // Friends & Family fields. `activeFamilyId` is server-only (SRS v3 item 40): it is the
        // FR-28 consent proxy, written by the server's membership grant/leave updates and
        // refused by the rules from any client. The local copy is display state, hydrated.
        data["friendCount"] = user.friendCount
        data["isRetiredGeneral"] = user.isRetiredGeneral
        // Credentialed, not merely non-anonymous: a transferred child must never write
        // `isRegistered: true` onto their own document (item 11 of SRS 3.1.1).
        data["isRegistered"] = Auth.auth().currentUser.map(Self.isCredentialedSession) ?? false
        
        // SRS L123: the list of sign-in services is owner-only. It is never written to this
        // peer-readable document (the whole list goes to private/contact, see
        // `savePrivateContact`); the delete removes a copy an earlier build wrote.
        data["linkedPlatforms"] = FieldValue.delete()

        return data
    }
    
    private func appUserFromFirestoreData(_ data: [String: Any], id: String) -> AppUser {
        let userName = (data["userName"] as? String) ?? (data["username"] as? String) ?? "User"
        // firstName/lastName are never read: real names are not collected (F-6 rework).
        let email = data["email"] as? String
        // N3: `phoneNumber` is never read (an old dev document may still carry one).
        let avatarId = data["avatarId"] as? String
        let equippedBadgeId = data["equippedBadgeId"] as? String
        let equippedRingId = data["equippedRingId"] as? String
        let equippedAvatarVariantId = data["equippedAvatarVariantId"] as? String
        let equippedLicenseCosmeticId = data["equippedLicenseCosmeticId"] as? String
        let wasEverInFamily = data["wasEverInFamily"] as? Bool ?? false
        let deviceIdentifier = data["deviceIdentifier"] as? String
        let isUsernameManuallyChanged = data["isUsernameManuallyChanged"] as? Bool ?? false
        let privacyFlags = UserPrivacyFirestore.decode(from: data)
        let isEmailPublic = privacyFlags.isEmailPublic
        let isPhonePublic = privacyFlags.isPhonePublic
        
        let createdAt: Date
        if let timestamp = data["createdAt"] as? Timestamp {
            createdAt = timestamp.dateValue()
        } else {
            createdAt = .now
        }
        
        let lastUpdated: Date
        if let timestamp = data["lastUpdated"] as? Timestamp {
            lastUpdated = timestamp.dateValue()
        } else {
            lastUpdated = .now
        }
        
        let lastDateLoggedIn: Date?
        if let timestamp = data["lastDateLoggedIn"] as? Timestamp {
            lastDateLoggedIn = timestamp.dateValue()
        } else {
            lastDateLoggedIn = nil
        }
        
        // Legacy top-level `lastLoginLocation` is never parsed — login coordinates are no
        // longer collected, and the profile write scrubs the field (FieldValue.delete()).

        // Legacy avatarType/avatarColor Ignored — catalog avatarId is source of truth (V22+).
        
        var linkedPlatforms: [LinkedPlatform] = []
        if let platformsArray = data["linkedPlatforms"] as? [[String: Any]] {
            for platformData in platformsArray {
                guard let platformString = platformData["platform"] as? String,
                      let platformType = LinkedPlatform.PlatformType(rawValue: platformString),
                      let platformUserId = platformData["platformUserId"] as? String else {
                    continue
                }
                
                let linkedAt: Date
                if let timestamp = platformData["linkedAt"] as? Timestamp {
                    linkedAt = timestamp.dateValue()
                } else {
                    linkedAt = .now
                }
                
                // Legacy pre-FR-43 docs may still carry contact subfields here; reading them
                // keeps the data until the next profile sync moves it to private/contact.
                // N3: except a phone number, which is never read.
                let platformEmail = platformData["email"] as? String
                let platformDisplayName = platformData["displayName"] as? String

                linkedPlatforms.append(LinkedPlatform(
                    platform: platformType,
                    platformUserId: platformUserId,
                    linkedAt: linkedAt,
                    email: platformEmail,
                    displayName: platformDisplayName
                ))
            }
        }
        
        // Friends & Family fields
        let activeFamilyId = data["activeFamilyId"] as? String
        let friendCount = data["friendCount"] as? Int ?? 0
        let isRetiredGeneral = data["isRetiredGeneral"] as? Bool ?? false
        
        return AppUser(
            id: id,
            userName: userName,
            email: email,
            createdAt: createdAt,
            lastUpdated: lastUpdated,
            deviceIdentifier: deviceIdentifier,
            isUsernameManuallyChanged: isUsernameManuallyChanged,
            isEmailPublic: isEmailPublic,
            isPhonePublic: isPhonePublic,
            avatarId: avatarId,
            equippedBadgeId: equippedBadgeId,
            equippedLicenseCosmeticId: equippedLicenseCosmeticId,
            equippedRingId: equippedRingId,
            equippedAvatarVariantId: equippedAvatarVariantId,
            wasEverInFamily: wasEverInFamily,
            isRetiredGeneral: isRetiredGeneral,
            activeFamilyId: activeFamilyId,
            friendCount: friendCount,
            linkedPlatforms: linkedPlatforms,
            firebaseUID: id,
            lastSyncedToFirebase: .now,
            needsSync: false,
            lastDateLoggedIn: lastDateLoggedIn
        )
    }
    
    // MARK: - Apple Nonce Helpers
    
    /// N1 (owner 2026-11-18, "drop it if we can"): Sign in with Apple never asks for the user's
    /// name — the app's own username is the only name an account has (F-6 rework), so Apple's
    /// name-sharing choice is not shown. Email stays: it is the account email the profile shows
    /// and the opt-in email-discovery index keys on (`private/contact`).
    static let appleSignInScopes: [ASAuthorization.Scope] = [.email]

    private static func sha256(_ input: String) -> String {
        guard let inputData = input.data(using: .utf8) else { return "" }
        let hashed = SHA256.hash(data: inputData)
        return hashed.compactMap { String(format: "%02x", $0) }.joined()
    }
    
    private static func randomNonceString(length: Int = 32) -> String {
        precondition(length > 0)
        let charset: [Character] = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var result = ""
        var remainingLength = length
        
        while remainingLength > 0 {
            var randoms = [UInt8](repeating: 0, count: 16)
            let errorCode = SecRandomCopyBytes(kSecRandomDefault, randoms.count, &randoms)
            if errorCode != errSecSuccess {
                fatalError("Unable to generate nonce. SecRandomCopyBytes failed with OSStatus \(errorCode)")
            }
            
            randoms.forEach { random in
                if remainingLength == 0 { return }
                if random < charset.count {
                    result.append(charset[Int(random)])
                    remainingLength -= 1
                }
            }
        }
        
        return result
    }
}

// MARK: - Apple Sign In Helpers

private class AppleSignInDelegate: NSObject, ASAuthorizationControllerDelegate {
    private var continuation: CheckedContinuation<ASAuthorization, Error>?
    private(set) var hasResumed = false
    private let lock = NSLock()
    
    init(continuation: CheckedContinuation<ASAuthorization, Error>) {
        self.continuation = continuation
    }
    
    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        lock.lock()
        defer { lock.unlock() }
        
        guard !hasResumed, let continuation = continuation else { 
            print("⚠️ Apple Sign-In delegate: Already resumed or no continuation")
            return 
        }
        hasResumed = true
        self.continuation = nil
        continuation.resume(returning: authorization)
    }
    
    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        lock.lock()
        defer { lock.unlock() }
        
        guard !hasResumed, let continuation = continuation else { 
            print("⚠️ Apple Sign-In delegate: Already resumed or no continuation")
            return 
        }
        hasResumed = true
        self.continuation = nil
        print("🔗 Apple Sign-In error: \(error.localizedDescription)")
        continuation.resume(throwing: error)
    }
    
    deinit {
        // Safety: If delegate is deallocated without resuming, resume with error
        lock.lock()
        defer { lock.unlock() }
        
        if !hasResumed, let continuation = continuation {
            print("⚠️ Apple Sign-In delegate deallocated without resuming, resuming with cancellation error")
            hasResumed = true
            continuation.resume(throwing: NSError(domain: "AppleSignIn", code: -1, userInfo: [NSLocalizedDescriptionKey: "Sign-in was cancelled"]))
        }
    }
}

private class AppleSignInPresentationContextProvider: NSObject, ASAuthorizationControllerPresentationContextProviding {
    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let window = windowScene.windows.first else {
            fatalError("No window available for Apple Sign In")
        }
        return window
    }
}

// MARK: - AuthUIDelegate View Controller

private class AuthUIDelegateViewController: UIViewController, AuthUIDelegate {
    // AuthUIDelegate protocol - UIViewController already provides the necessary presentation context
    // This view controller is used specifically for OAuth flows that require AuthUIDelegate
}

// MARK: - Auth Errors

enum AuthError: LocalizedError {
    case notImplemented
    case noUser
    case invalidCredentials
    case networkError
    case usernameTaken
    /// The server refused the name check: too many checks this hour. The name is not taken.
    case usernameCheckRateLimited
    case invalidUsername
    case usernameValidationFailure(UsernameValidation.Failure)
    case noModelContext
    case emailAlreadyInUse
    case offline
    case cannotUnlinkLastProvider
    case reauthAccountMismatch
    /// F-18 (FR-60(b)): the redemption uid was minted but `declareChildRegistration` did not
    /// land, so redemption must not proceed. Retryable — the uid stays bound and held.
    case childDeclarationPending
    /// SRS L71 (item 15): `createAccount` refused to link an e-mail and password onto an
    /// anonymous account the server marks as a child (`ChildAccountCredentialLinkPolicy`).
    case childAccountCannotTakeCredentials

    var errorDescription: String? {
        switch self {
        case .notImplemented:
            return "This feature is not yet available.".localized
        case .noUser:
            return "No user is currently signed in.".localized
        case .invalidCredentials:
            return "Invalid email or password.".localized
        case .networkError:
            return "Unknown Network Error. Please try again later.".localized
        case .usernameTaken:
            return "This username is already taken. Please choose another.".localized
        case .usernameCheckRateLimited:
            return "callable.error.rate_limited".localized
        case .invalidUsername:
            return "Username cannot be empty.".localized
        case .usernameValidationFailure(.profanity):
            return "This username contains inappropriate language. Please choose another.".localized
        case .usernameValidationFailure(.empty):
            return "Username cannot be empty.".localized
        case .usernameValidationFailure(.tooShort):
            return "Usernames need at least 3 characters.".localized
        case .usernameValidationFailure(.tooLong):
            return "Usernames can have at most 24 characters.".localized
        case .usernameValidationFailure(.invalidCharacters):
            return "Usernames can use letters, numbers, and _ . - only — no spaces.".localized
        case .usernameValidationFailure(.looksLikePhoneNumber):
            return "Usernames can't be all digits or look like a phone number.".localized
        case .noModelContext:
            return "Model context is not available.".localized
        case .emailAlreadyInUse:
            return "This email is already in use. Please sign in or use a different email.".localized
        case .offline:
            return "You are currently offline. Please check your connection.".localized
        case .cannotUnlinkLastProvider:
            return "You cannot unlink your last sign-in method. Please link another account first.".localized
            return "You are offline. Please connect to the internet to perform this action."
        case .reauthAccountMismatch:
            return "Please verify with the same account you are signed in with.".localized
        case .childDeclarationPending:
            return "child_gate.join.setup_incomplete".localized
        case .childAccountCannotTakeCredentials:
            return "auth.create_account.child_account_refused".localized
        }
    }
}
