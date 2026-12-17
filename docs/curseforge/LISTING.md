# HIVE Farm auf CurseForge und WoWUp

**Lokaler Entwurf vom 17.12.2026 für 1.0.** Öffentlich war beim Abgleich [0.9.7](https://www.curseforge.com/wow/addons/hive-farm/files/10357462) für WoW Forever 1.60.1 verfügbar. Christian entscheidet nach dem Spieltest, ob 1.0 erscheint. Die lokale Vorschau enthält Testdaten und die Versionsnummer des Kandidaten.

## Was bereits sichtbar ist

Die [öffentlichen Projektdaten](https://api.cfwidget.com/1863739) spiegeln den am 16.12. aktualisierten Eintrag wider. Die Reihenfolge der Suchergebnisse und das genaue Gewicht einzelner Felder sind unbekannt. Die [Auswertung](../FARM-1.0.md) enthält den Suchvergleich und einen Messplan.

| Feld | Stand 0.9.7 |
| --- | --- |
| [Projekt](https://www.curseforge.com/wow/addons/hive-farm) | `1863739` · `hive-farm` |
| Titel | HIVE Farm – Gold per Hour, Loot & Instance Lockout Tracker |
| Kurztext | The dungeon farming HUD for WoW Forever: honest gold per hour (GPH), loot tracker, 5/h instance lockouts, run timer, 1-click reset and disenchant. Works with TSM, Auctionator, NaowhForever, Goldwright, auxForever or vendor prices alone. |
| Kategorien | Auction & Economy, Bags & Inventory, Boss Encounters, Enchanting, Miscellaneous |
| Client | World of Warcraft: Forever 1.60.1 · Interface `16001` |
| [Titelbild](https://media.forgecdn.net/attachments/2417/944/showcase-overview-en-png.png) | Anhang 2417/944 der bisherigen Galerie |
| [Avatar](https://media.forgecdn.net/avatars/2285/897/639324318200178566.png) | `art/avatar.png` |

Im Autorenportal bei einer späteren Freigabe den [Quellcode](https://github.com/hive-guild/hive-farm) mit deaktivierter automatischer Paketierung, die Freigabe für WoWUp, Kommentare und die Hauptkategorie Auction & Economy prüfen. Für den Code gilt MIT. Die Ausnahmen für Marke, Bilder und Inter stehen in der [Lizenz](../../LICENSE).

## Vorschlag für 1.0

Den Titel und die Hauptkategorie zunächst beibehalten. Der bisherige Titel deckt die wichtigsten Suchanfragen ab. Als Erstes die Galerie und den Einstieg so gestalten, dass man auch auf dem kleinen Vorschaubild eine konkrete Entscheidung erkennt. Das Beispiel zeigt Stratholme mit einer Rechtschaffenen Kugel. Das Sternchen steht für geschätzte Beträge. Die Zahlen sind ein nachgestellter Spielverlauf.

**Kurztext zum Testen** (234 von 256 Zeichen)

> Track gold per hour (GPH) and loot while farming dungeons in WoW Forever. Compare your last run with a typical one, follow the 5/h instance limit, and see what to sell or disenchant. Run timer, reset button and vendor prices included.

Der Entwurf rückt den Run-Vergleich nach vorne. Dabei entfallen Namen von Preis-Addons aus der Kurzfassung. Diese Suchen getrennt beobachten. Die Namen stehen weiterhin im Beschreibungstext. Erst wechseln, wenn für den aktuellen Text ein Vergleichszeitraum vorliegt.

- [Vorschau](vorschau.html) mit heller und dunkler CurseForge-Ansicht und einer WoWUp-Simulation. Die lokale HTML-Datei enthält das neue Kurztextbeispiel und lädt die Bilder aus `art/`.
- [Beschreibung](description-draft.md) als HTML für `descriptionType: 1`. Die relative Bildadresse ist nur für die Vorschau bestimmt. Der Upload der Beschreibung bricht bei diesem Pfad ab.
- [Galerie](gallery.json) mit [Run-Vergleich](art/showcase-overview-en.png), [Verkauf](art/gallery-session-en.png) und [Einstellungen](art/gallery-prices-hud-en.png). Ein echtes Spielbild mit lesbarem HUD und ohne privaten Chat wäre als viertes Bild sinnvoll.

## Nur lokal bauen und kontrollieren

Die [Offline-Vorschau](../../tools/preview/README.md) mit einem passenden lokalen Icon-Cache erstellen. Für die Galerie werden die englischen `@2x`-Dateien samt JSON gebraucht. Ohne Cache sind Ersatzbilder möglich.

```sh
./tools/preview/run.sh /tmp/hivefarm-preview enUS
python3 -I tools/curseforge/build_showcase.py /tmp/hivefarm-preview
python3 -I tools/curseforge/sync_vorschau.py
python3 -I tools/curseforge/sync_vorschau.py --check
```

Die Darstellung auf CurseForge ist durch den HTML-Filter begrenzt. Die Vorschau prüft die im Projekt bekannten Eigenschaften `background-color`, `border`, `border-radius`, `color`, `display`, `flex`, `flex-wrap`, `font-size`, `font-weight`, `gap`, `line-height`, `text-align` und `width`. Für WoWUp simuliert sie das Entfernen der Inline-Stile. Lesbare Absätze, umbrechende Karten und Alt-Texte beibehalten. Keine Tabellen, festen Bildmaße oder erzwungenen Textfarben auf dem Seitenhintergrund. Die Simulation kann sich von beiden Live-Ansichten unterscheiden.

## Erst nach einer gesonderten Freigabe

1. Spieltests aus [FARM-1.0.md](../FARM-1.0.md) abschließen. Für einen finalen Stand Versionsnummern und Changelog prüfen, Bilder und Paket neu bauen. Kein Bild mit RC-Fußzeile als finales 1.0-Bild verwenden.
2. Bei Freigabe für die Galerie mit `tools/curseforge/gallery.mjs` zuerst die Bilder aktualisieren. Die neue öffentliche Bild-URL aus der Antwort prüfen, dann `art/showcase-overview-en.png` in der Beschreibung ersetzen. Der alte Anhang zeigt noch 0.9.7.
3. Vorschau erneut synchronisieren und prüfen. Bei Freigabe für die Beschreibung über `tools/curseforge/description.mjs` aktualisieren und mit `--check` gegenlesen. Nur die vereinbarten Projektfelder ändern. Paketfreigabe und Sichtbarkeit in der Forever-App gesondert prüfen.
4. Eine Aufnahme ins externe Verzeichnis erfordert eine Nachricht an Dritte. Dafür liegt unten ein eigener Entwurf. Die angegebene Version vor dem Versand mit der dann aktuellen öffentlichen Datei abgleichen.

## Entwurf für das [Forever-Verzeichnis](https://wowforeveraddons.com/forum/new?b=compatibility)

> **Please add HIVE Farm to Auction & Economy**
>
> Hi, could you add HIVE Farm to the WoW Forever catalog? The current public release is 0.9.7 for WoW Forever 1.60.1 (Interface 16001).
>
> HIVE Farm tracks gold per hour and loot, times dungeon runs and helps players keep track of the five-instance hourly limit. It works with vendor prices alone and supports auction price addons. The UI is available in English and German.
>
> https://www.curseforge.com/wow/addons/hive-farm
>
> Thanks!
>
> flyleaf_ / HIVE
