import Testing
@testable import CoreMarkdown

@Suite("CoreMarkdown Smoke Tests")
struct CoreMarkdownSmokeTests {
    @Test("Parses basic heading and paragraph")
    func parsesBasicDocument() {
        let engine = MarkdownEngine()
        let count = engine.topLevelBlockCount(in: "# AntiMark\n\nHello World\n")
        #expect(count == 2)
    }
}
