# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `main` (nach Merge von `fix/v1.1-export-import-e2e` – V1.1 Export/Import-Bugfixes & E2E-Systemtest-Matrix)
- **Build- / Teststatus:**
  - `./scripts/verify.sh`: **GRÜN** (0 eigene Warnings/Errors)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`CoreMarkdownTests` 17/17, `DocumentIOTests` 13/13)
  - `xcodebuild test`: **GRÜN** (`AntiMarkTests` 16/16 inkl. 8-Punkt-E2E-Export/Import-Systemtest-Matrix, `AntiMarkUITests` 1/1)
  - **Gesamt:** 47/47 automatisierte Tests grün

## Abgeschlossene Aufgaben
- [x] **V1.0 MVP + App-Icon + Verification-Harness (`b57175e`):**
  - Modulare 3-Schichten-Architektur (`CoreMarkdown`, `DocumentIO`, `AntiMarkApp`), Two-Pane-UI, Apple-Notizen-Shortcuts & `PasteboardBridge`, `FileMenuOrganizer`, Wublitz-Suite AppIcon (`DESIGN.md`), `scripts/verify.sh`, `.githooks/pre-commit`, `DECISIONS.md`.
- [x] **V1.1 Pandoc Import/Export & Native PDF (`fd68861`):**
  - `SPEC.md` um V1.1-Anforderungen erweitert; `DECISIONS.md` um ADR-008 ergänzt.
  - `DocumentIO`: `PandocExportAdapter` (DOCX + `--reference-doc`, Self-Contained HTML, RTF), `PandocImportAdapter` (DOCX/HTML/RTF → GFM `--wrap=none` + `Attachments/`), `PDFKitImportAdapter`.
  - `AntiMarkApp`: `NativePDFExporter` (`WKWebView.createPDF`), `ImportExportCoordinator` (`File → Import…` `⇧⌘I`, `File → Export`).
- [x] **V1.1 Export/Import-Hardening & E2E-Systemtest-Matrix (`fix/v1.1-export-import-e2e`):**
  - **PDF-Export:** Trennung von `assetURLResolver` (`antimark-asset://` für eingebettete Bilder) und `linkURLResolver` (echte `file://`-URLs für klickbare `PDFAnnotation`-Links) in `MarkdownHTMLRenderer` & `NativePDFExporter`.
  - **HTML-Export:** Apple-Notes-`![PDF]`-Links werden wie bei DOCX/RTF zu regulären `[Label](Attachments/...)`-Links umgeschrieben, sodass Pandoc keine defekten Base64-PDF-`<img>`-Tags erzeugt.
  - **DOCX- & RTF-Export:** Lokale Dateilinks (`[Label](Attachments/...)`) werden vor Pandoc zu RFC-3986-konformen `file://`-URLs aufgelöst (verhindert macOS `OSStatus -50 (paramErr)` auf schemalosen Relativpfaden), während Bilder (`![Alt](...)`) relativ für `--resource-path` bleiben.
  - **Attachments-Mitnahme beim Export:** Alle 4 Export-Formate (PDF, HTML, DOCX, RTF) bieten im `NSSavePanel` standardmäßig die Option *„Copy Attachments folder (N items)“* (geteilt über `DocumentStore.copySiblingAttachments`).
  - **DOCX- & HTML-Import:** Konvertierung von Pandocs mehrzeiligen Raw-HTML-`<img src="..." style="..." />`-Tags in natives Markdown `![alt](src)` (plus sicheres `<img>`-Rendering in `CoreMarkdown`); macOS `/var` vs. `/private/var`-Symlink-Normalisierung und Platzhalter-basiertes Rewriting in `normalizeExtractedMedia` verhindern kaputte Bildlinks und Doppelpräfixe (`Attachments/Attachments/...`).
  - **Permanente E2E-Systemtest-Matrix (`testEndToEndExportAndImportSystemMatrixWithAttachments`):** Exportiert das anonymisierte Golden-Master-Bundle `Attachments Note` (PNG, JPEG, PDF, M4A, PAGES, DOCX) real in alle 4 Zielformate in getrennte Verzeichnisse, validiert PDF-Annotationen, HTML-DOM/Base64, DOCX-ZIP-`rels`/`word/media/` und RTF-`HYPERLINK`-Felder und re-importiert alle 4 Formate inkl. Disk- und Preview-Prüfung automatisch in `./scripts/verify.sh`.

## Nächste Arbeitsschritte
1. **Abnahme der V1.1-Korrekturen:** Aktualisiertes Release-Build (`/Applications/AntiMark.app`) mit realen Apple-Notizen-Dokumenten verifizieren.
2. **Entscheidung für V1.2:** Klären, ob PDF-Import künftig zusätzlich eingebettete Bilder extrahieren soll (aktuell laut V1.1-Spec reiner `PDFKit`-Textextraktor) oder welche nächsten Features priorisiert werden.

## Offene Fragen / Blocker
- Optional für V1.2: Soll der PDF-Import künftig neben Text auch Bilder aus PDFs extrahieren?
