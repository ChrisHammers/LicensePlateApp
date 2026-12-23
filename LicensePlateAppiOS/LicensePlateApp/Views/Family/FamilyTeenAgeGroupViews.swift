//
//  FamilyTeenAgeGroupViews.swift
//  LicensePlateApp
//
//  SRS L125 v2 (owner 2026-12-22, "Teen should be similar to child, in terms of how it is
//  set"): the parts the approval card and the family settings share for the teen group —
//  the "When they turn 18" month picker, the evidence block for setting a teen as an adult
//  on approval, and the "Set as a teen" sheet. Render only: every value and rule comes from
//  the view models (`FamilyPendingApprovalsViewModel`, `FamilySettingsViewModel`).
//

import SwiftUI

/// "When they turn 18": month and year, the YYYYMM reaching the caller only when both are
/// chosen. Same layout rules as the consent block's age pick (side by side when they fit,
/// stacked at accessibility sizes, a wrapping menu label there).
///
/// Seen on a simulator 2026-12-23: in the "Set as a teen" sheet (a `List`) each menu drew
/// the picker's label beside its value, so the sheet showed two rows both named "When they
/// turn 18" and both saying "Not specified". The labels are hidden (the title above names
/// the pair) and an empty pick says "Month" / "Year", for the eye and for VoiceOver.
struct TeenAdultMonthPicker: View {
    let yearMonth: Int?
    let yearOptions: [Int]
    let onChange: (Int?) -> Void

    @State private var selectedMonth: Int?
    @State private var selectedYear: Int?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var label: String { "family.teen.adult_month_label".localized }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(.footnote, design: .rounded))
                .fontWeight(.semibold)
                .foregroundStyle(Color.Theme.primaryBlue)
                .fixedSize(horizontal: false, vertical: true)
            pickers
        }
        .onAppear {
            selectedMonth = ExpectedAgeOutYearOptions.month(of: yearMonth)
            selectedYear = ExpectedAgeOutYearOptions.year(of: yearMonth)
        }
    }

    @ViewBuilder private var pickers: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                monthPicker
                yearPicker
            }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    monthPicker.fixedSize()
                    yearPicker.fixedSize()
                }
                VStack(alignment: .leading, spacing: 4) {
                    monthPicker
                    yearPicker
                }
            }
        }
    }

    private var monthPicker: some View {
        menuPicker(
            selection: Binding(
                get: { selectedMonth },
                set: {
                    selectedMonth = $0
                    onChange(ExpectedAgeOutYearOptions.compose(month: $0, year: selectedYear))
                }
            ),
            placeholder: "family.teen.adult_month_placeholder".localized,
            valueText: selectedMonth.map { LocalizationHelper.monthName($0) }
                ?? "family.teen.adult_month_placeholder".localized
        ) {
            ForEach(ExpectedAgeOutYearOptions.monthOptions, id: \.self) { month in
                Text(verbatim: LocalizationHelper.monthName(month)).tag(Int?.some(month))
            }
        }
    }

    private var yearPicker: some View {
        menuPicker(
            selection: Binding(
                get: { selectedYear },
                set: {
                    selectedYear = $0
                    onChange(ExpectedAgeOutYearOptions.compose(month: selectedMonth, year: $0))
                }
            ),
            placeholder: "family.teen.adult_year_placeholder".localized,
            valueText: selectedYear.map { String($0) } ?? "family.teen.adult_year_placeholder".localized
        ) {
            ForEach(yearOptions, id: \.self) { year in
                Text(verbatim: String(year)).tag(Int?.some(year))
            }
        }
    }

    private func menuPicker<Options: View>(
        selection: Binding<Int?>,
        placeholder: String,
        valueText: String,
        @ViewBuilder options: () -> Options
    ) -> some View {
        let picker = Picker(label, selection: selection) {
            Text(placeholder).tag(Int?.none)
            options()
        }
        return Group {
            if dynamicTypeSize.isAccessibilitySize {
                Menu {
                    picker
                } label: {
                    Text("\(Text(verbatim: valueText)) \(Image(systemName: "chevron.up.chevron.down"))")
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(label)
                .accessibilityValue(valueText)
            } else {
                // The menu picker reads its own label and its chosen value: a label and a
                // value set here as well made VoiceOver say the title twice, then the
                // value twice (seen in the accessibility tree, 2026-12-23).
                picker
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .frame(minHeight: 44)
            }
        }
        .tint(Color.Theme.primaryBlue)
        .font(.system(.footnote, design: .rounded))
        .accessibilityHint("family.teen.adult_month_hint".localized)
    }
}

/// Approval: a teen requester set as an adult. The same evidence a child's clear carries (a
/// reason and two boxes), with the teen reasons; the guardian sentence is the consent
/// block's own string, kept verbatim like `FamilyChildCorrectionBlock`.
struct FamilyTeenCorrectionBlock: View {
    let draft: TeenCorrectionDraft
    let onReasonChange: (TeenStatusCorrectionReason?) -> Void
    let onStatusAcknowledgedChange: (Bool) -> Void
    let onGuardianAffirmedChange: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("family.teen.correction_section_title".localized)
                .font(.system(.subheadline, design: .rounded))
                .fontWeight(.semibold)
                .foregroundStyle(Color.Theme.primaryBlue)
                .accessibleHeader("family.teen.correction_section_title".localized)

            Text("family.teen.correction_section_body".localized)
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(Color.Theme.softBrown)
                .fixedSize(horizontal: false, vertical: true)

            Picker(
                "family.child.correction_reason_label".localized,
                selection: Binding<TeenStatusCorrectionReason?>(
                    get: { draft.reason },
                    set: { onReasonChange($0) }
                )
            ) {
                Text("family.child.correction_reason_none".localized)
                    .tag(TeenStatusCorrectionReason?.none)
                ForEach(TeenStatusCorrectionReason.allCases) { reason in
                    Text(reason.localizedTitle).tag(TeenStatusCorrectionReason?.some(reason))
                }
            }
            .pickerStyle(.menu)
            .tint(Color.Theme.primaryBlue)
            .font(.system(.footnote, design: .rounded))
            .frame(minHeight: 44)
            .accessibilityLabel("family.child.correction_reason_label".localized)
            .accessibilityValue(draft.reason?.localizedTitle ?? "family.child.correction_reason_none".localized)
            .accessibilityHint("family.child.correction_reason_hint".localized)

            ChildConsentCheckbox(
                title: "family.teen.correction_ack".localized,
                isOn: draft.statusAcknowledged,
                accessibilityHint: "family.teen.correction_ack_hint".localized,
                onChange: onStatusAcknowledgedChange
            )

            ChildConsentCheckbox(
                title: "family.teen.guardian_affirmation".localized,
                isOn: draft.guardianAffirmed,
                accessibilityHint: "family.teen.guardian_affirmation_hint".localized,
                onChange: onGuardianAffirmedChange
            )
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.Theme.primaryBlue.opacity(0.06))
        )
    }
}

/// Family settings: "Set as a teen". For a child it is the child correction, so it asks the
/// correction's reason too; for an adult only the month.
struct FamilySetTeenSheet: View {
    let target: FamilyChildMemberTarget
    /// The member is a child now: the reason is asked.
    let isChild: Bool
    /// SRS L110: the member's age line for "They turned %d"; nil names both numbers.
    let ageLine: Int?
    let reason: ChildStatusCorrectionReason?
    let adultYearMonth: Int?
    let yearOptions: [Int]
    let canSave: Bool
    let isSaving: Bool
    let onReasonChange: (ChildStatusCorrectionReason?) -> Void
    let onAdultYearMonthChange: (Int?) -> Void
    let onCancel: () -> Void
    let onSave: () -> Void

    var body: some View {
        NavigationStack {
            AppBackgroundView {
                List {
                    Section {
                        Text("family.teen.set_sheet_subject".localized(target.displayName))
                            .font(.system(.subheadline, design: .rounded))
                            .foregroundStyle(Color.Theme.primaryBlue)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("family.teen.set_sheet_applies".localized(target.displayName))
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(Color.Theme.softBrown)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .listRowBackground(Color.Theme.cardBackground)

                    if isChild {
                        Section {
                            Picker(
                                "family.child.correction_reason_label".localized,
                                selection: Binding<ChildStatusCorrectionReason?>(
                                    get: { reason },
                                    set: { onReasonChange($0) }
                                )
                            ) {
                                Text("family.child.correction_reason_none".localized)
                                    .tag(ChildStatusCorrectionReason?.none)
                                ForEach(ChildStatusCorrectionReason.allCases) { option in
                                    Text(option.localizedTitle(ageLine: ageLine))
                                        .tag(ChildStatusCorrectionReason?.some(option))
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(Color.Theme.primaryBlue)
                            .frame(minHeight: 44)
                            .accessibilityValue(
                                reason?.localizedTitle(ageLine: ageLine)
                                    ?? "family.child.correction_reason_none".localized
                            )
                            .accessibilityHint("family.teen.reason_hint".localized)
                        }
                        .listRowBackground(Color.Theme.cardBackground)
                    }

                    Section {
                        TeenAdultMonthPicker(
                            yearMonth: adultYearMonth,
                            yearOptions: yearOptions,
                            onChange: onAdultYearMonthChange
                        )
                    }
                    .listRowBackground(Color.Theme.cardBackground)
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("family.age_group.set_teen".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel".localized, action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save".localized, action: onSave)
                        .disabled(!canSave || isSaving)
                        .accessibleButton(
                            label: "Save".localized,
                            hint: canSave ? nil : "family.teen.save_blocked_hint".localized
                        )
                }
            }
        }
    }
}

#Preview("Teen month picker") {
    List {
        TeenAdultMonthPicker(yearMonth: nil, yearOptions: Array(2026...2032), onChange: { _ in })
        TeenAdultMonthPicker(yearMonth: 202_905, yearOptions: Array(2026...2032), onChange: { _ in })
    }
}

#Preview("Teen month picker, largest text") {
    List {
        TeenAdultMonthPicker(yearMonth: 202_905, yearOptions: Array(2026...2032), onChange: { _ in })
    }
    .environment(\.dynamicTypeSize, .accessibility5)
}

#Preview("Teen correction block") {
    ScrollView {
        FamilyTeenCorrectionBlock(
            draft: TeenCorrectionDraft(reason: .teenTurned18, statusAcknowledged: true),
            onReasonChange: { _ in },
            onStatusAcknowledgedChange: { _ in },
            onGuardianAffirmedChange: { _ in }
        )
        .padding()
    }
}

#Preview("Teen correction block, dark, large text") {
    ScrollView {
        FamilyTeenCorrectionBlock(
            draft: TeenCorrectionDraft(),
            onReasonChange: { _ in },
            onStatusAcknowledgedChange: { _ in },
            onGuardianAffirmedChange: { _ in }
        )
        .padding()
    }
    .preferredColorScheme(.dark)
    .environment(\.dynamicTypeSize, .accessibility2)
}

#Preview("Set as a teen — a child") {
    FamilySetTeenSheet(
        target: FamilyChildMemberTarget(memberUserId: "c1", displayName: "Sam"),
        isChild: true,
        ageLine: 13,
        reason: .childTurned13,
        adultYearMonth: nil,
        yearOptions: Array(2026...2032),
        canSave: false,
        isSaving: false,
        onReasonChange: { _ in },
        onAdultYearMonthChange: { _ in },
        onCancel: {},
        onSave: {}
    )
}

#Preview("Set as a teen — an adult, dark") {
    FamilySetTeenSheet(
        target: FamilyChildMemberTarget(memberUserId: "a1", displayName: "Alex"),
        isChild: false,
        ageLine: nil,
        reason: nil,
        adultYearMonth: 202_905,
        yearOptions: Array(2026...2032),
        canSave: true,
        isSaving: false,
        onReasonChange: { _ in },
        onAdultYearMonthChange: { _ in },
        onCancel: {},
        onSave: {}
    )
    .preferredColorScheme(.dark)
}
