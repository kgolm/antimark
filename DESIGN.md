# Design-System: Wublitz-Suite & Wublitz-Signatur

Dieses Dokument definiert die verbindlichen visuellen Gestaltungsregeln für macOS-App-Icons der **Wublitz-Suite**, sodass künftige Anwendungen konsistent als Familie erkennbar sind und das zentrale Wiedererkennungsmerkmal (**Wublitz-Signatur**) direkt wiederverwendet werden kann.

---

## 1. Grundprinzip & Aufbau (1024 × 1024 px Master-Grid)

Jedes App-Icon der Wublitz-Suite folgt dem nativen macOS-HIG-Raster (1024 × 1024 px Canvas mit 100 px Außenrand für Schatten & optische Balance) in vier klar getrennten Ebenen:

| Ebene | Beschreibung | Spezifikation (@ 1024 px) |
| :--- | :--- | :--- |
| **1. Hintergrund (Squircle)** | Standard macOS App-Icon Squircle in tiefem, ruhigem Schieferblau | Box `824 × 824 px` zentriert (`x: 100, y: 100`), Apple Continuous Corner (`cornerRadius: 185.4`, `SwiftUI.Path(..., style: .continuous)`), weicher Drop-Shadow (`offset: (0, 20)`, `blur: 34`, `rgba(8,15,28,0.36)`), dezenter innerer 3 px Glas-Rand (`rgba(255,255,255,0.14)`). |
| **2. Vordergrund-Träger** | Stilisiertes Blatt / Karte in warmem Hellgrau/Elfenbein | Box `536 × 656 px` (`x: 244, y: 184`), Eckenradius `50 px` (links oben, links unten, rechts unten), weicher Elevation-Schatten (`offset: (0, 20)`, `blur: 36`, `rgba(8,15,31,0.40)`). |
| **3. Wublitz-Signatur** | Obere rechte Ecke als „Dog-ear“-Knick mit sanft geschwungener S-Kurve in klarem Mittelblau | Siehe Abschnitt 3 (normierte, skalierungsfeste Bézier-Geometrie). |
| **4. App-Motiv & Akzent** | Minimalistisches Funktionssymbol im Zentrum + optionaler Agenten-Akzentpunkt unten links | Für **AntiMark**: `#`-Überschrift + zwei ruhige Textlinien; unten links präziser Gold-/Bernstein-Punkt (`r = 24 px`). |

---

## 2. Farbpalette (sRGB)

| Token | Rolle | Hex | sRGB |
| :--- | :--- | :--- | :--- |
| `squircleTop` | Squircle-Verlauf oben | `#2F435E` | `(0.184, 0.263, 0.369)` |
| `squircleMid` | Squircle-Verlauf Mitte | `#24354C` | `(0.141, 0.208, 0.298)` |
| `squircleBottom` | Squircle-Verlauf unten | `#1A2738` | `(0.102, 0.153, 0.220)` |
| `sheetTop` | Dokumentblatt oben (warmes Elfenbein) | `#F9F6F0` | `(0.976, 0.965, 0.941)` |
| `sheetBottom` | Dokumentblatt unten | `#ECE8DF` | `(0.925, 0.910, 0.875)` |
| `wublitzLineLight` | **Wublitz-Linie** oben (klares Mittelblau) | `#4A96DA` | `(0.290, 0.588, 0.855)` |
| `wublitzLineDeep` | **Wublitz-Linie** unten | `#3277BE` | `(0.196, 0.467, 0.745)` |
| `wublitzFlapTop` | Knick-Fläche oben (sanftes Hellblau) | `#DAE8F5` | `(0.855, 0.910, 0.961)` |
| `wublitzFlapBottom` | Knick-Fläche unten | `#C3D9EE` | `(0.765, 0.851, 0.933)` |
| `markdownHash` | Primär-Typografie (`#`) | `#304663` | `(0.188, 0.275, 0.388)` |
| `headingBar` | Überschriften-Balken | `#394F6C` | `(0.224, 0.310, 0.424)` |
| `bodyLine1` / `bodyLine2` | Dezente Textzeilen | `#9EA8B5` / `#B6BEC9` | `(0.620, 0.659, 0.710)` / `(0.714, 0.745, 0.788)` |
| `agentGoldTop` / `Bottom` | Agenten-Symbol (Gold/Bernstein) | `#F2BA41` → `#D38618` | `(0.949, 0.729, 0.255)` → `(0.827, 0.525, 0.094)` |

---

## 3. Geometrie der „Wublitz-Signatur“ (Wiederverwendbare Spezifikation)

Das verbindende Markenzeichen aller Wublitz-Suite-Icons ist der **S-förmig abgetrennte Dog-ear-Knick** an der oberen rechten Ecke des Vordergrund-Trägers (inspiriert vom ruhigen Flussverlauf der Wublitz).

Für eine beliebige Vordergrund-Karte mit Rechteck `(x0, y0, width, height)` gilt:
- **Knick-Größe:** `d = width * 0.36` (bei `536 px` Breite: `d ≈ 193 px`).
- **Start- & Endpunkt:** `P0 = (x1 - d, y0)` (Oberkante) bis `P3 = (x1, y0 + d)` (rechte Kante).
- **Äußere Schnittkante:** Gerade Diagonale `P0 → P3` (klare, auch bei 16×16 px sofort lesbare Dog-ear-Silhouette).
- **Wublitz-Linie (C¹-glatte kubische S-Kurve in normierten Koordinaten `(u, v) ∈ [0, 1]²` relativ zu `P0` und `d`):**
  - Segment 1 (konkaver Schwung ins Blatt):
    - `P0  = (0.00, 0.00)`
    - `C1a = (0.02, 0.44)`
    - `C1b = (0.18, 0.68)`
    - `M   = (0.40, 0.74)` *(Wendepunkt)*
  - Segment 2 (konvexer Gegenschwung zur Kante, exakt `C¹`-stetig da `M - C1b == C2a - M = (0.22, 0.06)`):
    - `C2a = (0.62, 0.80)`
    - `C2b = (0.82, 0.90)`
    - `P3  = (1.00, 1.00)`
- **Invariante:** Alle Punkte erfüllen `v ≥ u`, sodass die `16 px` starke mittelblaue Wublitz-Linie vollständig innerhalb der Dokument-Silhouette liegt und an keiner Stelle abgeschnitten wird.
- **Tiefenwirkung:** Die Knick-Fläche (`P0 → M → P3 → P0`) erhält einen sanften Verlauf (`wublitzFlapTop → wublitzFlapBottom`) und wirft einen leichten Schatten (`offset: (-8, 14)`, `blur: 22`) auf das Elfenbeinblatt.

---

## 4. Wiederverwendung für künftige Wublitz-Suite-Apps

1. **Unverändert übernehmen:**
   - Squircle-Hintergrund (`WublitzPalette.squircle*`)
   - Vordergrund-Träger (`sheetTop → sheetBottom`)
   - `WublitzDogEarGeometry` (normierte S-Kurve + mittelblaue Wublitz-Linie)
2. **Pro App variieren:**
   - Nur die **Motiv-Zone** im Zentrum der Elfenbein-Karte (bei AntiMark: `#` + zwei Textlinien; bei künftigen Apps z. B. Terminal-Prompt, PDF-Raster, Audio-Welle oder Tabellen-Matrix).
   - Der **Agenten-Punkt** (unten links in warmem Gold/Bernstein) kennzeichnet Apps der Suite mit KI-Agenten-Workflows oder KI-Steuerungsfokus.

---

## 5. Automatisierte Generierung & Build-Integration

Der Master-Generator liegt unter [Scripts/generate_app_icon.swift](Scripts/generate_app_icon.swift) (reines Swift + CoreGraphics/SwiftUI, keine externen Grafik-Abhängigkeiten):

```bash
# 1. 1024x1024 Master-PNG rendern
swift Scripts/generate_app_icon.swift Sources/AntiMarkApp/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png

# 2. Alle macOS-Auflösungen per sips ableiten und per iconutil validieren
#    (16x16 bis 512x512 jeweils @1x und @2x in AppIcon.appiconset)
```
