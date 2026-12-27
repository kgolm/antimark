import AppKit
import CoreMarkdown
import DocumentIO
import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// Controls which panes are visible in a document window.
public enum PaneMode: String, CaseIterable, Identifiable, Sendable {
    case editorOnly
    case split
    case previewOnly

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .editorOnly: return L10n.string("pane.editor")
        case .split: return L10n.string("pane.split")
        case .previewOnly: return L10n.string("pane.preview")
        }
    }

    public var systemImage: String {
        switch self {
        case .editorOnly: return "rectangle.lefthalf.filled"
        case .split: return "rectangle.split.2x1"
        case .previewOnly: return "rectangle.righthalf.filled"
        }
    }
}

/// Represents the source editor's exact top visible line position for anchor-based preview scroll sync.
struct ScrollSyncPosition: Equatable, Sendable {
    var exactLine: Double
    var totalLines: Int
    var isAtBottom: Bool

    static let top = ScrollSyncPosition(exactLine: 1.0, totalLines: 1, isAtBottom: false)
}

/// Per-window controller coordinating the source editor (`NSTextView`), offline preview (`WKWebView`),
/// scroll synchronization, formatting actions, and Apple Notes clipboard operations.
@MainActor
@Observable
final class EditorSessionController {
    var paneMode: PaneMode = .split
    var editorScrollPosition: ScrollSyncPosition = .top
    var statusSummary: String = ""
    var attachmentCount: Int = 0
    var frontmatterDiagnostics: [YAMLFrontmatterDiagnostic] = []
    var activeOperationLabel: String?
    var transientStatusMessage: String?
    var alertMessage: String?

    private var transientStatusClearTask: Task<Void, Never>?
    private var attachmentInspectionTask: Task<Void, Never>?
    private var lastInspectedFileURL: URL?
    /// Tracks how many times filesystem bundle inspection ran (for regression testing).
    private(set) var bundleInspectionCount: Int = 0

    // Inline Search & Replace state (`⌘F` / `⌥⌘F`)
    var isSearchBarVisible: Bool = false
    var isReplaceRowVisible: Bool = false
    var searchPattern: String = ""
    var replaceTemplate: String = ""
    var isRegexSearch: Bool = false
    var isCaseSensitiveSearch: Bool = false
    var searchMatches: [NSRange] = []
    var activeSearchMatchIndex: Int?
    var searchRegexError: String?
    var searchFocusToken: Int = 0
    var lastCustomXMLTagName: String = "context"

    // View-only section & XML folding state (never mutates text, dirty flag, or Undo stack)
    var foldRegions: [FoldRegion] = []
    var collapsedFoldLines: Set<Int> = []
    var onRefreshFoldingLayout: (() -> Void)?
    private var lastFoldSyncedText: String = ""
    private var hasInitializedFoldText: Bool = false

    weak var textView: NSTextView?

    private let engine = MarkdownEngine()
    private let store = DocumentStore()
    private let pasteboardBridge = PasteboardBridge()
    private let bundleBuilder = AgentContextBundleBuilder()

    var searchStatusLabel: String {
        if searchRegexError != nil {
            return L10n.string("search.invalidRegex")
        }
        guard !searchPattern.isEmpty else {
            return ""
        }
        guard !searchMatches.isEmpty else {
            return L10n.string("search.zeroMatches")
        }
        if let idx = activeSearchMatchIndex, idx >= 0, idx < searchMatches.count {
            return L10n.format("search.matchIndex.format", idx + 1, searchMatches.count)
        }
        return L10n.format("search.matchCount.format", searchMatches.count)
    }

    /// Updates pure in-memory text metrics, frontmatter diagnostics, fold regions, and search matches
    /// without performing synchronous filesystem I/O on the main thread during typing.
    func updateTextMetadata(text: String) {
        let lines = text.isEmpty ? 0 : text.components(separatedBy: "\n").count
        let words = text.split { $0.isWhitespace || $0.isNewline }.count
        let chars = text.count
        statusSummary = L10n.format("status.summary.format", words, chars, lines)
        frontmatterDiagnostics = engine.analyzeFrontmatter(in: text).diagnostics
        syncFoldRegions(for: text)

        if isSearchBarVisible {
            refreshSearchMatches(selectFirstIfNeeded: false, explicitSource: text)
        }
    }

    /// Asynchronously inspects sibling `Attachments/` off the main thread so keystrokes never stall on disk I/O.
    func refreshAttachmentCount(for fileURL: URL?) {
        attachmentInspectionTask?.cancel()
        lastInspectedFileURL = fileURL
        guard let fileURL else {
            attachmentCount = 0
            return
        }
        bundleInspectionCount += 1
        let store = self.store
        attachmentInspectionTask = Task { [weak self] in
            let count = await Task.detached(priority: .utility) {
                store.inspectBundle(markdownFileURL: fileURL).attachmentFiles.count
            }.value
            guard !Task.isCancelled else { return }
            self?.attachmentCount = count
        }
    }

    func updateMetadata(text: String, fileURL: URL?) {
        updateTextMetadata(text: text)
        if fileURL != lastInspectedFileURL {
            refreshAttachmentCount(for: fileURL)
        }
    }

    /// Keeps window first responder consistent when hiding/showing the mounted editor pane.
    func handlePaneModeTransition(from oldMode: PaneMode, to newMode: PaneMode) {
        guard let textView, let window = textView.window else { return }
        if newMode == .previewOnly {
            if window.firstResponder === textView {
                window.makeFirstResponder(nil)
            }
        } else if oldMode == .previewOnly {
            textView.enclosingScrollView?.isHidden = false
            if !isSearchBarVisible {
                window.makeFirstResponder(textView)
            }
        }
    }

    func togglePreviewPane() {
        switch paneMode {
        case .split:
            paneMode = .editorOnly
        case .editorOnly, .previewOnly:
            paneMode = .split
        }
    }

    /// Applies a Markdown formatting command cleanly with native NSTextView undo support.
    func applyFormatting(_ command: MarkdownFormattingCommand, documentText: Binding<String>) {
        if let textView {
            let currentText = textView.string
            let currentSelection = textView.selectedRange()
            let result = engine.apply(command: command, to: currentText, selection: currentSelection)
            if result.text != currentText {
                replaceTextWithUndo(in: textView, newText: result.text, newSelection: result.selection)
                documentText.wrappedValue = result.text
            } else if result.selection != currentSelection {
                textView.setSelectedRange(result.selection)
                textView.scrollRangeToVisible(result.selection)
            }
        } else {
            let currentText = documentText.wrappedValue
            let selection = NSRange(location: (currentText as NSString).length, length: 0)
            let result = engine.apply(command: command, to: currentText, selection: selection)
            if result.text != currentText {
                documentText.wrappedValue = result.text
            }
        }
    }

    var isSuppressingScrollSync: Bool = false

    /// Toggles a checklist item triggered by clicking a checkbox in the preview pane
    /// without scrolling either the editor or the preview pane.
    func toggleCheckbox(at index: Int, documentText: Binding<String>) {
        let currentText = textView?.string ?? documentText.wrappedValue
        let updated = engine.toggleCheckbox(in: currentText, atCheckboxIndex: index)
        guard updated != currentText else { return }

        if let textView {
            let previousSelection = textView.selectedRange()
            let savedScrollOrigin = textView.enclosingScrollView?.contentView.bounds.origin
            let maxLen = (updated as NSString).length
            let safeLoc = min(previousSelection.location, maxLen)
            let safeLen = min(previousSelection.length, maxLen - safeLoc)

            isSuppressingScrollSync = true
            replaceTextWithUndo(
                in: textView,
                newText: updated,
                newSelection: NSRange(location: safeLoc, length: safeLen),
                scrollToSelection: false
            )
            if let savedScrollOrigin, let clipView = textView.enclosingScrollView?.contentView {
                clipView.scroll(to: savedScrollOrigin)
                textView.enclosingScrollView?.reflectScrolledClipView(clipView)
            }
            isSuppressingScrollSync = false
        }
        documentText.wrappedValue = updated
    }

    // MARK: - Clipboard Actions (Apple Notes Interop)

    /// Returns the currently selected Markdown slice in the editor, or the full document if nothing is selected.
    func activeMarkdownSelection(documentText: String) -> String {
        if let textView {
            let range = textView.selectedRange()
            if range.length > 0 {
                return (textView.string as NSString).substring(with: range)
            }
            return textView.string
        }
        return documentText
    }

    func copyAsMarkdown(documentText: String) {
        let slice = activeMarkdownSelection(documentText: documentText)
        pasteboardBridge.copyAsMarkdown(slice)
    }

    func copyFormattedForAppleNotes(documentText: String) {
        let slice = activeMarkdownSelection(documentText: documentText)
        pasteboardBridge.copyFormattedForAppleNotes(slice)
    }

    func copyAsAgentXMLContext(documentText: String, fileURL: URL?) {
        let result = bundleBuilder.buildSingleDocumentBundle(content: documentText, sourceURL: fileURL)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(result.xml, forType: .string)
        let metrics = L10n.compactBundleMetrics(chars: result.stats.totalCharacters, tokens: result.stats.estimatedTokens)
        showTransientStatus(L10n.format("status.copiedXML.format", metrics))
    }

    func exportAgentContextBundle(fileURL: URL?) {
        ImportExportCoordinator.shared.runAgentContextBundleExportFlow(
            initialDirectoryURL: fileURL?.deletingLastPathComponent(),
            onProgress: { [weak self] label in
                self?.activeOperationLabel = label
            },
            onStatusFeedback: { [weak self] message in
                self?.showTransientStatus(message)
            },
            onError: { [weak self] message in
                self?.alertMessage = message
            }
        )
    }

    func insertYAMLFrontmatter(documentText: Binding<String>, fileURL: URL?) {
        let suggested = fileURL?.deletingPathExtension().lastPathComponent
        let before = textView?.string ?? documentText.wrappedValue
        applyFormatting(.insertYAMLFrontmatter(suggestedName: suggested), documentText: documentText)
        let after = textView?.string ?? documentText.wrappedValue
        if after == before {
            showTransientStatus(L10n.string("status.frontmatter.exists"))
        }
    }

    func insertAgenticTemplate(_ kind: AgenticTemplateKind, documentText: Binding<String>, fileURL: URL?) {
        let suggested = fileURL?.deletingPathExtension().lastPathComponent
        applyFormatting(.insertAgenticTemplate(kind, suggestedName: suggested), documentText: documentText)
    }

    func showTransientStatus(_ message: String, durationSeconds: UInt64 = 5) {
        transientStatusMessage = message
        transientStatusClearTask?.cancel()
        transientStatusClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: durationSeconds * 1_000_000_000)
            guard !Task.isCancelled else { return }
            if self?.transientStatusMessage == message {
                self?.transientStatusMessage = nil
            }
        }
    }

    // MARK: - Search & Replace (`⌘F` / `⌥⌘F`)

    func presentSearchBar(withReplace: Bool) {
        if paneMode == .previewOnly {
            paneMode = .split
            textView?.enclosingScrollView?.isHidden = false
        }
        if let textView {
            let sel = textView.selectedRange()
            if sel.length > 0 && sel.length <= 120 {
                let candidate = (textView.string as NSString).substring(with: sel)
                if !candidate.contains("\n") && !isRegexSearch {
                    searchPattern = candidate
                }
            }
        }
        isSearchBarVisible = true
        if withReplace {
            isReplaceRowVisible = true
        }
        searchFocusToken &+= 1
        refreshSearchMatches(selectFirstIfNeeded: true)
    }

    func dismissSearchBar() {
        isSearchBarVisible = false
        isReplaceRowVisible = false
        searchMatches = []
        activeSearchMatchIndex = nil
        searchRegexError = nil
        if let textView {
            textView.window?.makeFirstResponder(textView)
            NotificationCenter.default.post(name: NSText.didChangeNotification, object: textView)
        }
    }

    func refreshSearchMatches(selectFirstIfNeeded: Bool, explicitSource: String? = nil) {
        let source = explicitSource ?? textView?.string ?? ""
        let query = MarkdownSearchQuery(
            pattern: searchPattern,
            isRegex: isRegexSearch,
            isCaseSensitive: isCaseSensitiveSearch
        )
        let eval = engine.search(in: source, query: query)
        searchMatches = eval.matches
        searchRegexError = eval.regexError

        guard !eval.matches.isEmpty else {
            activeSearchMatchIndex = nil
            refreshEditorHighlightsOnly()
            return
        }

        if let textView {
            let sel = textView.selectedRange()
            if let exact = eval.matches.firstIndex(of: sel) {
                activeSearchMatchIndex = exact
            } else if selectFirstIfNeeded {
                let nextIdx = eval.matches.firstIndex(where: { $0.location >= sel.location }) ?? 0
                activeSearchMatchIndex = nextIdx
                let range = eval.matches[nextIdx]
                revealRangeIfCollapsed(range, in: source)
                textView.setSelectedRange(range)
                textView.scrollRangeToVisible(range)
            } else if let prevIdx = activeSearchMatchIndex, prevIdx < eval.matches.count {
                activeSearchMatchIndex = prevIdx
            } else {
                activeSearchMatchIndex = 0
            }
        } else {
            activeSearchMatchIndex = 0
        }
        refreshEditorHighlightsOnly()
    }

    func findNextMatch() {
        guard !searchMatches.isEmpty else { return }
        let currentSel = textView?.selectedRange() ?? NSRange(location: 0, length: 0)
        guard let nextIdx = MarkdownSearchEngine.nextMatchIndex(matches: searchMatches, after: currentSel) else {
            return
        }
        activeSearchMatchIndex = nextIdx
        let range = searchMatches[nextIdx]
        if let source = textView?.string {
            revealRangeIfCollapsed(range, in: source)
        }
        textView?.setSelectedRange(range)
        textView?.scrollRangeToVisible(range)
        refreshEditorHighlightsOnly()
    }

    func findPreviousMatch() {
        guard !searchMatches.isEmpty else { return }
        let currentSel = textView?.selectedRange() ?? NSRange(location: 0, length: 0)
        guard let prevIdx = MarkdownSearchEngine.previousMatchIndex(matches: searchMatches, before: currentSel) else {
            return
        }
        activeSearchMatchIndex = prevIdx
        let range = searchMatches[prevIdx]
        if let source = textView?.string {
            revealRangeIfCollapsed(range, in: source)
        }
        textView?.setSelectedRange(range)
        textView?.scrollRangeToVisible(range)
        refreshEditorHighlightsOnly()
    }

    func performReplaceSingle(documentText: Binding<String>) {
        let currentText = textView?.string ?? documentText.wrappedValue
        let currentSel = textView?.selectedRange() ?? NSRange(location: 0, length: 0)
        let query = MarkdownSearchQuery(
            pattern: searchPattern,
            isRegex: isRegexSearch,
            isCaseSensitive: isCaseSensitiveSearch
        )
        let result = engine.replaceSingle(
            in: currentText,
            selection: currentSel,
            query: query,
            replacement: replaceTemplate
        )
        searchRegexError = result.regexError
        guard result.replacementCount > 0 else { return }

        if let textView {
            replaceTextWithUndo(in: textView, newText: result.text, newSelection: result.selection)
        }
        documentText.wrappedValue = result.text
        syncFoldRegions(for: result.text)
        revealRangeIfCollapsed(result.selection, in: result.text)
        refreshSearchMatches(selectFirstIfNeeded: false, explicitSource: result.text)
    }

    func performReplaceAll(documentText: Binding<String>) {
        let currentText = textView?.string ?? documentText.wrappedValue
        let currentSel = textView?.selectedRange() ?? NSRange(location: 0, length: 0)
        let query = MarkdownSearchQuery(
            pattern: searchPattern,
            isRegex: isRegexSearch,
            isCaseSensitive: isCaseSensitiveSearch
        )
        let result = engine.replaceAll(
            in: currentText,
            selection: currentSel,
            query: query,
            replacement: replaceTemplate
        )
        searchRegexError = result.regexError
        guard result.replacementCount > 0 else { return }

        if let textView {
            replaceTextWithUndo(in: textView, newText: result.text, newSelection: result.selection)
        }
        documentText.wrappedValue = result.text
        syncFoldRegions(for: result.text)
        revealRangeIfCollapsed(result.selection, in: result.text)
        refreshSearchMatches(selectFirstIfNeeded: false, explicitSource: result.text)
    }

    // MARK: - Section & XML Prompt Tag Folding (Pure View/Session State)

    func syncFoldRegions(for text: String) {
        let updatedRegions = engine.foldRegions(in: text)
        foldRegions = updatedRegions

        if hasInitializedFoldText && text != lastFoldSyncedText {
            let remapped = MarkdownFoldAnalyzer.remappingCollapsedLines(
                previousCollapsed: collapsedFoldLines,
                oldText: lastFoldSyncedText,
                newText: text
            )
            if remapped != collapsedFoldLines {
                collapsedFoldLines = remapped
            }
        } else {
            let validStarts = Set(updatedRegions.map(\.startLine))
            let pruned = collapsedFoldLines.intersection(validStarts)
            if pruned != collapsedFoldLines {
                collapsedFoldLines = pruned
            }
        }
        lastFoldSyncedText = text
        hasInitializedFoldText = true
        onRefreshFoldingLayout?()
    }

    func toggleFold(atStartLine startLine: Int) {
        guard let region = MarkdownFoldAnalyzer.region(startingAt: startLine, in: foldRegions) else {
            return
        }
        if collapsedFoldLines.contains(startLine) {
            collapsedFoldLines.remove(startLine)
        } else {
            collapsedFoldLines.insert(startLine)
            moveCaretOutOfHiddenBodyIfNeeded(for: region)
        }
        onRefreshFoldingLayout?()
    }

    func toggleFoldAtCursor() {
        guard let region = targetFoldRegionAtCursor() else { return }
        toggleFold(atStartLine: region.startLine)
    }

    func foldSectionAtCursor() {
        let line = currentCursorLine()
        let matching = foldRegions
            .filter { $0.startLine <= line && line <= $0.endLine }
            .sorted { lhs, rhs in
                if lhs.startLine != rhs.startLine { return lhs.startLine > rhs.startLine }
                return lhs.endLine < rhs.endLine
            }
        guard let target = matching.first(where: { !collapsedFoldLines.contains($0.startLine) }) else {
            return
        }
        collapsedFoldLines.insert(target.startLine)
        moveCaretOutOfHiddenBodyIfNeeded(for: target)
        onRefreshFoldingLayout?()
    }

    func unfoldSectionAtCursor() {
        guard let region = targetFoldRegionAtCursor(),
              collapsedFoldLines.contains(region.startLine) else {
            return
        }
        collapsedFoldLines.remove(region.startLine)
        onRefreshFoldingLayout?()
    }

    func foldAllSections() {
        let allStarts = Set(foldRegions.map(\.startLine))
        guard collapsedFoldLines != allStarts else { return }
        collapsedFoldLines = allStarts
        if let textView {
            let source = textView.string
            let line = MarkdownLineMapper.lineNumber(atUTF16Offset: textView.selectedRange().location, in: source)
            let hidden = MarkdownFoldAnalyzer.hiddenLineRanges(in: foldRegions, collapsedStartLines: collapsedFoldLines)
            if MarkdownFoldAnalyzer.isLineHidden(line, in: hidden),
               let outer = foldRegions.first(where: { $0.hiddenLineRange.contains(line) }) {
                moveCaretOutOfHiddenBodyIfNeeded(for: outer)
            }
        }
        onRefreshFoldingLayout?()
    }

    func unfoldAllSections() {
        guard !collapsedFoldLines.isEmpty else { return }
        collapsedFoldLines.removeAll()
        onRefreshFoldingLayout?()
    }

    func revealLineIfCollapsed(_ lineNumber: Int) {
        guard !collapsedFoldLines.isEmpty else { return }
        let updated = MarkdownFoldAnalyzer.expandingRegions(
            containingLine: lineNumber,
            in: foldRegions,
            collapsedStartLines: collapsedFoldLines
        )
        if updated != collapsedFoldLines {
            collapsedFoldLines = updated
            onRefreshFoldingLayout?()
        }
    }

    func revealRangeIfCollapsed(_ utf16Range: NSRange, in source: String) {
        guard !collapsedFoldLines.isEmpty, !source.isEmpty else { return }
        let startLine = MarkdownLineMapper.lineNumber(atUTF16Offset: utf16Range.location, in: source)
        let endOffset = utf16Range.length > 0 ? max(utf16Range.location, utf16Range.location + utf16Range.length - 1) : utf16Range.location
        let endLine = MarkdownLineMapper.lineNumber(atUTF16Offset: endOffset, in: source)
        var updated = collapsedFoldLines
        for line in startLine...max(startLine, endLine) {
            updated = MarkdownFoldAnalyzer.expandingRegions(
                containingLine: line,
                in: foldRegions,
                collapsedStartLines: updated
            )
        }
        if updated != collapsedFoldLines {
            collapsedFoldLines = updated
            onRefreshFoldingLayout?()
        }
    }

    private func currentCursorLine() -> Int {
        guard let textView else { return 1 }
        return MarkdownLineMapper.lineNumber(atUTF16Offset: textView.selectedRange().location, in: textView.string)
    }

    private func targetFoldRegionAtCursor() -> FoldRegion? {
        MarkdownFoldAnalyzer.innermostRegion(containingLine: currentCursorLine(), in: foldRegions)
    }

    private func moveCaretOutOfHiddenBodyIfNeeded(for region: FoldRegion) {
        guard let textView else { return }
        let source = textView.string
        let sel = textView.selectedRange()
        let line = MarkdownLineMapper.lineNumber(atUTF16Offset: sel.location, in: source)
        guard region.hiddenLineRange.contains(line) else { return }
        let lineRanges = MarkdownFoldAnalyzer.utf16LineRanges(in: source)
        let headerIdx = region.startLine - 1
        guard headerIdx >= 0, headerIdx < lineRanges.count else { return }
        let headerRange = lineRanges[headerIdx]
        let ns = source as NSString
        let headerText = ns.substring(with: headerRange)
        let eolOffset = headerText.hasSuffix("\n")
            ? headerRange.location + max(0, headerRange.length - 1)
            : headerRange.location + headerRange.length
        textView.setSelectedRange(NSRange(location: eolOffset, length: 0))
    }

    // MARK: - XML Tag Wrapping & Diagnostics Navigation

    func promptAndWrapCustomXMLTag(documentText: Binding<String>) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L10n.string("xmlPrompt.title")
        alert.informativeText = L10n.string("xmlPrompt.message")
        alert.addButton(withTitle: L10n.string("xmlPrompt.wrapButton"))
        alert.addButton(withTitle: L10n.string("common.cancel"))

        let inputField = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        inputField.stringValue = lastCustomXMLTagName
        inputField.placeholderString = "context"
        alert.accessoryView = inputField
        alert.window.initialFirstResponder = inputField

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard let validTag = XMLPromptBlockSupport.sanitizeTagName(inputField.stringValue) else {
            alertMessage = L10n.format("xmlPrompt.invalidTag.format", inputField.stringValue)
            return
        }
        lastCustomXMLTagName = validTag
        applyFormatting(.wrapXMLTag(name: validTag), documentText: documentText)
    }

    func jumpToLine(_ lineNumber: Int) {
        if paneMode == .previewOnly {
            paneMode = .split
            textView?.enclosingScrollView?.isHidden = false
        }
        revealLineIfCollapsed(lineNumber)
        guard let textView else { return }
        let nsText = textView.string as NSString
        var currentLine = 1
        var location = 0
        while location < nsText.length && currentLine < lineNumber {
            let r = nsText.lineRange(for: NSRange(location: location, length: 0))
            location = r.location + r.length
            currentLine += 1
        }
        let clampedLoc = min(location, nsText.length)
        let targetRange = nsText.lineRange(for: NSRange(location: clampedLoc, length: 0))
        let cleanLen = nsText.substring(with: targetRange).hasSuffix("\n")
            ? max(0, targetRange.length - 1)
            : targetRange.length
        let sel = NSRange(location: targetRange.location, length: cleanLen)
        textView.window?.makeFirstResponder(textView)
        textView.setSelectedRange(sel)
        textView.scrollRangeToVisible(sel)
    }

    var onRefreshSearchHighlights: (() -> Void)?

    private func refreshEditorHighlightsOnly() {
        onRefreshSearchHighlights?()
    }

    func saveAs(documentText: String, fileURL: URL?) {
        let panel = NSSavePanel()
        panel.title = L10n.string("saveAs.title")
        panel.allowedContentTypes = [.markdownDocument, .plainText]
        panel.canCreateDirectories = true

        let defaultName: String
        if let fileURL {
            defaultName = fileURL.lastPathComponent
            panel.directoryURL = fileURL.deletingLastPathComponent()
        } else {
            defaultName = "Untitled.md"
        }
        panel.nameFieldStringValue = defaultName

        var copyAttachmentsCheckbox: NSButton?
        if let fileURL {
            let bundle = store.inspectBundle(markdownFileURL: fileURL)
            if bundle.hasAttachmentsDirectory && !bundle.attachmentFiles.isEmpty {
                let count = bundle.attachmentFiles.count
                let label = count == 1
                    ? L10n.string("saveAs.copyAttachments.one")
                    : L10n.format("saveAs.copyAttachments.many.format", count)
                let checkbox = NSButton(checkboxWithTitle: label, target: nil, action: nil)
                checkbox.state = .on
                checkbox.translatesAutoresizingMaskIntoConstraints = false

                let container = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 34))
                container.addSubview(checkbox)
                NSLayoutConstraint.activate([
                    checkbox.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
                    checkbox.centerYAnchor.constraint(equalTo: container.centerYAnchor)
                ])
                panel.accessoryView = container
                copyAttachmentsCheckbox = checkbox
            }
        }

        guard panel.runModal() == .OK, let destination = panel.url else { return }
        let shouldCopyAttachments = (copyAttachmentsCheckbox?.state == .on)

        do {
            let result = try store.saveAs(
                text: documentText,
                from: fileURL,
                to: destination,
                copyAttachments: shouldCopyAttachments
            )
            // Open the newly saved document so the user continues editing at the new location
            if result.destinationURL.standardizedFileURL != fileURL?.standardizedFileURL {
                NSDocumentController.shared.openDocument(
                    withContentsOf: result.destinationURL,
                    display: true
                ) { _, _, _ in }
            }
        } catch {
            alertMessage = L10n.format("saveAs.error.format", error.localizedDescription)
        }
    }

    func exportDocument(format: DocumentFormat, documentText: String, fileURL: URL?) {
        ImportExportCoordinator.shared.runExportFlow(
            format: format,
            markdown: documentText,
            sourceDocumentURL: fileURL,
            onProgress: { [weak self] label in
                self?.activeOperationLabel = label
            },
            onError: { [weak self] message in
                self?.alertMessage = message
            }
        )
    }

    func shareDocument(format: OutgoingShareFormat, documentText: String, fileURL: URL?) {
        let currentText = textView?.string ?? documentText
        let selectedSlice: String?
        if let textView, textView.selectedRange().length > 0 {
            selectedSlice = (textView.string as NSString).substring(with: textView.selectedRange())
        } else {
            selectedSlice = nil
        }

        OutgoingShareService.shared.runShareFlow(
            format: format,
            markdown: currentText,
            selectionMarkdown: selectedSlice,
            sourceDocumentURL: fileURL,
            onProgress: { [weak self] label in
                self?.activeOperationLabel = label
            },
            onError: { [weak self] message in
                self?.alertMessage = message
            }
        )
    }

    func openExportedArtifactInDefaultApp(format: ExportedArtifactFormat, documentText: String, fileURL: URL?) {
        let currentText = textView?.string ?? documentText
        OutgoingShareService.shared.runOpenInDefaultAppFlow(
            format: format,
            markdown: currentText,
            sourceDocumentURL: fileURL,
            onProgress: { [weak self] label in
                self?.activeOperationLabel = label
            },
            onStatusFeedback: { [weak self] message in
                self?.showTransientStatus(message)
            },
            onError: { [weak self] message in
                self?.alertMessage = message
            }
        )
    }

    func saveExportedArtifactToICloudDrive(format: ExportedArtifactFormat, documentText: String, fileURL: URL?) {
        let currentText = textView?.string ?? documentText
        OutgoingShareService.shared.runSaveToICloudDriveFlow(
            format: format,
            markdown: currentText,
            sourceDocumentURL: fileURL,
            onProgress: { [weak self] label in
                self?.activeOperationLabel = label
            },
            onStatusFeedback: { [weak self] message in
                self?.showTransientStatus(message)
            },
            onError: { [weak self] message in
                self?.alertMessage = message
            }
        )
    }

    func importDocument() {
        ImportExportCoordinator.shared.runImportFlow(
            onProgress: { [weak self] label in
                self?.activeOperationLabel = label
            },
            onError: { [weak self] message in
                self?.alertMessage = message
            }
        )
    }

    func revealAttachmentsFolder(fileURL: URL?) {
        guard let fileURL else {
            alertMessage = L10n.string("attachments.saveFirst")
            return
        }
        let info = store.inspectBundle(markdownFileURL: fileURL)
        if info.hasAttachmentsDirectory {
            NSWorkspace.shared.activateFileViewerSelecting([info.attachmentsDirectoryURL])
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([info.baseDirectoryURL])
        }
    }

    func pasteAsMarkdown(documentText: Binding<String>, fileURL: URL?) {
        do {
            let result = try pasteboardBridge.readAsMarkdown(documentURL: fileURL)
            switch result {
            case .markdown(let snippet):
                insertTextAtSelection(snippet, documentText: documentText)
                refreshAttachmentCount(for: fileURL)
            case .requiresSavedDocumentForImage:
                alertMessage = L10n.string("paste.saveFirstForImage")
            case .empty:
                break
            }
        } catch {
            alertMessage = L10n.format("paste.error.format", error.localizedDescription)
        }
    }

    /// Handles pasting an image directly during standard `⌘V` inside the source editor.
    func handleImagePasteIfApplicable(documentText: Binding<String>, fileURL: URL?) -> Bool {
        guard pasteboardBridge.hasImageOnlyPayload() else { return false }
        pasteAsMarkdown(documentText: documentText, fileURL: fileURL)
        return true
    }

    func insertTextAtSelection(_ snippet: String, documentText: Binding<String>) {
        if let textView {
            textView.breakUndoCoalescing()
            let range = textView.selectedRange()
            if textView.shouldChangeText(in: range, replacementString: snippet) {
                textView.replaceCharacters(in: range, with: snippet)
                textView.didChangeText()
                let caret = NSRange(location: range.location + (snippet as NSString).length, length: 0)
                textView.setSelectedRange(caret)
                textView.scrollRangeToVisible(caret)
                documentText.wrappedValue = textView.string
            }
        } else {
            documentText.wrappedValue.append(snippet)
        }
    }

    /// Replaces text inside `NSTextView` through Cocoa's text-editing hooks so `⌘Z` Undo works natively.
    func replaceTextWithUndo(
        in textView: NSTextView,
        newText: String,
        newSelection: NSRange,
        scrollToSelection: Bool = true
    ) {
        textView.breakUndoCoalescing()
        let fullRange = NSRange(location: 0, length: (textView.string as NSString).length)
        if textView.shouldChangeText(in: fullRange, replacementString: newText) {
            textView.replaceCharacters(in: fullRange, with: newText)
            textView.didChangeText()
            textView.setSelectedRange(newSelection)
            if scrollToSelection {
                textView.scrollRangeToVisible(newSelection)
            }
        }
    }
}

/// FocusedValue key allowing macOS menu bar commands to target the active document window.
struct ActiveEditorActions {
    let setPaneMode: @MainActor (PaneMode) -> Void
    let togglePreviewPane: @MainActor () -> Void
    let toggleFoldAtCursor: @MainActor () -> Void
    let foldSectionAtCursor: @MainActor () -> Void
    let unfoldSectionAtCursor: @MainActor () -> Void
    let foldAllSections: @MainActor () -> Void
    let unfoldAllSections: @MainActor () -> Void
    let applyFormatting: @MainActor (MarkdownFormattingCommand) -> Void
    let insertYAMLFrontmatter: @MainActor () -> Void
    let insertAgenticTemplate: @MainActor (AgenticTemplateKind) -> Void
    let promptCustomXMLTag: @MainActor () -> Void
    let presentSearch: @MainActor (Bool) -> Void
    let findNext: @MainActor () -> Void
    let findPrevious: @MainActor () -> Void
    let copyAsMarkdown: @MainActor () -> Void
    let copyFormattedForAppleNotes: @MainActor () -> Void
    let copyAsAgentXMLContext: @MainActor () -> Void
    let pasteAsMarkdown: @MainActor () -> Void
    let saveAs: @MainActor () -> Void
    let exportDocument: @MainActor (DocumentFormat) -> Void
    let shareDocument: @MainActor (OutgoingShareFormat) -> Void
    let openExportedArtifactInDefaultApp: @MainActor (ExportedArtifactFormat) -> Void
    let saveExportedArtifactToICloudDrive: @MainActor (ExportedArtifactFormat) -> Void
    let exportAgentContextBundle: @MainActor () -> Void
    let importDocument: @MainActor () -> Void
    let revealAttachmentsFolder: @MainActor () -> Void
}

private struct ActiveEditorActionsKey: FocusedValueKey {
    typealias Value = ActiveEditorActions
}

extension FocusedValues {
    var activeEditorActions: ActiveEditorActions? {
        get { self[ActiveEditorActionsKey.self] }
        set { self[ActiveEditorActionsKey.self] = newValue }
    }
}
