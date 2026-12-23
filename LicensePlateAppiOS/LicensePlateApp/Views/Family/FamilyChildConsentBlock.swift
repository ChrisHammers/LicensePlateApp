//
//  FamilyChildConsentBlock.swift
//  LicensePlateApp
//
//  COPPA F-8 (FR-1/FR-2/FR-31): the parental-consent capture shown wherever a manager
//  marks someone as a child — the approval flow (`FamilyPendingApprovals`) and the
//  post-hoc control (`FamilySettings`). ONE block so the wording, the acknowledgment
//  pair, and the affirmation sentence can never drift between the two surfaces.
//
//  This view renders and reports; it holds no rules. The owning view model decides
//  whether the declaration is complete (`ChildApprovalPolicy` / `ChildConsentDraft`),
//  and the server re-checks both acknowledgments regardless.
//
//  The guardian affirmation sentence is CONSENT EVIDENCE. Its wording is versioned
//  server-side (`AFFIRMATION_VERSION` in `childAccountCore.ts`); any edit to
//  `family.child.guardian_affirmation` in ANY locale must bump that constant in the
//  same commit.
//
//  F-21 (FR-65 / FR-103): the scope cards, the full-policy links line and the consent
//  checkbox are also consent evidence, versioned by `CONSENT_TEXT_VERSION`; the approve
//  and Mark-as-a-child payloads send the version this build shows.
//

import SwiftUI

struct FamilyChildConsentBlock: View {
    /// Which consent path this is: approving a join request, or marking an existing
    /// member as a child. It picks the core card's required-reason line and whether the
    /// turns-13 attestation is required.
    let kind: ConsentScopeCardPolicy.ApprovalKind
    /// SRS L110: when marking an existing member, that member's age line from their saved
    /// home place; `nil` (not known, and always on the join path) names both numbers.
    var memberAgeLine: Int? = nil
    let draft: ChildConsentDraft
    let yearOptions: [Int]
    let onConsentAcknowledgedChange: (Bool) -> Void
    let onGuardianAffirmedChange: (Bool) -> Void
    let onExpectedAgeOutYearMonthChange: (Int?) -> Void

    /// Owner ruling 2026-08-28: required in the mark-existing-member-as-child context,
    /// where the attestation is the only possible age-out source and the server refuses
    /// without it — the label drops "(optional)" and the confirm gate
    /// (`isCompleteForMemberFlag`) requires the pick. On the join path the gate-derived
    /// marker exists, so it stays optional.
    private var attestationRequired: Bool { kind == .memberFlag }

    private var ageOutLabel: String {
        attestationRequired
            ? AgeLinePolicy.memberText(
                "family.child.age_out_label_required",
                notKnownKey: "family.child.age_out_label_required.not_known",
                ageLine: memberAgeLine
            )
            : "family.child.age_out_label".localized
    }

    /// The caption under the pick. Seen on a simulator 2026-12-23: it said "Optional." also
    /// in "Mark as a child", where the pick is required (the server refuses without it).
    private var ageOutHint: String {
        attestationRequired
            ? "family.child.age_out_hint_required".localized
            : "family.child.age_out_hint".localized
    }

    /// The document a parent tapped through to, presented over this block so consent is
    /// never abandoned to go read it.
    @State private var presentedPolicy: PresentedPolicy?

    /// Partial month/year selections while the parent is mid-pick; the composed YYYYMM
    /// reaches the draft only when both halves exist (and clears when either clears).
    @State private var selectedMonth: Int?
    @State private var selectedYear: Int?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var monthSelection: Binding<Int?> {
        Binding(
            get: { selectedMonth },
            set: { newValue in
                selectedMonth = newValue
                onExpectedAgeOutYearMonthChange(
                    ExpectedAgeOutYearOptions.compose(month: newValue, year: selectedYear)
                )
            }
        )
    }

    private var yearSelection: Binding<Int?> {
        Binding(
            get: { selectedYear },
            set: { newValue in
                selectedYear = newValue
                onExpectedAgeOutYearMonthChange(
                    ExpectedAgeOutYearOptions.compose(month: selectedMonth, year: newValue)
                )
            }
        )
    }

    /// The full-policy links line with its two citations rendered as links. The markdown
    /// is parsed at runtime (the string is already localized, so `LocalizedStringKey`'s
    /// markdown handling is not usable here); a malformed translation degrades to plain
    /// text rather than losing the copy.
    private var fullPolicyLinks: AttributedString {
        let raw = ConsentScopeCardPolicy.fullPolicyLinksKey.localized
        return (try? AttributedString(
            markdown: raw,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(raw)
    }

    /// Up to the default text size, side by side exactly as before. Above it, side by side
    /// only when both pickers fit on one line at their natural width; stacked otherwise. A
    /// menu picker whose value wraps keeps one line's height and draws over the caption
    /// below, so the choice is made on fit, not only on the text size.
    @ViewBuilder private var agePickers: some View {
        let stacked = VStack(alignment: .leading, spacing: 4) {
            monthPicker
            yearPicker
        }
        if dynamicTypeSize <= .large {
            HStack(spacing: 12) {
                monthPicker
                yearPicker
            }
        } else if dynamicTypeSize.isAccessibilitySize {
            stacked
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    monthPicker.fixedSize()
                    yearPicker.fixedSize()
                }
                stacked
            }
        }
    }

    private var monthPicker: some View {
        agePicker(
            selection: monthSelection,
            placeholder: "family.child.age_out_month_placeholder".localized,
            valueText: selectedMonth.map { LocalizationHelper.monthName($0) }
                ?? "family.child.age_out_month_placeholder".localized
        ) {
            ForEach(ExpectedAgeOutYearOptions.monthOptions, id: \.self) { month in
                Text(verbatim: LocalizationHelper.monthName(month))
                    .tag(Int?.some(month))
            }
        }
    }

    private var yearPicker: some View {
        agePicker(
            selection: yearSelection,
            placeholder: "family.child.age_out_year_placeholder".localized,
            valueText: selectedYear.map { String($0) }
                ?? "family.child.age_out_year_placeholder".localized
        ) {
            ForEach(yearOptions, id: \.self) { year in
                Text(verbatim: String(year)).tag(Int?.some(year))
            }
        }
    }

    /// One half of the turns-13 pick. At accessibility text sizes the system menu picker
    /// draws its value on a single line and clips it, so the same picker is hosted in a
    /// `Menu` whose label wraps with the text (the chevron flows inline, taking no column).
    ///
    /// Seen on a simulator 2026-12-23: both halves said "Not specified", so nothing told
    /// the month from the year, and in a `List` row each menu drew the picker's label
    /// beside its value, so the title stood three times. An empty pick now says "Month" /
    /// "Year" (the same names the teen's pick uses), for the eye and for VoiceOver, and
    /// choosing it clears the pair; the labels are hidden (the title above names the pair).
    private func agePicker<Options: View>(
        selection: Binding<Int?>,
        placeholder: String,
        valueText: String,
        @ViewBuilder options: () -> Options
    ) -> some View {
        let picker = Picker(ageOutLabel, selection: selection) {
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
                .accessibilityLabel(ageOutLabel)
                .accessibilityValue(valueText)
            } else {
                // The menu picker reads its own label and its chosen value: a label and a
                // value set here as well made VoiceOver say the title twice, then the
                // value twice (seen in the accessibility tree, 2026-12-23).
                picker
                    .labelsHidden()
            }
        }
        .font(.system(.footnote, design: .rounded))
        .accessibilityHint(ageOutHint)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("family.child.consent_section_title".localized)
                .font(.system(.subheadline, design: .rounded))
                .fontWeight(.semibold)
                .foregroundStyle(Color.Theme.primaryBlue)
                .accessibleHeader("family.child.consent_section_title".localized)

            Text(ConsentScopeCardPolicy.sectionTitleKey.localized)
                .font(.system(.subheadline, design: .rounded))
                .fontWeight(.semibold)
                .foregroundStyle(Color.Theme.primaryBlue)
                .fixedSize(horizontal: false, vertical: true)
                .accessibleHeader(ConsentScopeCardPolicy.sectionTitleKey.localized)

            Text(ConsentScopeCardPolicy.sectionIntroKey.localized)
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(Color.Theme.softBrown)
                .fixedSize(horizontal: false, vertical: true)

            ConsentScopeCardList(mode: .approval(kind: kind))

            Text(fullPolicyLinks)
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(Color.Theme.softBrown)
                .tint(Color.Theme.primaryBlue)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHint("family.child.policy_links_hint".localized)

            ChildConsentCheckbox(
                title: "family.child.consent_ack".localized,
                isOn: draft.consentAcknowledged,
                accessibilityHint: "family.child.consent_ack_hint".localized,
                onChange: onConsentAcknowledgedChange
            )

            ChildConsentCheckbox(
                title: "family.child.guardian_affirmation".localized,
                isOn: draft.guardianAffirmed,
                accessibilityHint: "family.child.guardian_affirmation_hint".localized,
                onChange: onGuardianAffirmedChange
            )

            VStack(alignment: .leading, spacing: 4) {
                // Owner ruling 2026-08-27: full MONTH + YEAR ("since we track that").
                // Two pickers compose one YYYYMM value; the draft holds `nil` until both
                // are chosen, and choosing "Month" or "Year" (the empty pick) clears the pair.
                Text(ageOutLabel)
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(Color.Theme.primaryBlue)

                // Side by side when they fit; stacked otherwise, where two menus in one row
                // would squeeze their values into fragments that overrun the caption below.
                agePickers

                Text(ageOutHint)
                    .font(.system(.caption2, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true)
            }
        }
        // Always our full natural height. Both hosts put this whole block in ONE List row;
        // at large text sizes the row offered it less height than it needs, and the stack
        // absorbed the shortfall by squeezing the Family play card, whose text then drew
        // over its own policy button and out past the card (T5, 2026-11-19).
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
        .onAppear {
            selectedMonth = ExpectedAgeOutYearOptions.month(of: draft.expectedAgeOutYearMonth)
            selectedYear = ExpectedAgeOutYearOptions.year(of: draft.expectedAgeOutYearMonth)
        }
        // Intercept our own citation and scope-card links; anything else goes to the
        // system unchanged.
        .environment(\.openURL, OpenURLAction { url in
            guard let policy = PresentedPolicy.from(url: url) else { return .systemAction }
            presentedPolicy = policy
            return .handled
        })
        .sheet(item: $presentedPolicy) { policy in
            // Same presentation the onboarding disclaimer uses; the documents own their
            // own Done button and dismiss themselves.
            NavigationStack {
                switch policy {
                case .document(.termsOfService):
                    TermsView(scrollToSectionTitle: TermsView.childEligibilitySectionTitle)
                case .document(.privacyPolicy):
                    PrivacyView(scrollToSectionTitle: PrivacyView.childrenSectionTitle)
                case .privacySubsection(let anchor):
                    PrivacyView(scrollToAnchor: anchor)
                }
            }
        }
    }
}

/// What the consent block's sheet shows: a whole cited document (the links line), or the
/// Privacy Policy opened at one scope's section 12 subsection (a card's policy link).
private enum PresentedPolicy: Identifiable {
    case document(ChildConsentPolicyLink)
    case privacySubsection(ConsentScopePolicyAnchor)

    var id: String {
        switch self {
        case .document(let link): return link.rawValue
        case .privacySubsection(let anchor): return anchor.rawValue
        }
    }

    static func from(url: URL) -> PresentedPolicy? {
        if let link = ChildConsentPolicyLink.from(url: url) { return .document(link) }
        if let anchor = ConsentScopePolicyAnchor.from(url: url) { return .privacySubsection(anchor) }
        return nil
    }
}

/// Checkbox row: icon + text, tappable as one control, state exposed to VoiceOver as a
/// value (never color alone).
/// SRS L125 v2: also used by `FamilyTeenCorrectionBlock`.
struct ChildConsentCheckbox: View {
    let title: String
    let isOn: Bool
    let accessibilityHint: String
    let onChange: (Bool) -> Void

    /// 18pt at the default text size, growing with the text beside it.
    @ScaledMetric(relativeTo: .footnote) private var glyphSize: CGFloat = 18

    var body: some View {
        Button {
            onChange(!isOn)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: isOn ? "checkmark.square.fill" : "square")
                    .font(.system(size: glyphSize))
                    .foregroundStyle(isOn ? Color.Theme.primaryBlue : Color.Theme.softBrown)
                Text(title)
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(Color.Theme.primaryBlue)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44, alignment: .center)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "family.child.a11y.checked".localized : "family.child.a11y.unchecked".localized)
        .accessibilityHint(accessibilityHint)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

/// COPPA FR-66(b): the evidence a manager must supply to CLEAR an existing child flag while
/// approving a re-admission.
///
/// It lives beside the consent block, and reuses its checkbox row, because the two are the
/// same kind of moment: a consent-affecting declaration that the server records and requires
/// proof of. Before FR-66(b) the clear branch asked for nothing at all, which made "not a
/// child" the cheapest possible answer on the one screen where it should be the most
/// expensive. The guardian sentence is the SAME localized string the consent block uses
/// (`family.child.guardian_affirmation`), deliberately: it is the same attestation, it is
/// pinned by `AFFIRMATION_VERSION`, and reusing it verbatim keeps that lock intact.
struct FamilyChildCorrectionBlock: View {
    let draft: ChildCorrectionDraft
    let onReasonChange: (ChildStatusCorrectionReason?) -> Void
    let onStatusAcknowledgedChange: (Bool) -> Void
    let onGuardianAffirmedChange: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("family.child.correction_section_title".localized)
                .font(.system(.subheadline, design: .rounded))
                .fontWeight(.semibold)
                .foregroundStyle(Color.Theme.primaryBlue)
                .accessibleHeader("family.child.correction_section_title".localized)

            Text("family.child.correction_section_body".localized)
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(Color.Theme.softBrown)
                .fixedSize(horizontal: false, vertical: true)

            Picker(
                "family.child.correction_reason_label".localized,
                selection: Binding<ChildStatusCorrectionReason?>(
                    get: { draft.reason },
                    set: { onReasonChange($0) }
                )
            ) {
                Text("family.child.correction_reason_none".localized)
                    .tag(ChildStatusCorrectionReason?.none)
                ForEach(ChildStatusCorrectionReason.allCases) { reason in
                    Text(reason.localizedTitle).tag(ChildStatusCorrectionReason?.some(reason))
                }
            }
            .pickerStyle(.menu)
            .tint(Color.Theme.primaryBlue)
            .font(.system(.footnote, design: .rounded))
            .frame(minHeight: 44)
            .accessibilityLabel("family.child.correction_reason_label".localized)
            .accessibilityValue(
                draft.reason?.localizedTitle ?? "family.child.correction_reason_none".localized
            )
            .accessibilityHint("family.child.correction_reason_hint".localized)

            ChildConsentCheckbox(
                title: "family.child.correction_ack".localized,
                isOn: draft.statusAcknowledged,
                accessibilityHint: "family.child.correction_ack_hint".localized,
                onChange: onStatusAcknowledgedChange
            )

            ChildConsentCheckbox(
                title: "family.child.guardian_affirmation".localized,
                isOn: draft.guardianAffirmed,
                accessibilityHint: "family.child.guardian_affirmation_hint".localized,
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

#Preview("Correction block — empty") {
    FamilyChildCorrectionBlock(
        draft: ChildCorrectionDraft(),
        onReasonChange: { _ in },
        onStatusAcknowledgedChange: { _ in },
        onGuardianAffirmedChange: { _ in }
    )
    .padding()
}

#Preview("Correction block — complete, dark") {
    FamilyChildCorrectionBlock(
        draft: ChildCorrectionDraft(
            reason: .childTurned13,
            statusAcknowledged: true,
            guardianAffirmed: true
        ),
        onReasonChange: { _ in },
        onStatusAcknowledgedChange: { _ in },
        onGuardianAffirmedChange: { _ in }
    )
    .padding()
    .preferredColorScheme(.dark)
}

#Preview("Correction block — accessibility text size") {
    ScrollView {
        FamilyChildCorrectionBlock(
            draft: ChildCorrectionDraft(reason: .flagSetInError),
            onReasonChange: { _ in },
            onStatusAcknowledgedChange: { _ in },
            onGuardianAffirmedChange: { _ in }
        )
        .padding()
    }
    .environment(\.dynamicTypeSize, .accessibility5)
}

#Preview("Consent block — join, empty") {
    ScrollView {
        FamilyChildConsentBlock(
            kind: .join,
            draft: ChildConsentDraft(),
            yearOptions: Array(2026...2039),
            onConsentAcknowledgedChange: { _ in },
            onGuardianAffirmedChange: { _ in },
            onExpectedAgeOutYearMonthChange: { _ in }
        )
        .padding()
    }
}

#Preview("Consent block — Mark as a child (attestation required)") {
    ScrollView {
        FamilyChildConsentBlock(
            kind: .memberFlag,
            draft: ChildConsentDraft(),
            yearOptions: Array(2026...2039),
            onConsentAcknowledgedChange: { _ in },
            onGuardianAffirmedChange: { _ in },
            onExpectedAgeOutYearMonthChange: { _ in }
        )
        .padding()
    }
}

#Preview("Consent block — complete, dark") {
    ScrollView {
        FamilyChildConsentBlock(
            kind: .join,
            draft: ChildConsentDraft(
                consentAcknowledged: true,
                guardianAffirmed: true,
                expectedAgeOutYearMonth: 203103
            ),
            yearOptions: Array(2026...2039),
            onConsentAcknowledgedChange: { _ in },
            onGuardianAffirmedChange: { _ in },
            onExpectedAgeOutYearMonthChange: { _ in }
        )
        .padding()
    }
    .preferredColorScheme(.dark)
}

#Preview("Consent block — accessibility text size") {
    ScrollView {
        FamilyChildConsentBlock(
            kind: .memberFlag,
            draft: ChildConsentDraft(consentAcknowledged: true),
            yearOptions: Array(2026...2039),
            onConsentAcknowledgedChange: { _ in },
            onGuardianAffirmedChange: { _ in },
            onExpectedAgeOutYearMonthChange: { _ in }
        )
        .padding()
    }
    .environment(\.dynamicTypeSize, .accessibility5)
}

#Preview("Consent block — accessibility text size, 320pt", traits: .fixedLayout(width: 320, height: 1400)) {
    ScrollView {
        FamilyChildConsentBlock(
            kind: .join,
            draft: ChildConsentDraft(),
            yearOptions: Array(2026...2039),
            onConsentAcknowledgedChange: { _ in },
            onGuardianAffirmedChange: { _ in },
            onExpectedAgeOutYearMonthChange: { _ in }
        )
        .padding()
    }
    .environment(\.dynamicTypeSize, .accessibility1)
}

#Preview("Consent block — largest standard text size, 320pt", traits: .fixedLayout(width: 320, height: 1400)) {
    ScrollView {
        FamilyChildConsentBlock(
            kind: .join,
            draft: ChildConsentDraft(),
            yearOptions: Array(2026...2039),
            onConsentAcknowledgedChange: { _ in },
            onGuardianAffirmedChange: { _ in },
            onExpectedAgeOutYearMonthChange: { _ in }
        )
        .padding()
    }
    .environment(\.dynamicTypeSize, .xxxLarge)
}
