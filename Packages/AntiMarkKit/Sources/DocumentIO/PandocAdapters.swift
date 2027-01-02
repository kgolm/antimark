import Foundation

/// Shared executable discovery and installation metadata for Pandoc.
public enum PandocLocator {
    public static let installCommand = "brew install pandoc"
    public static let defaultSearchPaths: [String] = [
        "/opt/homebrew/bin/pandoc",
        "/usr/local/bin/pandoc",
        "/usr/bin/pandoc"
    ]

    public static func resolveExecutableURL(searchPaths: [String] = defaultSearchPaths) -> URL? {
        for path in searchPaths where FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }
}

/// Stream-only Markdown pre-/post-processing tailored for Pandoc export & import
/// without altering original `.md` files on disk.
public enum PandocMarkdownPreprocessor {
    private static let pdfImageRegex = try! NSRegularExpression(
        pattern: #"!\[([^\]]*)\]\(([^)\n]+\.[pP][dD][fF](?:\s+"[^"]*")?)\)"#
    )
    private static let markdownLinkRegex = try! NSRegularExpression(
        pattern: #"(?<!!)\[([^\]]+)\]\(([^)\n]+)\)"#
    )
    private static let rawHTMLImgRegex = try! NSRegularExpression(
        pattern: #"<img\b([^>]+)/?>"#,
        options: [.caseInsensitive, .dotMatchesLineSeparators]
    )
    private static let htmlAttrRegex = try! NSRegularExpression(
        pattern: #"([A-Za-z0-9_-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')"#,
        options: []
    )

    /// Rewrites Apple Notes PDF image links (`![PDF](Attachments/doc.pdf)`) to standard Markdown links
    /// (`[PDF](Attachments/doc.pdf)`) outside fenced code blocks so Pandoc DOCX/RTF/HTML export
    /// produces clickable PDF links instead of broken/bloated embedded image placeholders.
    public static func rewritePDFImageLinksForExport(_ markdown: String) -> String {
        transformOutsideCodeFences(markdown) { line in
            guard line.contains("![") else { return line }
            let nsLine = line as NSString
            let range = NSRange(location: 0, length: nsLine.length)
            return pdfImageRegex.stringByReplacingMatches(
                in: line,
                range: range,
                withTemplate: "[$1]($2)"
            )
        }
    }

    /// Rewrites local relative Markdown links (`[Label](Attachments/file.ext)`) into valid `file://` URLs
    /// for DOCX and RTF export so macOS QuickLook, TextEdit, Pages, and Word open local attachments cleanly
    /// instead of throwing `OSStatus -50 (paramErr)` on schemaless relative paths.
    /// Image links (`![Alt](...)`) are intentionally left untouched so Pandoc embeds them via `--resource-path`.
    public static func rewriteLocalLinksToFileURLs(
        _ markdown: String,
        baseDirectoryURL: URL
    ) -> String {
        let resolver = AssetResolver(baseDirectoryURL: baseDirectoryURL)
        return transformOutsideCodeFences(markdown) { line in
            guard line.contains("](") else { return line }
            let nsLine = line as NSString
            let matches = markdownLinkRegex.matches(in: line, range: NSRange(location: 0, length: nsLine.length))
            guard !matches.isEmpty else { return line }

            var output = line
            for match in matches.reversed() {
                let rawDest = nsLine.substring(with: match.range(at: 2))
                let trimmed = rawDest.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty,
                      !trimmed.hasPrefix("#"),
                      !AssetResolver.isExternalDestination(trimmed),
                      !trimmed.lowercased().hasPrefix("file://") else {
                    continue
                }
                guard let localURL = resolver.resolveLocalFileURL(for: trimmed) else { continue }
                guard let swiftRange = Range(match.range(at: 2), in: output) else { continue }
                output.replaceSubrange(swiftRange, with: localURL.absoluteString)
            }
            return output
        }
    }

    /// Converts Pandoc's raw HTML `<img src="..." alt="..." style="..." />` tags (including multi-line tags
    /// emitted during DOCX import) into native Markdown `![alt](src)` syntax outside fenced code blocks.
    public static func convertRawHTMLImagesToMarkdown(_ markdown: String) -> String {
        let nsText = markdown as NSString
        guard nsText.length > 0 else { return markdown }

        // Track fenced code block character ranges so code samples are untouched
        let codeFenceRanges = computeCodeFenceUTF16Ranges(in: markdown)
        let matches = rawHTMLImgRegex.matches(in: markdown, range: NSRange(location: 0, length: nsText.length))
        guard !matches.isEmpty else { return markdown }

        var output = markdown
        for match in matches.reversed() {
            if codeFenceRanges.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) {
                continue
            }
            let attrSlice = nsText.substring(with: match.range(at: 1))
            let nsAttr = attrSlice as NSString
            var attrs: [String: String] = [:]
            for attrMatch in htmlAttrRegex.matches(in: attrSlice, range: NSRange(location: 0, length: nsAttr.length)) {
                let key = nsAttr.substring(with: attrMatch.range(at: 1)).lowercased()
                let value: String
                if attrMatch.range(at: 2).location != NSNotFound {
                    value = nsAttr.substring(with: attrMatch.range(at: 2))
                } else if attrMatch.range(at: 3).location != NSNotFound {
                    value = nsAttr.substring(with: attrMatch.range(at: 3))
                } else {
                    value = ""
                }
                attrs[key] = value
            }
            guard let src = attrs["src"], !src.isEmpty else { continue }
            let alt = (attrs["alt"] ?? "")
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard let swiftRange = Range(match.range, in: output) else { continue }
            output.replaceSubrange(swiftRange, with: "![\(alt)](\(src))")
        }
        return output
    }

    private static func transformOutsideCodeFences(_ markdown: String, transform: (String) -> String) -> String {
        let lines = markdown.components(separatedBy: "\n")
        var inCodeFence = false
        var output: [String] = []
        output.reserveCapacity(lines.count)

        for line in lines {
            let trimmed = line.drop(while: { $0 == " " })
            if trimmed.hasPrefix("```") {
                inCodeFence.toggle()
                output.append(line)
                continue
            }
            output.append(inCodeFence ? line : transform(line))
        }
        return output.joined(separator: "\n")
    }

    private static func computeCodeFenceUTF16Ranges(in text: String) -> [NSRange] {
        let ns = text as NSString
        var ranges: [NSRange] = []
        var location = 0
        var fenceStart: Int?

        while location < ns.length {
            let lineRange = ns.lineRange(for: NSRange(location: location, length: 0))
            let line = ns.substring(with: lineRange)
            if line.drop(while: { $0 == " " }).hasPrefix("```") {
                if let start = fenceStart {
                    ranges.append(NSRange(location: start, length: (lineRange.location + lineRange.length) - start))
                    fenceStart = nil
                } else {
                    fenceStart = lineRange.location
                }
            }
            location = lineRange.location + lineRange.length
        }
        if let start = fenceStart {
            ranges.append(NSRange(location: start, length: ns.length - start))
        }
        return ranges
    }
}

#if os(macOS)
/// Pandoc-backed exporter supporting Word (DOCX), Self-Contained HTML, and Rich Text (RTF).
public struct PandocExportAdapter: DocumentExportAdapter {
    public let identifier = "de.antimark.adapter.pandoc.export"
    public let supportedFormats: [DocumentFormat] = [.docx, .html, .rtf]
    public let executableSearchPaths: [String]

    public init(executableSearchPaths: [String] = PandocLocator.defaultSearchPaths) {
        self.executableSearchPaths = executableSearchPaths
    }

    public func resolvedExecutableURL() -> URL? {
        PandocLocator.resolveExecutableURL(searchPaths: executableSearchPaths)
    }

    public func isAvailable() -> Bool {
        resolvedExecutableURL() != nil
    }

    public func export(_ request: DocumentExportRequest) throws {
        guard supportedFormats.contains(request.format) else {
            throw AdapterError.unsupportedFormat(request.format)
        }
        guard let pandocURL = resolvedExecutableURL() else {
            throw AdapterError.toolUnavailable("pandoc")
        }

        let destDir = request.destinationURL.deletingLastPathComponent().standardizedFileURL
        try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)

        // Copy sibling Attachments/ folder if requested and exporting into a different directory
        var copiedAttachmentsCount = 0
        if request.copyAttachments {
            copiedAttachmentsCount = try DocumentStore().copySiblingAttachments(
                from: request.sourceDocumentURL,
                to: request.destinationURL
            )
        }

        // Effective base directory for exported local attachment links
        let destAttachmentsPath = destDir.appendingPathComponent(DocumentStore.appleNotesAttachmentsFolderName).path
        let effectiveLinkBaseDir: URL?
        if let overrideBase = request.linkBaseDirectoryURL {
            effectiveLinkBaseDir = overrideBase.standardizedFileURL
        } else if copiedAttachmentsCount > 0 || FileManager.default.fileExists(atPath: destAttachmentsPath) {
            effectiveLinkBaseDir = destDir
        } else {
            effectiveLinkBaseDir = request.sourceDocumentURL?.deletingLastPathComponent().standardizedFileURL
        }

        var arguments = ["-f", "gfm"]
        var payload = PandocMarkdownPreprocessor.rewritePDFImageLinksForExport(request.markdown)

        switch request.format {
        case .docx:
            if let linkBase = effectiveLinkBaseDir {
                payload = PandocMarkdownPreprocessor.rewriteLocalLinksToFileURLs(payload, baseDirectoryURL: linkBase)
            }
            if let refURL = request.referenceDocumentURL {
                arguments.append(contentsOf: ["--reference-doc", refURL.path])
            }
        case .html:
            arguments.append("--standalone")
            if request.embedResources {
                arguments.append("--embed-resources")
            }
        case .rtf:
            if let linkBase = effectiveLinkBaseDir {
                payload = PandocMarkdownPreprocessor.rewriteLocalLinksToFileURLs(payload, baseDirectoryURL: linkBase)
            }
            arguments.append("--standalone")
        default:
            throw AdapterError.unsupportedFormat(request.format)
        }

        if let sourceDir = request.sourceDocumentURL?.deletingLastPathComponent().path {
            arguments.append(contentsOf: ["--resource-path", sourceDir])
        }

        let tempInputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("antimark-pandoc-in-\(UUID().uuidString).md")
        try Data(payload.utf8).write(to: tempInputURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: tempInputURL) }

        arguments.append(contentsOf: [tempInputURL.path, "-o", request.destinationURL.path])

        let process = Process()
        process.executableURL = pandocURL
        process.arguments = arguments
        if let sourceDirURL = request.sourceDocumentURL?.deletingLastPathComponent() {
            process.currentDirectoryURL = sourceDirURL
        }

        let errorPipe = Pipe()
        process.standardError = errorPipe
        process.standardOutput = Pipe()

        try process.run()
        let errData = errorPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let stderr = String(data: errData, encoding: .utf8) ?? ""
            throw AdapterError.processFailed(
                tool: "pandoc",
                exitCode: process.terminationStatus,
                stderr: stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }

        // Normalize Pandoc's built-in Windows-only fonts (Aptos, Aptos Display, Consolas, Calibri, Cambria)
        // to native macOS system fonts when no user-specified --reference-doc template was provided.
        if request.format == .docx, request.referenceDocumentURL == nil {
            try DocxMacOSFontNormalizer.normalizeFontsIfNeeded(at: request.destinationURL)
        }
    }

    public func exportAsync(_ request: DocumentExportRequest) async throws {
        try await Task.detached(priority: .userInitiated) {
            try self.export(request)
        }.value
    }
}

/// Replaces Pandoc's default Windows-only Office fonts (`Aptos`, `Aptos Display`, `Consolas`,
/// `Calibri`, `Cambria`) inside generated OOXML style/theme/fontTable parts with native macOS
/// system fonts (`Helvetica Neue`, `Menlo`, `Georgia`) so Apple Pages and macOS Word open exported
/// `.docx` and `.pages` files cleanly without missing-font warnings.
public enum DocxMacOSFontNormalizer {
    /// Ordered longest-first so `"Aptos Display"` and `"Cambria Math"` match before `"Aptos"` / `"Cambria"`.
    public static let fontReplacements: [(from: String, to: String)] = [
        ("Aptos Display", "Helvetica Neue"),
        ("Aptos", "Helvetica Neue"),
        ("Calibri", "Helvetica Neue"),
        ("Consolas", "Menlo"),
        ("Cambria Math", "Georgia"),
        ("Cambria", "Georgia")
    ]

    private static let targetEntries = [
        "word/theme/theme1.xml",
        "word/styles.xml",
        "word/fontTable.xml"
    ]

    private static let zipMagic = Data([0x50, 0x4B, 0x03, 0x04])
    private static let fontBlockRegex = try! NSRegularExpression(
        pattern: #"[ \t]*<w:font\b[^>]*\bw:name="([^"]+)"[^>]*>[\s\S]*?</w:font>[ \t]*\r?\n?"#
    )

    /// Pure XML font attribute normalizer for OOXML parts (`theme1.xml`, `styles.xml`, `fontTable.xml`).
    public static func normalizeXML(_ xml: String, deduplicateFontTable: Bool = false) -> String {
        var result = xml
        for mapping in fontReplacements {
            result = result.replacingOccurrences(of: "=\"\(mapping.from)\"", with: "=\"\(mapping.to)\"")
            result = result.replacingOccurrences(of: "='\(mapping.from)'", with: "='\(mapping.to)'")
        }
        if deduplicateFontTable {
            result = deduplicateFontTableEntries(in: result)
        }
        return result
    }

    /// Normalizes a generated `.docx` ZIP archive in-place. Safely returns without modifying
    /// non-ZIP files (such as mock test outputs).
    public static func normalizeFontsIfNeeded(at docxURL: URL) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: docxURL.path) else { return }

        let handle = try FileHandle(forReadingFrom: docxURL)
        let header = try handle.read(upToCount: 4) ?? Data()
        try? handle.close()
        guard header == zipMagic else { return }

        let workDir = fm.temporaryDirectory
            .appendingPathComponent("antimark-docx-fonts-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: workDir) }

        // Extract only the font-bearing OOXML parts (ignore exit status if an optional part is absent)
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-q", "-o", docxURL.path] + targetEntries + ["-d", workDir.path]
        unzip.standardOutput = Pipe()
        unzip.standardError = Pipe()
        try unzip.run()
        unzip.waitUntilExit()

        var modifiedEntries: [String] = []
        for entry in targetEntries {
            let entryURL = workDir.appendingPathComponent(entry)
            guard fm.fileExists(atPath: entryURL.path),
                  let original = try? String(contentsOf: entryURL, encoding: .utf8) else {
                continue
            }
            let normalized = normalizeXML(
                original,
                deduplicateFontTable: entry == "word/fontTable.xml"
            )
            if normalized != original {
                try Data(normalized.utf8).write(to: entryURL, options: .atomic)
                modifiedEntries.append(entry)
            }
        }

        guard !modifiedEntries.isEmpty else { return }

        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.currentDirectoryURL = workDir
        zip.arguments = ["-q", docxURL.path] + modifiedEntries
        zip.standardOutput = Pipe()
        let zipErrPipe = Pipe()
        zip.standardError = zipErrPipe
        try zip.run()
        let zipErrData = zipErrPipe.fileHandleForReading.readDataToEndOfFile()
        zip.waitUntilExit()

        guard zip.terminationStatus == 0 else {
            let stderr = String(data: zipErrData, encoding: .utf8) ?? ""
            throw AdapterError.processFailed(
                tool: "zip",
                exitCode: zip.terminationStatus,
                stderr: stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
    }

    private static func deduplicateFontTableEntries(in xml: String) -> String {
        let nsXML = xml as NSString
        let matches = fontBlockRegex.matches(in: xml, range: NSRange(location: 0, length: nsXML.length))
        guard !matches.isEmpty else { return xml }

        var seenNames: Set<String> = []
        var rangesToRemove: [NSRange] = []
        for match in matches {
            let name = nsXML.substring(with: match.range(at: 1))
            if !seenNames.insert(name).inserted {
                rangesToRemove.append(match.range)
            }
        }
        guard !rangesToRemove.isEmpty else { return xml }

        var output = xml
        for range in rangesToRemove.reversed() {
            if let swiftRange = Range(range, in: output) {
                output.removeSubrange(swiftRange)
            }
        }
        return output
    }
}

/// Pandoc-backed importer converting DOCX, HTML, and RTF into clean GFM Markdown (`--wrap=none`),
/// converting raw HTML `<img>` tags to native Markdown and normalizing extracted media into `Attachments/`.
public struct PandocImportAdapter: DocumentImportAdapter {
    public let identifier = "de.antimark.adapter.pandoc.import"
    public let supportedFormats: [DocumentFormat] = [.docx, .html, .rtf]
    public let executableSearchPaths: [String]

    public init(executableSearchPaths: [String] = PandocLocator.defaultSearchPaths) {
        self.executableSearchPaths = executableSearchPaths
    }

    public func resolvedExecutableURL() -> URL? {
        PandocLocator.resolveExecutableURL(searchPaths: executableSearchPaths)
    }

    public func isAvailable() -> Bool {
        resolvedExecutableURL() != nil
    }

    public func importDocument(_ request: DocumentImportRequest) throws -> DocumentImportResult {
        guard let format = DocumentFormat.fromFileExtension(request.sourceURL.pathExtension),
              supportedFormats.contains(format) else {
            let unknown = DocumentFormat.custom(
                name: request.sourceURL.pathExtension.uppercased(),
                fileExtension: request.sourceURL.pathExtension
            )
            throw AdapterError.unsupportedFormat(unknown)
        }
        guard FileManager.default.fileExists(atPath: request.sourceURL.path) else {
            throw AdapterError.unreadableFile(request.sourceURL)
        }
        guard let pandocURL = resolvedExecutableURL() else {
            throw AdapterError.toolUnavailable("pandoc")
        }

        let workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("antimark-pandoc-import-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workDir) }

        let tempOutputMD = workDir.appendingPathComponent("output.md")
        let mediaStagingDir = workDir.appendingPathComponent("extracted", isDirectory: true)

        var arguments = [
            request.sourceURL.path,
            "-t", "gfm",
            "--wrap=none"
        ]
        if request.extractMediaToAttachments {
            arguments.append(contentsOf: ["--extract-media", mediaStagingDir.path])
        }
        arguments.append(contentsOf: ["-o", tempOutputMD.path])

        let process = Process()
        process.executableURL = pandocURL
        process.arguments = arguments

        let errorPipe = Pipe()
        process.standardError = errorPipe
        process.standardOutput = Pipe()

        try process.run()
        let errData = errorPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let stderr = String(data: errData, encoding: .utf8) ?? ""
            throw AdapterError.processFailed(
                tool: "pandoc",
                exitCode: process.terminationStatus,
                stderr: stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }

        var markdown = try DocumentStore().readText(at: tempOutputMD)
        var extractedAttachments: [URL] = []

        if request.extractMediaToAttachments,
           let destinationMarkdownURL = request.destinationMarkdownURL,
           FileManager.default.fileExists(atPath: mediaStagingDir.path) {
            let (updatedMarkdown, savedURLs) = try normalizeExtractedMedia(
                from: mediaStagingDir,
                in: markdown,
                nextTo: destinationMarkdownURL
            )
            markdown = updatedMarkdown
            extractedAttachments = savedURLs
        }

        // Convert Pandoc's raw HTML `<img src="..." style="..." />` (DOCX/HTML import) into clean Markdown `![alt](src)`
        markdown = PandocMarkdownPreprocessor.convertRawHTMLImagesToMarkdown(markdown)

        return DocumentImportResult(
            markdown: markdown,
            extractedAttachments: extractedAttachments
        )
    }

    public func importDocumentAsync(_ request: DocumentImportRequest) async throws -> DocumentImportResult {
        try await Task.detached(priority: .userInitiated) {
            try self.importDocument(request)
        }.value
    }

    // MARK: - Media Normalization into Attachments/

    private func normalizeExtractedMedia(
        from stagingDir: URL,
        in markdown: String,
        nextTo destinationMarkdownURL: URL
    ) throws -> (String, [URL]) {
        let fm = FileManager.default
        let enumerator = fm.enumerator(
            at: stagingDir,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        )

        var stagedFiles: [URL] = []
        while let fileURL = enumerator?.nextObject() as? URL {
            let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey])
            if values?.isRegularFile == true {
                stagedFiles.append(fileURL)
            }
        }
        stagedFiles.sort { $0.path < $1.path }
        guard !stagedFiles.isEmpty else {
            return (markdown, [])
        }

        let attachmentsDir = destinationMarkdownURL
            .deletingLastPathComponent()
            .appendingPathComponent(DocumentStore.appleNotesAttachmentsFolderName, isDirectory: true)
        try fm.createDirectory(at: attachmentsDir, withIntermediateDirectories: true)

        var updatedMarkdown = markdown
        var savedURLs: [URL] = []
        var placeholderReplacements: [(placeholder: String, relativeTarget: String)] = []

        let stagingRootVariants = Self.pathVariants(for: stagingDir)

        for (index, stagedFile) in stagedFiles.enumerated() {
            let originalName = stagedFile.lastPathComponent
            let targetURL = uniqueDestinationURL(forFilename: originalName, in: attachmentsDir)
            try fm.copyItem(at: stagedFile, to: targetURL)
            savedURLs.append(targetURL)

            let relativeTarget = "\(DocumentStore.appleNotesAttachmentsFolderName)/\(targetURL.lastPathComponent)"
            let placeholder = "__ANTIMARK_EXTRACTED_MEDIA_\(index)__"
            placeholderReplacements.append((placeholder: placeholder, relativeTarget: relativeTarget))

            var absoluteCandidates: Set<String> = []
            var relativeCandidates: Set<String> = []

            let fileVariants = Self.pathVariants(for: stagedFile)
            for path in fileVariants {
                absoluteCandidates.insert(path)
                if let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) {
                    absoluteCandidates.insert(encoded)
                }
                for root in stagingRootVariants {
                    let prefix = root.hasSuffix("/") ? root : root + "/"
                    if path.hasPrefix(prefix) {
                        let rel = String(path.dropFirst(prefix.count))
                        relativeCandidates.insert(rel)
                        if let encodedRel = rel.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) {
                            relativeCandidates.insert(encodedRel)
                        }
                    }
                }
            }

            // 1. Replace absolute staging paths (longest first) with a unique placeholder so subsequent
            //    relative-path matches can never double-prefix `Attachments/Attachments/...`.
            for candidate in absoluteCandidates.sorted(by: { $0.count > $1.count }) where !candidate.isEmpty {
                updatedMarkdown = updatedMarkdown.replacingOccurrences(of: candidate, with: placeholder)
            }

            // 2. Replace relative paths only inside link/attribute delimiters so existing `Attachments/`
            //    references are never corrupted.
            let delimiters: [(String, String)] = [("(", ")"), ("\"", "\""), ("'", "'"), ("<", ">")]
            for candidate in relativeCandidates.sorted(by: { $0.count > $1.count }) where !candidate.isEmpty {
                for (open, close) in delimiters {
                    updatedMarkdown = updatedMarkdown.replacingOccurrences(
                        of: "\(open)\(candidate)\(close)",
                        with: "\(open)\(placeholder)\(close)"
                    )
                }
            }
        }

        for entry in placeholderReplacements {
            updatedMarkdown = updatedMarkdown.replacingOccurrences(of: entry.placeholder, with: entry.relativeTarget)
        }

        return (updatedMarkdown, savedURLs)
    }

    /// Generates all macOS path variants (raw, standardized, symlink-resolved, and `/private`-stripped)
    /// so `/var/folders/...` emitted by Pandoc always matches `/private/var/folders/...` returned by `FileManager`.
    private static func pathVariants(for url: URL) -> [String] {
        var variants: Set<String> = [
            url.path,
            url.standardizedFileURL.path,
            url.resolvingSymlinksInPath().path
        ]
        for path in Array(variants) {
            if path.hasPrefix("/private/") {
                variants.insert(String(path.dropFirst("/private".count)))
            } else if path.hasPrefix("/var/") || path.hasPrefix("/tmp/") {
                variants.insert("/private" + path)
            }
        }
        return Array(variants)
    }

    private func uniqueDestinationURL(forFilename filename: String, in directory: URL) -> URL {
        let fm = FileManager.default
        let initial = directory.appendingPathComponent(filename)
        if !fm.fileExists(atPath: initial.path) {
            return initial
        }
        let stem = (filename as NSString).deletingPathExtension
        let ext = (filename as NSString).pathExtension
        var counter = 2
        while true {
            let candidateName = ext.isEmpty ? "\(stem)-\(counter)" : "\(stem)-\(counter).\(ext)"
            let candidate = directory.appendingPathComponent(candidateName)
            if !fm.fileExists(atPath: candidate.path) {
                return candidate
            }
            counter += 1
        }
    }
}
#endif
