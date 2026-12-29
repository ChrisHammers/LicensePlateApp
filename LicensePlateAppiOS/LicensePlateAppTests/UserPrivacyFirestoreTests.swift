//
//  UserPrivacyFirestoreTests.swift
//  LicensePlateAppTests
//

import Foundation
import FirebaseFirestore
import Testing
@testable import LicensePlateApp

struct UserPrivacyFirestoreTests {
    @Test func encodeWritesSearchableKeys() {
        let encoded = UserPrivacyFirestore.encode(isEmailPublic: true, isPhonePublic: false)
        #expect(encoded["emailSearchable"] == true)
        #expect(encoded["phoneSearchable"] == false)
    }

    @Test func decodePrefersPrivacyMap() {
        let data: [String: Any] = [
            "privacy": [
                "emailSearchable": true,
                "phoneSearchable": true
            ],
            "isEmailPublic": false,
            "isPhonePublic": false
        ]
        let decoded = UserPrivacyFirestore.decode(from: data)
        #expect(decoded.isEmailPublic == true)
        #expect(decoded.isPhonePublic == true)
    }

    @Test func decodeFallsBackToLegacyTopLevel() {
        let data: [String: Any] = [
            "isEmailPublic": true,
            "isPhonePublic": false
        ]
        let decoded = UserPrivacyFirestore.decode(from: data)
        #expect(decoded.isEmailPublic == true)
        #expect(decoded.isPhonePublic == false)
    }

    @Test func decodeDefaultsToFalseWhenMissing() {
        let decoded = UserPrivacyFirestore.decode(from: [:])
        #expect(decoded.isEmailPublic == false)
        #expect(decoded.isPhonePublic == false)
    }
}

/// FR-43 / audit E1 and SRS L123: the list of linked sign-in services is owner-only. Nothing
/// of it is written to the peer-readable users/{uid} doc; the whole list lives in
/// users/{uid}/private/contact.
struct LinkedPlatformFirestoreTests {
    private let google = LinkedPlatform(
        platform: .google,
        platformUserId: "google-uid-1",
        linkedAt: Date(timeIntervalSince1970: 1_700_000_000),
        email: "kid@example.com",
        phoneNumber: "+15551234567",
        displayName: "Kid Example"
    )

    private let apple = LinkedPlatform(
        platform: .apple,
        platformUserId: "apple-uid-1",
        linkedAt: Date(timeIntervalSince1970: 1_700_000_100),
        email: nil,
        phoneNumber: nil,
        displayName: nil
    )

    /// One owner-only row per platform: a platform with no contact value gets a row too,
    /// because the peer-readable document no longer carries the list (SRS L123).
    @Test func privateContactEntriesCarryEveryPlatformWithItsLinkDate() throws {
        let entries = try #require(LinkedPlatformFirestore.privateContactEntries(from: [google, apple]))

        #expect(entries.count == 2)
        let first = entries[0]
        #expect(first["platform"] as? String == "Google")
        #expect(first["platformUserId"] as? String == "google-uid-1")
        #expect((first["linkedAt"] as? Timestamp)?.dateValue() == google.linkedAt)
        #expect(first["email"] as? String == "kid@example.com")
        #expect(first["displayName"] as? String == "Kid Example")
        // N3: a phone number on a pre-removal local row is never written.
        #expect(first["phoneNumber"] == nil)

        let second = entries[1]
        #expect(Set(second.keys) == ["platform", "platformUserId", "linkedAt"])
        #expect(second["platform"] as? String == "Apple")
        #expect(second["platformUserId"] as? String == "apple-uid-1")
        #expect((second["linkedAt"] as? Timestamp)?.dateValue() == apple.linkedAt)
    }

    /// N3: a stale `phoneNumber` an old dev `private/contact` still carries is never merged back.
    @Test func mergingIgnoresAStalePrivatePhoneNumber() {
        let stale: [[String: Any]] = [[
            "platform": "Google",
            "platformUserId": "google-uid-1",
            "phoneNumber": "+15551234567",
        ]]
        let merged = LinkedPlatformFirestore.merging([apple, google].map { platform in
            var copy = platform
            copy.phoneNumber = nil
            return copy
        }, privateEntries: stale)
        #expect(merged.allSatisfy { $0.phoneNumber == nil })
        // ...also when the row is the only source of the platform.
        let built = LinkedPlatformFirestore.merging([], privateEntries: stale)
        #expect(built.count == 1)
        #expect(built.allSatisfy { $0.phoneNumber == nil })
    }

    /// N3: a platform whose only contact value is a phone number gets its row without it.
    @Test func privateContactEntriesNeverCarryAPhoneNumber() throws {
        let phoneOnly = LinkedPlatform(
            platform: .google,
            platformUserId: "google-uid-1",
            linkedAt: .now,
            email: nil,
            phoneNumber: "+15551234567",
            displayName: nil
        )
        let entries = try #require(LinkedPlatformFirestore.privateContactEntries(from: [phoneOnly]))
        #expect(entries.count == 1)
        #expect(Set(entries[0].keys) == ["platform", "platformUserId", "linkedAt"])
        let flattened = entries.flatMap { $0.values.map { String(describing: $0) } }.joined(separator: "|")
        #expect(!flattened.contains("+15551234567"))
    }

    /// No linked platform: nothing to write (the save then leaves the stored rows alone,
    /// exactly as an empty list wrote nothing before SRS L123).
    @Test func privateContactEntriesAreNilOnlyForAnEmptyList() throws {
        #expect(LinkedPlatformFirestore.privateContactEntries(from: []) == nil)

        let blank = LinkedPlatform(
            platform: .google,
            platformUserId: "google-uid-1",
            linkedAt: .now,
            email: "",
            phoneNumber: "",
            displayName: ""
        )
        // Empty strings are not written as contact values; the row itself is.
        let entries = try #require(LinkedPlatformFirestore.privateContactEntries(from: [blank]))
        #expect(entries.count == 1)
        #expect(Set(entries[0].keys) == ["platform", "platformUserId", "linkedAt"])
    }

    /// SRS L123: with nothing on the peer-readable document, the owner-only rows alone give
    /// the list back, with the link date and the contact values.
    @Test func mergingBuildsTheListFromThePrivateRowsAlone() throws {
        let rows = try #require(LinkedPlatformFirestore.privateContactEntries(from: [google, apple]))

        let built = LinkedPlatformFirestore.merging([], privateEntries: rows)

        #expect(built.count == 2)
        #expect(built[0].platform == .google)
        #expect(built[0].platformUserId == "google-uid-1")
        #expect(built[0].linkedAt == google.linkedAt)
        #expect(built[0].email == "kid@example.com")
        #expect(built[0].displayName == "Kid Example")
        #expect(built[0].phoneNumber == nil)
        #expect(built[1].platform == .apple)
        #expect(built[1].platformUserId == "apple-uid-1")
        #expect(built[1].linkedAt == apple.linkedAt)
        #expect(built[1].email == nil)
        #expect(built[1].displayName == nil)
    }

    /// A row that cannot name its platform or its account id adds nothing.
    @Test func mergingSkipsARowItCannotRead() {
        let rows: [[String: Any]] = [
            ["platform": "Google"],
            ["platform": "NoSuchService", "platformUserId": "x"],
            ["platformUserId": "y"],
            ["platform": "Apple", "platformUserId": "apple-uid-1", "email": "", "displayName": ""],
        ]

        let built = LinkedPlatformFirestore.merging([], privateEntries: rows)

        #expect(built.count == 1)
        #expect(built[0].platform == .apple)
        #expect(built[0].email == nil)
        #expect(built[0].displayName == nil)
    }

    /// A platform an earlier build left on the peer-readable document is not added twice,
    /// and keeps its own link date.
    @Test func mergingAddsOnlyThePlatformsTheListDoesNotHave() throws {
        let rows = try #require(LinkedPlatformFirestore.privateContactEntries(from: [google, apple]))
        let fromPublicCopy = LinkedPlatform(
            platform: .google,
            platformUserId: "google-uid-1",
            linkedAt: Date(timeIntervalSince1970: 1_600_000_000),
            email: nil,
            phoneNumber: nil,
            displayName: nil
        )

        let merged = LinkedPlatformFirestore.merging([fromPublicCopy], privateEntries: rows)

        #expect(merged.count == 2)
        #expect(merged[0].platform == .google)
        #expect(merged[0].linkedAt == Date(timeIntervalSince1970: 1_600_000_000))
        #expect(merged[0].email == "kid@example.com")
        #expect(merged[1].platform == .apple)
    }

    @Test func mergingRehydratesOwnerContactFromPrivateDoc() throws {
        let publicOnly = LinkedPlatform(
            platform: .google,
            platformUserId: "google-uid-1",
            linkedAt: google.linkedAt,
            email: nil,
            phoneNumber: nil,
            displayName: nil
        )
        let privateEntries = try #require(LinkedPlatformFirestore.privateContactEntries(from: [google]))

        let merged = LinkedPlatformFirestore.merging([publicOnly, apple], privateEntries: privateEntries)

        #expect(merged.count == 2)
        #expect(merged[0].email == "kid@example.com")
        #expect(merged[0].displayName == "Kid Example")
        #expect(merged[0].phoneNumber == nil)
        // Untouched platform stays contact-free.
        #expect(merged[1].email == nil)
        #expect(merged[1].displayName == nil)
    }

    @Test func mergingIsANoOpWithoutPrivateEntries() {
        #expect(LinkedPlatformFirestore.merging([google], privateEntries: nil).count == 1)
        #expect(LinkedPlatformFirestore.merging([google], privateEntries: []).first?.email == "kid@example.com")
        #expect(LinkedPlatformFirestore.merging([], privateEntries: nil).isEmpty)
    }

    @Test func mergingNeverDowngradesLocalContact() {
        let staleEntries: [[String: Any]] = [[
            "platform": "Google",
            "platformUserId": "google-uid-1",
            "email": "stale@example.com"
        ]]

        let merged = LinkedPlatformFirestore.merging([google], privateEntries: staleEntries)
        #expect(merged.count == 1)
        #expect(merged[0].email == "kid@example.com")
    }
}

/// SRS L123 (owner 2026-12-19): other players must not be able to read which sign-in
/// services an account has. The profile save removes the list from the peer-readable
/// users/{uid} document, with links and without.
@MainActor
struct LinkedPlatformsOwnerOnlyTests {
    private func removesTheList(_ data: [String: Any]) -> Bool {
        guard let value = data["linkedPlatforms"] as? FieldValue else { return false }
        return value.isEqual(FieldValue.delete())
    }

    @Test func profileDataRemovesTheListForAnAccountWithLinks() {
        let auth = FirebaseAuthService()
        let user = AppUser(
            id: "uid-linked",
            userName: "Linked",
            linkedPlatforms: [
                LinkedPlatform(
                    platform: .google,
                    platformUserId: "google-uid-1",
                    linkedAt: Date(timeIntervalSince1970: 1_700_000_000),
                    email: "kid@example.com",
                    phoneNumber: nil,
                    displayName: "Kid Example"
                )
            ],
            firebaseUID: "uid-linked"
        )

        let data = auth.firestoreDataFromAppUser(user)

        #expect(removesTheList(data))
        let flattened = String(describing: data)
        #expect(!flattened.contains("google-uid-1"))
        #expect(!flattened.contains("kid@example.com"))
        #expect(!flattened.contains("Kid Example"))
        // The ordinary profile still goes out.
        #expect(data["userName"] as? String == "Linked")
    }

    @Test func profileDataRemovesTheListForAnAccountWithoutLinks() {
        let auth = FirebaseAuthService()
        let user = AppUser(id: "uid-plain", userName: "Plain", firebaseUID: "uid-plain")

        let data = auth.firestoreDataFromAppUser(user)

        #expect(removesTheList(data))
    }

    /// The only two writes of the key in the app: the removal on the profile document and the
    /// owner-only rows on private/contact.
    @Test func noOtherCodeWritesTheList() throws {
        let assignment = try NSRegularExpression(pattern: #"\["linkedPlatforms"\]\s*=(?!=)"#)
        let entry = try NSRegularExpression(pattern: #""linkedPlatforms"\s*:"#)
        var found: [String] = []
        for (_, source) in try EgressTripwireTests.appSources() {
            for line in source.components(separatedBy: .newlines) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("//") { continue }
                let range = NSRange(trimmed.startIndex..., in: trimmed)
                if assignment.firstMatch(in: trimmed, range: range) != nil
                    || entry.firstMatch(in: trimmed, range: range) != nil {
                    found.append(trimmed)
                }
            }
        }
        #expect(found.sorted() == [
            #"contact["linkedPlatforms"] = platformContacts"#,
            #"data["linkedPlatforms"] = FieldValue.delete()"#,
        ])
    }
}

struct UserSearchInviteMethodTests {
    @Test func inviteMethodMapsMatchFieldForCloudFunctionGates() {
        #expect(UserRepository.UserSearchResult.MatchField.username.inviteMethod == "search")
        #expect(UserRepository.UserSearchResult.MatchField.email.inviteMethod == "search")
    }

    /// N3: the server no longer has a phone modality; a stray "phone" match maps to username.
    @MainActor
    @Test func aPhoneMatchFieldIsNoLongerRecognized() throws {
        let hit = try #require(UserRepository.PublicUserSearchHit(firestoreValue: [
            "userId": "u1",
            "userName": "Racer",
            "matchedField": "phone",
        ]))
        #expect(hit.matchedField == .username)
    }

    @MainActor
    @Test func aSearchHitCarriesTheRingAndTheAvatarColor() throws {
        let hit = try #require(UserRepository.PublicUserSearchHit(firestoreValue: [
            "userId": "u1", "userName": "Racer", "equippedRingId": "teal", "equippedAvatarVariantId": "steel",
        ]))
        #expect(hit.equippedRingId == "teal")
        #expect(hit.equippedAvatarVariantId == "steel")
        // The callable answers null for a pick that is not made.
        let plain = try #require(UserRepository.PublicUserSearchHit(firestoreValue: [
            "userId": "u1", "userName": "Racer", "equippedRingId": NSNull(), "equippedAvatarVariantId": NSNull(),
        ]))
        #expect(plain.equippedRingId == nil)
        #expect(plain.equippedAvatarVariantId == nil)
    }
}
