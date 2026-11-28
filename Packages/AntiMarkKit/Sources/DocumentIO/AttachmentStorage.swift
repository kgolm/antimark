import Foundation

/// Metadata returned after persisting a newly pasted or imported attachment next to a Markdown document.
public struct SavedAttachment: Sendable, Equatable {
    public let fileURL: URL
    public let relativeMarkdownPath: String
    public let markdownSnippet: String

    public init(fileURL: URL, relativeMarkdownPath: String, markdownSnippet: String) {
        self.fileURL = fileURL
        self.relativeMarkdownPath = relativeMarkdownPath
        self.markdownSnippet = markdownSnippet
    }
}

/// Manages writing new attachments (such as pasted clipboard images) using Apple Notes'
/// exact `Attachments/<UPPERCASE-UUID>.<ext>` convention without modifying existing assets.
public struct AttachmentStorage: Sendable {
    public init() {}

    /// Saves binary image data into `Attachments/<UUID>.<ext>` adjacent to `documentURL`.
    public func saveImage(
        _ data: Data,
        fileExtension: String = "png",
        altText: String = "Image",
        nextTo documentURL: URL,
        uuid: UUID = UUID()
    ) throws -> SavedAttachment {
        let sanitizedExt = fileExtension
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            .lowercased()
        let ext = sanitizedExt.isEmpty ? "png" : sanitizedExt

        let baseDirectory = documentURL.deletingLastPathComponent()
        let attachmentsDir = baseDirectory.appendingPathComponent(
            DocumentStore.appleNotesAttachmentsFolderName,
            isDirectory: true
        )
        try FileManager.default.createDirectory(
            at: attachmentsDir,
            withIntermediateDirectories: true
        )

        let filename = "\(uuid.uuidString.uppercased()).\(ext)"
        let fileURL = attachmentsDir.appendingPathComponent(filename)
        try data.write(to: fileURL, options: .atomic)

        let relativePath = "\(DocumentStore.appleNotesAttachmentsFolderName)/\(filename)"
        let snippet = "![\(altText)](\(relativePath))"
        return SavedAttachment(
            fileURL: fileURL,
            relativeMarkdownPath: relativePath,
            markdownSnippet: snippet
        )
    }
}
