# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `main` (nach Merge von `feat/pandoc-import-export` – Version 1.1)
- **Build- / Teststatus:**
  - `./scripts/verify.sh`: **GRÜN** (0 eigene Warnings/Errors)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`CoreMarkdownTests` 16/16, `DocumentIOTests` 12/12)
  - `xcodebuild test`: **GRÜN** (`AntiMarkTests` 15/15, `AntiMarkUITests` 1/1)
  - **Gesamt:** 44/44 automatisierte Tests grün

## Abgeschlossene Aufgaben
- [x] **V1.0 MVP + App-Icon + Verification-Harness (`b57175e`):**
  - Modulare 3-Schichten-Architektur (`CoreMarkdown`, `DocumentIO`, `AntiMarkApp`), Two-Pane-UI, Apple-Notizen-Shortcuts & `PasteboardBridge`, `FileMenuOrganizer`, Wublitz-Suite AppIcon (`DESIGN.md`), `scripts/verify.sh`, `.githooks/pre-commit`, `DECISIONS.md`.
- [x] **V1.1 Pandoc Import/Export & Native PDF (`feat/pandoc-import-export`):**
  - `SPEC.md` um V1.1-Anforderungen erweitert; `DECISIONS.md` um ADR-008 ergänzt.
  - `DocumentIO`: `PandocExportAdapter` (DOCX + optionales `--reference-doc` + Apple-Notes-`![PDF]`-Stream-Pre-Processing, Self-Contained HTML `--standalone --embed-resources`, RTF `--standalone`), `PandocImportAdapter` (DOCX/HTML/RTF → GFM `--wrap=none` + `--extract-media`-Normalisierung in `Attachments/`), `PDFKitImportAdapter` (seitenweiser PDF-Rohtext mit `---`).
  - `CoreMarkdown`: `.printPDF`-Modus mit forciert hellem Print-CSS (`color-scheme: light !important`, `break-inside: avoid`).
  - `AntiMarkApp`: `NativePDFExporter` (`WKWebView.createPDF` inkl. lokaler `Attachments/`), `ImportExportCoordinator` (File → *Import…* `⇧⌘I`, File → *Export* Untermenü für PDF/DOCX/HTML/RTF, `--reference-doc`-Auswahl direkt im `NSSavePanel`, freundlicher `brew install pandoc`-Hinweisdialog mit Kopier-Button, asynchrone Fortschrittsanzeige in der Statusleiste).
  - Tests: Deterministischer Mock-Pandoc-Harness + Live-Pandoc-DOCX-Round-Trip + `PDFKit`-Multi-Page-Test + nativer `WKWebView.createPDF` → `PDFKit` Integrationstest.

## Nächste Arbeitsschritte
1. **Manuelle Abnahme V1.1:** Import (`.docx` mit Bild, `.pdf`) und Export (PDF, DOCX mit/ohne `--reference-doc`, Self-Contained HTML, RTF) in AntiMark testen.
2. **Release-Build V1.1:** Auf Wunsch aktualisiertes Release-Build (`-configuration Release`) nach `/Applications/AntiMark.app` deployen (`CFBundleShortVersionString` → `1.1.0`).

## Offene Fragen / Blocker
- Keine.
