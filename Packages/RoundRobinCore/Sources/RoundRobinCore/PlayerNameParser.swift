import Foundation

/// Result of validating a single typed name against the current roster.
public enum PlayerNameValidation: Equatable, Sendable {
    case valid(String)
    case blank
    case tooLong(max: Int)
    case duplicate(existingName: String)
}

/// Result of parsing a pasted list of names.
public struct BulkParseResult: Equatable, Sendable {
    public var validNames: [String]
    public var skippedDuplicates: [String]
    public var ignoredBlanks: Int

    public init(validNames: [String], skippedDuplicates: [String], ignoredBlanks: Int) {
        self.validNames = validNames
        self.skippedDuplicates = skippedDuplicates
        self.ignoredBlanks = ignoredBlanks
    }
}

/// Normalizes, validates, and bulk-parses player names.
public enum PlayerNameParser {
    public static let maxNameLength = 30

    /// Trims whitespace and collapses repeated internal spaces.
    public static func normalize(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return trimmed
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    /// Case-insensitive, diacritic-insensitive uniqueness key.
    public static func uniquenessKey(_ name: String) -> String {
        normalize(name).folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
    }

    public static func isDuplicate(_ name: String, among existing: [String]) -> Bool {
        let key = uniquenessKey(name)
        guard !key.isEmpty else { return false }
        return existing.contains { uniquenessKey($0) == key }
    }

    public static func matchingExistingName(_ name: String, among existing: [String]) -> String? {
        let key = uniquenessKey(name)
        guard !key.isEmpty else { return nil }
        return existing.first { uniquenessKey($0) == key }
    }

    /// Validates a single-add or inline-edit candidate.
    /// - Parameter excluding: optional current name to ignore (inline edit of the same player).
    public static func validateSingleAdd(
        _ raw: String,
        existing: [String],
        excluding: String? = nil
    ) -> PlayerNameValidation {
        let normalized = normalize(raw)
        if normalized.isEmpty { return .blank }
        if normalized.count > maxNameLength { return .tooLong(max: maxNameLength) }

        let others: [String]
        if let excluding {
            let excludeKey = uniquenessKey(excluding)
            others = existing.filter { uniquenessKey($0) != excludeKey }
        } else {
            others = existing
        }

        if let match = matchingExistingName(normalized, among: others) {
            return .duplicate(existingName: match)
        }
        return .valid(normalized)
    }

    /// Parses a pasted roster. Splits on newlines, commas, semicolons, and tabs.
    public static func parseBulk(_ text: String, existing: [String] = []) -> BulkParseResult {
        let separators = CharacterSet(charactersIn: "\n\r,;\t")
        let tokens = text.components(separatedBy: separators)

        var validNames: [String] = []
        var skippedDuplicates: [String] = []
        var ignoredBlanks = 0
        var seenKeys = Set(existing.map { uniquenessKey($0) }.filter { !$0.isEmpty })

        for token in tokens {
            let cleaned = cleanBulkToken(token)
            if cleaned.isEmpty {
                ignoredBlanks += 1
                continue
            }

            let normalized = normalize(cleaned)
            if normalized.isEmpty {
                ignoredBlanks += 1
                continue
            }
            if normalized.count > maxNameLength {
                continue
            }

            let key = uniquenessKey(normalized)
            if seenKeys.contains(key) {
                skippedDuplicates.append(normalized)
                continue
            }

            seenKeys.insert(key)
            validNames.append(normalized)
        }

        return BulkParseResult(
            validNames: validNames,
            skippedDuplicates: skippedDuplicates,
            ignoredBlanks: ignoredBlanks
        )
    }

    /// Trims, strips list markers and surrounding quotes, then collapses spaces.
    public static func cleanBulkToken(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        value = stripLeadingListMarker(value)
        value = stripSurroundingQuotes(value)
        value = stripLeadingListMarker(value)
        return normalize(value)
    }

    private static func stripLeadingListMarker(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return value }

        if let range = value.range(of: #"^\d+[.)]\s*"#, options: .regularExpression) {
            value.removeSubrange(range)
            return value.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let bullets: [Character] = ["-", "•", "–", "—", "*"]
        if let first = value.first, bullets.contains(first) {
            value.removeFirst()
            return value.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return value
    }

    private static func stripSurroundingQuotes(_ raw: String) -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.count >= 2, let first = value.first, let last = value.last else {
            return value
        }

        let pairs: [(Character, Character)] = [
            ("\"", "\""),
            ("'", "'"),
            ("“", "”"),
            ("‘", "’"),
            ("«", "»"),
        ]
        if pairs.contains(where: { $0.0 == first && $0.1 == last }) {
            return String(value.dropFirst().dropLast())
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return value
    }
}
