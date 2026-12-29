//
//  AuthProfileSyncPolicyTests.swift
//  LicensePlateAppTests
//
//  Covers auth restore rules A–D (hydrate-before-track, timestamp-only login write,
//  non-destructive contact merge, create-only-when-absent).
//

import Foundation
import Testing
@testable import LicensePlateApp

struct AuthProfileSyncPolicyTests {

    // MARK: - A + D bootstrap actions

    @Test func hydrateBeforeTrackWhenLocalAndCloudFound() {
        let action = AuthProfileSyncPolicy.bootstrapAction(hasLocalUser: true, load: .found)
        #expect(action == .applyCloudThenTrackLogin)
    }

    @Test func insertCloudBeforeTrackWhenNoLocalAndCloudFound() {
        let action = AuthProfileSyncPolicy.bootstrapAction(hasLocalUser: false, load: .found)
        #expect(action == .insertCloudThenTrackLogin)
    }

    @Test func createOnlyWhenCloudConfirmedAbsent() {
        let action = AuthProfileSyncPolicy.bootstrapAction(hasLocalUser: false, load: .notFound)
        #expect(action == .createLocalThenTrackLogin)
    }

    @Test func abortWithoutCreateWhenCloudReadFailsAndNoLocal() {
        let action = AuthProfileSyncPolicy.bootstrapAction(hasLocalUser: false, load: .failed)
        #expect(action == .abortWithoutCreate)
    }

    @Test func keepLocalWhenCloudReadFailsOrMissingWithLocalRow() {
        #expect(
            AuthProfileSyncPolicy.bootstrapAction(hasLocalUser: true, load: .failed)
                == .keepLocalThenTrackLogin
        )
        #expect(
            AuthProfileSyncPolicy.bootstrapAction(hasLocalUser: true, load: .notFound)
                == .keepLocalThenTrackLogin
        )
    }

    // MARK: - B login timestamp allowlist

    @Test func loginTrackingFieldKeysAreTimestampsOnly() {
        #expect(AuthProfileSyncPolicy.loginTimestampFieldKeys == [
            "lastDateLoggedIn",
            "lastUpdated",
        ])
        #expect(!AuthProfileSyncPolicy.loginTimestampFieldKeys.contains("userName"))
        #expect(!AuthProfileSyncPolicy.loginTimestampFieldKeys.contains("userNameLower"))
        #expect(!AuthProfileSyncPolicy.loginTimestampFieldKeys.contains("email"))
        #expect(!AuthProfileSyncPolicy.loginTimestampFieldKeys.contains("phoneNumber"))
        #expect(!AuthProfileSyncPolicy.loginTimestampFieldKeys.contains("firstName"))
    }

    // MARK: - FR-42 login-location removal

    @Test func loginTrackingFieldKeysCarryNoLocation() {
        for key in ["lastLoginLocation", "lastLoginLocations", "lastLoginLocationData", "latitude", "longitude"] {
            #expect(!AuthProfileSyncPolicy.loginTimestampFieldKeys.contains(key))
        }
    }

    @Test func applyCloudProfileNeverHydratesLoginLocation() {
        let local = AppUser(id: "uid-loc", userName: "Local", firebaseUID: "uid-loc")
        let cloud = AppUser(id: "uid-loc", userName: "Cloud", firebaseUID: "uid-loc")
        cloud.lastLoginLocation = [
            LoginLocation(latitude: 41.76, longitude: -72.68, timestamp: Date(timeIntervalSince1970: 1_700_000_000))
        ]

        AuthProfileSyncPolicy.applyCloudProfile(cloud, to: local, isAnonymous: false)

        #expect(local.userName == "Cloud")
        #expect(local.lastLoginLocation.isEmpty)
    }

    // MARK: - A hydrate merge

    @Test func applyCloudProfileOverwritesGuestUsernameAndHydratesContact() {
        let local = AppUser(
            id: "uid-1",
            userName: "UserC99A0A714496",
            firstName: nil,
            lastName: nil,
            email: nil,
            phoneNumber: nil,
            isUsernameManuallyChanged: false,
            firebaseUID: "uid-1",
            needsSync: true
        )
        let cloud = AppUser(
            id: "uid-1",
            userName: "JohnEFeelGood",
            firstName: "John",
            lastName: "Good",
            email: "johnefeelgood@gmail.com",
            phoneNumber: "2035551111",
            isUsernameManuallyChanged: true,
            firebaseUID: "uid-1"
        )
        cloud.avatarId = "cat"
        cloud.equippedLicenseCosmeticId = "gold"
        cloud.isEmailPublic = true
        cloud.isPhonePublic = false

        let syncedAt = Date(timeIntervalSince1970: 1_700_000_000)
        AuthProfileSyncPolicy.applyCloudProfile(cloud, to: local, isAnonymous: false, syncedAt: syncedAt)

        #expect(local.userName == "JohnEFeelGood")
        // F-6 rework: real names are never hydrated, even when a legacy cloud doc carries them.
        #expect(local.firstName == nil)
        #expect(local.lastName == nil)
        #expect(local.email == "johnefeelgood@gmail.com")
        // N3: no phone path — a legacy cloud value is never hydrated.
        #expect(local.phoneNumber == nil)
        #expect(local.isUsernameManuallyChanged == true)
        #expect(local.avatarId == "cat")
        #expect(local.equippedLicenseCosmeticId == "gold")
        #expect(local.isEmailPublic == true)
        #expect(local.isPhonePublic == false)
        #expect(local.needsSync == false)
        #expect(local.lastSyncedToFirebase == syncedAt)
    }

    @Test func applyCloudProfileCopiesEquippedLicenseCosmeticId() {
        let local = AppUser(id: "uid-2", userName: "Local", equippedLicenseCosmeticId: "standard")
        let cloud = AppUser(id: "uid-2", userName: "Cloud", equippedLicenseCosmeticId: "neon")

        AuthProfileSyncPolicy.applyCloudProfile(cloud, to: local, isAnonymous: false)

        #expect(local.equippedLicenseCosmeticId == "neon")
    }

    /// The server's picks win, and "nothing picked" on the server takes the local pick off.
    @Test func applyCloudProfileCopiesTheRingAndTheAvatarColor() {
        let local = AppUser(id: "uid-2", userName: "Local", equippedRingId: "blue")
        let cloud = AppUser(id: "uid-2", userName: "Cloud", equippedAvatarVariantId: "steel")

        AuthProfileSyncPolicy.applyCloudProfile(cloud, to: local, isAnonymous: false)

        #expect(local.equippedRingId == nil)
        #expect(local.equippedAvatarVariantId == "steel")
    }

    @Test func applyCloudProfileSkipsEmailForAnonymous() {
        let local = AppUser(
            id: "uid-anon",
            userName: "GuestLocal",
            email: nil,
            firebaseUID: "uid-anon"
        )
        let cloud = AppUser(
            id: "uid-anon",
            userName: "CloudName",
            email: "should-not-apply@example.com",
            firebaseUID: "uid-anon"
        )

        AuthProfileSyncPolicy.applyCloudProfile(cloud, to: local, isAnonymous: true)

        #expect(local.userName == "CloudName")
        #expect(local.email == nil)
    }

    // MARK: - SRS L104 creation date (set once, never changed)

    private static let phoneDate = Date(timeIntervalSince1970: 1_765_000_000)
    private static let serverDate = Date(timeIntervalSince1970: 1_700_000_000.123456)

    @Test func applyCloudProfileTakesTheServerCreationDate() {
        let local = AppUser(id: "uid-d1", userName: "Local", createdAt: Self.phoneDate, firebaseUID: "uid-d1")
        let cloud = AppUser(id: "uid-d1", userName: "Cloud", createdAt: Self.serverDate, firebaseUID: "uid-d1")

        AuthProfileSyncPolicy.applyCloudProfile(
            cloud, to: local, isAnonymous: false, serverCreatedAt: Self.serverDate
        )

        #expect(local.createdAt == Self.serverDate)
    }

    /// The decoder fills a record with no `createdAt` with "now"; that must not reach the row.
    @Test func applyCloudProfileKeepsTheLocalDateWhenTheRecordHasNone() {
        let local = AppUser(id: "uid-d2", userName: "Local", createdAt: Self.phoneDate, firebaseUID: "uid-d2")
        let cloud = AppUser(id: "uid-d2", userName: "Cloud", createdAt: .now, firebaseUID: "uid-d2")

        AuthProfileSyncPolicy.applyCloudProfile(cloud, to: local, isAnonymous: true, serverCreatedAt: nil)

        #expect(local.createdAt == Self.phoneDate)
        // The default (no server date passed) keeps the local date too.
        AuthProfileSyncPolicy.applyCloudProfile(cloud, to: local, isAnonymous: true)
        #expect(local.createdAt == Self.phoneDate)
    }

    /// A moved child: this phone's row is re-pointed to the child's uid (still holding this
    /// phone's date), then the child's record is applied. It ends with the child's date.
    @Test func movedChildRowEndsWithTheServerDate() {
        let row = AppUser(id: "phone-uid", userName: "PhonePlayer", createdAt: Self.phoneDate, firebaseUID: "phone-uid")
        row.id = "child-uid"
        row.firebaseUID = "child-uid"
        let cloud = AppUser(id: "child-uid", userName: "ChildName", createdAt: Self.serverDate, firebaseUID: "child-uid")

        AuthProfileSyncPolicy.applyCloudProfile(
            cloud, to: row, isAnonymous: true, serverCreatedAt: Self.serverDate
        )

        #expect(row.createdAt == Self.serverDate)
        #expect(row.userName == "ChildName")
    }

    @Test func creationDateStepDecidesFromTheServerRecord() {
        // The record has a date: the row takes it.
        #expect(
            AuthProfileSyncPolicy.creationDateStep(recordExists: true, fieldPresent: true, serverDate: Self.serverDate)
                == .adopt(Self.serverDate)
        )
        // The record exists without the field: the phone's date is sent once.
        #expect(
            AuthProfileSyncPolicy.creationDateStep(recordExists: true, fieldPresent: false, serverDate: nil)
                == .stamp
        )
        // No record (deleted, or not made yet): nothing; a write could re-create it.
        #expect(
            AuthProfileSyncPolicy.creationDateStep(recordExists: false, fieldPresent: false, serverDate: nil)
                == .leave
        )
        // The field is there but is not a date: nothing (the rules would refuse a change).
        #expect(
            AuthProfileSyncPolicy.creationDateStep(recordExists: true, fieldPresent: true, serverDate: nil)
                == .leave
        )
    }

    @Test func adoptServerCreationDateOnlyChangesTheRowForAServerDate() {
        let row = AppUser(id: "uid-d3", userName: "Row", createdAt: Self.phoneDate, firebaseUID: "uid-d3")
        AuthProfileSyncPolicy.adoptServerCreationDate(nil, to: row)
        #expect(row.createdAt == Self.phoneDate)
        AuthProfileSyncPolicy.adoptServerCreationDate(Self.serverDate, to: row)
        #expect(row.createdAt == Self.serverDate)
    }
}

/// SRS L104 source pins for the save and load paths, which cannot run without Firebase.
/// Each pin fails when the pinned line is removed or moved.
@MainActor
struct CreationDateWriteOncePinTests {
    private static func authSource() throws -> String {
        let sources = try EgressTripwireTests.appSources()
        return try #require(sources["Services/FirebaseAuthService.swift"])
    }

    private static func body(_ name: String) throws -> String {
        try #require(SessionEndPathPinTests.functionBody(named: name, in: try authSource()), "missing \(name)")
    }

    private static func count(_ needle: String, in text: String) -> Int {
        text.components(separatedBy: needle).count - 1
    }

    /// (a) The date step is started once in the save, right after the profile write and
    /// before the contact write, and nothing waits for it.
    @Test func saveStartsTheDateStepWithoutWaiting() throws {
        let save = try Self.body("saveUserDataToFirestore")
        let call = "startCreationDateStep(userId: firebaseUID)"
        #expect(Self.count(call, in: save) == 1)
        #expect(!save.contains("await startCreationDateStep"))
        #expect(!save.contains("ensureCreationDateOnServer"))
        let callLine = try #require(save.components(separatedBy: .newlines).first { $0.contains(call) })
        #expect(callLine.trimmingCharacters(in: .whitespaces).hasPrefix(call))

        let write = try #require(save.range(of: "try await docRef.setData(data, merge: true)"))
        let start = try #require(save.range(of: call))
        let contact = try #require(save.range(of: "try await savePrivateContact(for: user, userId: firebaseUID)"))
        #expect(write.lowerBound < start.lowerBound)
        #expect(start.lowerBound < contact.lowerBound)
    }

    /// (b) The save strips the date after the extraFields loop (like the two server-owned
    /// keys), and no client code writes a `createdAt` key except the date step's updateData.
    @Test func onlyTheDateStepSendsTheCreationDate() throws {
        let save = try Self.body("saveUserDataToFirestore")
        let loop = try #require(save.range(of: "for (key, value) in extraFields {"))
        let assertLine = try #require(save.range(of: "assert(data[\"createdAt\"] == nil"))
        let strip = try #require(save.range(of: "data[\"createdAt\"] = nil"))
        let write = try #require(save.range(of: "try await docRef.setData(data, merge: true)"))
        #expect(loop.lowerBound < assertLine.lowerBound)
        #expect(assertLine.lowerBound < strip.lowerBound)
        #expect(strip.lowerBound < write.lowerBound)

        let payload = try Self.body("firestoreDataFromAppUser")
        #expect(!payload.contains("\"createdAt\":"))

        // A dictionary entry (`"createdAt": …`) or a subscript assignment (`["createdAt"] = …`).
        let literal = try NSRegularExpression(pattern: #""createdAt"\s*:"#)
        let subscriptSet = try NSRegularExpression(pattern: #"\["createdAt"\]\s*=(?!=)"#)
        let sources = try EgressTripwireTests.appSources()
        var entries: [String] = []
        var assignments: [String] = []
        for path in ["Services/FirebaseAuthService.swift", "Repositories/UserRepository.swift"] {
            let source = try #require(sources[path])
            for line in source.components(separatedBy: .newlines) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("//") { continue }
                let range = NSRange(trimmed.startIndex..., in: trimmed)
                if literal.firstMatch(in: trimmed, range: range) != nil { entries.append(trimmed) }
                if subscriptSet.firstMatch(in: trimmed, range: range) != nil { assignments.append(trimmed) }
            }
        }
        #expect(entries == ["try await docRef.updateData([\"createdAt\": Timestamp(date: row.createdAt)])"])
        #expect(assignments == ["data[\"createdAt\"] = nil"])
    }

    /// (c) The load hands back the record's RAW field (nil when absent or not a timestamp),
    /// not the decoded profile's date, and says whether the snapshot is the server's own data
    /// (not from the cache, no pending writes). The date step confirms only from a snapshot
    /// without pending writes.
    @Test func loadReturnsTheRawServerField() throws {
        let load = try Self.body("loadUserDataFromFirestore")
        #expect(load.contains("(data[\"createdAt\"] as? Timestamp)?.dateValue()"))
        #expect(load.contains("!document.metadata.isFromCache && !document.metadata.hasPendingWrites"))

        let step = try Self.body("readAndSetCreationDate")
        let pending = "guard !snapshot.metadata.hasPendingWrites else"
        #expect(Self.count(pending, in: step) == 2)
        let adopt = try #require(step.range(of: "case .adopt(let serverDate):"))
        let stamp = try #require(step.range(of: "case .stamp:"))
        let leave = try #require(step.range(of: "case .leave:"))
        for (from, to) in [(adopt.upperBound, stamp.lowerBound), (leave.upperBound, step.endIndex)] {
            let branch = String(step[from..<to])
            let guardLine = try #require(branch.range(of: pending))
            let confirmed = try #require(branch.range(of: "creationDateConfirmedUserIds.insert(userId)"))
            #expect(guardLine.lowerBound < confirmed.lowerBound)
        }
    }

    /// (d) The bootstrap carries the server date to the row and confirms only from a server
    /// snapshot, but starts no date step in either load branch: a sign-in runs the load
    /// twice, so an existing row may have been built a moment ago from a record without a
    /// date ("now"). In the whole file the step has exactly one start, in the profile save.
    @Test func noLoadStartsTheDateStep() throws {
        let bootstrap = try Self.body("loadUserFromFirebase")
        #expect(bootstrap.contains("loadedServerCreatedAt = loaded.serverCreatedAt"))
        #expect(bootstrap.contains("serverCreatedAt: loadedServerCreatedAt"))

        let apply = try #require(bootstrap.range(of: "case .applyCloudThenTrackLogin:"))
        let keep = try #require(bootstrap.range(of: "case .keepLocalThenTrackLogin:"))
        let insert = try #require(bootstrap.range(of: "case .insertCloudThenTrackLogin:"))
        let create = try #require(bootstrap.range(of: "case .createLocalThenTrackLogin:"))
        let applyBranch = String(bootstrap[apply.upperBound..<keep.lowerBound])
        let insertBranch = String(bootstrap[insert.upperBound..<create.lowerBound])

        #expect(applyBranch.contains("serverCreatedAt: loadedServerCreatedAt"))
        #expect(!applyBranch.contains("startCreationDateStep"))
        #expect(applyBranch.contains("if loadedServerCreatedAt != nil, loadedFromServer {"))
        #expect(!insertBranch.contains("startCreationDateStep"))
        #expect(insertBranch.contains("if loadedServerCreatedAt != nil, loadedFromServer {"))
        #expect(!bootstrap.contains("startCreationDateStep("))

        // Exactly one call in the whole file (the definition aside), and it is the save's.
        let calls = try Self.authSource().components(separatedBy: .newlines).filter { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return !trimmed.hasPrefix("//") && trimmed.contains("startCreationDateStep(")
                && !trimmed.contains("func startCreationDateStep(")
        }
        #expect(calls.count == 1)
        let save = try Self.body("saveUserDataToFirestore")
        #expect(Self.count("startCreationDateStep(userId: firebaseUID)", in: save) == 1)

        // The step's body has exactly one caller too, the starter: nothing may run the body
        // directly and so pass by the starter's guards (confirmed, running, held).
        let bodyCalls = try Self.authSource().components(separatedBy: .newlines).filter { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return !trimmed.hasPrefix("//") && trimmed.contains("readAndSetCreationDate(")
                && !trimmed.contains("func readAndSetCreationDate(")
        }
        #expect(bodyCalls.count == 1)
        #expect(try Self.body("startCreationDateStep").contains("readAndSetCreationDate(userId: userId)"))

        let refresh = try Self.body("refreshCurrentUserFromFirestore")
        #expect(!refresh.contains("startCreationDateStep"))
        #expect(refresh.contains("AuthProfileSyncPolicy.adoptServerCreationDate(loaded.serverCreatedAt, to: existingUser)"))
        #expect(refresh.contains("if loaded.serverCreatedAt != nil, loaded.isFromServer {"))
    }

    /// (e) The starter: no second run, no start for a held uid, bounded to 10 seconds, the
    /// running mark set before the Task and cleared in it. The body: server read, cancel
    /// check, then (between `case .stamp:` and the write) the row by `firebaseUID`, the auth
    /// re-check and the hold re-check, updateData, then the confirmed mark; never `setData`.
    /// The hold names the profile write's three holds.
    @Test func dateStepStarterAndBodyOrder() throws {
        let starter = try Self.body("startCreationDateStep")
        #expect(starter.contains("!creationDateConfirmedUserIds.contains(userId)"))
        #expect(starter.contains("!creationDateStepRunningUserIds.contains(userId)"))
        #expect(starter.contains("auth.currentUser?.uid == userId"))
        #expect(starter.contains("!isCreationDateWriteHeld(userId: userId)"))
        #expect(starter.contains("SyncCoordinator.withRemoteTimeout(nanoseconds: 10_000_000_000)"))
        let mark = try #require(starter.range(of: "creationDateStepRunningUserIds.insert(userId)"))
        let task = try #require(starter.range(of: "Task {"))
        let bound = try #require(starter.range(of: "SyncCoordinator.withRemoteTimeout("))
        let clear = try #require(starter.range(of: "creationDateStepRunningUserIds.remove(userId)"))
        #expect(mark.lowerBound < task.lowerBound)
        #expect(task.lowerBound < bound.lowerBound)
        #expect(bound.lowerBound < clear.lowerBound)

        let step = try Self.body("readAndSetCreationDate")
        #expect(!step.contains(".setData("))
        #expect(step.contains("localUserRow(firebaseUID: userId)"))
        let read = try #require(step.range(of: "try await docRef.getDocument(source: .server)"))
        let cancel = try #require(step.range(of: "!Task.isCancelled"))
        let recheck = try #require(step.range(of: "auth.currentUser?.uid == userId"))
        let update = try #require(step.range(of: "try await docRef.updateData([\"createdAt\": Timestamp(date: row.createdAt)])"))
        let confirmed = try #require(
            step.range(of: "creationDateConfirmedUserIds.insert(userId)", range: update.upperBound..<step.endIndex)
        )
        #expect(read.lowerBound < cancel.lowerBound)
        #expect(cancel.lowerBound < recheck.lowerBound)
        #expect(recheck.lowerBound < update.lowerBound)
        #expect(update.lowerBound < confirmed.lowerBound)
        // The confirmed mark after the write sits before the catch (only a write that landed).
        let failed = try #require(step.range(of: "} catch {", range: update.upperBound..<step.endIndex))
        #expect(confirmed.lowerBound < failed.lowerBound)

        let stamp = try #require(step.range(of: "case .stamp:"))
        #expect(stamp.lowerBound < update.lowerBound)
        let stampGuard = String(step[stamp.upperBound..<update.lowerBound])
        #expect(stampGuard.contains("localUserRow(firebaseUID: userId)"))
        #expect(stampGuard.contains("auth.currentUser?.uid == userId"))
        #expect(stampGuard.contains("!isCreationDateWriteHeld(userId: userId)"))

        let held = try Self.body("isCreationDateWriteHeld")
        #expect(held.contains("isIdentityDetached"))
        #expect(held.contains("UnconsentedChildCloudWritePolicy.isWriteHeld"))
        #expect(held.contains("AgeGateProfileWritePolicy.isProfileWriteHeld"))
    }
}

struct AuthProfileContactMergeTests {
    // MARK: - C non-destructive contact

    @Test func privateContactMergeOmitsNilAndDoesNotWriteNullSentinels() {
        #expect(ContactSearchNormalization.privateContactMergeFields(email: nil) == nil)

        let emailOnly = ContactSearchNormalization.privateContactMergeFields(
            email: "user@example.com"
        )
        #expect(emailOnly?.keys.sorted() == ["email", "emailLower"])
        #expect(emailOnly?["email"] == "user@example.com")
    }
}

@MainActor
struct AuthProfileHydrateAnalyticsTests {
    @Test func authProfileHydrateFailedEventNameAndParams() {
        let keepLocal = AnalyticsService.Event.authProfileHydrateFailed(outcome: "keep_local")
        #expect(keepLocal.name == "auth_profile_hydrate_failed")
        #expect(keepLocal.parameters?["outcome"] as? String == "keep_local")

        let abort = AnalyticsService.Event.authProfileHydrateFailed(outcome: "abort_no_create")
        #expect(abort.name == "auth_profile_hydrate_failed")
        #expect(abort.parameters?["outcome"] as? String == "abort_no_create")
    }
}
