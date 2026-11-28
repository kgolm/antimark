# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `main` (nach Merge von `feat/hotkeys-clipboard`)
- **Build- / Teststatus:**
  - `xcodebuild build`: **GRÜN** (0 eigene Warnings/Errors)
  - `xcodebuild test`: **GRÜN** (`AntiMarkTests` 9/9, `AntiMarkUITests` 1/1)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`CoreMarkdownTests` 13/13, `DocumentIOTests` 5/5)

## Abgeschlossene Aufgaben
- [x] Basis-Commit (`GEMINI.md`, `SPEC.md`, `STATUS.md`) auf `main`
- [x] **Meilenstein 1 (`feat/project-setup`):** `xcodegen`/`xcbeautify`, `project.yml`, `AntiMarkKit`, `swift-markdown 0.9.0`, anonymisierte Golden-Master-Fixtures.
- [x] **Meilenstein 2 (`feat/markdown-core`):** `MarkdownHTMLRenderer`, `MarkdownFormattingCommands`, `HTMLToMarkdownConverter`, `MarkdownSyntaxHighlighter`.
- [x] **Meilenstein 3 (`feat/document-io`):** `DocumentStore`, NFD/NFC-fester `AssetResolver`, `AttachmentStorage`, Pandoc-fähige `DocumentAdapters`.
- [x] **Meilenstein 4 (`feat/two-pane-ui`):** `MarkdownEditorView` (`NSTextView` + Highlighting), `MarkdownPreviewView` (Offline-`WKWebView` + `WKURLSchemeHandler`), Two-Pane-SplitView & Scroll-Sync.
- [x] **Meilenstein 5 (`feat/hotkeys-clipboard`):**
  - Vollständiges Apple-Notizen-Format-Menü (`⌘B`, `⌘I`, `⇧⌘T/H/J/B/M/L/U/X`, `⌥⌘7/8`, `⌘'`, `⌘K`).
  - `PasteboardBridge`: *Copy as Markdown* (`⇧⌥⌘C`), *Copy Formatted for Apple Notes* (`⌥⌘C` mit HTML + RTF + Plain-Text), *Paste as Markdown* (`⇧⌥⌘V` aus Apple-Notes-HTML/RTF), plus automatischer Bild-Paste (`⌘V` / `⇧⌥⌘V`) nach `Attachments/<UPPERCASE-UUID>.png`.
  - 4 neue isolierte Pasteboard-Tests + erweiterter Shortcut-XCUITest grün.

## Nächste Arbeitsschritte
1. **Meilenstein 6 (`feat/polish-v1`):** Feinschliff (Export-Menü über `ExportAdapterRegistry`, Regressionstests für KI-Agenten-Steuerungsdateien `GEMINI.md`/`SPEC.md` & YAML-Frontmatter/H4–H6, vollständige `README.md` + Architektur-Notizen, finale Verifikation & V1.0-Abschluss auf `main`).

## Offene Fragen / Blocker
- Keine.
