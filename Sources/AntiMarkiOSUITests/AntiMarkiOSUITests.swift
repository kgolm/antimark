import XCTest

/// Automated headless UI test matrix for `AntiMarkiOS` running on both compact iPhone and iPad simulators
/// in both German (`de_DE`) and English (`en_US`) locales.
/// Covers DocumentGroup creation, iPhone keyboard accessory bar (zero overflow, hittable `Done`),
/// Editor/Preview/Split switching with Undo-stack preservation, live WKWebView rendering & checkbox toggling,
/// all 5 outgoing Share/Export formats, real Document Rename + close/reopen persistence, and zero lingering overlays.
final class AntiMarkiOSUITests: XCTestCase {
    private struct LocaleProfile {
        let languageCode: String
        let localeIdentifier: String
        let screenshotPrefix: String
        let createDocumentTitle: String
        let editorTitle: String
        let splitTitle: String
        let previewTitle: String
        let doneTitle: String
        let undoTitle: String
        let redoTitle: String
        let boldTitle: String
        let checklistTitle: String
        let linkTitle: String
        let renameTitle: String
        let saveAsTitle: String
        let findTitle: String
        let headingsMenuTitle: String
        let heading1Title: String
        let heading2Title: String
        let heading3Title: String
        let regexRecipesTitle: String
        let duplicateBlankLinesRecipeTitle: String
        let helpMenuTitle: String
        let helpSheetTitle: String
        let helpCloseTitle: String
        let helpShortcutsChapterTitle: String
        let foldingMenuTitle: String
        let foldAllTitle: String
        let agentFrontmatterTitle: String
        let sampleHeading: String
        let sampleTaskText: String
        let sampleMarkdown: String
        let expectedShareItems: [String]
        let forbiddenForeignLabels: [String]

        static let german = LocaleProfile(
            languageCode: "de",
            localeIdentifier: "de_DE",
            screenshotPrefix: "",
            createDocumentTitle: "Dokument erstellen",
            editorTitle: "Editor",
            splitTitle: "Geteilt",
            previewTitle: "Vorschau",
            doneTitle: "Fertig",
            undoTitle: "Widerrufen",
            redoTitle: "Wiederholen",
            boldTitle: "Fett",
            checklistTitle: "Checkliste",
            linkTitle: "Link",
            renameTitle: "Umbenennen",
            saveAsTitle: "Speichern unter…",
            findTitle: "Suchen…",
            headingsMenuTitle: "Überschrift",
            heading1Title: "Titel (H1)",
            heading2Title: "Überschrift (H2)",
            heading3Title: "Unterüberschrift (H3)",
            regexRecipesTitle: "RegEx-Rezepte",
            duplicateBlankLinesRecipeTitle: "Doppelte Leerzeilen entfernen",
            helpMenuTitle: "Hilfe",
            helpSheetTitle: "AntiMark-Hilfe",
            helpCloseTitle: "Schließen",
            helpShortcutsChapterTitle: "iPadOS-Tastaturkürzel",
            foldingMenuTitle: "Einklappen",
            foldAllTitle: "Alle Abschnitte einklappen",
            agentFrontmatterTitle: "YAML-Frontmatter einfügen",
            sampleHeading: "iOS UI-Test",
            sampleTaskText: "Aufgabe",
            sampleMarkdown: "# iOS UI-Test\n\n**Fett** und `Code`\n- [ ] Aufgabe #AntiMark\n\n## Abschnitt Zwei\n\nDetails im zweiten Abschnitt.",
            expectedShareItems: [
                "Markdown (Text)",
                "Markdown-Datei (.md)",
                "Rich Text / HTML",
                "PDF (.pdf)",
                "Agent-Kontext-Bundle (.xml)"
            ],
            forbiddenForeignLabels: ["Preview", "Split", "Markdown File (.md)", "Agent Context Bundle (.xml)"]
        )

        static let english = LocaleProfile(
            languageCode: "en",
            localeIdentifier: "en_US",
            screenshotPrefix: "en-",
            createDocumentTitle: "Create Document",
            editorTitle: "Editor",
            splitTitle: "Split",
            previewTitle: "Preview",
            doneTitle: "Done",
            undoTitle: "Undo",
            redoTitle: "Redo",
            boldTitle: "Bold",
            checklistTitle: "Checklist",
            linkTitle: "Link",
            renameTitle: "Rename",
            saveAsTitle: "Save As…",
            findTitle: "Find…",
            headingsMenuTitle: "Heading",
            heading1Title: "Title (H1)",
            heading2Title: "Heading (H2)",
            heading3Title: "Subheading (H3)",
            regexRecipesTitle: "Regex Recipes",
            duplicateBlankLinesRecipeTitle: "Remove Duplicate Blank Lines",
            helpMenuTitle: "Help",
            helpSheetTitle: "AntiMark Help",
            helpCloseTitle: "Close",
            helpShortcutsChapterTitle: "iPadOS Shortcuts",
            foldingMenuTitle: "Folding",
            foldAllTitle: "Fold All Sections",
            agentFrontmatterTitle: "Insert YAML Frontmatter",
            sampleHeading: "iOS UI Test EN",
            sampleTaskText: "TaskItem",
            sampleMarkdown: "# iOS UI Test EN\n\n**Bold** and `Code`\n- [ ] TaskItem #AntiMark\n\n## Section Two\n\nDetails in second section.",
            expectedShareItems: [
                "Markdown (Text)",
                "Markdown File (.md)",
                "Rich Text / HTML",
                "PDF (.pdf)",
                "Agent Context Bundle (.xml)"
            ],
            forbiddenForeignLabels: ["Vorschau", "Geteilt", "Markdown-Datei (.md)", "Agent-Kontext-Bundle (.xml)"]
        )
    }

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
    func testGermanCoreFlowsUndoPreviewShareRenameAndPersistence() throws {
        try runEndToEndSuite(locale: .german, testAllShareFormats: true, testRenameAndPersistence: true)
    }

    @MainActor
    func testEnglishLocaleCoreFlows() throws {
        try runEndToEndSuite(locale: .english, testAllShareFormats: true, testRenameAndPersistence: true)
    }

    /// REG-03, REG-04, REG-13 & CS-01/CS-02/CS-06: Live platform Cold-Start E2E test driving:
    /// 1. `CS-01`: True cold-start `antimark://share?file=...` (`app.terminate()` -> `app.open(handoffURL)`),
    ///    verifying non-empty right toolbar capsule, non-empty editor/preview body, non-empty status bar,
    ///    `SharedFromSheet.md` navigation title (no `Fertig`), and zero lingering App Group files.
    /// 2. `CS-02`: Seeding `ColdStartRule.mdc` into AntiMark's live `Documents/` directory via the
    ///    App Group share-handoff persistence path, terminating AntiMark while an editor scene is active,
    ///    and cold-opening `ColdStartRule.mdc` directly from Apple's *Dateien* (`com.apple.DocumentsApp`)
    ///    app, verifying full `.mdc` cold-start rendering (`09-cold-start-mdc-open.png`).
    /// 3. `CS-06` (`QA-V20-M3-16`): Returning cleanly to the `DocumentGroup` browser before terminating
    ///    completely and delivering a path-traversal URL (`app.open(traversalURL)`), asserting both the
    ///    localized error alert AND the hard negative invariant `XCTAssertFalse(editor.exists)`.
    @MainActor
    func testIncomingShareURLHandoffAndPathTraversalRejection() throws {
        guard let rawAppGroupDir = ProcessInfo.processInfo.environment["ANTIMARK_APP_GROUP_DIR"],
              !rawAppGroupDir.isEmpty else {
            XCTFail("ANTIMARK_APP_GROUP_DIR must be provided by scripts/verify-ios-ui.sh for live App Group E2E verification")
            return
        }

        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        let appGroupDir = URL(fileURLWithPath: rawAppGroupDir, isDirectory: true)
        let stagingDir = appGroupDir.appendingPathComponent("AntiMarkShareHandoff", isDirectory: true)
        try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)

        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(de)",
            "-AppleLocale", "de_DE"
        ]
        // Establish DE user-defaults locale & persisted UISceneSession once, then terminate completely
        // so step 1 exercises a genuine COLD START (`app.state == .notRunning` -> `scene(_:willConnectTo:options:)`).
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "AntiMarkiOS must launch in foreground")
        let createDocButton = findCreateDocumentButton(in: app, preferredTitle: LocaleProfile.german.createDocumentTitle)
        _ = waitUntilHittable(createDocButton, timeout: 6)

        app.terminate()
        XCTAssertTrue(
            app.wait(for: .notRunning, timeout: 10),
            "AntiMarkiOS must be completely terminated before cold-start share handoff"
        )

        // 1. CS-01 (Repro 2): Stage `.md` + ShareHandoffPayload JSON in REAL App Group while app is TERMINATED
        let payloadID = "xcui-handoff-\(UUID().uuidString)"
        let filesDir = stagingDir.appendingPathComponent("\(payloadID)-files", isDirectory: true)
        try FileManager.default.createDirectory(at: filesDir, withIntermediateDirectories: true)
        let stagedMDURL = filesDir.appendingPathComponent("SharedFromSheet.md", isDirectory: false)
        let expectedMarkdown = "---\nsource: share-extension-e2e\n---\n# Handoff Prüfung  \n\n- [ ] Geteilte Aufgabe #AntiMark\n"
        try expectedMarkdown.write(to: stagedMDURL, atomically: true, encoding: .utf8)

        let isoDate = ISO8601DateFormatter().string(from: Date())
        let payloadDict: [String: Any] = [
            "id": payloadID,
            "createdAt": isoDate,
            "kind": "fileURL",
            "filePath": stagedMDURL.path,
            "isStagedFileCopy": true,
            "originalFilename": "SharedFromSheet.md"
        ]
        let payloadData = try JSONSerialization.data(withJSONObject: payloadDict, options: [])
        let payloadJSONURL = stagingDir.appendingPathComponent("\(payloadID).json", isDirectory: false)
        try payloadData.write(to: payloadJSONURL, options: .atomic)

        var components = URLComponents()
        components.scheme = "antimark"
        components.host = "share"
        components.queryItems = [URLQueryItem(name: "file", value: payloadJSONURL.path)]
        let handoffURL = try XCTUnwrap(components.url)

        // Cold-open AntiMark directly via `antimark://share?file=...` while `app` is NOT running!
        app.open(handoffURL)
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "Cold-start share handoff must launch AntiMarkiOS")

        let editor = app.textViews["iosMarkdownEditor"].firstMatch
        assertColdStartDocumentEditorFullyRendered(
            in: app,
            editor: editor,
            expectedFilename: "SharedFromSheet.md",
            expectedMarkdownSubstring: "# Handoff Prüfung",
            exactExpectedMarkdown: expectedMarkdown,
            isPad: isPad,
            context: "CS-01 cold-start share handoff"
        )

        captureScreenshot(named: "08-incoming-share-handoff")

        // RD-CS-SHARE-01/04: DocumentManager teardown on hardware can unmount the editor ~100 ms
        // after first paint while leaving the filename chrome. Re-assert after a settle window.
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        assertColdStartDocumentEditorFullyRendered(
            in: app,
            editor: editor,
            expectedFilename: "SharedFromSheet.md",
            expectedMarkdownSubstring: "# Handoff Prüfung",
            exactExpectedMarkdown: expectedMarkdown,
            isPad: isPad,
            context: "CS-01 cold-start share handoff after DocumentManager settle"
        )
        if !isPad {
            let compactModeBar = app.descendants(matching: .any)["iosPaneModePicker"].firstMatch
            XCTAssertTrue(
                waitUntil({ compactModeBar.exists && compactModeBar.frame.height >= 20 }, timeout: 4),
                "[CS-01] Compact Editor|Preview mode bar must remain visible after cold-start settle (frame: \(compactModeBar.frame))"
            )
        }

        // Negative assertions: ZERO lingering JSON or staged copy artifacts inside the real App Group folder
        XCTAssertTrue(
            waitUntil({ !FileManager.default.fileExists(atPath: payloadJSONURL.path) }, timeout: 5),
            "Consumed handoff JSON must be deleted from real App Group staging directory"
        )
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: stagedMDURL.path),
            "Consumed staged file copy must be deleted from real App Group staging directory"
        )
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: filesDir.path),
            "Staged payload folder must leave zero leftover directories in App Group staging"
        )

        // 2. CS-02 (Repro 1 & QA-V20-M3-18): Seed a real `.mdc` file (`ColdStartRule.mdc`) into AntiMark's
        //    live `Documents/` container via the App Group share-handoff persistence path (ensuring
        //    `fileproviderd` indexes it cleanly), verify the leading back button is present, terminate
        //    AntiMark completely while the editor document session is active, and cold-open
        //    `ColdStartRule.mdc` directly from Apple's *Dateien* (`com.apple.DocumentsApp`) app!
        let navBar = app.navigationBars.firstMatch
        let handoffBackButton = try XCTUnwrap(
            findNavigationBackButton(in: app),
            "Shared document editor must expose a navigation back button (buttons: \(navBar.buttons.allElementsBoundByIndex.map(\.label)))"
        )
        XCTAssertTrue(waitUntilHittable(handoffBackButton, timeout: 5), "Shared document back button must be hittable")

        let mdcStem = "ColdStartRule"
        let expectedMDCFilename = "\(mdcStem).mdc"
        let expectedMDCMarkdown = "---\ndescription: Cold-start external MDC rule\nglobs: [\"**/*.swift\"]\n---\n# Kaltstart MDC Prüfung\n\n- [ ] Aus Dateien im Kaltstart geöffnet #AntiMark\n"
        let mdcSeedID = "xcui-mdc-seed-\(UUID().uuidString)"
        let mdcSeedDir = stagingDir.appendingPathComponent("\(mdcSeedID)-files", isDirectory: true)
        try FileManager.default.createDirectory(at: mdcSeedDir, withIntermediateDirectories: true)
        let stagedMDCURL = mdcSeedDir.appendingPathComponent(expectedMDCFilename, isDirectory: false)
        try expectedMDCMarkdown.write(to: stagedMDCURL, atomically: true, encoding: .utf8)
        let mdcPayload: [String: Any] = [
            "id": mdcSeedID,
            "createdAt": ISO8601DateFormatter().string(from: Date()),
            "kind": "fileURL",
            "filePath": stagedMDCURL.path,
            "isStagedFileCopy": true,
            "originalFilename": expectedMDCFilename
        ]
        let mdcPayloadURL = stagingDir.appendingPathComponent("\(mdcSeedID).json", isDirectory: false)
        try JSONSerialization.data(withJSONObject: mdcPayload, options: []).write(to: mdcPayloadURL, options: .atomic)
        var mdcComps = URLComponents()
        mdcComps.scheme = "antimark"
        mdcComps.host = "share"
        mdcComps.queryItems = [URLQueryItem(name: "file", value: mdcPayloadURL.path)]
        app.open(try XCTUnwrap(mdcComps.url))
        XCTAssertTrue(
            waitUntil({ !FileManager.default.fileExists(atPath: mdcPayloadURL.path) }, timeout: 8),
            "Seeded ColdStartRule.mdc payload must be persisted into Documents/"
        )
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))

        // Terminate AntiMark WHILE the editor scene is open (persisting an active document UISceneSession!)
        app.terminate()
        XCTAssertTrue(
            app.wait(for: .notRunning, timeout: 10),
            "AntiMarkiOS must terminate completely before cold-opening .mdc from Files.app"
        )

        try coldOpenMDCFileFromFilesApp(in: app, filenameStem: mdcStem, fullFilename: expectedMDCFilename)
        assertColdStartDocumentEditorFullyRendered(
            in: app,
            editor: editor,
            expectedFilename: expectedMDCFilename,
            expectedMarkdownSubstring: "# Kaltstart MDC Prüfung",
            exactExpectedMarkdown: expectedMDCMarkdown,
            isPad: isPad,
            context: "CS-02 cold-start .mdc open from Files.app"
        )
        RunLoop.current.run(until: Date().addingTimeInterval(0.35))
        captureScreenshot(named: "09-cold-start-mdc-open")

        // QA-V20-M3-16: Navigate cleanly back to the DocumentGroup browser before terminating so iOS does not
        // restore `ColdStartRule.mdc` during CS-06 — enabling the hard `XCTAssertFalse(editor.exists)` check!
        let mdcBackButton = try XCTUnwrap(
            findNavigationBackButton(in: app),
            "Cold-opened .mdc editor must expose a navigation back button before CS-06"
        )
        XCTAssertTrue(waitUntilHittable(mdcBackButton, timeout: 5), "Cold-opened .mdc back button must be hittable")
        mdcBackButton.tap()
        XCTAssertTrue(
            editor.waitForNonExistence(timeout: 8),
            "Returning to DocumentGroup browser must close the .mdc editor before CS-06"
        )
        XCTAssertTrue(
            waitUntilHittable(createDocButton, timeout: 8),
            "DocumentGroup browser must be active prior to CS-06 cold-start path-traversal test"
        )

        // 3. CS-06 (QA-V20-M3-16): Negative Cold-Start E2E assertion — terminate cleanly from browser state,
        //    then deliver path-traversal URL and assert hard `XCTAssertFalse(editor.exists)`.
        app.terminate()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10), "AntiMarkiOS must terminate before cold-start traversal check")

        let traversalURL = try XCTUnwrap(URL(string: "antimark://share?file=../../etc/passwd"))
        app.open(traversalURL)

        let errorAlert = app.alerts["AntiMark"].firstMatch
        XCTAssertTrue(
            errorAlert.waitForExistence(timeout: 10),
            "Cold-start path-traversal handoff URL via antimark:// must be blocked and display a visible localized error alert"
        )
        let okButton = errorAlert.buttons["OK"].firstMatch
        XCTAssertTrue(waitUntilHittable(okButton, timeout: 5))
        okButton.tap()
        XCTAssertTrue(errorAlert.waitForNonExistence(timeout: 5), "Dismissing traversal error alert must return cleanly")

        XCTAssertFalse(
            editor.exists,
            "Cold-start path-traversal URL must NEVER open iosMarkdownEditor"
        )
        XCTAssertTrue(
            createDocButton.waitForExistence(timeout: 8),
            "After dismissing traversal alert, DocumentGroup browser must remain cleanly accessible"
        )
        let passwdDoc = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] 'passwd'"))
            .firstMatch
        XCTAssertFalse(passwdDoc.exists, "Path-traversal attempt must never persist or expose a 'passwd' document")
    }

    @MainActor
    private func assertColdStartDocumentEditorFullyRendered(
        in app: XCUIApplication,
        editor: XCUIElement,
        expectedFilename: String,
        expectedMarkdownSubstring: String,
        exactExpectedMarkdown: String,
        isPad: Bool,
        context: String
    ) {
        XCTAssertTrue(
            editor.waitForExistence(timeout: 12),
            "[\(context)] Cold start must mount iosMarkdownEditor"
        )
        XCTAssertTrue(
            waitUntil({ editor.frame.width > 140 && editor.frame.height > 120 }, timeout: 6),
            "[\(context)] Cold-start editor body must NOT be empty/zero-sized (actual frame: \(editor.frame))"
        )
        XCTAssertTrue(
            waitUntil({
                let val = (editor.value as? String) ?? ""
                return val == exactExpectedMarkdown || val.contains(expectedMarkdownSubstring)
            }, timeout: 6),
            "[\(context)] Cold-start editor must display loaded Markdown content (actual: '\((editor.value as? String) ?? "")')"
        )

        // Navigation bar must display full filename including extension (`.md` / `.mdc`) and NEVER `Fertig` / `Done`
        let navBar = app.navigationBars.firstMatch
        XCTAssertTrue(navBar.waitForExistence(timeout: 5), "[\(context)] Navigation bar must exist")
        let filenameInNavBar = navBar.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", expectedFilename))
            .firstMatch
        XCTAssertTrue(
            waitUntil({
                filenameInNavBar.exists
                    && filenameInNavBar.frame.width > 20
                    && filenameInNavBar.frame.height > 8
            }, timeout: 6),
            "[\(context)] Navigation bar must visibly display '\(expectedFilename)' (navBar id: '\(navBar.identifier)', texts: \(navBar.staticTexts.allElementsBoundByIndex.map(\.label)), buttons: \(navBar.buttons.allElementsBoundByIndex.map(\.label)))"
        )
        let doneInNavPredicate = NSPredicate(format: "label == 'Fertig' OR label == 'Done'")
        XCTAssertFalse(navBar.identifier == "Fertig" || navBar.identifier == "Done", "[\(context)] navBar id must not be Fertig/Done")
        XCTAssertFalse(navBar.buttons.matching(doneInNavPredicate).firstMatch.exists, "[\(context)] navBar must not show Fertig/Done button")
        XCTAssertFalse(navBar.staticTexts.matching(doneInNavPredicate).firstMatch.exists, "[\(context)] navBar must not show Fertig/Done text")

        // HARD COLD-START ASSERTION: Right toolbar capsule (`Undo`/`Redo` on iPad + `Aa`, `✨`, `↑`) MUST NOT BE EMPTY!
        let formatBtn = app.buttons["iosFormatMenuButton"].firstMatch
        let agentBtn = app.buttons["iosAgentMenuButton"].firstMatch
        let shareBtn = app.buttons["iosShareMenuButton"].firstMatch
        for (id, btn) in [("iosFormatMenuButton", formatBtn), ("iosAgentMenuButton", agentBtn), ("iosShareMenuButton", shareBtn)] {
            XCTAssertTrue(
                waitUntil({ btn.exists && btn.isHittable && btn.frame.width >= 16 && btn.frame.height >= 16 }, timeout: 6),
                "[\(context)] Right toolbar capsule button '\(id)' must be visible & hittable on cold start (exists: \(btn.exists), hittable: \(btn.isHittable), frame: \(btn.frame))"
            )
        }

        if !isPad {
            let compactModeBar = app.descendants(matching: .any)["iosPaneModePicker"].firstMatch
            XCTAssertTrue(
                waitUntil({ compactModeBar.exists && compactModeBar.frame.height >= 20 }, timeout: 6),
                "[\(context)] Compact Editor|Preview mode bar must be visible on cold start (frame: \(compactModeBar.frame))"
            )
        }

        if isPad {
            let undoBtn = app.buttons["iosUndoButton"].firstMatch
            let redoBtn = app.buttons["iosRedoButton"].firstMatch
            XCTAssertTrue(
                waitUntil({ undoBtn.exists && undoBtn.frame.width >= 16 && redoBtn.exists && redoBtn.frame.width >= 16 }, timeout: 6),
                "[\(context)] iPad right toolbar capsule must render Undo & Redo buttons on cold start (undo: \(undoBtn.frame), redo: \(redoBtn.frame))"
            )
            let preview = app.descendants(matching: .any)["iosMarkdownPreview"].firstMatch
            XCTAssertTrue(
                waitUntil({ preview.exists && preview.frame.width > 140 && preview.frame.height > 120 }, timeout: 6),
                "[\(context)] iPad Split-View preview pane must NOT be empty/zero-sized on cold start (frame: \(preview.frame))"
            )
            let statusFilename = app.staticTexts["iosStatusBarFilename"].firstMatch
            XCTAssertTrue(
                waitUntil({ statusFilename.exists && statusFilename.label.caseInsensitiveCompare(expectedFilename) == .orderedSame }, timeout: 5),
                "[\(context)] iPad status bar must display '\(expectedFilename)' on cold start (actual: '\(statusFilename.label)')"
            )
        }

        // HARD COLD-START ASSERTION: Status bar summary must exist, have non-zero height, and reflect non-zero text metrics!
        let statusSummary = app.staticTexts["iosStatusBarSummary"].firstMatch
        XCTAssertTrue(
            waitUntil({
                guard statusSummary.exists, statusSummary.frame.height >= 10 else { return false }
                let label = statusSummary.label
                return !label.isEmpty && !label.hasPrefix("0 ")
            }, timeout: 6),
            "[\(context)] Cold-start status bar must be populated with real word/character metrics (frame: \(statusSummary.frame), label: '\(statusSummary.label)')"
        )
    }

    @MainActor
    private func coldOpenMDCFileFromFilesApp(
        in app: XCUIApplication,
        filenameStem: String,
        fullFilename: String
    ) throws {
        let filesApp = XCUIApplication(bundleIdentifier: "com.apple.DocumentsApp")
        filesApp.launch()
        XCTAssertTrue(filesApp.wait(for: .runningForeground, timeout: 15), "Apple Files app (com.apple.DocumentsApp) must launch")

        // Dismiss any first-launch "What's New in Files" / onboarding modal if present
        let continuePred = NSPredicate(
            format: "label == 'Fortfahren' OR label == 'Continue' OR label == 'Fertig' OR label == 'Done' OR label == 'Später' OR label == 'Not Now'"
        )
        let onboardingBtn = filesApp.buttons.matching(continuePred).firstMatch
        if onboardingBtn.waitForExistence(timeout: 1.5), onboardingBtn.isHittable {
            onboardingBtn.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }

        let filePred = NSPredicate(format: "label CONTAINS[c] %@", filenameStem)
        var targetItem = filesApp.cells.matching(filePred).firstMatch

        // If not already visible on the initial Recents ("Verlauf") screen, query Files.app's Search bar
        // directly (works identically across iPhone & iPad regardless of sidebar/column/icon view layout).
        if !waitUntil({ targetItem.exists && targetItem.isHittable }, timeout: 2.5) {
            var searchField = filesApp.searchFields.firstMatch
            if !searchField.exists {
                let searchBtn = filesApp.buttons.matching(
                    NSPredicate(format: "label == 'Suchen' OR label == 'Search' OR identifier CONTAINS[c] 'Search'")
                ).firstMatch
                if waitUntil({ searchBtn.exists && searchBtn.isHittable }, timeout: 4) {
                    searchBtn.tap()
                }
                searchField = filesApp.searchFields.firstMatch
            }
            if searchField.waitForExistence(timeout: 5) {
                searchField.tap()
                searchField.typeText(filenameStem)
                searchField.typeText(XCUIKeyboardKey.return.rawValue)
                RunLoop.current.run(until: Date().addingTimeInterval(1.0))
            }
            targetItem = filesApp.cells.matching(filePred).firstMatch
        }

        if !targetItem.exists {
            targetItem = filesApp.descendants(matching: .any)
                .matching(NSPredicate(format: "elementType != %d AND label CONTAINS[c] %@", XCUIElement.ElementType.searchField.rawValue, filenameStem))
                .firstMatch
        }
        XCTAssertTrue(
            waitUntil({ targetItem.exists && targetItem.isHittable }, timeout: 8),
            "Files.app must locate '\(fullFilename)' via Recents or Search (visible cells: \(filesApp.cells.allElementsBoundByIndex.map(\.label)))"
        )
        targetItem.tap()
        if !waitUntil({ app.state == .runningForeground }, timeout: 3.0) {
            // If Files.app opened QuickLook preview first, tap its "Open in AntiMark" / "In AntiMark öffnen" button
            let openInAntiMarkPred = NSPredicate(format: "label CONTAINS[c] 'AntiMark'")
            let quickLookOpenBtn = filesApp.buttons.matching(openInAntiMarkPred).firstMatch
            if waitUntil({ quickLookOpenBtn.exists && quickLookOpenBtn.isHittable }, timeout: 2.5) {
                quickLookOpenBtn.tap()
            } else {
                // Close QuickLook if open, then invoke context menu -> Open in AntiMark
                let closeQL = filesApp.buttons.matching(
                    NSPredicate(format: "label == 'Fertig' OR label == 'Done' OR label == 'Schließen' OR label == 'Close'")
                ).firstMatch
                if closeQL.exists && closeQL.isHittable {
                    closeQL.tap()
                    RunLoop.current.run(until: Date().addingTimeInterval(0.5))
                }
                if targetItem.exists {
                    targetItem.press(forDuration: 0.9)
                    let ctxAntiMark = filesApp.buttons.matching(openInAntiMarkPred).firstMatch
                    let openWith = filesApp.buttons.matching(
                        NSPredicate(format: "label CONTAINS[c] 'Öffnen' OR label CONTAINS[c] 'Open'")
                    ).firstMatch
                    if waitUntil({ ctxAntiMark.exists && ctxAntiMark.isHittable }, timeout: 2.0) {
                        ctxAntiMark.tap()
                    } else if openWith.exists && openWith.isHittable {
                        openWith.tap()
                        if waitUntil({ ctxAntiMark.exists && ctxAntiMark.isHittable }, timeout: 2.0) {
                            ctxAntiMark.tap()
                        }
                    }
                }
            }
        }

        XCTAssertTrue(
            app.wait(for: .runningForeground, timeout: 15),
            "Opening '\(fullFilename)' in Apple Files.app must cold-launch AntiMarkiOS into foreground (Files buttons: \(filesApp.buttons.allElementsBoundByIndex.map(\.label)))"
        )
    }

    // MARK: - Core Parameterized E2E Suite

    @MainActor
    private func runEndToEndSuite(
        locale: LocaleProfile,
        testAllShareFormats: Bool,
        testRenameAndPersistence: Bool
    ) throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(\(locale.languageCode))",
            "-AppleLocale", locale.localeIdentifier
        ]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "AntiMarkiOS must launch in foreground")

        let isPad = UIDevice.current.userInterfaceIdiom == .pad

        // 1. Ensure we start in the DocumentGroup browser (if iOS restored a previous open document, navigate back first)
        let createDocButton = findCreateDocumentButton(in: app, preferredTitle: locale.createDocumentTitle)
        if !waitUntilHittable(createDocButton, timeout: 6) {
            if let backBtn = findNavigationBackButton(in: app), backBtn.exists && backBtn.isHittable {
                backBtn.tap()
            }
            XCTAssertTrue(
                waitUntilHittable(createDocButton, timeout: 12),
                "DocumentGroup browser must display hittable '\(locale.createDocumentTitle)' button"
            )
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        if locale.screenshotPrefix.isEmpty {
            captureScreenshot(named: "01-document-browser")
        }

        // 2. Create a new document & verify editor opens cleanly
        let editor = app.textViews["iosMarkdownEditor"].firstMatch
        let opened = createAndOpenDocument(in: app, createButton: createDocButton, editor: editor)
        XCTAssertTrue(opened, "Creating a document must open iosMarkdownEditor")

        // Type realistic Markdown into the editor
        editor.tap()
        editor.typeText(locale.sampleMarkdown)

        if !isPad {
            // HARD ASSERTIONS: iPhone keyboard accessory bar must keep Done + core actions directly accessible with ZERO overflow
            let accessory = findKeyboardAccessory(in: app)
            XCTAssertTrue(
                accessory.waitForExistence(timeout: 5),
                "Compact iPhone editor must expose iosKeyboardAccessoryToolbar above the keyboard"
            )

            let doneButton = accessory.buttons[locale.doneTitle].firstMatch
            XCTAssertTrue(
                doneButton.waitForExistence(timeout: 5),
                "Compact iPhone keyboard accessory must directly show '\(locale.doneTitle)' without overflow"
            )
            XCTAssertTrue(
                doneButton.isHittable,
                "'\(locale.doneTitle)' in iPhone keyboard accessory must be directly hittable (no ••• overflow)"
            )

            // Core formatting & undo controls must be exposed directly (not trapped in an overflow menu)
            for requiredLabel in [locale.undoTitle, locale.boldTitle, locale.checklistTitle, locale.linkTitle] {
                XCTAssertTrue(
                    accessory.buttons[requiredLabel].firstMatch.exists,
                    "Keyboard accessory must directly expose '\(requiredLabel)'"
                )
            }
            let overflowPredicate = NSPredicate(format: "label == 'More' OR label == 'Mehr' OR label CONTAINS '•••' OR label CONTAINS '…'")
            XCTAssertFalse(
                accessory.buttons.matching(overflowPredicate).firstMatch.exists,
                "iPhone keyboard accessory must not collapse actions into a •••/More overflow menu"
            )
            XCTAssertTrue(
                accessory.buttons[locale.undoTitle].firstMatch.isEnabled,
                "Undo button in keyboard accessory must be enabled after typing"
            )
        }

        captureScreenshot(named: "\(locale.screenshotPrefix)02-editor-active")

        if !isPad {
            // Hard dismiss via pinned Done button
            let accessory = findKeyboardAccessory(in: app)
            let doneButton = accessory.buttons[locale.doneTitle].firstMatch
            XCTAssertTrue(doneButton.exists && doneButton.isHittable)
            doneButton.tap()
            XCTAssertTrue(
                doneButton.waitForNonExistence(timeout: 5),
                "Tapping '\(locale.doneTitle)' must dismiss the keyboard and accessory bar"
            )
        }

        // 2b. M3 Real-Device UX: Full filename with extension must be visible
        // On iPad (regular): shown in both `.navigationSubtitle` and `iosStatusBarFilename` (with trailing grabber clearance).
        // On iPhone (compact): shown in `.navigationSubtitle` and omitted from status bar to avoid compact truncation.
        let statusFilename = app.staticTexts["iosStatusBarFilename"].firstMatch
        if isPad {
            XCTAssertTrue(
                statusFilename.waitForExistence(timeout: 5),
                "iPad status bar must display full filename including extension (iosStatusBarFilename)"
            )
            XCTAssertTrue(
                statusFilename.label.lowercased().hasSuffix(".md"),
                "Displayed document filename must include its '.md' extension (actual: '\(statusFilename.label)')"
            )
            XCTAssertGreaterThanOrEqual(
                app.frame.maxX - statusFilename.frame.maxX,
                18,
                "iPad status bar filename must keep trailing clearance for the iPadOS 26 window resize grabber"
            )
        } else {
            XCTAssertFalse(
                statusFilename.exists,
                "Compact iPhone status bar must omit redundant filename (already shown in .navigationSubtitle)"
            )
            let navSubtitleMD = app.navigationBars.firstMatch.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS[c] '.md'"))
                .firstMatch
            XCTAssertTrue(
                navSubtitleMD.waitForExistence(timeout: 5),
                "Compact iPhone navigation subtitle must expose the full filename including '.md'"
            )
        }

        // 2b-ii. Real Touch-Tap on Fold Chevron in left gutter (line 1 heading `# ...`)
        let chevronTarget = editor.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 14, dy: 28))
        chevronTarget.tap()
        let foldedBadge = app.buttons["iosStatusBarFoldedCount"].firstMatch
        XCTAssertTrue(
            foldedBadge.waitForExistence(timeout: 5),
            "Tapping the left-gutter fold chevron directly on screen must fold line 1 and display iosStatusBarFoldedCount"
        )
        // Tap folded badge to restore expanded state before Agent/Search tests
        foldedBadge.tap()
        XCTAssertTrue(
            foldedBadge.waitForNonExistence(timeout: 5),
            "Tapping the folded status badge must unfold line 1 cleanly"
        )

        // 2b-iii. Inline Search & Replace bar (`iOSSearchReplaceBarView`): actually open, search, verify layout + Regex Recipes (UX-03), screenshot, close
        let textBeforeSearchAndRecipes = (editor.value as? String) ?? ""
        let formatButtonForSearch = app.buttons["iosFormatMenuButton"].firstMatch
        XCTAssertTrue(formatButtonForSearch.waitForExistence(timeout: 5) && formatButtonForSearch.isHittable)
        formatButtonForSearch.tap()

        // UX-01: Verify Headings submenu (`Überschrift` / `Heading`) exposes H1, H2, and H3 and applies H3 cleanly
        let headingsSubmenu = app.buttons[locale.headingsMenuTitle].firstMatch
        XCTAssertTrue(
            headingsSubmenu.waitForExistence(timeout: 5),
            "Format menu must expose localized '\(locale.headingsMenuTitle)' submenu instead of H2-only button"
        )
        headingsSubmenu.tap()
        let h1Item = app.buttons[locale.heading1Title].firstMatch
        let h2Item = app.buttons[locale.heading2Title].firstMatch
        let h3Item = app.buttons[locale.heading3Title].firstMatch
        XCTAssertTrue(h1Item.waitForExistence(timeout: 5), "Headings submenu must expose '\(locale.heading1Title)'")
        XCTAssertTrue(h2Item.exists, "Headings submenu must expose '\(locale.heading2Title)'")
        XCTAssertTrue(h3Item.exists, "Headings submenu must expose '\(locale.heading3Title)'")
        h3Item.tap()
        XCTAssertTrue(
            waitUntil({ ((editor.value as? String) ?? "").contains("### ") }, timeout: 5),
            "Selecting '\(locale.heading3Title)' from Format -> Headings submenu must apply '### ' prefix"
        )
        // Revert the H3 heading test change via Undo so the baseline document stays identical for subsequent assertions
        if isPad {
            let undoButton = app.buttons["iosUndoButton"].firstMatch
            XCTAssertTrue(waitUntil({ undoButton.exists && undoButton.isEnabled }, timeout: 5))
            undoButton.tap()
        } else {
            formatButtonForSearch.tap()
            let undoMenuAction = app.buttons[locale.undoTitle].firstMatch
            XCTAssertTrue(undoMenuAction.waitForExistence(timeout: 5))
            undoMenuAction.tap()
        }
        XCTAssertTrue(
            waitUntil({ ((editor.value as? String) ?? "") == textBeforeSearchAndRecipes }, timeout: 5),
            "Undo after applying H3 from toolbar submenu must restore exact prior Markdown text"
        )

        formatButtonForSearch.tap()
        let findAction = app.buttons[locale.findTitle].firstMatch
        XCTAssertTrue(
            findAction.waitForExistence(timeout: 5),
            "Format menu must expose localized '\(locale.findTitle)'"
        )
        findAction.tap()

        let searchQueryField = app.textFields["iosSearchQueryField"].firstMatch
        XCTAssertTrue(
            searchQueryField.waitForExistence(timeout: 5),
            "Tapping '\(locale.findTitle)' must display iOSSearchReplaceBarView with iosSearchQueryField"
        )
        searchQueryField.tap()
        searchQueryField.typeText("Code")

        let regexToggle = app.descendants(matching: .any)["iosSearchRegexToggle"].firstMatch
        let regexRecipesButton = app.buttons["iosSearchRegexRecipesButton"].firstMatch
        let caseToggle = app.descendants(matching: .any)["iosSearchCaseToggle"].firstMatch
        let matchCounter = app.staticTexts["iosSearchMatchCounter"].firstMatch
        let toggleReplaceButton = app.buttons["iosToggleReplaceRowButton"].firstMatch
        let closeSearchButton = app.buttons["iosCloseSearchBarButton"].firstMatch

        XCTAssertTrue(regexToggle.waitForExistence(timeout: 5), "Search bar must expose .* regex toggle")
        XCTAssertTrue(
            waitUntil({ regexRecipesButton.exists && regexRecipesButton.isHittable }, timeout: 5),
            "Search bar must expose hittable Regex Recipes menu button next to .*"
        )
        XCTAssertTrue(caseToggle.exists, "Search bar must expose Aa case toggle")
        XCTAssertTrue(matchCounter.waitForExistence(timeout: 5), "Search bar must display match counter for matching query")
        XCTAssertTrue(toggleReplaceButton.exists, "Search bar must expose Replace row toggle")
        XCTAssertTrue(closeSearchButton.exists, "Search bar must expose Close button")

        if !isPad {
            // Compact iPhone: verify clean two-row header with zero horizontal overflow (Row 1: query + nav/close; Row 2: .*, Recipes, Aa, counter, replace toggle)
            XCTAssertGreaterThan(
                regexToggle.frame.minY,
                searchQueryField.frame.maxY - 2,
                "Compact iPhone search bar must wrap .* / Recipes / Aa / counter onto a second row below the search field"
            )
            XCTAssertGreaterThan(
                regexRecipesButton.frame.minY,
                searchQueryField.frame.maxY - 2,
                "Compact iPhone Regex Recipes button must sit cleanly on row 2 beside .*"
            )
            XCTAssertGreaterThanOrEqual(
                regexRecipesButton.frame.width,
                20,
                "Compact iPhone Regex Recipes button must remain comfortably hittable (width: \(regexRecipesButton.frame.width))"
            )
            XCTAssertLessThanOrEqual(
                regexRecipesButton.frame.maxX,
                app.frame.maxX,
                "Compact iPhone Regex Recipes button must stay within screen bounds"
            )
            XCTAssertLessThanOrEqual(
                toggleReplaceButton.frame.maxX,
                app.frame.maxX,
                "Compact iPhone row 2 controls must not overflow screen bounds (replaceToggle maxX: \(toggleReplaceButton.frame.maxX), screen maxX: \(app.frame.maxX))"
            )
            XCTAssertGreaterThanOrEqual(
                searchQueryField.frame.width,
                140,
                "Compact iPhone search text field must stay comfortably wide (actual: \(searchQueryField.frame.width))"
            )
        }

        // UX-03: Select a Regex Replace recipe from the menu -> must activate .*, open Replace row, populate fields, and NEVER mutate document text!
        regexRecipesButton.tap()
        let duplicateBlankLinesItem = app.buttons[locale.duplicateBlankLinesRecipeTitle].firstMatch
        XCTAssertTrue(
            duplicateBlankLinesItem.waitForExistence(timeout: 5),
            "Regex Recipes menu must expose localized '\(locale.duplicateBlankLinesRecipeTitle)'"
        )
        duplicateBlankLinesItem.tap()

        let replaceField = app.textFields["iosReplaceTemplateField"].firstMatch
        XCTAssertTrue(
            replaceField.waitForExistence(timeout: 5),
            "Selecting a Replace Regex recipe must automatically reveal iosReplaceTemplateField"
        )
        XCTAssertTrue(
            waitUntil({ ((searchQueryField.value as? String) ?? "").contains("(\\n\\n)\\n+") }, timeout: 5),
            "Selecting duplicateBlankLines recipe must populate search query with (\\n\\n)\\n+ (actual: '\((searchQueryField.value as? String) ?? "")')"
        )
        XCTAssertTrue(
            waitUntil({ ((replaceField.value as? String) ?? "") == "$1" }, timeout: 5),
            "Selecting duplicateBlankLines recipe must populate replace field with $1 (actual: '\((replaceField.value as? String) ?? "")')"
        )
        XCTAssertEqual(
            (editor.value as? String) ?? "",
            textBeforeSearchAndRecipes,
            "Selecting a Regex recipe must NEVER mutate the underlying document text"
        )
        XCTAssertTrue(app.buttons["iosReplaceSingleButton"].firstMatch.exists)
        XCTAssertTrue(app.buttons["iosReplaceAllButton"].firstMatch.exists)
        if locale.screenshotPrefix.isEmpty {
            captureScreenshot(named: "02c-search-replace-bar")
        }

        closeSearchButton.tap()
        XCTAssertTrue(
            searchQueryField.waitForNonExistence(timeout: 5),
            "Tapping Close on iOSSearchReplaceBarView must dismiss the search bar"
        )
        if !isPad {
            // Dismiss keyboard if search bar left it open on iPhone
            let accessory = findKeyboardAccessory(in: app)
            let doneButton = accessory.buttons[locale.doneTitle].firstMatch
            if doneButton.exists && doneButton.isHittable {
                doneButton.tap()
                _ = doneButton.waitForNonExistence(timeout: 4)
            }
        }

        // UX-04: Open bilingual In-App Help sheet from Format menu, switch to iPadOS Shortcuts chapter, verify `Globe + M`, capture screenshot, close cleanly
        formatButtonForSearch.tap()
        let helpMenuAction = app.buttons[locale.helpMenuTitle].firstMatch
        XCTAssertTrue(
            helpMenuAction.waitForExistence(timeout: 5),
            "Format menu must expose localized '\(locale.helpMenuTitle)' button"
        )
        helpMenuAction.tap()
        let helpNavBar = app.navigationBars[locale.helpSheetTitle].firstMatch
        XCTAssertTrue(
            helpNavBar.waitForExistence(timeout: 6),
            "Tapping '\(locale.helpMenuTitle)' must present bilingual Help sheet titled '\(locale.helpSheetTitle)'"
        )
        let helpShortcutsTab = app.buttons["iosHelpChapter_ipad-shortcuts"].firstMatch
        XCTAssertTrue(
            waitUntil({ helpShortcutsTab.exists && helpShortcutsTab.frame.maxX <= app.frame.maxX && helpShortcutsTab.isHittable }, timeout: 5),
            "Help sheet must display all chapters within screen bounds including selectable iPadOS Shortcuts pill (frame: \(helpShortcutsTab.frame), screen: \(app.frame))"
        )
        helpShortcutsTab.tap()
        let helpSelectedTitle = app.staticTexts["iosHelpSelectedChapterTitle"].firstMatch
        XCTAssertTrue(
            waitUntil({ helpSelectedTitle.exists && helpSelectedTitle.label == locale.helpShortcutsChapterTitle }, timeout: 5),
            "Selecting Shortcuts chapter must display '\(locale.helpShortcutsChapterTitle)' (actual: '\(helpSelectedTitle.label)')"
        )
        let globeMGuidance = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Globe + M'")).firstMatch
        XCTAssertTrue(
            globeMGuidance.waitForExistence(timeout: 5),
            "Help Shortcuts chapter must document iPadOS 26+ 'Globe + M' top menu bar discovery"
        )
        if locale.screenshotPrefix.isEmpty {
            captureScreenshot(named: "04c-help-sheet")
        }
        let helpCloseButton = app.buttons["iosHelpCloseButton"].firstMatch
        XCTAssertTrue(waitUntilHittable(helpCloseButton, timeout: 5), "Help sheet must expose hittable Close button")
        helpCloseButton.tap()
        XCTAssertTrue(
            helpNavBar.waitForNonExistence(timeout: 5),
            "Tapping '\(locale.helpCloseTitle)' must dismiss the Help sheet cleanly"
        )
        XCTAssertEqual(
            (editor.value as? String) ?? "",
            textBeforeSearchAndRecipes,
            "Opening and closing the Help sheet must never mutate document text"
        )

        // 2c. M3 Agentic Workflow menu: insert YAML frontmatter & verify zero key leaks
        let agentButton = app.buttons["iosAgentMenuButton"].firstMatch
        XCTAssertTrue(
            agentButton.waitForExistence(timeout: 5) && agentButton.isHittable,
            "Toolbar must expose hittable Agent menu button (iosAgentMenuButton)"
        )
        agentButton.tap()
        let frontmatterAction = app.buttons[locale.agentFrontmatterTitle].firstMatch
        XCTAssertTrue(
            frontmatterAction.waitForExistence(timeout: 5),
            "Agent menu must expose localized '\(locale.agentFrontmatterTitle)'"
        )
        let leakedAgentKey = NSPredicate(format: "label BEGINSWITH 'agent.' OR label BEGINSWITH 'folding.'")
        XCTAssertFalse(
            app.buttons.matching(leakedAgentKey).firstMatch.exists,
            "Unlocalized agent./folding. keys must not leak into Agent menu"
        )
        frontmatterAction.tap()
        XCTAssertTrue(
            waitUntil({ ((editor.value as? String) ?? "").hasPrefix("---\n") }, timeout: 5),
            "Selecting '\(locale.agentFrontmatterTitle)' must prepend YAML frontmatter to the document"
        )

        // 2d. M3 Lossless Document Folding: Fold All -> verify status badge & zero compact truncation -> Unfold All
        let textBeforeFold = (editor.value as? String) ?? ""
        let formatButtonForFold = app.buttons["iosFormatMenuButton"].firstMatch
        XCTAssertTrue(formatButtonForFold.waitForExistence(timeout: 5) && formatButtonForFold.isHittable)
        formatButtonForFold.tap()
        let foldingSubmenu = app.buttons[locale.foldingMenuTitle].firstMatch
        XCTAssertTrue(
            foldingSubmenu.waitForExistence(timeout: 5),
            "Format menu must expose localized '\(locale.foldingMenuTitle)' submenu"
        )
        foldingSubmenu.tap()
        let foldAllAction = app.buttons[locale.foldAllTitle].firstMatch
        XCTAssertTrue(
            foldAllAction.waitForExistence(timeout: 5),
            "Folding submenu must expose '\(locale.foldAllTitle)'"
        )
        foldAllAction.tap()

        XCTAssertTrue(
            foldedBadge.waitForExistence(timeout: 5),
            "Folding sections must display the collapsed-count badge (iosStatusBarFoldedCount) in the status bar"
        )
        XCTAssertEqual(
            (editor.value as? String) ?? "",
            textBeforeFold,
            "Document folding must never mutate the editor's underlying Markdown text"
        )

        // Assert zero status bar truncation/overlap in Folded-State (especially on compact iPhone 17e)
        let statusSummary = app.staticTexts["iosStatusBarSummary"].firstMatch
        XCTAssertTrue(statusSummary.waitForExistence(timeout: 5))
        XCTAssertFalse(statusSummary.label.contains("…"), "Status bar summary must not truncate with '…'")
        XCTAssertFalse(foldedBadge.label.contains("…"), "Folded badge must not truncate with '…'")
        XCTAssertLessThanOrEqual(
            statusSummary.frame.maxX,
            foldedBadge.frame.minX + 2,
            "Status bar summary and folded badge must not overlap in folded state"
        )
        XCTAssertLessThanOrEqual(
            foldedBadge.frame.maxX,
            app.frame.maxX,
            "Folded badge must stay completely within screen bounds"
        )

        if locale.screenshotPrefix.isEmpty {
            captureScreenshot(named: "02b-folded-state")
        }
        foldedBadge.tap()
        XCTAssertTrue(
            foldedBadge.waitForNonExistence(timeout: 5),
            "Tapping the folded status badge must unfold all sections and hide the badge"
        )
        // Let iPadOS 26 Liquid Glass toolbar & WKWebView unfold settle before tapping the segmented control
        RunLoop.current.run(until: Date().addingTimeInterval(0.35))

        // 3. Verify Pane Mode Switcher labels (localized, untruncated, no foreign locale leaks)
        let segmentedPicker = app.segmentedControls["iosPaneModePicker"].firstMatch
        XCTAssertTrue(segmentedPicker.waitForExistence(timeout: 5), "Pane mode segmented control must exist")

        let editorSegment = segmentedPicker.buttons[locale.editorTitle].firstMatch
        let previewSegment = segmentedPicker.buttons[locale.previewTitle].firstMatch
        XCTAssertTrue(editorSegment.exists, "Segmented picker must contain full '\(locale.editorTitle)' label")
        XCTAssertTrue(previewSegment.exists, "Segmented picker must contain full '\(locale.previewTitle)' label")
        XCTAssertFalse(previewSegment.label.contains("..."), "Preview label must not truncate with '...'")
        XCTAssertFalse(previewSegment.label.contains("…"), "Preview label must not truncate with '…'")
        XCTAssertGreaterThanOrEqual(previewSegment.frame.width, 70)
        XCTAssertGreaterThanOrEqual(editorSegment.frame.width, 60)

        for foreign in locale.forbiddenForeignLabels {
            XCTAssertFalse(
                segmentedPicker.buttons[foreign].firstMatch.exists,
                "Foreign locale label '\(foreign)' must not appear in \(locale.languageCode) mode"
            )
        }

        if !isPad {
            let navBar = app.navigationBars.firstMatch
            XCTAssertTrue(navBar.exists)
            XCTAssertLessThan(editorSegment.frame.minY, editor.frame.minY + 20)
            XCTAssertGreaterThanOrEqual(editorSegment.frame.minY, navBar.frame.maxY - 6)
        }

        // 4. Switch to Preview-only mode: verify Undo/Redo are disabled, rendered HTML appears, and checkbox toggle mutates source to `- [x]`
        let iPadUndoButton = app.buttons["iosUndoButton"].firstMatch
        let iPadRedoButton = app.buttons["iosRedoButton"].firstMatch
        if isPad {
            XCTAssertTrue(iPadUndoButton.waitForExistence(timeout: 5), "iPad toolbar must expose iosUndoButton")
            XCTAssertTrue(iPadUndoButton.isEnabled, "Undo must be enabled on iPad after typing")
        }

        XCTAssertTrue(
            waitUntilHittable(previewSegment, timeout: 5),
            "Preview segment '\(locale.previewTitle)' must be hittable before switching modes"
        )
        previewSegment.tap()
        XCTAssertTrue(
            waitUntil({ previewSegment.isSelected && (!editor.exists || !editor.isHittable) }, timeout: 5),
            "Tapping '\(locale.previewTitle)' must enter Preview-only mode and hide editor (previewSelected=\(previewSegment.isSelected), editorExists=\(editor.exists), editorHittable=\(editor.isHittable))"
        )

        // Verify Undo & Redo are cleanly disabled in Preview-only mode
        if isPad {
            XCTAssertTrue(
                waitUntil({ !iPadUndoButton.isEnabled && !iPadRedoButton.isEnabled }, timeout: 5),
                "iPad Undo/Redo buttons must be disabled in Preview-only mode (undoEnabled=\(iPadUndoButton.isEnabled), redoEnabled=\(iPadRedoButton.isEnabled), previewSelected=\(previewSegment.isSelected), editorExists=\(editor.exists))"
            )
        } else {
            let formatButton = app.buttons["iosFormatMenuButton"].firstMatch
            XCTAssertTrue(formatButton.waitForExistence(timeout: 5))
            formatButton.tap()
            let menuUndo = app.buttons[locale.undoTitle].firstMatch
            XCTAssertTrue(menuUndo.waitForExistence(timeout: 5), "Format menu on iPhone must list Undo")
            XCTAssertFalse(menuUndo.isEnabled, "Undo in Format menu must be disabled in Preview-only mode")
            dismissPopoverOrMenu(in: app, fallbackTarget: nil)
            XCTAssertTrue(menuUndo.waitForNonExistence(timeout: 5))
        }

        let previewWebView = app.webViews["iosMarkdownPreview"].firstMatch
        let fallbackWebView = app.webViews.firstMatch
        XCTAssertTrue(
            previewWebView.waitForExistence(timeout: 5) || fallbackWebView.waitForExistence(timeout: 5),
            "Switching to '\(locale.previewTitle)' must display offline WKWebView preview"
        )
        let activePreview = previewWebView.exists ? previewWebView : fallbackWebView

        // Verify actual rendered HTML content inside WKWebView
        let renderedHeading = activePreview.staticTexts.matching(
            NSPredicate(format: "label CONTAINS[c] %@", locale.sampleHeading)
        ).firstMatch
        XCTAssertTrue(
            renderedHeading.waitForExistence(timeout: 8),
            "Offline WKWebView preview must render heading text '\(locale.sampleHeading)'"
        )
        captureScreenshot(named: "\(locale.screenshotPrefix)03-preview-mode")

        // Toggle interactive checkbox directly in WKWebView preview and confirm `- [x]` updates in source
        let previewCheckbox = findPreviewCheckbox(in: activePreview)
        XCTAssertTrue(
            previewCheckbox.waitForExistence(timeout: 6),
            "WKWebView preview must expose interactive task checkbox"
        )
        previewCheckbox.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))

        // 5. Switch back from Preview -> Split (iPad) / Editor (iPhone) and verify BOTH `- [x]` and Undo-stack survival!
        if isPad {
            let splitSegment = segmentedPicker.buttons[locale.splitTitle].firstMatch
            XCTAssertTrue(splitSegment.exists, "iPad segmented picker must expose '\(locale.splitTitle)'")
            XCTAssertFalse(splitSegment.label.contains("…"))
            XCTAssertGreaterThanOrEqual(splitSegment.frame.width, 65)
            splitSegment.tap()
            XCTAssertTrue(editor.waitForExistence(timeout: 5), "Split view must show editor")
            XCTAssertTrue(activePreview.waitForExistence(timeout: 5), "Split view must show preview alongside editor")
            XCTAssertLessThanOrEqual(
                editor.frame.maxX,
                activePreview.frame.minX + 8,
                "In iPad Split View, editor and preview must be laid out side-by-side"
            )
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
            captureScreenshot(named: "\(locale.screenshotPrefix)03b-split-mode")
        } else {
            editorSegment.tap()
            XCTAssertTrue(editor.waitForExistence(timeout: 5), "Returning to Editor must show iosMarkdownEditor")
        }

        // Verify checkbox toggle mutated the Markdown source to `- [x]`
        let textAfterCheckboxToggle = (editor.value as? String) ?? ""
        XCTAssertTrue(
            textAfterCheckboxToggle.contains("- [x]"),
            "Tapping checkbox in WKWebView preview must update Markdown source to '- [x]' (actual: \(textAfterCheckboxToggle))"
        )

        // Verify UITextView Undo stack survived Editor -> Preview -> Split/Editor switch!
        if isPad {
            XCTAssertTrue(
                waitUntil({ iPadUndoButton.isEnabled }, timeout: 5),
                "iPad Undo button must remain enabled after Preview -> Split transition"
            )
            iPadUndoButton.tap()
            XCTAssertTrue(
                waitUntil({ ((editor.value as? String) ?? "") != textAfterCheckboxToggle }, timeout: 5),
                "Tapping Undo after switching modes must revert the prior edit (proving UITextView Undo stack survived)"
            )
            XCTAssertTrue(iPadRedoButton.isEnabled, "Redo must become enabled after Undo")
            iPadRedoButton.tap()
            XCTAssertTrue(
                waitUntil({ ((editor.value as? String) ?? "") == textAfterCheckboxToggle }, timeout: 5),
                "Tapping Redo must restore the reverted edit cleanly"
            )
        } else {
            editor.tap()
            let accessory = findKeyboardAccessory(in: app)
            XCTAssertTrue(accessory.waitForExistence(timeout: 5))
            let accessoryUndo = accessory.buttons[locale.undoTitle].firstMatch
            let accessoryRedo = accessory.buttons[locale.redoTitle].firstMatch
            let accessoryDone = accessory.buttons[locale.doneTitle].firstMatch
            XCTAssertTrue(
                accessoryUndo.isEnabled,
                "iPhone keyboard Undo button must stay enabled after Editor -> Preview -> Editor transition"
            )
            accessoryUndo.tap()
            XCTAssertTrue(
                waitUntil({ ((editor.value as? String) ?? "") != textAfterCheckboxToggle }, timeout: 5),
                "iPhone Undo after mode switch must actually revert editor text"
            )
            XCTAssertTrue(accessoryRedo.isEnabled, "iPhone Redo must become enabled after Undo")
            accessoryRedo.tap()
            XCTAssertTrue(
                waitUntil({ ((editor.value as? String) ?? "") == textAfterCheckboxToggle }, timeout: 5),
                "iPhone Redo must restore the reverted text cleanly"
            )
            XCTAssertTrue(accessoryDone.exists && accessoryDone.isHittable)
            accessoryDone.tap()
            XCTAssertTrue(accessoryDone.waitForNonExistence(timeout: 5))
        }

        // On iPad, also verify Editor-only transition keeps Undo stack alive
        if isPad {
            editorSegment.tap()
            XCTAssertTrue(editor.waitForExistence(timeout: 5))
            XCTAssertTrue(
                iPadUndoButton.isEnabled,
                "Switching Split -> Editor must keep UITextView and its Undo stack intact"
            )
        }

        // 6. Outgoing Share Menu & Native Share Sheet (UIActivityViewController)
        let shareButton = app.buttons["iosShareMenuButton"].firstMatch
        XCTAssertTrue(shareButton.waitForExistence(timeout: 5), "Share menu button must exist in toolbar")
        shareButton.tap()

        // M3 Real-Device UX: explicit Save As… action must appear in Share menu
        let saveAsItem = app.buttons["iosSaveAsMenuButton"].firstMatch
        let saveAsByLabel = app.buttons[locale.saveAsTitle].firstMatch
        XCTAssertTrue(
            saveAsItem.waitForExistence(timeout: 5) || saveAsByLabel.waitForExistence(timeout: 3),
            "Share menu must expose localized '\(locale.saveAsTitle)' action"
        )
        let activeSaveAsForHeaderCheck = saveAsItem.exists ? saveAsItem : saveAsByLabel

        // REG-06 (QA-V20-M3-07): Share menu must display the full untruncated document filename (including `.md`)
        // inside the menu card itself so it stays legible on compact iPhone even when the popup overlaps the nav bar.
        let shareMenuFilenameMatches = app.staticTexts
            .matching(NSPredicate(format: "label CONTAINS[c] '.md'"))
            .allElementsBoundByIndex
        let menuHeaderFilename = shareMenuFilenameMatches.first { element in
            element.exists
                && !element.label.contains("…")
                && element.frame.minX >= activeSaveAsForHeaderCheck.frame.minX - 24
                && element.frame.maxX <= activeSaveAsForHeaderCheck.frame.maxX + 24
                && element.frame.maxY <= activeSaveAsForHeaderCheck.frame.minY + 12
        }
        XCTAssertNotNil(
            menuHeaderFilename,
            "Open Share menu must display the full untruncated document filename header ('.md') inside the menu card (candidates: \(shareMenuFilenameMatches.map { "\($0.label)@\($0.frame)" }), saveAsFrame: \(activeSaveAsForHeaderCheck.frame))"
        )

        for title in locale.expectedShareItems {
            let item = app.buttons[title].firstMatch
            XCTAssertTrue(
                item.waitForExistence(timeout: 5),
                "Share menu must expose localized format '\(title)'"
            )
        }
        // Negative assertions: no unlocalized keys and no foreign locale leaks
        let leakedKeyPredicate = NSPredicate(format: "label BEGINSWITH 'share.' OR label BEGINSWITH 'toolbar.'")
        XCTAssertFalse(
            app.buttons.matching(leakedKeyPredicate).firstMatch.exists,
            "Unlocalized keys must not leak into Share menu"
        )
        for foreign in locale.forbiddenForeignLabels {
            XCTAssertFalse(
                app.buttons[foreign].firstMatch.exists,
                "Foreign locale share item '\(foreign)' must not leak into \(locale.languageCode) Share menu"
            )
        }
        captureScreenshot(named: "\(locale.screenshotPrefix)04-share-menu")

        // M3 Real-Device UX: Actually open "Save As…" -> Extension Picker Sheet (.md/.mdc/.prompt/.txt) -> .fileExporter
        let activeSaveAsButton = saveAsItem.exists ? saveAsItem : saveAsByLabel
        activeSaveAsButton.tap()

        let saveAsExtensionPicker = app.segmentedControls["iosSaveAsExtensionPicker"].firstMatch
        XCTAssertTrue(
            saveAsExtensionPicker.waitForExistence(timeout: 6),
            "Tapping '\(locale.saveAsTitle)' must present the Save As extension picker sheet (.md/.mdc/.prompt/.txt)"
        )
        let mdcOption = saveAsExtensionPicker.buttons[".mdc"].firstMatch
        XCTAssertTrue(mdcOption.exists, "Save As extension picker must offer '.mdc'")
        XCTAssertTrue(saveAsExtensionPicker.buttons[".prompt"].firstMatch.exists, "Save As extension picker must offer '.prompt'")
        XCTAssertTrue(saveAsExtensionPicker.buttons[".txt"].firstMatch.exists, "Save As extension picker must offer '.txt'")
        mdcOption.tap()

        let previewFilename = app.staticTexts["iosSaveAsPreviewFilename"].firstMatch
        XCTAssertTrue(
            waitUntil({ previewFilename.exists && previewFilename.label.lowercased().hasSuffix(".mdc") }, timeout: 4),
            "Selecting '.mdc' in Save As options must update target filename preview to end with '.mdc' (actual: '\(previewFilename.label)')"
        )
        let continueSaveAs = app.buttons["iosSaveAsContinueButton"].firstMatch
        XCTAssertTrue(continueSaveAs.waitForExistence(timeout: 4) && continueSaveAs.isHittable)
        continueSaveAs.tap()

        let exporterVisible = waitForFileExporter(in: app, timeout: 10)
        XCTAssertTrue(
            exporterVisible,
            "Confirming Save As options must present the system .fileExporter document export sheet"
        )
        if locale.screenshotPrefix.isEmpty {
            captureScreenshot(named: "04b-save-as-exporter")
        }
        dismissFileExporter(in: app)
        XCTAssertTrue(
            waitUntilHittable(shareButton, timeout: 8),
            "Dismissing .fileExporter must return cleanly to the editor with hittable Share menu button"
        )

        let formatsToTrigger = testAllShareFormats
            ? locale.expectedShareItems
            : [locale.expectedShareItems[1]] // `.md` artifact in EN pass

        for formatTitle in formatsToTrigger {
            XCTAssertTrue(waitUntilHittable(shareButton, timeout: 8), "Share button must be hittable before testing '\(formatTitle)'")
            shareButton.tap()
            XCTAssertTrue(app.buttons[formatTitle].firstMatch.waitForExistence(timeout: 5))
            app.buttons[formatTitle].firstMatch.tap()
            let sheetTimeout: TimeInterval = formatTitle.contains("PDF") ? 15 : 10
            let shareSheetVisible = waitForShareSheet(in: app, timeout: sheetTimeout)
            XCTAssertTrue(
                shareSheetVisible,
                "Selecting '\(formatTitle)' must present native UIActivityViewController share sheet"
            )
            if locale.screenshotPrefix.isEmpty && formatTitle.contains(".md") {
                captureScreenshot(named: "05-share-sheet")
            }
            dismissShareSheet(in: app)
            XCTAssertTrue(
                shareSheetElement(in: app).waitForNonExistence(timeout: 6),
                "Share sheet for '\(formatTitle)' must dismiss cleanly"
            )
        }

        XCTAssertTrue(shareButton.waitForExistence(timeout: 5))

        // 7. Document Title / Rename Menu (+ real Rename + Close/Reopen Persistence in full DE run)
        guard let titleMenuButton = findDocumentTitleMenuButton(in: app) else {
            XCTFail("Could not locate DocumentGroup title/rename button in navigation bar. NavBar buttons: \(app.navigationBars.firstMatch.buttons.allElementsBoundByIndex.map(\.label))")
            return
        }
        titleMenuButton.tap()
        let renameItem = findRenameAction(in: app, preferredTitle: locale.renameTitle)
        XCTAssertTrue(
            renameItem.waitForExistence(timeout: 5),
            "Tapping the DocumentGroup title button must open system menu containing '\(locale.renameTitle)'"
        )
        if locale.screenshotPrefix.isEmpty {
            captureScreenshot(named: "06-title-menu-open")
        }

        var renamedDocumentTitle: String?
        if testRenameAndPersistence {
            // Pure lowercase ASCII suffix so software-keyboard typing works identically on DE/EN layouts
            let letters = Array("abcdefghjkmnpqrstuvwxyz")
            let seed = Int(Date().timeIntervalSince1970)
            let suffix = String([
                letters[(seed / 529) % letters.count],
                letters[(seed / 23) % letters.count],
                letters[seed % letters.count]
            ])
            let uniqueName = "antimarkqa\(suffix)"
            renameItem.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.6))
            let renameError = performDocumentRename(in: app, to: uniqueName)
            XCTAssertNil(renameError, "Real DocumentGroup rename flow must succeed: \(renameError ?? "")")
            renamedDocumentTitle = uniqueName

            // REG-09 (QA-V20-M3-11): After live rename, `.navigationSubtitle` (and iPad status bar)
            // must immediately reflect `"\(uniqueName).md"` — never stale `Ohne Titel*.md` / `Untitled*.md`!
            let expectedRenamedFilename = "\(uniqueName).md"
            let navBar = app.navigationBars.firstMatch
            let updatedSubtitle = navBar.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS[c] %@", expectedRenamedFilename))
                .firstMatch
            XCTAssertTrue(
                waitUntil({ updatedSubtitle.exists }, timeout: 6),
                "Navigation subtitle must update immediately after rename to '\(expectedRenamedFilename)' (navBar texts: \(navBar.staticTexts.allElementsBoundByIndex.map(\.label)), buttons: \(navBar.buttons.allElementsBoundByIndex.map(\.label)))"
            )
            let staleSubtitle = navBar.staticTexts
                .matching(NSPredicate(format: "label CONTAINS[c] 'Ohne Titel' OR label CONTAINS[c] 'Untitled'"))
                .firstMatch
            XCTAssertFalse(
                staleSubtitle.exists,
                "Stale pre-rename filename must not linger in navigation subtitle after rename (found: '\(staleSubtitle.label)')"
            )
            if isPad {
                let renamedStatusFilename = app.staticTexts["iosStatusBarFilename"].firstMatch
                XCTAssertTrue(
                    waitUntil({ renamedStatusFilename.exists && renamedStatusFilename.label.lowercased() == expectedRenamedFilename.lowercased() }, timeout: 5),
                    "iPad status bar filename must update immediately after rename to '\(expectedRenamedFilename)' (actual: '\(renamedStatusFilename.label)')"
                )
            }
        } else {
            dismissPopoverOrMenu(in: app, fallbackTarget: editor)
            XCTAssertTrue(
                renameItem.waitForNonExistence(timeout: 5),
                "'\(locale.renameTitle)' menu item must dismiss cleanly before navigating back"
            )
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
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        if locale.screenshotPrefix.isEmpty {
            captureScreenshot(named: "07-browser-after-back")
        }

        // Negative assertion: ZERO lingering 'Umbenennen' / 'Rename' overlay pill in the browser!
        let renamePredicate = NSPredicate(format: "label == 'Umbenennen' OR label == 'Rename'")
        XCTAssertFalse(
            app.buttons.matching(renamePredicate).firstMatch.exists,
            "No 'Umbenennen'/'Rename' overlay pill may linger after returning to DocumentGroup browser"
        )
        XCTAssertFalse(
            app.staticTexts.matching(renamePredicate).firstMatch.exists,
            "No 'Umbenennen'/'Rename' label may linger in the DocumentGroup browser"
        )

        // 8. Reopen renamed document from browser and assert edited content (including `- [x]`) persisted to disk!
        if let renamedDocumentTitle {
            let reopened = reopenDocument(named: renamedDocumentTitle, in: app, editor: editor)
            XCTAssertTrue(reopened, "Renamed document '\(renamedDocumentTitle)' must be reopenable from DocumentGroup browser")

            let persistedText = (editor.value as? String) ?? ""
            XCTAssertTrue(
                persistedText.contains(locale.sampleHeading),
                "Persisted document must retain heading '\(locale.sampleHeading)' after close & reopen (got: \(persistedText))"
            )
            XCTAssertTrue(
                persistedText.contains("- [x]"),
                "Persisted document must retain toggled checkbox '- [x]' after close & reopen (got: \(persistedText))"
            )

            // Leave app back in browser so subsequent tests start cleanly
            if let returnBack = findNavigationBackButton(in: app), returnBack.exists && returnBack.isHittable {
                returnBack.tap()
                _ = createDocButton.waitForExistence(timeout: 8)
            }
        }
    }

    // MARK: - Helpers

    @MainActor
    private func findKeyboardAccessory(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["iosKeyboardAccessoryToolbar"].firstMatch
    }

    @MainActor
    private func findPreviewCheckbox(in webView: XCUIElement) -> XCUIElement {
        let switchEl = webView.switches.firstMatch
        if switchEl.exists { return switchEl }
        let checkBoxEl = webView.checkBoxes.firstMatch
        if checkBoxEl.exists { return checkBoxEl }
        return webView.switches.firstMatch
    }

    /// Dismisses the first-run iOS Simulator QuickPath swipe-typing onboarding sheet if it covers the keyboard.
    /// On iOS 26 the onboarding banner may be hosted inside the app, `com.apple.InputUI`, or `com.apple.UIKit.OverlayUI`.
    @MainActor
    private func dismissKeyboardOnboardingIfPresent(in app: XCUIApplication) {
        let hosts = [
            app,
            XCUIApplication(bundleIdentifier: "com.apple.InputUI"),
            XCUIApplication(bundleIdentifier: "com.apple.UIKit.OverlayUI")
        ]
        for host in hosts {
            for label in ["Fortfahren", "Continue"] {
                let button = host.buttons[label].firstMatch
                if button.exists && button.isHittable {
                    button.tap()
                    RunLoop.current.run(until: Date().addingTimeInterval(0.5))
                    return
                }
            }
        }
    }

    /// Performs the real iOS/iPadOS 26 DocumentGroup rename flow.
    /// Supports both in-process `UITextField` / alert inputs and iOS 26's out-of-process
    /// `com.apple.UIKit.OverlayUI` navigation-bar rename field.
    /// Returns `nil` on success or a diagnostic message on failure.
    @MainActor
    private func performDocumentRename(in app: XCUIApplication, to newName: String) -> String? {
        dismissKeyboardOnboardingIfPresent(in: app)

        let overlayApp = XCUIApplication(bundleIdentifier: "com.apple.UIKit.OverlayUI")
        let inputUIApp = XCUIApplication(bundleIdentifier: "com.apple.InputUI")

        let navTextField = app.navigationBars.firstMatch.textFields.firstMatch
        let alertTextField = app.alerts.firstMatch.textFields.firstMatch
        let anyTextField = app.textFields.firstMatch
        // iOS 26 `com.apple.UIKit.OverlayUI` can retain inactive TextFields from earlier rename sessions;
        // always target the currently keyboard-focused TextField!
        let focusedOverlayTextField = overlayApp.textFields
            .matching(NSPredicate(format: "hasKeyboardFocus == true"))
            .firstMatch
        let fallbackOverlayTextField = overlayApp.textFields.firstMatch
        let overlaySearchField = overlayApp.searchFields.firstMatch

        let fieldAppeared = waitUntil({
            navTextField.exists || alertTextField.exists || anyTextField.exists
                || focusedOverlayTextField.exists || fallbackOverlayTextField.exists || overlaySearchField.exists
        }, timeout: 6)

        if fieldAppeared {
            dismissKeyboardOnboardingIfPresent(in: app)
            let targetField: XCUIElement
            if navTextField.exists {
                targetField = navTextField
            } else if alertTextField.exists {
                targetField = alertTextField
            } else if anyTextField.exists {
                targetField = anyTextField
            } else if focusedOverlayTextField.exists {
                targetField = focusedOverlayTextField
            } else if overlayApp.textFields.count > 0 {
                targetField = overlayApp.textFields.element(boundBy: overlayApp.textFields.count - 1)
            } else {
                targetField = overlaySearchField
            }

            let clearButton = targetField.buttons.firstMatch
            if clearButton.exists && clearButton.isHittable {
                clearButton.tap()
                RunLoop.current.run(until: Date().addingTimeInterval(0.25))
                if targetField.exists && targetField.isHittable {
                    targetField.tap()
                }
            } else {
                targetField.tap()
                if let existing = targetField.value as? String, !existing.isEmpty {
                    let deleteString = String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count + 4)
                    targetField.typeText(deleteString)
                }
            }

            targetField.typeText(newName)

            // Verify `OverlayUI` actually received the typed characters before committing
            // (on iPadOS 27 Simulator, out-of-process `OverlayUI` can occasionally drop `typeText`
            // keystrokes on a subsequent test launch; fall back to native Paste into the focused field).
            let fieldHasNewName: () -> Bool = {
                ((targetField.value as? String) ?? "").lowercased().contains(newName.lowercased())
            }
            if !waitUntil(fieldHasNewName, timeout: 1.5) {
                UIPasteboard.general.string = newName
                if targetField.exists && targetField.isHittable {
                    targetField.tap()
                    RunLoop.current.run(until: Date().addingTimeInterval(0.35))
                    let hosts = [overlayApp, app, inputUIApp]
                    var pasted = false
                    for host in hosts where !pasted {
                        for pasteLabel in ["Paste", "Einsetzen"] {
                            let pasteMenuItem = host.menuItems[pasteLabel].firstMatch
                            let pasteButton = host.buttons[pasteLabel].firstMatch
                            if pasteMenuItem.exists && pasteMenuItem.isHittable {
                                pasteMenuItem.tap()
                                pasted = true
                                break
                            } else if pasteButton.exists && pasteButton.isHittable {
                                pasteButton.tap()
                                pasted = true
                                break
                            }
                        }
                    }
                    if !pasted {
                        // Retry direct typeText after explicit tap-to-focus
                        targetField.typeText(newName)
                    }
                }
                _ = waitUntil(fieldHasNewName, timeout: 2.0)
            }

            targetField.typeText(XCUIKeyboardKey.return.rawValue)

            let alert = app.alerts.firstMatch
            if alert.exists {
                for confirmLabel in ["Umbenennen", "Rename", "OK", "Fertig", "Done"] {
                    let btn = alert.buttons[confirmLabel].firstMatch
                    if btn.exists && btn.isHittable {
                        btn.tap()
                        break
                    }
                }
            }
            if !waitUntil({ !focusedOverlayTextField.exists }, timeout: 2.0) {
                if focusedOverlayTextField.exists {
                    focusedOverlayTextField.typeText(XCUIKeyboardKey.return.rawValue)
                }
                if !waitUntil({ !focusedOverlayTextField.exists }, timeout: 2.0) {
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                    _ = waitUntil({ !focusedOverlayTextField.exists }, timeout: 3.0)
                }
            }
        } else {
            // Fallback: drive the live software keyboard hosted in `app` or `com.apple.InputUI`
            dismissKeyboardOnboardingIfPresent(in: app)
            let appKeyboard = app.keyboards.firstMatch
            let inputKeyboard = inputUIApp.keyboards.firstMatch
            guard waitUntil({ appKeyboard.exists || inputKeyboard.exists }, timeout: 5) else {
                return "No rename textField or keyboard found in app/OverlayUI/InputUI"
            }
            let keyboard = appKeyboard.exists ? appKeyboard : inputKeyboard
            for char in newName {
                let lower = String(char).lowercased()
                let upper = String(char).uppercased()
                let lowerKey = keyboard.keys[lower].firstMatch
                let upperKey = keyboard.keys[upper].firstMatch
                if lowerKey.exists && lowerKey.isHittable {
                    lowerKey.tap()
                } else if upperKey.exists && upperKey.isHittable {
                    upperKey.tap()
                } else {
                    return "Could not find keyboard key '\(lower)'/'\(upper)' while typing '\(newName)'"
                }
            }
            let commitCandidates = ["Fertig", "Done", "Return", "return", "Eingabe", "Öffnen", "Go"]
            var committed = false
            for label in commitCandidates {
                let btn = keyboard.buttons[label].firstMatch
                if btn.exists && btn.isHittable {
                    btn.tap()
                    committed = true
                    break
                }
            }
            if !committed {
                keyboard.coordinate(withNormalizedOffset: CGVector(dx: 0.90, dy: 0.88)).tap()
            }
        }

        // Wait for navigation bar title button to reflect the renamed document
        let titleUpdated = waitUntil({
            let navBar = app.navigationBars.firstMatch
            return navBar.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", newName)).firstMatch.exists
                || navBar.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", newName)).firstMatch.exists
        }, timeout: 8)
        if !titleUpdated {
            return "Title did not update to '\(newName)' (navBar buttons: \(app.navigationBars.firstMatch.buttons.allElementsBoundByIndex.map(\.label)))"
        }
        return nil
    }

    @MainActor
    private func reopenDocument(named name: String, in app: XCUIApplication, editor: XCUIElement) -> Bool {
        let predicate = NSPredicate(format: "label CONTAINS[c] %@", name)
        let fileCollection = app.collectionViews["File View"].firstMatch
        let candidateCell = fileCollection.cells.matching(predicate).firstMatch
        let fallbackCell = app.cells.matching(predicate).firstMatch
        let fallbackLabel = app.staticTexts.matching(predicate).firstMatch

        let found = waitUntil({
            candidateCell.exists || fallbackCell.exists || fallbackLabel.exists
        }, timeout: 10)
        guard found else { return false }

        let target = candidateCell.exists ? candidateCell : (fallbackCell.exists ? fallbackCell : fallbackLabel)
        target.tap()

        // Retry once if iOS Simulator fileproviderd briefly shows a transient alert
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            if editor.exists { return true }
            let alert = app.alerts.firstMatch
            if alert.exists {
                let okBtn = alert.buttons["OK"].firstMatch
                if okBtn.exists && okBtn.isHittable {
                    okBtn.tap()
                    RunLoop.current.run(until: Date().addingTimeInterval(0.5))
                    if target.exists && target.isHittable {
                        target.tap()
                    }
                }
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return editor.exists
    }

    /// Taps `Create Document` / `Dokument erstellen` and waits for `iosMarkdownEditor`.
    /// Only retries on recognized transient iOS Simulator FileProvider warmup alerts — never silently
    /// dismisses arbitrary app errors or masks creation failures by opening a stale existing file.
    @MainActor
    private func createAndOpenDocument(
        in app: XCUIApplication,
        createButton: XCUIElement,
        editor: XCUIElement
    ) -> Bool {
        let maxAttempts = 5
        for attempt in 0..<maxAttempts {
            if createButton.exists && createButton.isHittable {
                createButton.tap()
            }
            let deadline = Date().addingTimeInterval(8)
            while Date() < deadline {
                if editor.exists {
                    return true
                }
                let alert = app.alerts.firstMatch
                if alert.exists {
                    let alertText = alert.staticTexts.allElementsBoundByIndex
                        .map(\.label)
                        .joined(separator: " | ")
                    let lower = alertText.lowercased()
                    let isTransientFileProviderAlert = lower.contains("com.apple.documentmanager")
                        || lower.contains("fileprovider")
                        || lower.contains("communicated with a helper")
                        || lower.contains("hilfsprogramm")
                        || lower.contains("temporarily unavailable")
                        || lower.contains("vorübergehend nicht verfügbar")
                    if isTransientFileProviderAlert {
                        let okBtn = alert.buttons["OK"].firstMatch
                        if okBtn.exists && okBtn.isHittable {
                            okBtn.tap()
                            RunLoop.current.run(until: Date().addingTimeInterval(0.6))
                        }
                        if attempt + 1 < maxAttempts, lower.contains("com.apple.documentmanager") {
                            // iOS 26/27 Simulator `LocalStorageFileProvider` can return FP -1005 /
                            // DOCErrorDomain 1 while indexing a freshly installed app container,
                            // leaving `UIDocumentBrowserViewController`'s creation lock wedged.
                            // Terminate, give FileProvider a brief settle window, and relaunch cleanly.
                            app.terminate()
                            RunLoop.current.run(until: Date().addingTimeInterval(2.0))
                            app.launch()
                            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
                            _ = waitUntilHittable(createButton, timeout: 12)
                        }
                        break
                    } else {
                        XCTFail("Unexpected alert while creating document: \(alertText)")
                        return false
                    }
                }
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            }
            if editor.exists { return true }
        }
        return editor.waitForExistence(timeout: 4)
    }

    @MainActor
    private func waitForFileExporter(in app: XCUIApplication, timeout: TimeInterval) -> Bool {
        waitUntil({
            let cancelPredicate = NSPredicate(format: "label == 'Abbrechen' OR label == 'Cancel'")
            let savePredicate = NSPredicate(format: "label == 'Sichern' OR label == 'Save' OR label == 'Bewegen' OR label == 'Move'")
            return app.buttons.matching(cancelPredicate).firstMatch.exists
                || app.buttons.matching(savePredicate).firstMatch.exists
                || app.navigationBars.buttons.matching(cancelPredicate).firstMatch.exists
        }, timeout: timeout)
    }

    @MainActor
    private func dismissFileExporter(in app: XCUIApplication) {
        RunLoop.current.run(until: Date().addingTimeInterval(0.35))
        let cancelCandidates = [
            app.navigationBars.buttons["Abbrechen"].firstMatch,
            app.navigationBars.buttons["Cancel"].firstMatch,
            app.buttons["Abbrechen"].firstMatch,
            app.buttons["Cancel"].firstMatch,
            app.buttons["Schließen"].firstMatch,
            app.buttons["Close"].firstMatch
        ]
        for button in cancelCandidates where button.exists && button.isHittable {
            button.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
            return
        }
        // Fallback swipe down on sheet
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.90))
        start.press(forDuration: 0.05, thenDragTo: end)
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
    }

    @MainActor
    private func waitUntil(_ condition: () -> Bool, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        }
        return condition()
    }

    @MainActor
    private func waitUntilHittable(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        waitUntil({
            guard element.exists && element.isHittable else { return false }
            let frame = element.frame
            return frame.width > 10 && frame.height > 10 && frame.minX >= 0 && frame.minY >= 0
        }, timeout: timeout)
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
    private func findCreateDocumentButton(in app: XCUIApplication, preferredTitle: String) -> XCUIElement {
        let preferred = app.buttons[preferredTitle].firstMatch
        if preferred.exists { return preferred }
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
            "iosAgentMenuButton",
            "iosShareMenuButton",
            "iosUndoButton",
            "iosRedoButton",
            "BackButton"
        ]
        let excludedLabels: Set<String> = [
            "Zurück", "Back", "Dokumente", "Documents", "Verlauf", "Recents",
            "Widerrufen", "Wiederholen", "Undo", "Redo",
            "Formatieren", "Format", "Agent", "Teilen", "Share",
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
    private func findRenameAction(in app: XCUIApplication, preferredTitle: String) -> XCUIElement {
        let btn = app.buttons[preferredTitle].firstMatch
        if btn.exists { return btn }
        let predicate = NSPredicate(format: "label == 'Umbenennen' OR label == 'Rename'")
        let fallbackBtn = app.buttons.matching(predicate).firstMatch
        if fallbackBtn.exists { return fallbackBtn }
        return app.collectionViews.buttons.matching(predicate).firstMatch
    }

    @MainActor
    private func shareSheetElement(in app: XCUIApplication) -> XCUIElement {
        let predicate = NSPredicate(
            format: "identifier == 'ActivityListView' OR identifier == 'UIActivityContentView' OR label == 'Kopieren' OR label == 'Copy' OR label == 'Schließen' OR label == 'Close'"
        )
        return app.descendants(matching: .any).matching(predicate).firstMatch
    }

    @MainActor
    private func waitForShareSheet(in app: XCUIApplication, timeout: TimeInterval) -> Bool {
        shareSheetElement(in: app).waitForExistence(timeout: timeout)
    }

    @MainActor
    private func dismissShareSheet(in app: XCUIApplication) {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        // Let the sheet/popover presentation animation settle before dismissing
        RunLoop.current.run(until: Date().addingTimeInterval(0.35))

        for attempt in 0..<3 {
            let closeButtons = [
                app.buttons["Schließen"].firstMatch,
                app.buttons["Close"].firstMatch,
                app.buttons["Abbrechen"].firstMatch,
                app.buttons["Cancel"].firstMatch
            ]
            var tappedClose = false
            for button in closeButtons where button.exists && button.isHittable {
                button.tap()
                tappedClose = true
                break
            }

            if !tappedClose {
                if isPad {
                    // Tap well away from top-right popover and top-left back button
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5)).tap()
                } else if attempt == 0 {
                    // iOS 26 presents a half-height sheet without a Close button; tap the dimmed scrim above it
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.28)).tap()
                } else {
                    // Fallback: swipe down on the sheet grabber area
                    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
                    let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.96))
                    start.press(forDuration: 0.05, thenDragTo: end)
                }
            }

            if shareSheetElement(in: app).waitForNonExistence(timeout: 2.5) {
                return
            }
        }
    }

    @MainActor
    private func dismissPopoverOrMenu(in app: XCUIApplication, fallbackTarget: XCUIElement?) {
        let dismissCoord = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        dismissCoord.tap()
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        if let fallbackTarget, fallbackTarget.exists && fallbackTarget.isHittable {
            fallbackTarget.tap()
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
    }
}
