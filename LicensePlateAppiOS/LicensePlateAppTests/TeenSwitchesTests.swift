//
//  TeenSwitchesTests.swift
//  LicensePlateAppTests
//
//  SRS L125 (owner 2026-12-21): the teen switches outside location (ads, analytics, the
//  come-back reminders, the streak) and the month a teen turns adult on the server
//  (`users/{uid}/private/age`). SRS L125 v2 (owner 2026-12-22): the server decides the
//  group; the phone reads it once per start and takes it, compares it once with this
//  phone's answer at a sign-in, and writes nothing but the passed-month delete. The v1
//  upload rule and "the later month wins" merge were removed with their tests.
//

import Foundation
import UserNotifications
import Testing
import FirebaseFunctions
@testable import LicensePlateApp

private let teen = TeenRulesPolicy.defaultRules
private let newYorkTeen = TeenRulesPolicy.rules(forHomeRegionId: "us-ny")

private func rules(_ change: (inout TeenRules) -> Void) -> TeenRules {
    var value = TeenRulesPolicy.defaultRules
    change(&value)
    return value
}

// MARK: - The four reads (pure)

@MainActor
struct TeenSwitchReadsTests {
    @Test func adsFollowTheSwitch() {
        #expect(TeenSwitchReads.adsAllowed(teen))
        #expect(!TeenSwitchReads.adsAllowed(newYorkTeen))
        #expect(TeenSwitchReads.adsAllowed(nil), "an adult or a child: as today")
    }

    @Test func analyticsFollowTheSwitch() {
        #expect(!TeenSwitchReads.analyticsAllowed(teen))
        #expect(TeenSwitchReads.analyticsAllowed(rules { $0.analyticsAllowed = true }))
        #expect(TeenSwitchReads.analyticsAllowed(nil))
    }

    @Test func theStreakFollowsTheSwitch() {
        #expect(TeenSwitchReads.returnStreakAllowed(teen), "the streak stays for teens today")
        #expect(!TeenSwitchReads.returnStreakAllowed(rules { $0.returnStreakAllowed = false }))
        #expect(TeenSwitchReads.returnStreakAllowed(nil))
    }

    @Test func onlyTheTwoComeBackRemindersFollowTheSwitch() {
        for kind in NotificationEligibilityKind.allCases {
            let isComeBack = kind == .inactiveActiveTripReminder || kind == .returnStreakReminder
            #expect(TeenSwitchReads.notificationAllowed(kind, teen) == !isComeBack, "\(kind)")
            #expect(TeenSwitchReads.notificationAllowed(kind, rules { $0.comeBackRemindersAllowed = true }), "\(kind)")
            #expect(TeenSwitchReads.notificationAllowed(kind, nil), "\(kind)")
        }
    }
}

// MARK: - The reads where they are used

@MainActor
struct TeenDeferredSDKPlanTests {
    private func plan(_ posture: ChildSessionPosture, _ rules: TeenRules?) -> DeferredSDKStartupPlan {
        DeferredSDKStartupPolicy.plan(
            isAgeGateResolved: true,
            posture: posture,
            isFirebaseConfigured: true,
            hasPurchasesAPIKey: true,
            teenRules: rules
        )
    }

    @Test func aTeenGetsNoAnalyticsAndAdsUnlessNewYork() {
        #expect(!plan(.confirmedNonChild, teen).startsAnalyticsCollection)
        #expect(plan(.confirmedNonChild, teen).startsAds)
        #expect(!plan(.confirmedNonChild, newYorkTeen).startsAds)
        #expect(!plan(.confirmedNonChild, newYorkTeen).startsAnalyticsCollection)
    }

    @Test func aTeenWithTheSwitchesOnIsAnAdult() {
        let open = rules { $0.analyticsAllowed = true }
        #expect(plan(.confirmedNonChild, open) == plan(.confirmedNonChild, nil))
    }

    @Test func anAdultIsAsToday() {
        let adult = plan(.confirmedNonChild, nil)
        #expect(adult.startsAnalyticsCollection)
        #expect(adult.startsAds)
        #expect(adult.startsPurchases)
        #expect(adult.startsMessaging)
    }

    @Test func aChildStaysAChildWhateverTheRules() {
        for teenRules in [nil, teen, rules { $0.analyticsAllowed = true }] {
            let child = plan(.childDirected, teenRules)
            #expect(!child.startsAds)
            #expect(!child.startsAnalyticsCollection)
            #expect(!child.startsPurchases)
        }
    }

    /// Purchases and messaging are not teen switches.
    @Test func purchasesAndMessagingAreUntouched() {
        #expect(plan(.confirmedNonChild, newYorkTeen).startsPurchases)
        #expect(plan(.confirmedNonChild, newYorkTeen).startsMessaging)
    }
}

@MainActor
struct TeenAdEligibilityTests {
    private func shows(_ posture: ChildSessionPosture, _ rules: TeenRules?) -> Bool {
        AdEligibilityService(
            remoteConfig: MockRemoteConfigValues(bools: [.adsEnabledFreeTier: true]),
            effectiveTierProvider: { _ in .signedUp },
            childPostureProvider: { posture },
            teenRulesProvider: { rules }
        ).shouldShowAd(for: .travelLog, user: nil)
    }

    @Test func newYorkTeenSeesNoAd() { #expect(!shows(.confirmedNonChild, newYorkTeen)) }
    @Test func otherTeenSeesAnAdAsAnAdult() { #expect(shows(.confirmedNonChild, teen)) }
    @Test func adultSeesAnAd() { #expect(shows(.confirmedNonChild, nil)) }
    @Test func childSeesNoAd() {
        #expect(!shows(.childDirected, nil))
        #expect(!shows(.childDirected, teen))
    }
}

private final class FixedPermission: NotificationPermissionProviding {
    func currentAuthorizationStatus() async -> UNAuthorizationStatus { .authorized }
}

@MainActor
private final class DefaultPrefs: NotificationPrefsReading {
    var prefs: UserRepository.NotificationPrefs = .default
}

@MainActor
struct TeenNotificationEligibilityTests {
    private func eligible(_ kind: NotificationEligibilityKind, _ rules: TeenRules?) async -> Bool {
        await NotificationEligibilityService(
            permissionProvider: FixedPermission(),
            prefsReader: DefaultPrefs(),
            teenRulesProvider: { rules }
        ).eligibility(for: kind).isEligible
    }

    @Test func aTeenGetsNoComeBackReminder() async {
        #expect(await !eligible(.inactiveActiveTripReminder, teen))
        #expect(await !eligible(.returnStreakReminder, teen))
        #expect(await eligible(.tripInvite, teen), "invites are untouched")
    }

    @Test func aTeenWithTheSwitchOnGetsThem() async {
        let open = rules { $0.comeBackRemindersAllowed = true }
        #expect(await eligible(.inactiveActiveTripReminder, open))
        #expect(await eligible(.returnStreakReminder, open))
    }

    @Test func anAdultGetsThem() async {
        #expect(await eligible(.inactiveActiveTripReminder, nil))
        #expect(await eligible(.returnStreakReminder, nil))
    }
}

@MainActor
struct TeenReturnStreakTests {
    private func isEnabled(_ rules: TeenRules?) -> Bool {
        let suite = "TeenReturnStreakTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = ReturnStreakService(
            remoteConfig: MockRemoteConfigValues(bools: [.returnStreakEnabled: true]),
            defaults: defaults,
            teenRulesProvider: { rules }
        )
        return service.isEnabled
    }

    @Test func theStreakFollowsTheTeenSwitch() {
        #expect(isEnabled(teen))
        #expect(!isEnabled(rules { $0.returnStreakAllowed = false }))
        #expect(isEnabled(nil))
    }

    @Test func aRecordedFindIsRefusedWhenTheSwitchIsOff() {
        let suite = "TeenReturnStreakTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = ReturnStreakService(
            remoteConfig: MockRemoteConfigValues(bools: [.returnStreakEnabled: true]),
            defaults: defaults,
            teenRulesProvider: { rules { $0.returnStreakAllowed = false } }
        )
        #expect(service.recordQualifyingFindIfNeeded(userId: "u1") == .disabled)
    }
}

// MARK: - The posture routine carries the rules

@MainActor
final class TeenPostureHarness {
    var identity: (uid: String, isAnonymous: Bool)? = ("u1", false)
    var fresh: Bool? = false
    var teenRules: TeenRules?
    var forgotten: [String?] = []
    /// What the real deferred start set Analytics collection to, in order.
    var releasedTeenAnalytics: [Bool] = []
    var bannerEvents: [Bool] = []
    var syncPasses: [(uid: String?, fresh: Bool?, posture: ChildSessionPosture)] = []
    var reminderRefreshes: [String?] = []
    nonisolated(unsafe) private var observer: NSObjectProtocol?
    private var deferred: DeferredSDKStartupService?

    private func makeDeferredStart() -> DeferredSDKStartupService {
        let service = DeferredSDKStartupService(dependencies: DeferredSDKStartupService.Dependencies(
            isAgeGateResolved: { true },
            hasPurchasesAPIKey: { false },
            currentAuthUserId: { [unowned self] in self.identity?.uid },
            setMessagingAutoInitEnabled: { _ in },
            configureMessaging: {},
            setAnalyticsCollectionEnabled: { [unowned self] in self.releasedTeenAnalytics.append($0) },
            configurePurchases: {},
            identifyPurchases: { _ in },
            startAds: { _ in },
            teenRules: { [unowned self] in self.teenRules }
        ))
        service.installAtLaunch(isFirebaseConfigured: true)
        releasedTeenAnalytics.removeAll()
        return service
    }

    func makeCoordinator() -> ChildSessionPostureCoordinator {
        let deferred = makeDeferredStart()
        self.deferred = deferred
        let deps = ChildSessionPostureCoordinator.Dependencies(
            currentAuthIdentity: { [unowned self] in self.identity },
            freshIsChildAccount: { [unowned self] _ in self.fresh },
            isFreshChildFlagExplicit: { _ in true },
            cachedIsChildAccount: { _ in nil },
            storeCachedIsChildAccount: { _, _, _ in },
            isDeclaredChildIdentity: { _ in false },
            isUnder13FlowAnswer: { false },
            isAgeResolved: { true },
            isDeviceRatcheted: { false },
            engageDeviceRatchet: {},
            clearChildIdentityLineage: { _ in },
            hasAnyCachedChildTrue: { false },
            hasDeclaredChildHistory: { false },
            hasConfirmedChildDeclaration: { _ in false },
            hasOutstandingChildDeclaration: { false },
            liftDeviceChildMarkers: {},
            applyChildDirectedTreatment: { _ in },
            setAdPersonalizationSignalsDisabled: { _ in },
            setLocationForcedOff: { _ in },
            releaseDeferredSDKStartups: { deferred.apply(posture: $0) },
            teenRules: { [unowned self] in self.teenRules },
            forgetTeenAdultMonth: { [unowned self] uid in self.forgotten.append(uid) },
            syncTeenAdultMonth: { [unowned self] uid, fresh, posture in
                self.syncPasses.append((uid, fresh, posture))
            },
            refreshComeBackReminders: { [unowned self] uid in self.reminderRefreshes.append(uid) }
        )
        observer = NotificationCenter.default.addObserver(forName: .adIdentityDidChange, object: nil, queue: nil) { [weak self] note in
            let eligible = (note.userInfo?[AdIdentityChangeKeys.isAdDisplayEligible] as? Bool) ?? false
            MainActor.assumeIsolated { self?.bannerEvents.append(eligible) }
        }
        return ChildSessionPostureCoordinator(dependencies: deps)
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }
}

@MainActor
@Suite(.serialized)
struct TeenPostureCoordinatorTests {
    @Test func newYorkTeenLosesTheBannerAndAnAdultKeepsIt() {
        let harness = TeenPostureHarness()
        let coordinator = harness.makeCoordinator()
        coordinator.applyPostures(trigger: .identityTransition)
        #expect(coordinator.isAdDisplayEligible)
        #expect(coordinator.currentTeenRules == nil)

        // The server's month arrives (slice B) and the place is New York: the posture is
        // unchanged, the banner still goes.
        harness.teenRules = newYorkTeen
        harness.bannerEvents.removeAll()
        coordinator.applyPostures(trigger: .ageResolution)
        #expect(coordinator.currentPosture == .confirmedNonChild)
        #expect(!coordinator.isAdDisplayEligible)
        #expect(coordinator.currentTeenRules == newYorkTeen)
        #expect(harness.bannerEvents == [false])

        // The month passes: an adult again, the banner comes back.
        harness.teenRules = nil
        harness.bannerEvents.removeAll()
        coordinator.applyPostures(trigger: .launch)
        #expect(coordinator.isAdDisplayEligible)
        #expect(harness.bannerEvents == [true])
    }

    @Test func otherTeenKeepsTheBannerWithNoExtraNotice() {
        let harness = TeenPostureHarness()
        let coordinator = harness.makeCoordinator()
        coordinator.applyPostures(trigger: .identityTransition)
        harness.teenRules = teen
        harness.bannerEvents.removeAll()
        coordinator.applyPostures(trigger: .ageResolution)
        #expect(coordinator.isAdDisplayEligible)
        #expect(harness.bannerEvents.isEmpty)
    }

    @Test func aChildSessionForgetsTheMonthAndAnAdultDoesNot() {
        let harness = TeenPostureHarness()
        let coordinator = harness.makeCoordinator()
        coordinator.applyPostures(trigger: .identityTransition)
        #expect(harness.forgotten.isEmpty)

        harness.fresh = true
        coordinator.applyPostures(trigger: .profileMerge)
        #expect(coordinator.currentPosture == .childDirected)
        #expect(harness.forgotten == ["u1"])
    }

    /// An adult's collection starts; the month arriving turns it off at the next pass; the
    /// month passing turns it back on.
    @Test func analyticsGoesOnThenOffThroughTheDeferredStart() {
        let harness = TeenPostureHarness()
        let coordinator = harness.makeCoordinator()
        coordinator.applyPostures(trigger: .identityTransition)
        #expect(harness.releasedTeenAnalytics == [true])

        harness.teenRules = teen
        coordinator.applyPostures(trigger: .ageResolution)
        #expect(harness.releasedTeenAnalytics == [true, false])

        harness.teenRules = nil
        coordinator.applyPostures(trigger: .profileMerge)
        #expect(harness.releasedTeenAnalytics == [true, false, true])
    }

    /// SRS L125 v2: every pass reaches the sync with this session's fresh child flag (the
    /// read waits for it: child wins).
    @Test func everyPassReachesTheSyncWithTheFreshChildFlag() {
        let harness = TeenPostureHarness()
        let coordinator = harness.makeCoordinator()
        harness.fresh = nil
        coordinator.applyPostures(trigger: .launch)
        harness.fresh = false
        coordinator.applyPostures(trigger: .identityTransition)
        coordinator.applyPostures(trigger: .profileMerge)
        coordinator.applyPostures(trigger: .ageResolution)
        #expect(harness.syncPasses.map(\.fresh) == [nil, false, false, false])
        #expect(harness.syncPasses.allSatisfy { $0.uid == "u1" })
        #expect(harness.syncPasses.last?.posture == .confirmedNonChild)
    }

    /// The block begins (nil → rules without reminders): one refresh. Not again on the next
    /// pass, not for an adult, not for rules that allow reminders.
    @Test func theReminderRefreshRunsOnceWhenTheBlockBegins() {
        let harness = TeenPostureHarness()
        let coordinator = harness.makeCoordinator()
        coordinator.applyPostures(trigger: .identityTransition)
        #expect(harness.reminderRefreshes.isEmpty)

        harness.teenRules = teen
        coordinator.applyPostures(trigger: .ageResolution)
        coordinator.applyPostures(trigger: .profileMerge)
        #expect(harness.reminderRefreshes == ["u1"])

        let open = TeenPostureHarness()
        let other = open.makeCoordinator()
        open.teenRules = rules { $0.comeBackRemindersAllowed = true }
        other.applyPostures(trigger: .identityTransition)
        #expect(open.reminderRefreshes.isEmpty)
    }
}

// MARK: - SRS L125 v2: the start read, the take, the sign-in comparison

@MainActor
final class TeenAgeRecordSyncHarness {
    struct Failure: Error {}

    var category: AgeGateCategory? = .teenAdult
    /// The answer's own month (never written by a read).
    var answerMonth: Int?
    var answerKey: String? = "answer-1"
    var serverMonth: Int?
    var now = 202612
    var failNextRead = false
    var pending: [String: TeenDeclaration] = [:]
    var declarationReply = TeenDeclarationPolicy.Reply(group: .teen, adultYearMonth: nil, alreadyDeclared: false)
    var failDeclaration = false
    /// Per account: the answer key it was compared with.
    var compared: [String: String] = [:]
    var currentUid: String? = "u1"
    /// The notice "reaches the screen" (false: no active window).
    var noticeShows = true
    /// The taken month per account (`.some(nil)`: no record taken).
    private(set) var taken: [String: Int?] = [:]
    private(set) var reads: [String] = []
    private(set) var deletes: [String] = []
    private(set) var sentDeclarations: [TeenDeclaration] = []
    private(set) var reapplies = 0
    private(set) var notices = 0

    var takenMonthForCurrent: Int?? { currentUid.flatMap { taken[$0] } }

    func make() -> TeenAgeRecordSync {
        TeenAgeRecordSync(dependencies: TeenAgeRecordSync.Dependencies(
            fetchServerMonth: { [unowned self] uid in
                self.reads.append(uid)
                if self.failNextRead {
                    self.failNextRead = false
                    throw URLError(.notConnectedToInternet)
                }
                return self.serverMonth
            },
            deleteServerMonth: { [unowned self] in self.deletes.append($0) },
            phoneCategory: { [unowned self] in self.category },
            answerMonth: { [unowned self] in self.answerMonth },
            clearAnswerMonth: { [unowned self] in self.answerMonth = nil },
            phoneAnswerKey: { [unowned self] in self.answerKey },
            takenMonth: { [unowned self] in self.taken[$0] },
            setTakenMonth: { [unowned self] uid, month in self.taken[uid] = .some(month) },
            pendingDeclaration: { [unowned self] in self.pending[$0] },
            sendDeclaration: { [unowned self] declaration in
                self.sentDeclarations.append(declaration)
                if self.failDeclaration { throw Failure() }
                return self.declarationReply
            },
            settleDeclaration: { [unowned self] in self.pending[$0] = nil },
            hasCompared: { [unowned self] uid, key in
                self.compared[uid] == key
            },
            markCompared: { [unowned self] uid, key in
                self.compared[uid] = key
            },
            currentUid: { [unowned self] in self.currentUid },
            currentYearMonth: { [unowned self] in self.now },
            reapplyPostures: { [unowned self] in self.reapplies += 1 },
            showYoungerNotice: { [unowned self] onShown in
                if self.noticeShows { self.notices += 1 }
                onShown(self.noticeShows)
            }
        ))
    }
}

@MainActor
struct TeenAgeRecordSyncTests {
    private let teenDeclaration = TeenDeclaration(adultYearMonth: 202805, source: .ageScreen)

    // MARK: Each start: one server read, taken for the account

    @Test func aStartReadsOnceAndTakesTheServersMonthForTheAccount() async {
        let harness = TeenAgeRecordSyncHarness()
        harness.answerMonth = 202803
        harness.serverMonth = 202805
        let sync = harness.make()
        await sync.postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild)?.value
        #expect(harness.reads == ["u1"])
        #expect(harness.takenMonthForCurrent == .some(202805))
        #expect(harness.answerMonth == 202803, "the answer's own month is never written by a read")
        #expect(harness.reapplies == 1)
        // Later passes take from the one read: no second read, nothing to change.
        #expect(sync.postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild) == nil)
        #expect(harness.reads == ["u1"])
        #expect(harness.reapplies == 1)
    }

    /// The parent's change arrives: an earlier month is taken too (no "later month wins").
    @Test func anEarlierServerMonthIsTakenToo() async {
        let harness = TeenAgeRecordSyncHarness()
        harness.answerMonth = 202805
        harness.serverMonth = 202803
        harness.answerKey = nil
        await harness.make().postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild)?.value
        #expect(harness.takenMonthForCurrent == .some(202803))
        #expect(harness.answerMonth == 202805)
    }

    @Test func noRecordIsTakenAsNotATeen() async {
        let harness = TeenAgeRecordSyncHarness()
        harness.answerMonth = 202805
        harness.serverMonth = nil
        harness.answerKey = nil
        await harness.make().postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild)?.value
        #expect(harness.takenMonthForCurrent == .some(nil))
        #expect(harness.answerMonth == 202805)
        #expect(harness.deletes.isEmpty)
    }

    /// No answer on this phone (a sign-in without the age screen): the server's month is
    /// taken, so the teen rules follow the account.
    @Test func aPhoneWithNoAnswerTakesTheServersMonth() async {
        let harness = TeenAgeRecordSyncHarness()
        harness.category = nil
        harness.answerKey = nil
        harness.serverMonth = 202805
        await harness.make().postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild)?.value
        #expect(harness.takenMonthForCurrent == .some(202805))
        #expect(harness.notices == 0)
    }

    @Test func aPassedServerMonthIsDeletedAndTakenAsNoRecord() async {
        let harness = TeenAgeRecordSyncHarness()
        harness.serverMonth = 202611
        harness.answerKey = nil
        await harness.make().postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild)?.value
        #expect(harness.deletes == ["u1"])
        #expect(harness.takenMonthForCurrent == .some(nil))
    }

    /// The adult birthday month still counts as a teen.
    @Test func theBirthdayMonthIsNotPassed() async {
        let harness = TeenAgeRecordSyncHarness()
        harness.serverMonth = 202612
        harness.answerKey = nil
        await harness.make().postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild)?.value
        #expect(harness.deletes.isEmpty)
        #expect(harness.takenMonthForCurrent == .some(202612))
    }

    /// The answer's month that passed is cleared on the phone only (no read, no write).
    @Test func aPassedAnswerMonthIsClearedOnThePhoneOnly() {
        let harness = TeenAgeRecordSyncHarness()
        harness.answerMonth = 202611
        _ = harness.make().postureDidApply(uid: nil, fresh: nil, posture: .unresolved)
        #expect(harness.answerMonth == nil)
        #expect(harness.deletes.isEmpty)
        #expect(harness.reads.isEmpty)
    }

    @Test func aFailedReadRunsAgainAtTheNextPass() async {
        let harness = TeenAgeRecordSyncHarness()
        harness.serverMonth = 202805
        harness.failNextRead = true
        harness.answerKey = nil
        let sync = harness.make()
        await sync.postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild)?.value
        #expect(harness.takenMonthForCurrent == nil)
        #expect(!sync.hasRead("u1"))
        await sync.postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild)?.value
        #expect(harness.reads == ["u1", "u1"])
        #expect(harness.takenMonthForCurrent == .some(202805))
    }

    /// The read waits for the fresh child flag, and never runs in a child posture.
    @Test func noReadBeforeTheChildFlagOrInAChildPosture() {
        let harness = TeenAgeRecordSyncHarness()
        harness.serverMonth = 202805
        let sync = harness.make()
        #expect(sync.postureDidApply(uid: "u1", fresh: nil, posture: .unresolved) == nil)
        #expect(sync.postureDidApply(uid: "u1", fresh: false, posture: .childDirected) == nil)
        #expect(sync.postureDidApply(uid: "u1", fresh: true, posture: .childDirected) == nil)
        #expect(harness.reads.isEmpty)
    }

    // MARK: A known account's answer is never sent and never overwritten

    /// Signing in to a known account (nothing pending): whatever the months, nothing is
    /// declared, the only write is the passed-month delete, the answer's month is unchanged,
    /// and the account takes the server's group.
    @Test func aKnownAccountIsNeverDeclaredAndItsAnswerIsNeverOverwritten() async {
        for (answer, server) in [(202805, nil), (202805, 202803), (202803, 202805), (nil, 202805)] as [(Int?, Int?)] {
            let harness = TeenAgeRecordSyncHarness()
            harness.answerMonth = answer
            harness.serverMonth = server
            await harness.make().postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild)?.value
            #expect(harness.sentDeclarations.isEmpty, "a known account is never declared")
            #expect(harness.deletes.isEmpty)
            #expect(harness.answerMonth == answer, "the answer's own month stays for a later new account")
            #expect(harness.takenMonthForCurrent == .some(server))
        }
    }

    /// An age answer given while signed in to a known account does not change its group.
    @Test func aLaterAnswerDoesNotChangeTheAccountsGroup() async {
        let harness = TeenAgeRecordSyncHarness()
        harness.serverMonth = nil
        harness.answerKey = nil
        let sync = harness.make()
        await sync.postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild)?.value
        harness.answerMonth = 202805 // a new answer on this phone (`.ageResolution` pass)
        _ = sync.postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild)
        #expect(harness.takenMonthForCurrent == .some(nil))
        #expect(harness.reads == ["u1"])
        #expect(harness.sentDeclarations.isEmpty)
    }

    // MARK: The account's own declaration

    /// Fix 3: a declaration that did not land is sent again at the next start; when it
    /// lands, its reply is taken and no read is needed.
    @Test func aPendingDeclarationIsSentAgainAtTheNextStart() async {
        let harness = TeenAgeRecordSyncHarness()
        harness.pending = ["u1": teenDeclaration]
        harness.declarationReply = .init(group: .teen, adultYearMonth: 202805, alreadyDeclared: false)
        let sync = harness.make()
        await sync.postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild)?.value
        #expect(harness.sentDeclarations == [teenDeclaration])
        #expect(harness.pending.isEmpty)
        #expect(harness.takenMonthForCurrent == .some(202805))
        #expect(harness.reads.isEmpty)
    }

    /// Fix 3: a failed retry does not block the read: a parent's record is taken; "no
    /// record" is not (the declaration is still owed, the answer's month stays in force).
    @Test func aFailedRetryStillTakesAParentsRecordButNotItsAbsence() async {
        let parent = TeenAgeRecordSyncHarness()
        parent.pending = ["u1": teenDeclaration]
        parent.failDeclaration = true
        parent.serverMonth = 202803
        await parent.make().postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild)?.value
        #expect(parent.sentDeclarations.count == 1)
        #expect(parent.reads == ["u1"])
        #expect(parent.takenMonthForCurrent == .some(202803))
        #expect(parent.pending["u1"] != nil, "kept for the next try")

        let absent = TeenAgeRecordSyncHarness()
        absent.pending = ["u1": teenDeclaration]
        absent.failDeclaration = true
        absent.serverMonth = nil
        let sync = absent.make()
        await sync.postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild)?.value
        #expect(absent.reads == ["u1"])
        #expect(absent.takenMonthForCurrent == nil)
        // Sent once per start, not at every pass.
        _ = sync.postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild)
        #expect(absent.sentDeclarations.count == 1)
    }

    @Test func aRefusedMonthDropsThePendingDeclaration() async {
        let harness = TeenAgeRecordSyncHarness()
        harness.pending = ["u1": teenDeclaration]
        let refused = TeenAgeRecordSync(dependencies: {
            var deps = harnessDependencies(harness)
            deps.sendDeclaration = { _ in
                throw NSError(domain: FunctionsErrorDomain, code: TeenDeclarationPolicy.invalidArgumentCode)
            }
            return deps
        }())
        #expect(await refused.declarePending(uid: "u1") == false)
        #expect(harness.pending.isEmpty)
    }

    @Test func aPassedStoredReplyMonthIsDeletedAndTakenAsNoRecord() {
        let harness = TeenAgeRecordSyncHarness()
        harness.answerMonth = 202805
        let sync = harness.make()
        sync.declarationDidLand(uid: "u1", reply: .init(group: .teen, adultYearMonth: 202601, alreadyDeclared: true))
        #expect(harness.deletes == ["u1"])
        #expect(harness.takenMonthForCurrent == .some(nil))
        #expect(harness.answerMonth == 202805)
    }

    @Test func aChildReplyTakesNothingHere() {
        let harness = TeenAgeRecordSyncHarness()
        harness.make().declarationDidLand(uid: "u1", reply: .init(group: .child, adultYearMonth: nil, alreadyDeclared: true))
        #expect(harness.takenMonthForCurrent == nil)
        #expect(harness.deletes.isEmpty)
    }

    /// Fix 4: a landed declaration covers that sign-in only. After a sign-out and a new
    /// sign-in to the same account, the record is read and taken again.
    @Test func aLandedDeclarationCoversOneSignInOnly() async {
        let harness = TeenAgeRecordSyncHarness()
        let sync = harness.make()
        sync.declarationDidLand(uid: "u1", reply: .init(group: .teen, adultYearMonth: 202805, alreadyDeclared: false))
        #expect(sync.postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild) == nil)
        #expect(harness.reads.isEmpty)

        harness.currentUid = nil
        _ = sync.postureDidApply(uid: nil, fresh: nil, posture: .unresolved)
        harness.currentUid = "u1"
        harness.serverMonth = 202803 // a parent changed it meanwhile
        await sync.postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild)?.value
        #expect(harness.reads == ["u1"])
        #expect(harness.takenMonthForCurrent == .some(202803))
    }

    /// Fix 4: a reply that lands after another account signed in is not taken for it, and
    /// does not block that account's own read.
    @Test func aReplyForAnAccountNoLongerSignedInIsNotTaken() async {
        let harness = TeenAgeRecordSyncHarness()
        harness.currentUid = "u2"
        harness.serverMonth = nil
        harness.answerKey = nil
        let sync = harness.make()
        sync.declarationDidLand(uid: "u1", reply: .init(group: .teen, adultYearMonth: 202805, alreadyDeclared: false))
        #expect(harness.taken.isEmpty)
        await sync.postureDidApply(uid: "u2", fresh: false, posture: .confirmedNonChild)?.value
        #expect(harness.reads == ["u2"])
        #expect(harness.takenMonthForCurrent == .some(nil))
    }

    /// Review C: the fresh flag says child: a teen declaration still owed is dropped, never
    /// sent (it could later write "teen" over a parent's change).
    @Test func aChildAccountDropsItsPendingTeenDeclaration() async {
        let harness = TeenAgeRecordSyncHarness()
        harness.pending = ["u1": teenDeclaration]
        let sync = harness.make()
        #expect(sync.postureDidApply(uid: "u1", fresh: true, posture: .childDirected) == nil)
        #expect(harness.pending.isEmpty)
        #expect(await sync.declarePending(uid: "u1") == false)
        #expect(harness.sentDeclarations.isEmpty)
    }

    /// Review E: a failed send (an unreadable reply included) keeps the declaration and
    /// takes nothing.
    @Test func aFailedSendKeepsTheDeclarationAndTakesNothing() async {
        let harness = TeenAgeRecordSyncHarness()
        harness.pending = ["u1": teenDeclaration]
        harness.failDeclaration = true
        #expect(await harness.make().declarePending(uid: "u1") == false)
        #expect(harness.pending["u1"] == teenDeclaration)
        #expect(harness.taken.isEmpty)
    }

    /// Review B: the marker is per account: comparing one account never re-opens another.
    @Test func theComparisonMarkIsPerAccount() async {
        let harness = TeenAgeRecordSyncHarness()
        harness.serverMonth = 202805
        await harness.make().postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild)?.value
        harness.currentUid = "u2"
        await harness.make().postureDidApply(uid: "u2", fresh: false, posture: .confirmedNonChild)?.value
        #expect(harness.notices == 2)
        harness.currentUid = "u1"
        await harness.make().postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild)?.value
        #expect(harness.notices == 2, "u1 was compared with this answer already")
    }

    // MARK: The sign-in comparison (notice once, counted once on screen)

    private func compare(category: AgeGateCategory?, answer: Int?, fresh: Bool, server: Int?) async -> Int {
        let harness = TeenAgeRecordSyncHarness()
        harness.category = category
        harness.answerMonth = answer
        harness.serverMonth = server
        let posture: ChildSessionPosture = fresh ? .childDirected : .confirmedNonChild
        await harness.make().postureDidApply(uid: "u1", fresh: fresh, posture: posture)?.value
        return harness.notices
    }

    @Test func anOlderAnswerShowsTheNotice() async {
        // adult vs teen, adult vs child, teen vs child, teen (earlier month) vs teen (later).
        #expect(await compare(category: .teenAdult, answer: nil, fresh: false, server: 202805) == 1)
        #expect(await compare(category: .teenAdult, answer: nil, fresh: true, server: nil) == 1)
        #expect(await compare(category: .teenAdult, answer: 202805, fresh: true, server: nil) == 1)
        #expect(await compare(category: .teenAdult, answer: 202803, fresh: false, server: 202805) == 1)
    }

    @Test func aYoungerOrEqualAnswerShowsNothing() async {
        #expect(await compare(category: .teenAdult, answer: nil, fresh: false, server: nil) == 0)
        #expect(await compare(category: .teenAdult, answer: 202805, fresh: false, server: nil) == 0)
        #expect(await compare(category: .teenAdult, answer: 202805, fresh: false, server: 202805) == 0)
        #expect(await compare(category: .teenAdult, answer: 202807, fresh: false, server: 202805) == 0)
        #expect(await compare(category: .under13, answer: nil, fresh: false, server: 202805) == 0)
        #expect(await compare(category: .under13, answer: nil, fresh: true, server: nil) == 0)
        #expect(await compare(category: nil, answer: nil, fresh: false, server: 202805) == 0)
    }

    /// Once per answer and account: a later start with the same answer shows nothing; a
    /// new answer is compared again.
    @Test func theNoticeIsShownOncePerAnswer() async {
        let harness = TeenAgeRecordSyncHarness()
        harness.serverMonth = 202805
        await harness.make().postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild)?.value
        #expect(harness.notices == 1)
        await harness.make().postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild)?.value
        #expect(harness.notices == 1)
        harness.answerKey = "answer-2"
        await harness.make().postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild)?.value
        #expect(harness.notices == 2)
    }

    /// Fix 2: a notice that did not reach the screen is not counted: the next pass asks
    /// again, and it counts once shown.
    @Test func aNoticeThatWasNotShownIsAskedAgain() async {
        let harness = TeenAgeRecordSyncHarness()
        harness.serverMonth = 202805
        harness.noticeShows = false
        let sync = harness.make()
        await sync.postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild)?.value
        #expect(harness.notices == 0)
        #expect(harness.compared.isEmpty)
        harness.noticeShows = true
        _ = sync.postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild)
        #expect(harness.notices == 1)
        _ = sync.postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild)
        #expect(harness.notices == 1)
    }

    /// An account made on this answer was marked compared at sign-up
    /// (`AgeGateStore.bindTeenDeclaration`): a parent's later change shows no notice.
    @Test func anAccountMadeOnThisAnswerIsNeverCompared() async {
        let harness = TeenAgeRecordSyncHarness()
        harness.compared = ["u1": "answer-1"]
        harness.serverMonth = 202805
        await harness.make().postureDidApply(uid: "u1", fresh: false, posture: .confirmedNonChild)?.value
        #expect(harness.notices == 0)
        #expect(harness.takenMonthForCurrent == .some(202805))
    }
}

/// A copy of the harness's dependencies (one test swaps the send).
@MainActor
private func harnessDependencies(_ harness: TeenAgeRecordSyncHarness) -> TeenAgeRecordSync.Dependencies {
    TeenAgeRecordSync.Dependencies(
        fetchServerMonth: { _ in nil },
        deleteServerMonth: { _ in },
        phoneCategory: { harness.category },
        answerMonth: { harness.answerMonth },
        clearAnswerMonth: {},
        phoneAnswerKey: { harness.answerKey },
        takenMonth: { _ in nil },
        setTakenMonth: { _, _ in },
        pendingDeclaration: { harness.pending[$0] },
        sendDeclaration: { _ in throw TeenAgeRecordSyncHarness.Failure() },
        settleDeclaration: { harness.pending[$0] = nil },
        hasCompared: { _, _ in true },
        markCompared: { _, _ in },
        currentUid: { harness.currentUid },
        currentYearMonth: { harness.now },
        reapplyPostures: {},
        showYoungerNotice: { $0(false) }
    )
}

// MARK: - Pending reminders go when the block applies

private final class RecordingScheduler: LocalNotificationScheduling {
    var added: [String] = []
    var removed: [String] = []
    var pending: [UNNotificationRequest] = []

    func add(_ request: UNNotificationRequest) async throws { added.append(request.identifier) }
    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) { removed += identifiers }
    func pendingNotificationRequests() async -> [UNNotificationRequest] { pending }
}

@MainActor
struct TeenPendingReminderTests {
    @Test func aRefusedReminderRemovesThePendingOne() async {
        var current: TeenRules?
        let scheduler = RecordingScheduler()
        let service = ReminderNotificationService(
            remoteConfig: MockRemoteConfigValues(bools: [.remindersEnabled: true], ints: [.inactiveActiveTripReminderHours: 2]),
            eligibilityService: NotificationEligibilityService(
                permissionProvider: FixedPermission(),
                prefsReader: DefaultPrefs(),
                teenRulesProvider: { current }
            ),
            scheduler: scheduler
        )
        let trip = UUID()
        await service.scheduleInactiveActiveTripReminder(sessionId: trip, tripName: "Trip")
        #expect(scheduler.added == ["inactive-trip-\(trip.uuidString)"])

        current = teen
        await service.scheduleInactiveActiveTripReminder(sessionId: trip, tripName: "Trip")
        #expect(scheduler.added.count == 1)
        #expect(scheduler.removed == ["inactive-trip-\(trip.uuidString)"])
    }

    /// The refresh at the start of the block also removes a reminder an earlier run of the
    /// app scheduled, and leaves other kinds alone.
    @Test func removeAllTakesRemindersFromAnEarlierRun() async {
        let scheduler = RecordingScheduler()
        let earlier = UNNotificationRequest(identifier: "inactive-trip-OLD", content: UNMutableNotificationContent(), trigger: nil)
        let other = UNNotificationRequest(identifier: "return-streak-daily", content: UNMutableNotificationContent(), trigger: nil)
        scheduler.pending = [earlier, other]
        let service = ReminderNotificationService(
            remoteConfig: MockRemoteConfigValues(),
            eligibilityService: NotificationEligibilityService(permissionProvider: FixedPermission(), prefsReader: DefaultPrefs(), teenRulesProvider: { nil }),
            scheduler: scheduler
        )
        await service.removeAllPendingReminders(reason: "pref_disabled")
        #expect(scheduler.removed == ["inactive-trip-OLD"])
    }
}

// MARK: - SRS L125 v2: the declaration decision and the group order (pure)

@MainActor
struct TeenDeclarationPolicyTests {
    private func declaration(
        category: AgeGateCategory? = .teenAdult,
        month: Int? = 202805,
        source: TeenDeclarationSource? = .ageScreen,
        now: Int = 202612
    ) -> TeenDeclaration? {
        TeenDeclarationPolicy.declaration(category: category, adultYearMonth: month, source: source, currentYearMonth: now)
    }

    @Test func aTeenAnswerDeclaresItsMonthAndSource() {
        #expect(declaration() == TeenDeclaration(adultYearMonth: 202805, source: .ageScreen))
        #expect(declaration(source: .apple) == TeenDeclaration(adultYearMonth: 202805, source: .apple))
        #expect(declaration(source: nil)?.source == .ageScreen, "no stored source is the age screen")
    }

    @Test func nobodyElseDeclares() {
        #expect(declaration(category: .under13) == nil)
        #expect(declaration(category: nil) == nil)
        #expect(declaration(month: nil) == nil, "an adult answer")
        #expect(declaration(month: 202611) == nil, "a passed month")
        #expect(declaration(month: 202612) != nil, "the birthday month still counts")
    }

    @Test func theStoredFormRoundTrips() {
        let value = TeenDeclaration(adultYearMonth: 202805, source: .apple)
        #expect(value.storedValue == "202805|apple")
        #expect(TeenDeclaration(storedValue: value.storedValue) == value)
        #expect(TeenDeclaration(storedValue: "202805|age_screen")?.source == .ageScreen)
        #expect(TeenDeclaration(storedValue: "junk") == nil)
    }

    @Test func onlyARefusedMonthOrSourceDropsThePendingDeclaration() {
        #expect(TeenDeclarationPolicy.dropsPending(afterErrorCode: 3), "invalid-argument")
        #expect(!TeenDeclarationPolicy.dropsPending(afterErrorCode: 14), "unavailable")
        #expect(!TeenDeclarationPolicy.dropsPending(afterErrorCode: nil), "not a server error")
    }

    @Test func theReplyIsParsed() {
        let teen = UserRepository.parseTeenDeclarationReply(
            ["success": true, "group": "teen", "adultYearMonth": 202805, "alreadyDeclared": true]
        )
        #expect(teen == .init(group: .teen, adultYearMonth: 202805, alreadyDeclared: true))
        let child = UserRepository.parseTeenDeclarationReply(["success": true, "group": "child", "alreadyDeclared": true])
        #expect(child == .init(group: .child, adultYearMonth: nil, alreadyDeclared: true))
    }

    /// Review E: an unreadable reply is no reply (handled like a failed send: the
    /// declaration stays pending, the answer's month stays in force).
    @Test func anUnreadableReplyIsNotTaken() {
        #expect(UserRepository.parseTeenDeclarationReply(nil) == nil)
        #expect(UserRepository.parseTeenDeclarationReply(["success": true]) == nil)
        #expect(UserRepository.parseTeenDeclarationReply(["group": "elder", "adultYearMonth": 202805]) == nil)
        #expect(UserRepository.parseTeenDeclarationReply(["group": "teen", "alreadyDeclared": false]) == nil)
    }
}

@MainActor
struct TeenComparisonPolicyTests {
    @Test func theOrderIsChildThenTeenThenAdult() {
        #expect(TeenAgeGroup.adult.isOlder(than: .teen(adultYearMonth: 202805)))
        #expect(TeenAgeGroup.adult.isOlder(than: .child))
        #expect(TeenAgeGroup.teen(adultYearMonth: 202805).isOlder(than: .child))
        #expect(TeenAgeGroup.teen(adultYearMonth: 202803).isOlder(than: .teen(adultYearMonth: 202805)))
        #expect(!TeenAgeGroup.teen(adultYearMonth: 202805).isOlder(than: .teen(adultYearMonth: 202805)))
        #expect(!TeenAgeGroup.teen(adultYearMonth: 202807).isOlder(than: .teen(adultYearMonth: 202805)))
        #expect(!TeenAgeGroup.child.isOlder(than: .teen(adultYearMonth: 202805)))
        #expect(!TeenAgeGroup.adult.isOlder(than: .adult))
        #expect(!TeenAgeGroup.teen(adultYearMonth: 202805).isOlder(than: .adult))
    }

    @Test func thePhoneGroupComesFromTheAnswer() {
        #expect(TeenComparisonPolicy.phoneGroup(category: nil, adultYearMonth: nil, currentYearMonth: 202612) == nil)
        #expect(TeenComparisonPolicy.phoneGroup(category: .under13, adultYearMonth: nil, currentYearMonth: 202612) == .child)
        #expect(TeenComparisonPolicy.phoneGroup(category: .teenAdult, adultYearMonth: nil, currentYearMonth: 202612) == .adult)
        #expect(TeenComparisonPolicy.phoneGroup(category: .teenAdult, adultYearMonth: 202611, currentYearMonth: 202612) == .adult)
        #expect(TeenComparisonPolicy.phoneGroup(category: .teenAdult, adultYearMonth: 202805, currentYearMonth: 202612) == .teen(adultYearMonth: 202805))
    }

    @Test func theServerGroupLetsTheChildFlagWin() {
        #expect(TeenComparisonPolicy.serverGroup(isChildAccount: true, recordMonth: 202805, currentYearMonth: 202612) == .child)
        #expect(TeenComparisonPolicy.serverGroup(isChildAccount: false, recordMonth: 202805, currentYearMonth: 202612) == .teen(adultYearMonth: 202805))
        #expect(TeenComparisonPolicy.serverGroup(isChildAccount: false, recordMonth: 202611, currentYearMonth: 202612) == .adult)
        #expect(TeenComparisonPolicy.serverGroup(isChildAccount: false, recordMonth: nil, currentYearMonth: 202612) == .adult)
    }
}

// MARK: - Where it is wired (source pins)

@MainActor
struct TeenSwitchWiringPinTests {
    private static func source(_ path: String) throws -> String {
        try #require(try EgressTripwireTests.appSources()[path])
    }

    private static func count(_ needle: String, in text: String) -> Int {
        text.components(separatedBy: needle).count - 1
    }

    @Test func adsAreReadInTheThreePlaces() throws {
        let eligibility = try Self.source("Services/AdEligibilityService.swift")
        let should = try #require(SessionEndPathPinTests.functionBody(named: "shouldShowAd", in: eligibility))
        let posture = try #require(should.range(of: "guard childPostureProvider().isAdDisplayEligible else {"))
        let teen = try #require(should.range(of: "guard TeenSwitchReads.adsAllowed(teenRulesProvider()) else {"))
        #expect(posture.lowerBound < teen.lowerBound)
        #expect(eligibility.contains("ChildSessionPostureCoordinator.shared.currentTeenRules"))

        let coordinator = try Self.source("Services/ChildSessionPostureCoordinator.swift")
        #expect(coordinator.contains("currentPosture.isAdDisplayEligible && TeenSwitchReads.adsAllowed(currentTeenRules)"))

        let deferred = try Self.source("Services/DeferredSDKStartupService.swift")
        #expect(deferred.contains("startsAds: posture.isAdDisplayEligible && TeenSwitchReads.adsAllowed(teenRules)"))
        #expect(deferred.contains("teenRules: deps.teenRules()"))
        #expect(deferred.contains("teenRules: { ChildSessionPostureCoordinator.shared.currentTeenRules }"))
    }

    @Test func analyticsIsReadInThePlan() throws {
        let deferred = try Self.source("Services/DeferredSDKStartupService.swift")
        #expect(deferred.contains(") && TeenSwitchReads.analyticsAllowed(teenRules),"))
    }

    @Test func theRemindersAreReadInTheOneGate() throws {
        let gate = try Self.source("Services/NotificationEligibilityService.swift")
        let body = try #require(SessionEndPathPinTests.functionBody(named: "eligibility", in: gate))
        let teen = try #require(body.range(of: "guard TeenSwitchReads.notificationAllowed(kind, teenRulesProvider()) else {"))
        let permission = try #require(body.range(of: "await permissionProvider.currentAuthorizationStatus()"))
        #expect(teen.lowerBound < permission.lowerBound)
        #expect(gate.contains("ChildSessionPostureCoordinator.shared.currentTeenRules"))
    }

    @Test func theStreakIsReadInOnePlace() throws {
        let streak = try Self.source("Services/ReturnStreakService.swift")
        #expect(streak.contains("remoteConfig.bool(for: .returnStreakEnabled) && TeenSwitchReads.returnStreakAllowed(teenRulesProvider())"))
        #expect(Self.count(".returnStreakEnabled", in: streak) == 1, "every streak check goes through isEnabled")
        #expect(streak.contains("teenRulesProvider: { ChildSessionPostureCoordinator.shared.currentTeenRules }"))
    }

    /// The rules are read once per run of the posture routine, before the projections are
    /// published and before the deferred SDKs are released, and from the store, not a cache.
    @Test func theRoutineReadsTheRulesEachRun() throws {
        let coordinator = try Self.source("Services/ChildSessionPostureCoordinator.swift")
        let body = try #require(SessionEndPathPinTests.functionBody(named: "applyPostures", in: coordinator))
        let read = try #require(body.range(of: "currentTeenRules = deps.teenRules()"))
        let publish = try #require(body.range(of: "currentPosture = posture"))
        let release = try #require(body.range(of: "deps.releaseDeferredSDKStartups(posture)"))
        #expect(read.lowerBound < publish.lowerBound)
        #expect(publish.lowerBound < release.lowerBound)
        #expect(coordinator.contains("TeenSessionPolicy.currentRules(userId: FirebaseApp.app() != nil ? Auth.auth().currentUser?.uid : nil)"))
    }

    /// SRS L125 v2: the phone never writes the month. No upload exists; the month reaches
    /// the server only through `declareTeenRegistration` (an account made on this phone),
    /// sent from the one place beside the child's declaration.
    @Test func thePhoneNeverWritesTheMonth() throws {
        for (path, text) in try EgressTripwireTests.appSources() {
            #expect(!text.contains("saveAdultYearMonth"), "\(path)")
            #expect(!text.contains("TeenAgeUploadPolicy"), "\(path)")
        }
        var callers: [String] = []
        for (path, text) in try EgressTripwireTests.appSources() where text.contains("declareTeenRegistration(") {
            callers.append(path)
        }
        #expect(Set(callers) == ["Repositories/UserRepository.swift", "Services/TeenAgeRecordSync.swift"])
        let sync = try Self.source("Services/TeenAgeRecordSync.swift")
        #expect(Self.count("UserRepository.shared.declareTeenRegistration(", in: sync) == 1)
        let auth = try Self.source("Services/FirebaseAuthService.swift")
        #expect(!auth.contains("fetchAdultYearMonth"))
    }

    /// SRS L125 v2: at the same call sites and moment as the child's declaration — the
    /// bind beside each `bindPendingDeclaration`, the send after each provisioning-site
    /// `ensureFlowChildDeclaration`, and the retry at the profile save.
    @Test func theTeenDeclarationSitsBesideTheChildsAtEverySite() throws {
        let auth = try Self.source("Services/FirebaseAuthService.swift")
        #expect(Self.count("AgeGateStore.shared.bindPendingDeclaration(toUserId:", in: auth) == 3)
        #expect(Self.count("AgeGateStore.shared.bindTeenDeclaration(toUserId:", in: auth) == 3)
        // Fix 5: never for a guest upgraded in place (same uid: an account the server knows).
        let upgrade = try #require(SessionEndPathPinTests.functionBody(named: "bindLocalIdentityToRegisteredAccount", in: auth))
        #expect(upgrade.contains("if newUid != previousPlayIdentity {\n            AgeGateStore.shared.bindTeenDeclaration(toUserId: newUid"))
        #expect(Self.count("await ensureFlowTeenDeclaration(flowUid:", in: auth) == 4)
        let save = try #require(SessionEndPathPinTests.functionBody(named: "saveUserDataToFirestore", in: auth))
        #expect(save.contains("if AgeGateStore.shared.pendingTeenDeclaration(forUserId: syncUserId) != nil {"))
        let ensure = try #require(SessionEndPathPinTests.functionBody(named: "ensureFlowTeenDeclaration", in: auth))
        #expect(ensure.contains("guard AgeGateStore.shared.pendingTeenDeclaration(forUserId: flowUid) != nil else { return }"))
        #expect(ensure.contains("await TeenAgeRecordSync.shared.declarePending(uid: flowUid)"))
    }

    /// The start read is driven by the posture routine (every pass, with the fresh child
    /// flag); the read is from the server, never the cache.
    @Test func theStartReadRunsFromThePostureRoutine() throws {
        let coordinator = try Self.source("Services/ChildSessionPostureCoordinator.swift")
        let body = try #require(SessionEndPathPinTests.functionBody(named: "applyPostures", in: coordinator))
        #expect(Self.count("deps.syncTeenAdultMonth(uid, fresh, posture)", in: body) == 1)
        let forget = try #require(body.range(of: "deps.forgetTeenAdultMonth(uid)"))
        let sync = try #require(body.range(of: "deps.syncTeenAdultMonth("))
        #expect(forget.lowerBound < sync.lowerBound)
        #expect(coordinator.contains("TeenAgeRecordSync.shared.postureDidApply(uid: uid, fresh: fresh, posture: posture)"))

        let sync2 = try Self.source("Services/TeenAgeRecordSync.swift")
        #expect(Self.count("fetchAdultYearMonth(", in: sync2) == 1)
        let repo = try Self.source("Repositories/UserRepository.swift")
        let fetch = try #require(SessionEndPathPinTests.functionBody(named: "fetchAdultYearMonth", in: repo))
        #expect(fetch.contains("getDocument(source: .server)"))
    }

    @Test func pendingRemindersGoWhenTheBlockBegins() throws {
        let coordinator = try Self.source("Services/ChildSessionPostureCoordinator.swift")
        let body = try #require(SessionEndPathPinTests.functionBody(named: "applyPostures", in: coordinator))
        #expect(body.contains("if previousTeenRules == nil, currentTeenRules != nil,"))
        #expect(body.contains("deps.refreshComeBackReminders(uid)"))
        // The clean-up reaches `UserRepository.shared` (Firestore): never without a Firebase app.
        let seam = try #require(coordinator.range(of: "refreshComeBackReminders: { uid in"))
        let after = coordinator[seam.upperBound...]
        let guardLine = try #require(after.range(of: "guard FirebaseApp.app() != nil else { return }"))
        let task = try #require(after.range(of: "Task {"))
        #expect(guardLine.lowerBound < task.lowerBound)
        #expect(coordinator.contains("await ReminderNotificationService.shared.removeAllPendingReminders(reason: \"pref_disabled\")"))
        #expect(coordinator.contains("await ReturnStreakReminderService.shared.refreshScheduleIfNeeded(userId: uid)"))

        let inactive = try Self.source("Services/ReminderNotificationService.swift")
        let schedule = try #require(SessionEndPathPinTests.functionBody(named: "scheduleInactiveActiveTripReminder", in: inactive))
        #expect(schedule.contains("guard eligibility.isEligible else {"))
        #expect(schedule.contains("scheduler.removePendingNotificationRequests(withIdentifiers: [reminderIdentifier(sessionId: sessionId)])"))
        let streak = try Self.source("Services/ReturnStreakReminderService.swift")
        #expect(streak.contains("guard eligibility.isEligible else {\n            cancelReminder(reason: eligibility.denialReason ?? \"not_eligible\")"))
    }

    /// The record is the one owner-only document; nothing else names it, and nothing about
    /// the month goes into a log line.
    @Test func theRecordLivesOnlyInPrivateAge() throws {
        let repo = try Self.source("Repositories/UserRepository.swift")
        #expect(repo.contains(#"db.collection("users").document(userId).collection("private").document("age")"#))
        #expect(repo.contains(#"guard cloudAccess.allows(.own, key: userId, place: "private_age") else { throw NoSignInRequestSkipped() }"#))
        #expect(SessionEndPathPinTests.functionBody(named: "saveAdultYearMonth", in: repo) == nil)
        for (path, text) in try EgressTripwireTests.appSources() where path != "Repositories/UserRepository.swift" {
            #expect(!text.contains(#"document("age")"#), "\(path)")
        }
        let sync = try Self.source("Services/TeenAgeRecordSync.swift")
        for line in sync.components(separatedBy: "\n") where line.contains("print(") || line.contains("AnalyticsService") {
            #expect(!line.contains("Month") && !line.contains("month)"), "\(line)")
        }
    }

    @Test func theChildPathRemovesTheMonth() throws {
        let coordinator = try Self.source("Services/ChildSessionPostureCoordinator.swift")
        let body = try #require(SessionEndPathPinTests.functionBody(named: "applyPostures", in: coordinator))
        #expect(body.contains("if posture == .childDirected {\n            deps.forgetTeenAdultMonth(uid)\n        }"))
        // SRS L125 v2: the account's taken month only, on the phone only; the answer's own
        // month stays (fix 1).
        #expect(coordinator.contains("AgeGateStore.shared.recordTakenAdultYearMonth(nil, userId: uid)"))
        #expect(!coordinator.contains("recordAdultYearMonth("))
        #expect(!coordinator.contains("deleteAdultYearMonthOnce"))
    }
}
