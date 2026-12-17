# HIVE Farm 1.0 auf CurseForge

**Lokaler Entwurf vom 17.12.2026.** Christian entscheidet nach dem Spieltest über die Veröffentlichung. Im Testclient läuft `1.0.0-rc.1`. Das Ziel für CurseForge ist `1.0.0`. Bei der öffentlichen Abfrage war [0.9.7](https://www.curseforge.com/wow/addons/hive-farm/files/10357462) die aktuelle Datei.

[Projektseite, Galerie, Suchtreffer, WoWUp und Ankündigung ansehen](vorschau.html) · [Spieltest und Marktvergleich](../FARM-1.0.md)

## Die Projektseite

Den Titel vom 16.12., den Slug, den Avatar und die Kategorien beibehalten. Der Name enthält schon die zentralen Suchbegriffe. Die 1.0 steht im ersten Absatz, im Titelbild, bei der Datei und in der Ankündigung. Damit kann der Projektname beim nächsten Update gleich bleiben.

| Feld | Vorbereiteter Inhalt |
| --- | --- |
| [Projekt](https://www.curseforge.com/wow/addons/hive-farm) | `1863739` · `hive-farm` · `flyleaf_` |
| Titel | HIVE Farm – Gold per Hour, Loot & Instance Lockout Tracker |
| Kurztext · 112 von 256 Zeichen | Track gold per hour (GPH) in WoW Forever. Compare dungeon runs, beat your best time and see which drops to keep. |
| Hauptkategorie | Auction & Economy |
| Weitere Kategorien | Bags & Inventory, Boss Encounters, Enchanting, Miscellaneous |
| Client | World of Warcraft: Forever 1.60.1 · Interface `16001` · EN und deDE |
| Datei nach Freigabe | HIVE Farm 1.0.0 · Release · `HIVEFarm-1.0.0.zip` |
| Quellcode | [GitHub](https://github.com/hive-guild/hive-farm) · MIT für den Code. Die Ausnahmen für Marke, Bilder und Inter stehen in der [Lizenz](../../LICENSE). |
| Grafik | [Bisheriger Avatar](art/avatar.png) · [Neues Titelbild](art/farm-1-0-en.png) |
| Inhalte | [Felder und bisheriger Kurztext](project.json) · [Beschreibung in HTML](description-draft.md) · [Galerie und Bildtexte](gallery.json) · [Versionshinweise](../../CHANGELOG.md) |

Der bisherige Kurztext hat 236 Zeichen. Im neuen Text kommen Gold pro Stunde, Run-Vergleich und Beuteentscheidung vor den Namen der Preis-Addons. Die Beschreibung nennt alle sechs Quellen und den Einstieg ohne Zusatz-Addon. Der [offizielle Suchfilter](https://docs.curseforge.com/rest-api/) nennt Projektname und Autor. Welche Felder die Website und die App wie gewichten, ist öffentlich nicht belegt.

## Galerie in dieser Reihenfolge

1. [Worth another run?](art/farm-1-0-en.png) ist das Titelbild. Eine Rechtschaffene Kugel macht den Run mit 30g 53s* wertvoller als den typischen Durchgang mit 23g 41s*. Der Stern markiert geschätzte Preise.
2. [Beat your best time](art/gallery-timer-en.png) zeigt das HUD direkt in Zul’Farrak.
3. [Compare your farming spots](art/showcase-overview-en.png) vergleicht Dungeons und offene Welt mit dem sicheren Anteil und den Schätzungen.
4. [Keep the orb. Sell the junk.](art/gallery-session-en.png) zeigt das Angebot für 14 Stapel in zwei Klicks. Die Kugel bleibt in der Tasche.
5. [What you keep after fees](art/gallery-prices-hud-en.png) zeigt die 5 % Gebühr am Beispiel der Kugel. Aus 22g werden 20g 90s.
6. [Switch layouts in one click](art/gallery-hud-en.png) zeigt den Einstieg mit den Pfeilen und die HUD-Einstellungen.

Die Bilder nutzen Original-Texturen, echte Addon-Ansichten aus dem Offline-Renderer und nachgestellte Zahlen. Das Zul’Farrak-Motiv ist eine Montage auf einem anonymisierten Spielausschnitt. Die zwei Ansichten im Händlerbild zeigen die Session und ein eigenes Verkaufsbeispiel. Die Erträge sind Beispiele. Für die Ankündigung gibt es auch ein [deutsches Motiv](art/farm-1-0-de.png).

## Aufmerksamkeit für 1.0

Die [deutsche und englische Nachricht](launch.json) steht in der Vorschau unter **Ankündigung**. Die vorbereiteten Texte erst nach einer sichtbaren, installierbaren Veröffentlichung und mit Freigabe für den jeweiligen Kanal verwenden. Ein konkretes Run-Beispiel genügt für den ersten Post. Für ein kurzes Update passt auch Folgendes.

**Deutsch**

> HIVE Farm 1.0 zeigt dir nach jedem Dungeon Zeit und Beutewert. Ab drei vollständigen Runs siehst du, was du dort meistens verdienst. Neu sind außerdem die gemeinsame Marge für AH und Entzaubern und die Vorschau beim Händler.
>
> https://www.curseforge.com/wow/addons/hive-farm

**English**

> HIVE Farm 1.0 shows your time and loot value as you leave a dungeon. After three full runs, see what you usually earn there. Set one profit margin for auctions and disenchanting, then check the next batch before selling at the vendor.
>
> https://www.curseforge.com/wow/addons/hive-farm

**[Einreichung für das Forever-Verzeichnis](https://wowforeveraddons.com/forum/new?b=compatibility)**

> **Please add HIVE Farm to Auction & Economy**
>
> Hi, could you add HIVE Farm to the WoW Forever catalog? Version 1.0.0 supports WoW Forever 1.60.1 (Interface 16001).
>
> HIVE Farm tracks gold per hour and loot, compares dungeon runs and shows the hourly instance count. It works with vendor prices alone and supports optional auction addons. The UI is available in English and German.
>
> https://www.curseforge.com/wow/addons/hive-farm
>
> Thanks!
>
> flyleaf_ / HIVE

**GitHub und weitere Fundstellen**

- Für das [Repository](https://github.com/hive-guild/hive-farm) die Projektseite als Homepage vorschlagen. Als Kurzbeschreibung passt „Gold per hour, dungeon runs, loot and instance lockouts for WoW Forever 1.60.1.“ Als Themen passen `wow-addon`, `wow-forever`, `gold-farming`, `loot-tracker`, `instance-tracker` und `lua`.
- Die bestehende Verknüpfung zu [HIVE Combat](https://www.curseforge.com/wow/addons/hive-combat) am Ende der Beschreibung lassen. Bei einer passenden nächsten Aktualisierung dort einen kurzen Rückverweis erwägen.
- Für eine spätere Rückmeldung eignet sich ein echter Run-Vergleich mit Spielernamen und Chat außerhalb des Bildes. Keine erfundenen Ertragsversprechen.

## Sichtbarkeit messen

Am 17.12.2026 um 16:52 MEZ meldete der [öffentliche Projektspiegel](https://api.cfwidget.com/1863739) 515 Downloads insgesamt und 187 für 0.9.7. Die Zähler überschneiden sich. Die ältere Momentaufnahme im Produktcheck stammt vom selben Tag. Die öffentliche CurseForge-Suche antwortete beim Abruf mit HTTP 403. Es liegen keine verlässlichen Suchpositionen vor. Im [Forever-Verzeichnis](https://wowforeveraddons.com/category/auction) und dessen [Seitenliste](https://wowforeveraddons.com/sitemap.xml) fehlte HIVE Farm, während HIVE Combat dort auffindbar war.

| Zeitpunkt | Kontrolle |
| --- | --- |
| Vor Freigabe | Dieselben [Suchbegriffe und Filter](../FARM-1.0.md#suchvergleich-nach-freigabe) für App und Web festhalten. Jeweils die ersten 20 Treffer, Titel, Spielversion, eindeutige und gesamte Downloads dokumentieren, soweit verfügbar. |
| Tag 1 | Datei, Installation, Bild, Kurztext sowie Suchtreffer für `HIVE Farm` und `hivefarm` prüfen. Bei fehlendem Treffer zuerst Spielversion und Filter kontrollieren. |
| Tag 7 | Die Suche nach `gold per hour`, `GPH`, `gold farming`, `loot tracker` und `instance lockout` wiederholen. Prüfen, ob ein freigegebener Verzeichniseintrag erschienen ist. |
| Tag 14 | Eindeutige Downloads pro Tag und Zahl der Suchbegriffe mit einem Treffer unter den ersten 20 mit den 14 Tagen davor vergleichen. Update-Tag getrennt ausweisen. |
| Tag 30 | Bei ausbleibender Verbesserung je nach Befund einen einzelnen Hebel testen. Bei guten Treffern und wenigen Downloads zuerst den Einstieg, bei fehlenden Treffern nach dem Filtercheck den Titel. Die nächsten 14 Tage die übrigen Felder stabil lassen. |

Der Versionssprung, die neue Seite und ein Community-Post können gleichzeitig wirken. Der erste Vergleich zeigt die gemeinsame Entwicklung. Ein Effekt einzelner Änderungen lässt sich daraus nicht ableiten. Hinweise geben das [Autoren-Dashboard](https://blog.curseforge.com/new-author-dashboard/), der [Leitfaden für die Projektseite](https://blog.curseforge.com/how-to-create-the-best-project-page/) und die [offiziellen Projektfelder](https://support.curseforge.com/en/support/solutions/articles/9000197241-creating-and-submitting-a-project).

## Lokal bauen und prüfen

Die [Offline-Vorschau](../../tools/preview/README.md) mit einem passenden lokalen Icon-Cache erstellen. Für die Galerie werden beide Sprachen, die Originaltexturen und das Stratholme-Bild `zone-608177.png` benötigt. Die Vorschau simuliert die bekannten HTML-Filter von CurseForge und die Entfernung der Inline-Stile in WoWUp. Die Live-Seiten können abweichen.

```sh
export HIVEFARM_ICON_CACHE=/pfad/zum/lokalen/icon-cache
HIVEFARM_STRICT_ICONS=1 ./tools/preview/run.sh /tmp/hivefarm-preview
python3 -I tools/curseforge/build_showcase.py /tmp/hivefarm-preview
python3 -I tools/curseforge/sync_vorschau.py
python3 -I tools/curseforge/sync_vorschau.py --check
python3 -I tools/curseforge/pack_draft.py
```

## Erst nach Christians Freigabe

1. Die Spieltests abschließen. Für die endgültige Fassung Version in TOC und Core auf `1.0.0` setzen, Entwurfshinweise in README und Changelog anpassen. Aus dem geprüften Stand auf sauberem main erst `python3 -I tools/release.py 1.0.0 --dry-run` verwenden. Das reguläre Release-Skript lädt die Datei hoch und erstellt und pusht den Tag.
2. Bei Freigabe für die Projektseite die sechs Bilder im Autorenportal ergänzen. Alte Anhänge bleiben zunächst bestehen. Die Standardfunktion von `gallery.mjs` entfernt die bisherigen Bilder nach dem Upload, `--only` löscht ein Bild vorab. Beides eignet sich nicht für diesen gestaffelten Wechsel.
3. Neue öffentliche Bildadresse für das Titelbild prüfen und `art/farm-1-0-en.png` in der Beschreibung durch diese URL ersetzen. Das lokale Bild blockiert den Upload über `description.mjs`. Den alten [Anhang 2417/944](https://media.forgecdn.net/attachments/2417/944/showcase-overview-en-png.png) bis zur Umstellung erhalten. Vorschau erneut abgleichen.
4. Die genehmigte Datei für **Forever 1.60.1** und die vereinbarten Projektfelder veröffentlichen. Die aktuelle öffentliche Datei, WoWUp-Freigabe, Quellcode-Link ohne zweite automatische Paketierung, Hauptkategorie, Bildreihenfolge und Darstellung im hellen und dunklen Modus prüfen. Erst nach erfolgreichem Wechsel und entsprechender Freigabe die alten Bilder entfernen.
5. Community-Beiträge und Verzeichniseinreichung sind eigene externe Aktionen. Version und Link direkt vor dem freigegebenen Versand prüfen.
