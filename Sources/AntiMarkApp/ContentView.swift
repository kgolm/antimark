import CoreMarkdown
import SwiftUI

struct ContentView: View {
    @Binding var document: MarkdownDocument
    let fileURL: URL?

    @State private var controller = EditorSessionController()

    var body: some View {
        VStack(spacing: 0) {
            paneContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            statusBar
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                formattingToolbarButtons
                Spacer()
                Picker("View Mode", selection: $controller.paneMode) {
                    ForEach(PaneMode.allCases) { mode in
                        Image(systemName: mode.systemImage)
                            .help(mode.label)
                            .tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 112)
                .accessibilityIdentifier("paneModePicker")
            }
        }
        .focusedSceneValue(
            \.activeEditorActions,
            ActiveEditorActions(
                setPaneMode: { mode in
                    controller.paneMode = mode
                },
                togglePreviewPane: {
                    controller.togglePreviewPane()
                },
                applyFormatting: { command in
                    controller.applyFormatting(command, documentText: $document.text)
                },
                copyAsMarkdown: {
                    controller.copyAsMarkdown(documentText: document.text)
                },
                copyFormattedForAppleNotes: {
                    controller.copyFormattedForAppleNotes(documentText: document.text)
                },
                pasteAsMarkdown: {
                    controller.pasteAsMarkdown(documentText: $document.text, fileURL: fileURL)
                },
                saveAs: {
                    controller.saveAs(documentText: document.text, fileURL: fileURL)
                },
                exportDocument: { format in
                    controller.exportDocument(format: format, documentText: document.text, fileURL: fileURL)
                },
                importDocument: {
                    controller.importDocument()
                },
                revealAttachmentsFolder: {
                    controller.revealAttachmentsFolder(fileURL: fileURL)
                }
            )
        )
        .alert(
            "AntiMark",
            isPresented: Binding(
                get: { controller.alertMessage != nil },
                set: { if !$0 { controller.alertMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(controller.alertMessage ?? "")
        }
        .onAppear {
            controller.updateMetadata(text: document.text, fileURL: fileURL)
        }
        .onChange(of: document.text) { _, newValue in
            controller.updateMetadata(text: newValue, fileURL: fileURL)
        }
        .onChange(of: fileURL) { _, newURL in
            controller.updateMetadata(text: document.text, fileURL: newURL)
        }
    }

    @ViewBuilder
    private var paneContent: some View {
        switch controller.paneMode {
        case .editorOnly:
            editorPane
        case .previewOnly:
            previewPane
        case .split:
            HSplitView {
                editorPane
                    .frame(minWidth: 280, maxWidth: .infinity, maxHeight: .infinity)
                previewPane
                    .frame(minWidth: 280, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var editorPane: some View {
        MarkdownEditorView(
            text: $document.text,
            fileURL: fileURL,
            controller: controller,
            onScrollPositionChange: { position in
                controller.editorScrollPosition = position
            }
        )
    }

    private var previewPane: some View {
        MarkdownPreviewView(
            markdown: document.text,
            documentURL: fileURL,
            scrollPosition: controller.editorScrollPosition,
            onToggleCheckbox: { index in
                controller.toggleCheckbox(at: index, documentText: $document.text)
            }
        )
        .accessibilityIdentifier("markdownPreviewPane")
    }

    @ViewBuilder
    private var formattingToolbarButtons: some View {
        Button {
            controller.applyFormatting(.bold, documentText: $document.text)
        } label: {
            Image(systemName: "bold")
        }
        .help("Bold (⌘B)")

        Button {
            controller.applyFormatting(.italic, documentText: $document.text)
        } label: {
            Image(systemName: "italic")
        }
        .help("Italic (⌘I)")

        Button {
            controller.applyFormatting(.heading2, documentText: $document.text)
        } label: {
            Image(systemName: "textformat.size")
        }
        .help("Heading (⇧⌘H)")

        Button {
            controller.applyFormatting(.checklist, documentText: $document.text)
        } label: {
            Image(systemName: "checklist")
        }
        .help("Checklist (⇧⌘L)")

        Button {
            controller.applyFormatting(.link(url: nil), documentText: $document.text)
        } label: {
            Image(systemName: "link")
        }
        .help("Insert Link (⌘K)")
    }

    private var statusBar: some View {
        HStack(spacing: 12) {
            Text(controller.statusSummary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("statusBarSummary")

            if controller.attachmentCount > 0 {
                Label("\(controller.attachmentCount) Attachments", systemImage: "paperclip")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("statusBarAttachments")
            }

            if let operation = controller.activeOperationLabel {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.mini)
                    Text(operation)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("statusBarProgress")
            }

            Spacer()

            Text(controller.paneMode.label)
                .font(.caption)
                .foregroundStyle(.tertiary)
                .accessibilityIdentifier("statusBarPaneMode")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(.bar)
    }
}
