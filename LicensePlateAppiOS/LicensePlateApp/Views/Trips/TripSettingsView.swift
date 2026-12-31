//
//  TripSettingsView.swift
//  LicensePlateApp
//
//  Step 6.9.3.1 — Trip-level settings: name, start/end trip, delete trip, tracking & privacy.
//  Opened from TripSessionView.
//

import SwiftUI
import CoreLocation

struct TripSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var viewModel: TripSettingsViewModel
    var onTripDeleted: () -> Void
    var onTripLeft: () -> Void
    var onTripEnded: (UUID) -> Void

    @State private var showEndTripConfirmation = false
    @State private var showDeleteConfirmation = false
    @State private var showLeaveTripConfirmation = false
    @State private var retryAction: (() -> Void)?
    @StateObject private var tripLimitPaywallViewModel = PaywallViewModel()

    // Device-local map chrome (not participant prefs / account participationDefaults).
    @AppStorage(NewTripDefaultsKeys.showMyActiveTripOnLargeMap) private var showMyActiveTripOnLargeMap = true
    @AppStorage(NewTripDefaultsKeys.showMyActiveTripOnSmallMap) private var showMyActiveTripOnSmallMap = true

    @ObservedObject private var locationManager = LocationManager.shared
    /// COPPA F-7 (FR-33) rendered projection.
    @ObservedObject private var childPostures = ChildSessionPostureCoordinator.shared

    private var dateFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }

    var body: some View {
        NavigationStack {
            AppBackgroundView {
                List {
                    Section {
                        VStack {
                            tripInfoContent
                        }
                        .background(Color.Theme.cardBackground)
                        .cornerRadius(20)
                    } header: {
                        Text("Trip Info".localized)
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(Color.Theme.primaryBlue)
                    }
                    .textCase(nil)
                    .listRowBackground(Color.clear)

                    Section {
                        VStack {
                            trackingPrivacySettings
                        }
                        .background(Color.Theme.cardBackground)
                        .cornerRadius(20)
                    } header: {
                        Text("Tracking & Privacy".localized)
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(Color.Theme.primaryBlue)
                    }
                    .textCase(nil)
                    .listRowBackground(Color.clear)
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Trip settings".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done".localized) {
                        viewModel.persistParticipantPrefs()
                        viewModel.saveSession()
                        dismiss()
                    }
                    .font(.system(.body, design: .rounded))
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.Theme.primaryBlue)
                    .accessibilityLabel("Done".localized)
                    .accessibilityHint("Saves trip name and dismisses trip settings".localized)
                }
            }
        }
        .alert("Error".localized, isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.clearError(); retryAction = nil } }
        )) {
            Button("OK".localized, role: .cancel) {
                viewModel.clearError()
                retryAction = nil
            }
            if retryAction != nil {
                Button("Retry".localized) {
                    retryAction?()
                    viewModel.clearError()
                    retryAction = nil
                }
            }
        } message: {
            if let msg = viewModel.errorMessage {
                Text(msg)
            }
        }
        .sheet(isPresented: Binding(
            get: { viewModel.shouldPresentTripLimitPaywall },
            set: { if !$0 { viewModel.dismissTripLimitPaywall() } }
        )) {
            // COPPA F-7 (FR-34): child sessions get the informational variant in the
            // same slot — never pricing/purchase UI.
            switch ChildPremiumSheetVariant.variant(purchasesSuppressed: childPostures.arePurchasesSuppressed) {
            case .childInfo:
                ChildPremiumInfoView(context: .tripLimit, onDismiss: { viewModel.dismissTripLimitPaywall() })
            case .paywall:
                PaywallView(
                    viewModel: tripLimitPaywallViewModel,
                    onDismiss: { viewModel.dismissTripLimitPaywall() },
                    source: TripLimitGateSource.start.rawValue
                )
                .onAppear {
                    tripLimitPaywallViewModel.setTripLimitContext()
                }
            }
        }
        .task {
            await viewModel.loadParticipantPrefs()
        }
    }

    private var tripInfoContent: some View {
        Group {
            SettingEditableTextRow(
                title: "Trip Name".localized,
                value: Binding(
                    get: { viewModel.currentSession.name },
                    set: { viewModel.updateTripName($0) }
                ),
                placeholder: "Enter trip name".localized,
                // SRS L147: the field stops at the longest trip name.
                maxLength: NameLengthLimit.tripName,
                isDisabled: !viewModel.isTripCreator,
                onSave: {
                    viewModel.saveSession()
                },
                onCancel: {}
            )

            Divider()

            if let startedAt = viewModel.currentSession.startedAt {
                SettingInfoRow(
                    title: "Started".localized,
                    value: dateFormatter.string(from: startedAt)
                )
                Divider()
            } else {
                SettingInfoRow(
                    title: "Created".localized,
                    value: dateFormatter.string(from: viewModel.currentSession.createdAt)
                )
                Divider()
            }

            if viewModel.currentSession.startedAt == nil {
                Button {
                    do {
                        try viewModel.startTrip()
                    } catch {
                        if error is TripEntitlementGateError {
                            tripLimitPaywallViewModel.setTripLimitContext()
                            // F-7 owner UX: neutral feel for the child variant sheet.
                            if childPostures.arePurchasesSuppressed {
                                FeedbackService.shared.buttonTap()
                            } else {
                                FeedbackService.shared.actionError()
                            }
                            return
                        }
                        viewModel.setError(error.localizedDescription)
                        retryAction = { try? viewModel.startTrip() }
                    }
                } label: {
                    HStack {
                        Text("Start Trip".localized)
                            .font(.system(.body, design: .rounded))
                            .fontWeight(.semibold)
                            .foregroundStyle(.white)
                        Spacer()
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 16)
                    .background(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(Color.Theme.primaryBlue)
                            .frame(maxWidth: .infinity, maxHeight: 50)
                            .padding(.horizontal, 6)
                    )
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.isTripCreator)
                .opacity(viewModel.isTripCreator ? 1.0 : 0.5)
            }

            Divider()

            if viewModel.currentSession.startedAt != nil && viewModel.currentSession.status == .active {
                Button {
                    showEndTripConfirmation = true
                } label: {
                    HStack {
                        Text("End Trip".localized)
                            .font(.system(.body, design: .rounded))
                            .fontWeight(.semibold)
                            .foregroundStyle(.white)
                        Spacer()
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 16)
                    .background(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(Color.red)
                            .frame(maxWidth: .infinity, maxHeight: 50)
                            .padding(.horizontal, 6)
                    )
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.isTripCreator)

                Divider()
            } else if let endedAt = viewModel.currentSession.endedAt {
                SettingInfoRow(
                    title: viewModel.currentSession.status == .cancelled ? "Cancelled".localized : "Ended".localized,
                    value: dateFormatter.string(from: endedAt)
                )
            }

            Divider()

            if viewModel.canLeaveTrip {
                Button {
                    showLeaveTripConfirmation = true
                } label: {
                    HStack {
                        Text("Leave Trip".localized)
                            .font(.system(.body, design: .rounded))
                            .fontWeight(.semibold)
                            .foregroundStyle(.red)
                        Spacer()
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 16)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Leave Trip".localized)
                .accessibilityHint("Remove yourself from this trip. Changes sync when online.".localized)

                Divider()
            }

            Button {
                showDeleteConfirmation = true
            } label: {
                HStack {
                    Text("Delete Trip".localized)
                        .font(.system(.body, design: .rounded))
                        .fontWeight(.semibold)
                        .foregroundStyle(.red)
                    Spacer()
                }
                .padding(.vertical, 12)
                .padding(.horizontal, 16)
            }
            .buttonStyle(.plain)
            .disabled(!viewModel.isTripCreator)
        }
        .alert("End Trip".localized, isPresented: $showEndTripConfirmation) {
            Button("Cancel".localized, role: .cancel) {}
            Button("End Trip".localized, role: .destructive) {
                do {
                    try viewModel.endTrip()
                    dismiss()
                    onTripEnded(viewModel.sessionId)
                } catch {
                    viewModel.setError(error.localizedDescription)
                    retryAction = {
                        do {
                            try viewModel.endTrip()
                            dismiss()
                            onTripEnded(viewModel.sessionId)
                        } catch {
                            viewModel.setError(error.localizedDescription)
                        }
                    }
                }
            }
        } message: {
            Text("This ends the trip and all open games. Make sure all participants have synced so all discoveries are counted.".localized)
        }
        .alert("Delete Trip".localized, isPresented: $showDeleteConfirmation) {
            Button("Cancel".localized, role: .cancel) {}
            Button("Delete".localized, role: .destructive) {
                do {
                    try viewModel.deleteTrip()
                    dismiss()
                    onTripDeleted()
                } catch {
                    viewModel.setError(error.localizedDescription)
                    retryAction = {
                        try? viewModel.deleteTrip()
                        dismiss()
                        onTripDeleted()
                    }
                }
            }
        } message: {
            Text("This will delete the trip and all scores will be removed.".localized)
        }
        .alert("Leave Trip".localized, isPresented: $showLeaveTripConfirmation) {
            Button("Cancel".localized, role: .cancel) {}
            Button("Leave Trip".localized, role: .destructive) {
                do {
                    try viewModel.leaveTrip()
                    dismiss()
                    onTripLeft()
                } catch {
                    viewModel.setError(error.localizedDescription)
                    retryAction = {
                        try? viewModel.leaveTrip()
                        dismiss()
                        onTripLeft()
                    }
                }
            }
        } message: {
            Text("trip_settings.leave_trip_impact".localized)
        }
    }

    private var trackingPrivacySettings: some View {
        Group {
            // COPPA F-7 (FR-33): child sessions replace the per-trip location
            // toggles with a short explanation; the flags are forced off at the
            // source of truth regardless of these prefs.
            if childPostures.isLocationForcedOffForChildSession {
                ChildLocationDisabledNotice(
                    isChildEvidenced: childPostures.isLocationRestrictionChildEvidenced
                )
            } else {
                trackingPrivacyToggles
            }
        }
    }

    private var trackingPrivacyToggles: some View {
        Group {
            let locationAuthorized = locationManager.authorizationStatus == .authorizedWhenInUse
                || locationManager.authorizationStatus == .authorizedAlways
            // Match prior Game Settings rule: editable unless the trip has ended.
            let canEditTracking = viewModel.currentSession.status != .ended

            SettingToggleRow(
                title: "Save location when marking plates".localized,
                description: "Store location data when you mark a plate as found".localized,
                isOn: Binding(
                    get: { viewModel.participantPrefs.saveLocationWhenMarkingPlates },
                    set: {
                        viewModel.participantPrefs.saveLocationWhenMarkingPlates = $0
                        viewModel.persistParticipantPrefs()
                    }
                )
            )
            .disabled(!locationAuthorized || !canEditTracking)
            .opacity((locationAuthorized && canEditTracking) ? 1.0 : 0.5)

            Divider()

            SettingToggleRow(
                title: "Show my location on large map".localized,
                description: "Display your current location on the full-screen map".localized,
                isOn: Binding(
                    get: { viewModel.participantPrefs.showMyLocationOnLargeMap },
                    set: {
                        viewModel.participantPrefs.showMyLocationOnLargeMap = $0
                        viewModel.persistParticipantPrefs()
                    }
                )
            )
            .disabled(!canEditTracking)
            .opacity(canEditTracking ? 1.0 : 0.5)

            Divider()

            SettingToggleRow(
                title: "Track my location during trip".localized,
                description: "Continuously track your location while a trip is active".localized,
                isOn: Binding(
                    get: { viewModel.participantPrefs.trackMyLocationDuringTrip },
                    set: {
                        viewModel.participantPrefs.trackMyLocationDuringTrip = $0
                        viewModel.persistParticipantPrefs()
                    }
                )
            )
            .disabled(!canEditTracking)
            .opacity(canEditTracking ? 1.0 : 0.5)

            Divider()

            SettingToggleRow(
                title: "Show my active trip on the large map".localized,
                description: "Display your active trip on the full-screen map".localized,
                isOn: $showMyActiveTripOnLargeMap
            )
            .disabled(!viewModel.participantPrefs.trackMyLocationDuringTrip || !canEditTracking)
            .opacity((viewModel.participantPrefs.trackMyLocationDuringTrip && canEditTracking) ? 1.0 : 0.5)
            .accessibilityHintWhenDisabled(
                !viewModel.participantPrefs.trackMyLocationDuringTrip || !canEditTracking,
                hint: "Enable location tracking during trip first".localized
            )

            Divider()

            SettingToggleRow(
                title: "Show my active trip on the small map".localized,
                description: "Display your active trip on the small map".localized,
                isOn: $showMyActiveTripOnSmallMap
            )
            .disabled(!viewModel.participantPrefs.trackMyLocationDuringTrip || !canEditTracking)
            .opacity((viewModel.participantPrefs.trackMyLocationDuringTrip && canEditTracking) ? 1.0 : 0.5)
            .accessibilityHintWhenDisabled(
                !viewModel.participantPrefs.trackMyLocationDuringTrip || !canEditTracking,
                hint: "Enable location tracking during trip first".localized
            )
        }
    }
}

private extension View {
    @ViewBuilder
    func accessibilityHintWhenDisabled(_ isDisabled: Bool, hint: String) -> some View {
        if isDisabled {
            self.accessibilityHint(hint)
        } else {
            self
        }
    }
}

#Preview("Trip settings") {
    let session = TripSession(
        name: "Preview Trip",
        status: .active,
        createdAt: Date(),
        createdBy: "u1",
        startedAt: Date(),
        participants: []
    )
    let auth = FirebaseAuthService()
    auth.currentUser = AppUser(id: "u1", userName: "U", firebaseUID: "u1")
    return NavigationStack {
        TripSettingsView(
            viewModel: TripSettingsViewModel(
                session: session,
                tripSessionRepository: TripSessionRepository.shared,
                lifecycleService: TripSessionLifecycleService.shared,
                authService: auth
            ),
            onTripDeleted: {},
            onTripLeft: {},
            onTripEnded: { _ in }
        )
    }
}

#Preview("Passenger trip settings") {
    let session = TripSession(
        name: "Shared Trip",
        status: .active,
        createdAt: Date(),
        createdBy: "owner1",
        startedAt: Date(),
        participants: [
            TripParticipant(userId: "owner1", role: .owner, joinedAt: Date()),
            TripParticipant(userId: "u2", role: .member, joinedAt: Date())
        ]
    )
    let auth = FirebaseAuthService()
    auth.currentUser = AppUser(id: "u2", userName: "Passenger", firebaseUID: "u2")
    return NavigationStack {
        TripSettingsView(
            viewModel: TripSettingsViewModel(
                session: session,
                tripSessionRepository: TripSessionRepository.shared,
                lifecycleService: TripSessionLifecycleService.shared,
                authService: auth
            ),
            onTripDeleted: {},
            onTripLeft: {},
            onTripEnded: { _ in }
        )
    }
}
