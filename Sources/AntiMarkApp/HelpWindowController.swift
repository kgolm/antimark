import AppKit
import CoreMarkdown
import SwiftUI

/// Non-modal offline Help window backed by `HelpContentCatalog` and AntiMark's own `MarkdownPreviewView`.
@MainActor
final class HelpWindowController: NSObject {
    static let shared = HelpWindowController()
    static let windowTitle = "AntiMark Help"

    private var window: NSWindow?

    func showHelpWindow() {
        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let contentView = HelpWindowView()
        let hostingController = NSHostingController(rootView: contentView)

        let helpWindow = NSWindow(contentViewController: hostingController)
        helpWindow.title = Self.windowTitle
        helpWindow.identifier = NSUserInterfaceItemIdentifier("antiMarkHelpWindow")
        helpWindow.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        helpWindow.setContentSize(NSSize(width: 880, height: 620))
        helpWindow.minSize = NSSize(width: 640, height: 420)
        helpWindow.isReleasedWhenClosed = false
        helpWindow.center()

        self.window = helpWindow
        helpWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct HelpWindowView: View {
    @State private var selectedTopicID: String = HelpContentCatalog.topics.first?.id ?? "overview-apple-notes"

    private var selectedTopic: HelpTopic {
        HelpContentCatalog.topics.first { $0.id == selectedTopicID } ?? HelpContentCatalog.overviewAndAppleNotes
    }

    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 4) {
                Text("TOPICS")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.top, 12)
                    .padding(.bottom, 4)

                ForEach(HelpContentCatalog.topics) { topic in
                    Button {
                        selectedTopicID = topic.id
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: topic.systemImage)
                                .frame(width: 16)
                            Text(topic.title)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(selectedTopicID == topic.id ? Color.accentColor.opacity(0.18) : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("helpTopic_\(topic.id)")
                }

                Spacer()
            }
            .padding(.horizontal, 8)
            .frame(minWidth: 210, idealWidth: 225, maxWidth: 260, maxHeight: .infinity)
            .background(.regularMaterial)
            .accessibilityIdentifier("helpTopicsSidebar")

            MarkdownPreviewView(
                markdown: selectedTopic.markdown,
                documentURL: nil,
                scrollPosition: .top,
                onToggleCheckbox: { _ in }
            )
            .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("helpMarkdownPreview")
        }
        .frame(minWidth: 640, minHeight: 420)
    }
}
