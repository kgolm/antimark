import Foundation
import PDFKit

/// Native `PDFKit`-based raw text importer producing page-separated Markdown text
/// without attempting fragile semantic structure reconstruction.
public struct PDFKitImportAdapter: DocumentImportAdapter {
    public let identifier = "de.antimark.adapter.pdfkit.import"
    public let supportedFormats: [DocumentFormat] = [.pdf]

    public init() {}

    public func isAvailable() -> Bool { true }

    public func importDocument(_ request: DocumentImportRequest) throws -> DocumentImportResult {
        guard let pdf = PDFDocument(url: request.sourceURL) else {
            throw AdapterError.unreadableFile(request.sourceURL)
        }

        let title = request.sourceURL.deletingPathExtension().lastPathComponent
        var pageBlocks: [(pageNumber: Int, text: String)] = []

        for pageIndex in 0..<pdf.pageCount {
            autoreleasepool {
                guard let page = pdf.page(at: pageIndex),
                      let rawText = page.string else {
                    return
                }
                let normalized = Self.normalizePageText(rawText)
                if !normalized.isEmpty {
                    pageBlocks.append((pageNumber: pageIndex + 1, text: normalized))
                }
            }
        }

        var sections: [String] = ["# \(title)"]

        if pageBlocks.isEmpty {
            sections.append("*(No extractable text found in this PDF.)*")
        } else if pageBlocks.count == 1 {
            sections.append(pageBlocks[0].text)
        } else {
            for (idx, block) in pageBlocks.enumerated() {
                if idx == 0 {
                    sections.append(block.text)
                } else {
                    sections.append("---\n\n<!-- Page \(block.pageNumber) -->\n\n\(block.text)")
                }
            }
        }

        let markdown = sections.joined(separator: "\n\n") + "\n"
        return DocumentImportResult(markdown: markdown, extractedAttachments: [])
    }

    public func importDocumentAsync(_ request: DocumentImportRequest) async throws -> DocumentImportResult {
        try await Task.detached(priority: .userInitiated) {
            try self.importDocument(request)
        }.value
    }

    static func normalizePageText(_ raw: String) -> String {
        let unified = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let rawLines = unified.components(separatedBy: "\n")
        var resultLines: [String] = []
        var consecutiveEmpty = 0

        for line in rawLines {
            let trimmedRight = line.replacingOccurrences(of: #"[ \t]+$"#, with: "", options: .regularExpression)
            if trimmedRight.trimmingCharacters(in: .whitespaces).isEmpty {
                consecutiveEmpty += 1
                if consecutiveEmpty <= 1 && !resultLines.isEmpty {
                    resultLines.append("")
                }
            } else {
                consecutiveEmpty = 0
                resultLines.append(trimmedRight)
            }
        }

        while resultLines.last == "" {
            resultLines.removeLast()
        }
        return resultLines.joined(separator: "\n")
    }
}
