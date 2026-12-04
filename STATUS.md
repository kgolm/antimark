# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `main` (inkl. gemergtem `feat/v1.4-agentic-workflow-polish` – bereit für manuelle Abnahme & Tagging von **V1.4**)
- **App-Version in `Info.plist`:** `1.4.0` (Build `5`; Release-Build installiert unter `/Applications/AntiMark.app`)
- **Build- / Teststatus:**
  - `./scripts/verify.sh`: **GRÜN** (0 eigene Warnings/Errors)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`CoreMarkdownTests` 26/26 inkl. V14-P1, V14-P2, V14-C1, V14-H1; `DocumentIOTests` 24/24 inkl. V14-B1, V14-E1, V14-C2)
  - `xcodebuild test`: **GRÜN** (`AntiMarkTests` 22/22 inkl. V14-B2, V14-E2, V14-P1-Undo; `AntiMarkUITests` 1/1 inkl. `Agent`-Menü, Insert YAML Frontmatter + `⌘Z` & Help-Window)
  - **Gesamt:** 73/73 automatisierte Tests grün

## Abgeschlossene Meilensteine
- [x] **V1.0 MVP + App-Icon + Verification-Harness (`b57175e`, formal abgenommen)**
- [x] **V1.1 Pandoc Import/Export, Native PDF & E2E-Hardening (`v1.1.0` / `fcc66ba`, formal abgenommen)**
- [x] **V1.2 Apple-Pages-Bridge & macOS-Schriftnormalisierung (`v1.2.0` / `7c92b7c` + Pages-16-Hardening `f50d16d` / `90d5dd2`, formal abgenommen)**
- [x] **V1.3 Agentic-Steuerungsformate, Search & Replace / Cleanup & In-App-Hilfe (`v1.3.0` / `63396d6`, formal abgenommen)**
- [x] **V1.4 Agentic-Workflow-Polish, Bundle-Vorschau, Export-Voreinstellungen & erweitertes Cleanup (implementiert & verifiziert, bereit zur Abnahme):**
  - `SPEC.md` (Abschnitt 6), `DECISIONS.md` (ADR-011) & `README.md` aktualisiert.
  - `CoreMarkdown`: `AgenticSnippetTemplates` (*Insert YAML Frontmatter* `⌃⌥⌘Y` idempotent, *Structured Agent Prompt*, *Pre-Code Test Matrix*, *Agent Skill / Rule Skeleton*), erweitertes `TextToMarkdownCleaner` (`>= 3` Leerzeilen → 1 Leerzeile + sicheres Pandoc-Backslash-Unescaping außerhalb aller geschützten Zonen) sowie aktualisierter englischer `HelpContentCatalog`.
  - `DocumentIO`: `AgentContextBundleStats` (Dateizahlen, relative `skippedItems`, Zeichen/UTF-8-Bytes & Token-Schätzung `ceil(chars/4)`) und `ExportPreferencesStore` (getrennt pro Format inkl. automatischem Stale-`--reference-doc`-Fallback).
  - `AntiMarkApp`: Eigenes Top-Level-Menü **`Agent`**, interaktive **Agent Context Bundle Preview** vor *Save as XML…* / *Copy XML*, kurzlebiges Statusleisten-Feedback nach `⌃⌥⌘C` sowie Vorbelegung + Fallback-Hinweis im `ExportAccessoryController`.
  - Tests: Komplette Vorab-Testmatrix **V14-P1–P2**, **V14-B1–B2**, **V14-E1–E2**, **V14-C1–C2** und **V14-H1** implementiert und grün in `./scripts/verify.sh`.

## Nächste Arbeitsschritte
1. **Manuelle Abnahme von V1.4 durch Kilian:** Nach Freigabe Release-Tag `v1.4.0` auf `main` setzen.
2. **V1.5 – Gesammelte deutsche Lokalisierung:** Vollständige deutsche Lokalisierung aller UI-Elemente, Dialoge und In-App-Hilfetexte (`Localizable.xcstrings` + lokalisierter `HelpContentCatalog`).

## Offene Fragen / Blocker
- Keine – bereit für die manuelle V1.4-Abnahme.
