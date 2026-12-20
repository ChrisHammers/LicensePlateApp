//
//  AgeGateViewModel.swift
//  LicensePlateApp
//
//  COPPA F-6 (FR-27): view model for the neutral age screen. Derives the category
//  from the selected birth year, records ONLY the category + timestamp (D-3), and
//  emits shown/completed funnel analytics — never the answer (SRS §12).
//
//  SRS L110 (owner 2026-12-19): the same screen asks where the player lives. The country
//  only shortens the second list; what is recorded is the state or province.
//
//  SRS L47 (owner 2026-12-19): at Continue, a pick of the age line or older is checked with
//  Apple where an age law applies. Apple's answer is used once and not kept.
//

import Foundation
import Combine

/// Where the age screen was presented from (analytics label only — never joined
/// with the answer). `launch` = quick-start's step before any of its buttons acts; `onboarding` = the
/// legacy onboarding step before account creation; `registration` = a create-account
/// form's in-flow ask.
enum AgeGateSource: String {
    case launch
    case onboarding
    case registration
}

/// SRS L110: the first of the two home-place choices. Not stored.
enum AgeGateHomeCountry: Hashable {
    case country(PlateRegion.Country)
    /// Outside the United States, Canada and Mexico: there is no second list.
    case elsewhere
}

@MainActor
final class AgeGateViewModel: ObservableObject {
    @Published var selectedBirthYear: Int?
    /// FR-55 (v3.7): birth MONTH joins the year for exact-boundary classification.
    /// Same neutrality rules as the year: no default selection, nothing signals a cutoff.
    @Published var selectedBirthMonth: Int?
    /// SRS L110: no default selection, like month and year. Changing it empties the
    /// state or province, which belongs to the country it was chosen under.
    @Published var selectedHomeCountry: AgeGateHomeCountry? {
        didSet {
            if selectedHomeCountry != oldValue { selectedHomeRegionId = nil }
        }
    }
    @Published var selectedHomeRegionId: String?
    /// SRS L47: true while Apple is being asked. The screen takes no input meanwhile.
    @Published private(set) var isCheckingAge = false
    /// SRS L47: shown after Apple's answer contradicted the picked month and year.
    @Published private(set) var showsBirthDateCheckNotice = false

    let source: AgeGateSource
    let yearOptions: [Int]
    let monthOptions = Array(1...12)
    let homeCountryOptions = PlateRegion.Country.allCases

    private let store: AgeGateStore
    private let analytics: AnalyticsLogging
    private let appleAge: AppleAgeChecking
    private let currentYear: Int
    private let currentMonth: Int
    private var didLogShown = false

    init(
        source: AgeGateSource,
        store: AgeGateStore = .shared,
        analytics: AnalyticsLogging = AnalyticsService.shared,
        currentYear: Int = Calendar.current.component(.year, from: .now),
        currentMonth: Int = Calendar.current.component(.month, from: .now),
        appleAge: AppleAgeChecking = AppleAgeRangeChecker()
    ) {
        self.source = source
        self.store = store
        self.analytics = analytics
        self.appleAge = appleAge
        self.currentYear = currentYear
        self.currentMonth = currentMonth
        // Newest first; 102 years covers all plausible answers without implying a target.
        self.yearOptions = Array(((currentYear - 101)...currentYear).reversed())
    }

    var canContinue: Bool {
        selectedBirthYear != nil && selectedBirthMonth != nil && resolvedHomeRegionId != nil
    }

    /// The states or provinces of the chosen country, in the app language's order (the
    /// plate list's own names and order). Empty until a country with a list is chosen.
    var homeRegionOptions: [PlateRegion] {
        guard case .country(let country) = selectedHomeCountry else { return [] }
        return PlateRegion.displayGroupsByCountry.first { $0.country == country }?.regions ?? []
    }

    /// The place the answer records: the chosen state or province, or the fixed value for
    /// a player who lives somewhere else. `nil` until the choice is complete.
    var resolvedHomeRegionId: String? {
        switch selectedHomeCountry {
        case .elsewhere: return HomeRegion.elsewhereId
        case .country: return selectedHomeRegionId
        case nil: return nil
        }
    }

    func countryName(_ country: PlateRegion.Country) -> String {
        country.rawValue.localized
    }

    /// The shown name of the chosen state or province, for VoiceOver.
    var selectedHomeRegionName: String? {
        selectedHomeRegionId.map { PlateRegion.displayName(forId: $0) }
    }

    /// The shown name of the chosen country, for VoiceOver.
    var selectedHomeCountryName: String? {
        switch selectedHomeCountry {
        case .country(let country): return countryName(country)
        case .elsewhere: return "age_gate.country_elsewhere".localized
        case nil: return nil
        }
    }

    /// Localized month name for the picker — shared helper, one implementation.
    func monthName(_ month: Int) -> String {
        LocalizationHelper.monthName(month)
    }

    /// Logs the funnel "shown" event once (screen-shown only — no age data, SRS §12).
    func recordShown() {
        guard !didLogShown else { return }
        didLogShown = true
        analytics.log(.ageGateShown(source: source.rawValue))
    }

    /// The Continue button (SRS L47). A pick of the age line or older is checked with
    /// Apple first; a pick under the line never asks Apple, that player is already a child.
    ///
    /// When Apple says the person is younger than the line, the pick is NOT recorded: month
    /// and year are emptied and a notice asks to check them. A child answer needs the month
    /// the child reaches the line, which only a picked date gives; recorded without it, no
    /// parent could ever approve that child (the server refuses `missing_age_out_marker`).
    /// Any other answer from Apple, or none, leaves the player's own answer to decide.
    ///
    /// - Returns: true when the answer was recorded and the caller may continue.
    func continueTapped() async -> Bool {
        guard !isCheckingAge,
              let birthYear = selectedBirthYear, let birthMonth = selectedBirthMonth,
              let homeRegionId = resolvedHomeRegionId else {
            return false
        }
        let lineForPlace = AgeLinePolicy.ageLine(forHomeRegionId: homeRegionId)
        let picked = AgeGateStore.category(
            forBirthMonth: birthMonth,
            birthYear: birthYear,
            currentMonth: currentMonth,
            currentYear: currentYear,
            ageLine: lineForPlace
        )
        if picked == .teenAdult {
            // Hidden before each question, so a second contradiction shows (and is read
            // out) again.
            showsBirthDateCheckNotice = false
            isCheckingAge = true
            let appleSaysYounger = await appleAge.isYoungerThan(lineForPlace)
            isCheckingAge = false
            // The screen was left while Apple was asked (Back, Cancel): record nothing.
            if Task.isCancelled { return false }
            if appleSaysYounger == true {
                selectedBirthMonth = nil
                selectedBirthYear = nil
                showsBirthDateCheckNotice = true
                return false
            }
        }
        showsBirthDateCheckNotice = false
        return submit()
    }

    /// Derives the category, persists it (birth month and year are discarded — only the
    /// category, timestamp, the home place and, for an under-13 answer, the FR-110 age-out
    /// marker survive), logs "completed" (never the answer or the place), and reports
    /// success so the caller can continue routing.
    func submit() -> Bool {
        guard let birthYear = selectedBirthYear, let birthMonth = selectedBirthMonth,
              let homeRegionId = resolvedHomeRegionId else {
            return false
        }
        // SRS L110: the place counts here, at the answer, and only here — the birth month
        // and year are discarded, so a later change of place could not re-judge the age.
        let ageLine = AgeLinePolicy.ageLine(forHomeRegionId: homeRegionId)
        let category = AgeGateStore.category(
            forBirthMonth: birthMonth,
            birthYear: birthYear,
            currentMonth: currentMonth,
            currentYear: currentYear,
            ageLine: ageLine
        )
        // FR-110(a): the marker is computed here — the one moment the inputs exist —
        // and only an under-13 answer persists it (recordAnswer ignores it otherwise).
        store.recordAnswer(
            category,
            ageOutYearMonth: category == .under13
                ? AgeGateStore.ageOutYearMonth(forBirthMonth: birthMonth, birthYear: birthYear, ageLine: ageLine)
                : nil,
            homeRegionId: homeRegionId
        )
        // COPPA F-9 (FR-46): this answer IS the age resolution. Re-run the one
        // apply-postures routine so the deferred SDK startups are re-evaluated now,
        // rather than waiting for the next identity transition — the flows that answer
        // without immediately provisioning a uid would otherwise stay held. Idempotent,
        // so the provisioning transition that usually follows costs nothing.
        ChildSessionPostureCoordinator.shared.applyPostures(trigger: .ageResolution)
        analytics.log(.ageGateCompleted(source: source.rawValue))
        return true
    }
}
