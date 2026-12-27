# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `feat/v2.0-ios-ipados-architecture` (synchronisiert mit `main` @ `d8beef8` inkl. **V1.7.1 macOS QA-Hardening**; **V2.0 M1, M2 & iOS-QA-Hardening** umgesetzt & verifiziert)
- **App-Version:** macOS `AntiMark` & `AntiMarkShareExtension`: `1.7.1` (Build `9`); iOS/iPadOS `AntiMarkiOS`: `2.0.0` (Build `1`, Bundle-ID `de.antimark.ios`)
- **Build- / Teststatus:**
  - `./scripts/verify.sh`: **GRÜN** (4 Gates, 0 eigene Warnings/Errors)
  - `./scripts/verify-ios-ui.sh`: **GRÜN** (`AntiMarkiOSTests` 13/13 live auf Simulator + `AntiMarkiOSUITests` Dual-Locale DE & EN headless auf **iPhone 17e** mit 10 Screenshots + **iPad Pro 13-inch (M5)** mit 12 Screenshots unter `/tmp/antimark-ios-screenshots/`)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`CoreMarkdownTests` 32/32; `DocumentIOTests` 28/28 inkl. `V20-M1-3` & `/var/folders/` Ephemeral-Check)
  - `AntiMarkKit` iOS 26 Simulator SDK (`build-for-testing`): **GRÜN** (`CoreMarkdown`, `DocumentIO`, `CoreMarkdownTests`, `DocumentIOTests`)
  - `AntiMarkiOS` iOS 26 Simulator App & Tests (`xcodebuild test` in `verify-ios-ui.sh` + `build-for-testing` in `verify.sh`): **GRÜN** (`AntiMarkiOSTests` 13/13 + `AntiMarkiOSUITests` 4/4 — DE & EN auf iPhone 17e & iPad Pro 13-inch (M5))
  - `xcodebuild test` (macOS): **GRÜN** (`AntiMarkTests` 33/33 inkl. Host-App-Entitlements, PDF-Share-Link-Filter, Picker-Concurrency, atomarem `replaceItemAt`, Share-Extension-Failure-Cleanup, IME-/Performance-Guard & `XCTSkip`-Gates; `AntiMarkUITests` 2/2 Dual-Locale EN & DE)
  - **Gesamt:** 112/112 automatisierte Tests (95 macOS/SwiftPM + 13 iOS-Unit/E2E + 4 iOS/iPadOS-XCUITest-Läufe) grün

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
- [x] **V1.7 macOS Share Sheet – Eingehend & Ausgehend + Direkt-Aktionen (`v1.7.0`, formal abgenommen am 23.12.2026)**
- [x] **V1.8 Release- & Notarisierungs-Pipeline (`35d6d0a`, auf `main` gemergt & gepusht)**
- [x] **V1.7.1 macOS QA-Hardening (`d8beef8`, auf `main` gemergt & gepusht):**
  - `com.apple.security.automation.apple-events = true` in `AntiMark.entitlements` (Apple Pages `osascript` unter Hardened Runtime).
  - Stabiler View-Baum (`GeometryReader` + `ZStack` + balanciertem Split-Divider-Cursor) über `Split ↔ Editor ↔ Preview` inkl. dediziertem Editor-`UndoManager` und zuverlässiger Suche/Zeilensprung aus `Preview Only`.
  - PDF-Share ohne `file:///Users/...`-Link-Leak bei `copyAttachments: false`, `webViewWebContentProcessDidTerminate`-Absicherung, isolierte `NSSharingServicePicker`-Session-Map, atomares `replaceItemAt` in `saveArtifactToDestination`.
  - Share Extension: `/var/folders/`-Staging-Erkennung & Failure-Cleanup; Editor: IME-`hasMarkedText()`-Guard & asynchrone Bundle-Inspektion; `scripts/release-macos.sh` gehärtet.
- [x] **V2.0 M1 — `AntiMarkKit` Multi-Plattform macOS 26 + iOS/iPadOS 26 (`0116ad7` auf `feat/v2.0-ios-ipados-architecture`):**
  - `Packages/AntiMarkKit/Package.swift` um `.iOS("26.0")` erweitert (`CoreMarkdown` zu 100 % unverändert plattformübergreifend).
  - macOS-spezifische CLI-/AppleScript-/Pfad-Adapter in `DocumentIO` gezielt per `#if os(macOS)` abgekapselt; `ShareHandoffStore.forAppGroup("group.de.antimark.shared")` inkl. sicherem Fallback ergänzt.
- [x] **V2.0 M2 & QA-Hardening — Lauffähiger iPadOS-/iOS-Editor-Prototyp `AntiMarkiOS` (`db272fe` auf `feat/v2.0-ios-ipados-architecture`):**
  - Eigenes Target `AntiMarkiOS` (`platform: iOS`, `26.0`, `de.antimark.ios`) + `AntiMarkiOSTests` + `AntiMarkiOSUITests` deklarativ in `project.yml`.
  - Kompakte iPhone-Keyboard-Accessory-Bar (`UIInputView` + Scroll-Strip + festes `Fertig`), stabiler `UITextView`-View-Baum über alle Modus-Wechsel, beobachtbarer `ShareLink`-Selection-State, PDF-Link-Filter, Dual-Locale-XCUITests (DE & EN) auf iPhone 17e & iPad Pro 13-inch (M5).

## Nächste Arbeitsschritte
1. **V2.0 M3 starten (nach Freigabe):** Agentic Workflows (XML-Prompt-Tag-Wrapping, YAML-Frontmatter-/Snippet-Templates, Text-to-Markdown Cleanup), Section-/XML-Folding auf Touch/Hardware-Tastatur, iPadOS-Hardware-Tastaturkürzel & eingehende `AntiMarkiOSShareExtension` (App Group `group.de.antimark.shared`).
2. **TestFlight / Geräte-Signatur:** `SignedRelease` für `AntiMarkiOS` inkl. App-Group-Entitlements (`group.de.antimark.shared`) auf realem iPad/iPhone verifizieren.

## Offene Fragen / Blocker
- Keine – `./scripts/verify.sh` (4 Gates inkl. voller macOS-1.7.1-Regression) und `./scripts/verify-ios-ui.sh` sind grün.
