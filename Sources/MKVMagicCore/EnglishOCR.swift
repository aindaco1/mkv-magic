import Foundation

public enum EnglishOCRCorrectionConfidence: String, Codable, CaseIterable, Sendable {
    case high
    case reviewRequired
}

public struct EnglishOCRCorrection: Equatable, Sendable {
    public let before: String
    public let after: String
    public let confidence: EnglishOCRCorrectionConfidence
    public let utf16Location: Int
    public let utf16Length: Int

    public init(
        before: String,
        after: String,
        confidence: EnglishOCRCorrectionConfidence,
        utf16Location: Int,
        utf16Length: Int
    ) {
        self.before = before
        self.after = after
        self.confidence = confidence
        self.utf16Location = utf16Location
        self.utf16Length = utf16Length
    }
}

public struct EnglishOCRTextReview: Equatable, Sendable {
    public let originalText: String
    public let corrections: [EnglishOCRCorrection]

    public init(originalText: String, corrections: [EnglishOCRCorrection]) {
        self.originalText = originalText
        self.corrections = corrections
    }

    public func text(applying confidences: Set<EnglishOCRCorrectionConfidence>) -> String {
        let result = NSMutableString(string: originalText)
        for correction in corrections.reversed() where confidences.contains(correction.confidence) {
            result.replaceCharacters(
                in: NSRange(
                    location: correction.utf16Location,
                    length: correction.utf16Length
                ),
                with: correction.after
            )
        }
        return result as String
    }

    public var automaticallyCorrectedText: String {
        text(applying: [.high])
    }

    public var fullySuggestedText: String {
        text(applying: Set(EnglishOCRCorrectionConfidence.allCases))
    }
}

/// Match only bounded, original spans. Ambiguous letter-only corrections are review-only
/// unless a literal phrase supplies the missing context.
public struct EnglishOCRCorrectionPolicy: Sendable {
    public init() {}

    public func review(_ text: String) -> EnglishOCRTextReview {
        review(text, composeAccents: true, allowBackslashes: true, english: true)
    }

    func review(_ text: String, composeAccents: Bool, allowBackslashes: Bool, english: Bool)
        -> EnglishOCRTextReview
    {
        let fullRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard fullRange.length <= 131_072, !text.contains(where: { "♪♫♬".contains($0) }) else {
            return EnglishOCRTextReview(originalText: text, corrections: [])
        }
        let phrase = english ? Self.phraseCorrection(text, allowBackslashes: allowBackslashes) : nil
        let protected = Self.protectedExpression.matches(in: text, range: fullRange).map(\.range)
        let tokens = Self.tokenExpression.matches(in: text, range: fullRange)
        var corrections = [EnglishOCRCorrection]()
        var protectedIndex = 0
        for tokenMatch in tokens {
            let range = tokenMatch.range
            while protected.indices.contains(protectedIndex),
                NSMaxRange(protected[protectedIndex]) <= range.location
            {
                protectedIndex += 1
            }
            if protected.indices.contains(protectedIndex),
                NSIntersectionRange(protected[protectedIndex], range).length > 0
            {
                continue
            }
            guard let swiftRange = Range(range, in: text) else { continue }
            let original = String(text[swiftRange])
            let candidate: (after: String, confidence: EnglishOCRCorrectionConfidence)?
            if let phrase, phrase.range == range {
                candidate = (phrase.after, .high)
            } else if composeAccents, let composed = Self.composedLatin(original) {
                candidate = (composed, .high)
            } else {
                candidate = english ? Self.correction(for: original) : nil
            }
            guard let candidate, !candidate.after.utf8.elementsEqual(original.utf8) else {
                continue
            }
            corrections.append(
                EnglishOCRCorrection(
                    before: original,
                    after: candidate.after,
                    confidence: candidate.confidence,
                    utf16Location: range.location,
                    utf16Length: range.length
                )
            )
        }
        return EnglishOCRTextReview(originalText: text, corrections: corrections)
    }

    private static let literal = try! NSRegularExpression(
        pattern:
            #"(?i)[♪♫♬]|\b(?:code|pin|password|serial|plate|model|username|type|spell|read|filename|license|call sign|unit|room|gate|flight|route|version|access key)\b"#
    )

    static func isLiteral(_ text: String) -> Bool {
        literal.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    // The prefix consumes only line-start styling and speaker dashes. An inline style
    // boundary must never turn a fragment in the middle of a sentence into a new line.
    private static let opening = try! NSRegularExpression(
        pattern:
            #"^ *(?:[-–—] +)?(?:<(?:i|b|u)>|\{\\(?:an[1-9]|[ibu]1)\})?(AII|A\|\||A\\\\|WeII|CouId|WouId|(?:I|We)['’]II|(?:We|we) are a\|\|)"#
    )

    private static func phraseCorrection(_ text: String, allowBackslashes: Bool) -> (
        range: NSRange, after: String
    )? {
        guard
            let match = opening.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
            let range = Range(match.range(at: 1), in: text)
        else { return nil }
        let word = String(text[range])
        let tail = text[range.upperBound...]
        func follows(_ phrases: [String]) -> Bool {
            phrases.contains { phrase in
                guard tail.hasPrefix(phrase) else { return false }
                let next = tail.dropFirst(phrase.count)
                return next.isEmpty || next.hasPrefix("</")
                    || next.first.map { " ,.!?…".contains($0) } == true
            }
        }
        let replacement: String
        switch word {
        case "AII", "A||", #"A\\"#:
            if word.contains("\\")
                && (!allowBackslashes || text.contains("<") || text.contains("{"))
            {
                return nil
            }
            let continuations = [
                " of us", " of you", " of them", " right, I will", " right, we can",
            ]
            if follows(continuations) {
                replacement = "All"
            } else if follows(continuations.map { $0.uppercased() }) {
                replacement = "ALL"
            } else {
                return nil
            }
        case "We are a||", "we are a||":
            guard follows([" here"]) else { return nil }
            return (NSRange(location: NSMaxRange(match.range(at: 1)) - 3, length: 3), "all")
        case "CouId", "WouId":
            guard follows([" you help", " you like", " you please", " you mind"]) else {
                return nil
            }
            replacement = word == "CouId" ? "Could" : "Would"
        case "WeII":
            guard follows([", I think"]) else { return nil }
            replacement = "Well"
        default:
            guard
                follows([
                    " be", " see", " go", " get", " do", " take", " have", " come", " try", " help",
                ])
            else { return nil }
            replacement = String(word.dropLast(2)) + "ll"
        }
        return (match.range(at: 1), replacement)
    }

    private static func composedLatin(_ text: String) -> String? {
        guard !text.utf8.allSatisfy({ $0 < 128 }),
            text.unicodeScalars.contains(where: { (0x300...0x36F).contains($0.value) }),
            text.wholeMatch(of: /(?:\p{Latin}[\u{0300}-\u{036F}]*|['’])+/) != nil
        else { return nil }
        let result = text.precomposedStringWithCanonicalMapping
        guard
            result.decomposedStringWithCanonicalMapping.utf8.elementsEqual(
                text.decomposedStringWithCanonicalMapping.utf8)
        else { return nil }
        return result
    }

    private static func correction(
        for original: String
    ) -> (after: String, confidence: EnglishOCRCorrectionConfidence)? {
        guard original.utf16.count <= 40 else { return nil }
        let canonical = original.replacingOccurrences(of: "’", with: "'").lowercased()
        if let replacement = highConfidenceContractions[canonical] {
            let cased = contractionCase(replacement, like: original)
            return (preservingApostrophe(cased, from: original), .high)
        }
        if let replacement = reviewPairs[canonical] {
            return (preservingCase(replacement, from: original), .reviewRequired)
        }
        guard canonical.contains(where: { $0.isNumber || $0 == "|" }),
            canonical.filter(\.isLetter).count >= 2,
            canonical.first?.isLetter == true, canonical.last?.isLetter == true,
            !canonical.contains("||")
        else { return nil }
        let matches = glyphCandidates(for: canonical).filter(commonWords.contains)
        guard matches.count == 1, let replacement = matches.first else { return nil }
        return (preservingCase(replacement, from: original), .high)
    }

    private static func glyphCandidates(for value: String) -> Set<String> {
        var candidates: Set<String> = [""]
        for character in value {
            let replacements = glyphAlternatives[character] ?? [String(character)]
            var next = Set<String>()
            for prefix in candidates {
                for replacement in replacements {
                    guard next.count < 64 else { return [] }
                    next.insert(prefix + replacement)
                }
            }
            candidates = next
            if candidates.isEmpty { break }
        }
        candidates.remove(value)
        return candidates
    }

    private static func preservingCase(_ replacement: String, from original: String) -> String {
        let letters = original.filter(\.isLetter)
        guard !letters.isEmpty else { return replacement }
        if letters == letters.uppercased() {
            return replacement.uppercased()
        }
        if original.first?.isUppercase == true {
            return replacement.prefix(1).uppercased() + replacement.dropFirst()
        }
        return replacement
    }

    private static func contractionCase(_ replacement: String, like original: String) -> String {
        let letters = original.filter(\.isLetter)
        return letters == letters.uppercased() ? replacement.uppercased() : replacement
    }

    private static func preservingApostrophe(_ replacement: String, from original: String) -> String
    {
        original.contains("’")
            ? replacement.replacingOccurrences(of: "'", with: "’") : replacement
    }

    private static let highConfidenceContractions: [String: String] = [
        "l'd": "I'd", "l'll": "I'll", "l'm": "I'm", "l've": "I've",
        "1'd": "I'd", "1'll": "I'll", "1'm": "I'm", "1've": "I've",
        "|'d": "I'd", "|'ll": "I'll", "|'m": "I'm", "|'ve": "I've",
    ]

    private static let reviewPairs: [String: String] = [
        "bave": "have",
        "bim": "him",
        "modem": "modern",
        "otber": "other",
        "tbat": "that",
        "tbe": "the",
        "tbeir": "their",
        "tben": "then",
        "tbere": "there",
        "tbey": "they",
        "tbis": "this",
        "wben": "when",
        "wbere": "where",
        "wbat": "what",
        "wbich": "which",
        "witb": "with",
    ]

    private static let glyphAlternatives: [Character: [String]] = [
        "0": ["o"],
        "1": ["i", "l"],
        "2": ["z"],
        "3": ["e"],
        "4": ["a"],
        "5": ["s"],
        "6": ["g"],
        "7": ["t"],
        "8": ["b"],
        "9": ["g"],
        "|": ["i", "l"],
    ]

    private static let commonWords: Set<String> = Set(
        """
        about after again against all also always am an and another any anyone anything are
        around as ask at away back be because been before being believe best better between big
        both boy bring brother but by call came can cannot care come could day did do does doing
        done down each enough even ever every everyone everything family far father feel few find
        first for found friend from get girl give go going gone good got great had happen has have
        he hear hello help her here him his home hope how i if in into is it its just keep kind know
        last later leave left let life like little live long look lost love made make man many may
        me mean might mind more morning mother move much must my name need never new next night no
        not nothing now of off oh old on once one only or other our out over own people place please
        put really right said same saw say see she should show sister so some someone something
        sorry still stop sure take talk tell than thank that the their them then there these they
        thing think this those thought through time to today together too try two understand up us
        very wait want was way we well went were what when where which while who why will with
        without woman work world would yes you young your
        """
        .split(whereSeparator: \.isWhitespace)
        .map(String.init)
    )

    private static let protectedExpression = try! NSRegularExpression(
        pattern: [
            literal.pattern + #"[^.,!?\n]*"#,
            #"\{[^}]*\}|<[^>]*>|\[[^\]]*\]|&(?:#\w+|\w+);"#,
            #""[^"]*"|“[^”]*”|‘[^’]*’|(?<!\w)'[^']*'(?!\w)"#,
            #"(?i:\b(?:https?://|www\.)\S+|\b[\p{L}\p{N}._%+-]+@[\p{L}\p{N}.-]+\.[\p{L}]{2,}\b)"#,
            #"(?:^|\s)(?:[A-Za-z]:[\\/]|[\\/@#$£€])\S+"#,
            #"(?<![\p{L}\p{M}\p{N}|_])[\p{L}\p{M}\p{N}|_]+(?:(?:[./-][\p{L}\p{M}\p{N}|_]+)+|:)"#,
        ].joined(separator: "|")
    )
    private static let tokenExpression = try! NSRegularExpression(
        pattern:
            #"(?<![\p{L}\p{M}\p{N}_])(?:A\\\\|[\p{L}\p{N}\p{M}|]+(?:['’][\p{L}\p{N}\p{M}|]+)*)(?![\p{L}\p{M}\p{N}_])"#
    )
}

public enum EnglishSubtitleFilenamePolicy {
    public static func shouldApplyOCRRules(to sourceURL: URL) -> Bool {
        let stem = sourceURL.deletingPathExtension().lastPathComponent.lowercased()
        var tokens = stem.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        while let last = tokens.last, roleSuffixes.contains(last) {
            tokens.removeLast()
        }
        guard let last = tokens.last else { return true }
        if englishSuffixes.contains(last) { return true }
        if nonEnglishSuffixes.contains(last) { return false }
        if tokens.count >= 2,
            nonEnglishCodes.contains(tokens[tokens.count - 2]),
            isRegionOrNumericSuffix(last)
        {
            return false
        }
        return true
    }

    private static func isRegionOrNumericSuffix(_ value: String) -> Bool {
        (value.count == 2 && value.allSatisfy(\.isLetter))
            || (value.count == 3 && value.allSatisfy(\.isNumber))
            || (value.count == 4 && value.allSatisfy(\.isLetter))
    }

    private static let englishSuffixes: Set<String> = ["en", "eng", "english"]
    private static let roleSuffixes: Set<String> = [
        "cc", "commentary", "default", "forced", "sdh", "signs", "songs",
    ]
    private static let nonEnglishCodes: Set<String> = [
        "ar", "ara", "cs", "ces", "da", "dan", "de", "deu", "el", "ell", "es", "spa",
        "fi", "fin", "fr", "fra", "he", "heb", "hi", "hin", "hu", "hun", "id", "ind",
        "it", "ita", "ja", "jpn", "ko", "kor", "nl", "nld", "no", "nor", "pl", "pol",
        "pt", "por", "ro", "ron", "ru", "rus", "sv", "swe", "th", "tha", "tr", "tur",
        "uk", "ukr", "vi", "vie", "zh", "zho",
    ]
    private static let nonEnglishSuffixes = nonEnglishCodes.union([
        "arabic", "chinese", "czech", "danish", "dutch", "finnish", "french", "german",
        "greek", "hebrew", "hindi", "hungarian", "indonesian", "italian", "japanese",
        "korean", "norwegian", "polish", "portuguese", "romanian", "russian", "spanish",
        "swedish", "thai", "turkish", "ukrainian", "vietnamese",
    ])
}
