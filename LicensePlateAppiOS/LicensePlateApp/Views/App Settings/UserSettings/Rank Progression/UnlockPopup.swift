//
//  UnlockPopup.swift
//  RoadTrip Royale
//
//  A celebratory popup for rank-ups, achievements, and unlocks, plus a small
//  presenter that queues events so several can play back-to-back.
//
//  `RewardPopupWindowHost` is installed once at app launch (see `LicensePlateAppApp`).
//  For SwiftUI previews, attach `.rewardPopupHost(presenter)` on the preview root.
//
//  Ranks and achievements go through `UnlockCelebrationQueue`, which remembers what was shown.
//  Fire other events whenever they happen:
//
//      rewards.show(.returnStreak(days: 5))
//      rewards.show(.cosmetic(cosmetic))     // from LicenseCosmetic
//

import SwiftUI
import Combine

// MARK: - Event

enum RewardEvent: Identifiable {
    case rankUp(Rank)
    /// Several ranks passed at once, lowest first.
    case ranksUp([Rank])
    case achievement(Achievement)
    case unlock(title: String, detail: String, icon: String, rarity: LicenseRarity)
    case returnStreak(days: Int)

    var id: String {
        switch self {
        case .rankUp(let r):       return "rank-\(r.level)"
        case .ranksUp(let ranks):  return "ranks-" + ranks.map { "\($0.level)" }.joined(separator: "-")
        case .achievement(let a):  return "ach-\(a.id)"
        case .unlock(let t, _, _, _): return "unlock-\(t)"
        case .returnStreak(let days): return "return-streak-\(days)"
        }
    }

    /// Convenience bridge from the cosmetics catalog.
    static func cosmetic(_ c: LicenseCosmetic) -> RewardEvent {
        .unlock(title: c.localizedName, detail: "New explorers license skin unlocked.".localized,
                icon: c.source.icon, rarity: c.rarity)
    }

    var kicker: String {
        switch self {
        case .rankUp, .ranksUp: return "reward.popup.kicker.rank_up".localized
        case .achievement: return "reward.popup.kicker.achievement".localized
        case .unlock: return "reward.popup.kicker.unlock".localized
        case .returnStreak: return "return_streak.celebration.kicker".localized
        }
    }

    var title: String {
        switch self {
        case .rankUp(let r):      return r.title
        case .ranksUp(let ranks): return ranks.last?.title ?? ""
        case .achievement(let a): return a.title
        case .unlock(let t, _, _, _): return t
        case .returnStreak(let days):
            return String(format: "return_streak.celebration.title".localized, days)
        }
    }

    var detail: String {
        switch self {
        case .rankUp, .ranksUp:
            return "reward.popup.rank_up.detail".localized(ranks.last?.level ?? 0)
        case .achievement(let a): return a.detail
        case .unlock(_, let d, _, _): return d
        case .returnStreak: return "return_streak.celebration.detail".localized
        }
    }

    var icon: String {
        switch self {
        case .rankUp(let r):      return r.icon
        case .ranksUp(let ranks): return ranks.last?.icon ?? "car.fill"
        case .achievement(let a): return a.icon
        case .unlock(_, _, let i, _): return i
        case .returnStreak: return "flame.fill"
        }
    }

    var color: Color {
        switch self {
        case .rankUp(let r):      return r.accent
        case .ranksUp(let ranks): return ranks.last?.accent ?? EarnedPalette.steel
        case .achievement(let a): return a.isMembership ? a.rarity.color : a.rarity.earnedColor
        case .unlock(_, _, _, let r): return r.color
        case .returnStreak: return Color(red: 0.75, green: 0.32, blue: 0.05)
        }
    }

    /// Text and icons on `color`. The membership colors are lighter than the earned ones.
    var onColor: Color {
        switch self {
        case .rankUp, .ranksUp, .returnStreak: return .white
        case .achievement(let a): return a.isMembership ? a.rarity.membershipGlyph : .white
        case .unlock(_, _, _, let r): return r.membershipGlyph
        }
    }

    /// The ranks reached, lowest first; empty for the other events.
    var ranks: [Rank] {
        switch self {
        case .rankUp(let r):      return [r]
        case .ranksUp(let ranks): return ranks
        case .achievement, .unlock, .returnStreak: return []
        }
    }

    /// What a rank or an achievement gives. `.ranksUp` shows each item under its rank instead.
    var items: [ProgressionItemPresentation] {
        switch self {
        case .rankUp(let r):      return r.itemPresentations
        case .achievement(let a): return [a.itemPresentation].compactMap { $0 }
        case .ranksUp, .unlock, .returnStreak: return []
        }
    }

    /// The whole popup as VoiceOver announces it.
    var announcement: String {
        var parts = [kicker, title, detail]
        if case .ranksUp(let ranks) = self {
            for rank in ranks {
                parts.append(rank.popupRowText)
                parts += rank.itemPresentations.map(\.spokenText)
            }
        }
        parts += items.map(\.spokenText)
        if let xpReward { parts.append("reward.popup.xp_bonus".localized(xpReward.formatted())) }
        return parts
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ". ")) }
            .joined(separator: ". ")
    }

    var xpReward: Int? {
        if case .achievement(let a) = self, a.xpReward > 0 { return a.xpReward }
        return nil
    }

    var analyticsKind: String {
        switch self {
        case .rankUp, .ranksUp: return "rank_up"
        case .achievement: return "achievement"
        case .unlock: return "unlock"
        case .returnStreak: return "return_streak"
        }
    }
}

extension Rank {
    /// "Rank 6: Highway Scout".
    var popupRowText: String { "reward.popup.rank_row".localized(level, title) }
}

private extension LicenseRarity {
    /// An earned achievement: never the gold, purple or pink of the paid styles.
    var earnedColor: Color {
        switch self {
        case .common:    return EarnedPalette.steel
        case .rare:      return EarnedPalette.blue
        case .epic:      return EarnedPalette.teal
        case .legendary: return EarnedPalette.green
        case .mythic:    return EarnedPalette.navy
        }
    }

    /// Readable on `color`.
    var membershipGlyph: Color { self == .epic ? .white : .black.opacity(0.85) }
}

// MARK: - Presenter (queue)

@MainActor
final class RewardPresenter: ObservableObject {

    static let shared = RewardPresenter()

    @Published private(set) var current: RewardEvent?
    private var queue: [(event: RewardEvent, onPresented: (() -> Void)?)] = []

    /// - Parameter onPresented: runs when the popup comes on screen, not when it is queued.
    func show(_ event: RewardEvent, onPresented: (() -> Void)? = nil) {
        if current?.id == event.id { return }
        if queue.contains(where: { $0.event.id == event.id }) { return }
        queue.append((event, onPresented))
        presentNext()
    }

    func dismiss() {
        if let event = current {
            AnalyticsService.shared.log(
                .achievementCelebrationDismissed(eventId: event.id, kind: event.analyticsKind)
            )
        }
        withAnimation(Self.animation(.spring(response: 0.4, dampingFraction: 0.85))) { current = nil }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { [weak self] in
            self?.presentNext()
        }
    }

    func reset() {
        queue.removeAll()
        current = nil
    }

    private func presentNext() {
        guard current == nil, !queue.isEmpty else { return }
        let next = queue.removeFirst()
        withAnimation(Self.animation(.spring(response: 0.5, dampingFraction: 0.78))) { current = next.event }
        next.onPresented?()
    }

    /// Reduce Motion: a plain fade.
    private static func animation(_ full: Animation) -> Animation {
        UIAccessibility.isReduceMotionEnabled ? .easeInOut(duration: 0.2) : full
    }
}

// MARK: - Host modifier

extension View {
    func rewardPopupHost(_ presenter: RewardPresenter) -> some View {
        modifier(RewardPopupHost(presenter: presenter))
    }
}

/// In-tree overlay for SwiftUI previews only. Production uses `RewardPopupWindowHost`.
struct RewardPopupHost: ViewModifier {
    @ObservedObject var presenter: RewardPresenter

    func body(content: Content) -> some View {
        content.overlay {
            RewardPopupOverlayContent(presenter: presenter)
        }
    }
}

// MARK: - Popup view

struct RewardPopupView: View {
    let event: RewardEvent
    var onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var badgePopped = false

    private var isLargeText: Bool { dynamicTypeSize.isAccessibilitySize }
    private var maxWidth: CGFloat { isLargeText || horizontalSizeClass == .regular ? 440 : 320 }

    var body: some View {
        VStack(spacing: 14) {
            // Scrolls only when it has to; the button below stays in reach.
            ViewThatFits(in: .vertical) {
                content
                ScrollView { content }
                    .scrollIndicatorsFlash(onAppear: true)
            }
            continueButton
        }
        .padding(20)
        .frame(maxWidth: maxWidth)
        .background(Color.Theme.background, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(event.color.opacity(0.4), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.3), radius: 24, y: 10)
        .padding(isLargeText ? 12 : 28)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onDismiss)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.spring(response: 0.5, dampingFraction: 0.55).delay(0.06)) {
                badgePopped = true
            }
        }
        .task {
            // After VoiceOver has moved to the popup, or it would cut the announcement off.
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            UIAccessibility.post(notification: .announcement, argument: NSAttributedString(
                string: event.announcement,
                attributes: [.accessibilitySpeechAnnouncementPriority: UIAccessibilityPriority.high]
            ))
        }
    }

    private var content: some View {
        VStack(spacing: 14) {
            badge

            Text(event.kicker)
                .font(.caption.weight(.heavy)).kerning(1.5)
                .foregroundStyle(Color.Theme.softBrown)

            Text(event.title)
                .font(.title2.weight(.bold))
                .foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)

            Text(event.detail)
                .font(.subheadline)
                .foregroundStyle(Color.Theme.softBrown)

            if case .ranksUp(let ranks) = event {
                ForEach(ranks) { rank in
                    VStack(spacing: 10) {
                        Text(rank.popupRowText)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        items(rank.itemPresentations)
                    }
                }
            }

            items(event.items)

            if let xp = event.xpReward {
                HStack(spacing: 5) {
                    Image(systemName: "bolt.fill")
                        .accessibilityHidden(true)
                    Text("reward.popup.xp_bonus".localized(xp.formatted()))
                }
                .font(.footnote.weight(.bold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(event.color.opacity(0.15), in: Capsule())
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
    }

    /// Decorative; smaller at the largest text sizes, where the words need the room.
    private var badge: some View {
        ZStack {
            if !isLargeText {
                RayBurst(color: event.color, isSpinning: !reduceMotion)
                    .frame(width: 168, height: 168)
            }
            Image(systemName: event.icon)
                .font(.system(size: isLargeText ? 28 : 42, weight: .bold))
                .foregroundStyle(event.onColor)
                .frame(width: isLargeText ? 60 : 92, height: isLargeText ? 60 : 92)
                .background(
                    Circle().fill(LinearGradient(colors: [event.color, event.color.opacity(0.7)],
                                                 startPoint: .top, endPoint: .bottom))
                )
                .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 2))
                .shadow(color: event.color.opacity(0.6), radius: 18)
                .scaleEffect(badgePopped || reduceMotion ? 1 : 0.4)
        }
        .padding(.top, 6)
        .accessibilityHidden(true)
    }

    private func items(_ items: [ProgressionItemPresentation]) -> some View {
        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
            VStack(spacing: 8) {
                if let picture = item.picture {
                    ProgressionItemPictureView(picture: picture)
                }
                VStack(spacing: 2) {
                    Text(item.kindLabel)
                        .font(.caption)
                        .foregroundStyle(Color.Theme.softBrown)
                    Text(item.name)
                        .font(.headline)
                        .foregroundStyle(.primary)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.spokenText)
        }
    }

    private var continueButton: some View {
        Button(action: onDismiss) {
            Text("reward.popup.continue".localized)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(event.onColor)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 11)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(event.color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// A slow-rotating ray burst behind the badge.
private struct RayBurst: View {
    let color: Color
    let isSpinning: Bool
    @State private var spin = false

    var body: some View {
        ZStack {
            ForEach(0..<12, id: \.self) { i in
                Capsule()
                    .fill(color.opacity(0.45))
                    .frame(width: 4, height: 64)
                    .offset(y: -42)
                    .rotationEffect(.degrees(Double(i) / 12 * 360))
            }
        }
        .rotationEffect(.degrees(spin ? 360 : 0))
        .mask(RadialGradient(colors: [.white, .white.opacity(0.0)],
                             center: .center, startRadius: 12, endRadius: 84))
        .onAppear {
            guard isSpinning else { return }
            withAnimation(.linear(duration: 16).repeatForever(autoreverses: false)) { spin = true }
        }
    }
}

// MARK: - Previews

private struct PopupPreview: View {
    let event: RewardEvent

    static let ranks = ProgressionCatalogProjection.rankLadder(from: ProgressionCatalogLoader.loadBundled()).ranks

    static func achievement(_ item: ProgressionCatalogItemRef?) -> Achievement {
        Achievement(id: "coast_to_coast", title: "achievement.coast_to_coast.title".localized,
                    detail: "achievement.coast_to_coast.detail".localized, icon: "water.waves",
                    rarity: .legendary, category: .exploration, xpReward: 500, item: item)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.55).ignoresSafeArea()
            RewardPopupView(event: event) {}
        }
    }
}

#Preview("Rank with item") { PopupPreview(event: .rankUp(PopupPreview.ranks[4])) }

#Preview("Rank with item, dark") {
    PopupPreview(event: .rankUp(PopupPreview.ranks[18])).preferredColorScheme(.dark)
}

#Preview("Rank without item") { PopupPreview(event: .rankUp(PopupPreview.ranks[5])) }

#Preview("Achievement with item") {
    PopupPreview(event: .achievement(PopupPreview.achievement(.init(kind: .avatar, id: "raccoon"))))
}

#Preview("Achievement without item") { PopupPreview(event: .achievement(PopupPreview.achievement(nil))) }

#Preview("Several ranks") { PopupPreview(event: .ranksUp(Array(PopupPreview.ranks[1...6]))) }

#Preview("Several ranks, largest text") {
    PopupPreview(event: .ranksUp(Array(PopupPreview.ranks[1...6]))).dynamicTypeSize(.accessibility5)
}

#Preview("Return streak") { PopupPreview(event: .returnStreak(days: 5)) }

#Preview("Queue") {
    @Previewable @StateObject var rewards = RewardPresenter()
    Button("Queue two") {
        rewards.show(.rankUp(PopupPreview.ranks[4]))
        rewards.show(.achievement(PopupPreview.achievement(nil)))
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .rewardPopupHost(rewards)
}
