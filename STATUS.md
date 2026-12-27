# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `feat/v2.0-ios-ipados-architecture` (ausgehend von `main` @ `35d6d0a`; **V2.0 M1, M2 & QA-Hardening** umgesetzt & verifiziert)
- **App-Version:** macOS `AntiMark` & `AntiMarkShareExtension`: `1.7.0` (Build `8`, Release-Build unter `/Applications/AntiMark.app`); iOS/iPadOS `AntiMarkiOS`: `2.0.0` (Build `1`, Bundle-ID `de.antimark.ios`)
- **Build- / Teststatus:**
  - `./scripts/verify.sh`: **GRÜN** (4 Gates, 0 eigene Warnings/Errors)
  - `./scripts/verify-ios-ui.sh`: **GRÜN** (`AntiMarkiOSTests` 13/13 live auf Simulator + `AntiMarkiOSUITests` Dual-Locale DE & EN headless auf **iPhone 17e** mit 10 Screenshots + **iPad Pro 13-inch (M5)** mit 12 Screenshots unter `/tmp/antimark-ios-screenshots/`)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`CoreMarkdownTests` 32/32; `DocumentIOTests` 28/28 inkl. `V20-M1-3`)
  - `AntiMarkKit` iOS 26 Simulator SDK (`build-for-testing`): **GRÜN** (`CoreMarkdown`, `DocumentIO`, `CoreMarkdownTests`, `DocumentIOTests`)
  - `AntiMarkiOS` iOS 26 Simulator App & Tests (`xcodebuild test` in `verify-ios-ui.sh` + `build-for-testing` in `verify.sh`): **GRÜN** (`AntiMarkiOSTests` 13/13 + `AntiMarkiOSUITests` 4/4 — DE & EN auf iPhone 17e & iPad Pro 13-inch (M5))
  - `xcodebuild test` (macOS): **GRÜN** (`AntiMarkTests` 32/32; `AntiMarkUITests` 2/2 Dual-Locale EN & DE)
  - **Gesamt:** 111/111 automatisierte Tests (94 macOS/SwiftPM + 13 iOS-Unit/E2E + 4 iOS/iPadOS-XCUITest-Läufe) grün

## Dauerhafte iOS-/iPadOS-Qualitätsregel
- Für `AntiMarkiOS` gilt ab sofort verbindlich: **Kein Meilenstein ohne grüne XCUITests (`./scripts/verify-ios-ui.sh`) + automatisch geprüfte Screenshots für iPhone & iPad** (getrennt vom schnellen Pre-Commit-Gate `./scripts/verify.sh`).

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
- [x] **V2.0 M1 — `AntiMarkKit` Multi-Plattform macOS 26 + iOS/iPadOS 26 (`0116ad7` auf `feat/v2.0-ios-ipados-architecture`):**
  - `Packages/AntiMarkKit/Package.swift` um `.iOS("26.0")` erweitert (`CoreMarkdown` zu 100 % unverändert plattformübergreifend).
  - macOS-spezifische CLI-/AppleScript-/Pfad-Adapter in `DocumentIO` (`PandocAdapters.swift`, `PagesAdapters.swift`, `DocumentAdapters.swift`, `ShareHandoff.swift`, `DocumentIOSmokeTests.swift`) gezielt per `#if os(macOS)` abgekapselt; `ShareHandoffStore.forAppGroup("group.de.antimark.shared")` inkl. sicherem Fallback ergänzt.
  - `./scripts/verify.sh` um das iOS-Simulator-SDK-Compile-Gate erweitert; `DECISIONS.md` (ADR-016) aktualisiert.
- [x] **V2.0 M2 — Lauffähiger iPadOS-/iOS-Editor-Prototyp `AntiMarkiOS` (`feat/v2.0-ios-ipados-architecture`):**
  - Eigenes Target `AntiMarkiOS` (`platform: iOS`, `26.0`, `de.antimark.ios`) + Scheme `AntiMarkiOS` + `AntiMarkiOSTests` deklarativ in `project.yml` ergänzt; macOS-Target `AntiMark`, `AntiMarkShareExtension` und `SignedRelease` zu 100 % unverändert.
  - Gemeinsames `MarkdownDocument` + `PendingDocumentTextQueue` nach `Sources/SharedApp/MarkdownDocument.swift` ausgelagert.
  - Native iPadOS-/iOS-App unter `Sources/AntiMarkiOS/`: `DocumentGroup` (Files-App, iCloud Drive, Stage Manager / Multi-Window), verlustfreier `UITextView`-Editor mit Undo/Redo & optionalem Syntax-Highlighting, Offline-`WKWebView`-Vorschau (`iOSLocalAssetSchemeHandler`, interaktive Checkboxes), adaptives Layout (Split-View auf iPadOS, Editor/Preview-Umschalter auf iPhone), EN/DE-Lokalisierung, App-Icon sowie ausgehendes Teilen über `ShareLink` & `UIActivityViewController` (Markdown-Text, `.md`, Rich Text/HTML, natives `.pdf` via `WKWebView.pdf(configuration:)`, Agent-XML).
  - `./scripts/verify.sh` auf 4 Gates (inkl. `[3/4]` `AntiMarkiOS` iOS-Simulator-Build) erweitert; `DECISIONS.md` (ADR-017) ergänzt; 8/8 `AntiMarkiOSTests` auf `iPad Pro 13-inch (M5)` Simulator grün.

## Nächste Arbeitsschritte
1. **V2.0 M3 starten (nach Freigabe):** Agentic Workflows (XML-Prompt-Tag-Wrapping, YAML-Frontmatter-/Snippet-Templates, Text-to-Markdown Cleanup), Section-/XML-Folding auf Touch/Hardware-Tastatur, iPadOS-Hardware-Tastaturkürzel & eingehende `AntiMarkiOSShareExtension` (App Group `group.de.antimark.shared`).
2. **TestFlight / Geräte-Signatur:** `SignedRelease` für `AntiMarkiOS` inkl. App-Group-Entitlements (`group.de.antimark.shared`) auf realem iPad/iPhone verifizieren.

## Offene Fragen / Blocker
- Keine für M2 – `./scripts/verify.sh` (inkl. voller macOS-Regression) und 8/8 `AntiMarkiOSTests` auf dem iPad-Simulator sind grün.
