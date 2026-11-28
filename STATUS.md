# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `main` (Version 1.0 MVP vollständig gemergt)
- **Build- / Teststatus:**
  - `xcodebuild build`: **GRÜN** (0 eigene Warnings/Errors)
  - `xcodebuild test`: **GRÜN** (`AntiMarkTests` 10/10, `AntiMarkUITests` 1/1)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`CoreMarkdownTests` 14/14, `DocumentIOTests` 5/5)
  - **Gesamt:** 30/30 automatisierte Tests grün

## Abgeschlossene Aufgaben (V1.0 MVP)
- [x] Basis-Commit (`GEMINI.md`, `SPEC.md`, `STATUS.md`) auf `main`
- [x] **Meilenstein 1 (`feat/project-setup`):** `xcodegen`/`xcbeautify`, `.gitignore` (schließt `Fixtures/AppleNotes/` aus), `project.yml`, lokales Swift-Package `AntiMarkKit`, `swift-markdown 0.9.0`, anonymisierte Golden-Master-Fixtures.
- [x] **Meilenstein 2 (`feat/markdown-core`):** `MarkdownHTMLRenderer`, `MarkdownFormattingCommands`, `HTMLToMarkdownConverter`, `MarkdownSyntaxHighlighter`, Apple-Notizen-Kompatibilitätslayer (Trailing Spaces, `#Tags`, `![PDF](...)`, URL-Sanitizing).
- [x] **Meilenstein 3 (`feat/document-io`):** `DocumentStore`, NFC/NFD-fester `AssetResolver`, `AttachmentStorage` (`Attachments/<UPPERCASE-UUID>.png`), Pandoc-fähige `DocumentAdapters`.
- [x] **Meilenstein 4 (`feat/two-pane-ui`):** `MarkdownEditorView` (`NSTextView` + dezentes Highlighting), `MarkdownPreviewView` (Offline-`WKWebView` + `WKURLSchemeHandler`), Split-View, Scroll-Sync & Pane-Toggle (`⌃⌘1/2/3`, `⌃⌘P`).
- [x] **Meilenstein 5 (`feat/hotkeys-clipboard`):** Vollständiges Apple-Notizen-Shortcut-Menü (`⌘B`, `⌘I`, `⇧⌘T/H/J/B/M/L/U/X`, `⌥⌘7/8`, `⌘'`, `⌘K`) & `PasteboardBridge` (*Copy as Markdown*, *Copy Formatted for Apple Notes*, *Paste as Markdown*, Bild-Paste → `Attachments/<UUID>.png`).
- [x] **Meilenstein 6 (`feat/polish-v1`):** Standalone-HTML-Export (`⇧⌘E`), *Reveal Attachments in Finder*, Regressionstests für KI-Agenten-Dateien (`GEMINI.md`/`AGENTS.md`/YAML-Frontmatter/H4–H6), vollständige `README.md` inkl. Abnahme-Checkliste.

## Nächste Arbeitsschritte (Abnahme & optionale V1.1-Ausbaustufe)
1. **Manuelle Abnahme durch Auftraggeber:** `AntiMark.app` starten, einen echten Export-Ordner aus `Fixtures/AppleNotes/` öffnen, bearbeiten, speichern und über *Apple Notizen → Ablage → Markdown importieren…* die Round-Trip-Treue sowie Copy/Paste (`⌥⌘C` / `⇧⌥⌘V`) prüfen.
2. **Optionale Release-Installation:** Auf Wunsch Release-Build (`xcodebuild -configuration Release`) nach `/Applications/AntiMark.app` kopieren und App-Icon ergänzen.
3. **Optionale V1.1-Erweiterungen:** Pandoc-UI-Dialog für DOCX/PDF-Export (Adapter-Schnittstelle in `DocumentIO` ist bereits vorbereitet) oder optionale Ordner-Sidebar.

## Offene Fragen / Blocker
- Keine.
