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
  1. **PDF-Export nativ via `WKWebView.createPDF`** (`NativePDFExporter` mit forciert hellem Print-CSS `.printPDF`): Strikte Trennung zwischen `assetURLResolver` (`antimark-asset://` für eingebettete Bilder) und `linkURLResolver` (standardkonforme `file://`-URLs für lokale Anhänge). Das Standard-`file://`-Linkverhalten wird bewusst beibehalten; Apples *Vorschau.app*-App-Sandbox blockiert lokale `file://`-Links systembedingt, während alternative PDF-Reader (z. B. Skim, Adobe Acrobat Reader) sie öffnen.
  2. **PDF-Import nativ via `PDFKit`** (`PDFKitImportAdapter`) als ehrlicher, seitenweise getrennter Markdown-Rohtext (`---`, ohne Bildextraktion).
  3. **DOCX/HTML/RTF via `PandocExportAdapter` & `PandocImportAdapter`** in `DocumentIO`:
     - Asynchrone Ausführung über temporäre Ein-/Ausgabedateien (kein 64KB-Pipe-Deadlock).
     - Einheitliche `Copy Attachments folder`-Option in allen vier Export-Dialogen (`DocumentStore.copySiblingAttachments`).
     - Stream-Pre-Processing von Apple-Notes-`![PDF]` für DOCX, HTML und RTF; HTML nutzt portable relative Links (`Attachments/...`), DOCX/RTF nutzen RFC-3986-kodierte `file://`-URLs (verhindert macOS `OSStatus -50`).
     - Beim Import Konvertierung von Pandocs mehrzeiligen Raw-HTML-`<img ... />`-Tags in natives Markdown sowie `/var`↔`/private/var`-feste, platzhalterbasierte `--extract-media`-Normalisierung in `Attachments/`.
     - Optionales `--reference-doc` direkt im `NSSavePanel`; freundlicher Hinweisdialog mit `brew install pandoc` bei fehlendem Binary.
  4. **Zweistufige Teststrategie:** Deterministisches Mock-Skript-Harness in `DocumentIOTests` (lauffähig auch ohne `pandoc`) **plus** permanente 8-Punkt-Real-Artefakt-E2E-Systemtest-Matrix in `AntiMarkTests` gegen `Fixtures/GoldenMaster/Attachments Note` (validiert PDF-Annotationen, HTML-DOM/Base64, DOCX-ZIP-`rels`, RTF-`HYPERLINK` und reale Re-Imports).
- **Konsequenz:** Schlankes macOS-Deployment ohne Gigabyte-Abhängigkeiten, saubere Entkopplung, dokumentierte macOS-Sandbox-Grenzen und hohe Regressionssicherheit gegen echte Tool-Ausgaben.

## ADR-009: V1.2 Apple-Pages-Bridge (`MD ↔ DOCX ↔ .pages`) & Pages-16-Kompatibilität
- **Kontext:** Apple `.pages`-Dateien nutzen ein proprietäres iWork-Archivformat (`.iwa`-Protobufs), das Pandoc nicht direkt liest/schreibt. Zudem hat Apple mit **Pages Creator Studio (Version 16.0)** Pfad und Bundle-ID von `/Applications/Pages.app` (`com.apple.iWork.Pages`) auf `/Applications/Pages Creator Studio.app` (`com.apple.Pages`) geändert.
- **Entscheidung:**
  1. **Zweistufige Bridge (`PagesExportAdapter` / `PagesImportAdapter`) in `DocumentIO`:** Wiederverwendung der bestehenden Pandoc-DOCX-Pipeline (`--reference-doc`, eingebettete Bilder, `![PDF]`-Pre-Processing, `Copy Attachments folder`, `linkBaseDirectoryURL`-Override für `file://`-Links auf das Export-Ziel) kombiniert mit einem injizierbaren `OSAScriptRunner` (30 s Timeout mit `SIGTERM`/`SIGKILL`, TCC-`-1743`- & Passwort-Erkennung, strikte `argv`-Pfadübergabe ohne Shell-Injection).
  2. **Dynamische Bundle-ID-Erkennung (`PagesLocator`):** Unterstützt automatisch Pages 16 (`com.apple.Pages`) und klassisches Pages 14 (`com.apple.iWork.Pages`).
  3. **Empirisch verifizierte Pages-16-AppleScript-Workarounds:**
     - `(POSIX file inputPosix) as alias` wird **außerhalb** des `tell application`-Blocks ausgewertet, damit macOS ein App-Sandbox-Leserecht-Token an Pages übergibt.
     - Der Rückgabewert von `open` ist in Pages 16 ein fehlerhafter Specifier (`«class     »`), der `save` (-1708) bzw. `export` (Foundation-Crash) zerstört; stattdessen identifiziert das Skript das neu geöffnete Dokument per Dokument-ID-Diff (`first document whose id is ...`) ohne unsicheren `document 1`-Fallback und schließt/beendet Pages nur dann (`quit` inkl. Beendigungs-Wait), wenn Pages vorher nicht lief und keine fremden Dokumente offen sind.
     - Da Pages 16 ein geöffnetes Dokument bereits in `every document` listet, bevor Fenster (`id = -1`), Seiten, `body text` und eventuelle nicht-blockierende Import-Warnfenster (z. B. entfernte `file://`-Links bei `.docx`-Import) vollständig initialisiert sind – und bei Kaltstart (`wasRunning == false`) macOS Window Restoration asynchron frühere Benutzerdokumente nachlädt –, identifizieren die Skripte ihr Zieldokument strikt über einen eindeutigen Staging-Dateinamen (`antimark-staging-<UUID>`) bzw. kanonischen Dateipfad (`inCanonicalPosix`), warten über `waitForDocumentReady` auf Seiten-/Text- und Fenster-Bereitschaft, schließen nur neu entstandene Nicht-Dokument-Warnfenster (`closeNewWarningWindows`) und verifizieren Dateischreiben sowie `close ... saving no` strikt auf das eigene Zieldokument (`cleanupOpenedArtifacts`), ohne vorbestehende oder wiederhergestellte Benutzerdokumente anzutasten.
  4. **Schnelle Container-Vorvalidierung (`PagesFileValidator`):** Erkennt defekte Nicht-ZIP-Dateien und verschlüsselte `.pages`-Archive vor dem Start von Pages.
  5. **Automatische macOS-Schriftnormalisierung (`DocxMacOSFontNormalizer`):** Ersetzt bei Standard-DOCX- und `.pages`-Exporten (sofern kein benutzerdefiniertes `--reference-doc` gewählt wurde) die fehlenden Windows-Schriften aus Pandocs Default-Template (`Aptos`, `Aptos Display`, `Calibri` → `Helvetica Neue`, `Consolas` → `Menlo`, `Cambria`/`Cambria Math` → `Georgia`, inkl. Deduplizierung von `word/fontTable.xml`), sodass Apple Pages ohne „Fehlende Schriften“-Warnung öffnet.
- **Konsequenz:** Vollständiger, regressionsgetesteter `.pages`-Im-/Export (T1–T7, F1–F5) inklusive Sonderzeichen/Umlauten, warnungsfreien macOS-Schriften und automatischem Schutz bestehender Pages-Benutzerdokumente.

## ADR-010: V1.3 Agentic-Steuerungsformate, eigene Regex-Such-/Cleanup-Engine & Offline-Hilfe
- **Kontext:** KI-Steuerungsdateien (`.md`, `.mdc`, `.prompt`) kombinieren Markdown mit YAML-Frontmatter und semantischen XML-Prompt-Tags (`<context>`, `<instructions>` u. a.). `swift-markdown` (CommonMark) interpretiert abschließendes `---` ohne Vorverarbeitung fälschlich als Setext-`<h2>` und verschluckt mehrzeilige XML-Tags als unformatierten `<pre class="raw-html">`-Block. Gleichzeitig unterstützt AppKits Standard-Find-Bar (`usesFindBar`) keine regulären Ausdrücke.
- **Entscheidung:**
  1. **Zeilentreue Vorsegmentierung in `CoreMarkdown` (`YAMLFrontmatterParser` + `XMLPromptBlockSupport`):** Extrahiertes Frontmatter und gematchte XML-Wrapper-Zeilen werden für den `swift-markdown`-Parser durch Leerzeilen ersetzt (identische Zeilenanzahl), sodass alle `data-line`-Scroll-Sync-Anker und interaktiven Checkbox-Indizes exakt mit den 1-basierten Editor-Zeilen übereinstimmen. Eine explizite HTML-Denylist verhindert, dass Standard- oder ausführbare HTML-Tags (`<script>`, `<iframe>`, `<style>`, `<div>`) jemals als Prompt-Container eingestuft werden.
  2. **`AgentContextBundleBuilder` in `DocumentIO`:** Erzeugt wohlgeformtes XML 1.0 (`<documents><document path="...">...</document></documents>`) mittels `CDATA`-Kapselung (inkl. deterministischem `]]]]><![CDATA[>`-Split bei literalem `]]>`), relativen Pfaden ohne `/Users/...`-Leak und automatischem Ausschluss von `.git` sowie Binärdateien.
  3. **Eigene `MarkdownSearchEngine` & `TextToMarkdownCleaner` in `CoreMarkdown`:** Deterministische UTF-16-Engine auf Basis von `NSRegularExpression` (inkl. `$1`-Capture-Groups) und zonenbewusste Text-zu-Markdown-Wiederherstellung (idempotent, schützt YAML, Fenced Code, XML-Tag-Zeilen, Tabellen, Bilder, Einzel-Flags `-v`/`-42` und Apple-Notes-Trailing-Spaces `  \n`), angebunden über `NSTextView.breakUndoCoalescing()` für atomares `⌘Z`-Undo.
  4. **100 % Offline-In-App-Hilfe (`HelpContentCatalog` + `HelpWindowController`):** Wiederverwendung von `MarkdownPreviewView` in einem eigenständigen, nicht-modalen Hilfefenster (`⌘?`) ohne externe Netzwerk-Abhängigkeiten.
- **Konsequenz:** Nahtloses Authoring von KI-Agenten-Dateien, verlustfreie Nachbereitung von PDF-/Office-Re-Imports, vollständige Regex-Suche mit atomarem Undo und lückenlose Testabdeckung (`V13-A1`–`A4`, `V13-S1`–`S4`, `V13-H1`–`H2`).

## ADR-011: V1.4 Agentic-Workflow-Polish, Bundle-Vorschau, Export-Präferenzen & sicheres Pandoc-Unescaping
- **Kontext:** Mit wachsendem Funktionsumfang für KI-Agenten-Workflows brauchten Vorlagen, XML-Wrapping und Kontext-Bundles eine klare Menü-Heimat, Transparenz über Kontextgröße/Token-Budget vor dem Export sowie dauerhafte Merker für wiederkehrende Export-Einstellungen (`--reference-doc`, *Copy Attachments*). Gleichzeitig hinterlassen DOCX-/Pages-Re-Imports via Pandoc typische Leerzeilen-Kaskaden und Backslash-Escapes (`E\-Mail`, `snake\_case`, `\'…\'`).
- **Entscheidung:**
  1. **Eigenes Top-Level-Menü `Agent` & `AgenticSnippetTemplates` (`CoreMarkdown`):** Einheitliche Bündelung aller Agentic-Befehle (ohne doppelte Shortcut-Besitzer). `insertYAMLFrontmatter` (`⌃⌥⌘Y`) prüft über `YAMLFrontmatterParser` strikt auf Idempotenz und vermeidet doppelte `---`-Blöcke.
  2. **Kontext-Bundle-Metriken & Vorschau (`AgentContextBundleStats` + `AgentContextPreviewWindowController`):** `AgentContextBundleResult` liefert exakte Dateizahlen, konkrete relative `skippedItems`, UTF-8-Bytes und eine transparente Token-Heuristik (`ceil(chars / 4)`). Der Multi-File-Export zeigt diese Vorschau vor *Save as XML…* / *Copy XML*, während `⌃⌥⌘C` für den Einzel-Dokument-Copy latenzfrei bleibt und die Größe als kurzlebige Statusleisten-Meldung einblendet.
  3. **Isolierbarer `ExportPreferencesStore` (`DocumentIO`):** Speichert `copyAttachments` und `--reference-doc` getrennt pro `DocumentFormat` über eine injizierbare `UserDefaults`-Instanz (sauber testbar ohne `UserDefaults.standard`-Verschmutzung) und erkennt verschobene/gelöschte Vorlagendateien automatisch mit nicht-blockierendem Fallback auf Pandoc-Default.
  4. **Erweitertes, idempotentes `TextToMarkdownCleaner`:** Reduziert `>= 3` Leerzeilen außerhalb von YAML/Fenced-Code auf 1 Leerzeile und glättet ausschließlich kontextuell sichere Pandoc-Escapes (außerhalb Inline-Code, Link-URLs, Tabellen, Zeilenanfangs-Syntax `\#`/`\-`/`1\.` und paariger `*`-Ausdrücke `2 \* 3 \* 4`), wobei Zeilen mit escapten Block-Markern beim Absatz-Reflow explizit geschützt werden.
- **Konsequenz:** Ergonomischer End-to-End-Workflow für KI-Steuerungsdateien und Office-Re-Imports, vollständig abgesichert durch die Vorab-Testmatrix `V14-P1`–`V14-H1`.

## ADR-012: V1.5 Zweisprachige Lokalisierung (`en`/`de`), About-Box, Portabilitäts- & Marken-Leitplanken
- **Kontext:** Als vorläufiger Abschluss der Ausbaustufe V1.x sollte AntiMark auf deutschsprachigen Macs vollständig auf Deutsch erscheinen (bei vollem Erhalt der englischen Sprache), eine eigene About-Box mit konsistentem Copyright & englischer Tagline bieten, praxisnahe Best Practices in der Offline-Hilfe verankern sowie die Basis für Portierungen auf andere OSes und Folge-Apps der Wublitz-Suite dokumentieren.
- **Entscheidung:**
  1. **Klartext-`.lproj`-Lokalisierung + typisiertes `L10n` (`AntiMarkApp`) & `AppLocale` (`CoreMarkdown`/`DocumentIO`):** Verwendung klassischer, diff-freundlicher `en.lproj`/`de.lproj/Localizable.strings` + `InfoPlist.strings` (ohne IDE-abhängige `.xcstrings`-Kompilierüberraschungen), ergänzt um `AppLocale.resolved(from:)` in `AntiMarkKit` für deterministisch testbare Hilfe-, Linter- und Fehlertexte. `FileMenuOrganizer` erkennt sowohl *Save As…* als auch *Sichern unter…* sprachneutral. Eingefügte Agentic-Vorlagentexte bleiben bewusst auf Englisch.
  2. **Eigenes About-Fenster (`AboutWindowController` / `AboutPanelModel`):** Ersetzt Apples Standard-About-Panel über `CommandGroup(replacing: .appInfo)` und garantiert in beiden Sprachen eine saubere Darstellung von App-Icon, Version/Build, `© 2026 Kilian Golm` und der unveränderten englischen Tagline.
  3. **Portabilität & Wublitz-Brand-Assets (`docs/PORTABILITY.md`, `docs/design/`):** Explizite Schichttrennung zwischen OS-unabhängigen Formaten/Regeln und macOS-Adaptern sowie 4 maßgenaue, `XMLParser`-validierte SVG-Referenzbausteine abgeleitet aus `scripts/generate_app_icon.swift`.
  4. **Dual-Locale-UI-E2E-Absicherung:** `AntiMarkUITests` startet die App explizit mit `-AppleLanguages (en)` **und** `-AppleLanguages (de)` und verifiziert Menüs, *Sichern unter…*, `Agent`-Menü, Offline-Hilfe und About-Box in beiden Sprachen.
- **Konsequenz:** Produktionsreife, vollständig zweisprachige macOS-Anwendung (V1.5) mit automatisiert geprüfter Übersetzungsparität, verifizierten Vektor-Markenbausteinen und klarer Portierungs-Blaupause (`V15-H1`, `V15-L1`–`L3`, `V15-A1`, `V15-D1`).
