import CoreMarkdown
import DocumentIO
import Foundation
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import AntiMark

final class AntiMarkTests: XCTestCase {
    private func goldenMasterRoot() throws -> URL {
        let bundle = Bundle(for: Self.self)
        return try XCTUnwrap(
            bundle.url(forResource: "GoldenMaster", withExtension: nil),
            "GoldenMaster fixtures folder must be bundled with AntiMarkTests"
        )
    }

    func testGoldenMasterEmptyNoteRendersAppleTagAndHeading() throws {
        let root = try goldenMasterRoot()
        let url = root.appendingPathComponent("Empty Note/Empty Note.md")
        let source = try DocumentStore().readText(at: url)
        let html = MarkdownEngine().renderHTMLFragment(source)

        XCTAssertTrue(html.contains("<h1"))
        XCTAssertTrue(html.contains("Empty Note"))
        XCTAssertTrue(html.contains("<span class=\"apple-tag\">#Fixtures</span>"))
    }

    func testGoldenMasterRichElementsNoteRendersAllAppleNotesConstructs() throws {
        let root = try goldenMasterRoot()
        let url = root.appendingPathComponent("Rich Elements Note/Rich Elements Note.md")
        let source = try DocumentStore().readText(at: url)
        let engine = MarkdownEngine()
        let html = engine.renderHTMLFragment(source)

        XCTAssertTrue(html.contains("<h1"))
        XCTAssertTrue(html.contains("<h2"))
        XCTAssertTrue(html.contains("<h3"))
        XCTAssertTrue(html.contains("data-checkbox-index=\"0\""))
        XCTAssertTrue(html.contains("data-checkbox-index=\"3\" checked"))
        XCTAssertTrue(html.contains("<table>"))
        XCTAssertTrue(html.contains("<pre"))
        XCTAssertTrue(html.contains("<blockquote"))
        XCTAssertTrue(html.contains("<ol"))
        XCTAssertTrue(html.contains("<ul"))

        // Toggling a checkbox twice returns the exact byte-identical source
        let toggled = engine.toggleCheckbox(in: source, atCheckboxIndex: 0)
        XCTAssertNotEqual(toggled, source)
        let restored = engine.toggleCheckbox(in: toggled, atCheckboxIndex: 0)
        XCTAssertEqual(restored, source)
    }

    func testGoldenMasterAttachmentsNoteClassifiesAndRendersAllAttachmentTypes() throws {
        let root = try goldenMasterRoot()
        let url = root.appendingPathComponent("Attachments Note/Attachments Note.md")
        let source = try DocumentStore().readText(at: url)
        let engine = MarkdownEngine()

        let refs = engine.extractAttachmentReferences(from: source)
        XCTAssertEqual(refs.count, 6)
        XCTAssertEqual(refs.filter { $0.kind == .image }.count, 2)
        XCTAssertEqual(refs.filter { $0.kind == .pdf }.count, 1)
        XCTAssertEqual(refs.filter { $0.kind == .audio }.count, 1)
        XCTAssertEqual(refs.filter { $0.kind == .document }.count, 2)

        let html = engine.renderHTMLFragment(source)
        XCTAssertTrue(html.contains("attachment-pdf"))
        XCTAssertTrue(html.contains("attachment-audio"))
        XCTAssertTrue(html.contains(">PAGES<"))
        XCTAssertTrue(html.contains(">DOCX<"))
        XCTAssertTrue(html.contains("<img src=\"Attachments/11111111-2222-3333-4444-555555555555.png\""))
        XCTAssertTrue(html.contains("<img src=\"Attachments/22222222-3333-4444-5555-666666666666.jpeg\""))
    }

    func testMarkdownDocumentPreservesUTF8RoundTrip() throws {
        let sample = "# Heading  \n  \nBody text with **bold** and `code`.  \n"
        let doc = MarkdownDocument(text: sample)
        XCTAssertEqual(doc.text, sample)
    }

    func testAppleNotesBundleRoundTripPreservesDirectoryAndAttachments() throws {
        let root = try goldenMasterRoot()
        let sourceBundle = root.appendingPathComponent("Attachments Note")

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("AntiMarkBundleRT-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let copiedBundle = tempRoot.appendingPathComponent("Attachments Note")
        try FileManager.default.copyItem(at: sourceBundle, to: copiedBundle)

        let mdURL = copiedBundle.appendingPathComponent("Attachments Note.md")
        let store = DocumentStore()
        let beforeBundle = store.inspectBundle(markdownFileURL: mdURL)
        XCTAssertTrue(beforeBundle.hasAttachmentsDirectory)
        XCTAssertEqual(beforeBundle.attachmentFiles.count, 6)

        // Snapshot all attachment byte payloads before editing
        var beforePayloads: [String: Data] = [:]
        for file in beforeBundle.attachmentFiles {
            beforePayloads[file.lastPathComponent] = try Data(contentsOf: file)
        }

        // Open, resolve every attachment reference, toggle a checkbox, and save
        let originalText = try store.readText(at: mdURL)
        let engine = MarkdownEngine()
        let resolver = AssetResolver(documentURL: mdURL)

        let refs = engine.extractAttachmentReferences(from: originalText)
        XCTAssertEqual(refs.count, 6)
        for ref in refs {
            let resolvedURL = try XCTUnwrap(resolver.resolveLocalFileURL(for: ref.rawDestination))
            XCTAssertTrue(FileManager.default.fileExists(atPath: resolvedURL.path), "Missing resolved asset: \(ref.rawDestination)")
        }

        let edited = engine.toggleCheckbox(in: originalText, atCheckboxIndex: 0)
        try store.writeText(edited, to: mdURL)

        // Verify round-trip: Attachments folder untouched, links intact, edited markdown saved
        let afterBundle = store.inspectBundle(markdownFileURL: mdURL)
        XCTAssertEqual(afterBundle.attachmentFiles.map(\.lastPathComponent), beforeBundle.attachmentFiles.map(\.lastPathComponent))
        for file in afterBundle.attachmentFiles {
            XCTAssertEqual(try Data(contentsOf: file), beforePayloads[file.lastPathComponent])
        }
        let reloaded = try store.readText(at: mdURL)
        XCTAssertEqual(reloaded, edited)
        XCTAssertEqual(engine.toggleCheckbox(in: reloaded, atCheckboxIndex: 0), originalText)
    }

    @MainActor
    func testPasteboardCopyFormattedAndPasteAsMarkdownRoundTrip() throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        let bridge = PasteboardBridge()
        let sample = """
        # Meeting Notes

        Discuss **architecture** and *testing* with [Docs](https://example.com).

        - First item
        - Second item
        """

        bridge.copyFormattedForAppleNotes(sample, to: pasteboard)
        XCTAssertNotNil(pasteboard.string(forType: .html))
        XCTAssertNotNil(pasteboard.data(forType: .rtf))
        XCTAssertNotNil(pasteboard.string(forType: .string))

        let pasted = try bridge.readAsMarkdown(from: pasteboard, documentURL: nil)
        guard case .markdown(let converted) = pasted else {
            XCTFail("Expected converted markdown from HTML pasteboard")
            return
        }
        XCTAssertTrue(converted.contains("# Meeting Notes"))
        XCTAssertTrue(converted.contains("**architecture**"))
        XCTAssertTrue(converted.contains("*testing*"))
        XCTAssertTrue(converted.contains("[Docs](https://example.com)"))
        XCTAssertTrue(converted.contains("- First item"))
    }

    @MainActor
    func testPasteboardCopyAsMarkdownPreservesExactRawSyntax() throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        let bridge = PasteboardBridge()
        let raw = "# Title  \n  \n#Fixtures  \n- [x] Done  \n"
        bridge.copyAsMarkdown(raw, to: pasteboard)

        XCTAssertEqual(pasteboard.string(forType: .string), raw)
        XCTAssertNil(pasteboard.string(forType: .html))
    }

    @MainActor
    func testPasteboardImageSavesIntoAppleNotesAttachmentsDirectory() throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AntiMarkPasteImg-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let docURL = tempDir.appendingPathComponent("Note.md")
        try DocumentStore().writeText("# Note\n", to: docURL)

        // Valid 1x1 PNG bytes
        let pngBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
        let pngData = try XCTUnwrap(Data(base64Encoded: pngBase64))
        pasteboard.clearContents()
        pasteboard.setData(pngData, forType: .png)

        let bridge = PasteboardBridge()
        XCTAssertTrue(bridge.hasImageOnlyPayload(in: pasteboard))

        // Unsaved document should report requiresSavedDocumentForImage
        let unsavedResult = try bridge.readAsMarkdown(from: pasteboard, documentURL: nil)
        XCTAssertEqual(unsavedResult, .requiresSavedDocumentForImage)

        // Saved document persists to Attachments/<UUID>.png and returns Markdown link
        let savedResult = try bridge.readAsMarkdown(from: pasteboard, documentURL: docURL)
        guard case .markdown(let snippet) = savedResult else {
            XCTFail("Expected markdown image snippet")
            return
        }
        XCTAssertTrue(snippet.hasPrefix("![Image](Attachments/"))
        XCTAssertTrue(snippet.hasSuffix(".png)"))

        let bundle = DocumentStore().inspectBundle(markdownFileURL: docURL)
        XCTAssertTrue(bundle.hasAttachmentsDirectory)
        XCTAssertEqual(bundle.attachmentFiles.count, 1)
    }

    @MainActor
    func testPasteboardRTFOnlyConvertsToMarkdown() throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        let boldFont = NSFont.boldSystemFont(ofSize: 14)
        let attr = NSMutableAttributedString(string: "Hello ")
        attr.append(NSAttributedString(string: "Bold", attributes: [.font: boldFont]))
        let rtfData = try attr.data(
            from: NSRange(location: 0, length: attr.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        )
        pasteboard.clearContents()
        pasteboard.setData(rtfData, forType: .rtf)

        let bridge = PasteboardBridge()
        let result = try bridge.readAsMarkdown(from: pasteboard, documentURL: nil)
        guard case .markdown(let md) = result else {
            XCTFail("Expected markdown output from RTF pasteboard")
            return
        }
        XCTAssertTrue(md.contains("Hello"))
        XCTAssertTrue(md.contains("Bold"))
    }

    func testAIAgentControlFileRoundTripPreservesExactBytes() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AntiMarkAgentDoc-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let agentMarkdown = """
        ---
        role: coordinator
        ---

        # AGENTS.md

        ## Verification Gate
        1. `xcodebuild build`
        2. `xcodebuild test`

        #### Notes
        Do not reformat untouched lines.
        """
        let url = tempDir.appendingPathComponent("AGENTS.md")
        let store = DocumentStore()
        try store.writeText(agentMarkdown, to: url)

        let loaded = try store.readText(at: url)
        XCTAssertEqual(loaded, agentMarkdown)

        let html = MarkdownEngine().renderPreviewDocument(loaded)
        XCTAssertTrue(html.contains("AGENTS.md"))
        XCTAssertTrue(html.contains("<h4"))
        XCTAssertTrue(html.contains("<code>xcodebuild test</code>"))
    }

    @MainActor
    func testToggleCheckboxPreservesEditorScrollPosition() {
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 120))
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 120))
        textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = true
        scrollView.documentView = textView

        var lines: [String] = []
        for idx in 1...40 {
            lines.append("Line \(idx)")
        }
        lines.append("- [ ] Target checkbox item")
        var text = lines.joined(separator: "\n")
        textView.string = text
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.layoutManager?.ensureLayout(for: textView.textContainer!)

        // Scroll editor down away from caret at line 1
        let scrolledOrigin = NSPoint(x: 0, y: 200)
        scrollView.contentView.scroll(to: scrolledOrigin)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        let beforeOrigin = scrollView.contentView.bounds.origin

        let controller = EditorSessionController()
        controller.textView = textView

        let binding = Binding(get: { text }, set: { text = $0 })
        controller.toggleCheckbox(at: 0, documentText: binding)

        XCTAssertTrue(text.contains("- [x] Target checkbox item"))
        XCTAssertEqual(scrollView.contentView.bounds.origin.y, beforeOrigin.y, accuracy: 1.0)
        XCTAssertFalse(controller.isSuppressingScrollSync)
    }

    @MainActor
    func testComputeScrollPositionTracksVisibleLineNumbersAccurately() {
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 100))
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 100))
        textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = true
        textView.font = NSFont.monospacedSystemFont(ofSize: 13.5, weight: .regular)
        scrollView.documentView = textView

        let lines = (1...60).map { "Line \($0) content" }
        textView.string = lines.joined(separator: "\n")
        textView.layoutManager?.ensureLayout(for: textView.textContainer!)

        let topPos = MarkdownEditorView.Coordinator.computeScrollPosition(scrollView: scrollView, textView: textView)
        XCTAssertEqual(topPos.exactLine, 1.0, accuracy: 0.01)
        XCTAssertEqual(topPos.totalLines, 60)
        XCTAssertFalse(topPos.isAtBottom)

        // Scroll partway down
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: 260))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        let midPos = MarkdownEditorView.Coordinator.computeScrollPosition(scrollView: scrollView, textView: textView)
        XCTAssertGreaterThan(midPos.exactLine, 10.0)
        XCTAssertLessThan(midPos.exactLine, 35.0)
        XCTAssertFalse(midPos.isAtBottom)
    }

    @MainActor
    func testFileMenuOrganizerPlacesSaveAsUnderSaveWithShiftCommandS() {
        let menu = NSMenu(title: "File")

        let closeItem = NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let saveItem = NSMenuItem(title: "Save", action: #selector(NSDocument.save(_:)), keyEquivalent: "s")
        saveItem.keyEquivalentModifierMask = [.command]

        let duplicateItem = NSMenuItem(title: "Duplicate", action: #selector(NSDocument.duplicate(_:)), keyEquivalent: "s")
        duplicateItem.keyEquivalentModifierMask = [.command, .shift]

        let hiddenSaveAs = NSMenuItem(title: "Save As…", action: #selector(NSDocument.saveAs(_:)), keyEquivalent: "s")
        hiddenSaveAs.keyEquivalentModifierMask = [.command, .shift, .option]
        hiddenSaveAs.isAlternate = true

        let shareItem = NSMenuItem(title: "Share", action: nil, keyEquivalent: "")
        let customSaveAs = NSMenuItem(title: FileMenuOrganizer.customSaveAsTitle, action: #selector(NSObject.description), keyEquivalent: "")
        let exportHTML = NSMenuItem(title: "Export as Standalone HTML…", action: nil, keyEquivalent: "e")

        menu.addItem(closeItem)
        menu.addItem(saveItem)
        menu.addItem(duplicateItem)
        menu.addItem(hiddenSaveAs)
        menu.addItem(.separator())
        menu.addItem(shareItem)
        menu.addItem(customSaveAs)
        menu.addItem(.separator())
        menu.addItem(exportHTML)

        // Organize twice to verify idempotency
        FileMenuOrganizer.organize(fileMenu: menu)
        FileMenuOrganizer.organize(fileMenu: menu)

        let saveIndex = menu.index(of: saveItem)
        let customIndex = menu.index(of: customSaveAs)
        let duplicateIndex = menu.index(of: duplicateItem)

        XCTAssertEqual(customIndex, saveIndex + 1, "Save As… must appear directly beneath Save")
        XCTAssertEqual(duplicateIndex, saveIndex + 2, "Duplicate should appear right below Save As…")
        XCTAssertEqual(menu.index(of: hiddenSaveAs), -1, "Hidden AppKit Save As… alternate must be removed")

        XCTAssertEqual(customSaveAs.keyEquivalent, "s")
        XCTAssertEqual(customSaveAs.keyEquivalentModifierMask, [.command, .shift])
        XCTAssertFalse(customSaveAs.isAlternate)

        XCTAssertEqual(duplicateItem.keyEquivalent, "s")
        XCTAssertEqual(duplicateItem.keyEquivalentModifierMask, [.command, .shift, .option])
    }

    @MainActor
    func testLiveHostAppFileMenuHasSaveAsDirectlyBelowSave() {
        FileMenuOrganizer.shared.install()
        let mainMenu = NSApp.mainMenu
        let fileMenu = mainMenu?.items.compactMap(\.submenu).first { submenu in
            FileMenuOrganizer.isFileMenu(submenu)
                || submenu.title == "File"
                || submenu.title == "Ablage"
        }
        XCTAssertNotNil(fileMenu, "Live host app must expose File/Ablage menu; top menus: \(mainMenu?.items.map(\.title) ?? [])")
        if let fileMenu {
            // Simulate AppKit opening the File menu (triggers delegate menuNeedsUpdate + menuWillOpen + update)
            fileMenu.delegate?.menuNeedsUpdate?(fileMenu)
            fileMenu.delegate?.menuWillOpen?(fileMenu)
            fileMenu.update()

            let dump = fileMenu.items.enumerated().map { idx, item in
                "[\(idx)] title='\(item.title)' action=\(item.action.map(NSStringFromSelector) ?? "nil") key='\(item.keyEquivalent)' mods=\(item.keyEquivalentModifierMask.rawValue) alt=\(item.isAlternate) hidden=\(item.isHidden)"
            }.joined(separator: "\n")

            let validSaveAsTitles: Set<String> = [
                FileMenuOrganizer.customSaveAsTitle,
                "Save As…",
                "Save As...",
                "Sichern unter…",
                "Sichern unter..."
            ]
            let saveAsItems = fileMenu.items.filter { validSaveAsTitles.contains($0.title) }
            XCTAssertEqual(saveAsItems.count, 1, "Expected exactly one Save As… / Sichern unter… item:\n\(dump)")

            let saveIdx = fileMenu.items.firstIndex { $0.action == #selector(NSDocument.save(_:)) }
            let saveAsIdx = fileMenu.items.firstIndex { validSaveAsTitles.contains($0.title) }
            let duplicateIdx = fileMenu.items.firstIndex { $0.action == #selector(NSDocument.duplicate(_:)) }

            XCTAssertNotNil(saveIdx, "No Save item:\n\(dump)")
            XCTAssertNotNil(saveAsIdx, "No Save As item:\n\(dump)")
            if let saveIdx, let saveAsIdx {
                XCTAssertEqual(saveAsIdx, saveIdx + 1, "Save As not directly under Save:\n\(dump)")
                let saveAsItem = fileMenu.items[saveAsIdx]
                XCTAssertNotEqual(saveAsItem.action, #selector(NSDocument.saveAs(_:)), "Must be AntiMark's custom Save As, not AppKit's built-in:\n\(dump)")
                XCTAssertEqual(saveAsItem.keyEquivalent.lowercased(), "s", "Missing keyEquivalent:\n\(dump)")
                XCTAssertEqual(saveAsItem.keyEquivalentModifierMask, [.command, .shift], "Expected ⇧⌘S:\n\(dump)")
                XCTAssertFalse(saveAsItem.isAlternate)
            }
            if let saveIdx, let duplicateIdx {
                XCTAssertEqual(duplicateIdx, saveIdx + 2, "Duplicate should appear right below Save As…:\n\(dump)")
                let dupItem = fileMenu.items[duplicateIdx]
                XCTAssertFalse(dupItem.isAlternate)
                XCTAssertEqual(dupItem.keyEquivalentModifierMask, [.command, .shift, .option], "Expected ⌥⇧⌘S on Duplicate:\n\(dump)")
            }
        }
    }

    @MainActor
    func testNativePDFExportAndPDFKitImportRoundTrip() async throws {
        let root = try goldenMasterRoot()
        let attachmentsNoteURL = root.appendingPathComponent("Attachments Note/Attachments Note.md")

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AntiMarkPDFExport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let pdfOutURL = tempDir.appendingPathComponent("Exported Preview.pdf")
        let sampleMarkdown = """
        # Native PDF Export Test

        #Wublitz

        This verifies **WKWebView** native PDF generation with local attachments.

        - [x] Export via WKWebView.createPDF
        - [ ] Import text back via PDFKit

        ![Sample Drawing](Attachments/11111111-2222-3333-4444-555555555555.png)
        """

        let exporter = NativePDFExporter()
        try await exporter.exportPDF(
            markdown: sampleMarkdown,
            sourceDocumentURL: attachmentsNoteURL,
            to: pdfOutURL
        )

        let pdfBytes = try Data(contentsOf: pdfOutURL)
        XCTAssertTrue(pdfBytes.starts(with: Data("%PDF-".utf8)), "Exported file must be a valid PDF")

        let imported = try PDFKitImportAdapter().importDocument(DocumentImportRequest(sourceURL: pdfOutURL))
        XCTAssertTrue(imported.markdown.contains("Native PDF Export Test"))
        XCTAssertTrue(imported.markdown.contains("WKWebView"))
        XCTAssertTrue(imported.markdown.contains("#Wublitz"))
    }

    /// Full End-to-End System Test Matrix across all 4 export formats (PDF, HTML, DOCX, RTF)
    /// and all 4 import formats (DOCX, HTML, RTF, PDF) using the anonymized Golden-Master bundle
    /// with real PNG/JPEG images and PDF/M4A/PAGES/DOCX attachments.
    @MainActor
    func testEndToEndExportAndImportSystemMatrixWithAttachments() async throws {
        let root = try goldenMasterRoot()
        let sourceBundleDir = root.appendingPathComponent("Attachments Note")
        let sourceNoteURL = sourceBundleDir.appendingPathComponent("Attachments Note.md")
        let sourceMarkdown = try DocumentStore().readText(at: sourceNoteURL)

        let workspace = FileManager.default.temporaryDirectory
            .appendingPathComponent("AntiMarkE2EMatrix-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workspace) }

        let expectedAttachments = [
            "33333333-4444-5555-6666-777777777777.pdf",
            "44444444-5555-6666-7777-888888888888.m4a",
            "55555555-6666-7777-8888-999999999999.pages",
            "66666666-7777-8888-9999-AAAAAAAAAAAA.docx"
        ]

        // 1. EXPORT PDF into a separate directory with copyAttachments = true
        let pdfDir = workspace.appendingPathComponent("export-pdf", isDirectory: true)
        let pdfOutURL = pdfDir.appendingPathComponent("Attachments Note.pdf")
        try await NativePDFExporter().exportPDF(
            markdown: sourceMarkdown,
            sourceDocumentURL: sourceNoteURL,
            to: pdfOutURL,
            copyAttachments: true
        )

        let pdfDoc = try XCTUnwrap(PDFDocument(url: pdfOutURL), "Exported PDF must be readable by PDFKit")
        var pdfLinkURLs: [URL] = []
        for pageIndex in 0..<pdfDoc.pageCount {
            if let page = pdfDoc.page(at: pageIndex) {
                for annotation in page.annotations {
                    if let url = annotation.url {
                        pdfLinkURLs.append(url)
                    }
                }
            }
        }
        XCTAssertFalse(
            pdfLinkURLs.contains { $0.scheme == LocalAssetSchemeHandler.scheme },
            "Exported PDF must NEVER leak internal antimark-asset:// URLs: \(pdfLinkURLs)"
        )
        for filename in expectedAttachments {
            let matching = pdfLinkURLs.first { $0.isFileURL && $0.lastPathComponent == filename }
            let targetURL = try XCTUnwrap(matching, "Missing file:// link annotation in PDF for \(filename); found: \(pdfLinkURLs)")
            XCTAssertTrue(FileManager.default.fileExists(atPath: targetURL.path), "PDF link target missing on disk: \(targetURL.path)")
        }

        // Import exported PDF back via PDFKit
        let pdfImported = try PDFKitImportAdapter().importDocument(DocumentImportRequest(sourceURL: pdfOutURL))
        XCTAssertTrue(pdfImported.markdown.contains("Attachments Note"))
        XCTAssertTrue(pdfImported.markdown.contains("Table top left"))

        // Remaining matrix tests exercise real Pandoc when installed locally
        let pandocExporter = PandocExportAdapter()
        let pandocImporter = PandocImportAdapter()
        guard pandocExporter.isAvailable(), pandocImporter.isAvailable() else {
            throw XCTSkip("Pandoc not installed locally; skipping real Pandoc HTML/DOCX/RTF E2E matrix.")
        }

        // 2. EXPORT SELF-CONTAINED HTML into a separate directory with copyAttachments = true
        let htmlDir = workspace.appendingPathComponent("export-html", isDirectory: true)
        let htmlOutURL = htmlDir.appendingPathComponent("Attachments Note.html")
        try await pandocExporter.exportAsync(DocumentExportRequest(
            markdown: sourceMarkdown,
            sourceDocumentURL: sourceNoteURL,
            destinationURL: htmlOutURL,
            format: .html,
            embedResources: true,
            copyAttachments: true
        ))
        let htmlText = try String(contentsOf: htmlOutURL, encoding: .utf8)
        XCTAssertTrue(htmlText.contains("data:image/png;base64,") || htmlText.contains("data:image/jpeg;base64,"), "HTML export must embed images")
        XCTAssertFalse(htmlText.contains("data:application/pdf"), "HTML export must NOT base64-embed PDFs as broken images")
        for filename in expectedAttachments {
            XCTAssertTrue(htmlText.contains("href=\"Attachments/\(filename)\""), "Missing clickable attachment link in HTML: \(filename)")
            let copiedFile = htmlDir.appendingPathComponent("Attachments/\(filename)")
            XCTAssertTrue(FileManager.default.fileExists(atPath: copiedFile.path), "HTML export must copy attachment: \(filename)")
        }

        // 3. EXPORT DOCX into a separate directory with copyAttachments = true
        let docxDir = workspace.appendingPathComponent("export-docx", isDirectory: true)
        let docxOutURL = docxDir.appendingPathComponent("Attachments Note.docx")
        try await pandocExporter.exportAsync(DocumentExportRequest(
            markdown: sourceMarkdown,
            sourceDocumentURL: sourceNoteURL,
            destinationURL: docxOutURL,
            format: .docx,
            copyAttachments: true
        ))
        let docxRels = try readZipEntry(at: docxOutURL, entryPath: "word/_rels/document.xml.rels")
        let docxListing = try listZipEntries(at: docxOutURL)
        XCTAssertTrue(docxListing.contains { $0.hasPrefix("word/media/") }, "DOCX must contain embedded media images")
        for filename in expectedAttachments {
            XCTAssertTrue(docxRels.contains("file://") && docxRels.contains(filename), "DOCX rels must contain file:// link for \(filename)")
            let copiedFile = docxDir.appendingPathComponent("Attachments/\(filename)")
            XCTAssertTrue(FileManager.default.fileExists(atPath: copiedFile.path), "DOCX export must copy attachment: \(filename)")
        }

        // F4: Real DOCX export without --reference-doc must contain macOS system fonts and zero missing Windows fonts
        let docxTheme = try readZipEntry(at: docxOutURL, entryPath: "word/theme/theme1.xml")
        let docxStyles = try readZipEntry(at: docxOutURL, entryPath: "word/styles.xml")
        let docxFontTable = try readZipEntry(at: docxOutURL, entryPath: "word/fontTable.xml")
        XCTAssertTrue(docxTheme.contains("Helvetica Neue"), "F4: Default DOCX theme must use Helvetica Neue")
        XCTAssertTrue(docxStyles.contains("Menlo"), "F4: Default DOCX monospace style must use Menlo")
        for xml in [docxTheme, docxStyles, docxFontTable] {
            XCTAssertFalse(xml.contains("Aptos"), "F4: Default DOCX must not reference missing Windows font Aptos")
            XCTAssertFalse(xml.contains("Consolas"), "F4: Default DOCX must not reference missing Windows font Consolas")
            XCTAssertFalse(xml.contains("Calibri"), "F4: Default DOCX must not reference missing Windows font Calibri")
        }

        // 4. EXPORT RTF into a separate directory with copyAttachments = true
        let rtfDir = workspace.appendingPathComponent("export-rtf", isDirectory: true)
        let rtfOutURL = rtfDir.appendingPathComponent("Attachments Note.rtf")
        try await pandocExporter.exportAsync(DocumentExportRequest(
            markdown: sourceMarkdown,
            sourceDocumentURL: sourceNoteURL,
            destinationURL: rtfOutURL,
            format: .rtf,
            copyAttachments: true
        ))
        let rtfText = try String(contentsOf: rtfOutURL, encoding: .isoLatin1)
        XCTAssertTrue(rtfText.hasPrefix("{\\rtf"), "Exported RTF must have valid RTF header")
        for filename in expectedAttachments {
            XCTAssertTrue(rtfText.contains("HYPERLINK \"file://") && rtfText.contains(filename), "RTF must contain file:// HYPERLINK for \(filename)")
            let copiedFile = rtfDir.appendingPathComponent("Attachments/\(filename)")
            XCTAssertTrue(FileManager.default.fileExists(atPath: copiedFile.path), "RTF export must copy attachment: \(filename)")
        }

        // 5. IMPORT DOCX (with real embedded PNG + JPEG) into a fresh folder
        let importDocxDir = workspace.appendingPathComponent("import-docx", isDirectory: true)
        try FileManager.default.createDirectory(at: importDocxDir, withIntermediateDirectories: true)
        let importedDocxMD = importDocxDir.appendingPathComponent("FromDocx.md")
        let docxImportResult = try await pandocImporter.importDocumentAsync(DocumentImportRequest(
            sourceURL: docxOutURL,
            destinationMarkdownURL: importedDocxMD,
            extractMediaToAttachments: true
        ))
        XCTAssertFalse(docxImportResult.markdown.contains("<img"), "DOCX import must convert raw HTML <img> tags to native Markdown:\n\(docxImportResult.markdown)")
        XCTAssertFalse(docxImportResult.markdown.contains("antimark-pandoc-import-"), "DOCX import must not leak Pandoc staging temp paths")
        XCTAssertFalse(docxImportResult.markdown.contains("Attachments/Attachments/"), "DOCX import must never double-prefix Attachments/")
        XCTAssertGreaterThanOrEqual(docxImportResult.extractedAttachments.count, 2, "DOCX import must extract PNG & JPEG to Attachments/")

        let engine = MarkdownEngine()
        let docxResolver = AssetResolver(documentURL: importedDocxMD)
        let docxImageRefs = engine.extractAttachmentReferences(from: docxImportResult.markdown).filter { $0.kind == .image }
        XCTAssertGreaterThanOrEqual(docxImageRefs.count, 2, "DOCX imported Markdown must contain native Markdown image references")
        for ref in docxImageRefs {
            XCTAssertTrue(ref.rawDestination.hasPrefix("Attachments/"), "Image link must point to Attachments/: \(ref.rawDestination)")
            XCTAssertFalse(ref.rawDestination.hasPrefix("Attachments/Attachments/"), "Double-prefixed image path: \(ref.rawDestination)")
            let resolved = try XCTUnwrap(docxResolver.resolveLocalFileURL(for: ref.rawDestination))
            XCTAssertTrue(FileManager.default.fileExists(atPath: resolved.path), "Extracted DOCX image missing on disk: \(resolved.path)")
        }
        let docxRenderedPreview = engine.renderHTMLFragment(docxImportResult.markdown)
        XCTAssertFalse(docxRenderedPreview.contains("raw-html"), "DOCX imported images must render as <img>, not raw-html code boxes")

        // 6. IMPORT SELF-CONTAINED HTML (with real base64 PNG + JPEG) into a fresh folder
        let importHtmlDir = workspace.appendingPathComponent("import-html", isDirectory: true)
        try FileManager.default.createDirectory(at: importHtmlDir, withIntermediateDirectories: true)
        let importedHtmlMD = importHtmlDir.appendingPathComponent("FromHtml.md")
        let htmlImportResult = try await pandocImporter.importDocumentAsync(DocumentImportRequest(
            sourceURL: htmlOutURL,
            destinationMarkdownURL: importedHtmlMD,
            extractMediaToAttachments: true
        ))
        XCTAssertFalse(htmlImportResult.markdown.contains("<img"), "HTML import must produce native Markdown image syntax")
        XCTAssertFalse(htmlImportResult.markdown.contains("data:image/"), "HTML import must extract base64 images to Attachments/")
        XCTAssertFalse(htmlImportResult.markdown.contains("/var/folders/"), "HTML import must not leak /var/folders temp paths:\n\(htmlImportResult.markdown)")
        XCTAssertFalse(htmlImportResult.markdown.contains("/private/var/"), "HTML import must not leak /private/var temp paths")
        XCTAssertGreaterThanOrEqual(htmlImportResult.extractedAttachments.count, 2, "HTML import must extract both images to Attachments/")

        let htmlResolver = AssetResolver(documentURL: importedHtmlMD)
        let htmlImageRefs = engine.extractAttachmentReferences(from: htmlImportResult.markdown).filter { $0.kind == .image }
        XCTAssertGreaterThanOrEqual(htmlImageRefs.count, 2, "HTML imported Markdown must contain both image references")
        for ref in htmlImageRefs {
            XCTAssertTrue(ref.rawDestination.hasPrefix("Attachments/"), "HTML image link must point to Attachments/: \(ref.rawDestination)")
            let resolved = try XCTUnwrap(htmlResolver.resolveLocalFileURL(for: ref.rawDestination))
            XCTAssertTrue(FileManager.default.fileExists(atPath: resolved.path), "Extracted HTML image missing on disk: \(resolved.path)")
        }

        // 7. IMPORT RTF into a fresh folder
        let importRtfDir = workspace.appendingPathComponent("import-rtf", isDirectory: true)
        try FileManager.default.createDirectory(at: importRtfDir, withIntermediateDirectories: true)
        let rtfImportResult = try await pandocImporter.importDocumentAsync(DocumentImportRequest(
            sourceURL: rtfOutURL,
            destinationMarkdownURL: importRtfDir.appendingPathComponent("FromRtf.md"),
            extractMediaToAttachments: true
        ))
        XCTAssertTrue(rtfImportResult.markdown.contains("Attachments Note"))
    }

    /// V1.2 Real-Artifact End-to-End System Tests (T4–T7) for the Apple Pages Bridge (`MD ↔ DOCX ↔ .pages`).
    /// Exercises real Pandoc + locally installed Apple Pages (`com.apple.Pages` / `com.apple.iWork.Pages`)
    /// with images, attachments, tables, German umlauts/special characters, and corrupt input rejection.
    @MainActor
    func testEndToEndApplePagesBridgeMatrixT4ToT7() async throws {
        let root = try goldenMasterRoot()
        let sourceBundleDir = root.appendingPathComponent("Attachments Note")
        let sourceNoteURL = sourceBundleDir.appendingPathComponent("Attachments Note.md")
        let sourceMarkdown = try DocumentStore().readText(at: sourceNoteURL)

        let pagesExporter = PagesExportAdapter()
        let pagesImporter = PagesImportAdapter()

        // T7 (Negative Test — runs always, even without launching Pages):
        // Corrupt / 23-byte dummy `.pages` fixture must fail fast without creating output `.md`
        let corruptDummyPages = sourceBundleDir
            .appendingPathComponent("Attachments/55555555-6666-7777-8888-999999999999.pages")
        let workspace = FileManager.default.temporaryDirectory
            .appendingPathComponent("AntiMarkPagesE2E-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workspace) }

        let corruptOutMD = workspace.appendingPathComponent("should-not-exist.md")
        let t7Start = Date()
        do {
            _ = try await pagesImporter.importDocumentAsync(DocumentImportRequest(
                sourceURL: corruptDummyPages,
                destinationMarkdownURL: corruptOutMD,
                extractMediaToAttachments: true
            ))
            XCTFail("T7: Corrupt dummy .pages file must throw AdapterError.unreadableFile")
        } catch AdapterError.unreadableFile {
            // Expected fast failure
        }
        XCTAssertLessThan(Date().timeIntervalSince(t7Start), 2.0, "T7: Corrupt .pages rejection must fail fast")
        XCTAssertFalse(FileManager.default.fileExists(atPath: corruptOutMD.path), "T7: Must not create corrupt .md file")

        // T4–T6 exercise real local Apple Pages + Pandoc when both are installed
        guard pagesExporter.isAvailable(),
              pagesImporter.isAvailable(),
              let installedPages = pagesExporter.resolvedPagesInstallation() else {
            throw XCTSkip("Pandoc or Apple Pages not installed locally; skipping live Apple Pages bridge E2E tests (T4–T6).")
        }

        let initialOpenPagesDocs = listOpenPagesDocumentNames(bundleIdentifier: installedPages.bundleIdentifier)

        let expectedAttachments = [
            "33333333-4444-5555-6666-777777777777.pdf",
            "44444444-5555-6666-7777-888888888888.m4a",
            "55555555-6666-7777-8888-999999999999.pages",
            "66666666-7777-8888-9999-AAAAAAAAAAAA.docx"
        ]

        // T4: Real Export MD → .pages into separate folder with copyAttachments = true
        let exportPagesDir = workspace.appendingPathComponent("export-pages", isDirectory: true)
        let pagesOutURL = exportPagesDir.appendingPathComponent("Attachments Note.pages")
        try await pagesExporter.exportAsync(DocumentExportRequest(
            markdown: sourceMarkdown,
            sourceDocumentURL: sourceNoteURL,
            destinationURL: pagesOutURL,
            format: .pages,
            copyAttachments: true
        ))

        // Regression check: T4 export must close staging / exported document cleanly before T5 begins
        // (and preserve any pre-existing or macOS-restored user documents without leaking test docs)
        let openDocsAfterT4 = listOpenPagesDocumentNames(bundleIdentifier: installedPages.bundleIdentifier)
        XCTAssertFalse(
            openDocsAfterT4.contains { $0.hasPrefix("antimark-staging-") || $0.contains("Attachments Note") },
            "T4: Pages export must not leave staging or exported test documents open: \(openDocsAfterT4)"
        )
        for existingDoc in initialOpenPagesDocs {
            XCTAssertTrue(openDocsAfterT4.contains(existingDoc), "T4: Must preserve pre-existing Pages document '\(existingDoc)'")
        }

        XCTAssertTrue(FileManager.default.fileExists(atPath: pagesOutURL.path), "T4: Exported .pages must exist")
        try PagesFileValidator.validateReadablePagesDocument(at: pagesOutURL)

        let pagesEntries = try listZipEntries(at: pagesOutURL)
        XCTAssertTrue(
            pagesEntries.contains { $0.hasPrefix("Index/") || $0 == "Index.zip" },
            "T4: Real .pages archive must contain iWork Index entries: \(pagesEntries.prefix(10))"
        )
        XCTAssertTrue(
            pagesEntries.contains { $0.hasPrefix("Data/") },
            "T4: Real .pages archive must embed PNG/JPEG media under Data/: \(pagesEntries)"
        )
        for filename in expectedAttachments {
            let copiedFile = exportPagesDir.appendingPathComponent("Attachments/\(filename)")
            XCTAssertTrue(FileManager.default.fileExists(atPath: copiedFile.path), "T4: Export must copy attachment \(filename)")
        }

        // F5: Exported .pages package must not reference missing Windows fonts (Aptos / Consolas)
        let pagesArchiveBytes = try Data(contentsOf: pagesOutURL)
        XCTAssertNil(pagesArchiveBytes.range(of: Data("Aptos".utf8)), "F5: Exported .pages must not contain Aptos font references")
        XCTAssertNil(pagesArchiveBytes.range(of: Data("Consolas".utf8)), "F5: Exported .pages must not contain Consolas font references")

        // T5: Real Round-Trip Import .pages → MD into fresh directory
        let importPagesDir = workspace.appendingPathComponent("import-pages", isDirectory: true)
        try FileManager.default.createDirectory(at: importPagesDir, withIntermediateDirectories: true)
        let importedPagesMD = importPagesDir.appendingPathComponent("FromPages.md")

        let importResult = try await pagesImporter.importDocumentAsync(DocumentImportRequest(
            sourceURL: pagesOutURL,
            destinationMarkdownURL: importedPagesMD,
            extractMediaToAttachments: true
        ))

        XCTAssertTrue(importResult.markdown.contains("Attachments Note"), "T5: Imported Markdown must preserve heading")
        XCTAssertTrue(importResult.markdown.contains("Table top left"), "T5: Imported Markdown must preserve table content")
        XCTAssertFalse(importResult.markdown.contains("<img"), "T5: Must convert raw HTML <img> tags to native Markdown:\n\(importResult.markdown)")
        XCTAssertFalse(importResult.markdown.contains("antimark-pages-import-"), "T5: Must not leak Pages staging temp paths")
        XCTAssertFalse(importResult.markdown.contains("antimark-pandoc-import-"), "T5: Must not leak Pandoc staging temp paths")
        XCTAssertFalse(importResult.markdown.contains("Attachments/Attachments/"), "T5: Must never double-prefix Attachments/")
        XCTAssertFalse(importResult.markdown.contains(LocalAssetSchemeHandler.scheme), "T5: Must never leak antimark-asset://")
        XCTAssertGreaterThanOrEqual(importResult.extractedAttachments.count, 2, "T5: Must extract embedded PNG & JPEG to Attachments/")

        let engine = MarkdownEngine()
        let resolver = AssetResolver(documentURL: importedPagesMD)
        let imageRefs = engine.extractAttachmentReferences(from: importResult.markdown).filter { $0.kind == .image }
        XCTAssertGreaterThanOrEqual(imageRefs.count, 2, "T5: Imported Markdown must reference both extracted images")
        for ref in imageRefs {
            XCTAssertTrue(ref.rawDestination.hasPrefix("Attachments/"), "T5: Image link must point to Attachments/: \(ref.rawDestination)")
            let resolved = try XCTUnwrap(resolver.resolveLocalFileURL(for: ref.rawDestination))
            XCTAssertTrue(FileManager.default.fileExists(atPath: resolved.path), "T5: Extracted Pages image missing on disk: \(resolved.path)")
        }
        let previewHTML = engine.renderHTMLFragment(importResult.markdown)
        XCTAssertFalse(previewHTML.contains("raw-html"), "T5: Imported Pages images must render as <img>, not raw-html blocks")

        // T6: Special characters & German umlauts in filename (Export + Re-Import)
        let specialDir = workspace.appendingPathComponent("Umlaute ÄÖÜ & Test (V1.2)", isDirectory: true)
        let specialPagesURL = specialDir.appendingPathComponent("Übersicht – ÄÖÜ & Test (V1.2).pages")
        let specialMarkdown = "# Übersicht ÄÖÜ\n\nAbsatz mit Sonderzeichen: & (Klammern) und **Fettdruck**.\n"
        try await pagesExporter.exportAsync(DocumentExportRequest(
            markdown: specialMarkdown,
            sourceDocumentURL: nil,
            destinationURL: specialPagesURL,
            format: .pages,
            copyAttachments: false
        ))
        XCTAssertTrue(FileManager.default.fileExists(atPath: specialPagesURL.path), "T6: Special-char .pages file must exist")

        let specialImportDir = workspace.appendingPathComponent("Reimport ÄÖÜ (V1.2)", isDirectory: true)
        try FileManager.default.createDirectory(at: specialImportDir, withIntermediateDirectories: true)
        let specialImportResult = try await pagesImporter.importDocumentAsync(DocumentImportRequest(
            sourceURL: specialPagesURL,
            destinationMarkdownURL: specialImportDir.appendingPathComponent("Übersicht.md"),
            extractMediaToAttachments: true
        ))
        XCTAssertTrue(specialImportResult.markdown.contains("Übersicht ÄÖÜ"), "T6: Must preserve umlauts on round-trip")
        XCTAssertTrue(specialImportResult.markdown.contains("Klammern"), "T6: Must preserve special characters on round-trip")

        let openDocsAfterT6 = listOpenPagesDocumentNames(bundleIdentifier: installedPages.bundleIdentifier)
        XCTAssertFalse(
            openDocsAfterT6.contains {
                $0.hasPrefix("antimark-staging-")
                    || $0.contains("Attachments Note")
                    || $0.contains("Übersicht")
            },
            "T6: Pages round-trip must close all temporary test documents: \(openDocsAfterT6)"
        )
        for existingDoc in initialOpenPagesDocs {
            XCTAssertTrue(openDocsAfterT6.contains(existingDoc), "T6: Must preserve pre-existing Pages document '\(existingDoc)'")
        }
    }

    // MARK: - V1.3 End-to-End Agentic PDF, Search/Replace, Cleanup & Atomic Undo Tests (V13-A4, V13-S4)

    @MainActor
    func testEndToEndAgenticPreviewAndNativePDFExportV13A4() async throws {
        let workspace = FileManager.default.temporaryDirectory
            .appendingPathComponent("AntiMarkV13A4-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workspace) }

        let skillURL = workspace.appendingPathComponent("AgentSkill.mdc")
        let agentSkillSource = """
        ---
        name: security-auditor
        description: Audits Swift 6 concurrency and sandbox boundaries
        alwaysApply: true
        ---

        # Security Auditor Skill

        <instructions role="system">
        - Verify all file paths are sanitized
        - Inspect exported artifacts

        | Check | Gate |
        | --- | --- |
        | Sandbox | Required |
        </instructions>

        ```swift
        let safe = true
        ```
        """
        try DocumentStore().writeText(agentSkillSource, to: skillURL)

        // 1. Live preview HTML checks + negative assertions
        let engine = MarkdownEngine()
        let previewHTML = engine.renderPreviewDocument(agentSkillSource)
        XCTAssertTrue(previewHTML.contains("class=\"yaml-frontmatter\""), "V13-A4: Preview must render YAML frontmatter card")
        XCTAssertFalse(previewHTML.contains("<h2>alwaysApply: true</h2>"), "V13-A4: Closing --- must never misrender as Setext H2")
        XCTAssertTrue(previewHTML.contains("class=\"xml-prompt-block\""), "V13-A4: Preview must render semantic XML block container")
        XCTAssertFalse(previewHTML.contains("class=\"raw-html\""), "V13-A4: Inner Markdown in <instructions> must not degrade to raw-html")
        XCTAssertTrue(previewHTML.contains("<table>"), "V13-A4: Table inside <instructions> must render as HTML table")

        // 2. Real Native PDF Export via WKWebView.createPDF + PDFDocument inspection
        let pdfURL = workspace.appendingPathComponent("AgentSkill.pdf")
        try await NativePDFExporter().exportPDF(
            markdown: agentSkillSource,
            sourceDocumentURL: skillURL,
            to: pdfURL,
            copyAttachments: false
        )
        let pdfData = try Data(contentsOf: pdfURL)
        XCTAssertGreaterThan(pdfData.count, 500, "V13-A4: Exported Agentic PDF must be non-empty")

        let pdfDoc = try XCTUnwrap(PDFDocument(url: pdfURL))
        XCTAssertGreaterThanOrEqual(pdfDoc.pageCount, 1)
        let extractedPDFText = (0..<pdfDoc.pageCount)
            .compactMap { pdfDoc.page(at: $0)?.string }
            .joined(separator: "\n")
        XCTAssertTrue(extractedPDFText.contains("security-auditor"), "V13-A4: PDF must include YAML frontmatter value")
        XCTAssertTrue(extractedPDFText.contains("instructions"), "V13-A4: PDF must include semantic XML tag label")
        XCTAssertTrue(extractedPDFText.contains("Sandbox"), "V13-A4: PDF must include rendered table cell inside <instructions>")

        // 3. Verify PDF export accessory view includes Preview.app sandbox hint when attachments exist
        let pdfAccessory = ExportAccessoryController(
            showReferenceDoc: false,
            attachmentCount: 2,
            showPDFPreviewSandboxHint: true
        )
        let labels = collectLabelStrings(in: pdfAccessory.containerView)
        XCTAssertTrue(
            labels.contains { ($0.contains("Preview.app") || $0.contains("Vorschau.app")) && $0.contains("file://") },
            "V13-A4: PDF export dialog with attachments must show Preview.app/Vorschau.app sandbox hint; found: \(labels)"
        )
    }

    @MainActor
    func testEditorSessionSearchReplaceCleanupAndAtomicUndoV13S4() throws {
        let controller = EditorSessionController()
        controller.paneMode = .previewOnly

        let hostWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 400),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let textView = AntiMarkTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        textView.isRichText = false
        textView.allowsUndo = true
        hostWindow.contentView = textView
        controller.textView = textView

        let initialText = """
        [TODO: First item]
        • Flattened bullet one
        • Flattened bullet two
        [TODO: Second item]
        [TODO: Third item]
        """
        var boundDocumentText = initialText
        let docBinding = Binding<String>(
            get: { boundDocumentText },
            set: { boundDocumentText = $0 }
        )
        textView.string = initialText
        textView.delegate = nil

        let undoManager = try XCTUnwrap(textView.undoManager)
        undoManager.groupsByEvent = false

        // 1. Opening Search & Replace from Preview Only switches automatically to Split View
        controller.presentSearchBar(withReplace: true)
        XCTAssertTrue(controller.isSearchBarVisible)
        XCTAssertTrue(controller.isReplaceRowVisible)
        XCTAssertEqual(controller.paneMode, .split, "V13-S4: Opening search in Preview Only must switch to Split View")

        // 2. Regex Replace All across 3 matches -> single atomic Undo restores all 3 at once
        controller.isRegexSearch = true
        controller.searchPattern = #"\[TODO: ([^\]]+)\]"#
        controller.replaceTemplate = "- [ ] $1"
        controller.refreshSearchMatches(selectFirstIfNeeded: true)
        XCTAssertEqual(controller.searchMatches.count, 3)

        undoManager.beginUndoGrouping()
        controller.performReplaceAll(documentText: docBinding)
        undoManager.endUndoGrouping()

        XCTAssertTrue(textView.string.contains("- [ ] First item"))
        XCTAssertTrue(textView.string.contains("- [ ] Third item"))
        XCTAssertFalse(textView.string.contains("[TODO:"))
        XCTAssertEqual(boundDocumentText, textView.string)

        // Single ⌘Z undo must restore all 3 replacements in one step (no per-match undo cascade!)
        undoManager.undo()
        boundDocumentText = textView.string
        XCTAssertEqual(textView.string, initialText, "V13-S4: Single Undo must atomically revert Replace All")

        // 3. Clean Up Text to Markdown + single atomic Undo
        undoManager.beginUndoGrouping()
        controller.applyFormatting(.cleanUpTextToMarkdown, documentText: docBinding)
        undoManager.endUndoGrouping()

        XCTAssertTrue(textView.string.contains("- Flattened bullet one\n- Flattened bullet two"))
        XCTAssertEqual(boundDocumentText, textView.string)

        undoManager.undo()
        boundDocumentText = textView.string
        XCTAssertEqual(textView.string, initialText, "V13-S4: Single Undo must atomically revert Clean Up Text to Markdown")

        // 4. Esc / dismissSearchBar closes bar and clears search state
        controller.dismissSearchBar()
        XCTAssertFalse(controller.isSearchBarVisible)
        XCTAssertFalse(controller.isReplaceRowVisible)
        XCTAssertTrue(controller.searchMatches.isEmpty)

        // 5. Copy as Agent XML Context writes well-formed <documents> XML without home path leak
        let fakeURL = URL(fileURLWithPath: "/Users/secretuser/Notes/Prompt.prompt")
        controller.copyAsAgentXMLContext(documentText: initialText, fileURL: fakeURL)
        let pbXML = try XCTUnwrap(NSPasteboard.general.string(forType: .string))
        XCTAssertTrue(pbXML.contains("<document path=\"Prompt.prompt\">"))
        XCTAssertFalse(pbXML.contains("secretuser"), "V13-S4: Clipboard XML bundle must not leak user home path")
        let reparsed = try AgentContextBundleParser.parse(Data(pbXML.utf8))
        XCTAssertEqual(reparsed.first?.content, initialText)
    }

    // MARK: - V1.4 Bundle Preview E2E, Stale Export Preferences UI & Frontmatter Quick-Insert Undo (V14-B2, V14-E2, V14-P1)

    @MainActor
    func testAgentContextBundlePreviewAndStatusFeedbackV14B2() throws {
        let workspace = FileManager.default.temporaryDirectory
            .appendingPathComponent("AntiMarkV14B2-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workspace) }

        let repoDir = workspace.appendingPathComponent("Project", isDirectory: true)
        let gitDir = repoDir.appendingPathComponent(".git", isDirectory: true)
        try FileManager.default.createDirectory(at: gitDir, withIntermediateDirectories: true)

        let docA = "# Spec\n\nContains </document> and ]]> safely.\n"
        let docB = "---\nname: agent\n---\n\n<instructions>\nShip V1.4.\n</instructions>\n"
        try DocumentStore().writeText(docA, to: repoDir.appendingPathComponent("SPEC.md"))
        try DocumentStore().writeText(docB, to: repoDir.appendingPathComponent("agent.mdc"))
        try Data("HEAD".utf8).write(to: gitDir.appendingPathComponent("HEAD"))

        let bundleResult = try AgentContextBundleBuilder().buildBundle(from: [repoDir])
        let previewModel = AgentContextBundlePreviewModel(result: bundleResult)

        XCTAssertTrue(previewModel.canExport)
        XCTAssertEqual(previewModel.includedFileCount, 2)
        XCTAssertEqual(previewModel.skippedCount, 1)
        XCTAssertTrue(previewModel.headlineSummary.contains(L10n.format("bundle.summary.manyFiles.format", 2)))
        XCTAssertTrue(previewModel.headlineSummary.contains(L10n.format("bundle.summary.skipped.format", 1)))
        XCTAssertTrue(previewModel.headlineSummary.localizedCaseInsensitiveContains("token"))

        // Write real XML file to disk and verify exact 1:1 agreement via Foundation.XMLParser
        let outXML = workspace.appendingPathComponent("context-bundle.xml")
        try DocumentStore().writeText(bundleResult.xml, to: outXML)
        let xmlData = try Data(contentsOf: outXML)
        XCTAssertEqual(xmlData.count, previewModel.totalBytesUTF8)

        let parsed = try AgentContextBundleParser.parse(xmlData)
        XCTAssertEqual(parsed.count, previewModel.includedFileCount)
        XCTAssertEqual(parsed.first(where: { $0.path == "SPEC.md" })?.content, docA)
        XCTAssertEqual(parsed.first(where: { $0.path == "agent.mdc" })?.content, docB)

        // Verify single-doc Copy as Agent XML Context (`⌃⌥⌘C`) populates transient status bar feedback with tokens
        let controller = EditorSessionController()
        let fakeURL = URL(fileURLWithPath: "/Users/privateuser/Work/Review.mdc")
        controller.copyAsAgentXMLContext(documentText: docB, fileURL: fakeURL)
        let statusMsg = try XCTUnwrap(controller.transientStatusMessage)
        XCTAssertTrue(statusMsg.contains("XML"), "V14-B2: Status feedback must confirm XML copy: \(statusMsg)")
        XCTAssertTrue(
            (statusMsg.contains("chars") || statusMsg.contains("Zeichen")) && statusMsg.localizedCaseInsensitiveContains("token"),
            "V14-B2: Status feedback must include chars & tokens: \(statusMsg)"
        )
        let clipboardXML = try XCTUnwrap(NSPasteboard.general.string(forType: .string))
        XCTAssertFalse(clipboardXML.contains("privateuser"))
    }

    @MainActor
    func testExportAccessoryControllerPreferencesPrepopulationAndStaleFallbackV14E2() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AntiMarkV14E2-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let templateURL = tempDir.appendingPathComponent("Corporate.docx")
        try Data("DOCX".utf8).write(to: templateURL)

        // (a) Valid saved reference template + copyAttachments = false
        let validAccessory = ExportAccessoryController(
            showReferenceDoc: true,
            attachmentCount: 2,
            showPDFPreviewSandboxHint: false,
            initialCopyAttachments: false,
            initialReferenceURL: templateURL,
            staleReferenceFilename: nil
        )
        XCTAssertFalse(validAccessory.shouldCopyAttachments, "V14-E2: Saved copyAttachments=false must pre-populate checkbox off")
        XCTAssertEqual(validAccessory.selectedReferenceURL, templateURL)
        let validLabels = collectLabelStrings(in: validAccessory.containerView)
        XCTAssertTrue(validLabels.contains("Corporate.docx"))
        let validClearButton = findButton(titled: L10n.string("export.referenceDoc.clear"), in: validAccessory.containerView)
        XCTAssertEqual(validClearButton?.isEnabled, true)

        // (b) Stale / deleted reference template fallback
        let staleAccessory = ExportAccessoryController(
            showReferenceDoc: true,
            attachmentCount: 1,
            showPDFPreviewSandboxHint: false,
            initialCopyAttachments: true,
            initialReferenceURL: nil,
            staleReferenceFilename: "OldCorp.docx"
        )
        XCTAssertTrue(staleAccessory.shouldCopyAttachments)
        XCTAssertNil(staleAccessory.selectedReferenceURL)
        let staleLabels = collectLabelStrings(in: staleAccessory.containerView)
        XCTAssertTrue(staleLabels.contains(L10n.string("export.referenceDoc.none")))
        XCTAssertTrue(
            staleLabels.contains { $0.contains("OldCorp.docx") && $0.contains("Pandoc") },
            "V14-E2: Missing template must display non-blocking fallback notice; labels=\(staleLabels)"
        )
        let staleClearButton = findButton(titled: L10n.string("export.referenceDoc.clear"), in: staleAccessory.containerView)
        XCTAssertEqual(staleClearButton?.isEnabled, false)
    }

    @MainActor
    func testFrontmatterQuickInsertAtomicUndoAndDuplicateGuardV14P1() throws {
        let controller = EditorSessionController()
        let hostWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 300),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let textView = AntiMarkTextView(frame: NSRect(x: 0, y: 0, width: 500, height: 300))
        textView.isRichText = false
        textView.allowsUndo = true
        hostWindow.contentView = textView
        controller.textView = textView

        let initial = "# Agent Rules  \n"
        var bound = initial
        let binding = Binding<String>(get: { bound }, set: { bound = $0 })
        textView.string = initial

        let undoManager = try XCTUnwrap(textView.undoManager)
        undoManager.groupsByEvent = false

        let docURL = URL(fileURLWithPath: "/tmp/audit-skill.mdc")
        undoManager.beginUndoGrouping()
        controller.insertYAMLFrontmatter(documentText: binding, fileURL: docURL)
        undoManager.endUndoGrouping()

        XCTAssertTrue(textView.string.hasPrefix("---\nname: audit-skill\n"))
        XCTAssertTrue(textView.string.hasSuffix(initial))

        // Second invocation must be a no-op with helpful transient status
        let afterFirst = textView.string
        controller.insertYAMLFrontmatter(documentText: binding, fileURL: docURL)
        XCTAssertEqual(textView.string, afterFirst)
        XCTAssertEqual(controller.transientStatusMessage, L10n.string("status.frontmatter.exists"))

        // Single Undo reverts insertion cleanly
        undoManager.undo()
        XCTAssertEqual(textView.string, initial)
    }

    // MARK: - V1.5 Localization Parity, Bilingual Menu Organizer, About Box & Brand SVG E2E Tests (V15-L1, V15-L2, V15-A1, V15-D1)

    func testLocalizationStringsParityBetweenEnglishAndGermanV15L1() throws {
        let repoRoot = repositoryRootURL()
        let enStringsURL = repoRoot.appendingPathComponent("Sources/AntiMarkApp/en.lproj/Localizable.strings")
        let deStringsURL = repoRoot.appendingPathComponent("Sources/AntiMarkApp/de.lproj/Localizable.strings")

        let enDict = try loadStringsDictionary(at: enStringsURL)
        let deDict = try loadStringsDictionary(at: deStringsURL)

        XCTAssertGreaterThan(enDict.count, 80, "V15-L1: Expected comprehensive Localizable.strings catalog")
        XCTAssertEqual(Set(enDict.keys), Set(deDict.keys), "V15-L1: en.lproj and de.lproj must have identical key sets")

        let specifierRegex = try NSRegularExpression(pattern: #"%[@d]"#)
        for (key, enVal) in enDict {
            let deVal = try XCTUnwrap(deDict[key], "V15-L1: Missing German value for key '\(key)'")
            XCTAssertFalse(enVal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty EN value for '\(key)'")
            XCTAssertFalse(deVal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty DE value for '\(key)'")

            let enSpecs = extractFormatSpecifiers(in: enVal, regex: specifierRegex)
            let deSpecs = extractFormatSpecifiers(in: deVal, regex: specifierRegex)
            XCTAssertEqual(enSpecs, deSpecs, "V15-L1: Format specifiers mismatch for key '\(key)': EN=\(enSpecs) DE=\(deSpecs)")
        }

        // Also verify InfoPlist.strings parity
        let enPlist = try loadStringsDictionary(at: repoRoot.appendingPathComponent("Sources/AntiMarkApp/en.lproj/InfoPlist.strings"))
        let dePlist = try loadStringsDictionary(at: repoRoot.appendingPathComponent("Sources/AntiMarkApp/de.lproj/InfoPlist.strings"))
        XCTAssertEqual(Set(enPlist.keys), Set(dePlist.keys))
        XCTAssertEqual(enPlist["NSHumanReadableCopyright"], "© 2026 Kilian Golm")
        XCTAssertEqual(dePlist["NSHumanReadableCopyright"], "© 2026 Kilian Golm")
    }

    @MainActor
    func testBilingualFileMenuOrganizerAndLocalizedAdapterErrorsV15L2() {
        // 1. German Ablage menu: Sichern -> Sichern unter… -> Duplizieren
        let deMenu = NSMenu(title: "Ablage")
        deMenu.addItem(withTitle: "Sichern", action: #selector(NSDocument.save(_:)), keyEquivalent: "s")
        deMenu.addItem(withTitle: "Duplizieren", action: #selector(NSDocument.duplicate(_:)), keyEquivalent: "s")
        let builtInDeSaveAs = NSMenuItem(title: "Sichern unter…", action: #selector(NSDocument.saveAs(_:)), keyEquivalent: "s")
        builtInDeSaveAs.isAlternate = true
        deMenu.addItem(builtInDeSaveAs)
        deMenu.addItem(NSMenuItem.separator())
        deMenu.addItem(withTitle: "Sichern unter…", action: #selector(NSObject.description), keyEquivalent: "S")

        FileMenuOrganizer.organize(fileMenu: deMenu)

        let deTitles = deMenu.items.filter { !$0.isSeparatorItem }.map(\.title)
        XCTAssertEqual(deTitles.filter { $0 == "Sichern unter…" }.count, 1, "V15-L2: German Ablage menu must have exactly one Sichern unter…")
        XCTAssertEqual(deTitles.prefix(3), ["Sichern", "Sichern unter…", "Duplizieren"])

        // 2. AdapterError & DocumentFormat localized descriptions in EN and DE
        let sampleURL = URL(fileURLWithPath: "/tmp/secret.pages")
        let pwdErr = AdapterError.passwordProtected(sampleURL)
        let enErr = pwdErr.localizedDescription(isGerman: false)
        let deErr = pwdErr.localizedDescription(isGerman: true)
        XCTAssertTrue(enErr.contains("password-protected"))
        XCTAssertTrue(deErr.contains("passwortgeschützt"))
        XCTAssertEqual(DocumentFormat.html.localizedDisplayName(isGerman: true), "HTML (eigenständig)")
        XCTAssertEqual(DocumentFormat.html.localizedDisplayName(isGerman: false), "HTML (Self-Contained)")

        // Negative assertion: L10n must never leak raw dot-separated key names
        let aboutTitle = L10n.string("menu.about")
        XCTAssertFalse(aboutTitle.hasPrefix("menu."))
    }

    func testAboutBoxMetadataCopyrightAndEnglishTaglineV15A1() {
        let model = AboutPanelModel.fromBundle(.main)
        XCTAssertEqual(model.appName, "AntiMark")
        XCTAssertEqual(model.version, "2.0.0")
        XCTAssertEqual(model.build, "10")
        XCTAssertEqual(model.copyright, "© 2026 Kilian Golm")
        XCTAssertEqual(model.tagline, "A lean, native Markdown editor built for agentic workflows.")
        XCTAssertFalse(model.copyright.contains("All rights reserved"), "V15-A1: Legacy placeholder copyright must be replaced")
    }

    func testPortabilityGuideAndBrandSVGAssetsXMLValidityV15D1() throws {
        let repoRoot = repositoryRootURL()

        // 1. Portability documentation
        let portabilityURL = repoRoot.appendingPathComponent("docs/PORTABILITY.md")
        let portabilityText = try String(contentsOf: portabilityURL, encoding: .utf8)
        XCTAssertTrue(portabilityText.contains("YAMLFrontmatterParser"))
        XCTAssertTrue(portabilityText.contains("TextToMarkdownCleaner"))
        XCTAssertTrue(portabilityText.contains("<documents>"))
        XCTAssertTrue(portabilityText.contains("Windows") && portabilityText.contains("Linux"))

        // 2. Brand assets guide
        let brandGuideURL = repoRoot.appendingPathComponent("docs/design/BRAND_ASSETS_GUIDE.md")
        let brandGuideText = try String(contentsOf: brandGuideURL, encoding: .utf8)
        XCTAssertTrue(brandGuideText.contains("Wublitz-Linie"))
        XCTAssertTrue(brandGuideText.contains("Agenten-Dot"))
        XCTAssertTrue(brandGuideText.contains("#4A96DA"))
        XCTAssertTrue(brandGuideText.contains("#F2BA41"))

        // 3. Parse all 4 SVG reference assets on disk via Foundation.XMLParser + negative security assertions
        let expectedSVGs: [(name: String, requiredToken: String)] = [
            ("wublitz-signature.svg", "#4A96DA"),
            ("agent-dot.svg", "#F2BA41"),
            ("wublitz-suite-base-template.svg", "#4A96DA"),
            ("antimark-icon-master.svg", "#304663")
        ]

        for entry in expectedSVGs {
            let svgURL = repoRoot.appendingPathComponent("docs/design/\(entry.name)")
            let svgData = try Data(contentsOf: svgURL)
            let svgText = try XCTUnwrap(String(data: svgData, encoding: .utf8))

            let validator = SVGXMLValidator()
            let parser = XMLParser(data: svgData)
            parser.delegate = validator
            XCTAssertTrue(parser.parse(), "V15-D1: SVG \(entry.name) must be well-formed XML: \(String(describing: parser.parserError))")
            XCTAssertEqual(validator.rootElement, "svg", "V15-D1: Root element of \(entry.name) must be <svg>")
            XCTAssertNotNil(validator.rootViewBox, "V15-D1: \(entry.name) must declare viewBox")
            XCTAssertTrue(svgText.contains(entry.requiredToken), "V15-D1: \(entry.name) must include canonical color token \(entry.requiredToken)")

            // Negative security assertions: no embedded scripts or remote external hrefs
            XCTAssertFalse(svgText.lowercased().contains("<script"), "V15-D1: SVG must not contain <script>")
            XCTAssertFalse(svgText.lowercased().contains("href=\"http"), "V15-D1: SVG must not reference external URLs")
        }
    }

    // MARK: - V1.6 Section & XML Folding Integration & Real-Artifact E2E Tests (V16-E1, V16-P1)

    @MainActor
    func testEditorFoldingViewOnlyInvariantAndAutoRevealV16E1() throws {
        let initialText = """
        # Main Title
        Intro line.
        ## Collapsible Section
        Hidden targetAlpha line 1
        Hidden line 2
        Hidden line 3
        <context>
        XML hidden targetAlpha line
        Second XML line
        </context>
        ## Tail Section
        Visible footer line.
        """

        var boundText = initialText
        let docBinding = Binding(get: { boundText }, set: { boundText = $0 })

        let hostWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 480),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
        let textView = AntiMarkTextView(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
        textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = true
        textView.textContainerInset = NSSize(width: 28, height: 20)
        textView.isRichText = false
        textView.allowsUndo = true
        textView.font = MarkdownEditorView.Coordinator.baseFont
        scrollView.documentView = textView
        hostWindow.contentView = scrollView

        let controller = EditorSessionController()
        let editorView = MarkdownEditorView(
            text: docBinding,
            fileURL: nil,
            controller: controller,
            onScrollPositionChange: { _ in }
        )
        let coordinator = editorView.makeCoordinator()
        coordinator.textView = textView
        coordinator.scrollView = scrollView
        textView.delegate = coordinator
        textView.layoutManager?.delegate = coordinator.foldLayoutDelegate
        controller.textView = textView
        controller.onRefreshFoldingLayout = {
            coordinator.applyFoldState(to: textView)
        }

        textView.string = initialText
        controller.updateMetadata(text: initialText, fileURL: nil)
        let undoManager = try XCTUnwrap(textView.undoManager)
        undoManager.removeAllActions()

        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        layoutManager.ensureLayout(for: textContainer)
        let expandedHeight = layoutManager.usedRect(for: textContainer).height

        // 1. Fold `## Collapsible Section` (line 3) and `<context>` (line 7)
        controller.toggleFold(atStartLine: 3)
        controller.toggleFold(atStartLine: 7)
        XCTAssertEqual(controller.collapsedFoldLines, [3, 7])

        // View-only negative assertions: 0 byte mutation, 0 undo entries!
        XCTAssertEqual(textView.string, initialText, "V16-E1: Folding must NEVER mutate NSTextView string")
        XCTAssertEqual(boundText, initialText, "V16-E1: Folding must NEVER mutate document binding")
        XCTAssertFalse(undoManager.canUndo, "V16-E1: Folding must NEVER push Undo entries")

        // Real TextKit 1 layout shrinks vertically when body lines are folded to `.null` glyphs
        layoutManager.ensureLayout(for: textContainer)
        let collapsedHeight = layoutManager.usedRect(for: textContainer).height
        XCTAssertLessThan(collapsedHeight, expandedHeight - 20.0, "V16-E1: Folded body lines must collapse layout height (expanded=\(expandedHeight), collapsed=\(collapsedHeight))")

        // Verify left gutter hit-test resolves the collapsed header line (line 3)
        // and permanent chevrons + overlay subview stay mounted above TextKit content views
        XCTAssertTrue(textView.subviews.last === textView.foldOverlayView, "V16-E1: FoldIndicatorOverlayView must sit topmost above macOS TextKit subviews")
        // Line 7 (<context>) sits inside collapsed line 3 (## Collapsible Section), so visible headers are [1, 3, 11]
        XCTAssertEqual(textView.visibleFoldableStartLines(), [1, 3, 11], "V16-E1: All currently visible foldable headers must expose permanent chevrons")

        let lineRanges = MarkdownFoldAnalyzer.utf16LineRanges(in: initialText)
        let line3Glyph = layoutManager.glyphIndexForCharacter(at: lineRanges[2].location)
        let line3Rect = layoutManager.lineFragmentUsedRect(forGlyphAt: line3Glyph, effectiveRange: nil)
        let gutterPoint = NSPoint(x: 12, y: textView.textContainerOrigin.y + line3Rect.midY)
        XCTAssertEqual(textView.hitTestFoldControl(at: gutterPoint), 3, "V16-E1: Clicking left fold gutter must target line 3")

        // Regression: Full-width heading reaching the right window edge MUST keep `⋯` pill clamped inside bounds & hittable
        let fullWidthDoc = """
        ### Fixture 3 - Notiz diverse Elemente, diverse Anhänge mit voller Zeilenbreite
        Body line under full-width heading
        ### Next
        Tail
        """
        let narrowTextView = AntiMarkTextView(frame: NSRect(x: 0, y: 0, width: 420, height: 240))
        narrowTextView.textContainer?.widthTracksTextView = true
        narrowTextView.textContainerInset = NSSize(width: 30, height: 20)
        narrowTextView.font = MarkdownEditorView.Coordinator.baseFont
        narrowTextView.string = fullWidthDoc
        narrowTextView.foldRegions = MarkdownFoldAnalyzer.regions(in: fullWidthDoc)
        narrowTextView.collapsedStartLines = [1]
        let clampedEllipsis = try XCTUnwrap(narrowTextView.ellipsisIndicatorRect(forStartLine: 1))
        XCTAssertLessThanOrEqual(
            clampedEllipsis.maxX,
            narrowTextView.bounds.width,
            "V16-E1 Regression: Collapsed `⋯` pill must NEVER clip beyond the right editor edge"
        )
        XCTAssertEqual(
            narrowTextView.hitTestFoldControl(at: NSPoint(x: clampedEllipsis.midX, y: clampedEllipsis.midY)),
            1,
            "V16-E1 Regression: Clamped `⋯` pill must remain clickable"
        )

        // 2. Search (`⌘G`) into hidden `targetAlpha` inside line 4 must auto-reveal line 3
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        controller.searchPattern = "targetAlpha"
        controller.presentSearchBar(withReplace: true)
        XCTAssertFalse(controller.collapsedFoldLines.contains(3), "V16-E1: Finding match inside collapsed section must auto-reveal line 3")
        XCTAssertTrue(controller.collapsedFoldLines.contains(7), "V16-E1: Unrelated collapsed XML block on line 7 stays collapsed")

        // Jump to next match inside `<context>` (line 8) -> must auto-reveal line 7
        controller.findNextMatch()
        XCTAssertFalse(controller.collapsedFoldLines.contains(7), "V16-E1: Next match inside collapsed XML block must auto-reveal line 7")

        // 3. Re-collapse both sections, run Replace All, verify both hidden matches are replaced & 1× ⌘Z restores all
        controller.toggleFold(atStartLine: 3)
        controller.toggleFold(atStartLine: 7)
        XCTAssertEqual(controller.collapsedFoldLines, [3, 7])

        controller.replaceTemplate = "targetBeta"
        undoManager.beginUndoGrouping()
        controller.performReplaceAll(documentText: docBinding)
        undoManager.endUndoGrouping()

        XCTAssertFalse(textView.string.contains("targetAlpha"), "V16-E1: Replace All must replace matches even inside folded sections")
        XCTAssertEqual(textView.string.components(separatedBy: "targetBeta").count - 1, 2)
        XCTAssertEqual(boundText, textView.string)

        undoManager.undo()
        boundText = textView.string
        XCTAssertEqual(textView.string, initialText, "V16-E1: Single Undo must atomically revert Replace All")
    }

    @MainActor
    func testPreviewFoldingScrollSyncAndFullExportsWithCollapsedSectionsV16P1() async throws {
        let workspace = FileManager.default.temporaryDirectory
            .appendingPathComponent("AntiMarkV16P1-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workspace) }

        let markdown = """
        # Release Brief
        - [ ] First visible task
        ## Architecture Notes
        - [ ] Hidden folded task
        Secret folded paragraph FoldedHeadingSentinel.
        <context>
        XML folded content FoldedXmlSentinel.
        </context>
        ## Delivery Checklist
        - [ ] Final visible task
        """

        let engine = MarkdownEngine()
        let regions = engine.foldRegions(in: markdown)
        XCTAssertTrue(regions.contains { $0.startLine == 3 })
        XCTAssertTrue(regions.contains { $0.startLine == 6 })

        // 1. Preview HTML with line 3 (`## Architecture Notes`) collapsed:
        let previewHTML = engine.renderPreviewDocument(
            markdown,
            options: HTMLRenderOptions(mode: .preview, collapsedStartLines: [3])
        )
        XCTAssertTrue(previewHTML.contains("class=\"foldable-heading is-collapsed\" data-line=\"3\""))
        XCTAssertTrue(previewHTML.contains("data-fold-line=\"3\" aria-expanded=\"false\""))
        XCTAssertTrue(previewHTML.contains("data-fold-hidden=\"true\" hidden"))
        // Checkbox index invariant: hidden task is index 1, so final visible task MUST retain index 2!
        XCTAssertTrue(previewHTML.contains("data-checkbox-index=\"0\""))
        XCTAssertTrue(previewHTML.contains("data-checkbox-index=\"2\""))
        // Visible heading after folded section retains exact 1-based data-line="9"
        XCTAssertTrue(previewHTML.contains("data-line=\"9\""))

        // 2. Preview HTML with ONLY XML block (line 6) collapsed:
        let xmlCollapsedHTML = engine.renderHTMLFragment(
            markdown,
            options: HTMLRenderOptions(mode: .preview, collapsedStartLines: [6])
        )
        XCTAssertTrue(xmlCollapsedHTML.contains("class=\"xml-prompt-block is-collapsed\" data-line=\"6\""))
        XCTAssertTrue(xmlCollapsedHTML.contains("<div class=\"xml-prompt-body\" data-fold-hidden=\"true\" hidden>"))

        // 3. Negative Assertion (Real Native PDF Export): `.printPDF` MUST ignore collapsedStartLines and export 100%
        let pdfBodyHTML = engine.renderHTMLFragment(
            markdown,
            options: HTMLRenderOptions(mode: .printPDF, collapsedStartLines: [3, 6])
        )
        XCTAssertFalse(pdfBodyHTML.contains("data-fold-hidden"), "V16-P1: printPDF body must NEVER hide folded sections")
        XCTAssertFalse(pdfBodyHTML.contains("class=\"fold-toggle\""), "V16-P1: printPDF must NEVER emit interactive fold buttons")

        let pdfURL = workspace.appendingPathComponent("folded-export.pdf")
        try await NativePDFExporter().exportPDF(
            markdown: markdown,
            sourceDocumentURL: nil,
            to: pdfURL,
            copyAttachments: false
        )
        let pdfDoc = try XCTUnwrap(PDFDocument(url: pdfURL))
        let pdfText = (0..<pdfDoc.pageCount)
            .compactMap { pdfDoc.page(at: $0)?.string }
            .joined(separator: "\n")
        XCTAssertTrue(
            pdfText.contains("FoldedHeadingSentinel"),
            "V16-P1: Real PDF export must include collapsed heading content; extracted=\(pdfText)"
        )
        XCTAssertTrue(
            pdfText.contains("FoldedXmlSentinel"),
            "V16-P1: Real PDF export must include collapsed XML block content; extracted=\(pdfText)"
        )

        // 4. Negative Assertion (Real Agent Context Bundle XML): always 100% complete
        let mdURL = workspace.appendingPathComponent("Brief.md")
        try DocumentStore().writeText(markdown, to: mdURL)
        let bundleResult = try AgentContextBundleBuilder().buildBundle(from: [mdURL])
        let parsed = try AgentContextBundleParser.parse(Data(bundleResult.xml.utf8))
        XCTAssertEqual(parsed.first?.content, markdown)

        // 5. Negative Assertion (Real Pandoc HTML export when installed): always 100% complete
        guard PandocLocator.resolveExecutableURL() != nil else {
            throw XCTSkip("Pandoc not installed locally; skipping Pandoc folded-HTML completeness check.")
        }
        let htmlOut = workspace.appendingPathComponent("Brief.html")
        let pandoc = PandocExportAdapter()
        try await pandoc.exportAsync(DocumentExportRequest(
            markdown: markdown,
            sourceDocumentURL: mdURL,
            destinationURL: htmlOut,
            format: .html,
            embedResources: true,
            copyAttachments: false
        ))
        let exportedHTML = try String(contentsOf: htmlOut, encoding: .utf8)
        XCTAssertTrue(exportedHTML.contains("FoldedHeadingSentinel"))
        XCTAssertTrue(exportedHTML.contains("FoldedXmlSentinel"))
    }

    // MARK: - V1.7 macOS Share Sheet E2E & Bundle Verification (V17-S3, V17-S4, V17-B1)

    @MainActor
    func testIncomingShareHandoffEndToEndV17S3() async throws {
        let workspace = FileManager.default.temporaryDirectory
            .appendingPathComponent("AntiMarkV17S3-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workspace) }

        let stagingDir = workspace.appendingPathComponent(ShareHandoffStore.stagingDirectoryName, isDirectory: true)
        let store = ShareHandoffStore(writeDirectory: stagingDir, allowedBaseDirectories: [stagingDir])
        let coordinator = ShareHandoffCoordinator.shared

        func roundTrip(_ extensionItem: NSExtensionItem) async throws -> ResolvedIncomingShareAction {
            let extracted = try await ShareExtensionPayloadExtractor.extractPayload(
                from: [extensionItem],
                stagingStore: store
            )
            let payload = try XCTUnwrap(extracted, "V17-S3: Expected payload from NSExtensionItem")
            let fileURL = try store.writePayload(payload)
            let handoffURL = try XCTUnwrap(store.makeHandoffURL(for: fileURL))
            let consumed = try store.consumePayload(from: handoffURL)
            XCTAssertFalse(
                FileManager.default.fileExists(atPath: fileURL.path),
                "V17-S3: Consumed handoff JSON must be deleted immediately"
            )
            defer {
                store.cleanupStagedCopyIfNeeded(for: consumed)
            }
            return try await coordinator.resolveAction(for: consumed)
        }

        // 1. Explicit Markdown preserves YAML frontmatter & Apple Notes trailing spaces byte-identically
        let rawMD = "---\nname: shared-rule\n---\n# Regel  \n  \n- [ ] Prüfen  "
        let mdItem = NSExtensionItem()
        mdItem.attachments = [
            NSItemProvider(item: rawMD as NSString, typeIdentifier: "net.daringfireball.markdown")
        ]
        let mdAction = try await roundTrip(mdItem)
        XCTAssertEqual(mdAction, .openNewDocument(markdown: rawMD))

        // 2. Apple Notes / Safari HTML converts to clean Markdown and strips <script>/<style>
        let htmlString = "<html><head><style>.x{}</style></head><body><h2>Besprechung</h2><p><strong>Wichtig</strong> <script>evil()</script></p></body></html>"
        let htmlItem = NSExtensionItem()
        htmlItem.attachments = [
            NSItemProvider(item: Data(htmlString.utf8) as NSData, typeIdentifier: UTType.html.identifier)
        ]
        let htmlAction = try await roundTrip(htmlItem)
        if case .openNewDocument(let convertedMD) = htmlAction {
            XCTAssertTrue(convertedMD.contains("## Besprechung"))
            XCTAssertTrue(convertedMD.contains("**Wichtig**"))
            XCTAssertFalse(convertedMD.contains("<script"))
            XCTAssertFalse(convertedMD.contains("evil()"))
        } else {
            XCTFail("V17-S3: HTML share must resolve to .openNewDocument, got \(htmlAction)")
        }

        // 3. Real AppKit RTF data -> Markdown
        let rtfAttributed = NSAttributedString(
            string: "RTF Notiz Überprüfung",
            attributes: [.font: NSFont.boldSystemFont(ofSize: 14)]
        )
        let rtfData = try rtfAttributed.data(
            from: NSRange(location: 0, length: rtfAttributed.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
        )
        let rtfItem = NSExtensionItem()
        rtfItem.attachments = [
            NSItemProvider(item: rtfData as NSData, typeIdentifier: UTType.rtf.identifier)
        ]
        let rtfAction = try await roundTrip(rtfItem)
        if case .openNewDocument(let rtfMD) = rtfAction {
            XCTAssertTrue(rtfMD.contains("RTF Notiz Überprüfung"))
        } else {
            XCTFail("V17-S3: RTF share must resolve to .openNewDocument, got \(rtfAction)")
        }

        // 4. Web URL + Title + Excerpt (Safari share)
        let webItem = NSExtensionItem()
        webItem.attributedTitle = NSAttributedString(string: "Swift Documentation")
        webItem.attributedContentText = NSAttributedString(string: "Selected passage.")
        webItem.attachments = [
            NSItemProvider(item: NSURL(string: "https://swift.org/documentation/")!, typeIdentifier: UTType.url.identifier)
        ]
        let webAction = try await roundTrip(webItem)
        XCTAssertEqual(
            webAction,
            .openNewDocument(markdown: "[Swift Documentation](https://swift.org/documentation/)\n\nSelected passage.")
        )

        // 5. Real Golden Master `.md` file -> opens original file in place (preserving Attachments/)
        let goldenDir = try goldenMasterRoot().appendingPathComponent("Attachments Note", isDirectory: true)
        let goldenMD = goldenDir.appendingPathComponent("Attachments Note.md")
        let mdFileItem = NSExtensionItem()
        mdFileItem.attachments = [
            NSItemProvider(item: goldenMD as NSURL, typeIdentifier: UTType.fileURL.identifier)
        ]
        let mdFileAction = try await roundTrip(mdFileItem)
        XCTAssertEqual(mdFileAction, .openExistingFile(goldenMD))

        // 6. Real generated PDF file -> direct PDFKit extraction into a new unsaved document
        let realPDFFile = workspace.appendingPathComponent("SharedReport.pdf")
        try await NativePDFExporter().exportPDF(
            markdown: "# Shared PDF Report\n\nExtracted text from shared PDF artifact.",
            sourceDocumentURL: nil,
            to: realPDFFile,
            copyAttachments: false
        )
        let pdfFileItem = NSExtensionItem()
        pdfFileItem.attachments = [
            NSItemProvider(item: realPDFFile as NSURL, typeIdentifier: UTType.fileURL.identifier)
        ]
        let pdfAction = try await roundTrip(pdfFileItem)
        if case .openNewDocument(let pdfMarkdown) = pdfAction {
            XCTAssertTrue(
                pdfMarkdown.contains("Shared PDF Report"),
                "V17-S3: Shared PDF must extract real text via PDFKit; got: \(pdfMarkdown)"
            )
            XCTAssertTrue(pdfMarkdown.contains("Extracted text from shared PDF artifact"))
        } else {
            XCTFail("V17-S3: Shared PDF must extract directly via PDFKit into .openNewDocument, got \(pdfAction)")
        }

        // 7. Real `.docx` file -> routes to importWithSaveDialog; unsupported `.bin` -> unsupportedFile
        let goldenAttachments = goldenDir.appendingPathComponent("Attachments", isDirectory: true)
        let docxFile = try XCTUnwrap(
            FileManager.default.contentsOfDirectory(at: goldenAttachments, includingPropertiesForKeys: nil)
                .first { $0.pathExtension.lowercased() == "docx" }
        )
        let docxItem = NSExtensionItem()
        docxItem.attachments = [
            NSItemProvider(item: docxFile as NSURL, typeIdentifier: UTType.fileURL.identifier)
        ]
        let docxAction = try await roundTrip(docxItem)
        XCTAssertEqual(docxAction, .importWithSaveDialog(sourceURL: docxFile, format: .docx))

        let unsupportedFile = workspace.appendingPathComponent("payload.bin")
        try Data([0x00, 0xFF, 0x10]).write(to: unsupportedFile)
        let binItem = NSExtensionItem()
        binItem.attachments = [
            NSItemProvider(item: unsupportedFile as NSURL, typeIdentifier: UTType.fileURL.identifier)
        ]
        let binAction = try await roundTrip(binItem)
        XCTAssertEqual(
            binAction,
            .unsupportedFile(fileExtension: "bin", filename: "payload.bin")
        )

        // 8. Negative Assertion: zero leftover handoff JSON files & existing document untouched by new-doc queue
        let remainingJSON = (try? FileManager.default.contentsOfDirectory(at: stagingDir, includingPropertiesForKeys: nil)) ?? []
        XCTAssertTrue(remainingJSON.isEmpty, "V17-S3: No orphan staging files may remain; found: \(remainingJSON)")

        // 9. Regression V1.7-Fix: Apple Notes flat-RTFD, iCloud URL + plain-text priority, bare iCloud URL hint,
        //    Finder .html file, direct non-file com.adobe.pdf provider, and URL deduplication
        let rtfdSource = NSMutableAttributedString(
            string: "Apple Notiz Überschrift\nFetter Absatz",
            attributes: [.font: NSFont.boldSystemFont(ofSize: 15)]
        )
        let rtfdData = try rtfdSource.data(
            from: NSRange(location: 0, length: rtfdSource.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtfd]
        )
        let rtfdItem = NSExtensionItem()
        rtfdItem.attachments = [
            NSItemProvider(item: rtfdData as NSData, typeIdentifier: UTType.flatRTFD.identifier)
        ]
        let rtfdAction = try await roundTrip(rtfdItem)
        if case .openNewDocument(let rtfdMD) = rtfdAction {
            XCTAssertTrue(rtfdMD.contains("Apple Notiz Überschrift"), "V17-S3: flat-RTFD must decode cleanly; got: \(rtfdMD)")
            XCTAssertTrue(rtfdMD.contains("Fetter Absatz"))
        } else {
            XCTFail("V17-S3: flat-RTFD share must resolve to .openNewDocument, got \(rtfdAction)")
        }

        // Apple Notes attaching BOTH an iCloud note URL and plain-text note body -> MUST prefer note text!
        let notesCombinedItem = NSExtensionItem()
        notesCombinedItem.attachments = [
            NSItemProvider(
                item: NSURL(string: "https://www.icloud.com/notes/000ExampleNoteID000000001")!,
                typeIdentifier: UTType.url.identifier
            ),
            NSItemProvider(
                item: "# Projekt-Notiz\nWichtiger Inhalt aus Apple Notizen" as NSString,
                typeIdentifier: UTType.plainText.identifier
            )
        ]
        let notesCombinedAction = try await roundTrip(notesCombinedItem)
        XCTAssertEqual(
            notesCombinedAction,
            .openNewDocument(markdown: "# Projekt-Notiz\nWichtiger Inhalt aus Apple Notizen")
        )

        // Apple Notes Collaborate-only iCloud URL (no text/RTF/HTML) -> opens with clickable link + localized hint
        let bareNotesURLItem = NSExtensionItem()
        bareNotesURLItem.attachments = [
            NSItemProvider(
                item: NSURL(string: "https://www.icloud.com/notes/000ExampleNoteID000000002")!,
                typeIdentifier: UTType.url.identifier
            )
        ]
        let bareExtractedRaw = try await ShareExtensionPayloadExtractor.extractPayload(from: [bareNotesURLItem], stagingStore: store)
        let bareExtracted = try XCTUnwrap(bareExtractedRaw)
        let bareActionDE = try await coordinator.resolveAction(for: bareExtracted, locale: .german)
        if case .openNewDocument(let mdDE) = bareActionDE {
            XCTAssertTrue(mdDE.contains("https://www.icloud.com/notes/000ExampleNoteID000000002"))
            XCTAssertTrue(mdDE.contains("Kopie senden"))
        } else {
            XCTFail("Expected .openNewDocument for bare Apple Notes iCloud URL")
        }

        // Ephemeral `.html` file in `/var/folders/...` -> staged copy created and routed cleanly to `.importWithSaveDialog(format: .html)`
        let htmlFile = workspace.appendingPathComponent("WebExport.html")
        try "<html><body><h1>Webseite</h1><p>Inhalt</p></body></html>".write(to: htmlFile, atomically: true, encoding: .utf8)
        let htmlFileItem = NSExtensionItem()
        htmlFileItem.attachments = [
            NSItemProvider(item: htmlFile as NSURL, typeIdentifier: UTType.fileURL.identifier)
        ]
        let htmlFileAction = try await roundTrip(htmlFileItem)
        if case .importWithSaveDialog(let resolvedHTMLURL, let format) = htmlFileAction {
            XCTAssertEqual(format, .html)
            XCTAssertEqual(resolvedHTMLURL.lastPathComponent, "WebExport.html")
        } else {
            XCTFail("Expected .importWithSaveDialog for shared .html file, got \(htmlFileAction)")
        }

        // Failure cleanup regression: if NSWorkspace.open(handoffURL) fails, both handoff JSON and staged temp copy are removed
        let failStagingDir = workspace.appendingPathComponent("FailDeliveryStaging", isDirectory: true)
        let failStore = ShareHandoffStore(writeDirectory: failStagingDir, allowedBaseDirectories: [failStagingDir])
        let stagedFailURL = try failStore.stageFileData(Data("PDF".utf8), filename: "BrokenOpen.pdf", payloadID: "fail-id-1")
        let failPayload = ShareHandoffPayload(
            id: "fail-id-1",
            kind: .fileURL,
            filePath: stagedFailURL.path,
            isStagedFileCopy: true,
            originalFilename: "BrokenOpen.pdf"
        )
        do {
            try await ShareExtensionPayloadExtractor.writeAndDeliverPayload(failPayload, stagingStore: failStore) { _ in
                throw CocoaError(.fileReadNoPermission)
            }
            XCTFail("Expected writeAndDeliverPayload to rethrow open failure")
        } catch {
            // expected
        }
        let leftoverFailFiles = (try? FileManager.default.contentsOfDirectory(at: failStagingDir, includingPropertiesForKeys: nil)) ?? []
        XCTAssertTrue(
            leftoverFailFiles.isEmpty,
            "Failed NSWorkspace.open(handoffURL) must clean up both JSON envelope and staged temp copy; found: \(leftoverFailFiles)"
        )

        // Direct non-file `com.adobe.pdf` data provider -> staged as .pdf -> extracted via PDFKit -> cleaned up
        let pdfBytes = try Data(contentsOf: realPDFFile)
        let directPDFProvider = NSItemProvider()
        directPDFProvider.registerDataRepresentation(forTypeIdentifier: UTType.pdf.identifier, visibility: .all) { completion in
            completion(pdfBytes, nil)
            return nil
        }
        let directPDFItem = NSExtensionItem()
        directPDFItem.attributedTitle = NSAttributedString(string: "Preview PDF")
        directPDFItem.attachments = [directPDFProvider]
        let directPDFPayloadRaw = try await ShareExtensionPayloadExtractor.extractPayload(from: [directPDFItem], stagingStore: store)
        let directPDFPayload = try XCTUnwrap(directPDFPayloadRaw)
        XCTAssertTrue(directPDFPayload.isStagedFileCopy)
        let directPDFAction = try await coordinator.resolveAction(for: directPDFPayload)
        store.cleanupStagedCopyIfNeeded(for: directPDFPayload)
        if case .openNewDocument(let extractedDirectPDF) = directPDFAction {
            XCTAssertTrue(extractedDirectPDF.contains("Shared PDF Report"))
        } else {
            XCTFail("Expected direct PDF data provider to resolve to .openNewDocument")
        }
        if let stagedPath = directPDFPayload.filePath {
            XCTAssertFalse(FileManager.default.fileExists(atPath: stagedPath), "Staged PDF copy must be deleted after cleanup")
        }

        // Extension diagnostics for unknown UTI + Host URL deduplication across kAEGetURL / application(_:open:) / onOpenURL
        let unknownProvider = NSItemProvider()
        unknownProvider.registerDataRepresentation(forTypeIdentifier: "com.example.proprietary-blob", visibility: .all) { completion in
            completion(Data([0x01, 0x02]), nil)
            return nil
        }
        let unknownItem = NSExtensionItem()
        unknownItem.attachments = [unknownProvider]
        XCTAssertEqual(
            ShareExtensionPayloadExtractor.registeredTypeIdentifiers(in: [unknownItem]),
            ["com.example.proprietary-blob"]
        )
        let unknownExtracted = try await ShareExtensionPayloadExtractor.extractPayload(from: [unknownItem], stagingStore: store)
        XCTAssertNil(unknownExtracted, "Unknown proprietary UTI must return nil so ShareViewController shows localized error")

        coordinator.resetDeduplicationStateForTesting()
        let dedupURL = URL(string: "antimark://share?file=/tmp/AntiMarkShareHandoff/dedup-test.json")!
        XCTAssertTrue(coordinator.claimIncomingURL(dedupURL), "First delivery must be claimed")
        XCTAssertFalse(coordinator.claimIncomingURL(dedupURL), "Duplicate system callback for same URL must be ignored")
        coordinator.resetDeduplicationStateForTesting()

        let existingDoc = MarkdownDocument(text: "Existing Open Document")
        PendingDocumentTextQueue.shared.clear()
        PendingDocumentTextQueue.shared.enqueue("Incoming Shared Content")
        let newDoc = MarkdownDocument.makeForNewWindow()
        XCTAssertEqual(newDoc.text, "Incoming Shared Content")
        XCTAssertEqual(existingDoc.text, "Existing Open Document", "V17-S3: Existing document must never be overwritten")
        XCTAssertEqual(MarkdownDocument.makeForNewWindow().text, "")
    }

    @MainActor
    func testOutgoingShareArtifactsAndAsyncStagingLifecycleV17S4() async throws {
        let workspace = FileManager.default.temporaryDirectory
            .appendingPathComponent("AntiMarkV17S4-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workspace) }

        let goldenDir = try goldenMasterRoot().appendingPathComponent("Attachments Note", isDirectory: true)
        let noteCopyDir = workspace.appendingPathComponent("Attachments Note Copy", isDirectory: true)
        try FileManager.default.copyItem(at: goldenDir, to: noteCopyDir)
        let sourceMDURL = noteCopyDir.appendingPathComponent("Attachments Note.md")
        let baseBody = try DocumentStore().readText(at: sourceMDURL)

        let frontmatterMarkdown = """
        ---
        name: share-golden-master
        secret_key: FrontmatterMustStayHiddenInRichText
        ---
        # Share Test Überblick

        External reference: [Apple](https://www.apple.com)

        \(baseBody)
        """
        try DocumentStore().writeText(frontmatterMarkdown, to: sourceMDURL)

        let outgoingRoot = workspace.appendingPathComponent("OutgoingStaging", isDirectory: true)
        let stagingStore = OutgoingShareStagingStore(rootDirectory: outgoingRoot)
        let prefsSuite = "de.antimark.tests.v17s4.\(UUID().uuidString)"
        let prefsDefaults = try XCTUnwrap(UserDefaults(suiteName: prefsSuite))
        defer { prefsDefaults.removePersistentDomain(forName: prefsSuite) }
        let prefsStore = ExportPreferencesStore(userDefaults: prefsDefaults)

        let service = OutgoingShareService(
            stagingStore: stagingStore,
            preferencesStore: prefsStore
        )

        // 1. Markdown (Text) respects active selection when present, else full document
        let selectionPkg = try await service.prepareSharePackage(
            format: .markdownText,
            markdown: frontmatterMarkdown,
            selectionMarkdown: "**Selected Slice**",
            sourceDocumentURL: sourceMDURL
        )
        XCTAssertEqual(selectionPkg.items.first as? String, "**Selected Slice**")
        XCTAssertNil(selectionPkg.stagedSession)
        let composeEmailService = try XCTUnwrap(
            NSSharingService(named: .composeEmail) ?? NSSharingService(named: .composeMessage),
            "V17-S4: Expected built-in macOS NSSharingService"
        )
        XCTAssertTrue(
            composeEmailService.canPerform(withItems: selectionPkg.items),
            "V17-S4: macOS NSSharingService must accept plain Markdown text items"
        )
        let textShareMenuItem = NSSharingServicePicker(items: selectionPkg.items).standardShareMenuItem
        XCTAssertFalse(textShareMenuItem.title.isEmpty)

        // 2. Markdown File (.md): unmodified saved file shares original URL; unsaved/modified stages byte-identical copy
        let savedMDPkg = try await service.prepareSharePackage(
            format: .markdownFile,
            markdown: frontmatterMarkdown,
            sourceDocumentURL: sourceMDURL
        )
        XCTAssertEqual(savedMDPkg.items.first as? URL, sourceMDURL)
        XCTAssertNil(savedMDPkg.stagedSession)

        let unsavedMDPkg = try await service.prepareSharePackage(
            format: .markdownFile,
            markdown: frontmatterMarkdown + "\nUnsaved tail",
            sourceDocumentURL: nil
        )
        let unsavedMDURL = try XCTUnwrap(unsavedMDPkg.items.first as? URL)
        XCTAssertNotNil(unsavedMDPkg.stagedSession)
        XCTAssertEqual(try String(contentsOf: unsavedMDURL, encoding: .utf8), frontmatterMarkdown + "\nUnsaved tail")

        // 3. Rich Text / HTML (NSAttributedString): omits YAML frontmatter & never leaks antimark-asset://
        let richPkg = try await service.prepareSharePackage(
            format: .richText,
            markdown: frontmatterMarkdown,
            sourceDocumentURL: sourceMDURL
        )
        let attributed = try XCTUnwrap(richPkg.items.first as? NSAttributedString)
        XCTAssertTrue(attributed.string.contains("Share Test Überblick"))
        XCTAssertFalse(
            attributed.string.contains("FrontmatterMustStayHiddenInRichText"),
            "V17-S4: YAML frontmatter must NOT leak into Rich Text for Apple Notes"
        )
        XCTAssertFalse(attributed.string.contains("antimark-asset://"))
        XCTAssertTrue(
            composeEmailService.canPerform(withItems: richPkg.items),
            "V17-S4: macOS NSSharingService must accept NSAttributedString rich-text items"
        )

        // 4. Native PDF (.pdf): real PDFDocument with content, clickable external links, and ZERO file:/// or /Users/ leaks
        let pdfPkg = try await service.prepareSharePackage(
            format: .pdf,
            markdown: frontmatterMarkdown,
            sourceDocumentURL: sourceMDURL
        )
        let pdfURL = try XCTUnwrap(pdfPkg.items.first as? URL)
        let pdfSession = try XCTUnwrap(pdfPkg.stagedSession)
        let pdfDoc = try XCTUnwrap(PDFDocument(url: pdfURL))
        XCTAssertGreaterThan(pdfDoc.pageCount, 0)
        let pdfText = (0..<pdfDoc.pageCount).compactMap { pdfDoc.page(at: $0)?.string }.joined(separator: "\n")
        XCTAssertTrue(pdfText.contains("Share Test"))
        var foundExternalHTTPSLink = false
        for pageIdx in 0..<pdfDoc.pageCount {
            for annotation in pdfDoc.page(at: pageIdx)?.annotations ?? [] {
                if let urlStr = annotation.url?.absoluteString {
                    if urlStr.hasPrefix("https://www.apple.com") {
                        foundExternalHTTPSLink = true
                    }
                    XCTAssertFalse(urlStr.contains("antimark-asset://"), "V17-S4: PDF link leaked internal scheme: \(urlStr)")
                    XCTAssertFalse(urlStr.lowercased().hasPrefix("file:"), "V17-S4: Shared PDF must never leak absolute file:/// path: \(urlStr)")
                    XCTAssertFalse(urlStr.contains("/Users/"), "V17-S4: Shared PDF must never leak /Users/ path: \(urlStr)")
                    XCTAssertFalse(urlStr.contains("/var/"), "V17-S4: Shared PDF must never leak /var/ temp path: \(urlStr)")
                }
            }
        }
        XCTAssertTrue(foundExternalHTTPSLink, "V17-S4: External HTTPS links must remain clickable in shared PDFs")
        // Async receiver protection: staged file MUST remain on disk after prepare AND after choosing a sharing service!
        XCTAssertTrue(FileManager.default.fileExists(atPath: pdfSession.fileURL.path))
        XCTAssertTrue(
            composeEmailService.canPerform(withItems: pdfPkg.items),
            "V17-S4: macOS NSSharingService must accept staged PDF file URL"
        )
        service.handlePickerCompletion(chosenService: composeEmailService, stagedSession: pdfSession)
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: pdfSession.fileURL.path),
            "V17-S4: Staged share file must NOT be deleted when user selects an async sharing service"
        )

        // Concurrency regression: overlapping NSSharingServicePickers must track independent staged sessions
        let overlapPkgA = try await service.prepareSharePackage(
            format: .markdownFile,
            markdown: "# Overlap A",
            sourceDocumentURL: nil
        )
        let overlapPkgB = try await service.prepareSharePackage(
            format: .markdownFile,
            markdown: "# Overlap B",
            sourceDocumentURL: nil
        )
        let sessionA = try XCTUnwrap(overlapPkgA.stagedSession)
        let sessionB = try XCTUnwrap(overlapPkgB.stagedSession)
        let pickerA = NSSharingServicePicker(items: overlapPkgA.items)
        let pickerB = NSSharingServicePicker(items: overlapPkgB.items)
        service.registerPicker(pickerA, stagedSession: sessionA)
        service.registerPicker(pickerB, stagedSession: sessionB)
        XCTAssertEqual(service.activePickerCountForTesting, 2)

        // Cancelling pickerA deletes ONLY sessionA; sessionB stays intact until pickerB finishes
        service.sharingServicePicker(pickerA, didChoose: nil)
        XCTAssertFalse(FileManager.default.fileExists(atPath: sessionA.sessionDirectoryURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sessionB.fileURL.path))
        XCTAssertEqual(service.activePickerCountForTesting, 1)

        // Completing pickerB preserves sessionB for async receivers and clears active picker tracking
        service.sharingServicePicker(pickerB, didChoose: composeEmailService)
        XCTAssertTrue(FileManager.default.fileExists(atPath: sessionB.fileURL.path))
        XCTAssertEqual(service.activePickerCountForTesting, 0)
        // Conversely, dismissing/cancelling the picker (`chosenService == nil`) cleans up immediately
        let cancelledPkg = try await service.prepareSharePackage(
            format: .markdownFile,
            markdown: "# Ephemeral Cancel Test",
            sourceDocumentURL: nil
        )
        let cancelledSession = try XCTUnwrap(cancelledPkg.stagedSession)
        XCTAssertTrue(FileManager.default.fileExists(atPath: cancelledSession.fileURL.path))
        service.handlePickerCompletion(chosenService: nil, stagedSession: cancelledSession)
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: cancelledSession.sessionDirectoryURL.path),
            "V17-S4: Dismissing Share picker without choosing a service must clean up temp session"
        )

        // 5. Agent Context Bundle (.xml): XMLParser-valid, zero /Users/ home directory leak
        let xmlPkg = try await service.prepareSharePackage(
            format: .agentXML,
            markdown: frontmatterMarkdown,
            sourceDocumentURL: sourceMDURL
        )
        let xmlURL = try XCTUnwrap(xmlPkg.items.first as? URL)
        let xmlText = try String(contentsOf: xmlURL, encoding: .utf8)
        let parsedDocs = try AgentContextBundleParser.parse(Data(xmlText.utf8))
        XCTAssertEqual(parsedDocs.count, 1)
        XCTAssertEqual(parsedDocs.first?.content, frontmatterMarkdown)
        XCTAssertFalse(
            parsedDocs.first?.path.contains("/Users/") ?? true,
            "V17-S4: Agent XML document path must never leak /Users/ home path"
        )

        // 6. Negative Assertions: missing pandoc / missing Pages throw AdapterError.toolUnavailable with zero orphan folders
        let unavailableRoot = workspace.appendingPathComponent("UnavailableStaging", isDirectory: true)
        let unavailableStaging = OutgoingShareStagingStore(rootDirectory: unavailableRoot)
        let unavailablePandoc = PandocExportAdapter(executableSearchPaths: ["/nonexistent/antimark-pandoc"])
        let missingToolService = OutgoingShareService(
            stagingStore: unavailableStaging,
            pandocExporter: unavailablePandoc,
            pagesExporter: PagesExportAdapter(
                pandocExporter: unavailablePandoc,
                pagesSearchPaths: ["/nonexistent/AntiMarkPages.app"]
            ),
            preferencesStore: prefsStore
        )

        do {
            _ = try await missingToolService.prepareSharePackage(format: .docx, markdown: "# Hi")
            XCTFail("V17-S4: Expected AdapterError.toolUnavailable for missing pandoc")
        } catch AdapterError.toolUnavailable(let tool) {
            XCTAssertEqual(tool, "pandoc")
        }

        do {
            _ = try await missingToolService.prepareSharePackage(format: .pages, markdown: "# Hi")
            XCTFail("V17-S4: Expected AdapterError.toolUnavailable for missing pandoc/Pages")
        } catch AdapterError.toolUnavailable {
            // expected
        }
        let orphanSessions = (try? FileManager.default.contentsOfDirectory(at: unavailableRoot, includingPropertiesForKeys: nil)) ?? []
        XCTAssertTrue(orphanSessions.isEmpty, "V17-S4: Failed tool checks must not leave orphan staging directories")

        // 7. Real DOCX (requires Pandoc)
        guard PandocLocator.resolveExecutableURL() != nil else {
            throw XCTSkip("Pandoc not installed locally; skipping real DOCX/Pages outgoing share artifact checks.")
        }
        let docxPkg = try await service.prepareSharePackage(
            format: .docx,
            markdown: frontmatterMarkdown,
            sourceDocumentURL: sourceMDURL
        )
        let docxURL = try XCTUnwrap(docxPkg.items.first as? URL)
        let docXML = try readZipEntry(at: docxURL, entryPath: "word/document.xml")
        XCTAssertTrue(docXML.contains("Share Test"))
        XCTAssertFalse(docXML.contains("antimark-asset://"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: docxURL.path))

        // 8. Real Pages (requires Apple Pages alongside Pandoc, protecting any open user Pages docs)
        guard let pagesInstall = PagesLocator.resolveInstallation() else {
            throw XCTSkip("Apple Pages not installed locally; skipping real .pages outgoing share artifact check.")
        }
        let openBefore = listOpenPagesDocumentNames(bundleIdentifier: pagesInstall.bundleIdentifier)
        let pagesPkg = try await service.prepareSharePackage(
            format: .pages,
            markdown: frontmatterMarkdown,
            sourceDocumentURL: sourceMDURL
        )
        let pagesURL = try XCTUnwrap(pagesPkg.items.first as? URL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: pagesURL.path))
        XCTAssertNoThrow(try PagesFileValidator.validateReadablePagesDocument(at: pagesURL))
        let openAfter = listOpenPagesDocumentNames(bundleIdentifier: pagesInstall.bundleIdentifier)
        XCTAssertEqual(openAfter, openBefore, "V17-S4: Pages share must preserve any open user documents")
    }

    @MainActor
    func testOutgoingArtifactOpenInDefaultAppAndSaveToICloudDriveV17A1() async throws {
        let workspace = FileManager.default.temporaryDirectory
            .appendingPathComponent("AntiMarkV17A1-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workspace) }

        let sampleMD = """
        ---
        name: artifact-handoff
        ---
        # Artifact Handoff Check

        Verifying Open in Default App and Save to iCloud Drive for exported artifacts.
        """
        let sourceDir = workspace.appendingPathComponent("SourceDocs", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDir, withIntermediateDirectories: true)
        let sourceMDURL = sourceDir.appendingPathComponent("ArtifactCheck.md")
        try DocumentStore().writeText(sampleMD, to: sourceMDURL)

        let openStagingRoot = workspace.appendingPathComponent("OpenStaging", isDirectory: true)
        let openStagingStore = OutgoingShareStagingStore(rootDirectory: openStagingRoot)
        let openService = OutgoingShareService(stagingStore: openStagingStore)

        // 1. Open in Default App (PDF + XML): produces valid real artifact and preserves staged file after open
        var openedPDFURL: URL?
        let pdfOpenResult = try await openService.openArtifactInDefaultApp(
            format: .pdf,
            markdown: sampleMD,
            sourceDocumentURL: sourceMDURL,
            defaultAppResolver: { _ in URL(fileURLWithPath: "/System/Applications/Preview.app") },
            workspaceOpener: { url in openedPDFURL = url }
        )
        let capturedPDFURL = try XCTUnwrap(openedPDFURL)
        XCTAssertEqual(capturedPDFURL, pdfOpenResult.stagedSession.fileURL)
        XCTAssertEqual(pdfOpenResult.defaultApplicationName, "Preview")
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: capturedPDFURL.path),
            "V17-A1: Staged PDF must stay alive on disk after Open in Default App so the target app can read it"
        )
        let openedPDFDoc = try XCTUnwrap(PDFDocument(url: capturedPDFURL))
        XCTAssertGreaterThan(openedPDFDoc.pageCount, 0)

        var openedXMLURL: URL?
        let xmlOpenResult = try await openService.openArtifactInDefaultApp(
            format: .agentXML,
            markdown: sampleMD,
            sourceDocumentURL: sourceMDURL,
            defaultAppResolver: { _ in URL(fileURLWithPath: "/System/Applications/TextEdit.app") },
            workspaceOpener: { url in openedXMLURL = url }
        )
        let capturedXMLURL = try XCTUnwrap(openedXMLURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: capturedXMLURL.path))
        let parsedOpenedXML = try AgentContextBundleParser.parse(Data(contentsOf: capturedXMLURL))
        XCTAssertEqual(parsedOpenedXML.first?.content, sampleMD)
        XCTAssertEqual(xmlOpenResult.defaultApplicationName, "TextEdit")

        // 2. Negative Assertion: Missing default application throws localized error & cleans up staged artifact immediately
        let noAppRoot = workspace.appendingPathComponent("NoAppStaging", isDirectory: true)
        let noAppService = OutgoingShareService(stagingStore: OutgoingShareStagingStore(rootDirectory: noAppRoot))
        do {
            _ = try await noAppService.openArtifactInDefaultApp(
                format: .agentXML,
                markdown: sampleMD,
                sourceDocumentURL: sourceMDURL,
                defaultAppResolver: { _ in nil },
                workspaceOpener: { _ in XCTFail("workspaceOpener must not be called when no default app exists") }
            )
            XCTFail("V17-A1: Expected noDefaultApplication error when defaultAppResolver returns nil")
        } catch let error as OutgoingArtifactActionError {
            XCTAssertEqual(error, .noDefaultApplication(fileExtension: "xml"))
            let message = try XCTUnwrap(error.errorDescription)
            XCTAssertTrue(message.contains(".xml"))
            XCTAssertFalse(message.contains("share.openDefaultApp"), "Error description must be localized")
        }
        let noAppLeftovers = (try? FileManager.default.contentsOfDirectory(at: noAppRoot, includingPropertiesForKeys: nil)) ?? []
        XCTAssertTrue(noAppLeftovers.isEmpty, "V17-A1: Staged file must be removed when no default app exists")

        // 3. Negative Assertion: Workspace open failure cleans up staged artifact immediately
        let failOpenRoot = workspace.appendingPathComponent("FailOpenStaging", isDirectory: true)
        let failOpenService = OutgoingShareService(stagingStore: OutgoingShareStagingStore(rootDirectory: failOpenRoot))
        do {
            _ = try await failOpenService.openArtifactInDefaultApp(
                format: .pdf,
                markdown: sampleMD,
                sourceDocumentURL: sourceMDURL,
                defaultAppResolver: { _ in URL(fileURLWithPath: "/System/Applications/Preview.app") },
                workspaceOpener: { _ in throw CocoaError(.fileNoSuchFile) }
            )
            XCTFail("V17-A1: Expected openFailed error when workspaceOpener throws")
        } catch let error as OutgoingArtifactActionError {
            if case .openFailed(let appName, _) = error {
                XCTAssertEqual(appName, "Preview")
            } else {
                XCTFail("Expected .openFailed, got \(error)")
            }
            XCTAssertFalse((error.errorDescription ?? "").contains("share.openDefaultApp"))
        }
        let failOpenLeftovers = (try? FileManager.default.contentsOfDirectory(at: failOpenRoot, includingPropertiesForKeys: nil)) ?? []
        XCTAssertTrue(failOpenLeftovers.isEmpty, "V17-A1: Staged file must be removed if NSWorkspace.open fails")

        // 4. Save to iCloud Drive configuration (available vs unavailable fallback)
        let saveStagingRoot = workspace.appendingPathComponent("SaveICloudStaging", isDirectory: true)
        let saveService = OutgoingShareService(stagingStore: OutgoingShareStagingStore(rootDirectory: saveStagingRoot))

        let missingICloudDir = workspace.appendingPathComponent("MissingICloud", isDirectory: true)
        let fallbackConfig = saveService.resolveICloudSaveConfiguration(
            format: .pdf,
            markdown: sampleMD,
            sourceDocumentURL: sourceMDURL,
            iCloudDriveURL: missingICloudDir
        )
        XCTAssertFalse(fallbackConfig.isUsingICloudDrive, "V17-A1: Missing iCloud Drive must trigger local fallback")
        XCTAssertEqual(fallbackConfig.initialDirectoryURL, sourceDir)
        XCTAssertEqual(fallbackConfig.suggestedFilename, "ArtifactCheck.pdf")
        XCTAssertFalse(fallbackConfig.message.contains("share.iCloud"))

        let fakeICloudDir = workspace.appendingPathComponent("FakeICloudDrive", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeICloudDir, withIntermediateDirectories: true)
        let iCloudConfig = saveService.resolveICloudSaveConfiguration(
            format: .agentXML,
            markdown: sampleMD,
            sourceDocumentURL: sourceMDURL,
            iCloudDriveURL: fakeICloudDir
        )
        XCTAssertTrue(iCloudConfig.isUsingICloudDrive)
        XCTAssertEqual(iCloudConfig.initialDirectoryURL, fakeICloudDir)
        XCTAssertEqual(iCloudConfig.suggestedFilename, "ArtifactCheck-context.xml")

        // 5. Real Save to Destination (PDF, XML, and DOCX when pandoc available) + staging cleanup AFTER copy
        let destPDF = fakeICloudDir.appendingPathComponent("ArtifactCheck.pdf")
        _ = try await saveService.saveArtifactToDestination(
            format: .pdf,
            markdown: sampleMD,
            sourceDocumentURL: sourceMDURL,
            destinationURL: destPDF
        )
        let savedPDFDoc = try XCTUnwrap(PDFDocument(url: destPDF))
        XCTAssertGreaterThan(savedPDFDoc.pageCount, 0)

        let destXML = fakeICloudDir.appendingPathComponent("ArtifactCheck-context.xml")
        _ = try await saveService.saveArtifactToDestination(
            format: .agentXML,
            markdown: sampleMD,
            sourceDocumentURL: sourceMDURL,
            destinationURL: destXML
        )
        let savedXMLDocs = try AgentContextBundleParser.parse(Data(contentsOf: destXML))
        XCTAssertEqual(savedXMLDocs.first?.content, sampleMD)

        // Atomic overwrite check: saving updated content to existing destination replaces atomically with zero temp leftovers
        let updatedMD = "# Updated Atomic Artifact\n\nReplaced via replaceItemAt."
        _ = try await saveService.saveArtifactToDestination(
            format: .agentXML,
            markdown: updatedMD,
            sourceDocumentURL: sourceMDURL,
            destinationURL: destXML
        )
        let overwrittenXMLDocs = try AgentContextBundleParser.parse(Data(contentsOf: destXML))
        XCTAssertEqual(overwrittenXMLDocs.first?.content, updatedMD)
        let leftoverTempFiles = (try FileManager.default.contentsOfDirectory(atPath: fakeICloudDir.path))
            .filter { $0.contains(".antimark-tmp-") }
        XCTAssertTrue(leftoverTempFiles.isEmpty, "Atomic replaceItemAt must leave zero temp files in destination folder")

        if PandocLocator.resolveExecutableURL() != nil {
            let destDOCX = fakeICloudDir.appendingPathComponent("ArtifactCheck.docx")
            _ = try await saveService.saveArtifactToDestination(
                format: .docx,
                markdown: sampleMD,
                sourceDocumentURL: sourceMDURL,
                destinationURL: destDOCX
            )
            let docxXML = try readZipEntry(at: destDOCX, entryPath: "word/document.xml")
            XCTAssertTrue(docxXML.contains("Artifact Handoff Check"))
        }

        // After copying to destination, all temporary staging folders in `saveStagingRoot` must be cleaned up
        let saveStagingLeftovers = (try? FileManager.default.contentsOfDirectory(at: saveStagingRoot, includingPropertiesForKeys: nil)) ?? []
        XCTAssertTrue(saveStagingLeftovers.isEmpty, "V17-A1: Staging must be cleaned up after copy to destination completes")

        if PandocLocator.resolveExecutableURL() == nil {
            throw XCTSkip("Pandoc not installed locally; skipped optional DOCX save-to-destination assertion.")
        }
    }

    func testShareExtensionBundleEntitlementsSigningAndLocalizationParityV17B1() throws {
        let appBundleURL = Bundle.main.bundleURL
        let appInfo = try XCTUnwrap(Bundle.main.infoDictionary)

        // 1. Host app registers `antimark` custom URL scheme & version 2.0.0 / Build 10
        let appShortVersion = try XCTUnwrap(appInfo["CFBundleShortVersionString"] as? String)
        let appBuildVersion = try XCTUnwrap(appInfo["CFBundleVersion"] as? String)
        XCTAssertEqual(appShortVersion, "2.0.0")
        XCTAssertEqual(appBuildVersion, "10")

        let urlTypes = try XCTUnwrap(appInfo["CFBundleURLTypes"] as? [[String: Any]])
        let registeredSchemes = urlTypes.flatMap { ($0["CFBundleURLSchemes"] as? [String]) ?? [] }
        XCTAssertTrue(registeredSchemes.contains("antimark"), "V17-B1: Host app must register antimark:// URL scheme")

        // 2. Embedded Share Extension bundle exists in Contents/PlugIns
        let appexURL = appBundleURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("PlugIns", isDirectory: true)
            .appendingPathComponent("AntiMarkShareExtension.appex", isDirectory: true)
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: appexURL.path),
            "V17-B1: AntiMarkShareExtension.appex must be embedded in Contents/PlugIns"
        )

        let appexInfoURL = appexURL.appendingPathComponent("Contents/Info.plist")
        let appexInfoData = try Data(contentsOf: appexInfoURL)
        let appexInfo = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: appexInfoData, format: nil) as? [String: Any]
        )
        XCTAssertEqual(
            appexInfo["CFBundleShortVersionString"] as? String,
            appShortVersion,
            "V17-B1: Share Extension version must match host app version"
        )
        XCTAssertEqual(
            appexInfo["CFBundleVersion"] as? String,
            appBuildVersion,
            "V17-B1: Share Extension build must match host app build"
        )

        let nsExtension = try XCTUnwrap(appexInfo["NSExtension"] as? [String: Any])
        XCTAssertEqual(nsExtension["NSExtensionPointIdentifier"] as? String, "com.apple.share-services")
        let extAttributes = try XCTUnwrap(nsExtension["NSExtensionAttributes"] as? [String: Any])
        let activationRule = try XCTUnwrap(extAttributes["NSExtensionActivationRule"] as? [String: Any])
        XCTAssertEqual(activationRule["NSExtensionActivationSupportsText"] as? Bool, true)
        XCTAssertGreaterThanOrEqual(activationRule["NSExtensionActivationSupportsFileWithMaxCount"] as? Int ?? 0, 1)
        XCTAssertGreaterThanOrEqual(activationRule["NSExtensionActivationSupportsWebURLWithMaxCount"] as? Int ?? 0, 1)

        // 3. Verify `.appex` code signature & entitlements: app-sandbox = true, NO App Groups without Developer Team
        let verifyProc = Process()
        verifyProc.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        verifyProc.arguments = ["--verify", "--strict", appexURL.path]
        let verifyErr = Pipe()
        verifyProc.standardError = verifyErr
        try verifyProc.run()
        verifyProc.waitUntilExit()
        XCTAssertEqual(
            verifyProc.terminationStatus,
            0,
            "V17-B1: Share Extension code signature invalid: \(String(data: verifyErr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "")"
        )

        let entProc = Process()
        entProc.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        entProc.arguments = ["-d", "--entitlements", ":-", appexURL.path]
        let entOut = Pipe()
        entProc.standardOutput = entOut
        entProc.standardError = Pipe()
        try entProc.run()
        let entData = entOut.fileHandleForReading.readDataToEndOfFile()
        entProc.waitUntilExit()
        XCTAssertEqual(entProc.terminationStatus, 0)
        let entitlements = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: entData, format: nil) as? [String: Any]
        )
        XCTAssertEqual(
            entitlements["com.apple.security.app-sandbox"] as? Bool,
            true,
            "V17-B1: macOS Share Extension MUST have com.apple.security.app-sandbox = true"
        )
        XCTAssertNil(
            entitlements["com.apple.security.application-groups"],
            "V17-B1: Share Extension must NOT declare App Groups without a paid Developer Team"
        )

        // 3b. Verify HOST APP (`AntiMark.app`) code signature & entitlements:
        //     `com.apple.security.automation.apple-events = true` is REQUIRED under Hardened Runtime for Apple Pages automation!
        let hostVerifyProc = Process()
        hostVerifyProc.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        hostVerifyProc.arguments = ["--verify", "--strict", appBundleURL.path]
        let hostVerifyErr = Pipe()
        hostVerifyProc.standardError = hostVerifyErr
        try hostVerifyProc.run()
        hostVerifyProc.waitUntilExit()
        XCTAssertEqual(
            hostVerifyProc.terminationStatus,
            0,
            "Host app code signature invalid: \(String(data: hostVerifyErr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "")"
        )

        let hostEntProc = Process()
        hostEntProc.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        hostEntProc.arguments = ["-d", "--entitlements", ":-", appBundleURL.path]
        let hostEntOut = Pipe()
        hostEntProc.standardOutput = hostEntOut
        hostEntProc.standardError = Pipe()
        try hostEntProc.run()
        let hostEntData = hostEntOut.fileHandleForReading.readDataToEndOfFile()
        hostEntProc.waitUntilExit()
        XCTAssertEqual(hostEntProc.terminationStatus, 0)
        let hostEntitlements = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: hostEntData, format: nil) as? [String: Any]
        )
        XCTAssertEqual(
            hostEntitlements["com.apple.security.app-sandbox"] as? Bool,
            false,
            "Host app AntiMark.app must remain unsandboxed for Pandoc & external Attachments access"
        )
        XCTAssertEqual(
            hostEntitlements["com.apple.security.automation.apple-events"] as? Bool,
            true,
            "Host app AntiMark.app MUST declare com.apple.security.automation.apple-events = true so Apple Pages osascript works under Hardened Runtime"
        )

        // 4. EN & DE localization parity for Share Extension (`InfoPlist.strings` + `Localizable.strings`)
        let repoRoot = repositoryRootURL()
        let extSources = repoRoot.appendingPathComponent("Sources/AntiMarkShareExtension", isDirectory: true)
        let extEnInfo = try loadStringsDictionary(at: extSources.appendingPathComponent("en.lproj/InfoPlist.strings"))
        let extDeInfo = try loadStringsDictionary(at: extSources.appendingPathComponent("de.lproj/InfoPlist.strings"))
        XCTAssertEqual(Set(extEnInfo.keys), Set(extDeInfo.keys))
        XCTAssertEqual(extEnInfo["CFBundleDisplayName"], "Share to AntiMark")
        XCTAssertEqual(extDeInfo["CFBundleDisplayName"], "An AntiMark senden")

        let extEnLoc = try loadStringsDictionary(at: extSources.appendingPathComponent("en.lproj/Localizable.strings"))
        let extDeLoc = try loadStringsDictionary(at: extSources.appendingPathComponent("de.lproj/Localizable.strings"))
        XCTAssertEqual(Set(extEnLoc.keys), Set(extDeLoc.keys))
        XCTAssertFalse(extEnLoc.isEmpty)
        let formatRegex = try NSRegularExpression(pattern: "%(?:\\d+\\$)?[@df]")
        for key in extEnLoc.keys {
            let enSpecs = extractFormatSpecifiers(in: extEnLoc[key] ?? "", regex: formatRegex)
            let deSpecs = extractFormatSpecifiers(in: extDeLoc[key] ?? "", regex: formatRegex)
            XCTAssertEqual(enSpecs, deSpecs, "V17-B1: Format specifier mismatch in Share Extension key '\(key)'")
        }
    }

    @MainActor
    func testEditorIMEMarkedTextGuardAndAsyncAttachmentInspection() async throws {
        // 1. Keystrokes (`updateTextMetadata`) must NOT run synchronous filesystem bundle inspection
        let goldenDir = try goldenMasterRoot().appendingPathComponent("Attachments Note", isDirectory: true)
        let goldenMD = goldenDir.appendingPathComponent("Attachments Note.md")
        let controller = EditorSessionController()

        controller.updateTextMetadata(text: "# Typing one")
        controller.updateTextMetadata(text: "# Typing two")
        controller.updateTextMetadata(text: "# Typing three")
        XCTAssertEqual(controller.bundleInspectionCount, 0, "Typing metadata updates must not trigger disk inspectBundle() calls")

        // Explicit URL refresh runs asynchronously off the main thread and populates attachmentCount
        controller.refreshAttachmentCount(for: goldenMD)
        XCTAssertEqual(controller.bundleInspectionCount, 1)
        let deadline = Date().addingTimeInterval(3)
        while controller.attachmentCount == 0 && Date() < deadline {
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertGreaterThan(controller.attachmentCount, 0, "Async refreshAttachmentCount must populate sibling attachment count")

        // Subsequent updateMetadata with unchanged fileURL must NOT re-inspect disk
        controller.updateMetadata(text: "# Typing four", fileURL: goldenMD)
        XCTAssertEqual(controller.bundleInspectionCount, 1, "Unchanged fileURL must not re-run inspectBundle() on keystroke")

        // 2. IME / Dead-key guard: `applySyntaxHighlighting` must leave active marked text untouched
        let textView = AntiMarkTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        textView.string = "# Title"
        textView.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: 7, length: 0))
        XCTAssertTrue(textView.hasMarkedText(), "Precondition: NSTextView must hold active IME marked text")

        var boundText = textView.string
        let view = MarkdownEditorView(
            text: Binding(get: { boundText }, set: { boundText = $0 }),
            fileURL: nil,
            controller: controller,
            onScrollPositionChange: { _ in }
        )
        let coordinator = view.makeCoordinator()
        coordinator.applySyntaxHighlighting(to: textView)
        XCTAssertTrue(textView.hasMarkedText(), "Syntax highlighting must never clear active IME / dead-key marked text")
    }

    private func repositoryRootURL() -> URL {
        // Sources/AntiMarkTests/AntiMarkTests.swift -> repo root
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func loadStringsDictionary(at url: URL) throws -> [String: String] {
        let data = try Data(contentsOf: url)
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
        return try XCTUnwrap(plist as? [String: String])
    }

    private func extractFormatSpecifiers(in text: String, regex: NSRegularExpression) -> [String] {
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            .map { ns.substring(with: $0.range) }
    }

    @MainActor
    private func findButton(titled title: String, in rootView: NSView) -> NSButton? {
        if let btn = rootView as? NSButton, btn.title == title {
            return btn
        }
        for sub in rootView.subviews {
            if let match = findButton(titled: title, in: sub) {
                return match
            }
        }
        return nil
    }

    @MainActor
    private func collectLabelStrings(in rootView: NSView) -> [String] {
        var result: [String] = []
        if let tf = rootView as? NSTextField {
            result.append(tf.stringValue)
        }
        for sub in rootView.subviews {
            result.append(contentsOf: collectLabelStrings(in: sub))
        }
        return result
    }

    private func listOpenPagesDocumentNames(bundleIdentifier: String) -> [String] {
        let script = """
        if application id "\(bundleIdentifier)" is running then
            tell application id "\(bundleIdentifier)"
                set AppleScript's text item delimiters to linefeed
                try
                    return (name of every document) as text
                on error
                    return ""
                end try
            end tell
        else
            return ""
        end if
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        let outPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = Pipe()
        do {
            try process.run()
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return [] }
            return (String(data: data, encoding: .utf8) ?? "")
                .components(separatedBy: .newlines)
                .filter { !$0.isEmpty }
                .sorted()
        } catch {
            return []
        }
    }

    private func readZipEntry(at zipURL: URL, entryPath: String) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-p", zipURL.path, entryPath]
        let outPipe = Pipe()
        process.standardOutput = outPipe
        try process.run()
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    private func listZipEntries(at zipURL: URL) throws -> [String] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-Z1", zipURL.path]
        let outPipe = Pipe()
        process.standardOutput = outPipe
        try process.run()
        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (String(data: data, encoding: .utf8) ?? "")
            .components(separatedBy: .newlines)
            .filter { !$0.isEmpty }
    }
}

private final class SVGXMLValidator: NSObject, XMLParserDelegate {
    var rootElement: String?
    var rootViewBox: String?

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        if rootElement == nil {
            rootElement = elementName
            rootViewBox = attributeDict["viewBox"]
        }
    }
}
