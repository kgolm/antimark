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
    /// Detects iCloud collaboration links shared by Apple Notes when its Share popover defaults
    /// to "Collaborate" ("Zusammenarbeiten") instead of "Send a Copy" ("Kopie senden").
    public static func isAppleNotesICloudURL(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        let isICloud = (host == "icloud.com" || host.hasSuffix(".icloud.com"))
        guard isICloud else { return false }
        let path = url.path.lowercased()
        return path == "/notes" || path.hasPrefix("/notes/")
    }

    /// Converts incoming shared content into Markdown.
    /// Raw `.plainText` and `.markdown` payloads are returned byte-identically without reformatting.
    public static func normalizeToMarkdown(
        _ content: IncomingShareContent,
        locale: AppLocale = .current
    ) -> String {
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

            let trimmedExcerpt = excerpt?.trimmingCharacters(in: .whitespacesAndNewlines)
            let hasDistinctExcerpt = (trimmedExcerpt?.isEmpty == false)
                && trimmedExcerpt != urlString
                && trimmedExcerpt != trimmedTitle

            // When Apple Notes shares an iCloud note link alongside actual note text, prefer the text cleanly.
            if isAppleNotesICloudURL(url), let trimmedExcerpt, hasDistinctExcerpt {
                return trimmedExcerpt
            }

            let linkLine: String
            if let trimmedTitle, !trimmedTitle.isEmpty, trimmedTitle != urlString {
                let escapedTitle = trimmedTitle
                    .replacingOccurrences(of: "[", with: "\\[")
                    .replacingOccurrences(of: "]", with: "\\]")
                linkLine = "[\(escapedTitle)](\(urlString))"
            } else if isAppleNotesICloudURL(url) {
                let label = locale == .german ? "Apple Notiz (iCloud-Link)" : "Apple Note (iCloud Link)"
                linkLine = "[\(label)](\(urlString))"
            } else {
                linkLine = "<\(urlString)>"
            }

            if let trimmedExcerpt, hasDistinctExcerpt {
                return "\(linkLine)\n\n\(trimmedExcerpt)"
            }

            // Bare Apple Notes iCloud link (Collaborate mode): add a helpful localized hint.
            if isAppleNotesICloudURL(url) {
                let hint: String
                if locale == .german {
                    hint = "> **Hinweis:** Apple Notizen hat nur einen iCloud-Link („Zusammenarbeiten“) übergeben. Für den vollständigen Notizinhalt wähle im Teilen-Dialog von Apple Notizen **„Kopie senden“** oder nutze **„Als Markdown kopieren“** und in AntiMark **`⇧⌥⌘V`**."
                } else {
                    hint = "> **Note:** Apple Notes shared only an iCloud collaboration link. To transfer the full note content, choose **\"Send a Copy\"** in Apple Notes' Share popover or use **\"Copy as Markdown\"** and **`⇧⌥⌘V`** in AntiMark."
                }
                return "\(linkLine)\n\n\(hint)"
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
