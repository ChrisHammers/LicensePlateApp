//
//  HomeRegionTests.swift
//  LicensePlateAppTests
//
//  SRS L110 (owner 2026-12-19): the home state or province asked with the age. The place
//  is kept beside the age answer, gives the age line through one table (13 everywhere
//  today), and rides the profile save only when `HomeRegionUploadPolicy` allows it.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct HomeRegionStoreTests {
    private func makeStore() -> AgeGateStore {
        let suite = "HomeRegionStoreTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return AgeGateStore(defaults: defaults)
    }

    @Test func thePlaceIsKeptWithTheAnswerAndTheAnswerDoesNotNeedOne() {
        let store = makeStore()
        #expect(store.homeRegionId == nil)

        store.recordAnswer(.teenAdult, homeRegionId: "us-tx")
        #expect(store.homeRegionId == "us-tx")
        #expect(store.isResolved == true)

        // An answer recorded without the screen (the debug switch, a transfer) has no
        // place and is still an answer.
        let other = makeStore()
        other.recordAnswer(.teenAdult)
        #expect(other.isResolved == true)
        #expect(other.homeRegionId == nil)
    }

    /// Whatever ends the answer removes the place: sign-out and account deletion go
    /// through `clearAnswer`, a parent's correction through its own clear.
    @Test func endingTheAnswerRemovesThePlace() {
        let store = makeStore()
        store.recordAnswer(.teenAdult, homeRegionId: "ca-qc")
        store.clearAnswer()
        #expect(store.category == nil)
        #expect(store.homeRegionId == nil)

        store.recordAnswer(.under13, ageOutYearMonth: 202703, homeRegionId: "mx-nle")
        store.clearUnder13AnswerAfterCorrection()
        #expect(store.category == nil)
        #expect(store.homeRegionId == nil)
    }

    /// The carry across a sign-out: the answer is written back with the place it had.
    @Test func aCarriedAnswerBringsItsPlaceBack() {
        let store = makeStore()
        store.recordAnswer(.teenAdult, homeRegionId: "us-oh")
        let carried = (store.category, store.homeRegionId)
        store.clearAnswer()
        store.recordAnswer(carried.0!, homeRegionId: carried.1)
        #expect(store.category == .teenAdult)
        #expect(store.homeRegionId == "us-oh")
    }

    /// A call without a place keeps the place while the answer stays the same (FR-26's
    /// re-assert has no screen data) and drops it when the answer changes, so a place
    /// never outlives the answer it came with (a child's device set up on an adult's phone).
    @Test func aPlaceNeverOutlivesTheAnswerItCameWith() {
        let store = makeStore()
        store.recordAnswer(.under13, ageOutYearMonth: 202703, homeRegionId: "us-tx")
        store.recordAnswer(.under13)
        #expect(store.homeRegionId == "us-tx")

        let adultPhone = makeStore()
        adultPhone.recordAnswer(.teenAdult, homeRegionId: "us-ca")
        adultPhone.recordAnswer(.under13)
        #expect(adultPhone.category == .under13)
        #expect(adultPhone.homeRegionId == nil)
    }

    /// A device transfer adopts another child's account: the place answered on this phone
    /// is not that child's, whatever answer the phone holds.
    @Test func aTransferDropsThePlaceAnsweredOnThisPhone() {
        let childPhone = makeStore()
        childPhone.recordAnswer(.under13, ageOutYearMonth: 202703, homeRegionId: "mx-nle")
        childPhone.adoptTransferredChildIdentity(userId: "adopted-child")
        #expect(childPhone.category == .under13)
        #expect(childPhone.homeRegionId == nil)

        let parentPhone = makeStore()
        parentPhone.recordAnswer(.teenAdult, homeRegionId: "us-ca")
        parentPhone.adoptTransferredChildIdentity(userId: "adopted-child")
        #expect(parentPhone.category == .under13)
        #expect(parentPhone.homeRegionId == nil)
    }

    /// The protective direction: a later "13 or older" answer is refused over an under-13
    /// answer, and its place is refused with it.
    @Test func aRefusedAnswerDoesNotChangeThePlace() {
        let store = makeStore()
        store.recordAnswer(.under13, ageOutYearMonth: 202703, homeRegionId: "us-tx")
        store.recordAnswer(.teenAdult, homeRegionId: "ca-on")
        #expect(store.category == .under13)
        #expect(store.homeRegionId == "us-tx")
    }
}

@MainActor
struct HomeRegionViewModelTests {
    private func makeViewModel() -> (AgeGateViewModel, AgeGateStore) {
        let suite = "HomeRegionViewModelTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = AgeGateStore(defaults: defaults)
        let vm = AgeGateViewModel(
            source: .launch, store: store, analytics: NoAnalytics(),
            currentYear: 2026, currentMonth: 8
        )
        vm.selectedBirthYear = 1990
        vm.selectedBirthMonth = 6
        return (vm, store)
    }

    @Test func nothingIsChosenAtTheStart() {
        let (vm, _) = makeViewModel()
        #expect(vm.selectedHomeCountry == nil)
        #expect(vm.selectedHomeRegionId == nil)
        #expect(vm.homeRegionOptions.isEmpty)
        #expect(vm.resolvedHomeRegionId == nil)
        #expect(vm.canContinue == false)
    }

    /// The second list is the chosen country's part of the plate list, nothing else.
    @Test func theSecondListIsTheChosenCountrysList() {
        let (vm, _) = makeViewModel()
        for country in PlateRegion.Country.allCases {
            vm.selectedHomeCountry = .country(country)
            let expected = Set(PlateRegion.all.filter { $0.country == country }.map(\.id))
            #expect(!expected.isEmpty)
            #expect(Set(vm.homeRegionOptions.map(\.id)) == expected)
            #expect(vm.homeRegionOptions.count == expected.count)
        }
        vm.selectedHomeCountry = .elsewhere
        #expect(vm.homeRegionOptions.isEmpty)
        // Every country of the plate list is offered.
        #expect(vm.homeCountryOptions == PlateRegion.Country.allCases)
    }

    /// A state chosen under one country cannot be recorded under another.
    @Test func changingTheCountryEmptiesTheStateOrProvince() {
        let (vm, _) = makeViewModel()
        vm.selectedHomeCountry = .country(.unitedStates)
        vm.selectedHomeRegionId = "us-tx"
        #expect(vm.canContinue == true)

        vm.selectedHomeCountry = .country(.canada)
        #expect(vm.selectedHomeRegionId == nil)
        #expect(vm.canContinue == false)
        #expect(vm.submit() == false)

        // Choosing the same country again keeps the choice.
        vm.selectedHomeRegionId = "ca-bc"
        vm.selectedHomeCountry = .country(.canada)
        #expect(vm.selectedHomeRegionId == "ca-bc")
    }

    @Test func onlyTheStateOrProvinceIsRecorded() {
        let (vm, store) = makeViewModel()
        vm.selectedHomeCountry = .country(.mexico)
        vm.selectedHomeRegionId = "mx-nle"
        #expect(vm.submit() == true)
        #expect(store.category == .teenAdult)
        #expect(store.homeRegionId == "mx-nle")
    }

    @Test func somewhereElseNeedsNoSecondChoice() {
        let (vm, store) = makeViewModel()
        vm.selectedHomeCountry = .elsewhere
        #expect(vm.canContinue == true)
        #expect(vm.submit() == true)
        #expect(store.homeRegionId == HomeRegion.elsewhereId)
    }

    /// A child's answer keeps its place too, with the month they reach the line.
    @Test func anUnder13AnswerKeepsItsPlaceAndItsMarker() {
        let (vm, store) = makeViewModel()
        vm.selectedBirthYear = 2016
        vm.selectedBirthMonth = 5
        vm.selectedHomeCountry = .country(.unitedStates)
        vm.selectedHomeRegionId = "us-tx"
        #expect(vm.submit() == true)
        #expect(store.category == .under13)
        #expect(store.ageOutYearMonth == 202905)
        #expect(store.homeRegionId == "us-tx")
    }

    /// SRS L110: a 13-year-old (born 2013-06, asked in 2026-08) who lives in Quebec is
    /// recorded as a child, with the month they turn 14 as the marker.
    @Test func aThirteenYearOldFromQuebecIsRecordedAsAChild() {
        let (vm, store) = makeViewModel()
        vm.selectedBirthYear = 2013
        vm.selectedBirthMonth = 6
        vm.selectedHomeCountry = .country(.canada)
        vm.selectedHomeRegionId = "ca-qc"
        #expect(vm.submit() == true)
        #expect(store.category == .under13)
        #expect(store.ageOutYearMonth == 202706)
        #expect(store.homeRegionId == "ca-qc")
    }

    /// The same birth month and year in another province: 13 or older, and no marker.
    @Test func aThirteenYearOldFromOntarioIsNot() {
        let (vm, store) = makeViewModel()
        vm.selectedBirthYear = 2013
        vm.selectedBirthMonth = 6
        vm.selectedHomeCountry = .country(.canada)
        vm.selectedHomeRegionId = "ca-on"
        #expect(vm.submit() == true)
        #expect(store.category == .teenAdult)
        #expect(store.ageOutYearMonth == nil)
        #expect(store.homeRegionId == "ca-on")
    }

    /// A child under 13 from Quebec gets the Quebec marker too: the month they turn 14.
    @Test func aYoungerChildFromQuebecGetsTheMonthTheyTurnFourteen() {
        let (vm, store) = makeViewModel()
        vm.selectedBirthYear = 2016
        vm.selectedBirthMonth = 5
        vm.selectedHomeCountry = .country(.canada)
        vm.selectedHomeRegionId = "ca-qc"
        #expect(vm.submit() == true)
        #expect(store.category == .under13)
        #expect(store.ageOutYearMonth == 203005)
    }
}

@MainActor
struct AgeLinePolicyTests {
    /// Every place gives 13 except Quebec, which gives 14: no place, "somewhere else", and
    /// every other state or province of the plate list. The table holds that one entry, and
    /// its key is a place of the plate list (a key the age screen can never record would
    /// change nothing).
    @Test func everyPlaceGivesThirteenExceptQuebec() {
        #expect(AgeLinePolicy.defaultAgeLine == 13)
        #expect(AgeLinePolicy.ageLineByHomeRegionId == ["ca-qc": 14])
        #expect(AgeLinePolicy.ageLine(forHomeRegionId: nil) == 13)
        #expect(AgeLinePolicy.ageLine(forHomeRegionId: HomeRegion.elsewhereId) == 13)
        #expect(AgeLinePolicy.ageLine(forHomeRegionId: "no-such-place") == 13)
        #expect(PlateRegion.all.contains { $0.id == "ca-qc" && $0.country == .canada })
        for region in PlateRegion.all {
            #expect(AgeLinePolicy.ageLine(forHomeRegionId: region.id) == (region.id == "ca-qc" ? 14 : 13))
        }
    }

    /// A text about one member shows the line of that member's saved home place; with no
    /// saved place there is no line to show (the text names both numbers).
    @Test func aSavedPlaceGivesTheLineToShowAndNoPlaceGivesNone() {
        #expect(AgeLinePolicy.ageLine(forSavedHomeRegionId: "ca-qc") == 14)
        #expect(AgeLinePolicy.ageLine(forSavedHomeRegionId: "ca-on") == 13)
        #expect(AgeLinePolicy.ageLine(forSavedHomeRegionId: HomeRegion.elsewhereId) == 13)
        #expect(AgeLinePolicy.ageLine(forSavedHomeRegionId: "no-such-place") == 13)
        #expect(AgeLinePolicy.ageLine(forSavedHomeRegionId: nil) == nil)
        #expect(AgeLinePolicy.ageLine(forSavedHomeRegionId: "") == nil)
    }

    /// Quebec at the edges (asked in 2026-08). Born 2012-08: 14 this month, and the birthday
    /// month stays on the protected side. Born 2012-07: 14 last month, no longer a child.
    /// Born 2013-06: 13 years old, a child in Quebec and not in Ontario.
    @Test func theQuebecLineAtItsEdges() {
        func category(_ month: Int, _ year: Int, in place: String) -> AgeGateCategory {
            AgeGateStore.category(
                forBirthMonth: month, birthYear: year, currentMonth: 8, currentYear: 2026,
                ageLine: AgeLinePolicy.ageLine(forHomeRegionId: place)
            )
        }
        #expect(category(8, 2012, in: "ca-qc") == .under13)
        #expect(category(7, 2012, in: "ca-qc") == .teenAdult)
        #expect(category(6, 2013, in: "ca-qc") == .under13)
        #expect(category(6, 2013, in: "ca-on") == .teenAdult)
        // Under 13 is a child in both places.
        #expect(category(6, 2014, in: "ca-qc") == .under13)
        #expect(category(6, 2014, in: "ca-on") == .under13)
    }

    /// The line is an input of the age question, so another line gives another answer:
    /// born 2010-03, asked in 2026-08 (16 years old).
    @Test func theAgeQuestionFollowsTheLineItIsGiven() {
        let thirteen = AgeGateStore.category(forBirthMonth: 3, birthYear: 2010, currentMonth: 8, currentYear: 2026, ageLine: 13)
        let eighteen = AgeGateStore.category(forBirthMonth: 3, birthYear: 2010, currentMonth: 8, currentYear: 2026, ageLine: 18)
        #expect(thirteen == .teenAdult)
        #expect(eighteen == .under13)
        #expect(AgeGateStore.ageOutYearMonth(forBirthMonth: 3, birthYear: 2010, ageLine: 18) == 202803)
        // The birthday month stays on the protected side at any line.
        #expect(AgeGateStore.category(forBirthMonth: 3, birthYear: 2012, currentMonth: 3, currentYear: 2026, ageLine: 14) == .under13)
        #expect(AgeGateStore.category(forBirthMonth: 3, birthYear: 2012, currentMonth: 4, currentYear: 2026, ageLine: 14) == .teenAdult)
    }

    /// Without a line the functions answer as they always did.
    @Test func theDefaultLineIsTheOldBehaviour() {
        #expect(AgeGateStore.ageOutYearMonth(forBirthMonth: 3, birthYear: 2014) == 202703)
        #expect(AgeGateStore.ageOutYearMonth(forBirthMonth: 3, birthYear: 2014)
            == AgeGateStore.ageOutYearMonth(forBirthMonth: 3, birthYear: 2014, ageLine: 13))
        #expect(AgeGateStore.category(forBirthMonth: 3, birthYear: 2014, currentMonth: 3, currentYear: 2027) == .under13)
        #expect(AgeGateStore.category(forBirthMonth: 3, birthYear: 2014, currentMonth: 4, currentYear: 2027) == .teenAdult)
    }
}

@MainActor
struct HomeRegionUploadPolicyTests {
    private func send(
        _ place: String?,
        _ category: AgeGateCategory?,
        _ state: ChildRestrictedModeService.ChildSessionState,
        hold: Bool = false
    ) -> String? {
        HomeRegionUploadPolicy.homeRegionIdToSend(
            homeRegionId: place,
            category: category,
            childSessionState: state,
            isUnder13RetryCooldownHeld: hold
        )
    }

    @Test func noPlaceSendsNothing() {
        #expect(send(nil, .teenAdult, .notChild) == nil)
        #expect(send("", .teenAdult, .notChild) == nil)
        #expect(send(nil, .under13, .consentedChild) == nil)
    }

    /// A guest or a registered player: only for an answer of 13 or older, and not in the
    /// 24 hours after an under-13 answer on this device.
    @Test func aPlayerOfThirteenOrOlderSendsThePlace() {
        #expect(send("us-tx", .teenAdult, .notChild) == "us-tx")
        #expect(send(HomeRegion.elsewhereId, .teenAdult, .notChild) == HomeRegion.elsewhereId)
        #expect(send("us-tx", .teenAdult, .notChild, hold: true) == nil)
        // An under-13 answer over a session that is not (yet) known as a child session.
        #expect(send("us-tx", .under13, .notChild) == nil)
        // No answer on this device (signed in to an existing account).
        #expect(send("us-tx", nil, .notChild) == nil)
    }

    /// Owner 2026-12-19: a child's place goes to the server "like all other data if
    /// consent is given" — never before.
    @Test func aChildSendsThePlaceOnlyOnceConsentIsGiven() {
        #expect(send("us-tx", .under13, .unconsentedChild) == nil)
        #expect(send("us-tx", .teenAdult, .unconsentedChild) == nil)
        #expect(send("us-tx", nil, .unconsentedChild) == nil)
        #expect(send("us-tx", .under13, .unconsentedChild, hold: true) == nil)
        #expect(send("us-tx", .under13, .consentedChild) == "us-tx")
        #expect(send("us-tx", .under13, .consentedChild, hold: true) == "us-tx")
    }
}

/// Source pins for the paths that cannot run without Firebase. Each fails when the pinned
/// line is removed or moved.
@MainActor
struct HomeRegionWiringPinTests {
    private static func source(_ path: String) throws -> String {
        try #require(try EgressTripwireTests.appSources()[path])
    }

    private static func count(_ needle: String, in text: String) -> Int {
        text.components(separatedBy: needle).count - 1
    }

    /// The profile save asks the rule, after the server-owned keys are stripped and before
    /// the write; the payload builder itself never carries the place.
    @Test func theSaveAsksTheRuleBeforeTheWrite() throws {
        let auth = try Self.source("Services/FirebaseAuthService.swift")
        let save = try #require(SessionEndPathPinTests.functionBody(named: "saveUserDataToFirestore", in: auth))
        let strip = try #require(save.range(of: "data[\"createdAt\"] = nil"))
        let ask = try #require(save.range(of: "if let homeRegionId = HomeRegionUploadPolicy.homeRegionIdToSendNow() {"))
        let set = try #require(save.range(of: "data[HomeRegion.profileFieldKey] = homeRegionId"))
        let write = try #require(save.range(of: "try await docRef.setData(data, merge: true)"))
        #expect(strip.lowerBound < ask.lowerBound)
        #expect(ask.lowerBound < set.lowerBound)
        #expect(set.lowerBound < write.lowerBound)

        let payload = try #require(SessionEndPathPinTests.functionBody(named: "firestoreDataFromAppUser", in: auth))
        #expect(!payload.contains("homeRegion"))
        #expect(!payload.contains("HomeRegion"))
    }

    /// The session-start write asks the same rule, so a place that could not go with an
    /// earlier save (consent not yet given, the 24-hour hold, a sign-in to an existing
    /// account) goes up at the next start. It runs behind the holds of `updateLoginTracking`.
    @Test func theSessionStartWriteAsksTheSameRule() throws {
        let auth = try Self.source("Services/FirebaseAuthService.swift")
        let login = try #require(SessionEndPathPinTests.functionBody(named: "updateLoginTimestampsInFirestore", in: auth))
        let ask = try #require(login.range(of: "if let homeRegionId = HomeRegionUploadPolicy.homeRegionIdToSendNow() {"))
        let set = try #require(login.range(of: "data[HomeRegion.profileFieldKey] = homeRegionId"))
        let write = try #require(login.range(of: "setData(data, merge: true)"))
        #expect(ask.lowerBound < set.lowerBound)
        #expect(set.lowerBound < write.lowerBound)

        let tracking = try #require(SessionEndPathPinTests.functionBody(named: "updateLoginTracking", in: auth))
        let held = try #require(tracking.range(of: "UnconsentedChildCloudWritePolicy.isWriteHeld("))
        let call = try #require(tracking.range(of: "try await updateLoginTimestampsInFirestore(userId: firebaseUID, loginDate: loginDate)"))
        #expect(held.lowerBound < call.lowerBound)
        #expect(tracking.contains("if isOnline, ageGateAllowsWrite, let firebaseUID = user.firebaseUID {"))
    }

    /// The rule for the current session reads its four inputs from the two stores.
    @Test func theRuleReadsItsInputsFromTheStores() throws {
        let policy = try Self.source("Services/HomeRegionPolicy.swift")
        let now = try #require(SessionEndPathPinTests.functionBody(named: "homeRegionIdToSendNow", in: policy))
        #expect(now.contains("homeRegionId: AgeGateStore.shared.homeRegionId,"))
        #expect(now.contains("category: AgeGateStore.shared.category,"))
        #expect(now.contains("childSessionState: ChildRestrictedModeService.shared.childSessionState,"))
        #expect(now.contains("isUnder13RetryCooldownHeld: AgeGateStore.shared.isUnder13RetryCooldownHeld()"))
    }

    /// The place is written to a record in exactly two spots (the profile save and the
    /// session-start write), both behind the rule, and its key is named once.
    @Test func noOtherCodeWritesThePlace() throws {
        var writes: [String] = []
        var literals: [String] = []
        for (path, text) in try EgressTripwireTests.appSources() {
            for line in text.components(separatedBy: .newlines) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("//") { continue }
                if trimmed.contains("[HomeRegion.profileFieldKey] =") { writes.append("\(path): \(trimmed)") }
                if trimmed.contains("\"homeRegion\"") { literals.append("\(path): \(trimmed)") }
            }
        }
        #expect(writes.sorted() == [
            "Services/FirebaseAuthService.swift: data[HomeRegion.profileFieldKey] = homeRegionId",
            "Services/FirebaseAuthService.swift: data[HomeRegion.profileFieldKey] = homeRegionId",
        ])
        #expect(literals == ["Services/HomeRegionPolicy.swift: static let profileFieldKey = \"homeRegion\""])
    }

    /// The age question passes the line of the chosen place to both of its uses.
    @Test func theAgeQuestionUsesTheLineOfTheChosenPlace() throws {
        let viewModel = try Self.source("ViewModels/AgeGateViewModel.swift")
        let submit = try #require(SessionEndPathPinTests.functionBody(named: "submit", in: viewModel))
        #expect(submit.contains("let ageLine = AgeLinePolicy.ageLine(forHomeRegionId: homeRegionId)"))
        #expect(Self.count("ageLine: ageLine", in: submit) == 2)
        #expect(submit.contains("homeRegionId: homeRegionId"))
    }

    /// SRS L110: a text about one member gets that member's line. The member rows, the
    /// correction dialog and the marking sheet take it from the member's saved home place;
    /// the parent's review takes it from the server's inventory. Before consent no text
    /// takes one: the approval sheet passes no line and reads no place.
    @Test func theMembersLineReachesEveryTextAboutThatMember() throws {
        let settings = try Self.source("Views/Family/FamilySettings.swift")
        #expect(Self.count("ageLine: viewModel.memberAgeLine(memberId: member.userId)", in: settings) == 1)
        #expect(Self.count("viewModel.memberAgeLine(memberId: $0.memberUserId)", in: settings) == 1)
        // Three: the "Mark as a child" sheet's subject and its consent block, and (SRS L125 v2)
        // the "Set as a Wayfinder" sheet, whose "They turned %d" reason names a child member's line.
        #expect(Self.count("viewModel.memberAgeLine(memberId: target.memberUserId)", in: settings) == 3)

        let model = try Self.source("ViewModels/FamilySettingsViewModel.swift")
        #expect(model.contains("for userId in userIds where self.canManageChildStatus(memberId: userId) {"))
        #expect(model.contains("let homeRegionId = await self.userRepository.fetchHomeRegionId(userId: userId)"))
        #expect(model.contains("self.homeRegionIdByMemberId[userId] = homeRegionId"))
        #expect(model.contains("AgeLinePolicy.ageLine(forSavedHomeRegionId: homeRegionIdByMemberId[memberId])"))

        let review = try Self.source("Views/Family/FamilyChildPrivacyView.swift")
        #expect(Self.count("ageLine: viewModel.childAgeLine", in: review) == 3)
        #expect(Self.count("ageLine: AgeLinePolicy.ageLine(forSavedHomeRegionId: profile.homeRegionId)", in: review) == 1)

        let approvals = try Self.source("Views/Family/FamilyPendingApprovals.swift")
        #expect(!approvals.contains("memberAgeLine"))
        #expect(!approvals.contains("fetchHomeRegionId"))
        // The one reader of another player's place is the member refresh of the settings sheet.
        let repository = try Self.source("Repositories/UserRepository.swift")
        #expect(Self.count("func fetchHomeRegionId(userId: String) async -> String?", in: repository) == 1)
    }

    /// Every spot that carries the age answer across a sign-out carries its place.
    @Test func everyCarryOfTheAnswerCarriesThePlace() throws {
        let auth = try Self.source("Services/FirebaseAuthService.swift")
        #expect(Self.count("store.recordAnswer(answerToCarry, ageOutYearMonth: ageOutMarkerToCarry", in: auth) == 4)
        #expect(Self.count(
            "store.recordAnswer(answerToCarry, ageOutYearMonth: ageOutMarkerToCarry, homeRegionId: homeRegionToCarry",
            in: auth
        ) == 4)
        #expect(Self.count("let homeRegionToCarry = store.homeRegionId", in: auth) == 3)

        let quickStart = try Self.source("Views/Onboarding/QuickSoloStartView.swift")
        #expect(quickStart.contains("homeRegionId: AgeGateStore.shared.homeRegionId"))
        #expect(quickStart.contains("homeRegionId: ageAnswer.homeRegionId"))
    }

    /// All four rows of the age card (month, year, country, state or province) use the row
    /// that wraps and grows. A row with the system menu picker does not grow with its text:
    /// at the largest text size the text ran over the rows around it. No row uses it.
    @Test func everyRowOfTheAgeCardWrapsAndGrows() throws {
        let view = try Self.source("Views/Onboarding/AgeGateView.swift")
        #expect(Self.count("menuRow(\n", in: view) == 4)
        #expect(!view.contains(".pickerStyle(.menu)"))
        #expect(Self.count(".pickerStyle(.inline)", in: view) == 1)
    }

    /// One layout for the whole card (owner 2026-12-20: "either all are stacked or a row"):
    /// the row helper decides by the text size alone, never by what fits in one row.
    @Test func theAgeCardHasOneLayoutForAllRows() throws {
        let view = try Self.source("Views/Onboarding/AgeGateView.swift")
        #expect(!view.contains("ViewThatFits"))
        #expect(Self.count("if dynamicTypeSize.isAccessibilitySize {", in: view) == 1)
    }

    /// The parent's review screen shows the saved home state through the one shown-name
    /// rule. (No test draws the screen; the export and the parsing have their own tests.)
    @Test func theParentsReviewShowsTheHomeState() throws {
        let view = try Self.source("Views/Family/FamilyChildPrivacyView.swift")
        #expect(Self.count("if let homeRegionId = profile.homeRegionId {", in: view) == 1)
        #expect(Self.count("\"family.child.inventory.home_region\",", in: view) == 1)
        #expect(Self.count("HomeRegion.displayName(forId: homeRegionId)", in: view) == 1)
    }

    /// The shown name of a saved place: a region's own name, "Somewhere else" for the
    /// place outside the three countries, and an unknown id as it is.
    @Test func theShownNameOfASavedPlace() {
        #expect(HomeRegion.displayName(forId: "ca-nl") == PlateRegion.displayName(forId: "ca-nl"))
        #expect(HomeRegion.displayName(forId: "ca-nl") != "ca-nl")
        #expect(HomeRegion.displayName(forId: HomeRegion.elsewhereId) == "age_gate.country_elsewhere".localized)
        #expect(HomeRegion.displayName(forId: HomeRegion.elsewhereId) != HomeRegion.elsewhereId)
        #expect(HomeRegion.displayName(forId: "zz-unknown") == "zz-unknown")
    }

    /// The analytics event of the age screen carries the source only.
    @Test func theAgeScreenEventsCarryNoPlace() throws {
        let viewModel = try Self.source("ViewModels/AgeGateViewModel.swift")
        #expect(viewModel.contains("analytics.log(.ageGateCompleted(source: source.rawValue))"))
        #expect(Self.count("analytics.log(", in: viewModel) == 2)
    }
}

/// SRS L110 (way A): a text about one member shows that member's age line, or names both
/// numbers when the line is not known. The choice lives in `AgeLinePolicy.memberText` only.
@MainActor
struct MemberAgeLineTextTests {
    /// The keys with a form for the member's line, each with its `.not_known` twin.
    static let keysWithALine = [
        "family.child.age_out_label_required", "family.child.manage_mark",
        "family.child.set_sheet_subject", "family.child.manage_clear_hint",
        "family.child.correction_dialog_message", "family.child.correction_reason.child_turned_13",
        "family.child.privacy_status_child", "family.child.inventory.age_out",
        "family.child.consent_age_out",
    ]

    @Test func aLineOf14Shows14AndNever13() {
        let text = AgeLinePolicy.memberText(
            "family.child.manage_mark", notKnownKey: "family.child.manage_mark.not_known", ageLine: 14
        )
        #expect(text == String(format: "family.child.manage_mark".localized, 14))
        #expect(text.contains("14"))
        #expect(!text.contains("13"))
    }

    @Test func aLineOf13Shows13AndNever14() {
        let text = AgeLinePolicy.memberText(
            "family.child.inventory.age_out", notKnownKey: "family.child.inventory.age_out.not_known", ageLine: 13
        )
        #expect(text.contains("13"))
        #expect(!text.contains("14"))
    }

    @Test func noLineNamesBothNumbers() {
        let text = AgeLinePolicy.memberText(
            "family.child.manage_mark", notKnownKey: "family.child.manage_mark.not_known", ageLine: nil
        )
        #expect(text == "family.child.manage_mark.not_known".localized)
        #expect(text.contains("13") && text.contains("14"))
        #expect(!text.contains("%"))
    }

    /// The line is the last argument: the name and the month keep their places.
    @Test func otherArgumentsComeFirstInBothForms() {
        let marked = AgeLinePolicy.memberText(
            "family.child.set_sheet_subject", notKnownKey: "family.child.set_sheet_subject.not_known",
            ageLine: 14, "Sam"
        )
        #expect(marked.contains("Sam") && marked.contains("14") && !marked.contains("13"))
        let notKnown = AgeLinePolicy.memberText(
            "family.child.set_sheet_subject", notKnownKey: "family.child.set_sheet_subject.not_known",
            ageLine: nil, "Sam"
        )
        #expect(notKnown.contains("Sam") && notKnown.contains("13") && notKnown.contains("14"))
        let month = AgeLinePolicy.memberText(
            "family.child.consent_age_out", notKnownKey: "family.child.consent_age_out.not_known",
            ageLine: 14, "July 2031"
        )
        #expect(month.contains("July 2031") && month.contains("14") && !month.contains("13"))
    }

    /// The reason "They turned 13": the member's line after consent, both numbers at approval.
    /// The value sent to the server stays `child_turned_13`.
    @Test func theTurnedReasonFollowsTheLine() {
        let reason = ChildStatusCorrectionReason.childTurned13
        #expect(reason.rawValue == "child_turned_13")
        #expect(reason.localizedTitle(ageLine: 14).contains("14"))
        #expect(!reason.localizedTitle(ageLine: 14).contains("13"))
        #expect(reason.localizedTitle.contains("13") && reason.localizedTitle.contains("14"))
        let record = ParentalConsentRecord(
            id: "r1", eventType: .corrected, rawEventType: "AUDIT_PARENTAL_CONSENT_CORRECTED",
            createdAt: nil, correctionReason: "child_turned_13", guardianAffirmed: nil,
            expectedAgeOutYearMonth: nil
        )
        #expect(record.localizedCorrectionReason(ageLine: 14) == reason.localizedTitle(ageLine: 14))
        #expect(record.localizedCorrectionReason == reason.localizedTitle)
    }

    /// In every language the form with a line never says 13 and has a number placeholder, and
    /// the "not known" form has no placeholder for the line.
    @Test(arguments: ["en", "es", "fr"])
    func everyLineFormHasAPlaceholderAndEveryNotKnownFormHasNone(language: String) throws {
        for key in Self.keysWithALine {
            let withLine = try ConsentTextBundles.value(for: key, language: language)
            let notKnown = try ConsentTextBundles.value(for: key + ".not_known", language: language)
            #expect(withLine.range(of: #"%(\d\$)?d"#, options: .regularExpression) != nil, "\(language) \(key)")
            #expect(!withLine.contains("13"), "\(language) \(key)")
            #expect(notKnown.range(of: #"%(\d\$)?d"#, options: .regularExpression) == nil, "\(language) \(key).not_known")
        }
    }
}

/// The age screen's texts exist in the three languages (the built app's own bundles).
@MainActor
struct HomeRegionStringsTests {
    @Test(arguments: ["en", "es", "fr"])
    func theNewTextsExist(language: String) throws {
        let bundle = try ConsentTextBundles.bundle(language)
        for key in [
            "age_gate.country_label", "age_gate.country_placeholder", "age_gate.country_elsewhere",
            "age_gate.picker_hint_country", "age_gate.region_label", "age_gate.region_placeholder",
            "age_gate.picker_hint_region", "age_gate.subtitle", "age_gate.privacy_note",
            "age_gate.continue_hint", "family.child.inventory.home_region",
        ] {
            let value = bundle.localizedString(forKey: key, value: "\u{1}missing", table: nil)
            #expect(value != "\u{1}missing", "\(language): \(key)")
            #expect(!value.isEmpty)
        }
    }
}

@MainActor
private final class NoAnalytics: AnalyticsLogging {
    func log(_ event: AnalyticsService.Event) {}
    func setUserProperty(_ value: String?, forName name: String) {}
}
