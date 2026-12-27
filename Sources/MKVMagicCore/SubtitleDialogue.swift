import Foundation

/// All consumers make the same decision on the original, unedited cue.
public enum SubtitleDialogue {
    public enum Format: Sendable { case subRip, advanced, webVTT }

    // Historical YIFY/YTS credit hosts. No wildcard suffixes, redirects or network lookups.
    private static let creditHosts: Set<String> = [
        "yify-torrents.com", "yts.re", "yts.to", "yts.ag", "yts.am",
        "yts.lt", "yts.mx", "yts.bz", "yts.gg", "yts.pw",
    ]

    public static func isAdvertisement(_ lines: [String], format: Format) -> Bool {
        guard (1...2).contains(lines.count),
            lines.allSatisfy({ $0.utf8.count <= 256 && $0.utf8.allSatisfy { $0 < 128 } })
        else { return false }
        var text = lines.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        // Only complete, paired style wrappers. Arbitrary brace content can be dialogue.
        if format == .advanced {
            if text.hasPrefix(#"{\i1}"#), text.hasSuffix(#"{\i0}"#) {
                text = String(text.dropFirst(5).dropLast(5))
            }
            for separator in [#"\N"#, #"\n"#, #"\h"#] {
                text = text.replacingOccurrences(of: separator, with: " ")
            }
        } else if text.hasPrefix("<i>"), text.hasSuffix("</i>") {
            text = String(text.dropFirst(3).dropLast(4))
        }
        let normalized = text.lowercased().split(whereSeparator: { $0 == " " || $0 == "\t" })
            .joined(separator: " ")
        guard
            let credit = normalized.wholeMatch(
                of:
                    /(?:downloaded from|official yify movies site)(?: ?: ?| )(?:https?:\/\/)?(?:www\.)?([a-z-]+\.[a-z]+)\/?[.!]?/
            )
        else { return false }
        return creditHosts.contains(String(credit.1))
    }

    private static let unsafeOverride = try! NSRegularExpression(
        pattern: #"(?i)\\(?:k|p[0-9]|t\()"#)
    private static let opaqueMarkup = try! NSRegularExpression(
        pattern: #"(?i)<(?:lang|ruby|rt|script|code|pre)\b|[♪♫♬]"#
    )

    /// Split data from styling before tokenization. An unknown backslash is opaque.
    private static func advancedParts(_ text: String) -> [String]? {
        let full = NSRange(text.startIndex..., in: text)
        guard unsafeOverride.firstMatch(in: text, range: full) == nil else { return nil }
        var parts = [String]()
        var index = text.startIndex
        var start = index
        while index < text.endIndex {
            let char = text[index]
            let next = text.index(after: index)
            if char == "{" {
                guard let end = text[next...].firstIndex(of: "}"), !text[next..<end].contains("{")
                else { return nil }
                index = text.index(after: end)
            } else if char == "\\" {
                guard next < text.endIndex, "Nnh".contains(text[next]) else { return nil }
                parts.append(String(text[start..<index]))
                index = text.index(after: next)
                parts.append(String(text[text.index(index, offsetBy: -2)..<index]))
                start = index
            } else if char == "}" {
                return nil
            } else {
                index = next
            }
        }
        parts.append(String(text[start...]))
        return parts
    }

    static func clean(_ lines: [String], format: Format, english: Bool) -> (
        lines: [String], reasons: Set<SubtitleCleanupReason>
    ) {
        let unchanged: ([String], Set<SubtitleCleanupReason>) = (lines, [])
        let joined = lines.joined(separator: "\n")
        guard joined.utf8.count <= 131_072,
            opaqueMarkup.firstMatch(in: joined, range: NSRange(joined.startIndex..., in: joined))
                == nil
        else { return unchanged }
        let parts: [String]
        if format == .advanced {
            guard let split = advancedParts(joined) else { return unchanged }
            parts = split
        } else {
            guard lines.allSatisfy({ safeMarkup($0, format: format) }) else { return unchanged }
            parts = lines
        }

        var edits = Set<SubtitleCleanupReason>()
        var result = parts
        var suggested = parts
        let policy = EnglishOCRCorrectionPolicy()
        var previousLiteral = false
        for (index, part) in parts.enumerated() {
            if format == .advanced && !index.isMultiple(of: 2) { continue }
            let literal = EnglishOCRCorrectionPolicy.isLiteral(part)
            defer { previousLiteral = literal }
            guard !previousLiteral else { continue }
            // A hard space is not a new sentence or a new turn.
            if format == .advanced, index > 0, parts[index - 1] == #"\h"# { continue }
            var text = part
            if !literal && !part.contains("\t") && !part.contains("\u{00a0}")
                && !part.hasPrefix("   ")
            {
                if format != .advanced || index == 0 {
                    text = String(text.drop(while: { $0 == " " }))
                }
                if format != .advanced || index == parts.count - 1 {
                    while text.last == " " { text.removeLast() }
                }
                if text.isEmpty { continue }
                if text != part { edits.insert(.accidentalWhitespace) }
            }
            let review = policy.review(
                text, composeAccents: format != .webVTT, allowBackslashes: format != .advanced,
                english: english)
            result[index] = review.automaticallyCorrectedText
            suggested[index] = review.fullySuggestedText
            if result[index] != text {
                edits.insert(.ocrHighConfidence)
            } else if !result[index].utf8.elementsEqual(text.utf8) {
                edits.insert(.canonicalComposition)
            }
        }
        if edits.isEmpty && suggested != parts {
            result = suggested
            edits.insert(.spellingSuggestion)
        }
        return (format == .advanced ? [result.joined()] : result, edits)
    }

    // Compare exact UTF-8, including canonically equivalent spellings, and keep
    // physical lines and control boundaries intact even for approved edits.
    static func matches(_ actual: String, expected: String, original: String) -> Bool {
        guard actual.utf8.elementsEqual(expected.utf8) else { return false }
        if original.utf8.elementsEqual(actual.utf8) { return true }
        guard !actual.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        func controls(_ value: String) -> [String] {
            protectedControls.matches(in: value, range: NSRange(value.startIndex..., in: value))
                .compactMap { Range($0.range, in: value).map { String(value[$0]) } }
        }
        return controls(actual) == controls(original)
    }

    private static let protectedControls = try! NSRegularExpression(
        pattern: #"\{[^}]*\}|<[^>]*>|\\[Nnh]|[\r\n]|^ *[-–—]"#)

    // Unknown or unbalanced formatting is safer left alone. A WebVTT voice span
    // may implicitly end at the cue boundary.
    private static func safeMarkup(_ text: String, format: Format) -> Bool {
        if format == .webVTT && text.trimmingCharacters(in: .whitespaces).hasPrefix("{") {
            return false
        }
        guard text.contains("<") else { return true }
        var stack = [String]()
        var rest = text[...]
        while let open = rest.firstIndex(of: "<") {
            guard let close = rest[open...].firstIndex(of: ">") else { return false }
            let tag = rest[rest.index(after: open)..<close].lowercased()
            rest = rest[rest.index(after: close)...]
            if tag.hasPrefix("/") {
                if stack.popLast() != String(tag.dropFirst()) { return false }
            } else if format == .webVTT && tag.first?.isNumber == true {
                continue
            } else {
                guard let name = tag.split(whereSeparator: { $0 == " " || $0 == "." }).first,
                    ["i", "b", "u", "v", "c", "font"].contains(String(name)), !tag.contains("<")
                else { return false }
                stack.append(String(name))
            }
        }
        return stack.isEmpty || (format == .webVTT && stack == ["v"])
    }
}
