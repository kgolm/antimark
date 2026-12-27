import CoreMarkdown
import SwiftUI

/// Adaptive document editor view for iPadOS (Split View by default) and iPhone (Editor / Preview toggle).
struct iOSDocumentEditorView: View {
    @Binding var document: MarkdownDocument
    let fileURL: URL?

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var controller = iOSEditorSessionController()
    @State private var showYAMLDiagnosticsPopover = false
    @State private var hasAppliedInitialSizeClass = false

    private var availablePaneModes: [iOSPaneMode] {
        horizontalSizeClass == .compact
            ? [.editorOnly, .previewOnly]
            : [.editorOnly, .split, .previewOnly]
    }

    private var effectivePaneMode: iOSPaneMode {
        if horizontalSizeClass == .compact && controller.paneMode == .split {
            return .editorOnly
        }
        return controller.paneMode
    }

    var body: some View {
        VStack(spacing: 0) {
            contentArea
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            statusBar
        }
        .toolbar {
            ToolbarItemGroup(placement: .principal) {
                Picker(iOSL10n.string("toolbar.viewMode"), selection: $controller.paneMode) {
                    ForEach(availablePaneModes) { mode in
                        Text(mode.localizedTitle).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: horizontalSizeClass == .compact ? 180 : 260)
                .accessibilityIdentifier("iosPaneModePicker")
            }

            ToolbarItemGroup(placement: .topBarLeading) {
                Button {
                    controller.undo()
                } label: {
                    Label(iOSL10n.string("toolbar.undo"), systemImage: "arrow.uturn.backward")
                }
                .disabled(!controller.canUndo)
                .keyboardShortcut("z", modifiers: .command)

                Button {
                    controller.redo()
                } label: {
                    Label(iOSL10n.string("toolbar.redo"), systemImage: "arrow.uturn.forward")
                }
                .disabled(!controller.canRedo)
                .keyboardShortcut("z", modifiers: [.command, .shift])
            }

            ToolbarItemGroup(placement: .topBarTrailing) {
                formattingMenu
                shareMenu
            }
        }
        .onAppear {
            if !hasAppliedInitialSizeClass {
                hasAppliedInitialSizeClass = true
                controller.paneMode = (horizontalSizeClass == .compact) ? .editorOnly : .split
            }
            controller.updateMetadata(for: document.text)
        }
        .onChange(of: horizontalSizeClass) { _, newClass in
            if newClass == .compact && controller.paneMode == .split {
                controller.paneMode = .editorOnly
            }
        }
        .alert(
            "AntiMark",
            isPresented: Binding(
                get: { controller.alertMessage != nil },
                set: { if !$0 { controller.alertMessage = nil } }
            )
        ) {
            Button(iOSL10n.string("common.ok"), role: .cancel) {
                controller.alertMessage = nil
            }
        } message: {
            Text(controller.alertMessage ?? "")
        }
    }

    @ViewBuilder
    private var contentArea: some View {
        switch effectivePaneMode {
        case .editorOnly:
            editorPane
        case .previewOnly:
            previewPane
        case .split:
            HStack(spacing: 0) {
                editorPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                previewPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var editorPane: some View {
        iOSMarkdownEditorView(
            text: $document.text,
            isSyntaxHighlightingEnabled: controller.isSyntaxHighlightingEnabled,
            controller: controller
        )
    }

    private var previewPane: some View {
        iOSMarkdownPreviewView(
            markdown: document.text,
            documentURL: fileURL,
            onToggleCheckbox: { index in
                controller.toggleCheckbox(at: index, documentText: &document.text)
            }
        )
    }

    private var formattingMenu: some View {
        Menu {
            Button {
                controller.applyFormatting(.bold, documentText: &document.text)
            } label: {
                Label(iOSL10n.string("toolbar.bold"), systemImage: "bold")
            }
            .keyboardShortcut("b", modifiers: .command)

            Button {
                controller.applyFormatting(.italic, documentText: &document.text)
            } label: {
                Label(iOSL10n.string("toolbar.italic"), systemImage: "italic")
            }
            .keyboardShortcut("i", modifiers: .command)

            Button {
                controller.applyFormatting(.heading2, documentText: &document.text)
            } label: {
                Label(iOSL10n.string("toolbar.heading"), systemImage: "textformat.size")
            }

            Button {
                controller.applyFormatting(.checklist, documentText: &document.text)
            } label: {
                Label(iOSL10n.string("toolbar.checklist"), systemImage: "checklist")
            }

            Button {
                controller.applyFormatting(.link(url: nil), documentText: &document.text)
            } label: {
                Label(iOSL10n.string("toolbar.link"), systemImage: "link")
            }
            .keyboardShortcut("k", modifiers: .command)

            Divider()

            Toggle(isOn: $controller.isSyntaxHighlightingEnabled) {
                Label(iOSL10n.string("toolbar.syntaxHighlighting"), systemImage: "paintbrush")
            }
        } label: {
            Label(iOSL10n.string("toolbar.bold"), systemImage: "textformat")
        }
    }

    private var shareMenu: some View {
        Menu {
            // Native SwiftUI ShareLink for instant Markdown plain-text sharing
            ShareLink(item: controller.selectedMarkdown(in: document.text) ?? document.text) {
                Label(iOSOutgoingShareFormat.markdownText.localizedTitle, systemImage: iOSOutgoingShareFormat.markdownText.systemImage)
            }

            Divider()

            ForEach([iOSOutgoingShareFormat.markdownFile, .richText, .pdf, .agentXML]) { format in
                Button {
                    triggerShare(format: format)
                } label: {
                    Label(format.localizedTitle, systemImage: format.systemImage)
                }
            }
        } label: {
            Label(iOSL10n.string("toolbar.share"), systemImage: "square.and.arrow.up")
        }
        .accessibilityIdentifier("iosShareMenuButton")
    }

    private var statusBar: some View {
        HStack(spacing: 12) {
            Text(controller.statusSummary)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)

            if let opLabel = controller.activeOperationLabel {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.mini)
                    Text(opLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if !controller.frontmatterDiagnostics.isEmpty {
                Button {
                    showYAMLDiagnosticsPopover.toggle()
                } label: {
                    let count = controller.frontmatterDiagnostics.count
                    let label = count == 1
                        ? iOSL10n.string("status.yaml.oneIssue")
                        : iOSL10n.format("status.yaml.manyIssues.format", count)
                    Label(label, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                .popover(isPresented: $showYAMLDiagnosticsPopover) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(iOSL10n.string("status.yaml.popoverTitle"))
                            .font(.headline)
                        ForEach(controller.frontmatterDiagnostics) { diag in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(iOSL10n.format("status.yaml.line.format", diag.lineNumber))
                                    .font(.caption.bold())
                                    .foregroundStyle(.orange)
                                Text(diag.localizedMessage())
                                    .font(.caption)
                            }
                        }
                    }
                    .padding()
                    .frame(minWidth: 260, maxWidth: 340)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private func triggerShare(format: iOSOutgoingShareFormat) {
        iOSOutgoingShareService.shared.runShareFlow(
            format: format,
            markdown: document.text,
            selectionMarkdown: controller.selectedMarkdown(in: document.text),
            sourceDocumentURL: fileURL,
            onProgress: { label in
                controller.activeOperationLabel = label
            },
            onError: { message in
                controller.alertMessage = message
            }
        )
    }
}
