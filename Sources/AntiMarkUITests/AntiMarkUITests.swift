import XCTest

final class AntiMarkUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testApplicationLaunchesTogglesPanesAndAppliesAppleNotesHotkeys() throws {
        let app = XCUIApplication()
        // Force deterministic English locale for primary UI smoke test & ignore prior manual state
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(en)"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))

        // Always open a fresh untitled document window for deterministic testing
        app.typeKey("n", modifierFlags: [.command])

        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 5))

        let editor = window.textViews["markdownEditor"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5), "Markdown source editor must appear in document window")

        let preview = window.webViews.firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 5), "Live preview WebView must appear in split mode")

        // Type text and apply Apple Notes hotkeys: ⇧⌘H (H2 Heading), ⇧⌘B (Body), ⇧⌘L (Checklist), ⇧⌘U (Toggle Complete)
        editor.click()
        editor.typeText("Heading Line")
        app.typeKey("h", modifierFlags: [.shift, .command])
        XCTAssertTrue(((editor.value as? String) ?? "").contains("## Heading Line"))

        // Convert Heading back to Body with ⇧⌘B
        app.typeKey("b", modifierFlags: [.shift, .command])
        XCTAssertFalse(((editor.value as? String) ?? "").contains("## "))

        // Convert to Checklist with ⇧⌘L and mark complete with ⇧⌘U
        app.typeKey("l", modifierFlags: [.shift, .command])
        XCTAssertTrue(((editor.value as? String) ?? "").contains("- [ ] Heading Line"))

        app.typeKey("u", modifierFlags: [.shift, .command])
        XCTAssertTrue(((editor.value as? String) ?? "").contains("- [x] Heading Line"))

        let statusSummary = window.staticTexts["statusBarSummary"].firstMatch
        XCTAssertTrue(statusSummary.waitForExistence(timeout: 3))

        let paneModeText = window.staticTexts["statusBarPaneMode"].firstMatch
        XCTAssertTrue(paneModeText.waitForExistence(timeout: 3))
        XCTAssertEqual(paneModeText.value as? String, "Split")

        // Verify live WKWebView preview actually renders the typed document content
        let renderedPreviewText = preview.staticTexts.matching(
            NSPredicate(format: "value CONTAINS[c] 'Heading Line' OR label CONTAINS[c] 'Heading Line'")
        ).firstMatch
        XCTAssertTrue(
            renderedPreviewText.waitForExistence(timeout: 6),
            "Live WKWebView preview must render typed Markdown content ('Heading Line')"
        )

        // Switch to Editor Only (⌃⌘1), Preview Only (⌃⌘3), and back to Split (⌃⌘2)
        // and verify NSTextView + Undo stack survive every pane transition intact!
        let textBeforeModeSwitch = (editor.value as? String) ?? ""
        XCTAssertTrue(textBeforeModeSwitch.contains("- [x] Heading Line"))

        app.typeKey("1", modifierFlags: [.control, .command])
        XCTAssertEqual(paneModeText.value as? String, "Editor")

        app.typeKey("3", modifierFlags: [.control, .command])
        XCTAssertEqual(paneModeText.value as? String, "Preview")
        XCTAssertTrue(preview.waitForExistence(timeout: 3))
        XCTAssertTrue(renderedPreviewText.waitForExistence(timeout: 5), "Preview-only mode must display rendered HTML text")

        // Hard assertion: triggering ⌘F from Preview Only must auto-switch to Split, reveal Search bar & editor, and match text
        app.typeKey("f", modifierFlags: [.command])
        let previewSearchField = window.textFields["searchQueryField"].firstMatch
        XCTAssertTrue(previewSearchField.waitForExistence(timeout: 4), "⌘F in Preview Only must open inline Search bar")
        XCTAssertEqual(paneModeText.value as? String, "Split", "⌘F in Preview Only must auto-switch back to Split mode")
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "⌘F in Preview Only must reveal the mounted editor")
        previewSearchField.click()
        app.typeKey("a", modifierFlags: [.command])
        previewSearchField.typeText("Heading")
        let searchCounter = window.staticTexts["searchMatchCounter"].firstMatch
        XCTAssertTrue(searchCounter.waitForExistence(timeout: 4), "Search bar must display match counter")
        let statusVal = (searchCounter.value as? String) ?? searchCounter.label
        XCTAssertTrue(statusVal.contains("1"), "Search from Preview Only must locate 'Heading' in editor (got: \(statusVal))")
        app.typeKey(.escape, modifierFlags: [])

        // Hard assertion: Undo (⌘Z) after Split -> Editor -> Preview -> Split must revert `- [x]` back to `- [ ]`
        editor.click()
        app.typeKey("z", modifierFlags: [.command])
        let textAfterUndo = (editor.value as? String) ?? ""
        XCTAssertNotEqual(
            textAfterUndo,
            textBeforeModeSwitch,
            "⌘Z after pane mode switches must undo the prior edit (proving NSTextView and Undo stack were preserved)"
        )
        XCTAssertTrue(
            textAfterUndo.contains("- [ ] Heading Line"),
            "Undo after mode switches should revert checkbox toggle back to '- [ ] Heading Line' (got: \(textAfterUndo))"
        )
        // Redo (⇧⌘Z) restores the exact state cleanly
        app.typeKey("z", modifierFlags: [.shift, .command])
        XCTAssertEqual((editor.value as? String) ?? "", textBeforeModeSwitch, "⇧⌘Z must redo cleanly after Undo")

        // Verify File menu places AntiMark's single "Save As…" directly below "Save" (and Duplicate below it)
        let fileMenuBarItem = app.menuBars.menuBarItems["File"]
        XCTAssertTrue(fileMenuBarItem.waitForExistence(timeout: 3))
        fileMenuBarItem.click()

        let fileMenuItems = fileMenuBarItem.menus.firstMatch.menuItems.allElementsBoundByIndex
            .map(\.title)
            .filter { !$0.isEmpty }
        let saveAsMatches = fileMenuItems.filter { $0 == "Save As…" || $0 == "Save As..." }
        XCTAssertEqual(saveAsMatches.count, 1, "Expected exactly one Save As… entry in File menu; items: \(fileMenuItems)")

        if let saveIdx = fileMenuItems.firstIndex(of: "Save"),
           let saveAsIdx = fileMenuItems.firstIndex(where: { $0 == "Save As…" || $0 == "Save As..." }) {
            XCTAssertEqual(saveAsIdx, saveIdx + 1, "Save As… must appear directly below Save; items: \(fileMenuItems)")
            if let dupIdx = fileMenuItems.firstIndex(of: "Duplicate") {
                XCTAssertEqual(dupIdx, saveIdx + 2, "Duplicate must appear below Save As…; items: \(fileMenuItems)")
            }
        } else {
            XCTFail("Expected both Save and Save As… in File menu; found: \(fileMenuItems)")
        }
        // Dismiss menu
        app.typeKey(.escape, modifierFlags: [])

        // V13-H2: Open non-modal In-App Help window via Help menu, switch topics, and verify document state is untouched
        let editorBeforeHelp = (editor.value as? String) ?? ""

        let helpMenuBarItem = app.menuBars.menuBarItems["Help"]
        XCTAssertTrue(helpMenuBarItem.waitForExistence(timeout: 3))
        helpMenuBarItem.click()

        let antiMarkHelpItem = helpMenuBarItem.menus.firstMatch.menuItems["AntiMark Help"]
        XCTAssertTrue(antiMarkHelpItem.waitForExistence(timeout: 3), "Help menu must expose 'AntiMark Help'")
        antiMarkHelpItem.click()

        let helpWindow = app.windows["AntiMark Help"]
        XCTAssertTrue(helpWindow.waitForExistence(timeout: 5), "V13-H2: AntiMark Help window must open non-modally")
        XCTAssertTrue(helpWindow.webViews.firstMatch.waitForExistence(timeout: 5), "V13-H2: Help window must render offline Markdown WebView")

        let agenticTopicButton = helpWindow.buttons["helpTopic_agentic-formats"]
        if agenticTopicButton.waitForExistence(timeout: 3) {
            agenticTopicButton.click()
        }

        // Close Help window and verify the document window's content was never mutated
        helpWindow.buttons[XCUIIdentifierCloseWindow].click()
        XCTAssertEqual((editor.value as? String) ?? "", editorBeforeHelp, "V13-H2: Opening/closing Help must not alter document text")

        // Also smoke-test inline Search bar toggle (`⌘F` -> open, `Esc` -> close)
        editor.click()
        app.typeKey("f", modifierFlags: [.command])
        let searchField = window.textFields["searchQueryField"].firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 3), "⌘F must reveal inline Search bar")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertEqual((editor.value as? String) ?? "", editorBeforeHelp)

        // V14-H1 (UI E2E): Verify top-level `Agent` menu -> Insert YAML Frontmatter (idempotent + atomic ⌘Z undo)
        let agentMenuBarItem = app.menuBars.menuBarItems["Agent"]
        XCTAssertTrue(agentMenuBarItem.waitForExistence(timeout: 3), "V14-H1: Dedicated top-level Agent menu must exist")
        agentMenuBarItem.click()

        let insertFMItem = agentMenuBarItem.menus.firstMatch.menuItems["Insert YAML Frontmatter"]
        XCTAssertTrue(insertFMItem.waitForExistence(timeout: 3))
        insertFMItem.click()

        let afterInsert = (editor.value as? String) ?? ""
        XCTAssertTrue(afterInsert.hasPrefix("---\nname: untitled\n"), "V14-H1: Insert YAML Frontmatter must prepend valid YAML block; got: \(afterInsert)")

        // Triggering Insert YAML Frontmatter a second time must never duplicate frontmatter
        agentMenuBarItem.click()
        insertFMItem.click()
        XCTAssertEqual((editor.value as? String) ?? "", afterInsert, "V14-H1: Repeated Insert YAML Frontmatter must be idempotent")

        // Single ⌘Z undo restores exact prior content
        app.typeKey("z", modifierFlags: [.command])
        XCTAssertEqual((editor.value as? String) ?? "", editorBeforeHelp, "V14-H1: Single ⌘Z must undo YAML frontmatter insertion")

        // Verify About AntiMark window in English
        let appMenuBarItem = app.menuBars.menuBarItems["AntiMark"]
        XCTAssertTrue(appMenuBarItem.waitForExistence(timeout: 3))
        appMenuBarItem.click()
        let aboutItem = appMenuBarItem.menus.firstMatch.menuItems["About AntiMark"]
        XCTAssertTrue(aboutItem.waitForExistence(timeout: 3))
        aboutItem.click()

        let aboutWindow = app.windows["About AntiMark"]
        XCTAssertTrue(aboutWindow.waitForExistence(timeout: 5), "V15-A1: About AntiMark window must open")
        XCTAssertEqual(aboutWindow.staticTexts["aboutTagline"].value as? String, "A lean, native Markdown editor built for agentic workflows.")
        XCTAssertEqual(aboutWindow.staticTexts["aboutCopyright"].value as? String, "© 2026 Kilian Golm")
        aboutWindow.buttons[XCUIIdentifierCloseWindow].click()
        XCTAssertEqual((editor.value as? String) ?? "", editorBeforeHelp)

        // V16-U1 (EN): Section & XML Prompt Tag Folding via View -> Folding menu & shortcuts (zero text mutation)
        editor.click()
        app.typeKey("a", modifierFlags: [.command])
        editor.typeText("# Fold Root\n## Section One\nBody line one\n<context>\nHidden XML body\n</context>\n## Section Two\nTail line")
        let textBeforeFold = (editor.value as? String) ?? ""

        let viewMenu = app.menuBars.menuBarItems["View"]
        XCTAssertTrue(viewMenu.waitForExistence(timeout: 3))
        viewMenu.click()
        let foldingSubmenu = viewMenu.menus.firstMatch.menuItems["Folding"]
        XCTAssertTrue(foldingSubmenu.waitForExistence(timeout: 3), "V16-U1: English View menu must expose 'Folding' submenu")
        app.typeKey(.escape, modifierFlags: [])

        // Fold All (`⌥⇧⌘←`) -> status bar folded indicator appears, raw editor text stays byte-identical
        app.typeKey(.leftArrow, modifierFlags: [.option, .shift, .command])
        let foldedBadge = window.buttons["statusBarFoldedCount"].firstMatch
        XCTAssertTrue(foldedBadge.waitForExistence(timeout: 3), "V16-U1: Fold All must show folded count badge in status bar")
        XCTAssertEqual((editor.value as? String) ?? "", textBeforeFold, "V16-U1: Fold All must never alter document text")

        // Unfold All (`⌥⇧⌘→`) -> status bar folded badge disappears, raw editor text stays byte-identical
        app.typeKey(.rightArrow, modifierFlags: [.option, .shift, .command])
        XCTAssertTrue(foldedBadge.waitForNonExistence(timeout: 3), "V16-U1: Unfold All must clear folded count badge")
        XCTAssertEqual((editor.value as? String) ?? "", textBeforeFold, "V16-U1: Unfold All must never alter document text")

        // V17-U1 (EN): Outgoing File -> Share submenu, Toolbar Share menu & zero unlocalized key leaks
        let shareToolbarButton = window.descendants(matching: .any)["toolbarShareMenu"].firstMatch
        XCTAssertTrue(shareToolbarButton.waitForExistence(timeout: 3), "V17-U1: English toolbar must expose Share button")

        fileMenuBarItem.click()
        let shareSubmenuEn = fileMenuBarItem.menus.firstMatch.menuItems["Share"]
        XCTAssertTrue(shareSubmenuEn.waitForExistence(timeout: 3), "V17-U1: English File menu must expose 'Share' submenu")
        shareSubmenuEn.hover()
        let shareChildTitlesEn = shareSubmenuEn.menus.firstMatch.menuItems.allElementsBoundByIndex
            .map(\.title)
            .filter { !$0.isEmpty }
        for expected in [
            "Markdown (Text)…",
            "Markdown File (.md)…",
            "Rich Text / HTML (Apple Notes & Mail)…",
            "PDF (.pdf)…",
            "Word Document (.docx)…",
            "Apple Pages (.pages)…",
            "Agent Context Bundle (.xml)…",
            "Open in Default App",
            "Save to iCloud Drive…"
        ] {
            XCTAssertTrue(shareChildTitlesEn.contains(expected), "V17-U1 (EN): Missing Share format '\(expected)'; found: \(shareChildTitlesEn)")
        }
        XCTAssertFalse(shareChildTitlesEn.contains { $0.hasPrefix("menu.") }, "V17-U1 (EN): Unlocalized key leaked into Share submenu")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertEqual((editor.value as? String) ?? "", textBeforeFold, "V17-U1 (EN): Inspecting Share menu must never alter document text")
    }

    @MainActor
    func testGermanLocalizationMenusAboutAndHelpV15L3() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES", "-AppleLanguages", "(de)"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))

        // Open fresh untitled document window
        app.typeKey("n", modifierFlags: [.command])
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 5))

        let editor = window.textViews["markdownEditor"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.click()
        editor.typeText("Hallo Welt")
        let originalText = (editor.value as? String) ?? ""

        // 1. German pane mode label (`Geteilt`)
        let paneModeText = window.staticTexts["statusBarPaneMode"].firstMatch
        XCTAssertTrue(paneModeText.waitForExistence(timeout: 3))
        XCTAssertEqual(paneModeText.value as? String, "Geteilt", "V15-L3: Split pane label must be localized to 'Geteilt'")

        // 2. German Ablage menu: single `Sichern unter…` directly below `Sichern` (no English Save As…)
        let fileMenu = app.menuBars.menuBarItems["Ablage"]
        XCTAssertTrue(fileMenu.waitForExistence(timeout: 3), "V15-L3: German File menu must be titled 'Ablage'")
        fileMenu.click()

        let fileItems = fileMenu.menus.firstMatch.menuItems.allElementsBoundByIndex
            .map(\.title)
            .filter { !$0.isEmpty }
        XCTAssertFalse(fileItems.contains("Save As…"), "V15-L3: English 'Save As…' must not appear in German Ablage menu")
        let sichernUnterCount = fileItems.filter { $0 == "Sichern unter…" || $0 == "Sichern unter..." }.count
        XCTAssertEqual(sichernUnterCount, 1, "V15-L3: Expected single 'Sichern unter…'; items: \(fileItems)")
        if let saveIdx = fileItems.firstIndex(of: "Sichern"),
           let saveAsIdx = fileItems.firstIndex(where: { $0 == "Sichern unter…" || $0 == "Sichern unter..." }) {
            XCTAssertEqual(saveAsIdx, saveIdx + 1, "V15-L3: 'Sichern unter…' must sit directly below 'Sichern'")
        } else {
            XCTFail("V15-L3: Expected 'Sichern' and 'Sichern unter…' in Ablage menu; items: \(fileItems)")
        }
        app.typeKey(.escape, modifierFlags: [])

        // 3. German Agent menu -> YAML-Frontmatter einfügen + atomic ⌘Z undo
        let agentMenu = app.menuBars.menuBarItems["Agent"]
        XCTAssertTrue(agentMenu.waitForExistence(timeout: 3))
        agentMenu.click()
        let insertFM = agentMenu.menus.firstMatch.menuItems["YAML-Frontmatter einfügen"]
        XCTAssertTrue(insertFM.waitForExistence(timeout: 3), "V15-L3: Agent menu must expose German 'YAML-Frontmatter einfügen'")
        insertFM.click()
        XCTAssertTrue(((editor.value as? String) ?? "").hasPrefix("---\nname: untitled\n"))
        app.typeKey("z", modifierFlags: [.command])
        XCTAssertEqual((editor.value as? String) ?? "", originalText)

        // 4. German Hilfe menu -> AntiMark-Hilfe window with German Best Practices & localized sidebar
        let helpMenu = app.menuBars.menuBarItems["Hilfe"]
        XCTAssertTrue(helpMenu.waitForExistence(timeout: 3), "V15-L3: German Help menu must be titled 'Hilfe'")
        helpMenu.click()
        let helpItem = helpMenu.menus.firstMatch.menuItems["AntiMark-Hilfe"]
        XCTAssertTrue(helpItem.waitForExistence(timeout: 3))
        helpItem.click()

        let helpWindow = app.windows["AntiMark-Hilfe"]
        XCTAssertTrue(helpWindow.waitForExistence(timeout: 5), "V15-L3: German Help window 'AntiMark-Hilfe' must open")
        XCTAssertTrue(helpWindow.webViews.firstMatch.waitForExistence(timeout: 5))
        let bestPracticesBtn = helpWindow.descendants(matching: .any)["helpTopic_best-practices"].firstMatch
        let shortcutsBtn = helpWindow.descendants(matching: .any)["helpTopic_keyboard-shortcuts"].firstMatch
        XCTAssertTrue(bestPracticesBtn.waitForExistence(timeout: 3), "V15-L3: Help sidebar must expose Best Practices topic")
        XCTAssertTrue(shortcutsBtn.waitForExistence(timeout: 3), "V15-L3: Help sidebar must expose German Tastaturkürzel topic")
        bestPracticesBtn.click()
        helpWindow.buttons[XCUIIdentifierCloseWindow].click()

        // 5. German About box (`Über AntiMark`) preserves © 2026 Kilian Golm AND English tagline
        let appMenu = app.menuBars.menuBarItems["AntiMark"]
        XCTAssertTrue(appMenu.waitForExistence(timeout: 3))
        appMenu.click()
        let aboutDeItem = appMenu.menus.firstMatch.menuItems["Über AntiMark"]
        XCTAssertTrue(aboutDeItem.waitForExistence(timeout: 3))
        aboutDeItem.click()

        let aboutWindow = app.windows["Über AntiMark"]
        XCTAssertTrue(aboutWindow.waitForExistence(timeout: 5), "V15-L3: German About window 'Über AntiMark' must open")
        XCTAssertEqual(aboutWindow.staticTexts["aboutTagline"].value as? String, "A lean, native Markdown editor built for agentic workflows.")
        XCTAssertEqual(aboutWindow.staticTexts["aboutCopyright"].value as? String, "© 2026 Kilian Golm")
        aboutWindow.buttons[XCUIIdentifierCloseWindow].click()

        // Document content remained completely untouched across Help & About interactions
        XCTAssertEqual((editor.value as? String) ?? "", originalText)

        // 6. V16-U1 (DE): German Darstellung -> Einklappen menu & Fold All / Unfold All shortcuts (no English leaks)
        editor.click()
        app.typeKey("a", modifierFlags: [.command])
        editor.typeText("# Kapitel\n## Abschnitt A\nInhalt A\n<context>\nVerborgener Kontext\n</context>\n## Abschnitt B\nEnde")
        let germanTextBeforeFold = (editor.value as? String) ?? ""

        let viewMenuDe = app.menuBars.menuBarItems["Darstellung"]
        XCTAssertTrue(viewMenuDe.waitForExistence(timeout: 3), "V16-U1: German View menu must be titled 'Darstellung'")
        viewMenuDe.click()
        let viewItemsDe = viewMenuDe.menus.firstMatch.menuItems.allElementsBoundByIndex.map(\.title)
        XCTAssertTrue(viewItemsDe.contains("Einklappen"), "V16-U1: Darstellung menu must contain 'Einklappen'; found: \(viewItemsDe)")
        XCTAssertFalse(viewItemsDe.contains("Folding"), "V16-U1: English 'Folding' must not leak into German Darstellung menu")
        app.typeKey(.escape, modifierFlags: [])

        app.typeKey(.leftArrow, modifierFlags: [.option, .shift, .command])
        let foldedBadgeDe = window.buttons["statusBarFoldedCount"].firstMatch
        XCTAssertTrue(foldedBadgeDe.waitForExistence(timeout: 3), "V16-U1: German Fold All must show folded badge in status bar")
        XCTAssertEqual((editor.value as? String) ?? "", germanTextBeforeFold, "V16-U1: Folding in DE must never alter document text")

        // Clicking the status bar badge unfolds all sections cleanly
        foldedBadgeDe.click()
        XCTAssertTrue(foldedBadgeDe.waitForNonExistence(timeout: 3), "V16-U1: Clicking folded badge must unfold all sections")
        XCTAssertEqual((editor.value as? String) ?? "", germanTextBeforeFold)

        // 7. V17-U1 (DE): German Ablage -> Teilen submenu, Toolbar Share button & zero English/key leaks
        let shareToolbarDe = window.descendants(matching: .any)["toolbarShareMenu"].firstMatch
        XCTAssertTrue(shareToolbarDe.waitForExistence(timeout: 3), "V17-U1 (DE): German toolbar must expose Share button")

        fileMenu.click()
        let shareSubmenuDe = fileMenu.menus.firstMatch.menuItems["Teilen"]
        XCTAssertTrue(shareSubmenuDe.waitForExistence(timeout: 3), "V17-U1 (DE): German Ablage menu must expose 'Teilen' submenu")
        shareSubmenuDe.hover()
        let shareChildTitlesDe = shareSubmenuDe.menus.firstMatch.menuItems.allElementsBoundByIndex
            .map(\.title)
            .filter { !$0.isEmpty }
        for expected in [
            "Markdown (Text)…",
            "Markdown-Datei (.md)…",
            "Rich Text / HTML (Apple Notizen & Mail)…",
            "PDF (.pdf)…",
            "Word-Dokument (.docx)…",
            "Apple Pages (.pages)…",
            "Agent-Kontext-Bundle (.xml)…",
            "In Standard-App öffnen",
            "In iCloud Drive sichern…"
        ] {
            XCTAssertTrue(shareChildTitlesDe.contains(expected), "V17-U1 (DE): Missing Share format '\(expected)'; found: \(shareChildTitlesDe)")
        }
        XCTAssertFalse(shareChildTitlesDe.contains("Open in Default App"), "V17-U1 (DE): English 'Open in Default App' leaked into German Teilen menu")
        XCTAssertFalse(shareChildTitlesDe.contains("Save to iCloud Drive…"), "V17-U1 (DE): English 'Save to iCloud Drive…' leaked into German Teilen menu")
        XCTAssertFalse(shareChildTitlesDe.contains("Markdown File (.md)…"), "V17-U1 (DE): English Share label leaked into German Teilen menu")
        XCTAssertFalse(shareChildTitlesDe.contains { $0.hasPrefix("menu.") }, "V17-U1 (DE): Unlocalized key leaked into Teilen menu")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertEqual((editor.value as? String) ?? "", germanTextBeforeFold, "V17-U1 (DE): Inspecting Teilen menu must never alter document text")
    }
}
