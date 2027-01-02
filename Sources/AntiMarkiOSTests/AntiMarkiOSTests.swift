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
        XCTAssertTrue(controller.canPerformUndo(isEditorVisible: true), "Undo must be enabled when editor is visible.")
        XCTAssertFalse(controller.canPerformUndo(isEditorVisible: false), "Undo must be disabled in Preview-only mode even while undoManager has edits.")
        XCTAssertFalse(controller.canPerformRedo(isEditorVisible: false), "Redo must be disabled in Preview-only mode.")

        let textAfterCheckbox = text
        controller.undo()
        XCTAssertTrue(text.contains("- [ ] Task world"), "First Undo after returning from Preview must revert checkbox toggle.")
        XCTAssertTrue(controller.canRedo)
        XCTAssertTrue(controller.canPerformRedo(isEditorVisible: true), "Redo must be enabled when editor is visible after Undo.")
        XCTAssertFalse(controller.canPerformRedo(isEditorVisible: false), "Redo must remain disabled in Preview-only mode even when redoManager has edits.")

        controller.redo()
        XCTAssertEqual(text, textAfterCheckbox, "Redo must cleanly restore the reverted checkbox toggle.")
    }

    // MARK: - REG-02 (QA-V20-M3-04): Real Simulator App Group Container Verification

    func testLiveSimulatorAppGroupContainerResolvesWritesAndCleansUpWithoutFallback() async throws {
        // Call `ShareHandoffStore.requireAppGroup` with the REAL system `FileManager.containerURL`
        // (zero mock provider) to verify `group.de.antimark.shared` works live on iOS Simulator.
        let liveStore = try ShareHandoffStore.requireAppGroup(ShareHandoffStore.appGroupIdentifier)
        XCTAssertEqual(liveStore.writeDirectory.lastPathComponent, ShareHandoffStore.stagingDirectoryName)
        XCTAssertNotEqual(
            liveStore.writeDirectory.standardizedFileURL.resolvingSymlinksInPath().path,
            ShareHandoffStore.defaultTemporaryStagingDirectory.standardizedFileURL.resolvingSymlinksInPath().path,
            "Live App Group store must resolve to the shared App Group container, never private tmp."
        )

        let docsDir = tempRoot.appendingPathComponent("LiveGroupDocs", isDirectory: true)
        let sourceMD = tempRoot.appendingPathComponent("LiveAppGroupNote.md")
        let markdown = "---\nsource: live-app-group\n---\n# Live App Group Check  \n- [ ] Verify cleanup\n"
        try markdown.write(to: sourceMD, atomically: true, encoding: .utf8)

        let payloadID = "live-group-\(UUID().uuidString)"
        let stagedCopy = try liveStore.stageFileCopy(from: sourceMD, payloadID: payloadID)
        XCTAssertTrue(FileManager.default.fileExists(atPath: stagedCopy.path))

        let payload = ShareHandoffPayload(
            id: payloadID,
            kind: .fileURL,
            filePath: stagedCopy.path,
            isStagedFileCopy: true,
            originalFilename: "LiveAppGroupNote.md"
        )
        let payloadJSON = try liveStore.writePayload(payload)
        let handoffURL = try XCTUnwrap(liveStore.makeHandoffURL(for: payloadJSON))
        XCTAssertEqual(handoffURL.scheme, "antimark")

        let coordinator = iOSShareHandoffCoordinator.shared
        coordinator.resetDeduplicationStateForTesting()
        let persisted = try await coordinator.consumeAndPersistSharedDocument(
            from: handoffURL,
            store: liveStore,
            destinationDirectory: docsDir
        )
        let persistedURL = try XCTUnwrap(persisted)
        XCTAssertEqual(try String(contentsOf: persistedURL, encoding: .utf8), markdown)

        // Negative assertions: 0 lingering JSON or staged copy artifacts inside the real App Group container
        XCTAssertFalse(FileManager.default.fileExists(atPath: payloadJSON.path), "Consumed handoff JSON must be deleted from real App Group.")
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedCopy.path), "Consumed staged file copy must be deleted from real App Group.")
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: stagedCopy.deletingLastPathComponent().path),
            "Staged payload subfolder must be removed from real App Group."
        )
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

    func testOutgoingShareRichTextProducesValidHTMLFileWithoutFrontmatterOrLocalLinks() async throws {
        let stagingStore = OutgoingShareStagingStore(rootDirectory: tempRoot.appendingPathComponent("staging-rt"))
        let service = iOSOutgoingShareService(stagingStore: stagingStore)
        let markdown = """
        ---
        secret_meta_key: hidden_value_42
        ---
        # Rich Heading

        Paragraph with **bold** text, `inline`, [External](https://example.com), [Relative](docs/spec.md), and [Sandbox](file:///var/mobile/secret.txt).
        """

        let pkg = try await service.prepareSharePackage(format: .richText, markdown: markdown)
        let htmlURL = try XCTUnwrap(pkg.items.first as? URL, "Rich Text / HTML export must stage and return a real .html file URL.")
        let session = try XCTUnwrap(pkg.stagedSession, "Rich Text / HTML export must track a staged session for async Mail/AirDrop receivers.")
        XCTAssertEqual(htmlURL.pathExtension.lowercased(), "html")
        XCTAssertEqual(UTType(filenameExtension: htmlURL.pathExtension), .html)
        XCTAssertTrue(FileManager.default.fileExists(atPath: htmlURL.path))

        let html = try String(contentsOf: htmlURL, encoding: .utf8)
        XCTAssertTrue(html.hasPrefix("<!DOCTYPE html>"), "Exported .html file must be a valid HTML5 document.")
        XCTAssertTrue(html.contains("<meta charset=\"utf-8\">"))
        XCTAssertTrue(html.contains("<h1") && html.contains("Rich Heading"))
        XCTAssertTrue(html.contains("<strong>bold</strong>"))
        XCTAssertTrue(html.contains("<code>inline</code>"))
        XCTAssertTrue(html.contains("https://example.com"))

        // Negative assertions
        XCTAssertFalse(html.contains("secret_meta_key"), "YAML frontmatter keys must not leak into HTML share output.")
        XCTAssertFalse(html.contains("hidden_value_42"), "YAML frontmatter values must not leak into HTML share output.")
        XCTAssertFalse(html.contains("antimark-asset://"), "Internal asset scheme must never leak into HTML share output.")
        XCTAssertFalse(html.contains("file:///"), "Local sandbox file:/// URLs must never leak into HTML share output.")

        // Completed share keeps staged .html alive for async receivers; cancel cleans up immediately
        service.handleActivityCompletion(completed: true, stagedSession: session)
        XCTAssertTrue(FileManager.default.fileExists(atPath: htmlURL.path))
        service.handleActivityCompletion(completed: false, stagedSession: session)
        XCTAssertFalse(FileManager.default.fileExists(atPath: htmlURL.path))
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
            docTypes.first { (($0["LSItemContentTypes"] as? [String]) ?? []).contains("net.daringfireball.markdown") },
            "Expected dedicated CFBundleDocumentTypes entry for net.daringfireball.markdown"
        )
        XCTAssertEqual(markdownEntry["CFBundleTypeRole"] as? String, "Editor")
        XCTAssertEqual(markdownEntry["LSHandlerRank"] as? String, "Default")
        let markdownDocContentTypes = Set((markdownEntry["LSItemContentTypes"] as? [String]) ?? [])
        XCTAssertTrue(markdownDocContentTypes.contains("de.antimark.mdc"))
        XCTAssertTrue(markdownDocContentTypes.contains("de.antimark.prompt"))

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
        for expectedExt in ["md", "markdown", "mdown", "mkd"] {
            XCTAssertTrue(extensions.contains(expectedExt), "Missing filename extension '\(expectedExt)' in net.daringfireball.markdown")
        }
        let mimeTypes = Set((tagSpec["public.mime-type"] as? [String]) ?? [])
        XCTAssertTrue(mimeTypes.contains("text/markdown"), "UTImportedTypeDeclarations must include text/markdown MIME type for iCloud Drive / FileProvider matching")

        // Dedicated UTTypes for .mdc and .prompt ensure .fileExporter preserves the chosen extension
        XCTAssertNotNil(importedTypes.first { ($0["UTTypeIdentifier"] as? String) == "de.antimark.mdc" })
        XCTAssertNotNil(importedTypes.first { ($0["UTTypeIdentifier"] as? String) == "de.antimark.prompt" })
        XCTAssertEqual(UTType.markdownDocument.preferredFilenameExtension, "md")
        XCTAssertEqual(UTType.mdcDocument.preferredFilenameExtension, "mdc")
        XCTAssertEqual(UTType.promptDocument.preferredFilenameExtension, "prompt")
        XCTAssertEqual(UTType.plainText.preferredFilenameExtension, "txt")

        // Verify FileDocument readable/writable content types include Markdown, .mdc, .prompt, and Plain Text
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
        XCTAssertTrue(MarkdownDocument.writableContentTypes.contains(.mdcDocument))
        XCTAssertTrue(MarkdownDocument.writableContentTypes.contains(.promptDocument))
        XCTAssertTrue(MarkdownDocument.writableContentTypes.contains(.plainText))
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
        XCTAssertEqual(iOSSaveAsHelper.exportContentType(for: mdcURL), .mdcDocument)
        XCTAssertEqual(iOSSaveAsHelper.exportContentType(for: promptURL), .promptDocument)
        XCTAssertEqual(iOSSaveAsHelper.exportContentType(for: txtURL), .plainText)
        XCTAssertEqual(iOSSaveAsHelper.exportContentType(for: nil), .markdownDocument)

        // Extension picker helper & controller Save As options flow
        XCTAssertEqual(iOSSaveAsHelper.exportFilename(stem: "Rules.mdc", extension: .prompt), "Rules.prompt")
        XCTAssertEqual(iOSSaveAsHelper.exportFilename(stem: "Notes", extension: .txt), "Notes.txt")
        XCTAssertEqual(iOSSaveAsHelper.exportFilename(stem: "   ", extension: .mdc, fallbackMarkdown: "# Fallback Title"), "Fallback Title.mdc")

        let controller = iOSEditorSessionController()
        controller.presentSaveAsOptions(markdown: "# Spec", sourceURL: mdURL)
        XCTAssertTrue(controller.isPresentingSaveAsOptions)
        XCTAssertEqual(controller.saveAsFilenameStem, "Architecture")
        XCTAssertEqual(controller.saveAsSelectedExtension, .md)

        controller.saveAsSelectedExtension = .mdc
        controller.confirmSaveAsOptions(markdown: "# Spec", sourceURL: mdURL)
        XCTAssertFalse(controller.isPresentingSaveAsOptions)
        XCTAssertEqual(controller.activeSaveAsFilename, "Architecture.mdc")
        XCTAssertEqual(controller.activeSaveAsContentType, .mdcDocument)
        XCTAssertFalse(controller.isPresentingFileExporter, "File exporter must wait for options sheet onDismiss before presenting.")

        controller.presentPendingFileExporterIfReady()
        XCTAssertTrue(controller.isPresentingFileExporter)
    }

    func testActiveSceneActionsRegistryTracksActiveDocumentWeaklyWithoutLeaks() {
        let registry = iOSActiveSceneActionsRegistry.shared
        registry.resetForTesting()
        defer { registry.resetForTesting() }

        XCTAssertNil(registry.activeActions)

        let idA = UUID()
        let idB = UUID()
        let controllerA = iOSEditorSessionController()
        let controllerB = iOSEditorSessionController()

        registry.register(id: idA, actions: controllerA.activeEditorActions)
        XCTAssertTrue(registry.activeActions === controllerA.activeEditorActions)

        registry.register(id: idB, actions: controllerB.activeEditorActions)
        XCTAssertTrue(registry.activeActions === controllerB.activeEditorActions)

        registry.markActive(id: idA, actions: controllerA.activeEditorActions)
        XCTAssertTrue(registry.activeActions === controllerA.activeEditorActions)

        registry.unregister(id: idA)
        XCTAssertTrue(registry.activeActions === controllerB.activeEditorActions)

        registry.unregister(id: idB)
        XCTAssertNil(registry.activeActions)

        // Weak-reference leak test: deallocating a registered controller must release it immediately
        weak var weakController: iOSEditorSessionController?
        do {
            let ephemeral = iOSEditorSessionController()
            weakController = ephemeral
            registry.register(id: UUID(), actions: ephemeral.activeEditorActions)
            XCTAssertTrue(registry.activeActions === ephemeral.activeEditorActions)
        }
        XCTAssertNil(weakController, "iOSActiveSceneActionsRegistry must never retain iOSEditorSessionController.")
        XCTAssertNil(registry.activeActions, "Deallocated controller must disappear automatically from activeActions.")
    }

    // MARK: - REG-08 (QA-V20-M3-11): Live Document Rename URL Tracking via NSFilePresenter

    func testDocumentFileURLTrackerUpdatesOnCoordinatedRenameAndDeallocatesCleanly() async throws {
        let originalURL = tempRoot.appendingPathComponent("Ohne Titel 10.md")
        let renamedURL = tempRoot.appendingPathComponent("antimarkqaxpx.md")
        let secondRenamedURL = tempRoot.appendingPathComponent("final-name.md")
        try "# Live Rename Test".write(to: originalURL, atomically: true, encoding: .utf8)

        weak var weakTracker: iOSDocumentFileURLTracker?
        do {
            let tracker = iOSDocumentFileURLTracker()
            weakTracker = tracker
            tracker.track(originalURL)
            XCTAssertEqual(iOSSaveAsHelper.displayFilename(for: tracker.currentURL), "Ohne Titel 10.md")

            // Perform a real coordinated move matching iOS DocumentGroup / DocumentManagerCore.Rename
            let coordinator = NSFileCoordinator(filePresenter: nil)
            var coordinationError: NSError?
            var moveError: Error?
            coordinator.coordinate(
                writingItemAt: originalURL,
                options: .forMoving,
                writingItemAt: renamedURL,
                options: .forReplacing,
                error: &coordinationError
            ) { src, dst in
                do {
                    try FileManager.default.moveItem(at: src, to: dst)
                    coordinator.item(at: src, didMoveTo: dst)
                } catch {
                    moveError = error
                }
            }
            XCTAssertNil(coordinationError)
            XCTAssertNil(moveError)

            // Wait briefly for the background NSFilePresenter queue -> MainActor hop
            for _ in 0..<40 {
                if iOSSaveAsHelper.displayFilename(for: tracker.currentURL) == "antimarkqaxpx.md" {
                    break
                }
                try? await Task.sleep(for: .milliseconds(25))
            }
            XCTAssertEqual(
                iOSSaveAsHelper.displayFilename(for: tracker.currentURL),
                "antimarkqaxpx.md",
                "NSFilePresenter tracker must immediately update displayFilename after coordinated rename."
            )

            // Verify a second consecutive rename is tracked without re-registering
            var secondCoordError: NSError?
            var secondMoveError: Error?
            coordinator.coordinate(
                writingItemAt: renamedURL,
                options: .forMoving,
                writingItemAt: secondRenamedURL,
                options: .forReplacing,
                error: &secondCoordError
            ) { src, dst in
                do {
                    try FileManager.default.moveItem(at: src, to: dst)
                    coordinator.item(at: src, didMoveTo: dst)
                } catch {
                    secondMoveError = error
                }
            }
            XCTAssertNil(secondCoordError)
            XCTAssertNil(secondMoveError)

            for _ in 0..<40 {
                if iOSSaveAsHelper.displayFilename(for: tracker.currentURL) == "final-name.md" {
                    break
                }
                try? await Task.sleep(for: .milliseconds(25))
            }
            XCTAssertEqual(iOSSaveAsHelper.displayFilename(for: tracker.currentURL), "final-name.md")

            tracker.stop()
        }

        XCTAssertNil(weakTracker, "iOSDocumentFileURLTracker must deallocate cleanly after stop() with zero retain cycles.")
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

        let index = iOSLineRangeIndex(source: documentText)
        XCTAssertEqual(index.totalLines, 80)
        // Verify O(log N) line index matches MarkdownLineMapper across boundaries
        let nsDoc = documentText as NSString
        for sampleOffset in [0, 10, nsDoc.length / 2, max(0, nsDoc.length - 1), nsDoc.length] {
            XCTAssertEqual(
                index.lineNumber(atUTF16Offset: sampleOffset),
                MarkdownLineMapper.lineNumber(atUTF16Offset: sampleOffset, in: documentText)
            )
        }

        let topPos = iOSMarkdownEditorView.Coordinator.computeScrollPosition(for: textView, lineIndex: index)
        XCTAssertEqual(topPos.exactLine, 1.0, accuracy: 0.5)
        XCTAssertEqual(topPos.totalLines, 80)
        XCTAssertFalse(topPos.isAtBottom)

        // Scroll to line 40 and verify tight offset round-trip tolerance (±2.0 lines)
        let targetY40 = iOSMarkdownEditorView.Coordinator.computeTargetOffsetY(forLine: 40.0, in: textView, lineIndex: index)
        XCTAssertGreaterThan(targetY40, 100)
        textView.contentOffset = CGPoint(x: 0, y: targetY40)
        let midPos = iOSMarkdownEditorView.Coordinator.computeScrollPosition(for: textView, lineIndex: index)
        XCTAssertEqual(midPos.exactLine, 40.0, accuracy: 2.0, "Scroll-sync round-trip at line 40 must converge tightly.")

        // Scroll to bottom
        let maxOffset = max(0, textView.contentSize.height - textView.bounds.height)
        textView.contentOffset = CGPoint(x: 0, y: maxOffset)
        let bottomPos = iOSMarkdownEditorView.Coordinator.computeScrollPosition(for: textView, lineIndex: index)
        XCTAssertTrue(bottomPos.isAtBottom)
        XCTAssertGreaterThan(bottomPos.exactLine, midPos.exactLine)

        // Scroll-sync accuracy WITH collapsed sections above target line
        var foldedLines: [String] = ["# Folded Top Section"]
        for i in 2...30 {
            foldedLines.append("Hidden body line \(i) inside collapsed heading.")
        }
        foldedLines.append("# Second Visible Section")
        for i in 32...80 {
            foldedLines.append("Visible tail line \(i) below collapsed section.")
        }
        let foldedDoc = foldedLines.joined(separator: "\n")
        var boundFoldedText = foldedDoc
        let foldController = iOSEditorSessionController()
        let foldEditorView = iOSMarkdownEditorView(
            text: Binding(get: { boundFoldedText }, set: { boundFoldedText = $0 }),
            isSyntaxHighlightingEnabled: false,
            showsKeyboardAccessoryToolbar: false,
            controller: foldController
        )
        let foldCoordinator = foldEditorView.makeCoordinator()
        let foldedTextView = AntiMarkiOSTextView.makeTextKit1()
        foldedTextView.frame = CGRect(x: 0, y: 0, width: 360, height: 320)
        foldedTextView.font = .preferredFont(forTextStyle: .body)
        foldedTextView.delegate = foldCoordinator
        foldedTextView.layoutManager.delegate = foldCoordinator.foldLayoutDelegate
        foldedTextView.text = foldedDoc
        foldController.textView = foldedTextView
        foldCoordinator.textView = foldedTextView
        foldCoordinator.bindControllerSync()
        foldController.updateMetadata(for: foldedDoc)
        foldController.toggleFold(atStartLine: 1)
        foldedTextView.layoutManager.ensureLayout(for: foldedTextView.textContainer)
        foldedTextView.layoutIfNeeded()

        let foldedIndex = iOSLineRangeIndex(source: foldedDoc)
        let targetY55 = iOSMarkdownEditorView.Coordinator.computeTargetOffsetY(forLine: 55.0, in: foldedTextView, lineIndex: foldedIndex)
        XCTAssertGreaterThan(targetY55, 50)
        foldedTextView.contentOffset = CGPoint(x: 0, y: targetY55)
        let foldedPos55 = iOSMarkdownEditorView.Coordinator.computeScrollPosition(for: foldedTextView, lineIndex: foldedIndex)
        XCTAssertEqual(foldedPos55.exactLine, 55.0, accuracy: 2.5, "Scroll-sync must remain accurate below collapsed sections.")

        // Controller suppression guard & zero-@Observable hot-path verification
        let controller = iOSEditorSessionController()
        var receivedPreviewLine: Double?
        var receivedEditorPos: iOSScrollSyncPosition?
        controller.onPreviewScrollLineRequested = { receivedPreviewLine = $0 }
        controller.onEditorScrollPositionChanged = { receivedEditorPos = $0 }

        let observationTriggered = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = controller.paneMode
            _ = controller.wordCount
            _ = controller.statusSummary
        } onChange: {
            observationTriggered.withLock { $0 = true }
        }

        controller.isSuppressingScrollSync = true
        controller.requestEditorScroll(toPreviewLine: 25.0)
        XCTAssertNil(controller.previewRequestedScrollLine, "Scroll-sync requests must be ignored while suppression is active.")
        XCTAssertNil(receivedPreviewLine)

        controller.isSuppressingScrollSync = false
        controller.requestEditorScroll(toPreviewLine: 25.0)
        XCTAssertEqual(controller.previewRequestedScrollLine, 25.0)
        XCTAssertEqual(receivedPreviewLine, 25.0)

        let samplePos = iOSScrollSyncPosition(exactLine: 14.5, totalLines: 80, isAtBottom: false)
        controller.notifyEditorScrolled(to: samplePos)
        XCTAssertEqual(receivedEditorPos, samplePos)
        XCTAssertFalse(
            observationTriggered.withLock { $0 },
            "60–120 Hz scroll-sync ticks must NOT trigger @Observable SwiftUI body re-evaluations."
        )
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

    // MARK: - QA Hardening Regression Tests (Memory Leaks, Incoming Errors, Real Coordinator Folding, Mixed Undo)

    func testEditorSessionControllerDeallocatesWithoutActiveEditorActionsRetainCycle() {
        weak var weakController: iOSEditorSessionController?
        weak var weakActions: iOSActiveEditorActions?

        do {
            let controller = iOSEditorSessionController()
            weakController = controller
            weakActions = controller.activeEditorActions

            let actions = controller.activeEditorActions
            var text = "# Sample"
            let textBinding = Binding(get: { text }, set: { text = $0 })
            let currentLayout = iOSEditorToolbarLayout(isCompact: false)

            // Wire all 17 closures with `[weak controller]` matching `iOSDocumentEditorView.wireActiveEditorActions()`
            actions.setPaneMode = { [weak controller] mode in
                controller?.paneMode = currentLayout.effectivePaneMode(for: mode)
            }
            actions.togglePreviewPane = { [weak controller] in
                controller?.togglePreviewPane(isCompact: currentLayout.isCompact)
            }
            actions.presentSaveAs = { [weak controller] in
                controller?.isPresentingFileExporter = true
            }
            actions.presentSearch = { [weak controller] withReplace in
                controller?.presentSearchBar(withReplace: withReplace, isCompact: currentLayout.isCompact)
            }
            actions.findNext = { [weak controller] in controller?.findNextMatch() }
            actions.findPrevious = { [weak controller] in controller?.findPreviousMatch() }
            actions.applyFormatting = { [weak controller] cmd in
                var copy = textBinding.wrappedValue
                controller?.applyFormatting(cmd, documentText: &copy)
                textBinding.wrappedValue = copy
            }
            actions.insertYAMLFrontmatter = { [weak controller] in
                var copy = textBinding.wrappedValue
                controller?.insertYAMLFrontmatter(documentText: &copy, fileURL: nil)
                textBinding.wrappedValue = copy
            }
            actions.insertAgenticTemplate = { [weak controller] kind in
                var copy = textBinding.wrappedValue
                controller?.insertAgenticTemplate(kind, documentText: &copy, fileURL: nil)
                textBinding.wrappedValue = copy
            }
            actions.presentCustomXMLTagPrompt = { [weak controller] in
                controller?.isPresentingCustomXMLAlert = true
            }
            actions.cleanUpTextToMarkdown = { [weak controller] in
                var copy = textBinding.wrappedValue
                controller?.cleanUpTextToMarkdown(documentText: &copy)
                textBinding.wrappedValue = copy
            }
            actions.copyAsAgentXMLContext = { [weak controller] in
                _ = controller?.copyAsAgentXMLContext(documentText: textBinding.wrappedValue, fileURL: nil)
            }
            actions.toggleFoldAtCursor = { [weak controller] in controller?.toggleFoldAtCursor() }
            actions.foldSectionAtCursor = { [weak controller] in controller?.foldSectionAtCursor() }
            actions.unfoldSectionAtCursor = { [weak controller] in controller?.unfoldSectionAtCursor() }
            actions.foldAllSections = { [weak controller] in controller?.foldAllSections() }
            actions.unfoldAllSections = { [weak controller] in controller?.unfoldAllSections() }

            actions.setPaneMode(.editorOnly)
            XCTAssertEqual(controller.paneMode, .editorOnly)
            actions.togglePreviewPane()
            XCTAssertEqual(controller.paneMode, .split)
        }

        XCTAssertNil(weakController, "iOSEditorSessionController must deallocate cleanly with zero retain cycles via activeEditorActions.")
        XCTAssertNil(weakActions, "iOSActiveEditorActions must deallocate together with its owning controller.")

        // Also verify `clear()` releases any external object retained by an action closure
        final class Token {}
        weak var weakToken: Token?
        let actions = iOSActiveEditorActions()
        do {
            let token = Token()
            weakToken = token
            actions.findNext = { _ = token }
        }
        XCTAssertNotNil(weakToken)
        actions.clear()
        XCTAssertNil(weakToken, "iOSActiveEditorActions.clear() must release all captured closure references.")
    }

    func testIncomingShareURLPipelineHandlesSuccessUnsupportedAndErrorAlertStates() async throws {
        let containerDir = tempRoot.appendingPathComponent("IncomingGroup", isDirectory: true)
        let docsDir = tempRoot.appendingPathComponent("IncomingDocs", isDirectory: true)
        let stagingStore = ShareHandoffStore(
            writeDirectory: containerDir,
            allowedBaseDirectories: [containerDir]
        )

        let coordinator = iOSShareHandoffCoordinator.shared
        coordinator.resetDeduplicationStateForTesting()
        var presentedAlerts: [String] = []
        coordinator.onPresentErrorAlert = { message in
            presentedAlerts.append(message)
        }
        defer {
            coordinator.onPresentErrorAlert = nil
            coordinator.resetDeduplicationStateForTesting()
        }

        // 1. Valid handoff URL persists document and invokes opener with zero error alerts
        let okPayload = ShareHandoffPayload(kind: .plainText, text: "Cold-start shared note", title: "ColdStart")
        let okPayloadURL = try stagingStore.writePayload(okPayload)
        let okHandoffURL = try XCTUnwrap(stagingStore.makeHandoffURL(for: okPayloadURL))

        XCTAssertTrue(coordinator.claimIncomingURL(okHandoffURL))
        XCTAssertFalse(coordinator.claimIncomingURL(okHandoffURL), "Duplicate handoff URLs must be deduplicated.")

        var openedURLs: [URL] = []
        let okResult = await coordinator.processIncomingURL(
            okHandoffURL,
            store: stagingStore,
            destinationDirectory: docsDir
        ) { url in
            openedURLs.append(url)
            return true
        }
        switch okResult {
        case .success(let createdURL):
            XCTAssertEqual(openedURLs, [createdURL])
            XCTAssertTrue(try String(contentsOf: createdURL, encoding: .utf8).contains("Cold-start shared note"))
        case .failure(let error):
            XCTFail("Expected valid handoff to succeed, got \(error)")
        }
        XCTAssertNil(coordinator.lastIncomingErrorMessage)
        XCTAssertTrue(presentedAlerts.isEmpty)

        // 2. Unsupported file (.zip) must NOT be swallowed silently — must surface localized alert
        let zipFile = tempRoot.appendingPathComponent("Archive.zip")
        try Data([0x50, 0x4B, 0x03, 0x04]).write(to: zipFile)
        let stagedZip = try stagingStore.stageFileCopy(from: zipFile, payloadID: "zip-test")
        let zipPayload = ShareHandoffPayload(
            id: "zip-test",
            kind: .fileURL,
            filePath: stagedZip.path,
            isStagedFileCopy: true,
            originalFilename: "Archive.zip"
        )
        let zipPayloadURL = try stagingStore.writePayload(zipPayload)
        let zipHandoffURL = try XCTUnwrap(stagingStore.makeHandoffURL(for: zipPayloadURL))

        let zipResult = await coordinator.processIncomingURL(
            zipHandoffURL,
            store: stagingStore,
            destinationDirectory: docsDir
        ) { _ in true }
        if case .success = zipResult {
            XCTFail("Unsupported .zip handoff must fail and alert the user.")
        }
        XCTAssertEqual(presentedAlerts.count, 1)
        XCTAssertTrue(presentedAlerts[0].contains("Archive.zip"))
        XCTAssertEqual(coordinator.lastIncomingErrorMessage, presentedAlerts[0])
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedZip.path), "Staged unsupported file must still be cleaned up.")

        // 3. Invalid/traversal URL must surface localized failure alert
        let badURL = URL(string: "antimark://share?file=../../etc/passwd")!
        let badResult = await coordinator.processIncomingURL(
            badURL,
            store: stagingStore,
            destinationDirectory: docsDir
        ) { _ in true }
        if case .success = badResult {
            XCTFail("Traversal handoff URL must fail and alert the user.")
        }
        XCTAssertEqual(presentedAlerts.count, 2)
        XCTAssertNotNil(coordinator.lastIncomingErrorMessage)

        // 4. Missing App Group container must throw explicitly instead of falling back to private extension tmp
        XCTAssertThrowsError(
            try ShareHandoffStore.requireAppGroup("group.de.antimark.missing", containerURLProvider: { _ in nil })
        ) { error in
            XCTAssertEqual(error as? ShareHandoffError, .unavailableAppGroup("group.de.antimark.missing"))
        }

        // 5. writeAndDeliverPayload must clean up pre-staged files even when writePayload itself fails
        let blockerFile = tempRoot.appendingPathComponent("not-a-directory")
        try Data("blocker".utf8).write(to: blockerFile)
        let brokenWriteStore = ShareHandoffStore(
            writeDirectory: blockerFile,
            allowedBaseDirectories: [containerDir]
        )
        let orphanFile = tempRoot.appendingPathComponent("Orphan.md")
        try "# Orphan".write(to: orphanFile, atomically: true, encoding: .utf8)
        let preStaged = try stagingStore.stageFileCopy(from: orphanFile, payloadID: "orphan-write-fail")
        let orphanPayload = ShareHandoffPayload(
            id: "orphan-write-fail",
            kind: .fileURL,
            filePath: preStaged.path,
            isStagedFileCopy: true,
            originalFilename: "Orphan.md"
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: preStaged.path))
        do {
            try await iOSShareExtensionPayloadExtractor.writeAndDeliverPayload(orphanPayload, stagingStore: brokenWriteStore) { _ in }
            XCTFail("writeAndDeliverPayload must throw when writePayload cannot create its directory.")
        } catch {
            // Expected
        }
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: preStaged.path),
            "Pre-staged file copy must be deleted immediately when writePayload fails."
        )
    }

    func testRealCoordinatorFoldingHitTestChevronBufferAndViewportBoundedOverlay() throws {
        // Build a 600-line document (> 12,000 pt @1x / > 36,000 px @3x, well past Metal's 16,384 px texture limit)
        var lines: [String] = []
        for section in 1...30 {
            lines.append("# Section \(section)")
            for line in 1...19 {
                lines.append("Body paragraph \(section).\(line) with lossless Markdown content.")
            }
        }
        let source = lines.joined(separator: "\n")
        var boundText = source

        let controller = iOSEditorSessionController()
        let editorView = iOSMarkdownEditorView(
            text: Binding(get: { boundText }, set: { boundText = $0 }),
            isSyntaxHighlightingEnabled: false,
            showsKeyboardAccessoryToolbar: false,
            controller: controller
        )
        let coordinator = editorView.makeCoordinator()
        let textView = AntiMarkiOSTextView.makeTextKit1()
        textView.frame = CGRect(x: 0, y: 0, width: 390, height: 320)
        textView.textContainerInset = UIEdgeInsets(top: 18, left: 32, bottom: 32, right: 16)
        textView.font = UIFont.monospacedSystemFont(ofSize: iOSSyntaxHighlightApplier.baseFontSize, weight: .regular)
        textView.delegate = coordinator
        textView.layoutManager.delegate = coordinator.foldLayoutDelegate
        textView.text = source
        textView.onToggleFoldLine = { [weak coordinator] line in
            coordinator?.parent.controller.toggleFold(atStartLine: line)
        }

        controller.textView = textView
        coordinator.textView = textView
        coordinator.bindControllerSync()
        controller.updateMetadata(for: source)
        coordinator.applyFoldState(to: textView)
        textView.layoutManager.ensureLayout(for: textView.textContainer)
        textView.layoutIfNeeded()

        // 1. P1-4: Overlay frame must stay strictly bounded to the visible viewport, NEVER full contentSize.height
        XCTAssertGreaterThan(textView.contentSize.height, 4000, "600-line fixture must produce tall scrollable content.")
        XCTAssertLessThanOrEqual(
            textView.foldOverlayView.frame.height,
            textView.bounds.height + 1.0,
            "foldOverlayView must stay viewport-scoped instead of spanning contentSize.height."
        )
        XCTAssertLessThanOrEqual(textView.foldOverlayView.frame.width, textView.bounds.width + 1.0)

        // Scrolling down shifts the viewport-scoped overlay origin without growing its height
        textView.contentOffset = CGPoint(x: 0, y: 2000)
        textView.setNeedsLayout()
        textView.layoutIfNeeded()
        XCTAssertEqual(textView.foldOverlayView.frame.origin.y, 2000, accuracy: 1.5)
        XCTAssertLessThanOrEqual(textView.foldOverlayView.frame.height, textView.bounds.height + 1.0)

        // Scroll back to top for real chevron hit-testing
        textView.contentOffset = .zero
        textView.setNeedsLayout()
        textView.layoutIfNeeded()

        let visibleControls = textView.visibleFoldControls()
        let firstControl = try XCTUnwrap(visibleControls.first)
        XCTAssertEqual(firstControl.startLine, 1)

        // 2. P3-2: Verify clean horizontal clearance between chevronHitRect and first text glyph
        let textStartX = textView.textContainerInset.left + textView.textContainer.lineFragmentPadding
        XCTAssertLessThanOrEqual(
            firstControl.chevronHitRect.maxX,
            textStartX - 5.0,
            "Chevron hit target must leave >= 5 pt clearance before the start of text."
        )

        let chevronCenter = CGPoint(x: firstControl.chevronDrawRect.midX, y: firstControl.chevronDrawRect.midY)
        XCTAssertEqual(textView.hitTestFoldControl(at: chevronCenter), 1)
        XCTAssertTrue(
            textView.hitTest(chevronCenter, with: nil) === textView.foldOverlayView,
            "Touching the fold chevron must route to foldOverlayView."
        )

        let textPoint = CGPoint(x: textStartX + 6, y: firstControl.chevronDrawRect.midY)
        XCTAssertNil(
            textView.hitTestFoldControl(at: textPoint),
            "Touching the start of heading text must NOT trigger fold hit-testing."
        )

        // 3. Real coordinator fold toggle via `onToggleFoldLine` collapses layout height without mutating text
        let expandedUsedHeight = textView.layoutManager.usedRect(for: textView.textContainer).height
        textView.onToggleFoldLine?(1)
        XCTAssertTrue(controller.collapsedFoldLines.contains(1))
        XCTAssertEqual(textView.text, source, "Real coordinator folding must keep underlying text byte-identical.")

        textView.layoutManager.ensureLayout(for: textView.textContainer)
        let collapsedUsedHeight = textView.layoutManager.usedRect(for: textView.textContainer).height
        XCTAssertLessThan(
            collapsedUsedHeight,
            expandedUsedHeight - 100,
            "Collapsing Section 1 via real iOSFoldLayoutManagerDelegate must visibly shrink layout height."
        )

        // Collapsed header exposes hittable ellipsis pill
        let collapsedControl = try XCTUnwrap(textView.visibleFoldControls().first(where: { $0.startLine == 1 }))
        let pillRect = try XCTUnwrap(collapsedControl.ellipsisPillRect)
        XCTAssertEqual(textView.hitTestFoldControl(at: CGPoint(x: pillRect.midX, y: pillRect.midY)), 1)

        // Unfold via real callback restores full layout height
        textView.onToggleFoldLine?(1)
        XCTAssertFalse(controller.collapsedFoldLines.contains(1))
        textView.layoutManager.ensureLayout(for: textView.textContainer)
        XCTAssertEqual(textView.layoutManager.usedRect(for: textView.textContainer).height, expandedUsedHeight, accuracy: 2.0)
    }

    func testMixedNativeTypingProgrammaticEditsAndReplaceAllUndo() {
        let hostView = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first?.rootViewController?.view

        var boundText = "# Notes\n\nalpha one\nalpha two\n"
        let controller = iOSEditorSessionController()
        let editorView = iOSMarkdownEditorView(
            text: Binding(get: { boundText }, set: { boundText = $0 }),
            isSyntaxHighlightingEnabled: false,
            showsKeyboardAccessoryToolbar: false,
            controller: controller
        )
        let coordinator = editorView.makeCoordinator()
        let textView = AntiMarkiOSTextView.makeTextKit1()
        textView.frame = CGRect(x: 0, y: 0, width: 360, height: 300)
        textView.delegate = coordinator
        textView.layoutManager.delegate = coordinator.foldLayoutDelegate
        textView.text = boundText
        hostView?.addSubview(textView)
        defer { textView.removeFromSuperview() }

        controller.textView = textView
        coordinator.textView = textView
        coordinator.bindControllerSync()
        controller.updateMetadata(for: boundText)

        // 1. Native typing edit via UITextView
        textView.becomeFirstResponder()
        textView.selectedRange = NSRange(location: (boundText as NSString).length, length: 0)
        textView.insertText("alpha three")
        coordinator.textViewDidChange(textView)
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        let afterNativeTyping = boundText
        XCTAssertTrue(afterNativeTyping.hasSuffix("alpha three"))

        // 2. Programmatic formatting edit (Bold on "one")
        textView.selectedRange = (boundText as NSString).range(of: "one")
        controller.applyFormatting(.bold, documentText: &boundText)
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        let afterBold = boundText
        XCTAssertTrue(afterBold.contains("alpha **one**"))

        // 3. Programmatic Replace-All edit (replace all 3 "alpha" -> "beta")
        controller.searchPattern = "alpha"
        controller.replaceTemplate = "beta"
        controller.isRegexSearch = false
        controller.isCaseSensitiveSearch = false
        controller.refreshSearchMatches(selectFirstIfNeeded: false, explicitSource: boundText)
        XCTAssertEqual(controller.searchMatches.count, 3)
        controller.performReplaceAll(documentText: &boundText)
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        let afterReplaceAll = boundText
        XCTAssertFalse(afterReplaceAll.contains("alpha"))
        XCTAssertEqual(afterReplaceAll.components(separatedBy: "beta").count - 1, 3)

        // 4. First Undo must atomically revert Replace-All back to `afterBold`
        controller.undo()
        XCTAssertEqual(boundText, afterBold, "Undo after Replace-All must restore all replaced occurrences in one atomic step.")

        // 5. Second Undo must revert programmatic Bold back to `afterNativeTyping`
        controller.undo()
        XCTAssertEqual(boundText, afterNativeTyping, "Second Undo must revert programmatic Bold while preserving native typed text.")

        // 6. Third Undo must revert native typing back to initial text
        controller.undo()
        XCTAssertEqual(boundText, "# Notes\n\nalpha one\nalpha two\n", "Third Undo must cleanly revert native typing.")

        // 7. Full Redo chain restores every edit step in exact order
        controller.redo()
        XCTAssertEqual(boundText, afterNativeTyping)
        controller.redo()
        XCTAssertEqual(boundText, afterBold)
        controller.redo()
        XCTAssertEqual(boundText, afterReplaceAll)
    }

    // MARK: - Cold-Start Lifecycle & Windowed-Mode Regression Tests (CS-03, CS-04, CS-05)

    /// CS-03 & QA-V20-M3-17: `AntiMarkiOSAppDelegate.resolvedSceneConfiguration` must clone and preserve
    /// SwiftUI `DocumentGroup`'s incoming `UISceneConfiguration` metadata (including a non-nil `name`,
    /// `role`, `sceneClass`, `storyboard`) rather than discarding it for `UISceneConfiguration(name: nil, ...)`,
    /// and `iOSActiveSceneActionsRegistry` must coalesce `UIMenuSystem.main.setNeedsRebuild()` asynchronously
    /// onto the next main-actor turn.
    func testColdStartSceneConfigurationPreservationAndCoalescedMenuRebuild() async {
        final class CustomDocumentWindowScene: UIWindowScene {}
        final class NamedDocumentSceneConfiguration: UISceneConfiguration {
            private let preservedName: String

            init(preservedName: String, sessionRole: UISceneSession.Role) {
                self.preservedName = preservedName
                super.init(name: nil, sessionRole: sessionRole)
            }

            @available(*, unavailable)
            required init?(coder: NSCoder) {
                fatalError("init(coder:) has not been implemented")
            }

            override var name: String? { preservedName }

            override func copy(with zone: NSZone? = nil) -> Any {
                let cloned = NamedDocumentSceneConfiguration(preservedName: preservedName, sessionRole: role)
                cloned.sceneClass = sceneClass
                cloned.delegateClass = delegateClass
                cloned.storyboard = storyboard
                return cloned
            }
        }

        let expectedConfigName = "_SwiftUIDocumentSceneConfiguration"
        let baseConfig = NamedDocumentSceneConfiguration(
            preservedName: expectedConfigName,
            sessionRole: .windowApplication
        )
        baseConfig.sceneClass = CustomDocumentWindowScene.self
        XCTAssertEqual(baseConfig.name, expectedConfigName, "Test fixture must carry a non-nil UISceneConfiguration name.")

        let resolved = AntiMarkiOSAppDelegate.resolvedSceneConfiguration(
            from: baseConfig,
            role: .windowApplication
        )
        XCTAssertFalse(resolved === baseConfig, "resolvedSceneConfiguration must copy rather than mutate in place.")
        XCTAssertNotNil(resolved.name, "resolvedSceneConfiguration must preserve a non-nil DocumentGroup scene configuration name.")
        XCTAssertEqual(resolved.name, expectedConfigName)
        XCTAssertEqual(resolved.role, .windowApplication)
        XCTAssertTrue(
            resolved.sceneClass === CustomDocumentWindowScene.self,
            "configurationForConnecting must preserve incoming SwiftUI DocumentGroup UISceneConfiguration properties instead of creating a blank configuration."
        )
        XCTAssertTrue(resolved.delegateClass === AntiMarkiOSSceneDelegate.self)

        let registry = iOSActiveSceneActionsRegistry.shared
        registry.resetForTesting()
        defer { registry.resetForTesting() }

        let id1 = UUID()
        let id2 = UUID()
        let actions1 = iOSActiveEditorActions()
        let actions2 = iOSActiveEditorActions()

        // Back-to-back registrations in the same run-loop turn update `activeActions` immediately,
        // NEVER synchronously invoke UIMenuSystem rebuild mid-mount (`completedMenuRebuildCount == 0`),
        // and coalesce into a single scheduled rebuild task.
        registry.register(id: id1, actions: actions1)
        registry.register(id: id2, actions: actions2)
        XCTAssertTrue(registry.activeActions === actions2)
        XCTAssertEqual(
            registry.completedMenuRebuildCount,
            0,
            "UIMenuSystem rebuild must be deferred off the synchronous cold-start onAppear call stack."
        )
        XCTAssertEqual(
            registry.scheduledMenuRebuildCount,
            1,
            "Back-to-back scene action registrations in one turn must coalesce into a single menu rebuild."
        )

        // Yield to let the coalesced `@MainActor` rebuild task run cleanly
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(registry.completedMenuRebuildCount, 1)

        registry.unregister(id: id2)
        XCTAssertTrue(registry.activeActions === actions1)
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(registry.completedMenuRebuildCount, 2)
    }

    /// CS-04: `iOSShareHandoffCoordinator.waitForForegroundSceneReady` must hold off opening a cold-start
    /// shared document while `UIWindowScene` is still `.unattached` / `.foregroundInactive`, proceed as soon
    /// as the scene becomes `.foregroundActive` with a laid-out window, and bound timeout cleanly;
    /// `MarkdownDocument.readableContentTypes` must explicitly include `de.antimark.mdc` & `de.antimark.prompt`.
    func testColdStartForegroundSceneReadinessGateAndExplicitDocumentUTTypes() async {
        // 1. Explicit `.mdc` / `.prompt` UTType coverage for cold-start Files.app open-in-place
        let readable = MarkdownDocument.readableContentTypes
        let readableIdentifiers = Set(readable.map(\.identifier))
        XCTAssertTrue(
            readableIdentifiers.contains("net.daringfireball.markdown"),
            "readableContentTypes must contain net.daringfireball.markdown (got: \(readableIdentifiers))"
        )
        XCTAssertTrue(
            readableIdentifiers.contains("de.antimark.mdc"),
            "readableContentTypes must explicitly contain importedAs UTI de.antimark.mdc for Files.app cold start"
        )
        XCTAssertTrue(
            readableIdentifiers.contains("de.antimark.prompt"),
            "readableContentTypes must explicitly contain importedAs UTI de.antimark.prompt for Files.app cold start"
        )

        // 2. Readiness gate waits across inactive polls until scene reaches `.foregroundActive`
        let coordinator = iOSShareHandoffCoordinator.shared
        var pollCount = 0
        var sceneBecameReady = false
        let becameReady = await coordinator.waitForForegroundSceneReady(
            timeoutSeconds: 0.5,
            pollIntervalMilliseconds: 10
        ) {
            pollCount += 1
            if pollCount >= 4 {
                sceneBecameReady = true
            }
            return sceneBecameReady
        }
        XCTAssertTrue(becameReady, "Readiness gate must return true once the window scene becomes active.")
        XCTAssertGreaterThanOrEqual(pollCount, 4, "Readiness gate must wait while scene is still inactive on cold launch.")

        // 3. Negative assertion: bounded timeout never deadlocks if scene stays backgrounded
        var timeoutPolls = 0
        let timedOutResult = await coordinator.waitForForegroundSceneReady(
            timeoutSeconds: 0.05,
            pollIntervalMilliseconds: 10
        ) {
            timeoutPolls += 1
            return false
        }
        XCTAssertFalse(timedOutResult, "Readiness gate must return false cleanly after timeout instead of hanging.")
        XCTAssertGreaterThanOrEqual(timeoutPolls, 2)
    }

    /// RD-CS-SHARE-04/05: After `didPickDocumentsAt`, the coordinator must wait until the editor stays
    /// mounted through the DocumentManager settle window. A cold-start teardown must trigger exactly
    /// one reopen; a stable mount must not reopen; a second teardown must fail closed without looping.
    func testColdStartShareEditorMustRemainMountedAndRetryOnceAfterTeardown() async {
        let coordinator = iOSShareHandoffCoordinator.shared
        coordinator.resetDocumentEditorMountStateForTesting()
        let targetURL = URL(fileURLWithPath: "/tmp/SharedFromSheet.md")
        coordinator.beginAwaitingDocumentEditorMount(for: targetURL)

        // RD-CS-SHARE-04: mounted editor that survives the settle window is accepted.
        coordinator.noteDocumentEditorAppeared(fileURL: targetURL)
        let stayedMounted = await coordinator.waitForStableDocumentEditorMount(
            timeoutSeconds: 0.3,
            settleSeconds: 0.08,
            pollIntervalMilliseconds: 10
        )
        XCTAssertTrue(stayedMounted, "A mounted editor that survives the settle window must be treated as a successful open.")

        // Negative: editor appears, then tears down during settle (hardware cold-start share).
        coordinator.resetDocumentEditorMountStateForTesting()
        coordinator.beginAwaitingDocumentEditorMount(for: targetURL)
        coordinator.noteDocumentEditorAppeared(fileURL: targetURL)
        let teardownGeneration = coordinator.documentEditorMountGeneration
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(30))
            if coordinator.documentEditorMountGeneration == teardownGeneration {
                coordinator.noteDocumentEditorDisappeared(fileURL: targetURL)
            }
        }
        let tornDown = await coordinator.waitForStableDocumentEditorMount(
            timeoutSeconds: 0.3,
            settleSeconds: 0.12,
            pollIntervalMilliseconds: 10
        )
        XCTAssertFalse(tornDown, "An editor that disappears during the DocumentManager settle window must not count as opened.")

        // Negative: editor never mounts.
        coordinator.resetDocumentEditorMountStateForTesting()
        coordinator.beginAwaitingDocumentEditorMount(for: targetURL)
        let neverMounted = await coordinator.waitForStableDocumentEditorMount(
            timeoutSeconds: 0.08,
            settleSeconds: 0.05,
            pollIntervalMilliseconds: 10
        )
        XCTAssertFalse(neverMounted, "Open must fail closed if the editor never mounts.")

        // RD-CS-SHARE-05: first present tears down, recovery remounts, exactly two present calls.
        coordinator.resetDocumentEditorMountStateForTesting()
        coordinator.beginAwaitingDocumentEditorMount(for: targetURL)
        var presentCount = 0
        var recoverCount = 0
        let recovered = await coordinator.ensureDocumentEditorRemainsMounted(
            timeoutSeconds: 0.25,
            settleSeconds: 0.08,
            pollIntervalMilliseconds: 10,
            present: {
                presentCount += 1
                coordinator.noteDocumentEditorAppeared(fileURL: targetURL)
                if presentCount == 1 {
                    let generation = coordinator.documentEditorMountGeneration
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(20))
                        if coordinator.documentEditorMountGeneration == generation {
                            coordinator.noteDocumentEditorDisappeared(fileURL: targetURL)
                        }
                    }
                }
                return true
            },
            recoverBrowser: {
                recoverCount += 1
            }
        )
        XCTAssertTrue(recovered, "A single cold-start teardown must recover by reopening once the browser is stable.")
        XCTAssertEqual(presentCount, 2, "Recovery must reopen exactly once after the first teardown.")
        XCTAssertEqual(recoverCount, 1, "Browser recovery must run exactly once before the retry.")

        // RD-CS-SHARE-03: stable first mount must not reopen.
        coordinator.resetDocumentEditorMountStateForTesting()
        coordinator.beginAwaitingDocumentEditorMount(for: targetURL)
        presentCount = 0
        recoverCount = 0
        let stableOpen = await coordinator.ensureDocumentEditorRemainsMounted(
            timeoutSeconds: 0.25,
            settleSeconds: 0.08,
            pollIntervalMilliseconds: 10,
            present: {
                presentCount += 1
                coordinator.noteDocumentEditorAppeared(fileURL: targetURL)
                return true
            },
            recoverBrowser: {
                recoverCount += 1
            }
        )
        XCTAssertTrue(stableOpen)
        XCTAssertEqual(presentCount, 1, "Warm-start / stable open must not reopen the document.")
        XCTAssertEqual(recoverCount, 0, "Stable open must not pop back to the document browser.")

        // Negative: second teardown fails closed and does not loop.
        coordinator.resetDocumentEditorMountStateForTesting()
        coordinator.beginAwaitingDocumentEditorMount(for: targetURL)
        presentCount = 0
        recoverCount = 0
        let failedClosed = await coordinator.ensureDocumentEditorRemainsMounted(
            timeoutSeconds: 0.2,
            settleSeconds: 0.08,
            pollIntervalMilliseconds: 10,
            present: {
                presentCount += 1
                coordinator.noteDocumentEditorAppeared(fileURL: targetURL)
                let generation = coordinator.documentEditorMountGeneration
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(20))
                    if coordinator.documentEditorMountGeneration == generation {
                        coordinator.noteDocumentEditorDisappeared(fileURL: targetURL)
                    }
                }
                return true
            },
            recoverBrowser: {
                recoverCount += 1
            }
        )
        XCTAssertFalse(failedClosed, "A second teardown must fail closed instead of reporting opened=true.")
        XCTAssertEqual(presentCount, 2, "Failed recovery must stop after the single retry.")
        XCTAssertEqual(recoverCount, 1, "Failed recovery must not keep recovering the browser.")
        coordinator.resetDocumentEditorMountStateForTesting()
    }

    /// QA-V20-M3-24: A second open iPadOS window must not keep the settle probe true after the
    /// target shared document unmounts.
    func testDocumentEditorMountTrackingIsScopedToTargetFileURL() async {
        let coordinator = iOSShareHandoffCoordinator.shared
        coordinator.resetDocumentEditorMountStateForTesting()

        let targetURL = URL(fileURLWithPath: "/tmp/SharedFromSheet.md")
        let otherWindowURL = URL(fileURLWithPath: "/tmp/AlreadyOpen.md")
        coordinator.noteDocumentEditorAppeared(fileURL: otherWindowURL)
        coordinator.beginAwaitingDocumentEditorMount(for: targetURL)
        coordinator.noteDocumentEditorAppeared(fileURL: targetURL)

        XCTAssertTrue(coordinator.isDocumentEditorMounted(for: targetURL))
        XCTAssertTrue(coordinator.isDocumentEditorMounted(for: otherWindowURL))
        XCTAssertTrue(coordinator.isAwaitingDocumentEditorMounted)

        coordinator.noteDocumentEditorDisappeared(fileURL: targetURL)
        XCTAssertFalse(
            coordinator.isDocumentEditorMounted(for: targetURL),
            "Target document unmount must clear only that file URL."
        )
        XCTAssertTrue(
            coordinator.isDocumentEditorMounted(for: otherWindowURL),
            "A second open window must keep its own mount count."
        )
        XCTAssertFalse(
            coordinator.isAwaitingDocumentEditorMounted,
            "Settle tracking must follow the target file URL, not any other open editor."
        )

        let targetTornDownWhileOtherWindowOpen = await coordinator.waitForStableDocumentEditorMount(
            timeoutSeconds: 0.08,
            settleSeconds: 0.05,
            pollIntervalMilliseconds: 10
        )
        XCTAssertFalse(
            targetTornDownWhileOtherWindowOpen,
            "An open second window must not make a torn-down target document look stably mounted."
        )
        coordinator.resetDocumentEditorMountStateForTesting()
    }

    /// CS-05: `AntiMarkiOSTextView` mounted at `1×1` during iPadOS Windowed-Mode cold-start geometry
    /// initialization must immediately re-layout TextKit 1 glyphs and fold overlay upon resizing to real window bounds.
    func testColdStartWindowedModeTinyToFullBoundsTransitionRefreshesTextKitLayout() throws {
        let source = """
        ---
        mode: windowed-cold-start
        ---
        # Windowed Mode Heading

        Paragraph with long enough text to verify full-width TextKit 1 container expansion after a 1x1 cold-start mount.

        ## Second Foldable Section
        - [ ] Checklist item inside foldable body
        """
        var boundText = source
        let controller = iOSEditorSessionController()
        let editorView = iOSMarkdownEditorView(
            text: Binding(get: { boundText }, set: { boundText = $0 }),
            isSyntaxHighlightingEnabled: true,
            showsKeyboardAccessoryToolbar: false,
            controller: controller
        )
        let coordinator = editorView.makeCoordinator()
        let textView = AntiMarkiOSTextView.makeTextKit1()
        // Simulate initial 1x1 cold-start frame before iPadOS floating window settles
        textView.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
        textView.textContainerInset = UIEdgeInsets(top: 18, left: 32, bottom: 32, right: 16)
        textView.font = UIFont.monospacedSystemFont(ofSize: iOSSyntaxHighlightApplier.baseFontSize, weight: .regular)
        textView.delegate = coordinator
        textView.layoutManager.delegate = coordinator.foldLayoutDelegate
        textView.text = source

        controller.textView = textView
        coordinator.textView = textView
        coordinator.bindControllerSync()
        controller.updateMetadata(for: source)
        coordinator.applyHighlights(to: textView)
        coordinator.applyFoldState(to: textView)
        textView.setNeedsLayout()
        textView.layoutIfNeeded()

        // Transition to realistic iPadOS floating window pane dimensions (460 x 680)
        textView.frame = CGRect(x: 0, y: 0, width: 460, height: 680)
        textView.setNeedsLayout()
        textView.layoutIfNeeded()

        let usedRect = textView.layoutManager.usedRect(for: textView.textContainer)
        XCTAssertGreaterThan(
            usedRect.width,
            250,
            "TextKit 1 usedRect width must expand immediately after 1x1 -> 460x680 cold-start resize (got \(usedRect.width))."
        )
        XCTAssertEqual(textView.foldOverlayView.frame.width, 460, accuracy: 1.5)
        XCTAssertEqual(textView.foldOverlayView.frame.height, 680, accuracy: 1.5)
        XCTAssertFalse(
            textView.visibleFoldControls().isEmpty,
            "Fold gutter chevrons must be visible immediately after cold-start bounds transition."
        )
    }

    // MARK: - V2.0 M3 Real-Device UX Hardening (UX-01, UX-02, UX-04)

    /// UX-01: Heading H1, H2, and H3 formatting commands exposed in the toolbar Headings submenu must apply
    /// exact `# `, `## `, and `### ` prefixes cleanly and remain fully reversible via Undo.
    func testHeadingLevelsH1H2H3FormattingAndUndo() {
        let controller = iOSEditorSessionController()
        let hostView = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first?.rootViewController?.view
        let textView = AntiMarkiOSTextView.makeTextKit1()
        hostView?.addSubview(textView)
        defer { textView.removeFromSuperview() }

        let initial = "Abschnitt Eins\nZweite Zeile"
        var text = initial
        textView.text = text
        textView.selectedRange = NSRange(location: 4, length: 0)
        controller.textView = textView
        controller.onExternalTextSync = { updated in text = updated }

        controller.applyFormatting(.heading1, documentText: &text)
        XCTAssertEqual(text, "# Abschnitt Eins\nZweite Zeile")

        controller.applyFormatting(.heading2, documentText: &text)
        XCTAssertEqual(text, "## Abschnitt Eins\nZweite Zeile")

        controller.applyFormatting(.heading3, documentText: &text)
        XCTAssertEqual(text, "### Abschnitt Eins\nZweite Zeile")

        // Undo step-by-step restores exact original bytes
        controller.undo()
        XCTAssertEqual(text, "## Abschnitt Eins\nZweite Zeile")
        controller.undo()
        XCTAssertEqual(text, "# Abschnitt Eins\nZweite Zeile")
        controller.undo()
        XCTAssertEqual(text, initial)
    }

    /// UX-02: Every curated `iOSRegexRecipe` must activate `.*`, populate valid ICU regex patterns (and open
    /// the Replace row for replace recipes), match realistic Markdown, and NEVER mutate document text on selection.
    func testRegexRecipesPopulateFieldsWithoutMutatingDocumentText() {
        let controller = iOSEditorSessionController()
        let hostView = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first?.rootViewController?.view
        let textView = AntiMarkiOSTextView.makeTextKit1()
        hostView?.addSubview(textView)
        defer { textView.removeFromSuperview() }

        let originalText = """
        # Titel

        Absatz mit Leerzeichen am Ende   



        - Einfacher Punkt
        - [ ] Offene Aufgabe
        [AntiMark](https://example.com)
        <instructions>
        Nutze präzise Tests.
        </instructions>
        """
        var boundText = originalText
        textView.text = boundText
        controller.textView = textView
        controller.onExternalTextSync = { updated in boundText = updated }

        XCTAssertGreaterThanOrEqual(iOSRegexRecipe.all.count, 5, "Must offer curated regex recipes.")
        XCTAssertEqual(Set(iOSRegexRecipe.all.map(\.id)).count, iOSRegexRecipe.all.count, "Recipe IDs must be unique.")

        for recipe in iOSRegexRecipe.all {
            controller.isRegexSearch = false
            controller.isReplaceRowVisible = false
            controller.searchPattern = ""
            controller.replaceTemplate = ""

            controller.applyRegexRecipe(recipe, explicitSource: boundText)

            XCTAssertTrue(controller.isRegexSearch, "Recipe '\(recipe.id)' must enable regex mode.")
            XCTAssertEqual(controller.searchPattern, recipe.findPattern, "Recipe '\(recipe.id)' must populate searchPattern.")
            XCTAssertNil(controller.searchRegexError, "Recipe '\(recipe.id)' must compile as valid ICU regex.")
            XCTAssertFalse(controller.searchMatches.isEmpty, "Recipe '\(recipe.id)' must find matches in realistic Markdown.")
            if let expectedReplacement = recipe.replacePattern {
                XCTAssertTrue(controller.isReplaceRowVisible, "Replace recipe '\(recipe.id)' must open the Replace row.")
                XCTAssertEqual(controller.replaceTemplate, expectedReplacement)
            } else {
                XCTAssertFalse(controller.isReplaceRowVisible, "Find-only recipe '\(recipe.id)' must not force Replace row open.")
            }

            // HARD INVARIANT: Selecting a recipe must NEVER mutate document text (0 bytes changed).
            XCTAssertEqual(boundText, originalText, "Selecting recipe '\(recipe.id)' must never alter document text.")
            XCTAssertEqual(textView.text, originalText, "Selecting recipe '\(recipe.id)' must never alter UITextView text.")
        }

        // Explicitly executing Replace All on duplicate blank lines mutates text and stays atomically undoable
        let blankLinesRecipe = iOSRegexRecipe.all.first { $0.id == "duplicateBlankLines" }!
        controller.applyRegexRecipe(blankLinesRecipe, explicitSource: boundText)
        controller.performReplaceAll(documentText: &boundText)
        XCTAssertFalse(boundText.contains("\n\n\n"), "Replace All with duplicateBlankLines recipe must collapse 3+ newlines.")
        XCTAssertTrue(boundText.contains("\n\n"))

        controller.undo()
        XCTAssertEqual(boundText, originalText, "Single Undo after Replace All must restore original document text byte-identically.")
    }

    /// UX-04: Offline bilingual Help catalog must maintain full DE/EN chapter parity, zero key leaks,
    /// explicit iPadOS 26+ `Globe + M` top menu bar guidance, and register `help.open` (`⌘?`) uniquely.
    func testBilingualInAppHelpCatalogAndShortcutParity() {
        let deChapters = iOSHelpContentCatalog.chapters(for: .german)
        let enChapters = iOSHelpContentCatalog.chapters(for: .english)

        XCTAssertEqual(deChapters.count, 5)
        XCTAssertEqual(deChapters.map(\.id), enChapters.map(\.id), "DE and EN help chapters must have identical IDs and ordering.")

        for (de, en) in zip(deChapters, enChapters) {
            XCTAssertFalse(de.title.isEmpty)
            XCTAssertFalse(en.title.isEmpty)
            XCTAssertFalse(de.summary.isEmpty)
            XCTAssertFalse(en.summary.isEmpty)
            XCTAssertFalse(de.sections.isEmpty)
            XCTAssertFalse(en.sections.isEmpty)
            XCTAssertNotNil(UIImage(systemName: de.systemImage), "Help chapter '\(de.id)' must use a valid SF Symbol.")
        }

        let deShortcutChapter = deChapters.first { $0.id == "ipad-shortcuts" }
        let enShortcutChapter = enChapters.first { $0.id == "ipad-shortcuts" }
        let deBullets = deShortcutChapter?.sections.flatMap(\.bullets).joined(separator: " ") ?? ""
        let enBullets = enShortcutChapter?.sections.flatMap(\.bullets).joined(separator: " ") ?? ""
        XCTAssertTrue(deBullets.contains("Globe + M"), "DE Help must document iPadOS 26+ Globe + M menu bar access.")
        XCTAssertTrue(enBullets.contains("Globe + M"), "EN Help must document iPadOS 26+ Globe + M menu bar access.")

        XCTAssertTrue(
            iOSKeyboardShortcutCatalog.all.contains(where: { $0.id == "help.open" && $0.key == "?" && $0.modifiers == "cmd" }),
            "Shortcut catalog must include Help menu command (⌘?)."
        )
    }
}
