//
//  FairnessAckWatermarkRemoteService.swift
//  LicensePlateApp
//
//  Step 13.2 — Read/write per-user fairness ack watermark under games/{id}/fairness_ack_watermarks/{uid}.
//

import Foundation
import FirebaseFirestore
import FirebaseFunctions

@MainActor
final class FairnessAckWatermarkRemoteService {

    static let shared = FairnessAckWatermarkRemoteService(cloudAccess: .live)

    private let db = Firestore.firestore()
    private let functions: Functions
    private let cloudAccess: SignedInCloudAccess

    init(functions: Functions = Functions.functions(), cloudAccess: SignedInCloudAccess = .allowsEverything) {
        self.functions = functions
        self.cloudAccess = cloudAccess
    }

    func fetchWatermark(tripSessionId: UUID, gameInstanceId: UUID, userId: String) async throws -> Date? {
        let ref = db.collection("trip_sessions").document(tripSessionId.uuidString)
            .collection("games").document(gameInstanceId.uuidString)
            .collection("fairness_ack_watermarks").document(userId)
        // SRS L105: with no sign-in the server refuses the read; the caller's `try?` sees a throw as today.
        guard cloudAccess.allows(.any, place: "fairness_mark_read") else { throw NoSignInRequestSkipped() }
        let snap = try await ref.getDocument()
        guard snap.exists, let ts = snap.get("lastAckAt") as? Timestamp else { return nil }
        return ts.dateValue()
    }

    func pushWatermark(tripSessionId: UUID, gameInstanceId: UUID, lastAckAt: Date) async throws {
        // SRS L105: with no sign-in the server refuses the call; the caller's catch sees a throw as today.
        guard cloudAccess.allows(.any, place: "fairness_mark_call") else { throw NoSignInRequestSkipped() }
        let fn = functions.httpsCallable("updateFairnessAckWatermark")
        _ = try await fn.call([
            "tripSessionId": tripSessionId.uuidString,
            "gameInstanceId": gameInstanceId.uuidString,
            "lastAckAtSeconds": lastAckAt.timeIntervalSince1970,
        ].addingClientMetadata())
    }
}
