//
//  VoiceRegionMatcher.swift
//  LicensePlateApp
//
//  SRS L11 (1 of 3) — the voice matcher, moved out of `LicensePlateGameView.processRecognizedText`
//  with no change in behaviour. Pure logic: no state, no SwiftData, no Firebase.
//  Today's quirks (for example "West Virginia" gives Virginia) are kept on purpose and pinned
//  by the `QUIRK_` tests in `VoiceRegionMatcherTests`.
//

import Foundation

nonisolated enum VoiceRegionMatcher {

    /// The region the heard text names, searched over `PlateRegion.all`, or nil.
    /// `PlateRegion.all` is main-actor state, so this convenience form is main-actor only.
    @MainActor
    static func match(_ heardText: String, inScope targetIds: Set<String>) -> PlateRegion? {
        match(heardText, inScope: targetIds, regions: PlateRegion.all)
    }

    /// The region the heard text names, or nil. Only regions whose id is in `targetIds` can match.
    /// The ORDER of `regions` is the tie-break: an exact or contained name returns the first such
    /// region at once, and an equal word score keeps the earlier region.
    static func match(_ heardText: String, inScope targetIds: Set<String>, regions: [PlateRegion]) -> PlateRegion? {
        let normalizedText = heardText.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedText.isEmpty else { return nil }

        // Normalize whitespace - replace multiple spaces with single space
        let cleanedText = normalizedText.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)

        // Split text into words for better matching
        let words = cleanedText.components(separatedBy: " ").filter { !$0.isEmpty }

        #if DEBUG
        print("🔍 [Speech Match] Processing recognized text: '\(cleanedText)'")
        print("🔍 [Speech Match] Words extracted: \(words)")
        #endif

        // Try to find a matching region - prioritize exact matches and better matches
        var bestMatch: PlateRegion?
        var bestMatchScore = 0

        // Only search in game-scoped target regions (respect territory / DC options).
        let enabledRegions = regions.filter { targetIds.contains($0.id) }

        for region in enabledRegions {
            let normalizedRegionName = region.name.lowercased()
            let regionWords = normalizedRegionName.components(separatedBy: " ").filter { !$0.isEmpty }

            // Check for exact match (highest priority)
            if cleanedText == normalizedRegionName {
                #if DEBUG
                print("✅ [Speech Match] EXACT MATCH: '\(cleanedText)' == '\(normalizedRegionName)' -> \(region.name)")
                #endif
                return region
            }

            // Check if the recognized text contains the full region name
            if cleanedText.contains(normalizedRegionName) {
                #if DEBUG
                print("✅ [Speech Match] CONTAINS MATCH: '\(cleanedText)' contains '\(normalizedRegionName)' -> \(region.name)")
                #endif
                return region
            }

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
                var foundMatch = false
                var matchType = ""

                let wordMatches = words.contains { word in
                    // Exact match
                    if word == regionWord {
                        foundMatch = true
                        matchType = "exact"
                        return true
                    }
                    // Fuzzy match only if very similar
                    if word.count >= 3 && regionWord.count >= 3 {
                        let lengthDiff = abs(word.count - regionWord.count)
                        if lengthDiff <= 2 {
                            let wordPrefix = String(word.prefix(min(4, word.count)))
                            let regionPrefix = String(regionWord.prefix(min(4, regionWord.count)))
                            if wordPrefix == regionPrefix {
                                foundMatch = true
                                matchType = "fuzzy-prefix"
                                return true
                            }
                        }
                    }
                    return false
                }

                if wordMatches {
                    if 1 > bestMatchScore {
                        bestMatch = region
                        bestMatchScore = 1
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
            print("✅ [Speech Match] FINAL MATCH: \(match.name) with score \(bestMatchScore)")
            #endif
            return match
        } else {
            #if DEBUG
            print("❌ [Speech Match] NO MATCH FOUND for '\(cleanedText)'")
            #endif
            return nil
        }
    }
}
