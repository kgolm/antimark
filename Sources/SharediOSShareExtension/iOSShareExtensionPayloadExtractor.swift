import DocumentIO
import Foundation
import os
import UniformTypeIdentifiers

/// Extracts a structured `ShareHandoffPayload` from iOS/iPadOS `NSExtensionItem` attachments
/// in deterministic priority order (Local File URLs, Markdown, PDF data, HTML, Web URLs, Plain Text)
/// and stages them into the shared App Group (`group.de.antimark.shared`) via `ShareHandoffStore`.
@MainActor
public enum iOSShareExtensionPayloadExtractor {
    private static let markdownTypeIdentifier = "net.daringfireball.markdown"
    private static let logger = Logger(subsystem: "de.antimark.ios", category: "ShareExtension")

    /// Lists all unique UTI identifiers attached across `extensionItems` (for error diagnostics).
    public static func registeredTypeIdentifiers(in extensionItems: [NSExtensionItem]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for item in extensionItems {
            for provider in item.attachments ?? [] {
                for uti in provider.registeredTypeIdentifiers where seen.insert(uti).inserted {
                    result.append(uti)
                }
            }
        }
        return result
    }

    public static func extractPayload(
        from extensionItems: [NSExtensionItem],
        stagingStore: ShareHandoffStore = ShareHandoffStore.forAppGroup()
    ) async throws -> ShareHandoffPayload? {
        let providers = extensionItems.flatMap { $0.attachments ?? [] }
        let fallbackTitle = extensionItems
            .compactMap { $0.attributedTitle?.string }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        let fallbackExcerpt = extensionItems
            .compactMap { $0.attributedContentText?.string }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }

        // 1. Local File URL (Files app, Notes exports, Mail attachments, `.md`, `.mdc`, `.prompt`, `.txt`, `.pdf`)
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            if let fileURL = await loadURL(from: provider, typeIdentifier: UTType.fileURL.identifier),
               fileURL.isFileURL {
                return try stageIncomingFile(fileURL, stagingStore: stagingStore)
            }
        }

        // 2. Explicit Markdown payload (lossless raw bytes)
        for provider in providers where provider.hasItemConformingToTypeIdentifier(markdownTypeIdentifier) {
            if let markdown = await loadString(from: provider, typeIdentifier: markdownTypeIdentifier),
               !markdown.isEmpty {
                let effectiveTitle = fallbackTitle ?? normalizedSuggestedName(provider.suggestedName)
                return ShareHandoffPayload(kind: .markdown, text: markdown, title: effectiveTitle)
            }
        }

        // 3. Direct non-file PDF representation (stream via loadFileRepresentation + copyItem to stay well under iOS's 120 MB Share Extension Jetsam limit)
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier) {
            let payloadID = UUID().uuidString
            let baseName = sanitizeFilename(fallbackTitle ?? normalizedSuggestedName(provider.suggestedName) ?? "SharedDocument")
            let filename = baseName.lowercased().hasSuffix(".pdf") ? baseName : "\(baseName).pdf"

            if let stagedURL = try await stageFileRepresentation(
                from: provider,
                typeIdentifier: UTType.pdf.identifier,
                preferredFilename: filename,
                payloadID: payloadID,
                stagingStore: stagingStore
            ) {
                return ShareHandoffPayload(
                    id: payloadID,
                    kind: .fileURL,
                    filePath: stagedURL.path,
                    isStagedFileCopy: true,
                    originalFilename: filename
                )
            }

            if let pdfData = await loadData(from: provider, typeIdentifier: UTType.pdf.identifier),
               !pdfData.isEmpty {
                let stagedURL = try stagingStore.stageFileData(pdfData, filename: filename, payloadID: payloadID)
                return ShareHandoffPayload(
                    id: payloadID,
                    kind: .fileURL,
                    filePath: stagedURL.path,
                    isStagedFileCopy: true,
                    originalFilename: filename
                )
            }
        }

        // 4. Rich HTML
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.html.identifier) {
            if let html = await loadString(from: provider, typeIdentifier: UTType.html.identifier),
               !html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return ShareHandoffPayload(kind: .html, text: html, title: fallbackTitle)
            }
        }

        // 5. Web URL (Safari, browsers, Apple Notes iCloud URL with plain-text fallback priority)
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            if let url = await loadURL(from: provider, typeIdentifier: UTType.url.identifier) {
                if url.isFileURL {
                    return try stageIncomingFile(url, stagingStore: stagingStore)
                }
                var plainExcerpt = fallbackExcerpt
                if plainExcerpt == nil {
                    plainExcerpt = await loadFirstPlainText(from: providers)
                }
                if isAppleNotesICloudURL(url),
                   let plainExcerpt,
                   !plainExcerpt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   plainExcerpt.trimmingCharacters(in: .whitespacesAndNewlines) != url.absoluteString {
                    return ShareHandoffPayload(kind: .plainText, text: plainExcerpt, title: fallbackTitle)
                }
                return ShareHandoffPayload(
                    kind: .webURL,
                    text: plainExcerpt,
                    urlString: url.absoluteString,
                    title: fallbackTitle
                )
            }
        }

        // 6. Plain Text
        if let plain = await loadFirstPlainText(from: providers), !plain.isEmpty {
            return ShareHandoffPayload(kind: .plainText, text: plain, title: fallbackTitle)
        }

        // 7. Fallback attributedContentText / attributedTitle
        if let fallbackExcerpt, !fallbackExcerpt.isEmpty {
            return ShareHandoffPayload(kind: .plainText, text: fallbackExcerpt, title: fallbackTitle)
        }
        if let fallbackTitle, !fallbackTitle.isEmpty {
            return ShareHandoffPayload(kind: .plainText, text: fallbackTitle)
        }

        logger.warning("No supported payload in iOS Share Extension")
        return nil
    }

    /// Writes `payload` into the shared App Group staging store, builds `antimark://share?file=...`,
    /// and invokes `openURL`. Cleans up both the JSON envelope and any staged file copy if writing or delivery fails.
    public static func writeAndDeliverPayload(
        _ payload: ShareHandoffPayload,
        stagingStore: ShareHandoffStore = ShareHandoffStore.forAppGroup(),
        openURL: @MainActor (URL) async throws -> Void
    ) async throws {
        var payloadFileURL: URL?
        do {
            let writtenURL = try stagingStore.writePayload(payload)
            payloadFileURL = writtenURL
            guard let handoffURL = stagingStore.makeHandoffURL(for: writtenURL) else {
                throw ShareHandoffError.invalidURL(writtenURL.path)
            }
            try await openURL(handoffURL)
        } catch {
            if let payloadFileURL {
                try? FileManager.default.removeItem(at: payloadFileURL)
            }
            stagingStore.cleanupStagedCopyIfNeeded(for: payload)
            throw error
        }
    }

    // MARK: - Helpers

    private static func stageIncomingFile(
        _ fileURL: URL,
        stagingStore: ShareHandoffStore
    ) throws -> ShareHandoffPayload {
        let didStartAccess = fileURL.startAccessingSecurityScopedResource()
        defer {
            if didStartAccess {
                fileURL.stopAccessingSecurityScopedResource()
            }
        }
        let payloadID = UUID().uuidString
        // Always stage a copy into the App Group container on iOS because the host app cannot read
        // security-scoped URLs belonging to the extension's transient sandbox.
        let copiedURL = try stagingStore.stageFileCopy(from: fileURL, payloadID: payloadID)
        return ShareHandoffPayload(
            id: payloadID,
            kind: .fileURL,
            filePath: copiedURL.path,
            isStagedFileCopy: true,
            originalFilename: fileURL.lastPathComponent
        )
    }

    private static func normalizedSuggestedName(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return (trimmed as NSString).deletingPathExtension
    }

    private static func loadFirstPlainText(from providers: [NSItemProvider]) async -> String? {
        for uti in [UTType.utf8PlainText.identifier, UTType.plainText.identifier] {
            for provider in providers where provider.hasItemConformingToTypeIdentifier(uti) {
                if let text = await loadString(from: provider, typeIdentifier: uti), !text.isEmpty {
                    return text
                }
            }
        }
        return nil
    }

    private static func isAppleNotesICloudURL(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        let isICloud = (host == "icloud.com" || host.hasSuffix(".icloud.com"))
        let path = url.path.lowercased()
        return isICloud && (path == "/notes" || path.hasPrefix("/notes/"))
    }

    private static func sanitizeFilename(_ raw: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\\0\n\r\t")
        let cleaned = raw
            .components(separatedBy: forbidden)
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        return cleaned.isEmpty ? "SharedDocument" : String(cleaned.prefix(64))
    }

    // MARK: - Swift 6 Sendable NSItemProvider Loaders

    private static func loadURL(from provider: NSItemProvider, typeIdentifier: String) async -> URL? {
        let primary: URL? = await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: typeIdentifier, options: nil) { item, _ in
                if let url = item as? URL {
                    continuation.resume(returning: url)
                } else if let nsURL = item as? NSURL, let url = nsURL as URL? {
                    continuation.resume(returning: url)
                } else if let data = item as? Data,
                          let str = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                          let url = URL(string: str) {
                    continuation.resume(returning: url)
                } else if let str = item as? String,
                          let url = URL(string: str.trimmingCharacters(in: .whitespacesAndNewlines)) {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
        if let primary { return primary }
        if let data = await loadRawDataFallback(from: provider, typeIdentifier: typeIdentifier),
           let str = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
           let url = URL(string: str) {
            return url
        }
        return nil
    }

    private static func loadString(from provider: NSItemProvider, typeIdentifier: String) async -> String? {
        let primary: String? = await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: typeIdentifier, options: nil) { item, _ in
                if let str = item as? String {
                    continuation.resume(returning: str)
                } else if let nsStr = item as? NSString {
                    continuation.resume(returning: nsStr as String)
                } else if let attributed = item as? NSAttributedString {
                    continuation.resume(returning: attributed.string)
                } else if let data = item as? Data,
                          let str = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) {
                    continuation.resume(returning: str)
                } else if let url = item as? URL, url.isFileURL,
                          let str = try? String(contentsOf: url, encoding: .utf8) {
                    continuation.resume(returning: str)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
        if let primary, !primary.isEmpty { return primary }
        if let data = await loadRawDataFallback(from: provider, typeIdentifier: typeIdentifier),
           let str = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16),
           !str.isEmpty {
            return str
        }
        return nil
    }

    private static func loadData(from provider: NSItemProvider, typeIdentifier: String) async -> Data? {
        let primary: Data? = await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: typeIdentifier, options: nil) { item, _ in
                if let data = item as? Data {
                    continuation.resume(returning: data)
                } else if let nsData = item as? NSData {
                    continuation.resume(returning: nsData as Data)
                } else if let str = item as? String {
                    continuation.resume(returning: Data(str.utf8))
                } else if let url = item as? URL, url.isFileURL,
                          let data = try? Data(contentsOf: url) {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
        if let primary, !primary.isEmpty { return primary }
        return await loadRawDataFallback(from: provider, typeIdentifier: typeIdentifier)
    }

    private static func stageFileRepresentation(
        from provider: NSItemProvider,
        typeIdentifier: String,
        preferredFilename: String,
        payloadID: String,
        stagingStore: ShareHandoffStore
    ) async throws -> URL? {
        try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { tempURL, _ in
                guard let tempURL else {
                    continuation.resume(returning: nil)
                    return
                }
                do {
                    let copied = try stagingStore.stageFileCopy(
                        from: tempURL,
                        payloadID: payloadID,
                        preferredFilename: preferredFilename
                    )
                    continuation.resume(returning: copied)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func loadRawDataFallback(from provider: NSItemProvider, typeIdentifier: String) async -> Data? {
        let fromDataRep: Data? = await withCheckedContinuation { continuation in
            _ = provider.loadDataRepresentation(forTypeIdentifier: typeIdentifier) { data, _ in
                continuation.resume(returning: data)
            }
        }
        if let fromDataRep, !fromDataRep.isEmpty {
            return fromDataRep
        }
        return await withCheckedContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { url, _ in
                guard let url else {
                    continuation.resume(returning: nil)
                    return
                }
                let data = try? Data(contentsOf: url)
                continuation.resume(returning: data)
            }
        }
    }
}
