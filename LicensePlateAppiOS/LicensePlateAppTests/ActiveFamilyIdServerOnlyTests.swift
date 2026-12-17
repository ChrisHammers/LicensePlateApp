//
//  ActiveFamilyIdServerOnlyTests.swift
//  LicensePlateAppTests
//
//  SRS v3 §3.1.1 item 40 (COPPA FR-28): `users/{uid}.activeFamilyId` is the consent proxy
//  every FR-28 gate reads, and since item 40 the rules refuse any client change to it
//  (`userDocPreservesServerControlledFields` / `userDocCreateOmitsServerControlledFields`).
//  The app must therefore never send it: a stale local value would otherwise get every
//  profile save refused. T2 — behavioural on the dictionary builder, plus a source pin for
//  the write paths that cannot run in a unit test.
//

import Foundation
import Testing
@testable import LicensePlateApp

@MainActor
struct ActiveFamilyIdServerOnlyTests {

    /// The profile document the app builds never carries the key — with a family…
    @Test func profileDataOmitsActiveFamilyIdForAFamilyMember() {
        let auth = FirebaseAuthService()
        let user = AppUser(
            id: "uid-fam",
            userName: "FamMember",
            wasEverInFamily: true,
            activeFamilyId: "fam1",
            firebaseUID: "uid-fam"
        )
        let data = auth.firestoreDataFromAppUser(user)
        #expect(data["activeFamilyId"] == nil)
        #expect(!data.keys.contains("activeFamilyId"))
        // The ordinary profile still goes out (the builder was not emptied by mistake).
        #expect(data["userName"] as? String == "FamMember")
    }

    /// …and without one (nothing is sent as a delete either).
    @Test func profileDataOmitsActiveFamilyIdWithoutAFamily() {
        let auth = FirebaseAuthService()
        let user = AppUser(id: "uid-solo", userName: "Solo", firebaseUID: "uid-solo")
        let data = auth.firestoreDataFromAppUser(user)
        #expect(!data.keys.contains("activeFamilyId"))
    }

    /// SRS L104: the profile payload never carries the creation date (it is set once, in its
    /// own write); `lastUpdated` still goes out with every save.
    @Test func profileDataHasNoCreatedAtAndKeepsLastUpdated() {
        let auth = FirebaseAuthService()
        let user = AppUser(
            id: "uid-date",
            userName: "Dated",
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            lastUpdated: Date(timeIntervalSince1970: 1_765_000_000),
            firebaseUID: "uid-date"
        )
        let data = auth.firestoreDataFromAppUser(user)
        #expect(!data.keys.contains("createdAt"))
        #expect(data["lastUpdated"] != nil)
    }

    /// Source pin: across the whole app, the key appears only in READS
    /// (`data["activeFamilyId"] as? String`) and in the save path's strip (`= nil`). No
    /// `FieldValue.delete()` of it and no assignment of a value, anywhere.
    @Test func noClientCodeWritesOrDeletesActiveFamilyId() throws {
        let sources = try EgressTripwireTests.appSources()
        var offenders: [String] = []
        for (path, source) in sources {
            for line in source.components(separatedBy: .newlines) where line.contains("\"activeFamilyId\"") {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("//") || trimmed.hasPrefix("///") { continue }
                let isRead = line.contains("[\"activeFamilyId\"] as? String")
                let isStrip = trimmed == "data[\"activeFamilyId\"] = nil"
                let isAssert = trimmed.hasPrefix("assert(data[\"activeFamilyId\"] == nil")
                if !(isRead || isStrip || isAssert) {
                    offenders.append("\(path): \(trimmed)")
                }
            }
        }
        #expect(offenders.isEmpty, "client writes of activeFamilyId: \(offenders)")

        let joined = sources.values.joined(separator: "\n")
        #expect(!joined.contains("clearActiveFamilyIdFromServer"))
        #expect(!joined.contains("\"activeFamilyId\": FieldValue.delete()"))
    }

    /// The save path strips the key after `extraFields` are merged, beside the FR-7
    /// `isChildAccount` strip, so no caller can route it through either.
    @Test func saveStripsActiveFamilyIdAfterExtraFields() throws {
        let sources = try EgressTripwireTests.appSources()
        let source = try #require(sources["Services/FirebaseAuthService.swift"])
        let body = try #require(SessionEndPathPinTests.functionBody(
            named: "saveUserDataToFirestore", in: source
        ))
        let extras = try #require(body.range(of: "for (key, value) in extraFields"))
        let strip = try #require(body.range(of: "data[\"activeFamilyId\"] = nil"))
        let write = try #require(body.range(of: "docRef.setData(data, merge: true)"))
        #expect(extras.lowerBound < strip.lowerBound)
        #expect(strip.lowerBound < write.lowerBound)
    }

    /// R4: the hydrate overwrites the local copy from the cloud, including back to nil —
    /// so after a server-side removal the device's display state follows the server.
    @Test func hydrateReplacesAStaleLocalActiveFamilyIdWithTheCloudValue() {
        let local = AppUser(id: "uid-kid", userName: "Kid", activeFamilyId: "fam1", firebaseUID: "uid-kid")
        let cloud = AppUser(id: "uid-kid", userName: "Kid", firebaseUID: "uid-kid")
        AuthProfileSyncPolicy.applyCloudProfile(cloud, to: local, isAnonymous: true)
        #expect(local.activeFamilyId == nil)
    }
}
