import CoreMarkdown
import SwiftUI

struct ContentView: View {
    @Binding var document: MarkdownDocument
    let fileURL: URL?

    @State private var controller = EditorSessionController()
    @State private var isShowingFrontmatterPopover = false
    @State private var splitRatio: CGFloat = 0.5
    @State private var dragStartRatio: CGFloat?
    @State private var isHoveringDivider = false

    private var isEditorVisible: Bool {
        controller.paneMode == .editorOnly || controller.paneMode == .split
    }

    private var isPreviewVisible: Bool {
        controller.paneMode == .previewOnly || controller.paneMode == .split
    }

    var body: some View {
        VStack(spacing: 0) {
            if controller.isSearchBarVisible {
                SearchReplaceBarView(controller: controller, documentText: $document.text)
                Divider()
            }

            paneContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            statusBar
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                formattingToolbarButtons
                Spacer()
                shareToolbarMenu
                Picker(L10n.string("toolbar.viewMode"), selection: $controller.paneMode) {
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
                toggleFoldAtCursor: {
                    controller.toggleFoldAtCursor()
                },
                foldSectionAtCursor: {
                    controller.foldSectionAtCursor()
                },
                unfoldSectionAtCursor: {
                    controller.unfoldSectionAtCursor()
                },
                foldAllSections: {
                    controller.foldAllSections()
                },
                unfoldAllSections: {
                    controller.unfoldAllSections()
                },
                applyFormatting: { command in
                    controller.applyFormatting(command, documentText: $document.text)
                },
                insertYAMLFrontmatter: {
                    controller.insertYAMLFrontmatter(documentText: $document.text, fileURL: fileURL)
                },
                insertAgenticTemplate: { kind in
                    controller.insertAgenticTemplate(kind, documentText: $document.text, fileURL: fileURL)
                },
                promptCustomXMLTag: {
                    controller.promptAndWrapCustomXMLTag(documentText: $document.text)
                },
                presentSearch: { withReplace in
                    controller.presentSearchBar(withReplace: withReplace)
                },
                findNext: {
                    controller.findNextMatch()
                },
                findPrevious: {
                    controller.findPreviousMatch()
                },
                copyAsMarkdown: {
                    controller.copyAsMarkdown(documentText: document.text)
                },
                copyFormattedForAppleNotes: {
                    controller.copyFormattedForAppleNotes(documentText: document.text)
                },
                copyAsAgentXMLContext: {
                    controller.copyAsAgentXMLContext(documentText: document.text, fileURL: fileURL)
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
                shareDocument: { format in
                    controller.shareDocument(format: format, documentText: document.text, fileURL: fileURL)
                },
                openExportedArtifactInDefaultApp: { format in
                    controller.openExportedArtifactInDefaultApp(format: format, documentText: document.text, fileURL: fileURL)
                },
                saveExportedArtifactToICloudDrive: { format in
                    controller.saveExportedArtifactToICloudDrive(format: format, documentText: document.text, fileURL: fileURL)
                },
                exportAgentContextBundle: {
                    controller.exportAgentContextBundle(fileURL: fileURL)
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
            Button(L10n.string("common.ok"), role: .cancel) {}
        } message: {
            Text(controller.alertMessage ?? "")
        }
        .onAppear {
            controller.updateTextMetadata(text: document.text)
            controller.refreshAttachmentCount(for: fileURL)
        }
        .onChange(of: document.text) { _, newValue in
            controller.updateTextMetadata(text: newValue)
        }
        .onChange(of: fileURL) { _, newURL in
            controller.refreshAttachmentCount(for: newURL)
        }
        .onChange(of: controller.paneMode) { oldMode, newMode in
            controller.handlePaneModeTransition(from: oldMode, to: newMode)
        }
    }

    private var paneContent: some View {
        GeometryReader { proxy in
            let totalWidth = max(proxy.size.width, 1)
            let totalHeight = max(proxy.size.height, 1)
            let showEditor = isEditorVisible
            let showPreview = isPreviewVisible
            let isSplit = showEditor && showPreview
            let dividerWidth: CGFloat = 1
            let minPaneWidth: CGFloat = min(280, max(120, (totalWidth - dividerWidth) / 2))
            let rawEditorWidth = floor((totalWidth - dividerWidth) * splitRatio)
            let clampedEditorWidth = min(max(rawEditorWidth, minPaneWidth), max(minPaneWidth, totalWidth - dividerWidth - minPaneWidth))
            let editorWidth = isSplit ? clampedEditorWidth : totalWidth
            let previewWidth = isSplit ? max(1, totalWidth - dividerWidth - editorWidth) : totalWidth

            // Keep both `editorPane` (`NSTextView`/`NSScrollView`) and `previewPane` (`WKWebView`)
            // permanently mounted with stable structural identity so switching Split <-> Editor <-> Preview
            // never destroys the Undo/Redo stack, selection, scroll position, or Search/Jump targets.
            ZStack(alignment: .leading) {
                editorPane
                    .frame(width: editorWidth, height: totalHeight)
                    .opacity(showEditor ? 1 : 0)
                    .allowsHitTesting(showEditor)
                    .accessibilityHidden(!showEditor)
                    .zIndex(showEditor ? 1 : 0)

                if isSplit {
                    splitDivider(totalWidth: totalWidth, dividerWidth: dividerWidth, height: totalHeight)
                        .offset(x: editorWidth - 3)
                        .zIndex(3)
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

    private func splitDivider(totalWidth: CGFloat, dividerWidth: CGFloat, height: CGFloat) -> some View {
        ZStack {
            Rectangle()
                .fill(Color(nsColor: .separatorColor))
                .frame(width: dividerWidth, height: height)
        }
        .frame(width: 7, height: height)
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering && !isHoveringDivider {
                isHoveringDivider = true
                NSCursor.resizeLeftRight.push()
            } else if !hovering && isHoveringDivider {
                isHoveringDivider = false
                NSCursor.pop()
            }
        }
        .onDisappear {
            if isHoveringDivider {
                isHoveringDivider = false
                NSCursor.pop()
            }
        }
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { value in
                    let base = dragStartRatio ?? splitRatio
                    if dragStartRatio == nil {
                        dragStartRatio = base
                    }
                    let usableWidth = max(totalWidth - dividerWidth, 1)
                    let minFraction = min(0.45, 280 / usableWidth)
                    let proposed = base + (value.translation.width / usableWidth)
                    splitRatio = min(max(proposed, minFraction), 1 - minFraction)
                }
                .onEnded { _ in
                    dragStartRatio = nil
                }
        )
    }

    private var editorPane: some View {
        MarkdownEditorView(
            text: $document.text,
            fileURL: fileURL,
            isVisible: isEditorVisible,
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
            collapsedStartLines: controller.collapsedFoldLines,
            isVisible: isPreviewVisible,
            onToggleCheckbox: { index in
                controller.toggleCheckbox(at: index, documentText: $document.text)
            },
            onToggleFold: { line in
                controller.toggleFold(atStartLine: line)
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
        .help(L10n.string("toolbar.bold.help"))

        Button {
            controller.applyFormatting(.italic, documentText: $document.text)
        } label: {
            Image(systemName: "italic")
        }
        .help(L10n.string("toolbar.italic.help"))

        Button {
            controller.applyFormatting(.heading2, documentText: $document.text)
        } label: {
            Image(systemName: "textformat.size")
        }
        .help(L10n.string("toolbar.heading.help"))

        Button {
            controller.applyFormatting(.checklist, documentText: $document.text)
        } label: {
            Image(systemName: "checklist")
        }
        .help(L10n.string("toolbar.checklist.help"))

        Button {
            controller.applyFormatting(.link(url: nil), documentText: $document.text)
        } label: {
            Image(systemName: "link")
        }
        .help(L10n.string("toolbar.link.help"))

        Button {
            controller.presentSearchBar(withReplace: false)
        } label: {
            Image(systemName: "magnifyingglass")
        }
        .help(L10n.string("toolbar.search.help"))
    }

    private var shareToolbarMenu: some View {
        Menu {
            Button {
                controller.shareDocument(format: .markdownText, documentText: document.text, fileURL: fileURL)
            } label: {
                Label(OutgoingShareFormat.markdownText.localizedTitle, systemImage: OutgoingShareFormat.markdownText.systemImage)
            }

            Button {
                controller.shareDocument(format: .markdownFile, documentText: document.text, fileURL: fileURL)
            } label: {
                Label(OutgoingShareFormat.markdownFile.localizedTitle, systemImage: OutgoingShareFormat.markdownFile.systemImage)
            }

            Button {
                controller.shareDocument(format: .richText, documentText: document.text, fileURL: fileURL)
            } label: {
                Label(OutgoingShareFormat.richText.localizedTitle, systemImage: OutgoingShareFormat.richText.systemImage)
            }

            Divider()

            Button {
                controller.shareDocument(format: .pdf, documentText: document.text, fileURL: fileURL)
            } label: {
                Label(OutgoingShareFormat.pdf.localizedTitle, systemImage: OutgoingShareFormat.pdf.systemImage)
            }

            Button {
                controller.shareDocument(format: .docx, documentText: document.text, fileURL: fileURL)
            } label: {
                Label(OutgoingShareFormat.docx.localizedTitle, systemImage: OutgoingShareFormat.docx.systemImage)
            }

            Button {
                controller.shareDocument(format: .pages, documentText: document.text, fileURL: fileURL)
            } label: {
                Label(OutgoingShareFormat.pages.localizedTitle, systemImage: OutgoingShareFormat.pages.systemImage)
            }

            Divider()

            Button {
                controller.shareDocument(format: .agentXML, documentText: document.text, fileURL: fileURL)
            } label: {
                Label(OutgoingShareFormat.agentXML.localizedTitle, systemImage: OutgoingShareFormat.agentXML.systemImage)
            }

            Divider()

            Menu {
                ForEach(ExportedArtifactFormat.allCases) { artifactFormat in
                    Button {
                        controller.openExportedArtifactInDefaultApp(
                            format: artifactFormat,
                            documentText: document.text,
                            fileURL: fileURL
                        )
                    } label: {
                        Label(artifactFormat.localizedTitle, systemImage: artifactFormat.systemImage)
                    }
                }
            } label: {
                Label(L10n.string("menu.file.share.openInDefaultApp"), systemImage: "arrow.up.forward.app")
            }

            Menu {
                ForEach(ExportedArtifactFormat.allCases) { artifactFormat in
                    Button {
                        controller.saveExportedArtifactToICloudDrive(
                            format: artifactFormat,
                            documentText: document.text,
                            fileURL: fileURL
                        )
                    } label: {
                        Label(artifactFormat.localizedSaveTitle, systemImage: artifactFormat.systemImage)
                    }
                }
            } label: {
                Label(L10n.string("menu.file.share.saveToICloud"), systemImage: "icloud.and.arrow.up")
            }
        } label: {
            Image(systemName: "square.and.arrow.up")
        }
        .menuIndicator(.hidden)
        .help(L10n.string("toolbar.share.help"))
        .accessibilityLabel(L10n.string("toolbar.share.label"))
        .accessibilityIdentifier("toolbarShareMenu")
    }

    private var statusBar: some View {
        HStack(spacing: 12) {
            Text(controller.statusSummary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("statusBarSummary")

            if !controller.frontmatterDiagnostics.isEmpty {
                let count = controller.frontmatterDiagnostics.count
                Button {
                    isShowingFrontmatterPopover.toggle()
                } label: {
                    Label(
                        count == 1
                            ? L10n.string("status.yaml.oneIssue")
                            : L10n.format("status.yaml.manyIssues.format", count),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.orange)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("statusBarFrontmatterWarnings")
                .popover(isPresented: $isShowingFrontmatterPopover, arrowEdge: .top) {
                    frontmatterDiagnosticsPopover
                }
            }

            if !controller.collapsedFoldLines.isEmpty {
                let count = controller.collapsedFoldLines.count
                Button {
                    controller.unfoldAllSections()
                } label: {
                    Label(
                        count == 1
                            ? L10n.string("status.folded.one")
                            : L10n.format("status.folded.many.format", count),
                        systemImage: "chevron.right.circle"
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(L10n.string("menu.view.folding.unfoldAll"))
                .accessibilityIdentifier("statusBarFoldedCount")
            }

            if controller.attachmentCount > 0 {
                Label(L10n.format("status.attachments.format", controller.attachmentCount), systemImage: "paperclip")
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
            } else if let transientMessage = controller.transientStatusMessage {
                Text(transientMessage)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .accessibilityIdentifier("statusBarTransientMessage")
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

    private var frontmatterDiagnosticsPopover: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.string("status.yaml.popoverTitle"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            ForEach(controller.frontmatterDiagnostics) { diag in
                Button {
                    isShowingFrontmatterPopover = false
                    controller.jumpToLine(diag.lineNumber)
                } label: {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: diag.severity == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(diag.severity == .error ? .red : .orange)
                            .font(.caption)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.format("status.yaml.line.format", diag.lineNumber))
                                .font(.caption.weight(.semibold).monospacedDigit())
                            Text(diag.localizedMessage())
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .frame(width: 340)
    }
}
