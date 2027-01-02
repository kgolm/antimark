import CoreMarkdown
import DocumentIO
import os
import SwiftUI
import UIKit

/// Declarative catalog of iPadOS hardware keyboard shortcuts exposed via SwiftUI `.commands`
/// (automatically surfaced in the iPadOS 26+ top menu bar via `Globe + M` / top-edge pointer or swipe).
struct iOSKeyboardShortcutDescriptor: Equatable, Hashable, Sendable {
    let id: String
    let key: String
    let modifiers: String
}

enum iOSKeyboardShortcutCatalog {
    static let all: [iOSKeyboardShortcutDescriptor] = [
        // File
        .init(id: "file.saveAs", key: "s", modifiers: "shift+cmd"),
        // Find
        .init(id: "find.find", key: "f", modifiers: "cmd"),
        .init(id: "find.replace", key: "f", modifiers: "opt+cmd"),
        .init(id: "find.next", key: "g", modifiers: "cmd"),
        .init(id: "find.previous", key: "g", modifiers: "shift+cmd"),
        // Format
        .init(id: "format.h1", key: "t", modifiers: "shift+cmd"),
        .init(id: "format.h2", key: "h", modifiers: "shift+cmd"),
        .init(id: "format.h3", key: "j", modifiers: "shift+cmd"),
        .init(id: "format.body", key: "b", modifiers: "shift+cmd"),
        .init(id: "format.bold", key: "b", modifiers: "cmd"),
        .init(id: "format.italic", key: "i", modifiers: "cmd"),
        .init(id: "format.strikethrough", key: "x", modifiers: "shift+cmd"),
        .init(id: "format.monospace", key: "m", modifiers: "shift+cmd"),
        .init(id: "format.checklist", key: "l", modifiers: "shift+cmd"),
        .init(id: "format.toggleChecklist", key: "u", modifiers: "shift+cmd"),
        .init(id: "format.bulletList", key: "7", modifiers: "opt+cmd"),
        .init(id: "format.numberedList", key: "8", modifiers: "opt+cmd"),
        .init(id: "format.blockquote", key: "'", modifiers: "cmd"),
        .init(id: "format.link", key: "k", modifiers: "cmd"),
        .init(id: "format.cleanUp", key: "m", modifiers: "ctrl+shift+cmd"),
        // Agent
        .init(id: "agent.frontmatter", key: "y", modifiers: "ctrl+opt+cmd"),
        .init(id: "agent.customXML", key: "x", modifiers: "ctrl+cmd"),
        .init(id: "agent.copyXML", key: "c", modifiers: "ctrl+opt+cmd"),
        // View & Folding
        .init(id: "view.editor", key: "1", modifiers: "ctrl+cmd"),
        .init(id: "view.split", key: "2", modifiers: "ctrl+cmd"),
        .init(id: "view.preview", key: "3", modifiers: "ctrl+cmd"),
        .init(id: "view.togglePreview", key: "p", modifiers: "ctrl+cmd"),
        .init(id: "fold.toggle", key: "f", modifiers: "ctrl+opt"),
        .init(id: "fold.fold", key: "leftArrow", modifiers: "opt+cmd"),
        .init(id: "fold.unfold", key: "rightArrow", modifiers: "opt+cmd"),
        .init(id: "fold.foldAll", key: "leftArrow", modifiers: "opt+shift+cmd"),
        .init(id: "fold.unfoldAll", key: "rightArrow", modifiers: "opt+shift+cmd"),
        // Help
        .init(id: "help.open", key: "?", modifiers: "cmd")
    ]
}

@MainActor
final class AntiMarkiOSAppDelegate: NSObject, UIApplicationDelegate {
    /// Preserves SwiftUI `DocumentGroup`'s incoming `UISceneConfiguration` (`name`, `role`, metadata)
    /// via `.copy()` instead of replacing it with `name: nil`, preventing multi-window / Windowed-Mode
    /// cold-start scene mismatches while still chaining `AntiMarkiOSSceneDelegate` for `antimark://` URLs.
    static func resolvedSceneConfiguration(
        from baseConfiguration: UISceneConfiguration,
        role: UISceneSession.Role
    ) -> UISceneConfiguration {
        let configuration = (baseConfiguration.copy() as? UISceneConfiguration)
            ?? UISceneConfiguration(name: baseConfiguration.name, sessionRole: role)
        configuration.delegateClass = AntiMarkiOSSceneDelegate.self
        return configuration
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        Self.resolvedSceneConfiguration(
            from: connectingSceneSession.configuration,
            role: connectingSceneSession.role
        )
    }
}

@MainActor
final class AntiMarkiOSSceneDelegate: NSObject, UIWindowSceneDelegate {
    private static let sceneLogger = Logger(subsystem: "de.antimark.ios", category: "ShareHandoff")

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        Self.sceneLogger.debug(
            "scene willConnectTo urls=\(connectionOptions.urlContexts.count, privacy: .public) activation=\(String(describing: scene.activationState), privacy: .public)"
        )
        for context in connectionOptions.urlContexts {
            if context.url.scheme?.lowercased() == ShareHandoffStore.urlScheme {
                Self.sceneLogger.debug(
                    "scene willConnectTo antimark host=\(context.url.host ?? "nil", privacy: .public)"
                )
                iOSShareHandoffCoordinator.shared.handleIncomingURL(context.url)
            }
        }
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        Self.sceneLogger.debug(
            "scene openURLContexts urls=\(URLContexts.count, privacy: .public) activation=\(String(describing: scene.activationState), privacy: .public)"
        )
        for context in URLContexts {
            if context.url.scheme?.lowercased() == ShareHandoffStore.urlScheme {
                Self.sceneLogger.debug(
                    "scene openURLContexts antimark host=\(context.url.host ?? "nil", privacy: .public)"
                )
                iOSShareHandoffCoordinator.shared.handleIncomingURL(context.url)
            }
        }
    }
}

@main
struct AntiMarkiOSApp: App {
    @UIApplicationDelegateAdaptor(AntiMarkiOSAppDelegate.self) private var appDelegate

    init() {
        // Purge expired outgoing share staging & stale incoming handoff files (> 24 h / > 1 h)
        OutgoingShareStagingStore().purgeStaleSessions()
        ShareHandoffStore.forAppGroup().purgeStaleFiles()
    }

    var body: some Scene {
        DocumentGroup(newDocument: MarkdownDocument.makeForNewWindow()) { file in
            iOSDocumentEditorView(
                document: file.$document,
                fileURL: file.fileURL
            )
            .onOpenURL { incomingURL in
                iOSShareHandoffCoordinator.shared.handleIncomingURL(incomingURL)
            }
        }
        .commands {
            AntiMarkiOSCommands()
        }
    }
}

/// Dedicated SwiftUI `Commands` container observing both `@FocusedValue` and `iOSActiveSceneActionsRegistry`
/// directly inside `Commands` (never on root `AntiMarkiOSApp.body`, so registry updates cannot re-evaluate
/// `DocumentGroup` mid-cold-start) while keeping iPadOS 26/27 menu bar items enabled when focus shifts.
private struct AntiMarkiOSCommands: Commands {
    @FocusedValue(\.iOSActiveEditorActions) private var focusedEditorActions
    private let registry = iOSActiveSceneActionsRegistry.shared

    private var editorActions: iOSActiveEditorActions? {
        focusedEditorActions ?? registry.activeActions
    }

    var body: some Commands {
        // File: Save As… (`⇧⌘S`)
        CommandGroup(after: .saveItem) {
            Button(iOSL10n.string("toolbar.saveAs")) {
                editorActions?.presentSaveAs()
            }
            .keyboardShortcut("s", modifiers: [.shift, .command])
            .disabled(editorActions == nil)
        }

        // Find & Replace (`⌘F`, `⌥⌘F`, `⌘G`, `⇧⌘G`)
        CommandGroup(after: .pasteboard) {
            Divider()

            Menu(iOSL10n.string("menu.find")) {
                Button(iOSL10n.string("toolbar.find")) {
                    editorActions?.presentSearch(false)
                }
                .keyboardShortcut("f", modifiers: [.command])
                .disabled(editorActions == nil)

                Button(iOSL10n.string("toolbar.findAndReplace")) {
                    editorActions?.presentSearch(true)
                }
                .keyboardShortcut("f", modifiers: [.option, .command])
                .disabled(editorActions == nil)

                Divider()

                Button(iOSL10n.string("search.next")) {
                    editorActions?.findNext()
                }
                .keyboardShortcut("g", modifiers: [.command])
                .disabled(editorActions == nil)

                Button(iOSL10n.string("search.previous")) {
                    editorActions?.findPrevious()
                }
                .keyboardShortcut("g", modifiers: [.shift, .command])
                .disabled(editorActions == nil)
            }
        }

        // Format menu (Apple Notes & macOS parity)
        CommandMenu(iOSL10n.string("menu.format")) {
            Button(iOSL10n.string("toolbar.heading1")) {
                editorActions?.applyFormatting(.heading1)
            }
            .keyboardShortcut("t", modifiers: [.shift, .command])
            .disabled(editorActions == nil)

            Button(iOSL10n.string("toolbar.heading")) {
                editorActions?.applyFormatting(.heading2)
            }
            .keyboardShortcut("h", modifiers: [.shift, .command])
            .disabled(editorActions == nil)

            Button(iOSL10n.string("toolbar.heading3")) {
                editorActions?.applyFormatting(.heading3)
            }
            .keyboardShortcut("j", modifiers: [.shift, .command])
            .disabled(editorActions == nil)

            Button(iOSL10n.string("toolbar.body")) {
                editorActions?.applyFormatting(.body)
            }
            .keyboardShortcut("b", modifiers: [.shift, .command])
            .disabled(editorActions == nil)

            Divider()

            Button(iOSL10n.string("toolbar.bold")) {
                editorActions?.applyFormatting(.bold)
            }
            .keyboardShortcut("b", modifiers: [.command])
            .disabled(editorActions == nil)

            Button(iOSL10n.string("toolbar.italic")) {
                editorActions?.applyFormatting(.italic)
            }
            .keyboardShortcut("i", modifiers: [.command])
            .disabled(editorActions == nil)

            Button(iOSL10n.string("toolbar.strikethrough")) {
                editorActions?.applyFormatting(.strikethrough)
            }
            .keyboardShortcut("x", modifiers: [.shift, .command])
            .disabled(editorActions == nil)

            Button(iOSL10n.string("toolbar.monospace")) {
                editorActions?.applyFormatting(.monospace)
            }
            .keyboardShortcut("m", modifiers: [.shift, .command])
            .disabled(editorActions == nil)

            Divider()

            Button(iOSL10n.string("toolbar.checklist")) {
                editorActions?.applyFormatting(.checklist)
            }
            .keyboardShortcut("l", modifiers: [.shift, .command])
            .disabled(editorActions == nil)

            Button(iOSL10n.string("toolbar.toggleChecklist")) {
                editorActions?.applyFormatting(.toggleChecklistState)
            }
            .keyboardShortcut("u", modifiers: [.shift, .command])
            .disabled(editorActions == nil)

            Button(iOSL10n.string("toolbar.bulletList")) {
                editorActions?.applyFormatting(.bulletList)
            }
            .keyboardShortcut("7", modifiers: [.option, .command])
            .disabled(editorActions == nil)

            Button(iOSL10n.string("toolbar.numberedList")) {
                editorActions?.applyFormatting(.numberedList)
            }
            .keyboardShortcut("8", modifiers: [.option, .command])
            .disabled(editorActions == nil)

            Button(iOSL10n.string("toolbar.blockquote")) {
                editorActions?.applyFormatting(.blockquote)
            }
            .keyboardShortcut("'", modifiers: [.command])
            .disabled(editorActions == nil)

            Button(iOSL10n.string("toolbar.link")) {
                editorActions?.applyFormatting(.link(url: nil))
            }
            .keyboardShortcut("k", modifiers: [.command])
            .disabled(editorActions == nil)

            Divider()

            Button(iOSL10n.string("agent.cleanUpMarkdown")) {
                editorActions?.cleanUpTextToMarkdown()
            }
            .keyboardShortcut("m", modifiers: [.control, .shift, .command])
            .disabled(editorActions == nil)
        }

        // Agentic Workflows menu
        CommandMenu(iOSL10n.string("menu.agent")) {
            Button(iOSL10n.string("agent.insertFrontmatter")) {
                editorActions?.insertYAMLFrontmatter()
            }
            .keyboardShortcut("y", modifiers: [.control, .option, .command])
            .disabled(editorActions == nil)

            Menu(iOSL10n.string("agent.insertTemplate")) {
                Button(iOSL10n.templateTitle(.structuredPrompt)) {
                    editorActions?.insertAgenticTemplate(.structuredPrompt)
                }
                .disabled(editorActions == nil)

                Button(iOSL10n.templateTitle(.preCodeTestMatrix)) {
                    editorActions?.insertAgenticTemplate(.preCodeTestMatrix)
                }
                .disabled(editorActions == nil)

                Button(iOSL10n.templateTitle(.agentSkillSkeleton)) {
                    editorActions?.insertAgenticTemplate(.agentSkillSkeleton)
                }
                .disabled(editorActions == nil)
            }

            Divider()

            Menu(iOSL10n.string("agent.wrapXMLTag")) {
                Button("<context>") {
                    editorActions?.applyFormatting(.wrapXMLTag(name: "context"))
                }
                .disabled(editorActions == nil)

                Button("<instructions>") {
                    editorActions?.applyFormatting(.wrapXMLTag(name: "instructions"))
                }
                .disabled(editorActions == nil)

                Button("<constraints>") {
                    editorActions?.applyFormatting(.wrapXMLTag(name: "constraints"))
                }
                .disabled(editorActions == nil)

                Button("<example>") {
                    editorActions?.applyFormatting(.wrapXMLTag(name: "example"))
                }
                .disabled(editorActions == nil)

                Button("<output_format>") {
                    editorActions?.applyFormatting(.wrapXMLTag(name: "output_format"))
                }
                .disabled(editorActions == nil)

                Divider()

                Button(iOSL10n.string("agent.customXMLTag")) {
                    editorActions?.presentCustomXMLTagPrompt()
                }
                .keyboardShortcut("x", modifiers: [.control, .command])
                .disabled(editorActions == nil)
            }

            Divider()

            Button(iOSL10n.string("agent.copyXMLContext")) {
                editorActions?.copyAsAgentXMLContext()
            }
            .keyboardShortcut("c", modifiers: [.control, .option, .command])
            .disabled(editorActions == nil)
        }

        // View & Document Folding shortcuts
        CommandGroup(after: .toolbar) {
            Divider()

            Button(iOSL10n.string("pane.editor")) {
                editorActions?.setPaneMode(.editorOnly)
            }
            .keyboardShortcut("1", modifiers: [.control, .command])
            .disabled(editorActions == nil)

            Button(iOSL10n.string("pane.split")) {
                editorActions?.setPaneMode(.split)
            }
            .keyboardShortcut("2", modifiers: [.control, .command])
            .disabled(editorActions == nil)

            Button(iOSL10n.string("pane.preview")) {
                editorActions?.setPaneMode(.previewOnly)
            }
            .keyboardShortcut("3", modifiers: [.control, .command])
            .disabled(editorActions == nil)

            Button(iOSL10n.string("menu.view.togglePreview")) {
                editorActions?.togglePreviewPane()
            }
            .keyboardShortcut("p", modifiers: [.control, .command])
            .disabled(editorActions == nil)

            Divider()

            Menu(iOSL10n.string("folding.menu")) {
                Button(iOSL10n.string("folding.toggle")) {
                    editorActions?.toggleFoldAtCursor()
                }
                .keyboardShortcut("f", modifiers: [.control, .option])
                .disabled(editorActions == nil)

                Button(iOSL10n.string("folding.fold")) {
                    editorActions?.foldSectionAtCursor()
                }
                .keyboardShortcut(.leftArrow, modifiers: [.option, .command])
                .disabled(editorActions == nil)

                Button(iOSL10n.string("folding.unfold")) {
                    editorActions?.unfoldSectionAtCursor()
                }
                .keyboardShortcut(.rightArrow, modifiers: [.option, .command])
                .disabled(editorActions == nil)

                Divider()

                Button(iOSL10n.string("folding.foldAll")) {
                    editorActions?.foldAllSections()
                }
                .keyboardShortcut(.leftArrow, modifiers: [.option, .shift, .command])
                .disabled(editorActions == nil)

                Button(iOSL10n.string("folding.unfoldAll")) {
                    editorActions?.unfoldAllSections()
                }
                .keyboardShortcut(.rightArrow, modifiers: [.option, .shift, .command])
                .disabled(editorActions == nil)
            }
        }

        // Help menu (`⌘?`, replaces empty default iPadOS Help menu)
        CommandGroup(replacing: .help) {
            Button(iOSL10n.string("help.menu.title")) {
                if let editorActions {
                    editorActions.presentHelp()
                } else {
                    iOSHelpModalPresenter.presentStandaloneHelpSheet()
                }
            }
            .keyboardShortcut("?", modifiers: .command)
        }
    }
}
