# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `main` (nach Merge von `fix/v1.2-macos-export-fonts` – Version **1.2.0** inkl. macOS-Schriftnormalisierung)
- **Build- / Teststatus:**
  - `./scripts/verify.sh`: **GRÜN** (0 eigene Warnings/Errors)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`CoreMarkdownTests` 17/17, `DocumentIOTests` 18/18 inkl. T1–T3 & F1–F3)
  - `xcodebuild test`: **GRÜN** (`AntiMarkTests` 17/17 inkl. 8-Punkt-V1.1-E2E-Matrix, Live-Pages-E2E-Matrix T4–T7 & Font-E2E F4–F5, `AntiMarkUITests` 1/1)
  - **Gesamt:** 53/53 automatisierte Tests grün

## Abgeschlossene Meilensteine
- [x] **V1.0 MVP + App-Icon + Verification-Harness (`b57175e`, formal abgenommen):**
  - Modulare 3-Schichten-Architektur (`CoreMarkdown`, `DocumentIO`, `AntiMarkApp`), Two-Pane-UI, Apple-Notizen-Shortcuts & `PasteboardBridge`, `FileMenuOrganizer`, Wublitz-Suite AppIcon (`DESIGN.md`), `scripts/verify.sh`, `.githooks/pre-commit`, `DECISIONS.md`.
- [x] **V1.1 Pandoc Import/Export, Native PDF & E2E-Hardening (`v1.1.0` / `fcc66ba`, formal abgenommen):**
  - Export/Import für PDF, DOCX, Self-Contained HTML und RTF + PDFKit-Rohtext, permanente 8-Punkt-E2E-Systemtest-Matrix, verbindliche Teststrategie in `GEMINI.md` (`2d70a8b`).
- [x] **V1.2 Apple-Pages-Bridge (`feat/apple-pages-bridge`):**
  - `SPEC.md` (Abschnitt 4) & `DECISIONS.md` (ADR-009) sowie `README.md` aktualisiert.
  - `DocumentIO`: `DocumentFormat.pages`, `PagesLocator` (Pages 16 Creator Studio `com.apple.Pages` & Pages 14 `com.apple.iWork.Pages`), `PagesFileValidator`, `OSAScriptRunner` (30 s Timeout, `argv`-Pfadübergabe, TCC-`-1743`), `PagesExportAdapter`, `PagesImportAdapter` sowie `DocxMacOSFontNormalizer` (`Aptos`/`Aptos Display`/`Calibri` → `Helvetica Neue`, `Consolas` → `Menlo`, `Cambria` → `Georgia` bei Standard-DOCX/Pages-Exporten ohne `--reference-doc`).
  - Tests: Vollständige Vorab-Testmatrizen **T1–T7** und **F1–F5** implementiert und grün in `./scripts/verify.sh`.

## Nächste Arbeitsschritte
1. **Manuelle Abnahme V1.2:** Aktualisiertes Release-Build (`1.2.0` in `/Applications/AntiMark.app`) ohne „Fehlende Schriften“-Warnung in Apple Pages verifizieren und V1.2 abnehmen.
2. **Vorgemerkte Ideen / spätere Verbesserungen (Backlog für V1.3+):**
   - Search & Replace inkl. Text → Markdown-Element-Ersetzung (für Re-Imports aus Word/Pages).
   - Optionaler dezenter UI-Hinweis beim PDF-Export, wenn lokale `Attachments/` enthalten sind (Apple-*Vorschau.app*-Sandbox-Verhalten).
   - Eintrag für künftige App-Hilfe / Benutzer-Doku zu Export-Formaten, Portabilität (HTML vs. PDF/DOCX/Pages/RTF) und *Vorschau.app*-Sandbox.

## Offene Fragen / Blocker
- Keine.
