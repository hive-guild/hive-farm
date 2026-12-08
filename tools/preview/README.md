# UI-Vorschau ohne WoW-Client

Rendert HUD, Big-Drop-Toast und Fenster von HIVE Farm offline als PNG – für schnelle Sichtprüfung von Layout, Abständen, Überlappungen, abgeschnittenen Texten, Kontrast und Icon-Schärfe.

```sh
./tools/preview/run.sh [outdir] [filter]   # Standard: /tmp/hivefarm-preview, filter z. B. "window-"
```

- `capture.lua` lädt das Addon (TOC-Reihenfolge) in den Test-Stub `tests/wowstub.lua`, spielt Szenarien über echte Events/APIs ein (Loot, Gold, Instanz-Runs, Resets, Entzaubern) und schreibt den Frame-Baum als JSON nach `<outdir>/.work/json/`.
- `render.py` löst die Anker auf (inkl. Zwei-Punkt-Streckung, `SetAllPoints`, Scale), sortiert nach Strata/Level/Layer und zeichnet mit den echten Inter-Schriften und TGA-Medien auf einen „Spielwelt“-Hintergrund.
- Pro Szenario drei Bilder: `@1x` (1 UI-Einheit = 1 px, wie 1080p bei UI-Scale ≈ 0,71, Texturen bilinear ohne Mipmaps wie die GPU), `@1x-mip` (sauber heruntergerechnet) und `@2x` (Detailansicht).
- Szenarien: HUD Kompakt a–d (bereit, laufend, Instanz, rahmenlos), Micro a–c, Toast, Fenster-Tabs; deDE plus enUS für HUD Kompakt (c) und Session-Tab.

Grenzen: Item-Icons sind neutrale Platzhalter, Kerning/Hinting weicht leicht vom Client ab, Farbcodes `|c…|r` werden entfernt statt eingefärbt, Hover-/Animationszustände werden nicht gezeigt. PNGs und JSON landen immer außerhalb des Repos.
