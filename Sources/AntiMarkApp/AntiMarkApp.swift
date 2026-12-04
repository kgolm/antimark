import CoreMarkdown
import DocumentIO
import SwiftUI

@main
struct AntiMarkApp: App {
    @NSApplicationDelegateAdaptor(AntiMarkAppDelegate.self) private var appDelegate
    @FocusedValue(\.activeEditorActions) private var editorActions

    var body: some Scene {
        DocumentGroup(newDocument: MarkdownDocument()) { file in
            ContentView(document: file.$document, fileURL: file.fileURL)
        }
        .defaultSize(width: 1120, height: 760)
        .commands {
            // File save-as, import, export & Apple Notes bundle helper commands
            CommandGroup(after: .saveItem) {
                Button(FileMenuOrganizer.customSaveAsTitle) {
                    editorActions?.saveAs()
                }
                .keyboardShortcut("s", modifiers: [.shift, .command])
                .disabled(editorActions == nil)

                Divider()

                Button("Import…") {
                    if let editorActions {
                        editorActions.importDocument()
                    } else {
                        ImportExportCoordinator.shared.runImportFlow()
                    }
                }
                .keyboardShortcut("i", modifiers: [.shift, .command])

                Menu("Export") {
                    Button("PDF…") {
                        editorActions?.exportDocument(.pdf)
                    }
                    .keyboardShortcut("e", modifiers: [.shift, .command])
                    .disabled(editorActions == nil)

                    Divider()

                    Button("Word Document (DOCX)…") {
                        editorActions?.exportDocument(.docx)
                    }
                    .disabled(editorActions == nil)

                    Button("Apple Pages (.pages)…") {
                        editorActions?.exportDocument(.pages)
                    }
                    .disabled(editorActions == nil)

                    Button("HTML (Self-Contained)…") {
                        editorActions?.exportDocument(.html)
                    }
                    .disabled(editorActions == nil)

                    Button("Rich Text (RTF)…") {
                        editorActions?.exportDocument(.rtf)
                    }
                    .disabled(editorActions == nil)

                    Divider()

                    Button("Agent Context Bundle (.xml)…") {
                        if let editorActions {
                            editorActions.exportAgentContextBundle()
                        } else {
                            ImportExportCoordinator.shared.runAgentContextBundleExportFlow(initialDirectoryURL: nil)
                        }
                    }
                }

                Button("Reveal Attachments in Finder") {
                    editorActions?.revealAttachmentsFolder()
                }
                .disabled(editorActions == nil)
            }

            // Clipboard commands tailored for Apple Notes round-trip
            CommandGroup(after: .pasteboard) {
                Divider()
                Button("Copy as Markdown") {
                    editorActions?.copyAsMarkdown()
                }
                .keyboardShortcut("c", modifiers: [.shift, .option, .command])
                .disabled(editorActions == nil)

                Button("Copy as Rich Text (HTML/RTF)") {
                    editorActions?.copyFormattedForAppleNotes()
                }
                .keyboardShortcut("c", modifiers: [.option, .command])
                .disabled(editorActions == nil)

                Button("Paste as Markdown") {
                    editorActions?.pasteAsMarkdown()
                }
                .keyboardShortcut("v", modifiers: [.shift, .option, .command])
                .disabled(editorActions == nil)
            }

            // Native Find & Replace (with Regex support)
            CommandGroup(replacing: .textEditing) {
                Menu("Find") {
                    Button("Find…") {
                        editorActions?.presentSearch(false)
                    }
                    .keyboardShortcut("f", modifiers: [.command])
                    .disabled(editorActions == nil)

                    Button("Find and Replace…") {
                        editorActions?.presentSearch(true)
                    }
                    .keyboardShortcut("f", modifiers: [.option, .command])
                    .disabled(editorActions == nil)

                    Divider()

                    Button("Find Next") {
                        editorActions?.findNext()
                    }
                    .keyboardShortcut("g", modifiers: [.command])
                    .disabled(editorActions == nil)

                    Button("Find Previous") {
                        editorActions?.findPrevious()
                    }
                    .keyboardShortcut("g", modifiers: [.shift, .command])
                    .disabled(editorActions == nil)
                }
            }

            // Apple Notes–aligned Format menu (Option A)
            CommandMenu("Format") {
                Button("Title (H1)") {
                    editorActions?.applyFormatting(.heading1)
                }
                .keyboardShortcut("t", modifiers: [.shift, .command])
                .disabled(editorActions == nil)

                Button("Heading (H2)") {
                    editorActions?.applyFormatting(.heading2)
                }
                .keyboardShortcut("h", modifiers: [.shift, .command])
                .disabled(editorActions == nil)

                Button("Subheading (H3)") {
                    editorActions?.applyFormatting(.heading3)
                }
                .keyboardShortcut("j", modifiers: [.shift, .command])
                .disabled(editorActions == nil)

                Button("Body") {
                    editorActions?.applyFormatting(.body)
                }
                .keyboardShortcut("b", modifiers: [.shift, .command])
                .disabled(editorActions == nil)

                Divider()

                Button("Bold") {
                    editorActions?.applyFormatting(.bold)
                }
                .keyboardShortcut("b", modifiers: [.command])
                .disabled(editorActions == nil)

                Button("Italic") {
                    editorActions?.applyFormatting(.italic)
                }
                .keyboardShortcut("i", modifiers: [.command])
                .disabled(editorActions == nil)

                Button("Strikethrough") {
                    editorActions?.applyFormatting(.strikethrough)
                }
                .keyboardShortcut("x", modifiers: [.shift, .command])
                .disabled(editorActions == nil)

                Button("Monospace / Code") {
                    editorActions?.applyFormatting(.monospace)
                }
                .keyboardShortcut("m", modifiers: [.shift, .command])
                .disabled(editorActions == nil)

                Divider()

                Button("Checklist") {
                    editorActions?.applyFormatting(.checklist)
                }
                .keyboardShortcut("l", modifiers: [.shift, .command])
                .disabled(editorActions == nil)

                Button("Toggle Checklist Item") {
                    editorActions?.applyFormatting(.toggleChecklistState)
                }
                .keyboardShortcut("u", modifiers: [.shift, .command])
                .disabled(editorActions == nil)

                Button("Bulleted List") {
                    editorActions?.applyFormatting(.bulletList)
                }
                .keyboardShortcut("7", modifiers: [.option, .command])
                .disabled(editorActions == nil)

                Button("Numbered List") {
                    editorActions?.applyFormatting(.numberedList)
                }
                .keyboardShortcut("8", modifiers: [.option, .command])
                .disabled(editorActions == nil)

                Button("Blockquote") {
                    editorActions?.applyFormatting(.blockquote)
                }
                .keyboardShortcut("'", modifiers: [.command])
                .disabled(editorActions == nil)

                Divider()

                Button("Add Link") {
                    editorActions?.applyFormatting(.link(url: nil))
                }
                .keyboardShortcut("k", modifiers: [.command])
                .disabled(editorActions == nil)

                Divider()

                Button("Clean Up Text to Markdown") {
                    editorActions?.applyFormatting(.cleanUpTextToMarkdown)
                }
                .keyboardShortcut("m", modifiers: [.control, .shift, .command])
                .disabled(editorActions == nil)
            }

            // Dedicated AI Agent workflow menu (Templates, Frontmatter, Semantic XML & Bundles)
            CommandMenu("Agent") {
                Button("Insert YAML Frontmatter") {
                    editorActions?.insertYAMLFrontmatter()
                }
                .keyboardShortcut("y", modifiers: [.control, .option, .command])
                .disabled(editorActions == nil)

                Menu("Insert Template") {
                    ForEach(AgenticTemplateKind.allCases) { template in
                        Button(template.displayName) {
                            editorActions?.insertAgenticTemplate(template)
                        }
                        .disabled(editorActions == nil)
                    }
                }

                Divider()

                Menu("Wrap in XML Tag") {
                    ForEach(XMLPromptBlockSupport.presetTagNames, id: \.self) { preset in
                        Button("<\(preset)>") {
                            editorActions?.applyFormatting(.wrapXMLTag(name: preset))
                        }
                        .disabled(editorActions == nil)
                    }

                    Divider()

                    Button("Custom XML Tag…") {
                        editorActions?.promptCustomXMLTag()
                    }
                    .keyboardShortcut("x", modifiers: [.control, .command])
                    .disabled(editorActions == nil)
                }

                Divider()

                Button("Copy as Agent XML Context") {
                    editorActions?.copyAsAgentXMLContext()
                }
                .keyboardShortcut("c", modifiers: [.control, .option, .command])
                .disabled(editorActions == nil)

                Button("Export Agent Context Bundle (.xml)…") {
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

            // Offline In-App Help
            CommandGroup(replacing: .help) {
                Button("AntiMark Help") {
                    HelpWindowController.shared.showHelpWindow()
                }
                .keyboardShortcut("?", modifiers: [.command])
            }
        }
    }
}
