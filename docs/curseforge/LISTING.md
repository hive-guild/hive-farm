# HIVE Farm 1.0 auf CurseForge

**Lokaler Entwurf vom 17.12.2026.** Vor der Veröffentlichung steht der Spieltest mit `1.0.0-rc.12` an. Auf CurseForge ist [0.9.7](https://www.curseforge.com/wow/addons/hive-farm/files/10357462) die aktuelle Datei. Die Seite, das Paket für 1.0 und alle Beiträge warten auf Freigabe.

[Seite, Galerie, Suchtreffer, WowUp und Ankündigung ansehen](vorschau.html) · [Spieltest und Marktvergleich](../FARM-1.0.md)

## Die Projektseite

Titel, Slug und Avatar bleiben. Der Titel deckt die Suche nach Gold pro Stunde, Beute und Instanzlimit bereits ab. Der Kurztext nennt die Solo-Farmen und zeigt, dass man mit den Händlerpreisen loslegen kann. Direkt unter dem Titelbild folgt ein kurzer Einstieg mit **New in 1.0**. Der Hinweis verbindet den sichtbaren Rückblick auf den letzten Run und die Vorschau beim Händler mit einem [gemessenen Unterschied beim Plündern](../FARM-1.0.md#aufwand-und-laufzeit). Die Versionsnummer bleibt aus dem Bild, damit es beim nächsten Patch stehen bleiben kann.

| Feld | Vorbereiteter Inhalt |
| --- | --- |
| [Projekt](https://www.curseforge.com/wow/addons/hive-farm) | `1863739` · `hive-farm` · `flyleaf_` |
| Titel | HIVE Farm – Gold per Hour, Loot & Instance Lockout Tracker |
| Kurztext · 136 von 256 Zeichen | Compare solo farms in WoW Forever with live gold per hour (GPH), a loot tracker and a dungeon run timer. Works with vendor prices alone. |
| Hauptkategorie | Auction & Economy |
| Weitere Kategorien | Bags & Inventory, Enchanting |
| Client | World of Warcraft Forever 1.60.1 · Interface `16001` · EN und deDE |
| Datei nach Freigabe | HIVE Farm 1.0.0 · Release · `HIVEFarm-1.0.0.zip` |
| Quellcode | [GitHub](https://github.com/hive-guild/hive-farm) · MIT für den Code. Die Ausnahmen für Marke, Bilder und Inter stehen in der [Lizenz](../../LICENSE). |
| Grafik | [Bisheriger Avatar](art/avatar.png) · [Titelbild](art/gallery-farms-en.png) |
| Inhalte | [Felder und bisheriger Kurztext](project.json) · [Beschreibung in HTML](description-draft.md) · [Galerie und Bildtexte](gallery.json) · [Versionshinweise](../../CHANGELOG.md) |

Der bisherige Kurztext umfasst 236 Zeichen. Die sechs optionalen Preisquellen stehen in der Beschreibung. Im Entwurf entfallen die Kategorien *Boss Encounters* und *Miscellaneous*. Wer Bosswarnungen sucht, würde hier etwas anderes erwarten. Wie Website und App die einzelnen Felder gewichten, ist öffentlich nicht belegt.

## Galerie in dieser Reihenfolge

CurseForge zeigt das erste Bild bereits über der Beschreibung. Der Einstieg trennt dieses Bild vom nächsten Motiv. Erst nach den Neuigkeiten zu 1.0 folgt die Micro-Leiste als einziges Bild im Text. Alle Details sind auch im [Galerieentwurf](gallery.json) hinterlegt.

1. [Gold per hour](art/gallery-farms-en.png) zeigt Gold pro Stunde, Wert und Dauer derselben laufenden Session im Kompakt-HUD.
2. [Compare your solo farms](art/showcase-overview-en.png) zeigt in der Statistik vier Solo-Farmen nach Gold pro Stunde sortiert. Links stehen die Dungeonzeilen vergrößert.
3. [Keep the cloth. Sell the rest.](art/gallery-session-en.png) zeigt die Beuteliste und drei Zustände am Händler für denselben Tascheninhalt. Zwei Klicks verkaufen 14 Stücke, die 20 Magiestoff bleiben.
4. [Run time](art/gallery-timer-en.png) zeigt die Micro-Leiste bei 10:15 und vier gezählten Besuchen.
5. [Set your minimum profit](art/gallery-prices-hud-en.png) zeigt die aktive Auktionsgebühr und die gewählte Mindestmarge. Beide stehen im Beispiel auf 5 %.
6. [Switch layouts in one click](art/gallery-hud-en.png) zeigt Kachel und Micro-Leiste mit derselben Beute im gleichen Maßstab. Die Kreise markieren die Schaltflächen neben dem Zahnrad.

Die Ansichten stammen aus dem Addon mit simulierten Beutedaten. Das Timerbild nutzt einen anonymisierten Spielausschnitt. Die übrigen Hintergründe kommen aus dem Instanzjournal. Die großen Zahlen müssen jeweils auch in der gezeigten Ansicht stehen. Das prüft der Bildbau anhand der eingeblendeten Beschriftungen. Alle Erträge sind Beispiele. Für die Auswahl der Routen siehe [Solo-Farmen](../FARM-1.0.md#solo-farmen-im-vergleich).

## Aufmerksamkeit für 1.0

Für die [Ankündigungen](launch.json) gibt es je ein [deutsches](art/farm-1-0-de.png) und [englisches](art/farm-1-0-en.png) Motiv. Je nach Kanal eine Sprache und ein Bild wählen. Die fertigen Beiträge sind im Entwurfspaket. Vor einem freigegebenen Versand prüfen, ob 1.0 sichtbar und für Forever installierbar ist.

### Das Forever-Verzeichnis

[Einreichung zur Kompatibilität](https://wowforeveraddons.com/forum/new?b=compatibility) · Davor im [Verzeichnis](https://wowforeveraddons.com/category/auction) noch einmal nach HIVE Farm suchen.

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

### GitHub und WowUp

Der [WowUp Hub](https://wowup.io/guide/wowup/hub) kann öffentliche GitHub-Releases einlesen. Vorbereitet sind die ersten vier Bilder in `.previews/` am Tag, ein ZIP mit `HIVEFarm/` auf der ersten Ebene und eine separate `release.json` mit `forever` und `16001`. Für die [Installation per GitHub-Link](https://wowup.io/guide/get-addons/overview) heißt das dortige Paket `HIVEFarm-1.0.0-forever.zip`. Auch ohne lesbare Metadaten kann WowUp so den Client erkennen. Der Inhalt ist bytegleich mit dem CurseForge-Paket. Die [GitHub-Themen](project.json) enthalten die Kategoriebegriffe `wow-auction-economy`, `wow-bags-inventory` und `wow-enchanting`. Die CurseForge-Seite wird nur bei bisher leerer Homepage ergänzt. Ein GitHub-Release allein garantiert keine Aufnahme oder Platzierung.

Der Link zu [HIVE Combat](https://www.curseforge.com/wow/addons/hive-combat) bleibt am Ende der Beschreibung. Ein Rückverweis passt bei einer späteren Aktualisierung von Combat. Für [Wago](https://docs.wago.io/api/releases) fehlt ein eigenes Projekt mit ID. Dieser Kanal ist nicht eingerichtet.

## Sichtbarkeit messen

Am 17.12.2026 um 19:30 MEZ meldete der [öffentliche Projektspiegel](https://api.cfwidget.com/1863739) 532 Downloads insgesamt und 200 für 0.9.7. Die Zähler überschneiden sich. Der Titel und der Filter für 1.60.1 stimmten. Im [Seitenverzeichnis](https://wowforeveraddons.com/sitemap.xml) fehlte `/addons/hive-farm`. [GitHub](https://github.com/hive-guild/hive-farm) hatte keine Themen, Homepage oder öffentliche Release-Datei. Die öffentliche CurseForge-Suche antwortete beim Abruf mit HTTP 403. Es liegen keine verlässlichen Suchpositionen vor.

`python3 -I tools/curseforge/visibility.py --live` liest diese öffentlichen Daten auf Abruf ohne Anmeldung. Ein Bericht je Abruf liegt danach unter `dist/curseforge/1863739/visibility-*.json`. Bei einem Ausfall steht die Quelle auf `unknown`. Der Projektspiegel kann verzögert sein. Die Suche in der App und die eindeutigen Downloads sind nur separat zu beurteilen.

| Zeitpunkt | Kontrolle |
| --- | --- |
| Vor Freigabe | Ausgangswerte für [Suchbegriffe und Filter](../FARM-1.0.md#suchvergleich-nach-freigabe) sowie die eindeutigen Downloads sichern, soweit verfügbar. |
| Tag 1 | Datei, Installation, Titelbild, Kurztext sowie Treffer für `HIVE Farm` und `hivefarm` prüfen. Bei fehlendem Treffer zuerst Spielversion und Filter kontrollieren. |
| Tag 7 | Die Suche nach `gold per hour`, `GPH`, `gold farming`, `loot tracker` und `instance lockout` wiederholen. Auf den Verzeichniseintrag achten. |
| Tag 14 | Eindeutige Downloads pro Tag und Zahl der Suchbegriffe mit einem Treffer unter den ersten 20 mit den 14 Tagen davor vergleichen. Update-Tag getrennt ausweisen. |
| Tag 30 | Bei guten Treffern und wenigen Downloads den Einstieg prüfen, bei fehlenden Treffern nach dem Filtercheck den Titel. Jeweils nur ein Feld ändern und die anderen 14 Tage stabil halten. |

Der Versionssprung, die neue Seite und ein Community-Post können gleichzeitig wirken. Ein Effekt einzelner Änderungen lässt sich aus dem ersten Vergleich nicht ableiten. Hinweise geben das [Autoren-Dashboard](https://blog.curseforge.com/new-author-dashboard/), der [Leitfaden für die Projektseite](https://blog.curseforge.com/how-to-create-the-best-project-page/) und die [offiziellen Projektfelder](https://support.curseforge.com/en/support/solutions/articles/9000197241-creating-and-submitting-a-project).

## Lokal bauen und prüfen

`python3 -I tools/release.py 1.0.0 --dry-run` prüft Addon und Vorschau und baut das lokale Testpaket, das Seitenarchiv und eine separate Probe der Zielversion unter `dist/curseforge-1.0/Probelauf/`. Es gibt keinen Netzwerkzugriff, Upload, Tag oder Push. Der Testclient bleibt auf dem RC. Die Vorschau simuliert die bekannten HTML-Filter von CurseForge und die Entfernung der Inline-Stile in WowUp. Die Live-Seiten können abweichen.

Für neue Bilder die [Offline-Vorschau](../../tools/preview/README.md) mit einem passenden lokalen Icon-Cache erstellen. Nach Änderungen nur am Text genügen die letzten beiden Befehle.

```sh
export HIVEFARM_ICON_CACHE=/pfad/zum/lokalen/icon-cache
HIVEFARM_STRICT_ICONS=1 ./tools/preview/run.sh /tmp/hivefarm-preview
python3 -I tools/curseforge/build_showcase.py /tmp/hivefarm-preview
python3 -I tools/curseforge/sync_vorschau.py
python3 -I tools/release.py 1.0.0 --dry-run
```

## Erst nach Freigabe

1. Spieltests abschließen. Für die endgültige Fassung Version in TOC und Core auf `1.0.0` setzen und die Entwurfshinweise in README und Changelog anpassen. Auf sauberem main den Probelauf für den endgültigen Stand wiederholen.
2. **Datei und Tag.** Das Release-Werkzeug ohne `--dry-run` überträgt die Datei und ihren Changelog über die [offizielle Upload-API](https://support.curseforge.com/en/support/solutions/articles/9000197321-curseforge-upload-api) für Forever 1.60.1. Es erstellt und pusht den Tag mit main. Vor dem Upload setzt es einen Beleg im gemeinsamen Git-Verzeichnis unter `hivefarm-uploads/`. Bei fehlender Bestätigung zuerst den Beleg mit der Datei im Autorenportal vergleichen. Ein bestätigter Upload desselben Stands wird wiederverwendet.
3. **Optionales GitHub-Release.** Mit Freigabe dafür bündelt `--wowup` auch GitHub-Release, Themen und Homepage. Nach einem Abbruch nach dem Tag-Push kann `--github-only` genau bei diesem Tag fortsetzen. Bestehende GitHub-Releases zuerst abgleichen.
4. **Projektseite.** Die Datei-API pflegt weder die Projektfelder noch die Galerie. `node tools/curseforge/gallery.mjs --plan` ist offline. `--check` liest die Redaktionsansicht. Mit separater Freigabe kann `--apply --with-description` in einer angemeldeten Redaktionssitzung die Bilder ergänzen, sortieren und die Beschriftung prüfen. Erst nach Abgleich der Dateien mit ForgeCDN und erneuter Prüfung der Reihenfolge setzt es die Bildadresse in der ausgehenden Beschreibung ein. Die anschließende Prüfung vergleicht den sichtbaren Text, die vollständigen Bildadressen und die Ziele der Links zur Galerie und zu HIVE Combat. Ältere Bilder bleiben erhalten. Bei voller Galerie, fehlender Bestätigung, veränderter Oberfläche oder unklarer Zuordnung anhalten. Nach einem unterbrochenen Upload zuerst `dist/curseforge/1863739/upload-pending.json` mit der Galerie abgleichen. Diese Portalbedienung kann sich ändern und ist nicht Teil des Release-Skripts.
5. **Sichtkontrolle.** Kurztext, Kategorien und aktiviertes Karussell im Autorenportal abgleichen. Den Projektlink, die installierbare Datei, das erste Bild und die Darstellung im hellen und dunklen Modus sowie mobil prüfen. Ältere Anhänge nur mit eigener Freigabe entfernen. Dasselbe gilt für externe Beiträge und Verzeichniseinreichungen.
