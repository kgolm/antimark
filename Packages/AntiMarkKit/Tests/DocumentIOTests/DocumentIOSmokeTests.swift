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

        // Verify osascript received exact uncorrupted argv paths
        let oArgs = try String(contentsOf: osaArgsLog, encoding: .utf8)
            .components(separatedBy: .newlines)
            .filter { !$0.isEmpty }
        #expect(oArgs.count == 4)
        #expect(oArgs[1] == "com.apple.Pages")
        #expect(oArgs[3] == pagesOut.path)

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
}
