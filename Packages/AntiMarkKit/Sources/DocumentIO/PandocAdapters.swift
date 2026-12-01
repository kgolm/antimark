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

/// Stream-only Markdown pre-processing tailored for Pandoc export without altering files on disk.
public enum PandocMarkdownPreprocessor {
    private static let pdfImageRegex = try! NSRegularExpression(
        pattern: #"!\[([^\]]*)\]\(([^)\n]+\.[pP][dD][fF](?:\s+"[^"]*")?)\)"#
    )

    /// Rewrites Apple Notes PDF image links (`![PDF](Attachments/doc.pdf)`) to standard Markdown links
    /// (`[PDF](Attachments/doc.pdf)`) outside fenced code blocks so Pandoc DOCX/RTF export does not fail
    /// trying to embed a PDF as a bitmap image.
    public static func rewritePDFImageLinksForExport(_ markdown: String) -> String {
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
            if inCodeFence || !line.contains("![") {
                output.append(line)
                continue
            }
            let nsLine = line as NSString
            let range = NSRange(location: 0, length: nsLine.length)
            let rewritten = pdfImageRegex.stringByReplacingMatches(
                in: line,
                range: range,
                withTemplate: "[$1]($2)"
            )
            output.append(rewritten)
        }
        return output.joined(separator: "\n")
    }
}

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

        let destDir = request.destinationURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)

        var arguments = ["-f", "gfm"]
        var payload = request.markdown

        switch request.format {
        case .docx:
            payload = PandocMarkdownPreprocessor.rewritePDFImageLinksForExport(payload)
            if let refURL = request.referenceDocumentURL {
                arguments.append(contentsOf: ["--reference-doc", refURL.path])
            }
        case .html:
            arguments.append("--standalone")
            if request.embedResources {
                arguments.append("--embed-resources")
            }
        case .rtf:
            payload = PandocMarkdownPreprocessor.rewritePDFImageLinksForExport(payload)
            arguments.append("--standalone")
        default:
            throw AdapterError.unsupportedFormat(request.format)
        }

        if let sourceDir = request.sourceDocumentURL?.deletingLastPathComponent().path {
            arguments.append(contentsOf: ["--resource-path", sourceDir])
        }

        // Write stdin payload to a temporary file so large documents never hit POSIX pipe limits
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
    }

    public func exportAsync(_ request: DocumentExportRequest) async throws {
        try await Task.detached(priority: .userInitiated) {
            try self.export(request)
        }.value
    }
}

/// Pandoc-backed importer converting DOCX, HTML, and RTF into clean GFM Markdown (`--wrap=none`),
/// normalizing extracted embedded media into the destination's `Attachments/` directory.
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
            let unknown = DocumentFormat.custom(name: request.sourceURL.pathExtension.uppercased(), fileExtension: request.sourceURL.pathExtension)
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
        let stagingPrefix = stagingDir.standardizedFileURL.path + "/"

        for stagedFile in stagedFiles {
            let originalName = stagedFile.lastPathComponent
            let targetURL = uniqueDestinationURL(forFilename: originalName, in: attachmentsDir)
            try fm.copyItem(at: stagedFile, to: targetURL)
            savedURLs.append(targetURL)

            let relativeTarget = "\(DocumentStore.appleNotesAttachmentsFolderName)/\(targetURL.lastPathComponent)"
            let stagedStdPath = stagedFile.standardizedFileURL.path
            let stagedRawPath = stagedFile.path
            let relativeInsideStaging = stagedStdPath.hasPrefix(stagingPrefix)
                ? String(stagedStdPath.dropFirst(stagingPrefix.count))
                : originalName

            let encodedStd = stagedStdPath.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? stagedStdPath
            let encodedRel = relativeInsideStaging.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? relativeInsideStaging

            // Replace absolute, raw, percent-encoded, and relative staging paths emitted by Pandoc
            let candidates = [
                stagedStdPath,
                stagedRawPath,
                encodedStd,
                relativeInsideStaging,
                encodedRel
            ]
            for candidate in candidates where !candidate.isEmpty {
                updatedMarkdown = updatedMarkdown.replacingOccurrences(of: candidate, with: relativeTarget)
            }
        }

        return (updatedMarkdown, savedURLs)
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
