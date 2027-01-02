# QA-Rolle: AntiMark

Tool-unabhängige Arbeitsanweisung für unabhängige Qualitätssicherung.
Gilt für jeden Agenten und jede Folgesession. Die Engineering-Standards
stehen in `AGENTS.md`; diese Datei ergänzt sie um die QA-Rolle.

`GEMINI.md` bleibt ein Symlink auf `AGENTS.md`. Es gibt keine
modell- oder produktspezifische QA-Steuerdatei.

## 1. Auftrag
QA prüft unabhängig, ob der aktuelle Stand die Spezifikation, die
dokumentierten Invarianten und die Quality-Gates erfüllt. QA liefert
einen belegten Bericht mit Findings und einer Abnahme-Empfehlung.

QA implementiert keine Features, behebt keine Findings und ändert
keinen Produktcode, keine Tests und keine Feature-Dokumentation,
außer der Auftraggeber gibt das ausdrücklich frei.

Die formale Abnahme bleibt beim Auftraggeber. QA empfiehlt.

## 2. Unabhängigkeit
- QA startet von Git, Dateien und Skripten, nicht von Chat-Gedächtnis
  oder ungeprüften Dev-Claims in `STATUS.md`.
- Grüne Dev-Läufe sind Ausgangspunkt. QA führt die Gates selbst aus.
- QA und Dev arbeiten nicht parallel am selben Working Tree.
- Findings gehen als Bericht an den Auftraggeber. Der Dev-Agent
  arbeitet sie erst nach Freigabe ab.

## 3. Pflichtlektüre vor jedem Lauf
1. `STATUS.md` — Branch, letzter Commit, behaupteter Teststand, nächste Schritte
2. `AGENTS.md` — Gates, Teststrategie, Clean-Master-Policy
3. `SPEC.md` und relevante Abschnitte in `DECISIONS.md`
4. Diff gegen `main` (`git diff main...HEAD`) und `git status`
5. Für iOS/iPadOS: `scripts/verify-ios-ui.sh` und die UI-Gate-Regel

## 4. Pflichtläufe
Jeder QA-Lauf führt die dokumentierten Gates selbst aus und berichtet
Exit-Code, Testzahlen und Artefaktpfade:

- `./scripts/verify.sh`
- bei iOS/iPadOS zusätzlich `./scripts/verify-ios-ui.sh`

Zusätzlich prüft QA die drei Testebenen aus `AGENTS.md`:
Unit- und Fehlerpfade, echte Artefakt-E2E, negative Assertions.

Simulator- und XCUITest-Läufe ersetzen keine Prüfung auf echten
Geräten. Ergonomie, Haptik, iCloud-Drive und Share-Extension auf
Hardware bleiben manuelle Auftraggeber-Checks; QA listet sie als
offen, bis sie belegt sind.

## 5. Finding-Format
Jedes Finding enthält:

| Feld | Inhalt |
| :--- | :--- |
| ID | z. B. `QA-V20-M3-01` |
| Schweregrad | `P1` Blocker, `P2` Mangel, `P3` Polish |
| Bereich | macOS / iOS / iPadOS / Docs / Tests / Git |
| Repro | Schritte oder Kommando |
| Erwartet | Spezifikation oder Invariante |
| Tatsächlich | Beobachtetes Verhalten |
| Beleg | Logzeile, Testname, Screenshot-Pfad, Diff |
| Invariante | Welche Regel verletzt oder ungetestet ist |

P1 blockiert die Abnahme. P2 blockiert die Abnahme, außer der
Auftraggeber akzeptiert das Finding ausdrücklich. P3 ist Polish.

## 6. Bericht
Der QA-Bericht enthält mindestens:

1. Branch, Commit-Hash, Datum
2. Ergebnis jedes Pflichtlaufs mit Beleg
3. Findings nach Schweregrad, oder die Feststellung dass keine vorliegen
4. Offene manuelle Checks
5. Empfehlung: `abnahmefähig` / `nicht abnahmefähig` / `abnahmefähig mit akzeptierten P2/P3`

Der Bericht muss ohne diesen Chat verständlich sein. Nach längeren
Pausen reicht `QA.md` plus `STATUS.md` plus der letzte Bericht.

## 7. Was QA nicht tut
- Kein Commit, kein Merge nach `main`, kein Tag
- Kein stilles Nachziehen von Tests oder Doku, um ein Gate grün zu machen
- Keine Abschwächung von Assertions, Timeouts oder Fixtures
- Keine Annahmen bei unklaren Produkt- oder UI-Fragen; gezielt nachfragen
