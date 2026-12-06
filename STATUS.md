# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `main` (V1.6.0 **formal abgenommen** & getaggt als `v1.6.0`; Merge `ef83aa5` + Overlay-/Clamping-Polish `7fef2d4`)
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
- [x] **V1.6 Collapse / Expand für Überschriften & XML-Prompt-Tags (`v1.6.0` / `7fef2d4`, formal abgenommen am 06.12.2026):**
  - `SPEC.md` (Abschnitt 8), `DECISIONS.md` (ADR-013), `README.md` & `docs/PORTABILITY.md` aktualisiert.
  - **Core & Preview (`CoreMarkdown`):** Neuer OS-unabhängiger `MarkdownFoldAnalyzer` (H1–H6 inkl. Verschachtelung & XML-Grenzen, mehrzeilige gepaarte XML-Blöcke, YAML-/Code-Fence-Schutz, Edit-Remapping & Auto-Reveal) sowie bidirektionales `.preview`-Folding in `MarkdownHTMLRenderer` unter Erhalt exakter `data-line`-Anker und Checkbox-Indizes (streng ignoriert in `.printPDF`, `.clipboard` und allen Exporten).
  - **Editor & Menüs (`AntiMarkApp`):** Verlustfreies TextKit-1-Folding (`FoldLayoutManagerDelegate`, 0 Byte Textmutation, kein Dirty-State, 0 Undo-Einträge), permanente Apple-Notizen-Chevrons (`⌄`/`›`) über die oberste `FoldIndicatorOverlayView` + am rechten Fensterrand geclamptes, klickbares `⋯`-Badge, Statusleisten-Badge (`1 eingeklappt` / `1 folded`), Auto-Reveal bei Suche (`⌘G`), Ersetzen, YAML-Diagnose-Sprung & partiellen Edits sowie lokalisiertes Menü *Darstellung → Einklappen* (*View → Folding*) mit `⌃⌥F`, `⌥⌘←`, `⌥⌘→`, `⌥⇧⌘←`, `⌥⇧⌘→`.
  - **Hilfe & Tests:** Zweisprachige Hilfe (EN/DE) ergänzt; komplette Vorab-Testmatrix **V16-F1–F2**, **V16-E1** (inkl. Overlay- & Full-Width-Ellipsis-Clamping-Regression), **V16-P1**, **V16-U1** und **V16-H1** grün in `./scripts/verify.sh`.

## Nächste Arbeitsschritte
1. **V1.6.0 formal abgenommen & getaggt (`v1.6.0`):** Alle Meilensteine V1.0–V1.6 sind abgenommen und als Release `1.6.0` (Build `7`) unter `/Applications/AntiMark.app` installiert.
2. **Optionale Folge-Ausbaustufen (bei Bedarf):** Cross-Platform-Portierung entlang `docs/PORTABILITY.md` oder weitere Wublitz-Suite-Apps anhand `docs/design/BRAND_ASSETS_GUIDE.md`.

## Offene Fragen / Blocker
- Keine – V1.6.0 ist formal abgenommen und als `v1.6.0` auf `main` getaggt.
