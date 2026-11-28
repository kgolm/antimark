# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `main` (nach Merge von `feat/markdown-core`)
- **Build- / Teststatus:**
  - `xcodebuild build`: **GRÜN** (0 eigene Warnings/Errors)
  - `xcodebuild test`: **GRÜN** (`AntiMarkTests` 4/4, `AntiMarkUITests` 1/1)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`CoreMarkdownTests` 13/13, `DocumentIOTests` 1/1)

## Abgeschlossene Aufgaben
- [x] Basis-Commit (`GEMINI.md`, `SPEC.md`, `STATUS.md`) auf `main`
- [x] **Meilenstein 1 (`feat/project-setup`):** `xcodegen`/`xcbeautify`, `project.yml`, lokales Swift-Package `AntiMarkKit`, `swift-markdown 0.9.0`, anonymisierte Golden-Master-Fixtures.
- [x] **Meilenstein 2 (`feat/markdown-core`):**
  - `MarkdownHTMLRenderer`: GFM-AST → HTML5 + Offline-Preview-Document (macOS Light/Dark Mode, `data-line` Scroll-Sync-Hooks, PDF-Image-Syntax `![PDF](Attachments/*.pdf)` als PDF-Card, `.m4a`/`.pages`/`.docx` als Anhangs-Cards, `#Tag`-Erhalt, URL-Sanitizing gegen `javascript:`).
  - `MarkdownFormattingCommands`: Reine, UI-freie Transformationen für alle Apple-Notizen-Hotkeys (`⌘B`, `⌘I`, `⇧⌘T/H/J/B/M/L/U/X`, `⌘K`, `⌘'`) plus verlustfreies AST-Checkbox-Toggling ohne Umformatierung.
  - `HTMLToMarkdownConverter`: Konvertiert Apple-Notizen-HTML in sauberes Markdown (inkl. Tabellen, Listen, Inline-Styles, Entities).
  - `MarkdownSyntaxHighlighter`: Reiner UTF-16-Tokenizer für dezentes Markdown-Syntax-Highlighting.
  - 13 Swift-Testing-Tests + 4 Golden-Master-Integrationstests grün.

## Nächste Arbeitsschritte
1. **Meilenstein 3 (`feat/document-io`):** `DocumentIO` mit NFD/NFC-festem `Attachments/`-Resolver, Apple-Notes-Bildablage (`Attachments/<UUID>.png`) und erweiterbarem `ExportAdapter`-Protokoll (Pandoc-ready) + Dateisystem-Integrations- & Round-Trip-Tests.
2. **Meilenstein 4 (`feat/two-pane-ui`):** `NSTextView`-Editor mit dezentem Markdown-Highlighting, Offline-`WKWebView`-Vorschau mit Scroll-Sync & Pane-Toggle.
3. **Meilenstein 5 (`feat/hotkeys-clipboard`):** Apple-Notizen-Shortcuts & `NSPasteboard`-Brücke (*Als Markdown einsetzen/kopieren*, Rich-Text-Copy, Bild-Paste).

## Offene Fragen / Blocker
- Keine.
