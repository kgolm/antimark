import Foundation

/// A single document entry inside an AI agent XML context bundle (`<documents><document path="...">...`).
public struct AgentContextDocument: Sendable, Equatable, Identifiable {
    public var id: String { path }
    public let path: String
    public let content: String

    public var characterCount: Int { content.count }
    public var estimatedTokens: Int { AgentContextBundleStats.estimateTokens(characterCount: content.count) }

    public init(path: String, content: String) {
        self.path = path
        self.content = content
    }
}

/// Summary metrics for an AI agent XML context bundle, including rough token estimation (`~4 chars/token`).
public struct AgentContextBundleStats: Sendable, Equatable {
    public let includedFileCount: Int
    public let skippedItems: [String]
    public let totalCharacters: Int
    public let totalBytesUTF8: Int
    public let estimatedTokens: Int

    public var skippedCount: Int { skippedItems.count }

    public init(
        includedFileCount: Int,
        skippedItems: [String],
        totalCharacters: Int,
        totalBytesUTF8: Int,
        estimatedTokens: Int
    ) {
        self.includedFileCount = includedFileCount
        self.skippedItems = skippedItems
        self.totalCharacters = totalCharacters
        self.totalBytesUTF8 = totalBytesUTF8
        self.estimatedTokens = estimatedTokens
    }

    /// Standard rough LLM token estimate (~4 characters per token, rounded up).
    public static func estimateTokens(characterCount: Int) -> Int {
        guard characterCount > 0 else { return 0 }
        return Int(ceil(Double(characterCount) / 4.0))
    }

    public var compactStatusSummary: String {
        let charsStr = totalCharacters.formatted()
        let tokensStr = estimatedTokens.formatted()
        return "\(charsStr) chars · ~\(tokensStr) tokens"
    }
}

/// Result produced when assembling an AI agent XML context bundle.
public struct AgentContextBundleResult: Sendable, Equatable {
    public let xml: String
    public let documents: [AgentContextDocument]
    public let skippedItems: [String]
    public let stats: AgentContextBundleStats

    public var skippedCount: Int { skippedItems.count }

    public init(
        xml: String,
        documents: [AgentContextDocument],
        skippedItems: [String] = []
    ) {
        self.xml = xml
        self.documents = documents
        self.skippedItems = skippedItems
        let totalChars = xml.count
        self.stats = AgentContextBundleStats(
            includedFileCount: documents.count,
            skippedItems: skippedItems,
            totalCharacters: totalChars,
            totalBytesUTF8: xml.utf8.count,
            estimatedTokens: AgentContextBundleStats.estimateTokens(characterCount: totalChars)
        )
    }

    public init(xml: String, documents: [AgentContextDocument], skippedCount: Int) {
        let placeholderSkips = skippedCount > 0 ? (0..<skippedCount).map { "skipped-\($0 + 1)" } : []
        self.init(xml: xml, documents: documents, skippedItems: placeholderSkips)
    }
}

/// Builds well-formed `<documents><document path="...">...</document></documents>` XML context bundles
/// for AI agents from an in-memory document or from multiple files and directories on disk.
public struct AgentContextBundleBuilder: Sendable {
    public static let excludedDirectoryNames: Set<String> = [
        ".git", ".svn", ".hg", ".build", ".swiftpm", "DerivedData", "node_modules", "__pycache__"
    ]

    public static let excludedBinaryExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "bmp", "tiff", "tif", "ico", "icns",
        "pdf", "pages", "numbers", "key", "docx", "doc", "xlsx", "xls", "pptx", "ppt",
        "zip", "gz", "tgz", "bz2", "xz", "7z", "tar", "dmg", "pkg", "iso",
        "mp3", "m4a", "wav", "aac", "aiff", "ogg", "mp4", "mov", "avi", "mkv", "webm",
        "o", "a", "dylib", "so", "dll", "exe", "bin", "scpt", "pyc", "class",
        "woff", "woff2", "ttf", "otf", "eot", "sqlite", "db"
    ]

    public init() {}

    /// Builds a single-document XML context bundle without leaking absolute `/Users/...` paths.
    public func buildSingleDocumentBundle(
        content: String,
        sourceURL: URL?,
        fallbackName: String = "Untitled.md"
    ) -> AgentContextBundleResult {
        let rawName = sourceURL?.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let pathLabel = rawName.isEmpty ? fallbackName : rawName
        let doc = AgentContextDocument(path: pathLabel, content: content)
        let xml = Self.serialize(documents: [doc])
        return AgentContextBundleResult(xml: xml, documents: [doc], skippedItems: [])
    }

    /// Collects UTF-8 text documents from `inputURLs` (files and/or directories), computes clean relative
    /// paths free of home-directory leaks, skips hidden folders and binary assets, and serializes valid XML.
    public func buildBundle(from inputURLs: [URL]) throws -> AgentContextBundleResult {
        let fm = FileManager.default
        guard !inputURLs.isEmpty else {
            throw AdapterError.unreadableFile(URL(fileURLWithPath: "."))
        }

        // Validate all explicitly supplied root paths first (deterministic error path — no silent loss)
        var resolvedInputs: [(url: URL, isDirectory: Bool)] = []
        for rawURL in inputURLs {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: rawURL.path, isDirectory: &isDir),
                  fm.isReadableFile(atPath: rawURL.path) else {
                throw AdapterError.unreadableFile(rawURL)
            }
            let canonical = rawURL.resolvingSymlinksInPath().standardizedFileURL
            resolvedInputs.append((canonical, isDir.boolValue))
        }

        let baseDirectory = Self.commonBaseDirectory(for: resolvedInputs)

        var discoveredFiles: [URL] = []
        var seenPaths = Set<String>()
        var skippedItems: [String] = []

        for entry in resolvedInputs {
            if entry.isDirectory {
                try collectTextFilesRecursively(
                    in: entry.url,
                    baseDirectory: baseDirectory,
                    into: &discoveredFiles,
                    seenPaths: &seenPaths,
                    skippedItems: &skippedItems
                )
            } else {
                if seenPaths.insert(entry.url.path).inserted {
                    discoveredFiles.append(entry.url)
                }
            }
        }

        var documents: [AgentContextDocument] = []
        for fileURL in discoveredFiles {
            let ext = fileURL.pathExtension.lowercased()
            let wasExplicitSingleFile = resolvedInputs.contains { !$0.isDirectory && $0.url.path == fileURL.path }
            let relPath = Self.relativePath(for: fileURL, baseDirectory: baseDirectory)

            if Self.excludedBinaryExtensions.contains(ext) {
                if wasExplicitSingleFile {
                    throw AdapterError.unreadableFile(fileURL)
                }
                skippedItems.append(relPath)
                continue
            }

            let data: Data
            do {
                data = try Data(contentsOf: fileURL)
            } catch {
                if wasExplicitSingleFile {
                    throw AdapterError.unreadableFile(fileURL)
                }
                skippedItems.append(relPath)
                continue
            }

            // Reject binary payloads containing NUL bytes or invalid UTF-8
            if data.contains(0x00) {
                if wasExplicitSingleFile {
                    throw AdapterError.unreadableFile(fileURL)
                }
                skippedItems.append(relPath)
                continue
            }

            guard let text = String(data: data, encoding: .utf8) else {
                if wasExplicitSingleFile {
                    throw AdapterError.unreadableFile(fileURL)
                }
                skippedItems.append(relPath)
                continue
            }

            documents.append(AgentContextDocument(path: relPath, content: text))
        }

        documents.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        skippedItems.sort { $0.localizedStandardCompare($1) == .orderedAscending }

        let xml = Self.serialize(documents: documents)
        return AgentContextBundleResult(xml: xml, documents: documents, skippedItems: skippedItems)
    }

    /// Builds an XML context bundle from `inputURLs` and writes it atomically to `destinationURL`.
    @discardableResult
    public func exportBundle(from inputURLs: [URL], to destinationURL: URL) throws -> AgentContextBundleResult {
        let result = try buildBundle(from: inputURLs)
        try DocumentStore().writeText(result.xml, to: destinationURL)
        return result
    }

    // MARK: - Directory Traversal & Path Relativization

    private func collectTextFilesRecursively(
        in directoryURL: URL,
        baseDirectory: URL,
        into files: inout [URL],
        seenPaths: inout Set<String>,
        skippedItems: inout [String]
    ) throws {
        let fm = FileManager.default
        let entries = try fm.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey],
            options: []
        )

        for itemURL in entries {
            let name = itemURL.lastPathComponent
            let canonical = itemURL.resolvingSymlinksInPath().standardizedFileURL
            let relLabel = Self.relativePath(for: canonical, baseDirectory: baseDirectory)

            if name.hasPrefix(".") || Self.excludedDirectoryNames.contains(name) {
                skippedItems.append(relLabel)
                continue
            }

            let values = try? itemURL.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey])
            if values?.isSymbolicLink == true {
                continue
            }

            if values?.isDirectory == true {
                // Skip `.pages` / `.app` package bundles disguised as directories
                let ext = canonical.pathExtension.lowercased()
                if Self.excludedBinaryExtensions.contains(ext) || ext == "app" {
                    skippedItems.append(relLabel)
                    continue
                }
                try collectTextFilesRecursively(
                    in: canonical,
                    baseDirectory: baseDirectory,
                    into: &files,
                    seenPaths: &seenPaths,
                    skippedItems: &skippedItems
                )
            } else if values?.isRegularFile == true {
                if seenPaths.insert(canonical.path).inserted {
                    files.append(canonical)
                }
            }
        }
    }

    static func commonBaseDirectory(for inputs: [(url: URL, isDirectory: Bool)]) -> URL {
        let anchorDirs: [[String]] = inputs.map { item in
            let dirURL = item.isDirectory ? item.url : item.url.deletingLastPathComponent()
            return dirURL.standardizedFileURL.pathComponents
        }
        guard var common = anchorDirs.first else {
            return URL(fileURLWithPath: "/")
        }
        for comps in anchorDirs.dropFirst() {
            let limit = min(common.count, comps.count)
            var prefixLen = 0
            while prefixLen < limit && common[prefixLen] == comps[prefixLen] {
                prefixLen += 1
            }
            common = Array(common.prefix(prefixLen))
        }
        if common.isEmpty {
            return URL(fileURLWithPath: "/")
        }
        return NSURL.fileURL(withPathComponents: common) ?? URL(fileURLWithPath: "/")
    }

    static func relativePath(for fileURL: URL, baseDirectory: URL) -> String {
        let fileComps = fileURL.standardizedFileURL.pathComponents
        let baseComps = baseDirectory.standardizedFileURL.pathComponents

        // Avoid leaking `/Users/<username>/...` when disparate files only share `/` or `/Users`
        if baseComps.count <= 2 && fileComps.count >= 2 {
            let parentName = fileComps[fileComps.count - 2]
            if parentName != "/" && parentName != "Users" {
                return "\(parentName)/\(fileURL.lastPathComponent)"
            }
            return fileURL.lastPathComponent
        }

        if fileComps.starts(with: baseComps), fileComps.count > baseComps.count {
            return fileComps.dropFirst(baseComps.count).joined(separator: "/")
        }
        return fileURL.lastPathComponent
    }

    // MARK: - XML Serialization (CDATA-safe)

    public static func serialize(documents: [AgentContextDocument]) -> String {
        var out = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<documents>\n"
        for doc in documents {
            let escapedPath = escapeXMLAttribute(doc.path)
            let sanitizedContent = sanitizeXMLCharacters(doc.content)
            // Split any literal `]]>` into `]]]]><![CDATA[>` so embedded `</document>`, `<tags>`, and `&`
            // remain 100% readable AND produce strictly well-formed XML 1.0.
            let cdataSafe = sanitizedContent.replacingOccurrences(of: "]]>", with: "]]]]><![CDATA[>")
            out += "  <document path=\"\(escapedPath)\"><![CDATA[\(cdataSafe)]]></document>\n"
        }
        out += "</documents>\n"
        return out
    }

    private static func escapeXMLAttribute(_ value: String) -> String {
        var result = ""
        result.reserveCapacity(value.count)
        for ch in value {
            switch ch {
            case "&": result.append("&amp;")
            case "\"": result.append("&quot;")
            case "'": result.append("&apos;")
            case "<": result.append("&lt;")
            case ">": result.append("&gt;")
            default: result.append(ch)
            }
        }
        return result
    }

    /// Filters out control characters illegal in XML 1.0 (preserving `\t`, `\n`, `\r` and all valid Unicode).
    private static func sanitizeXMLCharacters(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        scalars.reserveCapacity(text.unicodeScalars.count)
        for scalar in text.unicodeScalars {
            let v = scalar.value
            let isValidXML10 = (v == 0x09 || v == 0x0A || v == 0x0D)
                || (v >= 0x20 && v <= 0xD7FF)
                || (v >= 0xE000 && v <= 0xFFFD)
                || (v >= 0x10000 && v <= 0x10FFFF)
            if isValidXML10 {
                scalars.append(scalar)
            }
        }
        return String(scalars)
    }
}

/// Parses `<documents><document path="...">...</document></documents>` XML bundles via `Foundation.XMLParser`.
public enum AgentContextBundleParser {
    public static func parse(_ xmlData: Data) throws -> [AgentContextDocument] {
        let delegate = ParserDelegate()
        let parser = XMLParser(data: xmlData)
        parser.delegate = delegate
        guard parser.parse(), delegate.parseError == nil else {
            let err = delegate.parseError ?? parser.parserError ?? CocoaError(.fileReadCorruptFile)
            throw err
        }
        return delegate.documents
    }

    private final class ParserDelegate: NSObject, XMLParserDelegate {
        var documents: [AgentContextDocument] = []
        var parseError: (any Error)?

        private var activePath: String?
        private var activeBuffer: String = ""

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            if elementName == "document" {
                activePath = attributeDict["path"] ?? ""
                activeBuffer = ""
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if activePath != nil {
                activeBuffer.append(string)
            }
        }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            if activePath != nil, let chunk = String(data: CDATABlock, encoding: .utf8) {
                activeBuffer.append(chunk)
            }
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            if elementName == "document", let path = activePath {
                documents.append(AgentContextDocument(path: path, content: activeBuffer))
                activePath = nil
                activeBuffer = ""
            }
        }

        func parser(_ parser: XMLParser, parseErrorOccurred parseError: any Error) {
            self.parseError = parseError
        }
    }
}
