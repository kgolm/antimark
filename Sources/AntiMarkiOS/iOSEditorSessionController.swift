import CoreMarkdown
import DocumentIO
import Foundation
import Observation
import os
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Supported layout modes on iPadOS (`.editorOnly`, `.split`, `.previewOnly`) and iPhone (`.editorOnly`, `.previewOnly`).
enum iOSPaneMode: String, CaseIterable, Identifiable, Sendable {
    case editorOnly
    case split
    case previewOnly

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .editorOnly: return iOSL10n.string("pane.editor")
        case .split: return iOSL10n.string("pane.split")
        case .previewOnly: return iOSL10n.string("pane.preview")
        }
    }
}

/// Curated ICU Regular Expression recipe offered directly inside `iOSSearchReplaceBarView`.
/// Selecting a recipe ONLY populates Find/Replace fields and activates `.*` — never mutating document text.
struct iOSRegexRecipe: Identifiable, Equatable, Sendable {
    let id: String
    let titleKey: String
    let findPattern: String
    let replacePattern: String?

    var localizedTitle: String {
        iOSL10n.string(titleKey)
    }

    var isReplaceRecipe: Bool {
        replacePattern != nil
    }

    static let all: [iOSRegexRecipe] = [
        iOSRegexRecipe(
            id: "duplicateBlankLines",
            titleKey: "search.recipe.duplicateBlankLines",
            findPattern: #"(\n\n)\n+"#,
            replacePattern: "$1"
        ),
        iOSRegexRecipe(
            id: "trailingWhitespace",
            titleKey: "search.recipe.trailingWhitespace",
            findPattern: #"[ \t]+$"#,
            replacePattern: ""
        ),
        iOSRegexRecipe(
            id: "markdownLinks",
            titleKey: "search.recipe.markdownLinks",
            findPattern: #"\[([^\]]+)\]\(([^)]+)\)"#,
            replacePattern: nil
        ),
        iOSRegexRecipe(
            id: "openCheckboxes",
            titleKey: "search.recipe.openCheckboxes",
            findPattern: #"^\s*[-*]\s+\[ \]\s+"#,
            replacePattern: nil
        ),
        iOSRegexRecipe(
            id: "xmlTags",
            titleKey: "search.recipe.xmlTags",
            findPattern: #"</?[A-Za-z][A-Za-z0-9_-]*>"#,
            replacePattern: nil
        ),
        iOSRegexRecipe(
            id: "bulletToChecklist",
            titleKey: "search.recipe.bulletToChecklist",
            findPattern: #"^(\s*)[-*]\s+(?!\[[ xX]\])(.+)$"#,
            replacePattern: "$1- [ ] $2"
        ),
        iOSRegexRecipe(
            id: "demoteHeadings",
            titleKey: "search.recipe.demoteHeadings",
            findPattern: #"^(#{1,5})\s+(.+)$"#,
            replacePattern: "$1# $2"
        )
    ]
}

/// Supported file extensions offered in the iOS/iPadOS "Save As…" pre-export options sheet.
enum iOSSaveAsExtension: String, CaseIterable, Identifiable, Sendable {
    case md
    case mdc
    case prompt
    case txt

    var id: String { rawValue }

    var displayLabel: String { ".\(rawValue)" }

    var contentType: UTType {
        switch self {
        case .md: return .markdownDocument
        case .mdc: return .mdcDocument
        case .prompt: return .promptDocument
        case .txt: return .plainText
        }
    }

    static func preferred(for sourceURL: URL?) -> iOSSaveAsExtension {
        guard let ext = sourceURL?.pathExtension.lowercased(), !ext.isEmpty else {
            return .md
        }
        return iOSSaveAsExtension(rawValue: ext) ?? .md
    }
}

/// Pure helper computing suggested filename and `UTType` for iOS/iPadOS "Save As…" (`.fileExporter`).
enum iOSSaveAsHelper {
    static func displayFilename(for fileURL: URL?) -> String? {
        guard let name = fileURL?.lastPathComponent, !name.isEmpty else { return nil }
        return name
    }

    static func suggestedStem(markdown: String, sourceURL: URL?) -> String {
        if let existing = displayFilename(for: sourceURL) {
            let stem = (existing as NSString).deletingPathExtension
            if !stem.isEmpty {
                return stem
            }
        }
        return SharePayloadNormalizer.suggestedFilenameStem(
            for: markdown,
            sourceURL: sourceURL,
            fallback: "Untitled"
        )
    }

    static func exportFilename(
        stem: String,
        extension ext: iOSSaveAsExtension,
        fallbackMarkdown: String = "",
        sourceURL: URL? = nil
    ) -> String {
        let trimmed = stem.trimmingCharacters(in: .whitespacesAndNewlines)
        var cleanedStem = trimmed
        for known in iOSSaveAsExtension.allCases {
            let suffix = ".\(known.rawValue)"
            if cleanedStem.lowercased().hasSuffix(suffix) {
                cleanedStem = String(cleanedStem.dropLast(suffix.count))
                break
            }
        }
        cleanedStem = SharePayloadNormalizer.sanitizeFilenameComponent(cleanedStem)
        if cleanedStem.isEmpty {
            cleanedStem = suggestedStem(markdown: fallbackMarkdown, sourceURL: sourceURL)
        }
        return "\(cleanedStem).\(ext.rawValue)"
    }

    static func suggestedExportFilename(markdown: String, sourceURL: URL?) -> String {
        if let existing = displayFilename(for: sourceURL) {
            return existing
        }
        let stem = SharePayloadNormalizer.suggestedFilenameStem(
            for: markdown,
            sourceURL: sourceURL,
            fallback: "Untitled"
        )
        return "\(stem).md"
    }

    static func exportContentType(for sourceURL: URL?) -> UTType {
        iOSSaveAsExtension.preferred(for: sourceURL).contentType
    }
}

/// Per-document iOS/iPadOS editing state bridging SwiftUI toolbar/menu/keyboard actions with the active `UITextView`.
@MainActor
@Observable
final class iOSEditorSessionController {
    var paneMode: iOSPaneMode = .split
    var isSyntaxHighlightingEnabled: Bool = true
    var wordCount: Int = 0
    var characterCount: Int = 0
    var lineCount: Int = 1
    var frontmatterDiagnostics: [YAMLFrontmatterDiagnostic] = []
    var activeOperationLabel: String?
    var transientStatusMessage: String?
    var alertMessage: String?
    var isPresentingHelpSheet: Bool = false
    var canUndo: Bool = false
    var canRedo: Bool = false

    /// Observable non-empty text selection range so SwiftUI `ShareLink` reacts immediately
    /// when the user selects or clears text in `UITextView` (stays `nil` while moving a zero-length caret).
    var activeSelectionRange: NSRange?

    // Bidirectional Split-View Scroll-Sync state (strictly @ObservationIgnored so 60–120 Hz scroll ticks
    // never trigger full SwiftUI body re-evaluations; panes communicate directly via callbacks).
    @ObservationIgnored
    var editorScrollPosition: iOSScrollSyncPosition = .top
    @ObservationIgnored
    var previewRequestedScrollLine: Double?
    @ObservationIgnored
    var previewScrollRequestToken: Int = 0
    @ObservationIgnored
    var isSuppressingScrollSync: Bool = false
    @ObservationIgnored
    var onEditorScrollPositionChanged: ((iOSScrollSyncPosition) -> Void)?
    @ObservationIgnored
    var onPreviewScrollLineRequested: ((Double) -> Void)?

    // View-only section & XML prompt tag folding state (never mutates text, Undo stack, or disk bytes)
    var foldRegions: [FoldRegion] = []
    var collapsedFoldLines: Set<Int> = []
    @ObservationIgnored
    var onRefreshFoldingLayout: (() -> Void)?
    @ObservationIgnored
    private var lastFoldSyncedText: String = ""
    @ObservationIgnored
    private var hasInitializedFoldText: Bool = false

    // Inline Search & Replace state (`⌘F` / `⌥⌘F`)
    var isSearchBarVisible: Bool = false
    var isReplaceRowVisible: Bool = false
    var isSearchFieldFocused: Bool = false
    var searchPattern: String = ""
    var replaceTemplate: String = ""
    var isRegexSearch: Bool = false
    var isCaseSensitiveSearch: Bool = false
    var searchMatches: [NSRange] = []
    var activeSearchMatchIndex: Int?
    var searchRegexError: String?
    var searchFocusToken: Int = 0
    var lastCustomXMLTagName: String = "context"
    @ObservationIgnored
    var onRefreshSearchHighlights: (() -> Void)?

    // Custom XML tag prompt & Save As triggers
    var isPresentingCustomXMLAlert: Bool = false
    var customXMLTagDraft: String = "context"
    var isPresentingSaveAsOptions: Bool = false
    var saveAsFilenameStem: String = ""
    var saveAsSelectedExtension: iOSSaveAsExtension = .md
    var activeSaveAsFilename: String = "Untitled.md"
    var activeSaveAsContentType: UTType = .markdownDocument
    var isPresentingFileExporter: Bool = false
    @ObservationIgnored
    private var shouldPresentFileExporterOnOptionsDismiss: Bool = false

    @ObservationIgnored
    weak var textView: UITextView?

    @ObservationIgnored
    var onExternalTextSync: ((String) -> Void)?

    @ObservationIgnored
    var onRefreshEditorVisuals: (() -> Void)?

    /// Guards `UITextViewDelegate.textViewDidChange` against synchronous re-entrancy when
    /// `replaceTextStoragePreservingUndo` mutates `UITextView` via `replace(_:withText:)`.
    @ObservationIgnored
    var isApplyingProgrammaticEdit: Bool = false

    /// Stable reference-equality focused-actions bridge so `.focusedSceneValue` never triggers
    /// redundant `AntiMarkiOSApp.commands` / UIKit `UIMenuSystem` rebuilds on every body evaluation.
    @ObservationIgnored
    let activeEditorActions = iOSActiveEditorActions()

    @ObservationIgnored
    private let engine = MarkdownEngine()
    @ObservationIgnored
    private let bundleBuilder = AgentContextBundleBuilder()
    @ObservationIgnored
    private var transientStatusClearTask: Task<Void, Never>?

    var statusSummary: String {
        iOSL10n.format("status.summary.format", wordCount, characterCount, lineCount)
    }

    var searchStatusLabel: String {
        if searchRegexError != nil {
            return iOSL10n.string("search.invalidRegex")
        }
        guard !searchPattern.isEmpty else {
            return ""
        }
        guard !searchMatches.isEmpty else {
            return iOSL10n.string("search.zeroMatches")
        }
        if let idx = activeSearchMatchIndex, idx >= 0, idx < searchMatches.count {
            return iOSL10n.format("search.matchIndex.format", idx + 1, searchMatches.count)
        }
        return iOSL10n.format("search.matchCount.format", searchMatches.count)
    }

    /// Computes word, character, line metrics, fold regions, and non-destructive YAML frontmatter diagnostics.
    func updateMetadata(for text: String) {
        characterCount = text.count
        if text.isEmpty {
            wordCount = 0
            lineCount = 1
        } else {
            wordCount = text.split { $0.isWhitespace || $0.isNewline }.count
            lineCount = text.reduce(into: 1) { count, char in
                if char == "\n" { count += 1 }
            }
        }
        frontmatterDiagnostics = engine.analyzeFrontmatter(in: text).diagnostics
        syncFoldRegions(for: text)
        if isSearchBarVisible {
            refreshSearchMatches(selectFirstIfNeeded: false, explicitSource: text)
        }
        refreshUndoState()
    }

    func refreshUndoState() {
        canUndo = textView?.undoManager?.canUndo ?? false
        canRedo = textView?.undoManager?.canRedo ?? false
    }

    /// Returns whether the toolbar Undo action is enabled for the active pane visibility.
    /// In Preview-only mode (`isEditorVisible == false`), Undo is always disabled while
    /// keeping `UITextView`'s underlying `UndoManager` stack intact for when the editor returns.
    func canPerformUndo(isEditorVisible: Bool) -> Bool {
        isEditorVisible && canUndo
    }

    /// Returns whether the toolbar Redo action is enabled for the active pane visibility.
    func canPerformRedo(isEditorVisible: Bool) -> Bool {
        isEditorVisible && canRedo
    }

    /// Synchronizes the observable selection state from `UITextView` without triggering redundant
    /// SwiftUI invalidations during normal zero-length caret typing.
    func updateSelection(_ range: NSRange) {
        let nextSelection: NSRange? = range.length > 0 ? range : nil
        if activeSelectionRange != nextSelection {
            activeSelectionRange = nextSelection
        }
        refreshUndoState()
    }

    /// Returns the currently selected Markdown substring (if non-empty) for outgoing selection sharing.
    /// Reads observable `activeSelectionRange` so SwiftUI views (e.g. `ShareLink`) update reactively.
    func selectedMarkdown(in documentText: String) -> String? {
        let range: NSRange
        if let activeSelectionRange {
            range = activeSelectionRange
        } else if let textView, textView.selectedRange.length > 0 {
            range = textView.selectedRange
        } else {
            return nil
        }
        guard range.length > 0 else { return nil }
        let nsText = documentText as NSString
        guard range.location >= 0, NSMaxRange(range) <= nsText.length else { return nil }
        return nsText.substring(with: range)
    }

    /// Returns the active selection slice when non-empty, otherwise the full document text.
    func shareableMarkdownText(for documentText: String) -> String {
        selectedMarkdown(in: documentText) ?? documentText
    }

    func togglePreviewPane(isCompact: Bool) {
        if isCompact {
            paneMode = (paneMode == .previewOnly) ? .editorOnly : .previewOnly
        } else {
            paneMode = (paneMode == .split) ? .editorOnly : .split
        }
    }

    func showTransientStatus(_ message: String, durationSeconds: UInt64 = 4) {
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

    // MARK: - Save As Options (Extension Picker -> .fileExporter)

    func presentSaveAsOptions(markdown: String, sourceURL: URL?) {
        saveAsFilenameStem = iOSSaveAsHelper.suggestedStem(markdown: markdown, sourceURL: sourceURL)
        saveAsSelectedExtension = iOSSaveAsExtension.preferred(for: sourceURL)
        shouldPresentFileExporterOnOptionsDismiss = false
        isPresentingSaveAsOptions = true
    }

    func confirmSaveAsOptions(markdown: String, sourceURL: URL?) {
        activeSaveAsFilename = iOSSaveAsHelper.exportFilename(
            stem: saveAsFilenameStem,
            extension: saveAsSelectedExtension,
            fallbackMarkdown: markdown,
            sourceURL: sourceURL
        )
        activeSaveAsContentType = saveAsSelectedExtension.contentType
        shouldPresentFileExporterOnOptionsDismiss = true
        isPresentingSaveAsOptions = false
    }

    func presentPendingFileExporterIfReady() {
        guard shouldPresentFileExporterOnOptionsDismiss else { return }
        shouldPresentFileExporterOnOptionsDismiss = false
        isPresentingFileExporter = true
    }

    // MARK: - Formatting & Agentic Workflows

    /// Applies a pure `CoreMarkdown` formatting command using `UITextView` undo registration when attached.
    @discardableResult
    func applyFormatting(
        _ command: MarkdownFormattingCommand,
        documentText: inout String
    ) -> TextEditResult {
        let currentSelection: NSRange
        if let textView {
            currentSelection = textView.selectedRange
        } else {
            currentSelection = NSRange(location: (documentText as NSString).length, length: 0)
        }

        let result = engine.apply(command: command, to: documentText, selection: currentSelection)
        applyProgrammaticEdit(result, to: &documentText)
        return result
    }

    /// Inserts minimal valid YAML frontmatter at line 1 (strictly idempotent).
    func insertYAMLFrontmatter(documentText: inout String, fileURL: URL?) {
        let suggested = fileURL?.deletingPathExtension().lastPathComponent
        let before = documentText
        applyFormatting(.insertYAMLFrontmatter(suggestedName: suggested), documentText: &documentText)
        if documentText == before {
            showTransientStatus(iOSL10n.string("status.frontmatter.exists"))
        }
    }

    /// Inserts a structured Agentic template snippet at the current selection.
    func insertAgenticTemplate(
        _ kind: AgenticTemplateKind,
        documentText: inout String,
        fileURL: URL?
    ) {
        let suggested = fileURL?.deletingPathExtension().lastPathComponent
        applyFormatting(.insertAgenticTemplate(kind, suggestedName: suggested), documentText: &documentText)
    }

    /// Wraps the current selection (or inserts an empty block) in a validated custom XML prompt tag.
    @discardableResult
    func wrapCustomXMLTag(_ rawTagName: String, documentText: inout String) -> Bool {
        guard let validTag = XMLPromptBlockSupport.sanitizeTagName(rawTagName) else {
            alertMessage = iOSL10n.format("agent.customXMLTag.invalid.format", rawTagName)
            return false
        }
        lastCustomXMLTagName = validTag
        applyFormatting(.wrapXMLTag(name: validTag), documentText: &documentText)
        return true
    }

    /// Cleans up flattened bullets, checklists, numbered lists, and broken hard wraps deterministically.
    func cleanUpTextToMarkdown(documentText: inout String) {
        applyFormatting(.cleanUpTextToMarkdown, documentText: &documentText)
    }

    /// Copies the current document as a structured `<documents>` Agent XML context bundle to `UIPasteboard`.
    @discardableResult
    func copyAsAgentXMLContext(documentText: String, fileURL: URL?) -> AgentContextBundleResult {
        let result = bundleBuilder.buildSingleDocumentBundle(content: documentText, sourceURL: fileURL)
        UIPasteboard.general.string = result.xml
        showTransientStatus(
            iOSL10n.format("status.copiedXML.format", result.stats.totalCharacters, result.stats.estimatedTokens)
        )
        return result
    }

    /// Toggles the checkbox at `index` directly from the live `WKWebView` preview while keeping undo & scroll intact.
    func toggleCheckbox(at index: Int, documentText: inout String) {
        let updated = engine.toggleCheckbox(in: documentText, atCheckboxIndex: index)
        guard updated != documentText else { return }
        let preservedSelection = textView?.selectedRange ?? NSRange(location: 0, length: 0)
        let clampedLocation = min(preservedSelection.location, (updated as NSString).length)
        let clampedLength = min(preservedSelection.length, (updated as NSString).length - clampedLocation)
        let savedOffset = textView?.contentOffset
        isSuppressingScrollSync = true
        applyProgrammaticEdit(
            TextEditResult(text: updated, selection: NSRange(location: clampedLocation, length: clampedLength)),
            to: &documentText
        )
        if let savedOffset, let textView {
            textView.setContentOffset(savedOffset, animated: false)
        }
        isSuppressingScrollSync = false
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
        if let textView, let source = textView.text {
            let line = MarkdownLineMapper.lineNumber(atUTF16Offset: textView.selectedRange.location, in: source)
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
        let endOffset = utf16Range.length > 0
            ? max(utf16Range.location, utf16Range.location + utf16Range.length - 1)
            : utf16Range.location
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
        guard let textView, let source = textView.text else { return 1 }
        return MarkdownLineMapper.lineNumber(atUTF16Offset: textView.selectedRange.location, in: source)
    }

    private func targetFoldRegionAtCursor() -> FoldRegion? {
        MarkdownFoldAnalyzer.innermostRegion(containingLine: currentCursorLine(), in: foldRegions)
    }

    private func moveCaretOutOfHiddenBodyIfNeeded(for region: FoldRegion) {
        guard let textView, let source = textView.text else { return }
        let sel = textView.selectedRange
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
        let target = NSRange(location: eolOffset, length: 0)
        textView.selectedRange = target
        updateSelection(target)
    }

    // MARK: - Inline Search & Replace (`⌘F` / `⌥⌘F`)

    func presentSearchBar(withReplace: Bool, isCompact: Bool = false) {
        if paneMode == .previewOnly {
            paneMode = isCompact ? .editorOnly : .split
        }
        if let textView, let source = textView.text {
            let sel = textView.selectedRange
            if sel.length > 0 && sel.length <= 120 {
                let candidate = (source as NSString).substring(with: sel)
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
        isSearchFieldFocused = false
        searchMatches = []
        activeSearchMatchIndex = nil
        searchRegexError = nil
        onRefreshSearchHighlights?()
    }

    /// Populates Find (and optionally Replace) fields with a curated ICU regex recipe and activates `.*`.
    /// Never mutates document text directly — users explicitly confirm replacement via Replace / Replace All.
    func applyRegexRecipe(_ recipe: iOSRegexRecipe, explicitSource: String? = nil) {
        isRegexSearch = true
        searchPattern = recipe.findPattern
        if let replacement = recipe.replacePattern {
            isReplaceRowVisible = true
            replaceTemplate = replacement
        }
        refreshSearchMatches(selectFirstIfNeeded: true, explicitSource: explicitSource)
    }

    func refreshSearchMatches(selectFirstIfNeeded: Bool, explicitSource: String? = nil) {
        let source = explicitSource ?? textView?.text ?? ""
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
            onRefreshSearchHighlights?()
            return
        }

        if let textView {
            let sel = textView.selectedRange
            if let exact = eval.matches.firstIndex(of: sel) {
                activeSearchMatchIndex = exact
            } else if selectFirstIfNeeded {
                let nextIdx = eval.matches.firstIndex(where: { $0.location >= sel.location }) ?? 0
                activeSearchMatchIndex = nextIdx
                let range = eval.matches[nextIdx]
                revealRangeIfCollapsed(range, in: source)
                textView.selectedRange = range
                textView.scrollRangeToVisible(range)
                updateSelection(range)
            } else if let prevIdx = activeSearchMatchIndex, prevIdx < eval.matches.count {
                activeSearchMatchIndex = prevIdx
            } else {
                activeSearchMatchIndex = 0
            }
        } else {
            activeSearchMatchIndex = 0
        }
        onRefreshSearchHighlights?()
    }

    func findNextMatch() {
        guard !searchMatches.isEmpty else { return }
        let currentSel = textView?.selectedRange ?? NSRange(location: 0, length: 0)
        guard let nextIdx = MarkdownSearchEngine.nextMatchIndex(matches: searchMatches, after: currentSel) else {
            return
        }
        activeSearchMatchIndex = nextIdx
        let range = searchMatches[nextIdx]
        if let source = textView?.text {
            revealRangeIfCollapsed(range, in: source)
        }
        textView?.selectedRange = range
        textView?.scrollRangeToVisible(range)
        updateSelection(range)
        onRefreshSearchHighlights?()
    }

    func findPreviousMatch() {
        guard !searchMatches.isEmpty else { return }
        let currentSel = textView?.selectedRange ?? NSRange(location: 0, length: 0)
        guard let prevIdx = MarkdownSearchEngine.previousMatchIndex(matches: searchMatches, before: currentSel) else {
            return
        }
        activeSearchMatchIndex = prevIdx
        let range = searchMatches[prevIdx]
        if let source = textView?.text {
            revealRangeIfCollapsed(range, in: source)
        }
        textView?.selectedRange = range
        textView?.scrollRangeToVisible(range)
        updateSelection(range)
        onRefreshSearchHighlights?()
    }

    func performReplaceSingle(documentText: inout String) {
        let currentSelection = textView?.selectedRange ?? NSRange(location: 0, length: 0)
        let query = MarkdownSearchQuery(
            pattern: searchPattern,
            isRegex: isRegexSearch,
            isCaseSensitive: isCaseSensitiveSearch
        )
        let result = engine.replaceSingle(
            in: documentText,
            selection: currentSelection,
            query: query,
            replacement: replaceTemplate
        )
        searchRegexError = result.regexError
        guard result.replacementCount > 0 else { return }

        applyProgrammaticEdit(TextEditResult(text: result.text, selection: result.selection), to: &documentText)
        revealRangeIfCollapsed(result.selection, in: result.text)
        refreshSearchMatches(selectFirstIfNeeded: false, explicitSource: result.text)
    }

    func performReplaceAll(documentText: inout String) {
        let currentSelection = textView?.selectedRange ?? NSRange(location: 0, length: 0)
        let query = MarkdownSearchQuery(
            pattern: searchPattern,
            isRegex: isRegexSearch,
            isCaseSensitive: isCaseSensitiveSearch
        )
        let result = engine.replaceAll(
            in: documentText,
            selection: currentSelection,
            query: query,
            replacement: replaceTemplate
        )
        searchRegexError = result.regexError
        guard result.replacementCount > 0 else { return }

        applyProgrammaticEdit(TextEditResult(text: result.text, selection: result.selection), to: &documentText)
        revealRangeIfCollapsed(result.selection, in: result.text)
        refreshSearchMatches(selectFirstIfNeeded: false, explicitSource: result.text)
    }

    /// Jumps to a 1-based line number (e.g. from a YAML frontmatter diagnostic), expanding folded regions if needed.
    func jumpToLine(_ lineNumber: Int, isCompact: Bool = false) {
        if paneMode == .previewOnly {
            paneMode = isCompact ? .editorOnly : .split
        }
        revealLineIfCollapsed(lineNumber)
        guard let textView, let source = textView.text else { return }
        let lineRanges = MarkdownFoldAnalyzer.utf16LineRanges(in: source)
        let idx = min(max(lineNumber - 1, 0), max(0, lineRanges.count - 1))
        guard idx < lineRanges.count else { return }
        let targetRange = lineRanges[idx]
        let ns = source as NSString
        let cleanLen = ns.substring(with: targetRange).hasSuffix("\n")
            ? max(0, targetRange.length - 1)
            : targetRange.length
        let sel = NSRange(location: targetRange.location, length: cleanLen)
        textView.isHidden = false
        textView.becomeFirstResponder()
        textView.selectedRange = sel
        textView.scrollRangeToVisible(sel)
        updateSelection(sel)
    }

    // MARK: - Bidirectional Scroll-Sync

    func notifyEditorScrolled(to position: iOSScrollSyncPosition) {
        guard !isSuppressingScrollSync else { return }
        editorScrollPosition = position
        onEditorScrollPositionChanged?(position)
    }

    func requestEditorScroll(toPreviewLine line: Double) {
        guard !isSuppressingScrollSync else { return }
        previewRequestedScrollLine = line
        previewScrollRequestToken &+= 1
        onPreviewScrollLineRequested?(line)
    }

    // MARK: - Undo / Redo / Keyboard / Teardown

    func undo() {
        textView?.undoManager?.undo()
        syncAfterUndoRedo()
    }

    func redo() {
        textView?.undoManager?.redo()
        syncAfterUndoRedo()
    }

    private func syncAfterUndoRedo() {
        guard let textView else {
            refreshUndoState()
            return
        }
        let currentText = textView.text ?? ""
        onExternalTextSync?(currentText)
        updateMetadata(for: currentText)
        updateSelection(textView.selectedRange)
    }

    /// Resigns first responder so keyboard and transient menus dismiss cleanly before leaving the editor.
    func dismissKeyboard() {
        textView?.resignFirstResponder()
    }

    /// Breaks all view/action closures and cancels background tasks when the document view disappears.
    func teardown() {
        transientStatusClearTask?.cancel()
        transientStatusClearTask = nil
        activeEditorActions.clear()
        onExternalTextSync = nil
        onRefreshEditorVisuals = nil
        onRefreshFoldingLayout = nil
        onRefreshSearchHighlights = nil
        onEditorScrollPositionChanged = nil
        onPreviewScrollLineRequested = nil
        isSearchFieldFocused = false
        dismissKeyboard()
    }

    private func applyProgrammaticEdit(_ edit: TextEditResult, to documentText: inout String) {
        guard let textView else {
            documentText = edit.text
            updateMetadata(for: edit.text)
            return
        }

        let previousText = textView.text ?? documentText
        let previousSelection = textView.selectedRange
        guard edit.text != previousText else {
            let clamped = clampSelection(edit.selection, for: edit.text)
            textView.selectedRange = clamped
            updateSelection(clamped)
            return
        }

        let clampedSelection = clampSelection(edit.selection, for: edit.text)
        replaceTextStoragePreservingUndo(
            in: textView,
            from: previousText,
            previousSelection: previousSelection,
            to: edit.text,
            newSelection: clampedSelection
        )

        documentText = edit.text
        updateSelection(clampedSelection)
        onRefreshEditorVisuals?()
    }

    /// Applies a programmatic text replacement through `UITextView.replace(_:withText:)` (UITextInput)
    /// over the minimal changed UTF-16 range so UIKit's native `UITextInputController` UndoManager
    /// preserves ALL prior native typing and programmatic edits in one unbroken stack, with clean
    /// `beginUndoGrouping()`/`endUndoGrouping()` boundaries. Refreshes metadata/foldRegions *before*
    /// updating `selectedRange` so `revealRangeIfCollapsed` never inspects stale fold regions.
    private func replaceTextStoragePreservingUndo(
        in textView: UITextView,
        from previousText: String,
        previousSelection: NSRange,
        to newText: String,
        newSelection: NSRange
    ) {
        let clampedNew = clampSelection(newSelection, for: newText)
        let clampedPrev = clampSelection(previousSelection, for: previousText)

        let undoManager = textView.undoManager
        let isRecordingNewEdit = undoManager.map { !$0.isUndoing && !$0.isRedoing } ?? false
        let previousGroupsByEvent = undoManager?.groupsByEvent ?? true
        var didTemporarilyDisableGroupsByEvent = false
        if isRecordingNewEdit, let undoManager {
            // When no implicit event group is open (`groupingLevel == 0`), temporarily turn off
            // `groupsByEvent` around our explicit group so back-to-back programmatic edits in the
            // same run-loop turn (e.g. frontmatter insert + checkbox toggle) seal into discrete
            // non-coalesced Undo groups without tripping `_UITextUndoManager` group-mismatch checks.
            if previousGroupsByEvent && undoManager.groupingLevel == 0 {
                undoManager.groupsByEvent = false
                didTemporarilyDisableGroupsByEvent = true
            }
            undoManager.beginUndoGrouping()
        }
        defer {
            if didTemporarilyDisableGroupsByEvent, let undoManager {
                undoManager.groupsByEvent = previousGroupsByEvent
            }
        }

        // Compute the minimal changed UTF-16 span so single-char toggles (checkboxes) or prefix
        // insertions (frontmatter) never replace unchanged text or confuse UIKit's undo coalescer.
        let diff = Self.minimalUTF16Diff(from: previousText, to: newText)

        var appliedViaTextInput = false
        isApplyingProgrammaticEdit = true
        defer { isApplyingProgrammaticEdit = false }
        if let start = textView.position(from: textView.beginningOfDocument, offset: diff.range.location),
           let end = textView.position(from: start, offset: diff.range.length),
           let textRange = textView.textRange(from: start, to: end) {
            textView.replace(textRange, withText: diff.replacement)
            appliedViaTextInput = (textView.text == newText)
        }

        if !appliedViaTextInput {
            let storage = textView.textStorage
            let fullRange = NSRange(location: 0, length: storage.length)
            storage.beginEditing()
            storage.replaceCharacters(in: fullRange, with: newText)
            storage.endEditing()

            undoManager?.registerUndo(withTarget: self) { target in
                MainActor.assumeIsolated {
                    guard let tv = target.textView else { return }
                    target.replaceTextStoragePreservingUndo(
                        in: tv,
                        from: newText,
                        previousSelection: clampedNew,
                        to: previousText,
                        newSelection: clampedPrev
                    )
                    target.onExternalTextSync?(previousText)
                    target.updateSelection(clampedPrev)
                    target.onRefreshEditorVisuals?()
                }
            }
        }

        // Update fold regions & diagnostics BEFORE mutating `selectedRange`, which synchronously
        // triggers `textViewDidChangeSelection` -> `revealRangeIfCollapsed`.
        updateMetadata(for: newText)
        textView.selectedRange = clampedNew

        if isRecordingNewEdit, let undoManager, undoManager.groupingLevel > 0 {
            undoManager.endUndoGrouping()
        }
        refreshUndoState()
    }

    private static func minimalUTF16Diff(from oldText: String, to newText: String) -> (range: NSRange, replacement: String) {
        let oldUnits = Array(oldText.utf16)
        let newUnits = Array(newText.utf16)
        let minLen = min(oldUnits.count, newUnits.count)

        var prefix = 0
        while prefix < minLen && oldUnits[prefix] == newUnits[prefix] {
            prefix += 1
        }

        var oldEnd = oldUnits.count
        var newEnd = newUnits.count
        while oldEnd > prefix && newEnd > prefix && oldUnits[oldEnd - 1] == newUnits[newEnd - 1] {
            oldEnd -= 1
            newEnd -= 1
        }

        let nsNew = newText as NSString
        let replacement = nsNew.substring(with: NSRange(location: prefix, length: newEnd - prefix))
        return (NSRange(location: prefix, length: oldEnd - prefix), replacement)
    }

    private func clampSelection(_ selection: NSRange, for text: String) -> NSRange {
        let length = (text as NSString).length
        let loc = min(max(selection.location, 0), length)
        let len = min(max(selection.length, 0), length - loc)
        return NSRange(location: loc, length: len)
    }
}

/// Stable reference-equality `FocusedValue` bridge connecting iPadOS hardware keyboard commands
/// (`AntiMarkiOSApp.commands`) to the active document window's `iOSEditorSessionController`.
@MainActor
final class iOSActiveEditorActions: Equatable {
    var setPaneMode: @MainActor (iOSPaneMode) -> Void = { _ in }
    var togglePreviewPane: @MainActor () -> Void = {}
    var presentSaveAs: @MainActor () -> Void = {}
    var presentSearch: @MainActor (Bool) -> Void = { _ in }
    var findNext: @MainActor () -> Void = {}
    var findPrevious: @MainActor () -> Void = {}
    var applyFormatting: @MainActor (MarkdownFormattingCommand) -> Void = { _ in }
    var insertYAMLFrontmatter: @MainActor () -> Void = {}
    var insertAgenticTemplate: @MainActor (AgenticTemplateKind) -> Void = { _ in }
    var presentCustomXMLTagPrompt: @MainActor () -> Void = {}
    var cleanUpTextToMarkdown: @MainActor () -> Void = {}
    var copyAsAgentXMLContext: @MainActor () -> Void = {}
    var toggleFoldAtCursor: @MainActor () -> Void = {}
    var foldSectionAtCursor: @MainActor () -> Void = {}
    var unfoldSectionAtCursor: @MainActor () -> Void = {}
    var foldAllSections: @MainActor () -> Void = {}
    var unfoldAllSections: @MainActor () -> Void = {}
    var presentHelp: @MainActor () -> Void = {}

    /// Resets all action closures back to no-ops to release any captured references on teardown.
    func clear() {
        setPaneMode = { _ in }
        togglePreviewPane = {}
        presentSaveAs = {}
        presentSearch = { _ in }
        findNext = {}
        findPrevious = {}
        applyFormatting = { _ in }
        insertYAMLFrontmatter = {}
        insertAgenticTemplate = { _ in }
        presentCustomXMLTagPrompt = {}
        cleanUpTextToMarkdown = {}
        copyAsAgentXMLContext = {}
        toggleFoldAtCursor = {}
        foldSectionAtCursor = {}
        unfoldSectionAtCursor = {}
        foldAllSections = {}
        unfoldAllSections = {}
        presentHelp = {}
    }

    nonisolated static func == (lhs: iOSActiveEditorActions, rhs: iOSActiveEditorActions) -> Bool {
        lhs === rhs
    }
}

private struct iOSActiveEditorActionsKey: FocusedValueKey {
    typealias Value = iOSActiveEditorActions
}

extension FocusedValues {
    var iOSActiveEditorActions: iOSActiveEditorActions? {
        get { self[iOSActiveEditorActionsKey.self] }
        set { self[iOSActiveEditorActionsKey.self] = newValue }
    }
}

/// Weakly tracks mounted `iOSDocumentEditorView` action bridges so iPadOS 26/27 menu bar commands
/// (e.g. `File -> Save As…`, `Agent -> Insert Template`) stay active when opening the top menu bar
/// shifts responder focus away from `UITextView`, without ever retaining controllers or leaking memory.
@MainActor
@Observable
final class iOSActiveSceneActionsRegistry {
    static let shared = iOSActiveSceneActionsRegistry()

    private struct Entry {
        let id: UUID
        weak var actions: iOSActiveEditorActions?
    }

    @ObservationIgnored
    private var entries: [Entry] = []

    @ObservationIgnored
    private var pendingMenuRebuildTask: Task<Void, Never>?

    private(set) var revision: Int = 0
    private(set) var scheduledMenuRebuildCount: Int = 0
    private(set) var completedMenuRebuildCount: Int = 0

    var activeActions: iOSActiveEditorActions? {
        _ = revision
        return entries.last(where: { $0.actions != nil })?.actions
    }

    func register(id: UUID, actions: iOSActiveEditorActions) {
        entries.removeAll { $0.id == id || $0.actions == nil }
        entries.append(Entry(id: id, actions: actions))
        revision &+= 1
        scheduleMenuSystemRebuild()
    }

    func markActive(id: UUID, actions: iOSActiveEditorActions) {
        if entries.last?.id == id, entries.last?.actions === actions {
            return
        }
        register(id: id, actions: actions)
    }

    func unregister(id: UUID) {
        let before = entries.count
        entries.removeAll { $0.id == id || $0.actions == nil }
        if entries.count != before {
            revision &+= 1
            scheduleMenuSystemRebuild()
        }
    }

    /// Coalesces `UIMenuSystem.main.setNeedsRebuild()` onto the next `@MainActor` turn so cold-start
    /// `DocumentGroup` / `UIDocumentViewController` hosting & toolbar-capsule creation never suffers
    /// synchronous menu-system re-entrancy during `onAppear`.
    private func scheduleMenuSystemRebuild() {
        guard pendingMenuRebuildTask == nil else { return }
        scheduledMenuRebuildCount &+= 1
        pendingMenuRebuildTask = Task { @MainActor [weak self] in
            await Task.yield()
            guard let self, !Task.isCancelled else { return }
            self.pendingMenuRebuildTask = nil
            self.completedMenuRebuildCount &+= 1
            UIMenuSystem.main.setNeedsRebuild()
        }
    }

    func resetForTesting() {
        pendingMenuRebuildTask?.cancel()
        pendingMenuRebuildTask = nil
        entries.removeAll()
        revision &+= 1
        scheduledMenuRebuildCount = 0
        completedMenuRebuildCount = 0
    }
}

/// Tracks coordinated live renames/moves of an open iOS/iPadOS `DocumentGroup` file via `NSFilePresenter`.
/// SwiftUI's `FileDocumentConfiguration.fileURL` can remain stale after an in-place system Rename on iOS 26/27;
/// observing `presentedItemDidMove(to:)` keeps `.navigationSubtitle`, status bar filename, Share menu header,
/// Save As defaults, and local asset resolution immediately synchronized without main-thread deadlocks or leaks.
@MainActor
@Observable
final class iOSDocumentFileURLTracker {
    private(set) var currentURL: URL?

    @ObservationIgnored
    private let presenterLock = OSAllocatedUnfairLock<FileMovePresenter?>(initialState: nil)

    func track(_ url: URL?) {
        let standardized = url?.standardizedFileURL
        let hasActivePresenter = presenterLock.withLock { $0 != nil }
        if currentURL?.standardizedFileURL == standardized, (url == nil) == !hasActivePresenter {
            return
        }
        stop()
        currentURL = url
        guard let url else { return }
        let nextPresenter = FileMovePresenter(url: url) { [weak self] movedURL in
            Task { @MainActor [weak self] in
                self?.currentURL = movedURL
            }
        }
        NSFileCoordinator.addFilePresenter(nextPresenter)
        presenterLock.withLock { $0 = nextPresenter }
    }

    func stop() {
        let existing = presenterLock.withLock { slot -> FileMovePresenter? in
            let current = slot
            slot = nil
            return current
        }
        if let existing {
            NSFileCoordinator.removeFilePresenter(existing)
            existing.releaseSecurityScopeIfNeeded()
        }
    }

    deinit {
        let existing = presenterLock.withLock { slot -> FileMovePresenter? in
            let current = slot
            slot = nil
            return current
        }
        if let existing {
            NSFileCoordinator.removeFilePresenter(existing)
            existing.releaseSecurityScopeIfNeeded()
        }
    }

    private final class FileMovePresenter: NSObject, NSFilePresenter, @unchecked Sendable {
        private let urlLock: OSAllocatedUnfairLock<URL?>
        private let securityScopedURL: URL
        private let securityScopeActiveLock: OSAllocatedUnfairLock<Bool>
        let presentedItemOperationQueue: OperationQueue
        private let onMove: @Sendable (URL) -> Void

        var presentedItemURL: URL? {
            urlLock.withLock { $0 }
        }

        init(url: URL, onMove: @escaping @Sendable (URL) -> Void) {
            self.urlLock = OSAllocatedUnfairLock(initialState: url)
            self.securityScopedURL = url
            let startedScope = url.startAccessingSecurityScopedResource()
            self.securityScopeActiveLock = OSAllocatedUnfairLock(initialState: startedScope)
            let queue = OperationQueue()
            queue.name = "de.antimark.ios.fileURLTracker"
            queue.maxConcurrentOperationCount = 1
            queue.qualityOfService = .userInitiated
            self.presentedItemOperationQueue = queue
            self.onMove = onMove
            super.init()
        }

        func releaseSecurityScopeIfNeeded() {
            let shouldStop = securityScopeActiveLock.withLock { isActive -> Bool in
                guard isActive else { return false }
                isActive = false
                return true
            }
            if shouldStop {
                securityScopedURL.stopAccessingSecurityScopedResource()
            }
        }

        func presentedItemDidMove(to newURL: URL) {
            urlLock.withLock { $0 = newURL }
            onMove(newURL)
        }
    }
}
