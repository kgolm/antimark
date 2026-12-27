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

                TextField(L10n.string("search.placeholder"), text: $controller.searchPattern)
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
                    .help(L10n.string("search.regex.help"))
                    .accessibilityIdentifier("searchRegexToggle")

                Toggle("Aa", isOn: $controller.isCaseSensitiveSearch)
                    .toggleStyle(.button)
                    .controlSize(.small)
                    .font(.system(size: 11.5, weight: .semibold))
                    .help(L10n.string("search.case.help"))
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
                    .help(L10n.string("search.prev.help"))

                    Button {
                        controller.findNextMatch()
                    } label: {
                        Image(systemName: "chevron.down")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(controller.searchMatches.isEmpty)
                    .help(L10n.string("search.next.help"))
                }

                Button {
                    controller.isReplaceRowVisible.toggle()
                } label: {
                    Image(systemName: controller.isReplaceRowVisible ? "arrow.up.arrow.down.circle.fill" : "arrow.up.arrow.down.circle")
                }
                .buttonStyle(.borderless)
                .help(L10n.string("search.toggleReplace.help"))
                .accessibilityIdentifier("toggleReplaceRowButton")

                Button {
                    controller.dismissSearchBar()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .keyboardShortcut(.cancelAction)
                .help(L10n.string("search.close.help"))
                .accessibilityIdentifier("closeSearchBarButton")
            }

            if controller.isReplaceRowVisible {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .foregroundStyle(.secondary)
                        .font(.system(size: 12, weight: .medium))

                    TextField(
                        controller.isRegexSearch
                            ? L10n.string("search.replaceRegex.placeholder")
                            : L10n.string("search.replace.placeholder"),
                        text: $controller.replaceTemplate
                    )
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5, design: .monospaced))
                    .focused($focusedField, equals: .replace)
                    .onSubmit {
                        controller.performReplaceSingle(documentText: $documentText)
                    }
                    .accessibilityIdentifier("replaceTemplateField")

                    Button(L10n.string("search.replace.button")) {
                        controller.performReplaceSingle(documentText: $documentText)
                    }
                    .controlSize(.small)
                    .disabled(controller.searchMatches.isEmpty || controller.searchRegexError != nil)
                    .accessibilityIdentifier("replaceSingleButton")

                    Button(L10n.string("search.replaceAll.button")) {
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
            DispatchQueue.main.async {
                focusedField = .search
            }
        }
        .onChange(of: controller.searchFocusToken) { _, _ in
            focusedField = .search
            DispatchQueue.main.async {
                focusedField = .search
            }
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
