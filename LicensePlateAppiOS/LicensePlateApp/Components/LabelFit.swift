//
//  LabelFit.swift
//  LicensePlateApp
//
//  One rule for a label that must stay inside a fixed width (owner 2026-12-18): a label of ONE
//  word cannot wrap, so it may shrink (one line, down to `LabelFit.minimumScale` of its size);
//  a label of SEVERAL words wraps onto more lines instead of being cut. Used by the Settings
//  rows, the START / END / ENDED tile of the trip and game screens, and the game screen's tabs.
//

import SwiftUI

nonisolated enum LabelFit {

    /// How far a one-word label may shrink to stay on one line.
    static let minimumScale: CGFloat = 0.7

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

    func body(content: Content) -> some View {
        if singleWord, maxLines != nil {
            content
                .lineLimit(1)
                .minimumScaleFactor(LabelFit.minimumScale)
        } else if singleWord {
            // Where the row can grow, the label keeps its full line height: it shrinks only
            // when the WIDTH is too small. Without this a List row squeezed every label that
            // was allowed to shrink (seen on the simulator 2026-12-18: "Profile" and "Friends"
            // came out smaller than "Family" with room to spare).
            content
                .lineLimit(1)
                .minimumScaleFactor(LabelFit.minimumScale)
                .fixedSize(horizontal: false, vertical: true)
        } else if let maxLines {
            // A tile of a fixed height: wrap, but stay inside it. Without the limit a caption of
            // several words grew past the tile (seen on the simulator 2026-12-18: "JUEGO
            // TERMINADO" in a narrow tile drew above and below its background).
            content
                .lineLimit(maxLines)
                .minimumScaleFactor(LabelFit.minimumScale)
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
    /// the row can grow taller.
    func labelFit(for text: String, alignment: TextAlignment = .center, maxLines: Int? = nil) -> some View {
        modifier(LabelFitModifier(singleWord: LabelFit.isSingleWord(text), alignment: alignment, maxLines: maxLines))
    }
}

// MARK: - A tile that follows its row

extension View {
    /// A tile that takes the size its row gives it without adding to that size. The content is
    /// laid out INSIDE the box: a caption of two lines makes the tile no taller than its
    /// neighbours, it shrinks to fit instead (owner 2026-12-18, the three tiles of the trip and
    /// game screens: "some other way to not allow the size to change. It should be static per
    /// screen size."). Use it for the tile whose words change (START / END / ENDED …); the
    /// tiles with a number set the row's height. Put the tile's background after this.
    func followsRowSize() -> some View {
        Color.clear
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
