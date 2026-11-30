import Foundation
import Testing
@testable import DocumentIO

@Suite("DocumentIO Storage, Asset Resolution & Adapter Tests")
struct DocumentIOTests {
    private func makeTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AntiMarkIO-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test("Preserves trailing double spaces and Apple Notes line structure on UTF-8 round-trip")
    func preservesTrailingSpaces() throws {
        let store = DocumentStore()
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("note.md")
        let original = "# Title  \n  \n#Fixtures  \n- [ ] Task  \n* Bullet  \n- Dash  \n"
        try store.writeText(original, to: fileURL)
        let loaded = try store.readText(at: fileURL)
        #expect(loaded == original)
    }

    @Test("Inspects Apple Notes bundle without modifying sibling Attachments directory")
    func inspectsBundleWithoutMutation() throws {
        let store = DocumentStore()
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let attachmentsDir = tempDir.appendingPathComponent("Attachments", isDirectory: true)
        try FileManager.default.createDirectory(at: attachmentsDir, withIntermediateDirectories: true)
        let pdfURL = attachmentsDir.appendingPathComponent("33333333-4444-5555-6666-777777777777.pdf")
        let pdfBytes = Data("%PDF-1.4\n%%EOF\n".utf8)
        try pdfBytes.write(to: pdfURL)

        let noteURL = tempDir.appendingPathComponent("Sample Note.md")
        try store.writeText("# Sample Note  \n![PDF](Attachments/33333333-4444-5555-6666-777777777777.pdf)  \n", to: noteURL)

        let info = store.inspectBundle(markdownFileURL: noteURL)
        #expect(info.hasAttachmentsDirectory == true)
        #expect(info.attachmentFiles.count == 1)
        #expect(info.attachmentFiles.first?.lastPathComponent == "33333333-4444-5555-6666-777777777777.pdf")
        #expect(try Data(contentsOf: pdfURL) == pdfBytes)
    }

    @Test("Resolves relative paths across percent-encoding and Unicode NFC/NFD normalization")
    func resolvesUnicodeAndPercentEncodedAssets() throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Simulate macOS NFD decomposed folder and filename on disk
        let nfdFolderName = "Anhänge".decomposedStringWithCanonicalMapping
        let nfdFileName = "Übung Foto.png".decomposedStringWithCanonicalMapping
        let folderURL = tempDir.appendingPathComponent(nfdFolderName, isDirectory: true)
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        let fileURL = folderURL.appendingPathComponent(nfdFileName)
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: fileURL)

        let noteURL = tempDir.appendingPathComponent("Note.md")
        let resolver = AssetResolver(documentURL: noteURL)

        // Query using NFC + percent encoding as commonly written in Markdown
        let nfcEncoded = "Anhänge/Übung%20Foto.png".precomposedStringWithCanonicalMapping
        let resolved = resolver.resolveLocalFileURL(for: nfcEncoded)
        #expect(resolved != nil)
        #expect(FileManager.default.fileExists(atPath: resolved!.path))

        // External links pass through unchanged in preview resolution
        #expect(resolver.resolveForWebPreview("https://apple.com") == "https://apple.com")
        #expect(resolver.resolveLocalFileURL(for: "https://apple.com") == nil)
    }

    @Test("Persists pasted image using Apple Notes Attachments/<UUID>.png convention")
    func savesPastedImageWithAppleNotesConvention() throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let noteURL = tempDir.appendingPathComponent("Note.md")
        try DocumentStore().writeText("# Note\n", to: noteURL)

        let fixedUUID = try #require(UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"))
        let pngData = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A])
        let saved = try AttachmentStorage().saveImage(
            pngData,
            fileExtension: "PNG",
            altText: "Screenshot",
            nextTo: noteURL,
            uuid: fixedUUID
        )

        #expect(saved.relativeMarkdownPath == "Attachments/AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE.png")
        #expect(saved.markdownSnippet == "![Screenshot](Attachments/AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE.png)")
        #expect(try Data(contentsOf: saved.fileURL) == pngData)
    }

    @Test("ExportAdapterRegistry exports Markdown and reports unavailable Pandoc cleanly")
    func testsExportAdapters() throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let mdAdapter = MarkdownExportAdapter()
        let unavailablePandoc = PandocExportAdapter(executableSearchPaths: ["/nonexistent/path/pandoc"])
        let registry = ExportAdapterRegistry(adapters: [mdAdapter, unavailablePandoc])

        #expect(registry.availableFormats == [.markdown])
        #expect(registry.adapter(for: .docx)?.identifier == "de.antimark.adapter.pandoc")

        let outURL = tempDir.appendingPathComponent("exported.md")
        try mdAdapter.export(DocumentExportRequest(markdown: "# Hi  \n", destinationURL: outURL, format: .markdown))
        #expect(try DocumentStore().readText(at: outURL) == "# Hi  \n")

        let docxURL = tempDir.appendingPathComponent("out.docx")
        #expect(throws: AdapterError.toolUnavailable("pandoc")) {
            try unavailablePandoc.export(DocumentExportRequest(markdown: "# Hi", destinationURL: docxURL, format: .docx))
        }
    }

    @Test("Save As optionally copies sibling Attachments folder to a new directory and handles same-directory rename")
    func testsSaveAsWithOptionalAttachmentsCopy() throws {
        let store = DocumentStore()
        let rootDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: rootDir) }

        let sourceDir = rootDir.appendingPathComponent("Original", isDirectory: true)
        let sourceAttachments = sourceDir.appendingPathComponent("Attachments", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceAttachments, withIntermediateDirectories: true)

        let sourceNoteURL = sourceDir.appendingPathComponent("Note.md")
        let noteBody = "# Note  \n![Photo](Attachments/AAA.png)  \n"
        try store.writeText(noteBody, to: sourceNoteURL)
        let imageBytes = Data([0x89, 0x50, 0x4E, 0x47, 0x01, 0x02])
        try imageBytes.write(to: sourceAttachments.appendingPathComponent("AAA.png"))

        // 1. Save As into new folder WITH Attachments copy
        let destWithDir = rootDir.appendingPathComponent("CopiedWithAttachments", isDirectory: true)
        let destWithNote = destWithDir.appendingPathComponent("Note Copy.md")
        let resWith = try store.saveAs(
            text: noteBody,
            from: sourceNoteURL,
            to: destWithNote,
            copyAttachments: true
        )
        #expect(resWith.copiedAttachmentsCount == 1)
        #expect(try store.readText(at: destWithNote) == noteBody)
        let copiedImageURL = destWithDir.appendingPathComponent("Attachments/AAA.png")
        #expect(try Data(contentsOf: copiedImageURL) == imageBytes)

        // 2. Save As into new folder WITHOUT Attachments copy
        let destWithoutDir = rootDir.appendingPathComponent("CopiedWithoutAttachments", isDirectory: true)
        let destWithoutNote = destWithoutDir.appendingPathComponent("Note Only.md")
        let resWithout = try store.saveAs(
            text: noteBody,
            from: sourceNoteURL,
            to: destWithoutNote,
            copyAttachments: false
        )
        #expect(resWithout.copiedAttachmentsCount == 0)
        #expect(try store.readText(at: destWithoutNote) == noteBody)
        #expect(!FileManager.default.fileExists(atPath: destWithoutDir.appendingPathComponent("Attachments").path))

        // 3. Save As into the SAME folder (rename) must not duplicate or fail
        let renamedURL = sourceDir.appendingPathComponent("Note Renamed.md")
        let resSameDir = try store.saveAs(
            text: noteBody,
            from: sourceNoteURL,
            to: renamedURL,
            copyAttachments: true
        )
        #expect(resSameDir.copiedAttachmentsCount == 0)
        #expect(try store.readText(at: renamedURL) == noteBody)
    }
}
