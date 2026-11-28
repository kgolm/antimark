import XCTest

final class AntiMarkUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testApplicationLaunchesAndTogglesPanes() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))

        // Ensure a document window is open (macOS DocumentGroup may open an open-panel or untitled doc)
        if !app.textViews["markdownEditor"].waitForExistence(timeout: 3) {
            app.typeKey("n", modifierFlags: [.command])
        }

        let editor = app.textViews["markdownEditor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5), "Markdown source editor must appear in document window")

        let preview = app.webViews.firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 5), "Live preview WebView must appear in split mode")

        // Type Markdown and verify status bar updates
        editor.click()
        editor.typeText("# AntiMark UI Test\n\n- [ ] Task item")

        let statusSummary = app.staticTexts["statusBarSummary"]
        XCTAssertTrue(statusSummary.waitForExistence(timeout: 3))

        let paneModeText = app.staticTexts["statusBarPaneMode"]
        XCTAssertTrue(paneModeText.waitForExistence(timeout: 3))
        XCTAssertEqual(paneModeText.value as? String, "Split")

        // Switch to Editor Only (⌃⌘1)
        app.typeKey("1", modifierFlags: [.control, .command])
        XCTAssertEqual(paneModeText.value as? String, "Editor")
        XCTAssertTrue(editor.exists)

        // Switch to Preview Only (⌃⌘3)
        app.typeKey("3", modifierFlags: [.control, .command])
        XCTAssertEqual(paneModeText.value as? String, "Preview")
        XCTAssertTrue(preview.waitForExistence(timeout: 3))

        // Switch back to Split (⌃⌘2)
        app.typeKey("2", modifierFlags: [.control, .command])
        XCTAssertEqual(paneModeText.value as? String, "Split")
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
    }
}
