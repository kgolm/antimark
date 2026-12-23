# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `feat/v1.7-macos-share-sheet` (V1.7.0 implementiert & verifiziert; bereit für manuelle Abnahme & Merge nach `main`)
- **App-Version in `Info.plist` (App & Share Extension):** `1.7.0` (Build `8`, Copyright `© 2026 Kilian Golm`)
- **Build- / Teststatus:**
  - `./scripts/verify.sh`: **GRÜN** (0 eigene Warnings/Errors)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`CoreMarkdownTests` 32/32 inkl. V17-S2; `DocumentIOTests` 27/27 inkl. V17-S1/S2/A1)
  - `xcodebuild test`: **GRÜN** (`AntiMarkTests` 32/32 inkl. V17-S3/S4/B1/A1; `AntiMarkUITests` 2/2 inkl. Dual-Locale EN & DE `V17-U1`)
  - **Gesamt:** 93/93 automatisierte Tests grün

## Abgeschlossene Meilensteine
- [x] **V1.0 MVP + App-Icon + Verification-Harness (`b57175e`, formal abgenommen)**
- [x] **V1.1 Pandoc Import/Export, Native PDF & E2E-Hardening (`v1.1.0` / `fcc66ba`, formal abgenommen)**
- [x] **V1.2 Apple-Pages-Bridge & macOS-Schriftnormalisierung (`v1.2.0` / `7c92b7c` + Pages-16-Hardening `f50d16d` / `90d5dd2`, formal abgenommen)**
- [x] **V1.3 Agentic-Steuerungsformate, Search & Replace / Cleanup & In-App-Hilfe (`v1.3.0` / `63396d6`, formal abgenommen)**
- [x] **V1.4 Agentic-Workflow-Polish, Bundle-Vorschau, Export-Voreinstellungen & erweitertes Cleanup (`841468b`)**
- [x] **V1.5 Best Practices Guide, About-Box, Deutsche Lokalisierung, Portabilität & Marken-Leitplanken (`v1.5.0` / `7834cff`, formal abgenommen am 05.12.2026)**
- [x] **V1.6 Collapse / Expand für Überschriften & XML-Prompt-Tags (`v1.6.0` / `7fef2d4`, formal abgenommen am 06.12.2026)**
- [x] **V1.7 macOS Share Sheet – Eingehend & Ausgehend (`feat/v1.7-macos-share-sheet`, bereit zur Abnahme):**
  - `SPEC.md` (Abschnitt 9), `DECISIONS.md` (ADR-014), `README.md` & `docs/PORTABILITY.md` aktualisiert.
  - **Core & IO (`CoreMarkdown`, `DocumentIO`):** `SharePayloadNormalizer` (verlustfreie Raw-Markdown-Übernahme, HTML-/Web-URL-Normalisierung, Dateinamen-Ableitung), `ShareHandoffStore` (sandbox- & ad-hoc-kompatibler JSON-Staging-Handoff via `antimark://share?file=...` mit Path-Traversal-Schutz ohne App-Group-Zwang), `IncomingFileClassifier` sowie `OutgoingShareStagingStore` (schützt temporäre Share-Dateien für asynchrone Ziel-Apps wie Mail/AirDrop/Notizen und räumt abgebrochene/veraltete Sessions sauber auf).
  - **Eingehende Share Extension (`AntiMarkShareExtension.appex` + `ShareHandoffCoordinator`):** Deklarativ über `project.yml` eingebettet (`Contents/PlugIns/`, `app-sandbox = true`, Version `1.7.0` / Build `8`, EN *Share to AntiMark* / DE *An AntiMark senden*). Direkte 1-Klick-Übergabe via `await NSWorkspace.shared.open(_:configuration:)` + `kAEGetURL`/`application(_:open:)`/`.onOpenURL` (dedupliziert) + `os.Logger` + lokalisierter Fehler-UI (EN/DE). Unterstützt Plain Text, Markdown, HTML, RTF, Apple-Notizen-`flat-RTFD`/RTFD, formatierten `attributedContentText`, Web-URLs (bevorzugt Notiztext vor `icloud.com/notes`-Link bzw. ergänzt lokalisierten *Kopie senden*-Hinweis), direkte `com.adobe.pdf`-Daten sowie Finder-Dateien (`.md`/`.mdc`/`.prompt`/`.txt` direkt im Original; `.pdf` via `PDFKit`; `.docx`/`.pages`/`.html`/`.rtf` über den Import-Save-Dialog).
  - **Ausgehendes Share Sheet (`OutgoingShareService` + `ICloudDriveLocator`):** Menü *Ablage → Teilen* (*File → Share*) & Toolbar-Button (`square.and.arrow.up`) mit 7 Formaten (Markdown-Text, `.md`-Datei, Rich Text/HTML ohne Frontmatter, `.pdf`, `.docx`, `.pages`, `.xml`) über `NSSharingServicePicker`, ergänzt um die direkten Untermenüs **In Standard-App öffnen** (`NSWorkspace.shared.open`, mit Prüfung auf fehlende Ziel-App und sicherem Staging-Erhalt) und **In iCloud Drive sichern…** (vorbelegter iCloud-Drive-Pfad mit automatischem lokalen Fallback und Staging-Cleanup nach Kopie) für `.pdf`, `.docx`, `.pages` und `.xml`.
  - **Hilfe & Tests:** Zweisprachige Hilfe (EN/DE) inkl. einmaligem Aktivierungs-Hinweis unter *Systemeinstellungen → Allgemein → Anmeldeobjekte & Erweiterungen → Teilen* ergänzt; komplette Vorab-Testmatrix **V17-S1–S4**, **V17-B1** und **V17-U1** grün in `./scripts/verify.sh`.

## Nächste Arbeitsschritte
1. **Manuelle Abnahme von V1.7 (Eingehendes & Ausgehendes Share Sheet):**
   - Release-Build installieren oder Debug-Build testen und unter *Systemeinstellungen → Allgemein → Anmeldeobjekte & Erweiterungen → Teilen* einmalig **An AntiMark senden** aktivieren.
   - Eingehend testen aus Apple Notizen, Safari und Finder (`.md`, `.pdf`, `.docx`).
   - Ausgehend testen aus AntiMark (*Ablage → Teilen* & Toolbar-Share-Button) an Apple Notizen, Mail, AirDrop und Pages.
2. **Release-Zyklus nach Abnahme:** Merge von `feat/v1.7-macos-share-sheet` nach `main`, Release-Build nach `/Applications/AntiMark.app` installieren und als `v1.7.0` taggen.

## Offene Fragen / Blocker
- Keine – alle 93/93 automatisierten Tests sind grün.
