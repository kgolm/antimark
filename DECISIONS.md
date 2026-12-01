# Architektur-Entscheidungen (ADRs): AntiMark

Kompakte Dokumentation der zentralen technischen Entscheidungen ab Version 1.0.

---

## ADR-001: Modulare 3-Schichten-Architektur & deklaratives `xcodegen`
- **Kontext:** Core-Logik, Dateisystem/Adapter und UI müssen strikt entkoppelt sein, damit externe Konverter (z. B. `pandoc`) ohne Eingriff in Editor/Parser ergänzt und Core-Logik schnell headless getestet werden kann.
- **Entscheidung:** Lokales Swift-Package `Packages/AntiMarkKit` mit zwei unabhängigen Library-Targets (`CoreMarkdown`, `DocumentIO`) plus natives macOS-App-Target (`AntiMarkApp`). Das `.xcodeproj` wird deklarativ aus `project.yml` via `xcodegen` generiert.
- **Konsequenz:** Compiler-erzwungene Modulgrenzen (kein AppKit/SwiftUI in `CoreMarkdown`/`DocumentIO`), Headless-Unit-Tests in ~2 ms über `swift test`, reproduzierbare Projektdatei.

## ADR-002: `swift-markdown` (`cmark-gfm`) & strikte Round-Trip-Invarianz
- **Kontext:** Apple-Notizen-Exporte enthalten spezifische Konstrukte (Trailing Double Spaces `  `, `#Tags`, `*`- vs. `-`-Listen, `![PDF](Attachments/*.pdf)`), und KI-Steuerungsdateien (`GEMINI.md`, `SPEC.md`) nutzen YAML-Frontmatter und H4–H6.
- **Entscheidung:** Kapselung von Apples offiziellem `swift-markdown` (`cmark-gfm`) hinter `CoreMarkdown.MarkdownEngine` für AST-Parsing, HTML-Rendering und AST-Positionsbestimmung – **ohne** automatische Re-Serialisierung beim Speichern. Der Editor arbeitet verlustfrei auf rohem UTF-8 (`isRichText = false`, Smart Quotes/Dashes deaktiviert); Checkbox-Klicks patchen ausschließlich das exakte `[ ]`/`[x]` der Zielzeile.
- **Konsequenz:** 100 % GFM-Konformität bei Tabellen/Checklisten/Strikethrough bei gleichzeitig byte-identischer Round-Trip-Treue für Apple Notes und KI-Dateien.

## ADR-003: Offline-`WKWebView` mit `WKURLSchemeHandler`, In-Place-DOM & Zeilen-Scroll-Sync
- **Kontext:** Komplexe GFM-Tabellen, lokale Bilder/Audio/PDFs und flüssiges Scroll-Sync sind in reinem SwiftUI eingeschränkt; `WKWebView.loadHTMLString` blockiert jedoch lokale `file://`-Subressourcen, und Voll-Reloads verursachen Scroll-Sprünge.
- **Entscheidung:**
  1. Eigener `WKURLSchemeHandler` (`antimark-asset://`), der lokale Pfade über `DocumentIO.AssetResolver` (NFC/NFD- & Prozent-Encoding-fest) direkt aus dem Dateisystem liefert – komplett offline, ohne temporäre HTML-Dateien.
  2. Einmaliges Laden der HTML/CSS-Hülle; alle Live-Updates und Checkbox-Klicks patchen `.markdown-body` in-place via `WKWebView.callAsyncJavaScript` (`antimarkUpdateBody`) unter Erhalt von `window.scrollY`.
  3. Stückweise lineare Scroll-Interpolation über `data-line`-Anker an Blöcken **und** inline Bildern/Anhängen (`MarkdownLineMapper` → `antimarkScrollToLine`).
- **Konsequenz:** Null Flackern, kein Scroll-Sprung beim Checkbox-Abhaken, präzise Synchronisation auch über hohe Bilder hinweg.

## ADR-004: `DocumentGroup` + weiterleitender `NSMenuDelegate`-Proxy (`FileMenuOrganizer`)
- **Kontext:** SwiftUIs `DocumentGroup` liefert natives macOS-Auto-Save, Versions und Recent Documents, versteckt jedoch *Save As…* hinter `Duplicate` (`⇧⌘S`) und baut das *File*-Menü bei jedem Öffnen in `menuNeedsUpdate` zurück.
- **Entscheidung:** Beibehaltung von `DocumentGroup` (kein eigener `NSDocumentController`-Nachbau) kombiniert mit einem schlanken, weiterleitenden `NSMenuDelegate`-Proxy (`FileMenuOrganizer`) auf dem *File*-Menü, der AntiMarks *Save As…* (`⇧⌘S`, inkl. optionaler `Attachments/`-Checkbox im `NSSavePanel`) direkt unter *Save* platziert und *Duplicate* auf `⌥⇧⌘S` legt.
- **Konsequenz:** Volle macOS-Dokumentfunktionen bei intuitiver *Save As…*-Ergonomie; abgesichert durch Host-App-Menütest und Live-XCUITest.

## ADR-005: Apple-Notes-Interoperabilitätsgrenzen (macOS 26+)
- **Kontext:** Manuelle Abnahme und Recherche ergaben zwei Plattformgrenzen von Apple Notizen (macOS 26+): `Import Markdown` ignoriert lokale Anhänge systemseitig, und Rich-Text-HTML/RTF-Paste erzeugt keine nativen Apple-Notes-Objektklassen für Checklisten/Zitate.
- **Entscheidung:** AntiMark garantiert verlustfreien Dateisystem-Umgang mit bestehenden Apple-Notes-Export-Ordnern (`Attachments/`), priorisiert für den bidirektionalen Zwischenablage-Austausch den verifizierten Markdown-Pfad (*Copy/Paste as Markdown* ↔ Apple Notes' *Als Markdown kopieren/einsetzen*) und bietet HTML/RTF neutral als *Copy as Rich Text (HTML/RTF)* für weitere macOS-Apps an.
- **Konsequenz:** Klare, realistische Spezifikation ohne brüchige Workarounds gegen proprietäre Apple-Notes-Interna.

## ADR-006: Programmatisches „Wublitz-Suite“-App-Icon (`DESIGN.md`)
- **Kontext:** Reproduzierbares, nativ wirkendes macOS-Icon mit wiederverwendbarem Familien-Erkennungsmerkmal („Wublitz-Signatur“) für künftige Suite-Apps ohne externe Grafik-Tools.
- **Entscheidung:** Programmatischer Swift/CoreGraphics-Generator (`scripts/generate_app_icon.swift`) mit Apples exakter Continuous-Squircle-Kurve (`SwiftUI.Path(..., style: .continuous)`), normierter `C¹`-stetiger S-Kurve (`WublitzDogEarGeometry`, Invariante `v ≥ u`) und automatisierter Ableitung aller 10 Auflösungen via `sips`/`iconutil` in `Assets.xcassets`.
- **Konsequenz:** Verlustfrei reproduzierbar, 0 Asset-Catalog-Warnungen, vollständige Design-Tokens in [DESIGN.md](DESIGN.md) für Folge-Apps dokumentiert.

## ADR-007: Automatisiertes Verification-Harness (`scripts/verify.sh` & `.githooks/pre-commit`)
- **Kontext:** Die Clean-Master-Policy und das Commit-Gate aus `GEMINI.md` sollen lokal deterministisch und mit minimalem Token-Aufwand durchgesetzt werden.
- **Entscheidung:** Zentrales Skript `scripts/verify.sh` (`set -euo pipefail`, `swift test` + `xcodebuild test | xcbeautify --quiet --is-ci`), eingebunden über versionierten Hook `.githooks/pre-commit` und aktiviert via `git config core.hooksPath .githooks`.
- **Konsequenz:** Jeder Commit durchläuft automatisch alle Unit-, Integrations- und UI-Tests mit kompakter Ausgabe und hartem Abbruch bei Fehlern.

## ADR-008: V1.1 Hybride Im-/Export-Strategie (Native `WKWebView`/PDFKit + Pandoc-Adapter)
- **Kontext:** Für V1.1 werden DOCX-, PDF-, Self-Contained-HTML- und RTF-Export sowie DOCX-, HTML-, RTF- und PDF-Import benötigt, ohne schwere LaTeX-/Typst-Abhängigkeiten zu erzwingen oder den Editor-Kern zu koppeln.
- **Entscheidung:**
  1. **PDF-Export nativ via `WKWebView.createPDF`** (`NativePDFExporter` mit forciert hellem Print-CSS `.printPDF` und `antimark-asset://`-Bildauflösung) für 1:1-Vorschau-Treue ohne externe PDF-Engine.
  2. **PDF-Import nativ via `PDFKit`** (`PDFKitImportAdapter`) als ehrlicher, seitenweise getrennter Markdown-Rohtext (`---`).
  3. **DOCX/HTML/RTF via `PandocExportAdapter` & `PandocImportAdapter`** in `DocumentIO` (asynchrone Ausführung über temporäre Ein-/Ausgabedateien statt 64KB-Pipe-Deadlock-Risiko, Stream-Umschreibung von Apple-Notes-`![PDF]` für DOCX/RTF, `--extract-media`-Normalisierung in `Attachments/`, optionales `--reference-doc` direkt im `NSSavePanel`, freundlicher Hinweisdialog mit `brew install pandoc` bei fehlendem Binary).
  4. **Deterministisches Mock-Skript-Harness** in `DocumentIOTests`, sodass `./scripts/verify.sh` auch ohne lokal installiertes `pandoc` alle CLI-Flags, Fehlerpfade und Media-Normalisierung prüft (ergänzt um einen Live-Smoke-Test, wenn `pandoc` lokal vorhanden ist).
- **Konsequenz:** Schlankes macOS-Deployment ohne Gigabyte-Abhängigkeiten, saubere Entkopplung und 100 % CI-/Pre-Commit-taugliche Testabdeckung.
