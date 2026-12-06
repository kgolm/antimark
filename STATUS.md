# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `main` (inkl. gemergtem `feat/v1.6-fold-sections-and-xml` – bereit für manuelle Abnahme & Tagging von **V1.6.0**)
- **App-Version in `Info.plist`:** `1.6.0` (Build `7`, Copyright `© 2026 Kilian Golm`; Release-Build installiert unter `/Applications/AntiMark.app`)
- **Build- / Teststatus:**
  - `./scripts/verify.sh`: **GRÜN** (0 eigene Warnings/Errors)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`CoreMarkdownTests` 31/31 inkl. V16-F1/F2/H1; `DocumentIOTests` 24/24)
  - `xcodebuild test`: **GRÜN** (`AntiMarkTests` 28/28 inkl. V16-E1 TextKit-1-Folding/Auto-Reveal & V16-P1 Preview/Export-Vollständigkeit; `AntiMarkUITests` 2/2 inkl. Dual-Locale EN & DE `V16-U1`)
  - **Gesamt:** 85/85 automatisierte Tests grün

## Abgeschlossene Meilensteine
- [x] **V1.0 MVP + App-Icon + Verification-Harness (`b57175e`, formal abgenommen)**
- [x] **V1.1 Pandoc Import/Export, Native PDF & E2E-Hardening (`v1.1.0` / `fcc66ba`, formal abgenommen)**
- [x] **V1.2 Apple-Pages-Bridge & macOS-Schriftnormalisierung (`v1.2.0` / `7c92b7c` + Pages-16-Hardening `f50d16d` / `90d5dd2`, formal abgenommen)**
- [x] **V1.3 Agentic-Steuerungsformate, Search & Replace / Cleanup & In-App-Hilfe (`v1.3.0` / `63396d6`, formal abgenommen)**
- [x] **V1.4 Agentic-Workflow-Polish, Bundle-Vorschau, Export-Voreinstellungen & erweitertes Cleanup (`841468b`)**
- [x] **V1.5 Best Practices Guide, About-Box, Deutsche Lokalisierung, Portabilität & Marken-Leitplanken (`v1.5.0` / `7834cff`, formal abgenommen am 05.12.2026)**
- [x] **V1.6 Collapse / Expand für Überschriften & XML-Prompt-Tags (implementiert & verifiziert, bereit zur Abnahme):**
  - `SPEC.md` (Abschnitt 8), `DECISIONS.md` (ADR-013), `README.md` & `docs/PORTABILITY.md` aktualisiert.
  - **Core & Preview (`CoreMarkdown`):** Neuer OS-unabhängiger `MarkdownFoldAnalyzer` (H1–H6 inkl. Verschachtelung & XML-Grenzen, mehrzeilige gepaarte XML-Blöcke, YAML-/Code-Fence-Schutz, Edit-Remapping & Auto-Reveal) sowie bidirektionales `.preview`-Folding in `MarkdownHTMLRenderer` unter Erhalt exakter `data-line`-Anker und Checkbox-Indizes (streng ignoriert in `.printPDF`, `.clipboard` und allen Exporten).
  - **Editor & Menüs (`AntiMarkApp`):** Verlustfreies TextKit-1-Folding (`NSLayoutManagerDelegate`, 0 Byte Textmutation, kein Dirty-State, 0 Undo-Einträge), Apple-Notizen-Klapp-Pfeile (`▸`/`▾`) + `⋯`-Indikator im linken Margin, Statusleisten-Badge (`1 eingeklappt` / `1 folded`), Auto-Reveal bei Suche (`⌘G`), Ersetzen, YAML-Diagnose-Sprung & partiellen Edits sowie lokalisiertes Menü *Darstellung → Einklappen* (*View → Folding*) mit `⌃⌥F`, `⌥⌘←`, `⌥⌘→`, `⌥⇧⌘←`, `⌥⇧⌘→`.
  - **Hilfe & Tests:** Zweisprachige Hilfe (EN/DE) ergänzt; komplette Vorab-Testmatrix **V16-F1–F2**, **V16-E1**, **V16-P1**, **V16-U1** und **V16-H1** grün in `./scripts/verify.sh`.

## Nächste Arbeitsschritte
1. **Manuelle Abnahme von V1.6 durch Kilian:** Prüfen von Überschriften- & XML-Folding in Editor + Live-Vorschau (Gutter-Klick, Shortcuts, Suche/Auto-Reveal, vollständiger Export) in `/Applications/AntiMark.app`; nach Freigabe Release-Tag `v1.6.0` auf `main` setzen.

## Offene Fragen / Blocker
- Keine – bereit für die manuelle V1.6-Abnahme.
