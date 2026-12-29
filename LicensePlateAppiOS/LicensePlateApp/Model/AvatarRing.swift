//
//  AvatarRing.swift
//  LicensePlateApp
//
//  The rings a player can put around their avatar, drawn in code: color, pattern, glow. The picked
//  one is `AppUser.equippedRingId`; `AvatarExtraOwnership` says whether it is the player's.
//  Gold, crowns and royal purple are kept for paying customers: no earned ring uses them.
//

import SwiftUI

/// How a ring or an avatar color is earned.
enum AvatarExtraSource: Equatable, Sendable {
    /// Everyone has it.
    case free
    /// The same account rule as avatars and license styles of that source.
    case account(AvatarUnlockSource)
    /// Only through a rank or an achievement that names it in the progression catalog.
    case catalogOnly
}

/// A look put on the avatar: a ring or an avatar color.
protocol AvatarExtra {
    var id: String { get }
    var source: AvatarExtraSource { get }
    /// In the app's language.
    var localizedName: String { get }
    var itemRef: ProgressionCatalogItemRef { get }
}

struct AvatarRing: Identifiable, Equatable, Sendable, AvatarExtra {

    enum Pattern: Equatable, Sendable {
        case solid, dashed, double
    }

    let id: String
    let source: AvatarExtraSource
    /// Nil draws nothing ("no ring").
    let color: Color?
    var pattern: Pattern = .solid
    var hasGlow = false

    var localizedName: String { "avatar_ring.\(id).name".localized }
    var itemRef: ProgressionCatalogItemRef { ProgressionCatalogItemRef(kind: .ring, id: id) }

    func lineWidth(avatarSize: CGFloat) -> CGFloat {
        // A double line needs room for its gap.
        pattern == .double ? max(3, avatarSize * 0.09) : max(2, avatarSize * 0.06)
    }
}

enum AvatarRingCatalog {

    /// Never stored: a player without a ring has no `equippedRingId`.
    static let none = AvatarRing(id: "none", source: .free, color: nil)

    // Sample rings; each color has a light and a dark version so the line stays visible on both.
    static let all: [AvatarRing] = [
        none,
        AvatarRing(id: "blue", source: .free, color: Color(
            light: EarnedPalette.blue, dark: Color(red: 0.36, green: 0.66, blue: 0.96)
        )),
        AvatarRing(id: "teal", source: .catalogOnly, color: Color(
            light: EarnedPalette.teal, dark: Color(red: 0.20, green: 0.72, blue: 0.73)
        ), hasGlow: true),
        AvatarRing(id: "navy_double", source: .catalogOnly, color: Color(
            light: EarnedPalette.navy, dark: Color(red: 0.50, green: 0.62, blue: 0.95)
        ), pattern: .double),
    ]

    static func definition(byId id: String) -> AvatarRing? {
        all.first { $0.id == id }
    }

    /// The ring to draw for a stored pick; nil when there is none or this build does not know it.
    static func drawn(id: String?) -> AvatarRing? {
        id.flatMap { definition(byId: $0) }.flatMap { $0.color == nil ? nil : $0 }
    }
}

/// Draws a ring on the inside edge of an avatar's shape. Decorative: only the picker names it.
struct AvatarRingOverlay<S: InsettableShape>: View {
    let ring: AvatarRing
    let shape: S
    /// The avatar's width; the line grows with it.
    let avatarSize: CGFloat

    var body: some View {
        let color = ring.color ?? .clear
        let width = ring.lineWidth(avatarSize: avatarSize)
        ZStack {
            switch ring.pattern {
            case .solid:
                shape.strokeBorder(color, lineWidth: width)
            case .dashed:
                shape.strokeBorder(color, style: StrokeStyle(lineWidth: width, dash: [width * 2, width]))
            case .double:
                let line = width * 0.36
                shape.strokeBorder(color, lineWidth: line)
                shape.inset(by: width - line).strokeBorder(color, lineWidth: line)
            }
        }
        .shadow(color: ring.hasGlow ? color.opacity(0.6) : .clear, radius: ring.hasGlow ? width : 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

#Preview("Ring patterns") {
    let dashed = AvatarRing(id: "dashed", source: .free, color: EarnedPalette.green, pattern: .dashed)
    VStack(spacing: 24) {
        ForEach(AvatarRingCatalog.all.dropFirst() + [dashed]) { ring in
            HStack(spacing: 24) {
                AvatarRingOverlay(ring: ring, shape: Circle(), avatarSize: 100).frame(width: 100, height: 100)
                AvatarRingOverlay(ring: ring, shape: RoundedRectangle(cornerRadius: 10), avatarSize: 78)
                    .frame(width: 78, height: 96)
                AvatarRingOverlay(ring: ring, shape: Circle(), avatarSize: 22).frame(width: 22, height: 22)
            }
        }
    }
    .padding()
}
