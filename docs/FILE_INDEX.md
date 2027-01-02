# Übersicht: Markdown- & Design-Dateien (AntiMark V2.0 M3)

Kompakter Wegweiser durch alle Markdown-Dokumente sowie alle design-, branding- und UI-styling-relevanten Dateien im Repository (macOS & iPadOS/iOS).

---

## 1. Alle Markdown-Dateien (`.md`) und ihre Bedeutung

### 1.1 Projekt-, Architektur- & Governance-Dokumentation

| Datei | Bedeutung |
| :--- | :--- |
| [`README.md`](../README.md) | Einstiegsdokumentation für Anwender und Entwickler: Funktionsumfang (macOS & iPadOS/iOS), Voraussetzungen, Build-/Test-Kommandos (`./scripts/verify.sh`, `./scripts/verify-ios-ui.sh`), Lizenz/Markenrechte und Projektstruktur. |
| [`SPEC.md`](../SPEC.md) | Verbindliche Produktspezifikation über alle Meilensteine (**V1.0–V2.0 M3**): Apple-Notes-Roundtrip, Format-Bridges, Agentic Workflows, Best Practices, Lokalisierung, Section/XML-Folding, bidirektionales macOS Share Sheet sowie Multi-Plattform `AntiMarkKit`, `AntiMarkiOS` und `AntiMarkiOSShareExtension`. |
| [`DECISIONS.md`](../DECISIONS.md) | Architecture Decision Records (**ADR-001** bis **ADR-018**): Begründung aller wesentlichen technischen Entscheidungen (u. a. `cmark-gfm`, `WKURLSchemeHandler`, `xcodegen`, Pages-16-Hardening, TextKit-1-Folding, macOS Share Extension, SignedRelease-Notarisierung, Multi-Plattform-Architektur & `AntiMarkiOS` M2/M3). |
| [`DESIGN.md`](../DESIGN.md) | Visuelles Gestaltungs- und Icon-Konzept von AntiMark: Farbpalette, Typografie, Dark-/Light-Mode-Prinzipien, **Wublitz-Linie**, **Agenten-Dot** und macOS-/iOS-Squircle-Komposition. |
| [`STATUS.md`](../STATUS.md) | Handover- und Meilenstein-Log für Session-Kontinuität: aktueller Branch/Commit, verifizierter Teststatus (macOS & iOS/iPadOS) und offene bzw. nächste Schritte. |
| [`LICENSE`](../LICENSE) | MIT-Lizenz für Quellcode und technische Dokumentation (inkl. Verweis auf separate Markenrechte). |
| [`docs/design/LICENSE-BRAND.md`](design/LICENSE-BRAND.md) | **All Rights Reserved**-Regelung für Markenname, App-Icon und Wublitz-Suite-Design-Assets. |
| [`GEMINI.md`](../GEMINI.md) | Projekt-Konstitution & Engineering-Standards (Rollenverteilung, Technologie-Stack, Clean-Master-/Commit-Gate-Regeln, E2E-Testpflicht, Vorab-Testmatrix, Handover-Protokoll). |
| [`AGENTS.md`](../AGENTS.md) | Agenten-Steuerungsdatei im Root (tool-unabhängiges Gegenstück zu `GEMINI.md` für Coding-Agenten mit identischen Leitplanken). |
| [`QA.md`](../QA.md) | Unabhängige QA-Rolle: Auftrag, Pflichtläufe, Finding-Format, Bericht und Abnahme-Empfehlung. Gilt tool-unabhängig für jede Folgesession. |
| [`docs/PORTABILITY.md`](PORTABILITY.md) | Portabilitäts-Architektur: strikte Trennung der OS-unabhängigen Kernformate/-regeln (`CoreMarkdown`, YAML, XML-Tags, `<documents>`, Cleanup) von macOS-spezifischen Adaptern inkl. Windows-/Linux-Portierungsmatrix. |
| [`docs/design/BRAND_ASSETS_GUIDE.md`](design/BRAND_ASSETS_GUIDE.md) | Verbindliche Marken- und Suite-Leitplanken für Folge-Apps & andere Plattformen: exakte Koordinaten, Farben, Proportionen und Anwendungsregeln für Wublitz-Linie und Agenten-Dot. |
| [`docs/FILE_INDEX.md`](FILE_INDEX.md) | Diese Übersicht aller Markdown- und design-relevanten Dateien im Repository. |

### 1.2 Golden-Master-Testfixtures (`.md`)

| Datei | Bedeutung |
| :--- | :--- |
| [`Fixtures/GoldenMaster/Empty Note/Empty Note.md`](../Fixtures/GoldenMaster/Empty%20Note/Empty%20Note.md) | Minimaler Apple-Notizen-Export mit Titel und `#Tag` für Roundtrip- & Rendering-Tests. |
| [`Fixtures/GoldenMaster/Rich Elements Note/Rich Elements Note.md`](../Fixtures/GoldenMaster/Rich%20Elements%20Note/Rich%20Elements%20Note.md) | Umfangreiche Apple-Notizen-Referenzdatei (Überschriften, Checklisten, Zitate, Tabellen, Code, Trailing-Spaces `  `) für Byte-Treue- und Export-/Import-E2E-Tests. |
| [`Fixtures/GoldenMaster/Attachments Note/Attachments Note.md`](../Fixtures/GoldenMaster/Attachments%20Note/Attachments%20Note.md) | Realistisches Notiz-Bündel mit lokalem `Attachments/`-Ordner (PNG, PDF, Audio) für Offline-Vorschau-, Base64-HTML-, PDF-, DOCX- und Pages-Systemtests. |

---

## 2. Alle für Design relevanten Dateien

### 2.1 Marken-Dokumentation & SVG-Referenzbausteine

| Datei | Design-Rolle |
| :--- | :--- |
| [`DESIGN.md`](../DESIGN.md) | Übergeordnetes visuelles Konzept, Farbwerte und Icon-Geometrie von AntiMark. |
| [`docs/design/BRAND_ASSETS_GUIDE.md`](design/BRAND_ASSETS_GUIDE.md) | Wiederverwendbare Marken-Richtlinien der Wublitz-Suite (Geometrie, Farbcodes, Plattform-Exportregeln). |
| [`docs/design/wublitz-signature.svg`](design/wublitz-signature.svg) | Isolierte **Wublitz-Linie** als exakter kubischer Bézier-Pfad (`1024×1024`-Koordinatensystem). |
| [`docs/design/agent-dot.svg`](design/agent-dot.svg) | Isolierter **Agenten-Dot** (Amber-Glow-Akzent) als skalierbarer Vektorbaustein. |
| [`docs/design/wublitz-suite-base-template.svg`](design/wublitz-suite-base-template.svg) | Leere Suite-Vorlage (Squircle-Hintergrund, Verlauf, Wublitz-Linie & Agenten-Dot ohne App-Monogramm) als Ausgangsbasis für weitere Apps. |
| [`docs/design/antimark-icon-master.svg`](design/antimark-icon-master.svg) | Vollständiges AntiMark-Master-Icon inkl. Monogramm als plattformunabhängige SVG-Referenz. |

### 2.2 App-Icon-Generator & Asset Catalogs (macOS & iOS/iPadOS)

| Datei | Design-Rolle |
| :--- | :--- |
| [`scripts/generate_app_icon.swift`](../scripts/generate_app_icon.swift) | Programmatischer CoreGraphics-Icon-Generator (Single Source of Truth für alle gerenderten App-Icon-Größen). |
| [`Sources/AntiMarkApp/Assets.xcassets/Contents.json`](../Sources/AntiMarkApp/Assets.xcassets/Contents.json) | Root-Manifest des macOS-Asset-Katalogs. |
| [`Sources/AntiMarkApp/Assets.xcassets/AppIcon.appiconset/Contents.json`](../Sources/AntiMarkApp/Assets.xcassets/AppIcon.appiconset/Contents.json) | Zuordnung der 10 gerenderten macOS-App-Icon-PNGs (`icon_16x16.png` bis `icon_512x512@2x.png`) im selben Ordner. |
| [`Sources/AntiMarkiOS/Assets.xcassets/Contents.json`](../Sources/AntiMarkiOS/Assets.xcassets/Contents.json) | Root-Manifest des iOS-/iPadOS-Asset-Katalogs (`AppIcon.appiconset`). |

### 2.3 Visuelles Styling, Typografie, Vorschau-CSS & UI-Komponenten im Code

| Datei | Design-Rolle |
| :--- | :--- |
| [`Packages/AntiMarkKit/Sources/CoreMarkdown/MarkdownHTMLRenderer.swift`](../Packages/AntiMarkKit/Sources/CoreMarkdown/MarkdownHTMLRenderer.swift) | Definiert das komplette CSS/HTML-Theme der Live-Vorschau, der Offline-Hilfe und der HTML-/PDF-Exporte (Light/Dark Mode, Typografie, Tabellen, YAML-Frontmatter-Karte, XML-Prompt-Callouts, Anhangs-Karten, Fold-Chevrons). |
| [`Packages/AntiMarkKit/Sources/CoreMarkdown/MarkdownSyntaxHighlighter.swift`](../Packages/AntiMarkKit/Sources/CoreMarkdown/MarkdownSyntaxHighlighter.swift) | Farb- und Schrift-Highlighting im Quelltext-Editor (Überschriften, Fett/Kursiv, Code, Listen, YAML-Frontmatter, XML-Prompt-Tags). |
| [`Sources/AntiMarkApp/ContentView.swift`](../Sources/AntiMarkApp/ContentView.swift) | macOS-Hauptfenster-Layout (Two-Pane-Split, Toolbar-/Ansichtsmodi, Statusleiste mit Zeichen-/Token-Feedback & YAML-Warn-Badge). |
| [`Sources/AntiMarkApp/MarkdownEditorView.swift`](../Sources/AntiMarkApp/MarkdownEditorView.swift) | Visuelle Konfiguration des macOS-`NSTextView` (Monospace-Typografie, Einrückungen, Ränder, Fold-Gutter, Suchtreffer-Hervorhebung). |
| [`Sources/AntiMarkApp/MarkdownPreviewView.swift`](../Sources/AntiMarkApp/MarkdownPreviewView.swift) | Einbettung der macOS-`WKWebView`-Vorschau inkl. Offline-Medienanzeige (`WKURLSchemeHandler`) und sanftem Scroll-Sync. |
| [`Sources/AntiMarkApp/SearchReplaceBarView.swift`](../Sources/AntiMarkApp/SearchReplaceBarView.swift) | Gestaltung der kompakten macOS-Inline-Such- und Ersetzen-Leiste (Regex-/Case-Toggles, Trefferzähler, Fehlerrahmen). |
| [`Sources/AntiMarkApp/AboutWindowController.swift`](../Sources/AntiMarkApp/AboutWindowController.swift) | Layout und Typografie des nativen macOS-About-Fensters (App-Icon, Version, Copyright, Tagline). |
| [`Sources/AntiMarkApp/HelpWindowController.swift`](../Sources/AntiMarkApp/HelpWindowController.swift) | Zweispaltiges Layout der macOS-In-App-Hilfe (Material-Sidebar mit SF-Symbols + integrierte `MarkdownPreviewView`). |
| [`Sources/AntiMarkApp/AgentContextPreviewWindowController.swift`](../Sources/AntiMarkApp/AgentContextPreviewWindowController.swift) | Dialog-Layout der `<documents>`-Bundle-Vorschau (Statistik-Kopfzeile, Dateiliste, übersprungene Elemente, Aktionsleiste). |
| [`Sources/AntiMarkApp/NativePDFExporter.swift`](../Sources/AntiMarkApp/NativePDFExporter.swift) | Druck-/Seitenlayout (Ränder, A4-Druckstil im hellen Theme) für den nativen macOS-PDF-Export. |
| [`Sources/AntiMarkiOS/iOSDocumentEditorView.swift`](../Sources/AntiMarkiOS/iOSDocumentEditorView.swift) | Adaptives iPadOS-/iOS-Hauptlayout (Split-/Compact-Mode-Bar, Toolbar-Menüs inkl. Dateinamen-Header im Share-Menü, Save-As-Options-Sheet, Statusbar mit Grabber-Margin). |
| [`Sources/AntiMarkiOS/iOSMarkdownEditorView.swift`](../Sources/AntiMarkiOS/iOSMarkdownEditorView.swift) | TextKit-1-`UITextView`, iOS-Syntax-Highlighting (inkl. kontraststarkem Light-Mode-`#Tag`) und kompakte `iOSKeyboardAccessoryToolbar` ohne Overflow. |
| [`Sources/AntiMarkiOS/iOSFoldSupport.swift`](../Sources/AntiMarkiOS/iOSFoldSupport.swift) | Viewport-begrenztes Fold-Overlay (`⌄`/`›`-Chevrons & geklemmte `⋯`-Ellipsis-Pills) und TextKit-1-Glyph-Hiding auf iPadOS/iOS. |
| [`Sources/AntiMarkiOS/iOSMarkdownPreviewView.swift`](../Sources/AntiMarkiOS/iOSMarkdownPreviewView.swift) | Offline-`WKWebView`-Vorschau auf iPadOS/iOS mit `antimark-asset://`, bidirektionalem Scroll-Sync und Fold-/Checkbox-Callbacks. |
| [`Sources/AntiMarkiOS/iOSSearchReplaceBarView.swift`](../Sources/AntiMarkiOS/iOSSearchReplaceBarView.swift) | Responsive iPadOS-/iOS-Such- und Ersetzen-Leiste (zweizeilig auf kompaktem iPhone, einzeilig auf iPadOS). |
| [`Sources/AntiMarkiOS/iOSNativePDFExporter.swift`](../Sources/AntiMarkiOS/iOSNativePDFExporter.swift) | Nativer A4-Druck-PDF-Export über `WKWebView.pdf(configuration:)` auf iPadOS/iOS (ohne Sandbox-`file:///`-Links). |
