#if os(macOS)
import Darwin
#endif
import Foundation

/// Resolved local Apple Pages application metadata.
public struct PagesInstallation: Sendable, Equatable {
    public let bundleIdentifier: String
    public let appURL: URL
    public let displayName: String

    public init(bundleIdentifier: String, appURL: URL, displayName: String) {
        self.bundleIdentifier = bundleIdentifier
        self.appURL = appURL
        self.displayName = displayName
    }
}

/// Discovers Apple Pages installations across macOS versions (Pages 16 Creator Studio `com.apple.Pages`
/// and classic Pages 14.x `com.apple.iWork.Pages`) without requiring AppKit.
public enum PagesLocator {
    public static let toolName = "Apple Pages"
    public static let knownBundleIdentifiers: [String] = [
        "com.apple.Pages",
        "com.apple.iWork.Pages"
    ]

    public static var defaultSearchPaths: [String] {
        let home = NSHomeDirectory()
        return [
            "/Applications/Pages Creator Studio.app",
            "/Applications/Pages.app",
            "/System/Applications/Pages.app",
            "\(home)/Applications/Pages Creator Studio.app",
            "\(home)/Applications/Pages.app"
        ]
    }

    public static func resolveInstallation(
        searchPaths: [String] = defaultSearchPaths
    ) -> PagesInstallation? {
        let fm = FileManager.default
        for rawPath in searchPaths {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: rawPath, isDirectory: &isDir), isDir.boolValue else {
                continue
            }
            let appURL = URL(fileURLWithPath: rawPath, isDirectory: true)
            let plistURL = appURL.appendingPathComponent("Contents/Info.plist")

            var bundleID: String?
            var displayName: String?

            if let data = try? Data(contentsOf: plistURL),
               let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
                bundleID = plist["CFBundleIdentifier"] as? String
                displayName = (plist["CFBundleDisplayName"] as? String)
                    ?? (plist["CFBundleName"] as? String)
            }

            guard let resolvedBundleID = bundleID,
                  isValidBundleIdentifier(resolvedBundleID) else {
                continue
            }
            let resolvedName = displayName ?? appURL.deletingPathExtension().lastPathComponent
            return PagesInstallation(
                bundleIdentifier: resolvedBundleID,
                appURL: appURL,
                displayName: resolvedName
            )
        }
        return nil
    }

    /// Ensures bundle identifiers interpolated into AppleScript `tell application id "..."`
    /// only contain strict reverse-DNS identifier characters.
    static func isValidBundleIdentifier(_ value: String) -> Bool {
        guard !value.isEmpty else { return false }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-_")
        return value.unicodeScalars.allSatisfy { allowed.contains($0) }
    }
}

/// Validates `.pages` container structure before launching Apple Pages so corrupt dummy files
/// and password-protected iWork packages fail fast with clear errors instead of blocking Pages UI.
public enum PagesFileValidator {
    private static let zipMagic = Data([0x50, 0x4B, 0x03, 0x04])

    public static func validateReadablePagesDocument(at url: URL) throws {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            throw AdapterError.unreadableFile(url)
        }

        if isDirectory.boolValue {
            // Legacy/package-format `.pages` bundle directory
            let encryptedFile = url.appendingPathComponent("encrypted")
            if fm.fileExists(atPath: encryptedFile.path) {
                throw AdapterError.passwordProtected(url)
            }
            let validMarkers = ["Index", "index.xml", "Index.zip", "Metadata", "Data"]
            let hasMarker = validMarkers.contains { fm.fileExists(atPath: url.appendingPathComponent($0).path) }
            guard hasMarker else {
                throw AdapterError.unreadableFile(url)
            }
            if containsEncryptedMarkerInPackage(at: url) {
                throw AdapterError.passwordProtected(url)
            }
            return
        }

        // Single-file `.pages` document (ZIP archive starting with PK\x03\x04)
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        let header = try handle.read(upToCount: 4) ?? Data()
        guard header == zipMagic else {
            throw AdapterError.unreadableFile(url)
        }

        // Inspect ZIP contents for iWork structure and password-protection markers
        let fileData = try Data(contentsOf: url, options: .mappedIfSafe)
        let hasIWorkEntry =
            fileData.range(of: Data("Index/".utf8)) != nil
            || fileData.range(of: Data("Index.zip".utf8)) != nil
            || fileData.range(of: Data("index.xml".utf8)) != nil
            || fileData.range(of: Data("Metadata/".utf8)) != nil

        guard hasIWorkEntry else {
            throw AdapterError.unreadableFile(url)
        }

        // Encrypted iWork archives contain an encrypted payload marker / crypto header
        if fileData.range(of: Data("SFUCrypto".utf8)) != nil
            || fileData.range(of: Data("com.apple.iwork.encrypted".utf8)) != nil
            || fileData.range(of: Data("IWACrypto".utf8)) != nil {
            throw AdapterError.passwordProtected(url)
        }
    }

    private static func containsEncryptedMarkerInPackage(at dirURL: URL) -> Bool {
        let propsURL = dirURL.appendingPathComponent("Metadata/Properties.plist")
        if let data = try? Data(contentsOf: propsURL),
           let text = String(data: data, encoding: .utf8),
           text.localizedCaseInsensitiveContains("encrypted") {
            return true
        }
        return false
    }
}

#if os(macOS)
/// Thread-safe data accumulator for draining child process stdout/stderr pipes without deadlocks.
private final class LockedDataBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func set(_ newData: Data) {
        lock.lock()
        data = newData
        lock.unlock()
    }

    func get() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return data
    }
}

/// Runs `osascript` scripts with strict `argv` parameter passing (no shell or script-source
/// path interpolation), hard process timeouts, deterministic process cleanup, and TCC `-1743` detection.
public struct OSAScriptRunner: Sendable {
    public static let defaultExecutablePath = "/usr/bin/osascript"
    public static let defaultTimeoutSeconds: TimeInterval = 30

    public let executablePath: String
    public let timeoutSeconds: TimeInterval

    public init(
        executablePath: String = OSAScriptRunner.defaultExecutablePath,
        timeoutSeconds: TimeInterval = OSAScriptRunner.defaultTimeoutSeconds
    ) {
        self.executablePath = executablePath
        self.timeoutSeconds = timeoutSeconds
    }

    public func isAvailable() -> Bool {
        FileManager.default.isExecutableFile(atPath: executablePath)
    }

    public func run(
        scriptSource: String,
        arguments: [String],
        targetAppName: String,
        sourceFileForErrors: URL? = nil
    ) throws {
        guard isAvailable() else {
            throw AdapterError.toolUnavailable("osascript")
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("antimark-osa-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let scriptURL = tempDir.appendingPathComponent("bridge.applescript")
        try Data(scriptSource.utf8).write(to: scriptURL, options: .atomic)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = [scriptURL.path] + arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let stderrBuffer = LockedDataBuffer()
        let stdoutBuffer = LockedDataBuffer()
        let pipeGroup = DispatchGroup()
        let exitSemaphore = DispatchSemaphore(value: 0)

        process.terminationHandler = { _ in
            exitSemaphore.signal()
        }

        try process.run()

        // Drain pipes asynchronously to prevent 64KB buffer deadlocks (use .userInitiated to avoid QoS inversion)
        pipeGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            stdoutBuffer.set(stdoutPipe.fileHandleForReading.readDataToEndOfFile())
            pipeGroup.leave()
        }
        pipeGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            stderrBuffer.set(stderrPipe.fileHandleForReading.readDataToEndOfFile())
            pipeGroup.leave()
        }

        let waitResult = exitSemaphore.wait(timeout: .now() + timeoutSeconds)
        if waitResult == .timedOut {
            process.terminate()
            let graceResult = exitSemaphore.wait(timeout: .now() + 0.35)
            if graceResult == .timedOut, process.processIdentifier > 0 {
                Darwin.kill(process.processIdentifier, SIGKILL)
                _ = exitSemaphore.wait(timeout: .now() + 0.5)
            }
            _ = pipeGroup.wait(timeout: .now() + 0.5)
            throw AdapterError.timedOut(
                tool: "osascript",
                seconds: max(1, Int(ceil(timeoutSeconds)))
            )
        }

        _ = pipeGroup.wait(timeout: .now() + 2.0)

        guard process.terminationStatus == 0 else {
            let stderr = String(data: stderrBuffer.get(), encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let lower = stderr.lowercased()

            if lower.contains("-1743")
                || lower.contains("not authorized to send apple events")
                || lower.contains("not permitted to send apple events")
                || lower.contains("erraeeventnotpermitted") {
                throw AdapterError.automationPermissionDenied(app: targetAppName)
            }
            if let sourceFileForErrors,
               lower.contains("password")
                || lower.contains("passwort")
                || lower.contains("encrypted")
                || lower.contains("passphrase") {
                throw AdapterError.passwordProtected(sourceFileForErrors)
            }

            throw AdapterError.processFailed(
                tool: "osascript",
                exitCode: process.terminationStatus,
                stderr: stderr
            )
        }
    }
}

/// Builds AppleScripts targeting the resolved Pages bundle identifier while passing all file paths
/// strictly via `argv` (zero string-escaping exposure for spaces, quotes, ampersands, or umlauts).
///
/// Important Apple Pages 16 (Creator Studio) compatibility details:
/// 1. Input paths must be coerced via `(POSIX file ...) as alias` *outside* the `tell` block so macOS
///    attaches a Sandbox read extension token for sandboxed Pages.
/// 2. Pages 16's `open` command returns a malformed specifier (`«class     » id "..."`) that causes
///    `save` (-1708) or `export` (Foundation crash) to fail. We therefore ignore `open`'s return value
///    and locate the newly opened document by diffing document IDs (`first document whose id is ...`).
/// 3. Pages 16 registers an opened document in `every document` before its window (`id = -1`,
///    `visible = false`), pages, body text, and any non-blocking import warning panels (e.g. stripped
///    `file://` links when importing `.docx`) have finished settling. Moreover, on a cold launch
///    (`wasRunning == false`), macOS Window Restoration may asynchronously reopen previously open
///    user documents *after* `run` returns. Both scripts therefore:
///    - never fall back to `document 1` and never match arbitrary newly appeared documents by ID diff alone,
///    - identify the exact target document strictly by unique staging filename stem (DOCX → Pages) or
///      canonical POSIX file path (Pages → DOCX),
///    - wait until the target document is genuinely loaded (`pages`, `body text`, realized window ID),
///    - close only newly spawned non-document warning windows and strictly our own `targetDocID`
///      (never touching pre-existing or macOS-restored user documents/windows),
///    - verify output file creation and retry `close ... saving no` until our document has actually
///      disappeared from `every document`, and
///    - wait for Pages to terminate after `quit` (when Pages was not previously running and 0 documents remain).
enum PagesAppleScripts {
    private static func sharedHelperHandlers(bundleIdentifier: String) -> String {
        """
        on waitForDocumentReady(targetDocID)
            set docReadyStreak to 0
            repeat 40 times
                set docReady to false
                set winReady to false
                tell application id "\(bundleIdentifier)"
                    try
                        if (id of every document) contains targetDocID then
                            set targetDoc to first document whose id is targetDocID
                            set pageCount to count of pages of targetDoc
                            if pageCount > 0 then
                                set hasBody to false
                                try
                                    set hasBody to (document body of targetDoc)
                                end try
                                if hasBody then
                                    set bodyLen to length of (body text of targetDoc as text)
                                    if bodyLen >= 0 then set docReady to true
                                else
                                    set docReady to true
                                end if
                            end if
                            if docReady then
                                repeat with w in every window
                                    try
                                        if ((id of document of w) as text) is targetDocID then
                                            if (id of w) > 0 then
                                                set winReady to true
                                                exit repeat
                                            end if
                                        end if
                                    end try
                                end repeat
                            end if
                        end if
                    end try
                end tell
                if docReady and winReady then
                    delay 0.2
                    return true
                end if
                if docReady then
                    set docReadyStreak to docReadyStreak + 1
                    if docReadyStreak >= 10 then
                        delay 0.2
                        return true
                    end if
                end if
                delay 0.15
            end repeat
            return (docReadyStreak > 0)
        end waitForDocumentReady

        on closeNewWarningWindows(beforeWinIDs)
            tell application id "\(bundleIdentifier)"
                try
                    set curWins to every window
                    repeat with w in curWins
                        try
                            set wid to id of w
                            if beforeWinIDs does not contain wid then
                                -- Only close non-document auxiliary/warning windows (never touch document windows)
                                set hasDocument to false
                                try
                                    set docIDCheck to (id of document of w) as text
                                    if docIDCheck is not "" then set hasDocument to true
                                end try
                                if not hasDocument then
                                    try
                                        close w
                                    end try
                                end if
                            end if
                        end try
                    end repeat
                end try
            end tell
        end closeNewWarningWindows

        on cleanupOpenedArtifacts(beforeWinIDs, targetDocID, expectedStem, openedByScript)
            if openedByScript then
                repeat 25 times
                    my closeNewWarningWindows(beforeWinIDs)
                    set stillHasTarget to false
                    tell application id "\(bundleIdentifier)"
                        try
                            set curDocs to every document
                            repeat with cand in curDocs
                                try
                                    set cid to (id of cand) as text
                                    set cname to ""
                                    try
                                        set cname to (name of cand) as text
                                    end try
                                    set matchesTarget to (targetDocID is not "" and cid is targetDocID)
                                    set matchesStem to (expectedStem is not "" and cname starts with expectedStem)
                                    if matchesTarget or matchesStem then
                                        set stillHasTarget to true
                                        try
                                            close cand saving no
                                        end try
                                    end if
                                end try
                            end repeat
                        end try
                    end tell
                    if not stillHasTarget then exit repeat
                    delay 0.2
                end repeat
            end if

            my closeNewWarningWindows(beforeWinIDs)
        end cleanupOpenedArtifacts

        on waitForFileExists(targetPosix)
            repeat 25 times
                try
                    set checkAlias to (POSIX file targetPosix) as alias
                    return true
                end try
                delay 0.2
            end repeat
            return false
        end waitForFileExists

        on quitIfClean(wasRunning)
            if not wasRunning then
                set didQuit to false
                try
                    tell application id "\(bundleIdentifier)"
                        set remainingDocs to {}
                        try
                            set remainingDocs to every document
                        end try
                        if (count of remainingDocs) is 0 then
                            quit
                            set didQuit to true
                        end if
                    end tell
                end try
                if didQuit then
                    repeat 25 times
                        if not (application id "\(bundleIdentifier)" is running) then exit repeat
                        delay 0.2
                    end repeat
                end if
            end if
        end quitIfClean
        """
    }

    static func exportDocxToPages(bundleIdentifier: String) -> String {
        """
        on run argv
            set inputPosix to item 2 of argv
            set outputPosix to item 3 of argv
            set expectedStem to item 4 of argv
            set inFile to (POSIX file inputPosix) as alias
            set outFile to POSIX file outputPosix
            set wasRunning to (application id "\(bundleIdentifier)" is running)
            set beforeWinIDs to {}
            set targetDocID to ""
            set errText to ""
            set errCode to 0

            try
                tell application id "\(bundleIdentifier)"
                    if not wasRunning then
                        run
                        delay 0.5
                    end if
                    try
                        set beforeWinIDs to (id of every window)
                    on error
                        set beforeWinIDs to {}
                    end try

                    open inFile

                    -- Match strictly by our unique staging filename stem (immune to macOS Window Restoration)
                    repeat 60 times
                        try
                            set curDocs to every document
                            repeat with cand in curDocs
                                try
                                    set cname to (name of cand) as text
                                    if cname starts with expectedStem then
                                        set targetDocID to (id of cand) as text
                                        exit repeat
                                    end if
                                end try
                            end repeat
                        end try
                        if targetDocID is not "" then exit repeat
                        delay 0.2
                    end repeat
                end tell

                if targetDocID is "" then
                    error "Apple Pages did not open the staged DOCX document in time." number -1712
                end if

                set isReady to my waitForDocumentReady(targetDocID)
                if not isReady then
                    error "Apple Pages opened the staged DOCX document, but it did not finish loading in time." number -1712
                end if

                my closeNewWarningWindows(beforeWinIDs)

                tell application id "\(bundleIdentifier)"
                    set targetDoc to first document whose id is targetDocID
                    save targetDoc in outFile
                end tell

                my waitForFileExists(outputPosix)
                my cleanupOpenedArtifacts(beforeWinIDs, targetDocID, expectedStem, true)
                set targetDocID to ""
            on error eMsg number eNum
                set errText to eMsg
                set errCode to eNum
                try
                    my cleanupOpenedArtifacts(beforeWinIDs, targetDocID, expectedStem, true)
                end try
            end try

            my quitIfClean(wasRunning)

            if errCode is not 0 then
                error errText number errCode
            end if
        end run

        \(sharedHelperHandlers(bundleIdentifier: bundleIdentifier))
        """
    }

    static func exportPagesToDocx(bundleIdentifier: String) -> String {
        """
        on run argv
            set inputPosix to item 2 of argv
            set outputPosix to item 3 of argv
            set inFile to (POSIX file inputPosix) as alias
            set inCanonicalPosix to POSIX path of inFile
            set outFile to POSIX file outputPosix
            set wasRunning to (application id "\(bundleIdentifier)" is running)
            set beforeWinIDs to {}
            set targetDocID to ""
            set openedByScript to false
            set errText to ""
            set errCode to 0

            try
                tell application id "\(bundleIdentifier)"
                    if not wasRunning then
                        run
                        delay 0.5
                    end if
                    try
                        set beforeWinIDs to (id of every window)
                    on error
                        set beforeWinIDs to {}
                    end try

                    -- Reuse document if the exact target .pages file is already open (never close it afterwards)
                    try
                        repeat with cand in every document
                            try
                                set candFile to file of cand
                                if candFile is not missing value then
                                    set candPosix to ""
                                    try
                                        set candPosix to POSIX path of (candFile as alias)
                                    on error
                                        set candPosix to POSIX path of candFile
                                    end try
                                    if candPosix is inCanonicalPosix then
                                        set targetDocID to (id of cand) as text
                                        exit repeat
                                    end if
                                end if
                            end try
                        end repeat
                    end try

                    if targetDocID is "" then
                        set openedByScript to true
                        open inFile

                        -- Match strictly by canonical file path (immune to macOS Window Restoration)
                        repeat 60 times
                            try
                                set curDocs to every document
                                repeat with cand in curDocs
                                    try
                                        set candFile to file of cand
                                        if candFile is not missing value then
                                            set candPosix to ""
                                            try
                                                set candPosix to POSIX path of (candFile as alias)
                                            on error
                                                set candPosix to POSIX path of candFile
                                            end try
                                            if candPosix is inCanonicalPosix then
                                                set targetDocID to (id of cand) as text
                                                exit repeat
                                            end if
                                        end if
                                    end try
                                end repeat
                            end try
                            if targetDocID is not "" then exit repeat
                            delay 0.2
                        end repeat
                    end if
                end tell

                if targetDocID is "" then
                    error "Apple Pages did not open the Pages document in time." number -1712
                end if

                set isReady to my waitForDocumentReady(targetDocID)
                if not isReady then
                    error "Apple Pages opened the Pages document, but it did not finish loading in time." number -1712
                end if

                my closeNewWarningWindows(beforeWinIDs)

                tell application id "\(bundleIdentifier)"
                    set targetDoc to first document whose id is targetDocID
                    export targetDoc to outFile as Microsoft Word
                end tell

                my waitForFileExists(outputPosix)
                my cleanupOpenedArtifacts(beforeWinIDs, targetDocID, "", openedByScript)
                set targetDocID to ""
            on error eMsg number eNum
                set errText to eMsg
                set errCode to eNum
                try
                    my cleanupOpenedArtifacts(beforeWinIDs, targetDocID, "", openedByScript)
                end try
            end try

            my quitIfClean(wasRunning)

            if errCode is not 0 then
                error errText number errCode
            end if
        end run

        \(sharedHelperHandlers(bundleIdentifier: bundleIdentifier))
        """
    }
}

/// Exports Markdown to native Apple Pages (`.pages`) via a two-stage pipeline:
/// `Markdown → temporary DOCX (PandocExportAdapter) → native .pages (Apple Pages via osascript)`.
public struct PagesExportAdapter: DocumentExportAdapter {
    public let identifier = "de.antimark.adapter.pages.export"
    public let supportedFormats: [DocumentFormat] = [.pages]

    public let pandocExporter: PandocExportAdapter
    public let pagesSearchPaths: [String]
    public let scriptRunner: OSAScriptRunner

    public init(
        pandocExporter: PandocExportAdapter = PandocExportAdapter(),
        pagesSearchPaths: [String] = PagesLocator.defaultSearchPaths,
        scriptRunner: OSAScriptRunner = OSAScriptRunner()
    ) {
        self.pandocExporter = pandocExporter
        self.pagesSearchPaths = pagesSearchPaths
        self.scriptRunner = scriptRunner
    }

    public func resolvedPagesInstallation() -> PagesInstallation? {
        PagesLocator.resolveInstallation(searchPaths: pagesSearchPaths)
    }

    public func isAvailable() -> Bool {
        pandocExporter.isAvailable() && resolvedPagesInstallation() != nil && scriptRunner.isAvailable()
    }

    public func export(_ request: DocumentExportRequest) throws {
        guard request.format == .pages else {
            throw AdapterError.unsupportedFormat(request.format)
        }
        guard pandocExporter.isAvailable() else {
            throw AdapterError.toolUnavailable("pandoc")
        }
        guard let installation = resolvedPagesInstallation() else {
            throw AdapterError.toolUnavailable(PagesLocator.toolName)
        }

        let fm = FileManager.default
        let destDir = request.destinationURL.deletingLastPathComponent().standardizedFileURL
        try fm.createDirectory(at: destDir, withIntermediateDirectories: true)

        // 1. Copy sibling Attachments/ folder if requested so exported file:// links point to the destination copy
        var copiedAttachmentsCount = 0
        if request.copyAttachments {
            copiedAttachmentsCount = try DocumentStore().copySiblingAttachments(
                from: request.sourceDocumentURL,
                to: request.destinationURL
            )
        }

        let destAttachmentsPath = destDir
            .appendingPathComponent(DocumentStore.appleNotesAttachmentsFolderName).path
        let effectiveLinkBaseDir: URL?
        if copiedAttachmentsCount > 0 || fm.fileExists(atPath: destAttachmentsPath) {
            effectiveLinkBaseDir = destDir
        } else {
            effectiveLinkBaseDir = request.sourceDocumentURL?.deletingLastPathComponent().standardizedFileURL
        }

        // 2. Stage temporary DOCX via PandocExportAdapter (including optional --reference-doc and image embedding)
        let stagingDir = fm.temporaryDirectory
            .appendingPathComponent("antimark-pages-export-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stagingDir) }

        let stagingToken = UUID().uuidString.prefix(8)
        let stagingStem = "antimark-staging-\(stagingToken)"
        let tempDocxURL = stagingDir.appendingPathComponent("\(stagingStem).docx")
        try pandocExporter.export(DocumentExportRequest(
            markdown: request.markdown,
            sourceDocumentURL: request.sourceDocumentURL,
            destinationURL: tempDocxURL,
            format: .docx,
            referenceDocumentURL: request.referenceDocumentURL,
            embedResources: true,
            copyAttachments: false,
            linkBaseDirectoryURL: effectiveLinkBaseDir
        ))

        // 3. Convert staged DOCX to native .pages via Apple Pages (`osascript`)
        // Remove any pre-existing target file first so Apple Pages can save cleanly without overwrite dialogs
        if fm.fileExists(atPath: request.destinationURL.path) {
            try fm.removeItem(at: request.destinationURL)
        }

        let script = PagesAppleScripts.exportDocxToPages(bundleIdentifier: installation.bundleIdentifier)
        try scriptRunner.run(
            scriptSource: script,
            arguments: [
                installation.bundleIdentifier,
                tempDocxURL.path,
                request.destinationURL.path,
                stagingStem
            ],
            targetAppName: installation.displayName
        )

        guard fm.fileExists(atPath: request.destinationURL.path) else {
            throw AdapterError.processFailed(
                tool: installation.displayName,
                exitCode: 1,
                stderr: "Apple Pages completed without creating '\(request.destinationURL.lastPathComponent)'."
            )
        }
    }

    public func exportAsync(_ request: DocumentExportRequest) async throws {
        try await Task.detached(priority: .userInitiated) {
            try self.export(request)
        }.value
    }
}

/// Imports native Apple Pages (`.pages`) documents into clean GFM Markdown via a two-stage pipeline:
/// `.pages → temporary DOCX (Apple Pages via osascript) → Markdown + Attachments/ (PandocImportAdapter)`.
public struct PagesImportAdapter: DocumentImportAdapter {
    public let identifier = "de.antimark.adapter.pages.import"
    public let supportedFormats: [DocumentFormat] = [.pages]

    public let pandocImporter: PandocImportAdapter
    public let pagesSearchPaths: [String]
    public let scriptRunner: OSAScriptRunner
    public let validateContainerBeforeLaunch: Bool

    public init(
        pandocImporter: PandocImportAdapter = PandocImportAdapter(),
        pagesSearchPaths: [String] = PagesLocator.defaultSearchPaths,
        scriptRunner: OSAScriptRunner = OSAScriptRunner(),
        validateContainerBeforeLaunch: Bool = true
    ) {
        self.pandocImporter = pandocImporter
        self.pagesSearchPaths = pagesSearchPaths
        self.scriptRunner = scriptRunner
        self.validateContainerBeforeLaunch = validateContainerBeforeLaunch
    }

    public func resolvedPagesInstallation() -> PagesInstallation? {
        PagesLocator.resolveInstallation(searchPaths: pagesSearchPaths)
    }

    public func isAvailable() -> Bool {
        pandocImporter.isAvailable() && resolvedPagesInstallation() != nil && scriptRunner.isAvailable()
    }

    public func importDocument(_ request: DocumentImportRequest) throws -> DocumentImportResult {
        guard DocumentFormat.fromFileExtension(request.sourceURL.pathExtension) == .pages else {
            let unknown = DocumentFormat.custom(
                name: request.sourceURL.pathExtension.uppercased(),
                fileExtension: request.sourceURL.pathExtension
            )
            throw AdapterError.unsupportedFormat(unknown)
        }
        guard FileManager.default.fileExists(atPath: request.sourceURL.path) else {
            throw AdapterError.unreadableFile(request.sourceURL)
        }
        if validateContainerBeforeLaunch {
            try PagesFileValidator.validateReadablePagesDocument(at: request.sourceURL)
        }
        guard pandocImporter.isAvailable() else {
            throw AdapterError.toolUnavailable("pandoc")
        }
        guard let installation = resolvedPagesInstallation() else {
            throw AdapterError.toolUnavailable(PagesLocator.toolName)
        }

        let fm = FileManager.default
        let stagingDir = fm.temporaryDirectory
            .appendingPathComponent("antimark-pages-import-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stagingDir) }

        let tempDocxURL = stagingDir.appendingPathComponent("converted.docx")

        let script = PagesAppleScripts.exportPagesToDocx(bundleIdentifier: installation.bundleIdentifier)
        try scriptRunner.run(
            scriptSource: script,
            arguments: [
                installation.bundleIdentifier,
                request.sourceURL.path,
                tempDocxURL.path
            ],
            targetAppName: installation.displayName,
            sourceFileForErrors: request.sourceURL
        )

        guard fm.fileExists(atPath: tempDocxURL.path) else {
            throw AdapterError.processFailed(
                tool: installation.displayName,
                exitCode: 1,
                stderr: "Apple Pages did not produce intermediate DOCX for '\(request.sourceURL.lastPathComponent)'."
            )
        }

        return try pandocImporter.importDocument(DocumentImportRequest(
            sourceURL: tempDocxURL,
            destinationMarkdownURL: request.destinationMarkdownURL,
            extractMediaToAttachments: request.extractMediaToAttachments
        ))
    }

    public func importDocumentAsync(_ request: DocumentImportRequest) async throws -> DocumentImportResult {
        try await Task.detached(priority: .userInitiated) {
            try self.importDocument(request)
        }.value
    }
}
#endif
