//
//  PrivacyPermissionsView.swift
//  LicensePlateApp
//
//  Created by Christopher Hammers on 11/11/25.
//

import SwiftUI
import CoreLocation
import AVFoundation
import UserNotifications
import Speech

struct PrivacyPermissionsView: View {
    var deferredSetupTouchSource: String = "settings"
    var onDone: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var authService: FirebaseAuthService
    
    // Privacy & Permissions
    @AppStorage(LocationSettingsKeys.saveLocationWhenMarkingPlates) private var saveLocationWhenMarkingPlates = true
    @AppStorage(LocationSettingsKeys.showMyLocationOnLargeMap) private var showMyLocationOnLargeMap = true
    @AppStorage(LocationSettingsKeys.trackMyLocationDuringTrips) private var trackMyLocationDuringTrips = true

    @StateObject private var notificationSettings = NotificationSettingsViewModel()
    @ObservedObject private var locationManager = LocationManager.shared
    /// COPPA F-7 (FR-33): child sessions hide the location toggles behind a short
    /// explanation. Rendered projection only — the forcing happens in
    /// `LocationSettingsService` via the posture seam, never here.
    @ObservedObject private var childPostures = ChildSessionPostureCoordinator.shared
    /// COPPA F-29 (FR-73b/c): an unconsented child may hold no FCM token (permission row
    /// replaced by a notice), and NO child — consented or not — is offered the marketing
    /// category. Rendered projections only; the rules live in `ChildPushRestrictionPolicy`
    /// and the server refuses the category regardless of what is stored.
    @ObservedObject private var childRestrictedMode = ChildRestrictedModeService.shared
    /// Observed so an under-13 answer recorded in this flow re-renders the push surfaces
    /// immediately, exactly as it does for location (FR-33's no-gap window).
    @ObservedObject private var ageGateStore = AgeGateStore.shared
    @State private var microphonePermission: AVAudioSession.RecordPermission = .undetermined
    @State private var speechRecognitionPermission: SFSpeechRecognizerAuthorizationStatus = .notDetermined
    @State private var cameraPermission: AVAuthorizationStatus = .notDetermined
    @State private var notificationPermission: UNAuthorizationStatus = .notDetermined
    
    var body: some View {
            AppBackgroundView {
                List {
                    // Location Section
                    Section {
                        VStack(spacing: 12) {
                            // COPPA F-7 (FR-33): child sessions see neither the OS
                            // permission row nor the toggles — the prompt is never
                            // triggered and every location feature is forced off.
                            if childPostures.isLocationRestrictedForCurrentFlow {
                                ChildLocationDisabledNotice(
                                    isChildEvidenced: childPostures.isLocationRestrictionChildEvidenced
                                )
                            } else {
                                PermissionRow(
                                    title: "Location".localized,
                                    description: "Show your position on the map, where you found a plate and track your trip".localized,
                                    icon: "location.fill",
                                    status: locationPermissionStatus,
                                    statusColor: locationPermissionColor,
                                    onTap: handleLocationTap
                                )
                                SettingToggleRow(
                                    title: "Save location when marking plates".localized,
                                    description: "Store location data when you mark a plate as found".localized,
                                    isOn: $saveLocationWhenMarkingPlates
                                )

                                SettingToggleRow(
                                    title: "Show my location on large map".localized,
                                    description: "Display your current location on the full-screen map".localized,
                                    isOn: $showMyLocationOnLargeMap
                                )

                                SettingToggleRow(
                                    title: "Track my location during trips".localized,
                                    description: "Continuously track your location while a trip is active (Can be disabled at any time)".localized,
                                    isOn: $trackMyLocationDuringTrips
                                )
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)
                        .background(Color.Theme.cardBackground)
                        .cornerRadius(20)
                        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                        .listRowBackground(Color.clear)
                    } header: {
                        Text("Location".localized)
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(Color.Theme.primaryBlue)
                    }
                    .textCase(nil)
                    
                    // Voice Section
                    Section {
                        VStack(spacing: 12) {
                            PermissionRow(
                                title: "Microphone".localized,
                                description: "Voice input for logging plates".localized,
                                icon: "mic.fill",
                                status: microphonePermissionStatus,
                                statusColor: microphonePermissionColor,
                                onTap: handleMicrophoneTap
                            )
                            
                            PermissionRow(
                                title: "Speech Recognizer".localized,
                                description: "Understand spoken state names".localized,
                                icon: "waveform",
                                status: speechRecognitionPermissionStatus,
                                statusColor: speechRecognitionPermissionColor,
                                onTap: handleSpeechRecognitionTap
                            )
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)
                        .background(Color.Theme.cardBackground)
                        .cornerRadius(20)
                        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                        .listRowBackground(Color.clear)
                    } header: {
                        Text("Voice".localized)
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(Color.Theme.primaryBlue)
                    }
                    .textCase(nil)
                    
                    // Video Section
                    Section {
                        VStack(spacing: 12) {
                            PermissionRow(
                                title: "Camera".localized,
                                description: "Scan QR codes for Family and Friends".localized,
                                icon: "camera.fill",
                                status: cameraPermissionStatus,
                                statusColor: cameraPermissionColor,
                                onTap: handleCameraTap
                            )
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)
                        .background(Color.Theme.cardBackground)
                        .cornerRadius(20)
                        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                        .listRowBackground(Color.clear)
                    } header: {
                        Text("Video".localized)
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(Color.Theme.primaryBlue)
                    }
                    .textCase(nil)
                    
                    // Notifications Section
                    Section {
                        VStack(spacing: 12) {
                            // COPPA F-29 (FR-73b): an unconsented child may hold no FCM
                            // token, so the OS permission is neither shown nor requested.
                            // The per-category toggles below stay: they are stored prefs
                            // that take effect the moment consent arrives.
                            if childRestrictedMode.isPushPermissionRestrictedForCurrentFlow {
                                ChildPushDisabledNotice()
                            } else {
                                PermissionRow(
                                    title: "Notifications".localized,
                                    description: "Get notified about plates found and more".localized,
                                    icon: "bell.fill",
                                    status: notificationPermissionStatus,
                                    statusColor: notificationPermissionColor,
                                    onTap: handleNotificationTap
                                )
                            }

                            SettingToggleRow(
                                title: "Friend notifications".localized,
                                description: "Friend requests and other friend alerts".localized,
                                isOn: $notificationSettings.friend
                            )

                            SettingToggleRow(
                                title: "Family notifications".localized,
                                description: "Family invites, join updates, and related alerts".localized,
                                isOn: $notificationSettings.family
                            )

                            SettingToggleRow(
                                title: "Trip invite notifications".localized,
                                description: "Get notified when someone invites you to a trip".localized,
                                isOn: $notificationSettings.tripInvite
                            )

                            SettingToggleRow(
                                title: "Trip ended notifications".localized,
                                description: "Get notified when a trip you are on ends".localized,
                                isOn: $notificationSettings.tripEnded
                            )

                            SettingToggleRow(
                                title: "Plates found by opponents".localized,
                                description: "Get notified when another Passenger finds a plate in a competitive game, unless they’re on your team.".localized,
                                isOn: $notificationSettings.plateFoundByOpponent
                            )

                            SettingToggleRow(
                                title: "Plates found by teammates".localized,
                                description: "Get notified when another Passenger finds a plate in a collaborative game or on your team in a competitive game.".localized,
                                isOn: $notificationSettings.plateFoundByCoPilots
                            )

                            SettingToggleRow(
                                title: "Inactive trip reminders".localized,
                                description: "Remind you about active trips waiting for more finds".localized,
                                isOn: $notificationSettings.inactiveTripReminder
                            )

                            // COPPA F-29 (FR-73c): the marketing category is not offered to
                            // a child at all — consented or not. Consent covers the bounded
                            // family-trip categories above; nothing a parent consented to
                            // reaches promotional contact, and the amended §312.5(c)(7)
                            // internal-operations exception may not be used to prompt or
                            // encourage use of the service. `getFCMTokenForPush` refuses the
                            // category server-side regardless of what is stored; hiding the
                            // toggle is what stops a child being asked to opt in to
                            // something that would never be delivered.
                            if !childRestrictedMode.isMarketingPushToggleHidden {
                                SettingToggleRow(
                                    title: "Promotion & News".localized,
                                    description: "Receive promotional offers and app news".localized,
                                    isOn: $notificationSettings.promotionsAndNews
                                )
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)
                        .background(Color.Theme.cardBackground)
                        .cornerRadius(20)
                        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                        .listRowBackground(Color.clear)
                    } header: {
                        Text("Notifications".localized)
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(Color.Theme.primaryBlue)
                    }
                    .textCase(nil)
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Privacy & Permissions".localized)
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(true)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done".localized) {
                        if let onDone {
                            onDone()
                        } else {
                            dismiss()
                        }
                    }
                    .font(.system(.body, design: .rounded))
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.Theme.primaryBlue)
                    .accessibilityLabel("Done".localized)
                    .accessibilityHint("Closes this view".localized)
                }
            }
            .onAppear {
                checkPermissions()
                DeferredProfileSetupStore.shared.markTouched(.notifications, source: deferredSetupTouchSource)
                notificationSettings.configure(userId: notificationPrefsUserId)
                Task { await notificationSettings.loadIfNeeded() }
            }
            .onChange(of: locationManager.authorizationStatus) { oldValue, newValue in
                checkPermissions()
            }
            .onChange(of: notificationSettings.friend) { _, _ in
                Task { await notificationSettings.persistFromUI() }
            }
            .onChange(of: notificationSettings.family) { _, _ in
                Task { await notificationSettings.persistFromUI() }
            }
            .onChange(of: notificationSettings.tripInvite) { _, _ in
                Task { await notificationSettings.persistFromUI() }
            }
            .onChange(of: notificationSettings.tripEnded) { _, _ in
                Task { await notificationSettings.persistFromUI() }
            }
            .onChange(of: notificationSettings.plateFoundByOpponent) { _, _ in
                Task { await notificationSettings.persistFromUI() }
            }
            .onChange(of: notificationSettings.plateFoundByCoPilots) { _, _ in
                Task { await notificationSettings.persistFromUI() }
            }
            .onChange(of: notificationSettings.inactiveTripReminder) { _, _ in
                Task { await notificationSettings.persistFromUI() }
            }
            .onChange(of: notificationSettings.promotionsAndNews) { _, _ in
                Task { await notificationSettings.persistFromUI() }
            }
    }

    private var notificationPrefsUserId: String? {
        authService.currentUser?.firebaseUID ?? authService.currentUser?.id
    }
    
    // Permission status helpers
    private var locationPermissionStatus: String {
        switch locationManager.authorizationStatus {
        case .authorizedAlways:
            return "Allowed".localized
        case .authorizedWhenInUse:
            return "While App is Open".localized
        case .denied, .restricted:
            return "Disabled".localized
        case .notDetermined:
            return "Not Set".localized
        @unknown default:
            return "Unknown".localized
        }
    }
    
    private var locationPermissionColor: Color {
        switch locationManager.authorizationStatus {
        case .authorizedAlways:
            return .green
        case .authorizedWhenInUse:
            return Color.Theme.permissionYellow
        case .denied, .restricted:
            return .red
        case .notDetermined:
            return Color.Theme.permissionOrangeDark
        @unknown default:
            return Color.Theme.permissionOrangeDark
        }
    }
    
    private var microphonePermissionStatus: String {
        switch microphonePermission {
        case .granted:
            return "Allowed".localized
        case .denied:
            return "Disabled".localized
        case .undetermined:
            return "Not Set".localized
        @unknown default:
            return "Unknown".localized
        }
    }
    
    private var microphonePermissionColor: Color {
        switch microphonePermission {
        case .granted:
            return .green
        case .denied:
            return Color.Theme.permissionOrangeDark
        case .undetermined:
            return Color.Theme.permissionOrangeDark
        @unknown default:
            return Color.Theme.permissionOrangeDark
        }
    }
    
    private var speechRecognitionPermissionStatus: String {
        switch speechRecognitionPermission {
        case .authorized:
            return "Allowed".localized
        case .denied, .restricted:
            return "Disabled".localized
        case .notDetermined:
            return "Not Set".localized
        @unknown default:
            return "Unknown".localized
        }
    }
    
    private var speechRecognitionPermissionColor: Color {
        switch speechRecognitionPermission {
        case .authorized:
            return .green
        case .denied, .restricted:
            return Color.Theme.permissionOrangeDark
        case .notDetermined:
            return Color.Theme.permissionOrangeDark
        @unknown default:
            return Color.Theme.permissionOrangeDark
        }
    }
    
    private var cameraPermissionStatus: String {
        switch cameraPermission {
        case .authorized:
            return "Allowed".localized
        case .denied, .restricted:
            return "Disabled".localized
        case .notDetermined:
            return "Not Set".localized
        @unknown default:
            return "Unknown".localized
        }
    }
    
    private var cameraPermissionColor: Color {
        switch cameraPermission {
        case .authorized:
            return .green
        case .denied, .restricted:
            return Color.Theme.permissionOrangeDark
        case .notDetermined:
            return Color.Theme.permissionOrangeDark
        @unknown default:
            return Color.Theme.permissionOrangeDark
        }
    }
    
    private var notificationPermissionStatus: String {
        switch notificationPermission {
        case .authorized, .provisional, .ephemeral:
            return "Allowed".localized
        case .denied:
            return "Disabled".localized
        case .notDetermined:
            return "Not Set".localized
        @unknown default:
            return "Unknown".localized
        }
    }
    
    private var notificationPermissionColor: Color {
        switch notificationPermission {
        case .authorized, .provisional, .ephemeral:
            return .green
        case .denied:
            return Color.Theme.permissionOrangeDark
        case .notDetermined:
            return Color.Theme.permissionOrangeDark
        @unknown default:
            return Color.Theme.permissionOrangeDark
        }
    }
    
    private func checkPermissions() {
        // Check microphone permission
        microphonePermission = AVAudioSession.sharedInstance().recordPermission
        
        // Check speech recognition permission
        speechRecognitionPermission = SFSpeechRecognizer.authorizationStatus()
        
        // Check camera permission
        cameraPermission = AVCaptureDevice.authorizationStatus(for: .video)
        
        // Check notification permission
        Task {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            await MainActor.run {
                notificationPermission = settings.authorizationStatus
            }
        }
    }
    
    private func handleLocationTap() {
        switch locationManager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            // Allowed or While App is Open — open Settings
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        case .notDetermined:
            locationManager.requestAuthorization(askedByPlayer: true) // SRS L125: the player's own tap
        case .denied, .restricted:
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        @unknown default:
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        }
    }
    
    private func handleMicrophoneTap() {
        switch microphonePermission {
        case .granted:
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        case .undetermined:
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                Task { @MainActor in
                    microphonePermission = granted ? .granted : .denied
                }
            }
        case .denied:
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        @unknown default:
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        }
    }
    
    private func handleSpeechRecognitionTap() {
        switch speechRecognitionPermission {
        case .authorized:
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        case .notDetermined:
            SFSpeechRecognizer.requestAuthorization { status in
                Task { @MainActor in
                    speechRecognitionPermission = status
                }
            }
        case .denied, .restricted:
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        @unknown default:
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        }
    }
    
    private func handleCameraTap() {
        switch cameraPermission {
        case .authorized:
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        case .notDetermined:
            Task {
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                await MainActor.run {
                    cameraPermission = granted ? .authorized : .denied
                }
            }
        case .denied, .restricted:
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        @unknown default:
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        }
    }
    
    private func handleNotificationTap() {
        // FR-73(b): the row is not rendered for a restricted session, so this is
        // unreachable — kept because "the prompt is never triggered" is the requirement,
        // and a future caller of this handler should inherit the gate, not re-open it.
        guard !childRestrictedMode.isPushPermissionRestrictedForCurrentFlow else { return }
        switch notificationPermission {
        case .authorized, .provisional, .ephemeral:
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        case .notDetermined:
            Task {
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])
                await MainActor.run { checkPermissions() }
                await FirebaseMessagingService.shared.registerAgainIfNotificationsAllowed(after: .notificationPromptAnswered)
            }
        case .denied:
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        @unknown default:
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        }
    }
}

private struct PermissionRow: View {
    let title: String
    var description: String? = nil
    let icon: String
    let status: String
    let statusColor: Color
    let onTap: () -> Void
    
    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 16) {
                Image(systemName: icon)
                    .font(.system(size: 20))
                    .foregroundStyle(Color.Theme.primaryBlue)
                    .frame(width: 24)
                
                VStack(alignment: .leading, spacing: description != nil ? 4 : 6) {
                    Text(title)
                        .font(.system(.body, design: .rounded))
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.Theme.primaryBlue)
                    if let description {
                        Text(description)
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(Color.Theme.softBrown)
                    }
                }
                
                Spacer()
                
                Text(status)
                    .font(.system(.caption, design: .rounded))
                    .fontWeight(.semibold)
                    .foregroundStyle(statusColor)
              
                if statusColor != .green {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.Theme.primaryBlue)
                }
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.Theme.cardBackground)
            )
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
    }
}

