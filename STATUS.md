# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `main` (nach Merge von `feat/apple-pages-bridge` – Version **1.2**)
- **Build- / Teststatus:**
  - `./scripts/verify.sh`: **GRÜN** (0 eigene Warnings/Errors)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`CoreMarkdownTests` 17/17, `DocumentIOTests` 16/16 inkl. Pages-Unit-/Mock-Tests T1–T3)
  - `xcodebuild test`: **GRÜN** (`AntiMarkTests` 17/17 inkl. 8-Punkt-V1.1-E2E-Matrix & Live-Apple-Pages-E2E-Matrix T4–T7, `AntiMarkUITests` 1/1)
  - **Gesamt:** 51/51 automatisierte Tests grün

## Abgeschlossene Meilensteine
- [x] **V1.0 MVP + App-Icon + Verification-Harness (`b57175e`, formal abgenommen):**
  - Modulare 3-Schichten-Architektur (`CoreMarkdown`, `DocumentIO`, `AntiMarkApp`), Two-Pane-UI, Apple-Notizen-Shortcuts & `PasteboardBridge`, `FileMenuOrganizer`, Wublitz-Suite AppIcon (`DESIGN.md`), `scripts/verify.sh`, `.githooks/pre-commit`, `DECISIONS.md`.
- [x] **V1.1 Pandoc Import/Export, Native PDF & E2E-Hardening (`v1.1.0` / `fcc66ba`, formal abgenommen):**
  - Export/Import für PDF, DOCX, Self-Contained HTML und RTF + PDFKit-Rohtext, permanente 8-Punkt-E2E-Systemtest-Matrix, verbindliche Teststrategie in `GEMINI.md` (`2d70a8b`).
- [x] **V1.2 Apple-Pages-Bridge (`feat/apple-pages-bridge`):**
  - `SPEC.md` (Abschnitt 4) & `DECISIONS.md` (ADR-009) sowie `README.md` aktualisiert.
  - `DocumentIO`: `DocumentFormat.pages`, `PagesLocator` (Pages 16 Creator Studio `com.apple.Pages` & Pages 14 `com.apple.iWork.Pages`), `PagesFileValidator` (defekte & passwortgeschützte `.pages`-Container), `OSAScriptRunner` (30 s Timeout mit `SIGTERM`/`SIGKILL`, `argv`-Pfadübergabe, TCC-`-1743`-Erkennung), `PagesExportAdapter` (`MD → DOCX → .pages` inkl. `--reference-doc`, `Copy Attachments folder`, `linkBaseDirectoryURL`) & `PagesImportAdapter` (`.pages → DOCX → MD` inkl. `Attachments/`-Extraktion).
  - Pages-16-Kompatibilität: `(POSIX file ...) as alias` außerhalb des `tell`-Blocks (Sandbox-Read-Token), Dokument-ID-Diff statt defektem `open`-Rückgabewert, sauberes `quit` nur wenn Pages vorher nicht lief und keine fremden Dokumente offen sind.
  - `AntiMarkApp`: `NSAppleEventsUsageDescription` & Version `1.2.0` in `Info.plist`, Menüpunkt *File → Export → Apple Pages (.pages)…*, `.pages` in *File → Import…* (`⇧⌘I`), Hinweisdialoge für fehlendes Pages / Pandoc sowie TCC-`-1743` mit Direkt-Button zu *Systemeinstellungen → Datenschutz & Sicherheit → Automation*.
  - Tests: Vollständige Vorab-Testmatrix **T1–T7** implementiert und grün in `./scripts/verify.sh`.

## Nächste Arbeitsschritte
1. **Release-Build V1.2 & manuelle Abnahme:** Auf Wunsch Release-Build (`1.2.0`) nach `/Applications/AntiMark.app` deployen und `.pages`-Im-/Export manuell abnehmen.
2. **Vorgemerkte Ideen / spätere Verbesserungen (Backlog):**
   - Optionaler dezenter UI-Hinweis beim PDF-Export, wenn lokale `Attachments/` enthalten sind (Apple-*Vorschau.app*-Sandbox-Verhalten).
   - Eintrag für künftige App-Hilfe / Benutzer-Doku zu Export-Formaten, Portabilität (HTML vs. PDF/DOCX/Pages/RTF) und *Vorschau.app*-Sandbox.

## Offene Fragen / Blocker
- Keine.
