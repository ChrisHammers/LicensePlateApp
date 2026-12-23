//
//  LocationInUseSignal.swift
//  LicensePlateApp
//
//  SRS L125 (owner 2026-12-21): while the app reads a teen's position in the foreground it
//  shows its own small sign. It is shown in its own window (`LocationSignalWindowHost`,
//  the pattern of `XpGainToastWindowHost`), one level above the app's window, so it stays
//  visible over every screen and every sheet, and under the XP toast and reward pop-up
//  windows (`.alert`, `.alert + 1`), which therefore always cover it, never the reverse.
//  It moves nothing and takes no touches (the window returns no view for any touch);
//  VoiceOver still reads it, as it reads the XP toast. It sits centred, just under a
//  standard inline navigation bar, no wider than `maxWidth`, so both top corners stay free
//  (navigation bar buttons; the large map's close button in the top right), whatever the
//  text size (the sign grows down, not sideways). In the background iOS shows its own
//  indicator (`showsBackgroundLocationIndicator`).
//

import Combine
import UIKit
import SwiftUI

/// The sign itself. The words carry the meaning; the symbol only reinforces it (never
/// colour alone). No animation, so nothing to change for Reduce Motion.
struct LocationInUseSignal: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "location.fill")
                .accessibilityHidden(true)
            Text("Location in use".localized)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
        }
        .font(.system(.footnote, design: .rounded).weight(.semibold))
        .foregroundStyle(Color.Theme.softBrown)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.Theme.cardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.Theme.softBrown.opacity(0.4), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Location in use".localized)
        .accessibilityHint("The app is reading your location now.".localized)
    }
}

/// The window's content: the sign only in a teen session whose rules say so, while a
/// position is read (`TeenLocationReads.showsSignal`). Draws nothing otherwise.
struct LocationInUseSignalOverlay: View {
    /// Below a standard inline navigation bar, so the bar's own items stay visible.
    static let topOffset: CGFloat = 44
    /// Leaves both top corners free (navigation bar buttons, the large map's close button).
    static let maxWidth: CGFloat = 240

    @ObservedObject private var locationManager = LocationManager.shared
    @ObservedObject private var childPostures = ChildSessionPostureCoordinator.shared

    var body: some View {
        if TeenLocationReads.showsSignal(
            childPostures.currentTeenRules,
            isReadingPosition: locationManager.isReadingPosition
        ) {
            LocationInUseSignal()
                .frame(maxWidth: Self.maxWidth)
                .padding(.top, Self.topOffset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .allowsHitTesting(false)
        }
    }
}

/// Takes no touch anywhere: every touch goes to the window below.
private final class LocationSignalPassthroughWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
}

/// SRS L125: shows the sign above the app's window, the way `XpGainToastWindowHost` shows the
/// XP toast. Installed once at launch (`LicensePlateAppApp`); the window exists only while
/// the sign shows and is hidden otherwise, so an adult's and a child's screens never get it.
@MainActor
final class LocationSignalWindowHost {
    static let shared = LocationSignalWindowHost()
    /// Above the app's window and its sheets; below the XP toast (`.alert`) and the reward
    /// pop-up (`.alert + 1`), so a pop-up's buttons are never covered.
    static let windowLevel = UIWindow.Level.normal + 1

    private var window: UIWindow?
    private var cancellables = Set<AnyCancellable>()
    private var isInstalled = false
    private var isShowing = false

    private init() {}

    func install() {
        guard !isInstalled else { return }
        isInstalled = true

        LocationManager.shared.$isReadingPosition
            .combineLatest(ChildSessionPostureCoordinator.shared.$currentTeenRules)
            .map { reading, rules in TeenLocationReads.showsSignal(rules, isReadingPosition: reading) }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] shows in
                self?.isShowing = shows
                shows ? self?.show() : self?.hide()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: UIScene.didActivateNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard self?.isShowing == true else { return }
                self?.show()
            }
            .store(in: &cancellables)
    }

    private func show() {
        guard let scene = activeWindowScene() else { return }
        if let existing = window, existing.windowScene !== scene {
            existing.isHidden = true
            existing.rootViewController = nil
            window = nil
        }
        let signWindow: UIWindow
        if let window {
            signWindow = window
        } else {
            let created = LocationSignalPassthroughWindow(windowScene: scene)
            created.windowLevel = Self.windowLevel
            created.backgroundColor = .clear
            let controller = UIHostingController(rootView: LocationInUseSignalOverlay())
            controller.view.backgroundColor = .clear
            created.rootViewController = controller
            window = created
            signWindow = created
        }
        signWindow.isHidden = false
    }

    private func hide() {
        window?.isHidden = true
    }

    private func activeWindowScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }
}

#Preview("Location in use sign") {
    LocationInUseSignal()
        .padding()
        .background(Color.Theme.background)
}

#Preview("Location in use sign, largest text") {
    LocationInUseSignal()
        .padding()
        .background(Color.Theme.background)
        .environment(\.dynamicTypeSize, .accessibility5)
}

#Preview("Location in use sign, dark") {
    LocationInUseSignal()
        .padding()
        .background(Color.Theme.background)
        .preferredColorScheme(.dark)
}
