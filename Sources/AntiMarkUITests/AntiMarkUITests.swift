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
    }
}
