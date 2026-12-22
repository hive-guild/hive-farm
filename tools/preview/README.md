# HIVE Farm offline ansehen

```sh
./tools/preview/run.sh /tmp/hivefarm-preview
./tools/preview/run.sh /tmp/hivefarm-merchant merchant-
./tools/preview/run.sh /tmp/hivefarm-english enUS
```

Der zweite Parameter filtert nach einem Teil des Szenennamens. Ein eigener Ausgabeordner außerhalb des Projekts verhindert, dass ein kurzer Durchgang die übrigen Bilder des vorigen Laufs ersetzt. Die Unterordner für Zwischendaten und die Vorschau-PNGs im gewählten Ziel werden vor jedem Durchgang neu angelegt.

`capture.lua` lädt die Dateien in TOC-Reihenfolge mit dem Testclient aus `tests/wowstub.lua`. Nach simulierten Ereignissen speichert es den sichtbaren Frame-Baum in `.work/json/`. `render.py` zeichnet auf Basis der echten Anker, Schriftdateien, Ebenen und Texturen. Für Original-Icons aus dem installierten Client kann `HIVEFARM_ICON_CACHE` auf ein lokales Verzeichnis mit den kleingeschriebenen Icon-Namen aus `FILE_ID_TO_ICON` und der Endung `.png`, `.jpg`, `.jpeg` oder `.tga` zeigen. Ohne passendes Bild zeichnet die Vorschau einen Platzhalter. Für die Abnahme und die Galerie mit `HIVEFARM_STRICT_ICONS=1` starten. Ein fehlendes Original beendet den Lauf dann mit einer Fehlermeldung.

Die Vorschau nutzt lokal aus dem installierten Forever-Client gelesene Blizzardsymbole. Für einen eigenen Cache die in `FILE_ID_TO_ICON` angegebenen FileDataIDs aus den CASC-Dateien mit dem jeweiligen Namen als PNG exportieren. Dazu kommen `inv_enchant_disenchant.png` (132853), `inv_misc_coin_01.png` (133784), `spell_frost_frostnova.png` (135848) und `spell_shadow_plaguecloud.png` (136182). Für die Galerie kommen die unveränderten Journaltexturen `zone-608191.png` (Zul’Farrak), `zone-608170.png` (Maraudon) und `zone-608161.png` (Düsterbruch) hinzu. Am schnellsten geht das mit `../Addon/tools/api/casc.py <WoW-Ordner> _forever_ fdid <IDs> -o <Ziel>`, die BLP-Dateien danach mit Pillow als PNG speichern. Der Cache bleibt außerhalb des Projekts. Das Zul’Farrak-Motiv verwendet den anonymisierten Ausschnitt in `docs/curseforge/sources/`. Das HUD verdeckt die entfernte Namenszeile.

Der Komplettlauf umfasst 188 Szenen und 564 Bilder. Jede Szene hat drei Auflösungen oder Filtervarianten.

- `@1x` zeigt eine UI-Einheit pro Pixel mit bilinear gefilterten Texturen.
- `@1x-mip` simuliert die trilineare Filterung bei entsprechend markierten Texturen aus zwei benachbarten Mip-Stufen. Schrift bleibt auf dem Pixelraster. Die Zahlen sind ein Layoutvergleich, keine Messung der WoW-Grafikausgabe.
- `@2x` dient zur Detailansicht und für die [Galerie](../../docs/curseforge/LISTING.md).

## Szenen für die Abnahme

| Filter | Inhalt |
| --- | --- |
| `hud-compact-` · `hud-micro-` | Bereit, laufender Timer vor dem Start, aktiver Run, rahmenlos, Goldziel, Platzmangel und Bestätigung, Beutel, große Werte |
| `hud-micro-combine` | Sul’thraze beim Anlegen von Jang’thraze, während der Abklingzeit und beim Kombinieren |
| `ready-` · `timer-small-` · `h-loot-empty-` | Starthilfe bei 70 und 100 % HUD-Größe, mit und ohne Rahmen, laufender Timer bei 85 %, leere Beuteliste und Statistik. Für die Startzeile prüft die Vorschau zusätzlich 10 % Platzreserve für abweichende Buchstabenabstände. |
| `receipts-` · `window-merchant-` | Dieselben vier Runs vor und nach dem Verkauf von 14 Stapeln. Der Stoff bleibt in der Tasche. |
| `large-scale` · `pending` · `loss` | Größeres HUD, offene Preise und Verluste |
| `last-start` · `capped` · `denied` · `toast-instance-estimate` | Warnung bei 4/5, fünf gezählte Besuche, Serverablehnung und Hinweis auf die Schätzung |
| `barrow` · `hyjal` · `raids` | Raid-Icons im HUD und Fenster, beide Ahn’Qiraj-Instanzen |
| `recap` | Vierter Run in Zul’Farrak mit Ertrag, Vergleichswert und vier Solo-Instanzen in der Statistik |
| `window-session` · `window-stats` | Session vor und nach Verkäufen, manuell gesetzter Händlerpreis, Verkaufsregel, Bestzeit, letzte Runs, Statistik und lange Namen |
| `window-prices` · `window-hud` | Alle sieben Preisquellen, gemeinsame Marge, AH-Gebühr und HUD-Einstellungen |
| `tour` · `toast-bigdrop` | Beide HUD-Stile mit Stratholme, Pfeilen zum Wechseln und Zahnrad fürs Menü sowie Fundmeldung |
| `window-merchant` · `merchant-` | Erstes Angebot, Folgeklick, bestätigte Verkäufe, ältere Sessions, fehlende AH-Preise, gemischte Prüfliste, Auswahl und Seitenwechsel |
| `minimap-` | Freier und angedockter Knopf mit und ohne Mauszeiger, nur deDE |

Die Hauptansichten werden auf Deutsch und Englisch abgebildet. Der Testclient erzeugt kein lebendes Bossmodell. Er nutzt dessen statisches Ersatzbild. Abstände und Schriftrasterung können im Spiel leicht abweichen. Tooltip-Umbrüche, Animationen, Cursorverhalten sowie Klicks im Kampf und beim echten Händler im Spiel kontrollieren.

### Die beiden Seiten der Händlerprüfung

Für den lokalen Test enthält die erste Seite acht unterschiedliche Bossdrops aus [Zul’Farrak](https://wowtbc.gg/warcraftforever/loot-tables/dungeons/zul-farrak/), die zweite acht aus [Maraudon](https://wowtbc.gg/warcraftforever/loot-tables/dungeons/maraudon/). Die Beute verteilt sich auf mehrere Runs. Beim Test ohne AH-Preis dienen die klassischen Beutelisten des [Sandfury Shadowcaster](https://classicdb.ch/?npc=5648) und der [Celebrian Dryad](https://classicdb.ch/?npc=11793) als Anhaltspunkt für Tränke und Schriftrollen. Bei der Preisprüfung ist auch ein handelbares grünes Schwert ohne aktuellen Kurs dabei. Die Mengen sind Beispiele. Für die öffentliche Galerie wird separat eine zusammenhängende Zul’Farrak-Session mit ihren tatsächlichen Verkaufsangeboten im Testclient erfasst.
