# UI-Vorschau ohne WoW-Client

Rendert HUD, Tour, Big-Drop-Toast, Händler-Verkaufsknopf, Minimap-Button und Fenster von HIVE Farm offline als PNG – für schnelle Sichtprüfung von Layout, Abständen, Überlappungen, abgeschnittenen Texten, Kontrast und Icon-Schärfe.

```sh
./tools/preview/run.sh [outdir] [filter]   # Standard: /tmp/hivefarm-preview, filter z. B. "window-"
```

- `capture.lua` lädt das Addon (TOC-Reihenfolge) in den Test-Stub `tests/wowstub.lua`, spielt Szenarien über echte Events/APIs ein (Loot, Gold, Instanz-Runs, Resets, Entzaubern, Händler, Minimap) und schreibt den Frame-Baum als JSON nach `<outdir>/.work/json/`.
- `render.py` löst die Anker auf (inkl. Zwei-Punkt-Streckung, `SetAllPoints`, Scale), sortiert nach Strata/Level/Layer und zeichnet mit den echten Inter-Schriften und TGA-Medien auf einen „Spielwelt“-Hintergrund. Optional liest die Umgebungsvariable `HIVEFARM_ICON_CACHE` echte Blizzard-Item-Icons (`.png`/`.jpg`/`.jpeg`/`.tga` nach Dateiname) ein; ohne Cache werden neutrale Platzhalter gezeichnet.
- Pro Szenario drei Bilder: `@1x` (1 UI-Einheit = 1 px, wie 1080p bei UI-Scale ≈ 0,71, Texturen bilinear ohne Mipmaps wie die GPU), `@1x-mip` (sauber heruntergerechnet) und `@2x` (Detailansicht).
- Szenarien (deDE):
  - **HUD Kompakt (`a`–`h`):** `a-ready` (bereit), `b-running` (laufend mit Split & Loot-Ticker), `c-instance` (4/5 Lockouts, Run-Timer vs. Bestzeit, Entzaubern-Knopf, knappe Taschen), `d-frameless` & `d2-frameless-instance` (rahmenlos, Open World & Instanz), `e-goal-junk` (Goldziel + Müll-Abwurf), `f-open` (Beutel öffnen im Aktionsslot), `g-loot-expanded` (aufgeklappte & gescrollte Drop-Liste), `h-loot-empty` (leere Drop-Liste nach `Neu` mit stabiler Höhe).
  - **HUD Micro (`a`–`f`):** `a-ready`, `b-running`, `c-instance`, `d-frameless` (rahmenlose Instanz), `e-goal-junk`, `f-open`.
  - **Erststart-Tour:** `tour` (Kompakt-Vorschau) und `tour-micro` (Micro-Vorschau).
  - **Big-Drop-Toast & Händler-1-Klick-Verkauf:** `toast-bigdrop` und `merchant-sell`.
  - **Minimap-Button:** `minimap-standalone` (36×36 rund) und `minimap-dock` (24×24 Collector-Dock), jeweils im Ruhezustand und als Hover-Vorschau.
  - **Fenster-Tabs:** `session`, `stats`, `prices`, `hud`.
- Zusätzliche `enUS`-Szenarien: HUD Kompakt (`c-instance`, `d-frameless`), HUD Micro (`c-instance`), `toast-bigdrop`, `merchant-sell` sowie alle 4 Fenster-Tabs (`session`, `stats`, `prices`, `hud`).

Grenzen: Ohne gesetztes `HIVEFARM_ICON_CACHE` sind Item-Icons neutrale Platzhalter; Kerning/Hinting weicht leicht vom Client ab, Farbcodes `|c…|r` werden entfernt statt eingefärbt, allgemeine Hover-/Animationszustände außerhalb der expliziten Minimap-Hover-Szenarien werden nicht gezeigt. PNGs und JSON landen immer außerhalb des Repos.
