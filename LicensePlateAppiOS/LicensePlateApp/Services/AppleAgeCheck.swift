//
//  AppleAgeCheck.swift
//  LicensePlateApp
//
//  SRS L47 (owner 2026-12-19: "Lets use apples code path now", "at age screen only"):
//  what Apple says about the person's age, reduced to the one fact the age screen uses.
//  Apple is asked only on iOS 26.2 or later, and only where Apple says an age law applies
//  to this person. Nothing Apple returns is stored, sent to a server or logged.
//
//  SRS L125 (owner 2026-12-21: "if apple says otherwise, we go with apple"): Apple is asked
//  with three lines (the consent age of the home place, 16 and the adult age) and its answer
//  is reduced to a band.
//

import DeclaredAgeRange
import Foundation
import UIKit

/// SRS L125: what Apple says about the person, against the lines of their home place.
enum AppleAgeBand: Equatable {
    /// Younger than the consent age of the place.
    case youngerThanConsentAge
    /// At or above the consent age and younger than the adult age, with both ends of Apple's
    /// range: the age screen compares the upper end with the pick and takes the cautious teen
    /// month from the lower end.
    case teen(lowerBound: Int, upperBound: Int)
    /// The adult age or older.
    case adult
}

/// Asks Apple about the person's age, for the age screen.
protocol AppleAgeChecking {
    /// The band Apple's range falls in, where an age law applies to this person. `nil`:
    /// Apple gave no answer (an older iOS, no age law applies here, the person declined, an
    /// error, no answer in time, or a range that spans a line).
    func ageBand(consentAge: Int, adultAge: Int) async -> AppleAgeBand?
}

/// The real check. On an iOS older than 26.2 it answers `nil` without touching Apple's
/// framework, which does not exist there.
struct AppleAgeRangeChecker: AppleAgeChecking {
    /// Apple's first question ("does an age law apply to this person?") shows nothing on
    /// screen, so it gets a short limit: without an answer in time, Apple is not asked for
    /// the age and the player's own answer decides.
    static let eligibilityTimeLimit: Duration = .seconds(5)

    func ageBand(consentAge: Int, adultAge: Int) async -> AppleAgeBand? {
        guard #available(iOS 26.2, *) else { return nil }
        // Apple's framework does not exist for an iPad app running on Apple Vision Pro.
        if ProcessInfo.processInfo.isiOSAppOnVision { return nil }
        let anAgeLawApplies = await AppleAgeAnswerTimeLimit.first(within: Self.eligibilityTimeLimit) {
            await DeclaredAgeRangeBridge.anAgeLawApplies()
        }
        guard anAgeLawApplies == true else { return nil }
        // No limit here: Apple may show its own sheet, and the person takes the time they
        // need on it. That sheet always ends with an answer, a decline or an error.
        return await DeclaredAgeRangeBridge.ageBand(consentAge: consentAge, adultAge: adultAge)
    }
}

/// How Apple's age range is read against the app's age line.
enum AppleAgeRangeReading {
    /// SRS L125: the lines Apple is asked with, lowest first: the consent age, 16 and the
    /// adult age (13, 16, 18; Quebec 14, 16, 18). A line that repeats is asked once.
    static func ageGates(consentAge: Int, adultAge: Int) -> [Int] {
        Array(Set([consentAge, 16, adultAge])).sorted()
    }

    /// Apple returns a range, either end of which may be missing; the upper end is the
    /// oldest age in the range. Younger: the range ends below the consent age. Adult: it
    /// starts at the adult age or above. Teen: it lies wholly between the two. Anything else
    /// (no ends, or a range that spans the consent age or the adult age) is no answer.
    static func band(consentAge: Int, adultAge: Int, lowerBound: Int?, upperBound: Int?) -> AppleAgeBand? {
        if let upperBound, upperBound < consentAge { return .youngerThanConsentAge }
        if let lowerBound, lowerBound >= adultAge { return .adult }
        if let lowerBound, let upperBound, lowerBound >= consentAge, upperBound < adultAge {
            return .teen(lowerBound: lowerBound, upperBound: upperBound)
        }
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

    static func ageBand(consentAge: Int, adultAge: Int) async -> AppleAgeBand? {
        do {
            guard let presenter = topViewController() else { return nil }
            let gates = AppleAgeRangeReading.ageGates(consentAge: consentAge, adultAge: adultAge)
            guard let first = gates.first else { return nil }
            let response = try await AgeRangeService.shared.requestAgeRange(
                ageGates: first,
                gates.count > 1 ? gates[1] : nil,
                gates.count > 2 ? gates[2] : nil,
                in: presenter
            )
            switch response {
            case .sharing(let range):
                return AppleAgeRangeReading.band(
                    consentAge: consentAge,
                    adultAge: adultAge,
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
