import CoreMarkdown
import SwiftUI

struct ContentView: View {
    @Binding var document: MarkdownDocument
    let fileURL: URL?

    private let engine = MarkdownEngine()

    var body: some View {
        HSplitView {
            TextEditor(text: $document.text)
                .font(.system(.body, design: .monospaced))
                .accessibilityIdentifier("markdownEditor")
                .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 8) {
                Text("AntiMark Preview")
                    .font(.headline)
                    .accessibilityIdentifier("previewHeader")
                Text("Top-level blocks: \(engine.topLevelBlockCount(in: document.text))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("previewBlockCount")
                if let fileURL {
                    Text(fileURL.lastPathComponent)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
            }
            .padding()
            .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}
