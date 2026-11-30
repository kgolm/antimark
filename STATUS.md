# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `main` (Version 1.0 + Abnahme-Issue-Fixes vollständig gemergt)
- **Build- / Teststatus:**
  - `xcodebuild build`: **GRÜN** (0 eigene Warnings/Errors)
  - `xcodebuild test`: **GRÜN** (`AntiMarkTests` 14/14, `AntiMarkUITests` 1/1)
  - `swift test --package-path Packages/AntiMarkKit`: **GRÜN** (`CoreMarkdownTests` 15/15, `DocumentIOTests` 6/6)
  - **Gesamt:** 36/36 automatisierte Tests grün

## Abgeschlossene Aufgaben
- [x] **V1.0 MVP (M1–M6):** Projekt-Setup, `CoreMarkdown`, `DocumentIO`, Two-Pane-UI, Apple-Notizen-Shortcuts, `PasteboardBridge`, KI-Dateien-Regressionstests.
- [x] **Abnahme-Fix 1 (`fix/preview-checkbox-scroll`):** In-place DOM-Updates via `callAsyncJavaScript` (`antimarkUpdateBody`) + Erhalt der Editor-Scrollposition beim Checkbox-Klick (`scrollToSelection: false`, `isSuppressingScrollSync`); UI-Test gegen macOS Window-Restoration gehärtet (`-ApplePersistenceIgnoreState YES`).
- [x] **Abnahme-Fix 2 (`fix/line-based-scroll-sync`):** `MarkdownLineMapper` + `data-line`-Anker auch auf inline Bildern/PDFs/Anhängen + stückweise linear interpoliertes Zeilen-Scroll-Sync (`antimarkScrollToLine`).
- [x] **Abnahme-Fix 3 (`feat/save-as-with-attachments`):** Explizites *Save As…* (`⇧⌥⌘S`) im *Ablage*-Menü mit nativer Checkbox im `NSSavePanel` zum optionalen Mitkopieren des `Attachments/`-Ordners (`DocumentStore.saveAs`).
- [x] **Abnahme-Fix 4 (`docs/spec-readme-cleanup`):** Umbenennung in *Copy as Rich Text (HTML/RTF)*, Aktualisierung von `SPEC.md` & `README.md` (Apple-Notes-Import-Systemgrenze & verifizierter Markdown-Clipboard-Workflow), `tests tmp/` und `.spm-cache/` in `.gitignore` aufgenommen.
- [x] **Abnahme-Fix 5 (`fix/file-menu-save-as` & `fix/file-menu-delegate-proxy`):** `FileMenuOrganizer` als weiterleitender `NSMenuDelegate`-Proxy auf dem *File*-Menü (überlebt SwiftUIs `menuNeedsUpdate`), platziert genau ein *Save As…* (`⇧⌘S`) direkt unter *Save* (`⌘S`) und *Duplicate* (`⌥⇧⌘S`) direkt darunter; verifiziert durch Host-App-Menütest & strengen XCUITest.

## Nächste Arbeitsschritte
1. **Erneute kurze Abnahme durch Auftraggeber:** `AntiMark.app` testen auf:
   - Zeilenbasiertes Scroll-Sync bei Dokumenten mit Bildern/Anhängen
   - Checkbox-Abhaken im Preview ohne Scroll-Sprung
   - *Save As…* (`⇧⌥⌘S`) inkl. Checkbox *„Copy Attachments folder“*
2. **Optional:** Release-Build nach `/Applications/AntiMark.app` kopieren.

## Offene Fragen / Blocker
- Keine.
