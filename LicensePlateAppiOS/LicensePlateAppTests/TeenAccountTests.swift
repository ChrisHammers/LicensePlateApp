//
//  TeenAccountTests.swift
//  LicensePlateAppTests
//
//  SRS L125 (owner 2026-12-21): a teen is a `.teenAdult` answer younger than the adult age
//  (18). The app keeps the month the player turns 18, computed at the age screen, and the
//  teen rules come from one table with overrides by home place (New York: no ads).
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct TeenRulesPolicyTests {
    /// The owner's values, one by one.
    @Test func theDefaultRulesAreTheOwnersValues() {
        let rules = TeenRulesPolicy.defaultRules
        #expect(rules.adsAllowed == true)
        #expect(rules.analyticsAllowed == false)
        #expect(rules.locationSwitchesStartOn == false)
        #expect(rules.preciseLocationAllowed == true)
        #expect(rules.showsLocationSignal == true)
        #expect(rules.comeBackRemindersAllowed == false)
        #expect(rules.returnStreakAllowed == true)
    }

    /// New York is the one override, and it differs only in ads.
    @Test func newYorkDiffersOnlyInAds() throws {
        #expect(Set(TeenRulesPolicy.rulesByHomeRegionId.keys) == ["us-ny"])
        let newYork = try #require(TeenRulesPolicy.rulesByHomeRegionId["us-ny"])
        #expect(newYork.adsAllowed == false)
        var expected = TeenRulesPolicy.defaultRules
        expected.adsAllowed = false
        #expect(newYork == expected)
        #expect(TeenRulesPolicy.rules(forHomeRegionId: "us-ny") == expected)
    }

    @Test func aPlaceWithNoEntryAndNoPlaceGiveTheDefault() {
        #expect(TeenRulesPolicy.rules(forHomeRegionId: "us-tx") == TeenRulesPolicy.defaultRules)
        #expect(TeenRulesPolicy.rules(forHomeRegionId: "ca-qc") == TeenRulesPolicy.defaultRules)
        #expect(TeenRulesPolicy.rules(forHomeRegionId: HomeRegion.elsewhereId) == TeenRulesPolicy.defaultRules)
        #expect(TeenRulesPolicy.rules(forHomeRegionId: nil) == TeenRulesPolicy.defaultRules)
    }

    @Test func theAdultAgeIsEighteenEverywhere() {
        #expect(TeenRulesPolicy.defaultAdultAge == 18)
        #expect(TeenRulesPolicy.adultAgeByHomeRegionId.isEmpty)
        for region in PlateRegion.all {
            #expect(TeenRulesPolicy.adultAge(forHomeRegionId: region.id) == 18)
        }
        #expect(TeenRulesPolicy.adultAge(forHomeRegionId: HomeRegion.elsewhereId) == 18)
        #expect(TeenRulesPolicy.adultAge(forHomeRegionId: nil) == 18)
    }
}

@MainActor
struct TeenSessionPolicyTests {
    /// Born 2010-03: the month they turn 18 is 202803. The birthday month still counts as
    /// a teen (the day is never asked); the month after is an adult.
    @Test func aTeenUntilTheEndOfTheAdultBirthdayMonth() {
        #expect(TeenSessionPolicy.isTeen(category: .teenAdult, adultYearMonth: 202803, currentYearMonth: 202802))
        #expect(TeenSessionPolicy.isTeen(category: .teenAdult, adultYearMonth: 202803, currentYearMonth: 202803))
        #expect(!TeenSessionPolicy.isTeen(category: .teenAdult, adultYearMonth: 202803, currentYearMonth: 202804))
        // Across a year end.
        #expect(TeenSessionPolicy.isTeen(category: .teenAdult, adultYearMonth: 202801, currentYearMonth: 202712))
        #expect(!TeenSessionPolicy.isTeen(category: .teenAdult, adultYearMonth: 202712, currentYearMonth: 202801))
    }

    @Test func aChildIsNeverATeen() {
        #expect(!TeenSessionPolicy.isTeen(category: .under13, adultYearMonth: 202803, currentYearMonth: 202608))
        #expect(TeenSessionPolicy.rules(category: .under13, adultYearMonth: 202803, homeRegionId: "us-tx", currentYearMonth: 202608) == nil)
    }

    @Test func anAdultAnswerWithNoMonthIsNotATeen() {
        #expect(!TeenSessionPolicy.isTeen(category: .teenAdult, adultYearMonth: nil, currentYearMonth: 202608))
        #expect(TeenSessionPolicy.rules(category: .teenAdult, adultYearMonth: nil, homeRegionId: "us-ny", currentYearMonth: 202608) == nil)
    }

    /// SRS L125 v2: the group follows the account. A phone with no answer of its own (a
    /// sign-in to a known account) holds the server's month, and that month is a teen.
    @Test func noAnswerWithTheServersMonthIsATeen() {
        #expect(TeenSessionPolicy.isTeen(category: nil, adultYearMonth: 202803, currentYearMonth: 202608))
        #expect(TeenSessionPolicy.rules(category: nil, adultYearMonth: 202803, homeRegionId: nil, currentYearMonth: 202608) == TeenRulesPolicy.defaultRules)
        #expect(!TeenSessionPolicy.isTeen(category: nil, adultYearMonth: nil, currentYearMonth: 202608))
    }

    @Test func theRulesFollowTheHomePlace() {
        let newYork = TeenSessionPolicy.rules(category: .teenAdult, adultYearMonth: 202803, homeRegionId: "us-ny", currentYearMonth: 202608)
        #expect(newYork == TeenRulesPolicy.rules(forHomeRegionId: "us-ny"))
        #expect(newYork?.adsAllowed == false)
        let texas = TeenSessionPolicy.rules(category: .teenAdult, adultYearMonth: 202803, homeRegionId: "us-tx", currentYearMonth: 202608)
        #expect(texas == TeenRulesPolicy.defaultRules)
        let noPlace = TeenSessionPolicy.rules(category: .teenAdult, adultYearMonth: 202803, homeRegionId: nil, currentYearMonth: 202608)
        #expect(noPlace == TeenRulesPolicy.defaultRules)
        // Once the month is past, no rules whatever the place.
        #expect(TeenSessionPolicy.rules(category: .teenAdult, adultYearMonth: 202803, homeRegionId: "us-ny", currentYearMonth: 202804) == nil)
    }
}

@MainActor
struct TeenAdultMonthStoreTests {
    private func makeStore() -> (AgeGateStore, UserDefaults) {
        let suite = "TeenAdultMonthStoreTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (AgeGateStore(defaults: defaults), defaults)
    }

    @Test func theKeyAndTheHelper() {
        #expect(AgeGateStoreKeys.adultYearMonth == "ageGate.adultYearMonth")
        #expect(AgeGateStore.adultYearMonth(forBirthMonth: 3, birthYear: 2010, adultAge: 18) == 202803)
        #expect(AgeGateStore.adultYearMonth(forBirthMonth: 12, birthYear: 2009) == 202712)
    }

    @Test func theMonthIsKeptForATeenAnswerOnly() {
        let (store, _) = makeStore()
        #expect(store.adultYearMonth == nil)
        store.recordAnswer(.teenAdult, homeRegionId: "us-tx", adultYearMonth: 202803)
        #expect(store.adultYearMonth == 202803)

        let (child, defaults) = makeStore()
        child.recordAnswer(.under13, ageOutYearMonth: 202703, homeRegionId: "us-tx", adultYearMonth: 203203)
        #expect(child.adultYearMonth == nil)
        #expect(defaults.object(forKey: AgeGateStoreKeys.adultYearMonth) == nil)
    }

    /// A child answer or an adult answer (no month) removes a month kept before.
    @Test func aLaterAnswerWithoutAMonthRemovesIt() {
        let (store, _) = makeStore()
        store.recordAnswer(.teenAdult, adultYearMonth: 202803)
        store.recordAnswer(.teenAdult)
        #expect(store.adultYearMonth == nil)

        let (toChild, _) = makeStore()
        toChild.recordAnswer(.teenAdult, adultYearMonth: 202803)
        toChild.recordAnswer(.under13, ageOutYearMonth: 202703)
        #expect(toChild.category == .under13)
        #expect(toChild.adultYearMonth == nil)
    }

    /// The protective direction: a teen answer refused over a child answer brings no month.
    @Test func aRefusedTeenAnswerBringsNoMonth() {
        let (store, _) = makeStore()
        store.recordAnswer(.under13, ageOutYearMonth: 202703)
        store.recordAnswer(.teenAdult, adultYearMonth: 202803)
        #expect(store.category == .under13)
        #expect(store.adultYearMonth == nil)
    }

    /// Whatever removes the answer removes the month, like the home place.
    @Test func endingTheAnswerRemovesTheMonth() {
        let (store, _) = makeStore()
        store.recordAnswer(.teenAdult, homeRegionId: "us-ny", adultYearMonth: 202803)
        store.clearAnswer()
        #expect(store.adultYearMonth == nil)

        let (onboarding, _) = makeStore()
        onboarding.recordAnswer(.teenAdult, adultYearMonth: 202803)
        #expect(onboarding.clearUnboundAnswerAtOnboardingStartIfNeeded(hasCompletedOnboarding: false, hasProvisionedIdentity: false))
        #expect(onboarding.adultYearMonth == nil)

        let (transfer, _) = makeStore()
        transfer.recordAnswer(.teenAdult, homeRegionId: "us-ca", adultYearMonth: 202803)
        transfer.adoptTransferredChildIdentity(userId: "adopted-child")
        #expect(transfer.category == .under13)
        #expect(transfer.adultYearMonth == nil)
    }

    /// The parent's correction clear removes it too (a defensive line: a child answer never
    /// holds one, so this is a stray key from outside `recordAnswer`).
    @Test func theCorrectionClearRemovesAStrayMonth() {
        let (store, defaults) = makeStore()
        store.recordAnswer(.under13, ageOutYearMonth: 202703)
        defaults.set(202803, forKey: AgeGateStoreKeys.adultYearMonth)
        store.clearUnder13AnswerAfterCorrection()
        #expect(store.category == nil)
        #expect(defaults.object(forKey: AgeGateStoreKeys.adultYearMonth) == nil)
    }

    @Test func recordAdultYearMonthSetsAndRemovesForATeenOnly() {
        let (store, _) = makeStore()
        store.recordAnswer(.teenAdult, homeRegionId: "us-tx")
        let answeredAt = store.answeredAt
        let revision = store.revision
        store.recordAdultYearMonth(202803)
        #expect(store.adultYearMonth == 202803)
        #expect(store.revision > revision)
        // The rest of the answer is untouched.
        #expect(store.category == .teenAdult)
        #expect(store.homeRegionId == "us-tx")
        #expect(store.answeredAt == answeredAt)
        store.recordAdultYearMonth(nil)
        #expect(store.adultYearMonth == nil)
        #expect(store.category == .teenAdult)

        let (child, _) = makeStore()
        child.recordAnswer(.under13, ageOutYearMonth: 202703)
        let childRevision = child.revision
        child.recordAdultYearMonth(202803)
        #expect(child.adultYearMonth == nil)
        #expect(child.revision == childRevision)

        // SRS L125 v2: a phone with no answer takes the server's month too (the group
        // follows the account); it stays unanswered.
        let (unanswered, _) = makeStore()
        unanswered.recordAdultYearMonth(202803)
        #expect(unanswered.adultYearMonth == 202803)
        #expect(unanswered.isResolved == false)
    }

    /// SRS L125 v2: the month's source travels with a teen month only; a server month
    /// taken later carries none.
    @Test func theSourceIsKeptWithATeenMonthOnly() {
        let (store, defaults) = makeStore()
        store.recordAnswer(.teenAdult, adultYearMonth: 202803, adultYearMonthSource: .apple)
        #expect(store.adultYearMonthSource == .apple)
        store.recordAnswer(.teenAdult, adultYearMonth: 202803)
        #expect(store.adultYearMonthSource == .ageScreen)
        store.recordAdultYearMonth(202805)
        #expect(store.adultYearMonthSource == nil)
        store.recordAnswer(.teenAdult, adultYearMonth: 202803, adultYearMonthSource: .apple)
        store.clearAnswer()
        #expect(defaults.object(forKey: AgeGateStoreKeys.adultYearMonthSource) == nil)
    }

    /// SRS L125 v2: an account made during a 13-to-17 answer owes one declaration; the
    /// account is marked compared at once (no notice for an account made on this answer).
    @Test func anAccountMadeOnATeenAnswerOwesOneDeclaration() {
        let (store, _) = makeStore()
        store.recordAnswer(.teenAdult, adultYearMonth: 202803, adultYearMonthSource: .apple)
        let key = store.answerKey!
        store.bindTeenDeclaration(toUserId: "u1", currentYearMonth: 202612)
        #expect(store.pendingTeenDeclaration(forUserId: "u1") == TeenDeclaration(adultYearMonth: 202803, source: .apple))
        #expect(store.hasComparedTeenAnswer(userId: "u1", answerKey: key))
        // A second bind never replaces the first.
        store.recordAnswer(.teenAdult, adultYearMonth: 202805)
        store.bindTeenDeclaration(toUserId: "u1", currentYearMonth: 202612)
        #expect(store.pendingTeenDeclaration(forUserId: "u1")?.adultYearMonth == 202803)
        store.settleTeenDeclaration(userId: "u1")
        #expect(store.pendingTeenDeclaration(forUserId: "u1") == nil)
    }

    /// Fix 5: the bind runs once per account, ever. An account bound before (an adult
    /// answer then, or declared and settled) is never declared again: a parent's change is
    /// never undone by this phone's old answer.
    @Test func anAccountBoundBeforeIsNeverDeclaredAgain() {
        let (adultFirst, _) = makeStore()
        adultFirst.recordAnswer(.teenAdult)
        adultFirst.bindTeenDeclaration(toUserId: "u1", currentYearMonth: 202612)
        adultFirst.recordAnswer(.teenAdult, adultYearMonth: 202805)
        adultFirst.bindTeenDeclaration(toUserId: "u1", currentYearMonth: 202612)
        #expect(adultFirst.pendingTeenDeclaration(forUserId: "u1") == nil)

        let (declared, _) = makeStore()
        declared.recordAnswer(.teenAdult, adultYearMonth: 202805)
        declared.bindTeenDeclaration(toUserId: "u1", currentYearMonth: 202612)
        declared.settleTeenDeclaration(userId: "u1") // landed; a parent may change it later
        declared.bindTeenDeclaration(toUserId: "u1", currentYearMonth: 202612)
        #expect(declared.pendingTeenDeclaration(forUserId: "u1") == nil)
        // Another new account on the same answer is declared.
        declared.bindTeenDeclaration(toUserId: "u2", currentYearMonth: 202612)
        #expect(declared.pendingTeenDeclaration(forUserId: "u2") == TeenDeclaration(adultYearMonth: 202805, source: .ageScreen))
    }

    /// Fix 1: the server's month taken for the signed-in account never becomes the answer's
    /// month; the answer's own month and source are what a sign-out carries and a new
    /// account declares.
    @Test func aServerReadBetweenTheAnswerAndTheCarryNeverChangesWhatIsDeclared() {
        // A 15-year-old answers on a family iPad signed in to a parent's adult account; the
        // start read takes "no record" for the parent; the teen then makes a new account.
        let (store, _) = makeStore()
        store.recordAnswer(.teenAdult, homeRegionId: "us-ny", adultYearMonth: 202905, adultYearMonthSource: .apple)
        store.recordTakenAdultYearMonth(nil, userId: "parent")
        #expect(store.effectiveAdultYearMonth(currentUserId: "parent") == nil, "the parent's session: an adult")
        #expect(store.adultYearMonth == 202905)
        carryAcrossSignOut(store)
        #expect(store.effectiveAdultYearMonth(currentUserId: "guest") == 202905)
        store.bindTeenDeclaration(toUserId: "guest", currentYearMonth: 202612)
        #expect(store.pendingTeenDeclaration(forUserId: "guest") == TeenDeclaration(adultYearMonth: 202905, source: .apple))

        // The reverse: a teen account restored, a parent answers 40, the read takes the
        // teen's month; the parent's new account declares nothing.
        let (reverse, _) = makeStore()
        reverse.recordAnswer(.teenAdult, homeRegionId: "us-tx")
        reverse.recordTakenAdultYearMonth(202805, userId: "teen")
        #expect(reverse.effectiveAdultYearMonth(currentUserId: "teen") == 202805)
        carryAcrossSignOut(reverse)
        #expect(reverse.adultYearMonth == nil)
        reverse.bindTeenDeclaration(toUserId: "parent-new", currentYearMonth: 202612)
        #expect(reverse.pendingTeenDeclaration(forUserId: "parent-new") == nil)
        #expect(reverse.effectiveAdultYearMonth(currentUserId: "parent-new") == nil)
    }

    @Test func theTakenMonthBelongsToOneAccount() {
        let (store, _) = makeStore()
        store.recordAnswer(.teenAdult, adultYearMonth: 202905)
        #expect(store.takenAdultYearMonth(forUserId: "u1") == nil)
        store.recordTakenAdultYearMonth(202805, userId: "u1")
        #expect(store.takenAdultYearMonth(forUserId: "u1") == .some(202805))
        #expect(store.takenAdultYearMonth(forUserId: "u2") == nil)
        #expect(store.effectiveAdultYearMonth(currentUserId: "u2") == 202905)
        #expect(store.effectiveAdultYearMonth(currentUserId: nil) == 202905)
        #expect(store.adultYearMonthSource == .ageScreen, "the answer's source is untouched")
    }

    /// As `FirebaseAuthService` carries the answer across a sign-out.
    private func carryAcrossSignOut(_ store: AgeGateStore) {
        let answerToCarry = store.category
        let ageOutMarkerToCarry = store.ageOutYearMonth
        let homeRegionToCarry = store.homeRegionId
        let adultMonthToCarry = store.adultYearMonth
        let adultMonthSourceToCarry = store.adultYearMonthSource
        store.clearAnswer()
        if let answerToCarry, !store.isResolved {
            store.recordAnswer(answerToCarry, ageOutYearMonth: ageOutMarkerToCarry, homeRegionId: homeRegionToCarry, adultYearMonth: adultMonthToCarry, adultYearMonthSource: adultMonthSourceToCarry)
        }
    }

    @Test func anAdultOrChildAnswerOwesNoDeclarationButIsMarkedCompared() {
        for answer in [(AgeGateCategory.teenAdult, nil as Int?), (.under13, nil), (.teenAdult, 202611)] {
            let (store, _) = makeStore()
            store.recordAnswer(answer.0, ageOutYearMonth: answer.0 == .under13 ? 202703 : nil, adultYearMonth: answer.1)
            store.bindTeenDeclaration(toUserId: "u1", currentYearMonth: 202612)
            #expect(store.pendingTeenDeclaration(forUserId: "u1") == nil)
            #expect(store.hasComparedTeenAnswer(userId: "u1", answerKey: store.answerKey!))
        }
    }

    @Test func theComparisonIsMarkedPerAnswerAndAccount() {
        let (store, _) = makeStore()
        #expect(!store.hasComparedTeenAnswer(userId: "u1", answerKey: "a"))
        store.markTeenAnswerCompared(userId: "u1", answerKey: "a")
        #expect(store.hasComparedTeenAnswer(userId: "u1", answerKey: "a"))
        #expect(!store.hasComparedTeenAnswer(userId: "u1", answerKey: "b"))
        #expect(!store.hasComparedTeenAnswer(userId: "u2", answerKey: "a"))
        // Review B: marking another account leaves the first one marked.
        store.markTeenAnswerCompared(userId: "u2", answerKey: "b")
        #expect(store.hasComparedTeenAnswer(userId: "u1", answerKey: "a"))
        #expect(store.hasComparedTeenAnswer(userId: "u2", answerKey: "b"))
    }

    /// Review B: the answer's key is its content, so the same answer carried across a
    /// sign-out (re-recorded at a new time) keeps its key; a different answer does not.
    @Test func theAnswerKeySurvivesTheCarry() {
        let (store, _) = makeStore()
        #expect(store.answerKey == nil)
        store.recordAnswer(.teenAdult, homeRegionId: "us-ny", adultYearMonth: 202905, at: Date(timeIntervalSince1970: 1_000))
        let key = store.answerKey
        carryAcrossSignOut(store)
        #expect(store.answerKey == key)
        store.recordAnswer(.teenAdult, homeRegionId: "us-ny")
        #expect(store.answerKey != key)
    }

    /// Review A: the server's month taken for an account goes at every sign-out and
    /// deletion (`clearAnswer`) and at the local purge.
    @Test func theTakenMonthGoesAtSignOut() {
        let (store, defaults) = makeStore()
        store.recordAnswer(.teenAdult, adultYearMonth: 202905)
        store.recordTakenAdultYearMonth(202805, userId: "u1")
        store.clearAnswer()
        #expect(store.takenAdultYearMonth(forUserId: "u1") == nil)
        #expect(defaults.object(forKey: AgeGateStoreKeys.accountAdultYearMonth) == nil)
        #expect(defaults.object(forKey: AgeGateStoreKeys.accountAdultYearMonthUserId) == nil)

        let (purged, purgedDefaults) = makeStore()
        purged.recordTakenAdultYearMonth(nil, userId: "u1")
        purged.clearTakenAdultYearMonth()
        #expect(purged.takenAdultYearMonth(forUserId: "u1") == nil)
        #expect(purgedDefaults.object(forKey: AgeGateStoreKeys.accountAdultYearMonthUserId) == nil)
    }

    @Test func thePurgeRemovesTheTakenMonth() throws {
        let purge = try Self.purgeSource()
        let body = try #require(SessionEndPathPinTests.functionBody(named: "clearUserScopedUserDefaults", in: purge))
        #expect(body.contains("AgeGateStore.shared.clearTakenAdultYearMonth()"))
        #expect(body.contains("LocationSettingsBootstrap.removeStoredValues(in: defaults)"))
    }

    private static func purgeSource() throws -> String {
        try #require(try EgressTripwireTests.appSources()["Services/LocalUserDataPurgeService.swift"])
    }

    /// The carry across a sign-out (as `FirebaseAuthService` does it): read, clear, write back.
    @Test func aCarriedAnswerBringsItsMonthBack() {
        let (store, _) = makeStore()
        store.recordAnswer(.teenAdult, homeRegionId: "us-ny", adultYearMonth: 202803)
        let carried = (store.category, store.ageOutYearMonth, store.homeRegionId, store.adultYearMonth)
        store.clearAnswer()
        #expect(store.adultYearMonth == nil)
        if let answer = carried.0, !store.isResolved {
            store.recordAnswer(answer, ageOutYearMonth: carried.1, homeRegionId: carried.2, adultYearMonth: carried.3)
        }
        #expect(store.category == .teenAdult)
        #expect(store.homeRegionId == "us-ny")
        #expect(store.adultYearMonth == 202803)
    }
}

@MainActor
struct TeenAgeScreenTests {
    /// Asked in 2026-08.
    private func makeViewModel(birthYear: Int, birthMonth: Int, region: String) -> (AgeGateViewModel, AgeGateStore) {
        let suite = "TeenAgeScreenTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = AgeGateStore(defaults: defaults)
        let vm = AgeGateViewModel(
            source: .launch, store: store, analytics: TeenNoAnalytics(),
            currentYear: 2026, currentMonth: 8
        )
        vm.selectedBirthYear = birthYear
        vm.selectedBirthMonth = birthMonth
        if region == HomeRegion.elsewhereId {
            vm.selectedHomeCountry = .elsewhere
        } else {
            let country = PlateRegion.all.first { $0.id == region }!.country
            vm.selectedHomeCountry = .country(country)
            vm.selectedHomeRegionId = region
        }
        return (vm, store)
    }

    @Test func aSixteenYearOldRecordsTheMonthTheyTurnEighteen() {
        let (vm, store) = makeViewModel(birthYear: 2010, birthMonth: 3, region: "us-tx")
        #expect(vm.submit() == true)
        #expect(store.category == .teenAdult)
        #expect(store.adultYearMonth == 202803)
        #expect(store.ageOutYearMonth == nil)
    }

    /// Turning 18 this month: the day is never asked, so still a teen, this month recorded.
    @Test func eighteenThisMonthStillRecordsTheMonth() {
        let (vm, store) = makeViewModel(birthYear: 2008, birthMonth: 8, region: "us-ny")
        #expect(vm.submit() == true)
        #expect(store.adultYearMonth == 202608)
        #expect(TeenSessionPolicy.isTeen(category: store.category, adultYearMonth: store.adultYearMonth, currentYearMonth: 202608))
    }

    @Test func eighteenLastMonthRecordsNoMonth() {
        let (vm, store) = makeViewModel(birthYear: 2008, birthMonth: 7, region: "us-tx")
        #expect(vm.submit() == true)
        #expect(store.category == .teenAdult)
        #expect(store.adultYearMonth == nil)
    }

    @Test func anAdultRecordsNoMonth() {
        let (vm, store) = makeViewModel(birthYear: 1990, birthMonth: 6, region: HomeRegion.elsewhereId)
        #expect(vm.submit() == true)
        #expect(store.category == .teenAdult)
        #expect(store.adultYearMonth == nil)
    }

    /// A 13-year-old from Quebec is a child: the child's month, no teen month.
    @Test func aThirteenYearOldFromQuebecIsAChildWithNoTeenMonth() {
        let (vm, store) = makeViewModel(birthYear: 2013, birthMonth: 6, region: "ca-qc")
        #expect(vm.submit() == true)
        #expect(store.category == .under13)
        #expect(store.ageOutYearMonth == 202706)
        #expect(store.adultYearMonth == nil)
    }

    /// The same birth date in Ontario is a teen.
    @Test func aThirteenYearOldFromOntarioIsATeen() {
        let (vm, store) = makeViewModel(birthYear: 2013, birthMonth: 6, region: "ca-on")
        #expect(vm.submit() == true)
        #expect(store.category == .teenAdult)
        #expect(store.adultYearMonth == 203106)
    }
}

@MainActor
struct TeenAdultMonthWiringPinTests {
    private static func source(_ path: String) throws -> String {
        try #require(try EgressTripwireTests.appSources()[path])
    }

    private static func count(_ needle: String, in text: String) -> Int {
        text.components(separatedBy: needle).count - 1
    }

    /// Every spot in the auth service that carries the age answer across a sign-out reads
    /// the month where it reads the place and passes it back.
    @Test func everyCarryOfTheAnswerCarriesTheMonth() throws {
        let auth = try Self.source("Services/FirebaseAuthService.swift")
        let carries = Self.count("store.recordAnswer(answerToCarry,", in: auth)
        #expect(carries == 4)
        #expect(Self.count(
            "store.recordAnswer(answerToCarry, ageOutYearMonth: ageOutMarkerToCarry, homeRegionId: homeRegionToCarry, adultYearMonth: adultMonthToCarry, adultYearMonthSource: adultMonthSourceToCarry)",
            in: auth
        ) == carries)
        #expect(Self.count("let homeRegionToCarry = store.homeRegionId\n        let adultMonthToCarry = store.adultYearMonth\n        let adultMonthSourceToCarry = store.adultYearMonthSource", in: auth) == 3)
    }

    /// The age screen passes the month with the adult age of the chosen place.
    @Test func theAgeScreenPassesTheMonth() throws {
        let viewModel = try Self.source("ViewModels/AgeGateViewModel.swift")
        let submit = try #require(SessionEndPathPinTests.functionBody(named: "submit", in: viewModel))
        #expect(submit.contains("adultAge: TeenRulesPolicy.adultAge(forHomeRegionId: homeRegionId)"))
        // SRS L125 v2: Apple's cautious month is always later than the pick's (it is
        // asked only when Apple's range lies wholly below the pick), so no `max`; the
        // source travels with it.
        #expect(submit.contains("adultYearMonth: adultYearMonthFromApple ?? (isTeen ? adultYearMonth : nil),"))
        #expect(submit.contains("adultYearMonthSource: adultYearMonthFromApple == nil ? .ageScreen : .apple"))
    }

    /// SRS L125: the quick-start spot that carries the age answer across a sign-out reads
    /// the month with the place and passes it back, like the auth service's carries.
    @Test func theQuickStartCarryCarriesTheMonth() throws {
        let quickStart = try Self.source("Views/Onboarding/QuickSoloStartView.swift")
        let open = try #require(SessionEndPathPinTests.functionBody(named: "openAuthSheet", in: quickStart))
        #expect(open.contains("homeRegionId: AgeGateStore.shared.homeRegionId,\n                        adultYearMonth: AgeGateStore.shared.adultYearMonth"))
        #expect(open.contains("homeRegionId: ageAnswer.homeRegionId,\n                            adultYearMonth: ageAnswer.adultYearMonth"))
        #expect(Self.count("AgeGateStore.shared.recordAnswer(", in: open) == 1)
    }

    /// SRS L125: when Apple's teen range lies wholly below the pick's age, the month is the
    /// latest possible adult month from Apple's range, never earlier than the pick's own.
    @Test func theAgeScreenTakesTheCautiousMonthFromApple() throws {
        let viewModel = try Self.source("ViewModels/AgeGateViewModel.swift")
        let tapped = try #require(SessionEndPathPinTests.functionBody(named: "continueTapped", in: viewModel))
        #expect(tapped.contains("guard picked == .teenAdult else { return submit() }"))
        #expect(tapped.contains("let pickedAge = currentYear - birthYear - (currentMonth <= birthMonth ? 1 : 0)"))
        #expect(tapped.contains("case .teen(let lowerBound, let upperBound) where upperBound < pickedAge:"))
        #expect(tapped.contains("return submit(adultYearMonthFromApple: (currentYear + (adultAge - lowerBound)) * 100 + currentMonth)"))
    }

    /// The current-session rule reads its inputs from the age store.
    @Test func theCurrentRulesReadTheStore() throws {
        let policy = try Self.source("Services/HomeRegionPolicy.swift")
        let now = try #require(SessionEndPathPinTests.functionBody(named: "currentRules", in: policy))
        #expect(now.contains("category: store.category,"))
        // SRS L125 v2: the signed-in account's taken month, else the answer's.
        #expect(now.contains("adultYearMonth: store.effectiveAdultYearMonth(currentUserId: userId),"))
        #expect(now.contains("homeRegionId: store.homeRegionId,"))
    }
}

/// SRS L125: the teen rows of Apple's answer at Continue (owner 2026-12-21: "if apple says
/// otherwise, we go with apple"). The other rows are in AppleAgeCheckTests.
@MainActor
struct TeenAppleAgeTests {
    /// Answers what the test tells it to, and keeps the lines it was asked with.
    @MainActor
    private final class StandInApple: AppleAgeChecking {
        let answer: AppleAgeBand?
        private(set) var askedLines: [[Int]] = []
        init(_ answer: AppleAgeBand?) { self.answer = answer }
        func ageBand(consentAge: Int, adultAge: Int) async -> AppleAgeBand? {
            askedLines.append(AppleAgeRangeReading.ageGates(consentAge: consentAge, adultAge: adultAge))
            return answer
        }
    }

    /// Asked in 2026-08.
    private func make(
        _ apple: StandInApple, birthYear: Int, birthMonth: Int, region: String
    ) -> (AgeGateViewModel, AgeGateStore) {
        let suite = "TeenAppleAgeTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = AgeGateStore(defaults: defaults)
        let vm = AgeGateViewModel(
            source: .launch, store: store, analytics: TeenNoAnalytics(),
            currentYear: 2026, currentMonth: 8, appleAge: apple
        )
        let country = PlateRegion.all.first { $0.id == region }!.country
        vm.selectedHomeCountry = .country(country)
        vm.selectedHomeRegionId = region
        vm.selectedBirthYear = birthYear
        vm.selectedBirthMonth = birthMonth
        return (vm, store)
    }

    /// An adult pick (1990-06) that Apple says is a teen: recorded as a teen with the latest
    /// possible adult month, `(2026 + (18 - lowerBound)) * 100 + 8`.
    @Test(arguments: [
        ("us-tx", AppleAgeBand.teen(lowerBound: 16, upperBound: 17), 202808),
        ("us-tx", AppleAgeBand.teen(lowerBound: 13, upperBound: 15), 203108),
        ("us-tx", AppleAgeBand.teen(lowerBound: 13, upperBound: 17), 203108),
        ("ca-qc", AppleAgeBand.teen(lowerBound: 16, upperBound: 17), 202808),
        ("ca-qc", AppleAgeBand.teen(lowerBound: 14, upperBound: 15), 203008),
    ])
    func anAdultPickThatAppleSaysIsATeenIsATeen(region: String, band: AppleAgeBand, month: Int) async {
        let apple = StandInApple(band)
        let (vm, store) = make(apple, birthYear: 1990, birthMonth: 6, region: region)

        #expect(await vm.continueTapped() == true)

        #expect(store.category == .teenAdult)
        #expect(store.adultYearMonth == month)
        #expect(store.ageOutYearMonth == nil)
        #expect(store.homeRegionId == region)
        #expect(vm.showsBirthDateCheckNotice == false)
        #expect(TeenSessionPolicy.isTeen(category: store.category, adultYearMonth: store.adultYearMonth, currentYearMonth: 202608))
    }

    /// A teen pick of 17 (2009-06) that Apple says is 13 to 15: Apple's range lies wholly
    /// below the pick, so the cautious month from Apple's range, `(2026 + 5) * 100 + 8`,
    /// replaces the pick's own (202706).
    @Test func aTeenPickThatAppleSaysIsYoungerTakesApplesMonth() async {
        let apple = StandInApple(.teen(lowerBound: 13, upperBound: 15))
        let (vm, store) = make(apple, birthYear: 2009, birthMonth: 6, region: "us-tx")

        #expect(await vm.continueTapped() == true)

        #expect(store.category == .teenAdult)
        #expect(store.adultYearMonth == 203108)
    }

    /// The same in Quebec with 14 to 15 against a pick of 16 (2010-03): `(2026 + 4) * 100 + 8`.
    @Test func aQuebecTeenPickThatAppleSaysIsYoungerTakesApplesMonth() async {
        let apple = StandInApple(.teen(lowerBound: 14, upperBound: 15))
        let (vm, store) = make(apple, birthYear: 2010, birthMonth: 3, region: "ca-qc")

        #expect(await vm.continueTapped() == true)

        #expect(store.adultYearMonth == 203008)
    }

    /// A birthday month not yet counted: a pick born 2009-08 is 16 at 2026-08 (the store's
    /// protective rule), inside Apple's 16 to 17, so the pick's month (202708) stands.
    @Test func theBirthdayMonthDoesNotCountAsReached() async {
        let apple = StandInApple(.teen(lowerBound: 16, upperBound: 17))
        let (vm, store) = make(apple, birthYear: 2009, birthMonth: 8, region: "us-tx")
        #expect(await vm.continueTapped() == true)
        #expect(store.adultYearMonth == 202708)

        // Born 2010-08 the pick is 15 at 2026-08; Apple's 13 to 15 holds it, the pick stands.
        let apple2 = StandInApple(.teen(lowerBound: 13, upperBound: 15))
        let (vm2, store2) = make(apple2, birthYear: 2010, birthMonth: 8, region: "us-tx")
        #expect(await vm2.continueTapped() == true)
        #expect(store2.adultYearMonth == 202808)
    }

    /// A teen pick whose age lies inside Apple's range, or below it, or with Apple saying
    /// adult or nothing, keeps the month of the picked date: Apple does not say otherwise.
    @Test(arguments: [
        // 17 (2009-06) inside 16 to 17.
        (2009, 6, AppleAgeBand?.some(.teen(lowerBound: 16, upperBound: 17)), 202706),
        // 14 (2012-06) below 16 to 17: Apple says older.
        (2012, 6, AppleAgeBand?.some(.teen(lowerBound: 16, upperBound: 17)), 203006),
        // 16 (2010-03) inside 13 to 17, and against an adult answer or none.
        (2010, 3, AppleAgeBand?.some(.teen(lowerBound: 13, upperBound: 17)), 202803),
        (2010, 3, AppleAgeBand?.some(.adult), 202803),
        (2010, 3, AppleAgeBand?.none, 202803),
    ])
    func aTeenPickKeepsItsOwnMonth(birthYear: Int, birthMonth: Int, band: AppleAgeBand?, month: Int) async {
        let apple = StandInApple(band)
        let (vm, store) = make(apple, birthYear: birthYear, birthMonth: birthMonth, region: "us-tx")

        #expect(await vm.continueTapped() == true)

        #expect(store.category == .teenAdult)
        #expect(store.adultYearMonth == month)
        #expect(apple.askedLines == [[13, 16, 18]])
    }

    /// A teen pick that Apple says is younger than the consent age is refused, as since
    /// SRS L47. Kept as a guard for the rule above: "Apple younger than the pick" must not
    /// turn this answer into a teen with a cautious month; it stays a refusal, nothing
    /// recorded, the month neither.
    @Test func aTeenPickThatAppleSaysIsAChildIsRefusedNotMadeATeen() async {
        let apple = StandInApple(.youngerThanConsentAge)
        let (vm, store) = make(apple, birthYear: 2010, birthMonth: 3, region: "us-tx")

        #expect(await vm.continueTapped() == false)

        #expect(store.isResolved == false)
        #expect(store.adultYearMonth == nil)
        #expect(vm.selectedBirthYear == nil)
        #expect(vm.selectedBirthMonth == nil)
        #expect(vm.showsBirthDateCheckNotice == true)
    }

    /// A child pick that Apple says is a teen stays a child, with no teen month.
    @Test func aChildPickThatAppleSaysIsATeenStaysAChild() async {
        let apple = StandInApple(.teen(lowerBound: 16, upperBound: 17))
        let (vm, store) = make(apple, birthYear: 2016, birthMonth: 5, region: "us-tx")

        #expect(await vm.continueTapped() == true)

        #expect(store.category == .under13)
        #expect(store.adultYearMonth == nil)
        #expect(store.ageOutYearMonth == 202905)
        #expect(apple.askedLines == [[13, 16, 18]])
    }
}

@MainActor
private final class TeenNoAnalytics: AnalyticsLogging {
    func log(_ event: AnalyticsService.Event) {}
    func setUserProperty(_ value: String?, forName name: String) {}
}
