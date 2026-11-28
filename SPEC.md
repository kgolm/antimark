# Spezifikation: AntiMark (macOS Markdown Editor)

## 1. Zielsetzung
Entwicklung einer nativen, produktionstauglichen macOS-Anwendung namens **AntiMark** zum Erstellen, Bearbeiten und Verwalten von Markdown-Dokumenten – speziell optimiert für das Zusammenspiel mit **Apple Notizen** sowie für Markdown-Steuerungsdateien von KI-Agenten (`GEMINI.md`, `AGENTS.md`, `SPEC.md`).

## 2. Kernfunktionen (MVP / Version 1.0)
- **Two-Pane-Design:** Synchronisierte Split-View-Ansicht mit dem Markdown-Quelltext-Editor links und der gerenderten Live-Vorschau rechts (inkl. Option zum Ein-/Ausblenden einer Pane).
- **Apple-Notizen-Kompatibilität (Dateisystem & Struktur):**
  - Verzeichnisse/Bündel, die aus Apple Notizen als Markdown exportiert wurden (inklusive eingebetteter Bilder und Anhänge in Unterverzeichnissen), müssen sich ohne Veränderung der Ordner- und Linkstruktur öffnen, bearbeiten, speichern und anschließend wieder verlustfrei über *Import Markdown* in Apple Notizen importieren lassen.
- **Apple-Notizen-Kompatibilität (Zwischenablage):**
  - Nahtloses Kopieren und Einfügen zwischen AntiMark und Apple Notizen, inklusive expliziter Befehle für *„Als Markdown kopieren“* und *„Als Markdown einsetzen“*.
- **Bedienung & Hotkeys (macOS-nativ):**
  - Ergonomie, Navigation und Tastaturkürzel orientieren sich eng an Apple Notizen (z. B. `⇧⌘H` für Überschrift, `⇧⌘B` für Fett, `⇧⌘I` für Kursiv, `⇧⌘L` für Checklisten/Listen, `⌘K` für Links).
  - Standardkonformes macOS-Verhalten (Fenster-Management, Datei-Dialoge, Zuletzt benutzt, Auto-Save/Versions, Dark/Light Mode).
- **Funktionsumfang Markdown (V1):**
  - Alle von Apple Notizen unterstützten Markdown-Elemente: Überschriften (H1–H3), Fett, Kursiv, Durchgestrichen, Monospace/Code-Blöcke, Aufzählungslisten, nummerierte Listen, Checklisten (`- [ ]` / `- [x]`), Blockquotes, Links, Tabellen und lokale Bilder.

## 3. Architektur-Anforderungen
- **Erweiterbarkeit:** Saubere Trennung von Core-Logik und UI, sodass in späteren Ausbaustufen weitere Im-/Export-Formate (z. B. via `pandoc` für DOCX, PDF, HTML) als austauschbare Adapter ergänzt werden können, ohne den Editor-Kern zu verändern.
