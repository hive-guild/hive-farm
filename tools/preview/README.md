# HIVE Farm offline ansehen

```sh
./tools/preview/run.sh /tmp/hivefarm-preview
./tools/preview/run.sh /tmp/hivefarm-merchant merchant-
./tools/preview/run.sh /tmp/hivefarm-english enUS
```

Der zweite Parameter filtert nach einem Teil des Szenennamens. Ein eigener Ausgabeordner außerhalb des Projekts verhindert, dass ein kurzer Durchgang die übrigen Bilder des vorigen Laufs ersetzt. Die Unterordner für Zwischendaten und die Vorschau-PNGs im gewählten Ziel werden vor jedem Durchgang neu angelegt.

`capture.lua` lädt die Dateien in TOC-Reihenfolge mit dem Testclient aus `tests/wowstub.lua`. Nach simulierten Ereignissen speichert es den sichtbaren Frame-Baum in `.work/json/`. `render.py` zeichnet auf Basis der echten Anker, Schriftdateien, Ebenen und Texturen. Für Original-Icons aus dem installierten Client kann `HIVEFARM_ICON_CACHE` auf ein lokales Verzeichnis mit den kleingeschriebenen Icon-Namen aus `FILE_ID_TO_ICON` und der Endung `.png`, `.jpg`, `.jpeg` oder `.tga` zeigen. Ohne passendes Bild zeichnet die Vorschau einen Platzhalter. Für die Abnahme und die Galerie mit `HIVEFARM_STRICT_ICONS=1` starten. Ein fehlendes Original beendet den Lauf dann mit einer Fehlermeldung.

Die Vorschau nutzt lokal aus dem installierten Forever-Client gelesene Blizzardsymbole. Für einen eigenen Cache die in `FILE_ID_TO_ICON` angegebenen FileDataIDs aus den CASC-Dateien mit dem jeweiligen Namen als PNG exportieren. Dazu kommen `inv_enchant_disenchant.png` (132853), `inv_misc_coin_01.png` (133784), `spell_frost_frostnova.png` (135848) und `spell_shadow_plaguecloud.png` (136182). Der Galerieaufmacher braucht außerdem die unveränderte Journaltextur von Stratholme als `zone-608177.png`. Der Cache bleibt außerhalb des Projekts. Das Zul’Farrak-Motiv verwendet den anonymisierten Ausschnitt in `docs/curseforge/sources/`. Das HUD verdeckt die entfernte Namenszeile.

Der Komplettlauf umfasst 126 Szenen und 378 Bilder. Jede Szene hat drei Auflösungen oder Filtervarianten.

- `@1x` zeigt eine UI-Einheit pro Pixel mit bilinear gefilterten Texturen.
- `@1x-mip` simuliert die trilineare Filterung bei entsprechend markierten Texturen aus zwei benachbarten Mip-Stufen. Schrift bleibt auf dem Pixelraster. Die Zahlen sind ein Layoutvergleich, keine Messung der WoW-Grafikausgabe.
- `@2x` dient zur Detailansicht und für die [Galerie](../../docs/curseforge/LISTING.md).

## Szenen für die Abnahme

| Filter | Inhalt |
| --- | --- |
| `hud-compact-` · `hud-micro-` | Bereit, aktiver Run, rahmenlos, Goldziel, Platzmangel und Müllbestätigung, Beutel, große Werte |
| `large-scale` · `pending` · `loss` | Größeres HUD, offene Preise und Verluste |
| `last-start` · `capped` · `denied` · `toast-instance-estimate` | Warnung bei 4/5, lokaler Ablauf, Serverablehnung und gelber Schätzhinweis |
| `barrow` · `hyjal` · `raids` | Raid-Icons im HUD und Fenster, beide Ahn’Qiraj-Instanzen |
| `recap` | Vollständiger Stratholme-Run mit einer Rechtschaffenen Kugel und Vergleichswert |
| `window-session` · `window-stats` | Session, Bestzeit, letzte Runs, Statistik und Sonderfälle |
| `window-prices` · `window-hud` | Alle sieben Preisquellen, gemeinsame Marge, AH-Gebühr und HUD-Einstellungen |
| `tour` · `toast-bigdrop` | Beide HUD-Stile mit Stratholme, Pfeilen zum Wechseln und Zahnrad fürs Menü sowie Fundmeldung |
| `merchant-` | Erstes Angebot, Folgeklick, bestätigte Verkäufe, alte Sessions mit möglicher gebundener Beute, Auswahl, Seitenwechsel und Folgeklick |
| `minimap-` | Freier und angedockter Knopf mit und ohne Mauszeiger, nur deDE |

Die Hauptansichten werden auf Deutsch und Englisch abgebildet. Der Testclient erzeugt kein lebendes Bossmodell. Er nutzt dessen statisches Ersatzbild. Abstände und Schriftrasterung können im Spiel leicht abweichen. Tooltip-Umbrüche, Animationen, Cursorverhalten sowie Klicks im Kampf und beim echten Händler im Spiel kontrollieren.
