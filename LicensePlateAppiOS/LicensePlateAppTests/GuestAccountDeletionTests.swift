//
//  GuestAccountDeletionTests.swift
//  LicensePlateAppTests
//
//  Guest account deletion (owner 2026-12-05): the route matrix, the server-error mapping,
//  the ViewModel's guest paths with injected closures (no network, no real clean-up), and
//  the new texts in en / es / fr. The registered `deleteAccount` path is never started here.
//

import Foundation
import FirebaseFunctions
import Testing
@testable import LicensePlateApp

@MainActor
struct GuestAccountDeletionTests {

    private typealias State = AuthenticationStatusState

    // MARK: - Route matrix

    @Test func routeForEveryStateWithAndWithoutALiveAnonymousSession() {
        for live in [true, false] {
            for state in State.allCases {
                let expected: AccountDeletionRoute
                switch state {
                case .registeredAdult: expected = .registered
                case .anonymousAdult, .unresolvedRestoredSession: expected = live ? .serverGuest : .unavailable
                case .localAdultGuest: expected = .localGuest
                case .signedOutRegisteredAdult, .detachedAdultSession,
                     .localUnconsentedChild, .transientDeclaredChild, .consentedChild, .postRevocationChild:
                    expected = .notAllowed
                }
                let route = AccountDeletionRoutePolicy.route(for: state, hasLiveAnonymousAuthSession: live)
                #expect(route == expected, "\(state) live=\(live)")
            }
        }
    }

    @Test func noChildStateEverGetsAGuestRoute() {
        let children: [State] = [.localUnconsentedChild, .transientDeclaredChild, .consentedChild, .postRevocationChild]
        for child in children {
            for live in [true, false] {
                #expect(AccountDeletionRoutePolicy.route(for: child, hasLiveAnonymousAuthSession: live) == .notAllowed)
            }
        }
    }

    // MARK: - Server error mapping

    private func functionsError(_ code: FunctionsErrorCode, reason: String? = nil) -> NSError {
        var info: [String: Any] = [NSLocalizedDescriptionKey: "raw server message"]
        if let reason { info[FunctionsErrorDetailsKey] = ["reason": reason] }
        return NSError(domain: FunctionsErrorDomain, code: code.rawValue, userInfo: info)
    }

    @Test func classifyMapsEveryServerAnswer() {
        let cases: [(NSError, GuestAccountDeletionError)] = [
            (functionsError(.unavailable), .offline),
            (functionsError(.failedPrecondition, reason: "guest_deletion_confirmation_required"), .confirmationRequired),
            (functionsError(.failedPrecondition, reason: "guest_deletion_registered_account"), .registeredAccount),
            (functionsError(.failedPrecondition), .notAllowed),
            (functionsError(.failedPrecondition, reason: "recent-login-required"), .serverError),
            (functionsError(.notFound), .serverError),
            (functionsError(.internal), .serverError),
            (functionsError(.unauthenticated), .serverError),
            (functionsError(.permissionDenied), .serverError),
            (NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet), .offline),
            (NSError(domain: NSURLErrorDomain, code: NSURLErrorDataNotAllowed), .offline),
            (NSError(domain: "x", code: 1, userInfo: [
                NSUnderlyingErrorKey: NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet),
            ]), .offline),
            (NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut), .serverError),
            (NSError(domain: "other", code: 9), .serverError),
        ]
        for (error, expected) in cases {
            #expect(GuestAccountDeletionPolicy.classify(error) == expected, "\(error.domain) \(error.code)")
        }
        #expect(GuestAccountDeletionPolicy.classify(GuestAccountDeletionError.registeredAccount) == .registeredAccount)
    }

    @Test func everyErrorHasItsOwnSentenceAndAFixedAnalyticsName() {
        let all = GuestAccountDeletionError.allCases
        #expect(Set(all.map(\.messageKey)).count == all.count)
        #expect(Set(all.map(\.analyticsName)).count == all.count)
        #expect(GuestAccountDeletionError.serverError.messageKey == CallableServerErrorText.genericServerErrorKey)
        #expect(GuestAccountDeletionError.offline.messageKey
            == "You are currently offline. Please check your connection and try again.")
        for error in all {
            #expect(error.errorDescription?.contains("raw server message") == false)
        }
    }

    // MARK: - ViewModel paths

    @MainActor
    private final class Calls {
        var server = 0
        var finalize = 0
        var liveReadout = 0
        /// What the live-session readout answers; a test may change it after the screen opened.
        var live = true
    }

    private struct Boom: Error {}

    private func makeViewModel(
        status: State,
        live: Bool = true,
        serverError: Error? = nil,
        finalizeError: Error? = nil
    ) -> (AccountDeletionViewModel, AnalyticsLoggingSpy, Calls) {
        let spy = AnalyticsLoggingSpy()
        let calls = Calls()
        calls.live = live
        let vm = AccountDeletionViewModel(
            authService: FirebaseAuthService(),
            analytics: spy,
            accountStatus: status,
            hasLiveAnonymousAuthSession: { calls.liveReadout += 1; return calls.live },
            guestServerDeletion: {
                calls.server += 1
                if let serverError { throw serverError }
            },
            localFinalize: {
                calls.finalize += 1
                if let finalizeError { throw finalizeError }
            }
        )
        return (vm, spy, calls)
    }

    private func names(_ spy: AnalyticsLoggingSpy) -> [String] {
        spy.loggedEvents.map(\.name)
    }

    private func confirmAndWait(_ vm: AccountDeletionViewModel) async {
        vm.deleteAccountConfirmed()
        await vm.guestDeletionTask?.value
    }

    @Test func serverGuestSuccessCallsTheServerThenCleansUpLocally() async {
        let (vm, spy, calls) = makeViewModel(status: .anonymousAdult)
        #expect(vm.route == .serverGuest)
        await confirmAndWait(vm)
        #expect(calls.server == 1)
        #expect(calls.finalize == 1)
        #expect(vm.phase == .completed)
        #expect(vm.errorMessage == nil)
        #expect(names(spy) == ["guest_account_deletion_requested", "guest_account_deletion_completed"])
        #expect(spy.loggedEvents.last?.parameters?["local_only"] as? Bool == false)
    }

    @Test func unresolvedRestoredSessionWithALiveSessionIsAServerGuest() {
        let (vm, _, _) = makeViewModel(status: .unresolvedRestoredSession)
        #expect(vm.route == .serverGuest)
    }

    @Test func offlineKeepsLocalDataAndShowsTheOfflineSentence() async {
        let (vm, spy, calls) = makeViewModel(
            status: .anonymousAdult,
            serverError: NSError(domain: FunctionsErrorDomain, code: FunctionsErrorCode.unavailable.rawValue)
        )
        await confirmAndWait(vm)
        #expect(calls.server == 1)
        #expect(calls.finalize == 0)
        #expect(vm.phase == .idle)
        #expect(vm.errorMessage == GuestAccountDeletionError.offline.localizedDescription)
        #expect(spy.loggedEvents.last?.name == "guest_account_deletion_failed")
        #expect(spy.loggedEvents.last?.parameters?["error"] as? String == "offline")
    }

    @Test func registeredRefusalShowsK4() async {
        let error = functionsError(.failedPrecondition, reason: "guest_deletion_registered_account")
        let (vm, spy, calls) = makeViewModel(status: .anonymousAdult, serverError: error)
        await confirmAndWait(vm)
        #expect(calls.finalize == 0)
        #expect(vm.phase == .idle)
        #expect(vm.errorMessage == GuestAccountDeletionError.registeredAccount.localizedDescription)
        #expect(spy.loggedEvents.last?.parameters?["error"] as? String == "registered_account")
    }

    @Test func confirmationRefusalShowsK6() async {
        let error = functionsError(.failedPrecondition, reason: "guest_deletion_confirmation_required")
        let (vm, _, calls) = makeViewModel(status: .anonymousAdult, serverError: error)
        await confirmAndWait(vm)
        #expect(calls.finalize == 0)
        #expect(vm.errorMessage == GuestAccountDeletionError.confirmationRequired.localizedDescription)
    }

    @Test func theSharedRefusalShowsK5() async {
        let (vm, spy, calls) = makeViewModel(status: .anonymousAdult, serverError: functionsError(.failedPrecondition))
        await confirmAndWait(vm)
        #expect(calls.finalize == 0)
        #expect(vm.phase == .idle)
        #expect(vm.errorMessage == GuestAccountDeletionError.notAllowed.localizedDescription)
        #expect(spy.loggedEvents.last?.parameters?["error"] as? String == "not_allowed")
    }

    @Test func anUnknownErrorShowsTheGenericSentenceNeverTheServerMessage() async {
        let (vm, spy, calls) = makeViewModel(status: .anonymousAdult, serverError: functionsError(.notFound))
        await confirmAndWait(vm)
        #expect(calls.finalize == 0)
        #expect(vm.errorMessage == GuestAccountDeletionError.serverError.localizedDescription)
        #expect(vm.errorMessage?.contains("raw server message") == false)
        #expect(spy.loggedEvents.last?.parameters?["error"] as? String == "server_error")
    }

    @Test func localGuestWipesThisPhoneOnlyWithNoServerCall() async {
        let (vm, spy, calls) = makeViewModel(status: .localAdultGuest, live: false)
        #expect(vm.route == .localGuest)
        #expect(calls.liveReadout == 0)
        await confirmAndWait(vm)
        #expect(calls.server == 0)
        #expect(calls.finalize == 1)
        #expect(vm.phase == .completed)
        #expect(spy.loggedEvents.last?.name == "guest_account_deletion_completed")
        #expect(spy.loggedEvents.last?.parameters?["local_only"] as? Bool == true)
    }

    @Test func theLocalRouteIsBusyAtOnce() async {
        let (vm, _, _) = makeViewModel(status: .localAdultGuest, live: false)
        vm.deleteAccountConfirmed()
        #expect(vm.phase == .deleting)
        #expect(vm.isBusy)
        await vm.guestDeletionTask?.value
        #expect(vm.phase == .completed)
    }

    @Test func notAllowedCallsNothingAndShowsK5() async {
        for status in [State.consentedChild, .localUnconsentedChild, .transientDeclaredChild,
                       .postRevocationChild, .signedOutRegisteredAdult, .detachedAdultSession] {
            let (vm, spy, calls) = makeViewModel(status: status)
            #expect(vm.route == .notAllowed)
            await confirmAndWait(vm)
            #expect(calls.server == 0, "\(status)")
            #expect(calls.finalize == 0, "\(status)")
            #expect(calls.liveReadout == 0, "\(status)")
            #expect(vm.phase == .idle)
            #expect(vm.errorMessage == GuestAccountDeletionError.notAllowed.localizedDescription)
            #expect(spy.loggedEvents.last?.parameters?["error"] as? String == "not_allowed")
        }
    }

    @Test func unavailableCallsNothingAndShowsK7() async {
        let (vm, spy, calls) = makeViewModel(status: .anonymousAdult, live: false)
        #expect(vm.route == .unavailable)
        await confirmAndWait(vm)
        #expect(calls.server == 0)
        #expect(calls.finalize == 0)
        #expect(vm.phase == .idle)
        #expect(vm.errorMessage == GuestAccountDeletionError.unavailable.localizedDescription)
        #expect(spy.loggedEvents.last?.parameters?["error"] as? String == "unavailable")
    }

    @Test func aFailedLocalCleanUpStillFinishes() async {
        let (vm, spy, calls) = makeViewModel(status: .anonymousAdult, finalizeError: Boom())
        await confirmAndWait(vm)
        #expect(calls.server == 1)
        #expect(calls.finalize == 1)
        #expect(vm.phase == .completed)
        #expect(names(spy) == [
            "guest_account_deletion_requested",
            "guest_account_deletion_failed",
            "guest_account_deletion_completed",
        ])
        #expect(spy.loggedEvents[1].parameters?["error"] as? String == "local_finalize_failed")
    }

    /// Local Account: the clean-up IS the deletion, so a throw must not say "deleted".
    @Test func aFailedLocalCleanUpOnTheLocalRouteIsAFailure() async {
        let (vm, spy, calls) = makeViewModel(status: .localAdultGuest, live: false, finalizeError: Boom())
        #expect(vm.route == .localGuest)
        await confirmAndWait(vm)
        #expect(calls.server == 0)
        #expect(calls.finalize == 1)
        #expect(vm.phase == .idle)
        #expect(vm.errorMessage == GuestAccountDeletionError.localCleanUpFailed.localizedDescription)
        #expect(names(spy) == [
            "guest_account_deletion_requested",
            "guest_account_deletion_failed",
        ])
        #expect(spy.loggedEvents[1].parameters?["error"] as? String == "local_finalize_failed")
    }

    @Test func aSecondTapWhileDeletingDoesNothing() async {
        let (vm, spy, calls) = makeViewModel(status: .anonymousAdult)
        vm.deleteAccountConfirmed()
        vm.deleteAccountConfirmed()
        await vm.guestDeletionTask?.value
        vm.deleteAccountConfirmed()   // completed: also ignored
        #expect(calls.server == 1)
        #expect(calls.finalize == 1)
        #expect(names(spy).filter { $0 == "guest_account_deletion_requested" }.count == 1)
    }

    // MARK: - The live session is read again at confirmation

    @Test func routeAtConfirmationForEveryRoute() {
        typealias Policy = AccountDeletionRoutePolicy
        for live in [true, false] {
            for route in AccountDeletionRoute.allCases {
                let expected: AccountDeletionRoute
                switch route {
                case .registered: expected = .registered
                case .notAllowed: expected = .notAllowed
                case .serverGuest, .unavailable: expected = live ? .serverGuest : .unavailable
                case .localGuest: expected = live ? .serverGuest : .localGuest
                }
                #expect(Policy.routeAtConfirmation(openedAs: route, hasLiveAnonymousAuthSession: live) == expected,
                        "\(route) live=\(live)")
            }
        }
        #expect(!Policy.readsLiveSessionAtConfirmation(.registered))
        #expect(!Policy.readsLiveSessionAtConfirmation(.notAllowed))
    }

    /// Owner 2026-12-05: a Local Account "should attemt to delete atleast". The phone came
    /// online and got its guest account while the screen was open.
    @Test func aLocalAccountThatGotItsGuestAccountIsDeletedOnTheServerToo() async {
        let (vm, spy, calls) = makeViewModel(status: .localAdultGuest, live: false)
        #expect(vm.route == .localGuest)
        calls.live = true
        await confirmAndWait(vm)
        #expect(calls.server == 1)
        #expect(calls.finalize == 1)
        #expect(vm.phase == .completed)
        #expect(spy.loggedEvents.last?.parameters?["local_only"] as? Bool == false)
    }

    /// The server refusal of that attempt keeps the phone's data: nothing is wiped.
    @Test func aLocalAccountWhoseServerDeletionFailsKeepsItsData() async {
        let (vm, _, calls) = makeViewModel(
            status: .localAdultGuest,
            live: false,
            serverError: NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)
        )
        calls.live = true
        await confirmAndWait(vm)
        #expect(calls.server == 1)
        #expect(calls.finalize == 0)
        #expect(vm.phase == .idle)
        #expect(vm.errorMessage == GuestAccountDeletionError.offline.localizedDescription)
    }

    @Test func aGuestSessionThatCameBackIsUsed() async {
        let (vm, _, calls) = makeViewModel(status: .anonymousAdult, live: false)
        #expect(vm.route == .unavailable)
        calls.live = true
        await confirmAndWait(vm)
        #expect(calls.server == 1)
        #expect(calls.finalize == 1)
        #expect(vm.phase == .completed)
    }

    @Test func aGuestSessionThatEndedWhileTheScreenWasOpenShowsK7() async {
        let (vm, spy, calls) = makeViewModel(status: .anonymousAdult, live: true)
        #expect(vm.route == .serverGuest)
        calls.live = false
        await confirmAndWait(vm)
        #expect(calls.server == 0)
        #expect(calls.finalize == 0)
        #expect(vm.phase == .idle)
        #expect(vm.errorMessage == GuestAccountDeletionError.unavailable.localizedDescription)
        #expect(spy.loggedEvents.last?.parameters?["error"] as? String == "unavailable")
    }

    /// The default arguments keep the registered route. The registered deletion itself is
    /// NOT started here (it would call the real `deleteAccount`).
    @Test func theDefaultRouteIsRegisteredAndNeverTouchesTheGuestClosures() {
        let defaultVM = AccountDeletionViewModel(authService: FirebaseAuthService(), analytics: AnalyticsLoggingSpy())
        #expect(defaultVM.route == .registered)
        #expect(defaultVM.guestDeletionTask == nil)

        let (vm, spy, calls) = makeViewModel(status: .registeredAdult)
        #expect(vm.route == .registered)
        #expect(calls.liveReadout == 0)
        #expect(calls.server == 0)
        #expect(calls.finalize == 0)
        #expect(vm.guestDeletionTask == nil)
        #expect(spy.loggedEvents.isEmpty)
    }

    // MARK: - Texts in three languages

    static let newKeys = [
        "This permanently deletes your account from our servers and this device, right away.",
        "Trips only you played are deleted. Trips you played with others stay on our servers, with your account replaced by an anonymous placeholder. Another player's phone that already saved a finished trip may still show your username on it.",
        "This deletes your account, trips, and discoveries from this device, right away. A Local Account is not stored on our servers, so nothing is deleted there. Some service providers, such as Google, keep data on their own schedules.",
        "This account is no longer a guest account. Close this screen, then open Delete Account on the Profile screen again.",
        "This account can't be deleted on this screen.",
        "Please confirm the deletion, then try again.",
        "This account can't be deleted right now. Please try again later.",
        "Your account couldn't be deleted from this device. Please try again.",
    ]

    static let section11Key = "You can delete your account and associated data from within the app in Settings; a deletion in the app happens right away. A guest account has no email address, so a guest deletes it in the app: Settings, then Profile, then Delete Account. A child under 13 whose account was made with a family share code, and a guest whom an adult marked as under 13, cannot delete the account alone, also while a request is waiting and after leaving a family. While a child is in a family, that family's creator and captains can delete the child's account in the app under Family settings, while the phone is online. After the child has left the family, the adult who gave consent in the app (by approving the child, or by marking a family member as under 13) and then confirmed by email may still be able to delete it there, if that adult is still the creator or a captain of that family. In every case, the child's parent or guardian can ask us by email. You can also email support@roadtriproyale.com from the email address on your account. If you ask by email, we delete the account within 30 days of confirming that the request comes from the account's owner or the child's parent. Deleting the app from your device does not by itself delete data already synced to your account."

    static let oldSection11Key = "You can delete your account and associated data from within the app in Settings, or by emailing support@roadtriproyale.com from the email address on your account. If you ask by email, we delete the account within 30 days of confirming that the request comes from the account's owner or the child's parent. Deleting the app from your device does not by itself delete data already synced to your account."

    @Test func everyNewKeyAndTheSection11KeyAreTranslated() throws {
        for key in Self.newKeys + [Self.section11Key] {
            let english = try ConsentTextBundles.value(for: key, language: "en")
            #expect(english == key, "en \(key)")
            for language in ["es", "fr"] {
                let value = try ConsentTextBundles.value(for: key, language: language)
                #expect(!value.isEmpty && value != english, "\(language) \(key)")
            }
        }
        // The app's error sentences are exactly the new keys.
        let errorKeys = Set(GuestAccountDeletionError.allCases.map(\.messageKey))
        for key in Self.newKeys.suffix(5) {
            #expect(errorKeys.contains(key), "\(key)")
        }
    }

    @Test func theOldSection11KeyIsGoneInEveryLanguage() throws {
        for language in ConsentTextBundles.languages {
            let bundle = try ConsentTextBundles.bundle(language)
            let path = try #require(bundle.path(forResource: "Localizable", ofType: "strings"))
            let table = try #require(NSDictionary(contentsOfFile: path) as? [String: String])
            #expect(table[Self.oldSection11Key] == nil, "\(language)")
            #expect(table[Self.section11Key] != nil, "\(language)")
        }
    }
}
