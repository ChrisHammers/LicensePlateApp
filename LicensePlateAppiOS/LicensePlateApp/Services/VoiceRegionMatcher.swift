//
//  VoiceRegionMatcher.swift
//  LicensePlateApp
//
//  SRS L11 — the voice matcher (moved out of `LicensePlateGameView.processRecognizedText` in 1 of 3).
//  Pure logic: no state, no SwiftData, no Firebase.
//
//  2 of 3, the rule:
//  1. Normalize the heard text and every form: lowercase, fold accents, "&" → "and", a word-final
//     "'s" ends the word ("michigan's" → "michigan"), drop "." and other apostrophes
//     ("d.c." → "dc", "hawai'i" → "hawaii"), any other non-letter/digit → space.
//  2. Phrase candidates: every place a form of a region (its English name, an extra spoken name
//     or an abbreviation from the tables below) occurs as whole words, over ALL regions.
//     Plate letters read aloud are not a place: an abbreviation is not a candidate when the word
//     directly before or after it is a number or a single letter ("B C D 4 5 6", "BC 1234"); a
//     lone "a" before it is the article ("I saw a B C plate") unless the word before that "a" is
//     itself a number or a single letter ("X A B C"). Such a form counts as never found.
//  3. Overlaps: a candidate is dropped when an overlapping candidate is longer, or as long and
//     starts earlier ("virginia" inside "west virginia", "california" inside "baja california").
//  4. Scope: only in-scope candidates are kept. If candidates existed but none is in scope,
//     nothing matches and the fuzzy rule is NOT run (an out-of-scope place marks nothing).
//  5. Pick: a name (English name or spoken name) beats an abbreviation; then the order of the
//     region list (today's tie rule).
//  6. Fuzzy fallback, only when there was no phrase candidate at all: the old word-level scoring
//     (the 4-letter-prefix rule), over the in-scope regions, on the normalized words. Between two
//     single-word regions the longer shared prefix wins, then list order. A heard word that
//     begins with the full name of a one-word region (and is longer) can give no OTHER one-word
//     region ("michigander" never gives Michoacán; "michoacana" never gives Michigan).
//  A place reached only through the fuzzy rule is lost when any form of an out-of-scope place is
//  in the phrase (step 4 returns nil first); an in-scope place named by a form is never lost to
//  an out-of-scope place elsewhere in the phrase, but an overlapping longer one drops it (step 3).
//

import Foundation

nonisolated enum VoiceRegionMatcher {

    /// Extra spoken NAMES per region id (already normalized). A name beats an abbreviation.
    static let spokenNames: [String: [String]] = [
        "us-dc": ["washington dc", "washington d c"],
        "us-vi": ["virgin islands", "united states virgin islands", "u s virgin islands",
                  "virgin island", "us virgin island"],
        "us-mp": ["northern marianas", "mariana islands"],
        "ca-nl": ["newfoundland"],
        "ca-nt": ["north west territories"],
        "mx-cmx": ["ciudad de mexico", "distrito federal"],
        "mx-mex": ["estado de mexico"],
        "mx-bcs": ["baja sur"],
        "mx-bcn": ["baja california norte"]
    ]

    /// Abbreviations and spelled letters per region id (already normalized). Spaced letter forms
    /// are listed one by one; there is no letter-joining step.
    static let spokenAbbreviations: [String: [String]] = [
        "us-dc": ["dc", "d c"],
        "us-vi": ["usvi"],
        "us-mp": ["cnmi"],
        "ca-bc": ["bc", "b c"],
        "ca-pe": ["pei", "p e i"],
        "ca-nt": ["nwt", "n w t"],
        "mx-cmx": ["cdmx", "df", "d f"],
        "mx-mex": ["edomex"]
    ]

    /// The region the heard text names, searched over `PlateRegion.all`, or nil.
    /// `PlateRegion.all` is main-actor state, so this convenience form is main-actor only.
    @MainActor
    static func match(_ heardText: String, inScope targetIds: Set<String>) -> PlateRegion? {
        match(heardText, inScope: targetIds, regions: PlateRegion.all)
    }

    /// The region the heard text names, or nil. Only regions whose id is in `targetIds` can match.
    /// `regions` is every region (phrase candidates are found over all of them before the scope
    /// is applied); its ORDER is the tie-break between two places named in one phrase.
    static func match(_ heardText: String, inScope targetIds: Set<String>, regions: [PlateRegion]) -> PlateRegion? {
        let words = normalizedWords(heardText)
        guard !words.isEmpty else { return nil }

        #if DEBUG
        print("🔍 [Speech Match] Processing recognized text: '\(heardText)'")
        print("🔍 [Speech Match] Words extracted: \(words)")
        #endif

        let candidates = phraseCandidates(in: words, regions: regions)
        if !candidates.isEmpty {
            let kept = droppingOverlapped(candidates)
            let inScope = kept.filter { targetIds.contains(regions[$0.regionIndex].id) }
            guard let best = inScope.min(by: { lhs, rhs in
                (lhs.isAbbreviation ? 1 : 0, lhs.regionIndex) < (rhs.isAbbreviation ? 1 : 0, rhs.regionIndex)
            }) else {
                #if DEBUG
                print("❌ [Speech Match] Only out-of-scope places named: \(kept.map { regions[$0.regionIndex].name })")
                #endif
                return nil
            }
            #if DEBUG
            print("✅ [Speech Match] PHRASE MATCH: \(regions[best.regionIndex].name)")
            #endif
            return regions[best.regionIndex]
        }

        return fuzzyMatch(words: words, inScope: targetIds, regions: regions)
    }

    // MARK: - Normalization

    /// Lowercased, accent-folded words: "&" → "and"; a word-final "'s" ends the word
    /// ("michigan's" → "michigan", "it's" → "it"); "." and other apostrophes removed
    /// ("hawai'i" → "hawaii"); any other character that is not a letter or a digit separates words.
    static func normalizedWords(_ text: String) -> [String] {
        let folded = Array(text.lowercased().folding(options: .diacriticInsensitive, locale: nil))
        func isWordCharacter(_ character: Character) -> Bool { character.isLetter || character.isNumber }
        var cleaned = ""
        var index = 0
        while index < folded.count {
            let character = folded[index]
            switch character {
            case "&":
                cleaned += " and "
            case "'", "’":
                let next = index + 1
                if next < folded.count, folded[next] == "s",
                   next + 1 == folded.count || !isWordCharacter(folded[next + 1]) {
                    cleaned += " "
                    index += 2
                    continue
                }
            case ".":
                break
            default:
                cleaned.append(isWordCharacter(character) ? character : " ")
            }
            index += 1
        }
        return cleaned.split(separator: " ").map(String.init)
    }

    // MARK: - Phrase candidates

    nonisolated struct Candidate: Equatable {
        let regionIndex: Int
        let start: Int
        let length: Int
        let isAbbreviation: Bool
    }

    /// The normalized forms of one region: its English name and spoken names, then its
    /// abbreviations. A form repeated within the region is kept once.
    static func forms(of region: PlateRegion) -> [(words: [String], isAbbreviation: Bool)] {
        var result: [(words: [String], isAbbreviation: Bool)] = []
        var seen = Set<[String]>()
        func add(_ text: String, isAbbreviation: Bool) {
            let words = normalizedWords(text)
            guard !words.isEmpty, seen.insert(words).inserted else { return }
            result.append((words, isAbbreviation))
        }
        add(region.name, isAbbreviation: false)
        for name in spokenNames[region.id] ?? [] { add(name, isAbbreviation: false) }
        for abbreviation in spokenAbbreviations[region.id] ?? [] { add(abbreviation, isAbbreviation: true) }
        return result
    }

    /// Every place a form of any region occurs in `words` as whole words, except an abbreviation
    /// read as part of a plate (`isReadAsPlateLetters`).
    static func phraseCandidates(in words: [String], regions: [PlateRegion]) -> [Candidate] {
        var candidates: [Candidate] = []
        for (regionIndex, region) in regions.enumerated() {
            for form in forms(of: region) where form.words.count <= words.count {
                for start in 0...(words.count - form.words.count)
                where Array(words[start..<(start + form.words.count)]) == form.words
                    && !(form.isAbbreviation && isReadAsPlateLetters(words, start: start, length: form.words.count)) {
                    candidates.append(Candidate(
                        regionIndex: regionIndex,
                        start: start,
                        length: form.words.count,
                        isAbbreviation: form.isAbbreviation
                    ))
                }
            }
        }
        return candidates
    }

    /// True when the words at `start..<start + length` sit inside a plate read aloud: the word
    /// directly after is a number or a single letter, or the word directly before is one. A word
    /// "a" directly before is the article (not a plate letter) unless the word before that "a" is
    /// itself a number or a single letter: "I saw a B C plate" and "a b c" keep British Columbia,
    /// "X A B C" does not.
    static func isReadAsPlateLetters(_ words: [String], start: Int, length: Int) -> Bool {
        func isPlateWord(_ word: String) -> Bool {
            word.count == 1 || (!word.isEmpty && word.allSatisfy(\.isNumber))
        }
        let end = start + length
        if end < words.count, isPlateWord(words[end]) { return true }
        guard start > 0, isPlateWord(words[start - 1]) else { return false }
        guard words[start - 1] == "a" else { return true }
        return start >= 2 && isPlateWord(words[start - 2])
    }

    /// Drops every candidate that an overlapping candidate beats: longer, or as long and earlier.
    static func droppingOverlapped(_ candidates: [Candidate]) -> [Candidate] {
        func overlaps(_ a: Candidate, _ b: Candidate) -> Bool {
            a.start < b.start + b.length && b.start < a.start + a.length
        }
        func beats(_ a: Candidate, _ b: Candidate) -> Bool {
            a.length > b.length || (a.length == b.length && a.start < b.start)
        }
        return candidates.filter { candidate in
            !candidates.contains { other in overlaps(other, candidate) && beats(other, candidate) }
        }
    }

    // MARK: - Fuzzy fallback (the old word-level scoring, unchanged in substance)

    private static func fuzzyMatch(words: [String], inScope targetIds: Set<String>, regions: [PlateRegion]) -> PlateRegion? {
        // Try to find a matching region - prioritize better matches
        var bestMatch: PlateRegion?
        var bestMatchScore = 0
        // Two single-word regions that both pass the 4-letter rule: the one sharing the longer
        // prefix with the heard word wins ("missourian" → Missouri, not Mississippi); then list order.
        var bestMatchPrefix = 0
        func commonPrefixLength(_ a: String, _ b: String) -> Int {
            zip(a, b).prefix(while: { $0 == $1 }).count
        }

        // A heard word that begins with the full name of a one-word region (any region, in scope
        // or not) and is longer gives no other one-word region: "michigander" passes the 4-letter
        // rule for Michoacán (Michigan is too short for it) but must not give Michoacán.
        // Multi-word regions are not limited by this ("west virginian" stays West Virginia).
        let oneWordNames: [String] = regions.compactMap { region in
            let words = normalizedWords(region.name)
            return words.count == 1 ? words[0] : nil
        }
        func beginsWithAnotherOneWordName(_ word: String, than regionWord: String) -> Bool {
            oneWordNames.contains { name in name != regionWord && word != name && word.hasPrefix(name) }
        }

        // Only search in game-scoped target regions (respect territory / DC options).
        let enabledRegions = regions.filter { targetIds.contains($0.id) }

        for region in enabledRegions {
            let regionWords = normalizedWords(region.name)
            guard !regionWords.isEmpty else { continue }

            // For multi-word regions, we need stricter matching
            // Check if all words match exactly or very closely
            if regionWords.count > 1 {
                // For multi-word regions, require ALL words to match
                // Use a fresh copy of words for each region check
                var availableWords = words
                var matchedWords = 0
                var matchedWordDetails: [String] = []
                var allWordsMatched = true

                for regionWord in regionWords {
                    var foundMatch = false
                    var matchType = ""
                    var matchedWord: String? = nil

                    // Find the first available word that matches
                    for (index, word) in availableWords.enumerated() {
                        // Exact match (preferred)
                        if word == regionWord {
                            foundMatch = true
                            matchType = "exact"
                            matchedWord = word
                            availableWords.remove(at: index)
                            break
                        }
                    }

                    // If no exact match, try fuzzy matching only for very similar words
                    if !foundMatch {
                        for (index, word) in availableWords.enumerated() {
                            // Only allow fuzzy matching if words are very similar (same length or very close)
                            let lengthDiff = abs(word.count - regionWord.count)
                            if lengthDiff <= 2 && word.count >= 3 && regionWord.count >= 3 {
                                // Check if first 4 characters match (more strict than 3)
                                let wordPrefix = String(word.prefix(min(4, word.count)))
                                let regionPrefix = String(regionWord.prefix(min(4, regionWord.count)))

                                if wordPrefix == regionPrefix {
                                    foundMatch = true
                                    matchType = "fuzzy-prefix"
                                    matchedWord = word
                                    availableWords.remove(at: index)
                                    break
                                }
                            }
                        }
                    }

                    if foundMatch {
                        matchedWords += 1
                        matchedWordDetails.append("'\(regionWord)' (matched via \(matchType) with '\(matchedWord ?? "")')")
                    } else {
                        allWordsMatched = false
                        matchedWordDetails.append("'\(regionWord)' (NO MATCH)")
                    }
                }

                // Only consider it a match if ALL words matched
                if allWordsMatched && matchedWords == regionWords.count {
                    #if DEBUG
                    print("🔍 [Speech Match] Candidate: \(region.name) - Matched \(matchedWords)/\(regionWords.count) words")
                    print("   Details: \(matchedWordDetails.joined(separator: ", "))")
                    #endif

                    if matchedWords > bestMatchScore {
                        bestMatch = region
                        bestMatchScore = matchedWords
                        #if DEBUG
                        print("   ⭐ New best match (multi-word): \(region.name) with score \(bestMatchScore)")
                        #endif
                    }
                } else if matchedWords > 0 {
                    #if DEBUG
                    print("⚠️ [Speech Match] Partial: \(region.name) - Only matched \(matchedWords)/\(regionWords.count) words")
                    print("   Details: \(matchedWordDetails.joined(separator: ", "))")
                    #endif
                }
            } else {
                // Single word regions - use original logic but be more strict
                let regionWord = regionWords[0]

                let matchingWords = words.filter { word in
                    // Exact match
                    if word == regionWord {
                        return true
                    }
                    // Fuzzy match only if very similar
                    if word.count >= 3 && regionWord.count >= 3
                        && !beginsWithAnotherOneWordName(word, than: regionWord) {
                        let lengthDiff = abs(word.count - regionWord.count)
                        if lengthDiff <= 2 {
                            let wordPrefix = String(word.prefix(min(4, word.count)))
                            let regionPrefix = String(regionWord.prefix(min(4, regionWord.count)))
                            if wordPrefix == regionPrefix {
                                return true
                            }
                        }
                    }
                    return false
                }

                if !matchingWords.isEmpty {
                    let prefix = matchingWords.map { commonPrefixLength($0, regionWord) }.max() ?? 0
                    if 1 > bestMatchScore || (bestMatchScore == 1 && prefix > bestMatchPrefix) {
                        bestMatch = region
                        bestMatchScore = 1
                        bestMatchPrefix = prefix
                        #if DEBUG
                        print("   ⭐ New best match (single word): \(region.name)")
                        #endif
                    }
                }
            }
        }

        // If we found a good match, use it
        if let match = bestMatch {
            #if DEBUG
            print("✅ [Speech Match] FUZZY MATCH: \(match.name) with score \(bestMatchScore)")
            #endif
            return match
        } else {
            #if DEBUG
            print("❌ [Speech Match] NO MATCH FOUND for '\(words.joined(separator: " "))'")
            #endif
            return nil
        }
    }
}
