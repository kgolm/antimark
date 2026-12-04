import XCTest

final class AntiMarkUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testApplicationLaunchesTogglesPanesAndAppliesAppleNotesHotkeys() throws {
        let app = XCUIApplication()
        // Prevent macOS from restoring windows left open from manual user sessions
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES"]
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

        // Switch to Editor Only (⌃⌘1), Preview Only (⌃⌘3), and back to Split (⌃⌘2)
        app.typeKey("1", modifierFlags: [.control, .command])
        XCTAssertEqual(paneModeText.value as? String, "Editor")

        app.typeKey("3", modifierFlags: [.control, .command])
        XCTAssertEqual(paneModeText.value as? String, "Preview")
        XCTAssertTrue(preview.waitForExistence(timeout: 3))

        app.typeKey("2", modifierFlags: [.control, .command])
        XCTAssertEqual(paneModeText.value as? String, "Split")
        XCTAssertTrue(editor.waitForExistence(timeout: 3))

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
    }
}
