//
//  TeenYoungerNotice.swift
//  LicensePlateApp
//
//  SRS L125 v2 (owner 2026-12-22), point 3: signing in to an account the server already
//  knows, when the answer given at this phone's age screen is older than the account's age
//  group. A title-less alert with one OK button, shown in its own window over whatever is
//  on screen (the sign-in sheet included). It never blocks: the player goes on with the
//  server's group. `TeenAgeRecordSync` decides when (once per answer and account, counted
//  only once the alert is on screen); this only shows it.
//

import SwiftUI
import UIKit

enum TeenYoungerNotice {
    static let messageKey = "teen.younger_notice.message"
    static let okKey = "OK"

    /// The notice's own window (like `RewardPopupWindowHost`), above sheets and other
    /// modals, so a sheet that is opening or closing never stops it. nil when none is shown.
    @MainActor private static var window: UIWindow?
    /// The alert reached the screen (its present completion ran).
    @MainActor private static var isOnScreen = false
    /// A present whose completion has not run by then is given up: the window goes, and it
    /// is reported as not shown (asked again at a later pass).
    static let presentTimeout: TimeInterval = 5

    @MainActor static func makeAlert(onDismiss: @escaping () -> Void = {}) -> UIAlertController {
        let alert = UIAlertController(title: nil, message: messageKey.localized, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: okKey.localized, style: .default) { _ in onDismiss() })
        return alert
    }

    /// Shows the alert in its own window. `onShown(true)` once it is on screen; `false`
    /// when it could not be shown (no active window scene, or one is already showing):
    /// the caller asks again at a later pass.
    @MainActor static func present(onShown: @escaping (Bool) -> Void = { _ in }) {
        guard window == nil, let scene = activeWindowScene() else {
            onShown(false)
            return
        }
        let host = UIWindow(windowScene: scene)
        host.windowLevel = .alert + 1
        let root = UIViewController()
        root.view.backgroundColor = .clear
        host.rootViewController = root
        host.isHidden = false
        window = host
        isOnScreen = false
        let alert = makeAlert(onDismiss: { tearDown(host) })
        root.present(alert, animated: true) {
            guard window === host else { return } // given up already
            isOnScreen = true
            onShown(true)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + presentTimeout) {
            MainActor.assumeIsolated {
                guard window === host, !isOnScreen else { return }
                tearDown(host)
                onShown(false)
            }
        }
    }

    @MainActor private static func tearDown(_ host: UIWindow) {
        guard window === host else { return }
        host.isHidden = true
        host.rootViewController = nil
        window = nil
        isOnScreen = false
    }

    @MainActor private static func activeWindowScene() -> UIWindowScene? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
    }
}

#if DEBUG
private struct TeenYoungerNoticePreviewHost: View {
    var body: some View {
        Button("Show the notice") { TeenYoungerNotice.present() }
            .buttonStyle(.borderedProminent)
            .onAppear { TeenYoungerNotice.present() }
    }
}

// The alert's text follows the app's language (`String.localized`), not a preview locale:
// run the preview with the scheme's language set to es-419 or fr-CA to see the others.
#Preview("Younger notice") {
    TeenYoungerNoticePreviewHost()
}

#Preview("Younger notice, largest text") {
    TeenYoungerNoticePreviewHost()
        .environment(\.dynamicTypeSize, .accessibility5)
}
#endif
