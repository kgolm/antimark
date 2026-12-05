import AppKit
import DocumentIO
import SwiftUI

/// Pure, testable view model backing the Agent Context Bundle preview sheet/window.
struct AgentContextBundlePreviewModel: Sendable, Equatable {
    let result: AgentContextBundleResult

    var includedFileCount: Int { result.stats.includedFileCount }
    var skippedCount: Int { result.stats.skippedCount }
    var totalCharacters: Int { result.stats.totalCharacters }
    var totalBytesUTF8: Int { result.stats.totalBytesUTF8 }
    var estimatedTokens: Int { result.stats.estimatedTokens }
    var documents: [AgentContextDocument] { result.documents }
    var skippedItems: [String] { result.skippedItems }
    var canExport: Bool { !result.documents.isEmpty }

    var headlineSummary: String {
        var parts = [
            includedFileCount == 1
                ? L10n.string("bundle.summary.oneFile")
                : L10n.format("bundle.summary.manyFiles.format", includedFileCount)
        ]
        if skippedCount > 0 {
            parts.append(L10n.format("bundle.summary.skipped.format", skippedCount))
        }
        parts.append(L10n.format("bundle.summary.chars.format", totalCharacters.formatted()))
        parts.append(L10n.format("bundle.summary.tokens.format", estimatedTokens.formatted()))
        return parts.joined(separator: " · ")
    }
}

/// Non-blocking preview window displayed before saving or copying a multi-file Agent Context Bundle (`.xml`).
@MainActor
final class AgentContextPreviewWindowController: NSObject {
    static let shared = AgentContextPreviewWindowController()
    static var windowTitle: String { L10n.string("bundle.window.title") }

    private var window: NSWindow?

    func present(
        result: AgentContextBundleResult,
        onCopyXML: @escaping @MainActor () -> Void,
        onSaveXML: @escaping @MainActor () -> Void
    ) {
        window?.close()

        let model = AgentContextBundlePreviewModel(result: result)
        let view = AgentContextPreviewView(
            model: model,
            onCancel: { [weak self] in
                self?.window?.close()
                self?.window = nil
            },
            onCopyXML: { [weak self] in
                onCopyXML()
                self?.window?.close()
                self?.window = nil
            },
            onSaveXML: { [weak self] in
                self?.window?.close()
                self?.window = nil
                onSaveXML()
            }
        )

        let hostingController = NSHostingController(rootView: view)
        let previewWindow = NSWindow(contentViewController: hostingController)
        previewWindow.title = Self.windowTitle
        previewWindow.identifier = NSUserInterfaceItemIdentifier("agentContextPreviewWindow")
        previewWindow.styleMask = [.titled, .closable, .resizable]
        previewWindow.setContentSize(NSSize(width: 620, height: 460))
        previewWindow.minSize = NSSize(width: 480, height: 340)
        previewWindow.isReleasedWhenClosed = false
        previewWindow.center()

        self.window = previewWindow
        previewWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct AgentContextPreviewView: View {
    let model: AgentContextBundlePreviewModel
    let onCancel: () -> Void
    let onCopyXML: () -> Void
    let onSaveXML: () -> Void

    @State private var showSkippedItems = false

    var body: some View {
        VStack(spacing: 0) {
            // Header summary
            HStack(spacing: 12) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 22))
                    .foregroundStyle(.tint)

                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.string("bundle.header.title"))
                        .font(.headline)
                    Text(model.headlineSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .help(L10n.string("bundle.tokenHint.help"))
                        .accessibilityIdentifier("bundlePreviewSummary")
                }

                Spacer()
            }
            .padding(14)
            .background(.bar)

            Divider()

            // Included & skipped file breakdown
            List {
                Section(L10n.format("bundle.section.included.format", model.includedFileCount)) {
                    if model.documents.isEmpty {
                        Text(L10n.string("bundle.section.empty"))
                            .foregroundStyle(.secondary)
                            .italic()
                    } else {
                        ForEach(model.documents) { doc in
                            HStack(spacing: 8) {
                                Image(systemName: "doc.plaintext")
                                    .foregroundStyle(.secondary)
                                Text(doc.path)
                                    .font(.system(size: 12.5, design: .monospaced))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Text(L10n.format("bundle.row.metrics.format", doc.characterCount.formatted(), doc.estimatedTokens.formatted()))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                if !model.skippedItems.isEmpty {
                    Section {
                        DisclosureGroup(
                            L10n.format("bundle.section.skipped.format", model.skippedCount),
                            isExpanded: $showSkippedItems
                        ) {
                            ForEach(model.skippedItems, id: \.self) { item in
                                HStack(spacing: 8) {
                                    Image(systemName: "eye.slash")
                                        .foregroundStyle(.tertiary)
                                        .font(.caption)
                                    Text(item)
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.inset)

            Divider()

            // Footer actions
            HStack(spacing: 10) {
                Text(L10n.string("bundle.footer.note"))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)

                Spacer()

                Button(L10n.string("bundle.button.cancel")) {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)

                Button(L10n.string("bundle.button.copy")) {
                    onCopyXML()
                }
                .disabled(!model.canExport)
                .accessibilityIdentifier("bundlePreviewCopyButton")

                Button(L10n.string("bundle.button.save")) {
                    onSaveXML()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canExport)
                .accessibilityIdentifier("bundlePreviewSaveButton")
            }
            .padding(12)
            .background(.bar)
        }
        .frame(minWidth: 480, minHeight: 340)
    }
}
