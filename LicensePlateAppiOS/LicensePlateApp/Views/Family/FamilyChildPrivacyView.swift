//
//  FamilyChildPrivacyView.swift
//  LicensePlateApp
//
//  COPPA F-8 (FR-29 → FR-61): parent review surface for one flagged child — current
//  status, the LIVE data inventory from `getChildDataInventory` (guardianship-gated;
//  supersedes the old static category list), a share-sheet export, and consent history
//  from `getParentalConsentStatus`. F-21 (FR-103): the same call's scope record shows
//  under "What a parent agreed to" as read-only manage-mode cards, or a status line.
//
//  Read-only by design: every mutation lives back in Family Settings so a review
//  screen can never become an accidental action screen. The export is parent-initiated
//  sharing of the parent's own review, so FR-79's child share-gating does not apply.
//

import SwiftUI

struct FamilyChildPrivacyView: View {
    let target: FamilyChildMemberTarget
    let isChild: Bool
    @StateObject private var viewModel: FamilyChildPrivacyViewModel
    @Environment(\.dismiss) private var dismiss
    /// A scope card's "Read this part of the Privacy Policy" target.
    @State private var presentedPolicyAnchor: PresentedPolicyAnchor?

    init(
        target: FamilyChildMemberTarget,
        isChild: Bool,
        loadConsentHistory: @escaping (String) async throws -> ParentalConsentStatus,
        loadInventory: @escaping (String) async throws -> ChildDataInventory?
    ) {
        self.target = target
        self.isChild = isChild
        _viewModel = StateObject(
            wrappedValue: FamilyChildPrivacyViewModel(
                loadConsentHistory: loadConsentHistory,
                loadInventory: loadInventory
            )
        )
    }

    private static let recordDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    var body: some View {
        NavigationStack {
            AppBackgroundView {
                List {
                    statusSection
                    inventorySections
                    consentScopeSection
                    consentHistorySection
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .sheet(item: $presentedPolicyAnchor) { presented in
                    // The Privacy Policy owns its own Done button and dismisses itself.
                    NavigationStack {
                        PrivacyView(scrollToAnchor: presented.anchor)
                    }
                }
            }
            .navigationTitle("family.child.privacy_title".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done".localized) { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    // FR-61 export: enabled once the live inventory loaded. A named
                    // temp file gives the share sheet a sensible default name (owner
                    // finding 2026-08-29); raw text is the fallback if the write failed.
                    if let url = viewModel.exportFileURL {
                        ShareLink(item: url) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel("family.child.inventory.export_a11y".localized)
                    } else if let text = viewModel.exportText(childDisplayName: target.displayName) {
                        ShareLink(item: text) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel("family.child.inventory.export_a11y".localized)
                    }
                }
            }
            .task(id: target.memberUserId) {
                await viewModel.load(
                    childUserId: target.memberUserId,
                    displayName: target.displayName
                )
            }
        }
    }

    private var statusSection: some View {
        Section {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: isChild ? "figure.child" : "person.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(Color.Theme.primaryBlue)
                    .accessibleDecorative()
                VStack(alignment: .leading, spacing: 4) {
                    Text(target.displayName)
                        .font(.system(.body, design: .rounded))
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.Theme.primaryBlue)
                    Text(
                        isChild
                            ? AgeLinePolicy.memberText(
                                "family.child.privacy_status_child",
                                notKnownKey: "family.child.privacy_status_child.not_known",
                                ageLine: viewModel.childAgeLine
                            )
                            : "family.child.privacy_status_not_child".localized
                    )
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        }
        .listRowBackground(Color.Theme.cardBackground)
    }

    // MARK: - FR-61 live inventory

    @ViewBuilder
    private var inventorySections: some View {
        switch viewModel.inventoryState {
        case .idle, .loading:
            Section {
                HStack(spacing: 8) {
                    ProgressView().scaleEffect(0.8)
                    Text("family.child.inventory.loading".localized)
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("family.child.inventory.loading".localized)
            } header: {
                Text("family.child.privacy_data_title".localized)
            }
            .listRowBackground(Color.Theme.cardBackground)
        case .unavailable:
            Section {
                Text("family.child.inventory.unavailable".localized)
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown)
                    .fixedSize(horizontal: false, vertical: true)
                // Owner finding 2026-08-29: a process-level callable wedge otherwise
                // leaves reinstalling as the only visible way out — retry in place.
                retryButton
            } header: {
                Text("family.child.privacy_data_title".localized)
            }
            .listRowBackground(Color.Theme.cardBackground)
        case .loaded(let inventory):
            identifiersSection(inventory)
            gameplaySection(inventory)
            progressSection(inventory)
            vendorsSection
        }
    }

    /// Resets and reloads both halves (`FamilyChildPrivacyViewModel.retry`).
    private var retryButton: some View {
        Button {
            Task {
                await viewModel.retry(
                    childUserId: target.memberUserId,
                    displayName: target.displayName
                )
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 13))
                    .accessibleDecorative()
                Text("family.child.inventory.retry".localized)
                    .font(.system(.footnote, design: .rounded))
                Spacer(minLength: 0)
            }
            .foregroundStyle(Color.Theme.primaryBlue)
            .frame(minHeight: 44, alignment: .center)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibleButton(
            label: "family.child.inventory.retry".localized,
            hint: "family.child.inventory.retry_hint".localized
        )
    }

    private func inventoryRow(_ labelKey: String, _ value: String) -> some View {
        inventoryRow(label: labelKey.localized, value)
    }

    /// For a label already worded, such as "Turns 14" with the child's age line (SRS L110).
    private func inventoryRow(label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(Color.Theme.primaryBlue)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(Color.Theme.softBrown)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }

    private func yesNo(_ value: Bool) -> String {
        (value ? "family.child.inventory.value_yes" : "family.child.inventory.value_no").localized
    }

    private func identifiersSection(_ inventory: ChildDataInventory) -> some View {
        Section {
            if let profile = inventory.profile {
                inventoryRow("family.child.inventory.username", profile.userName ?? "—")
                inventoryRow("family.child.inventory.avatar", profile.avatarId ?? "—")
                ForEach(profile.pickRows) { row in
                    inventoryRow(row.labelKey, row.value)
                }
                if let ageOut = profile.ageOutYearMonth,
                   let month = ExpectedAgeOutYearOptions.month(of: ageOut) {
                    inventoryRow(
                        label: AgeLinePolicy.memberText(
                            "family.child.inventory.age_out",
                            notKnownKey: "family.child.inventory.age_out.not_known",
                            ageLine: AgeLinePolicy.ageLine(forSavedHomeRegionId: profile.homeRegionId)
                        ),
                        "\(LocalizationHelper.monthName(month)) \(String(ageOut / 100))"
                    )
                }
                // SRS L110: the home state or province saved with the child's profile.
                if let homeRegionId = profile.homeRegionId {
                    inventoryRow(
                        "family.child.inventory.home_region",
                        HomeRegion.displayName(forId: homeRegionId)
                    )
                }
            }
            let privateData = inventory.privateData ?? ChildDataInventory.PrivateData()
            inventoryRow("family.child.inventory.has_email", yesNo(privateData.hasEmail))
            inventoryRow("family.child.inventory.has_phone", yesNo(privateData.hasPhoneNumber))
            inventoryRow("family.child.inventory.push_token", yesNo(privateData.pushTokenPresent))
            inventoryRow(
                "family.child.inventory.searchable",
                yesNo(inventory.searchIndexes?.anyIndexed ?? false)
            )
        } header: {
            Text("family.child.privacy_data_title".localized)
        } footer: {
            Text("family.child.privacy_protections".localized)
                .font(.system(.caption, design: .rounded))
        }
        .listRowBackground(Color.Theme.cardBackground)
    }

    private func gameplaySection(_ inventory: ChildDataInventory) -> some View {
        Section {
            let gameplay = inventory.gameplay ?? ChildDataInventory.Gameplay()
            inventoryRow("family.child.inventory.trip_count", String(gameplay.sessionCount))
            inventoryRow(
                "family.child.inventory.event_count",
                String(gameplay.authoredEventTotal)
            )
            inventoryRow(
                "family.child.inventory.location_payloads",
                yesNo(gameplay.anyLocationPayloadExists)
            )
            ForEach(Array(gameplay.trips.enumerated()), id: \.offset) { _, trip in
                tripRow(trip)
            }
            if gameplay.truncated {
                Text("family.child.inventory.trips_truncated".localized)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            Text("family.child.inventory.gameplay_title".localized)
        }
        .listRowBackground(Color.Theme.cardBackground)
    }

    private func tripRow(_ trip: ChildInventoryTripSummary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(trip.tripName ?? "family.child.inventory.unnamed_trip".localized)
                .font(.system(.footnote, design: .rounded))
                .fontWeight(.semibold)
                .foregroundStyle(Color.Theme.primaryBlue)
            HStack(spacing: 8) {
                if let createdAt = trip.createdAt {
                    Text(Self.recordDateFormatter.string(from: createdAt))
                }
                Text(
                    "family.child.inventory.trip_events".localized(
                        String(trip.authoredEventCountsByKind.values.reduce(0, +))
                    )
                )
            }
            .font(.system(.caption, design: .rounded))
            .foregroundStyle(Color.Theme.softBrown)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func progressSection(_ inventory: ChildDataInventory) -> some View {
        Section {
            inventoryRow("family.child.inventory.total_xp", String(inventory.totalXp ?? 0))
            inventoryRow(
                "family.child.inventory.achievements",
                String(inventory.achievementCount)
            )
            inventoryRow(
                "family.child.inventory.friend_links",
                String(inventory.friendEdgeCount)
            )
        } header: {
            Text("family.child.inventory.progress_title".localized)
        }
        .listRowBackground(Color.Theme.cardBackground)
    }

    private var vendorsSection: some View {
        Section {
            Text("family.child.inventory.vendor_revenuecat".localized)
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(Color.Theme.primaryBlue)
                .fixedSize(horizontal: false, vertical: true)
            Text("family.child.inventory.vendor_analytics".localized)
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(Color.Theme.primaryBlue)
                .fixedSize(horizontal: false, vertical: true)
        } header: {
            Text("family.child.inventory.vendors_title".localized)
        }
        .listRowBackground(Color.Theme.cardBackground)
    }

    // MARK: - What a parent agreed to (F-21 / FR-103)

    /// Hidden while the status call is in flight (the consent history row below shows
    /// the loading state for the same call).
    @ViewBuilder
    private var consentScopeSection: some View {
        if let section = viewModel.scopeSection {
            Section {
                if let mode = section.mode, !section.cards.isEmpty {
                    ConsentScopeCardList(mode: mode)
                        // As one List row the stack can be laid out shorter than its
                        // natural height at large text, drawing a card's text over its
                        // policy button; keep it at its natural height.
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 4)
                        // Card policy links open the Privacy Policy at that subsection;
                        // anything else goes to the system unchanged.
                        .environment(\.openURL, OpenURLAction { url in
                            guard let anchor = ConsentScopePolicyAnchor.from(url: url) else {
                                return .systemAction
                            }
                            presentedPolicyAnchor = PresentedPolicyAnchor(anchor: anchor)
                            return .handled
                        })
                } else {
                    Text(section.lineKey.localized)
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                Text(ConsentScopeCardPolicy.manageTitleKey.localized)
            } footer: {
                if !section.cards.isEmpty {
                    Text(section.lineKey.localized)
                        .font(.system(.caption, design: .rounded))
                }
            }
            .listRowBackground(Color.Theme.cardBackground)
        }
    }

    // MARK: - Consent history (FR-29 SHOULD half)

    @ViewBuilder
    private var consentHistorySection: some View {
        Section {
            switch viewModel.historyState {
            case .idle, .loading:
                HStack(spacing: 8) {
                    ProgressView().scaleEffect(0.8)
                    Text("family.child.privacy_consent_loading".localized)
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("family.child.privacy_consent_loading".localized)
            case .unavailable:
                Text("family.child.privacy_consent_unavailable".localized)
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown)
                    .fixedSize(horizontal: false, vertical: true)
                // The inventory row carries the retry when it failed too; otherwise
                // this status call (history + scope section) needs its own way back.
                if viewModel.inventoryState != .unavailable {
                    retryButton
                }
            case .loaded(let status) where status.records.isEmpty:
                Text("family.child.privacy_consent_empty".localized)
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown)
            case .loaded:
                ForEach(viewModel.recordsNewestFirst) { record in
                    consentRow(record)
                }
            }
        } header: {
            Text("family.child.privacy_consent_title".localized)
        }
        .listRowBackground(Color.Theme.cardBackground)
    }

    private func consentRow(_ record: ParentalConsentRecord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(record.localizedTitle)
                .font(.system(.footnote, design: .rounded))
                .fontWeight(.semibold)
                .foregroundStyle(Color.Theme.primaryBlue)
            if let createdAt = record.createdAt {
                Text(Self.recordDateFormatter.string(from: createdAt))
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown)
            }
            if let reason = record.localizedCorrectionReason(ageLine: viewModel.childAgeLine) {
                Text(reason)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown)
            }
            if record.guardianAffirmed == true {
                Text("family.child.consent_affirmed".localized)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let yearMonth = record.expectedAgeOutYearMonth,
               let month = ExpectedAgeOutYearOptions.month(of: yearMonth) {
                Text(
                    AgeLinePolicy.memberText(
                        "family.child.consent_age_out",
                        notKnownKey: "family.child.consent_age_out.not_known",
                        ageLine: viewModel.childAgeLine,
                        "\(LocalizationHelper.monthName(month)) \(String(yearMonth / 100))"
                    )
                )
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// `ConsentScopePolicyAnchor` wrapped for `.sheet(item:)`.
private struct PresentedPolicyAnchor: Identifiable {
    let anchor: ConsentScopePolicyAnchor
    var id: String { anchor.rawValue }
}

// MARK: - Previews

private func previewInventory() -> ChildDataInventory {
    var inventory = ChildDataInventory(
        accountExists: true,
        viaGuardianship: false,
        generatedAt: Date(timeIntervalSince1970: 1_787_000_000)
    )
    inventory.profile = .init(
        userName: "KidRacer", avatarId: "fox", equippedBadgeId: "compass",
        equippedRingId: "blue", equippedAvatarVariantId: "steel",
        equippedLicenseCosmeticId: "carbon", ageOutYearMonth: 203107, homeRegionId: "ca-nl"
    )
    inventory.privateData = .init(pushTokenPresent: true)
    inventory.searchIndexes = .init()
    return inventory
}

private func previewScopeStatusView(
    _ scopeStatus: ConsentScopeStatus
) -> FamilyChildPrivacyView {
    FamilyChildPrivacyView(
        target: FamilyChildMemberTarget(memberUserId: "child-1", displayName: "Sam"),
        isChild: true,
        loadConsentHistory: { _ in ParentalConsentStatus(records: [], scopeStatus: scopeStatus) },
        loadInventory: { _ in previewInventory() }
    )
}

#Preview("Child privacy — scopes pending, dark") {
    previewScopeStatusView(.pending)
        .preferredColorScheme(.dark)
}

#Preview("Child privacy — scopes ended, largest text") {
    previewScopeStatusView(.ended)
        .environment(\.dynamicTypeSize, .accessibility5)
}

#Preview("Child privacy — no scope record, iPad", traits: .fixedLayout(width: 820, height: 1180)) {
    previewScopeStatusView(.noRecord)
}

#Preview("Child privacy — inventory + history loaded, scopes live") {
    FamilyChildPrivacyView(
        target: FamilyChildMemberTarget(memberUserId: "child-1", displayName: "Sam"),
        isChild: true,
        loadConsentHistory: { _ in
            ParentalConsentStatus(records: [
                ParentalConsentRecord(
                    id: "1",
                    eventType: .granted,
                    rawEventType: ParentalConsentEventType.granted.rawValue,
                    createdAt: Date(timeIntervalSince1970: 1_770_600_000),
                    correctionReason: nil,
                    guardianAffirmed: true,
                    expectedAgeOutYearMonth: 203107
                )
            ], scopeStatus: .live, currentScopes: [
                "core": .granted,
                "analytics_internal": .unavailable,
                "ads_child_directed": .unavailable,
                "location_family_shared": .unavailable,
                "cross_family_visibility": .unavailable
            ])
        },
        loadInventory: { _ in
            var inventory = ChildDataInventory(
                accountExists: true,
                viaGuardianship: false,
                generatedAt: Date(timeIntervalSince1970: 1_787_000_000)
            )
            inventory.profile = .init(
                userName: "KidRacer", avatarId: "fox", equippedBadgeId: "compass",
                equippedRingId: "blue", equippedAvatarVariantId: "steel",
                equippedLicenseCosmeticId: "carbon", ageOutYearMonth: 203107
            )
            inventory.privateData = .init(pushTokenPresent: true)
            inventory.searchIndexes = .init()
            inventory.totalXp = 320
            inventory.achievementCount = 4
            var gameplay = ChildDataInventory.Gameplay()
            gameplay.sessionCount = 1
            gameplay.authoredEventTotal = 12
            gameplay.trips = [
                ChildInventoryTripSummary(
                    tripName: "Summer trip",
                    status: "ended",
                    createdAt: Date(timeIntervalSince1970: 1_786_000_000),
                    endedAt: nil,
                    authoredEventCountsByKind: ["region_found": 12],
                    attributedEventCount: 12,
                    anyLocationPayload: false
                )
            ]
            inventory.gameplay = gameplay
            return inventory
        }
    )
}

#Preview("Child privacy — inventory and scopes unavailable, dark") {
    FamilyChildPrivacyView(
        target: FamilyChildMemberTarget(memberUserId: "child-1", displayName: "Sam"),
        isChild: true,
        loadConsentHistory: { _ in throw NSError(domain: "preview", code: 1) },
        loadInventory: { _ in throw NSError(domain: "preview", code: 1) }
    )
    .preferredColorScheme(.dark)
}
