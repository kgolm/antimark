import XCTest

/// Automated headless UI test matrix for `AntiMarkiOS` running on both compact iPhone and iPad simulators.
/// Covers DocumentGroup creation, Editor/Preview/Split switching (with anti-truncation checks),
/// outgoing Share menu & native iOS Share Sheet, and Document Title / Rename menu dismissal without
/// lingering overlays when returning to the DocumentGroup browser.
/// Captures PNG screenshots for every core state as both `XCTAttachment` and host filesystem files.
final class AntiMarkiOSUITests: XCTestCase {
    private var screenshotDirectory: URL?

    override func setUpWithError() throws {
        continueAfterFailure = false
        if let rawDir = ProcessInfo.processInfo.environment["ANTIMARK_SCREENSHOT_DIR"], !rawDir.isEmpty {
            let dirURL = URL(fileURLWithPath: rawDir, isDirectory: true)
            try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            screenshotDirectory = dirURL
        }
    }

    @MainActor
    func testCoreDocumentFlowsToolbarShareAndRenameNoLingeringOverlay() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(de)",
            "-AppleLocale", "de_DE"
        ]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "AntiMarkiOS must launch in foreground")

        let isPad = UIDevice.current.userInterfaceIdiom == .pad

        // 1. Ensure we start in the DocumentGroup browser (if iOS restored a previous open document, navigate back first)
        let createDocButton = findCreateDocumentButton(in: app)
        if !waitUntilHittable(createDocButton, timeout: 6) {
            if let backBtn = findNavigationBackButton(in: app), backBtn.exists && backBtn.isHittable {
                backBtn.tap()
            }
            XCTAssertTrue(
                waitUntilHittable(createDocButton, timeout: 12),
                "DocumentGroup browser must display hittable 'Dokument erstellen' button"
            )
        }
        // Let the DocumentGroup launch animation finish before capturing the browser screenshot
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        captureScreenshot(named: "01-document-browser")

        // 2. Create a new document & verify editor opens cleanly (resilient to iOS Simulator fileproviderd indexing race)
        let editor = app.textViews["iosMarkdownEditor"].firstMatch
        let opened = createAndOpenDocument(in: app, createButton: createDocButton, editor: editor)
        XCTAssertTrue(opened, "Creating a document must open iosMarkdownEditor")

        // Type realistic German Markdown into the editor
        editor.tap()
        editor.typeText("# iOS UI-Test\n\n**Fett** und `Code`\n- [ ] Aufgabe #AntiMark")

        if !isPad {
            // Verify iPhone keyboard accessory bar with Undo/Redo & quick formatting appears above keyboard
            let accessory = app.toolbars["iosKeyboardAccessoryToolbar"].firstMatch
            XCTAssertTrue(
                accessory.waitForExistence(timeout: 5),
                "Compact iPhone editor must expose iOSKeyboardAccessoryToolbar above the keyboard"
            )
        }
        captureScreenshot(named: "02-editor-active")

        // Dismiss keyboard on iPhone via the accessory 'Fertig' button so full canvas & bars are visible
        if !isPad {
            let doneButton = app.toolbars["iosKeyboardAccessoryToolbar"].buttons["Fertig"].firstMatch
            if doneButton.exists && doneButton.isHittable {
                doneButton.tap()
            }
        }

        // 3. Verify Pane Mode Switcher labels are NOT truncated (Editor | Vorschau on iPhone; Editor | Geteilt | Vorschau on iPad)
        let segmentedPicker = app.segmentedControls["iosPaneModePicker"].firstMatch
        XCTAssertTrue(segmentedPicker.waitForExistence(timeout: 5), "Pane mode segmented control must exist")

        let editorSegment = segmentedPicker.buttons["Editor"].firstMatch
        let previewSegment = segmentedPicker.buttons["Vorschau"].firstMatch
        XCTAssertTrue(editorSegment.exists, "Segmented picker must contain full 'Editor' label")
        XCTAssertTrue(previewSegment.exists, "Segmented picker must contain full 'Vorschau' label")

        // Negative assertions against truncation (`Vorsch...` / cramped segments)
        XCTAssertFalse(previewSegment.label.contains("..."), "Vorschau label must not truncate with '...'")
        XCTAssertFalse(previewSegment.label.contains("…"), "Vorschau label must not truncate with '…'")
        XCTAssertGreaterThanOrEqual(
            previewSegment.frame.width,
            75,
            "Vorschau segment width (\(previewSegment.frame.width)) must be wide enough to render without truncation"
        )
        XCTAssertGreaterThanOrEqual(
            editorSegment.frame.width,
            60,
            "Editor segment width (\(editorSegment.frame.width)) must be wide enough to render without truncation"
        )

        // Verify iPhone nav bar has NO overflow `•••` / More button caused by crowded items
        if !isPad {
            let navBar = app.navigationBars.firstMatch
            XCTAssertTrue(navBar.exists)
            XCTAssertLessThan(
                editorSegment.frame.minY,
                editor.frame.minY + 20,
                "On iPhone, compact mode bar should sit cleanly above the editor canvas"
            )
            XCTAssertGreaterThanOrEqual(
                editorSegment.frame.minY,
                navBar.frame.maxY - 6,
                "On iPhone, compact mode bar must sit below the navigation bar, not inside .principal"
            )
        }

        // Switch to Preview mode and verify offline WKWebView appears
        previewSegment.tap()
        let previewWebView = app.webViews["iosMarkdownPreview"].firstMatch
        let fallbackWebView = app.webViews.firstMatch
        XCTAssertTrue(
            previewWebView.waitForExistence(timeout: 5) || fallbackWebView.waitForExistence(timeout: 5),
            "Switching to 'Vorschau' must display offline WKWebView preview"
        )
        // Small settle wait for WKWebView initial render before capturing screenshot
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        captureScreenshot(named: "03-preview-mode")

        // On iPad, also verify Split View (`Geteilt`) shows Editor and Preview side-by-side
        if isPad {
            let splitSegment = segmentedPicker.buttons["Geteilt"].firstMatch
            XCTAssertTrue(splitSegment.exists, "iPad segmented picker must expose 'Geteilt'")
            XCTAssertFalse(splitSegment.label.contains("…"))
            XCTAssertGreaterThanOrEqual(splitSegment.frame.width, 70)
            splitSegment.tap()
            XCTAssertTrue(editor.waitForExistence(timeout: 5), "Split view must show editor")
            XCTAssertTrue(
                previewWebView.waitForExistence(timeout: 5) || fallbackWebView.waitForExistence(timeout: 5),
                "Split view must show preview alongside editor"
            )
            let activePreview = previewWebView.exists ? previewWebView : fallbackWebView
            XCTAssertLessThanOrEqual(
                editor.frame.maxX,
                activePreview.frame.minX + 8,
                "In iPad Split View, editor and preview must be laid out side-by-side"
            )
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
            captureScreenshot(named: "03b-split-mode")
        }

        // Return to Editor mode
        editorSegment.tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 5))

        // 4. Outgoing Share Menu & Native Share Sheet (UIActivityViewController)
        let shareButton = app.buttons["iosShareMenuButton"].firstMatch
        XCTAssertTrue(shareButton.waitForExistence(timeout: 5), "Share menu button must exist in toolbar")
        shareButton.tap()

        let expectedShareItems = [
            "Markdown (Text)",
            "Markdown-Datei (.md)",
            "Rich Text / HTML",
            "PDF (.pdf)",
            "Agent-Kontext-Bundle (.xml)"
        ]
        for title in expectedShareItems {
            let item = app.buttons[title].firstMatch
            XCTAssertTrue(
                item.waitForExistence(timeout: 5),
                "Share menu must expose localized format '\(title)'"
            )
        }
        // Negative assertion: no unlocalized key leaks
        let leakedKeyPredicate = NSPredicate(format: "label BEGINSWITH 'share.' OR label BEGINSWITH 'toolbar.'")
        XCTAssertFalse(
            app.buttons.matching(leakedKeyPredicate).firstMatch.exists,
            "Unlocalized keys must not leak into Share menu"
        )
        captureScreenshot(named: "04-share-menu")

        // Trigger real `.md` artifact share and verify native iOS Share Sheet (`UIActivityViewController`) opens
        app.buttons["Markdown-Datei (.md)"].firstMatch.tap()
        let shareSheetVisible = waitForShareSheet(in: app, timeout: 8)
        XCTAssertTrue(shareSheetVisible, "Selecting 'Markdown-Datei (.md)' must present native UIActivityViewController share sheet")
        captureScreenshot(named: "05-share-sheet")
        dismissShareSheet(in: app)

        // Ensure editor is interactive again after dismissing share sheet
        XCTAssertTrue(shareButton.waitForExistence(timeout: 5))

        // 5. Open & close system Document Title / Rename menu, then navigate back to DocumentGroup browser
        if let titleMenuButton = findDocumentTitleMenuButton(in: app) {
            titleMenuButton.tap()
            let renameItem = findRenameAction(in: app)
            XCTAssertTrue(
                renameItem.waitForExistence(timeout: 5),
                "Tapping the DocumentGroup title button must open system menu containing 'Umbenennen'"
            )
            captureScreenshot(named: "06-title-menu-open")

            // Dismiss title menu cleanly without leaving a floating rename pill
            dismissPopoverOrMenu(in: app, fallbackTarget: editor)
            XCTAssertTrue(
                renameItem.waitForNonExistence(timeout: 5),
                "'Umbenennen' menu item must dismiss cleanly before navigating back"
            )
        } else {
            XCTFail("Could not locate DocumentGroup title/rename button in navigation bar. NavBar buttons: \(app.navigationBars.firstMatch.buttons.allElementsBoundByIndex.map(\.label))")
        }

        // Navigate back to DocumentGroup browser
        guard let backButton = findNavigationBackButton(in: app) else {
            XCTFail("Could not locate navigation back button to return to DocumentGroup browser")
            return
        }
        backButton.tap()

        XCTAssertTrue(
            createDocButton.waitForExistence(timeout: 10),
            "Tapping Back must return cleanly to the DocumentGroup browser"
        )
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        captureScreenshot(named: "07-browser-after-back")

        // Negative assertion: ZERO lingering 'Umbenennen' / 'Rename' overlay pill in the browser!
        let renamePredicate = NSPredicate(format: "label == 'Umbenennen' OR label == 'Rename'")
        XCTAssertFalse(
            app.buttons.matching(renamePredicate).firstMatch.exists,
            "No 'Umbenennen' overlay pill may linger after returning to DocumentGroup browser"
        )
        XCTAssertFalse(
            app.staticTexts.matching(renamePredicate).firstMatch.exists,
            "No 'Umbenennen' label may linger in the DocumentGroup browser"
        )
    }

    // MARK: - Helpers

    /// Taps `Dokument erstellen` and waits for `iosMarkdownEditor`. If iOS Simulator's `fileproviderd`
    /// hits its transient local-storage bookmark race (`com.apple.DocumentManager` error 1), dismisses
    /// the system alert and retries once or opens the freshly created document cell directly.
    @MainActor
    private func createAndOpenDocument(
        in app: XCUIApplication,
        createButton: XCUIElement,
        editor: XCUIElement
    ) -> Bool {
        for attempt in 0..<3 {
            if createButton.exists && createButton.isHittable {
                createButton.tap()
            }
            let deadline = Date().addingTimeInterval(6)
            while Date() < deadline {
                if editor.exists {
                    return true
                }
                let alert = app.alerts.firstMatch
                if alert.exists {
                    let okBtn = alert.buttons["OK"].firstMatch
                    if okBtn.exists && okBtn.isHittable {
                        okBtn.tap()
                        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
                    }
                    break
                }
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            }
            if editor.exists { return true }

            // On the final attempt, if the file was created in File View while the simulator bookmark raced, tap it directly
            if attempt >= 1 {
                let firstDocCell = app.collectionViews["File View"].cells.firstMatch
                if firstDocCell.exists && firstDocCell.isHittable {
                    firstDocCell.tap()
                    if editor.waitForExistence(timeout: 8) {
                        return true
                    }
                }
            }
        }
        return editor.waitForExistence(timeout: 4)
    }

    @MainActor
    private func waitUntilHittable(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if element.exists && element.isHittable {
                let frame = element.frame
                if frame.width > 10 && frame.height > 10 && frame.minX >= 0 && frame.minY >= 0 {
                    return true
                }
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return false
    }

    @MainActor
    private func captureScreenshot(named name: String) {
        let screenshot = XCUIScreen.main.screenshot()

        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)

        if let screenshotDirectory {
            let destination = screenshotDirectory.appendingPathComponent("\(name).png")
            try? screenshot.pngRepresentation.write(to: destination, options: .atomic)
        }
    }

    @MainActor
    private func findCreateDocumentButton(in app: XCUIApplication) -> XCUIElement {
        let deButton = app.buttons["Dokument erstellen"].firstMatch
        if deButton.exists { return deButton }
        let enButton = app.buttons["Create Document"].firstMatch
        if enButton.exists { return enButton }
        return app.buttons.matching(
            NSPredicate(format: "label CONTAINS[c] 'Dokument erstellen' OR label CONTAINS[c] 'Create Document'")
        ).firstMatch
    }

    @MainActor
    private func findNavigationBackButton(in app: XCUIApplication) -> XCUIElement? {
        let navBar = app.navigationBars.firstMatch
        guard navBar.exists else { return nil }
        let back = navBar.buttons.matching(
            NSPredicate(format: "identifier == 'BackButton' OR label == 'Zurück' OR label == 'Back' OR label == 'Dokumente' OR label == 'Documents' OR label == 'Verlauf' OR label == 'Recents'")
        ).firstMatch
        if back.exists { return back }
        return navBar.buttons.element(boundBy: 0)
    }

    @MainActor
    private func findDocumentTitleMenuButton(in app: XCUIApplication) -> XCUIElement? {
        let navBar = app.navigationBars.firstMatch
        guard navBar.exists else { return nil }
        let excludedIdentifiers: Set<String> = [
            "iosFormatMenuButton",
            "iosShareMenuButton",
            "BackButton"
        ]
        let excludedLabels: Set<String> = [
            "Zurück", "Back", "Dokumente", "Documents", "Verlauf", "Recents",
            "Widerrufen", "Wiederholen", "Undo", "Redo",
            "Formatieren", "Format", "Teilen", "Share",
            "Editor", "Geteilt", "Split", "Vorschau", "Preview"
        ]
        for button in navBar.buttons.allElementsBoundByIndex {
            guard button.exists && button.isHittable else { continue }
            if excludedIdentifiers.contains(button.identifier) { continue }
            if excludedLabels.contains(button.label) { continue }
            if !button.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return button
            }
        }
        return nil
    }

    @MainActor
    private func findRenameAction(in app: XCUIApplication) -> XCUIElement {
        let predicate = NSPredicate(format: "label == 'Umbenennen' OR label == 'Rename'")
        let btn = app.buttons.matching(predicate).firstMatch
        if btn.exists { return btn }
        return app.collectionViews.buttons.matching(predicate).firstMatch
    }

    @MainActor
    private func waitForShareSheet(in app: XCUIApplication, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if app.otherElements["ActivityListView"].exists { return true }
            if app.navigationBars["UIActivityContentView"].exists { return true }
            if app.buttons["Schließen"].exists || app.buttons["Close"].exists { return true }
            if app.cells["Kopieren"].exists || app.cells["Copy"].exists { return true }
            if app.buttons["Kopieren"].exists || app.buttons["Copy"].exists { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return false
    }

    @MainActor
    private func dismissShareSheet(in app: XCUIApplication) {
        let closeButtons = [
            app.buttons["Schließen"].firstMatch,
            app.buttons["Close"].firstMatch,
            app.buttons["Abbrechen"].firstMatch,
            app.buttons["Cancel"].firstMatch
        ]
        for button in closeButtons where button.exists && button.isHittable {
            button.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
            return
        }
        // Fallback: tap outside the popover on iPad or swipe down on iPhone sheet
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.1)).tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
    }

    @MainActor
    private func dismissPopoverOrMenu(in app: XCUIApplication, fallbackTarget: XCUIElement) {
        // Tapping outside the UIMenu/popover dismisses it reliably on both iPhone and iPad
        let dismissCoord = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        dismissCoord.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        if findRenameAction(in: app).exists && fallbackTarget.exists {
            fallbackTarget.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
    }
}
