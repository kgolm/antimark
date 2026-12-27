import AppKit
import DocumentIO
import Foundation
import os
import UniformTypeIdentifiers

/// Extracts a structured `ShareHandoffPayload` from macOS `NSExtensionItem` attachments
/// in deterministic priority order tailored for Apple Notes, Safari, Mail, Preview, and Finder:
/// 1. Local file URLs (`public.file-url`)
/// 2. Explicit Markdown (`net.daringfireball.markdown`)
/// 3. Non-file PDF payloads (`com.adobe.pdf`) staged as `.pdf`
/// 4. Rich HTML (`public.html`)
/// 5. Rich Text with Attachments (`com.apple.flat-rtfd`, `com.apple.rtfd`)
/// 6. Rich Text (`public.rtf`)
/// 7. Formatted `NSExtensionItem.attributedContentText`
/// 8. Web URLs (`public.url`) — preferring actual note text if Apple Notes attached an iCloud link alongside text
/// 9. Plain text (`public.utf8-plain-text`, `public.plain-text`) / plain `attributedContentText`
@MainActor
public enum ShareExtensionPayloadExtractor {
    private static let markdownTypeIdentifier = "net.daringfireball.markdown"
    private static let logger = Logger(subsystem: "de.antimark.app", category: "ShareExtension")

    /// Lists all unique UTI identifiers attached across `extensionItems` (for diagnostics & error reporting).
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
        stagingStore: ShareHandoffStore = ShareHandoffStore()
    ) async throws -> ShareHandoffPayload? {
        let providers = extensionItems.flatMap { $0.attachments ?? [] }
        let typeList = registeredTypeIdentifiers(in: extensionItems)
        logger.info("Extracting share payload: items=\(extensionItems.count), providers=\(providers.count), types=\(typeList.joined(separator: ", "), privacy: .public)")

        let fallbackTitle = extensionItems
            .compactMap { $0.attributedTitle?.string }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        let richAttributedContent = extensionItems
            .compactMap { $0.attributedContentText }
            .first { !$0.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let fallbackExcerpt = richAttributedContent?.string.trimmingCharacters(in: .whitespacesAndNewlines)

        // 1. Local File URL (Finder, Preview, etc.)
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            if let fileURL = await loadURL(from: provider, typeIdentifier: UTType.fileURL.identifier),
               fileURL.isFileURL {
                logger.info("Matched local fileURL: \(fileURL.lastPathComponent, privacy: .public)")
                return try makeFilePayload(for: fileURL, stagingStore: stagingStore)
            }
        }

        // 2. Explicit Markdown payload (preserve raw bytes without HTML conversion)
        for provider in providers where provider.hasItemConformingToTypeIdentifier(markdownTypeIdentifier) {
            if let markdown = await loadString(from: provider, typeIdentifier: markdownTypeIdentifier),
               !markdown.isEmpty {
                logger.info("Matched explicit Markdown payload (\(markdown.count) chars)")
                return ShareHandoffPayload(kind: .markdown, text: markdown, title: fallbackTitle)
            }
        }

        // 3. Non-file PDF payload (e.g. Preview / Mail sharing PDF bytes directly)
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier) {
            if let pdfData = await loadData(from: provider, typeIdentifier: UTType.pdf.identifier),
               !pdfData.isEmpty {
                let payloadID = UUID().uuidString
                let baseName = sanitizeFilename(fallbackTitle ?? "SharedDocument")
                let filename = baseName.lowercased().hasSuffix(".pdf") ? baseName : "\(baseName).pdf"
                let stagedURL = try stagingStore.stageFileData(pdfData, filename: filename, payloadID: payloadID)
                logger.info("Staged direct PDF data payload (\(pdfData.count) bytes) as \(filename, privacy: .public)")
                return ShareHandoffPayload(
                    id: payloadID,
                    kind: .fileURL,
                    filePath: stagedURL.path,
                    isStagedFileCopy: true,
                    originalFilename: filename
                )
            }
        }

        // 4. Rich HTML (Apple Notes, Safari selections, Mail)
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.html.identifier) {
            if let html = await loadString(from: provider, typeIdentifier: UTType.html.identifier),
               !html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                logger.info("Matched HTML payload (\(html.count) chars)")
                return ShareHandoffPayload(kind: .html, text: html, title: fallbackTitle)
            }
        }

        // 5. Rich Text with Attachments (Apple Notes flat-RTFD / RTFD)
        for rtfdType in [UTType.flatRTFD.identifier, UTType.rtfd.identifier] {
            for provider in providers where provider.hasItemConformingToTypeIdentifier(rtfdType) {
                if let rtfdData = await loadData(from: provider, typeIdentifier: rtfdType),
                   !rtfdData.isEmpty {
                    logger.info("Matched RTFD payload (\(rtfdType, privacy: .public), \(rtfdData.count) bytes)")
                    return ShareHandoffPayload(
                        kind: .rtfdBase64,
                        rtfDataBase64: rtfdData.base64EncodedString(),
                        title: fallbackTitle
                    )
                }
            }
        }

        // 6. Rich Text (RTF from Apple Notes, TextEdit, Mail)
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.rtf.identifier) {
            if let rtfData = await loadData(from: provider, typeIdentifier: UTType.rtf.identifier),
               !rtfData.isEmpty {
                logger.info("Matched RTF payload (\(rtfData.count) bytes)")
                return ShareHandoffPayload(
                    kind: .rtfBase64,
                    rtfDataBase64: rtfData.base64EncodedString(),
                    title: fallbackTitle
                )
            }
        }

        // 7. Formatted NSExtensionItem.attributedContentText (some macOS apps attach rich notes directly here)
        if let richAttributedContent, hasRichFormattingAttributes(richAttributedContent),
           let rtfData = try? richAttributedContent.data(
               from: NSRange(location: 0, length: richAttributedContent.length),
               documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
           ),
           !rtfData.isEmpty {
            logger.info("Matched rich NSExtensionItem.attributedContentText (\(rtfData.count) bytes RTF)")
            return ShareHandoffPayload(
                kind: .rtfBase64,
                rtfDataBase64: rtfData.base64EncodedString(),
                title: fallbackTitle
            )
        }

        // 8. Web URL (Safari, browsers, Mail links, Apple Notes iCloud link)
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            if let url = await loadURL(from: provider, typeIdentifier: UTType.url.identifier) {
                if url.isFileURL {
                    logger.info("Matched file URL via public.url: \(url.lastPathComponent, privacy: .public)")
                    return try makeFilePayload(for: url, stagingStore: stagingStore)
                }

                // Inspect any accompanying plain-text provider (Safari selection or Apple Notes body).
                var plainExcerpt = fallbackExcerpt
                if plainExcerpt == nil {
                    plainExcerpt = await loadFirstPlainText(from: providers)
                }

                // If Apple Notes attached BOTH an iCloud note link AND the actual note text, prefer the note text!
                if isAppleNotesICloudURL(url),
                   let plainExcerpt,
                   !plainExcerpt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   plainExcerpt.trimmingCharacters(in: .whitespacesAndNewlines) != url.absoluteString {
                    logger.info("Apple Notes provided iCloud URL alongside note text; preferring note text (\(plainExcerpt.count) chars)")
                    return ShareHandoffPayload(kind: .plainText, text: plainExcerpt, title: fallbackTitle)
                }

                logger.info("Matched webURL: \(url.host ?? "unknown", privacy: .public)")
                return ShareHandoffPayload(
                    kind: .webURL,
                    text: plainExcerpt,
                    urlString: url.absoluteString,
                    title: fallbackTitle
                )
            }
        }

        // 9. Plain Text (`public.utf8-plain-text` / `public.plain-text`)
        if let plain = await loadFirstPlainText(from: providers), !plain.isEmpty {
            logger.info("Matched plain text payload (\(plain.count) chars)")
            return ShareHandoffPayload(kind: .plainText, text: plain, title: fallbackTitle)
        }

        // 10. Fallback to NSExtensionItem.attributedContentText / attributedTitle
        if let fallbackExcerpt, !fallbackExcerpt.isEmpty {
            logger.info("Matched fallback attributedContentText (\(fallbackExcerpt.count) chars)")
            return ShareHandoffPayload(kind: .plainText, text: fallbackExcerpt, title: fallbackTitle)
        }
        if let fallbackTitle, !fallbackTitle.isEmpty {
            logger.info("Matched fallback attributedTitle (\(fallbackTitle.count) chars)")
            return ShareHandoffPayload(kind: .plainText, text: fallbackTitle)
        }

        logger.warning("No supported payload extracted from types: \(typeList.joined(separator: ", "), privacy: .public)")
        return nil
    }

    /// Writes `payload` into `stagingStore`, constructs its `antimark://share?...` URL, and hands it off
    /// via `openURL`. If constructing or opening the handoff URL fails, removes both the written JSON file
    /// and any staged file copy so no orphaned temp artifacts remain in the extension sandbox.
    public static func writeAndDeliverPayload(
        _ payload: ShareHandoffPayload,
        stagingStore: ShareHandoffStore = ShareHandoffStore(),
        openURL: @MainActor (URL) async throws -> Void
    ) async throws {
        let payloadFileURL = try stagingStore.writePayload(payload)
        guard let handoffURL = stagingStore.makeHandoffURL(for: payloadFileURL) else {
            try? FileManager.default.removeItem(at: payloadFileURL)
            stagingStore.cleanupStagedCopyIfNeeded(for: payload)
            throw ShareHandoffError.invalidURL(payloadFileURL.path)
        }
        do {
            try await openURL(handoffURL)
        } catch {
            try? FileManager.default.removeItem(at: payloadFileURL)
            stagingStore.cleanupStagedCopyIfNeeded(for: payload)
            throw error
        }
    }

    // MARK: - Helpers

    private static func makeFilePayload(
        for fileURL: URL,
        stagingStore: ShareHandoffStore
    ) throws -> ShareHandoffPayload {
        let payloadID = UUID().uuidString
        let needsCopy = IncomingFileClassifier.isEphemeralStagingPath(fileURL.path)
        if needsCopy {
            let copiedURL = try stagingStore.stageFileCopy(from: fileURL, payloadID: payloadID)
            return ShareHandoffPayload(
                id: payloadID,
                kind: .fileURL,
                filePath: copiedURL.path,
                isStagedFileCopy: true,
                originalFilename: fileURL.lastPathComponent
            )
        }
        return ShareHandoffPayload(
            id: payloadID,
            kind: .fileURL,
            filePath: fileURL.path,
            isStagedFileCopy: false,
            originalFilename: fileURL.lastPathComponent
        )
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

    private static func hasRichFormattingAttributes(_ attributed: NSAttributedString) -> Bool {
        guard attributed.length > 0 else { return false }
        var foundFormatting = false
        attributed.enumerateAttributes(
            in: NSRange(location: 0, length: attributed.length),
            options: []
        ) { attrs, _, stop in
            if attrs[.link] != nil || attrs[.attachment] != nil || attrs[.strikethroughStyle] != nil {
                foundFormatting = true
                stop.pointee = true
                return
            }
            if let font = attrs[.font] as? NSFont {
                let traits = NSFontManager.shared.traits(of: font)
                if traits.contains(.boldFontMask) || traits.contains(.italicFontMask) || font.pointSize >= 17 {
                    foundFormatting = true
                    stop.pointee = true
                }
            }
        }
        return foundFormatting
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

    // MARK: - Swift 6 Sendable NSItemProvider Loaders (loadItem + loadDataRepresentation / loadFileRepresentation fallback)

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
                // File URL is ephemeral and deleted by the OS as soon as this closure returns.
                let data = try? Data(contentsOf: url)
                continuation.resume(returning: data)
            }
        }
    }
}
