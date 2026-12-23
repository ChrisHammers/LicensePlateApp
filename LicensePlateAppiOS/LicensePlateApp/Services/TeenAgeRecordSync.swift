//
//  TeenAgeRecordSync.swift
//  LicensePlateApp
//
//  SRS L125 v2 (owner 2026-12-22, "Teen should be similar to child, in terms of how it is
//  set"): the server decides the age group; the phone takes it.
//
//  - Each start (a launch or a sign-in): for the signed-in account, `users/{uid}/private/age`
//    is read once from the server (never the cache) and taken for that account
//    (`AgeGateStore.recordTakenAdultYearMonth`). The phone's own answer and its month are
//    never changed by it: only they are carried across a sign-out and declared for an
//    account made on them. A record whose month has passed is deleted (the rules allow
//    it; a refused delete changes nothing) and taken as no record. That delete is the only
//    write this phone makes to the record.
//  - Signing in to an account the server already knows: the answer given at this phone's
//    age screen is compared with the server's group once per answer and account; when the
//    answer is OLDER, the "marked as younger" notice is shown. Counted only once the
//    notice is on screen. It never blocks.
//  - An account made on this phone during a 13-to-17 answer is declared instead
//    (`declarePending`, from the sign-up sites, the profile save, and again at each start
//    while it has not landed). Until it lands, "no record" is not taken: the answer's month
//    stays; a record a parent set is taken.
//
//  Everything here is scoped to one sign-in of one account: a sign-out or another account
//  starts over. A read that fails runs again at the next posture pass (no timer, no polling).
//

import Foundation
import FirebaseAuth
import FirebaseCore
import FirebaseFunctions

@MainActor
final class TeenAgeRecordSync {
    static let shared = TeenAgeRecordSync()

    struct Dependencies {
        /// `UserRepository.fetchAdultYearMonth`: nil when there is no record.
        var fetchServerMonth: (String) async throws -> Int?
        var deleteServerMonth: (String) -> Void
        var phoneCategory: () -> AgeGateCategory?
        /// The answer's own month (`AgeGateStore.adultYearMonth`).
        var answerMonth: () -> Int?
        /// Removes the answer's month once it has passed (`AgeGateStore.recordAdultYearMonth`).
        var clearAnswerMonth: () -> Void
        /// `AgeGateStore.answerKey`: nil without an answer.
        var phoneAnswerKey: () -> String?
        /// `AgeGateStore.takenAdultYearMonth` / `recordTakenAdultYearMonth`.
        var takenMonth: (String) -> Int??
        var setTakenMonth: (String, Int?) -> Void
        var pendingDeclaration: (String) -> TeenDeclaration?
        /// `UserRepository.declareTeenRegistration`.
        var sendDeclaration: (TeenDeclaration) async throws -> TeenDeclarationPolicy.Reply
        var settleDeclaration: (String) -> Void
        /// `AgeGateStore.hasComparedTeenAnswer` / `markTeenAnswerCompared`.
        var hasCompared: (String, String) -> Bool
        var markCompared: (String, String) -> Void
        var currentUid: () -> String?
        var currentYearMonth: () -> Int
        /// Re-runs the postures so ads, analytics and the reminders follow a taken month.
        var reapplyPostures: () -> Void
        /// `TeenYoungerNotice.present`: calls back with true once the notice is on screen.
        var showYoungerNotice: (@escaping (Bool) -> Void) -> Void

        @MainActor static func live() -> Dependencies {
            Dependencies(
                fetchServerMonth: { try await UserRepository.shared.fetchAdultYearMonth(userId: $0) },
                deleteServerMonth: { UserRepository.shared.deleteAdultYearMonthOnce(userId: $0) },
                phoneCategory: { AgeGateStore.shared.category },
                answerMonth: { AgeGateStore.shared.adultYearMonth },
                clearAnswerMonth: { AgeGateStore.shared.recordAdultYearMonth(nil) },
                phoneAnswerKey: { AgeGateStore.shared.answerKey },
                takenMonth: { AgeGateStore.shared.takenAdultYearMonth(forUserId: $0) },
                setTakenMonth: { AgeGateStore.shared.recordTakenAdultYearMonth($1, userId: $0) },
                pendingDeclaration: { AgeGateStore.shared.pendingTeenDeclaration(forUserId: $0) },
                sendDeclaration: { try await UserRepository.shared.declareTeenRegistration($0) },
                settleDeclaration: { AgeGateStore.shared.settleTeenDeclaration(userId: $0) },
                hasCompared: { AgeGateStore.shared.hasComparedTeenAnswer(userId: $0, answerKey: $1) },
                markCompared: { AgeGateStore.shared.markTeenAnswerCompared(userId: $0, answerKey: $1) },
                currentUid: { FirebaseApp.app() != nil ? Auth.auth().currentUser?.uid : nil },
                currentYearMonth: { TeenDeclarationPolicy.currentYearMonth(.now) },
                reapplyPostures: { ChildSessionPostureCoordinator.shared.applyPostures(trigger: .ageResolution) },
                showYoungerNotice: { TeenYoungerNotice.present(onShown: $0) }
            )
        }
    }

    private var deps: Dependencies

    // One sign-in of one account. Any other uid (nil included) starts a new one.
    private var sessionUid: String?
    private var sessionToken = 0
    /// This sign-in's one server read: the record's month, or `.some(nil)` (none).
    private var readMonth: Int??
    private var isReading = false
    /// The account's own declaration landed in this sign-in: its reply was taken.
    private var declaredThisSession = false
    /// The pending declaration was sent again at this start.
    private var declarationRetriedThisSession = false
    /// Declarations in flight, by account (the sign-up site and a start never send twice).
    private var declaringUserIds: Set<String> = []
    private var isNoticeInFlight = false

    init(dependencies: Dependencies? = nil) {
        self.deps = dependencies ?? Dependencies.live()
    }

    func hasRead(_ uid: String) -> Bool { sessionUid == uid && readMonth != nil }

    /// Called by every posture pass. `fresh` is this session's fresh read of the child flag
    /// (nil until it arrives). Returns the start's task when one starts (tests await it).
    @discardableResult
    func postureDidApply(uid: String?, fresh: Bool?, posture: ChildSessionPosture) -> Task<Void, Never>? {
        removePassedAnswerMonth()
        beginSessionIfNeeded(uid)
        guard let uid, !uid.isEmpty else { return nil }
        if fresh == true {
            // A child account: compared once; the coordinator drops its taken month. A teen
            // declaration still owed is dropped (the server does nothing for a child), so it
            // can never later write "teen" over a parent's change.
            if deps.pendingDeclaration(uid) != nil {
                deps.settleDeclaration(uid)
            }
            compareOnce(uid: uid, serverGroup: .child)
            return nil
        }
        // The read waits for the fresh child flag (child wins), and never runs in a child
        // posture (the coordinator drops the month there; taking it back would loop).
        guard fresh == false, posture != .childDirected, !declaredThisSession else { return nil }
        if let month = readMonth {
            settle(uid: uid, serverMonth: month)
            return nil
        }
        guard !isReading else { return nil }
        isReading = true
        let token = sessionToken
        return Task { await start(uid: uid, token: token) }
    }

    /// Sends the account's pending declaration (the sign-up sites, the profile save, and a
    /// start). True when it landed.
    @discardableResult
    func declarePending(uid: String) async -> Bool {
        guard let declaration = deps.pendingDeclaration(uid), !declaringUserIds.contains(uid) else { return false }
        declaringUserIds.insert(uid)
        defer { declaringUserIds.remove(uid) }
        do {
            let reply = try await deps.sendDeclaration(declaration)
            deps.settleDeclaration(uid)
            declarationDidLand(uid: uid, reply: reply)
            return true
        } catch {
            let nsError = error as NSError
            let code = nsError.domain == FunctionsErrorDomain ? nsError.code : nil
            // The server refused the month or the source: sending it again cannot succeed.
            if TeenDeclarationPolicy.dropsPending(afterErrorCode: code) {
                deps.settleDeclaration(uid)
            }
            return false
        }
    }

    /// The account's own declaration landed: its reply is taken, for this sign-in of that
    /// account only. A reply for an account no longer signed in is not taken here: that
    /// account's next sign-in reads the record the declaration made.
    func declarationDidLand(uid: String, reply: TeenDeclarationPolicy.Reply) {
        guard deps.currentUid() == uid else { return }
        beginSessionIfNeeded(uid)
        declaredThisSession = true
        guard reply.group == .teen else { return } // a child: the child flag's own read settles it
        var month = reply.adultYearMonth
        // A stored record whose month has passed (the server keeps the first one sent).
        if let stored = month, stored < deps.currentYearMonth() {
            deps.deleteServerMonth(uid)
            month = nil
        }
        readMonth = .some(month)
        take(uid: uid, month: month)
    }

    private func beginSessionIfNeeded(_ uid: String?) {
        guard uid != sessionUid else { return }
        sessionUid = uid
        sessionToken += 1
        readMonth = nil
        isReading = false
        declaredThisSession = false
        declarationRetriedThisSession = false
    }

    /// The answer's month passed: that answer is an adult now. Cleared on the phone only.
    private func removePassedAnswerMonth() {
        guard let month = deps.answerMonth(), month < deps.currentYearMonth() else { return }
        deps.clearAnswerMonth()
    }

    private func start(uid: String, token: Int) async {
        defer { if token == sessionToken { isReading = false } }
        // The account's own onboarding answer, not yet landed: sent again once per start.
        if deps.pendingDeclaration(uid) != nil, !declarationRetriedThisSession {
            declarationRetriedThisSession = true
            if await declarePending(uid: uid), token == sessionToken { return }
        }
        guard token == sessionToken else { return }
        let serverMonth: Int?
        do {
            serverMonth = try await deps.fetchServerMonth(uid)
        } catch {
            #if DEBUG
            print("⚠️ Failed to read the teen age record: \(error.localizedDescription)")
            #endif
            return // the next posture pass reads again
        }
        guard token == sessionToken, deps.currentUid() == uid, !declaredThisSession else { return }
        readMonth = .some(serverMonth)
        settle(uid: uid, serverMonth: serverMonth)
    }

    /// Compare (once), then take the server's group.
    private func settle(uid: String, serverMonth: Int?) {
        let now = deps.currentYearMonth()
        var month = serverMonth
        if let stored = month, stored < now {
            deps.deleteServerMonth(uid)
            readMonth = .some(nil)
            month = nil
        }
        compareOnce(
            uid: uid,
            serverGroup: TeenComparisonPolicy.serverGroup(isChildAccount: false, recordMonth: month, currentYearMonth: now)
        )
        // A declaration that has not landed: "no record" is the missing declaration, not the
        // server's group; the answer's month stays. A record (a parent's) is taken.
        if month == nil, deps.pendingDeclaration(uid) != nil { return }
        take(uid: uid, month: month)
    }

    private func take(uid: String, month: Int?) {
        guard deps.currentUid() == uid else { return }
        if let taken = deps.takenMonth(uid), taken == month { return }
        deps.setTakenMonth(uid, month)
        // Only a real change re-runs the postures; the re-run settles again and takes
        // nothing (no loop).
        deps.reapplyPostures()
    }

    private func compareOnce(uid: String, serverGroup: TeenAgeGroup) {
        guard !declaredThisSession, !isNoticeInFlight,
              let answerKey = deps.phoneAnswerKey(),
              !deps.hasCompared(uid, answerKey) else { return }
        let phoneGroup = TeenComparisonPolicy.phoneGroup(
            category: deps.phoneCategory(),
            adultYearMonth: deps.answerMonth(),
            currentYearMonth: deps.currentYearMonth()
        )
        guard TeenComparisonPolicy.showsNotice(phoneGroup: phoneGroup, serverGroup: serverGroup) else {
            deps.markCompared(uid, answerKey)
            return
        }
        // Counted once it is on screen; not shown (no active window) = asked again next pass.
        isNoticeInFlight = true
        deps.showYoungerNotice { [weak self] shown in
            guard let self else { return }
            self.isNoticeInFlight = false
            if shown { self.deps.markCompared(uid, answerKey) }
        }
    }
}
