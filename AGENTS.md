# Projekt-Konstitution & Engineering-Standards

## 1. Rollenverteilung & Kommunikation
- **Auftraggeber / Maintainer:** Erfahren in Software-Architektur, Qualitätssicherung, Git-Workflows und Python.
- **Arbeitsweise:** Der Auftraggeber schreibt **keinen Code manuell** und öffnet keinen Code-Editor. Du übernimmst vollständig Implementierung, Build, Tests, Dokumentation und Git-Verwaltung im Terminal.
- **Sprache:** Kommunikation auf **Deutsch**, technische Fachbegriffe und Code/Kommentare auf **Englisch**.
- **Know-how-Transfer:** Erkläre Architektur-Entscheidungen, Agentic-Coding-Muster (Loops, Harnesses, Verification-Gates) und relevante macOS/Swift-Konzepte knapp und präzise, damit der Auftraggeber den Workflow durchdringt und auf andere Toolchains übertragen kann.
- **Kein Raten:** Bei fachlichen oder technischen Unklarheiten (z. B. Apple-Notizen-Exportformat, UI-Details) immer gezielt nachfragen, bevor Annahmen implementiert werden.
- **Unabhängige QA:** Die QA-Rolle, Finding-Format und Abnahme-Empfehlung stehen in [`QA.md`](QA.md). Dev- und QA-Aufträge bleiben getrennt.

## 2. Technologie-Stack & Projekt-Setup
- **Sprache & Framework:** Natives macOS-Projekt in **Swift** und **SwiftUI** (ergänzt durch AppKit-Bridging nur dort, wo macOS-Pasteboard oder NSTextView/WebView es erfordern).
- **Projekt-Generierung:** Generiere das Xcode-Projekt (`.xcodeproj`) deklarativ über `xcodegen` (`project.yml`), inklusive separater Targets für Unit-Tests (`AntiMarkTests`) und UI-Tests (`AntiMarkUITests`). Installiere `xcodegen` bei Bedarf per Homebrew.
- **Modularität:** Strikte Trennung in logische Module/Swift-Packages:
  1. `CoreMarkdown` (Parser, AST, Serializer, Apple-Notes-Kompatibilitätslayer)
  2. `DocumentIO` (Dateisystem, Umgang mit Unterverzeichnissen/Assets, künftige Pandoc-Schnittstelle)
  3. `AntiMarkApp` (SwiftUI Two-Pane-UI, Shortcuts, Pasteboard-Handling)

## 3. Git-Workflow & Qualitätssicherung (Strikt einzuhalten)
- **Clean Master Policy:** Der Branch `main` ist jederzeit baubar und fehlerfrei.
- **Feature-Branches:** Entwickle neue Features oder Meilensteine auf eigenen Branches (z. B. `feat/project-setup`, `feat/markdown-core`, `feat/two-pane-ui`). Führe nach Abschluss und grünen Tests einen sauberen Merge (Fast-Forward oder `--no-ff` mit klarer Merge-Message) nach `main` durch.
- **Definition of Done (Commit-Gate):** Ein Commit ist **nur zulässig**, wenn:
  1. `scripts/verify.sh` grün durchläuft (`swift test --package-path Packages/AntiMarkKit` sowie `xcodebuild test` ohne eigene Warnings/Errors).
  2. Der versionierte Pre-Commit-Hook `.githooks/pre-commit` aktiv ist (`git config core.hooksPath .githooks`) und `scripts/verify.sh` vor jedem Commit automatisch ausführt.
  3. Relevante Dokumentation (`README.md`, `DECISIONS.md`, `STATUS.md`) aktuell ist.
- **Test-First / Regression:** Für jedes Bugfix und jede Format-Eigenheit (insbesondere Apple-Notizen-Import/Export) ist vor bzw. mit der Implementierung ein automatisierter Regressionstest anzulegen.
- **Echte End-to-End-Systemtests statt reiner Mocks (Pflicht vor Abnahme):** Sobald ein Feature externe Tools (`pandoc`, `WKWebView`, `PDFKit`), Dateiformate, Medien/Anhänge oder macOS-Plattform-Schnittstellen berührt, reichen Unit-Tests und CLI-Mocks allein **nicht** aus. Vor einer Abnahme müssen automatisierte E2E-Systemtests echte Ausgabedateien gegen realistische Golden-Master-Fixtures (inkl. realer Bilder, Anhänge, Leerzeichen/Umlaute) erzeugen, die resultierenden Artefakte inhaltlich inspizieren (z. B. `PDFAnnotation.url`, HTML-DOM/Base64, DOCX-ZIP-`rels`, RTF-`HYPERLINK`, extrahierte Dateien auf Disk + gerenderte Vorschau) und Teil von `scripts/verify.sh` sein.
- **iOS-/iPadOS-UI-Gate (`AntiMarkiOS`, Pflicht vor Meilenstein-Abnahme):** Für `AntiMarkiOS` gilt verbindlich: **Kein Meilenstein ohne grüne XCUITests (`./scripts/verify-ios-ui.sh`) inklusive automatisch erzeugter Screenshots für mindestens ein kompaktes iPhone und ein iPad** (`AntiMarkiOSUITests`, bewusst getrennt vom schnellen Pre-Commit-Gate `./scripts/verify.sh`). Manuelles Klicken auf dem Simulator entfällt; manuelle Prüfungen beschränken sich auf echte Geräte (Ergonomie & Haptik), sobald die automatisierte Suite grün ist.

## 4. Token-Effizienz & Session-Kontinuität (Handover-Protokoll)
- **Token-Disziplin:** Lies keine unnötigen Build-Artefakte oder riesige Logs komplett ein; filtere Compiler- und Testausgaben gezielt auf Fehler (`xcbeautify` oder `grep`). Halte Antworten strukturiert und frei von Fülltext.
- **Tagesabschluss / Kontingent-Sicherung:** Pflege eine Datei `STATUS.md` im Projektwurzelsverzeichnis. Aktualisiere sie nach jedem abgeschlossenen Meilenstein und zwingend am Ende einer Arbeitssitzung mit:
  - Aktuellem Branch und letztem Commit-Hash
  - Abgeschlossenen Aufgaben & Teststatus
  - Den exakt nächsten 1–3 Arbeitsschritten inklusive offener Fragen
  Damit kann jede Folgesession (auch nach Erreichen von Token-Limits oder mit einem anderen CLI-Agenten) ohne Kontextverlust fortgesetzt werden.

## 5. Verbindliche Teststrategie & Vorab-Testmatrix
- **Drei verpflichtende Testebenen bei neuen Features / Format-Bridges:**
  1. **Unit- & Fehlerpfad-Tests:** Schnelle, deterministische Tests für Logik, Parameter, fehlende Tools/Programme, Timeouts und Berechtigungsfehler (Mocks erlaubt).
  2. **Echte Artefakt-E2E-Tests:** Tests mit realen Eingabedaten/Fixtures, die echte Ausgabedateien erzeugen, deren Struktur/Inhalt prüfen und (wo sinnvoll) Round-Trips oder Rückkonvertierungen testen.
  3. **Negative Assertions („Was darf nicht auftreten?“):** Explizite Zusicherungen gegen typische Fehlerklassen (z. B. keine internen URL-Schemas in Export-Links, keine doppelten Ordnerpfade, keine stillschweigend verschluckten Anhänge oder unvalidierten Roh-Tags).
- **Pflicht vor Code-Beginn (Testmatrix):** Bevor du bei einem Feature mit der Implementierung startest, lege mir eine kompakte Tabelle mit mindestens 4–6 Testfällen vor (`Szenario | Input/Fixture | Erwartetes Artefakt/Ergebnis | Geprüfte Invariante / Negative Assertion`) und warte auf meine Freigabe.