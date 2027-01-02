import Foundation

/// Payload kind transferred from the sandboxed macOS Share Extension to the main AntiMark app.
public enum SharePayloadKind: String, Codable, Sendable, Equatable {
    case plainText
    case markdown
    case html
    case rtfBase64
    case rtfdBase64
    case webURL
    case fileURL
}

/// Structured, JSON-serializable handoff envelope written by the Share Extension and consumed by AntiMark.
public struct ShareHandoffPayload: Codable, Sendable, Equatable {
    public let id: String
    public let createdAt: Date
    public let kind: SharePayloadKind
    public let text: String?
    public let rtfDataBase64: String?
    public let urlString: String?
    public let title: String?
    public let filePath: String?
    public let isStagedFileCopy: Bool
    public let originalFilename: String?

    public init(
        id: String = UUID().uuidString,
        createdAt: Date = Date(),
        kind: SharePayloadKind,
        text: String? = nil,
        rtfDataBase64: String? = nil,
        urlString: String? = nil,
        title: String? = nil,
        filePath: String? = nil,
        isStagedFileCopy: Bool = false,
        originalFilename: String? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.kind = kind
        self.text = text
        self.rtfDataBase64 = rtfDataBase64
        self.urlString = urlString
        self.title = title
        self.filePath = filePath
        self.isStagedFileCopy = isStagedFileCopy
        self.originalFilename = originalFilename
    }

    public var decodedRTFData: Data? {
        guard let rtfDataBase64 else { return nil }
        return Data(base64Encoded: rtfDataBase64)
    }

    public var resolvedURL: URL? {
        guard let urlString else { return nil }
        return URL(string: urlString)
    }

    public var resolvedFileURL: URL? {
        guard let filePath, !filePath.isEmpty else { return nil }
        return URL(fileURLWithPath: filePath)
    }
}

/// Action route determined for a shared local file URL.
public enum IncomingFileRoute: Sendable, Equatable {
    /// Native text/Markdown file on disk: open in-place to preserve save location and `Attachments/`.
    case openExistingFile(URL)
    /// Native text/Markdown file from an ephemeral/staged location: open as a new unsaved document.
    case openNewDocumentFromFile(URL)
    /// PDF document: extract raw text via `PDFKitImportAdapter` directly into a new unsaved document.
    case importDirectlyViaPDFKit(URL)
    /// Convertible office/rich format (`.docx`, `.pages`, `.html`, `.rtf`): run import flow with destination `.md` Save dialog.
    case importWithSaveDialog(URL, DocumentFormat)
    /// Unsupported binary or unknown format.
    case unsupported(fileExtension: String, filename: String)
}

/// Deterministically classifies shared file URLs into native open, direct PDFKit import,
/// Pandoc/Pages import with save dialog, or unsupported format.
public enum IncomingFileClassifier {
    public static let nativeTextExtensions: Set<String> = [
        "md", "markdown", "mdown", "mdc", "prompt", "txt"
    ]

    public static let dialogImportFormats: Set<DocumentFormat> = [
        .docx, .pages, .html, .rtf
    ]

    public static func classify(fileURL: URL, isStagedCopy: Bool = false) -> IncomingFileRoute {
        let ext = fileURL.pathExtension.lowercased()
        let filename = fileURL.lastPathComponent

        if nativeTextExtensions.contains(ext) {
            if isStagedCopy || isEphemeralStagingPath(fileURL.path) {
                return .openNewDocumentFromFile(fileURL)
            }
            return .openExistingFile(fileURL)
        }

        if let format = DocumentFormat.fromFileExtension(ext) {
            if format == .pdf {
                return .importDirectlyViaPDFKit(fileURL)
            }
            if dialogImportFormats.contains(format) {
                return .importWithSaveDialog(fileURL, format)
            }
        }

        return .unsupported(fileExtension: ext, filename: filename)
    }

    /// Detects paths inside AntiMark's own handoff folder, another sandboxed app's container `Data/tmp`,
    /// or macOS per-user ephemeral temp folders (`/var/folders/...`, `/private/var/folders/...`).
    public static func isEphemeralStagingPath(_ path: String) -> Bool {
        let normalized = URL(fileURLWithPath: path).standardizedFileURL.path
        if normalized.contains("/\(ShareHandoffStore.stagingDirectoryName)/") {
            return true
        }
        if normalized.contains("/Library/Containers/") && normalized.contains("/Data/tmp/") {
            return true
        }
        if normalized.hasPrefix("/var/folders/") || normalized.hasPrefix("/private/var/folders/") {
            return true
        }
        return false
    }
}

/// Errors emitted while validating or consuming a Share Extension handoff payload.
public enum ShareHandoffError: Error, Sendable, Equatable, LocalizedError {
    case invalidURL(String)
    case disallowedHandoffPath(String)
    case missingPayloadFile(String)
    case unreadablePayload(String)
    case unavailableAppGroup(String)

    public var errorDescription: String? {
        localizedDescription(isGerman: Self.prefersGermanLocale)
    }

    public func localizedDescription(isGerman: Bool) -> String {
        if isGerman {
            switch self {
            case .invalidURL(let url):
                return "Ungültige AntiMark-Share-URL: \(url)"
            case .disallowedHandoffPath(let path):
                return "Der Übergabepfad liegt außerhalb des erlaubten Staging-Verzeichnisses: \(path)"
            case .missingPayloadFile(let path):
                return "Die geteilte Übergabedatei wurde nicht gefunden: \(path)"
            case .unreadablePayload(let detail):
                return "Die geteilten Daten konnten nicht gelesen werden: \(detail)"
            case .unavailableAppGroup(let identifier):
                return "Der gemeinsame App-Group-Container (\(identifier)) ist nicht verfügbar."
            }
        }
        switch self {
        case .invalidURL(let url):
            return "Invalid AntiMark share URL: \(url)"
        case .disallowedHandoffPath(let path):
            return "The handoff path is outside the allowed staging directory: \(path)"
        case .missingPayloadFile(let path):
            return "The shared handoff file could not be found: \(path)"
        case .unreadablePayload(let detail):
            return "The shared payload could not be read: \(detail)"
        case .unavailableAppGroup(let identifier):
            return "The shared App Group container (\(identifier)) is unavailable."
        }
    }

    private static var prefersGermanLocale: Bool {
        for raw in Locale.preferredLanguages {
            let lower = raw.lowercased()
            if lower == "de" || lower.hasPrefix("de-") || lower.hasPrefix("de_") { return true }
            if lower == "en" || lower.hasPrefix("en-") || lower.hasPrefix("en_") { return false }
        }
        return false
    }
}

/// Sandbox- and ad-hoc-signing-compatible file handoff store between `AntiMarkShareExtension.appex`
/// and the unsandboxed main app (`AntiMark.app`).
///
/// The Share Extension writes payloads into its own sandbox `tmp/AntiMarkShareHandoff/` directory
/// and invokes `antimark://share?file=<path>`. The host app strictly validates that `<path>`
/// resolves inside an explicitly allowed staging root before reading and deleting it.
///
/// When a paid Apple Developer Team / App Group is configured later, only `defaultAllowedBaseDirectories`
/// and `writeDirectory` need to point to the App Group container URL.
public struct ShareHandoffStore: Sendable {
    public static let urlScheme = "antimark"
    public static let urlHost = "share"
    public static let fileQueryItemName = "file"
    public static let stagingDirectoryName = "AntiMarkShareHandoff"
    public static let extensionBundleIdentifier = "de.antimark.app.ShareExtension"
    /// Shared App Group identifier used by sandboxed iOS/iPadOS App & Share Extension (Team Q5T8G47UPB).
    public static let appGroupIdentifier = "group.de.antimark.shared"

    public let writeDirectory: URL
    public let allowedBaseDirectories: [URL]

    public init(
        writeDirectory: URL = ShareHandoffStore.defaultWriteDirectory,
        allowedBaseDirectories: [URL] = ShareHandoffStore.defaultAllowedBaseDirectories
    ) {
        self.writeDirectory = writeDirectory
        self.allowedBaseDirectories = allowedBaseDirectories
    }

    public static var defaultTemporaryStagingDirectory: URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(stagingDirectoryName, isDirectory: true)
    }

    /// Creates a `ShareHandoffStore` rooted strictly in the App Group container.
    /// Throws `ShareHandoffError.unavailableAppGroup` when the container cannot be resolved
    /// (preventing iOS Share Extensions from silently staging files into an unreachable private `tmp`).
    public static func requireAppGroup(
        _ identifier: String = ShareHandoffStore.appGroupIdentifier,
        containerURLProvider: (String) -> URL? = {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0)
        }
    ) throws -> ShareHandoffStore {
        guard let containerURL = containerURLProvider(identifier) else {
            throw ShareHandoffError.unavailableAppGroup(identifier)
        }
        let groupStaging = containerURL.appendingPathComponent(stagingDirectoryName, isDirectory: true)
        return ShareHandoffStore(
            writeDirectory: groupStaging,
            allowedBaseDirectories: [groupStaging]
        )
    }

    /// Creates a `ShareHandoffStore` rooted in an App Group container when available,
    /// falling back safely to temporary staging if the container cannot be resolved.
    public static func forAppGroup(
        _ identifier: String = ShareHandoffStore.appGroupIdentifier,
        containerURLProvider: (String) -> URL? = {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0)
        }
    ) -> ShareHandoffStore {
        if let containerURL = containerURLProvider(identifier) {
            let groupStaging = containerURL.appendingPathComponent(stagingDirectoryName, isDirectory: true)
            return ShareHandoffStore(
                writeDirectory: groupStaging,
                allowedBaseDirectories: [groupStaging, defaultTemporaryStagingDirectory]
            )
        }
        return ShareHandoffStore(
            writeDirectory: defaultTemporaryStagingDirectory,
            allowedBaseDirectories: [defaultTemporaryStagingDirectory]
        )
    }

    public static var defaultWriteDirectory: URL {
        #if os(macOS)
        return defaultTemporaryStagingDirectory
        #else
        return forAppGroup().writeDirectory
        #endif
    }

    public static var defaultAllowedBaseDirectories: [URL] {
        #if os(macOS)
        var dirs: [URL] = [defaultTemporaryStagingDirectory]
        let home = FileManager.default.homeDirectoryForCurrentUser
        let extensionContainerTmp = home
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Containers", isDirectory: true)
            .appendingPathComponent(extensionBundleIdentifier, isDirectory: true)
            .appendingPathComponent("Data", isDirectory: true)
            .appendingPathComponent("tmp", isDirectory: true)
            .appendingPathComponent(stagingDirectoryName, isDirectory: true)
        dirs.append(extensionContainerTmp)
        return dirs
        #else
        return forAppGroup().allowedBaseDirectories
        #endif
    }

    /// Writes `payload` atomically as `<id>.json` inside `writeDirectory` and returns its file URL.
    public func writePayload(_ payload: ShareHandoffPayload) throws -> URL {
        try FileManager.default.createDirectory(at: writeDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(payload)
        let destination = writeDirectory.appendingPathComponent("\(payload.id).json", isDirectory: false)
        try data.write(to: destination, options: .atomic)
        return destination
    }

    /// Copies an ephemeral or sandbox-scoped source file into a dedicated staging subfolder
    /// so the main app can still read it after the Share Extension completes.
    public func stageFileCopy(from sourceURL: URL, payloadID: String, preferredFilename: String? = nil) throws -> URL {
        let folder = writeDirectory.appendingPathComponent("\(payloadID)-files", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let filename = (preferredFilename?.isEmpty == false ? preferredFilename! : sourceURL.lastPathComponent)
        let destination = folder.appendingPathComponent(filename, isDirectory: false)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: sourceURL, to: destination)
        return destination
    }

    /// Writes raw data (e.g. a non-file PDF or HTML representation provided by a macOS app)
    /// into a dedicated staging subfolder so the host app can import it cleanly.
    public func stageFileData(_ data: Data, filename: String, payloadID: String) throws -> URL {
        let folder = writeDirectory.appendingPathComponent("\(payloadID)-files", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let safeFilename = filename.isEmpty ? "SharedFile" : filename
        let destination = folder.appendingPathComponent(safeFilename, isDirectory: false)
        try data.write(to: destination, options: .atomic)
        return destination
    }

    /// Builds `antimark://share?file=<standardized-path>` for opening the host app via LaunchServices.
    public func makeHandoffURL(for payloadFileURL: URL) -> URL? {
        var components = URLComponents()
        components.scheme = Self.urlScheme
        components.host = Self.urlHost
        components.queryItems = [
            URLQueryItem(name: Self.fileQueryItemName, value: payloadFileURL.standardizedFileURL.path)
        ]
        return components.url
    }

    /// Validates an incoming `antimark://share?file=...` URL and verifies the resolved path stays
    /// strictly inside one of `allowedBaseDirectories` (blocking path traversal and foreign paths).
    public func resolveHandoffFileURL(from incomingURL: URL) throws -> URL {
        guard let components = URLComponents(url: incomingURL, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == Self.urlScheme,
              components.host?.lowercased() == Self.urlHost,
              let rawPath = components.queryItems?.first(where: { $0.name == Self.fileQueryItemName })?.value,
              !rawPath.isEmpty
        else {
            throw ShareHandoffError.invalidURL(incomingURL.absoluteString)
        }

        // Reject raw traversal segments up front before filesystem resolution.
        if rawPath.split(separator: "/").contains("..") {
            throw ShareHandoffError.disallowedHandoffPath(rawPath)
        }

        let candidate = URL(fileURLWithPath: rawPath).standardizedFileURL.resolvingSymlinksInPath()
        guard candidate.pathExtension.lowercased() == "json" else {
            throw ShareHandoffError.disallowedHandoffPath(rawPath)
        }

        let candidatePath = candidate.path
        let isAllowed = allowedBaseDirectories.contains { baseDir in
            let canonicalBase = canonicalPathForDirectory(baseDir)
            return candidatePath.hasPrefix(canonicalBase + "/")
        }

        guard isAllowed else {
            throw ShareHandoffError.disallowedHandoffPath(rawPath)
        }
        return candidate
    }

    /// Validates, reads, decodes, and immediately removes the handoff JSON file.
    public func consumePayload(from incomingURL: URL) throws -> ShareHandoffPayload {
        let fileURL = try resolveHandoffFileURL(from: incomingURL)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw ShareHandoffError.missingPayloadFile(fileURL.path)
        }

        defer {
            try? FileManager.default.removeItem(at: fileURL)
        }

        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            throw ShareHandoffError.unreadablePayload(error.localizedDescription)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(ShareHandoffPayload.self, from: data)
        } catch {
            throw ShareHandoffError.unreadablePayload(error.localizedDescription)
        }
    }

    /// Removes a staged file copy after the host app finishes reading/importing it.
    public func cleanupStagedCopyIfNeeded(for payload: ShareHandoffPayload) {
        guard payload.isStagedFileCopy, let fileURL = payload.resolvedFileURL else { return }
        let candidate = fileURL.standardizedFileURL.resolvingSymlinksInPath()
        let isAllowed = allowedBaseDirectories.contains { baseDir in
            let canonicalBase = canonicalPathForDirectory(baseDir)
            return candidate.path.hasPrefix(canonicalBase + "/")
        }
        guard isAllowed else { return }
        try? FileManager.default.removeItem(at: candidate)
        let parent = candidate.deletingLastPathComponent()
        if parent.lastPathComponent == "\(payload.id)-files" {
            try? FileManager.default.removeItem(at: parent)
        }
    }

    /// Purges abandoned handoff JSON/file entries older than `interval`.
    @discardableResult
    public func purgeStaleFiles(olderThan interval: TimeInterval = 3600, now: Date = Date()) -> Int {
        var removed = 0
        for dir in allowedBaseDirectories {
            guard let items = try? FileManager.default.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for item in items {
                let values = try? item.resourceValues(forKeys: [.contentModificationDateKey])
                let modDate = values?.contentModificationDate ?? .distantPast
                if now.timeIntervalSince(modDate) >= interval {
                    if (try? FileManager.default.removeItem(at: item)) != nil {
                        removed += 1
                    }
                }
            }
        }
        return removed
    }

    private func canonicalPathForDirectory(_ url: URL) -> String {
        // Resolve symlinks on the existing ancestor prefix so `/var` and `/private/var` match
        // even if the leaf `AntiMarkShareHandoff` folder has not been created yet.
        let standardized = url.standardizedFileURL
        if FileManager.default.fileExists(atPath: standardized.path) {
            return standardized.resolvingSymlinksInPath().path
        }
        let parent = standardized.deletingLastPathComponent()
        let leaf = standardized.lastPathComponent
        if parent.path != standardized.path {
            let resolvedParent = canonicalPathForDirectory(parent)
            return URL(fileURLWithPath: resolvedParent).appendingPathComponent(leaf).path
        }
        return standardized.path
    }
}

/// Manages temporary staging files created for outgoing macOS Share Sheet actions
/// (`.md` for unsaved documents, `.pdf`, `.docx`, `.pages`, `.xml`).
///
/// Crucially, staged files are **never deleted immediately** after `NSSharingService` reports
/// handoff completion, because asynchronous macOS receivers (Mail, AirDrop, Notes, Messages)
/// continue reading shared file URLs after the picker closes. Only explicitly cancelled sessions
/// and stale sessions older than `maxAge` are removed.
public struct OutgoingShareStagingStore: Sendable {
    public static let stagingDirectoryName = "AntiMarkOutgoingShare"
    public static let defaultMaxAge: TimeInterval = 24 * 60 * 60

    public struct StagedSession: Sendable, Equatable {
        public let sessionDirectoryURL: URL
        public let fileURL: URL

        public init(sessionDirectoryURL: URL, fileURL: URL) {
            self.sessionDirectoryURL = sessionDirectoryURL
            self.fileURL = fileURL
        }
    }

    public let rootDirectory: URL

    public init(rootDirectory: URL = OutgoingShareStagingStore.defaultRootDirectory) {
        self.rootDirectory = rootDirectory
    }

    public static var defaultRootDirectory: URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(stagingDirectoryName, isDirectory: true)
    }

    /// Creates an isolated `<root>/<UUID>/<filename>` staging path for one outgoing share invocation.
    public func createSession(filename: String) throws -> StagedSession {
        let sessionDir = rootDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: sessionDir, withIntermediateDirectories: true)
        let safeFilename = filename.isEmpty ? "Untitled.md" : filename
        let fileURL = sessionDir.appendingPathComponent(safeFilename, isDirectory: false)
        return StagedSession(sessionDirectoryURL: sessionDir, fileURL: fileURL)
    }

    /// Deletes a staged session immediately (to be called ONLY when the user cancels the picker
    /// or when artifact generation fails before any sharing service receives the URL).
    public func cancelSession(_ session: StagedSession) {
        try? FileManager.default.removeItem(at: session.sessionDirectoryURL)
    }

    /// Removes expired staging sessions older than `maxAge`.
    @discardableResult
    public func purgeStaleSessions(
        olderThan maxAge: TimeInterval = OutgoingShareStagingStore.defaultMaxAge,
        now: Date = Date()
    ) -> Int {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: rootDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }

        var removed = 0
        for entry in entries {
            let values = try? entry.resourceValues(forKeys: [.contentModificationDateKey])
            let modDate = values?.contentModificationDate ?? .distantPast
            if now.timeIntervalSince(modDate) >= maxAge {
                if (try? FileManager.default.removeItem(at: entry)) != nil {
                    removed += 1
                }
            }
        }
        return removed
    }
}

#if os(macOS)
/// Resolves the user's local macOS iCloud Drive folder (`~/Library/Mobile Documents/com~apple~CloudDocs`)
/// with a deterministic fallback to a local directory when iCloud Drive is unavailable or signed out.
public struct ICloudDriveLocator: Sendable {
    public enum Resolution: Sendable, Equatable {
        case available(URL)
        case unavailable(fallbackDirectory: URL)

        public var directoryURL: URL {
            switch self {
            case .available(let url): return url
            case .unavailable(let fallback): return fallback
            }
        }

        public var isICloudAvailable: Bool {
            if case .available = self { return true }
            return false
        }
    }

    public static func defaultICloudDriveURL(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        homeDirectory
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Mobile Documents", isDirectory: true)
            .appendingPathComponent("com~apple~CloudDocs", isDirectory: true)
    }

    public static func defaultLocalFallbackURL(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        let docs = homeDirectory.appendingPathComponent("Documents", isDirectory: true)
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: docs.path, isDirectory: &isDir), isDir.boolValue {
            return docs
        }
        return homeDirectory
    }

    /// Checks whether `iCloudDriveURL` exists as a readable directory; otherwise returns `.unavailable`
    /// with a valid local fallback directory so `NSSavePanel` never targets a missing folder.
    public static func resolveDirectory(
        iCloudDriveURL: URL? = nil,
        fallbackDirectoryURL: URL? = nil,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> Resolution {
        let candidate = iCloudDriveURL ?? defaultICloudDriveURL(homeDirectory: homeDirectory)
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isDir), isDir.boolValue {
            return .available(candidate)
        }

        if let fallbackDirectoryURL {
            var fallbackIsDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: fallbackDirectoryURL.path, isDirectory: &fallbackIsDir),
               fallbackIsDir.boolValue {
                return .unavailable(fallbackDirectory: fallbackDirectoryURL)
            }
        }

        return .unavailable(fallbackDirectory: defaultLocalFallbackURL(homeDirectory: homeDirectory))
    }
}
#endif

