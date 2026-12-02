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

## 5. Architektur-Anforderungen
- **Erweiterbarkeit:** Saubere Trennung von Core-Logik (`CoreMarkdown`), Dateisystem/Adaptern (`DocumentIO`) und UI (`AntiMarkApp`), sodass Im-/Export-Formate als austauschbare Adapter gepflegt und erweitert werden können, ohne den Editor-Kern zu verändern.
