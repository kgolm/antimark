# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `main` (nach Merge von `fix/v1.7.1-macos-hardening`; bereit für Release `v1.7.1`)
- **App-Version in `Info.plist` (App & Share Extension):** `1.7.1` (Build `9`, Copyright `© 2026 Kilian Golm`)
- **Build- / Teststatus:**
  - `./scripts/verify.sh`: **GRÜN** (0 eigene Warnings/Errors)
  - `./scripts/release-macos.sh --skip-notarize`: **GRÜN** (SignedRelease mit Hardened Runtime, Secure Timestamp & erhaltenem `com.apple.security.automation.apple-events`-Entitlement)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`CoreMarkdownTests` 32/32; `DocumentIOTests` 27/27 inkl. `/var/folders/` & `/private/var/folders/` Ephemeral-Check)
  - `xcodebuild test`: **GRÜN** (`AntiMarkTests` 33/33 inkl. Host-App-Entitlements, PDF-Share-Link-Filter, Picker-Concurrency, atomarem `replaceItemAt`, Share-Extension-Failure-Cleanup, IME-/Performance-Guard & `XCTSkip`-Gates; `AntiMarkUITests` 2/2 inkl. Undo nach Pane-Wechsel, Preview-Inhalt & Suche aus `Preview Only`)
  - **Gesamt:** 94/94 automatisierte Tests grün

## Abgeschlossene Meilensteine
- [x] **V1.0 MVP + App-Icon + Verification-Harness (`b57175e`, formal abgenommen)**
- [x] **V1.1 Pandoc Import/Export, Native PDF & E2E-Hardening (`v1.1.0` / `fcc66ba`, formal abgenommen)**
- [x] **V1.2 Apple-Pages-Bridge & macOS-Schriftnormalisierung (`v1.2.0` / `7c92b7c` + Pages-16-Hardening `f50d16d` / `90d5dd2`, formal abgenommen)**
- [x] **V1.3 Agentic-Steuerungsformate, Search & Replace / Cleanup & In-App-Hilfe (`v1.3.0` / `63396d6`, formal abgenommen)**
- [x] **V1.4 Agentic-Workflow-Polish, Bundle-Vorschau, Export-Voreinstellungen & erweitertes Cleanup (`841468b`)**
- [x] **V1.5 Best Practices Guide, About-Box, Deutsche Lokalisierung, Portabilität & Marken-Leitplanken (`v1.5.0` / `7834cff`, formal abgenommen am 05.12.2026)**
- [x] **V1.6 Collapse / Expand für Überschriften & XML-Prompt-Tags (`v1.6.0` / `7fef2d4`, formal abgenommen am 06.12.2026)**
- [x] **V1.7 macOS Share Sheet – Eingehend & Ausgehend + Direkt-Aktionen (`v1.7.0`, formal abgenommen am 23.12.2026):**
  - `SPEC.md` (Abschnitt 9), `DECISIONS.md` (ADR-014), `README.md` & `docs/PORTABILITY.md` aktualisiert.
  - **Core & IO (`CoreMarkdown`, `DocumentIO`):** `SharePayloadNormalizer` (verlustfreie Raw-Markdown-Übernahme, HTML-/Web-URL-Normalisierung inkl. Apple-Notizen-iCloud-Hinweis, Dateinamen-Ableitung), `ShareHandoffStore` (sandbox- & ad-hoc-kompatibler JSON-Staging-Handoff via `antimark://share?file=...` mit Path-Traversal-Schutz ohne App-Group-Zwang), `IncomingFileClassifier`, `OutgoingShareStagingStore` (schützt temporäre Share-Dateien für asynchrone Ziel-Apps und räumt abgebrochene/veraltete Sessions sauber auf) sowie `ICloudDriveLocator` (iCloud-Drive-Auflösung mit lokalem Fallback).
  - **Eingehende Share Extension (`AntiMarkShareExtension.appex` + `ShareHandoffCoordinator`):** Deklarativ über `project.yml` eingebettet (`Contents/PlugIns/`, `app-sandbox = true`, Version `1.7.0` / Build `8`, EN *Share to AntiMark* / DE *An AntiMark senden*). Direkte 1-Klick-Übergabe via `await NSWorkspace.shared.open(_:configuration:)` + `kAEGetURL`/`application(_:open:)`/`.onOpenURL` (dedupliziert) + `os.Logger` + lokalisierter Fehler-UI (EN/DE). Unterstützt Plain Text, Markdown, HTML, RTF, Apple-Notizen-`flat-RTFD`/RTFD, formatierten `attributedContentText`, Web-URLs, direkte `com.adobe.pdf`-Daten sowie Finder-Dateien (`.md`/`.mdc`/`.prompt`/`.txt` direkt im Original; `.pdf` via `PDFKit`; `.docx`/`.pages`/`.html`/`.rtf` über den Import-Save-Dialog).
  - **Ausgehendes Share Sheet (`OutgoingShareService` + `ICloudDriveLocator`):** Menü *Ablage → Teilen* (*File → Share*) & Toolbar-Button (`square.and.arrow.up`) mit 7 Formaten über `NSSharingServicePicker`, ergänzt um die direkten Untermenüs **In Standard-App öffnen** (`NSWorkspace.shared.open`) und **In iCloud Drive sichern…** (mit lokalem Fallback) für `.pdf`, `.docx`, `.pages` und `.xml`.
  - **Hilfe & Tests:** Zweisprachige Hilfe (EN/DE) ergänzt; komplette Vorab-Testmatrix **V17-S1–S4**, **V17-B1**, **V17-A1** und **V17-U1** grün in `./scripts/verify.sh`.
  - **Public Release & Notarisierung:** Öffentliches GitHub-Repo (`kgolm/antimark`) inkl. Release `v1.7.0` mit signiertem & Apple-notarisiertem `AntiMark-1.7.0.zip` (`Notarized Developer ID`).
- [x] **V1.8 Release- & Notarisierungs-Pipeline (`35d6d0a`, auf `main` gemergt & gepusht):**
  - **Dual-Mode-Signing (`project.yml` + `Config/ReleaseSigning.xcconfig`):** `Debug` und `Release` bleiben für externe GitHub-Nutzer ad-hoc baubar (`CODE_SIGN_IDENTITY = "-"`), während die neue Konfiguration `SignedRelease` `DEVELOPMENT_TEAM = Q5T8G47UPB`, `ENABLE_HARDENED_RUNTIME = YES` und `OTHER_CODE_SIGN_FLAGS = --timestamp` für Host-App und `AntiMarkShareExtension.appex` bereitstellt.
  - **Reproduzierbares Release-Skript (`scripts/release-macos.sh`):** Liest Version dynamisch aus `Info.plist`, baut `SignedRelease`, signiert von innen nach außen inkl. `--preserve-metadata=entitlements` (und expliziter Prüfung auf `com.apple.security.app-sandbox` der Extension sowie `com.apple.security.automation.apple-events` der Host-App), verifiziert mit `codesign --verify --deep --strict`, notarisiert via `notarytool --output-format json` (`status == "Accepted"` + automatischer Log-Abruf bei Fehler), stapelt & prüft via `stapler` + `spctl`, packt `AntiMark-<VERSION>.zip` und lädt optional per `--upload` (mit Clean-Git- & `verify.sh`-Guard) über `gh release upload` hoch.
  - **Dokumentation:** `README.md` (Download & Release-Skript), `DECISIONS.md` (ADR-015) und `.agents/skills/antimark-release-cycle/SKILL.md` aktualisiert.
- [x] **V1.7.1 macOS QA-Hardening (`fix/v1.7.1-macos-hardening`, QA-abgenommen):**
  - `com.apple.security.automation.apple-events = true` in `AntiMark.entitlements` (Apple Pages `osascript` unter Hardened Runtime).
  - Stabiler View-Baum (`GeometryReader` + `ZStack` + balanciertem Split-Divider-Cursor) über `Split ↔ Editor ↔ Preview` inkl. dediziertem Editor-`UndoManager` und zuverlässiger Suche/Zeilensprung aus `Preview Only`.
  - PDF-Share ohne `file:///Users/...`-Link-Leak bei `copyAttachments: false`, `webViewWebContentProcessDidTerminate`-Absicherung, isolierte `NSSharingServicePicker`-Session-Map, atomares `replaceItemAt` in `saveArtifactToDestination`.
  - Share Extension: `/var/folders/`-Staging-Erkennung & Failure-Cleanup; Editor: IME-`hasMarkedText()`-Guard & asynchrone Bundle-Inspektion.
  - Test-Gates auf 94/94 geschärft (`XCTSkip` statt stiller Returns, Host-App-Entitlement-Check, UI-Test für Undo nach Pane-Wechsel, Preview-Inhalt & Suche aus `Preview Only`).

## Nächste Arbeitsschritte
1. **Release `v1.7.1` bauen, notarisieren & veröffentlichen:** `./scripts/release-macos.sh` (bzw. `--upload` nach Tagging `v1.7.1`).
2. **Weiterentwicklung auf `feat/v2.0-ios-ipados-architecture`:** Nach Sync mit `main` mit V2.0 M3 fortfahren.

## Offene Fragen / Blocker
- Keine – `./scripts/verify.sh` (94/94 Tests) und `./scripts/release-macos.sh --skip-notarize` sind grün.
