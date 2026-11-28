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
