//
//  TravelLogView.swift
//  LicensePlateApp
//
//  Step 07 — Travel Log: list completed/ended trip sessions with key stats; tap to open rich TripSummaryView.
//

import SwiftUI
import SwiftData

struct TravelLogView: View {
    @ObservedObject var viewModel: TravelLogViewModel
    /// COPPA F-7 (FR-34) rendered projection.
    @ObservedObject private var childPostures = ChildSessionPostureCoordinator.shared
    @Environment(\.dismiss) private var dismiss
    @StateObject private var savedTripPaywallViewModel = PaywallViewModel()

    private let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    var body: some View {
        NavigationStack {
            AppBackgroundView {
                if viewModel.isLoading {
                    ProgressView()
                        .accessibilityLabel("Loading…".localized)
                } else if let message = viewModel.errorMessage {
                    VStack(spacing: 16) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 48))
                            .foregroundStyle(Color.Theme.accentYellow)
                        Text(message)
                            .font(.system(.body, design: .rounded))
                            .foregroundStyle(Color.Theme.softBrown)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Error".localized + " " + message)
                } else if viewModel.entries.isEmpty {
                    emptyState
                } else {
                    listContent
                }
            }
            .overlay {
                if viewModel.isLoadingSummary && viewModel.presentsSummaryInTravelLog {
                    ZStack {
                        Color.Theme.background.opacity(0.88)
                            .ignoresSafeArea()
                        ProgressView()
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Loading…".localized)
                }
            }
            .navigationTitle("Travel Log".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close".localized) {
                        FeedbackService.shared.buttonTap()
                        dismiss()
                    }
                    .foregroundStyle(Color.Theme.primaryBlue)
                    .accessibilityLabel("Close".localized)
                    .accessibilityHint("Dismiss Travel Log".localized)
                }
            }
            .onAppear {
                viewModel.loadEntries()
                viewModel.onScreenAppeared()
            }
            // §3.1.1 item 19: account-scoped discovery can restore trips while this sheet is
            // already open. `loadEntries` ran only from `onAppear`, so a restore in flight
            // looked like nothing happening until the sheet was closed and reopened.
            .onReceive(TripCanonicalRemoteSyncService.shared.hydrationSignal) { _ in
                viewModel.loadEntries()
            }
            .alert("Error".localized, isPresented: Binding(
                get: { viewModel.summaryErrorMessage != nil && viewModel.presentsSummaryInTravelLog },
                set: { if !$0 { viewModel.summaryErrorMessage = nil } }
            )) {
                Button("OK".localized, role: .cancel) {
                    viewModel.summaryErrorMessage = nil
                }
            } message: {
                Text(viewModel.summaryErrorMessage ?? "")
            }
            .sheet(item: travelLogSummaryBinding) { summary in
                TripSummarySheetContent(viewModel: viewModel, summary: summary)
            }
            .sheet(isPresented: $viewModel.shouldPresentSavedTripPaywall, onDismiss: {
                viewModel.dismissSavedTripPaywall()
            }) {
                // COPPA F-7 (FR-34-amended/D-14): child sessions get the
                // informational variant in the same slot — never pricing/purchase UI.
                switch ChildPremiumSheetVariant.variant(purchasesSuppressed: childPostures.arePurchasesSuppressed) {
                case .childInfo:
                    ChildPremiumInfoView(context: .savedTrips, onDismiss: { viewModel.dismissSavedTripPaywall() })
                case .paywall:
                    PaywallView(
                        viewModel: savedTripPaywallViewModel,
                        onDismiss: {
                            viewModel.dismissSavedTripPaywall()
                        },
                        source: "saved_trip_limit"
                    )
                    .onAppear {
                        savedTripPaywallViewModel.setSavedTripLimitContext(isAnonymous: viewModel.isCurrentUserAnonymous)
                    }
                }
            }
        }
    }

    private var travelLogSummaryBinding: Binding<TripSummary?> {
        Binding(
            get: {
                guard viewModel.presentsSummaryInTravelLog else { return nil }
                return viewModel.selectedSummary
            },
            set: { newValue in
                if newValue == nil { viewModel.clearSelection() }
            }
        )
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "map.fill")
                .font(.system(size: 60))
                .foregroundStyle(Color.Theme.accentYellow)
            Text("No completed trips yet".localized)
                .font(.system(.title2, design: .rounded))
                .fontWeight(.semibold)
                .foregroundStyle(Color.Theme.primaryBlue)
            Text("Your completed trips will appear here.".localized)
                .font(.system(.body, design: .rounded))
                .foregroundStyle(Color.Theme.softBrown)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("No completed trips yet. Your completed trips will appear here.".localized)
    }

    private var listContent: some View {
        VStack {
            if viewModel.shouldShowTravelLogAd {
                AdBannerView(surface: .travelLog)
            }
            List {
                
                ForEach(viewModel.entries) { entry in
                    TravelLogRowView(entry: entry, dateFormatter: dateFormatter)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            viewModel.openSummary(sessionId: entry.sessionId)
                        }
                        .listRowBackground(Color.Theme.cardBackground)
                        .accessibilityLabel(accessibilityLabel(for: entry))
                        .accessibilityHint("Double tap to view trip summary".localized)
                }
                // COPPA F-7 (FR-34-amended/D-14): the locked row stays visible for
                // child sessions; tapping presents the informational variant.
                if viewModel.hiddenSavedTripCount > 0 {
                    savedTripLimitRow
                        .listRowBackground(Color.Theme.cardBackground)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
        }
    }

    private var savedTripLimitRow: some View {
        Button {
            viewModel.showSavedTripLimitPaywall()
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "lock.fill")
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(Color.Theme.primaryBlue)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Older saved trips are locked".localized)
                        .font(.system(.headline, design: .rounded))
                        .foregroundStyle(Color.Theme.primaryBlue)
                    Text(savedTripLimitMessage)
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)
                    Text("View older saved trips".localized)
                        .font(.system(.caption, design: .rounded))
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.Theme.primaryBlue)
                }

                Spacer()
            }
            .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Older saved trips are locked".localized)
        .accessibilityValue(savedTripLimitMessage)
        .accessibilityHint(savedTripLimitVariant.localizedAccessibilityHint)
    }

    // F-35(c): one policy decides the row's message and its accessibility hint,
    // so a child session can never see purchase copy in either channel.
    private var savedTripLimitVariant: SavedTripLimitMessagePolicy {
        SavedTripLimitMessagePolicy.variant(
            purchasesSuppressed: childPostures.arePurchasesSuppressed,
            isAnonymous: viewModel.isCurrentUserAnonymous,
            hiddenCount: viewModel.hiddenSavedTripCount
        )
    }

    private var savedTripLimitMessage: String {
        savedTripLimitVariant.localizedMessage
    }

    private func accessibilityLabel(for entry: TravelLogEntry) -> String {
        let dateLine = TripSummaryDateRangeFormatter.compactDashRange(
            startedAt: entry.startedAt,
            endedAt: entry.endedAt,
            formatter: dateFormatter
        )
        var parts: [String] = [entry.tripName, entry.summary]
        if !dateLine.isEmpty {
            parts.append(dateLine)
        }
        if let pc = entry.participantCount, pc > 0 {
            parts.append("%d participants".localized(pc))
        }
        if let gc = entry.gameCount, gc > 0 {
            parts.append("%d games".localized(gc))
        }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Row with key stats
private struct TravelLogRowView: View {
    let entry: TravelLogEntry
    let dateFormatter: DateFormatter

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(entry.tripName)
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(Color.Theme.primaryBlue)
                Spacer()
                if let status = entry.status, status == .cancelled {
                    Text("Cancelled".localized)
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Color.Theme.softBrown)
                }
            }
            if let pc = entry.participantCount, let gc = entry.gameCount, (pc > 0 || gc > 0) {
                HStack(spacing: 12) {
                    if pc > 0 {
                        Label("%d participants".localized(pc), systemImage: "person.2.fill")
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(Color.Theme.softBrown)
                    }
                    if gc > 0 {
                        Label("%d games".localized(gc), systemImage: "gamecontroller.fill")
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(Color.Theme.softBrown)
                    }
                }
            }
            Text(entry.summary)
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(Color.Theme.softBrown)
            Text(
                TripSummaryDateRangeFormatter.compactDashRange(
                    startedAt: entry.startedAt,
                    endedAt: entry.endedAt,
                    formatter: dateFormatter
                )
            )
            .font(.system(.caption, design: .rounded))
            .foregroundStyle(Color.Theme.softBrown)
        }
        .padding(.vertical, 8)
    }
}

// TripSummary must be Identifiable for sheet(item:)
extension TripSummary: Identifiable {
    var id: UUID { sessionId }
}

#Preview("Travel Log") {
    TravelLogView(viewModel: TravelLogViewModel(
        travelLogRepository: TravelLogRepository.shared,
        tripSessionRepository: TripSessionRepository.shared,
        gameInstanceRepository: GameInstanceRepository.shared,
        tripActivityEventRepository: TripActivityEventRepository.shared,
        authService: FirebaseAuthService()
    ))
    .environmentObject(FirebaseAuthService())
    .modelContainer(for: TripSessionEntity.self, inMemory: true)
}

#Preview("Travel Log - With entries") {
    TravelLogView(viewModel: TravelLogViewModel(
        travelLogRepository: TravelLogRepository.shared,
        tripSessionRepository: TripSessionRepository.shared,
        gameInstanceRepository: GameInstanceRepository.shared,
        tripActivityEventRepository: TripActivityEventRepository.shared,
        authService: FirebaseAuthService(),
        previewEntries: [
            PreviewTravelLogFixtures.travelLogEntry(),
            PreviewTravelLogFixtures.travelLogEntryWithSummaries()
        ]
    ))
    .environmentObject(FirebaseAuthService())
    .modelContainer(for: [TripSessionEntity.self, GameInstanceEntity.self], inMemory: true)
}

#Preview("Travel Log - Saved Trip Cap") {
    TravelLogView(viewModel: TravelLogViewModel(
        travelLogRepository: TravelLogRepository.shared,
        tripSessionRepository: TripSessionRepository.shared,
        gameInstanceRepository: GameInstanceRepository.shared,
        tripActivityEventRepository: TripActivityEventRepository.shared,
        authService: FirebaseAuthService(),
        previewEntries: [
            PreviewTravelLogFixtures.travelLogEntry(),
            PreviewTravelLogFixtures.travelLogEntryWithSummaries(),
            TravelLogEntry(
                id: "preview-travel-log-3",
                sessionId: UUID(),
                tripName: "Weekend Drive",
                startedAt: Date().addingTimeInterval(-172_800),
                endedAt: Date().addingTimeInterval(-86_400),
                summary: "8 regions found",
                participantCount: 1,
                gameCount: 1,
                status: .ended
            )
        ],
        previewHiddenSavedTripCount: 2,
        previewSavedTripCapKind: .anonymous
    ))
    .environmentObject(FirebaseAuthService())
    .modelContainer(for: [TripSessionEntity.self, GameInstanceEntity.self], inMemory: true)
}

#Preview("Travel Log - Ad Banner") {
    AdBannerView(surface: .travelLog, isPreviewPlaceholder: true)
        .padding()
}
