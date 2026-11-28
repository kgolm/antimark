import Foundation

/// Resolves relative Markdown links and Apple Notes `Attachments/` references against a document's base folder,
/// handling percent-encoding and macOS APFS/HFS+ Unicode NFC/NFD filename normalization cleanly.
public struct AssetResolver: Sendable {
    public let baseDirectoryURL: URL

    public init(documentURL: URL) {
        self.baseDirectoryURL = documentURL.deletingLastPathComponent().standardizedFileURL
    }

    public init(baseDirectoryURL: URL) {
        self.baseDirectoryURL = baseDirectoryURL.standardizedFileURL
    }

    /// Returns `true` if `destination` is an external URI scheme (http, https, mailto, etc.).
    public static func isExternalDestination(_ destination: String) -> Bool {
        let trimmed = destination.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let colonIdx = trimmed.firstIndex(of: ":") else { return false }
        let scheme = trimmed[..<colonIdx]
        guard !scheme.isEmpty, scheme != "file" else { return false }
        return scheme.allSatisfy { $0.isLetter || $0.isNumber || $0 == "+" || $0 == "-" || $0 == "." }
    }

    /// Resolves a relative Markdown path (e.g., `Attachments/UUID.png` or `Attachments/My%20File.pdf`)
    /// to a local file `URL`, checking raw, percent-decoded, NFC, and NFD path variants.
    public func resolveLocalFileURL(for rawDestination: String) -> URL? {
        let trimmed = rawDestination.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return nil }
        guard !Self.isExternalDestination(trimmed) else { return nil }

        // Handle explicit file:// URLs
        if trimmed.lowercased().hasPrefix("file://"), let fileURL = URL(string: trimmed) {
            return existingVariant(of: fileURL.standardizedFileURL)
        }

        // Strip fragment or query suffix if present
        let stripped = trimmed
            .split(separator: "#", maxSplits: 1).first.map(String.init)?
            .split(separator: "?", maxSplits: 1).first.map(String.init) ?? trimmed

        let decoded = stripped.removingPercentEncoding ?? stripped
        let candidates = uniqueOrdered([
            decoded,
            decoded.precomposedStringWithCanonicalMapping,
            decoded.decomposedStringWithCanonicalMapping,
            stripped
        ])

        for candidate in candidates {
            let url = URL(fileURLWithPath: candidate, relativeTo: baseDirectoryURL).standardizedFileURL
            if FileManager.default.fileExists(atPath: url.path) {
                return url
            }
        }

        // Fallback: resolve component-by-component with canonical Unicode equivalence
        if let canonicalMatch = resolveByCanonicalPathComponents(decoded) {
            return canonicalMatch
        }

        // Return best-effort relative file URL even if the target does not exist yet
        return URL(fileURLWithPath: decoded, relativeTo: baseDirectoryURL).standardizedFileURL
    }

    /// Resolves a Markdown link/image destination into a URL string suitable for offline `WKWebView` HTML.
    public func resolveForWebPreview(_ rawDestination: String) -> String {
        let trimmed = rawDestination.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return trimmed }
        if Self.isExternalDestination(trimmed) {
            return trimmed
        }
        guard let fileURL = resolveLocalFileURL(for: trimmed) else {
            return trimmed
        }
        return fileURL.absoluteString
    }

    private func existingVariant(of url: URL) -> URL {
        let path = url.path
        if FileManager.default.fileExists(atPath: path) {
            return url
        }
        let nfc = path.precomposedStringWithCanonicalMapping
        if FileManager.default.fileExists(atPath: nfc) {
            return URL(fileURLWithPath: nfc)
        }
        let nfd = path.decomposedStringWithCanonicalMapping
        if FileManager.default.fileExists(atPath: nfd) {
            return URL(fileURLWithPath: nfd)
        }
        return url
    }

    private func resolveByCanonicalPathComponents(_ relativePath: String) -> URL? {
        let components = relativePath.split(separator: "/").map(String.init)
        guard !components.isEmpty else { return nil }
        var current = baseDirectoryURL

        for component in components {
            if component == "." { continue }
            if component == ".." {
                current = current.deletingLastPathComponent()
                continue
            }
            let direct = current.appendingPathComponent(component)
            if FileManager.default.fileExists(atPath: direct.path) {
                current = direct
                continue
            }
            let targetNFC = component.precomposedStringWithCanonicalMapping
            guard let entries = try? FileManager.default.contentsOfDirectory(atPath: current.path),
                  let match = entries.first(where: { $0.precomposedStringWithCanonicalMapping == targetNFC }) else {
                return nil
            }
            current = current.appendingPathComponent(match)
        }
        return FileManager.default.fileExists(atPath: current.path) ? current : nil
    }

    private func uniqueOrdered(_ items: [String]) -> [String] {
        var seen: Set<String> = []
        return items.filter { seen.insert($0).inserted }
    }
}
