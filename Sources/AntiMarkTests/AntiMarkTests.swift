import CoreMarkdown
import DocumentIO
import Foundation
import XCTest
@testable import AntiMark

final class AntiMarkTests: XCTestCase {
    func testMarkdownEngineParsesAnonymizedGoldenMasterFixtures() throws {
        let bundle = Bundle(for: Self.self)
        let fixtureRoot = try XCTUnwrap(
            bundle.url(forResource: "GoldenMaster", withExtension: nil),
            "GoldenMaster fixtures folder must be bundled with AntiMarkTests"
        )

        let store = DocumentStore()
        let engine = MarkdownEngine()

        let emptyNoteURL = fixtureRoot
            .appendingPathComponent("Empty Note")
            .appendingPathComponent("Empty Note.md")
        let emptyNote = try store.readText(at: emptyNoteURL)
        XCTAssertTrue(emptyNote.contains("# Empty Note  "))
        XCTAssertTrue(emptyNote.contains("#Fixtures  "))
        XCTAssertGreaterThanOrEqual(engine.topLevelBlockCount(in: emptyNote), 2)

        let attachmentsNoteURL = fixtureRoot
            .appendingPathComponent("Attachments Note")
            .appendingPathComponent("Attachments Note.md")
        let attachmentsNote = try store.readText(at: attachmentsNoteURL)
        XCTAssertTrue(attachmentsNote.contains("![PDF](Attachments/33333333-4444-5555-6666-777777777777.pdf)"))
        XCTAssertTrue(attachmentsNote.contains("- [x] completed checklist item  "))
        XCTAssertGreaterThan(engine.topLevelBlockCount(in: attachmentsNote), 10)
    }

    func testMarkdownDocumentPreservesUTF8RoundTrip() throws {
        let sample = "# Heading  \n  \nBody text with **bold** and `code`.  \n"
        let doc = MarkdownDocument(text: sample)
        XCTAssertEqual(doc.text, sample)
    }
}
