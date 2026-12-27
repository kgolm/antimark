# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `feat/v2.0-ios-ipados-architecture` (ausgehend von `main` @ `35d6d0a`; **V2.0 M1** umgesetzt & verifiziert)
- **App-Version in `Info.plist` (App & Share Extension):** `1.7.0` (Build `8`, Copyright `© 2026 Kilian Golm`; Release-Build installiert unter `/Applications/AntiMark.app`)
- **Build- / Teststatus:**
  - `./scripts/verify.sh`: **GRÜN** (0 eigene Warnings/Errors)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`CoreMarkdownTests` 32/32; `DocumentIOTests` 28/28 inkl. `V20-M1-3`)
  - `AntiMarkKit` iOS 26 Simulator SDK (`build-for-testing`): **GRÜN** (`CoreMarkdown`, `DocumentIO`, `CoreMarkdownTests`, `DocumentIOTests`)
  - `xcodebuild test` (macOS): **GRÜN** (`AntiMarkTests` 32/32; `AntiMarkUITests` 2/2 Dual-Locale EN & DE)
  - **Gesamt:** 94/94 automatisierte Tests + iOS-26-SDK-Compile-Gate grün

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
- [x] **V1.8 Release- & Notarisierungs-Pipeline (`35d6d0a`, auf `main` gemergt & gepusht)**
- [x] **V2.0 M1 — `AntiMarkKit` Multi-Plattform macOS 26 + iOS/iPadOS 26 (`feat/v2.0-ios-ipados-architecture`):**
  - `Packages/AntiMarkKit/Package.swift` um `.iOS("26.0")` erweitert (`CoreMarkdown` zu 100 % unverändert plattformübergreifend).
  - macOS-spezifische CLI-/AppleScript-/Pfad-Adapter in `DocumentIO` (`PandocAdapters.swift`, `PagesAdapters.swift`, `DocumentAdapters.swift`, `ShareHandoff.swift`, `DocumentIOSmokeTests.swift`) gezielt per `#if os(macOS)` abgekapselt; `ShareHandoffStore.forAppGroup("group.de.antimark.shared")` inkl. sicherem Fallback ergänzt.
  - `./scripts/verify.sh` um das iOS-Simulator-SDK-Compile-Gate (`build-for-testing -scheme AntiMarkKit-Package -destination "generic/platform=iOS Simulator" CODE_SIGNING_ALLOWED=NO`) erweitert; `DECISIONS.md` (ADR-016) aktualisiert.

## Nächste Arbeitsschritte
1. **V2.0 M2 starten (nach Freigabe):** Separates `AntiMarkiOS`-Target + Scheme in `project.yml`, `DocumentGroup` (Files-App/iCloud Drive), `UITextView`-Editor + Offline-`WKWebView`-Vorschau, Split-View auf iPadOS / Toggle auf iPhone, Basis-Formatierung & natives Teilen (`ShareLink` / PDF).
2. **V2.0 M3:** Agentic Workflows, Section-/XML-Folding, iPadOS-Hardware-Tastaturkürzel & eingehende `AntiMarkiOSShareExtension` (App Group `group.de.antimark.shared`).

## Offene Fragen / Blocker
- Keine für M1 – alle 94/94 Tests, iOS-26-SDK-Build und `SignedRelease`-Prüfung (`V20-M1-1` bis `V20-M1-4`) sind grün. Für interaktive Simulator-Tests ab M2 sollte CoreSimulator auf diesem Mac aktualisiert werden.
