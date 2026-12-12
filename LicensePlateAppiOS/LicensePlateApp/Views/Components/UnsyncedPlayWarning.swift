//
//  UnsyncedPlayWarning.swift
//  LicensePlateApp
//
//  §3.1.1 item 26 (owner ruling 2026-10-06): the one warning shown before a deliberate
//  action signs the player out of their account on this device while play is still waiting
//  to upload. Render only — `UnsyncedPlayGuard` decides, the owning ViewModel holds the flag
//  and runs the choice.
//
//  Buttons name their outcomes (owner finding 2026-08-29), and the cancel role holds the
//  KEEP outcome: "Wait for sync" is the bold default; "Sign out anyway" is destructive (red
//  AND named, so the meaning never rests on colour). There is no neutral Cancel (the owner's
//  two choices), so backing out IS "Wait for sync". A system alert brings VoiceOver, Dynamic
//  Type and vertical button stacking for long translations.
//

import SwiftUI

extension View {
    func unsyncedPlayWarning(
        isPresented: Binding<Bool>,
        onWaitForSync: @escaping () -> Void,
        onSignOutAnyway: @escaping () -> Void
    ) -> some View {
        alert("unsynced_play.title".localized, isPresented: isPresented) {
            Button("unsynced_play.wait_for_sync".localized, role: .cancel, action: onWaitForSync)
            Button("unsynced_play.sign_out_anyway".localized, role: .destructive, action: onSignOutAnyway)
        } message: {
            Text("unsynced_play.message".localized)
        }
    }
}

// MARK: - Previews

/// The warning up over a minimal host, so the dialog state is reviewable without a dirty
/// upload queue. The alert is what is under review, not the Sign Out row.
private struct UnsyncedPlayWarningPreview: View {
    @State private var isPresented = true

    var body: some View {
        AppBackgroundView {
            Button("Sign Out".localized) { isPresented = true }
                .accessibleButton(label: "Sign Out".localized, hint: "profile.sign_out_hint".localized)
        }
        .unsyncedPlayWarning(
            isPresented: $isPresented,
            onWaitForSync: {},
            onSignOutAnyway: {}
        )
    }
}

#Preview("Unsynced play warning") {
    UnsyncedPlayWarningPreview()
}

#Preview("Unsynced play warning — dark, large text") {
    UnsyncedPlayWarningPreview()
        .preferredColorScheme(.dark)
        .environment(\.dynamicTypeSize, .accessibility2)
}
