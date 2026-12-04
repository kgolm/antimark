import Foundation

/// Configuration for searching or replacing text inside a Markdown document.
public struct MarkdownSearchQuery: Sendable, Equatable {
    public var pattern: String
    public var isRegex: Bool
    public var isCaseSensitive: Bool

    public init(
        pattern: String,
        isRegex: Bool = false,
        isCaseSensitive: Bool = false
    ) {
        self.pattern = pattern
        self.isRegex = isRegex
        self.isCaseSensitive = isCaseSensitive
    }
}

/// Result of evaluating a `MarkdownSearchQuery` against document source text.
public struct MarkdownSearchEvaluation: Sendable, Equatable {
    public let matches: [NSRange]
    public let regexError: String?

    public var isValid: Bool { regexError == nil }

    public init(matches: [NSRange], regexError: String? = nil) {
        self.matches = matches
        self.regexError = regexError
    }
}

/// Outcome of a single Replace or Replace All operation.
public struct MarkdownReplaceResult: Sendable, Equatable {
    public let text: String
    public let replacementCount: Int
    public let selection: NSRange
    public let regexError: String?

    public init(
        text: String,
        replacementCount: Int,
        selection: NSRange,
        regexError: String? = nil
    ) {
        self.text = text
        self.replacementCount = replacementCount
        self.selection = selection
        self.regexError = regexError
    }
}

/// Deterministic UTF-16 `NSRange` search and replace engine supporting plain text,
/// `NSRegularExpression` (including `$1` capture groups), case sensitivity, and wrap-around navigation.
public enum MarkdownSearchEngine {
    public static func findAll(in text: String, query: MarkdownSearchQuery) -> MarkdownSearchEvaluation {
        guard !query.pattern.isEmpty else {
            return MarkdownSearchEvaluation(matches: [], regexError: nil)
        }

        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)

        if query.isRegex {
            let regex: NSRegularExpression
            do {
                var options: NSRegularExpression.Options = [.anchorsMatchLines]
                if !query.isCaseSensitive {
                    options.insert(.caseInsensitive)
                }
                regex = try NSRegularExpression(pattern: query.pattern, options: options)
            } catch {
                return MarkdownSearchEvaluation(
                    matches: [],
                    regexError: error.localizedDescription
                )
            }

            let rawMatches = regex.matches(in: text, options: [], range: fullRange)
            // Keep non-empty matches for highlight/selection navigation; still allow anchored replacements in replaceAll
            let ranges = rawMatches
                .map(\.range)
                .filter { $0.location != NSNotFound && $0.length > 0 && $0.location + $0.length <= nsText.length }
            return MarkdownSearchEvaluation(matches: ranges, regexError: nil)
        } else {
            var compareOptions: NSString.CompareOptions = []
            if !query.isCaseSensitive {
                compareOptions.insert(.caseInsensitive)
            }

            var ranges: [NSRange] = []
            var searchStart = 0
            while searchStart < nsText.length {
                let remaining = NSRange(location: searchStart, length: nsText.length - searchStart)
                let found = nsText.range(of: query.pattern, options: compareOptions, range: remaining)
                guard found.location != NSNotFound, found.length > 0 else { break }
                ranges.append(found)
                searchStart = found.location + found.length
            }
            return MarkdownSearchEvaluation(matches: ranges, regexError: nil)
        }
    }

    /// Returns the index of the next match after `currentSelection` (wrapping around to `0`).
    public static func nextMatchIndex(
        matches: [NSRange],
        after currentSelection: NSRange
    ) -> Int? {
        guard !matches.isEmpty else { return nil }
        let threshold: Int
        if let exactIdx = matches.firstIndex(of: currentSelection) {
            return (exactIdx + 1) % matches.count
        } else {
            threshold = currentSelection.location
        }
        if let nextIdx = matches.firstIndex(where: { $0.location >= threshold && $0 != currentSelection }) {
            return nextIdx
        }
        return 0
    }

    /// Returns the index of the previous match before `currentSelection` (wrapping around to `matches.count - 1`).
    public static func previousMatchIndex(
        matches: [NSRange],
        before currentSelection: NSRange
    ) -> Int? {
        guard !matches.isEmpty else { return nil }
        if let exactIdx = matches.firstIndex(of: currentSelection) {
            return (exactIdx - 1 + matches.count) % matches.count
        }
        if let prevIdx = matches.lastIndex(where: { $0.location < currentSelection.location }) {
            return prevIdx
        }
        return matches.count - 1
    }

    /// Replaces the currently active match (or next match at/after `selection`) and selects the replacement/next match.
    public static func replaceSingle(
        in text: String,
        selection: NSRange,
        query: MarkdownSearchQuery,
        replacement: String
    ) -> MarkdownReplaceResult {
        let evaluation = findAll(in: text, query: query)
        if let regexError = evaluation.regexError {
            return MarkdownReplaceResult(
                text: text,
                replacementCount: 0,
                selection: clamp(selection, maxLength: (text as NSString).length),
                regexError: regexError
            )
        }
        guard !evaluation.matches.isEmpty else {
            return MarkdownReplaceResult(
                text: text,
                replacementCount: 0,
                selection: clamp(selection, maxLength: (text as NSString).length)
            )
        }

        let targetIdx: Int
        if let exact = evaluation.matches.firstIndex(of: selection) {
            targetIdx = exact
        } else if let next = evaluation.matches.firstIndex(where: { $0.location >= selection.location }) {
            targetIdx = next
        } else {
            targetIdx = 0
        }

        let targetRange = evaluation.matches[targetIdx]
        let nsText = text as NSString

        let concreteReplacement: String
        if query.isRegex {
            var options: NSRegularExpression.Options = [.anchorsMatchLines]
            if !query.isCaseSensitive {
                options.insert(.caseInsensitive)
            }
            guard let regex = try? NSRegularExpression(pattern: query.pattern, options: options),
                  let match = regex.firstMatch(in: text, options: [], range: targetRange) else {
                return MarkdownReplaceResult(text: text, replacementCount: 0, selection: targetRange)
            }
            concreteReplacement = regex.replacementString(
                for: match,
                in: text,
                offset: 0,
                template: replacement
            )
        } else {
            concreteReplacement = replacement
        }

        let updated = nsText.replacingCharacters(in: targetRange, with: concreteReplacement)
        let afterReplaceOffset = targetRange.location + (concreteReplacement as NSString).length

        // Advance selection to the next remaining match if one exists, otherwise keep caret after replacement
        let nextEval = findAll(in: updated, query: query)
        let nextSelection: NSRange
        if let upcoming = nextEval.matches.first(where: { $0.location >= afterReplaceOffset }) ?? nextEval.matches.first {
            nextSelection = upcoming
        } else {
            nextSelection = NSRange(location: min(afterReplaceOffset, (updated as NSString).length), length: 0)
        }

        return MarkdownReplaceResult(
            text: updated,
            replacementCount: 1,
            selection: nextSelection
        )
    }

    /// Replaces all matches in `text` atomically in a single pass.
    public static func replaceAll(
        in text: String,
        selection: NSRange = NSRange(location: 0, length: 0),
        query: MarkdownSearchQuery,
        replacement: String
    ) -> MarkdownReplaceResult {
        guard !query.pattern.isEmpty else {
            return MarkdownReplaceResult(
                text: text,
                replacementCount: 0,
                selection: clamp(selection, maxLength: (text as NSString).length)
            )
        }

        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)

        if query.isRegex {
            let regex: NSRegularExpression
            do {
                var options: NSRegularExpression.Options = [.anchorsMatchLines]
                if !query.isCaseSensitive {
                    options.insert(.caseInsensitive)
                }
                regex = try NSRegularExpression(pattern: query.pattern, options: options)
            } catch {
                return MarkdownReplaceResult(
                    text: text,
                    replacementCount: 0,
                    selection: clamp(selection, maxLength: nsText.length),
                    regexError: error.localizedDescription
                )
            }

            let rawMatches = regex.matches(in: text, options: [], range: fullRange)
            guard !rawMatches.isEmpty else {
                return MarkdownReplaceResult(
                    text: text,
                    replacementCount: 0,
                    selection: clamp(selection, maxLength: nsText.length)
                )
            }

            let mutable = NSMutableString(string: text)
            let count = regex.replaceMatches(
                in: mutable,
                options: [],
                range: fullRange,
                withTemplate: replacement
            )
            let updated = mutable as String
            let safeSel = clamp(NSRange(location: selection.location, length: 0), maxLength: (updated as NSString).length)
            return MarkdownReplaceResult(
                text: updated,
                replacementCount: count,
                selection: safeSel
            )
        } else {
            let eval = findAll(in: text, query: query)
            guard !eval.matches.isEmpty else {
                return MarkdownReplaceResult(
                    text: text,
                    replacementCount: 0,
                    selection: clamp(selection, maxLength: nsText.length)
                )
            }

            let mutable = NSMutableString(string: text)
            for range in eval.matches.reversed() {
                mutable.replaceCharacters(in: range, with: replacement)
            }
            let updated = mutable as String
            let safeSel = clamp(NSRange(location: selection.location, length: 0), maxLength: (updated as NSString).length)
            return MarkdownReplaceResult(
                text: updated,
                replacementCount: eval.matches.count,
                selection: safeSel
            )
        }
    }

    private static func clamp(_ range: NSRange, maxLength: Int) -> NSRange {
        let loc = min(max(range.location, 0), maxLength)
        let len = min(max(range.length, 0), maxLength - loc)
        return NSRange(location: loc, length: len)
    }
}
