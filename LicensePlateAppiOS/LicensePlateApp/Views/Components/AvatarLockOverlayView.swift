//
//  AvatarLockOverlayView.swift
//  LicensePlateApp
//
//  Unlock-group marks per AvatarUnlockSource.
//  Compact = small colored circle with the group icon (`UnlockBadge`); overlay = full-circle
//  dimmed; detailed = capsule with icon + label (unlock sheet).
//  `UnlockSourceTag` = the "where it comes from" line under the rarity, and `CardRarityLine` = the
//  rarity line itself, on avatar and license style cards.
//

import SwiftUI

enum AvatarLockBadgeStyle {
    case compact   // Small circle badge in the group color
    case overlay   // Full-circle dimmed overlay (legacy)
    case detailed  // Capsule with icon + label (for unlock sheet)
}

/// Color and short label of each unlock group — the card source tag, the lock overlay
/// and lock text, the unlock sheet's capsule, and account-unlocked license styles.
extension AvatarUnlockSource {
    var tint: Color {
        switch self {
        case .guest: return .green
        case .signedUp: return .blue
        case .gold: return .yellow.opacity(0.9)
        case .royale: return .purple
        case .family: return .mint
        case .familyPass: return .indigo
        case .founder: return .orange
        case .lifetime: return .gray
        case .achievement: return .teal
        case .seasonal: return .cyan
        case .specialPromotion: return .pink
        case .progression: return .indigo   // as the rank license styles
        }
    }

    var localizedLabel: String {
        switch self {
        case .guest: return "Starter".localized
        case .signedUp: return "Sign Up".localized
        case .gold: return "Gold".localized
        case .royale: return "Royale".localized
        case .family: return "Family".localized
        case .familyPass: return "Family Pass".localized
        case .founder: return "Founder".localized
        case .lifetime: return "Lifetime".localized
        case .achievement: return "Achievement".localized
        case .seasonal: return "Season".localized
        case .specialPromotion: return "Promo".localized
        case .progression: return "Reward".localized
        }
    }

    /// Icon / text color on `tint`: dark on the light Gold yellow (white was unreadable), white elsewhere.
    var badgeGlyph: Color { self == .gold ? .black.opacity(0.75) : .white }
}

/// A small colored circle with an unlock-group icon. Decorative: the card's VoiceOver label names the group.
struct UnlockBadge: View {
    let systemImage: String
    let tint: Color
    var glyph: Color = .white
    var size: CGFloat = 24

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.46, weight: .bold))
            .foregroundStyle(glyph)
            .frame(width: size, height: size)
            .background(tint, in: Circle())
            .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 1))
            .accessibilityHidden(true)
    }
}

/// Where a card's item comes from, as a line of the card's text: a soft chip in the unlock-group
/// color holding the group's icon disc and its name ("Founder", "Family", "Rank 10"). The name is
/// always written out, so the group never rests on color alone; the chip is hidden from VoiceOver
/// because the card's label already names the group. At large text sizes the name wraps to a
/// second line instead of being cut off (one line = a capsule, two = a rounded box).
struct UnlockSourceTag: View {
    let label: String
    let systemImage: String
    let tint: Color
    var glyph: Color = .white
    /// The name stays on one line and shrinks to fit, so the cards of one grid row keep one height
    /// (owner 2026-12-30). Leave it off where one card fills the row.
    var singleLine = false

    @ScaledMetric(relativeTo: .caption2) private var discSize: CGFloat = 16

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: (discSize + 4) / 2, style: .continuous)
    }

    var body: some View {
        HStack(spacing: 4) {
            UnlockBadge(systemImage: systemImage, tint: tint, glyph: glyph, size: discSize)
            if singleLine {
                OneLineLabel(text: label, font: .caption2.weight(.semibold))
                    .foregroundStyle(.primary.opacity(0.8))
            } else {
                Text(label)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.primary.opacity(0.8))
                    .lineLimit(2).minimumScaleFactor(0.9)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.leading, 2).padding(.trailing, 8).padding(.vertical, 2)
        .background(tint.opacity(0.16), in: shape)
        .overlay(shape.strokeBorder(tint.opacity(0.35), lineWidth: 0.5))
        .accessibilityHidden(true)
    }
}

/// The rarity line under a card's name: "● EPIC · Selected". When the line is too wide for the
/// card (large text sizes, long translations) the state moves under the rarity instead of being
/// cut off. Text, not color alone, carries the rarity.
struct CardRarityLine: View {
    let rarity: LicenseRarity
    var stateText: String? = nil
    /// The state never moves under the rarity: the line shrinks to fit and keeps a full line's
    /// height, so the cards of one grid row keep one height (owner 2026-12-30).
    var singleLine = false

    private var font: Font { .caption2.weight(.bold) }
    private var minimumScale: CGFloat { singleLine ? LabelFit.minimumScale : 0.7 }

    var body: some View {
        if singleLine {
            ZStack {
                Text(" ").font(font).hidden().accessibilityHidden(true)
                oneLine
            }
        } else {
            ViewThatFits(in: .horizontal) {
                oneLine
                VStack(spacing: 2) {
                    rarityLabel
                    if let stateText { state(stateText) }
                }
            }
        }
    }

    private var oneLine: some View {
        HStack(spacing: 5) {
            rarityLabel
            if let stateText { state("· \(stateText)") }
        }
    }

    private var rarityLabel: some View {
        HStack(spacing: 5) {
            Circle().fill(rarity.color).frame(width: 7, height: 7)
            Text(rarity.title.uppercased())
                .font(font).foregroundStyle(rarity.color)
                .lineLimit(1).minimumScaleFactor(minimumScale)
        }
    }

    private func state(_ text: String) -> some View {
        Text(text)
            .font(font).foregroundStyle(.secondary)
            .lineLimit(1).minimumScaleFactor(minimumScale)
    }
}

extension UnlockSourceTag {
    /// `label` replaces the source's own name, e.g. "Rank 5" for a progression avatar.
    init(_ source: AvatarUnlockSource, label: String? = nil, singleLine: Bool = false) {
        self.init(label: label ?? source.localizedLabel, systemImage: source.lockIconName,
                  tint: source.tint, glyph: source.badgeGlyph, singleLine: singleLine)
    }
}

struct AvatarLockOverlayView: View {
    let unlockSource: AvatarUnlockSource
    let size: CGFloat
    let style: AvatarLockBadgeStyle
    /// Replaces the source's own name in the `.detailed` capsule.
    let label: String?
    
    init(unlockSource: AvatarUnlockSource, size: CGFloat = 24, style: AvatarLockBadgeStyle = .overlay,
         label: String? = nil) {
        self.unlockSource = unlockSource
        self.label = label
        self.size = size
        self.style = style
    }
    
    var body: some View {
        switch style {
        case .compact:
            UnlockBadge(systemImage: unlockSource.lockIconName, tint: unlockSource.tint,
                        glyph: unlockSource.badgeGlyph)
        case .overlay:
            Image(systemName: unlockSource.lockIconName)
                .font(.system(size: size * 0.5, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Color.black.opacity(0.5))
                .clipShape(Circle())
        case .detailed:
            HStack(spacing: 6) {
                Image(systemName: unlockSource.lockIconName)
                    .accessibilityHidden(true)   // VoiceOver read the star as "Favorite"; the text names the group
                Text(label ?? unlockSource.localizedLabel)
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(unlockSource.badgeGlyph)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(unlockSource.tint, in: Capsule())
        }
    }
}

#Preview("Compact - every group") {
    HStack(spacing: 10) {
        ForEach(AvatarUnlockSource.allCases, id: \.self) {
            AvatarLockOverlayView(unlockSource: $0, style: .compact)
        }
    }
    .padding()
}

#Preview("Source tag - every group") {
    VStack(alignment: .leading, spacing: 8) {
        ForEach(AvatarUnlockSource.allCases, id: \.self) { UnlockSourceTag($0) }
    }
    .padding()
}

#Preview("Overlay - Gold") {
    AvatarLockOverlayView(unlockSource: .gold, size: 32, style: .overlay)
        .padding()
}

#Preview("Detailed") {
    AvatarLockOverlayView(unlockSource: .familyPass, style: .detailed)
        .padding()
}
