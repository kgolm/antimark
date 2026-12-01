import CoreGraphics
import CoreText
import Foundation
import Testing
@testable import DocumentIO

@Suite("DocumentIO Storage, Asset Resolution & Adapter Tests")
struct DocumentIOTests {
    private func makeTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AntiMarkIO-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("Preserves trailing double spaces and Apple Notes line structure on UTF-8 round-trip")
    func preservesTrailingSpaces() throws {
        let store = DocumentStore()
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("note.md")
        let original = "# Title  \n  \n#Fixtures  \n- [ ] Task  \n* Bullet  \n- Dash  \n"
        try store.writeText(original, to: fileURL)
        let loaded = try store.readText(at: fileURL)
        #expect(loaded == original)
    }

    @Test("Inspects Apple Notes bundle without modifying sibling Attachments directory")
    func inspectsBundleWithoutMutation() throws {
        let store = DocumentStore()
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let attachmentsDir = tempDir.appendingPathComponent("Attachments", isDirectory: true)
        try FileManager.default.createDirectory(at: attachmentsDir, withIntermediateDirectories: true)
        let pdfURL = attachmentsDir.appendingPathComponent("33333333-4444-5555-6666-777777777777.pdf")
        let pdfBytes = Data("%PDF-1.4\n%%EOF\n".utf8)
        try pdfBytes.write(to: pdfURL)

        let noteURL = tempDir.appendingPathComponent("Sample Note.md")
        try store.writeText("# Sample Note  \n![PDF](Attachments/33333333-4444-5555-6666-777777777777.pdf)  \n", to: noteURL)

        let info = store.inspectBundle(markdownFileURL: noteURL)
        #expect(info.hasAttachmentsDirectory == true)
        #expect(info.attachmentFiles.count == 1)
        #expect(info.attachmentFiles.first?.lastPathComponent == "33333333-4444-5555-6666-777777777777.pdf")
        #expect(try Data(contentsOf: pdfURL) == pdfBytes)
    }

    @Test("Resolves relative paths across percent-encoding and Unicode NFC/NFD normalization")
    func resolvesUnicodeAndPercentEncodedAssets() throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Simulate macOS NFD decomposed folder and filename on disk
        let nfdFolderName = "Anhänge".decomposedStringWithCanonicalMapping
        let nfdFileName = "Übung Foto.png".decomposedStringWithCanonicalMapping
        let folderURL = tempDir.appendingPathComponent(nfdFolderName, isDirectory: true)
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        let fileURL = folderURL.appendingPathComponent(nfdFileName)
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: fileURL)

        let noteURL = tempDir.appendingPathComponent("Note.md")
        let resolver = AssetResolver(documentURL: noteURL)

        // Query using NFC + percent encoding as commonly written in Markdown
        let nfcEncoded = "Anhänge/Übung%20Foto.png".precomposedStringWithCanonicalMapping
        let resolved = resolver.resolveLocalFileURL(for: nfcEncoded)
        #expect(resolved != nil)
        #expect(FileManager.default.fileExists(atPath: resolved!.path))

        // External links pass through unchanged in preview resolution
        #expect(resolver.resolveForWebPreview("https://apple.com") == "https://apple.com")
        #expect(resolver.resolveLocalFileURL(for: "https://apple.com") == nil)
    }

    @Test("Persists pasted image using Apple Notes Attachments/<UUID>.png convention")
    func savesPastedImageWithAppleNotesConvention() throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let noteURL = tempDir.appendingPathComponent("Note.md")
        try DocumentStore().writeText("# Note\n", to: noteURL)

        let fixedUUID = try #require(UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"))
        let pngData = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A])
        let saved = try AttachmentStorage().saveImage(
            pngData,
            fileExtension: "PNG",
            altText: "Screenshot",
            nextTo: noteURL,
            uuid: fixedUUID
        )

        #expect(saved.relativeMarkdownPath == "Attachments/AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE.png")
        #expect(saved.markdownSnippet == "![Screenshot](Attachments/AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE.png)")
        #expect(try Data(contentsOf: saved.fileURL) == pngData)
    }

    @Test("ExportAdapterRegistry exports Markdown and reports unavailable Pandoc cleanly")
    func testsExportAdapters() throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let mdAdapter = MarkdownExportAdapter()
        let unavailablePandoc = PandocExportAdapter(executableSearchPaths: ["/nonexistent/path/pandoc"])
        let registry = ExportAdapterRegistry(adapters: [mdAdapter, unavailablePandoc])

        #expect(registry.availableFormats == [.markdown])
        #expect(registry.adapter(for: .docx)?.identifier == "de.antimark.adapter.pandoc.export")

        let outURL = tempDir.appendingPathComponent("exported.md")
        try mdAdapter.export(DocumentExportRequest(markdown: "# Hi  \n", destinationURL: outURL, format: .markdown))
        #expect(try DocumentStore().readText(at: outURL) == "# Hi  \n")

        let docxURL = tempDir.appendingPathComponent("out.docx")
        #expect(throws: AdapterError.toolUnavailable("pandoc")) {
            try unavailablePandoc.export(DocumentExportRequest(markdown: "# Hi", destinationURL: docxURL, format: .docx))
        }
    }

    @Test("Save As optionally copies sibling Attachments folder to a new directory and handles same-directory rename")
    func testsSaveAsWithOptionalAttachmentsCopy() throws {
        let store = DocumentStore()
        let rootDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: rootDir) }

        let sourceDir = rootDir.appendingPathComponent("Original", isDirectory: true)
        let sourceAttachments = sourceDir.appendingPathComponent("Attachments", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceAttachments, withIntermediateDirectories: true)

        let sourceNoteURL = sourceDir.appendingPathComponent("Note.md")
        let noteBody = "# Note  \n![Photo](Attachments/AAA.png)  \n"
        try store.writeText(noteBody, to: sourceNoteURL)
        let imageBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x01, 0x02])
        try imageBytes.write(to: sourceAttachments.appendingPathComponent("AAA.png"))

        // 1. Save As into new folder WITH Attachments copy
        let destWithDir = rootDir.appendingPathComponent("CopiedWithAttachments", isDirectory: true)
        let destWithNote = destWithDir.appendingPathComponent("Note Copy.md")
        let resWith = try store.saveAs(
            text: noteBody,
            from: sourceNoteURL,
            to: destWithNote,
            copyAttachments: true
        )
        #expect(resWith.copiedAttachmentsCount == 1)
        #expect(try store.readText(at: destWithNote) == noteBody)
        let copiedImageURL = destWithDir.appendingPathComponent("Attachments/AAA.png")
        #expect(try Data(contentsOf: copiedImageURL) == imageBytes)

        // 2. Save As into new folder WITHOUT Attachments copy
        let destWithoutDir = rootDir.appendingPathComponent("CopiedWithoutAttachments", isDirectory: true)
        let destWithoutNote = destWithoutDir.appendingPathComponent("Note Only.md")
        let resWithout = try store.saveAs(
            text: noteBody,
            from: sourceNoteURL,
            to: destWithoutNote,
            copyAttachments: false
        )
        #expect(resWithout.copiedAttachmentsCount == 0)
        #expect(try store.readText(at: destWithoutNote) == noteBody)
        #expect(!FileManager.default.fileExists(atPath: destWithoutDir.appendingPathComponent("Attachments").path))

        // 3. Save As into the SAME folder (rename) must not duplicate or fail
        let renamedURL = sourceDir.appendingPathComponent("Note Renamed.md")
        let resSameDir = try store.saveAs(
            text: noteBody,
            from: sourceNoteURL,
            to: renamedURL,
            copyAttachments: true
        )
        #expect(resSameDir.copiedAttachmentsCount == 0)
        #expect(try store.readText(at: renamedURL) == noteBody)
    }

    // MARK: - V1.1 Pandoc Mock-Harness & PDFKit Tests

    private func makeMockPandocScript(in dir: URL, body: String) throws -> URL {
        let scriptURL = dir.appendingPathComponent("mock-pandoc.sh")
        let fullScript = "#!/bin/sh\nset -e\n\(body)\n"
        try fullScript.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
        return scriptURL
    }

    @Test("Rewrites Apple Notes PDF image links for Pandoc DOCX/RTF export without touching code blocks or PNGs")
    func rewritesPDFImageLinksOnlyOutsideCodeFences() {
        let input = """
        # Note
        ![Photo](Attachments/photo.png)
        ![PDF](Attachments/33333333-4444-5555-6666-777777777777.pdf)
        ```markdown
        ![PDF Inside Code](Attachments/example.pdf)
        ```
        """
        let output = PandocMarkdownPreprocessor.rewritePDFImageLinksForExport(input)
        #expect(output.contains("![Photo](Attachments/photo.png)"))
        #expect(output.contains("[PDF](Attachments/33333333-4444-5555-6666-777777777777.pdf)"))
        #expect(!output.contains("![PDF](Attachments/33333333-4444-5555-6666-777777777777.pdf)"))
        #expect(output.contains("![PDF Inside Code](Attachments/example.pdf)"))
    }

    @Test("Converts Pandoc multi-line raw HTML img tags to Markdown and rewrites local links to file:// URLs")
    func convertsRawHTMLImagesAndRewritesLocalFileLinks() throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let attachmentsDir = tempDir.appendingPathComponent("Attachments", isDirectory: true)
        try FileManager.default.createDirectory(at: attachmentsDir, withIntermediateDirectories: true)
        let pdfFile = attachmentsDir.appendingPathComponent("spec.pdf")
        try Data("%PDF-1.4".utf8).write(to: pdfFile)

        let importedFromDocx = """
        # Befund

        <img src="Attachments/image1.png"
        style="width:6.29921in;height:8.70437in" />

        <img src="Attachments/image2.png" alt="Chart 2" />

        ```html
        <img src="Attachments/inside-code.png" />
        ```
        """
        let cleaned = PandocMarkdownPreprocessor.convertRawHTMLImagesToMarkdown(importedFromDocx)
        #expect(cleaned.contains("![](Attachments/image1.png)"))
        #expect(cleaned.contains("![Chart 2](Attachments/image2.png)"))
        #expect(cleaned.contains("<img src=\"Attachments/inside-code.png\" />"))
        #expect(!cleaned.contains("width:6.29921in"))

        let exportInput = "![Pic](Attachments/pic.png)\n[Spec](Attachments/spec.pdf)\n[Web](https://apple.com)\n"
        let rewritten = PandocMarkdownPreprocessor.rewriteLocalLinksToFileURLs(exportInput, baseDirectoryURL: tempDir)
        #expect(rewritten.contains("![Pic](Attachments/pic.png)"))
        #expect(rewritten.contains("[Web](https://apple.com)"))
        #expect(rewritten.contains("[Spec](file://"))
        #expect(rewritten.contains("Attachments/spec.pdf)"))
    }

    @Test("Mock PandocExportAdapter passes exact flags for DOCX (+reference-doc), self-contained HTML, and RTF")
    func mockPandocExportPassesExpectedFlags() throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let argsLog = tempDir.appendingPathComponent("args.log")
        let inputCopy = tempDir.appendingPathComponent("stdin.md")
        let mockPandoc = try makeMockPandocScript(
            in: tempDir,
            body: """
            printf '%s\\n' "$@" > "\(argsLog.path)"
            OUT=""
            IN=""
            PREV=""
            for arg in "$@"; do
              if [ "$PREV" = "-o" ]; then OUT="$arg"; fi
              case "$arg" in
                *.md) IN="$arg" ;;
              esac
              PREV="$arg"
            done
            if [ -n "$IN" ]; then cp "$IN" "\(inputCopy.path)"; fi
            printf 'MOCK_OUTPUT' > "$OUT"
            """
        )

        let adapter = PandocExportAdapter(executableSearchPaths: [mockPandoc.path])
        #expect(adapter.isAvailable())

        let sourceNote = tempDir.appendingPathComponent("Note.md")
        let refDoc = tempDir.appendingPathComponent("Corporate.docx")
        let markdown = "# Hello\n![PDF](Attachments/spec.pdf)\n![Pic](Attachments/pic.png)\n"

        // 1. DOCX with --reference-doc + PDF link pre-processing
        let docxOut = tempDir.appendingPathComponent("out.docx")
        try adapter.export(DocumentExportRequest(
            markdown: markdown,
            sourceDocumentURL: sourceNote,
            destinationURL: docxOut,
            format: .docx,
            referenceDocumentURL: refDoc
        ))
        let docxArgs = try String(contentsOf: argsLog, encoding: .utf8)
        let sentInput = try String(contentsOf: inputCopy, encoding: .utf8)
        #expect(docxArgs.contains("-f\ngfm"))
        #expect(docxArgs.contains("--reference-doc\n\(refDoc.path)"))
        #expect(docxArgs.contains("--resource-path\n\(tempDir.path)"))
        #expect(sentInput.contains("[PDF](file://"))
        #expect(sentInput.contains("/Attachments/spec.pdf)"))
        #expect(!sentInput.contains("![PDF]("))
        #expect(sentInput.contains("![Pic](Attachments/pic.png)"))
        #expect(try String(contentsOf: docxOut, encoding: .utf8) == "MOCK_OUTPUT")

        // 2. HTML self-contained (keeps relative attachment links & embeds images)
        let htmlOut = tempDir.appendingPathComponent("out.html")
        try adapter.export(DocumentExportRequest(
            markdown: markdown,
            sourceDocumentURL: sourceNote,
            destinationURL: htmlOut,
            format: .html,
            embedResources: true
        ))
        let htmlArgs = try String(contentsOf: argsLog, encoding: .utf8)
        let htmlSentInput = try String(contentsOf: inputCopy, encoding: .utf8)
        #expect(htmlArgs.contains("--standalone"))
        #expect(htmlArgs.contains("--embed-resources"))
        #expect(htmlSentInput.contains("[PDF](Attachments/spec.pdf)"))
        #expect(htmlSentInput.contains("![Pic](Attachments/pic.png)"))

        // 3. RTF standalone (rewrites local attachment links to file:// URLs)
        let rtfOut = tempDir.appendingPathComponent("out.rtf")
        try adapter.export(DocumentExportRequest(
            markdown: markdown,
            sourceDocumentURL: sourceNote,
            destinationURL: rtfOut,
            format: .rtf
        ))
        let rtfArgs = try String(contentsOf: argsLog, encoding: .utf8)
        let rtfSentInput = try String(contentsOf: inputCopy, encoding: .utf8)
        #expect(rtfArgs.contains("--standalone"))
        #expect(!rtfArgs.contains("--embed-resources"))
        #expect(rtfSentInput.contains("[PDF](file://"))
        #expect(rtfSentInput.contains("/Attachments/spec.pdf)"))
    }

    @Test("Mock PandocImportAdapter extracts embedded media into Attachments/ and rewrites relative links")
    func mockPandocImportExtractsAndNormalizesAttachments() throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let sourceDocx = tempDir.appendingPathComponent("Quarterly.docx")
        try Data("fake-docx".utf8).write(to: sourceDocx)

        let argsLog = tempDir.appendingPathComponent("import-args.log")
        let mockPandoc = try makeMockPandocScript(
            in: tempDir,
            body: """
            printf '%s\\n' "$@" > "\(argsLog.path)"
            OUT=""
            MEDIA=""
            PREV=""
            for arg in "$@"; do
              if [ "$PREV" = "-o" ]; then OUT="$arg"; fi
              if [ "$PREV" = "--extract-media" ]; then MEDIA="$arg"; fi
              PREV="$arg"
            done
            mkdir -p "$MEDIA/media"
            printf 'PNGDATA' > "$MEDIA/media/chart1.png"
            printf 'JPGDATA' > "$MEDIA/flat-photo.jpg"
            printf '# Quarterly\\n\\n![Chart](%s/media/chart1.png)\\n\\n![Flat](%s/flat-photo.jpg)\\n' "$MEDIA" "$MEDIA" > "$OUT"
            """
        )

        let destDir = tempDir.appendingPathComponent("Imported", isDirectory: true)
        try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
        let destMD = destDir.appendingPathComponent("Quarterly.md")

        let importer = PandocImportAdapter(executableSearchPaths: [mockPandoc.path])
        let result = try importer.importDocument(DocumentImportRequest(
            sourceURL: sourceDocx,
            destinationMarkdownURL: destMD,
            extractMediaToAttachments: true
        ))

        let importArgs = try String(contentsOf: argsLog, encoding: .utf8)
        #expect(importArgs.contains("-t\ngfm"))
        #expect(importArgs.contains("--wrap=none"))
        #expect(importArgs.contains("--extract-media"))
        #expect(result.markdown.contains("![Chart](Attachments/chart1.png)"))
        #expect(result.markdown.contains("![Flat](Attachments/flat-photo.jpg)"))
        #expect(!result.markdown.contains("Attachments/Attachments/"))
        #expect(result.extractedAttachments.count == 2)
        let expectedAsset = destDir.appendingPathComponent("Attachments/chart1.png")
        let expectedFlatAsset = destDir.appendingPathComponent("Attachments/flat-photo.jpg")
        #expect(try String(contentsOf: expectedAsset, encoding: .utf8) == "PNGDATA")
        #expect(try String(contentsOf: expectedFlatAsset, encoding: .utf8) == "JPGDATA")
    }

    @Test("Mock Pandoc adapters propagate non-zero exit codes and stderr cleanly")
    func mockPandocPropagatesProcessErrors() throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let failingPandoc = try makeMockPandocScript(
            in: tempDir,
            body: """
            echo "Simulated pandoc syntax error" >&2
            exit 42
            """
        )

        let exporter = PandocExportAdapter(executableSearchPaths: [failingPandoc.path])
        let outURL = tempDir.appendingPathComponent("broken.docx")
        #expect(throws: AdapterError.processFailed(tool: "pandoc", exitCode: 42, stderr: "Simulated pandoc syntax error")) {
            try exporter.export(DocumentExportRequest(markdown: "# Test", destinationURL: outURL, format: .docx))
        }
    }

    @Test("PDFKitImportAdapter extracts multi-page PDF raw text with clear page separators")
    func pdfKitImportsMultiPagePDF() throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let pdfURL = tempDir.appendingPathComponent("Sample Specification.pdf")
        try createTestPDF(at: pdfURL, pages: [
            "First page introduction paragraph.",
            "Second page architecture notes."
        ])

        let adapter = PDFKitImportAdapter()
        #expect(adapter.isAvailable())
        let result = try adapter.importDocument(DocumentImportRequest(sourceURL: pdfURL))

        #expect(result.extractedAttachments.isEmpty)
        #expect(result.markdown.hasPrefix("# Sample Specification\n\n"))
        #expect(result.markdown.contains("First page introduction paragraph."))
        #expect(result.markdown.contains("---"))
        #expect(result.markdown.contains("<!-- Page 2 -->"))
        #expect(result.markdown.contains("Second page architecture notes."))
    }

    @Test("Live Pandoc DOCX round-trip smoke test when pandoc is installed locally")
    func livePandocDocxRoundTripIfAvailable() throws {
        let exporter = PandocExportAdapter()
        let importer = PandocImportAdapter()
        guard exporter.isAvailable(), importer.isAvailable() else {
            return
        }

        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let docxURL = tempDir.appendingPathComponent("roundtrip.docx")
        let md = "# AntiMark Pandoc Test\n\nThis paragraph has **bold** and *italic* text.\n\n- Alpha\n- Beta\n"
        try exporter.export(DocumentExportRequest(markdown: md, destinationURL: docxURL, format: .docx))

        let docxBytes = try Data(contentsOf: docxURL)
        #expect(docxBytes.starts(with: [0x50, 0x4B, 0x03, 0x04])) // DOCX is a valid ZIP archive

        let imported = try importer.importDocument(DocumentImportRequest(
            sourceURL: docxURL,
            destinationMarkdownURL: tempDir.appendingPathComponent("roundtrip.md"),
            extractMediaToAttachments: true
        ))
        #expect(imported.markdown.contains("AntiMark Pandoc Test"))
        #expect(imported.markdown.contains("**bold**"))
        #expect(imported.markdown.contains("Alpha"))
    }

    private func createTestPDF(at url: URL, pages: [String]) throws {
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let consumer = CGDataConsumer(url: url as CFURL),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let font = CTFontCreateWithName("Helvetica" as CFString, 14, nil)
        for text in pages {
            ctx.beginPDFPage(nil)
            let attrString = CFAttributedStringCreate(
                kCFAllocatorDefault,
                text as CFString,
                [kCTFontAttributeName: font] as CFDictionary
            )!
            let line = CTLineCreateWithAttributedString(attrString)
            ctx.textPosition = CGPoint(x: 72, y: 700)
            CTLineDraw(line, ctx)
            ctx.endPDFPage()
        }
        ctx.closePDF()
    }
}
