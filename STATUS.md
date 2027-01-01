# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `feat/v2.0-ios-ipados-architecture` (Basis `383e793`, synchronisiert mit `main` @ `d8beef8` inkl. **V1.7.1 macOS QA-Hardening**; alle Findings **`QA-V20-M3-01` bis `QA-V20-M3-13`** aus beiden unabhängigen QA-Re-Checks geschlossen, bereit für finalen QA-Re-Check)
- **App-Version:** macOS `AntiMark` & `AntiMarkShareExtension`: `1.7.1` (Build `9`); iOS/iPadOS `AntiMarkiOS` & `AntiMarkiOSShareExtension`: `2.0.0` (Build `1`, Bundle-IDs `de.antimark.ios` / `de.antimark.ios.ShareExtension`, App Group `group.de.antimark.shared`)
- **Build- / Teststatus (eigene Gate-Läufe vom 01.01.2027):**
  - `./scripts/verify.sh`: **GRÜN** (4 Gates, 0 eigene Warnings/Errors; `DocumentIO` 28/28 & `CoreMarkdown` 32/32 explizit im Gate-Log ausgewiesen)
  - `./scripts/verify-ios-ui.sh`: **2× aufeinanderfolgend GRÜN** ohne Zwischenänderungen in konstanter Laufzeit unter `caffeinate -ims` auf frischen, sequentiellen ephemeren Simulatoren (**Run 1: 13m14s Exit 0; Run 2: 13m32s Exit 0**; 0 verbliebene `AntiMark-Verify-*`-Simulatoren; `Verlauf leer` zu Beginn jedes Laufs; `AntiMarkiOSTests` 28/28 inkl. Live-App-Group & `NSFilePresenter`-Rename-Test + `AntiMarkiOSUITests` 3/3 auf **iPhone 17e** mit 14 Screenshots & 3/3 auf **iPad Pro 13-inch (M5)** mit 16 Screenshots unter `/tmp/antimark-ios-screenshots/`)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`DocumentIOTests` 28/28 + `CoreMarkdownTests` 32/32)
  - `AntiMarkKit` iOS 26 Simulator SDK (`build-for-testing`): **GRÜN** (`CoreMarkdown`, `DocumentIO`, `CoreMarkdownTests`, `DocumentIOTests`)
  - `AntiMarkiOS` + `AntiMarkiOSShareExtension` iOS 26 Simulator App & Tests: **GRÜN** (`AntiMarkiOSTests` 28/28 + `AntiMarkiOSUITests` 6/6 — DE Vollumfang, EN Vollumfang inkl. aller 5 Share-Formate/Rename/Live-Subtitle-Sync/Persistenz & live `antimark://`-Handoff/Path-Traversal-Alert auf iPhone 17e & iPad Pro 13-inch (M5))
  - `xcodebuild test` (macOS): **GRÜN** (`AntiMarkTests` 33/33; `AntiMarkUITests` 2/2 Dual-Locale EN & DE)
  - **Gesamt:** 129/129 automatisierte Tests (60 SwiftPM + 35 macOS + 28 iOS-Unit/E2E + 6 iOS/iPadOS-XCUITest-Läufe) grün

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
  - Kompakte iPhone-Keyboard-Accessory-Bar (`UIInputView` + Scroll-Strip + festes `Fertig`), stabiler `UITextView`-View-Baum über alle Modus-Wechsel, beobachtbarer Selection-State, PDF-Link-Filter, Dual-Locale-XCUITests (DE & EN) auf iPhone 17e & iPad Pro 13-inch (M5).
- [x] **V2.0 M3 — Real-Device-UX, Scroll-Sync, Document Folding, Agentic Workflows, iPadOS-Shortcuts & `AntiMarkiOSShareExtension` (`26fa53d`, `a66c64f`, `9baec90`):**
  - **Real-Device-Fixes & Dokument-UX:** Getrennte `CFBundleDocumentTypes` (`net.daringfireball.markdown` als `Default` + `public.plain-text` als `Alternate`), `text/markdown` MIME-Type & erweiterte `MarkdownDocument.readableContentTypes` für iCloud-Drive-*Verlauf*; voller Dateiname inkl. Extension via `.navigationSubtitle` + Statusbar-Badge (`iosStatusBarFilename`) + Share-Menü-Kopfzeile bei intaktem System-Umbenennen; explizites **„Speichern unter…“** mit Extension-Picker (`.md`, `.mdc`, `.prompt`, `.txt`) vor `.fileExporter` (`⇧⌘S`); `Rectangle().fill(Color(uiColor: .separator))` Split-Divider.
  - **Bidirektionaler Scroll-Sync:** Zeilen-Anker-Sync Editor ↔ Vorschau (`computeScrollPosition`, `antimarkScrollToLine`, Preview-`UIScrollViewDelegate` + Anti-Feedback-Guard `isSuppressingScrollSync` + `@ObservationIgnored` Direct-Callbacks + `O(log N)` `iOSLineRangeIndex`).
  - **Verlustfreies Document Folding:** TextKit-1-`AntiMarkiOSTextView` + thread-sicherer `iOSFoldLayoutManagerDelegate` (`OSAllocatedUnfairLock`), Viewport-begrenztes Touch-Chevron-/Ellipsis-Overlay, synchronisierte `WKWebView`-Fold-Controls, Statusbar-Badge (`iosStatusBarFoldedCount`), Auto-Reveal bei Edits/Auswahl sowie verlustfreies `textStorage`-Undo über alle Modi hinweg.
  - **Agentic Workflows & Inline Search/Replace:** Schlankes `Agent`-Toolbar-Menü (idempotentes YAML-Frontmatter, 3 Templates, Preset-/Custom-XML-Tag-Wrapping inkl. Validation, *Clean Up Text to Markdown*, Copy as Agent XML) + Inline-Such-/Ersetzen-Leiste (`iOSSearchReplaceBarView`, Plain & Regex, zweizeilig auf iPhone).
  - **iPadOS-Hardware-Tastaturkürzel & Menüleiste:** Vollständige `.commands`-Menüstruktur (`iOSKeyboardShortcutCatalog`, referenzstabiles `iOSActiveEditorActions`, schwach referenzierte `iOSActiveSceneActionsRegistry` + `UIMenuSystem.main.setNeedsRebuild()`).
  - **Ausgehendes & Eingehendes Share Sheet:** Einheitliches `UIActivityViewController`-Teilen für alle 5 Formate inkl. eigenständiger UTF-8-`.html`-Datei; eingebettete `AntiMarkiOSShareExtension` (`de.antimark.ios.ShareExtension`, App Group `group.de.antimark.shared`, `antimark://`-URL-Handoff via `AntiMarkiOSSceneDelegate`, kollisionsfreie Persistenz, sichtbare Fehler-Alerts & strikter Cleanup).
- [x] **V2.0 M3 QA-Re-Check Findings geschlossen (`QA-V20-M3-01` bis `QA-V20-M3-08`, auf `feat/v2.0-ios-ipados-architecture`):**
  - **`QA-V20-M3-01` (P2):** Strukturelles `if/else` in `iOSOptionalKeyboardShortcutModifier` durch nicht-strukturelles `.keyboardShortcut(_:)` ersetzt, `canPerformUndo`/`canPerformRedo` in `iOSEditorSessionController` gekapselt, `accessibilityElementsHidden` für versteckte Editor-/Preview-Panes gesetzt, XCUITest um explizite Mode-Switch- + Undo/Redo-Prüfung und saubere FileProvider-Warmup-Behandlung gehärtet; **2× aufeinanderfolgend grün** in `./scripts/verify-ios-ui.sh`.
  - **`QA-V20-M3-02` (P2):** `SPEC.md` um verbindlichen Abschnitt **10. Erweiterungen Version 2.0 (M1–M3)** inkl. Test-Gates und Simulator-vs.-Hardware-Grenze ergänzt.
  - **`QA-V20-M3-03` (P2):** `STATUS.md` mit aktuellem Branch, Basis-Commit, realen Gate-Läufen und offenen Real-Device-Checks aktualisiert.
  - **`QA-V20-M3-04` (P2):** Echter Live-App-Group-Test (`ShareHandoffStore.requireAppGroup()` ohne Mock) in `AntiMarkiOSTests` + Live-Plattform-XCUITest `testIncomingShareURLHandoffAndPathTraversalRejection` (`app.open("antimark://share?file=...")` über realen Simulator-App-Group-Container mit 0 verbleibenden Temp-Dateien sowie echtem Path-Traversal-Alert) auf iPhone & iPad; verbleibende Real-Device-Grenze (System-Share-Sheet fremder Apps) explizit in `SPEC.md`, `DECISIONS.md` und `STATUS.md` dokumentiert.
  - **`QA-V20-M3-05` (P3):** `README.md` um `AntiMarkiOS` & `./scripts/verify-ios-ui.sh`, `docs/FILE_INDEX.md` auf V2.0 M3 und `DECISIONS.md` um korrigiertes ADR-017 (`UIActivityViewController`) + ADR-018 (V2.0 M3) aktualisiert.
  - **`QA-V20-M3-06` (P3):** `testEnglishLocaleCoreFlows` auf vollen Paritätsumfang (`testAllShareFormats: true`, `testRenameAndPersistence: true`) umgestellt.
  - **`QA-V20-M3-07` (P3):** Nicht-interaktive Dateinamen-Kopfzeile (`Section` Header mit vollem Dateinamen inkl. `.md`) im Share-`Menu` ergänzt + XCUITest-Assertion; in `04-share-menu.png` und `en-04-share-menu.png` auf iPhone 17e und iPad klar lesbar.
  - **`QA-V20-M3-08` (P3):** `scripts/verify.sh`-SwiftPM-Filter auf `grep -E "(Suite .* (passed|failed) after|Test run with)"` umgestellt, sodass `DocumentIO` (28 Tests) und `CoreMarkdown` (32 Tests) vollständig im Gate-Log erscheinen.
- [x] **V2.0 M3 QA-Re-Check #2 Findings geschlossen (`QA-V20-M3-09` bis `QA-V20-M3-13`, auf `feat/v2.0-ios-ipados-architecture`):**
  - **`QA-V20-M3-09` (P1) & `QA-V20-M3-10` (P2):** `scripts/verify-ios-ui.sh` läuft nun unter `caffeinate -ims` (verhindert macOS Idle-/Maintenance-Sleep inkl. 10–16-Min.-DarkWake-Hänger und XCTest-Synthesize-Timeouts) sowie sequentiell auf frischen ephemeren Simulatoren (`AntiMark-Verify-iPhone-*` → Teardown → `AntiMark-Verify-iPad-*`, inkl. `trap`-Cleanup und Orphan-Sweep); zusätzlich `OverlayUI`-Rename-Eingabe auf iPadOS (`performDocumentRename`) gegen verschluckte `typeText`-Tastenanschläge gehärtet. Nachweis: **2× aufeinanderfolgend grün in 13m14s & 13m32s** (~2 % Varianz).
  - **`QA-V20-M3-11` (P3):** Leckfreier `NSFilePresenter` (`iOSDocumentFileURLTracker` mit serieller Background-`OperationQueue`) in `iOSDocumentEditorView` aktualisiert `.navigationSubtitle`, iPad-`iosStatusBarFilename`, Share-Menü-Header, *Speichern unter…* und `iOSLocalAssetSchemeHandler` sofort bei Live-Rename; abgesichert durch Unit-Test (`REG-08`) + XCUITest (`REG-09`) in DE & EN auf iPhone + iPad.
  - **`QA-V20-M3-12` (P3):** Ephemere Simulatoren garantieren zu Beginn jedes Laufs **0 Altdateien** (`Verlauf leer`, `Ohne Titel.md`) ohne Host-`rm -rf` hinter dem Rücken von `fileproviderd` (0 `NSFileProviderErrorDomain -1005`-Desyncs) und lassen private Benutzer-Simulatoren unberührt.
  - **`QA-V20-M3-13` (P3):** `STATUS.md` mit aktuellem Commit-Stand, gemessenen Laufzeiten beider aufeinanderfolgender Läufe und aktuellem QA-Stand aktualisiert.

## Testmatrix V2.0 M3 + QA-Re-Check-Regressionen (alle GRÜN)

| ID & Szenario | Input / Fixture | Erwartetes Artefakt / Ergebnis | Geprüfte Invariante / Negative Assertion |
| :--- | :--- | :--- | :--- |
| **V20-M3-1:** Dateiname mit Extension & *Speichern unter…* | Geöffnetes `.md`/`.mdc`/`.prompt`-Dokument | Voller Dateiname inkl. Extension sichtbar (Navigation Subtitle, iPad-Statusbar, Share-Menü-Kopfzeile); *Speichern unter…* mit Extension-Picker vor `.fileExporter` | Natives `DocumentGroup`-Umbenennen-Menü bleibt 100 % intakt; Quelldatei wird nicht mutiert |
| **V20-M3-2:** Bidirektionaler Scroll-Sync | Mehrseitiges Markdown (80 Zeilen) im Split-View | `computeScrollPosition` liefert monotone Zeilen-Anker für `antimarkScrollToLine`; Preview→Editor-Offset konvergiert deterministisch | Keine Rückkopplungsschleife (`isSuppressingScrollSync`), 0 `@Observable`-Ticks bei 60–120 Hz |
| **V20-M3-3:** Verlustfreies Document Folding | Markdown mit `#`/`##`-Überschriften & `<instructions>`-XML-Block (inkl. 600-Zeilen-Fixture) | `iOSFoldLayoutManagerDelegate` blendet Body-Glyphen rein visuell aus; Viewport-begrenztes Overlay, Preview-Chevrons & Statusbar-Badge | `textStorage.string` bleibt byte-identisch; PDF-/XML-Exporte enthalten 100 % des Inhalts; Edit im versteckten Bereich klappt automatisch auf |
| **V20-M3-4:** Agentic Workflows & Cleanup | Rohtext + Auswahl / Cursor | Idempotentes YAML-Frontmatter, 3 Templates, Preset-/Custom-XML-Wrapping, *Clean Up Text to Markdown*, Agent-XML-Copy | Kein doppeltes Frontmatter; ungültige/gefährliche XML-Tags (`<script>`, `123bad!tag`) abgewiesen; atomares Undo pro Aktion |
| **V20-M3-5:** Inline Search & Replace (`⌘F`/`⌥⌘F`) | Markdown mit Plain-Text- & Regex-Mustern | Trefferzähler, Next/Prev, Single-/Replace-All, Auto-Switch aus `previewOnly`, zweizeilig auf iPhone | Ungültiger Regex crasht nie; Replace-All per Undo reversibel |
| **V20-M3-6:** iPadOS-Hardware-Tastaturkürzel & Menüleiste | `iOSKeyboardShortcutCatalog` / `AntiMarkiOSCommands` / `iOSActiveSceneActionsRegistry` | Bindings für Format, Modus, Suche, Folding, *Speichern unter…*; aktive Menüleisten-Aktionen ohne Retain-Cycle | 0 doppelte Chords; Undo/Redo in `previewOnly` strikt deaktiviert (`REG-01`) |
| **V20-M3-7 (`REG-02/03/04`):** `AntiMarkiOSShareExtension` App-Group & `antimark://`-E2E | Live Simulator App Group `group.de.antimark.shared` + `app.open("antimark://share?file=...")` | Echter App-Group-Container resolvt ohne Fallback; Dokument öffnet byte-identisch; Path-Traversal-URL löst sichtbaren Fehler-Alert aus | Path-Traversal blockiert (0 Editor-Öffnung, 0 `passwd`-Dokument); 0 zurückbleibende Temp-Dateien bei Erfolg/Fehler |
| **V20-M3-8 (`REG-05/06/07`):** Dual-Locale Vollabdeckung & Harness | `iPhone 17e` & `iPad Pro 13-inch (M5)` (DE & EN) + `./scripts/verify.sh` | DE & EN testen jeweils alle 5 Share-Formate, Share-Menü-Dateinamen-Header, Rename & Persistenz; `verify.sh` zeigt `DocumentIO` + `CoreMarkdown` | 0 unlokalisierte Keys, 0 Fremdsprachen-Leaks, 0 iPhone-Keyboard-Overflow, 2× aufeinanderfolgend grün |

## Nächste Arbeitsschritte
1. **Finalen unabhängigen QA-Re-Check für V2.0 M3** auf `feat/v2.0-ios-ipados-architecture` durchführen (gegen die geschlossenen Findings `QA-V20-M3-09` bis `QA-V20-M3-13`).
2. **Manuelle Real-Device-Checks (Auftraggeber, nach grünem QA-Re-Check):** iCloud-Drive-*Verlauf*, Ergonomie & Haptik, Split-View-Scroll-Sync, Folding, Hardware-Tastaturkürzel (`⌘`-Overlay) sowie eingehende `AntiMarkiOSShareExtension` aus Safari/Notizen/Dateien über signierte Hardware (`SignedRelease` / Team `Q5T8G47UPB`, App Group `group.de.antimark.shared`).
3. **V2.0 M4 — TestFlight / App Store Release-Pipeline:** Archive-Skript, Provisioning & Beta-Distribution vorbereiten.

## Offene Fragen / Blocker
- Keine technischen Blocker für den QA-Re-Check.
- **Offene manuelle Real-Device-Checks (bewusst nach QA-Re-Check):** iCloud-Drive-*Verlauf*, Haptik/Ergonomie sowie Aufruf von `AntiMarkiOSShareExtension` aus fremden iOS-/iPadOS-System-Share-Sheets auf signierter Hardware.
