import Foundation

/// Summary of a Markdown document and its sibling attachment directory on disk.
public struct DocumentBundleInfo: Sendable, Equatable {
    public let markdownFileURL: URL
    public let baseDirectoryURL: URL
    public let attachmentsDirectoryURL: URL
    public let hasAttachmentsDirectory: Bool
    public let attachmentFiles: [URL]

    public init(
        markdownFileURL: URL,
        baseDirectoryURL: URL,
        attachmentsDirectoryURL: URL,
        hasAttachmentsDirectory: Bool,
        attachmentFiles: [URL]
    ) {
        self.markdownFileURL = markdownFileURL
        self.baseDirectoryURL = baseDirectoryURL
        self.attachmentsDirectoryURL = attachmentsDirectoryURL
        self.hasAttachmentsDirectory = hasAttachmentsDirectory
        self.attachmentFiles = attachmentFiles
    }
}

/// Result returned after performing a Save As operation with optional attachment bundle copying.
public struct SaveAsResult: Sendable, Equatable {
    public let destinationURL: URL
    public let copiedAttachmentsCount: Int

    public init(destinationURL: URL, copiedAttachmentsCount: Int) {
        self.destinationURL = destinationURL
        self.copiedAttachmentsCount = copiedAttachmentsCount
    }
}

/// Lossless UTF-8 document storage for Markdown files and Apple Notes export bundles.
public struct DocumentStore: Sendable {
    public static let appleNotesAttachmentsFolderName = "Attachments"

    public init() {}

    /// Reads UTF-8 text from disk without altering line endings, trailing double spaces, or formatting.
    public func readText(at url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        guard let text = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        return text
    }

    /// Writes UTF-8 text atomically to disk without altering line endings or sibling files.
    public func writeText(_ text: String, to url: URL) throws {
        let data = Data(text.utf8)
        try data.write(to: url, options: .atomic)
    }

    /// Copies a sibling `Attachments/` folder from `sourceURL`'s parent directory into
    /// `destinationFileURL`'s parent directory when both directories differ.
    @discardableResult
    public func copySiblingAttachments(
        from sourceURL: URL?,
        to destinationFileURL: URL
    ) throws -> Int {
        guard let sourceURL else { return 0 }
        let sourceDir = sourceURL.deletingLastPathComponent().standardizedFileURL
        let destDir = destinationFileURL.deletingLastPathComponent().standardizedFileURL
        guard sourceDir != destDir else { return 0 }

        let sourceBundle = inspectBundle(markdownFileURL: sourceURL)
        guard sourceBundle.hasAttachmentsDirectory, !sourceBundle.attachmentFiles.isEmpty else {
            return 0
        }

        let destAttachmentsDir = destDir.appendingPathComponent(
            Self.appleNotesAttachmentsFolderName,
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: destAttachmentsDir, withIntermediateDirectories: true)

        var copiedCount = 0
        for file in sourceBundle.attachmentFiles {
            let targetFile = destAttachmentsDir.appendingPathComponent(file.lastPathComponent)
            if FileManager.default.fileExists(atPath: targetFile.path) {
                try FileManager.default.removeItem(at: targetFile)
            }
            try FileManager.default.copyItem(at: file, to: targetFile)
            copiedCount += 1
        }
        return copiedCount
    }

    /// Saves `text` to `destinationURL` and optionally copies a sibling `Attachments/` folder
    /// when saving into a different directory.
    public func saveAs(
        text: String,
        from sourceURL: URL?,
        to destinationURL: URL,
        copyAttachments: Bool
    ) throws -> SaveAsResult {
        let destDir = destinationURL.deletingLastPathComponent().standardizedFileURL
        try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
        try writeText(text, to: destinationURL)

        guard copyAttachments else {
            return SaveAsResult(destinationURL: destinationURL, copiedAttachmentsCount: 0)
        }

        let copiedCount = try copySiblingAttachments(from: sourceURL, to: destinationURL)
        return SaveAsResult(destinationURL: destinationURL, copiedAttachmentsCount: copiedCount)
    }

    /// Inspects the directory containing `markdownFileURL` for Apple Notes `Attachments/` assets
    /// without mutating the filesystem.
    public func inspectBundle(markdownFileURL: URL) -> DocumentBundleInfo {
        let baseDir = markdownFileURL.deletingLastPathComponent()
        let attachmentsDir = baseDir.appendingPathComponent(
            Self.appleNotesAttachmentsFolderName,
            isDirectory: true
        )
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: attachmentsDir.path, isDirectory: &isDir) && isDir.boolValue

        let files: [URL]
        if exists {
            let contents = (try? FileManager.default.contentsOfDirectory(
                at: attachmentsDir,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            )) ?? []
            files = contents.sorted { $0.lastPathComponent < $1.lastPathComponent }
        } else {
            files = []
        }

        return DocumentBundleInfo(
            markdownFileURL: markdownFileURL,
            baseDirectoryURL: baseDir,
            attachmentsDirectoryURL: attachmentsDir,
            hasAttachmentsDirectory: exists,
            attachmentFiles: files
        )
    }
}
