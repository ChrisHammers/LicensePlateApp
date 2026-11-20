//
//  CrashReportingService.swift
//  LicensePlateApp
//
//  Step 18 — Thin Crashlytics wrapper so app code does not import Crashlytics directly.
//

import Foundation

#if canImport(FirebaseCrashlytics)
import FirebaseCrashlytics
#endif

@MainActor
final class CrashReportingService {
    static let shared = CrashReportingService()

    private init() {}

    /// Crashlytics collection needs no call of its own: linking the SDK plus
    /// `FirebaseApp.configure` enables it, and crash reporting is internal-ops, so it is
    /// permitted before age resolution (FR-46).
    ///
    /// COPPA F-16 (FR-58): this seam stays analytics-free. It used to log
    /// `crash_reporting_configured` from inside the launch path, which — on a relaunch
    /// after a resolved session, where the persisted collection switch is still ON —
    /// was an event collected before the holds were installed.
    func configure() {}

    func record(error: Error, context: String) {
        let outgoing = Self.outgoingRecord(error: error, context: context)
        #if canImport(FirebaseCrashlytics)
        Crashlytics.crashlytics().record(error: outgoing.error, userInfo: ["context": outgoing.context])
        #endif
        AnalyticsService.shared.log(.crashReportingNonFatalRecorded(context: outgoing.context))
    }

    /// COPPA F-62 S1 (FR-102): the record exactly as it leaves the device. Crashlytics runs
    /// for every session, so the error keeps its domain and code, its description is
    /// free-text scrubbed, its other `userInfo` is dropped, and the context is free-text
    /// scrubbed. The same in every session posture.
    nonisolated static func outgoingRecord(error: Error, context: String) -> (error: NSError, context: String) {
        (EgressTextSanitizer.sanitizedError(error), EgressTextSanitizer.scrubFreeText(context))
    }
}
