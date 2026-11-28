import Foundation
import Testing
@testable import DocumentIO

@Suite("DocumentIO Smoke Tests")
struct DocumentIOSmokeTests {
    @Test("Preserves trailing double spaces on UTF-8 round-trip")
    func preservesTrailingSpaces() throws {
        let store = DocumentStore()
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("note.md")
        let original = "# Title  \n  \n#Tag  \n"
        try store.writeText(original, to: fileURL)
        let loaded = try store.readText(at: fileURL)
        #expect(loaded == original)
    }
}
