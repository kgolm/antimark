import Foundation

/// OS-independent incoming content received via macOS Share Sheet or other external handoffs.
public enum IncomingShareContent: Sendable, Equatable {
    case plainText(String)
    case markdown(String)
    case html(String)
    case webURL(url: URL, title: String?, excerpt: String?)
}

/// Normalizes incoming shared content (Plain Text, Markdown, HTML, Web URLs) into Markdown
/// while preserving raw Markdown bytes losslessly and providing safe fallback filenames.
public enum SharePayloadNormalizer {
    /// Converts incoming shared content into Markdown.
    /// Raw `.plainText` and `.markdown` payloads are returned byte-identically without reformatting.
    public static func normalizeToMarkdown(_ content: IncomingShareContent) -> String {
        switch content {
        case .plainText(let text), .markdown(let text):
            return text

        case .html(let html):
            return HTMLToMarkdownConverter.convert(html)

        case .webURL(let url, let title, let excerpt):
            let urlString = url.absoluteString
            let trimmedTitle = title?
                .replacingOccurrences(of: "\r\n", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            let linkLine: String
            if let trimmedTitle, !trimmedTitle.isEmpty, trimmedTitle != urlString {
                let escapedTitle = trimmedTitle
                    .replacingOccurrences(of: "[", with: "\\[")
                    .replacingOccurrences(of: "]", with: "\\]")
                linkLine = "[\(escapedTitle)](\(urlString))"
            } else {
                linkLine = "<\(urlString)>"
            }

            if let excerpt {
                let trimmedExcerpt = excerpt.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedExcerpt.isEmpty, trimmedExcerpt != urlString, trimmedExcerpt != trimmedTitle {
                    return "\(linkLine)\n\n\(trimmedExcerpt)"
                }
            }
            return linkLine
        }
    }

    /// Derives a safe filename stem (without extension) from a Markdown document's first ATX heading
    /// or falls back to `fallback` (default `"Untitled"`).
    public static func suggestedFilenameStem(
        for markdown: String,
        sourceURL: URL? = nil,
        fallback: String = "Untitled"
    ) -> String {
        if let sourceURL {
            let stem = sanitizeFilenameComponent(sourceURL.deletingPathExtension().lastPathComponent)
            if !stem.isEmpty {
                return stem
            }
        }

        let frontmatter = YAMLFrontmatterParser.analyze(markdown)
        let lines = frontmatter.strippedMarkdownBody.components(separatedBy: .newlines)
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            if trimmed.hasPrefix("#") {
                let withoutHashes = trimmed.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
                let sanitized = sanitizeFilenameComponent(withoutHashes)
                if !sanitized.isEmpty {
                    return sanitized
                }
            }
            break
        }

        let sanitizedFallback = sanitizeFilenameComponent(fallback)
        return sanitizedFallback.isEmpty ? "Untitled" : sanitizedFallback
    }

    /// Strips path separators, control characters, and leading dots so filenames stay valid on macOS APFS/HFS+.
    public static func sanitizeFilenameComponent(_ raw: String, maxLength: Int = 80) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\\0\n\r\t")
        let replaced = raw
            .components(separatedBy: forbidden)
            .joined(separator: " ")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        if replaced.count <= maxLength {
            return replaced
        }
        return String(replaced.prefix(maxLength)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
