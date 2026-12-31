# Spezifikation: AntiMark (macOS Markdown Editor)

## 1. Zielsetzung
Entwicklung einer nativen, produktionstauglichen macOS-Anwendung namens **AntiMark** zum Erstellen, Bearbeiten und Verwalten von Markdown-Dokumenten – speziell optimiert für das Zusammenspiel mit **Apple Notizen** sowie für Markdown-Steuerungsdateien von KI-Agenten (`GEMINI.md`, `AGENTS.md`, `SPEC.md`).

## 2. Kernfunktionen (MVP / Version 1.0)
- **Two-Pane-Design:** Synchronisierte Split-View-Ansicht (zeilenbasierte, anker-interpolierte Scroll-Synchronisation) mit dem Markdown-Quelltext-Editor links und der gerenderten Live-Vorschau rechts (inkl. Option zum Ein-/Ausblenden einer Pane sowie In-place-DOM-Updates ohne Scroll-Sprung beim Abhaken von Checklisten).
- **Apple-Notizen-Kompatibilität (Dateisystem & Struktur):**
  - Verzeichnisse/Bündel, die aus Apple Notizen als Markdown exportiert wurden (inklusive eingebetteter Bilder, PDFs, Audio und Dokumente in `Attachments/`), müssen sich ohne Veränderung der Ordner- und Linkstruktur öffnen, bearbeiten und speichern lassen (inkl. *Save As…* mit optionaler Mitkopie des `Attachments/`-Ordners).
  - *Hinweis zur Systemgrenze (macOS 26+):* Apple Notizen' nativer *Import Markdown* ignoriert lokale Anhänge systemseitig selbst im reinen Apple-Notizen-Round-Trip; ein automatischer Re-Import lokaler Anhänge in Apple Notizen ist daher nicht Bestandteil von V1.
- **Apple-Notizen-Kompatibilität (Zwischenablage):**
  - Nahtloses Kopieren und Einfügen zwischen AntiMark und Apple Notizen über die expliziten Befehle *„Als Markdown kopieren“* (`⇧⌥⌘C`) und *„Als Markdown einsetzen“* (`⇧⌥⌘V`) im Zusammenspiel mit Apple Notizen' eigenem *„Als Markdown kopieren / einsetzen“*, ergänzt durch *„Copy as Rich Text (HTML/RTF)“* (`⌥⌘C`) für weitere macOS-Apps sowie automatische Bild-Ablage nach `Attachments/<UUID>.png`.
- **Bedienung & Hotkeys (macOS-nativ):**
  - Ergonomie, Navigation und Tastaturkürzel orientieren sich eng an Apple Notizen (`⇧⌘T` H1, `⇧⌘H` H2, `⇧⌘J` H3, `⇧⌘B` Body, `⌘B` Fett, `⌘I` Kursiv, `⇧⌘X` Durchgestrichen, `⇧⌘M` Monospace, `⇧⌘L` Checkliste, `⇧⌘U` Checkliste abhaken, `⌘K` Link).
  - Standardkonformes macOS-Verhalten (Fenster-Management, Datei-Dialoge inkl. *Save As…* `⇧⌘S`, Zuletzt benutzt, Auto-Save/Versions, Dark/Light Mode).
- **Funktionsumfang Markdown (V1):**
  - Alle von Apple Notizen unterstützten Markdown-Elemente: Überschriften (H1–H3, sowie H4–H6 und YAML-Frontmatter für KI-Dateien), Fett, Kursiv, Durchgestrichen, Monospace/Code-Blöcke, Aufzählungslisten (`*`), Spiegelstrichlisten (`-`), nummerierte Listen, Checklisten (`- [ ]` / `- [x]`), Blockquotes, Links, Tabellen, `#Tags` und lokale Bilder/Anhänge.

## 3. Erweiterungen Version 1.1 (Import & Export via Pandoc / PDFKit / WKWebView)
- **Export-Formate (*File → Export*):**
  - **PDF (`.pdf`):** Nativer Export über `WKWebView.createPDF` direkt aus AntiMarks Vorschau-Renderer mit hellem Druck-CSS (1:1-Vorschau-Optik inkl. lokaler Bilder, Tabellen, Checklisten und `#Tags`, ohne externe PDF-Engine) und standardkonformen `file://`-Links für Anhänge. *(Hinweis zur Systemgrenze: Apple Vorschau.app blockiert lokale `file://`-Links durch seine App-Sandbox; alternative Reader wie Skim oder Adobe Acrobat öffnen sie normal. Für eine künftige Hilfe/Doku sowie einen optionalen Export-Hinweis bei vorhandenen Attachments vormerken.)*
  - **Word (`.docx`):** Export via `PandocExportAdapter` (`-f gfm`, `--resource-path`), inklusive automatischem Stream-Pre-Processing für Apple-Notes-PDF-Links (`![label](*.pdf)` → `[label](*.pdf)` ohne Veränderung der Quelldatei), `file://`-Linkauflösung für lokale Anhänge sowie optionaler Auswahl einer `--reference-doc`-Vorlage direkt im `NSSavePanel`.
  - **HTML self-contained (`.html`):** Portabler Einzeldatei-Export via `PandocExportAdapter` (`--standalone --embed-resources`) mit eingebetteten Bildern und relativen `Attachments/`-Links (überlebt Verschieben/Umbenennen).
  - **Rich Text (`.rtf`):** Export via `PandocExportAdapter` (`--standalone`) mit `file://`-Linkauflösung für lokale Anhänge.
  - **Anhangs-Mitnahme:** Alle vier Export-Dialoge bieten standardmäßig die Option *„Copy Attachments folder“*, um den zugehörigen `Attachments/`-Ordner beim Export in ein anderes Verzeichnis mitzukopieren.
- **Import-Formate (*File → Import…*):**
  - **DOCX, HTML, RTF → Markdown:** Über `PandocImportAdapter` (`-t gfm --wrap=none --extract-media`). Der Benutzer wählt Quelldatei und Ziel-`.md`; Raw-HTML-`<img>`-Tags werden in natives Markdown überführt, extrahierte Medien sauber in den lokalen `Attachments/`-Ordner normalisiert (`Attachments/<datei>`), und das neue Dokument öffnet sich direkt in AntiMark.
  - **PDF → Markdown (Rohtext):** Über nativen `PDFKitImportAdapter` (`PDFKit`) als seitenweise extrahierter Rohtext mit klaren Absatz- und Seitentrennungen (`---`), bewusst ohne semantische Struktur-Rekonstruktion oder Bildextraktion.
- **Robustheit, UX & Qualitätssicherung:**
  - Alle Import-/Export-Menüpunkte bleiben sichtbar und klickbar. Ist `pandoc` lokal nicht installiert, zeigt AntiMark einen klaren Hinweisdialog inklusive Installationsbefehl (`brew install pandoc`) und Kopier-Button.
  - Externe Konverter-Aufrufe laufen asynchron außerhalb des Main-Threads mit dezenter Fortschrittsanzeige in der Statusleiste.
  - Automatisierte Tests umfassen sowohl ein deterministisches Mock-Skript-Harness (unabhängig von lokaler `pandoc`-Installation) als auch eine permanente 8-Punkt-Real-Artefakt-E2E-Systemtest-Matrix gegen `Fixtures/GoldenMaster/Attachments Note` in `./scripts/verify.sh`.

## 4. Erweiterungen Version 1.2 (Apple-Pages-Bridge `.pages`)
- **Architektur & Erkennung:**
  - Erweiterung der `DocumentIO`-Adapter-Schicht um `DocumentFormat.pages`, `PagesLocator`, `PagesExportAdapter` und `PagesImportAdapter` – vollständig entkoppelt vom Editor-Kern (`CoreMarkdown`).
  - Dynamische Erkennung der lokal installierten Apple-Pages-Version über Bundle-ID (`com.apple.Pages` für Pages 16 / Creator Studio sowie Fallback `com.apple.iWork.Pages` für Pages 14.x) und bekannte App-Pfade (`/Applications/Pages Creator Studio.app`, `/Applications/Pages.app`). Ansprache im `osascript`-Runner ausschließlich über die aufgelöste Bundle-ID und `argv`-Übergabe (immun gegen Leerzeichen, Umlaute, Sonderzeichen und Shell-Injection).
- **Export (`Markdown → DOCX → .pages`):**
  - *File → Export → Export as Apple Pages (.pages)…* erzeugt über `PandocExportAdapter` ein temporäres `.docx` (inkl. eingebetteter Bilder, `![PDF]`-Pre-Processing, `file://`-Anhangslinks und optionaler `--reference-doc`-Vorlage im `NSSavePanel`), öffnet es via `osascript` in Apple Pages, speichert nativ als `.pages`-Dokument und räumt alle temporären Staging-Dateien zuverlässig auf.
  - Option *„Copy Attachments folder“* im Export-Dialog verhält sich identisch zum DOCX-Export.
- **Import (`.pages → DOCX → Markdown`):**
  - *File → Import…* (`⇧⌘I`) akzeptiert zusätzlich `.pages`-Dokumente, exportiert diese via `osascript` in Apple Pages in ein temporäres `.docx` und übergibt es an `PandocImportAdapter` (`-t gfm --wrap=none --extract-media`, Raw-HTML-`<img>`-Konvertierung und Normalisierung aller extrahierten Bilder nach `Attachments/`).
- **App-Lifecycle, Timeouts & Fehlerbehandlung:**
  - War Apple Pages vor der Konvertierung **nicht** gestartet und sind nach dem Schließen des temporären Dokuments keine weiteren Dokumente offen, beendet AntiMark Pages sauber (`quit`). Bereits geöffnete Benutzerdokumente in Pages bleiben stets unberührt.
  - Harter Prozess-Timeout von **30 Sekunden** pro `osascript`-Lauf mit deterministischem Prozess-Abbruch (`SIGTERM`/`SIGKILL`) und Temp-Cleanup.
  - Klare Fehlerbehandlung & Hinweisdialoge bei fehlendem `pandoc`, fehlendem Apple Pages, verweigerter macOS-Automation-Berechtigung (`NSAppleEventsUsageDescription` / TCC `-1743` inkl. Direkt-Button zu *Systemeinstellungen → Datenschutz & Sicherheit → Automation*), ungültigen/defekten sowie passwortgeschützten `.pages`-Dateien.
- **Qualitätssicherung (Vorab-Testmatrix T1–T7):**
  - Unit-/Mock-Tests (T1–T3) in `DocumentIOTests` + echte Live-Artefakt-E2E-Tests (T4–T7) in `AntiMarkTests`, standardmäßig aktiv in `./scripts/verify.sh`.

## 5. Erweiterungen Version 1.3 (Agentic-Steuerungsformate, Search & Replace / Cleanup & In-App-Hilfe)
- **Agentic-Steuerungsformate:**
  - **Dateiendungen:** Neben `.md`, `.markdown` und `.mdown` registriert AntiMark auch `.mdc` und `.prompt` als native Markdown-Textdokumente.
  - **YAML-Frontmatter (`--- ... ---`):** Deterministische Erkennung am Dateianfang (ohne Verwechslung mit Thematic Breaks `---` im Dokumentkörper oder in Fenced Code Blocks), dediziertes Syntax-Highlighting (Begrenzer, Keys, Skalare, Kommentare) und ein rein lesender Struktur-/Syntax-Linter (ungeschlossenes `---`, Tab-Einrückung, fehlender `:`, unbalancierte Quotes, doppelte Top-Level-Keys) mit dezentem Statusleisten-Badge/Popover inkl. Zeilennummern. In Live-Vorschau und nativem PDF-Export wird valides Frontmatter als kompakte Metadaten-Karte oberhalb des Dokuments dargestellt (statt Setext-`<h2>`-Fehlinterpretation), beim *Copy as Rich Text* für Apple Notizen ausgeblendet und beim Pandoc-Export unverändert durchgereicht.
  - **Semantische XML-Prompt-Tags:** Syntax-Highlighting im Editor, sicheres Container-Rendering in Vorschau/PDF für gepaarte XML-Prompt-Blöcke außerhalb von Codeblöcken (mit `<tag>`-Header-Badge und vollständig gerendertem Innen-Markdown inkl. Listen, Tabellen, Codeblöcken und `data-line`-Scroll-Sync; HTML-Gefahren-Tags wie `<script>`, `<iframe>`, `<style>` und Event-Handler bleiben strikt gesperrt/escaped) sowie die Aktion *Format → Wrap in XML Tag* (5 Presets `<context>`, `<instructions>`, `<constraints>`, `<example>`, `<output_format>` + *Custom Tag…* via `⌃⌘X`, atomarer `⌘Z`-Undo-Schritt).
  - **Agent-Kontext-Bundle (XML):** *Edit → Copy as Agent XML Context* (`⌃⌥⌘C`) für das aktuelle Dokument sowie *File → Export → Agent Context Bundle (.xml)…* mit Mehrfachauswahl von Dateien und/oder Ordnern (`<documents><document path="...">...</document></documents>`, relative Pfade ohne Home-Directory-Leak, Ausschluss versteckter Ordner wie `.git` und Binärdateien, wohlgeformte XML-Serialisierung via `CDATA` inkl. sicherem Split bei literalem `]]>` / `</document>`).
- **Search & Replace + Text-zu-Markdown-Wiederherstellung:**
  - **Suchen & Ersetzen (`⌘F` / `⌥⌘F`):** Native Inline-Such-/Ersetzen-Leiste oberhalb des Editors (`⌘G` / `⇧⌘G` Vor/Zurück, `Esc` Schließen) mit Toggles für *Regex* (`NSRegularExpression` inkl. `$1`-Capture-Groups und inline Fehlerindikator ohne Modal-Alert) und *Case Sensitive* (`Aa`), Trefferzähler sowie atomarem `⌘Z`-Undo für *Replace* und *Replace All* (automatischer Wechsel von *Preview Only* auf *Split View*).
  - **Text-zu-Markdown-Bereinigung (`⌃⇧⌘M`):** *Format → Clean Up Text to Markdown* auf Auswahl oder Gesamtdokument (atomarer `⌘Z`-Undo-Schritt, idempotent). Konvertiert flache Aufzählungen (`• `, `◦ `, `▪ `, `– `, `— ` sowie `>= 2` aufeinanderfolgende `-zeile`-Zeilen ohne Leerzeichen), flache Checkboxen (`☐ `, `☑ `) und Klammer-Nummerierungen (`1) `, `(1) `) in GFM, ergänzt fehlende Leerzeilen um Listen und führt harte Zeilenumbrüche innerhalb reiner Fließtext-Absätze zusammen – unter striktem Schutz von YAML-Frontmatter, Fenced Code Blocks, XML-Tag-Zeilen, Überschriften, Tabellen, Blockquotes, Bildern/Attachments, einzelnen Flags/Zahlen (`-v`, `-42`) und Apple-Notes-Zeilenumbrüchen (`  \n`).
- **Kompakte In-App-Hilfe (`Help`) & PDF-Sandbox-Hinweis:**
  - Vollständig offline gerendertes, nicht-modales Hilfefenster (*Help → AntiMark Help*, `⌘?`) auf Basis von `CoreMarkdown` (auf Englisch, konsistent zur App-UI) mit Themen-Seitenleiste zu Im-/Export (Apple Notes, Pandoc/DOCX, Apple Pages, PDF/*Vorschau.app*-Sandbox), Tastaturkürzeln, Search/Regex/Cleanup und Agentic-Formaten.
  - Zusätzlich dezenter Hinweis im PDF-Export-Dialog, sobald lokale `Attachments/` vorhanden sind (Apple *Vorschau.app* blockiert lokale `file://`-Links sandbox-bedingt).
- **Qualitätssicherung (Vorab-Testmatrix V13-A1–A4, V13-S1–S4, V13-H1–H2):**
  - Unit-/Fehlerpfad-Tests, echte Artefakt-/XMLParser-/PDF-/UI-E2E-Tests und explizite Negative Assertions, standardmäßig aktiv in `./scripts/verify.sh`.

## 6. Erweiterungen Version 1.4 (Agentic-Workflow-Polish, Bundle-Vorschau, Export-Voreinstellungen & erweitertes Cleanup)
- **Eigenes Top-Level-Menü `Agent` & Vorlagen:**
  - Bündelung der Agentic-Befehle in einem eigenen Menüleisten-Eintrag **`Agent`** (zwischen `Format` und `View`): *Insert YAML Frontmatter* (`⌃⌥⌘Y`), *Insert Template* (*Structured Agent Prompt* mit `<role>`/`<context>`/`<task>`/`<constraints>`/`<output_format>`, *Pre-Code Test Matrix*, *Agent Skill / Rule Skeleton*), *Wrap in XML Tag* (5 Presets + *Custom XML Tag…* `⌃⌘X`), *Copy as Agent XML Context* (`⌃⌥⌘C`) sowie *Export Agent Context Bundle (.xml)…* (zusätzlich weiterhin unter *File → Export* erreichbar).
  - **YAML-Frontmatter-Quick-Insert (`⌃⌥⌘Y`):** Fügt am Dokumentanfang ein minimales, valides YAML-Frontmatter (`name` aus Dateiname vorbelegt, `description: ""`) als einzelnen `⌘Z`-Undo-Schritt ein – strikt idempotent (No-op, falls bereits ein Frontmatter oder ungeschlossenes `---` am Dokumentanfang existiert).
- **Kontext-Bundle-Vorschau & Größen-/Token-Schätzung:**
  - `AgentContextBundleResult` berechnet deterministische `AgentContextBundleStats` (enthaltene Dateien inkl. Zeichen-/Token-Breakdown pro Datei, konkrete Liste übersprungener Einträge wie `.git`/Binärdateien, Gesamtzeichenzahl, UTF-8-Bytes und grobe Token-Schätzung `ceil(chars / 4)`).
  - *Export Agent Context Bundle (.xml)…* zeigt vor dem Speichern eine kompakte Vorschau mit Dateiliste, Skip-Übersicht, Gesamtsumme (`chars` / `~tokens`) sowie den Aktionen *Save as XML…*, *Copy XML* und *Cancel*.
  - *Copy as Agent XML Context* (`⌃⌥⌘C`) bleibt ein sofortiger 1-Tastendruck-Copy und zeigt die kopierte Größe/Token-Schätzung dezent in der Statusleiste an.
- **Export-Voreinstellungen & erweitertes Text-to-Markdown-Cleanup:**
  - **`ExportPreferencesStore` (`DocumentIO`):** Merkt sich *Copy Attachments folder* sowie `--reference-doc` getrennt pro Export-Format (`pdf`, `docx`, `pages`, `html`, `rtf`) über `UserDefaults`. Wurde eine gemerkte `--reference-doc`-Datei verschoben oder gelöscht, fällt der Export-Dialog automatisch auf *Pandoc default* zurück, bereinigt den veralteten Eintrag und zeigt einen dezenten Hinweis im Dialog an.
  - **Erweiterte Cleanup-Regeln in `TextToMarkdownCleaner` (`⌃⇧⌘M`):** Reduziert `>= 3` aufeinanderfolgende Leerzeilen im Fließtext auf `1` Leerzeile und glättet sichere Pandoc-DOCX/Pages-Backslash-Escapes (`\'`, `\"`, zeilen-/wortinterne `\-`, `\_`, `\#`, `\.` sowie isolierte `\*`) – streng außerhalb von YAML-Frontmatter, Fenced Code Blocks, Inline-Code, URLs/Links, XML-Tag-Zeilen, Tabellen und unter Schutz von Zeilenanfangs-Syntax (`\#`, `\-`, `1\.`), paarigen Asterisk-Ausdrücken (`2 \* 3 \* 4`) und Apple-Notes-Trailing-Spaces (`  \n`).
- **In-App-Hilfe & Qualitätssicherung:**
  - Englische Aktualisierung von `HelpContentCatalog` um alle V1.4-Funktionen und Shortcuts.
  - Komplette Vorab-Testmatrix **V14-P1–P2**, **V14-B1–B2**, **V14-E1–E2**, **V14-C1–C2** und **V14-H1** in `./scripts/verify.sh`.

## 7. Erweiterungen Version 1.5 (Best Practices Guide, About-Box, Deutsche Lokalisierung, Portabilität & Marken-Leitplanken)
- **Best Practices Guide in der In-App-Hilfe:**
  - Neues praxisnahes Hilfe-Kapitel (*Best Practices* / *Best Practices & Workflows*) in Englisch und Deutsch mit 5 konkreten Playbooks: Prompt-Snippets in Apple Notes verwalten, Web-/PDF-/Office-Prompts übernehmen & bereinigen (`⌃⇧⌘M` + Regex), Prompts iterativ mit KI verfeinern (`<role>/<context>/<task>/<constraints>/<output_format>`), Format-Auswahl für Im-/Export (HTML self-contained vs. PDF/*Vorschau.app* vs. DOCX vs. Pages) sowie Steuerung von KI-Agenten (YAML-Frontmatter `⌃⌥⌘Y`, `.mdc`/`.prompt`, Vorab-Testmatrix, `<documents>`-Bundles mit Token-Vorschau).
- **About-Box:**
  - Eigenes kompaktes macOS-About-Fenster (*About AntiMark* / *Über AntiMark*) mit App-Icon, Version & Build (`1.5.0 (Build 6)`), der unverändert englischen Tagline *„A lean, native Markdown editor built for agentic workflows.“* sowie `© 2026 Kilian Golm` (ebenso in `Info.plist` `NSHumanReadableCopyright`).
- **Vollständige zweisprachige Lokalisierung (Englisch & Deutsch):**
  - `en.lproj/Localizable.strings`, `de.lproj/Localizable.strings` und `de.lproj/InfoPlist.strings` plus `CFBundleLocalizations = ["en", "de"]` für alle Menüs, Dialoge, Statusleisten-Meldungen, Warnungen und die About-Box.
  - Sprachneutraler `FileMenuOrganizer` (erkennt sowohl *Save As…* als auch *Sichern unter…* exakt unterhalb von *Save* / *Sichern*).
  - Deterministisches `AppLocale` (`.english` / `.german`) in `CoreMarkdown` und `DocumentIO` für lokalisierte In-App-Hilfe, YAML-Frontmatter-Diagnostics und `AdapterError`-Meldungen; eingefügte Agentic-Vorlagentexte bleiben bewusst auf Englisch.
- **Portabilitäts-Dokumentation (`docs/PORTABILITY.md`):**
  - Klare Abgrenzung zwischen OS-unabhängigen Kernformaten/-regeln (Markdown, YAML-Frontmatter, XML-Prompt-Tags, `<documents>`-Bundles, `TextToMarkdownCleaner`) und macOS-spezifischen Adaptern (`AppKit`, `WKWebView`, `PDFKit`, `osascript`/Pages, `UserDefaults`) inkl. Portierungs-Referenz für Windows/Linux/Cross-Platform.
- **Visuelle Marken- & Icon-Leitplanken (`docs/design/`):**
  - `docs/design/BRAND_ASSETS_GUIDE.md` sowie 4 `XMLParser`-validierte SVG-Referenzbausteine (`wublitz-signature.svg`, `agent-dot.svg`, `wublitz-suite-base-template.svg`, `antimark-icon-master.svg`), maßgenau abgeleitet aus `DESIGN.md` und `scripts/generate_app_icon.swift`.
- **Qualitätssicherung (Vorab-Testmatrix V15-H1, V15-L1–L3, V15-A1, V15-D1):**
  - Unit-, Parity-, SVG-XMLParser- sowie Dual-Locale-UI-E2E-Tests (`-AppleLanguages (en)` und `(de)`), standardmäßig aktiv in `./scripts/verify.sh`.

## 8. Erweiterungen Version 1.6 (Collapse / Expand für Überschriften & XML-Prompt-Tags)
- **Strukturerkennung & Faltregionen (`CoreMarkdown`):**
  - **Überschriften (`#`–`######`):** Jede Überschrift mit mindestens einer Folgezeile faltet bis unmittelbar vor die nächste Überschrift gleicher oder höherer Ebene (inkl. sauberer Behandlung verschachtelter Unterüberschriften). Überschriften innerhalb eines gepaarten XML-Prompt-Blocks falten höchstens bis vor das zugehörige schließende XML-Tag.
  - **Gepaarte XML-Prompt-Tags (`<tag>...</tag>`):** Mehrzeilige, wohlgeformte semantische XML-Prompt-Blöcke außerhalb von Codeblöcken falten ihren gesamten Körper bis einschließlich des schließenden Tags (die öffnende `<tag>`-Zeile bleibt als Kopfzeile sichtbar).
  - **Geschützte Bereiche:** YAML-Frontmatter (`--- ... ---`), `#`-Kommentare oder XML-Tags in Fenced Code Blocks (` ``` ` / `~~~`), einzeilige XML-Tags (`<tag>Inhalt</tag>`), ungeschlossene Tags sowie ausgeschlossene HTML-/Gefahren-Tags (`<script>`, `<iframe>`, `<div>` u. a.) erzeugen niemals Faltregionen.
- **Verlustfreier Editor- & Session-Zustand (`AntiMarkApp`):**
  - **Reiner View-Zustand (AppKit TextKit 1 `NSLayoutManagerDelegate`):** Eingeklappte Zeilen werden rein im Layout ausgeblendet, ohne `textView.string` oder `MarkdownDocument.text` jemals zu verändern – **0 Bytes Textänderung, kein Dirty-State, keine Undo-Einträge**. Alle Exporte (PDF, DOCX, Pages, HTML, RTF) und `<documents>`-Agent-Bundles bleiben stets zu 100 % vollständig.
  - **Apple-Notizen-inspirierte Gutter-UX:** Alle klappbaren Überschriften und XML-Prompt-Tags zeigen links permanent einen dezenten Apple-Notizen-Chevron (`⌄` ausgeklappt, bei Hover/Fokus kräftiger; `›` in Akzentfarbe eingeklappt inkl. rechts innerhalb der sichtbaren Fensterbreite geclamptem, klickbarem `⋯`-Indikator).
  - **Menü & Tastaturkürzel (*Darstellung → Einklappen* / *View → Folding*):** *Abschnitt ein-/ausklappen* (`⌃⌥F`), *Abschnitt einklappen* (`⌥⌘←`), *Abschnitt ausklappen* (`⌥⌘→`), *Alle einklappen* (`⌥⇧⌘←`), *Alle ausklappen* (`⌥⇧⌘→`).
  - **Auto-Reveal & Editier-Sicherheit:** Suchen (`⌘G`/`⇧⌘G`), einzelnes Ersetzen, YAML-Diagnose-Sprung sowie Cursor-Bewegung/Bearbeitung innerhalb eines eingeklappten Bereichs klappen den betroffenen Bereich automatisch auf; *Alle ersetzen* (*Replace All*) bearbeitet das gesamte Dokument atomar (`⌘Z`-fähig).
- **Bidirektionale Live-Vorschau & `data-line`-Scroll-Sync:**
  - Eingeklappte Überschriften und XML-Prompt-Blöcke werden in der Live-Vorschau konsistent eingeklappt dargestellt (inkl. klickbarem Klapp-Pfeil, bidirektional synchronisiert mit dem Editor über `WKScriptMessageHandler`), während `data-line`-Scroll-Sync und Checkbox-Indizes der sichtbaren Blöcke konsistent bleiben.
- **Zweisprachige Hilfe, Lokalisierung & Qualitätssicherung:**
  - Vollständige EN-/DE-Lokalisierung aller neuen Menüpunkte, Hilfetexte und Tastaturkürzel; Vorab-Testmatrix **V16-F1–F2**, **V16-E1**, **V16-P1**, **V16-U1** und **V16-H1** standardmäßig aktiv in `./scripts/verify.sh`.

## 9. Erweiterungen Version 1.7 (macOS Share Sheet: Eingehend & Ausgehend)
- **Eingehendes Share Sheet (macOS Share Extension: *Share to AntiMark* / *An AntiMark senden*):**
  - Neues App-Extension-Target (`AntiMarkShareExtension.appex`, `com.apple.share-services`, eingebettet unter `AntiMark.app/Contents/PlugIns/`) deklarativ über `project.yml` / `xcodegen`, damit AntiMark im System-„Teilen“-Menü von Apple Notizen, Safari, Finder, Mail u. a. erscheint.
  - **Direkte 1-Klick-Übergabe:** Kein Zwischen-Sheet in der Extension; geteilter Inhalt wird unmittelbar an die Haupt-App übergeben.
  - **Unterstützte Eingabetypen & Verhalten in AntiMark:**
    - **Plain Text, Markdown, Rich Text (HTML / RTF) & Web-URLs (z. B. Apple Notizen, Safari, Mail):** Öffnet stets als **neues, ungesichertes AntiMark-Dokument** (Raw-Markdown byte-identisch ohne Umformatierung; HTML/RTF über `HTMLToMarkdownConverter`; Web-URLs als `[Seitentitel](URL)` inkl. optionaler Textpassage). Bestehende offene Dokumente werden nie ungefragt überschrieben.
    - **Native Text-/Markdown-Dateien (`.md`, `.markdown`, `.mdown`, `.mdc`, `.prompt`, `.txt`):** Öffnet die Originaldatei direkt in AntiMark (`openDocument`), damit Speicherort und vorhandener `Attachments/`-Ordner erhalten bleiben (flüchtige Temp-Dateien aus fremden App-Containern werden stattdessen als neues ungesichertes Dokument geöffnet).
    - **Importierbare Fremdformate:** `.docx`, `.pages`, `.html` und `.rtf` nutzen die bestehenden `DocumentIO`-Import-Adapter inklusive Ziel-`.md`-Save-Dialog (und `Attachments/`-Extraktion); `.pdf` wird via `PDFKitImportAdapter` direkt als neues, ungesichertes Markdown-Dokument geöffnet. Nicht unterstützte Binärdateien liefern eine klare lokalisierte Fehlermeldung.
  - **Sandbox- & Ad-Hoc-konformer Handoff (`ShareHandoffStore` in `DocumentIO`):** Die Extension läuft systembedingt sandboxed (`com.apple.security.app-sandbox = true`) ohne App-Group-Entitlements (kompatibel mit ad-hoc-Signatur `CODE_SIGN_IDENTITY = "-"` ohne bezahltes Developer-Team), schreibt ein strukturiertes JSON-Handoff-Paket in ihr eigenes Sandbox-`tmp`-Verzeichnis und startet die unsandboxed Haupt-App über das registrierte URL-Scheme `antimark://share?file=...`. AntiMark validiert den Handoff-Pfad strikt gegen Path-Traversal/Fremdpfade, verarbeitet die Nutzdaten und räumt die Staging-Datei unmittelbar auf. Die Handoff-Schicht ist für spätere App-Groups-Nutzung austauschbar gekapselt.
- **Ausgehendes Share Sheet (*Ablage → Teilen* / *File → Share* & Toolbar-Button):**
  - Natives macOS-Teilen über `NSSharingServicePicker` aus AntiMark heraus an Apple Notizen, Pages, Mail, AirDrop, Nachrichten und weitere Systemziele – erreichbar über das Untermenü **Ablage → Teilen** (*File → Share*, direkt unter *Exportieren*) sowie das native Share-Icon (`square.and.arrow.up`) in der Fenster-Toolbar.
  - **7 klar getrennte Share-Formate:**
    1. **Markdown (Text)** – aktive Editor-Auswahl oder Gesamtdokument als Plain Text.
    2. **Markdown-Datei (`.md`)** – gespeicherte Datei oder benannte Staging-`.md` bei ungesicherten Dokumenten.
    3. **Rich Text / HTML (Apple Notizen & Mail)** – `NSAttributedString` aus dem `.clipboard`-Renderer (ohne YAML-Frontmatter; nutzt Auswahl oder Gesamtdokument).
    4. **PDF (`.pdf`)** – erzeugt über `NativePDFExporter`.
    5. **Word-Dokument (`.docx`)** – erzeugt über `PandocExportAdapter` (inkl. gemerkter `--reference-doc`-Vorlage aus `ExportPreferencesStore`).
    6. **Apple Pages (`.pages`)** – erzeugt über `PagesExportAdapter`.
    7. **Agent-Kontext-Bundle (`.xml`)** – aktuelles Dokument als `<documents>`-XML-Datei (`AgentContextBundleBuilder`).
  - **Direkt-Aktionen für exportierte Artefakte (`.pdf`, `.docx`, `.pages`, `.xml`):** Ohne den nativen `NSSharingServicePicker` zu verfremden, bieten *Ablage → Teilen* und das Toolbar-Teilen-Menü zusätzlich zwei Untermenüs:
    - **In Standard-App öffnen (*Open in Default App*):** Erzeugt das Artefakt im sicheren Staging-Ordner, prüft die konfigurierte Standard-App (`NSWorkspace.shared.urlForApplication(toOpen:)`) und öffnet es über `NSWorkspace.shared.open` (ohne vorzeitige Löschung; Alters-Cleanup über `OutgoingShareStagingStore`). Fehlt eine Standard-App, erscheint eine klare lokalisierte Fehlermeldung.
    - **In iCloud Drive sichern… (*Save to iCloud Drive…*):** Öffnet ein auf `~/Library/Mobile Documents/com~apple~CloudDocs` vorbelegtes `NSSavePanel` (mit sauberem Fallback auf lokalen Ordner + Hinweis, falls iCloud Drive nicht verfügbar ist), erzeugt das Artefakt zunächst im Staging und kopiert es atomar ans Ziel, bevor die Staging-Session aufgeräumt wird.
  - **Sicherer Staging-Lifecycle für asynchrone Ziel-Apps:** Temporär erzeugte Share-Dateien werden bei Abbruch des Pickers sofort entfernt, bei gewähltem Share-Dienst jedoch bewusst nicht vorzeitig gelöscht, damit asynchrone Empfänger (Mail, AirDrop, Apple Notizen) die Dateien zuverlässig lesen können; ältere Staging-Ordner werden beim App-Start / zeitbasiert bereinigt.
  - Fehlende externe Tools (`pandoc`, Apple Pages) zeigen die bekannten lokalisierten Hinweisdialoge statt stillem Scheitern.
- **Lokalisierung, Hilfe, Versionierung & Qualitätssicherung:**
  - Synchronisierte App- und Extension-Version **`1.7.0` (Build `8`)**, vollständige zweisprachige Lokalisierung (`en` & `de`) inkl. Extension-Anzeigename (*Share to AntiMark* / *An AntiMark senden*) und aktualisierter In-App-Hilfe (EN & DE, inkl. Hinweis zur einmaligen Aktivierung unter *Systemeinstellungen → Allgemein → Anmeldeobjekte & Erweiterungen → Teilen*).
  - Vorab-Testmatrix **V17-S1–S4**, **V17-B1** und **V17-U1** vollständig in `./scripts/verify.sh` integriert.

## 10. Erweiterungen Version 2.0 (M1–M3: Multi-Plattform `AntiMarkKit`, `AntiMarkiOS` für iPadOS/iOS & `AntiMarkiOSShareExtension`)
- **V2.0 M1 — Multi-Plattform-Kern (`AntiMarkKit` macOS 26 + iOS/iPadOS 26):**
  - `Packages/AntiMarkKit/Package.swift` unterstützt `.macOS("26.0")` und `.iOS("26.0")`.
  - `CoreMarkdown` bleibt zu 100 % unverändert plattformübergreifend (AST, Syntax-Highlighter, HTML/CSS-Renderer, Formatierungs-Engine, Search/Replace, `TextToMarkdownCleaner`, YAML-Frontmatter-Linter, XML-Prompt-Support, `MarkdownFoldAnalyzer`).
  - In `DocumentIO` bleiben `DocumentStore`, `AssetResolver`, `AttachmentStorage`, `AgentContextBundle`, `ExportPreferencesStore`, `PDFKitImportAdapter`, `PandocMarkdownPreprocessor`, `PagesFileValidator` und `ShareHandoffStore` plattformübergreifend; rein macOS-gebundene CLI-/AppleScript-/Pfad-Adapter (`Pandoc*`, `Pages*`, `OSAScriptRunner`, `DocxMacOSFontNormalizer`, `ICloudDriveLocator`) sind über `#if os(macOS)` abgekapselt.
  - `ShareHandoffStore` stellt auf iOS/iPadOS `forAppGroup("group.de.antimark.shared")` sowie das strikte `requireAppGroup("group.de.antimark.shared")` (wirft `ShareHandoffError.unavailableAppGroup` statt stillem Fallback auf Extension-`tmp`) bereit.
- **V2.0 M2 — Natives iPadOS-/iOS-App-Target (`AntiMarkiOS`):**
  - Eigenes iOS/iPadOS-Application-Target (`AntiMarkiOS`, `de.antimark.ios`, `26.0`) in `project.yml` neben unverändertem macOS-Target (`AntiMark`) und geteilter Dokument-Schicht (`Sources/SharedApp/MarkdownDocument.swift`).
  - **Adaptives Layout & verlustfreier Editor:**
    - `DocumentGroup` (Files-App, iCloud Drive, iPadOS Multi-Window/Stage Manager); `.principal` bleibt auf iPhone und iPadOS frei für `DocumentGroup`'s Titel-/Umbenennen-Menü.
    - iPadOS (`regular`): Split-View standardmäßig (`Editor | Geteilt | Vorschau` im `.topBarTrailing`-Segment-Control), Undo/Redo in der Toolbar (in *Nur Vorschau* strikt deaktiviert bei vollständigem Erhalt des `UITextView`-Undo-Stacks über alle Modus-Wechsel hinweg).
    - iPhone (`compact`): dedizierte vollbreite Mode-Bar (`Editor | Vorschau`) unter der Navigation Bar sowie `iOSKeyboardAccessoryToolbar` (`UIInputView` mit horizontalem Scroll-Strip für Undo/Redo/Format und fest gepinntem *Fertig*-Button, 0 `•••`-Overflow).
    - TextKit-1-`UITextView` (`isRichText`-frei, `smartQuotesType = .no`, `smartDashesType = .no`, `autocorrectionType = .no`, IME-geschütztes Syntax-Highlighting) + Offline-`WKWebView` (`iOSLocalAssetSchemeHandler` `antimark-asset://`, interaktive Checkboxes, In-Place-DOM-Updates).
  - **Ausgehendes Teilen (`iOSOutgoingShareService`):** Alle 5 iOS/iPadOS-Formate laufen einheitlich über `UIActivityViewController` (mit iPad-Popover-Anchoring und sicherem Staging-Lifecycle: Abbruch löscht sofort, Abschluss behält Datei für asynchrone Empfänger):
    1. **Markdown (Text)** (Auswahl oder Gesamtdokument),
    2. **Markdown-Datei (`.md`)**,
    3. **Rich Text / HTML** (eigenständiges UTF-8-HTML5-Dokument `*.html` ohne YAML-Frontmatter und ohne interne `antimark-asset://`- oder lokale `file:///`-Links),
    4. **PDF (`.pdf`)** via `WKWebView.pdf(configuration:)` (1:1-Druckoptik, externe HTTPS-Links klickbar, keine internen/Sandbox-`file:///`-Annotationen),
    5. **Agent-Kontext-Bundle (`.xml`)** ohne lokale Home-Pfad-Leaks.
- **V2.0 M3 — Real-Device-UX, Scroll-Sync, Folding, Agentic UI, Shortcuts & `AntiMarkiOSShareExtension`:**
  - **Real-Device-Dokument-UX & *Speichern unter…*:**
    - Getrennte `CFBundleDocumentTypes` (`net.daringfireball.markdown` inkl. `text/markdown` MIME-Type sowie `de.antimark.mdc` / `de.antimark.prompt` als `Default`; `public.plain-text` als `Alternate`) für zuverlässige Sichtbarkeit im iCloud-Drive-*Verlauf*.
    - Voller Dateiname inkl. Extension via `.navigationSubtitle`, iPad-Statusleiste (`iosStatusBarFilename` mit 24 pt Trailing-Padding für den iPadOS-26-Window-Grabber) sowie als nicht-interaktive Kopfzeile im geöffneten Share-Menü (bleibt auf kompaktem iPhone auch bei überlappendem iOS-26-Menu-Popup eindeutig erkennbar).
    - Explizites **„Speichern unter…“** (`⇧⌘S` & Share-Menü) mit vorgeschaltetem Options-Sheet (`iOSSaveAsOptionsSheet`: Dateiname + Extension-Picker `.md`/`.mdc`/`.prompt`/`.txt`) vor `.fileExporter`.
  - **Bidirektionaler Scroll-Sync:** Zeilen-Anker-Sync Editor ↔ Vorschau (`computeScrollPosition`, `computeTargetOffsetY`, `O(log N)` `iOSLineRangeIndex`, `antimarkScrollToLine`, Preview-`UIScrollViewDelegate`, Anti-Feedback-Guard `isSuppressingScrollSync` und `@ObservationIgnored`-Callbacks ohne 60–120-Hz-SwiftUI-Re-Evaluations).
  - **Verlustfreies Document Folding:** TextKit-1-`AntiMarkiOSTextView` mit thread-sicherem `iOSFoldLayoutManagerDelegate` (`OSAllocatedUnfairLock`), Viewport-begrenztem `iOSFoldIndicatorOverlayView` (bounds-gekapselt gegen Metal-Texturlimits auf langen Dokumenten), Touch-Chevrons + Ellipsis-Pill, bidirektionalem `WKWebView`-Sync, Statusbar-Badge (`iosStatusBarFoldedCount`), Auto-Reveal bei Edits/Suche und 0 Bytes Textmutation (PDF-/XML-Exporte bleiben zu 100 % vollständig).
  - **Agentic Workflows & Inline Search/Replace:** `Agent`-Toolbar-Menü (idempotentes YAML-Frontmatter, 3 Templates, 5 XML-Presets + Custom-XML-Tag mit Validierung/HTML-Denylist, *Clean Up Text to Markdown*, Copy as Agent XML) sowie `iOSSearchReplaceBarView` (`⌘F`/`⌥⌘F`, Plain & Regex mit Fehlerindikator, zweizeilige kompakte iPhone-Ansicht, atomares Replace-All-Undo, `⌘Z`/`⇧⌘Z`-Schutz bei Fokus in der Suchleiste).
  - **iPadOS-Hardware-Tastaturkürzel & Menüleiste:** Vollständiger `iOSKeyboardShortcutCatalog` (0 doppelte Chords) über `AntiMarkiOSCommands`, kombiniert mit schwach referenzierter `iOSActiveSceneActionsRegistry` + `UIMenuSystem.main.setNeedsRebuild()`, damit Menüleisten-Einträge (u. a. *Ablage → Speichern unter…*, Agentic-Vorlagen & XML-Presets) auch bei Fokuswechsel in die iPadOS-Menüleiste aktiv bleiben und `iOSEditorSessionController` frei von Retain-Cycles dealloziert.
  - **Eingehende `AntiMarkiOSShareExtension` (`de.antimark.ios.ShareExtension`):**
    - Eingebettet unter `AntiMark.app/PlugIns/AntiMarkiOSShareExtension.appex` (`com.apple.share-services`, EN/DE-lokalisiert, App Group `group.de.antimark.shared`).
    - Direkte 1-Klick-Übergabe für Text, Markdown, HTML, Web-URLs, `.md`/`.txt` und `.pdf` (via `PDFKit`) in den App-Group-Container mit URL-Handoff `antimark://share?file=...`, angenommen über `AntiMarkiOSSceneDelegate` (Cold- & Warm-Start) + `.onOpenURL`.
    - Strikte Path-Traversal-Abwehr, kollisionsfreie `.md`-Persistenz, sichtbare lokalisierte Fehler-Alerts bei nicht unterstützten/ungültigen Payloads sowie garantierter Failure-/Success-Cleanup (**0 zurückbleibende Temp-Dateien**).
    - **Plattformgrenze Simulator vs. signierte Hardware:** Automatisierte Tests auf dem iOS-Simulator verifizieren den realen App-Group-Container (`ShareHandoffStore.requireAppGroup()`), das eingebettete `.appex`-Bundle, Extraktion/Cleanup sowie den echten Plattform-URL-Einstieg `antimark://share?file=...` (inkl. Path-Traversal-Alert via `XCUIApplication.open(_:)`). Das Aufrufen der Share Extension direkt aus dem iOS-System-Share-Sheet fremder Apps (Safari, Apple Notizen, Dateien) erfordert Provisioning & Apple-Apps auf signierter Real-Device-Hardware (`SignedRelease` / Team `Q5T8G47UPB`) und bleibt Teil der manuellen Hardware-Abnahme.
  - **Verbindliche Test-Gates (V2.0):**
    - `./scripts/verify.sh`: 4 Gates — SwiftPM (`CoreMarkdownTests` & `DocumentIOTests` explizit im Log sichtbar), `AntiMarkKit` iOS-Simulator-Build, `AntiMarkiOS` Simulator-App- & Test-Build sowie vollständige macOS-Suite (`AntiMarkTests` + `AntiMarkUITests`).
    - `./scripts/verify-ios-ui.sh`: `AntiMarkiOSTests` (Unit-, Artefakt-E2E- & Live-App-Group-Tests) + vollständige Dual-Locale-`AntiMarkiOSUITests` (DE & EN jeweils inkl. aller 5 Share-Formate, *Speichern unter…*, Folding, Search/Replace, Rename & Close/Reopen-Persistenz, Share-Menü-Dateinamen-Header sowie live `antimark://`-Handoff & Path-Traversal-Alert) inklusive automatisch erzeugter Screenshots auf mindestens einem kompakten iPhone und einem iPad.

## 11. Architektur-Anforderungen
- **Erweiterbarkeit:** Saubere Trennung von Core-Logik (`CoreMarkdown`), Dateisystem/Adaptern (`DocumentIO`) und plattformspezifischer UI (`AntiMarkApp` auf macOS, `AntiMarkiOS` auf iPadOS/iOS, gemeinsamer Dokument-Layer `Sources/SharedApp`), sodass Im-/Export-Formate und Plattform-Targets gepflegt und erweitert werden können, ohne den Editor-Kern zu verändern.
