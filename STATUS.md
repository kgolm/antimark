# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `main` (V1.1 formal abgenommen – bereit für **V1.2**)
- **Installiertes Release-Build:** `/Applications/AntiMark.app` (V1.1, signaturgeprüft via `codesign --verify --deep --strict`)
- **Build- / Teststatus:**
  - `./scripts/verify.sh`: **GRÜN** (0 eigene Warnings/Errors)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`CoreMarkdownTests` 17/17, `DocumentIOTests` 13/13)
  - `xcodebuild test`: **GRÜN** (`AntiMarkTests` 16/16 inkl. 8-Punkt-E2E-Export/Import-Systemtest-Matrix, `AntiMarkUITests` 1/1)
  - **Gesamt:** 47/47 automatisierte Tests grün

## Abgeschlossene Meilensteine
- [x] **V1.0 MVP + App-Icon + Verification-Harness (`b57175e`, formal abgenommen):**
  - Modulare 3-Schichten-Architektur (`CoreMarkdown`, `DocumentIO`, `AntiMarkApp`), Two-Pane-UI, Apple-Notizen-Shortcuts & `PasteboardBridge`, `FileMenuOrganizer`, Wublitz-Suite AppIcon (`DESIGN.md`), `scripts/verify.sh`, `.githooks/pre-commit`, `DECISIONS.md`.
- [x] **V1.1 Pandoc Import/Export, Native PDF & E2E-Hardening (`b2075d6`, formal abgenommen):**
  - Export: Natives PDF (`WKWebView.createPDF`, 1:1-Vorschau, standardkonforme `file://`-Anhangslinks), DOCX (`--reference-doc`, `file://`-Links), Self-Contained HTML (eingebettete Bilder, portable relative `Attachments/`-Links), RTF (`file://`-Links) – alle 4 Formate mit `Copy Attachments folder`-Option im `NSSavePanel`.
  - Import: DOCX, HTML, RTF via `PandocImportAdapter` (`-t gfm --wrap=none`, Raw-HTML-`<img>`-Konvertierung, `/var`↔`/private/var`-sichere `Attachments/`-Normalisierung) sowie PDF-Rohtext via `PDFKitImportAdapter` (bewusst ohne Bildextraktion).
  - Qualitätssicherung: Permanente 8-Punkt-Real-Artefakt-E2E-Systemtest-Matrix in `AntiMarkTests` + verankerter E2E-Systemtest-Standard in `GEMINI.md`; vollständige Format-/macOS-Sandbox-Dokumentation in `README.md`, `DECISIONS.md` und `SPEC.md`.

## Nächste Arbeitsschritte (V1.2 Vorbereitung)
1. **Scope für V1.2 definieren:** Auf Basis von Kilians Prioritäten neuen Feature-Branch für V1.2 anlegen und `SPEC.md` erweitern.
2. **Vorgemerkte Ideen / spätere Verbesserungen (Backlog):**
   - Optionaler dezenter UI-Hinweis beim PDF-Export, wenn lokale `Attachments/` enthalten sind (Apple-*Vorschau.app*-Sandbox-Verhalten).
   - Eintrag für künftige App-Hilfe / Benutzer-Doku zu Export-Formaten, Portabilität (HTML vs. PDF/DOCX/RTF) und *Vorschau.app*-Sandbox.
   - *(Bewusst NICHT geplant: PDF-Bildextraktion beim Import.)*

## Offene Fragen / Blocker
- Keine – bereit für den Start von **V1.2**.
