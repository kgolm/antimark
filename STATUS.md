# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `main` (nach Merge von `feat/document-io`)
- **Build- / Teststatus:**
  - `xcodebuild build`: **GRÜN** (0 eigene Warnings/Errors)
  - `xcodebuild test`: **GRÜN** (`AntiMarkTests` 5/5, `AntiMarkUITests` 1/1)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`CoreMarkdownTests` 13/13, `DocumentIOTests` 5/5)

## Abgeschlossene Aufgaben
- [x] Basis-Commit (`GEMINI.md`, `SPEC.md`, `STATUS.md`) auf `main`
- [x] **Meilenstein 1 (`feat/project-setup`):** `xcodegen`/`xcbeautify`, `project.yml`, lokales Swift-Package `AntiMarkKit`, `swift-markdown 0.9.0`, anonymisierte Golden-Master-Fixtures.
- [x] **Meilenstein 2 (`feat/markdown-core`):** `MarkdownHTMLRenderer`, `MarkdownFormattingCommands`, `HTMLToMarkdownConverter`, `MarkdownSyntaxHighlighter` + 13 Unit-Tests & 4 Golden-Master-Tests.
- [x] **Meilenstein 3 (`feat/document-io`):**
  - `DocumentStore`: Verlustfreies UTF-8 Lesen/Schreiben + `inspectBundle` ohne Dateisystem-Mutation.
  - `AssetResolver`: Relative Pfadauflösung inkl. Prozent-Encoding und macOS Unicode NFC/NFD-Normalisierung.
  - `AttachmentStorage`: Bildablage exakt nach Apple-Notizen-Konvention (`Attachments/<UPPERCASE-UUID>.png`).
  - `DocumentAdapters`: Erweiterbare `DocumentExportAdapter`/`DocumentImportAdapter`-Protokolle + `ExportAdapterRegistry` + Pandoc-Adapter-Grundgerüst (entkoppelt vom Editor-Kern).
  - Dateisystem-Integrations- & Round-Trip-Tests (Ordnerstruktur & Binäranhänge bit-identisch verifiziert).

## Nächste Arbeitsschritte
1. **Meilenstein 4 (`feat/two-pane-ui`):** `AntiMarkApp` Two-Pane-UI mit AppKit-`NSTextView` (dezentes Markdown-Highlighting, Scroll-Tracking), Offline-`WKWebView` (Live-Preview, lokale Bilder/PDF-/Anhangs-Cards, Öffnen via `NSWorkspace`, Checkbox-Klick-Bridge, Scroll-Sync) und Pane-Toggle (Editor / Split / Vorschau).
2. **Meilenstein 5 (`feat/hotkeys-clipboard`):** Verbindliche Apple-Notizen-Hotkeys (`⌘B`, `⌘I`, `⇧⌘T/H/J/B/M/L/U/X`, `⌘K`, `⌘'`) & `NSPasteboard`-Brücke (*Als Markdown einsetzen/kopieren*, Rich-Text-Copy für Apple Notizen, Bild-Paste → `Attachments/<UUID>.png`).
3. **Meilenstein 6 (`feat/polish-v1`):** Feinschliff, End-to-End-Regressionstests (`GEMINI.md`/`SPEC.md` + Apple Notes), finale `README.md` & V1.0-Abnahme.

## Offene Fragen / Blocker
- Keine.
