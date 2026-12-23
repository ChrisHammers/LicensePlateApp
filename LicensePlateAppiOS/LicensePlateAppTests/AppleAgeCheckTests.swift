//
//  AppleAgeCheckTests.swift
//  LicensePlateAppTests
//
//  SRS L47 (owner 2026-12-19): Apple's age answer on the age screen. At Continue a pick of
//  the age line or older is checked with Apple; "younger" refuses the pick and asks again;
//  anything else leaves the player's own answer to decide. Apple itself is never called in
//  these tests: the view model takes a stand-in.
//
//  SRS L125 (owner 2026-12-21): every pick is checked, a child pick too, with three lines;
//  the child answer always stands. The teen rows are in TeenAccountTests (TeenAppleAgeTests).
//

import Foundation
import Testing
@testable import LicensePlateApp

/// A stand-in for Apple: answers what the test tells it to, and counts the questions.
@MainActor
private final class StandInAppleAge: AppleAgeChecking {
    var answer: AppleAgeBand?
    /// The lines of each question, as the real check passes them to Apple.
    private(set) var askedLines: [[Int]] = []
    /// When set, the question waits until the test lets it go.
    var holdsAnswer = false
    private var waiting: CheckedContinuation<Void, Never>?

    init(answer: AppleAgeBand?) { self.answer = answer }

    func ageBand(consentAge: Int, adultAge: Int) async -> AppleAgeBand? {
        askedLines.append(AppleAgeRangeReading.ageGates(consentAge: consentAge, adultAge: adultAge))
        // A second question while one waits is answered at once, so a missing busy guard
        // shows up as two questions, not as a test that never ends.
        if holdsAnswer, waiting == nil {
            await withCheckedContinuation { waiting = $0 }
        }
        return answer
    }

    func release() {
        waiting?.resume()
        waiting = nil
    }
}

@MainActor
private final class EventSpy: AnalyticsLogging {
    var names: [String] = []
    func log(_ event: AnalyticsService.Event) { names.append(event.name) }
    func setUserProperty(_ value: String?, forName name: String) {}
}

@MainActor
struct AppleAgeOnTheAgeScreenTests {
    private static let texas = [13, 16, 18]
    private static let quebec = [14, 16, 18]

    private func make(
        apple: StandInAppleAge,
        spy: EventSpy? = nil
    ) -> (AgeGateViewModel, AgeGateStore) {
        let spy = spy ?? EventSpy()
        let suite = "AppleAgeOnTheAgeScreenTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = AgeGateStore(defaults: defaults)
        let vm = AgeGateViewModel(
            source: .launch, store: store, analytics: spy,
            currentYear: 2026, currentMonth: 8, appleAge: apple
        )
        vm.selectedHomeCountry = .country(.unitedStates)
        vm.selectedHomeRegionId = "us-tx"
        return (vm, store)
    }

    private func pickAdult(_ vm: AgeGateViewModel) {
        vm.selectedBirthYear = 1990
        vm.selectedBirthMonth = 6
    }

    private func pickChild(_ vm: AgeGateViewModel) {
        vm.selectedBirthYear = 2016
        vm.selectedBirthMonth = 5
    }

    /// Apple says younger than the line, the pick says 13 or older: nothing is recorded,
    /// month and year are emptied, the place stays, the notice shows.
    @Test func aPickThatAppleContradictsIsRefusedAndAskedAgain() async {
        let apple = StandInAppleAge(answer: .youngerThanConsentAge)
        let spy = EventSpy()
        let (vm, store) = make(apple: apple, spy: spy)
        pickAdult(vm)

        #expect(await vm.continueTapped() == false)

        #expect(store.isResolved == false)
        #expect(store.category == nil)
        #expect(store.homeRegionId == nil)
        #expect(vm.selectedBirthYear == nil)
        #expect(vm.selectedBirthMonth == nil)
        #expect(vm.selectedHomeRegionId == "us-tx")
        #expect(vm.showsBirthDateCheckNotice == true)
        #expect(vm.isCheckingAge == false)
        #expect(vm.canContinue == false)
        #expect(apple.askedLines == [Self.texas])
        // Nothing about the refusal is logged.
        #expect(spy.names.isEmpty)
    }

    /// After the refusal the child picks a real date: Apple is asked again (and says younger
    /// again), and it goes the child way as always, with the month they reach the line.
    @Test func afterTheRefusalAnUnder13PickGoesTheChildWay() async {
        let apple = StandInAppleAge(answer: .youngerThanConsentAge)
        let (vm, store) = make(apple: apple)
        pickAdult(vm)
        #expect(await vm.continueTapped() == false)

        pickChild(vm)
        #expect(await vm.continueTapped() == true)

        #expect(store.category == .under13)
        #expect(store.ageOutYearMonth == 202905)
        #expect(store.hasPendingChildDeclaration == true)
        #expect(store.homeRegionId == "us-tx")
        #expect(vm.showsBirthDateCheckNotice == false)
        #expect(apple.askedLines == [Self.texas, Self.texas])
    }

    /// After the refusal another pick of 13 or older is asked again and refused again.
    @Test func anotherOlderPickIsCheckedAgain() async {
        let apple = StandInAppleAge(answer: .youngerThanConsentAge)
        let (vm, store) = make(apple: apple)
        pickAdult(vm)
        #expect(await vm.continueTapped() == false)
        vm.selectedBirthYear = 1985
        vm.selectedBirthMonth = 1
        #expect(await vm.continueTapped() == false)
        #expect(store.isResolved == false)
        #expect(apple.askedLines == [Self.texas, Self.texas])
        #expect(vm.showsBirthDateCheckNotice == true)
    }

    /// SRS L125: a pick under the line asks Apple too (the law wants the request), and
    /// whatever Apple says, the player's own child answer stands.
    @Test(arguments: [
        AppleAgeBand?.some(.youngerThanConsentAge), .some(.teen(lowerBound: 13, upperBound: 15)),
        .some(.teen(lowerBound: 16, upperBound: 17)), .some(.adult), .none,
    ])
    func anUnder13PickAsksAppleAndStaysAChild(appleAnswer: AppleAgeBand?) async {
        let apple = StandInAppleAge(answer: appleAnswer)
        let (vm, store) = make(apple: apple)
        pickChild(vm)

        #expect(await vm.continueTapped() == true)

        #expect(apple.askedLines == [Self.texas])
        #expect(store.category == .under13)
        #expect(store.ageOutYearMonth == 202905)
        #expect(store.adultYearMonth == nil)
        #expect(store.hasPendingChildDeclaration == true)
        #expect(vm.showsBirthDateCheckNotice == false)
    }

    /// SRS L110, SRS L125: Apple is asked with the lines of the chosen place. For Quebec
    /// that is 14, 16 and 18.
    @Test func aQuebecPickAsksAppleWithFourteen() async {
        let apple = StandInAppleAge(answer: .adult)
        let (vm, store) = make(apple: apple)
        vm.selectedHomeCountry = .country(.canada)
        vm.selectedHomeRegionId = "ca-qc"
        pickAdult(vm)

        #expect(await vm.continueTapped() == true)

        #expect(apple.askedLines == [Self.quebec])
        #expect(store.category == .teenAdult)
        #expect(store.homeRegionId == "ca-qc")
    }

    /// A 13-year-old from Quebec (born 2013-06, asked in 2026-08) is under the Quebec line:
    /// Apple is asked with 14, 16 and 18, and even when it says a teen the player stays a
    /// child with the month they turn 14.
    @Test func aThirteenYearOldFromQuebecAsksAppleAndStaysAChild() async {
        let apple = StandInAppleAge(answer: .teen(lowerBound: 13, upperBound: 15))
        let (vm, store) = make(apple: apple)
        vm.selectedHomeCountry = .country(.canada)
        vm.selectedHomeRegionId = "ca-qc"
        vm.selectedBirthYear = 2013
        vm.selectedBirthMonth = 6

        #expect(await vm.continueTapped() == true)

        #expect(apple.askedLines == [Self.quebec])
        #expect(store.category == .under13)
        #expect(store.ageOutYearMonth == 202706)
        #expect(store.adultYearMonth == nil)
        #expect(store.hasPendingChildDeclaration == true)
    }

    /// An adult pick that Apple confirms as an adult, or no answer (older iOS, no age law
    /// here, declined, an error, too slow, a range across a line): the player's own answer
    /// decides, as before, and no teen month is recorded.
    @Test(arguments: [AppleAgeBand?.some(.adult), AppleAgeBand?.none])
    func anyOtherAnswerLeavesThePlayersAnswerToDecide(appleAnswer: AppleAgeBand?) async {
        let apple = StandInAppleAge(answer: appleAnswer)
        let spy = EventSpy()
        let (vm, store) = make(apple: apple, spy: spy)
        pickAdult(vm)

        #expect(await vm.continueTapped() == true)

        #expect(store.category == .teenAdult)
        #expect(store.homeRegionId == "us-tx")
        #expect(store.ageOutYearMonth == nil)
        #expect(store.adultYearMonth == nil)
        #expect(vm.showsBirthDateCheckNotice == false)
        #expect(apple.askedLines == [Self.texas])
        #expect(spy.names == ["age_gate_completed"])
    }

    /// Nothing is asked, and nothing recorded, while a choice is missing.
    @Test func anIncompleteScreenAsksNothing() async {
        let apple = StandInAppleAge(answer: .youngerThanConsentAge)
        let (vm, store) = make(apple: apple)
        vm.selectedBirthYear = 1990
        #expect(await vm.continueTapped() == false)
        pickAdult(vm)
        vm.selectedHomeCountry = .country(.canada)
        #expect(await vm.continueTapped() == false)
        #expect(apple.askedLines.isEmpty)
        #expect(store.isResolved == false)
        #expect(vm.showsBirthDateCheckNotice == false)
    }

    /// The screen is left while Apple is being asked (Back, Cancel): nothing is recorded,
    /// whatever Apple then answers.
    @Test(.timeLimit(.minutes(1)), arguments: [
        AppleAgeBand?.some(.adult), .some(.youngerThanConsentAge), .some(.teen(lowerBound: 16, upperBound: 17)), .none,
    ])
    func leavingTheScreenWhileAppleIsAskedRecordsNothing(appleAnswer: AppleAgeBand?) async {
        let apple = StandInAppleAge(answer: appleAnswer)
        apple.holdsAnswer = true
        let spy = EventSpy()
        let (vm, store) = make(apple: apple, spy: spy)
        pickAdult(vm)

        let running = Task { await vm.continueTapped() }
        while apple.askedLines.isEmpty { await Task.yield() }
        running.cancel()
        apple.release()

        #expect(await running.value == false)
        #expect(store.isResolved == false)
        #expect(store.homeRegionId == nil)
        #expect(vm.isCheckingAge == false)
        #expect(vm.showsBirthDateCheckNotice == false)
        // The picks stay as they were: the player may come back and continue.
        #expect(vm.selectedBirthYear == 1990)
        #expect(vm.selectedBirthMonth == 6)
        #expect(spy.names.isEmpty)
    }

    /// A second contradiction hides the notice while Apple is asked and shows it again,
    /// so it is read out again.
    @Test(.timeLimit(.minutes(1)))
    func theNoticeLeavesWhileAppleIsAskedAgain() async {
        let apple = StandInAppleAge(answer: .youngerThanConsentAge)
        let (vm, _) = make(apple: apple)
        pickAdult(vm)
        #expect(await vm.continueTapped() == false)
        #expect(vm.showsBirthDateCheckNotice == true)

        pickAdult(vm)
        apple.holdsAnswer = true
        let second = Task { await vm.continueTapped() }
        while apple.askedLines.count < 2 { await Task.yield() }
        #expect(vm.showsBirthDateCheckNotice == false)
        apple.release()
        #expect(await second.value == false)
        #expect(vm.showsBirthDateCheckNotice == true)
    }

    /// While Apple is being asked the screen is busy, and a second Continue does nothing.
    @Test(.timeLimit(.minutes(1)))
    func aSecondContinueWhileAppleIsAskedDoesNothing() async {
        let apple = StandInAppleAge(answer: nil)
        apple.holdsAnswer = true
        let (vm, store) = make(apple: apple)
        pickAdult(vm)

        let first = Task { await vm.continueTapped() }
        // Let the first Continue reach Apple.
        while apple.askedLines.isEmpty { await Task.yield() }
        #expect(vm.isCheckingAge == true)
        #expect(await vm.continueTapped() == false)
        #expect(apple.askedLines == [Self.texas])
        #expect(store.isResolved == false)

        apple.release()
        #expect(await first.value == true)
        #expect(vm.isCheckingAge == false)
        #expect(store.category == .teenAdult)
    }

    /// The plain `submit()` still records the player's own answer without Apple (the
    /// debug and test paths, and the last step of Continue).
    @Test func submitItselfDoesNotAskApple() {
        let apple = StandInAppleAge(answer: .youngerThanConsentAge)
        let (vm, store) = make(apple: apple)
        pickAdult(vm)
        #expect(vm.submit() == true)
        #expect(apple.askedLines.isEmpty)
        #expect(store.category == .teenAdult)
    }
}

@MainActor
struct AppleAgeRangeReadingTests {
    private static func band(_ consentAge: Int, _ lowerBound: Int?, _ upperBound: Int?) -> AppleAgeBand? {
        AppleAgeRangeReading.band(consentAge: consentAge, adultAge: 18, lowerBound: lowerBound, upperBound: upperBound)
    }

    /// SRS L125: Apple's range against a consent age of 13 and the adult age of 18. The upper
    /// end is the oldest age in the range.
    @Test func theRangeIsReadAgainstTheLinesOfThirteen() {
        // Under 13: the range ends at 12.
        #expect(Self.band(13, nil, 12) == .youngerThanConsentAge)
        #expect(Self.band(13, 0, 12) == .youngerThanConsentAge)
        // A teen: the range lies wholly in 13 to 17.
        #expect(Self.band(13, 13, 15) == .teen(lowerBound: 13, upperBound: 15))
        #expect(Self.band(13, 16, 17) == .teen(lowerBound: 16, upperBound: 17))
        #expect(Self.band(13, 13, 17) == .teen(lowerBound: 13, upperBound: 17))
        // An adult: the range starts at 18 or above.
        #expect(Self.band(13, 18, nil) == .adult)
        #expect(Self.band(13, 21, 30) == .adult)
        // No ends, or a range across a line: no answer.
        #expect(Self.band(13, nil, nil) == nil)
        #expect(Self.band(13, 10, 15) == nil)
        #expect(Self.band(13, nil, 13) == nil)
        #expect(Self.band(13, nil, 17) == nil)
        #expect(Self.band(13, 13, nil) == nil)
        #expect(Self.band(13, 16, nil) == nil)
        #expect(Self.band(13, 17, 18) == nil)
    }

    /// The same against a consent age of 14 (Quebec).
    @Test func theRangeIsReadAgainstTheLinesOfFourteen() {
        #expect(Self.band(14, nil, 13) == .youngerThanConsentAge)
        #expect(Self.band(14, 0, 12) == .youngerThanConsentAge)
        // 13 to 15 spans the Quebec line: no answer.
        #expect(Self.band(14, 13, 15) == nil)
        #expect(Self.band(14, 14, 15) == .teen(lowerBound: 14, upperBound: 15))
        #expect(Self.band(14, 16, 17) == .teen(lowerBound: 16, upperBound: 17))
        #expect(Self.band(14, 18, nil) == .adult)
        #expect(Self.band(14, nil, nil) == nil)
        #expect(Self.band(14, nil, 14) == nil)
        #expect(Self.band(14, 16, nil) == nil)
    }

    /// The lines Apple is asked with: the consent age of the place, 16 and the adult age.
    @Test func theLinesAppleIsAskedWith() {
        func gates(_ place: String) -> [Int] {
            AppleAgeRangeReading.ageGates(
                consentAge: AgeLinePolicy.ageLine(forHomeRegionId: place),
                adultAge: TeenRulesPolicy.adultAge(forHomeRegionId: place)
            )
        }
        #expect(gates("us-tx") == [13, 16, 18])
        #expect(gates("ca-qc") == [14, 16, 18])
        #expect(gates(HomeRegion.elsewhereId) == [13, 16, 18])
        // A line that repeats is asked once; the lines go lowest first.
        #expect(AppleAgeRangeReading.ageGates(consentAge: 16, adultAge: 18) == [16, 18])
        #expect(AppleAgeRangeReading.ageGates(consentAge: 18, adultAge: 16) == [16, 18])
    }
}

@MainActor
struct AppleAgeAnswerTimeLimitTests {
    @Test func anAnswerInTimeIsReturned() async {
        let answer = await AppleAgeAnswerTimeLimit.first(within: .seconds(5)) { true }
        #expect(answer == true)
        let none = await AppleAgeAnswerTimeLimit.first(within: .seconds(5)) { nil }
        #expect(none == nil)
    }

    /// A call that has no answer in time gives none, and the screen moves on.
    @Test func aSlowAnswerIsDropped() async {
        let started = ContinuousClock.now
        let answer = await AppleAgeAnswerTimeLimit.first(within: .milliseconds(80)) {
            try? await Task.sleep(for: .seconds(3))
            return true
        }
        #expect(answer == nil)
        #expect(ContinuousClock.now - started < .seconds(2))
    }

    /// Apple's silent first question has a short limit; its own sheet has none.
    @Test func theSilentQuestionHasAShortLimit() {
        #expect(AppleAgeRangeChecker.eligibilityTimeLimit == .seconds(5))
    }
}

/// Source pins for what cannot run without Apple. Each fails when the pinned line goes.
@MainActor
struct AppleAgeWiringPinTests {
    private static func source(_ path: String) throws -> String {
        try #require(try EgressTripwireTests.appSources()[path])
    }

    /// Apple's framework is touched only on iOS 26.2 or later (never for an iPad app on
    /// Apple Vision Pro), and the age is asked only where Apple says an age law applies.
    /// The silent first question has the time limit; Apple's own sheet has none.
    @Test func appleIsAskedOnlyWhereAnAgeLawApplies() throws {
        let check = try Self.source("Services/AppleAgeCheck.swift")
        let available = try #require(check.range(of: "guard #available(iOS 26.2, *) else { return nil }"))
        let vision = try #require(check.range(of: "if ProcessInfo.processInfo.isiOSAppOnVision { return nil }"))
        let limited = try #require(check.range(of: "await AppleAgeAnswerTimeLimit.first(within: Self.eligibilityTimeLimit) {"))
        let lawApplies = try #require(check.range(of: "guard anAgeLawApplies == true else { return nil }"))
        let ask = try #require(check.range(of: "return await DeclaredAgeRangeBridge.ageBand(consentAge: consentAge, adultAge: adultAge)"))
        #expect(available.lowerBound < vision.lowerBound)
        #expect(vision.lowerBound < limited.lowerBound)
        #expect(limited.lowerBound < lawApplies.lowerBound)
        #expect(lawApplies.lowerBound < ask.lowerBound)
        #expect(check.contains("try? await AgeRangeService.shared.isEligibleForAgeFeatures"))
        // SRS L125: the three lines of the place, in Apple's one request.
        #expect(check.contains("let gates = AppleAgeRangeReading.ageGates(consentAge: consentAge, adultAge: adultAge)"))
        #expect(check.contains("try await AgeRangeService.shared.requestAgeRange(\n                ageGates: first,\n                gates.count > 1 ? gates[1] : nil,\n                gates.count > 2 ? gates[2] : nil,\n                in: presenter"))
        #expect(check.contains("case .declinedSharing:"))
        // One time limit in the file, and it is not around Apple's sheet.
        #expect(check.components(separatedBy: "AppleAgeAnswerTimeLimit.first(within:").count - 1 == 1)
    }

    /// Nothing Apple returns is stored, sent or logged: the file has no store, no
    /// database, no analytics, no log; no other app file touches Apple's framework; and
    /// in the view model Apple's answer is read in one place and kept nowhere.
    @Test func applesAnswerGoesNowhere() throws {
        let check = try Self.source("Services/AppleAgeCheck.swift")
        for needle in [
            "UserDefaults", "AgeGateStore", "Firestore", "analytics", "Analytics",
            "print(", "debugPrint(", "dump(", "NSLog", "os_log", "Logger",
        ] {
            #expect(!check.contains(needle), "AppleAgeCheck.swift mentions \(needle)")
        }
        let users = try EgressTripwireTests.appSources()
            .filter { $0.value.contains("import DeclaredAgeRange") || $0.value.contains("AgeRangeService") }
            .map(\.key)
        #expect(users == ["Services/AppleAgeCheck.swift"])

        let viewModel = try Self.source("ViewModels/AgeGateViewModel.swift")
        let uses = viewModel.components(separatedBy: .newlines).filter { $0.contains("appleBand") }
        #expect(uses.map { $0.trimmingCharacters(in: .whitespaces) } == [
            "let appleBand = await appleAge.ageBand(consentAge: lineForPlace, adultAge: adultAge)",
            "switch appleBand {",
        ])
        // SRS L125: the ends of Apple's range are used in one comparison and one sum, the
        // app's own month.
        let boundUses = viewModel.components(separatedBy: .newlines).filter {
            $0.contains("lowerBound") || $0.contains("upperBound")
        }
        #expect(boundUses.map { $0.trimmingCharacters(in: .whitespaces) } == [
            "case .teen(let lowerBound, let upperBound) where upperBound < pickedAge:",
            "return submit(adultYearMonthFromApple: (currentYear + (adultAge - lowerBound)) * 100 + currentMonth)",
        ])
    }

    /// The screen's Continue goes through the check, and takes no input while it runs.
    @Test func theScreenContinuesThroughTheCheck() throws {
        let view = try Self.source("Views/Onboarding/AgeGateView.swift")
        #expect(view.contains("guard await viewModel.continueTapped() else { return }"))
        // The running Continue is kept and cancelled when the screen goes away.
        #expect(view.contains("continueTask = Task {"))
        #expect(view.contains(".onDisappear {\n            continueTask?.cancel()"))
        #expect(!view.contains("viewModel.submit()"))
        #expect(view.contains(".disabled(!viewModel.canContinue || viewModel.isCheckingAge)"))
        #expect(view.contains(".disabled(viewModel.isCheckingAge)"))
        #expect(view.contains("if viewModel.showsBirthDateCheckNotice {"))
        #expect(view.contains(".announceToAccessibility(\"age_gate.check_birth_date\".localized)"))
    }

    /// The app declares the capability Apple asks for.
    @Test func theAppDeclaresTheCapability() throws {
        let url = EgressTripwireTests.appDir.appendingPathComponent("LicensePlateApp.entitlements")
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        let entitlements = try #require(plist as? [String: Any])
        #expect(entitlements["com.apple.developer.declared-age-range"] as? Bool == true)
    }

    @Test(arguments: ["en", "es", "fr"])
    func theNoticeTextExists(language: String) throws {
        let bundle = try ConsentTextBundles.bundle(language)
        let value = bundle.localizedString(forKey: "age_gate.check_birth_date", value: "\u{1}missing", table: nil)
        #expect(value != "\u{1}missing")
        #expect(!value.isEmpty)
    }
}
