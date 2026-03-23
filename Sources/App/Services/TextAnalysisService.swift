import NaturalLanguage
import Vapor

struct TextTag: Content {
    let id: Int
    let text: String
    let tag: String
}

struct TextAnalysisService {
    // Cache dictionary resources to avoid reloading on every request (O(1) access)
    private static let cache: (dictionary: Set<String>, lookup: [Character: [String]]) = {
        let service = TextAnalysisService()
        let dict = service.loadCustomDictionary()
        let lookup = service.buildCustomLookup(from: dict)
        return (dict, lookup)
    }()

    func tagText(text: String) -> [TextTag] {
        let (customDictionary, customLookup) = TextAnalysisService.cache

        var tags: [TextTag] = []
        var idCounter = 1
        var currentIndex = text.startIndex

        while currentIndex < text.endIndex {
            if let (matchedWord, endIndex) = longestCustomMatch(in: text, from: currentIndex, lookup: customLookup) {
                tags.append(TextTag(id: idCounter, text: matchedWord, tag: "OrganizationName"))
                idCounter += 1
                currentIndex = endIndex
                continue
            }

            let segmentStart = currentIndex
            var probeIndex = currentIndex
            while probeIndex < text.endIndex {
                if longestCustomMatch(in: text, from: probeIndex, lookup: customLookup) != nil {
                    break
                }
                probeIndex = text.index(after: probeIndex)
            }

            let segment = String(text[segmentStart..<probeIndex])
            tags.append(contentsOf: analyzeSegment(segment, customDictionary: customDictionary, idCounter: &idCounter))
            currentIndex = probeIndex
        }

        return tags
    }

    private func loadCustomDictionary() -> Set<String> {
        let customDictionaryURL = Bundle.module.url(forResource: "custom_dictionary", withExtension: "txt")
        guard
            let url = customDictionaryURL,
            let dictionaryString = try? String(contentsOf: url)
        else {
            return []
        }

        return Set(dictionaryString.components(separatedBy: .newlines).filter { !$0.isEmpty })
    }

    private func buildCustomLookup(from dictionary: Set<String>) -> [Character: [String]] {
        var lookup: [Character: [String]] = [:]

        for word in dictionary {
            guard let firstChar = word.first else { continue }
            lookup[firstChar, default: []].append(word)
        }

        for (char, words) in lookup {
            lookup[char] = words.sorted { $0.count > $1.count }
        }

        return lookup
    }

    private func longestCustomMatch(
        in text: String,
        from index: String.Index,
        lookup: [Character: [String]]
    ) -> (String, String.Index)? {
        guard index < text.endIndex else { return nil }
        let firstChar = text[index]
        guard let candidates = lookup[firstChar] else { return nil }

        let remaining = text[index...]
        for candidate in candidates where remaining.hasPrefix(candidate) {
            let endIndex = text.index(index, offsetBy: candidate.count)
            return (candidate, endIndex)
        }

        return nil
    }

    private func analyzeSegment(
        _ segment: String,
        customDictionary: Set<String>,
        idCounter: inout Int
    ) -> [TextTag] {
        guard !segment.isEmpty else { return [] }

        let lexicalTagger = NLTagger(tagSchemes: [.lexicalClass])
        lexicalTagger.string = segment

        let nameTagger = NLTagger(tagSchemes: [.nameType])
        nameTagger.string = segment

        let range = segment.startIndex..<segment.endIndex
        if let lang = lexicalTagger.dominantLanguage {
            lexicalTagger.setLanguage(lang, range: range)
            nameTagger.setLanguage(lang, range: range)
        } else {
            lexicalTagger.setLanguage(.simplifiedChinese, range: range)
            nameTagger.setLanguage(.simplifiedChinese, range: range)
        }

        var result: [TextTag] = []

        // Separate taggers avoid Chinese lexical tags degrading into OtherWord.
        lexicalTagger.enumerateTags(in: range, unit: .word, scheme: .lexicalClass, options: [.omitWhitespace, .joinNames]) { tag, tokenRange in
            let word = String(segment[tokenRange])
            var tagValue = "OtherWord"

            let (nameTag, _) = nameTagger.tag(at: tokenRange.lowerBound, unit: .word, scheme: .nameType)
            if let nameTag = nameTag {
                switch nameTag {
                case .personalName: tagValue = "PersonName"
                case .placeName: tagValue = "PlaceName"
                case .organizationName: tagValue = "OrganizationName"
                default: break
                }
            }

            if tagValue == "OtherWord", let lexicalTag = tag {
                switch lexicalTag {
                case .noun: tagValue = "Noun"
                case .verb: tagValue = "Verb"
                case .adjective: tagValue = "Adjective"
                case .adverb: tagValue = "Adverb"
                case .pronoun: tagValue = "Pronoun"
                case .preposition: tagValue = "Preposition"
                case .conjunction: tagValue = "Conjunction"
                case .number: tagValue = "Number"
                case .particle, .determiner: tagValue = "OtherWord"
                case .openQuote, .closeQuote, .openParenthesis, .closeParenthesis, .wordJoiner, .dash, .otherPunctuation, .sentenceTerminator, .paragraphBreak:
                    tagValue = "Punctuation"
                default:
                    tagValue = "OtherWord"
                }
            }

            if customDictionary.contains(word), tagValue == "OtherWord" {
                tagValue = "OrganizationName"
            }

            if tagValue == "OtherWord" && word.allSatisfy({ $0.isPunctuation }) {
                tagValue = "Punctuation"
            }

            result.append(TextTag(id: idCounter, text: word, tag: tagValue))
            idCounter += 1
            return true
        }

        return result
    }
}
