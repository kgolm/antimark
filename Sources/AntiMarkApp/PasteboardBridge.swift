import AppKit
import CoreMarkdown
import DocumentIO
import Foundation

/// Outcome of reading clipboard contents for "Paste as Markdown" or image paste.
enum PasteboardReadResult: Equatable {
    case markdown(String)
    case requiresSavedDocumentForImage
    case empty
}

/// Bridges macOS `NSPasteboard` (HTML, RTF, Plain Text, and Images) with `CoreMarkdown` and `DocumentIO`
/// for seamless round-trip copy/paste with Apple Notes.
@MainActor
struct PasteboardBridge {
    private let engine = MarkdownEngine()
    private let attachmentStorage = AttachmentStorage()

    /// Copies raw Markdown text to the pasteboard without altering formatting or trailing spaces.
    func copyAsMarkdown(_ markdown: String, to pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        pasteboard.setString(markdown, forType: .string)
    }

    /// Copies rendered HTML, RTF, and a plain-text fallback onto the pasteboard so pasting (`⌘V`)
    /// into Apple Notes preserves headings, bold/italic/strike, lists, links, and tables.
    func copyFormattedForAppleNotes(
        _ markdown: String,
        to pasteboard: NSPasteboard = .general
    ) {
        let fragment = engine.renderHTMLFragment(
            markdown,
            options: HTMLRenderOptions(mode: .clipboard)
        )
        let htmlDocument = """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8"><style>
        body { font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif; font-size: 14px; }
        code, pre { font-family: "SF Mono", Menlo, monospace; }
        table { border-collapse: collapse; }
        th, td { border: 1px solid #ccc; padding: 4px 8px; }
        </style></head><body>\(fragment)</body></html>
        """

        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString(htmlDocument, forType: .html)

        if let htmlData = htmlDocument.data(using: .utf8),
           let attributed = try? NSAttributedString(
               data: htmlData,
               options: [
                   .documentType: NSAttributedString.DocumentType.html,
                   .characterEncoding: String.Encoding.utf8.rawValue
               ],
               documentAttributes: nil
           ) {
            if let rtfData = try? attributed.data(
                from: NSRange(location: 0, length: attributed.length),
                documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
            ) {
                item.setData(rtfData, forType: .rtf)
            }
            item.setString(attributed.string, forType: .string)
        } else {
            item.setString(markdown, forType: .string)
        }

        pasteboard.writeObjects([item])
    }

    /// Checks whether the pasteboard holds an image payload with no text representation
    /// (e.g., screenshot or copied photo).
    func hasImageOnlyPayload(in pasteboard: NSPasteboard = .general) -> Bool {
        let hasText = pasteboard.string(forType: .string) != nil
            || pasteboard.string(forType: .html) != nil
            || pasteboard.data(forType: .rtf) != nil
        guard !hasText else { return false }
        return extractPNGData(from: pasteboard) != nil
    }

    /// Reads clipboard content and converts Apple Notes HTML/RTF or images into Markdown.
    func readAsMarkdown(
        from pasteboard: NSPasteboard = .general,
        documentURL: URL?
    ) throws -> PasteboardReadResult {
        // 1. Image-only paste (e.g., screenshot or image copied from Apple Notes)
        if hasImageOnlyPayload(in: pasteboard), let pngData = extractPNGData(from: pasteboard) {
            guard let documentURL else {
                return .requiresSavedDocumentForImage
            }
            let saved = try attachmentStorage.saveImage(
                pngData,
                fileExtension: "png",
                altText: "Image",
                nextTo: documentURL
            )
            return .markdown(saved.markdownSnippet)
        }

        // 2. HTML (standard format placed on pasteboard by Apple Notes, Safari, Mail)
        if let html = pasteboard.string(forType: .html), !html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let markdown = engine.convertHTMLToMarkdown(html)
            if !markdown.isEmpty {
                return .markdown(markdown)
            }
        }

        // 3. RTF fallback (convert RTF -> HTML via AppKit -> Markdown via CoreMarkdown)
        if let rtfData = pasteboard.data(forType: .rtf),
           let attributed = try? NSAttributedString(
               data: rtfData,
               options: [.documentType: NSAttributedString.DocumentType.rtf],
               documentAttributes: nil
           ),
           let htmlData = try? attributed.data(
               from: NSRange(location: 0, length: attributed.length),
               documentAttributes: [.documentType: NSAttributedString.DocumentType.html]
           ),
           let htmlString = String(data: htmlData, encoding: .utf8) {
            let markdown = engine.convertHTMLToMarkdown(htmlString)
            if !markdown.isEmpty {
                return .markdown(markdown)
            }
        }

        // 4. Plain text fallback
        if let plain = pasteboard.string(forType: .string), !plain.isEmpty {
            return .markdown(plain)
        }

        return .empty
    }

    private func extractPNGData(from pasteboard: NSPasteboard) -> Data? {
        if let pngData = pasteboard.data(forType: .png), !pngData.isEmpty {
            return pngData
        }
        if let tiffData = pasteboard.data(forType: .tiff),
           let bitmap = NSBitmapImageRep(data: tiffData),
           let png = bitmap.representation(using: .png, properties: [:]) {
            return png
        }
        if let images = pasteboard.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage],
           let first = images.first,
           let tiff = first.tiffRepresentation,
           let bitmap = NSBitmapImageRep(data: tiff),
           let png = bitmap.representation(using: .png, properties: [:]) {
            return png
        }
        return nil
    }
}
