//
//  FamilyChildBadge.swift
//  LicensePlateApp
//
//  COPPA F-8 (FR-20/FR-22): read-only "Child" marker on family member rows.
//  Icon + TEXT — child status is never conveyed by color alone. The badge itself is
//  hidden from VoiceOver; each row folds the status into its own combined label so
//  the reading order stays "name, handle, role, child account".
//

import SwiftUI

struct FamilyChildBadge: View {
    var body: some View {
        FamilyAgeGroupBadge(systemImage: "figure.child", title: "family.child.badge".localized)
    }
}

/// SRS L125 v2 (owner 2026-12-22): "Teen" beside "Child", from the server-written
/// `members/{uid}.isTeen`. Same look and the same rule: icon and text, hidden from
/// VoiceOver (the row says "Wayfinder account" in its own label, as it says
/// "Child account" for a child).
struct FamilyTeenBadge: View {
    var body: some View {
        FamilyAgeGroupBadge(systemImage: "figure.walk", title: "family.teen.badge".localized)
    }
}

private struct FamilyAgeGroupBadge: View {
    let systemImage: String
    let title: String

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .semibold))
            Text(title)
                .font(.system(.caption2, design: .rounded))
                .fontWeight(.semibold)
        }
        .foregroundStyle(Color.Theme.primaryBlue)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            Capsule(style: .continuous)
                .fill(Color.Theme.primaryBlue.opacity(0.12))
        )
        .overlay(
            Capsule(style: .continuous)
                .stroke(Color.Theme.primaryBlue.opacity(0.35), lineWidth: 1)
        )
        .accessibilityHidden(true)
    }
}

#Preview("Child badge — light") {
    List {
        HStack {
            Text("Sam")
                .font(.system(.body, design: .rounded))
                .foregroundStyle(Color.Theme.primaryBlue)
            Spacer()
            FamilyChildBadge()
        }
        HStack {
            Text("Alex")
                .font(.system(.body, design: .rounded))
                .foregroundStyle(Color.Theme.primaryBlue)
            Spacer()
            FamilyCreatorBadge()
            FamilyChildBadge()
        }
        HStack {
            Text("Jo")
                .font(.system(.body, design: .rounded))
                .foregroundStyle(Color.Theme.primaryBlue)
            Spacer()
            FamilyTeenBadge()
        }
    }
}

#Preview("Child badge — dark, accessibility size") {
    List {
        HStack {
            Text("Sam")
                .font(.system(.body, design: .rounded))
                .foregroundStyle(Color.Theme.primaryBlue)
            Spacer()
            FamilyChildBadge()
        }
        HStack {
            Text("Jo")
                .font(.system(.body, design: .rounded))
                .foregroundStyle(Color.Theme.primaryBlue)
            Spacer()
            FamilyTeenBadge()
        }
    }
    .preferredColorScheme(.dark)
    .environment(\.dynamicTypeSize, .accessibility2)
}
