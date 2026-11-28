import CoreMarkdown
import DocumentIO
import Foundation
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
}
