# Brand & Icon Assets Guide — Wublitz-Suite

This guide defines the reusable visual guardrails and vector reference building blocks for **AntiMark** and future **Wublitz-Suite** applications across macOS, Windows, Linux, and Web. It complements the macOS-specific build spec in [../../DESIGN.md](../../DESIGN.md) and the Swift master generator in [../../scripts/generate_app_icon.swift](../../scripts/generate_app_icon.swift).

---

## 1. Visual Signature: Two Invariant Brand Anchors

Every Wublitz-Suite application achieves instant family recognition through two restrained, high-precision geometric elements on a calm slate-blue / warm-ivory canvas:

1. **Wublitz-Linie (Upper-Right Dog-Ear S-Curve):**
   - A $C^1$-smooth cubic Bézier S-curve in clear medium blue (`#4A96DA` → `#3277BE`) separating the folded upper-right dog-ear (`#DAE8F5` → `#C3D9EE`) from the warm ivory document card (`#F9F6F0` → `#ECE8DF`).
   - Inspired by the calm curve of the Wublitz river; remains unmistakable from `1024 × 1024 px` down to `16 × 16 px`.
2. **Agenten-Dot (Bottom-Left Warm Gold / Amber Accent):**
   - A single crisp circular accent dot (`r = 24 px` on the `1024 px` grid, gradient `#F2BA41` → `#D38618`, subtle warm rim highlight) positioned at `(342, 756)` in the bottom-left zone of the ivory card.
   - Semantically signals **AI-agent readiness / agentic workflow focus**. Non-agent utility apps in the suite may omit the dot while retaining the Wublitz-Linie.

---

## 2. Canonical Color Palette (sRGB / Hex)

| Token | Usage | Hex |
| :--- | :--- | :--- |
| `squircleTop` / `Mid` / `Bottom` | Slate-blue app tile gradient | `#2F435E` → `#24354C` → `#1A2738` |
| `sheetTop` / `sheetBottom` | Warm ivory foreground card | `#F9F6F0` → `#ECE8DF` |
| `wublitzLineLight` / `Deep` | **Wublitz-Linie** S-curve stroke (`16 px` @ 1024) | `#4A96DA` → `#3277BE` |
| `wublitzFlapTop` / `Bottom` | Folded dog-ear surface | `#DAE8F5` → `#C3D9EE` |
| `markdownHash` / `headingBar` | Primary app motif foreground | `#304663` / `#394F6C` |
| `bodyLine1` / `bodyLine2` | Subtle secondary structure lines | `#9EA8B5` / `#B6BEC9` |
| `agentGoldTop` / `Bottom` | **Agenten-Dot** gradient | `#F2BA41` → `#D38618` |

---

## 3. Exact Wublitz-Linie Geometry (`1024 × 1024` Master Grid)

For the foreground card `rect = (x: 244, y: 184, width: 536, height: 656)`, corner radius `r = 50`, and fold ratio `0.36` (`d = 192.96`):

- **Normalized S-curve `(u, v) ∈ [0, 1]²`** relative to `P0 = (x1 - d, y0)`:
  - `P0  = (0.00, 0.00)` → `(587.04, 184.00)`
  - `C1a = (0.02, 0.44)` → `(590.90, 268.90)`
  - `C1b = (0.18, 0.68)` → `(621.77, 315.21)`
  - `M   = (0.40, 0.74)` → `(664.22, 326.79)` *(exact $C^1$ inflection: `M - C1b == C2a - M`)*
  - `C2a = (0.62, 0.80)` → `(706.68, 338.37)`
  - `C2b = (0.82, 0.90)` → `(745.27, 357.66)`
  - `P3  = (1.00, 1.00)` → `(780.00, 376.96)`
- **Clipping Invariant:** Every control point satisfies `v ≥ u`, keeping the entire `16 px` ribbon strictly inside the diagonal cut `P0 → P3`.

---

## 4. Reference SVG Building Blocks (`docs/design/`)

All SVG files in this directory are self-contained XML 1.0 / SVG 1.1 vectors (zero embedded scripts, zero external resources):

| File | Purpose |
| :--- | :--- |
| [wublitz-signature.svg](wublitz-signature.svg) | Isolated Wublitz-Linie S-curve + dog-ear flap (`240 × 240` viewBox) for badges, headers, or custom layouts. |
| [agent-dot.svg](agent-dot.svg) | Isolated warm gold/amber Agenten-Dot (`96 × 96` viewBox) for agentic indicators & app icons. |
| [wublitz-suite-base-template.svg](wublitz-suite-base-template.svg) | Reusable `1024 × 1024` Wublitz-Suite base icon (squircle + ivory sheet + Wublitz-Linie + optional Agenten-Dot slot) with an empty center motif zone for follow-up apps. |
| [antimark-icon-master.svg](antimark-icon-master.svg) | Full vector master of the AntiMark app icon matching `scripts/generate_app_icon.swift` 1:1. |

---

## 5. Do's & Don'ts for Follow-Up Apps & Other Platforms

- **Do:** Keep the slate-blue tile, warm-ivory sheet, and exact Wublitz-Linie S-curve intact; differentiate sibling apps **solely** via the central motif (e.g., `#` + lines for AntiMark, `>_` for a CLI tool, grid/table for a data app) and the presence/absence of the Agenten-Dot.
- **Do:** Adapt outer tile corner masking to platform HIGs when exporting PNG/ICO/SVG icons (macOS continuous squircle `r = 185.4`, Windows 11 full-bleed / subtle rounded square, Linux/Freedesktop transparent-margin `hicolor` SVG).
- **Don't:** Change the Wublitz-Linie hue away from clear medium blue (`#4A96DA` → `#3277BE`), mirror the dog-ear to another corner, or crowd the bottom-left Agenten-Dot with secondary badges.
