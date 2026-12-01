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
  - **PDF (`.pdf`):** Nativer Export über `WKWebView.createPDF` direkt aus AntiMarks Vorschau-Renderer mit hellem Druck-CSS (1:1-Vorschau-Optik inkl. lokaler Bilder, Tabellen, Checklisten und `#Tags`, ohne externe PDF-Engine).
  - **Word (`.docx`):** Export via `PandocExportAdapter` (`-f gfm`, `--resource-path`), inklusive automatischem Stream-Pre-Processing für Apple-Notes-PDF-Links (`![label](*.pdf)` → `[label](*.pdf)` ohne Veränderung der Quelldatei) sowie optionaler Auswahl einer `--reference-doc`-Vorlage direkt im `NSSavePanel`.
  - **HTML self-contained (`.html`):** Portabler Einzeldatei-Export via `PandocExportAdapter` (`--standalone --embed-resources`).
  - **Rich Text (`.rtf`):** Export via `PandocExportAdapter` (`--standalone`).
- **Import-Formate (*File → Import…*):**
  - **DOCX, HTML, RTF → Markdown:** Über `PandocImportAdapter` (`-t gfm --wrap=none --extract-media`). Der Benutzer wählt Quelldatei und Ziel-`.md`; extrahierte Medien werden sauber in den lokalen `Attachments/`-Ordner normalisiert und relativ verlinkt (`Attachments/<datei>`), danach öffnet sich das neue Dokument direkt in AntiMark.
  - **PDF → Markdown (Rohtext):** Über nativen `PDFKitImportAdapter` (`PDFKit`) als seitenweise extrahierter Rohtext mit klaren Absatz- und Seitentrennungen (`---`), ohne Anspruch auf semantische Struktur-Rekonstruktion.
- **Robustheit & UX bei fehlendem `pandoc`:**
  - Alle Import-/Export-Menüpunkte bleiben sichtbar und klickbar. Ist `pandoc` lokal nicht installiert, zeigt AntiMark einen klaren Hinweisdialog inklusive Installationsbefehl (`brew install pandoc`) und Kopier-Button.
  - Externe Konverter-Aufrufe laufen asynchron außerhalb des Main-Threads mit dezenter Fortschrittsanzeige in der Statusleiste.
  - Automatisierte Tests decken alle Pandoc-Pfade über ein deterministisches Mock-Skript ab (CI-/Pre-Commit-fähig unabhängig von lokaler `pandoc`-Installation).

## 4. Architektur-Anforderungen
- **Erweiterbarkeit:** Saubere Trennung von Core-Logik (`CoreMarkdown`), Dateisystem/Adaptern (`DocumentIO`) und UI (`AntiMarkApp`), sodass Im-/Export-Formate als austauschbare Adapter gepflegt und erweitert werden können, ohne den Editor-Kern zu verändern.
