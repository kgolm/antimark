# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `main` (nach Merge von `feat/two-pane-ui`)
- **Build- / Teststatus:**
  - `xcodebuild build`: **GRÜN** (0 eigene Warnings/Errors)
  - `xcodebuild test`: **GRÜN** (`AntiMarkTests` 5/5, `AntiMarkUITests` 1/1)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`CoreMarkdownTests` 13/13, `DocumentIOTests` 5/5)

## Abgeschlossene Aufgaben
- [x] Basis-Commit (`GEMINI.md`, `SPEC.md`, `STATUS.md`) auf `main`
- [x] **Meilenstein 1 (`feat/project-setup`):** `xcodegen`/`xcbeautify`, `project.yml`, `AntiMarkKit`, `swift-markdown 0.9.0`, anonymisierte Golden-Master-Fixtures.
- [x] **Meilenstein 2 (`feat/markdown-core`):** `MarkdownHTMLRenderer`, `MarkdownFormattingCommands`, `HTMLToMarkdownConverter`, `MarkdownSyntaxHighlighter`.
- [x] **Meilenstein 3 (`feat/document-io`):** `DocumentStore`, NFD/NFC-fester `AssetResolver`, `AttachmentStorage`, Pandoc-fähige `DocumentAdapters`.
- [x] **Meilenstein 4 (`feat/two-pane-ui`):**
  - `MarkdownEditorView`: Natives AppKit-`NSTextView` mit dezentem Markdown-Syntax-Highlighting (H1–H3, gedimmte Marker, Code-Blöcke, Checklisten, `#Tags`), deaktivierten Smart-Quotes/-Dashes und Scroll-Ratio-Tracking.
  - `MarkdownPreviewView`: Komplett offline betriebenes `WKWebView` mit eigenem `WKURLSchemeHandler` (`antimark-asset://`) für lokale `Attachments/` ohne Temp-Dateien, Light/Dark-Theme, anklickbare Checkboxen (JS → Swift Bridge), Öffnen lokaler Anhänge & externer Links über `NSWorkspace`, proportionales Scroll-Sync.
  - `ContentView` & `EditorSessionController`: Two-Pane-SplitView mit Pane-Toggle (`⌃⌘1`/`2`/`3`, `⌃⌘P`), Formatierungs-Toolbar und Statusleiste (Wörter/Zeichen/Zeilen & Anhangs-Indikator).
  - XCUITest verifiziert App-Start, Texteingabe, Live-WebView und Pane-Umschaltung.

## Nächste Arbeitsschritte
1. **Meilenstein 5 (`feat/hotkeys-clipboard`):** Vollständiges Apple-Notizen-Shortcut-Menü (`⌘B`, `⌘I`, `⇧⌘T/H/J/B/M/L/U/X`, `⌘K`, `⌘'`) sowie `NSPasteboard`-Brücke (*Als Markdown einsetzen* `⇧⌥⌘V`, *Als Markdown kopieren* `⇧⌥⌘C`, *Für Apple Notizen / formatiert kopieren* `⌥⌘C`, Bild-Paste → `Attachments/<UUID>.png`) inkl. automatisierter Pasteboard- & Shortcut-Tests.
2. **Meilenstein 6 (`feat/polish-v1`):** Feinschliff, End-to-End-Regressionstests (`GEMINI.md`/`SPEC.md` + Apple Notes), finale `README.md` & V1.0-Abnahme.

## Offene Fragen / Blocker
- Keine.
