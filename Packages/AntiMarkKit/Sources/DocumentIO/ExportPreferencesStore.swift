import Foundation

/// Resolved export dialog defaults for a specific `DocumentFormat`, including stale-template fallback metadata.
public struct ResolvedExportPreferences: Sendable, Equatable {
    public let copyAttachments: Bool
    public let referenceDocumentURL: URL?
    /// Non-nil when a previously saved `--reference-doc` file no longer exists on disk and fell back to Pandoc default.
    public let staleReferenceFilename: String?

    public init(
        copyAttachments: Bool = true,
        referenceDocumentURL: URL? = nil,
        staleReferenceFilename: String? = nil
    ) {
        self.copyAttachments = copyAttachments
        self.referenceDocumentURL = referenceDocumentURL
        self.staleReferenceFilename = staleReferenceFilename
    }
}

/// Persists per-format export options (`Copy Attachments folder` and `--reference-doc` template path)
/// in `UserDefaults`, automatically validating stored file paths against the filesystem on load.
public final class ExportPreferencesStore: @unchecked Sendable {
    public static let shared = ExportPreferencesStore()

    private let userDefaults: UserDefaults
    private let keyPrefix: String

    public init(
        userDefaults: UserDefaults = .standard,
        keyPrefix: String = "de.antimark.exportPrefs."
    ) {
        self.userDefaults = userDefaults
        self.keyPrefix = keyPrefix
    }

    public func load(for format: DocumentFormat) -> ResolvedExportPreferences {
        let copyKey = copyAttachmentsKey(for: format)
        let copyAttachments: Bool
        if userDefaults.object(forKey: copyKey) != nil {
            copyAttachments = userDefaults.bool(forKey: copyKey)
        } else {
            copyAttachments = true
        }

        let refKey = referenceDocKey(for: format)
        guard let savedPath = userDefaults.string(forKey: refKey), !savedPath.isEmpty else {
            return ResolvedExportPreferences(
                copyAttachments: copyAttachments,
                referenceDocumentURL: nil,
                staleReferenceFilename: nil
            )
        }

        if FileManager.default.isReadableFile(atPath: savedPath) {
            return ResolvedExportPreferences(
                copyAttachments: copyAttachments,
                referenceDocumentURL: URL(fileURLWithPath: savedPath),
                staleReferenceFilename: nil
            )
        } else {
            // File was moved or deleted: clear stale path and surface non-blocking fallback filename
            userDefaults.removeObject(forKey: refKey)
            let fallbackName = URL(fileURLWithPath: savedPath).lastPathComponent
            return ResolvedExportPreferences(
                copyAttachments: copyAttachments,
                referenceDocumentURL: nil,
                staleReferenceFilename: fallbackName.isEmpty ? savedPath : fallbackName
            )
        }
    }

    public func save(
        copyAttachments: Bool? = nil,
        referenceDocumentURL: URL? = nil,
        updateReferenceDocument: Bool = false,
        for format: DocumentFormat
    ) {
        if let copyAttachments {
            userDefaults.set(copyAttachments, forKey: copyAttachmentsKey(for: format))
        }
        if updateReferenceDocument {
            let refKey = referenceDocKey(for: format)
            if let referenceDocumentURL {
                userDefaults.set(referenceDocumentURL.standardizedFileURL.path, forKey: refKey)
            } else {
                userDefaults.removeObject(forKey: refKey)
            }
        }
    }

    public func reset(for format: DocumentFormat) {
        userDefaults.removeObject(forKey: copyAttachmentsKey(for: format))
        userDefaults.removeObject(forKey: referenceDocKey(for: format))
    }

    private func formatIdentifier(for format: DocumentFormat) -> String {
        switch format {
        case .markdown: return "markdown"
        case .html: return "html"
        case .pdf: return "pdf"
        case .docx: return "docx"
        case .rtf: return "rtf"
        case .pages: return "pages"
        case .custom(_, let ext): return "custom.\(ext.lowercased())"
        }
    }

    private func copyAttachmentsKey(for format: DocumentFormat) -> String {
        "\(keyPrefix)\(formatIdentifier(for: format)).copyAttachments"
    }

    private func referenceDocKey(for format: DocumentFormat) -> String {
        "\(keyPrefix)\(formatIdentifier(for: format)).referenceDocPath"
    }
}
