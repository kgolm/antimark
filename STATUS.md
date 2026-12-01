# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `main` (nach Merge von `chore/harness-and-docs`)
- **Letzter Release-Stand (V1.0 inkl. Wublitz-AppIcon):** `70b6ef3` → Release-Build installiert unter `/Applications/AntiMark.app` (`3,1 MB`, `arm64`, signaturgeprüft)
- **Build- / Teststatus:**
  - `./scripts/verify.sh`: **GRÜN** (0 eigene Warnings/Errors)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`CoreMarkdownTests` 15/15, `DocumentIOTests` 6/6)
  - `xcodebuild test`: **GRÜN** (`AntiMarkTests` 14/14, `AntiMarkUITests` 1/1)
  - **Gesamt:** 36/36 automatisierte Tests grün

## Abgeschlossene Aufgaben
- [x] **V1.0 MVP formal abgenommen (M1–M6 + alle 5 Abnahme-Fixes):**
  - Modulare Architektur (`CoreMarkdown`, `DocumentIO`, `AntiMarkApp`), deklaratives `project.yml` (`xcodegen`).
  - Two-Pane-UI (`NSTextView` + Syntax-Highlighting, Offline-`WKWebView` + `WKURLSchemeHandler`, zeilenbasiertes anker-interpoliertes Scroll-Sync, In-place DOM-Updates ohne Scroll-Sprung beim Checkbox-Klick).
  - Apple-Notizen-Hotkeys, *Save As…* (`⇧⌘S`) direkt unter *Save* inkl. optionaler `Attachments/`-Mitkopie, *Duplicate* (`⌥⇧⌘S`), `PasteboardBridge` (*Copy as Markdown*, *Paste as Markdown*, *Copy as Rich Text (HTML/RTF)*, Bild-Paste → `Attachments/<UUID>.png`).
  - Erweiterbare `DocumentExportAdapter`/`DocumentImportAdapter`-Protokolle + `PandocExportAdapter`-Grundgerüst in `DocumentIO` bereits vorbereitet.
- [x] **V1.0 App-Icon („Wublitz-Suite“, `feat/app-icon`, `70b6ef3`) & Release-Build:**
  - Programmatischer Swift/CoreGraphics-Master-Generator (`scripts/generate_app_icon.swift`, 1024×1024 px), alle 10 macOS-Auflösungen via `sips` & `iconutil`-Validierung in `Sources/AntiMarkApp/Assets.xcassets/AppIcon.appiconset`, Integration in `project.yml` und wiederverwendbares Design-System in `DESIGN.md`.
  - Release-Build (`-configuration Release`, Whole-Module Optimization) ohne Warnungen gebaut und nach `/Applications/AntiMark.app` installiert.
- [x] **Verification-Harness & Doku-Hygiene (`chore/harness-and-docs`):**
  - `scripts/verify.sh` erstellt (kompakte Ausführung von `swift test` + `xcodebuild test` mit striktem Exit-Code).
  - `.githooks/pre-commit` eingerichtet und lokal via `git config core.hooksPath .githooks` aktiviert; in `GEMINI.md` und `README.md` dokumentiert.
  - `DECISIONS.md` mit allen zentralen Architektur-Entscheidungen (ADR-001 bis ADR-007) angelegt.

## Nächste Arbeitsschritte (V1.1 – Pandoc Import/Export)
1. **Anforderungen für V1.1 klären:** Ziel-/Quellformate (DOCX, PDF, RTF, HTML, …), PDF-Strategie (natives `WKWebView.createPDF` vs. Pandoc-Engine), `--extract-media` nach `Attachments/` beim Import und optionales `--reference-doc` für DOCX-Styling.
2. **Feature-Branch `feat/pandoc-import-export`:** Ausbau von `PandocExportAdapter` & neuem `PandocImportAdapter` in `DocumentIO` inkl. automatisierter Tests.
3. **UI-Integration & aktualisierter Release-Build:** Asynchrone *Import…*-/*Export…*-Menüs (nicht-blockierend) sowie anschließendes Update von `/Applications/AntiMark.app`.

## Offene Fragen / Vorbereitung nächste Session
- Auswahl der Ziel-/Quellformate für V1.1 (DOCX, PDF, RTF, HTML, …)
- PDF-Export nativ über `WKWebView` (zero dependency, 1:1 wie Vorschau) oder über Pandoc-Engine (`typst` / LaTeX)?
- Medien-Extraktion bei DOCX-Import (`--extract-media` → `Attachments/`) & optionales Word-Template (`--reference-doc`)?
