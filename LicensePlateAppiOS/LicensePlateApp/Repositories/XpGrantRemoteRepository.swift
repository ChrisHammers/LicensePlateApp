//
//  XpGrantRemoteRepository.swift
//  LicensePlateApp
//
//  Firestore listener for `user_progression/{uid}/xp_grants` (read-only; writes via Cloud Functions).
//
//  §3.1.1 item 12 (2026-09-16): this is the only layer allowed to know Firestore's cache/server
//  distinction, so the "did the SERVER confirm this binding yet" watermark lives here.
//  `hasReceivedInitialSnapshot` means "this binding delivered a SNAPSHOT" (cache or server) for
//  XpDisplayedTotalResolver / XpProgressViewModel / ProgressionXpDriftAfterSyncReporter;
//  `hasReceivedServerSnapshot` is the stricter signal the XP toast seals its history on.
//
//  Listen errors (2026-09-18): an errored listen sets NEITHER flag — until then the error callback
//  latched `hasReceivedInitialSnapshot` with `grants` empty, which certified a verified grant sum
//  of 0 to those readers — and Firestore never raises another event on that listener, so the
//  repository releases the dead registration and rebinds itself on a bounded backoff
//  (`ListenerRebindScheduler`). `bindingGeneration` is what makes that rebind safe.
//
//  SRS L140 (2026-12-30): the payment documents also complete the marks of a thinned progress
//  record (`PaidFindMarks`). This repository hands them to `UserProgressionRepository` as a
//  `PaymentDocumentsSource` and says after each change that they changed.
//

import Combine
import Foundation
import FirebaseFirestore

@MainActor
final class XpGrantRemoteRepository: ObservableObject {

    static let shared = XpGrantRemoteRepository()

    /// Attaches the `xp_grants` listener for a uid. A seam only: handing in a fake pins the listen
    /// lifecycle (an error never latches, the rebind is bounded) without a backend.
    typealias Attach = (
        _ userId: String,
        _ onEvent: @escaping (QuerySnapshot?, Error?) -> Void
    ) -> ListenerRegistration

    private let attach: Attach
    private let rebindScheduler: ListenerRebindScheduler
    private var listener: ListenerRegistration?
    private(set) var boundUserId: String?

    /// Bumped on every bind and on every teardown of a live binding. Two uses: a callback from a
    /// torn-down binding is dropped instead of clobbering the new binding's grants (the callback
    /// hops through `Task { @MainActor }` and can outlive `listener?.remove()`), and the XP toast
    /// keys its remote history line on `<uid>#<generation>` so a stop/start re-arms by construction.
    private(set) var bindingGeneration = 0

    @Published private(set) var grants: [UserXpGrant] = []
    @Published private(set) var hasReceivedInitialSnapshot = false
    /// True once THIS binding has delivered a snapshot the server confirmed
    /// (`snapshot.metadata.isFromCache == false`). Never cleared by a later from-cache event —
    /// only a rebind or a listen error clears it — so a mid-session network flap cannot re-open the
    /// toast watermark and swallow a grant earned during the flap. An errored listen never sets
    /// it: a denied or failed listen is not evidence about the server's grant set.
    @Published private(set) var hasReceivedServerSnapshot = false

    /// SRS L140: called after every change of `paymentDocuments(for:)`.
    var onPaymentDocumentsChanged: (@MainActor () -> Void)?
    /// True from a listen error until the rebind it scheduled (or a stop): the documents are
    /// about to be asked for again, so they still count as loading. False when no rebind will
    /// help: the budget is spent, or the phone itself refused the listen because nobody is
    /// signed in (`NoSignInRequestSkipped`).
    private var rebindIsPending = false

    private convenience init() {
        // `includeMetadataChanges: true` is required, not cosmetic. Without it a warm-cache relaunch
        // whose document set is unchanged never delivers a server-confirmed callback (the pure
        // cache→server sync-state event is suppressed), the watermark below never opens, and the
        // first genuinely new grant is absorbed instead of toasted. The FIRST raised snapshot — the
        // one that flips `hasReceivedInitialSnapshot` — is identical with and without the flag, so
        // the other readers of that flag are unaffected.
        self.init(
            attach: { userId, onEvent in
                Firestore.firestore().collection("user_progression")
                    .document(userId)
                    .collection("xp_grants")
                    .addSnapshotListener(ifAllowedBy: .live, .own, key: userId, place: "xp_grants", replaysCachedCopy: false, includeMetadataChanges: true, listener: onEvent)
            },
            rebindScheduler: ListenerRebindScheduler()
        )
    }

    init(attach: @escaping Attach, rebindScheduler: ListenerRebindScheduler) {
        self.attach = attach
        self.rebindScheduler = rebindScheduler
    }

    var verifiedTotalXp: Int {
        grants.reduce(0) { $0 + $1.amount }
    }

    func startListening(userId: String) {
        guard !userId.isEmpty else { return }
        if boundUserId == userId, listener != nil { return }
        stopListening()
        bind(userId: userId)
    }

    /// One binding = one generation. Shared by `startListening` and the rebind after a listen
    /// error; only the former refills the rebind budget (through `stopListening`).
    private func bind(userId: String) {
        bindingGeneration &+= 1
        boundUserId = userId
        hasReceivedInitialSnapshot = false
        hasReceivedServerSnapshot = false
        grants = []
        rebindIsPending = false

        let generation = bindingGeneration
        #if DEBUG
        let boundAt = Date()
        #endif
        XpToastDiagnostics.log("bind gen=\(generation) uid=\(XpToastDiagnostics.shortUid(userId))")

        listener = attach(userId) { [weak self] snapshot, error in
            Task { @MainActor in
                guard let self else { return }
                guard self.bindingGeneration == generation else {
                    XpToastDiagnostics.log(
                        "snap.stale gen=\(generation) current=\(self.bindingGeneration) dropped"
                    )
                    return
                }
                #if DEBUG
                let dtMs = Int(Date().timeIntervalSince(boundAt) * 1000)
                #else
                let dtMs = 0
                #endif
                if let error {
                    let ns = error as NSError
                    XpToastDiagnostics.log(
                        "snap.error gen=\(generation) dtMs=\(dtMs) domain=\(ns.domain) code=\(ns.code) desc=\(error.localizedDescription)"
                    )
                    self.listenFailed(
                        userId: userId,
                        generation: generation,
                        aRebindCanHelp: !(error is NoSignInRequestSkipped)
                    )
                    return
                }
                guard let snapshot else { return }
                let decoded = snapshot.documents
                    .compactMap { Self.decodeGrant(documentId: $0.documentID, data: $0.data()) }
                self.receive(grants: decoded, isFromCache: snapshot.metadata.isFromCache)
                XpToastDiagnostics.log(
                    "snap gen=\(generation) fromCache=\(snapshot.metadata.isFromCache ? 1 : 0) docs=\(snapshot.documents.count) decoded=\(decoded.count) serverSealed=\(self.hasReceivedServerSnapshot ? 1 : 0) dtMs=\(dtMs)"
                )
            }
        }
        // SRS L140: the listen is attached, so the documents are "loading" from here on.
        onPaymentDocumentsChanged?()
    }

    /// One delivered set of payment documents. Not private only for the tests: a Firestore
    /// `QuerySnapshot` cannot be made by hand.
    func receive(grants delivered: [UserXpGrant], isFromCache: Bool) {
        let decoded = delivered.sorted { lhs, rhs in
            let l = lhs.grantedAt ?? .distantPast
            let r = rhs.grantedAt ?? .distantPast
            if l != r { return l < r }
            return lhs.grantId < rhs.grantId
        }
        // Publish order is load-bearing: `grants` must be published before either flag, or an
        // observer woken by the flag could act on a watermark certifying a snapshot it cannot yet
        // read. The `!=` check keeps the extra metadata callbacks from churning every
        // objectWillChange subscriber.
        if decoded != grants {
            grants = decoded
        }
        if !isFromCache, !hasReceivedServerSnapshot {
            hasReceivedServerSnapshot = true
        }
        if !hasReceivedInitialSnapshot {
            hasReceivedInitialSnapshot = true
        }
        if !isFromCache {
            rebindScheduler.noteServerConfirmedSnapshot()
        }
        onPaymentDocumentsChanged?()
    }

    /// The listen is dead (see `ListenerRebindScheduler`). Release the registration so the same-uid
    /// guard in `startListening` stops mistaking it for a live one, and fall back to "no snapshot":
    /// an errored listen is no evidence about the grant set, so neither flag may go on certifying
    /// `grants` to the verified-total readers. `boundUserId` stays — the binding is still wanted,
    /// and the XP toast fails closed on a uid mismatch. The rebind is a full `bind`, so the toast
    /// re-earns its seal on the new generation: a grant that lands during the outage is absorbed,
    /// never replayed (OD-15's accepted-loss class).
    private func listenFailed(userId: String, generation: Int, aRebindCanHelp: Bool) {
        listener?.remove()
        listener = nil
        if hasReceivedInitialSnapshot { hasReceivedInitialSnapshot = false }
        if hasReceivedServerSnapshot { hasReceivedServerSnapshot = false }
        if !grants.isEmpty { grants = [] }
        let delay = rebindScheduler.scheduleRebind { [weak self] in
            // A stop or a uid change in the meantime bumped the generation: that binding wins.
            guard let self, self.bindingGeneration == generation else { return }
            self.bind(userId: userId)
        }
        rebindIsPending = delay != nil && aRebindCanHelp
        onPaymentDocumentsChanged?()
        XpToastDiagnostics.log("snap.error gen=\(generation) \(ListenerRebindScheduler.describe(delay))")
    }

    func stopListening() {
        rebindScheduler.reset()
        let wasBound = listener != nil || boundUserId != nil
        listener?.remove()
        listener = nil
        if wasBound {
            XpToastDiagnostics.log(
                "unbind gen=\(bindingGeneration) uid=\(XpToastDiagnostics.shortUid(boundUserId))"
            )
            // A torn-down binding must never be mistaken for a sealed one, and its in-flight
            // callback must not land on whatever binds next.
            bindingGeneration &+= 1
        }
        boundUserId = nil
        grants = []
        hasReceivedInitialSnapshot = false
        hasReceivedServerSnapshot = false
        rebindIsPending = false
        onPaymentDocumentsChanged?()
    }

    private static func decodeGrant(documentId: String, data: [String: Any]) -> UserXpGrant? {
        let amount = intValue(data["amount"])
        guard amount > 0 else { return nil }
        let grantId = (data["grantId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let reason = (data["reason"] as? String) ?? "unknown"
        let sourceType = (data["sourceType"] as? String) ?? "unknown"
        let sourceId = (data["sourceId"] as? String) ?? documentId
        let idempotencyKey = (data["idempotencyKey"] as? String) ?? documentId
        return UserXpGrant(
            grantId: (grantId?.isEmpty == false ? grantId! : documentId),
            amount: amount,
            reason: reason,
            sourceType: sourceType,
            sourceId: sourceId,
            idempotencyKey: idempotencyKey,
            sessionId: data["sessionId"] as? String,
            achievementId: data["achievementId"] as? String,
            xpRewardAtGrant: optionalIntValue(data["xpRewardAtGrant"]),
            grantedAt: (data["grantedAt"] as? Timestamp)?.dateValue()
        )
    }

    private static func intValue(_ any: Any?) -> Int {
        if let i = any as? Int { return i }
        if let n = any as? NSNumber { return n.intValue }
        if let d = any as? Double { return Int(d) }
        return 0
    }

    private static func optionalIntValue(_ any: Any?) -> Int? {
        guard any != nil else { return nil }
        let value = intValue(any)
        return value
    }
}

// MARK: - SRS L140: the payment documents, for the progress record

extension XpGrantRemoteRepository: PaymentDocumentsSource {

    /// `loading` from the moment the listen is attached, and again from a listen error until the
    /// rebind it scheduled: a record that arrives in that time waits for the documents instead
    /// of going out short. `unavailable` only when they will not come: nobody asked for this
    /// player, the rebind budget is spent, or the phone refused the listen itself (no sign-in).
    func paymentDocuments(for userId: String) -> PaymentDocuments {
        guard !userId.isEmpty, boundUserId == userId else { return .unavailable }
        guard listener != nil else {
            return rebindIsPending ? PaymentDocuments(state: .loading, grants: []) : .unavailable
        }
        if hasReceivedServerSnapshot { return PaymentDocuments(state: .confirmed, grants: grants) }
        if hasReceivedInitialSnapshot { return PaymentDocuments(state: .fromCache, grants: grants) }
        return PaymentDocuments(state: .loading, grants: [])
    }
}
