# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `main` (V1.5.0 **formal abgenommen** & getaggt als `v1.5.0`; Merge-Commit `c3ce3d3` + Abnahme-/Aufwandsschätzungs-Commit)
- **App-Version in `Info.plist`:** `1.5.0` (Build `6`, Copyright `© 2026 Kilian Golm`; Release-Build installiert unter `/Applications/AntiMark.app`)
- **Build- / Teststatus:**
  - `./scripts/verify.sh`: **GRÜN** (0 eigene Warnings/Errors)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`CoreMarkdownTests` 28/28 inkl. V15-H1 Best Practices EN/DE & V15-L1 AppLocale; `DocumentIOTests` 24/24)
  - `xcodebuild test`: **GRÜN** (`AntiMarkTests` 26/26 inkl. V15-L1 `.strings`-Parität, V15-L2 Bilingual `FileMenuOrganizer`, V15-A1 About-Box & V15-D1 SVG/Portability; `AntiMarkUITests` 2/2 inkl. Dual-Locale EN & DE `V15-L3`)
  - **Gesamt:** 80/80 automatisierte Tests grün

## Abgeschlossene Meilensteine
- [x] **V1.0 MVP + App-Icon + Verification-Harness (`b57175e`, formal abgenommen)**
- [x] **V1.1 Pandoc Import/Export, Native PDF & E2E-Hardening (`v1.1.0` / `fcc66ba`, formal abgenommen)**
- [x] **V1.2 Apple-Pages-Bridge & macOS-Schriftnormalisierung (`v1.2.0` / `7c92b7c` + Pages-16-Hardening `f50d16d` / `90d5dd2`, formal abgenommen)**
- [x] **V1.3 Agentic-Steuerungsformate, Search & Replace / Cleanup & In-App-Hilfe (`v1.3.0` / `63396d6`, formal abgenommen)**
- [x] **V1.4 Agentic-Workflow-Polish, Bundle-Vorschau, Export-Voreinstellungen & erweitertes Cleanup (`841468b`)**
- [x] **V1.5 Best Practices Guide, About-Box, Deutsche Lokalisierung, Portabilität & Marken-Leitplanken (`v1.5.0` / `c3ce3d3`, formal abgenommen am 05.12.2026):**
  - `SPEC.md` (Abschnitt 7), `DECISIONS.md` (ADR-012) & `README.md` aktualisiert.
  - **Best Practices & Zweisprachige Offline-Hilfe (`CoreMarkdown`):** Neues Kapitel *Best Practices* (5 praxisnahe Workflows) + vollständige deutsche Übersetzung aller 6 Hilfe-Kapitel inkl. 10 Regex-Rezepte & *Vorschau.app*-Hinweis (`HelpContentCatalog` + `AppLocale`).
  - **Deutsche Lokalisierung & About-Box (`AntiMarkApp` & `DocumentIO`):** `en.lproj`/`de.lproj` (`Localizable.strings` + `InfoPlist.strings`), `L10n`, sprachneutraler `FileMenuOrganizer`, lokalisierte `AdapterError`/`YAMLFrontmatterDiagnostic`-Meldungen sowie natives About-Fenster (`© 2026 Kilian Golm`, Version `1.5.0 (Build 6)`, englische Tagline *„A lean, native Markdown editor built for agentic workflows.“*).
  - **Portabilität & Marken-Assets:** `docs/PORTABILITY.md`, `docs/design/BRAND_ASSETS_GUIDE.md` sowie 4 `XMLParser`-validierte Wublitz-SVG-Referenzbausteine (`docs/design/*.svg`).
  - **Tests & Aufwandsabschätzung:** Komplette Vorab-Testmatrix **V15-H1**, **V15-L1–L3** (inkl. Dual-Locale-UI-Tests in Englisch & Deutsch), **V15-A1** und **V15-D1** grün in `./scripts/verify.sh`.

## Nächste Arbeitsschritte
1. **Vorläufiger Abschluss der V1.x-Linie erreicht (`v1.5.0`):** Alle V1.0–V1.5-Meilensteine sind formal abgenommen und als Release `1.5.0` (Build `6`) unter `/Applications/AntiMark.app` installiert.
2. **Optionale Folge-Ausbaustufen (bei Bedarf):** Cross-Platform-Portierung entlang `docs/PORTABILITY.md` oder weitere Wublitz-Suite-Apps anhand `docs/design/BRAND_ASSETS_GUIDE.md`.

## Offene Fragen / Blocker
- Keine – V1.5.0 ist formal abgenommen und als `v1.5.0` auf `main` getaggt.
