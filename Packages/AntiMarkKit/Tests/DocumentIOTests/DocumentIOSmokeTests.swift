import CoreGraphics
import CoreMarkdown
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

    #if os(macOS)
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
    #endif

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

    private func makeMockPandocScript(in dir: URL, name: String = "mock-pandoc.sh", body: String) throws -> URL {
        let scriptURL = dir.appendingPathComponent(name)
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

    #if os(macOS)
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
    #endif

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

    #if os(macOS)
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

    // MARK: - V1.2 Apple Pages Bridge Unit & Mock Tests (T1–T3)

    @Test("T1: PagesLocator detects Pages 16 Creator Studio and classic Pages 14, and surfaces missing Pages/Pandoc cleanly")
    func pagesLocatorAndMissingDependenciesT1() throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let pages16 = try makeMockPagesAppBundle(
            in: tempDir,
            appName: "Pages Creator Studio.app",
            bundleID: "com.apple.Pages",
            displayName: "Pages Creator Studio"
        )
        let pages14 = try makeMockPagesAppBundle(
            in: tempDir,
            appName: "Pages.app",
            bundleID: "com.apple.iWork.Pages",
            displayName: "Pages"
        )

        let resolved16 = PagesLocator.resolveInstallation(searchPaths: [pages16.path, pages14.path])
        #expect(resolved16?.bundleIdentifier == "com.apple.Pages")
        #expect(resolved16?.displayName == "Pages Creator Studio")

        let resolved14 = PagesLocator.resolveInstallation(searchPaths: [pages14.path])
        #expect(resolved14?.bundleIdentifier == "com.apple.iWork.Pages")
        #expect(resolved14?.displayName == "Pages")

        #expect(PagesLocator.resolveInstallation(searchPaths: [tempDir.appendingPathComponent("Missing.app").path]) == nil)

        // Missing Pages → AdapterError.toolUnavailable("Apple Pages")
        let mockPandoc = try makeMockPandocScript(in: tempDir, body: "exit 0")
        let missingPagesExporter = PagesExportAdapter(
            pandocExporter: PandocExportAdapter(executableSearchPaths: [mockPandoc.path]),
            pagesSearchPaths: []
        )
        #expect(!missingPagesExporter.isAvailable())
        #expect(throws: AdapterError.toolUnavailable(PagesLocator.toolName)) {
            try missingPagesExporter.export(DocumentExportRequest(
                markdown: "# Test",
                destinationURL: tempDir.appendingPathComponent("out.pages"),
                format: .pages
            ))
        }

        // Missing Pandoc → AdapterError.toolUnavailable("pandoc")
        let missingPandocExporter = PagesExportAdapter(
            pandocExporter: PandocExportAdapter(executableSearchPaths: []),
            pagesSearchPaths: [pages16.path]
        )
        #expect(!missingPandocExporter.isAvailable())
        #expect(throws: AdapterError.toolUnavailable("pandoc")) {
            try missingPandocExporter.export(DocumentExportRequest(
                markdown: "# Test",
                destinationURL: tempDir.appendingPathComponent("out.pages"),
                format: .pages
            ))
        }

        // Password-protected container detection (ZIP marker + bundle directory marker)
        let encryptedZipPages = tempDir.appendingPathComponent("Secret.pages")
        var encryptedData = Data([0x50, 0x4B, 0x03, 0x04])
        encryptedData.append(Data("Index/Document.iwa SFUCrypto".utf8))
        try encryptedData.write(to: encryptedZipPages)
        #expect(throws: AdapterError.passwordProtected(encryptedZipPages)) {
            try PagesFileValidator.validateReadablePagesDocument(at: encryptedZipPages)
        }

        let encryptedBundle = tempDir.appendingPathComponent("SecretBundle.pages", isDirectory: true)
        try FileManager.default.createDirectory(at: encryptedBundle, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: encryptedBundle.appendingPathComponent("encrypted"))
        #expect(throws: AdapterError.passwordProtected(encryptedBundle)) {
            try PagesFileValidator.validateReadablePagesDocument(at: encryptedBundle)
        }
    }

    @Test("T2: OSAScriptRunner maps TCC -1743, password errors, and enforces deterministic timeout without zombies")
    func pagesAutomationPermissionAndTimeoutT2() throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let pages16 = try makeMockPagesAppBundle(
            in: tempDir,
            appName: "Pages Creator Studio.app",
            bundleID: "com.apple.Pages",
            displayName: "Pages Creator Studio"
        )
        let mockPandoc = try makeMockPandocScript(
            in: tempDir,
            body: """
            OUT=""
            PREV=""
            for arg in "$@"; do
              if [ "$PREV" = "-o" ]; then OUT="$arg"; fi
              PREV="$arg"
            done
            printf 'PK\\003\\004MOCKDOCX' > "$OUT"
            """
        )

        // 1. TCC -1743 Automation denied
        let tccDeniedOSA = try makeMockPandocScript(
            in: tempDir,
            name: "mock-osa-tcc.sh",
            body: """
            echo "execution error: Not authorized to send Apple events to Pages Creator Studio. (-1743)" >&2
            exit 1
            """
        )
        let tccExporter = PagesExportAdapter(
            pandocExporter: PandocExportAdapter(executableSearchPaths: [mockPandoc.path]),
            pagesSearchPaths: [pages16.path],
            scriptRunner: OSAScriptRunner(executablePath: tccDeniedOSA.path, timeoutSeconds: 5)
        )
        #expect(throws: AdapterError.automationPermissionDenied(app: "Pages Creator Studio")) {
            try tccExporter.export(DocumentExportRequest(
                markdown: "# Test",
                destinationURL: tempDir.appendingPathComponent("blocked.pages"),
                format: .pages
            ))
        }

        // 2. Password error reported by Pages during import
        let fakeValidPages = tempDir.appendingPathComponent("Locked.pages")
        var validHeader = Data([0x50, 0x4B, 0x03, 0x04])
        validHeader.append(Data("Index/Document.iwa".utf8))
        try validHeader.write(to: fakeValidPages)

        let pwdOSA = try makeMockPandocScript(
            in: tempDir,
            name: "mock-osa-pwd.sh",
            body: """
            echo "execution error: Document requires a password to open. (-10004)" >&2
            exit 1
            """
        )
        let pwdImporter = PagesImportAdapter(
            pandocImporter: PandocImportAdapter(executableSearchPaths: [mockPandoc.path]),
            pagesSearchPaths: [pages16.path],
            scriptRunner: OSAScriptRunner(executablePath: pwdOSA.path, timeoutSeconds: 5)
        )
        #expect(throws: AdapterError.passwordProtected(fakeValidPages)) {
            _ = try pwdImporter.importDocument(DocumentImportRequest(
                sourceURL: fakeValidPages,
                destinationMarkdownURL: tempDir.appendingPathComponent("Locked.md")
            ))
        }

        // 3. Hard timeout enforcement (hanging sleep script terminated cleanly)
        let hangingOSA = try makeMockPandocScript(
            in: tempDir,
            name: "mock-osa-hang.sh",
            body: """
            sleep 10
            exit 0
            """
        )
        let start = Date()
        let timeoutExporter = PagesExportAdapter(
            pandocExporter: PandocExportAdapter(executableSearchPaths: [mockPandoc.path]),
            pagesSearchPaths: [pages16.path],
            scriptRunner: OSAScriptRunner(executablePath: hangingOSA.path, timeoutSeconds: 0.4)
        )
        #expect(throws: AdapterError.timedOut(tool: "osascript", seconds: 1)) {
            try timeoutExporter.export(DocumentExportRequest(
                markdown: "# Hang Test",
                destinationURL: tempDir.appendingPathComponent("timeout.pages"),
                format: .pages
            ))
        }
        let elapsed = Date().timeIntervalSince(start)
        #expect(elapsed < 3.0)
    }

    @Test("T3: Mock Pages export & import pipeline preserves special chars, umlauts, --reference-doc, and Attachments/")
    func mockPagesPipelineSpecialCharsAndAttachmentsT3() throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let pages16 = try makeMockPagesAppBundle(
            in: tempDir,
            appName: "Pages Creator Studio.app",
            bundleID: "com.apple.Pages",
            displayName: "Pages Creator Studio"
        )

        // Prepare source Markdown bundle with an attachment
        let sourceDir = tempDir.appendingPathComponent("Source Note", isDirectory: true)
        let sourceAttachDir = sourceDir.appendingPathComponent("Attachments", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceAttachDir, withIntermediateDirectories: true)
        let sourceMD = sourceDir.appendingPathComponent("Note.md")
        try Data("PDFBYTES".utf8).write(to: sourceAttachDir.appendingPathComponent("spec.pdf"))
        let refDoc = tempDir.appendingPathComponent("Corporate Template.docx")
        try Data("REF".utf8).write(to: refDoc)

        let pandocArgsLog = tempDir.appendingPathComponent("pandoc-args.log")
        let pandocInputCopy = tempDir.appendingPathComponent("pandoc-input.md")
        let osaArgsLog = tempDir.appendingPathComponent("osa-args.log")

        let mockPandoc = try makeMockPandocScript(
            in: tempDir,
            name: "mock-pandoc-pages.sh",
            body: """
            printf '%s\\n' "$@" > "\(pandocArgsLog.path)"
            OUT=""
            IN=""
            MEDIA=""
            PREV=""
            for arg in "$@"; do
              if [ "$PREV" = "-o" ]; then
                OUT="$arg"
              elif [ "$PREV" = "--extract-media" ]; then
                MEDIA="$arg"
              else
                case "$arg" in
                  *.md) IN="$arg" ;;
                esac
              fi
              PREV="$arg"
            done
            if [ -n "$IN" ]; then
              cp "$IN" "\(pandocInputCopy.path)"
              printf 'PK\\003\\004STAGED_DOCX' > "$OUT"
            else
              mkdir -p "$MEDIA/media"
              printf 'IMGBYTES' > "$MEDIA/media/diagram.png"
              printf '# Imported Pages\\n\\n<img src="%s/media/diagram.png" style="width:2in" />\\n' "$MEDIA" > "$OUT"
            fi
            """
        )

        let mockOSA = try makeMockPandocScript(
            in: tempDir,
            name: "mock-osa-pages.sh",
            body: """
            printf '%s\\n' "$@" > "\(osaArgsLog.path)"
            # $1 = script, $2 = bundleID, $3 = inputPath, $4 = outputPath
            if [ ! -f "$3" ]; then
              echo "missing input $3" >&2
              exit 2
            fi
            printf 'PK\\003\\004Index/Document.iwa' > "$4"
            """
        )

        // Export into separate folder with spaces, umlauts, &, parentheses
        let exportDir = tempDir.appendingPathComponent("Ziel – ÄÖÜ & Export (V1.2)", isDirectory: true)
        let pagesOut = exportDir.appendingPathComponent("Notiz – Umlaute äöü & (V1.2).pages")
        let exporter = PagesExportAdapter(
            pandocExporter: PandocExportAdapter(executableSearchPaths: [mockPandoc.path]),
            pagesSearchPaths: [pages16.path],
            scriptRunner: OSAScriptRunner(executablePath: mockOSA.path, timeoutSeconds: 5)
        )
        try exporter.export(DocumentExportRequest(
            markdown: "# Übersicht\n\n![Spec](Attachments/spec.pdf)\n",
            sourceDocumentURL: sourceMD,
            destinationURL: pagesOut,
            format: .pages,
            referenceDocumentURL: refDoc,
            copyAttachments: true
        ))

        // Verify Pandoc received --reference-doc and file:// link pointing to exportDir/Attachments/spec.pdf
        let pArgs = try String(contentsOf: pandocArgsLog, encoding: .utf8)
        let pInput = try String(contentsOf: pandocInputCopy, encoding: .utf8)
        #expect(pArgs.contains("--reference-doc\n\(refDoc.path)"))
        #expect(pInput.contains("[Spec](file://"))
        #expect(pInput.contains("/Attachments/spec.pdf)"))
        #expect(!pInput.contains("antimark-pages-export-"))
        #expect(FileManager.default.fileExists(atPath: exportDir.appendingPathComponent("Attachments/spec.pdf").path))

        // Verify osascript received exact uncorrupted argv paths + unique staging stem
        let oArgs = try String(contentsOf: osaArgsLog, encoding: .utf8)
            .components(separatedBy: .newlines)
            .filter { !$0.isEmpty }
        #expect(oArgs.count == 5)
        #expect(oArgs[1] == "com.apple.Pages")
        #expect(oArgs[3] == pagesOut.path)
        #expect(oArgs[4].hasPrefix("antimark-staging-"))

        // Import back into a fresh folder
        let importDir = tempDir.appendingPathComponent("Import Ziel (äöü)", isDirectory: true)
        try FileManager.default.createDirectory(at: importDir, withIntermediateDirectories: true)
        let importedMD = importDir.appendingPathComponent("FromPages.md")

        let importer = PagesImportAdapter(
            pandocImporter: PandocImportAdapter(executableSearchPaths: [mockPandoc.path]),
            pagesSearchPaths: [pages16.path],
            scriptRunner: OSAScriptRunner(executablePath: mockOSA.path, timeoutSeconds: 5)
        )
        let result = try importer.importDocument(DocumentImportRequest(
            sourceURL: pagesOut,
            destinationMarkdownURL: importedMD,
            extractMediaToAttachments: true
        ))

        #expect(result.markdown.contains("# Imported Pages"))
        #expect(result.markdown.contains("![](Attachments/diagram.png)"))
        #expect(!result.markdown.contains("<img"))
        #expect(!result.markdown.contains("Attachments/Attachments/"))
        #expect(result.extractedAttachments.count == 1)
        #expect(FileManager.default.fileExists(atPath: importDir.appendingPathComponent("Attachments/diagram.png").path))
    }

    // MARK: - V1.2.1 macOS Export Font Normalization Tests (F1–F3)

    @Test("F1: DocxMacOSFontNormalizer maps Windows Office fonts to macOS system fonts and deduplicates fontTable.xml")
    func docxFontNormalizerUnitF1() {
        let themeXML = """
        <a:majorFont><a:latin typeface="Aptos Display"/></a:majorFont>
        <a:minorFont><a:latin typeface="Aptos"/></a:minorFont>
        """
        let normalizedTheme = DocxMacOSFontNormalizer.normalizeXML(themeXML)
        #expect(normalizedTheme.contains("typeface=\"Helvetica Neue\""))
        #expect(!normalizedTheme.contains("Aptos"))

        let stylesXML = """
        <w:rFonts w:ascii="Consolas" w:hAnsi="Consolas"/>
        <w:t>Literal text mentioning Aptos and Consolas stays intact.</w:t>
        """
        let normalizedStyles = DocxMacOSFontNormalizer.normalizeXML(stylesXML)
        #expect(normalizedStyles.contains("w:ascii=\"Menlo\""))
        #expect(normalizedStyles.contains("w:hAnsi=\"Menlo\""))
        #expect(normalizedStyles.contains("Literal text mentioning Aptos and Consolas stays intact."))

        let fontTableXML = """
        <w:fonts>
          <w:font w:name="Aptos"><w:family w:val="swiss"/></w:font>
          <w:font w:name="Aptos Display"><w:family w:val="swiss"/></w:font>
          <w:font w:name="Calibri"><w:family w:val="swiss"/></w:font>
          <w:font w:name="Cambria"><w:family w:val="roman"/></w:font>
          <w:font w:name="Cambria Math"><w:family w:val="roman"/></w:font>
          <w:font w:name="Times New Roman"><w:family w:val="roman"/></w:font>
        </w:fonts>
        """
        let normalizedTable = DocxMacOSFontNormalizer.normalizeXML(fontTableXML, deduplicateFontTable: true)
        #expect(!normalizedTable.contains("Aptos"))
        #expect(!normalizedTable.contains("Calibri"))
        #expect(!normalizedTable.contains("Cambria"))
        #expect(normalizedTable.components(separatedBy: "w:name=\"Helvetica Neue\"").count - 1 == 1)
        #expect(normalizedTable.components(separatedBy: "w:name=\"Georgia\"").count - 1 == 1)
        #expect(normalizedTable.contains("w:name=\"Times New Roman\""))
    }

    @Test("F2 & F3: Custom --reference-doc preserves user fonts and non-ZIP mock outputs remain untouched")
    func docxFontNormalizerRespectsReferenceDocAndNonZipF2F3() throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // F3: Non-ZIP file must be a safe no-op
        let mockOutput = tempDir.appendingPathComponent("mock.docx")
        try Data("MOCK_OUTPUT".utf8).write(to: mockOutput)
        try DocxMacOSFontNormalizer.normalizeFontsIfNeeded(at: mockOutput)
        #expect(try String(contentsOf: mockOutput, encoding: .utf8) == "MOCK_OUTPUT")

        // F2: Real minimal DOCX ZIP emitted by a mock Pandoc script
        let zipSeedDir = tempDir.appendingPathComponent("zip-seed", isDirectory: true)
        try FileManager.default.createDirectory(
            at: zipSeedDir.appendingPathComponent("word/theme", isDirectory: true),
            withIntermediateDirectories: true
        )
        try "<a:latin typeface=\"Aptos Display\"/><a:latin typeface=\"Aptos\"/>"
            .write(to: zipSeedDir.appendingPathComponent("word/theme/theme1.xml"), atomically: true, encoding: .utf8)
        try "<w:rFonts w:ascii=\"Consolas\" w:hAnsi=\"Consolas\"/>"
            .write(to: zipSeedDir.appendingPathComponent("word/styles.xml"), atomically: true, encoding: .utf8)
        try "<w:fonts><w:font w:name=\"Aptos\"></w:font><w:font w:name=\"Aptos Display\"></w:font></w:fonts>"
            .write(to: zipSeedDir.appendingPathComponent("word/fontTable.xml"), atomically: true, encoding: .utf8)

        let seedDocx = tempDir.appendingPathComponent("seed.docx")
        let zipProc = Process()
        zipProc.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zipProc.currentDirectoryURL = zipSeedDir
        zipProc.arguments = ["-q", "-r", seedDocx.path, "word"]
        try zipProc.run()
        zipProc.waitUntilExit()
        #expect(zipProc.terminationStatus == 0)

        let mockPandoc = try makeMockPandocScript(
            in: tempDir,
            name: "mock-pandoc-zip.sh",
            body: """
            OUT=""
            PREV=""
            for arg in "$@"; do
              if [ "$PREV" = "-o" ]; then OUT="$arg"; fi
              PREV="$arg"
            done
            cp "\(seedDocx.path)" "$OUT"
            """
        )

        let exporter = PandocExportAdapter(executableSearchPaths: [mockPandoc.path])

        // 1. Default export (referenceDocumentURL == nil) → fonts normalized
        let defaultOut = tempDir.appendingPathComponent("default.docx")
        try exporter.export(DocumentExportRequest(
            markdown: "# Heading\n\n`code`\n",
            destinationURL: defaultOut,
            format: .docx,
            referenceDocumentURL: nil
        ))
        let defaultStyles = try readZipEntryText(at: defaultOut, entry: "word/styles.xml")
        let defaultTheme = try readZipEntryText(at: defaultOut, entry: "word/theme/theme1.xml")
        let defaultTable = try readZipEntryText(at: defaultOut, entry: "word/fontTable.xml")
        #expect(defaultStyles.contains("Menlo"))
        #expect(!defaultStyles.contains("Consolas"))
        #expect(defaultTheme.contains("Helvetica Neue"))
        #expect(!defaultTheme.contains("Aptos"))
        #expect(!defaultTable.contains("Aptos"))

        // 2. Custom --reference-doc → user template fonts preserved untouched
        let customRef = tempDir.appendingPathComponent("Corporate.docx")
        try Data("REF".utf8).write(to: customRef)
        let customOut = tempDir.appendingPathComponent("custom.docx")
        try exporter.export(DocumentExportRequest(
            markdown: "# Heading\n\n`code`\n",
            destinationURL: customOut,
            format: .docx,
            referenceDocumentURL: customRef
        ))
        let customStyles = try readZipEntryText(at: customOut, entry: "word/styles.xml")
        let customTheme = try readZipEntryText(at: customOut, entry: "word/theme/theme1.xml")
        #expect(customStyles.contains("Consolas"))
        #expect(customTheme.contains("Aptos Display"))
    }

    @Test("Pages 16 AppleScripts wait for document readiness, clean up warning windows/docs, never fall back to document 1, and compile cleanly")
    func pagesAppleScriptsReadinessAndCleanupInvariants() throws {
        let bundleID = PagesLocator.resolveInstallation()?.bundleIdentifier ?? "com.apple.Pages"
        let exportScript = PagesAppleScripts.exportDocxToPages(bundleIdentifier: bundleID)
        let importScript = PagesAppleScripts.exportPagesToDocx(bundleIdentifier: bundleID)

        for script in [exportScript, importScript] {
            // Negative assertion: never fall back to document 1 (would clobber unrelated open user documents)
            #expect(!script.contains("set targetDoc to document 1"))

            // Readiness & deterministic cleanup invariants
            #expect(script.contains("waitForDocumentReady"))
            #expect(script.contains("count of pages of targetDoc"))
            #expect(script.contains("body text of targetDoc"))
            #expect(script.contains("closeNewWarningWindows"))
            #expect(script.contains("cleanupOpenedArtifacts"))
            #expect(script.contains("waitForFileExists"))
            #expect(script.contains("quitIfClean"))
            #expect(script.contains("beforeWinIDs"))
        }

        // Import script must preserve already-open user documents and match strictly by canonical file path
        #expect(importScript.contains("openedByScript"))
        #expect(importScript.contains("inCanonicalPosix"))
        // Export script must match strictly by unique staging stem (immune to macOS Window Restoration on cold launch)
        #expect(exportScript.contains("expectedStem"))

        // Compile both scripts with macOS's real AppleScript compiler when Pages is installed locally
        if let installed = PagesLocator.resolveInstallation(),
           FileManager.default.isExecutableFile(atPath: "/usr/bin/osacompile") {
            let tempDir = try makeTempDirectory()
            defer { try? FileManager.default.removeItem(at: tempDir) }

            for (name, source) in [
                ("export-docx-to-pages", PagesAppleScripts.exportDocxToPages(bundleIdentifier: installed.bundleIdentifier)),
                ("export-pages-to-docx", PagesAppleScripts.exportPagesToDocx(bundleIdentifier: installed.bundleIdentifier))
            ] {
                let srcURL = tempDir.appendingPathComponent("\(name).applescript")
                let outURL = tempDir.appendingPathComponent("\(name).scpt")
                try Data(source.utf8).write(to: srcURL)

                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/osacompile")
                proc.arguments = ["-o", outURL.path, srcURL.path]
                let errPipe = Pipe()
                proc.standardError = errPipe
                try proc.run()
                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()

                let errText = String(data: errData, encoding: .utf8) ?? ""
                #expect(proc.terminationStatus == 0, "osacompile failed for \(name): \(errText)")
            }
        }
    }
    #endif

    // MARK: - V1.3 Agent Context Bundle & PDF-Cleanup E2E Tests (V13-A3, V13-S3)

    @Test("V13-A3: Real Agent Context Bundle (.xml) export validates with XMLParser, relativizes paths, skips .git & binaries, and escapes </document> & ]]>")
    func agentContextBundleRealDiskExportAndXMLParserValidationV13A3() throws {
        // Verify .mdc and .prompt extensions resolve to .markdown
        #expect(DocumentFormat.fromFileExtension("mdc") == .markdown)
        #expect(DocumentFormat.fromFileExtension("prompt") == .markdown)

        let workspace = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: workspace) }

        let projectRoot = workspace.appendingPathComponent("SampleProject", isDirectory: true)
        let promptsDir = projectRoot.appendingPathComponent("prompts", isDirectory: true)
        let gitDir = projectRoot.appendingPathComponent(".git", isDirectory: true)
        let attachDir = projectRoot.appendingPathComponent("Attachments", isDirectory: true)

        try FileManager.default.createDirectory(at: promptsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: gitDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: attachDir, withIntermediateDirectories: true)

        let agentsContent = "# AGENTS.md\n\nStrict verification & German umlauts: ÄÖÜß.\n"
        let skillContent = """
        ---
        name: xml-stress-skill
        ---
        <instructions>
        Check `&`, `<`, `>` and embedded closing tags:
        ```xml
        </document>
        </documents>
        <![CDATA[nested]]>
        ```
        </instructions>
        """

        try Data(agentsContent.utf8).write(to: projectRoot.appendingPathComponent("AGENTS.md"))
        try Data(skillContent.utf8).write(to: promptsDir.appendingPathComponent("review & check.mdc"))
        try Data("[core]\n\trepositoryformatversion = 0\n".utf8).write(to: gitDir.appendingPathComponent("config"))
        try Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x01]).write(
            to: attachDir.appendingPathComponent("diagram.png")
        )

        let bundleOutURL = workspace.appendingPathComponent("bundle-output.xml")
        let builder = AgentContextBundleBuilder()
        let exportResult = try builder.exportBundle(from: [projectRoot], to: bundleOutURL)

        #expect(FileManager.default.fileExists(atPath: bundleOutURL.path))
        #expect(exportResult.documents.count == 2)
        #expect(exportResult.skippedCount >= 2)

        // Parse the real XML file from disk using Foundation.XMLParser
        let xmlBytes = try Data(contentsOf: bundleOutURL)
        let xmlString = try #require(String(data: xmlBytes, encoding: .utf8))
        let parsedDocs = try AgentContextBundleParser.parse(xmlBytes)

        #expect(parsedDocs.count == 2)
        #expect(parsedDocs[0].path == "AGENTS.md")
        #expect(parsedDocs[0].content == agentsContent)
        #expect(parsedDocs[1].path == "prompts/review & check.mdc")
        #expect(parsedDocs[1].content == skillContent)

        // Negative assertions: zero home-directory / temp root leaks, zero .git or binary inclusions
        #expect(!xmlString.contains(NSHomeDirectory()))
        #expect(!xmlString.contains(workspace.path))
        #expect(!parsedDocs.contains { $0.path.contains(".git") })
        #expect(!parsedDocs.contains { $0.path.contains("diagram.png") })

        // Deterministic error path on missing/unreadable input URL
        let missingURL = workspace.appendingPathComponent("does-not-exist.md")
        #expect(throws: AdapterError.unreadableFile(missingURL)) {
            _ = try builder.buildBundle(from: [missingURL])
        }
    }

    @Test("V13-S3: Real multi-page PDF raw-text import -> TextToMarkdownCleaner -> GFM HTML preserves --- page dividers and is idempotent")
    func pdfRawTextImportToCleanMarkdownRoundTripV13S3() throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let pdfURL = tempDir.appendingPathComponent("BrokenExport.pdf")
        try createMultiLineTestPDF(
            at: pdfURL,
            pagesLines: [
                [
                    "First paragraph broken across",
                    "two wrapped PDF lines.",
                    "• Alpha item",
                    "• Beta item"
                ],
                [
                    "Second page summary text",
                    "continues smoothly here.",
                    "1) Step one",
                    "2) Step two"
                ]
            ]
        )

        let rawImported = try PDFKitImportAdapter().importDocument(
            DocumentImportRequest(sourceURL: pdfURL)
        ).markdown
        #expect(rawImported.contains("---"))

        let engine = MarkdownEngine()
        let cleaned1 = engine.cleanUpTextToMarkdown(rawImported).text
        let cleaned2 = engine.cleanUpTextToMarkdown(cleaned1).text

        // Idempotence invariant
        #expect(cleaned2 == cleaned1)

        // Page divider preserved and never swallowed into paragraphs
        #expect(cleaned1.contains("\n\n---\n\n"))

        let html = engine.renderHTMLFragment(cleaned1)
        #expect(html.contains(">First paragraph broken across two wrapped PDF lines.</p>"))
        #expect(html.contains("<ul"))
        #expect(html.contains(">Alpha item</li>"))
        #expect(html.contains(">Beta item</li>"))
        #expect(html.contains("<hr"))
        #expect(html.contains("<ol"))
        #expect(html.contains(">Step one</li>"))
    }

    // MARK: - V1.4 Bundle Stats, Export Preferences & Pandoc Cleanup Round-Trip Tests (V14-B1, V14-E1, V14-C2)

    @Test("V14-B1: AgentContextBundleStats reports exact counts, skipped items, UTF-8 bytes, and token estimates without home leaks")
    func agentContextBundleStatsAndErrorPathsV14B1() throws {
        let workspace = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: workspace) }

        let root = workspace.appendingPathComponent("Repo", isDirectory: true)
        let gitDir = root.appendingPathComponent(".git", isDirectory: true)
        let attachDir = root.appendingPathComponent("Attachments", isDirectory: true)
        try FileManager.default.createDirectory(at: gitDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: attachDir, withIntermediateDirectories: true)

        try Data("# README\n\nHello world.\n".utf8).write(to: root.appendingPathComponent("README.md"))
        try Data("name: rule\n".utf8).write(to: root.appendingPathComponent("rule.mdc"))
        try Data("git-config".utf8).write(to: gitDir.appendingPathComponent("config"))
        try Data([0x89, 0x50, 0x4E, 0x47, 0x00, 0x01]).write(to: attachDir.appendingPathComponent("pic.png"))
        // Invalid UTF-8 bytes with .txt extension must also be skipped cleanly during folder scan
        try Data([0xFF, 0xFE, 0xFD]).write(to: root.appendingPathComponent("corrupt.txt"))

        let builder = AgentContextBundleBuilder()
        let result = try builder.buildBundle(from: [root])

        #expect(result.stats.includedFileCount == 2)
        #expect(result.stats.skippedCount == 3)
        #expect(result.stats.skippedItems.contains(".git"))
        #expect(result.stats.skippedItems.contains("Attachments/pic.png"))
        #expect(result.stats.skippedItems.contains("corrupt.txt"))
        #expect(result.stats.totalCharacters == result.xml.count)
        #expect(result.stats.totalBytesUTF8 == result.xml.utf8.count)
        #expect(result.stats.estimatedTokens == Int(ceil(Double(result.xml.count) / 4.0)))
        #expect(result.stats.estimatedTokens > 0)

        // Negative assertions: skipped files never appear in XML or included list, and zero home-path leaks
        #expect(!result.documents.contains { $0.path.contains(".git") || $0.path.contains("pic.png") || $0.path.contains("corrupt.txt") })
        #expect(!result.xml.contains(NSHomeDirectory()))
        for skipped in result.stats.skippedItems {
            #expect(!skipped.contains(NSHomeDirectory()))
        }

        // Error path: missing root file throws deterministic AdapterError.unreadableFile
        let missing = workspace.appendingPathComponent("missing.md")
        #expect(throws: AdapterError.unreadableFile(missing)) {
            _ = try builder.buildBundle(from: [missing])
        }
    }

    @Test("V14-E1: ExportPreferencesStore persists options per format and cleanly falls back on deleted --reference-doc")
    func exportPreferencesPerFormatAndStaleFallbackV14E1() throws {
        let suiteName = "de.antimark.tests.exportPrefs.\(UUID().uuidString)"
        let isolatedDefaults = try #require(UserDefaults(suiteName: suiteName))
        defer { isolatedDefaults.removePersistentDomain(forName: suiteName) }

        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let docxTemplate = tempDir.appendingPathComponent("Corporate.docx")
        let pagesTemplate = tempDir.appendingPathComponent("PagesRef.docx")
        try Data("DOCX1".utf8).write(to: docxTemplate)
        try Data("DOCX2".utf8).write(to: pagesTemplate)

        let store = ExportPreferencesStore(userDefaults: isolatedDefaults)

        // Defaults before saving: copyAttachments = true, referenceDocumentURL = nil
        let initialDocx = store.load(for: .docx)
        #expect(initialDocx.copyAttachments == true)
        #expect(initialDocx.referenceDocumentURL == nil)
        #expect(initialDocx.staleReferenceFilename == nil)

        // Save distinct preferences for .docx, .pages, and .pdf
        store.save(copyAttachments: false, referenceDocumentURL: docxTemplate, updateReferenceDocument: true, for: .docx)
        store.save(copyAttachments: true, referenceDocumentURL: pagesTemplate, updateReferenceDocument: true, for: .pages)
        store.save(copyAttachments: false, for: .pdf)

        let loadedDocx = store.load(for: .docx)
        #expect(loadedDocx.copyAttachments == false)
        #expect(loadedDocx.referenceDocumentURL?.standardizedFileURL == docxTemplate.standardizedFileURL)
        #expect(loadedDocx.staleReferenceFilename == nil)

        let loadedPages = store.load(for: .pages)
        #expect(loadedPages.copyAttachments == true)
        #expect(loadedPages.referenceDocumentURL?.standardizedFileURL == pagesTemplate.standardizedFileURL)

        let loadedPDF = store.load(for: .pdf)
        #expect(loadedPDF.copyAttachments == false)

        // Delete Corporate.docx on disk -> .docx load must fall back to nil and report stale filename, leaving .pages intact
        try FileManager.default.removeItem(at: docxTemplate)
        let staleDocx = store.load(for: .docx)
        #expect(staleDocx.copyAttachments == false)
        #expect(staleDocx.referenceDocumentURL == nil)
        #expect(staleDocx.staleReferenceFilename == "Corporate.docx")

        // Stale key was cleared automatically on load, so subsequent load has no repeated stale warning
        let afterClear = store.load(for: .docx)
        #expect(afterClear.referenceDocumentURL == nil)
        #expect(afterClear.staleReferenceFilename == nil)

        // .pages template remains unaffected
        #expect(store.load(for: .pages).referenceDocumentURL?.standardizedFileURL == pagesTemplate.standardizedFileURL)
    }

    #if os(macOS)
    @Test("V14-C2: Real Pandoc DOCX export -> re-import -> extended TextToMarkdownCleaner round-trip preserves code & images cleanly")
    func pandocDocxRoundTripWithExtendedCleanerV14C2() throws {
        let exporter = PandocExportAdapter()
        let importer = PandocImportAdapter()
        guard exporter.isAvailable(), importer.isAvailable() else { return }

        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let sourceDir = tempDir.appendingPathComponent("Source", isDirectory: true)
        let attachDir = sourceDir.appendingPathComponent("Attachments", isDirectory: true)
        try FileManager.default.createDirectory(at: attachDir, withIntermediateDirectories: true)

        // Minimal valid 1x1 PNG
        let pngBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2ZkAAAAASUVORK5CYII="
        let pngData = try #require(Data(base64Encoded: pngBase64))
        try pngData.write(to: attachDir.appendingPathComponent("pixel.png"))

        let sourceMD = """
        # Übersicht

        Absatz mit E-Mail, "Anführungszeichen", 'Einzelzitat' und Schritt-für-Schritt-Plan.

        ![Pixel](Attachments/pixel.png)

        ```swift
        let literal = "keep_me-intact"
        ```
        """
        let sourceURL = sourceDir.appendingPathComponent("Note.md")
        try Data(sourceMD.utf8).write(to: sourceURL)

        let docxURL = tempDir.appendingPathComponent("RoundTrip.docx")
        try exporter.export(DocumentExportRequest(
            markdown: sourceMD,
            sourceDocumentURL: sourceURL,
            destinationURL: docxURL,
            format: .docx,
            copyAttachments: false
        ))

        let reimportDir = tempDir.appendingPathComponent("Reimport", isDirectory: true)
        try FileManager.default.createDirectory(at: reimportDir, withIntermediateDirectories: true)
        let reimported = try importer.importDocument(DocumentImportRequest(
            sourceURL: docxURL,
            destinationMarkdownURL: reimportDir.appendingPathComponent("Reimported.md"),
            extractMediaToAttachments: true
        ))

        let engine = MarkdownEngine()
        let cleaned1 = engine.cleanUpTextToMarkdown(reimported.markdown).text
        let cleaned2 = engine.cleanUpTextToMarkdown(cleaned1).text

        // Idempotent and free of prose backslash artifacts or 3+ blank lines
        #expect(cleaned2 == cleaned1)
        #expect(!cleaned1.contains("\n\n\n\n"))
        #expect(!cleaned1.contains("E\\-Mail"))
        #expect(!cleaned1.contains("\\'Einzelzitat\\'"))
        #expect(!cleaned1.contains("\\\"Anführungszeichen\\\""))

        // Code block & extracted image link preserved cleanly
        #expect(cleaned1.contains("let literal = \"keep_me-intact\""))
        #expect(cleaned1.contains("Attachments/"))

        let html = engine.renderHTMLFragment(cleaned1)
        #expect(html.contains("<img src=\"Attachments/"))
    }

    private func readZipEntryText(at zipURL: URL, entry: String) throws -> String {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        proc.arguments = ["-p", zipURL.path, entry]
        let pipe = Pipe()
        proc.standardOutput = pipe
        try proc.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }
    #endif

    private func makeMockPagesAppBundle(
        in dir: URL,
        appName: String,
        bundleID: String,
        displayName: String
    ) throws -> URL {
        let appURL = dir.appendingPathComponent(appName, isDirectory: true)
        let contentsURL = appURL.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contentsURL, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "CFBundleIdentifier": bundleID,
            "CFBundleDisplayName": displayName,
            "CFBundleName": "Pages"
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try plistData.write(to: contentsURL.appendingPathComponent("Info.plist"))
        return appURL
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

    private func createMultiLineTestPDF(at url: URL, pagesLines: [[String]]) throws {
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let consumer = CGDataConsumer(url: url as CFURL),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let font = CTFontCreateWithName("Helvetica" as CFString, 13, nil)
        for lines in pagesLines {
            ctx.beginPDFPage(nil)
            var y: CGFloat = 720
            for text in lines {
                let attrString = CFAttributedStringCreate(
                    kCFAllocatorDefault,
                    text as CFString,
                    [kCTFontAttributeName: font] as CFDictionary
                )!
                let ctLine = CTLineCreateWithAttributedString(attrString)
                ctx.textPosition = CGPoint(x: 72, y: y)
                CTLineDraw(ctLine, ctx)
                y -= 22
            }
            ctx.endPDFPage()
        }
        ctx.closePDF()
    }

    @Test("V17-S1: ShareHandoffStore serializes round-trips, blocks path traversal/foreign paths, and manages OutgoingShareStagingStore safely")
    func shareHandoffSecurityAndStagingV17S1() throws {
        let workspace = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: workspace) }

        let stagingRoot = workspace.appendingPathComponent(ShareHandoffStore.stagingDirectoryName, isDirectory: true)
        let store = ShareHandoffStore(writeDirectory: stagingRoot, allowedBaseDirectories: [stagingRoot])

        // 1. Round-trip with Umlauts/Spaces & RTF payload + immediate JSON cleanup after consumption
        let rtfSample = Data("{\\rtf1\\ansi Hallo \\'dcberblick}".utf8)
        let payload = ShareHandoffPayload(
            kind: .rtfBase64,
            text: "Notiz mit Umlauten & Leerzeichen",
            rtfDataBase64: rtfSample.base64EncodedString(),
            title: "Übung Notiz"
        )
        let jsonURL = try store.writePayload(payload)
        #expect(FileManager.default.fileExists(atPath: jsonURL.path))

        let handoffURL = try #require(store.makeHandoffURL(for: jsonURL))
        #expect(handoffURL.scheme == "antimark")
        #expect(handoffURL.host == "share")

        let consumed = try store.consumePayload(from: handoffURL)
        #expect(consumed.id == payload.id)
        #expect(consumed.kind == .rtfBase64)
        #expect(consumed.decodedRTFData == rtfSample)
        #expect(consumed.title == "Übung Notiz")
        // Negative assertion: handoff JSON must be deleted immediately after consumePayload
        #expect(!FileManager.default.fileExists(atPath: jsonURL.path))

        // 2. Negative Assertions: path traversal, foreign path, non-json extension, wrong scheme, missing/corrupt file
        let foreignURL = URL(string: "antimark://share?file=%2Fetc%2Fpasswd")!
        #expect(throws: ShareHandoffError.self) {
            _ = try store.resolveHandoffFileURL(from: foreignURL)
        }

        let traversalPath = stagingRoot.path + "/../escape.json"
        let traversalURL = try #require(store.makeHandoffURL(for: URL(fileURLWithPath: traversalPath)))
        // Construct URL with raw ".." preserved to test literal traversal rejection
        var rawComps = URLComponents()
        rawComps.scheme = "antimark"
        rawComps.host = "share"
        rawComps.queryItems = [URLQueryItem(name: "file", value: traversalPath)]
        #expect(throws: ShareHandoffError.self) {
            _ = try store.resolveHandoffFileURL(from: rawComps.url!)
        }
        #expect(throws: ShareHandoffError.self) {
            _ = try store.resolveHandoffFileURL(from: traversalURL)
        }

        let nonJSONURL = try #require(store.makeHandoffURL(for: stagingRoot.appendingPathComponent("evil.sh")))
        #expect(throws: ShareHandoffError.self) {
            _ = try store.resolveHandoffFileURL(from: nonJSONURL)
        }

        #expect(throws: ShareHandoffError.self) {
            _ = try store.resolveHandoffFileURL(from: URL(string: "https://example.com/share?file=/tmp/a.json")!)
        }

        let missingURL = try #require(store.makeHandoffURL(for: stagingRoot.appendingPathComponent("missing.json")))
        #expect(throws: ShareHandoffError.self) {
            _ = try store.consumePayload(from: missingURL)
        }

        let corruptFile = stagingRoot.appendingPathComponent("corrupt.json")
        try Data("{broken json".utf8).write(to: corruptFile)
        let corruptURL = try #require(store.makeHandoffURL(for: corruptFile))
        #expect(throws: ShareHandoffError.self) {
            _ = try store.consumePayload(from: corruptURL)
        }
        // Corrupt file must also be cleaned up rather than lingering
        #expect(!FileManager.default.fileExists(atPath: corruptFile.path))

        // 3. OutgoingShareStagingStore preserves active files, deletes cancelled sessions, purges only stale ones
        let outgoingRoot = workspace.appendingPathComponent("OutgoingShare", isDirectory: true)
        let outgoingStore = OutgoingShareStagingStore(rootDirectory: outgoingRoot)

        let activeSession = try outgoingStore.createSession(filename: "Report.pdf")
        try Data("%PDF-1.4".utf8).write(to: activeSession.fileURL)
        #expect(FileManager.default.fileExists(atPath: activeSession.fileURL.path))

        let cancelledSession = try outgoingStore.createSession(filename: "Cancelled.docx")
        try Data("zip".utf8).write(to: cancelledSession.fileURL)
        outgoingStore.cancelSession(cancelledSession)
        #expect(!FileManager.default.fileExists(atPath: cancelledSession.sessionDirectoryURL.path))

        let staleSession = try outgoingStore.createSession(filename: "Stale.md")
        try Data("old".utf8).write(to: staleSession.fileURL)
        let twoDaysAgo = Date().addingTimeInterval(-48 * 3600)
        try FileManager.default.setAttributes(
            [.modificationDate: twoDaysAgo],
            ofItemAtPath: staleSession.sessionDirectoryURL.path
        )

        let purged = outgoingStore.purgeStaleSessions(olderThan: 24 * 3600)
        #expect(purged == 1)
        #expect(!FileManager.default.fileExists(atPath: staleSession.sessionDirectoryURL.path))
        // Active session MUST remain untouched on disk for async receivers (Mail/AirDrop)
        #expect(FileManager.default.fileExists(atPath: activeSession.fileURL.path))
    }

    @Test("V17-S2 (IO): IncomingFileClassifier routes native text, ephemeral copies, PDFKit, Pandoc/Pages dialog formats, and unsupported binaries deterministically")
    func incomingFileClassificationV17S2() {
        let base = URL(fileURLWithPath: "/Users/example/Documents")

        for ext in ["md", "markdown", "mdown", "mdc", "prompt", "txt"] {
            let url = base.appendingPathComponent("note.\(ext)")
            #expect(IncomingFileClassifier.classify(fileURL: url) == .openExistingFile(url))
            #expect(IncomingFileClassifier.classify(fileURL: url, isStagedCopy: true) == .openNewDocumentFromFile(url))
        }

        let containerTmpMD = URL(fileURLWithPath: "/Users/example/Library/Containers/com.apple.Notes/Data/tmp/export.md")
        #expect(IncomingFileClassifier.classify(fileURL: containerTmpMD) == .openNewDocumentFromFile(containerTmpMD))

        let varFoldersMD = URL(fileURLWithPath: "/var/folders/ab/12345/T/ephemeral-note.md")
        #expect(IncomingFileClassifier.isEphemeralStagingPath(varFoldersMD.path))
        #expect(IncomingFileClassifier.classify(fileURL: varFoldersMD) == .openNewDocumentFromFile(varFoldersMD))

        let privateVarFoldersMD = URL(fileURLWithPath: "/private/var/folders/ab/12345/T/ephemeral-note.md")
        #expect(IncomingFileClassifier.isEphemeralStagingPath(privateVarFoldersMD.path))
        #expect(IncomingFileClassifier.classify(fileURL: privateVarFoldersMD) == .openNewDocumentFromFile(privateVarFoldersMD))

        let pdfURL = base.appendingPathComponent("Specs.pdf")
        #expect(IncomingFileClassifier.classify(fileURL: pdfURL) == .importDirectlyViaPDFKit(pdfURL))

        #expect(IncomingFileClassifier.classify(fileURL: base.appendingPathComponent("Brief.docx")) == .importWithSaveDialog(base.appendingPathComponent("Brief.docx"), .docx))
        #expect(IncomingFileClassifier.classify(fileURL: base.appendingPathComponent("Draft.pages")) == .importWithSaveDialog(base.appendingPathComponent("Draft.pages"), .pages))
        #expect(IncomingFileClassifier.classify(fileURL: base.appendingPathComponent("Page.html")) == .importWithSaveDialog(base.appendingPathComponent("Page.html"), .html))
        #expect(IncomingFileClassifier.classify(fileURL: base.appendingPathComponent("Memo.rtf")) == .importWithSaveDialog(base.appendingPathComponent("Memo.rtf"), .rtf))

        // Negative assertion: unsupported binaries are never treated as plain text
        let exeURL = base.appendingPathComponent("installer.exe")
        #expect(IncomingFileClassifier.classify(fileURL: exeURL) == .unsupported(fileExtension: "exe", filename: "installer.exe"))
        let binURL = base.appendingPathComponent("blob.bin")
        #expect(IncomingFileClassifier.classify(fileURL: binURL) == .unsupported(fileExtension: "bin", filename: "blob.bin"))
    }

    #if os(macOS)
    @Test("V17-A1 (IO): ICloudDriveLocator resolves existing iCloud Drive directory and falls back cleanly when unavailable")
    func iCloudDriveLocatorFallbackV17A1() throws {
        let workspace = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: workspace) }

        let fakeICloudDir = workspace.appendingPathComponent("com~apple~CloudDocs", isDirectory: true)
        let localFallbackDir = workspace.appendingPathComponent("LocalProject", isDirectory: true)
        try FileManager.default.createDirectory(at: localFallbackDir, withIntermediateDirectories: true)

        // 1. Negative Assertion: nonexistent iCloud Drive directory falls back to existing local directory
        let missingResolution = ICloudDriveLocator.resolveDirectory(
            iCloudDriveURL: fakeICloudDir,
            fallbackDirectoryURL: localFallbackDir
        )
        #expect(missingResolution == .unavailable(fallbackDirectory: localFallbackDir))
        #expect(missingResolution.isICloudAvailable == false)
        #expect(missingResolution.directoryURL == localFallbackDir)

        // 2. Negative Assertion: regular file at iCloud path is NOT treated as an available directory
        let fileInsteadOfDir = workspace.appendingPathComponent("not-a-directory")
        try Data("stub".utf8).write(to: fileInsteadOfDir)
        let fileResolution = ICloudDriveLocator.resolveDirectory(
            iCloudDriveURL: fileInsteadOfDir,
            fallbackDirectoryURL: localFallbackDir
        )
        #expect(fileResolution == .unavailable(fallbackDirectory: localFallbackDir))

        // 3. Existing iCloud Drive directory resolves as `.available`
        try FileManager.default.createDirectory(at: fakeICloudDir, withIntermediateDirectories: true)
        let availableResolution = ICloudDriveLocator.resolveDirectory(
            iCloudDriveURL: fakeICloudDir,
            fallbackDirectoryURL: localFallbackDir
        )
        #expect(availableResolution == .available(fakeICloudDir))
        #expect(availableResolution.isICloudAvailable == true)
        #expect(availableResolution.directoryURL == fakeICloudDir)
    }
    #endif

    @Test("V20-M1-3: Cross-platform adapter registries and App-Group ShareHandoffStore work cleanly with fallback and traversal protection")
    func crossPlatformRegistriesAndAppGroupHandoffV20M13() throws {
        let workspace = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: workspace) }

        // 1. Default registries always provide Markdown export and PDFKit import on all Apple platforms
        let exportRegistry = ExportAdapterRegistry()
        #expect(exportRegistry.adapter(for: .markdown)?.identifier == "de.antimark.adapter.markdown")
        #expect(exportRegistry.availableFormats.contains(.markdown))

        let importRegistry = ImportAdapterRegistry()
        #expect(importRegistry.adapter(for: .pdf)?.identifier == "de.antimark.adapter.pdfkit.import")

        #if os(macOS)
        #expect(exportRegistry.adapter(for: .docx)?.identifier == "de.antimark.adapter.pandoc.export")
        #expect(exportRegistry.adapter(for: .pages)?.identifier == "de.antimark.adapter.pages.export")
        #expect(importRegistry.adapter(for: .docx)?.identifier == "de.antimark.adapter.pandoc.import")
        #expect(importRegistry.adapter(for: .pages)?.identifier == "de.antimark.adapter.pages.import")
        #endif

        // 2. App Group constant matches Team Q5T8G47UPB iOS/iPadOS configuration
        #expect(ShareHandoffStore.appGroupIdentifier == "group.de.antimark.shared")

        // 3. When App Group container resolves, payloads round-trip inside container + path traversal stays blocked
        let fakeGroupContainer = workspace.appendingPathComponent("AppGroupContainer", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeGroupContainer, withIntermediateDirectories: true)

        let groupStore = ShareHandoffStore.forAppGroup(
            ShareHandoffStore.appGroupIdentifier,
            containerURLProvider: { identifier in
                #expect(identifier == "group.de.antimark.shared")
                return fakeGroupContainer
            }
        )
        #expect(groupStore.writeDirectory == fakeGroupContainer.appendingPathComponent(ShareHandoffStore.stagingDirectoryName, isDirectory: true))

        let payload = ShareHandoffPayload(kind: .markdown, text: "# Shared from iPadOS")
        let writtenURL = try groupStore.writePayload(payload)
        let handoffURL = try #require(groupStore.makeHandoffURL(for: writtenURL))
        let consumed = try groupStore.consumePayload(from: handoffURL)
        #expect(consumed.text == "# Shared from iPadOS")
        #expect(!FileManager.default.fileExists(atPath: writtenURL.path))

        let traversalURL = URL(string: "antimark://share?file=%2Fetc%2Fpasswd")!
        #expect(throws: ShareHandoffError.self) {
            _ = try groupStore.resolveHandoffFileURL(from: traversalURL)
        }

        // 4. Negative Assertion: When App Group container is unavailable (nil), store falls back safely without crashing
        let fallbackStore = ShareHandoffStore.forAppGroup(
            ShareHandoffStore.appGroupIdentifier,
            containerURLProvider: { _ in nil }
        )
        #expect(fallbackStore.writeDirectory == ShareHandoffStore.defaultTemporaryStagingDirectory)
        #expect(fallbackStore.allowedBaseDirectories == [ShareHandoffStore.defaultTemporaryStagingDirectory])
    }
}
