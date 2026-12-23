import CoreMarkdown
import DocumentIO
import SwiftUI

@main
struct AntiMarkApp: App {
    @NSApplicationDelegateAdaptor(AntiMarkAppDelegate.self) private var appDelegate
    @FocusedValue(\.activeEditorActions) private var editorActions

    var body: some Scene {
        DocumentGroup(newDocument: MarkdownDocument.makeForNewWindow()) { file in
            ContentView(document: file.$document, fileURL: file.fileURL)
                .onOpenURL { url in
                    if url.scheme?.lowercased() == ShareHandoffStore.urlScheme {
                        ShareHandoffCoordinator.shared.handleIncomingURL(url)
                    }
                }
        }
        .defaultSize(width: 1120, height: 760)
        .commands {
            // Custom About window (© 2026 Kilian Golm + English tagline)
            CommandGroup(replacing: .appInfo) {
                Button(L10n.string("menu.about")) {
                    AboutWindowController.shared.showAboutWindow()
                }
            }

            // File save-as, import, export & Apple Notes bundle helper commands
            CommandGroup(after: .saveItem) {
                Button(FileMenuOrganizer.customSaveAsTitle) {
                    editorActions?.saveAs()
                }
                .keyboardShortcut("s", modifiers: [.shift, .command])
                .disabled(editorActions == nil)

                Divider()

                Button(L10n.string("menu.file.import")) {
                    if let editorActions {
                        editorActions.importDocument()
                    } else {
                        ImportExportCoordinator.shared.runImportFlow()
                    }
                }
                .keyboardShortcut("i", modifiers: [.shift, .command])

                Menu(L10n.string("menu.file.export")) {
                    Button(L10n.string("menu.file.export.pdf")) {
                        editorActions?.exportDocument(.pdf)
                    }
                    .keyboardShortcut("e", modifiers: [.shift, .command])
                    .disabled(editorActions == nil)

                    Divider()

                    Button(L10n.string("menu.file.export.docx")) {
                        editorActions?.exportDocument(.docx)
                    }
                    .disabled(editorActions == nil)

                    Button(L10n.string("menu.file.export.pages")) {
                        editorActions?.exportDocument(.pages)
                    }
                    .disabled(editorActions == nil)

                    Button(L10n.string("menu.file.export.html")) {
                        editorActions?.exportDocument(.html)
                    }
                    .disabled(editorActions == nil)

                    Button(L10n.string("menu.file.export.rtf")) {
                        editorActions?.exportDocument(.rtf)
                    }
                    .disabled(editorActions == nil)

                    Divider()

                    Button(L10n.string("menu.file.export.agentBundle")) {
                        if let editorActions {
                            editorActions.exportAgentContextBundle()
                        } else {
                            ImportExportCoordinator.shared.runAgentContextBundleExportFlow(initialDirectoryURL: nil)
                        }
                    }
                }

                Menu(L10n.string("menu.file.share")) {
                    Button(OutgoingShareFormat.markdownText.localizedTitle) {
                        editorActions?.shareDocument(.markdownText)
                    }
                    .disabled(editorActions == nil)

                    Button(OutgoingShareFormat.markdownFile.localizedTitle) {
                        editorActions?.shareDocument(.markdownFile)
                    }
                    .disabled(editorActions == nil)

                    Button(OutgoingShareFormat.richText.localizedTitle) {
                        editorActions?.shareDocument(.richText)
                    }
                    .disabled(editorActions == nil)

                    Divider()

                    Button(OutgoingShareFormat.pdf.localizedTitle) {
                        editorActions?.shareDocument(.pdf)
                    }
                    .disabled(editorActions == nil)

                    Button(OutgoingShareFormat.docx.localizedTitle) {
                        editorActions?.shareDocument(.docx)
                    }
                    .disabled(editorActions == nil)

                    Button(OutgoingShareFormat.pages.localizedTitle) {
                        editorActions?.shareDocument(.pages)
                    }
                    .disabled(editorActions == nil)

                    Divider()

                    Button(OutgoingShareFormat.agentXML.localizedTitle) {
                        editorActions?.shareDocument(.agentXML)
                    }
                    .disabled(editorActions == nil)

                    Divider()

                    Menu(L10n.string("menu.file.share.openInDefaultApp")) {
                        ForEach(ExportedArtifactFormat.allCases) { artifactFormat in
                            Button(artifactFormat.localizedTitle) {
                                editorActions?.openExportedArtifactInDefaultApp(artifactFormat)
                            }
                            .disabled(editorActions == nil)
                        }
                    }

                    Menu(L10n.string("menu.file.share.saveToICloud")) {
                        ForEach(ExportedArtifactFormat.allCases) { artifactFormat in
                            Button(artifactFormat.localizedSaveTitle) {
                                editorActions?.saveExportedArtifactToICloudDrive(artifactFormat)
                            }
                            .disabled(editorActions == nil)
                        }
                    }
                }

                Button(L10n.string("menu.file.revealAttachments")) {
                    editorActions?.revealAttachmentsFolder()
                }
                .disabled(editorActions == nil)
            }

            // Clipboard commands tailored for Apple Notes round-trip
            CommandGroup(after: .pasteboard) {
                Divider()
                Button(L10n.string("menu.edit.copyMarkdown")) {
                    editorActions?.copyAsMarkdown()
                }
                .keyboardShortcut("c", modifiers: [.shift, .option, .command])
                .disabled(editorActions == nil)

                Button(L10n.string("menu.edit.copyRichText")) {
                    editorActions?.copyFormattedForAppleNotes()
                }
                .keyboardShortcut("c", modifiers: [.option, .command])
                .disabled(editorActions == nil)

                Button(L10n.string("menu.edit.pasteMarkdown")) {
                    editorActions?.pasteAsMarkdown()
                }
                .keyboardShortcut("v", modifiers: [.shift, .option, .command])
                .disabled(editorActions == nil)
            }

            // Native Find & Replace (with Regex support)
            CommandGroup(replacing: .textEditing) {
                Menu(L10n.string("menu.find")) {
                    Button(L10n.string("menu.find.find")) {
                        editorActions?.presentSearch(false)
                    }
                    .keyboardShortcut("f", modifiers: [.command])
                    .disabled(editorActions == nil)

                    Button(L10n.string("menu.find.findAndReplace")) {
                        editorActions?.presentSearch(true)
                    }
                    .keyboardShortcut("f", modifiers: [.option, .command])
                    .disabled(editorActions == nil)

                    Divider()

                    Button(L10n.string("menu.find.next")) {
                        editorActions?.findNext()
                    }
                    .keyboardShortcut("g", modifiers: [.command])
                    .disabled(editorActions == nil)

                    Button(L10n.string("menu.find.previous")) {
                        editorActions?.findPrevious()
                    }
                    .keyboardShortcut("g", modifiers: [.shift, .command])
                    .disabled(editorActions == nil)
                }
            }

            // Apple Notes–aligned Format menu (Option A)
            CommandMenu(L10n.string("menu.format")) {
                Button(L10n.string("menu.format.titleH1")) {
                    editorActions?.applyFormatting(.heading1)
                }
                .keyboardShortcut("t", modifiers: [.shift, .command])
                .disabled(editorActions == nil)

                Button(L10n.string("menu.format.headingH2")) {
                    editorActions?.applyFormatting(.heading2)
                }
                .keyboardShortcut("h", modifiers: [.shift, .command])
                .disabled(editorActions == nil)

                Button(L10n.string("menu.format.subheadingH3")) {
                    editorActions?.applyFormatting(.heading3)
                }
                .keyboardShortcut("j", modifiers: [.shift, .command])
                .disabled(editorActions == nil)

                Button(L10n.string("menu.format.body")) {
                    editorActions?.applyFormatting(.body)
                }
                .keyboardShortcut("b", modifiers: [.shift, .command])
                .disabled(editorActions == nil)

                Divider()

                Button(L10n.string("menu.format.bold")) {
                    editorActions?.applyFormatting(.bold)
                }
                .keyboardShortcut("b", modifiers: [.command])
                .disabled(editorActions == nil)

                Button(L10n.string("menu.format.italic")) {
                    editorActions?.applyFormatting(.italic)
                }
                .keyboardShortcut("i", modifiers: [.command])
                .disabled(editorActions == nil)

                Button(L10n.string("menu.format.strikethrough")) {
                    editorActions?.applyFormatting(.strikethrough)
                }
                .keyboardShortcut("x", modifiers: [.shift, .command])
                .disabled(editorActions == nil)

                Button(L10n.string("menu.format.monospace")) {
                    editorActions?.applyFormatting(.monospace)
                }
                .keyboardShortcut("m", modifiers: [.shift, .command])
                .disabled(editorActions == nil)

                Divider()

                Button(L10n.string("menu.format.checklist")) {
                    editorActions?.applyFormatting(.checklist)
                }
                .keyboardShortcut("l", modifiers: [.shift, .command])
                .disabled(editorActions == nil)

                Button(L10n.string("menu.format.toggleChecklist")) {
                    editorActions?.applyFormatting(.toggleChecklistState)
                }
                .keyboardShortcut("u", modifiers: [.shift, .command])
                .disabled(editorActions == nil)

                Button(L10n.string("menu.format.bulletedList")) {
                    editorActions?.applyFormatting(.bulletList)
                }
                .keyboardShortcut("7", modifiers: [.option, .command])
                .disabled(editorActions == nil)

                Button(L10n.string("menu.format.numberedList")) {
                    editorActions?.applyFormatting(.numberedList)
                }
                .keyboardShortcut("8", modifiers: [.option, .command])
                .disabled(editorActions == nil)

                Button(L10n.string("menu.format.blockquote")) {
                    editorActions?.applyFormatting(.blockquote)
                }
                .keyboardShortcut("'", modifiers: [.command])
                .disabled(editorActions == nil)

                Divider()

                Button(L10n.string("menu.format.addLink")) {
                    editorActions?.applyFormatting(.link(url: nil))
                }
                .keyboardShortcut("k", modifiers: [.command])
                .disabled(editorActions == nil)

                Divider()

                Button(L10n.string("menu.format.cleanUpMarkdown")) {
                    editorActions?.applyFormatting(.cleanUpTextToMarkdown)
                }
                .keyboardShortcut("m", modifiers: [.control, .shift, .command])
                .disabled(editorActions == nil)
            }

            // Dedicated AI Agent workflow menu (Templates, Frontmatter, Semantic XML & Bundles)
            CommandMenu(L10n.string("menu.agent")) {
                Button(L10n.string("menu.agent.insertFrontmatter")) {
                    editorActions?.insertYAMLFrontmatter()
                }
                .keyboardShortcut("y", modifiers: [.control, .option, .command])
                .disabled(editorActions == nil)

                Menu(L10n.string("menu.agent.insertTemplate")) {
                    ForEach(AgenticTemplateKind.allCases) { template in
                        Button(L10n.templateTitle(template)) {
                            editorActions?.insertAgenticTemplate(template)
                        }
                        .disabled(editorActions == nil)
                    }
                }

                Divider()

                Menu(L10n.string("menu.agent.wrapXMLTag")) {
                    ForEach(XMLPromptBlockSupport.presetTagNames, id: \.self) { preset in
                        Button("<\(preset)>") {
                            editorActions?.applyFormatting(.wrapXMLTag(name: preset))
                        }
                        .disabled(editorActions == nil)
                    }

                    Divider()

                    Button(L10n.string("menu.agent.customXMLTag")) {
                        editorActions?.promptCustomXMLTag()
                    }
                    .keyboardShortcut("x", modifiers: [.control, .command])
                    .disabled(editorActions == nil)
                }

                Divider()

                Button(L10n.string("menu.agent.copyXMLContext")) {
                    editorActions?.copyAsAgentXMLContext()
                }
                .keyboardShortcut("c", modifiers: [.control, .option, .command])
                .disabled(editorActions == nil)

                Button(L10n.string("menu.agent.exportBundle")) {
                    if let editorActions {
                        editorActions.exportAgentContextBundle()
                    } else {
                        ImportExportCoordinator.shared.runAgentContextBundleExportFlow(initialDirectoryURL: nil)
                    }
                }
            }

            // View Pane toggles
            CommandGroup(after: .toolbar) {
                Divider()
                Button(L10n.string("menu.view.editorOnly")) {
                    editorActions?.setPaneMode(.editorOnly)
                }
                .keyboardShortcut("1", modifiers: [.control, .command])
                .disabled(editorActions == nil)

                Button(L10n.string("menu.view.splitView")) {
                    editorActions?.setPaneMode(.split)
                }
                .keyboardShortcut("2", modifiers: [.control, .command])
                .disabled(editorActions == nil)

                Button(L10n.string("menu.view.previewOnly")) {
                    editorActions?.setPaneMode(.previewOnly)
                }
                .keyboardShortcut("3", modifiers: [.control, .command])
                .disabled(editorActions == nil)

                Button(L10n.string("menu.view.togglePreview")) {
                    editorActions?.togglePreviewPane()
                }
                .keyboardShortcut("p", modifiers: [.control, .command])
                .disabled(editorActions == nil)

                Divider()

                Menu(L10n.string("menu.view.folding")) {
                    Button(L10n.string("menu.view.folding.toggle")) {
                        editorActions?.toggleFoldAtCursor()
                    }
                    .keyboardShortcut("f", modifiers: [.control, .option])
                    .disabled(editorActions == nil)

                    Divider()

                    Button(L10n.string("menu.view.folding.fold")) {
                        editorActions?.foldSectionAtCursor()
                    }
                    .keyboardShortcut(.leftArrow, modifiers: [.option, .command])
                    .disabled(editorActions == nil)

                    Button(L10n.string("menu.view.folding.unfold")) {
                        editorActions?.unfoldSectionAtCursor()
                    }
                    .keyboardShortcut(.rightArrow, modifiers: [.option, .command])
                    .disabled(editorActions == nil)

                    Divider()

                    Button(L10n.string("menu.view.folding.foldAll")) {
                        editorActions?.foldAllSections()
                    }
                    .keyboardShortcut(.leftArrow, modifiers: [.option, .shift, .command])
                    .disabled(editorActions == nil)

                    Button(L10n.string("menu.view.folding.unfoldAll")) {
                        editorActions?.unfoldAllSections()
                    }
                    .keyboardShortcut(.rightArrow, modifiers: [.option, .shift, .command])
                    .disabled(editorActions == nil)
                }
            }

            // Offline In-App Help
            CommandGroup(replacing: .help) {
                Button(L10n.string("menu.help.antiMarkHelp")) {
                    HelpWindowController.shared.showHelpWindow()
                }
                .keyboardShortcut("?", modifiers: [.command])
            }
        }
    }
}
