# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `feat/v2.0-ios-ipados-architecture` (synchronisiert mit `main` @ `d8beef8` inkl. **V1.7.1 macOS QA-Hardening**; **V2.0 M1, M2, M3 & V2.0 M3 QA-Hardening** vollständig umgesetzt & verifiziert)
- **App-Version:** macOS `AntiMark` & `AntiMarkShareExtension`: `1.7.1` (Build `9`); iOS/iPadOS `AntiMarkiOS` & `AntiMarkiOSShareExtension`: `2.0.0` (Build `1`, Bundle-IDs `de.antimark.ios` / `de.antimark.ios.ShareExtension`, App Group `group.de.antimark.shared`)
- **Build- / Teststatus:**
  - `./scripts/verify.sh`: **GRÜN** (4 Gates, 0 eigene Warnings/Errors)
  - `./scripts/verify-ios-ui.sh`: **GRÜN** (`AntiMarkiOSTests` 26/26 live auf Simulator + `AntiMarkiOSUITests` Dual-Locale DE & EN headless auf **iPhone 17e** mit 13 Screenshots + **iPad Pro 13-inch (M5)** mit 15 Screenshots unter `/tmp/antimark-ios-screenshots/`)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`CoreMarkdownTests` 32/32; `DocumentIOTests` 28/28 inkl. `V20-M1-3` & `/var/folders/` Ephemeral-Check)
  - `AntiMarkKit` iOS 26 Simulator SDK (`build-for-testing`): **GRÜN** (`CoreMarkdown`, `DocumentIO`, `CoreMarkdownTests`, `DocumentIOTests`)
  - `AntiMarkiOS` + `AntiMarkiOSShareExtension` iOS 26 Simulator App & Tests (`xcodebuild test` in `verify-ios-ui.sh` + `build-for-testing` in `verify.sh`): **GRÜN** (`AntiMarkiOSTests` 26/26 + `AntiMarkiOSUITests` 4/4 — DE & EN auf iPhone 17e & iPad Pro 13-inch (M5))
  - `xcodebuild test` (macOS): **GRÜN** (`AntiMarkTests` 33/33; `AntiMarkUITests` 2/2 Dual-Locale EN & DE)
  - **Gesamt:** 125/125 automatisierte Tests (95 macOS/SwiftPM + 26 iOS-Unit/E2E + 4 iOS/iPadOS-XCUITest-Läufe) grün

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
- [x] **V2.0 M3 — Real-Device-UX, Scroll-Sync, Document Folding, Agentic Workflows, iPadOS-Shortcuts & `AntiMarkiOSShareExtension` (bereit für QA-Re-Check):**
  - **Real-Device-Fixes & Dokument-UX:** Getrennte `CFBundleDocumentTypes` (`net.daringfireball.markdown` als `Default` + `public.plain-text` als `Alternate`), `text/markdown` MIME-Type & erweiterte `MarkdownDocument.readableContentTypes` für iCloud-Drive-*Verlauf*; voller Dateiname inkl. Extension via `.navigationSubtitle` + Statusbar-Badge (`iosStatusBarFilename`) bei intaktem System-Umbenennen; explizites **„Speichern unter…“** via `.fileExporter` (`⇧⌘S`); `Rectangle().fill(Color(uiColor: .separator))` Split-Divider.
  - **Bidirektionaler Scroll-Sync:** Zeilen-Anker-Sync Editor ↔ Vorschau (`computeScrollPosition`, `antimarkScrollToLine`, Preview-`UIScrollViewDelegate` + Anti-Feedback-Guard `isSuppressingScrollSync`).
  - **Verlustfreies Document Folding:** TextKit-1-`AntiMarkiOSTextView` + thread-sicherer `iOSFoldLayoutManagerDelegate` (`OSAllocatedUnfairLock`), Touch-Chevron-/Ellipsis-Overlay (`layer.zPosition` + `hitTest`), synchronisierte `WKWebView`-Fold-Controls, Statusbar-Badge (`iosStatusBarFoldedCount`), Auto-Reveal bei Edits/Auswahl sowie verlustfreies `textStorage`-Undo über alle Modi hinweg.
  - **Agentic Workflows & Inline Search/Replace:** Schlankes `Agent`-Toolbar-Menü (idempotentes YAML-Frontmatter, 3 Templates, Preset-/Custom-XML-Tag-Wrapping inkl. Validation, *Clean Up Text to Markdown*, Copy as Agent XML) + Inline-Such-/Ersetzen-Leiste (`iOSSearchReplaceBarView`, Plain & Regex).
  - **iPadOS-Hardware-Tastaturkürzel:** Vollständige `.commands`-Menüstruktur (`iOSKeyboardShortcutCatalog`, referenzstabiles `iOSActiveEditorActions`) für das iPadOS-`⌘`-Overlay.
  - **Eingehende `AntiMarkiOSShareExtension`:** Neues iOS-App-Extension-Target (`de.antimark.ios.ShareExtension`) mit App Group `group.de.antimark.shared`, `antimark://`-URL-Handoff, `iOSShareExtensionPayloadExtractor` (Text, Markdown, HTML, Web-URLs, `.md`/`.txt`, `.pdf` via `PDFKit`), kollisionsfreier Persistenz & striktem Failure-/Temp-Cleanup.
- [x] **V2.0 M3 QA-Hardening (4 P1-Blocker, 6 P2-Mängel, 2 P3-Polish & 7 Testlücken geschlossen):**
  - **P1-1 (`antimark://` Cold-Start & Error-Feedback):** `@UIApplicationDelegateAdaptor` + `AntiMarkiOSSceneDelegate` (`scene(_:willConnectTo:options:)` + `scene(_:openURLContexts:)`), sichtbare lokalisierte Fehler-Alerts (`share.incoming.unsupported.format` / `share.incoming.failed.format`), robuster Dokument-Öffnungspfad (schließt ggf. offenes Dokument sauber via `@Environment(\.dismiss)` vor Reveal/Open + Modal-Fallback statt wirkungslosem `UIApplication.shared.open(file://)`).
  - **P1-2 (Memory Leak):** Alle 17 Closures in `wireActiveEditorActions()` auf `[weak controller]` + reine Wert-Kopien umgestellt; `iOSActiveEditorActions.clear()` und `controller.teardown()` in `.onDisappear`.
  - **P1-3 (Real-Device-Signing):** `project.yml` deklarativ mit `CODE_SIGN_INJECT_BASE_ENTITLEMENTS: YES`, Automatic Signing + Team `Q5T8G47UPB` für `iphoneos` sowie `[sdk=iphonesimulator*]` Manual/`-` für zertifikatsfreie Simulator-CI.
  - **P1-4 (Viewport-begrenztes `foldOverlayView`):** Frame strikt auf `bounds` + `contentOffset` begrenzt (verhindert Metal-Texturlimit/OOM ab ~300 Zeilen @3x) + Sichtbereichs-Filterung.
  - **P2-1 bis P2-6 & P3:** Kompakte iPhone-Statusbar ohne redundanten Dateinamen + `.layoutPriority`; zweizeilige `iOSSearchReplaceBarView` auf iPhone; `.onChange(of: fileURL)` für Shortcut-Closures; natives `UITextView.replace(_:withText:)` mit minimalem UTF-16-Diff, sauberem Undo-Grouping, `updateMetadata` vor `selectedRange` und `⌘Z`/`⇧⌘Z`-Deaktivierung bei Fokus in der Suchleiste; gecancelte Scroll-Sync-Guard-Tasks + `@ObservationIgnored` Direct-Callbacks + `O(log N)` `iOSLineRangeIndex`; `loadFileRepresentation` + `copyItem` für Non-File-PDFs, `autoreleasepool` pro PDF-Seite, striktes `ShareHandoffStore.requireAppGroup()` und nutzerfreundliche Fehlermeldungen; iPadOS-26-Trailing-Padding (24 pt) & Chevron-Hit-Buffer.
  - **7 Testlücken geschlossen:** Leak-Test (`weak var`), Share-URL-Einstieg inkl. Fehler-States, echter Coordinator-Folding-/Hit-Test + 600-Zeilen-Viewport-Overlay-Test, Scroll-Sync-Test mit enger Toleranz inkl. eingeklappter Abschnitte, Mixed-Native+Programmatic+Replace-All-Undo-Test, sowie XCUITests für `iOSSearchReplaceBarView`, `.fileExporter` (*Speichern unter…*), echten Chevron-Tap, Statusbar-Truncation auf iPhone 17e und entschärftes `createAndOpenDocument`.
- [x] **V2.0 M3 Real-Device-Polish (iPad Pro / iPadOS 27.3 Feedback):**
  - **Menüleiste & Touch-Parität:** Schwach referenzierte `iOSActiveSceneActionsRegistry` + dedizierte `AntiMarkiOSCommands` + `UIMenuSystem.main.setNeedsRebuild()` halten `Ablage -> Speichern unter…` und alle Menüpunkte auch bei geöffneter iPadOS-Menüleiste aktiv; statische `Button`-Einträge für alle 3 Agentic-Vorlagen und 5 XML-Presets verhindern leere `UIMenuSystem`-Untermenüs; *Suchen & Ersetzen…* sowie *Abschnitt ein-/ausklappen* direkt per Touch in der In-App-Toolbar erreichbar.
  - **Echter `.html`-Export (`UTType.html`):** *Rich Text / HTML* erzeugt nun eine valide, eigenständige UTF-8-HTML5-Datei (`\(stem).html`) ohne Frontmatter oder lokale Link-Leaks (mit Unit-Test & Staging-Lifecycle).
  - **„Speichern unter…“ mit Extension-Auswahl:** Vorgeschaltetes kompaktes Options-Sheet (`iOSSaveAsOptionsSheet`) mit Dateiname + Extension-Picker (`.md`, `.mdc`, `.prompt`, `.txt`) und dedizierten UTTypes (`de.antimark.mdc`, `de.antimark.prompt`) vor `.fileExporter`.
  - **Teilen per Mail / `UIActivityViewController`:** Alle 5 Share-Formate einheitlich über `UIActivityViewController` (statt `ShareLink`) mit Dismiss-Abwarten & sauberem iPad-Popover-Anchoring.
  - **CI-Stabilisierung:** `scripts/verify-ios-ui.sh` leert nur noch `Documents/` und stoppt `com.apple.FileProvider` sauber neu (kein `simctl uninstall` + `sleep 1` mehr).

## Testmatrix V2.0 M3 (`AntiMarkiOS`, alle 8 Szenarien GRÜN)

| ID & Szenario | Input / Fixture | Erwartetes Artefakt / Ergebnis | Geprüfte Invariante / Negative Assertion |
| :--- | :--- | :--- | :--- |
| **V20-M3-1:** Dateiname mit Extension & *Speichern unter…* | Geöffnetes `.md`/`.mdc`/`.prompt`-Dokument | Voller Dateiname inkl. Extension sichtbar; *Speichern unter…* konfiguriert `.fileExporter` mit passendem Dateinamen & `UTType` | Natives `DocumentGroup`-Umbenennen-Menü bleibt 100 % intakt; Quelldatei wird nicht mutiert |
| **V20-M3-2:** Bidirektionaler Scroll-Sync | Mehrseitiges Markdown (80 Zeilen) im Split-View | `computeScrollPosition` liefert monotone Zeilen-Anker für `antimarkScrollToLine`; Preview→Editor-Offset konvergiert deterministisch | Keine Rückkopplungsschleife (`isSuppressingScrollSync`); Tippen & Checkbox-Toggle springen nicht |
| **V20-M3-3:** Verlustfreies Document Folding | Markdown mit `#`/`##`-Überschriften & `<instructions>`-XML-Block | `iOSFoldLayoutManagerDelegate` blendet Body-Glyphen rein visuell aus; Preview zeigt interaktive Chevrons & Statusbar-Badge | `textStorage.string` bleibt byte-identisch; PDF-/XML-Exporte enthalten 100 % des Inhalts; Edit im versteckten Bereich klappt automatisch auf |
| **V20-M3-4:** Agentic Workflows & Cleanup | Rohtext + Auswahl / Cursor | Idempotentes YAML-Frontmatter, 3 Templates, Preset-/Custom-XML-Wrapping, *Clean Up Text to Markdown*, Agent-XML-Copy | Kein doppeltes Frontmatter; ungültige/gefährliche XML-Tags (`<script>`, `123bad!tag`) abgewiesen; atomares Undo pro Aktion |
| **V20-M3-5:** Inline Search & Replace (`⌘F`/`⌥⌘F`) | Markdown mit Plain-Text- & Regex-Mustern | Trefferzähler, Next/Prev, Single-/Replace-All, Auto-Switch aus `previewOnly` | Ungültiger Regex crasht nie; Replace-All per Undo reversibel |
| **V20-M3-6:** iPadOS-Hardware-Tastaturkürzel | `iOSKeyboardShortcutCatalog` / SwiftUI `.commands` | Bindings für Format (`⌘B`/`⌘I`/`⌘K`), Modus (`⌃⌘1/2/3/P`), Suche (`⌘F`/`⌥⌘F`), Folding (`⌃⌥F`/`⌥⌘←`/`→`), *Speichern unter…* (`⇧⌘S`) | 0 doppelte Chords; im `previewOnly`-Modus keine blinden Textmutationen |
| **V20-M3-7:** `AntiMarkiOSShareExtension` App-Group-Handoff | `NSExtensionItem` (Text, Markdown, `.md`-URL, `.pdf`) via `group.de.antimark.shared` | Staging-JSON + Datei → `antimark://share?file=...` → konsumiert & kollisionsfrei als `.md` persistiert | Path-Traversal (`../`) blockiert; Failure-Cleanup hinterlässt 0 Temp-Dateien; `.appex`-Bundle, `antimark://`-Schema & EN/DE-Key-Parität verifiziert |
| **V20-M3-8:** Dual-Locale XCUITests (DE & EN, iPhone + iPad) | Live-Session auf `iPhone 17e` & `iPad Pro 13-inch (M5)` | Voller Dateiname (`.md`), *Speichern unter…*, Agent-Menü (Frontmatter), Folding + Badge, Undo über Modus-Wechsel, alle 5 Share-Formate, Rename & Persistenz | 0 unlokalisierte Keys, 0 iPhone-Keyboard-Overflow, 0 `Umbenennen`-Overlay nach Back |

## Nächste Arbeitsschritte
1. **Unabhängigen QA-Re-Check für V2.0 M3** auf `feat/v2.0-ios-ipados-architecture` durchführen.
2. **Real-Device-Check (iPad Pro & iPhone):** iCloud-Drive-*Verlauf*, Split-View-Scroll-Sync, Folding, Hardware-Tastaturkürzel (`⌘`-Overlay) und eingehende Share Extension über `SignedRelease` (`Q5T8G47UPB`) inkl. App Group `group.de.antimark.shared` auf echten Geräten verifizieren.
3. **V2.0 M4 — TestFlight / App Store Release-Pipeline:** Archive-Skript, Provisioning & Beta-Distribution vorbereiten.

## Offene Fragen / Blocker
- Keine – `./scripts/verify.sh` (4 Gates inkl. voller macOS-1.7.1-Regression) und `./scripts/verify-ios-ui.sh` (26 Unit-/E2E-Tests + 4 DE/EN XCUITest-Läufe mit 13 iPhone- & 15 iPad-Screenshots auf `iPhone 17e` & `iPad Pro 13-inch (M5)`) sind zu 100 % grün.
