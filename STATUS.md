# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `main`
- **Basis-Commit (V1.0 formal abgenommen):** `22fdff6`
- **Build- / Teststatus:**
  - `xcodebuild build`: **GRÜN** (0 eigene Warnings/Errors)
  - `xcodebuild test`: **GRÜN** (`AntiMarkTests` 14/14, `AntiMarkUITests` 1/1)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`CoreMarkdownTests` 15/15, `DocumentIOTests` 6/6)
  - **Gesamt:** 36/36 automatisierte Tests grün

## Abgeschlossene Aufgaben
- [x] **V1.0 MVP formal abgenommen (M1–M6 + alle 5 Abnahme-Fixes):**
  - Modulare Architektur (`CoreMarkdown`, `DocumentIO`, `AntiMarkApp`), deklaratives `project.yml` (`xcodegen`).
  - Two-Pane-UI (`NSTextView` + Syntax-Highlighting, Offline-`WKWebView` + `WKURLSchemeHandler`, zeilenbasiertes anker-interpoliertes Scroll-Sync, In-place DOM-Updates ohne Scroll-Sprung beim Checkbox-Klick).
  - Apple-Notizen-Hotkeys, *Save As…* (`⇧⌘S`) direkt unter *Save* inkl. optionaler `Attachments/`-Mitkopie, *Duplicate* (`⌥⇧⌘S`), `PasteboardBridge` (*Copy as Markdown*, *Paste as Markdown*, *Copy as Rich Text (HTML/RTF)*, Bild-Paste → `Attachments/<UUID>.png`).
  - Erweiterbare `DocumentExportAdapter`/`DocumentImportAdapter`-Protokolle + `PandocExportAdapter`-Grundgerüst in `DocumentIO` bereits vorbereitet.
- [x] **V1.0 App-Icon („Wublitz-Suite“, `feat/app-icon`):** Programmatischer Swift/CoreGraphics-Master-Generator (`Scripts/generate_app_icon.swift`, 1024×1024 px), alle macOS-Auflösungen via `sips` & `iconutil`-Validierung in `Sources/AntiMarkApp/Assets.xcassets/AppIcon.appiconset`, Integration in `project.yml` (`ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon`) und wiederverwendbares Design-System in `DESIGN.md`.

## Nächste Arbeitsschritte (V1.1 – Pandoc Import/Export)
1. **Anforderungen für Pandoc Import/Export klären:** Gewünschte Ziel-/Quellformate (z. B. DOCX, PDF, RTF, HTML), PDF-Engine-Entscheidung (natives `WKWebView.createPDF` vs. Pandoc/LaTeX/Typst), `--extract-media` nach `Attachments/` beim Import, optionales `--reference-doc` für DOCX-Styling und Apple-Notes-Pre-Processing (`![PDF](...)`).
2. **Feature-Branch `feat/pandoc-import-export`:** Ausbau von `PandocExportAdapter` & neuem `PandocImportAdapter` in `DocumentIO` inkl. Regressionstests (mit realem `pandoc` oder Mock-Skript im Test-Harness).
3. **UI-Integration & optionaler Release-Build:** *File → Import…* / *File → Export…* (async mit Fortschrittsanzeige, nicht-blockierend auf MainActor) sowie optionales Deployment als Release-Build nach `/Applications/AntiMark.app`.

## Offene Fragen / Vorbereitung nächste Session
- Auswahl der Ziel-/Quellformate für V1.1 (DOCX, PDF, RTF, HTML, …)
- PDF-Export nativ über `WKWebView` (zero dependency, 1:1 wie Vorschau) oder über Pandoc-Engine (`typst` / LaTeX)?
- Medien-Extraktion bei DOCX-Import (`--extract-media` → `Attachments/`) & optionales Word-Template (`--reference-doc`)?
