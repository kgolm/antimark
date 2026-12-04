import CoreMarkdown
import SwiftUI

/// Compact inline Find & Replace bar displayed above the Markdown source editor (`⌘F` / `⌥⌘F`).
struct SearchReplaceBarView: View {
    @Bindable var controller: EditorSessionController
    @Binding var documentText: String
    @FocusState private var focusedField: Field?

    enum Field: Hashable {
        case search
        case replace
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 12, weight: .medium))

                TextField("Find in Markdown…", text: $controller.searchPattern)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5, design: .monospaced))
                    .focused($focusedField, equals: .search)
                    .onSubmit {
                        controller.findNextMatch()
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 5)
                            .stroke(controller.searchRegexError != nil ? Color.red.opacity(0.75) : Color.clear, lineWidth: 1)
                    )
                    .accessibilityIdentifier("searchQueryField")

                Toggle(".*", isOn: $controller.isRegexSearch)
                    .toggleStyle(.button)
                    .controlSize(.small)
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .help("Regular Expression (ICU syntax, supports $1 capture groups)")
                    .accessibilityIdentifier("searchRegexToggle")

                Toggle("Aa", isOn: $controller.isCaseSensitiveSearch)
                    .toggleStyle(.button)
                    .controlSize(.small)
                    .font(.system(size: 11.5, weight: .semibold))
                    .help("Case Sensitive")
                    .accessibilityIdentifier("searchCaseToggle")

                Text(controller.searchStatusLabel)
                    .font(.caption)
                    .foregroundStyle(controller.searchRegexError != nil ? .red : .secondary)
                    .frame(minWidth: 68, alignment: .trailing)
                    .lineLimit(1)
                    .help(controller.searchRegexError ?? "")
                    .accessibilityIdentifier("searchMatchCounter")

                HStack(spacing: 2) {
                    Button {
                        controller.findPreviousMatch()
                    } label: {
                        Image(systemName: "chevron.up")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(controller.searchMatches.isEmpty)
                    .help("Previous Match (⇧⌘G)")

                    Button {
                        controller.findNextMatch()
                    } label: {
                        Image(systemName: "chevron.down")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(controller.searchMatches.isEmpty)
                    .help("Next Match (⌘G)")
                }

                Button {
                    controller.isReplaceRowVisible.toggle()
                } label: {
                    Image(systemName: controller.isReplaceRowVisible ? "arrow.up.arrow.down.circle.fill" : "arrow.up.arrow.down.circle")
                }
                .buttonStyle(.borderless)
                .help("Toggle Replace Row (⌥⌘F)")
                .accessibilityIdentifier("toggleReplaceRowButton")

                Button {
                    controller.dismissSearchBar()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .keyboardShortcut(.cancelAction)
                .help("Close Find Bar (Esc)")
                .accessibilityIdentifier("closeSearchBarButton")
            }

            if controller.isReplaceRowVisible {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .foregroundStyle(.secondary)
                        .font(.system(size: 12, weight: .medium))

                    TextField(
                        controller.isRegexSearch ? "Replace with (e.g. $1)…" : "Replace with…",
                        text: $controller.replaceTemplate
                    )
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5, design: .monospaced))
                    .focused($focusedField, equals: .replace)
                    .onSubmit {
                        controller.performReplaceSingle(documentText: $documentText)
                    }
                    .accessibilityIdentifier("replaceTemplateField")

                    Button("Replace") {
                        controller.performReplaceSingle(documentText: $documentText)
                    }
                    .controlSize(.small)
                    .disabled(controller.searchMatches.isEmpty || controller.searchRegexError != nil)
                    .accessibilityIdentifier("replaceSingleButton")

                    Button("Replace All") {
                        controller.performReplaceAll(documentText: $documentText)
                    }
                    .controlSize(.small)
                    .disabled(controller.searchPattern.isEmpty || controller.searchRegexError != nil || controller.searchMatches.isEmpty)
                    .accessibilityIdentifier("replaceAllButton")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.bar)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("searchReplaceBar")
        .onAppear {
            focusedField = .search
        }
        .onChange(of: controller.searchFocusToken) { _, _ in
            focusedField = .search
        }
        .onChange(of: controller.searchPattern) { _, _ in
            controller.refreshSearchMatches(selectFirstIfNeeded: true)
        }
        .onChange(of: controller.isRegexSearch) { _, _ in
            controller.refreshSearchMatches(selectFirstIfNeeded: true)
        }
        .onChange(of: controller.isCaseSensitiveSearch) { _, _ in
            controller.refreshSearchMatches(selectFirstIfNeeded: true)
        }
    }
}
