import SwiftUI

@main
struct AntiMarkApp: App {
    @FocusedValue(\.activeEditorActions) private var editorActions

    var body: some Scene {
        DocumentGroup(newDocument: MarkdownDocument()) { file in
            ContentView(document: file.$document, fileURL: file.fileURL)
        }
        .defaultSize(width: 1120, height: 760)
        .commands {
            CommandGroup(after: .toolbar) {
                Divider()
                Button("Editor Only") {
                    editorActions?.setPaneMode(.editorOnly)
                }
                .keyboardShortcut("1", modifiers: [.control, .command])
                .disabled(editorActions == nil)

                Button("Split View") {
                    editorActions?.setPaneMode(.split)
                }
                .keyboardShortcut("2", modifiers: [.control, .command])
                .disabled(editorActions == nil)

                Button("Preview Only") {
                    editorActions?.setPaneMode(.previewOnly)
                }
                .keyboardShortcut("3", modifiers: [.control, .command])
                .disabled(editorActions == nil)

                Button("Toggle Preview Pane") {
                    editorActions?.togglePreviewPane()
                }
                .keyboardShortcut("p", modifiers: [.control, .command])
                .disabled(editorActions == nil)
            }
        }
    }
}
