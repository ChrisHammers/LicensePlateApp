//
//  ContactSearchNormalizationTests.swift
//  LicensePlateAppTests
//

import Foundation
import Testing
@testable import LicensePlateApp

struct ContactSearchNormalizationTests {
    @Test func emailLowerTrimsAndLowercases() {
        #expect(ContactSearchNormalization.emailLower("  John@Gmail.COM ") == "john@gmail.com")
        #expect(ContactSearchNormalization.emailLower("   ") == nil)
    }

    @Test func userNameLower() {
        #expect(ContactSearchNormalization.userNameLower(" RoadTrip ") == "roadtrip")
    }

    @Test func privateContactMergeFieldsOmitsMissingValues() {
        #expect(ContactSearchNormalization.privateContactMergeFields(email: nil) == nil)
        #expect(ContactSearchNormalization.privateContactMergeFields(email: "  ") == nil)

        let emailOnly = ContactSearchNormalization.privateContactMergeFields(
            email: "  John@Gmail.COM "
        )
        #expect(emailOnly == [
            "email": "John@Gmail.COM",
            "emailLower": "john@gmail.com",
        ])
        // N3: no phone key is ever produced.
        #expect(emailOnly?["phoneNumber"] == nil)
        #expect(emailOnly?["phoneE164"] == nil)
    }
}

@MainActor
struct AddFriendSearchEmptyStateTests {
    @Test func emptyStateRequiresCompletedEmptySearch() {
        let vm = AddFriendViewModel()
        vm.searchQuery = "zzz"
        vm.isSearching = false
        vm.hasCompletedSearch = true
        vm.searchResults = []
        vm.showError = false
        // Without auth configured, empty state is false (guest/unauthenticated)
        #expect(vm.showNoUsersFoundEmptyState == false)
    }
}
