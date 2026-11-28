# AntiMark

Natives macOS-Markdown-Editorprojekt (Swift 6 / SwiftUI / AppKit, macOS 26.0+), optimiert für verlustfreie Round-Trip-Kompatibilität mit **Apple Notizen** sowie für Markdown-Steuerungsdateien von KI-Agenten (`GEMINI.md`, `AGENTS.md`, `SPEC.md`).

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
│   │   │                            # Formatierungs-Engine, Syntax-Tokenizer, HTML→MD
│   │   └── DocumentIO/              # Verlustfreies UTF-8 I/O, NFC/NFD AssetResolver,
│   │                                # AttachmentStorage, ExportAdapter-API (Pandoc-ready)
│   └── Tests/                       # Headless Swift-Testing-Suites
└── Sources/
    ├── AntiMarkApp/                 # DocumentGroup, NSTextView-Bridge, Offline-WKWebView,
    │                                # WKURLSchemeHandler, Apple-Notes-Menü, PasteboardBridge
    ├── AntiMarkTests/               # Integrations-, Golden-Master- & Pasteboard-Tests
    └── AntiMarkUITests/             # XCUITest (Launch, Split-View, Shortcuts)
```

### Wichtige Architektur-Entscheidungen
- **Offline-`WKWebView` mit eigenem `WKURLSchemeHandler` (`antimark-asset://`):** Lokale `Attachments/` werden über `DocumentIO.AssetResolver` direkt aus dem Dateisystem ausgeliefert – ohne temporäre HTML-Dateien, komplett offline und NFC/NFD-normalisierungsfest.
- **Kein ungefragtes Umformatieren (Round-Trip-Invarianz):** Der Editor arbeitet auf reinem UTF-8-Quelltext (`isRichText = false`, Smart Quotes/Dashes deaktiviert). Trailing Double Spaces (`  `), `#Tags`, `*`- vs. `-`-Listen, YAML-Frontmatter und H4–H6 bleiben byte-identisch erhalten. Checkbox-Klicks in der Vorschau schalten ausschließlich das exakte `[ ]`/`[x]` der jeweiligen Zeile um.
- **Apple-Notizen-Anhangslogik:** PDFs mit Bild-Syntax (`![PDF](Attachments/<UUID>.pdf)`) werden als klickbare PDF-Cards statt defekter `<img>`-Tags gerendert; Audio (`.m4a`) und Dokumente (`.pages`, `.docx`) als Anhangs-Cards mit Öffnen über `NSWorkspace`. Eingefügte Bilder landen unter `Attachments/<UPPERCASE-UUID>.png`.
- **Erweiterbare Adapter-Schnittstelle:** `DocumentExportAdapter` / `DocumentImportAdapter` und `ExportAdapterRegistry` (inkl. vorbereiteter `PandocExportAdapter`-Anbindung) sind komplett vom Editor-Kern entkoppelt.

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
| **Als Markdown kopieren** | `⇧⌥⌘C` |
| **Formatiert für Apple Notizen kopieren** | `⌥⌘C` |
| **Als Markdown einsetzen (HTML/RTF/Bild)** | `⇧⌥⌘V` |
| **Nur Editor / Split / Nur Vorschau** | `⌃⌘1` / `⌃⌘2` / `⌃⌘3` |
| **Vorschau ein-/ausblenden** | `⌃⌘P` |
| **Als eigenständiges HTML exportieren** | `⇧⌘E` |

---

## Build, Tests & Verification-Gate

```bash
# Xcode-Projekt aus project.yml regenerieren
xcodegen generate

# Headless-Unit-Tests für CoreMarkdown & DocumentIO (sehr schnell)
swift test --package-path Packages/AntiMarkKit

# Vollständiger macOS-Build & Test-Suite (Unit + Integration + UI)
xcodebuild build -project AntiMark.xcodeproj -scheme AntiMark -destination platform=macOS,arch=arm64 | xcbeautify
xcodebuild test -project AntiMark.xcodeproj -scheme AntiMark -destination platform=macOS,arch=arm64 | xcbeautify
```

## Manuelle Abnahme-Checkliste (Apple Notizen Round-Trip)
1. Einen Export-Ordner aus Apple Notizen (`.md` + `Attachments/`) in AntiMark öffnen (`⌘O`).
2. Prüfen: Bilder inline sichtbar, PDF als PDF-Card klickbar, `.m4a`/`.pages`/`.docx` per Klick in der Standard-App öffenbar, `#Tags` hervorgehoben.
3. Eine Checkliste per Klick in der Vorschau abhaken, Überschrift/Fett via `⇧⌘H` / `⌘B` ergänzen und speichern (`⌘S`).
4. Denselben Ordner in Apple Notizen über *Ablage → Markdown importieren…* wieder importieren und verlustfreie Übernahme inkl. aller Anhänge prüfen.
5. Text aus Apple Notizen kopieren → in AntiMark mit `⇧⌥⌘V` (*Paste as Markdown*) einfügen; umgekehrt in AntiMark mit `⌥⌘C` (*Copy Formatted for Apple Notes*) kopieren und in Apple Notizen mit `⌘V` einfügen.
