import CoreMarkdown
import DocumentIO
import os
import PDFKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers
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
        let textView = AntiMarkiOSTextView.makeTextKit1()
        hostView?.addSubview(textView)
        defer { textView.removeFromSuperview() }

        var text = "# Heading\n\n- [ ] Task world"
        textView.text = text
        controller.textView = textView
        controller.onExternalTextSync = { updated in text = updated }

        // Programmatic edit while NOT first responder (e.g. from Agent menu after keyboard dismiss)
        controller.insertYAMLFrontmatter(documentText: &text, fileURL: nil)
        XCTAssertTrue(text.hasPrefix("---\n"))
        XCTAssertTrue(controller.canUndo, "Undo must be enabled after programmatic edit even when not first responder.")

        // Simulate switching to Preview Only (hiding UITextView) and toggling a checkbox while hidden
        textView.isHidden = true
        controller.toggleCheckbox(at: 0, documentText: &text)
        XCTAssertTrue(text.contains("- [x] Task world"))
        XCTAssertTrue(textView.undoManager?.canUndo ?? false)

        // Switch back to Editor and verify full multi-step Undo + Redo survival
        textView.isHidden = false
        controller.refreshUndoState()
        XCTAssertTrue(controller.canUndo, "Undo stack must remain intact across Editor <-> Preview visibility toggles and hidden checkbox edits.")

        let textAfterCheckbox = text
        controller.undo()
        XCTAssertTrue(text.contains("- [ ] Task world"), "First Undo after returning from Preview must revert checkbox toggle.")
        XCTAssertTrue(controller.canRedo)

        controller.redo()
        XCTAssertEqual(text, textAfterCheckbox, "Redo must cleanly restore the reverted checkbox toggle.")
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

    // MARK: - Document Browser & UTType Registration (Real-Device iCloud Drive Recents Regression)

    func testDocumentBrowserInfoPlistAndMarkdownUTTypeRegistration() throws {
        let appBundle = Bundle(for: iOSLocalAssetSchemeHandler.self)
        let info = try XCTUnwrap(appBundle.infoDictionary)

        XCTAssertEqual(info["UISupportsDocumentBrowser"] as? Bool, true)
        XCTAssertEqual(info["LSSupportsOpeningDocumentsInPlace"] as? Bool, true)

        let docTypes = try XCTUnwrap(info["CFBundleDocumentTypes"] as? [[String: Any]])
        XCTAssertGreaterThanOrEqual(docTypes.count, 2, "Markdown and Plain Text must be declared as separate CFBundleDocumentTypes entries.")

        let markdownEntry = try XCTUnwrap(
            docTypes.first { (($0["LSItemContentTypes"] as? [String]) ?? []) == ["net.daringfireball.markdown"] },
            "Expected dedicated CFBundleDocumentTypes entry for net.daringfireball.markdown"
        )
        XCTAssertEqual(markdownEntry["CFBundleTypeRole"] as? String, "Editor")
        XCTAssertEqual(markdownEntry["LSHandlerRank"] as? String, "Default")

        let plainTextEntry = try XCTUnwrap(
            docTypes.first { (($0["LSItemContentTypes"] as? [String]) ?? []) == ["public.plain-text"] },
            "Expected dedicated CFBundleDocumentTypes entry for public.plain-text"
        )
        XCTAssertEqual(plainTextEntry["CFBundleTypeRole"] as? String, "Editor")
        XCTAssertEqual(plainTextEntry["LSHandlerRank"] as? String, "Alternate")

        let importedTypes = try XCTUnwrap(info["UTImportedTypeDeclarations"] as? [[String: Any]])
        let markdownUTI = try XCTUnwrap(
            importedTypes.first { ($0["UTTypeIdentifier"] as? String) == "net.daringfireball.markdown" }
        )
        let conformsTo = Set((markdownUTI["UTTypeConformsTo"] as? [String]) ?? [])
        XCTAssertTrue(conformsTo.contains("public.plain-text"))
        XCTAssertTrue(conformsTo.contains("public.utf8-plain-text"))

        let tagSpec = try XCTUnwrap(markdownUTI["UTTypeTagSpecification"] as? [String: Any])
        let extensions = Set((tagSpec["public.filename-extension"] as? [String]) ?? [])
        for expectedExt in ["md", "markdown", "mdown", "mkd", "mdc", "prompt"] {
            XCTAssertTrue(extensions.contains(expectedExt), "Missing filename extension '\(expectedExt)' in UTImportedTypeDeclarations")
        }
        let mimeTypes = Set((tagSpec["public.mime-type"] as? [String]) ?? [])
        XCTAssertTrue(mimeTypes.contains("text/markdown"), "UTImportedTypeDeclarations must include text/markdown MIME type for iCloud Drive / FileProvider matching")

        // Verify FileDocument readable/writable content types include Markdown, Plain Text, and resolved extensions
        let readable = MarkdownDocument.readableContentTypes
        XCTAssertTrue(readable.contains(.markdownDocument))
        XCTAssertTrue(readable.contains(.plainText))
        XCTAssertTrue(readable.contains(.utf8PlainText))
        for ext in ["md", "markdown", "mdc", "prompt"] {
            if let resolved = UTType(filenameExtension: ext) {
                XCTAssertTrue(readable.contains(resolved), "readableContentTypes must include system-resolved UTType for .\(ext) (\(resolved.identifier))")
            }
        }
        XCTAssertEqual(MarkdownDocument.writableContentTypes.first, .markdownDocument)
    }

    // MARK: - V20-M3-1: Filename Extension Display & Save As Helper

    func testSaveAsHelperFilenameExtensionAndExportContentTypes() {
        let mdURL = URL(fileURLWithPath: "/tmp/Docs/Architecture.md")
        let mdcURL = URL(fileURLWithPath: "/tmp/Docs/Rules.mdc")
        let promptURL = URL(fileURLWithPath: "/tmp/Docs/System.prompt")
        let txtURL = URL(fileURLWithPath: "/tmp/Docs/Readme.txt")

        XCTAssertEqual(iOSSaveAsHelper.displayFilename(for: mdURL), "Architecture.md")
        XCTAssertEqual(iOSSaveAsHelper.displayFilename(for: mdcURL), "Rules.mdc")
        XCTAssertEqual(iOSSaveAsHelper.displayFilename(for: promptURL), "System.prompt")
        XCTAssertEqual(iOSSaveAsHelper.displayFilename(for: txtURL), "Readme.txt")
        XCTAssertNil(iOSSaveAsHelper.displayFilename(for: nil))

        XCTAssertEqual(iOSSaveAsHelper.suggestedExportFilename(markdown: "# Ignored", sourceURL: mdcURL), "Rules.mdc")
        XCTAssertEqual(iOSSaveAsHelper.suggestedExportFilename(markdown: "# My Sprint Plan\n\nBody", sourceURL: nil), "My Sprint Plan.md")
        XCTAssertFalse(
            iOSSaveAsHelper.suggestedExportFilename(markdown: "# Plan", sourceURL: URL(fileURLWithPath: "/Users/secret/Plan.md")).contains("/Users/"),
            "Suggested Save As filename must never contain absolute paths."
        )

        XCTAssertEqual(iOSSaveAsHelper.exportContentType(for: mdURL), .markdownDocument)
        XCTAssertEqual(iOSSaveAsHelper.exportContentType(for: mdcURL), .markdownDocument)
        XCTAssertEqual(iOSSaveAsHelper.exportContentType(for: promptURL), .markdownDocument)
        XCTAssertEqual(iOSSaveAsHelper.exportContentType(for: txtURL), .plainText)
        XCTAssertEqual(iOSSaveAsHelper.exportContentType(for: nil), .markdownDocument)
    }

    // MARK: - V20-M3-2: Bidirectional Scroll-Sync Geometry & Loop Suppression

    func testBidirectionalScrollSyncGeometryAndSuppressionGuard() {
        let lines = (1...80).map { "Line \($0) with enough words to produce deterministic vertical layout height." }
        let documentText = lines.joined(separator: "\n")

        let textView = AntiMarkiOSTextView.makeTextKit1()
        textView.frame = CGRect(x: 0, y: 0, width: 360, height: 320)
        textView.font = .preferredFont(forTextStyle: .body)
        textView.text = documentText
        textView.layoutManager.ensureLayout(for: textView.textContainer)
        textView.layoutIfNeeded()

        let topPos = iOSMarkdownEditorView.Coordinator.computeScrollPosition(for: textView)
        XCTAssertEqual(topPos.exactLine, 1.0, accuracy: 0.5)
        XCTAssertEqual(topPos.totalLines, 80)
        XCTAssertFalse(topPos.isAtBottom)

        // Scroll to line 40 and verify monotonic progress + accurate offset round-trip
        let targetY40 = iOSMarkdownEditorView.Coordinator.computeTargetOffsetY(forLine: 40.0, in: textView)
        XCTAssertGreaterThan(targetY40, 100)
        textView.contentOffset = CGPoint(x: 0, y: targetY40)
        let midPos = iOSMarkdownEditorView.Coordinator.computeScrollPosition(for: textView)
        XCTAssertGreaterThan(midPos.exactLine, 25.0)
        XCTAssertLessThan(midPos.exactLine, 55.0)

        // Scroll to bottom
        let maxOffset = max(0, textView.contentSize.height - textView.bounds.height)
        textView.contentOffset = CGPoint(x: 0, y: maxOffset)
        let bottomPos = iOSMarkdownEditorView.Coordinator.computeScrollPosition(for: textView)
        XCTAssertTrue(bottomPos.isAtBottom)
        XCTAssertGreaterThan(bottomPos.exactLine, midPos.exactLine)

        // Controller suppression guard prevents programmatic feedback loops
        let controller = iOSEditorSessionController()
        controller.isSuppressingScrollSync = true
        controller.requestEditorScroll(toPreviewLine: 25.0)
        XCTAssertNil(controller.previewRequestedScrollLine, "Scroll-sync requests must be ignored while suppression is active.")

        controller.isSuppressingScrollSync = false
        controller.requestEditorScroll(toPreviewLine: 25.0)
        XCTAssertEqual(controller.previewRequestedScrollLine, 25.0)
    }

    // MARK: - V20-M3-3: Lossless Document Folding + Full Export Preservation

    func testLosslessDocumentFoldingPreservesTextAndExportsFullContent() async throws {
        let source = """
        # Section Alpha

        Alpha hidden secret line 101.
        Alpha hidden secret line 102.

        <instructions>
        Keep XML prompt body intact even when folded.
        </instructions>

        ## Section Beta

        Beta hidden detail 202.
        """

        let controller = iOSEditorSessionController()
        let textView = AntiMarkiOSTextView.makeTextKit1()
        let foldDelegate = iOSFoldLayoutManagerDelegate()
        textView.layoutManager.delegate = foldDelegate
        textView.text = source
        controller.textView = textView
        var appliedHiddenRanges: [NSRange] = []
        controller.onRefreshFoldingLayout = {
            let hidden = MarkdownFoldAnalyzer.collapsedUTF16Ranges(
                in: source,
                regions: controller.foldRegions,
                collapsedStartLines: controller.collapsedFoldLines
            )
            appliedHiddenRanges = hidden
            foldDelegate.updateCollapsedRanges(hidden)
            textView.foldRegions = controller.foldRegions
            textView.collapsedStartLines = controller.collapsedFoldLines
            textView.refreshFoldOverlayDisplay()
        }

        controller.updateMetadata(for: source)
        XCTAssertGreaterThanOrEqual(controller.foldRegions.count, 3, "Expected heading and XML block fold regions.")

        controller.foldAllSections()
        XCTAssertEqual(controller.collapsedFoldLines.count, controller.foldRegions.count)
        XCTAssertFalse(appliedHiddenRanges.isEmpty, "Fold layout delegate must track hidden UTF-16 ranges.")
        XCTAssertEqual(textView.text, source, "Folding must NEVER mutate a single character of the source text.")

        // Real E2E exports while 100% collapsed must still include ALL folded body content!
        let stagingStore = OutgoingShareStagingStore(rootDirectory: tempRoot.appendingPathComponent("staging-fold"))
        let service = iOSOutgoingShareService(stagingStore: stagingStore)

        let pdfPkg = try await service.prepareSharePackage(format: .pdf, markdown: textView.text)
        let pdfURL = try XCTUnwrap(pdfPkg.items.first as? URL)
        let pdfDoc = try XCTUnwrap(PDFDocument(url: pdfURL))
        let pdfText = pdfDoc.string ?? ""
        XCTAssertTrue(pdfText.contains("Alpha hidden secret line 101"), "Folded body text must be present in exported PDF.")
        XCTAssertTrue(pdfText.contains("Beta hidden detail 202"), "Folded second section must be present in exported PDF.")

        let xmlPkg = try await service.prepareSharePackage(format: .agentXML, markdown: textView.text)
        let xmlURL = try XCTUnwrap(xmlPkg.items.first as? URL)
        let parsedXML = try AgentContextBundleParser.parse(Data(contentsOf: xmlURL))
        XCTAssertEqual(parsedXML.first?.content, source, "Agent XML export while folded must be byte-identical to full source.")

        // Auto-reveal range inside folded body expands only the enclosing region(s)
        let betaSecretRange = (source as NSString).range(of: "Beta hidden detail 202")
        controller.revealRangeIfCollapsed(betaSecretRange, in: source)
        XCTAssertLessThan(controller.collapsedFoldLines.count, controller.foldRegions.count)

        controller.unfoldAllSections()
        XCTAssertTrue(controller.collapsedFoldLines.isEmpty)
        XCTAssertTrue(appliedHiddenRanges.isEmpty)
        XCTAssertEqual(textView.text, source)
    }

    // MARK: - V20-M3-4: Agentic Workflows (Frontmatter, Templates, XML Wrap, Clean Up, Copy XML)

    func testAgenticWorkflowsFrontmatterTemplatesXMLAndCleanUp() throws {
        let controller = iOSEditorSessionController()
        let textView = AntiMarkiOSTextView.makeTextKit1()
        var text = "# Agent Notes\n\nTarget paragraph."
        textView.text = text
        controller.textView = textView

        // 1. Idempotent YAML Frontmatter insertion
        let fileURL = URL(fileURLWithPath: "/Users/exampleuser/Vault/AgentSpec.md")
        controller.insertYAMLFrontmatter(documentText: &text, fileURL: fileURL)
        XCTAssertTrue(text.hasPrefix("---\n"), "YAML frontmatter must be prepended cleanly.")
        let countAfterFirst = text.components(separatedBy: "---").count - 1
        XCTAssertEqual(countAfterFirst, 2)

        controller.insertYAMLFrontmatter(documentText: &text, fileURL: fileURL)
        let countAfterSecond = text.components(separatedBy: "---").count - 1
        XCTAssertEqual(countAfterSecond, 2, "Inserting YAML frontmatter a second time must be idempotent.")

        // 2. All 3 Agentic Templates
        for templateKind in AgenticTemplateKind.allCases {
            var tplText = ""
            textView.text = tplText
            controller.insertAgenticTemplate(templateKind, documentText: &tplText, fileURL: nil)
            XCTAssertFalse(tplText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Template \(templateKind) must insert non-empty Markdown.")
            switch templateKind {
            case .structuredPrompt:
                XCTAssertTrue(tplText.contains("<role>") && tplText.contains("<task>"))
            case .preCodeTestMatrix:
                XCTAssertTrue(tplText.contains("|"))
            case .agentSkillSkeleton:
                XCTAssertTrue(tplText.contains("---") && tplText.contains("#"))
            }
        }

        // 3. Custom XML Tag Wrapping + Invalid/Forbidden Tag Rejection
        var xmlDoc = "Analyze this paragraph."
        textView.text = xmlDoc
        textView.selectedRange = NSRange(location: 0, length: (xmlDoc as NSString).length)
        XCTAssertTrue(controller.wrapCustomXMLTag("custom_rules", documentText: &xmlDoc))
        XCTAssertTrue(xmlDoc.contains("<custom_rules>"))
        XCTAssertTrue(xmlDoc.contains("</custom_rules>"))
        XCTAssertNil(controller.alertMessage)

        let beforeInvalid = xmlDoc
        XCTAssertFalse(controller.wrapCustomXMLTag("<script>", documentText: &xmlDoc))
        XCTAssertEqual(xmlDoc, beforeInvalid, "Dangerous HTML <script> tag must be rejected without mutating document text.")
        XCTAssertNotNil(controller.alertMessage, "Rejected XML tag name must surface a clear user alert.")
        controller.alertMessage = nil

        XCTAssertFalse(controller.wrapCustomXMLTag("123bad!tag", documentText: &xmlDoc))
        XCTAssertEqual(xmlDoc, beforeInvalid, "Syntactically invalid XML tag must be rejected without mutating document text.")
        XCTAssertNotNil(controller.alertMessage)
        controller.alertMessage = nil

        // 4. Clean Up Text to Markdown
        var messy = "PROJECT GOALS\n• First item\n• Second item\n\n\n\nTrailing prose."
        textView.text = messy
        controller.cleanUpTextToMarkdown(documentText: &messy)
        XCTAssertTrue(messy.contains("- First item"))
        XCTAssertTrue(messy.contains("- Second item"))

        // 5. Copy as Agent XML Context (no /Users/ path leak)
        controller.copyAsAgentXMLContext(documentText: messy, fileURL: fileURL)
        let copied = try XCTUnwrap(UIPasteboard.general.string)
        XCTAssertTrue(copied.contains("<documents>"))
        XCTAssertTrue(copied.contains("AgentSpec.md"))
        XCTAssertFalse(copied.contains("/Users/"), "Copied Agent XML must never leak absolute home directory paths.")
    }

    // MARK: - V20-M3-5: Inline Search & Replace (Plain, Regex, Invalid Regex, Preview Switch)

    func testInlineSearchAndReplacePlainRegexAndPreviewSwitch() {
        let controller = iOSEditorSessionController()
        let textView = AntiMarkiOSTextView.makeTextKit1()
        var text = "Alpha task1 and alpha task2 and ALPHA task3."
        textView.text = text
        controller.textView = textView
        controller.paneMode = .previewOnly

        // Presenting Search from Preview-only automatically reveals the Editor
        controller.presentSearchBar(withReplace: true, isCompact: false)
        XCTAssertTrue(controller.isSearchBarVisible)
        XCTAssertTrue(controller.isReplaceRowVisible)
        XCTAssertEqual(controller.paneMode, .split)

        // Plain case-insensitive search
        controller.searchPattern = "alpha"
        controller.isCaseSensitiveSearch = false
        controller.refreshSearchMatches(selectFirstIfNeeded: true, explicitSource: text)
        XCTAssertEqual(controller.searchMatches.count, 3)

        // Plain case-sensitive search
        controller.isCaseSensitiveSearch = true
        controller.refreshSearchMatches(selectFirstIfNeeded: true, explicitSource: text)
        XCTAssertEqual(controller.searchMatches.count, 1)

        // Regex search (reset caret to top of document so match progression starts deterministically at index 0)
        textView.selectedRange = NSRange(location: 0, length: 0)
        controller.isRegexSearch = true
        controller.isCaseSensitiveSearch = false
        controller.searchPattern = "task\\d+"
        controller.refreshSearchMatches(selectFirstIfNeeded: true, explicitSource: text)
        XCTAssertNil(controller.searchRegexError)
        XCTAssertEqual(controller.searchMatches.count, 3)
        XCTAssertEqual(controller.activeSearchMatchIndex, 0)

        // Next / Previous wrap-around
        controller.findNextMatch()
        XCTAssertEqual(controller.activeSearchMatchIndex, 1)
        controller.findPreviousMatch()
        XCTAssertEqual(controller.activeSearchMatchIndex, 0)

        // Replace single & Replace all
        controller.replaceTemplate = "item"
        controller.performReplaceSingle(documentText: &text)
        XCTAssertTrue(text.contains("Alpha item"))
        controller.performReplaceAll(documentText: &text)
        XCTAssertFalse(text.contains("task2"))
        XCTAssertFalse(text.contains("task3"))

        // Negative assertion: invalid regex must never crash and must report an error
        controller.searchPattern = "[unclosed"
        controller.refreshSearchMatches(selectFirstIfNeeded: false, explicitSource: text)
        XCTAssertTrue(controller.searchMatches.isEmpty)
        XCTAssertNotNil(controller.searchRegexError)

        controller.dismissSearchBar()
        XCTAssertFalse(controller.isSearchBarVisible)
    }

    // MARK: - V20-M3-6: iPadOS Keyboard Shortcut Catalog Integrity

    func testKeyboardShortcutCatalogUniquenessAndCoreBindings() {
        let all = iOSKeyboardShortcutCatalog.all
        XCTAssertGreaterThanOrEqual(all.count, 20)

        var seenChords: [String: String] = [:]
        for item in all {
            let chord = "\(item.modifiers)+\(item.key)"
            XCTAssertNil(
                seenChords[chord],
                "Duplicate iPadOS keyboard shortcut chord '\(chord)' shared by '\(seenChords[chord] ?? "")' and '\(item.id)'"
            )
            seenChords[chord] = item.id
        }

        let ids = Set(all.map(\.id))
        for requiredID in [
            "file.saveAs", "find.find", "find.replace",
            "format.bold", "format.italic", "format.link",
            "view.editor", "view.split", "view.preview", "view.togglePreview",
            "fold.toggle", "fold.foldAll", "fold.unfoldAll"
        ] {
            XCTAssertTrue(ids.contains(requiredID), "Missing required iPadOS shortcut '\(requiredID)'")
        }
    }

    // MARK: - V20-M3-7: Incoming iOS Share Extension Handoff, Cleanup & Bundle Verification

    func testIncomingShareExtensionPayloadExtractionHandoffAndCleanup() async throws {
        let containerDir = tempRoot.appendingPathComponent("AppGroupContainer", isDirectory: true)
        let docsDir = tempRoot.appendingPathComponent("AppDocuments", isDirectory: true)
        let stagingStore = ShareHandoffStore(
            writeDirectory: containerDir,
            allowedBaseDirectories: [containerDir]
        )
        let coordinator = iOSShareHandoffCoordinator.shared
        coordinator.resetDeduplicationStateForTesting()

        // 1. Plain text round-trip
        let plainItem = NSExtensionItem()
        plainItem.attributedTitle = NSAttributedString(string: "Quick Capture")
        plainItem.attachments = [NSItemProvider(object: "Shared thought from iPadOS" as NSString)]
        let extractedPlain = try await iOSShareExtensionPayloadExtractor.extractPayload(from: [plainItem], stagingStore: stagingStore)
        let plainPayload = try XCTUnwrap(extractedPlain)
        var deliveredURL: URL?
        try await iOSShareExtensionPayloadExtractor.writeAndDeliverPayload(plainPayload, stagingStore: stagingStore) { url in
            deliveredURL = url
        }
        let plainHandoffURL = try XCTUnwrap(deliveredURL)
        XCTAssertEqual(plainHandoffURL.scheme, "antimark")
        let persistedPlain = try await coordinator.consumeAndPersistSharedDocument(from: plainHandoffURL, store: stagingStore, destinationDirectory: docsDir)
        let createdPlainURL = try XCTUnwrap(persistedPlain)
        XCTAssertEqual(createdPlainURL.pathExtension, "md")
        XCTAssertTrue(try String(contentsOf: createdPlainURL, encoding: .utf8).contains("Shared thought from iPadOS"))

        // 2. Lossless `.md` file URL round-trip + collision-free naming + staged copy deletion
        let sourceMD = tempRoot.appendingPathComponent("SharedSpec.md")
        let rawMD = "---\nowner: ios\n---\n# Spec  \n- [ ] Check\n"
        try rawMD.write(to: sourceMD, atomically: true, encoding: .utf8)

        let fileItem = NSExtensionItem()
        fileItem.attachments = [NSItemProvider(item: sourceMD as NSURL, typeIdentifier: UTType.fileURL.identifier)]
        let extractedFile = try await iOSShareExtensionPayloadExtractor.extractPayload(from: [fileItem], stagingStore: stagingStore)
        let filePayload = try XCTUnwrap(extractedFile)
        XCTAssertEqual(filePayload.kind, SharePayloadKind.fileURL)
        XCTAssertTrue(filePayload.isStagedFileCopy)
        let stagedFilePath = try XCTUnwrap(filePayload.filePath)
        XCTAssertTrue(FileManager.default.fileExists(atPath: stagedFilePath))

        // Also verify UTI-backed `NSItemProvider(contentsOf: sourceMD)` preserves raw lossless Markdown + suggestedName
        let mdUTIProvider = try XCTUnwrap(NSItemProvider(contentsOf: sourceMD))
        mdUTIProvider.suggestedName = "SharedSpec.md"
        let mdUTIItem = NSExtensionItem()
        mdUTIItem.attachments = [mdUTIProvider]
        let extractedMDUTI = try await iOSShareExtensionPayloadExtractor.extractPayload(from: [mdUTIItem], stagingStore: stagingStore)
        let mdUTIPayload = try XCTUnwrap(extractedMDUTI)
        XCTAssertEqual(mdUTIPayload.kind, SharePayloadKind.markdown)
        XCTAssertEqual(mdUTIPayload.text, rawMD)
        XCTAssertEqual(mdUTIPayload.title, "SharedSpec")

        let filePayloadURL = try stagingStore.writePayload(filePayload)
        let fileHandoffURL = try XCTUnwrap(stagingStore.makeHandoffURL(for: filePayloadURL))
        let persistedMD1 = try await coordinator.consumeAndPersistSharedDocument(from: fileHandoffURL, store: stagingStore, destinationDirectory: docsDir)
        let createdMD1 = try XCTUnwrap(persistedMD1)
        XCTAssertEqual(createdMD1.lastPathComponent, "SharedSpec.md")
        XCTAssertEqual(try String(contentsOf: createdMD1, encoding: .utf8), rawMD, "Shared .md file must be byte-identical.")
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedFilePath), "Staged copy must be deleted after consumption.")
        XCTAssertFalse(FileManager.default.fileExists(atPath: filePayloadURL.path), "Handoff JSON must be deleted after consumption.")

        // Second delivery of same filename produces non-colliding `SharedSpec 2.md`
        let extractedFile2 = try await iOSShareExtensionPayloadExtractor.extractPayload(from: [fileItem], stagingStore: stagingStore)
        let filePayload2 = try XCTUnwrap(extractedFile2)
        let filePayloadURL2 = try stagingStore.writePayload(filePayload2)
        let fileHandoffURL2 = try XCTUnwrap(stagingStore.makeHandoffURL(for: filePayloadURL2))
        let persistedMD2 = try await coordinator.consumeAndPersistSharedDocument(from: fileHandoffURL2, store: stagingStore, destinationDirectory: docsDir)
        let createdMD2 = try XCTUnwrap(persistedMD2)
        XCTAssertEqual(createdMD2.lastPathComponent, "SharedSpec 2.md")

        // 3. Real PDF file import via PDFKit
        let pdfService = iOSOutgoingShareService(stagingStore: OutgoingShareStagingStore(rootDirectory: tempRoot.appendingPathComponent("pdf-gen")))
        let generatedPDFPkg = try await pdfService.prepareSharePackage(format: .pdf, markdown: "# PDF Handoff Fixture\n\nImported from iOS Share Extension.")
        let samplePDFURL = try XCTUnwrap(generatedPDFPkg.items.first as? URL)
        let pdfItem = NSExtensionItem()
        pdfItem.attachments = [NSItemProvider(contentsOf: samplePDFURL)!]
        let extractedPDF = try await iOSShareExtensionPayloadExtractor.extractPayload(from: [pdfItem], stagingStore: stagingStore)
        let pdfPayload = try XCTUnwrap(extractedPDF)
        let pdfPayloadURL = try stagingStore.writePayload(pdfPayload)
        let pdfHandoffURL = try XCTUnwrap(stagingStore.makeHandoffURL(for: pdfPayloadURL))
        let persistedPDF = try await coordinator.consumeAndPersistSharedDocument(from: pdfHandoffURL, store: stagingStore, destinationDirectory: docsDir)
        let createdFromPDF = try XCTUnwrap(persistedPDF)
        let importedPDFText = try String(contentsOf: createdFromPDF, encoding: .utf8)
        XCTAssertTrue(importedPDFText.contains("PDF Handoff Fixture"), "PDF share handoff must extract real PDF text via PDFKit.")

        // 4. Negative assertion: Path-traversal URL is rejected
        let traversalURL = URL(string: "antimark://share?file=../../etc/passwd")!
        do {
            _ = try await coordinator.consumeAndPersistSharedDocument(from: traversalURL, store: stagingStore, destinationDirectory: docsDir)
            XCTFail("Path-traversal handoff URL must be rejected.")
        } catch {
            // Expected ShareHandoffError
        }

        // 5. Negative assertion: Failed openURL delivery leaves ZERO lingering JSON or staged files
        let extractedFail = try await iOSShareExtensionPayloadExtractor.extractPayload(from: [fileItem], stagingStore: stagingStore)
        let failPayload = try XCTUnwrap(extractedFail)
        let failStagedPath = try XCTUnwrap(failPayload.filePath)
        XCTAssertTrue(FileManager.default.fileExists(atPath: failStagedPath))
        do {
            try await iOSShareExtensionPayloadExtractor.writeAndDeliverPayload(failPayload, stagingStore: stagingStore) { _ in
                throw NSError(domain: "AntiMarkTest", code: 42)
            }
            XCTFail("writeAndDeliverPayload must rethrow openURL failures.")
        } catch {
            // Expected
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: failStagedPath), "Failed delivery must clean up staged file copy.")
        let remainingJSONs = (try? FileManager.default.contentsOfDirectory(at: stagingStore.writeDirectory, includingPropertiesForKeys: nil))?
            .filter { $0.pathExtension == "json" } ?? []
        XCTAssertTrue(remainingJSONs.isEmpty, "Failed delivery must leave zero lingering handoff JSON files.")

        // 6. Verify host URL scheme + embedded AntiMarkiOSShareExtension.appex bundle & localization parity
        let appBundle = Bundle(for: iOSLocalAssetSchemeHandler.self)
        let urlTypes = try XCTUnwrap(appBundle.infoDictionary?["CFBundleURLTypes"] as? [[String: Any]])
        let schemes = urlTypes.flatMap { ($0["CFBundleURLSchemes"] as? [String]) ?? [] }
        XCTAssertTrue(schemes.contains("antimark"), "Host AntiMarkiOS Info.plist must register antimark:// URL scheme.")

        let plugInsURL = try XCTUnwrap(appBundle.builtInPlugInsURL)
        let extBundleURL = plugInsURL.appendingPathComponent("AntiMarkiOSShareExtension.appex")
        XCTAssertTrue(FileManager.default.fileExists(atPath: extBundleURL.path), "AntiMarkiOSShareExtension.appex must be embedded in AntiMarkiOS.app/PlugIns/")
        let extBundle = try XCTUnwrap(Bundle(url: extBundleURL))
        let extDict = try XCTUnwrap(extBundle.infoDictionary?["NSExtension"] as? [String: Any])
        XCTAssertEqual(extDict["NSExtensionPointIdentifier"] as? String, "com.apple.share-services")

        let extEnURL = try XCTUnwrap(extBundle.url(forResource: "Localizable", withExtension: "strings", subdirectory: "en.lproj"))
        let extDeURL = try XCTUnwrap(extBundle.url(forResource: "Localizable", withExtension: "strings", subdirectory: "de.lproj"))
        let extEn = try XCTUnwrap(NSDictionary(contentsOf: extEnURL) as? [String: String])
        let extDe = try XCTUnwrap(NSDictionary(contentsOf: extDeURL) as? [String: String])
        XCTAssertEqual(Set(extEn.keys), Set(extDe.keys), "Share Extension EN/DE Localizable.strings must have exact key parity.")
    }
}
