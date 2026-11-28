# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `main` (nach Merge von `feat/project-setup`)
- **Build- / Teststatus:**
  - `xcodebuild build`: **GRÜN** (0 eigene Warnings/Errors)
  - `xcodebuild test`: **GRÜN** (`AntiMarkTests` 2/2, `AntiMarkUITests` 1/1)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`CoreMarkdownTests` 1/1, `DocumentIOTests` 1/1)

## Abgeschlossene Aufgaben
- [x] Basis-Commit (`GEMINI.md`, `SPEC.md`, `STATUS.md`) auf `main`
- [x] **Meilenstein 1 (`feat/project-setup`):**
  - `.gitignore` angelegt (schließt reale `Fixtures/AppleNotes/` sowie Build-Artefakte sicher aus)
  - `xcodegen 2.49.0` & `xcbeautify 3.2.1` via Homebrew installiert
  - Deklaratives `project.yml` (macOS 26.0+, Swift 6 strict concurrency) und lokales Swift-Package `Packages/AntiMarkKit` (`CoreMarkdown`, `DocumentIO`) mit `swift-markdown 0.9.0` eingerichtet
  - Targets `AntiMark`, `AntiMarkTests`, `AntiMarkUITests` generiert & verifiziert
  - Anonymisierte Golden-Master-Fixtures in `Fixtures/GoldenMaster/` angelegt
  - `README.md` erstellt

## Nächste Arbeitsschritte
1. **Meilenstein 2 (`feat/markdown-core`):** Vollständiger `CoreMarkdown`-Ausbau (HTML/CSS-Live-Renderer mit Light/Dark-Mode, PDF-/Anhangs-Cards, `#Tag`-Erhalt, Apple-Notes-Round-Trip-Invarianz, UI-freie Formatierungs-Transformations-Engine + Regressionstests).
2. **Meilenstein 3 (`feat/document-io`):** `DocumentIO` mit NFD/NFC-festem `Attachments/`-Resolver, Apple-Notes-Bildablage (`Attachments/<UUID>.png`) und erweiterbarem `ExportAdapter`-Protokoll (Pandoc-ready).
3. **Meilenstein 4 (`feat/two-pane-ui`):** `NSTextView`-Editor mit dezentem Markdown-Highlighting, Offline-`WKWebView`-Vorschau mit Scroll-Sync & Pane-Toggle.

## Offene Fragen / Blocker
- Keine.
