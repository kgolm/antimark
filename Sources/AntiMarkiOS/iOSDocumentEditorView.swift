import CoreMarkdown
import os
import SwiftUI
import UniformTypeIdentifiers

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
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @State private var controller = iOSEditorSessionController()
    @State private var fileURLTracker = iOSDocumentFileURLTracker()
    @State private var dismissRegistrationID = UUID()
    @State private var sceneActionsRegistrationID = UUID()
    @State private var showYAMLDiagnosticsPopover = false
    @State private var hasAppliedInitialSizeClass = false

    private var layout: iOSEditorToolbarLayout {
        iOSEditorToolbarLayout(isCompact: horizontalSizeClass == .compact)
    }

    private var effectiveMode: iOSPaneMode {
        layout.effectivePaneMode(for: controller.paneMode)
    }

    private static let editorLogger = Logger(subsystem: "de.antimark.ios", category: "ShareEditor")

    private var isEditorVisible: Bool {
        effectiveMode == .editorOnly || effectiveMode == .split
    }

    private var isPreviewVisible: Bool {
        effectiveMode == .previewOnly || effectiveMode == .split
    }

    private var effectiveFileURL: URL? {
        fileURLTracker.currentURL ?? fileURL
    }

    private var displayFilename: String? {
        iOSSaveAsHelper.displayFilename(for: effectiveFileURL)
    }

    var body: some View {
        VStack(spacing: 0) {
            if layout.showsCompactModeBar {
                compactModeBar
                Divider()
            }
            if controller.isSearchBarVisible {
                iOSSearchReplaceBarView(controller: controller, documentText: $document.text)
                Divider()
            }
            contentArea
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            statusBar
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarRole(.editor)
        .modifier(iOSDocumentFilenameSubtitleModifier(filename: displayFilename))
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
                    .accessibilityIdentifier("iosUndoButton")
                    .keyboardShortcut(controller.isSearchFieldFocused ? nil : KeyboardShortcut("z", modifiers: .command))
                    .disabled(!controller.canPerformUndo(isEditorVisible: isEditorVisible))

                    Button {
                        controller.redo()
                    } label: {
                        Label(iOSL10n.string("toolbar.redo"), systemImage: "arrow.uturn.forward")
                    }
                    .accessibilityIdentifier("iosRedoButton")
                    .keyboardShortcut(controller.isSearchFieldFocused ? nil : KeyboardShortcut("z", modifiers: [.command, .shift]))
                    .disabled(!controller.canPerformRedo(isEditorVisible: isEditorVisible))
                }

                formattingMenu
                agentMenu
                shareMenu
            }
        }
        .focusedSceneValue(\.iOSActiveEditorActions, controller.activeEditorActions)
        .onAppear {
            if !hasAppliedInitialSizeClass {
                hasAppliedInitialSizeClass = true
                controller.paneMode = layout.isCompact ? .editorOnly : .split
            }
            wireActiveEditorActions()
            let dismissAction = dismiss
            iOSShareHandoffCoordinator.shared.registerDismissCurrentDocumentHandler(id: dismissRegistrationID) {
                dismissAction()
            }
            iOSShareHandoffCoordinator.shared.noteDocumentEditorAppeared(fileURL: fileURL)
            controller.updateMetadata(for: document.text)
            Self.editorLogger.debug(
                "editor onAppear file=\(fileURL?.lastPathComponent ?? "nil", privacy: .public) textChars=\(document.text.count, privacy: .public) paneMode=\(String(describing: controller.paneMode), privacy: .public) compact=\(layout.isCompact, privacy: .public)"
            )
        }
        .task(id: fileURL) {
            // Defer menu-bar scene registration and NSFilePresenter attachment until the initial
            // cold-start `UIDocumentViewController` hosting & toolbar-capsule layout pass completes.
            await Task.yield()
            guard !Task.isCancelled else { return }
            fileURLTracker.track(fileURL)
            wireActiveEditorActions()
            iOSActiveSceneActionsRegistry.shared.register(
                id: sceneActionsRegistrationID,
                actions: controller.activeEditorActions
            )
            controller.updateMetadata(for: document.text)
        }
        .onDisappear {
            Self.editorLogger.debug(
                "editor onDisappear file=\(fileURL?.lastPathComponent ?? "nil", privacy: .public) textChars=\(document.text.count, privacy: .public)"
            )
            showYAMLDiagnosticsPopover = false
            fileURLTracker.stop()
            iOSActiveSceneActionsRegistry.shared.unregister(id: sceneActionsRegistrationID)
            iOSShareHandoffCoordinator.shared.unregisterDismissCurrentDocumentHandler(id: dismissRegistrationID)
            iOSShareHandoffCoordinator.shared.noteDocumentEditorDisappeared(fileURL: fileURL)
            controller.teardown()
        }
        .onChange(of: document.text) { _, newText in
            if !controller.isApplyingProgrammaticEdit, controller.textView?.text != newText {
                controller.updateMetadata(for: newText)
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                wireActiveEditorActions()
                iOSActiveSceneActionsRegistry.shared.markActive(
                    id: sceneActionsRegistrationID,
                    actions: controller.activeEditorActions
                )
                controller.updateMetadata(for: document.text)
            }
        }
        .onChange(of: horizontalSizeClass) { _, newClass in
            if newClass == .compact && controller.paneMode == .split {
                controller.paneMode = .editorOnly
            }
            wireActiveEditorActions()
        }
        .onChange(of: effectiveMode) { _, newMode in
            if newMode == .previewOnly {
                controller.dismissKeyboard()
            } else {
                controller.refreshUndoState()
            }
            wireActiveEditorActions()
        }
        .onChange(of: fileURL) { _, _ in
            wireActiveEditorActions()
        }
        .onChange(of: effectiveFileURL) { _, _ in
            wireActiveEditorActions()
        }
        .sheet(
            isPresented: $controller.isPresentingSaveAsOptions,
            onDismiss: {
                controller.presentPendingFileExporterIfReady()
            }
        ) {
            iOSSaveAsOptionsSheet(
                filenameStem: $controller.saveAsFilenameStem,
                selectedExtension: $controller.saveAsSelectedExtension,
                fallbackMarkdown: document.text,
                sourceURL: effectiveFileURL,
                onCancel: {
                    controller.isPresentingSaveAsOptions = false
                },
                onContinue: {
                    controller.confirmSaveAsOptions(markdown: document.text, sourceURL: effectiveFileURL)
                }
            )
            .presentationDetents([.height(300)])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $controller.isPresentingHelpSheet) {
            iOSHelpSheetView()
        }
        .fileExporter(
            isPresented: $controller.isPresentingFileExporter,
            document: MarkdownDocument(text: document.text),
            contentType: controller.activeSaveAsContentType,
            defaultFilename: controller.activeSaveAsFilename
        ) { result in
            switch result {
            case .success(let exportedURL):
                controller.showTransientStatus(
                    iOSL10n.format("status.savedCopy.format", exportedURL.lastPathComponent)
                )
            case .failure(let error):
                let nsError = error as NSError
                if nsError.domain == NSCocoaErrorDomain && nsError.code == NSUserCancelledError {
                    return
                }
                controller.alertMessage = iOSL10n.format("saveAs.failed.format", error.localizedDescription)
            }
        }
        .alert(
            iOSL10n.string("agent.customXMLTag.title"),
            isPresented: $controller.isPresentingCustomXMLAlert
        ) {
            TextField(
                iOSL10n.string("agent.customXMLTag.placeholder"),
                text: $controller.customXMLTagDraft
            )
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            Button(iOSL10n.string("agent.customXMLTag.wrap")) {
                controller.wrapCustomXMLTag(controller.customXMLTagDraft, documentText: &document.text)
            }
            Button(iOSL10n.string("common.cancel"), role: .cancel) {}
        } message: {
            Text(iOSL10n.string("agent.customXMLTag.message"))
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
                    Rectangle()
                        .fill(Color(uiColor: .separator))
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
            documentURL: effectiveFileURL,
            controller: controller,
            collapsedStartLines: controller.collapsedFoldLines,
            isVisible: isPreviewVisible,
            onToggleCheckbox: { index in
                controller.toggleCheckbox(at: index, documentText: &document.text)
            },
            onToggleFold: { line in
                controller.toggleFold(atStartLine: line)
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
                controller.presentSearchBar(withReplace: false, isCompact: layout.isCompact)
            } label: {
                Label(iOSL10n.string("toolbar.find"), systemImage: "magnifyingglass")
            }
            .accessibilityIdentifier("iosFindMenuButton")

            Button {
                controller.presentSearchBar(withReplace: true, isCompact: layout.isCompact)
            } label: {
                Label(iOSL10n.string("toolbar.findAndReplace"), systemImage: "arrow.triangle.2.circlepath")
            }
            .accessibilityIdentifier("iosFindReplaceMenuButton")

            Menu {
                Button {
                    controller.toggleFoldAtCursor()
                } label: {
                    Label(iOSL10n.string("folding.toggle"), systemImage: "chevron.up.chevron.down")
                }
                .disabled(controller.foldRegions.isEmpty)

                Button {
                    controller.foldSectionAtCursor()
                } label: {
                    Label(iOSL10n.string("folding.fold"), systemImage: "chevron.right")
                }
                .disabled(controller.foldRegions.isEmpty)

                Button {
                    controller.unfoldSectionAtCursor()
                } label: {
                    Label(iOSL10n.string("folding.unfold"), systemImage: "chevron.down")
                }
                .disabled(controller.collapsedFoldLines.isEmpty)

                Divider()

                Button {
                    controller.foldAllSections()
                } label: {
                    Label(iOSL10n.string("folding.foldAll"), systemImage: "rectangle.compress.vertical")
                }
                .disabled(controller.foldRegions.isEmpty)

                Button {
                    controller.unfoldAllSections()
                } label: {
                    Label(iOSL10n.string("folding.unfoldAll"), systemImage: "rectangle.expand.vertical")
                }
                .disabled(controller.collapsedFoldLines.isEmpty)
            } label: {
                Label(iOSL10n.string("folding.menu"), systemImage: "chevron.right.circle")
            }

            Divider()

            Button {
                controller.applyFormatting(.bold, documentText: &document.text)
            } label: {
                Label(iOSL10n.string("toolbar.bold"), systemImage: "bold")
            }
            .disabled(!isEditorVisible)

            Button {
                controller.applyFormatting(.italic, documentText: &document.text)
            } label: {
                Label(iOSL10n.string("toolbar.italic"), systemImage: "italic")
            }
            .disabled(!isEditorVisible)

            Menu {
                Button {
                    controller.applyFormatting(.heading1, documentText: &document.text)
                } label: {
                    Label(iOSL10n.string("toolbar.heading1"), systemImage: "textformat.size.larger")
                }
                .disabled(!isEditorVisible)
                .accessibilityIdentifier("iosFormatHeading1Button")

                Button {
                    controller.applyFormatting(.heading2, documentText: &document.text)
                } label: {
                    Label(iOSL10n.string("toolbar.heading"), systemImage: "textformat.size")
                }
                .disabled(!isEditorVisible)
                .accessibilityIdentifier("iosFormatHeading2Button")

                Button {
                    controller.applyFormatting(.heading3, documentText: &document.text)
                } label: {
                    Label(iOSL10n.string("toolbar.heading3"), systemImage: "textformat.size.smaller")
                }
                .disabled(!isEditorVisible)
                .accessibilityIdentifier("iosFormatHeading3Button")
            } label: {
                Label(iOSL10n.string("toolbar.headingsMenu"), systemImage: "textformat.size")
            }
            .accessibilityIdentifier("iosHeadingsSubmenu")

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

            Divider()

            Toggle(isOn: $controller.isSyntaxHighlightingEnabled) {
                Label(iOSL10n.string("toolbar.syntaxHighlighting"), systemImage: "paintbrush")
            }

            Divider()

            Button {
                controller.isPresentingHelpSheet = true
            } label: {
                Label(iOSL10n.string("toolbar.help"), systemImage: "questionmark.circle")
            }
            .accessibilityIdentifier("iosHelpMenuButton")
        } label: {
            Label(iOSL10n.string("toolbar.format"), systemImage: "textformat")
        }
        .accessibilityIdentifier("iosFormatMenuButton")
    }

    private var agentMenu: some View {
        Menu {
            Button {
                controller.insertYAMLFrontmatter(documentText: &document.text, fileURL: effectiveFileURL)
            } label: {
                Label(iOSL10n.string("agent.insertFrontmatter"), systemImage: "list.bullet.rectangle")
            }
            .disabled(!isEditorVisible)

            Menu {
                Button(iOSL10n.templateTitle(.structuredPrompt)) {
                    controller.insertAgenticTemplate(.structuredPrompt, documentText: &document.text, fileURL: effectiveFileURL)
                }
                .disabled(!isEditorVisible)

                Button(iOSL10n.templateTitle(.preCodeTestMatrix)) {
                    controller.insertAgenticTemplate(.preCodeTestMatrix, documentText: &document.text, fileURL: effectiveFileURL)
                }
                .disabled(!isEditorVisible)

                Button(iOSL10n.templateTitle(.agentSkillSkeleton)) {
                    controller.insertAgenticTemplate(.agentSkillSkeleton, documentText: &document.text, fileURL: effectiveFileURL)
                }
                .disabled(!isEditorVisible)
            } label: {
                Label(iOSL10n.string("agent.insertTemplate"), systemImage: "doc.badge.plus")
            }

            Menu {
                Button("<context>") {
                    controller.applyFormatting(.wrapXMLTag(name: "context"), documentText: &document.text)
                }
                .disabled(!isEditorVisible)

                Button("<instructions>") {
                    controller.applyFormatting(.wrapXMLTag(name: "instructions"), documentText: &document.text)
                }
                .disabled(!isEditorVisible)

                Button("<constraints>") {
                    controller.applyFormatting(.wrapXMLTag(name: "constraints"), documentText: &document.text)
                }
                .disabled(!isEditorVisible)

                Button("<example>") {
                    controller.applyFormatting(.wrapXMLTag(name: "example"), documentText: &document.text)
                }
                .disabled(!isEditorVisible)

                Button("<output_format>") {
                    controller.applyFormatting(.wrapXMLTag(name: "output_format"), documentText: &document.text)
                }
                .disabled(!isEditorVisible)

                Divider()

                Button {
                    controller.customXMLTagDraft = controller.lastCustomXMLTagName
                    controller.isPresentingCustomXMLAlert = true
                } label: {
                    Label(iOSL10n.string("agent.customXMLTag"), systemImage: "chevron.left.forwardslash.chevron.right")
                }
                .disabled(!isEditorVisible)
            } label: {
                Label(iOSL10n.string("agent.wrapXMLTag"), systemImage: "chevron.left.forwardslash.chevron.right")
            }

            Divider()

            Button {
                controller.cleanUpTextToMarkdown(documentText: &document.text)
            } label: {
                Label(iOSL10n.string("agent.cleanUpMarkdown"), systemImage: "wand.and.stars")
            }
            .disabled(!isEditorVisible)

            Button {
                controller.copyAsAgentXMLContext(documentText: document.text, fileURL: effectiveFileURL)
            } label: {
                Label(iOSL10n.string("agent.copyXMLContext"), systemImage: "doc.on.clipboard")
            }
        } label: {
            Label(iOSL10n.string("toolbar.agent"), systemImage: "sparkles")
        }
        .accessibilityIdentifier("iosAgentMenuButton")
    }

    private var shareMenu: some View {
        Menu {
            // Expose the full filename (including extension) as a non-interactive menu header so the
            // active document stays clearly identifiable on compact iPhone even when iOS 26's Liquid Glass
            // menu popup overlaps the navigation bar title behind it.
            Section {
                Button {
                    controller.presentSaveAsOptions(markdown: document.text, sourceURL: effectiveFileURL)
                } label: {
                    Label(iOSL10n.string("toolbar.saveAs"), systemImage: "square.and.arrow.down")
                }
                .accessibilityIdentifier("iosSaveAsMenuButton")
            } header: {
                if let filename = displayFilename {
                    Text(filename)
                }
            }

            // Route ALL 5 outgoing formats uniformly through `UIActivityViewController` (with proper
            // iPad popover anchoring and post-menu-dismissal timing so Mail's Cancel bar renders cleanly).
            Button {
                triggerShare(format: .markdownText)
            } label: {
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
        HStack(spacing: 10) {
            Text(controller.statusSummary)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .layoutPriority(1)
                .accessibilityIdentifier("iosStatusBarSummary")

            if let opLabel = controller.activeOperationLabel {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.mini)
                    Text(opLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else if let transient = controller.transientStatusMessage {
                Text(transient)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .accessibilityIdentifier("iosStatusBarTransientMessage")
            }

            Spacer(minLength: 4)

            if !controller.collapsedFoldLines.isEmpty {
                Button {
                    controller.unfoldAllSections()
                } label: {
                    let count = controller.collapsedFoldLines.count
                    let label = count == 1
                        ? iOSL10n.string("status.folded.one")
                        : iOSL10n.format("status.folded.many.format", count)
                    Label(label, systemImage: "chevron.right.circle")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.plain)
                .layoutPriority(3)
                .accessibilityIdentifier("iosStatusBarFoldedCount")
            }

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
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .layoutPriority(2)
                .popover(isPresented: $showYAMLDiagnosticsPopover) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(iOSL10n.string("status.yaml.popoverTitle"))
                            .font(.headline)
                        ForEach(controller.frontmatterDiagnostics) { diag in
                            Button {
                                showYAMLDiagnosticsPopover = false
                                controller.jumpToLine(diag.lineNumber, isCompact: layout.isCompact)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(iOSL10n.format("status.yaml.line.format", diag.lineNumber))
                                        .font(.caption.bold())
                                        .foregroundStyle(.orange)
                                    Text(diag.localizedMessage())
                                        .font(.caption)
                                        .foregroundStyle(.primary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding()
                    .frame(minWidth: 260, maxWidth: 340)
                }
            }

            // On compact iPhone, the full filename with extension already appears in `.navigationSubtitle`,
            // so omitting it here prevents status bar compression when folded badges are visible.
            if !layout.isCompact, let filename = displayFilename {
                Text(filename)
                    .font(.caption.monospaced())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .layoutPriority(0)
                    .accessibilityIdentifier("iosStatusBarFilename")
            }
        }
        .padding(.leading, 14)
        // Extra trailing margin on iPadOS keeps status bar text clear of the iPadOS 26 window resize grabber arc.
        .padding(.trailing, layout.isCompact ? 14 : 24)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private func wireActiveEditorActions() {
        let actions = controller.activeEditorActions
        let currentLayout = layout
        let editorVisible = isEditorVisible
        let currentFileURL = effectiveFileURL
        let textBinding = $document.text

        // Capture `[weak controller]` and plain value copies (never `self`) to prevent
        // a permanent `controller -> activeEditorActions -> closure -> controller` retain cycle.
        actions.setPaneMode = { [weak controller] mode in
            controller?.paneMode = currentLayout.effectivePaneMode(for: mode)
        }
        actions.togglePreviewPane = { [weak controller] in
            controller?.togglePreviewPane(isCompact: currentLayout.isCompact)
        }
        actions.presentSaveAs = { [weak controller] in
            controller?.presentSaveAsOptions(markdown: textBinding.wrappedValue, sourceURL: currentFileURL)
        }
        actions.presentSearch = { [weak controller] withReplace in
            controller?.presentSearchBar(withReplace: withReplace, isCompact: currentLayout.isCompact)
        }
        actions.findNext = { [weak controller] in
            controller?.findNextMatch()
        }
        actions.findPrevious = { [weak controller] in
            controller?.findPreviousMatch()
        }
        actions.applyFormatting = { [weak controller] command in
            guard let controller, editorVisible else { return }
            var updated = textBinding.wrappedValue
            controller.applyFormatting(command, documentText: &updated)
            textBinding.wrappedValue = updated
        }
        actions.insertYAMLFrontmatter = { [weak controller] in
            guard let controller, editorVisible else { return }
            var updated = textBinding.wrappedValue
            controller.insertYAMLFrontmatter(documentText: &updated, fileURL: currentFileURL)
            textBinding.wrappedValue = updated
        }
        actions.insertAgenticTemplate = { [weak controller] kind in
            guard let controller, editorVisible else { return }
            var updated = textBinding.wrappedValue
            controller.insertAgenticTemplate(kind, documentText: &updated, fileURL: currentFileURL)
            textBinding.wrappedValue = updated
        }
        actions.presentCustomXMLTagPrompt = { [weak controller] in
            guard let controller, editorVisible else { return }
            controller.customXMLTagDraft = controller.lastCustomXMLTagName
            controller.isPresentingCustomXMLAlert = true
        }
        actions.cleanUpTextToMarkdown = { [weak controller] in
            guard let controller, editorVisible else { return }
            var updated = textBinding.wrappedValue
            controller.cleanUpTextToMarkdown(documentText: &updated)
            textBinding.wrappedValue = updated
        }
        actions.copyAsAgentXMLContext = { [weak controller] in
            controller?.copyAsAgentXMLContext(documentText: textBinding.wrappedValue, fileURL: currentFileURL)
        }
        actions.toggleFoldAtCursor = { [weak controller] in
            controller?.toggleFoldAtCursor()
        }
        actions.foldSectionAtCursor = { [weak controller] in
            controller?.foldSectionAtCursor()
        }
        actions.unfoldSectionAtCursor = { [weak controller] in
            controller?.unfoldSectionAtCursor()
        }
        actions.foldAllSections = { [weak controller] in
            controller?.foldAllSections()
        }
        actions.unfoldAllSections = { [weak controller] in
            controller?.unfoldAllSections()
        }
        actions.presentHelp = { [weak controller] in
            controller?.isPresentingHelpSheet = true
        }
    }

    private func triggerShare(format: iOSOutgoingShareFormat) {
        iOSOutgoingShareService.shared.runShareFlow(
            format: format,
            markdown: document.text,
            selectionMarkdown: controller.selectedMarkdown(in: document.text),
            sourceDocumentURL: effectiveFileURL,
            onProgress: { label in
                controller.activeOperationLabel = label
            },
            onError: { message in
                controller.alertMessage = message
            }
        )
    }
}

/// Exposes the full filename including extension (e.g. `.md`, `.mdc`, `.prompt`) via `.navigationSubtitle`
/// without overriding `DocumentGroup`'s system title & Rename menu.
private struct iOSDocumentFilenameSubtitleModifier: ViewModifier {
    let filename: String?

    func body(content: Content) -> some View {
        if let filename {
            content.navigationSubtitle(filename)
        } else {
            content
        }
    }
}

/// Compact pre-export sheet letting iOS/iPadOS users choose filename and target extension
/// (`.md`, `.mdc`, `.prompt`, `.txt`) before launching the system `.fileExporter`.
private struct iOSSaveAsOptionsSheet: View {
    @Binding var filenameStem: String
    @Binding var selectedExtension: iOSSaveAsExtension
    let fallbackMarkdown: String
    let sourceURL: URL?
    let onCancel: () -> Void
    let onContinue: () -> Void

    private var previewFilename: String {
        iOSSaveAsHelper.exportFilename(
            stem: filenameStem,
            extension: selectedExtension,
            fallbackMarkdown: fallbackMarkdown,
            sourceURL: sourceURL
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(iOSL10n.string("saveAs.sheet.filename")) {
                    TextField(iOSL10n.string("saveAs.sheet.filenamePlaceholder"), text: $filenameStem)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onSubmit {
                            onContinue()
                        }
                        .accessibilityIdentifier("iosSaveAsFilenameField")
                }

                Section(iOSL10n.string("saveAs.sheet.extension")) {
                    Picker(iOSL10n.string("saveAs.sheet.extension"), selection: $selectedExtension) {
                        ForEach(iOSSaveAsExtension.allCases) { ext in
                            Text(ext.displayLabel).tag(ext)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("iosSaveAsExtensionPicker")

                    HStack {
                        Text(iOSL10n.string("saveAs.sheet.preview"))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(previewFilename)
                            .font(.callout.monospaced())
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .accessibilityIdentifier("iosSaveAsPreviewFilename")
                    }
                }
            }
            .navigationTitle(iOSL10n.string("saveAs.sheet.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(iOSL10n.string("common.cancel")) {
                        onCancel()
                    }
                    .accessibilityIdentifier("iosSaveAsCancelButton")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(iOSL10n.string("saveAs.sheet.continue")) {
                        onContinue()
                    }
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("iosSaveAsContinueButton")
                }
            }
        }
    }
}
