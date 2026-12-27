import CoreMarkdown
import DocumentIO
import os
import PDFKit
import SwiftUI
import UIKit
import XCTest
@testable import AntiMarkiOS

@MainActor
final class AntiMarkiOSTests: XCTestCase {
    private var tempRoot: URL!

    override func setUp() async throws {
        try await super.setUp()
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("AntiMarkiOSTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        if let tempRoot {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        try await super.tearDown()
    }

    // MARK: - Lossless Document Round-Trip

    func testMarkdownDocumentLosslessUTF8RoundTrip() throws {
        let original = """
        ---
        title: "iPadOS Agentic Spec"
        tags: [antimark, ios]
        ---
        # Notiz mit Umlauten & Apple Notes  
        - [ ] Offene Aufgabe #Projekt
        <instructions>
        Keep trailing spaces intact.
        </instructions>
        """

        let doc = MarkdownDocument(text: original)
        let data = Data(doc.text.utf8)
        let decoded = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertEqual(decoded, original, "UTF-8 payload must stay byte-identical including YAML frontmatter and trailing double-spaces.")

        // Verify PendingDocumentTextQueue FIFO handoff readiness for M3 Share Extension
        PendingDocumentTextQueue.shared.clear()
        PendingDocumentTextQueue.shared.enqueue(original)
        let created = MarkdownDocument.makeForNewWindow()
        XCTAssertEqual(created.text, original)
        XCTAssertEqual(MarkdownDocument.makeForNewWindow().text, "")
    }

    // MARK: - Lossless UITextView Syntax Highlighting & Controller

    func testSyntaxHighlightingPreservesExactSourceTextAndSelection() throws {
        let source = """
        ---
        role: reviewer
        ---
        # Title
        - [ ] Check **bold** and `code` #Tag
        <context>
        Paragraph
        </context>
        """

        let textView = UITextView(usingTextLayoutManager: false)
        textView.text = source
        let targetSelection = NSRange(location: 12, length: 5)
        textView.selectedRange = targetSelection

        iOSSyntaxHighlightApplier.apply(to: textView, enabled: true)
        XCTAssertEqual(textView.text, source, "Syntax highlighting must never alter a single character.")
        XCTAssertEqual(textView.selectedRange, targetSelection)

        // Verify highlighting actually applied custom attributes on heading/YAML tokens
        let yamlKeyRange = (source as NSString).range(of: "role")
        let yamlColor = textView.textStorage.attribute(.foregroundColor, at: yamlKeyRange.location, effectiveRange: nil) as? UIColor
        XCTAssertEqual(yamlColor, UIColor.systemBlue)

        // Verify #Tag uses high-contrast amber in Light Mode instead of low-contrast systemYellow
        let tagRange = (source as NSString).range(of: "#Tag")
        let tagColor = try XCTUnwrap(
            textView.textStorage.attribute(.foregroundColor, at: tagRange.location, effectiveRange: nil) as? UIColor
        )
        let lightTraits = UITraitCollection(userInterfaceStyle: .light)
        let resolvedLightTag = tagColor.resolvedColor(with: lightTraits)
        let resolvedSystemYellow = UIColor.systemYellow.resolvedColor(with: lightTraits)
        XCTAssertNotEqual(resolvedLightTag, resolvedSystemYellow, "#Tag must not use low-contrast systemYellow on light backgrounds.")
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        XCTAssertTrue(resolvedLightTag.getRed(&red, green: &green, blue: &blue, alpha: &alpha))
        let relativeLuminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue
        XCTAssertLessThan(relativeLuminance, 0.55, "Light-mode #Tag amber must be dark enough for crisp readability on white.")

        // Turning highlighting off resets to uniform base label color without mutating text
        iOSSyntaxHighlightApplier.apply(to: textView, enabled: false)
        XCTAssertEqual(textView.text, source)
        let resetColor = textView.textStorage.attribute(.foregroundColor, at: yamlKeyRange.location, effectiveRange: nil) as? UIColor
        XCTAssertEqual(resetColor, UIColor.label)
    }

    func testObservableSelectionStateUpdatesShareableMarkdownText() {
        let controller = iOSEditorSessionController()
        let documentText = "# Title\n\nSelected slice and trailing text."
        XCTAssertEqual(controller.shareableMarkdownText(for: documentText), documentText)

        let observationFired = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = controller.shareableMarkdownText(for: documentText)
        } onChange: {
            observationFired.withLock { $0 = true }
        }

        let sliceRange = (documentText as NSString).range(of: "Selected slice")
        controller.updateSelection(sliceRange)
        XCTAssertTrue(observationFired.withLock { $0 }, "Updating active selection must notify SwiftUI observers (e.g. ShareLink).")
        XCTAssertEqual(controller.shareableMarkdownText(for: documentText), "Selected slice")

        // Clearing selection restores full document sharing and fires observation again
        let clearFired = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = controller.shareableMarkdownText(for: documentText)
        } onChange: {
            clearFired.withLock { $0 = true }
        }
        controller.updateSelection(NSRange(location: 0, length: 0))
        XCTAssertTrue(clearFired.withLock { $0 })
        XCTAssertEqual(controller.shareableMarkdownText(for: documentText), documentText)
    }

    func testUndoStackSurvivesVisibilityToggle() {
        let controller = iOSEditorSessionController()
        let hostView = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first?.rootViewController?.view
        let textView = UITextView(usingTextLayoutManager: false)
        hostView?.addSubview(textView)
        defer { textView.removeFromSuperview() }

        var text = "Hello world"
        textView.text = text
        controller.textView = textView
        controller.onExternalTextSync = { updated in text = updated }

        textView.selectedRange = (text as NSString).range(of: "world")
        controller.applyFormatting(.bold, documentText: &text)
        XCTAssertEqual(text, "Hello **world**")
        XCTAssertTrue(controller.canUndo)

        // Simulate switching to Preview Only (hiding UITextView without tearing it down) and back
        textView.isHidden = true
        XCTAssertTrue(textView.undoManager?.canUndo ?? false)
        textView.isHidden = false
        controller.refreshUndoState()
        XCTAssertTrue(controller.canUndo, "Undo stack must remain intact across Editor <-> Preview visibility toggles.")

        controller.undo()
        XCTAssertEqual(text, "Hello world", "Undo after returning from Preview must revert the prior edit.")
        XCTAssertTrue(controller.canRedo)

        controller.redo()
        XCTAssertEqual(text, "Hello **world**")
    }

    func testControllerMetadataFormattingAndCheckboxToggle() {
        let controller = iOSEditorSessionController()
        let textView = UITextView(usingTextLayoutManager: false)
        var text = "- [ ] First task\n- [ ] Second task"
        textView.text = text
        controller.textView = textView

        controller.updateMetadata(for: text)
        XCTAssertEqual(controller.lineCount, 2)
        XCTAssertGreaterThan(controller.wordCount, 0)
        XCTAssertTrue(controller.frontmatterDiagnostics.isEmpty)

        controller.toggleCheckbox(at: 1, documentText: &text)
        XCTAssertEqual(text, "- [ ] First task\n- [x] Second task")

        // Bold formatting on selected word
        textView.selectedRange = (text as NSString).range(of: "First")
        controller.applyFormatting(.bold, documentText: &text)
        XCTAssertTrue(text.contains("**First**"))

        // Invalid YAML frontmatter triggers non-destructive diagnostic
        let badYAML = "---\n\tbad_indent: true\n---\n# Body"
        controller.updateMetadata(for: badYAML)
        XCTAssertFalse(controller.frontmatterDiagnostics.isEmpty)
    }

    func testAdaptiveToolbarLayoutPreventsCompactOverflowAndMovesUndoToAccessoryBar() {
        let compactLayout = iOSEditorToolbarLayout(isCompact: true)
        XCTAssertTrue(compactLayout.showsCompactModeBar)
        XCTAssertFalse(compactLayout.showsTopBarModePicker)
        XCTAssertFalse(compactLayout.usesPrincipalSlot, "Must never occupy .principal inside iOS/iPadOS 26 DocumentGroup.")
        XCTAssertFalse(compactLayout.showsTopBarUndoRedo, "iPhone compact nav bar must not crowd top bar with Undo/Redo buttons.")
        XCTAssertTrue(compactLayout.showsKeyboardAccessoryToolbar)
        XCTAssertEqual(compactLayout.availablePaneModes, [.editorOnly, .previewOnly])
        XCTAssertEqual(compactLayout.effectivePaneMode(for: .split), .editorOnly)

        let regularLayout = iOSEditorToolbarLayout(isCompact: false)
        XCTAssertFalse(regularLayout.showsCompactModeBar)
        XCTAssertTrue(regularLayout.showsTopBarModePicker)
        XCTAssertFalse(regularLayout.usesPrincipalSlot, "iPadOS DocumentGroup must also keep .principal free for the system title/rename menu.")
        XCTAssertTrue(regularLayout.showsTopBarUndoRedo)
        XCTAssertFalse(regularLayout.showsKeyboardAccessoryToolbar)
        XCTAssertEqual(regularLayout.availablePaneModes, [.editorOnly, .split, .previewOnly])
        XCTAssertEqual(regularLayout.effectivePaneMode(for: .split), .split)
    }

    func testKeyboardAccessoryToolbarTogglesWithCompactModeAndUndoState() {
        var didUndo = false
        var didRedo = false
        var lastCommand: MarkdownFormattingCommand?
        var didDismiss = false

        let accessory = iOSKeyboardAccessoryToolbar(
            onUndo: { didUndo = true },
            onRedo: { didRedo = true },
            onFormat: { lastCommand = $0 },
            onDismiss: { didDismiss = true }
        )
        XCTAssertFalse(accessory.undoButton.isEnabled)
        XCTAssertFalse(accessory.redoButton.isEnabled)

        accessory.updateUndoState(canUndo: true, canRedo: true)
        XCTAssertTrue(accessory.undoButton.isEnabled)
        XCTAssertTrue(accessory.redoButton.isEnabled)
        XCTAssertEqual(accessory.allActionButtons.count, 8)
        XCTAssertFalse(didUndo || didRedo || didDismiss || lastCommand != nil)

        // Verify compact 375 pt iPhone layout keeps Done pinned on-screen with zero overflow
        accessory.frame = CGRect(x: 0, y: 0, width: 375, height: 44)
        accessory.layoutIfNeeded()
        XCTAssertGreaterThanOrEqual(accessory.doneButton.frame.width, 40)
        XCTAssertLessThanOrEqual(accessory.doneButton.frame.maxX, 375)
        XCTAssertGreaterThanOrEqual(accessory.doneButton.frame.minX, 0)

        accessory.checklistButton.sendActions(for: .touchUpInside)
        XCTAssertEqual(lastCommand, .checklist)
        accessory.doneButton.sendActions(for: .touchUpInside)
        XCTAssertTrue(didDismiss)

        // Verify coordinator attaches inputAccessoryView only when compact keyboard bar is enabled
        var text = "Hello"
        let binding = Binding(get: { text }, set: { text = $0 })
        let controller = iOSEditorSessionController()
        let view = iOSMarkdownEditorView(
            text: binding,
            isSyntaxHighlightingEnabled: true,
            showsKeyboardAccessoryToolbar: true,
            controller: controller
        )
        let coordinator = view.makeCoordinator()
        let textView = UITextView(usingTextLayoutManager: false)

        coordinator.configureKeyboardAccessory(for: textView, enabled: true)
        XCTAssertTrue(textView.inputAccessoryView is iOSKeyboardAccessoryToolbar)

        coordinator.configureKeyboardAccessory(for: textView, enabled: false)
        XCTAssertNil(textView.inputAccessoryView)
    }

    // MARK: - Outgoing Share Service (Real Artifacts + Negative Assertions)

    func testOutgoingShareMarkdownTextAndFile() async throws {
        let stagingStore = OutgoingShareStagingStore(rootDirectory: tempRoot.appendingPathComponent("staging"))
        let service = iOSOutgoingShareService(stagingStore: stagingStore)
        let markdown = "# Meeting Notes\n\nBody text with selection."

        let selectionPkg = try await service.prepareSharePackage(
            format: .markdownText,
            markdown: markdown,
            selectionMarkdown: "Body text"
        )
        XCTAssertEqual(selectionPkg.items.first as? String, "Body text")
        XCTAssertNil(selectionPkg.stagedSession)

        let filePkg = try await service.prepareSharePackage(
            format: .markdownFile,
            markdown: markdown
        )
        let fileURL = try XCTUnwrap(filePkg.items.first as? URL)
        let session = try XCTUnwrap(filePkg.stagedSession)
        XCTAssertEqual(fileURL.pathExtension, "md")
        XCTAssertEqual(try String(contentsOf: fileURL, encoding: .utf8), markdown)

        // Completed share keeps staged file alive for async receivers
        service.handleActivityCompletion(completed: true, stagedSession: session)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))

        // Cancelled share removes staged file immediately
        service.handleActivityCompletion(completed: false, stagedSession: session)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }

    func testOutgoingShareRichTextOmitsFrontmatterAndInternalScheme() async throws {
        let stagingStore = OutgoingShareStagingStore(rootDirectory: tempRoot.appendingPathComponent("staging-rt"))
        let service = iOSOutgoingShareService(stagingStore: stagingStore)
        let markdown = """
        ---
        secret_meta_key: hidden_value_42
        ---
        # Rich Heading

        Paragraph with **bold** text and [External](https://example.com).
        """

        let pkg = try await service.prepareSharePackage(format: .richText, markdown: markdown)
        let attributed = try XCTUnwrap(pkg.items.first as? NSAttributedString)
        let plain = attributed.string

        XCTAssertTrue(plain.contains("Rich Heading"))
        XCTAssertTrue(plain.contains("Paragraph with bold text"))
        // Negative assertions
        XCTAssertFalse(plain.contains("secret_meta_key"), "YAML frontmatter keys must not leak into Rich Text share output.")
        XCTAssertFalse(plain.contains("hidden_value_42"), "YAML frontmatter values must not leak into Rich Text share output.")
        XCTAssertFalse(plain.contains("antimark-asset://"), "Internal asset scheme must never leak into Rich Text share output.")
    }

    func testOutgoingShareFormatsUseDistinctValidSFSymbols() throws {
        let formats = iOSOutgoingShareFormat.allCases
        let symbolNames = formats.map(\.systemImage)
        XCTAssertEqual(Set(symbolNames).count, formats.count, "Every share format must use a distinct SF Symbol name.")

        for format in formats {
            let image = UIImage(systemName: format.systemImage)
            XCTAssertNotNil(image, "SF Symbol '\(format.systemImage)' for \(format.rawValue) must exist on iOS 26.")
        }

        let richTextPNG = try XCTUnwrap(UIImage(systemName: iOSOutgoingShareFormat.richText.systemImage)?.pngData())
        let pdfPNG = try XCTUnwrap(UIImage(systemName: iOSOutgoingShareFormat.pdf.systemImage)?.pngData())
        XCTAssertNotEqual(richTextPNG, pdfPNG, "Rich Text / HTML and PDF share items must render visually distinct icons.")
    }

    func testOutgoingShareNativePDFProducesValidPDFWithoutInternalOrSandboxFileLinks() async throws {
        let stagingStore = OutgoingShareStagingStore(rootDirectory: tempRoot.appendingPathComponent("staging-pdf"))
        let service = iOSOutgoingShareService(stagingStore: stagingStore)
        let sourceURL = tempRoot.appendingPathComponent("ExportTest.md")
        let markdown = """
        # iPadOS PDF Export Prüfung

        Ein Absatz mit **Fettdruck**, `Code`, [Apple](https://www.apple.com), [Spec](docs/spec.md), [Report](Attachments/Report.pdf) und [SandboxLink](file:///var/mobile/Containers/Data/Application/SECRET/doc.txt).

        - [x] Erledigt
        - [ ] Offen
        """
        try markdown.write(to: sourceURL, atomically: true, encoding: .utf8)

        let pkg = try await service.prepareSharePackage(
            format: .pdf,
            markdown: markdown,
            sourceDocumentURL: sourceURL
        )
        let pdfURL = try XCTUnwrap(pkg.items.first as? URL)
        let pdfDoc = try XCTUnwrap(PDFDocument(url: pdfURL), "WKWebView.pdf(configuration:) must generate a valid PDF document.")
        XCTAssertGreaterThanOrEqual(pdfDoc.pageCount, 1)

        let extractedText = pdfDoc.string ?? ""
        XCTAssertTrue(extractedText.contains("iPadOS PDF Export Prüfung"), "PDF must contain rendered heading text.")
        XCTAssertTrue(extractedText.contains("Spec"), "Relative link display text must remain readable in exported PDF.")
        XCTAssertTrue(extractedText.contains("Report"), "Attachment link display text must remain readable in exported PDF.")
        XCTAssertFalse(extractedText.contains("antimark-asset://"))
        XCTAssertFalse(extractedText.contains("file:///"))

        // Inspect all PDF link annotations: external HTTPS link preserved, zero internal/sandbox file:// links
        var foundAppleExternalLink = false
        for pageIndex in 0..<pdfDoc.pageCount {
            if let page = pdfDoc.page(at: pageIndex) {
                for annotation in page.annotations {
                    if let urlString = annotation.url?.absoluteString {
                        if urlString.hasPrefix("https://www.apple.com") {
                            foundAppleExternalLink = true
                        }
                        XCTAssertFalse(
                            urlString.hasPrefix("antimark-asset://"),
                            "PDF link annotations must never leak internal antimark-asset:// scheme."
                        )
                        XCTAssertFalse(
                            urlString.lowercased().hasPrefix("file:"),
                            "PDF link annotations on iOS must never emit absolute sandbox file:/// URLs (got \(urlString))."
                        )
                        XCTAssertFalse(
                            urlString.contains(tempRoot.path),
                            "PDF link annotations must never leak local container path (got \(urlString))."
                        )
                    }
                }
            }
        }
        XCTAssertTrue(foundAppleExternalLink, "External HTTPS links must remain clickable in exported PDFs.")
    }

    func testOutgoingShareAgentXMLProducesValidXMLWithoutHomePathLeak() async throws {
        let stagingStore = OutgoingShareStagingStore(rootDirectory: tempRoot.appendingPathComponent("staging-xml"))
        let service = iOSOutgoingShareService(stagingStore: stagingStore)
        let fakeSourceURL = URL(fileURLWithPath: "/Users/exampleuser/PrivateNotes/Prompt.mdc")
        let markdown = "# Prompt\n\nAnalyze `<tag>` & `]]>` safely."

        let pkg = try await service.prepareSharePackage(
            format: .agentXML,
            markdown: markdown,
            sourceDocumentURL: fakeSourceURL
        )
        let xmlURL = try XCTUnwrap(pkg.items.first as? URL)
        let xmlData = try Data(contentsOf: xmlURL)
        let xmlString = try XCTUnwrap(String(data: xmlData, encoding: .utf8))

        // Negative assertion: no absolute /Users/... path leakage
        XCTAssertFalse(xmlString.contains("/Users/"), "XML bundle must never leak absolute home paths.")

        let parsed = try AgentContextBundleParser.parse(xmlData)
        XCTAssertEqual(parsed.count, 1)
        XCTAssertEqual(parsed[0].path, "Prompt.mdc")
        XCTAssertEqual(parsed[0].content, markdown)
    }

    // MARK: - Localization Parity (EN & DE)

    func testLocalizationBundlesHaveKeyParity() throws {
        let appBundle = Bundle(for: iOSLocalAssetSchemeHandler.self)
        let enURL = try XCTUnwrap(appBundle.url(forResource: "Localizable", withExtension: "strings", subdirectory: "en.lproj"))
        let deURL = try XCTUnwrap(appBundle.url(forResource: "Localizable", withExtension: "strings", subdirectory: "de.lproj"))

        let enDict = try XCTUnwrap(NSDictionary(contentsOf: enURL) as? [String: String])
        let deDict = try XCTUnwrap(NSDictionary(contentsOf: deURL) as? [String: String])

        XCTAssertFalse(enDict.isEmpty)
        XCTAssertEqual(Set(enDict.keys), Set(deDict.keys), "en.lproj and de.lproj must define the exact same localization keys.")
        for (key, enValue) in enDict {
            XCTAssertFalse(enValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty EN value for key \(key)")
            let deValue = try XCTUnwrap(deDict[key])
            XCTAssertFalse(deValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Empty DE value for key \(key)")
        }
    }
}
