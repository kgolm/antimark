# AntiMark

Natives macOS-, iPadOS- & iOS-Markdown-Editorprojekt (Swift 6 / SwiftUI / AppKit / UIKit, macOS 26.0+ & iOS/iPadOS 26.0+), optimiert für verlustfreie Kompatibilität mit **Apple Notizen** sowie für Markdown-Steuerungsdateien von KI-Agenten (`.md`, `.mdc`, `.prompt`, `GEMINI.md`, `AGENTS.md`, `SPEC.md`).

> *A lean, native Markdown editor built for agentic workflows — engineered for lossless round-trips with Apple Notes, offline preview, pandoc/Pages/PDF bridges, and bidirectional macOS Share Sheet integration.*

## Download & Installation (macOS)

Fertig signierte und von Apple notarisierte Builds (`Notarized Developer ID`) stehen auf den [GitHub Releases](https://github.com/kgolm/antimark/releases) bereit (z. B. `AntiMark-1.7.0.zip`):

1. `AntiMark-<VERSION>.zip` herunterladen, entpacken und `AntiMark.app` nach `/Applications` ziehen.
2. Optional für das eingehende Share Sheet: Unter *Systemeinstellungen → Allgemein → Anmeldeobjekte & Erweiterungen → Teilen* einmalig **An AntiMark senden** (*Share to AntiMark*) aktivieren.

## Voraussetzungen & Schnellstart (Selbst bauen)

- **Pflicht:** macOS 26.0+ (Apple Silicon / Intel), aktuelle Xcode-Toolchain (`swift` 6.0+)
- **Optional (für DOCX/HTML/RTF/Pages-Konvertierung & Projekt-Regenerierung):**
  ```bash
  brew install pandoc xcodegen xcbeautify
  ```
- **Lokaler Build & vollständige Test-Suite (ohne Apple-Developer-Zertifikat, ad-hoc signiert):**
  ```bash
  ./scripts/verify.sh
  ```
  *(Ohne lokal installiertes `pandoc`, Apple Pages oder `xcbeautify` überspringen die entsprechenden E2E-Adapter-Tests sauber und alle Core-/PDF-/XML-/Share-Tests laufen trotzdem grün durch. `AntiMarkUITests` erfordern eine aktive macOS-GUI-Session; rein headless lassen sich `swift test --package-path Packages/AntiMarkKit` und `xcodebuild test -project AntiMark.xcodeproj -scheme AntiMark -only-testing:AntiMarkTests` ausführen.)*

### Signiertes & notarisiertes macOS-Release bauen (Maintainer)

Die Standard-Konfigurationen `Debug` und `Release` bleiben für lokale Builds ohne Zertifikat bewusst ad-hoc signiert (`CODE_SIGN_IDENTITY = "-"`). Für signierte Distribution-Builds kombiniert die separate Konfiguration **`SignedRelease`** ([Config/ReleaseSigning.xcconfig](Config/ReleaseSigning.xcconfig)) Developer ID Signing, Hardened Runtime und `--timestamp` mit [scripts/release-macos.sh](scripts/release-macos.sh):

```bash
# Einmalig lokal ein notarytool-Keychain-Profil anlegen (z. B. "antimark-notary"):
xcrun notarytool store-credentials "antimark-notary" \
  --apple-id "<APPLE_ID>" --team-id "<TEAM_ID>" --password "<APP_SPECIFIC_PASSWORD>"

# Signieren (innen nach außen inkl. --preserve-metadata=entitlements), notarisieren, stapeln, spctl prüfen & zippen:
./scripts/release-macos.sh

# Optional direkt ans passende GitHub-Release (v<VERSION>) hochladen:
./scripts/release-macos.sh --upload

# Eigene Overrides für Forks (Team, Identity, Profil):
DEVELOPMENT_TEAM="<TEAM_ID>" NOTARY_PROFILE="<PROFIL>" ./scripts/release-macos.sh
```

---

## Architektur & Modulstruktur

AntiMark trennt Core-Logik, Dateisystem/Adapter und plattformspezifische UI strikt in ein gemeinsames Multi-Plattform-Swift-Package (`Packages/AntiMarkKit` für macOS 26 & iOS/iPadOS 26), eine geteilte Dokument-Schicht (`Sources/SharedApp`) sowie eigene App- & Extension-Targets für macOS (`AntiMark`) und iPadOS/iOS (`AntiMarkiOS`):

```text
antimark/
├── project.yml                      # Deklarative Xcode-Projektdefinition (xcodegen, macOS + iOS)
├── Config/ReleaseSigning.xcconfig   # Developer-ID-/Hardened-Runtime-Signing (SignedRelease)
├── AntiMark.xcodeproj               # Generiertes Xcode-Projekt
├── Fixtures/
│   ├── GoldenMaster/                # Anonymisierte Apple-Notizen-Regressionstests
│   └── AppleNotes/                  # Gitignored – lokale echte Benutzer-Exporte
├── Packages/AntiMarkKit/            # Multi-Plattform (macOS 26 + iOS/iPadOS 26)
│   ├── Sources/
│   │   ├── CoreMarkdown/            # AST (swift-markdown), HTML/CSS-Renderer, Folding,
│   │   │                            # Formatierungs-Engine, Line-Mapper, Tokenizer, HTML→MD
│   │   └── DocumentIO/              # Verlustfreies UTF-8 I/O, Save As (+Attachments),
│   │                                # NFC/NFD AssetResolver, ShareHandoffStore, Adapter-API
│   └── Tests/                       # Headless Swift-Testing-Suites (CoreMarkdown + DocumentIO)
└── Sources/
    ├── SharedApp/                   # Gemeinsame FileDocument- & Queue-Schicht (macOS + iOS)
    ├── AntiMarkApp/                 # macOS DocumentGroup, NSTextView-Bridge, Offline-WKWebView,
    │                                # WKURLSchemeHandler, Apple-Notes-Menü, PasteboardBridge,
    │                                # ShareHandoffCoordinator & OutgoingShareService
    ├── AntiMarkShareExtension/      # macOS Share Extension (.appex, sandboxed, EN/DE)
    ├── SharedShareExtension/        # macOS NSExtensionItem-Extraktor
    ├── AntiMarkTests/               # macOS Integrations-, Golden-Master-, Share- & Bundle-Tests
    ├── AntiMarkUITests/             # macOS XCUITest (Dual-Locale EN & DE)
    ├── AntiMarkiOS/                 # iPadOS/iOS DocumentGroup, TextKit-1 UITextView + Folding,
    │                                # Scroll-Sync, Agentic-UI, Search/Replace, Shortcuts & Share
    ├── AntiMarkiOSShareExtension/   # iPadOS/iOS Share Extension (.appex, App Group, EN/DE)
    ├── SharediOSShareExtension/     # iOS NSExtensionItem-Extraktor (geteilt mit Tests)
    ├── AntiMarkiOSTests/            # iOS Unit-, Artefakt-E2E- & Live-App-Group-Tests
    └── AntiMarkiOSUITests/          # iPhone & iPad XCUITests (Dual-Locale DE & EN + antimark://)
```

### Wichtige Architektur-Entscheidungen
- **Offline-`WKWebView` mit eigenem `WKURLSchemeHandler` (`antimark-asset://`):** Lokale `Attachments/` werden über `DocumentIO.AssetResolver` direkt aus dem Dateisystem ausgeliefert – ohne temporäre HTML-Dateien, komplett offline und NFC/NFD-normalisierungsfest.
- **Stückweise linear interpoliertes Zeilen-Scroll-Sync & In-place DOM-Updates:** Jeder Block sowie lokale Bilder, PDF- und Anhangs-Cards tragen `data-line`-Anker aus dem Markdown-AST. Beim Scrollen im Editor interpoliert die Vorschau präzise zwischen den umgebenden Zeilenankern (stabil auch bei sehr großen Bildern). Live-Änderungen und Checkbox-Klicks patchen `.markdown-body` in-place via `callAsyncJavaScript` unter Erhalt der exakten Scroll-Position.
- **Kein ungefragtes Umformatieren (Round-Trip-Invarianz):** Der Editor arbeitet auf reinem UTF-8-Quelltext (`isRichText = false`, Smart Quotes/Dashes deaktiviert). Trailing Double Spaces (`  `), `#Tags`, `*`- vs. `-`-Listen, YAML-Frontmatter und H4–H6 bleiben byte-identisch erhalten.
- **Apple-Notizen-Anhangslogik:** PDFs mit Bild-Syntax (`![PDF](Attachments/<UUID>.pdf)`) werden als klickbare PDF-Cards statt defekter `<img>`-Tags gerendert; Audio (`.m4a`) und Dokumente (`.pages`, `.docx`) als Anhangs-Cards mit Öffnen über `NSWorkspace`. Eingefügte Bilder landen unter `Attachments/<UPPERCASE-UUID>.png`. *Save As…* (`⇧⌘S`) bietet bei Wechsel des Zielordners eine Checkbox zum Mitkopieren von `Attachments/`.
- **Erweiterbare Adapter-Schnittstelle & Im-/Export (V1.1 + V1.2):** `DocumentExportAdapter` / `DocumentImportAdapter` sowie `PandocExportAdapter`, `PandocImportAdapter`, `PagesExportAdapter`, `PagesImportAdapter` und `PDFKitImportAdapter` sind vollständig vom Editor-Kern entkoppelt:
  - **Export (*File → Export*):** Natives PDF (`WKWebView.createPDF` mit hellem Druck-CSS, 1:1 zur Vorschau), Word DOCX & **Apple Pages (`.pages`)** (jeweils mit optionalem `--reference-doc` direkt im Save-Dialog), Self-Contained HTML (`--standalone --embed-resources`) und RTF (`--standalone`). Alle Export-Dialoge bieten bei vorhandenem `Attachments/`-Ordner standardmäßig die Option **„Copy Attachments folder“**; Apple-Notes-`![PDF](...)`-Links werden im Export-Stream automatisch zu regulären Dateilinks umgeschrieben.
  - **Import (*File → Import…* `⇧⌘I`):** DOCX, **Apple Pages (`.pages`)**, HTML und RTF via `pandoc` (`-t gfm --wrap=none --extract-media`, konvertiert Raw-HTML-`<img>`-Tags in natives Markdown und normalisiert extrahierte Bilder direkt in `Attachments/`) sowie PDF-Rohtext seitenweise über natives `PDFKit`. Fehlt `pandoc` oder Apple Pages lokal bzw. verweigert macOS Automation (`-1743`), zeigen klare Hinweisdialoge den direkten Lösungsweg (`brew install pandoc`, Mac App Store bzw. *Systemeinstellungen → Datenschutz & Sicherheit → Automation*).
- **Agentic-Steuerungsformate, Search/Replace & Cleanup + Offline-Hilfe (V1.3 + V1.4):**
  - **Eigenes `Agent`-Menü & Vorlagen:** Bündelt *Insert YAML Frontmatter* (`⌃⌥⌘Y`, idempotent mit Dateiname vorbelegt), *Insert Template* (*Structured Agent Prompt*, *Pre-Code Test Matrix*, *Agent Skill / Rule Skeleton*), *Wrap in XML Tag* (5 Presets + `⌃⌘X`), *Copy as Agent XML Context* (`⌃⌥⌘C` inkl. Zeichen-/Token-Feedback in der Statusleiste) und *Export Agent Context Bundle (.xml)…* (mit interaktiver **Bundle-Vorschau**: enthaltene Dateien, Skip-Liste für `.git`/Binärdateien, Zeichenzahl & grobe Token-Schätzung `~chars/4`).
  - **YAML-Frontmatter (`--- ... ---`) & Semantische XML-Tags:** Dediziertes Syntax-Highlighting, Metadaten-Karte in Vorschau & PDF, rein lesender Linter im Statusleisten-Popover sowie `.xml-prompt-block`-Container mit erhaltenem Innen-Markdown & HTML-Security-Denylist.
  - **Search & Replace (`⌘F` / `⌥⌘F`) + erweitertes Text-to-Markdown-Cleanup (`⌃⇧⌘M`):** Inline-Suchleiste mit Regex (`$1`-Capture-Groups), Case-Toggle und atomarem `⌘Z`-Undo; deterministische Bereinigung flacher Aufzählungen/Checklisten, harter Zeilenumbrüche, `>= 3` Leerzeilen-Kaskaden sowie sicherer Pandoc-DOCX/Pages-Backslash-Escapes unter striktem Schutz von YAML, Fenced Code, Inline-Code, Links, XML-Tags, Tabellen und Apple-Notes-Trailing-Spaces (`  \n`).
  - **Persistente Export-Voreinstellungen (`ExportPreferencesStore`):** Merkt sich *Copy Attachments folder* und `--reference-doc` getrennt pro Export-Format inkl. automatischem Fallback-Hinweis bei verschobener/gelöschter Vorlage.
  - **Offline In-App-Hilfe (`⌘?`), Best Practices & Zweisprachigkeit (V1.5):** Vollständig auf **Deutsch** und **Englisch** lokalisierte App-UI (inkl. sprachneutralem *Sichern unter…*/*Save As…*, `de.lproj`/`en.lproj`), eigenes About-Fenster (`© 2026 Kilian Golm`, englische Tagline) sowie Offline-Hilfe mit praxisnahem **Best Practices**-Kapitel, 10 getesteten Regex-Rezepten und *Vorschau.app*-Sandbox-Hinweis.
  - **Collapse / Expand für Überschriften & XML-Prompt-Tags (V1.6):** Verlustfreies, Apple-Notizen-inspiriertes Ein-/Ausklappen von Überschriften (`#`–`######`) und mehrzeiligen gepaarten XML-Prompt-Blöcken (`<tag>...</tag>`) über linke Klapp-Pfeile (`▸`/`▾`), *Darstellung → Einklappen* (`⌃⌥F`, `⌥⌘←`, `⌥⌘→`, `⌥⇧⌘←`, `⌥⇧⌘→`) sowie bidirektionale Klick-Synchronisation in der Live-Vorschau – als reiner Session-Zustand ohne Textänderung, Dirty-State oder Undo-Einträge (mit Auto-Reveal bei Suche/Diagnose-Sprung und 100 % vollständigen Exporten & `<documents>`-Bundles).
  - **Bidirektionales macOS Share Sheet (V1.7):**
    - **Eingehend (*Share to AntiMark* / *An AntiMark senden*):** Eingebettete, sandboxed Share Extension (`AntiMarkShareExtension.appex`, 1-Klick-Übergabe via `antimark://share?...` & gehärtetem `ShareHandoffStore` ohne App-Group-Zwang bei Ad-Hoc-Signatur). Übernimmt Plain Text, Markdown, Rich Text/HTML/RTF (z. B. Apple Notizen), Safari-Web-URLs und Finder-Dateien (`.md`/`.mdc`/`.prompt`/`.txt` direkt im Original; `.pdf` direkt per `PDFKit`; `.docx`/`.pages`/`.html`/`.rtf` über den bekannten Import-Save-Dialog).
    - **Ausgehend (*Ablage → Teilen* / *File → Share* & Toolbar-Share-Button):** Natives `NSSharingServicePicker` für Apple Notizen, Mail, AirDrop, Pages u. a. mit 7 wählbaren Formaten (Markdown-Text, `.md`-Datei, Rich Text/HTML ohne YAML-Frontmatter, `.pdf`, `.docx`, `.pages`, `.xml`) und sicherem Staging-Lifecycle für asynchrone Empfänger – ergänzt um die direkten Untermenüs **In Standard-App öffnen** und **In iCloud Drive sichern…** (mit lokalem Fallback) für `.pdf`, `.docx`, `.pages` und `.xml`.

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
| **YAML-Frontmatter einfügen (idempotent)** | `⌃⌥⌘Y` |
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
| **Abschnitt ein-/ausklappen** | `⌃⌥F` |
| **Abschnitt einklappen / ausklappen** | `⌥⌘←` / `⌥⌘→` |
| **Alle einklappen / Alle ausklappen** | `⌥⇧⌘←` / `⌥⇧⌘→` |
| **Speichern unter… (inkl. optionalem `Attachments/`-Copy)** | `⇧⌘S` |
| **Duplizieren** | `⌥⇧⌘S` |
| **Dokument importieren (DOCX, Pages, HTML, RTF, PDF)** | `⇧⌘I` |
| **Als PDF exportieren (nativ)** | `⇧⌘E` |
| **AntiMark In-App-Hilfe** | `⌘?` |

---

## Build, Tests & Verification-Gate

AntiMark nutzt zwei klar getrennte automatisierte Verification-Harnesses (Abbruch bei Fehlern mit Exit-Code `!= 0`):

```bash
# 1. Schnelles Standard- & Pre-Commit-Gate (SwiftPM CoreMarkdown + DocumentIO,
#    iOS-Simulator-Compile-Gates für AntiMarkKit & AntiMarkiOS, macOS Unit- & UI-Tests):
./scripts/verify.sh

# 2. Vollständiges iPadOS-/iOS-UI-, Artefakt-E2E- & Screenshot-Gate
#    (AntiMarkiOSTests inkl. Live-App-Group + Dual-Locale DE/EN AntiMarkiOSUITests &
#    antimark://-Handoff auf iPhone- und iPad-Simulator -> /tmp/antimark-ios-screenshots/):
./scripts/verify-ios-ui.sh

# Pre-Commit-Hook lokal aktivieren (führt scripts/verify.sh vor jedem Commit aus)
git config core.hooksPath .githooks

# Xcode-Projekt bei Bedarf aus project.yml regenerieren
xcodegen generate
```

Weitere Projekt-Dokumentation:
- [SPEC.md](SPEC.md) – Vollständige Produktspezifikation (V1.0–V2.0)
- [DECISIONS.md](DECISIONS.md) – Zentrale Architektur-Entscheidungen (ADRs)
- [DESIGN.md](DESIGN.md) – Design-System der „Wublitz-Suite“ & wiederverwendbare Wublitz-Signatur
- [docs/PORTABILITY.md](docs/PORTABILITY.md) – OS-unabhängige Kernformate vs. macOS-Adapter (Portierungs-Leitfaden)
- [docs/design/BRAND_ASSETS_GUIDE.md](docs/design/BRAND_ASSETS_GUIDE.md) – Visuelle Marken-Leitplanken & SVG-Referenzbausteine (`docs/design/*.svg`)
- [AGENTS.md](AGENTS.md) – Projekt-Konstitution & Engineering-Standards (`GEMINI.md` ist ein Symlink darauf)
- [QA.md](QA.md) – Unabhängige QA-Rolle, Finding-Format und Abnahme-Empfehlung
- [STATUS.md](STATUS.md) – Aktueller Projekt- & Handover-Stand

## Lizenz & Markenrechte

- **Quellcode & Dokumentation:** [MIT-Lizenz](LICENSE) (`© 2026 Kilian Golm`).
- **Markenname, App-Icon & Design-Assets:** **All Rights Reserved** – der Name *AntiMark*, die *Wublitz-Linie* / *Wublitz-Suite*-Signatur sowie die Vektor-/Icon-Assets unter `docs/design/` und `Sources/AntiMarkApp/Assets.xcassets/AppIcon.appiconset/` sind von der MIT-Lizenz ausgenommen (Details in [docs/design/LICENSE-BRAND.md](docs/design/LICENSE-BRAND.md)).

## Manuelle Abnahme-Checkliste (Apple Notizen Kompatibilität)
1. Einen Export-Ordner aus Apple Notizen (`.md` + `Attachments/`) in AntiMark öffnen (`⌘O`).
2. Prüfen: Bilder inline sichtbar, PDF als PDF-Card klickbar, `.m4a`/`.pages`/`.docx` per Klick in der Standard-App öffenbar, `#Tags` hervorgehoben, Scroll-Sync bleibt auch über große Bilder hinweg stabil.
3. Eine Checkliste per Klick in der Vorschau abhaken (ohne Scroll-Sprung), Überschrift/Fett via `⇧⌘H` / `⌘B` ergänzen und speichern (`⌘S`) sowie *Save As…* (`⇧⌘S`) in einen neuen Ordner inkl. `Attachments/` testen.
4. Zwischenablage-Round-Trip: In Apple Notizen *„Als Markdown kopieren“* → in AntiMark *„Paste as Markdown“* (`⇧⌥⌘V`) → in AntiMark *„Copy as Markdown“* (`⇧⌥⌘C`) → in Apple Notizen *„Als Markdown einsetzen“*. *(Hinweis: Apple Notizen' Datei-Befehl „Markdown importieren…“ unterstützt systemseitig unter macOS 26+ keine lokalen Anhänge.)*
