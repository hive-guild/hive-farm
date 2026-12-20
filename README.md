# HIVE Farm

**Gold per hour, loot and dungeon runs for World of Warcraft: Forever** (1.60.1, Interface `16001`). Track loot value and gold received separately. Open `/hf stats` for dungeon times, personal bests and the median loot value of your last three to five complete runs.

[Download on CurseForge](https://www.curseforge.com/wow/addons/hive-farm) · [GitHub releases](https://github.com/hive-guild/hive-farm/releases/latest) · [Changelog](CHANGELOG.md) · [Deutsch](#einstieg)

**Using WowUp?** In [Get Addons → Install from URL](https://wowup.io/guide/get-addons/overview), paste `https://github.com/hive-guild/hive-farm` and select your Forever installation. Check your version in game with `/hf status`.

![Sample session showing 52g 74s split into 31g 67s from coins and vendor loot and 21g 07s in estimates](docs/curseforge/art/gallery-farms-en.png)

[Compare farms](docs/curseforge/art/showcase-overview-en.png) · [Preview a sale](docs/curseforge/art/gallery-session-en.png) · [Switch layouts](docs/curseforge/art/gallery-hud-en.png) · All screenshots use sample data.

## First run

**Updating from 1.1.2 or earlier?** Restart WoW once so it loads the new file for vendor sales. Check the version with `/hf status`.

1. Press **Start** or type `/hf start` before your first pull. The dungeon timer starts at the portal. Loot tracking starts when you do. Your session survives reloads, logouts and character swaps.
2. Hover over the gold figure. **Safe** covers coins and loot at vendor prices. The asterisk marks estimates from auctions or disenchanting. Vendor prices work on their own. Repairs and consumables are optional deductions.
3. At the exit, check the last run and your local instance count. `/hf swap` switches between the compact tile and micro bar. `/hf` opens the menu. **New** asks before clearing the current session.

**How much gold have I actually received?** Type `/hf gold` or hover over **Received** in Session. Selling a drop moves its value from pending loot to gold received. It only counts once.

Only looted coins and confirmed vendor sales of this session’s drops count. Sales of older items, mail and auction proceeds stay out. A manual sale needs a matching stack, buyback entry and payment. If the match is unclear, the loot value stays open. **Received** is before expenses, including buybacks. The quality filter can hide a drop from the session value while its sale still earns you gold.

Hover over a dungeon in Stats to see the values behind the median, newest first. Click the gold figure on the micro bar to set your first goal or type `/hf goal 150`. Use `/hf goal` to check it, or `/hf goal 0` to turn it off.

<details>
<summary>What happens at 4/5 or 5/5?</summary>

HIVE Farm counts a visit until an hour after you leave or log out inside. Returning to the same known copy uses the same slot. Resetting a dungeon never frees a slot. Characters without HIVE Farm can make the local count incomplete. WoW decides whether you can enter.

If your farmer logged out inside a dungeon, logging back in after a group reset uses another entry. At **4/5** that fits the local count. At **5/5** the reset alt gets a warning and a normal click stops. Your farmer could end up at their hearthstone location. Shift-click overrides the warning. A reset or an expiring local timer won’t clear **Entry denied**.

</details>

<details>
<summary>Prices, Demonic Runes and the two Zul’Farrak swords</summary>

- In **Prices**, drag TradeSkillMaster, Auctionator, NaowhForever, Goldwright, AuctionDB (AHDB), Auctioneer, auxForever and the vendor fallback into your preferred order. Under TradeSkillMaster you can pick `DBMinBuyout`, `DBMarket`, `DBRegionSaleAvg` or `AHDBMinBuyout`. The minimum gain for auctions and disenchanting starts at 5%. If enabled, the 5% auction cut comes off each estimate before the comparison.
- **Demonic Runes as Dark Runes** counts the full buy price of a Dark Rune when available, even with a higher quality filter. This optional estimate represents a purchase you might save.
- If both swords drop during this session and combining pays more, eligible characters can equip Jang’thraze from the HUD. Wait for the 30 second cooldown. A second click consumes both swords to make Sul’thraze. Equip your usual weapon again afterwards. Right-click to skip the suggestion.

</details>

<details>
<summary>What can the vendor button sell?</summary>

- Hover to check each batch of up to 12 stacks. **Grey items already in your bags are included.** Grey items go first, then the rest in order of increasing stack value. Check the preview again before selling more. The farmer’s saved offers can survive a new session started on an alt.
- **Review soulbound gear** can show possible matches from older sessions. Check each item carefully. Older gear can look identical. **Review unpriced loot** lets you pick common drops and tradeable white or green gear without an auction price. No item is preselected. **Add to sale** updates the preview for this visit. Selling takes a separate click.
- **Left-click** a drop to use its vendor price for this session. **Shift-click** to offer the exact variant for sale permanently, even at a better auction or disenchant price. Repeat the same click to undo the change. Unclear variants cannot get a permanent rule.
- In a rest area you can open newly looted containers and disenchant eligible green or blue drops from the HUD. Their contents go back to the original farm while the timer stays paused. Repairs still count. A manual pause hides those actions. Opening a container directly from your bags only counts during a running session and stays out of dungeon totals.

</details>

## Einstieg

[HIVE Farm für WoW Forever auf CurseForge](https://www.curseforge.com/wow/addons/hive-farm) · In [WowUp](https://wowup.io/guide/get-addons/overview) unter **Get Addons → Install from URL** die Adresse `https://github.com/hive-guild/hive-farm` einfügen. Mit `/hf status` siehst du im Spiel die installierte Version.

**Update von 1.1.2 oder älter?** Starte WoW einmal neu, damit die neue Datei für Händlerverkäufe mitlädt.

Die Run-Uhr startet am Portal. Damit auch deine Beute zählt, drück vor dem ersten Pull **Start** oder gib `/hf start` ein. Für den Anfang reichen die Händlerpreise.

Mit den **Pfeilen neben dem Zahnrad** wechselst du zwischen Kachel und Leiste. Über das **Zahnrad** oder `/hf` kommst du ins Menü.

Für die Hochrechnung auf eine Stunde rechnet HIVE Farm mit mindestens 60 Sekunden. Deine Session bleibt beim Neuladen, Ausloggen und kurzen Charakterwechseln erhalten. Mit **Neu** und **Sicher?** beginnst du eine neue Session. Bestzeiten und Statistik bleiben dabei erhalten.

**Was ist meine Beute wert?** Unter **Sicher** stehen Münzen und Beute zum Händlerpreis. Ein Teil davon kann also noch in deiner Tasche liegen. Ein Stern markiert geschätzte Auktions- oder Materialwerte. Fehlende Preise kann HIVE Farm später ergänzen. Wenn du Reparaturen und Verbrauch abziehst, siehst du auch, wann dich eine Session mehr gekostet als eingebracht hat. Selbst bezahlte Reparaturen zählen auch während der automatischen Ruhepause.

**Wie viel Gold habe ich schon bekommen?** Gib `/hf gold` ein oder fahr in der Session mit der Maus über **Erhalten**. Verkaufst du einen Drop beim Händler, wandert der Betrag von **Offen** zu **Erhalten**. Er zählt nur einmal.

Es zählen geplünderte Münzen und bestätigte Händlerverkäufe aus dieser Session, auch bei ausgeblendeter Beute. Grauer Altbestand, Post und AH-Auszahlungen bleiben draußen. Verkaufst du von Hand, müssen Stapel, Rückkauf und Zahlung zusammenpassen. Fehlt der Nachweis, bleibt der Beutewert offen. **Erhalten** zeigt die Einnahmen vor Ausgaben. Kaufst du ein Stück zurück, bleibt der ursprüngliche Erlös stehen.

**Wie typisch war der Run?** Nach dem Verlassen erscheint kurz der letzte Durchgang. Unter **Session → Letzte** stehen die letzten 20 Runs. In **Statistik** siehst du ab drei vollständigen Messungen den Median aus bis zu fünf Runs pro Instanz. Der Tooltip zeigt die Spanne. Ein einzelner Glückstreffer fällt dadurch weniger ins Gewicht. Bei einer Rückkehr in dieselbe erkannte Kopie zählt die Fortsetzung nicht als zweiter vollständiger Run.

**Was zählt der Timer?** Jede neue Instanz zählt sofort. Solange du drin bist, steht beim Besuch **Im Run**. Nach dem Verlassen oder Ausloggen in der Instanz zählt der Besuch vorsichtshalber noch eine Stunde. Das sind lokale Zeiten. Bei **4/5** steht **Fast am Limit**. Nach HIVE Farms Zählung ist dann noch ein Eintritt frei. Bei fünf gezählten Besuchen zeigt die Kachel das Limit samt geschätzter Restzeit bis zum nächsten freien Platz, die Leiste **5/5**. Ein Reset gibt keinen Platz zurück. Dieselbe erkannte Kopie zählt beim Wiedereintritt nur einmal.

**Reset auf dem Alt?** Hast du deinen Farmchar im Dungeon ausgeloggt, braucht er nach dem Gruppenreset beim Einloggen einen neuen Eintritt. Bei **4/5** wäre nach HIVE Farms Zählung noch einer frei. Eintritte von Chars ohne HIVE Farm können fehlen. Bei **5/5** könnte dein Farmchar am Ruhesteinort landen. Solange sein Besuch noch zählt, warnt dich HIVE Farm im Chat und am Resetknopf. Ein normaler Klick stoppt hier. Mit **Shift-Klick** kannst du den Reset trotzdem versuchen. WoWs eigenes Menü bleibt bedienbar.

Mit einem bestätigten Gruppenreset beginnt beim nächsten Eintritt ein neuer Run, auch wenn du vor dem Ausloggen schon durch das Portal gegangen bist. Ein Charakterwechsel oder Verbindungsabbruch allein startet keinen neuen Run. Setzt jemand die Instanz zurück, während kein Charakter mit HIVE Farm die Bestätigung sieht, kann das Addon die neue Kopie beim Einloggen nicht sicher erkennen.

**Eintritt abgelehnt** bedeutet, dass WoW den letzten Versuch gesperrt hat. Die genaue Restzeit liefert das Spiel nicht. Die Meldung bleibt beim Ablauf eines gezählten Besuchs, beim Reset und beim Neuladen bestehen. Sie verschwindet bei Aktivität in einer erkannten neuen Instanz oder spätestens eine Stunde nach der letzten Ablehnung. Das ist keine neue Stunde Wartezeit. Mit Shift-Klick kannst du draußen trotzdem einen Reset versuchen.

### Wann lohnt sich das AH oder Entzaubern?

Unter **Preise → Mindestgewinn für AH und Entzaubern** stellst du beides zusammen ein. Bei der ersten Installation sind **5 %** gewählt. Beim Update bleibt deine bisherige Entzauber-Marge erhalten, auch 0 %. Fahr mit der Maus über eine Stufe, um ein Beispiel mit deiner Gebühreneinstellung zu sehen.

- Die aktivierte AH-Gebühr geht zuerst vom Auktionspreis des Gegenstands und vom geschätzten Materialwert ab, jeweils einmal. Den Händlerpreis bekommst du ohne Abzug.
- Bei 1g Händlerwert und 5 % Mindestgewinn muss das AH mindestens 1g 05s nach Gebühren bringen. Ein Angebot für 1g 10s bringt nach 5 % Gebühr nur 1g 04s 50c. Das reicht noch nicht.
- Lohnt sich das AH, vergleicht HIVE Farm das Entzaubern mit diesem Erlös. Sonst zählt der Händlerpreis. Bei 0 % reicht ein Kupfer mehr. Die **20-Gold-Schwelle** steuert allein die Fundmeldung.
- Bei normaler handelbarer Ausrüstung zeigt die Session den Verkaufswert und der Entzauberknopf den möglichen Mehrgewinn. Für seelengebundene Beute und schwer verkäufliche Ausrüstung kannst du den Materialwert direkt in die Schätzung einfließen lassen.

### Runen und die beiden Schwerter aus Zul’Farrak

- **Dämonische wie Dunkle Runen** ist anfangs aus. Schaltest du die Option ein, zählt der volle AH-Kaufpreis einer Dunklen Rune, sofern ein Preis vorliegt. Du sparst dir damit einen möglichen Kauf. Deshalb entfällt die Verkaufsgebühr. Auch bei höherem Qualitätsfilter zählen die Runen.
- Hast du in der Session Sang’thraze und Jang’thraze gefunden, prüft HIVE Farm, ob sich Sul’thraze lohnt und dein Char das Schwert anlegen kann. Der erste Klick legt Jang’thraze an. Nach 30 Sekunden kannst du die beiden Schwerter mit einem zweiten Klick verbrauchen. **Leg danach deine eigene Waffe wieder an.** Rechtsklick überspringt den Vorschlag. Solange er aktiv ist, hält der Händlerknopf beide Teile zurück.

### Beim Händler

- Öffne den Tooltip über dem Verkaufsknopf. Dort stehen die nächsten Stapel, ihr Wert und Gründe für zurückgehaltene Beute. Ein Klick verkauft bis zu zwölf Stapel. Graues geht zuerst weg, danach folgen die übrigen Stapel vom günstigsten zum teuersten. So bleiben teurere Stücke länger im Rückkauf. **Mehr verkaufen** bietet den Rest an. Der Zähler steigt erst, wenn die betreffenden Stapel aus der Tasche verschwunden sind.
- **Graue Gegenstände aus dem Altbestand** kommen wie bisher mit in den Verkauf. Andere Gegenstände müssen eindeutig zur erfassten Beute gehören. Das gilt auch im Reagenzienbeutel. Füllt die Taschensortierung einen Stapel aus weiteren eindeutig erfassten Teilstapeln auf, kann er im Angebot bleiben. Alte Ausrüstung, mit Altbestand vermischte Stapel, Quests, Epics, Ausrüstungssets und übersprungene Entzauberungen bleiben aus dem normalen Angebot.
- Bei gleichen Ausrüstungsteilen zeigt der Tooltip, wer sie geplündert hat. Klickst du auf dem Alt auf **Neu**, prüft HIVE Farm beim nächsten Händlerbesuch des Farmchars dessen vorgemerkte Stücke erneut. Die Einzelauswahl gilt nur für einen Händlerbesuch. Sieh sie vor **Neu** durch, falls du daraus etwas verkaufen möchtest.
- Hat eine ältere Session die Zuordnung verloren, erscheint nach dem normalen Angebot gegebenenfalls **Gebundene Beute prüfen**. Die Liste enthält mögliche Treffer aus deinen Instanzruns. Auch ein älteres, gleiches Teil kann dabei sein. Nichts ist vorausgewählt. Prüfe jedes Stück und übernimm nur deine Auswahl mit **Zum Verkauf**. Erst der nächste Verkaufsklick verkauft sie. Beim Schließen des Händlers verfällt die Auswahl. Diese Liste erlaubt kein Entzaubern.
- Bei geringer Nachfrage kann **Schwer verkäufliche BoEs** deine Goldschätzung senken. Für Händler und Entzaubern zählt trotzdem der volle verfügbare AH-Erlös nach Gebühren.
- Bei **Beute ohne AH-Preis prüfen** kannst du weißen Beifang und handelbare weiße oder grüne Ausrüstung ohne bekannten Kurs einzeln auswählen. Das gilt auch ohne Preis-Addon. Bei ausgewählter Ausrüstung weist der Knopf auf **Verkaufen ohne AH-Preis** hin. Gibt es beide Arten von Vorschlägen, heißt der Knopf **Beute prüfen**. Materialien, Rezepte und blaue handelbare Ausrüstung bleiben ohne verlässlichen Preis in der Tasche.
- Erreicht der Materialwert den Mindestgewinn gegenüber dem Händlerpreis, bleibt ein grünes Teil ohne AH-Kurs in der Tasche. Sobald ein Preis vorliegt, vergleicht HIVE Farm den Erlös im AH mit dem Materialwert. Fällt ein zuvor erkannter Preis aus oder kann deine aktive Preisquelle den Materialwert nicht mehr berechnen, bleibt der Fund in der Tasche. Bei Ausrüstung mit Zufallsbonus genügt der Preis des Grundgegenstands nicht für den automatischen Preisvergleich.
- **Linksklick** auf eine Beutezeile setzt den Händlerpreis für diese Session. Ein weiterer Klick schaltet wieder auf automatische Bewertung. Das Händlerangebot bleibt dabei gleich.
- **Shift-Klick** bietet diese Variante samt Zufallsbonus dauerhaft zum Verkauf an, auch bei besseren AH- oder Entzauberpreisen. Ein weiterer Shift-Klick entfernt die Regel. Verkauft wird erst mit dem Verkaufsknopf beim Händler. Ist die Variante unklar, zeigt der Tooltip das an. Für diese Zeile lässt sich keine Regel setzen.
- Die Mindestqualität filtert nur die Statistik. Auch ausgeblendete Beute kann unter den Aktionen auftauchen.
- Für eindeutig zugeordnete Verkäufe steht der Händlererlös in der laufenden Session fest. Spätere AH-Preise gelten nur für den Rest. Der Rückblick zeigt den Wert am Ausgang. Ein erst danach gewonnener Gruppenwurf zählt noch für den Run, in dem gewürfelt wurde.
- Verzauberer können passende neue grüne und blaue Ausrüstung direkt im HUD entzaubern. Rechtsklick oder **×** überspringt den Vorschlag. Das Löschen von grauem Plunder bei Platzmangel braucht einen zweiten Klick.
- Für frisch gelootete Muscheln erscheint **Öffnen** unter den HUD-Aktionen, sobald die Tasche lesbar und entsperrt ist. Plunder bei höchstens zwei freien Plätzen und lohnendes Entzaubern stehen davor. Rechtsklick überspringt diese Art Behälter für die Session. Öffnest du in der automatischen Ruhepause einen erfassten Behälter über das HUD, zählen Münzen und Gegenstände für die Session und den ursprünglichen Farmspot. Dasselbe gilt für Materialien aus dem Entzaubern. Die Uhr bleibt stehen. Bei manueller Pause oder AFK sind beide Aktionen ausgeblendet.
- Wenn du einen Behälter direkt aus der Tasche öffnest, zählt sein Inhalt nur bei laufender Session. WoW verrät dabei nicht, welcher Behälter es war. Über **Öffnen** im HUD kann HIVE Farm seinen Wert durch den Inhalt ersetzen und ihn dem richtigen Farmspot zuordnen.

### Preise, HUD und Befehle

Du kannst TradeSkillMaster, Auctionator, NaowhForever, Goldwright, AuctionDB (AHDB), Auctioneer und auxForever in deine Reihenfolge ziehen. Für TradeSkillMaster stehen `DBMinBuyout`, `DBMarket`, `DBRegionSaleAvg` und `AHDBMinBuyout` bereit. Der erste verfügbare Wert zählt. Der Händlerpreis funktioniert auch allein. Kompakt-Kachel und Micro-Leiste lassen sich mit oder ohne Hintergrund anzeigen. Schrift und Menüs unterstützen Englisch und Deutsch.

| Aktion im Spiel | Befehl |
| --- | --- |
| Zahnrad im HUD oder Rechtsklick auf das Minimap-Symbol | `/hf` oder `/hivefarm` |
| **Kurze Tour** unten im Fenster oder **Statistik** oben | `/hf tour` · `/hf stats` |
| **Start**, **Pause** oder **Neu** in der Session | `/hf start` · `/hf pause` · `/hf new` |
| Geladene Version, Session und Instanzlimit im Chat lesen | `/hf status` |
| Münzen, Händlerverkäufe und offenen Beutewert bis aufs Kupfer nachsehen | `/hf gold` |
| **Reset** außerhalb der Instanz und des Kampfes, solo oder als Gruppenleiter | `/hf reset` führt zum Knopf |
| Linksklick auf das Minimap-Symbol blendet das HUD ein oder aus | `/hf show` · `/hf hide` · `/hf toggle` |
| Pfeile neben dem Zahnrad oder Shift-Klick auf das Minimap-Symbol | `/hf swap` · `/hf compact` · `/hf micro` |
| **HUD → Position sperren** | `/hf lock` · `/hf unlock` |
| **Teilen** für die Session oder Shift-Klick auf einen letzten Run für diesen Durchgang | `/hf share [run] [party\|raid\|guild\|say]` |
| Fundmeldung ausprobieren | `/hf testdrop` |

Fahr in der Statistik mit der Maus über einen Dungeon, um die einzelnen Werte hinter dem Median zu sehen. Der neueste steht vorn. Außerdem setzt du dein erstes Ziel auch per Klick auf den Goldbetrag der Micro-Leiste oder mit `/hf goal 150`. `/hf goal` zeigt das Ziel, `/hf goal 0` schaltet es aus.

## Entwicklung

```sh
./tests/run.sh
./tools/lint.sh
python3 -I tools/build_media.py
./tools/preview/run.sh /tmp/hivefarm-preview
python3 -I tools/curseforge/sync_vorschau.py --check
python3 -I tools/package.py
python3 -I tools/sync_client.py --check
python3 -I tools/release.py 1.1.3 --dry-run
```

[Produktcheck und Spieltest](docs/FARM-1.0.md) · [Offline-Vorschau](tools/preview/README.md) · [CurseForge-Entwurf](docs/curseforge/LISTING.md) · [Lizenz](LICENSE)

Für einen Neubau der enthaltenen Inter-Schriften das [Originalarchiv 4.1](https://github.com/rsms/inter/releases/download/v4.1/Inter-4.1.zip) außerhalb des Projekts ablegen und `python3 -I tools/build_fonts.py /pfad/zu/Inter-4.1.zip` mit fontTools 4.69.1 ausführen. Das Skript prüft den SHA-256-Wert. Das fertige Addon braucht weder Python noch andere Addons.
