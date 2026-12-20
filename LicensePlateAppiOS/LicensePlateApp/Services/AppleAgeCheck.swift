//
//  AppleAgeCheck.swift
//  LicensePlateApp
//
//  SRS L47 (owner 2026-12-19: "Lets use apples code path now", "at age screen only"):
//  what Apple says about the person's age, reduced to the one fact the age screen uses.
//  Apple is asked only on iOS 26.2 or later, and only where Apple says an age law applies
//  to this person. Nothing Apple returns is stored, sent to a server or logged.
//

import DeclaredAgeRange
import Foundation
import UIKit

/// Asks Apple about the person's age, for the age screen.
protocol AppleAgeChecking {
    /// `true`: an age law applies to this person and Apple says they are younger than
    /// `ageLine`. `false`: Apple says they are not. `nil`: Apple gave no answer (an older
    /// iOS, no age law applies here, the person declined, an error, no answer in time).
    func isYoungerThan(_ ageLine: Int) async -> Bool?
}

/// The real check. On an iOS older than 26.2 it answers `nil` without touching Apple's
/// framework, which does not exist there.
struct AppleAgeRangeChecker: AppleAgeChecking {
    /// Apple's first question ("does an age law apply to this person?") shows nothing on
    /// screen, so it gets a short limit: without an answer in time, Apple is not asked for
    /// the age and the player's own answer decides.
    static let eligibilityTimeLimit: Duration = .seconds(5)

    func isYoungerThan(_ ageLine: Int) async -> Bool? {
        guard #available(iOS 26.2, *) else { return nil }
        // Apple's framework does not exist for an iPad app running on Apple Vision Pro.
        if ProcessInfo.processInfo.isiOSAppOnVision { return nil }
        let anAgeLawApplies = await AppleAgeAnswerTimeLimit.first(within: Self.eligibilityTimeLimit) {
            await DeclaredAgeRangeBridge.anAgeLawApplies()
        }
        guard anAgeLawApplies == true else { return nil }
        // No limit here: Apple may show its own sheet, and the person takes the time they
        // need on it. That sheet always ends with an answer, a decline or an error.
        return await DeclaredAgeRangeBridge.isYoungerThan(ageLine)
    }
}

/// How Apple's age range is read against the app's age line.
enum AppleAgeRangeReading {
    /// Apple returns a range, either end of which may be missing. Younger: the range ends
    /// below the line. Not younger: the range starts at the line or above. Anything else
    /// (no ends, or a range that spans the line) is no answer.
    static func isYounger(than ageLine: Int, lowerBound: Int?, upperBound: Int?) -> Bool? {
        if let upperBound, upperBound < ageLine { return true }
        if let lowerBound, lowerBound >= ageLine { return false }
        return nil
    }
}

/// A time limit for a call that cannot be cancelled.
enum AppleAgeAnswerTimeLimit {
    /// The operation's answer, or `nil` when it has none within the limit. The operation
    /// keeps running; an answer that comes late is dropped.
    static func first(
        within limit: Duration,
        _ operation: @escaping @MainActor () async -> Bool?
    ) async -> Bool? {
        let gate = OnceGate()
        return await withCheckedContinuation { (continuation: CheckedContinuation<Bool?, Never>) in
            Task { @MainActor in
                let answer = await operation()
                if gate.claim() { continuation.resume(returning: answer) }
            }
            Task { @MainActor in
                try? await Task.sleep(for: limit)
                if gate.claim() { continuation.resume(returning: nil) }
            }
        }
    }
}

/// Lets exactly one of two tasks answer.
@MainActor
private final class OnceGate {
    private var isClaimed = false

    func claim() -> Bool {
        guard !isClaimed else { return false }
        isClaimed = true
        return true
    }
}

/// The only code that touches Apple's Declared Age Range framework.
@available(iOS 26.2, *)
@MainActor
private enum DeclaredAgeRangeBridge {
    /// False where no age law applies to this person: then Apple is not asked for the age.
    static func anAgeLawApplies() async -> Bool? {
        try? await AgeRangeService.shared.isEligibleForAgeFeatures
    }

    static func isYoungerThan(_ ageLine: Int) async -> Bool? {
        do {
            guard let presenter = topViewController() else { return nil }
            let response = try await AgeRangeService.shared.requestAgeRange(ageGates: ageLine, in: presenter)
            switch response {
            case .sharing(let range):
                return AppleAgeRangeReading.isYounger(
                    than: ageLine,
                    lowerBound: range.lowerBound,
                    upperBound: range.upperBound
                )
            case .declinedSharing:
                return nil
            @unknown default:
                return nil
            }
        } catch {
            return nil
        }
    }

    /// The view controller on top, so Apple's sheet can also come up over a sheet of ours
    /// (the age question inside the Create Account form).
    private static func topViewController(controller: UIViewController? = nil) -> UIViewController? {
        let controller = controller ?? UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }?.rootViewController

        if let navigationController = controller as? UINavigationController {
            return topViewController(controller: navigationController.visibleViewController)
        }
        if let tabController = controller as? UITabBarController,
           let selected = tabController.selectedViewController {
            return topViewController(controller: selected)
        }
        if let presented = controller?.presentedViewController {
            return topViewController(controller: presented)
        }
        return controller
    }
}
