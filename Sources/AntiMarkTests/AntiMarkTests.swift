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

    func testAppleNotesBundleRoundTripPreservesDirectoryAndAttachments() throws {
        let root = try goldenMasterRoot()
        let sourceBundle = root.appendingPathComponent("Attachments Note")

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("AntiMarkBundleRT-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let copiedBundle = tempRoot.appendingPathComponent("Attachments Note")
        try FileManager.default.copyItem(at: sourceBundle, to: copiedBundle)

        let mdURL = copiedBundle.appendingPathComponent("Attachments Note.md")
        let store = DocumentStore()
        let beforeBundle = store.inspectBundle(markdownFileURL: mdURL)
        XCTAssertTrue(beforeBundle.hasAttachmentsDirectory)
        XCTAssertEqual(beforeBundle.attachmentFiles.count, 6)

        // Snapshot all attachment byte payloads before editing
        var beforePayloads: [String: Data] = [:]
        for file in beforeBundle.attachmentFiles {
            beforePayloads[file.lastPathComponent] = try Data(contentsOf: file)
        }

        // Open, resolve every attachment reference, toggle a checkbox, and save
        let originalText = try store.readText(at: mdURL)
        let engine = MarkdownEngine()
        let resolver = AssetResolver(documentURL: mdURL)

        let refs = engine.extractAttachmentReferences(from: originalText)
        XCTAssertEqual(refs.count, 6)
        for ref in refs {
            let resolvedURL = try XCTUnwrap(resolver.resolveLocalFileURL(for: ref.rawDestination))
            XCTAssertTrue(FileManager.default.fileExists(atPath: resolvedURL.path), "Missing resolved asset: \(ref.rawDestination)")
        }

        let edited = engine.toggleCheckbox(in: originalText, atCheckboxIndex: 0)
        try store.writeText(edited, to: mdURL)

        // Verify round-trip: Attachments folder untouched, links intact, edited markdown saved
        let afterBundle = store.inspectBundle(markdownFileURL: mdURL)
        XCTAssertEqual(afterBundle.attachmentFiles.map(\.lastPathComponent), beforeBundle.attachmentFiles.map(\.lastPathComponent))
        for file in afterBundle.attachmentFiles {
            XCTAssertEqual(try Data(contentsOf: file), beforePayloads[file.lastPathComponent])
        }
        let reloaded = try store.readText(at: mdURL)
        XCTAssertEqual(reloaded, edited)
        XCTAssertEqual(engine.toggleCheckbox(in: reloaded, atCheckboxIndex: 0), originalText)
    }
}
