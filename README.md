# AntiMark

Natives macOS-Markdown-Editorprojekt (Swift 6 / SwiftUI / AppKit, macOS 26.0+), optimiert für verlustfreie Kompatibilität mit **Apple Notizen** sowie für Markdown-Steuerungsdateien von KI-Agenten (`.md`, `.mdc`, `.prompt`, `GEMINI.md`, `AGENTS.md`, `SPEC.md`).

---

## Architektur & Modulstruktur

AntiMark trennt Core-Logik, Dateisystem/Adapter und UI strikt in drei Module (lokales Swift-Package `Packages/AntiMarkKit` + macOS App-Target):

```text
antimark/
├── project.yml                      # Deklarative Xcode-Projektdefinition (xcodegen)
├── AntiMark.xcodeproj               # Generiertes Xcode-Projekt
├── Fixtures/
│   ├── GoldenMaster/                # Anonymisierte Apple-Notizen-Regressionstests
│   └── AppleNotes/                  # Gitignored – lokale echte Benutzer-Exporte
├── Packages/AntiMarkKit/
│   ├── Sources/
│   │   ├── CoreMarkdown/            # AST (swift-markdown), HTML/CSS-Renderer,
│   │   │                            # Formatierungs-Engine, Line-Mapper, Tokenizer, HTML→MD
│   │   └── DocumentIO/              # Verlustfreies UTF-8 I/O, Save As (+Attachments),
│   │                                # NFC/NFD AssetResolver, AttachmentStorage, ExportAdapter-API
│   └── Tests/                       # Headless Swift-Testing-Suites
└── Sources/
    ├── AntiMarkApp/                 # DocumentGroup, NSTextView-Bridge, Offline-WKWebView,
    │                                # WKURLSchemeHandler, Apple-Notes-Menü, PasteboardBridge
    ├── AntiMarkTests/               # Integrations-, Golden-Master- & Pasteboard-Tests
    └── AntiMarkUITests/             # XCUITest (Launch, Split-View, Shortcuts)
```

### Wichtige Architektur-Entscheidungen
- **Offline-`WKWebView` mit eigenem `WKURLSchemeHandler` (`antimark-asset://`):** Lokale `Attachments/` werden über `DocumentIO.AssetResolver` direkt aus dem Dateisystem ausgeliefert – ohne temporäre HTML-Dateien, komplett offline und NFC/NFD-normalisierungsfest.
- **Stückweise linear interpoliertes Zeilen-Scroll-Sync & In-place DOM-Updates:** Jeder Block sowie lokale Bilder, PDF- und Anhangs-Cards tragen `data-line`-Anker aus dem Markdown-AST. Beim Scrollen im Editor interpoliert die Vorschau präzise zwischen den umgebenden Zeilenankern (stabil auch bei sehr großen Bildern). Live-Änderungen und Checkbox-Klicks patchen `.markdown-body` in-place via `callAsyncJavaScript` unter Erhalt der exakten Scroll-Position.
- **Kein ungefragtes Umformatieren (Round-Trip-Invarianz):** Der Editor arbeitet auf reinem UTF-8-Quelltext (`isRichText = false`, Smart Quotes/Dashes deaktiviert). Trailing Double Spaces (`  `), `#Tags`, `*`- vs. `-`-Listen, YAML-Frontmatter und H4–H6 bleiben byte-identisch erhalten.
- **Apple-Notizen-Anhangslogik:** PDFs mit Bild-Syntax (`![PDF](Attachments/<UUID>.pdf)`) werden als klickbare PDF-Cards statt defekter `<img>`-Tags gerendert; Audio (`.m4a`) und Dokumente (`.pages`, `.docx`) als Anhangs-Cards mit Öffnen über `NSWorkspace`. Eingefügte Bilder landen unter `Attachments/<UPPERCASE-UUID>.png`. *Save As…* (`⇧⌘S`) bietet bei Wechsel des Zielordners eine Checkbox zum Mitkopieren von `Attachments/`.
- **Erweiterbare Adapter-Schnittstelle & Im-/Export (V1.1 + V1.2):** `DocumentExportAdapter` / `DocumentImportAdapter` sowie `PandocExportAdapter`, `PandocImportAdapter`, `PagesExportAdapter`, `PagesImportAdapter` und `PDFKitImportAdapter` sind vollständig vom Editor-Kern entkoppelt:
  - **Export (*File → Export*):** Natives PDF (`WKWebView.createPDF` mit hellem Druck-CSS, 1:1 zur Vorschau), Word DOCX & **Apple Pages (`.pages`)** (jeweils mit optionalem `--reference-doc` direkt im Save-Dialog), Self-Contained HTML (`--standalone --embed-resources`) und RTF (`--standalone`). Alle Export-Dialoge bieten bei vorhandenem `Attachments/`-Ordner standardmäßig die Option **„Copy Attachments folder“**; Apple-Notes-`![PDF](...)`-Links werden im Export-Stream automatisch zu regulären Dateilinks umgeschrieben.
  - **Import (*File → Import…* `⇧⌘I`):** DOCX, **Apple Pages (`.pages`)**, HTML und RTF via `pandoc` (`-t gfm --wrap=none --extract-media`, konvertiert Raw-HTML-`<img>`-Tags in natives Markdown und normalisiert extrahierte Bilder direkt in `Attachments/`) sowie PDF-Rohtext seitenweise über natives `PDFKit`. Fehlt `pandoc` oder Apple Pages lokal bzw. verweigert macOS Automation (`-1743`), zeigen klare Hinweisdialoge den direkten Lösungsweg (`brew install pandoc`, Mac App Store bzw. *Systemeinstellungen → Datenschutz & Sicherheit → Automation*).
- **Agentic-Steuerungsformate, Search/Replace & Cleanup + Offline-Hilfe (V1.3):**
  - **YAML-Frontmatter (`--- ... ---`):** Dediziertes Syntax-Highlighting, Metadaten-Karte in Vorschau & PDF (ohne Setext-`<h2>`-Fehlinterpretation) sowie ein rein lesender Linter im Statusleisten-Popover (ungeschlossenes `---`, Tab-Einrückung, fehlender `:`, Quotes, doppelte Keys) mit Direkt-Sprung zur Zeile.
  - **Semantische XML-Prompt-Tags & Agent-Kontext-Bundles:** Visuelles Container-Rendering für gepaarte XML-Blöcke (`<context>`, `<instructions>`, `<constraints>`, `<example>`, `<output_format>` + Custom Tags via `⌃⌘X`) unter Erhalt von Innen-Markdown & `data-line`-Scroll-Sync (HTML-Gefahren-Tags strikt gesperrt). *Copy as Agent XML Context* (`⌃⌥⌘C`) und *Export Agent Context Bundle (.xml)…* bündeln Einzel- oder Multi-Datei-/Ordner-Auswahlen in wohlgeformtes `<documents>`-XML (`CDATA`-gesichert, relative Pfade ohne Home-Leak, Filter für `.git`/Binärdateien).
  - **Search & Replace (`⌘F` / `⌥⌘F`) + Text-to-Markdown-Bereinigung (`⌃⇧⌘M`):** Inline-Suchleiste mit Regex (`$1`-Capture-Groups), Case-Toggle und atomarem `⌘Z`-Undo sowie deterministische Bereinigung flacher Aufzählungen/Checklisten und harter Zeilenumbrüche unter striktem Schutz von YAML, Fenced Code, XML-Tags, Tabellen, Bildern und Apple-Notes-Trailing-Spaces (`  \n`).
  - **Offline In-App-Hilfe (`⌘?`):** Nicht-modales Hilfefenster auf Basis von `CoreMarkdown` zu allen Workflows inkl. *Vorschau.app*-Sandbox-Hinweis beim PDF-Export.

### Export-Formate, Anhänge & macOS-Verhalten

| Format | Eingebettete Bilder | Lokale Datei-Anhänge (`Attachments/`) | Portabel beim Verschieben/Umbenennen? | macOS-Hinweis |
| :--- | :--- | :--- | :--- | :--- |
| **HTML (self-contained)** | Ja (`data:image/...`) | Relative Links (`Attachments/...`) | **Ja** (100 % portabel) | Bestes Format für Dokumente mit Dateianhängen im Browser. |
| **DOCX** | Ja (`word/media/`) | Absolute `file://`-Links am Export-Ort | **Nein** (ortsgebunden) | macOS öffnet Anhänge sandbox-bedingt teils im Finder oder fragt einmalig nach Dateizugriff. |
| **Apple Pages (`.pages`)** | Ja (`Data/`) | Absolute `file://`-Links am Export-Ort | **Nein** (ortsgebunden) | Nutzt lokal installiertes Apple Pages (Pages 16 Creator Studio `com.apple.Pages` & Pages 14 `com.apple.iWork.Pages`) + `pandoc`; erfordert einmalige macOS-Automation-Freigabe. |
| **RTF** | Nein | Absolute `file://`-Links am Export-Ort | **Nein** (ortsgebunden) | Gleiches macOS-Sandbox-Verhalten wie DOCX. |
| **PDF (nativ)** | Ja (1:1-Vorschau) | Standardkonforme `file://`-Links am Export-Ort | **Nein** (ortsgebunden) | **Apple *Vorschau.app*** blockiert lokale `file://`-Links durch seine App-Sandbox (*„keine Zugriffsrechte“*). Web-Links (`https://`) funktionieren normal; lokale Dateilinks öffnen sich in alternativen PDF-Readern wie **Skim** oder **Adobe Acrobat Reader**. |

---

## Tastaturkürzel (Apple-Notizen-Layout)

| Aktion | Shortcut |
| :--- | :--- |
| **Titel (H1)** | `⇧⌘T` |
| **Überschrift (H2)** | `⇧⌘H` |
| **Unterüberschrift (H3)** | `⇧⌘J` |
| **Fließtext / Body** | `⇧⌘B` |
| **Fett** | `⌘B` |
| **Kursiv** | `⌘I` |
| **Durchgestrichen** | `⇧⌘X` |
| **Monospace / Code-Block** | `⇧⌘M` |
| **Checkliste ein/aus** | `⇧⌘L` |
| **Checklisten-Punkt abhaken** | `⇧⌘U` |
| **Aufzählungsliste / Nummerierte Liste** | `⌥⌘7` / `⌥⌘8` |
| **Zitatblock (Blockquote)** | `⌘'` |
| **Link einfügen** | `⌘K` |
| **In Custom-XML-Tag einschließen…** | `⌃⌘X` |
| **Text-zu-Markdown-Bereinigung** | `⌃⇧⌘M` |
| **Suchen / Suchen & Ersetzen** | `⌘F` / `⌥⌘F` |
| **Nächster / Vorheriger Treffer** | `⌘G` / `⇧⌘G` |
| **Als Markdown kopieren** | `⇧⌥⌘C` |
| **Als Rich Text (HTML/RTF) kopieren** | `⌥⌘C` |
| **Als Agent-XML-Kontext kopieren** | `⌃⌥⌘C` |
| **Als Markdown einsetzen (HTML/RTF/Bild)** | `⇧⌥⌘V` |
| **Nur Editor / Split / Nur Vorschau** | `⌃⌘1` / `⌃⌘2` / `⌃⌘3` |
| **Vorschau ein-/ausblenden** | `⌃⌘P` |
| **Speichern unter… (inkl. optionalem `Attachments/`-Copy)** | `⇧⌘S` |
| **Duplizieren** | `⌥⇧⌘S` |
| **Dokument importieren (DOCX, Pages, HTML, RTF, PDF)** | `⇧⌘I` |
| **Als PDF exportieren (nativ)** | `⇧⌘E` |
| **AntiMark In-App-Hilfe** | `⌘?` |

---

## Build, Tests & Verification-Gate

Das zentrale Verification-Harness (`scripts/verify.sh`) führt alle SwiftPM-Unit-Tests (`AntiMarkKit`) sowie die vollständige Xcode-Test-Suite (`AntiMarkTests` + `AntiMarkUITests`) kompakt aus und bricht bei Fehlern mit Exit-Code `!= 0` ab:

```bash
# Vollständiges Verification-Gate (SwiftPM + Xcode Build/Unit/UI-Tests)
./scripts/verify.sh

# Pre-Commit-Hook lokal aktivieren (führt scripts/verify.sh vor jedem Commit aus)
git config core.hooksPath .githooks

# Xcode-Projekt bei Bedarf aus project.yml regenerieren
xcodegen generate
```

Weitere Projekt-Dokumentation:
- [DECISIONS.md](DECISIONS.md) – Zentrale Architektur-Entscheidungen (ADRs)
- [DESIGN.md](DESIGN.md) – Design-System der „Wublitz-Suite“ & wiederverwendbare Wublitz-Signatur
- [STATUS.md](STATUS.md) – Aktueller Projekt- & Handover-Stand

## Manuelle Abnahme-Checkliste (Apple Notizen Kompatibilität)
1. Einen Export-Ordner aus Apple Notizen (`.md` + `Attachments/`) in AntiMark öffnen (`⌘O`).
2. Prüfen: Bilder inline sichtbar, PDF als PDF-Card klickbar, `.m4a`/`.pages`/`.docx` per Klick in der Standard-App öffenbar, `#Tags` hervorgehoben, Scroll-Sync bleibt auch über große Bilder hinweg stabil.
3. Eine Checkliste per Klick in der Vorschau abhaken (ohne Scroll-Sprung), Überschrift/Fett via `⇧⌘H` / `⌘B` ergänzen und speichern (`⌘S`) sowie *Save As…* (`⇧⌘S`) in einen neuen Ordner inkl. `Attachments/` testen.
4. Zwischenablage-Round-Trip: In Apple Notizen *„Als Markdown kopieren“* → in AntiMark *„Paste as Markdown“* (`⇧⌥⌘V`) → in AntiMark *„Copy as Markdown“* (`⇧⌥⌘C`) → in Apple Notizen *„Als Markdown einsetzen“*. *(Hinweis: Apple Notizen' Datei-Befehl „Markdown importieren…“ unterstützt systemseitig unter macOS 26+ keine lokalen Anhänge.)*
