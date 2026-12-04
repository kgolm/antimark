# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `main` (V1.3 formal abgenommen, Basis-Commits `1525aa7` / `90d5dd2`, Tag `v1.3.0` – bereit für **V1.4 / Lokalisierung**)
- **Installiertes Release-Build:** `/Applications/AntiMark.app` (Version `1.3.0`, Build `4`, inkl. Regex-Rezepttabelle in der In-App-Hilfe & Pages-16-Kaltstart-Fix, signaturgeprüft via `codesign --verify --deep --strict`)
- **Build- / Teststatus:**
  - `./scripts/verify.sh`: **GRÜN** (0 eigene Warnings/Errors)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`CoreMarkdownTests` 22/22 inkl. V13-A1, V13-A2, V13-S1, V13-S2 & V13-H1 inkl. aller 10 Regex-Rezepte; `DocumentIOTests` 21/21 inkl. T1–T3, F1–F3, Pages-16-Kaltstart/Readiness, V13-A3 & V13-S3)
  - `xcodebuild test`: **GRÜN** (`AntiMarkTests` 19/19 inkl. V1.1-E2E-Matrix, Live-Pages-E2E T4–T7, V13-A4 & V13-S4; `AntiMarkUITests` 1/1 inkl. V13-H2 Help-Window & `⌘F`-Smoke)
  - **Gesamt:** 63/63 automatisierte Tests grün

## Abgeschlossene Meilensteine
- [x] **V1.0 MVP + App-Icon + Verification-Harness (`b57175e`, formal abgenommen):**
  - Modulare 3-Schichten-Architektur (`CoreMarkdown`, `DocumentIO`, `AntiMarkApp`), Two-Pane-UI, Apple-Notizen-Shortcuts & `PasteboardBridge`, `FileMenuOrganizer`, Wublitz-Suite AppIcon (`DESIGN.md`), `scripts/verify.sh`, `.githooks/pre-commit`, `DECISIONS.md`.
- [x] **V1.1 Pandoc Import/Export, Native PDF & E2E-Hardening (`v1.1.0` / `fcc66ba`, formal abgenommen):**
  - Export/Import für PDF, DOCX, Self-Contained HTML und RTF + PDFKit-Rohtext, permanente 8-Punkt-E2E-Systemtest-Matrix, verbindliche 3-Ebenen-Teststrategie & Vorab-Testmatrix in `AGENTS.md` / `GEMINI.md` (`2d70a8b`, `72e3b99`).
- [x] **V1.2 Apple-Pages-Bridge & macOS-Schriftnormalisierung (`v1.2.0` / `7c92b7c` + Pages-16-Hardening `f50d16d` / `90d5dd2`, formal abgenommen):**
  - `DocumentFormat.pages`, `PagesLocator` (Pages 16 & Pages 14), `PagesFileValidator`, `OSAScriptRunner` (30 s Timeout, `argv`-Pfadübergabe, TCC-`-1743`), `DocxMacOSFontNormalizer`, Pages-16-Readiness-Gate, Warnfenster-Cleanup sowie kaltstartfestes Matching per eindeutigem Staging-Stamm (`antimark-staging-<UUID>`) bzw. kanonischem Dateipfad (`inCanonicalPosix`).
- [x] **V1.3 Agentic-Steuerungsformate, Search & Replace / Cleanup & In-App-Hilfe (`1525aa7` + `90d5dd2`, Tag `v1.3.0`, formal abgenommen):**
  - `SPEC.md` (Abschnitt 5), `DECISIONS.md` (ADR-010) & `README.md` aktualisiert; `.mdc` und `.prompt` registriert.
  - `CoreMarkdown`: `YAMLFrontmatterParser` (Extraktion + rein lesender Linter + Preview/PDF-Metadaten-Karte), `XMLPromptBlockSupport` (5 Presets + Custom Tag `⌃⌘X`, zeilentreues Container-Rendering mit Innen-Markdown & HTML-Security-Denylist), `MarkdownSearchEngine` (Plain + Regex inkl. `$1`), `TextToMarkdownCleaner` (`⌃⇧⌘M`, zonenbewusst & idempotent) und `HelpContentCatalog` (100 % offline, Englisch, inkl. 10 getesteter Markdown-Regex-Rezepte).
  - `DocumentIO`: `AgentContextBundleBuilder` & `AgentContextBundleParser` (`<documents><document path="...">...</document></documents>` mit `CDATA`-Splitting, relativen Pfaden ohne Home-Leak und `.git`/Binär-Filter).
  - `AntiMarkApp`: Inline-Such-/Ersetzen-Leiste (`⌘F` / `⌥⌘F` / `⌘G` / `⇧⌘G` / `Esc`) mit atomarem `⌘Z`-Undo, Statusleisten-Popover für Frontmatter-Hinweise, PDF-Export-Hinweis zur *Preview.app*-Sandbox bei lokalen `Attachments/` sowie nicht-modales Offline-Hilfefenster (`⌘?`).
  - Tests: Komplette Vorab-Testmatrix **V13-A1–A4**, **V13-S1–S4** und **V13-H1–H2** implementiert und grün in `./scripts/verify.sh`.

## Nächste Arbeitsschritte (V1.4 / Ausbaustufen)
1. **Gesammelte deutsche Lokalisierung** der App-UI und In-App-Hilfe (sobald der gewünschte Funktionsumfang feststeht).
2. **Scope für V1.4** nach Kilians Vorgabe definieren (`SPEC.md` & Vorab-Testmatrix vor Code-Beginn).

## Offene Fragen / Blocker
- Keine – **V1.3** ist formal abgeschlossen und als `v1.3.0` getaggt.
