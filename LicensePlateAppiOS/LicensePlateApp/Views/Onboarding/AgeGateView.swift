//
//  AgeGateView.swift
//  LicensePlateApp
//
//  COPPA F-6 (FR-27 amended): the neutral age screen. Presents a birth-year picker
//  with no visible incentive to answer either way; the year is used only to derive
//  the category and is never stored (D-3). Renders projections only — derivation and
//  persistence live in AgeGateViewModel / AgeGateStore.
//
//  SRS L110 (owner 2026-12-19): the same card asks the home country, then the home state
//  or province. Same neutral shape as month and year: no default selection.
//
//  SRS L47 (owner 2026-12-19): Continue may ask Apple first (the view model decides). While
//  it does, the screen takes no input; a contradiction shows one line above the rows.
//

import SwiftUI

struct AgeGateView: View {
    @StateObject private var viewModel: AgeGateViewModel
    private let onComplete: () -> Void
    /// One layout for all four rows of the card, chosen by the text size.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// SRS L47: the running Continue. Cancelled when the screen goes away, so an answer is
    /// never recorded for a screen the player has left.
    @State private var continueTask: Task<Void, Never>?

    init(source: AgeGateSource, onComplete: @escaping () -> Void) {
        _viewModel = StateObject(wrappedValue: AgeGateViewModel(source: source))
        self.onComplete = onComplete
    }

    /// For previews: a view model already in the state to show.
    init(viewModel: AgeGateViewModel, onComplete: @escaping () -> Void) {
        _viewModel = StateObject(wrappedValue: viewModel)
        self.onComplete = onComplete
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 24) {
                    Image(systemName: "calendar")
                        .font(.system(size: 56))
                        .foregroundStyle(Color.Theme.primaryBlue)
                        .accessibleDecorative()

                    Text("age_gate.title".localized)
                        .font(.system(.largeTitle, design: .rounded))
                        .fontWeight(.bold)
                        .foregroundStyle(Color.Theme.primaryBlue)
                        .multilineTextAlignment(.center)
                        .accessibleHeader("age_gate.title".localized)

                    Text("age_gate.subtitle".localized)
                        .font(.system(.body, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)

                    birthYearCard
                }
                .padding(.vertical, 48)
                .padding(.bottom, 24)
            }

            VStack(spacing: 12) {
                Button {
                    submit()
                } label: {
                    Text("Continue".localized)
                        .font(.system(.body, design: .rounded))
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Capsule().fill(Color.Theme.primaryBlue))
                        .foregroundStyle(.white)
                }
                .accessibleButton(
                    label: "Continue".localized,
                    hint: "age_gate.continue_hint".localized
                )
                .disabled(!viewModel.canContinue || viewModel.isCheckingAge)
                .opacity(viewModel.canContinue && !viewModel.isCheckingAge ? 1 : 0.6)
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .onAppear {
            viewModel.recordShown()
        }
        .onDisappear {
            continueTask?.cancel()
        }
    }

    private var birthYearCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            // SRS L47: Apple's answer did not match the picked month and year. Text and a
            // symbol, never colour alone; read out by VoiceOver when it appears.
            if viewModel.showsBirthDateCheckNotice {
                Label {
                    Text("age_gate.check_birth_date".localized)
                        .font(.system(.subheadline, design: .rounded))
                        .fontWeight(.semibold)
                        .multilineTextAlignment(.leading)
                } icon: {
                    Image(systemName: "exclamationmark.circle.fill")
                        .accessibleDecorative()
                }
                .foregroundStyle(Color.Theme.softBrown)
                .announceToAccessibility("age_gate.check_birth_date".localized)
            }

            // FR-55 (v3.7): month + year, both neutral — no default selection, nothing
            // signals a cutoff. The day is deliberately never asked for (minimization);
            // the residual birthday-month ambiguity classifies protectively in the store.
            menuRow(
                label: "age_gate.month_label".localized,
                value: viewModel.selectedBirthMonth.map { viewModel.monthName($0) }
                    ?? "age_gate.month_placeholder".localized,
                hint: "age_gate.picker_hint_month".localized
            ) {
                Picker("age_gate.month_label".localized, selection: $viewModel.selectedBirthMonth) {
                    Text("age_gate.month_placeholder".localized)
                        .tag(Int?.none)
                    ForEach(viewModel.monthOptions, id: \.self) { month in
                        Text(verbatim: viewModel.monthName(month))
                            .tag(Int?.some(month))
                    }
                }
            }

            menuRow(
                label: "age_gate.year_label".localized,
                value: viewModel.selectedBirthYear.map { String($0) }
                    ?? "age_gate.year_placeholder".localized,
                hint: "age_gate.picker_hint".localized
            ) {
                Picker("age_gate.year_label".localized, selection: $viewModel.selectedBirthYear) {
                    Text("age_gate.year_placeholder".localized)
                        .tag(Int?.none)
                    ForEach(viewModel.yearOptions, id: \.self) { year in
                        Text(verbatim: String(year))
                            .tag(Int?.some(year))
                    }
                }
            }

            menuRow(
                label: "age_gate.country_label".localized,
                value: viewModel.selectedHomeCountryName ?? "age_gate.country_placeholder".localized,
                hint: "age_gate.picker_hint_country".localized
            ) {
                Picker("age_gate.country_label".localized, selection: $viewModel.selectedHomeCountry) {
                    Text("age_gate.country_placeholder".localized)
                        .tag(AgeGateHomeCountry?.none)
                    ForEach(viewModel.homeCountryOptions) { country in
                        Text(verbatim: viewModel.countryName(country))
                            .tag(AgeGateHomeCountry?.some(.country(country)))
                    }
                    Text("age_gate.country_elsewhere".localized)
                        .tag(AgeGateHomeCountry?.some(.elsewhere))
                }
            }

            // Shown once a country with a list is chosen ("Somewhere else" has none).
            if !viewModel.homeRegionOptions.isEmpty {
                menuRow(
                    label: "age_gate.region_label".localized,
                    value: viewModel.selectedHomeRegionName ?? "age_gate.region_placeholder".localized,
                    hint: "age_gate.picker_hint_region".localized
                ) {
                    Picker("age_gate.region_label".localized, selection: $viewModel.selectedHomeRegionId) {
                        Text("age_gate.region_placeholder".localized)
                            .tag(String?.none)
                        ForEach(viewModel.homeRegionOptions) { region in
                            Text(verbatim: region.displayName)
                                .tag(String?.some(region.id))
                        }
                    }
                }
            }

            Text("age_gate.privacy_note".localized)
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(Color.Theme.softBrown)
                .multilineTextAlignment(.leading)
        }
        .padding()
        .background(Color.Theme.cardBackground, in: RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal)
        .disabled(viewModel.isCheckingAge)
    }

    /// A label with its menu of choices; all four rows of the card use it, and all four
    /// take the same layout (owner 2026-12-20: "either all are stacked or a row"): side by
    /// side at the ordinary text sizes, the menu under the label at the accessibility
    /// sizes. Which of the two is used follows the text size only, never the chosen value,
    /// so no row changes sides while the card is filled in. Label and choice are plain
    /// text: they wrap and the row grows, so nothing is cut and no row runs into its
    /// neighbour. A row with the system menu picker does not grow with its text (at the
    /// largest size the text ran over the rows around it), so no row uses it.
    private func menuRow<Options: View>(
        label: String,
        value: String,
        hint: String,
        @ViewBuilder options: () -> Options
    ) -> some View {
        let title = Text(label)
            .font(.system(.body, design: .rounded))
            .fontWeight(.semibold)
            .foregroundStyle(Color.Theme.primaryBlue)
        let menu = Menu {
            options()
                .pickerStyle(.inline)
                .labelsHidden()
        } label: {
            HStack(spacing: 6) {
                Text(verbatim: value)
                    .font(.system(.body))
                    .multilineTextAlignment(.leading)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(.footnote).weight(.medium))
                    .accessibleDecorative()
            }
            .foregroundStyle(Color.Theme.primaryBlue)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
        .accessibilityValue(value)
        .accessibilityHint(hint)
        return Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    title
                    menu
                }
            } else {
                HStack {
                    title
                    Spacer(minLength: 12)
                    // Keeps the value off the card's right edge.
                    menu.padding(.trailing, 12)
                }
            }
        }
    }

    private func submit() {
        continueTask = Task {
            guard await viewModel.continueTapped() else { return }
            FeedbackService.shared.buttonTap()
            onComplete()
        }
    }
}

#Preview("Age gate — light") {
    AgeGateView(source: .launch, onComplete: {})
        .background(Color.Theme.background)
}

#Preview("Age gate — dark") {
    AgeGateView(source: .launch, onComplete: {})
        .background(Color.Theme.background)
        .preferredColorScheme(.dark)
}

#Preview("Age gate — XXL type") {
    AgeGateView(source: .registration, onComplete: {})
        .background(Color.Theme.background)
        .environment(\.dynamicTypeSize, .accessibility3)
}

/// Preview only: Apple "says" the person is younger than the line.
private struct PreviewAppleSaysYounger: AppleAgeChecking {
    func ageBand(consentAge: Int, adultAge: Int) async -> AppleAgeBand? { .youngerThanConsentAge }
}

#Preview("Age gate — birth date check") {
    let viewModel = AgeGateViewModel(source: .launch, appleAge: PreviewAppleSaysYounger())
    viewModel.selectedBirthYear = 1990
    viewModel.selectedBirthMonth = 6
    viewModel.selectedHomeCountry = .elsewhere
    return AgeGateView(viewModel: viewModel, onComplete: {})
        .background(Color.Theme.background)
        .task { _ = await viewModel.continueTapped() }
}
