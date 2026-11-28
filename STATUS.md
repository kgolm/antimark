# Projektstatus: AntiMark

## Git-Stand
- **Aktueller Branch:** `main`
- **Basis:** Initialer Basis-Commit (`GEMINI.md`, `SPEC.md`, `STATUS.md`)
- **Build- / Teststatus:** Noch kein Code generiert (Phase 0: Spezifikationsanalyse & Klärung offener Fragen)

## Abgeschlossene Aufgaben
- [x] `GEMINI.md` (Projekt-Konstitution & Engineering-Standards) im Projektverzeichnis verankert
- [x] `SPEC.md` (MVP-Spezifikation Version 1.0) angelegt
- [x] Initiale `STATUS.md` für das Session-Handover-Protokoll erstellt
- [x] Lokale Toolchain-Bestandsaufnahme (macOS, Xcode/CommandLineTools, `xcodegen`, Git)

## Nächste Arbeitsschritte
1. **Anforderungsklärung:** Offene fachliche und technische Rückfragen zu Apple-Notizen-Exportformat, Zwischenablage-Verhalten, Hotkeys, Editor-/Vorschau-Details und lokaler Xcode-Toolchain mit dem Auftraggeber klären.
2. **Meilensteinplan verabschieden:** Schrittweisen Umsetzungsplan inklusive Feature-Branches und Verification-Gates abstimmen.
3. **Meilenstein 1 (`feat/project-setup`):** Xcode-Projekt deklarativ über `xcodegen` (`project.yml`) und die drei Module (`CoreMarkdown`, `DocumentIO`, `AntiMarkApp`) inklusive Test-Targets aufsetzen und gegen das Commit-Gate (`xcodebuild build` & `xcodebuild test`) verifizieren.

## Offene Fragen / Blocker
- Klärung der fachlichen & technischen Rückfragen aus der Spezifikationsanalyse (siehe Gesprächsverlauf).
- **Toolchain-Hinweis:** `/Applications/Xcode.app` ist installiert (Swift 6.4.2, macOS 27.2.1), `xcode-select` zeigt jedoch aktuell auf `/Library/Developer/CommandLineTools` (Umstellung auf `/Applications/Xcode.app/Contents/Developer` erforderlich). `xcodegen` wird per Homebrew nachinstalliert.
