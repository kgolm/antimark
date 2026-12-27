import CoreMarkdown
import SwiftUI

/// Describes the adaptive toolbar & switcher placement for compact (iPhone) vs. regular (iPadOS) widths.
/// Never occupies `.principal` inside a SwiftUI `DocumentGroup`, because iOS/iPadOS 26 attaches the system
/// Document Title & Rename menu to `navigationItem.titleView` (`.principal`). Keeping `.principal` free
/// prevents title-menu collisions on both iPhone and iPadOS while keeping `Editor | Vorschau` untruncated.
struct iOSEditorToolbarLayout: Equatable, Sendable {
    let isCompact: Bool

    var availablePaneModes: [iOSPaneMode] {
        isCompact ? [.editorOnly, .previewOnly] : [.editorOnly, .split, .previewOnly]
    }

    /// On iPhone (compact), the segmented `Editor | Preview` switcher sits in a dedicated full-width bar
    /// below the navigation bar; on iPadOS (regular), it sits in its own `.topBarTrailing` group so
    /// `DocumentGroup`'s leading document title & Rename menu remain 100% unobstructed.
    var showsCompactModeBar: Bool { isCompact }
    var showsTopBarModePicker: Bool { !isCompact }
    /// Always `false`: `.principal` belongs exclusively to `DocumentGroup`'s document title & Rename menu.
    var usesPrincipalSlot: Bool { false }

    /// On iPhone (compact), Undo/Redo live in the keyboard accessory bar + Format menu instead of the nav bar.
    var showsTopBarUndoRedo: Bool { !isCompact }
    var showsKeyboardAccessoryToolbar: Bool { isCompact }

    func effectivePaneMode(for requested: iOSPaneMode) -> iOSPaneMode {
        if isCompact && requested == .split {
            return .editorOnly
        }
        return requested
    }
}

/// Adaptive document editor view for iPadOS (Split View by default) and iPhone (Editor / Preview toggle).
struct iOSDocumentEditorView: View {
    @Binding var document: MarkdownDocument
    let fileURL: URL?

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var controller = iOSEditorSessionController()
    @State private var showYAMLDiagnosticsPopover = false
    @State private var hasAppliedInitialSizeClass = false

    private var layout: iOSEditorToolbarLayout {
        iOSEditorToolbarLayout(isCompact: horizontalSizeClass == .compact)
    }

    private var effectiveMode: iOSPaneMode {
        layout.effectivePaneMode(for: controller.paneMode)
    }

    private var isEditorVisible: Bool {
        effectiveMode == .editorOnly || effectiveMode == .split
    }

    private var isPreviewVisible: Bool {
        effectiveMode == .previewOnly || effectiveMode == .split
    }

    var body: some View {
        VStack(spacing: 0) {
            if layout.showsCompactModeBar {
                compactModeBar
                Divider()
            }
            contentArea
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            statusBar
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarRole(.editor)
        .toolbar {
            if layout.showsTopBarModePicker {
                ToolbarItem(placement: .topBarTrailing) {
                    Picker(iOSL10n.string("toolbar.viewMode"), selection: $controller.paneMode) {
                        ForEach(layout.availablePaneModes) { mode in
                            Text(mode.localizedTitle).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 260)
                    .accessibilityIdentifier("iosPaneModePicker")
                }
                .sharedBackgroundVisibility(.hidden)

                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }

            ToolbarItemGroup(placement: .topBarTrailing) {
                if layout.showsTopBarUndoRedo {
                    Button {
                        controller.undo()
                    } label: {
                        Label(iOSL10n.string("toolbar.undo"), systemImage: "arrow.uturn.backward")
                    }
                    .disabled(!isEditorVisible || !controller.canUndo)
                    .keyboardShortcut("z", modifiers: .command)
                    .accessibilityIdentifier("iosUndoButton")

                    Button {
                        controller.redo()
                    } label: {
                        Label(iOSL10n.string("toolbar.redo"), systemImage: "arrow.uturn.forward")
                    }
                    .disabled(!isEditorVisible || !controller.canRedo)
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .accessibilityIdentifier("iosRedoButton")
                }

                formattingMenu
                shareMenu
            }
        }
        .onAppear {
            if !hasAppliedInitialSizeClass {
                hasAppliedInitialSizeClass = true
                controller.paneMode = layout.isCompact ? .editorOnly : .split
            }
            controller.updateMetadata(for: document.text)
        }
        .onDisappear {
            showYAMLDiagnosticsPopover = false
            controller.dismissKeyboard()
        }
        .onChange(of: horizontalSizeClass) { _, newClass in
            if newClass == .compact && controller.paneMode == .split {
                controller.paneMode = .editorOnly
            }
        }
        .onChange(of: effectiveMode) { _, newMode in
            if newMode == .previewOnly {
                controller.dismissKeyboard()
            } else {
                controller.refreshUndoState()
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

    private var compactModeBar: some View {
        Picker(iOSL10n.string("toolbar.viewMode"), selection: $controller.paneMode) {
            ForEach(layout.availablePaneModes) { mode in
                Text(mode.localizedTitle).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
        .accessibilityIdentifier("iosPaneModePicker")
    }

    private var contentArea: some View {
        GeometryReader { proxy in
            let totalWidth = max(proxy.size.width, 1)
            let totalHeight = max(proxy.size.height, 1)
            let showEditor = isEditorVisible
            let showPreview = isPreviewVisible
            let isSplit = showEditor && showPreview
            let dividerWidth: CGFloat = 1
            let editorWidth = isSplit ? max(1, floor((totalWidth - dividerWidth) / 2)) : totalWidth
            let previewWidth = isSplit ? max(1, totalWidth - dividerWidth - editorWidth) : totalWidth

            // Keep both `editorPane` (`UITextView`) and `previewPane` (`WKWebView`) permanently mounted
            // with stable structural identity so switching Editor <-> Preview <-> Split never tears down
            // `UITextView`'s Undo/Redo stack, cursor position, or scroll offset.
            ZStack(alignment: .leading) {
                editorPane
                    .frame(width: editorWidth, height: totalHeight)
                    .opacity(showEditor ? 1 : 0)
                    .allowsHitTesting(showEditor)
                    .accessibilityHidden(!showEditor)
                    .zIndex(showEditor ? 1 : 0)

                if isSplit {
                    Divider()
                        .frame(width: dividerWidth, height: totalHeight)
                        .offset(x: editorWidth)
                        .zIndex(2)
                }

                previewPane
                    .frame(width: previewWidth, height: totalHeight)
                    .offset(x: isSplit ? editorWidth + dividerWidth : 0)
                    .opacity(showPreview ? 1 : 0)
                    .allowsHitTesting(showPreview)
                    .accessibilityHidden(!showPreview)
                    .zIndex(showPreview ? (isSplit ? 1 : 2) : 0)
            }
            .frame(width: totalWidth, height: totalHeight, alignment: .leading)
        }
    }

    private var editorPane: some View {
        iOSMarkdownEditorView(
            text: $document.text,
            isSyntaxHighlightingEnabled: controller.isSyntaxHighlightingEnabled,
            showsKeyboardAccessoryToolbar: layout.showsKeyboardAccessoryToolbar,
            isVisible: isEditorVisible,
            controller: controller
        )
    }

    private var previewPane: some View {
        iOSMarkdownPreviewView(
            markdown: document.text,
            documentURL: fileURL,
            isVisible: isPreviewVisible,
            onToggleCheckbox: { index in
                controller.toggleCheckbox(at: index, documentText: &document.text)
            }
        )
    }

    private var formattingMenu: some View {
        Menu {
            if !layout.showsTopBarUndoRedo {
                Button {
                    controller.undo()
                } label: {
                    Label(iOSL10n.string("toolbar.undo"), systemImage: "arrow.uturn.backward")
                }
                .disabled(!isEditorVisible || !controller.canUndo)

                Button {
                    controller.redo()
                } label: {
                    Label(iOSL10n.string("toolbar.redo"), systemImage: "arrow.uturn.forward")
                }
                .disabled(!isEditorVisible || !controller.canRedo)

                Divider()
            }

            Button {
                controller.applyFormatting(.bold, documentText: &document.text)
            } label: {
                Label(iOSL10n.string("toolbar.bold"), systemImage: "bold")
            }
            .disabled(!isEditorVisible)
            .keyboardShortcut("b", modifiers: .command)

            Button {
                controller.applyFormatting(.italic, documentText: &document.text)
            } label: {
                Label(iOSL10n.string("toolbar.italic"), systemImage: "italic")
            }
            .disabled(!isEditorVisible)
            .keyboardShortcut("i", modifiers: .command)

            Button {
                controller.applyFormatting(.heading2, documentText: &document.text)
            } label: {
                Label(iOSL10n.string("toolbar.heading"), systemImage: "textformat.size")
            }
            .disabled(!isEditorVisible)

            Button {
                controller.applyFormatting(.checklist, documentText: &document.text)
            } label: {
                Label(iOSL10n.string("toolbar.checklist"), systemImage: "checklist")
            }
            .disabled(!isEditorVisible)

            Button {
                controller.applyFormatting(.link(url: nil), documentText: &document.text)
            } label: {
                Label(iOSL10n.string("toolbar.link"), systemImage: "link")
            }
            .disabled(!isEditorVisible)
            .keyboardShortcut("k", modifiers: .command)

            Divider()

            Toggle(isOn: $controller.isSyntaxHighlightingEnabled) {
                Label(iOSL10n.string("toolbar.syntaxHighlighting"), systemImage: "paintbrush")
            }
        } label: {
            Label(iOSL10n.string("toolbar.format"), systemImage: "textformat")
        }
        .accessibilityIdentifier("iosFormatMenuButton")
    }

    private var shareMenu: some View {
        Menu {
            // Native SwiftUI ShareLink for instant Markdown plain-text sharing (reactive to observable selection)
            ShareLink(item: controller.shareableMarkdownText(for: document.text)) {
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
                .accessibilityIdentifier("iosStatusBarSummary")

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
