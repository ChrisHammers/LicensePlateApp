//
//  AvatarUnlockExplanationSheet.swift
//  LicensePlateApp
//
//  Sheet explaining locked avatar and upsell (e.g. Sign up to unlock).
//

import SwiftUI

/// Payload for presenting the unlock explanation sheet. Use with `sheet(item:)` so the sheet always has valid data.
struct AvatarUnlockSheetPayload: Identifiable, Equatable {
    let id = UUID()
    let unlockSource: AvatarUnlockSource
    let avatarName: String
    /// Set for an avatar earned through a rank or an achievement.
    var lockText: ProgressionItemLockText? = nil
}

struct AvatarUnlockExplanationSheet: View {
    let unlockSource: AvatarUnlockSource
    let avatarName: String
    let onDismiss: () -> Void
    /// SRS L37: the caller's answer from `LockedItemOfferPolicy` (via `PaywallViewModel`).
    /// Not used by any screen today (owner 2026-12-05: "12. Later").
    let offer: LockedItemOffer
    /// Called by "Upgrade" when `offer == .paywall`.
    var onShowPaywall: ((AvatarUnlockSource) -> Void)? = nil
    /// Called by "Create Account" when `offer == .createAccount`.
    var onCreateAccount: (() -> Void)? = nil
    /// What to do for a `.progression` avatar.
    var lockText: ProgressionItemLockText? = nil

    private var title: String {
        switch unlockSource {
        case .guest: return "Available to everyone".localized
        case .signedUp: return "Sign up to unlock".localized
        case .gold: return "Gold member avatar".localized
        case .royale: return "Royale member avatar".localized
        case .family: return "Join a family to unlock".localized
        case .familyPass: return "Family Pass avatar".localized
        case .founder: return "Founder exclusive".localized
        case .lifetime: return "Lifetime entitlement".localized
        case .achievement: return "Achievement unlock".localized
        case .seasonal: return "Seasonal unlock".localized
        case .specialPromotion: return "Special promotion".localized
        case .progression: return (lockText ?? .unavailable).instruction
        }
    }

    private var message: String {
        switch unlockSource {
        case .signedUp: return "Create an account to use this avatar and keep your progress on every device.".localized
        case .gold: return "Upgrade to Gold to unlock this avatar and more.".localized
        case .royale: return "Upgrade to Royale for access to this avatar.".localized
        case .family: return "Join or create a family to unlock family avatars.".localized
        case .familyPass: return "Your family's organizer has Gold or Royale—you get Family Pass avatars!".localized
        case .founder: return "This avatar is for our founding members.".localized
        case .lifetime: return "This avatar unlocks with an eligible Lifetime entitlement.".localized
        case .achievement: return "This avatar unlocks by completing an achievement.".localized
        case .seasonal, .specialPromotion: return "This avatar is available through a limited-time offer.".localized
        case .guest: return "This avatar is available to everyone.".localized
        case .progression: return (lockText ?? .unavailable).message
        }
    }
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Text(avatarName)
                    .font(.system(.title3, design: .rounded))
                    .fontWeight(.bold)
                AvatarLockOverlayView(unlockSource: unlockSource, style: .detailed, label: lockText?.label)
                Text(title)
                    .font(.system(.title2, design: .rounded))
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.Theme.primaryBlue)
                Text(message)
                    .font(.system(.body, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                switch offer {
                case .childNotice:
                    // COPPA F-7 (FR-34-amended/D-14): the CTA area stays for child
                    // sessions as parent-directed information — never the paywall.
                    ChildPremiumInlineNotice()
                        .padding(.horizontal, 24)
                        .padding(.top, 8)
                case .paywall, .createAccount:
                    let isPaywall = offer == .paywall
                    let label = (isPaywall ? "Upgrade" : "Create Account").localized
                    Button {
                        if isPaywall { onShowPaywall?(unlockSource) } else { onCreateAccount?() }
                    } label: {
                        Text(label)
                            .font(.system(.body, design: .rounded))
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Capsule().fill(Color.Theme.primaryBlue))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 8)
                    .accessibleButton(
                        label: label,
                        hint: (isPaywall ? "View premium plans" : "Opens create account").localized
                    )
                case .explainOnly:
                    EmptyView()
                }

                Spacer()
            }
            .padding(.top, 32)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done".localized) {
                        onDismiss()
                    }
                    .foregroundStyle(Color.Theme.primaryBlue)
                }
            }
        }
    }
}

#Preview {
    AvatarUnlockExplanationSheet(
        unlockSource: .signedUp,
        avatarName: "Dragon",
        onDismiss: {},
        offer: .createAccount
    )
}

// MARK: - Popup (overlay) variant for minor text; avoids second sheet when showing paywall

struct AvatarUnlockPopupView: View {
    let unlockSource: AvatarUnlockSource
    let avatarName: String
    let onDismiss: () -> Void
    /// SRS L37: the host's answer from `LockedItemOfferPolicy` (via `PaywallViewModel`).
    let offer: LockedItemOffer
    /// A guest's line on a Gold or Royale item; replaces `message` when set.
    var guestNoteKey: String? = nil
    /// Called by "Upgrade" when `offer == .paywall`.
    var onShowPaywall: ((AvatarUnlockSource) -> Void)? = nil
    /// Called by "Create Account" when `offer == .createAccount`.
    var onCreateAccount: (() -> Void)? = nil
    /// What to do for a `.progression` avatar.
    var lockText: ProgressionItemLockText? = nil

    private var title: String {
        switch unlockSource {
        case .guest: return "Available to everyone".localized
        case .signedUp: return "Sign up to unlock".localized
        case .gold: return "Gold member avatar".localized
        case .royale: return "Royale member avatar".localized
        case .family: return "Join a family to unlock".localized
        case .familyPass: return "Family Pass avatar".localized
        case .founder: return "Founder exclusive".localized
        case .lifetime: return "Lifetime entitlement".localized
        case .achievement: return "Achievement unlock".localized
        case .seasonal: return "Seasonal unlock".localized
        case .specialPromotion: return "Special promotion".localized
        case .progression: return (lockText ?? .unavailable).instruction
        }
    }

    private var message: String {
        switch unlockSource {
        case .signedUp: return "Create an account to use this avatar and keep your progress on every device.".localized
        case .gold: return "Upgrade to Gold to unlock this avatar and more.".localized
        case .royale: return "Upgrade to Royale for access to this avatar.".localized
        case .family: return "Join or create a family to unlock family avatars.".localized
        case .familyPass: return "Your family's organizer has Gold or Royale—you get Family Pass avatars!".localized
        case .founder: return "This avatar is for our founding members.".localized
        case .lifetime: return "This avatar unlocks with an eligible Lifetime entitlement.".localized
        case .achievement: return "This avatar unlocks by completing an achievement.".localized
        case .seasonal, .specialPromotion: return "This avatar is available through a limited-time offer.".localized
        case .guest: return "This avatar is available to everyone.".localized
        case .progression: return (lockText ?? .unavailable).message
        }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.4)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            VStack(spacing: 14) {
                Text(avatarName)
                    .font(.system(.headline, design: .rounded))
                    .fontWeight(.bold)
                AvatarLockOverlayView(unlockSource: unlockSource, style: .detailed, label: lockText?.label)
                Text(title)
                    .font(.system(.subheadline, design: .rounded))
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.Theme.primaryBlue)
                    .multilineTextAlignment(.center)
                Text(guestNoteKey?.localized ?? message)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Color.Theme.softBrown)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                // COPPA F-7 (FR-34-amended/D-14): child sessions keep the CTA area
                // as parent-directed information above the Done button.
                if offer == .childNotice {
                    ChildPremiumInlineNotice()
                }

                UnlockPopupButtonRow {
                    Button {
                        onDismiss()
                    } label: {
                        Text("Done".localized)
                            .font(.system(.subheadline, design: .rounded))
                            .fontWeight(.medium)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .foregroundStyle(Color.Theme.primaryBlue)
                    }
                    .accessibleButton(label: "Done".localized, hint: "Dismiss".localized)

                    LockedItemOfferButton(
                        offer: offer,
                        onShowPaywall: { onShowPaywall?(unlockSource) },
                        onCreateAccount: { onCreateAccount?() }
                    )
                }
            }
            .unlockPopupCard()
        }
    }
}

// MARK: - Shared popup chrome (avatar and license style unlock popups)

/// The popup card: 280 pt wide at normal text sizes; at accessibility sizes it takes the screen
/// width and scrolls when its text is taller than the screen, so nothing is clipped.
private struct UnlockPopupCardFrame: ViewModifier {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        let large = dynamicTypeSize.isAccessibilitySize
        let card = content
            .padding(20)
            .frame(maxWidth: large ? .infinity : 280)
            .background(Color.Theme.cardBackground, in: RoundedRectangle(cornerRadius: 16))
            .shadow(color: .black.opacity(0.2), radius: 12, x: 0, y: 4)
        ViewThatFits(in: .vertical) {
            card
            ScrollView { card.padding(.vertical, 12) }
                .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, large ? 16 : 0)
    }
}

extension View {
    func unlockPopupCard() -> some View { modifier(UnlockPopupCardFrame()) }
}

/// SRS L37: the second button of a locked-item popup. "Upgrade" (the paywall) for a registered
/// adult, "Create Account" for a guest, nothing for the other offers. Renders the offer only.
struct LockedItemOfferButton: View {
    let offer: LockedItemOffer
    let onShowPaywall: () -> Void
    let onCreateAccount: () -> Void

    var body: some View {
        switch offer {
        case .paywall:
            button("Upgrade".localized, hint: "View premium plans".localized, action: onShowPaywall)
        case .createAccount:
            button("Create Account".localized, hint: "Opens create account".localized, action: onCreateAccount)
        case .explainOnly, .childNotice:
            EmptyView()
        }
    }

    private func button(_ label: String, hint: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(.subheadline, design: .rounded))
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(Capsule().fill(Color.Theme.primaryBlue))
                .foregroundStyle(.white)
        }
        .accessibleButton(label: label, hint: hint)
    }
}

/// Done and Upgrade side by side; stacked at accessibility text sizes.
struct UnlockPopupButtonRow<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 10))
            : AnyLayout(HStackLayout(spacing: 12))
        layout { content() }
    }
}

extension ProgressionItemLockText {
    /// Previews only: the shipped catalog's Carbon Edition reward.
    static var previewRank: ProgressionItemLockText {
        ProgressionItemGrants(
            catalog: ProgressionCatalogProvider.shared.current, rankLevel: 1, earnedAchievementIds: []
        )
        .lockText(for: ProgressionCatalogItemRef(kind: .licenseStyle, id: "carbon"))
    }
}

#Preview("Popup - Gold") {
    ZStack {
        Color.gray.opacity(0.3).ignoresSafeArea()
        AvatarUnlockPopupView(
            unlockSource: .gold,
            avatarName: "Midnight Bat",
            onDismiss: {},
            offer: .paywall,
            onShowPaywall: { _ in }
        )
    }
}

#Preview("Popup - Sign up (guest)") {
    ZStack {
        Color.gray.opacity(0.3).ignoresSafeArea()
        AvatarUnlockPopupView(
            unlockSource: .signedUp,
            avatarName: "Construction Beaver",
            onDismiss: {},
            offer: .createAccount,
            onCreateAccount: {}
        )
    }
}

#Preview("Popup - Gold (guest), dark") {
    ZStack {
        Color.gray.opacity(0.3).ignoresSafeArea()
        AvatarUnlockPopupView(
            unlockSource: .gold,
            avatarName: "Midnight Bat",
            onDismiss: {},
            offer: .createAccount,
            guestNoteKey: LockedItemOfferPolicy.guestPaidItemNoteKey,
            onCreateAccount: {}
        )
    }
    .preferredColorScheme(.dark)
}

#Preview("Popup - Sign up (child), large text") {
    ZStack {
        Color.gray.opacity(0.3).ignoresSafeArea()
        AvatarUnlockPopupView(
            unlockSource: .signedUp,
            avatarName: "Construction Beaver",
            onDismiss: {},
            offer: .childNotice
        )
    }
    .dynamicTypeSize(.accessibility3)
}

#Preview("Popup - Rank reward (explain only)") {
    ZStack {
        Color.gray.opacity(0.3).ignoresSafeArea()
        AvatarUnlockPopupView(
            unlockSource: .progression,
            avatarName: "Scout Fox",
            onDismiss: {},
            offer: .explainOnly,
            lockText: .previewRank
        )
    }
}

#Preview("Popup - Founder (explain only)") {
    ZStack {
        Color.gray.opacity(0.3).ignoresSafeArea()
        AvatarUnlockPopupView(
            unlockSource: .founder,
            avatarName: "Scout Fox",
            onDismiss: {},
            offer: .explainOnly
        )
    }
}
