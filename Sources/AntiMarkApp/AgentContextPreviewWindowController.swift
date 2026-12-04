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
        let fileWord = includedFileCount == 1 ? "file" : "files"
        var parts = ["\(includedFileCount) \(fileWord) included"]
        if skippedCount > 0 {
            parts.append("\(skippedCount) skipped")
        }
        parts.append("\(totalCharacters.formatted()) chars")
        parts.append("~\(estimatedTokens.formatted()) tokens")
        return parts.joined(separator: " · ")
    }
}

/// Non-blocking preview window displayed before saving or copying a multi-file Agent Context Bundle (`.xml`).
@MainActor
final class AgentContextPreviewWindowController: NSObject {
    static let shared = AgentContextPreviewWindowController()
    static let windowTitle = "Agent Context Bundle Preview"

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
                    Text("Agent Context Bundle (<documents>)")
                        .font(.headline)
                    Text(model.headlineSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .help("Token estimate uses ~4 characters per token heuristic.")
                        .accessibilityIdentifier("bundlePreviewSummary")
                }

                Spacer()
            }
            .padding(14)
            .background(.bar)

            Divider()

            // Included & skipped file breakdown
            List {
                Section("Included Documents (\(model.includedFileCount))") {
                    if model.documents.isEmpty {
                        Text("No readable UTF-8 text files were found in the selected items.")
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
                                Text("\(doc.characterCount.formatted()) chars · ~\(doc.estimatedTokens.formatted()) tok")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                if !model.skippedItems.isEmpty {
                    Section {
                        DisclosureGroup(
                            "Skipped Hidden / Binary Items (\(model.skippedCount))",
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
                Text("Estimate: ~4 chars/token · UTF-8 XML")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)

                Spacer()

                Button("Cancel") {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)

                Button("Copy XML") {
                    onCopyXML()
                }
                .disabled(!model.canExport)
                .accessibilityIdentifier("bundlePreviewCopyButton")

                Button("Save as XML…") {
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
