//
//  LabelFit.swift
//  LicensePlateApp
//
//  One rule for a label that must stay inside a fixed width (owner 2026-12-18): a label of ONE
//  word cannot wrap, so it may shrink (one line, down to `LabelFit.minimumScale` of its size);
//  a label of SEVERAL words wraps onto more lines instead of being cut. Used by the Settings
//  rows, the three tiles of the trip and game screens, and the game screen's tabs. In the three
//  tiles the words and numbers shrink as far as needed (`LabelFit.tileMinimumScale`) and are
//  never cut (owner 2026-12-18); elsewhere the limit stays `LabelFit.minimumScale`.
//

import SwiftUI

nonisolated enum LabelFit {

    /// How far a one-word label may shrink to stay on one line.
    static let minimumScale: CGFloat = 0.7

    /// Owner 2026-12-18: the words and numbers in the three tiles of the trip and game screens
    /// are never cut; they take the largest size that fits their tile. 0.1 is "no practical
    /// limit": `minimumScaleFactor` must be above 0, and SwiftUI shrinks only as far as needed.
    static let tileMinimumScale: CGFloat = 0.1

    /// Whether `text` is a single word: after trimming the ends, it has no breaking whitespace
    /// inside (space, tab, newline). A non-breaking space (U+00A0, U+202F, as in French "Quoi ?")
    /// does not split words, nor does a hyphen or a slash. The empty string is a single word.
    static func isSingleWord(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.unicodeScalars.contains { scalar in
            CharacterSet.whitespacesAndNewlines.contains(scalar) && !nonBreakingSpaces.contains(scalar)
        }
    }

    private static let nonBreakingSpaces: Set<Unicode.Scalar> = ["\u{00A0}", "\u{202F}", "\u{2007}"]
}

private struct LabelFitModifier: ViewModifier {
    let singleWord: Bool
    let alignment: TextAlignment
    let maxLines: Int?
    let minimumScale: CGFloat

    func body(content: Content) -> some View {
        if singleWord, maxLines != nil {
            content
                .lineLimit(1)
                .minimumScaleFactor(minimumScale)
        } else if singleWord {
            // Where the row can grow, the label keeps its full line height: it shrinks only
            // when the WIDTH is too small. Without this a List row squeezed every label that
            // was allowed to shrink (seen on the simulator 2026-12-18: "Profile" and "Friends"
            // came out smaller than "Family" with room to spare).
            content
                .lineLimit(1)
                .minimumScaleFactor(minimumScale)
                .fixedSize(horizontal: false, vertical: true)
        } else if let maxLines {
            // A tile of a fixed height: wrap, but stay inside it. Without the limit a caption of
            // several words grew past the tile (seen on the simulator 2026-12-18: "JUEGO
            // TERMINADO" in a narrow tile drew above and below its background).
            content
                .lineLimit(maxLines)
                .minimumScaleFactor(minimumScale)
                .multilineTextAlignment(alignment)
        } else {
            content
                .multilineTextAlignment(alignment)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension View {
    /// Applies the label-fit rule for `text` (the string this view shows): one word shrinks on
    /// one line, several words wrap with `alignment`. `maxLines` is for a label inside a box of
    /// a fixed height (a tile): several words then wrap onto at most that many lines and may
    /// shrink like a single word, so the label never draws outside its box. Leave it nil where
    /// the row can grow taller. `minimumScale` is how far the label may shrink: the default
    /// `LabelFit.minimumScale` (70%); the three tiles of the trip and game screens pass
    /// `LabelFit.tileMinimumScale` so their words are never cut.
    func labelFit(
        for text: String,
        alignment: TextAlignment = .center,
        maxLines: Int? = nil,
        minimumScale: CGFloat = LabelFit.minimumScale
    ) -> some View {
        modifier(LabelFitModifier(
            singleWord: LabelFit.isSingleWord(text),
            alignment: alignment,
            maxLines: maxLines,
            minimumScale: minimumScale
        ))
    }
}

// MARK: - A tile that follows its row

extension View {
    /// A tile that takes the size its row gives it without adding to that size. The content is
    /// laid out INSIDE the box: a caption of two lines makes the tile no taller than its
    /// neighbours, it shrinks to fit instead (owner 2026-12-18, the three tiles of the trip and
    /// game screens: "some other way to not allow the size to change. It should be static per
    /// screen size."). Use it for the tile whose words change (START / END / ENDED …); the
    /// tiles with a number set the row's height (`keepsHeight(of:)`). Put the tile's background
    /// after this.
    func followsRowSize() -> some View {
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(self)
    }

    /// A tile whose size comes from `reference`, not from its own words: `reference` is laid out
    /// hidden and the tile's content is drawn inside the box it makes. Give it the tile's texts
    /// in a form that never shrinks or wraps (a digit over a digit): the row then has one height
    /// per screen and text size, in every language and state (owner 2026-12-18: "It should be
    /// static per screen size."). Without it a tile whose word shrinks is shorter than one whose
    /// word fits, so the row's height followed the words at the large text sizes (seen on the
    /// simulator 2026-12-18: the Spanish game screen's row was lower than the trip screen's).
    /// Used by the two count tiles; the middle tile follows them with `followsRowSize()`. Put
    /// the tile's background after this.
    func keepsHeight<Reference: View>(of reference: Reference) -> some View {
        reference
            .hidden()
            .accessibilityHidden(true)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(self)
    }
}

// MARK: - Previews

#Preview("Label fit: narrow tile") {
    HStack(spacing: 8) {
        ForEach(["END", "FIN", "TERMINAR", "DÉMARRER", "Trip not started"], id: \.self) { caption in
            VStack(spacing: 6) {
                Image(systemName: "stop.circle.fill")
                    .font(.system(.title2, design: .rounded))
                    .accessibilityHidden(true)
                Text(caption)
                    .font(.system(.caption, design: .rounded))
                    .fontWeight(.semibold)
                    .labelFit(for: caption)
            }
            .foregroundStyle(.white)
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .frame(width: 80, height: 90)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.red))
        }
    }
    .padding()
}

#if DEBUG
/// The row of three tiles of the trip and game screens, as they build it: two count tiles that
/// keep the height of a hidden "0" over "0", and a middle tile that follows the row.
private struct LabelFitTileRowPreview: View {
    let found: String
    let middle: String
    let remaining: String

    private func count(_ value: String, _ caption: String) -> some View {
        VStack(spacing: 6) {
            Text(value)
                .font(.system(.title, design: .rounded))
                .fontWeight(.semibold)
                .lineLimit(1)
                .minimumScaleFactor(LabelFit.tileMinimumScale)
                .layoutPriority(1)
            Text(caption)
                .font(.system(.caption, design: .rounded))
                .fontWeight(.medium)
                .labelFit(for: caption, maxLines: 2, minimumScale: LabelFit.tileMinimumScale)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 8)
    }

    private func countTile(_ value: String, _ caption: String) -> some View {
        count(value, caption)
            .keepsHeight(of: count("0", "0"))
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.Theme.background))
    }

    var body: some View {
        HStack(spacing: 12) {
            countTile("0", found)
            VStack(spacing: 6) {
                Image(systemName: "stop.circle.fill")
                    .font(.system(.title2, design: .rounded))
                    .accessibilityHidden(true)
                Text(middle)
                    .font(.system(.caption, design: .rounded))
                    .fontWeight(.semibold)
                    .labelFit(for: middle, maxLines: 2, minimumScale: LabelFit.tileMinimumScale)
            }
            .foregroundStyle(.white)
            .padding(.vertical, 12)
            .padding(.horizontal, 8)
            .followsRowSize()
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.red))
            countTile("101", remaining)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 32)
    }
}

/// Every row must come out the same height, whatever its words.
private struct LabelFitTileRowsPreview: View {
    var body: some View {
        VStack(spacing: 24) {
            LabelFitTileRowPreview(found: "FOUND", middle: "END", remaining: "TOTAL")
            LabelFitTileRowPreview(found: "FOUND", middle: "GAME ENDED", remaining: "REMAINING")
            LabelFitTileRowPreview(found: "ENCONTRADAS", middle: "Viaje no iniciado", remaining: "RESTANTES")
            LabelFitTileRowPreview(found: "TROUVÉES", middle: "DÉMARRER", remaining: "RESTANTES")
        }
        .frame(width: 390)
    }
}

#Preview("Label fit: the row of three tiles") {
    LabelFitTileRowsPreview()
}

#Preview("Label fit: the row of three tiles, largest text") {
    LabelFitTileRowsPreview()
        .dynamicTypeSize(.accessibility5)
}
#endif

#Preview("Label fit: narrow settings rows") {
    List {
        SettingNavigationRow(
            title: "Privacy & Permissions",
            description: "Manage location, microphone, notifications, and other permissions",
            icon: "hand.raised.fill"
        ) {}
        SettingNavigationRow(
            title: "New Trip/Game Defaults",
            description: "Set default countries, tracking, and voice settings for new trips and games",
            icon: "plus.circle.fill"
        ) {}
    }
    .listStyle(.insetGrouped)
    .frame(width: 300)
}
