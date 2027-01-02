import CoreMarkdown
import SwiftUI

/// Compact inline Find & Replace bar for iPadOS and iPhone (`⌘F` / `⌥⌘F`).
/// Uses a single-row search header on regular widths (iPadOS) and a clean two-row layout
/// on compact widths (iPhone) so the search query field never gets crushed.
struct iOSSearchReplaceBarView: View {
    @Bindable var controller: iOSEditorSessionController
    @Binding var documentText: String
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @FocusState private var focusedField: Field?

    enum Field: Hashable {
        case search
        case replace
    }

    private var isCompact: Bool {
        horizontalSizeClass == .compact
    }

    var body: some View {
        VStack(spacing: 6) {
            if isCompact {
                compactSearchHeader
            } else {
                regularSearchHeader
            }

            if controller.isReplaceRowVisible {
                replaceRow
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
        .onAppear {
            focusedField = .search
            controller.isSearchFieldFocused = true
        }
        .onDisappear {
            controller.isSearchFieldFocused = false
        }
        .onChange(of: focusedField) { _, newField in
            controller.isSearchFieldFocused = (newField != nil)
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

    private var regularSearchHeader: some View {
        HStack(spacing: 8) {
            searchIcon
            searchTextField
            regexToggle
            regexRecipesMenu
            caseToggle
            matchCounter
            previousButton
            nextButton
            replaceToggleButton
            closeButton
        }
    }

    private var compactSearchHeader: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                searchIcon
                searchTextField
                    .frame(maxWidth: .infinity)
                previousButton
                nextButton
                closeButton
            }
            HStack(spacing: 6) {
                regexToggle
                regexRecipesMenu
                caseToggle
                Spacer(minLength: 4)
                matchCounter
                replaceToggleButton
            }
        }
    }

    private var replaceRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .foregroundStyle(.secondary)
                .font(.footnote.weight(.medium))

            TextField(
                controller.isRegexSearch
                    ? iOSL10n.string("search.replaceRegex.placeholder")
                    : iOSL10n.string("search.replace.placeholder"),
                text: $controller.replaceTemplate
            )
            .textFieldStyle(.roundedBorder)
            .font(.system(.callout, design: .monospaced))
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .focused($focusedField, equals: .replace)
            .onSubmit {
                controller.performReplaceSingle(documentText: &documentText)
            }
            .accessibilityIdentifier("iosReplaceTemplateField")

            Button(iOSL10n.string("search.replace.button")) {
                controller.performReplaceSingle(documentText: &documentText)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(controller.searchMatches.isEmpty || controller.searchRegexError != nil)
            .accessibilityIdentifier("iosReplaceSingleButton")

            Button(iOSL10n.string("search.replaceAll.button")) {
                controller.performReplaceAll(documentText: &documentText)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(controller.searchPattern.isEmpty || controller.searchRegexError != nil || controller.searchMatches.isEmpty)
            .accessibilityIdentifier("iosReplaceAllButton")
        }
    }

    private var searchIcon: some View {
        Image(systemName: "magnifyingglass")
            .foregroundStyle(.secondary)
            .font(.footnote.weight(.medium))
    }

    private var searchTextField: some View {
        TextField(iOSL10n.string("search.placeholder"), text: $controller.searchPattern)
            .textFieldStyle(.roundedBorder)
            .font(.system(.callout, design: .monospaced))
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .focused($focusedField, equals: .search)
            .onSubmit {
                controller.findNextMatch()
            }
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(controller.searchRegexError != nil ? Color.red.opacity(0.75) : Color.clear, lineWidth: 1)
            )
            .accessibilityIdentifier("iosSearchQueryField")
    }

    private var regexToggle: some View {
        Toggle(".*", isOn: $controller.isRegexSearch)
            .toggleStyle(.button)
            .buttonStyle(.bordered)
            .controlSize(.small)
            .font(.system(.caption, design: .monospaced).weight(.semibold))
            .accessibilityIdentifier("iosSearchRegexToggle")
    }

    private var regexRecipesMenu: some View {
        Menu {
            ForEach(iOSRegexRecipe.all) { recipe in
                Button {
                    controller.applyRegexRecipe(recipe)
                } label: {
                    Label(
                        recipe.localizedTitle,
                        systemImage: recipe.isReplaceRecipe ? "arrow.triangle.2.circlepath" : "magnifyingglass"
                    )
                }
                .accessibilityIdentifier("iosRegexRecipe_\(recipe.id)")
            }
        } label: {
            Image(systemName: "wand.and.stars")
                .font(.caption.weight(.semibold))
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .accessibilityLabel(iOSL10n.string("search.regexRecipes"))
        .accessibilityIdentifier("iosSearchRegexRecipesButton")
    }

    private var caseToggle: some View {
        Toggle("Aa", isOn: $controller.isCaseSensitiveSearch)
            .toggleStyle(.button)
            .buttonStyle(.bordered)
            .controlSize(.small)
            .font(.caption.weight(.semibold))
            .accessibilityIdentifier("iosSearchCaseToggle")
    }

    @ViewBuilder
    private var matchCounter: some View {
        if !controller.searchStatusLabel.isEmpty {
            Text(controller.searchStatusLabel)
                .font(.caption.monospacedDigit())
                .foregroundStyle(controller.searchRegexError != nil ? .red : .secondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityIdentifier("iosSearchMatchCounter")
        }
    }

    private var previousButton: some View {
        Button {
            controller.findPreviousMatch()
        } label: {
            Image(systemName: "chevron.up")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(controller.searchMatches.isEmpty)
        .accessibilityLabel(iOSL10n.string("search.previous"))
    }

    private var nextButton: some View {
        Button {
            controller.findNextMatch()
        } label: {
            Image(systemName: "chevron.down")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(controller.searchMatches.isEmpty)
        .accessibilityLabel(iOSL10n.string("search.next"))
    }

    private var replaceToggleButton: some View {
        Button {
            controller.isReplaceRowVisible.toggle()
        } label: {
            Image(systemName: controller.isReplaceRowVisible ? "arrow.up.arrow.down.circle.fill" : "arrow.up.arrow.down.circle")
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("iosToggleReplaceRowButton")
    }

    private var closeButton: some View {
        Button {
            controller.dismissSearchBar()
        } label: {
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(iOSL10n.string("search.close"))
        .accessibilityIdentifier("iosCloseSearchBarButton")
    }
}
