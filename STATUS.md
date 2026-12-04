# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `main` (inkl. gemergtem `feat/v1.3-agentic-and-search` – bereit für manuelle Abnahme & Tagging von **V1.3**)
- **App-Version in `Info.plist`:** `1.3.0` (Build `4`; `/Applications/AntiMark.app` wird nach formaler V1.3-Abnahme aktualisiert)
- **Build- / Teststatus:**
  - `./scripts/verify.sh`: **GRÜN** (0 eigene Warnings/Errors)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`CoreMarkdownTests` 22/22 inkl. V13-A1, V13-A2, V13-S1, V13-S2, V13-H1; `DocumentIOTests` 21/21 inkl. T1–T3, F1–F3, Pages-16-Readiness, V13-A3, V13-S3)
  - `xcodebuild test`: **GRÜN** (`AntiMarkTests` 19/19 inkl. V1.1-E2E-Matrix, Live-Pages-E2E T4–T7, V13-A4 & V13-S4; `AntiMarkUITests` 1/1 inkl. V13-H2 Help-Window & `⌘F`-Smoke)
  - **Gesamt:** 63/63 automatisierte Tests grün

## Abgeschlossene Meilensteine
- [x] **V1.0 MVP + App-Icon + Verification-Harness (`b57175e`, formal abgenommen)**
- [x] **V1.1 Pandoc Import/Export, Native PDF & E2E-Hardening (`v1.1.0` / `fcc66ba`, formal abgenommen)**
- [x] **V1.2 Apple-Pages-Bridge, macOS-Schriftnormalisierung & Pages-16-Readiness-Fix (`v1.2.0` + `f50d16d`, formal abgenommen)**
- [x] **V1.3 Agentic-Steuerungsformate, Search & Replace / Cleanup & In-App-Hilfe (implementiert & verifiziert, bereit zur Abnahme):**
  - `SPEC.md` (Abschnitt 5), `DECISIONS.md` (ADR-010) & `README.md` aktualisiert; `.mdc` und `.prompt` registriert.
  - `CoreMarkdown`: `YAMLFrontmatterParser` (Extraktion + lesender Linter + Preview/PDF-Karte), `XMLPromptBlockSupport` (5 Presets + Custom Tag `⌃⌘X`, zeilentreues Container-Rendering mit Innen-Markdown & HTML-Security-Denylist), `MarkdownSearchEngine` (Plain + Regex inkl. `$1`), `TextToMarkdownCleaner` (`⌃⇧⌘M`, zonenbewusst & idempotent) und `HelpContentCatalog` (100 % offline, Englisch).
  - `DocumentIO`: `AgentContextBundleBuilder` & `AgentContextBundleParser` (`<documents><document path="...">...</document></documents>` mit `CDATA`-Splitting, relativen Pfaden ohne Home-Leak und `.git`/Binär-Filter).
  - `AntiMarkApp`: Inline-Such-/Ersetzen-Leiste (`⌘F` / `⌥⌘F` / `⌘G` / `⇧⌘G` / `Esc`) mit atomarem `⌘Z`-Undo, Statusleisten-Popover für Frontmatter-Hinweise, PDF-Export-Hinweis zur *Preview.app*-Sandbox bei lokalen `Attachments/` sowie nicht-modales Offline-Hilfefenster (`⌘?`).
  - Tests: Komplette Vorab-Testmatrix **V13-A1–A4**, **V13-S1–S4** und **V13-H1–H2** implementiert und grün in `./scripts/verify.sh`.

## Nächste Arbeitsschritte
1. **Manuelle Abnahme von V1.3 durch Kilian:** Nach Freigabe Release-Tag `v1.3.0` setzen und `/Applications/AntiMark.app` neu bauen & signaturprüfen.
2. **Spätere Ausbaustufen (Backlog):**
   - Gesammelte deutsche Lokalisierung der gesamten App-UI und In-App-Hilfe (`Localizable.xcstrings` + lokalisierter `HelpContentCatalog`).

## Offene Fragen / Blocker
- Keine – bereit für die manuelle V1.3-Abnahme.
