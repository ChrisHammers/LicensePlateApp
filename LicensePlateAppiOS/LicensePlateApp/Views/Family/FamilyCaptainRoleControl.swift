//
//  FamilyCaptainRoleControl.swift
//  LicensePlateApp
//
//  SRS L126 (owner 2026-12-23): "Captain is an adult, but the second one should be marked by
//  the creator." The creator's control on a member's row in Family Settings ("Make Captain" /
//  "Remove Captain role") and the confirmation that goes before the call. Render only: which
//  rows get a control, and what happens on confirm, is `FamilySettingsViewModel`'s.
//

import SwiftUI

/// One row under a member: the creator gives the Captain role or takes it back. Same look
/// as the child manage controls it sits beside (icon, footnote text, a 44-point target).
struct FamilyCaptainRoleControl: View {
    let action: FamilyCaptainRoleAction
    let memberDisplayName: String
    /// This row's change is on its way to the server.
    var isBusy: Bool = false
    /// Something else on the screen is in flight.
    var isDisabled: Bool = false
    let onTap: () -> Void

    private var title: String {
        switch action {
        case .make: return "family.captain.make".localized
        case .takeBack: return "family.captain.take_back".localized
        }
    }

    private var hint: String {
        switch action {
        case .make: return "family.captain.make_hint".localized
        case .takeBack: return "family.captain.take_back_hint".localized
        }
    }

    private var shownTitle: String { isBusy ? "family.captain.busy".localized : title }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 8) {
                if isBusy {
                    ProgressView()
                        .scaleEffect(0.8)
                } else {
                    Image(systemName: action == .make ? "star.circle" : "star.slash")
                        .font(.system(size: 13))
                        .accessibleDecorative()
                }
                Text(shownTitle)
                    .font(.system(.footnote, design: .rounded))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Color.Theme.primaryBlue)
            .frame(minHeight: 44, alignment: .center)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, 52)
        .padding(.bottom, 4)
        .disabled(isBusy || isDisabled)
        .accessibleButton(label: "\(shownTitle), \(memberDisplayName)", hint: hint)
    }
}

/// The confirmation before the call. Naming a Captain says what a Captain can do and tells
/// the creator to choose only a parent or legal guardian who is 18 or older; taking the role
/// back says what the member keeps. Split out so `FamilySettings.body` stays inside the type
/// checker's budget.
struct FamilyCaptainRolePresentation: ViewModifier {
    @ObservedObject var viewModel: FamilySettingsViewModel

    private var target: FamilyCaptainRoleTarget? { viewModel.captainRoleTarget }

    private var title: String {
        guard let target else { return "" }
        switch target.action {
        case .make: return "family.captain.make_title".localized(target.displayName)
        case .takeBack: return "family.captain.take_back_title".localized(target.displayName)
        }
    }

    private var message: String {
        guard let target else { return "" }
        switch target.action {
        case .make: return "family.captain.make_message".localized
        case .takeBack: return "family.captain.take_back_message".localized(target.displayName)
        }
    }

    func body(content: Content) -> some View {
        content.alert(
            title,
            isPresented: Binding(
                get: { viewModel.captainRoleTarget != nil },
                set: { if !$0 { viewModel.cancelCaptainRoleChange() } }
            )
        ) {
            Button("Cancel".localized, role: .cancel) {
                viewModel.cancelCaptainRoleChange()
            }
            if target?.action == .takeBack {
                Button("family.captain.take_back_confirm".localized, role: .destructive) {
                    viewModel.confirmCaptainRoleChange()
                }
            } else {
                Button("family.captain.make_confirm".localized) {
                    viewModel.confirmCaptainRoleChange()
                }
            }
        } message: {
            Text(message)
        }
    }
}

#Preview("Captain control — make") {
    List {
        FamilyCaptainRoleControl(action: .make, memberDisplayName: "Alex", onTap: {})
    }
}

#Preview("Captain control — take back, dark") {
    List {
        FamilyCaptainRoleControl(action: .takeBack, memberDisplayName: "Alex", onTap: {})
    }
    .preferredColorScheme(.dark)
}

#Preview("Captain control — saving") {
    List {
        FamilyCaptainRoleControl(action: .make, memberDisplayName: "Alex", isBusy: true, onTap: {})
    }
}

#Preview("Captain control — accessibility text size") {
    List {
        FamilyCaptainRoleControl(action: .takeBack, memberDisplayName: "Alex", onTap: {})
    }
    .environment(\.dynamicTypeSize, .accessibility3)
}
