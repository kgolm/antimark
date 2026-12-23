import DocumentIO
import Foundation
import UniformTypeIdentifiers

/// Extracts a structured `ShareHandoffPayload` from macOS `NSExtensionItem` attachments
/// in deterministic priority order:
/// 1. Local file URLs (`public.file-url`)
/// 2. Explicit Markdown (`net.daringfireball.markdown`)
/// 3. Rich HTML (`public.html`)
/// 4. Rich Text (`public.rtf`)
/// 5. Web URLs (`public.url`) with optional title & excerpt
/// 6. Plain text (`public.plain-text`) / `attributedContentText`
@MainActor
public enum ShareExtensionPayloadExtractor {
    private static let markdownTypeIdentifier = "net.daringfireball.markdown"

    public static func extractPayload(
        from extensionItems: [NSExtensionItem],
        stagingStore: ShareHandoffStore = ShareHandoffStore()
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

        // 1. Local File URL (Finder, Preview, etc.)
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            if let fileURL = await loadURL(from: provider, typeIdentifier: UTType.fileURL.identifier),
               fileURL.isFileURL {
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
        }

        // 2. Explicit Markdown payload (preserve raw bytes without HTML conversion)
        for provider in providers where provider.hasItemConformingToTypeIdentifier(markdownTypeIdentifier) {
            if let markdown = await loadString(from: provider, typeIdentifier: markdownTypeIdentifier),
               !markdown.isEmpty {
                return ShareHandoffPayload(kind: .markdown, text: markdown, title: fallbackTitle)
            }
        }

        // 3. Rich HTML (Apple Notes, Safari selections, Mail)
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.html.identifier) {
            if let html = await loadString(from: provider, typeIdentifier: UTType.html.identifier),
               !html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return ShareHandoffPayload(kind: .html, text: html, title: fallbackTitle)
            }
        }

        // 4. Rich Text (RTF from Apple Notes, TextEdit, Mail)
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.rtf.identifier) {
            if let rtfData = await loadData(from: provider, typeIdentifier: UTType.rtf.identifier),
               !rtfData.isEmpty {
                return ShareHandoffPayload(
                    kind: .rtfBase64,
                    rtfDataBase64: rtfData.base64EncodedString(),
                    title: fallbackTitle
                )
            }
        }

        // 5. Web URL (Safari, browsers, Mail links)
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            if let url = await loadURL(from: provider, typeIdentifier: UTType.url.identifier) {
                if url.isFileURL {
                    let payloadID = UUID().uuidString
                    let needsCopy = IncomingFileClassifier.isEphemeralStagingPath(url.path)
                    if needsCopy {
                        let copiedURL = try stagingStore.stageFileCopy(from: url, payloadID: payloadID)
                        return ShareHandoffPayload(
                            id: payloadID,
                            kind: .fileURL,
                            filePath: copiedURL.path,
                            isStagedFileCopy: true,
                            originalFilename: url.lastPathComponent
                        )
                    }
                    return ShareHandoffPayload(
                        id: payloadID,
                        kind: .fileURL,
                        filePath: url.path,
                        isStagedFileCopy: false,
                        originalFilename: url.lastPathComponent
                    )
                }

                // Also inspect plain-text providers for a selected excerpt alongside the URL.
                var plainExcerpt = fallbackExcerpt
                if plainExcerpt == nil {
                    for textProvider in providers where textProvider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                        if let candidate = await loadString(from: textProvider, typeIdentifier: UTType.plainText.identifier),
                           !candidate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            plainExcerpt = candidate
                            break
                        }
                    }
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
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            if let text = await loadString(from: provider, typeIdentifier: UTType.plainText.identifier),
               !text.isEmpty {
                return ShareHandoffPayload(kind: .plainText, text: text, title: fallbackTitle)
            }
        }

        // 7. Fallback to NSExtensionItem.attributedContentText / attributedTitle
        if let fallbackExcerpt, !fallbackExcerpt.isEmpty {
            return ShareHandoffPayload(kind: .plainText, text: fallbackExcerpt, title: fallbackTitle)
        }
        if let fallbackTitle, !fallbackTitle.isEmpty {
            return ShareHandoffPayload(kind: .plainText, text: fallbackTitle)
        }

        return nil
    }

    // MARK: - Swift 6 Sendable NSItemProvider Loaders

    private static func loadURL(from provider: NSItemProvider, typeIdentifier: String) async -> URL? {
        await withCheckedContinuation { continuation in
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
    }

    private static func loadString(from provider: NSItemProvider, typeIdentifier: String) async -> String? {
        await withCheckedContinuation { continuation in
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
    }

    private static func loadData(from provider: NSItemProvider, typeIdentifier: String) async -> Data? {
        await withCheckedContinuation { continuation in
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
    }
}
