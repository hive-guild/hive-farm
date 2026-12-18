# HIVE Farm

Track **gold per hour, loot and dungeon runs in World of Warcraft: Forever** (1.60.1, Interface `16001`). Compare what your last run earned with a typical run, see how much depends on auction prices and keep track of the five-instance hourly limit.

[Download on CurseForge](https://www.curseforge.com/wow/addons/hive-farm) · [Changelog](CHANGELOG.md) · [Deutsch](#einstieg)

Screenshots use sample runs. Type `/hf status` in game to check your installed version.

![Live gold per hour, session value and time on the compact HUD](docs/curseforge/art/gallery-farms-en.png)

[Compare solo farms](docs/curseforge/art/showcase-overview-en.png) · [Check a merchant sale](docs/curseforge/art/gallery-session-en.png) · [Switch layouts](docs/curseforge/art/gallery-hud-en.png)

1. Choose a HUD in the quick tour and press **Start** when you begin farming. The arrows next to the gear switch layouts. The gear opens the menu. You can also right-click the HIVE Farm minimap icon or use `/hf`.
2. Watch your run time and loot. An asterisk marks estimates. HIVE Farm counts each visit from entry until an hour after you leave or log out inside. At 4/5, by HIVE Farm’s count, a reset on your alt is fine, because your farm character takes the fifth entry when they log back in. Entries from a character without HIVE Farm don’t show up in that count. If you log out in a dungeon with a group and the limit is full at 5/5, your reset alt gets a warning: your farm character would be sent to their hearthstone location. A normal click on **Reset** then stops. Shift-click to try anyway. Only WoW can confirm entry. A reset or an expiring local timer won’t clear **Entry denied**.
3. Open **Stats** or use `/hf stats` to compare farming spots. After three complete runs of a dungeon, see the median of your last three to five runs there.
4. In **Prices**, set one minimum profit for auctions and disenchanting. New installs start at **5%**. Updates keep your previous disenchant setting. When enabled, the 5% auction cut comes off both estimates before this comparison.
5. **Left-click** a drop to use its vendor price for this session. Click again to restore automatic pricing. **Shift-click** to always offer this item for sale, even when auction or disenchant prices are higher. Shift-click again to remove the rule. If the tooltip says the variant is unclear, you can’t set a rule for that row.
6. Hover over the merchant button to check each batch of up to 12 stacks. **Grey items already in your bags are included.** Grey items go first, then the rest in order of increasing stack value. That leaves more expensive gear near the top of the buyback list. If you start a new session on an alt, HIVE Farm checks the farmer’s saved offers again at the vendor. Review picks last for one vendor visit. Check them before you click **New**.
7. **Review soulbound gear** can show possible matches from older sessions. Check each item carefully. Older gear can look identical. **Review unpriced loot** lets you pick common drops and tradeable white or green gear without an auction price, even if you have no price addon. Nothing is selected by default. **Add to sale** updates the preview. Selling takes a separate click.
8. In town, open freshly looted containers or disenchant gear from the HUD. Coins, items and materials count toward the original farm while the timer stays paused. Your repair costs still count in town. A manual pause hides these actions. If you open a container directly from your bags, its contents count only while the session is running. They stay out of the dungeon totals.

## Einstieg

Wähle in der **Kurzen Tour** dein HUD und klicke vor dem Farmen auf **Start**. Mit den **Pfeilen neben dem Zahnrad** wechselst du zwischen Kachel und Leiste. Das **Zahnrad** öffnet das Menü. Dafür gehen auch ein Rechtsklick auf das Minimap-Symbol oder `/hf`.

Die ersten 60 Sekunden beruhigen die Hochrechnung. Deine Session bleibt beim Neuladen, Ausloggen und kurzen Charakterwechseln erhalten. Mit **Neu** und **Sicher?** beginnst du eine neue Session. Bestzeiten und Statistik bleiben dabei erhalten.

**Was ist mein Run wert?** Sicheres Gold umfasst geplünderte Münzen und den Händlerwert der entsprechend bewerteten Beute. Ein Stern markiert geschätzte Auktions- oder Materialwerte. Reparaturen und Verbrauchskosten kannst du gesondert abziehen. Deine Reparaturen zählen auch während der automatischen Stadtpause. Ein Minus bleibt sichtbar. Offene Preise können nachträglich eintreffen.

**Wie typisch war der Run?** Nach dem Verlassen erscheint kurz der letzte Durchgang. Unter **Session → Letzte** stehen die letzten 20 Runs. In **Statistik** siehst du ab drei vollständigen Messungen den Median aus bis zu fünf Runs pro Instanz. Der Tooltip zeigt die Spanne. Ein einzelner Glückstreffer fällt dadurch weniger ins Gewicht. Bei einer Rückkehr in dieselbe erkannte Kopie zählt die Fortsetzung nicht als zweiter vollständiger Run.

**Was zählt der Timer?** Jede neue Instanz zählt sofort. Solange du drin bist, steht beim Besuch **Im Run**. Nach dem Verlassen oder Ausloggen in der Instanz zählt der Besuch vorsichtshalber noch eine Stunde. Das sind lokale Zeiten. Bei **4/5** steht **Fast am Limit**. Nach HIVE Farms Zählung ist dann noch ein Eintritt frei. Bei fünf gezählten Besuchen zeigt die Kachel das Limit samt geschätzter Restzeit bis zum nächsten freien Platz, die Leiste **5/5**. Ein Reset gibt keinen Platz zurück. Dieselbe erkannte Kopie zählt beim Wiedereintritt nur einmal.

**Reset auf dem Alt?** Bei **4/5** kannst du nach HIVE Farms Zählung auf dem Gruppen-Alt ganz normal zurücksetzen. Eintritte von Chars ohne HIVE Farm fehlen in dieser Zählung. Dein Farmchar bekommt beim Einloggen den fünften Eintritt. Erst bei **5/5** wäre kein Platz mehr frei, dann landet er nach dem Reset beim Einloggen am Ruhesteinort. Genau dann warnt dich HIVE Farm im Chat und am Resetknopf, solange sein Besuch noch zählt. Ein normaler Klick hält an. Mit **Umschalt-Klick** kannst du den Reset trotzdem versuchen. WoWs eigenes Menü bleibt bedienbar.

Mit einem bestätigten Gruppenreset beginnt beim nächsten Eintritt ein neuer Run, auch wenn du vor dem Ausloggen schon durch das Portal gegangen bist. Ein Charakterwechsel oder Verbindungsabbruch allein startet keinen neuen Run. Setzt jemand die Instanz zurück, während kein Charakter mit HIVE Farm die Bestätigung sieht, kann das Addon die neue Kopie beim Einloggen nicht sicher erkennen.

**Eintritt abgelehnt** bedeutet, dass WoW den letzten Versuch gesperrt hat. Die genaue Restzeit liefert das Spiel nicht. Die Meldung bleibt beim Ablauf eines gezählten Besuchs, beim Reset und beim Neuladen bestehen. Sie verschwindet bei Aktivität in einer erkannten neuen Instanz oder spätestens eine Stunde nach der letzten Ablehnung. Das ist keine neue Stunde Wartezeit. Mit Umschalt-Klick kannst du draußen trotzdem einen Reset versuchen.

### Wann lohnt sich das AH oder Entzaubern?

Unter **Preise → Mindestgewinn für AH und Entzaubern** stellst du beides zusammen ein. Bei der ersten Installation sind **5 %** gewählt. Beim Update bleibt deine bisherige Entzauber-Marge erhalten, auch 0 %. Fahr mit der Maus über eine Stufe, um ein Beispiel mit deiner Gebühreneinstellung zu sehen.

- Die aktivierte AH-Gebühr geht zuerst vom Auktionspreis des Gegenstands und vom geschätzten Materialwert ab, jeweils einmal. Den Händlerpreis bekommst du ohne Abzug.
- Bei 1g Händlerwert und 5 % Mindestgewinn muss das AH mindestens 1g 05s nach Gebühren bringen. Ein Angebot für 1g 10s bringt nach 5 % Gebühr nur 1g 04s 50c. Das reicht noch nicht.
- Lohnt sich das AH, vergleicht HIVE Farm das Entzaubern mit diesem Erlös. Sonst zählt der Händlerpreis. Bei 0 % reicht ein Kupfer mehr. Die **20-Gold-Schwelle** steuert allein die Fundmeldung.
- Bei normaler handelbarer Ausrüstung zeigt die Session den Verkaufswert und der Entzauberknopf den möglichen Mehrgewinn. Für seelengebundene Beute und schwer verkäufliche Ausrüstung kannst du den Materialwert direkt in die Schätzung einfließen lassen.

### Beim Händler

- Öffne den Tooltip über dem Verkaufsknopf. Dort stehen die nächsten Stapel, ihr Wert und Gründe für zurückgehaltene Beute. Ein Klick verkauft bis zu zwölf Stapel. Graues geht zuerst weg, danach folgen die übrigen Stapel vom günstigsten zum teuersten. So bleiben teurere Stücke länger im Rückkauf. **Weiterverkaufen** bietet den Rest an. Der Zähler steigt erst, wenn die betreffenden Stapel aus der Tasche verschwunden sind.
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
- Für frisch gelootete Muscheln erscheint **Öffnen** unter den HUD-Aktionen, sobald die Tasche lesbar und entsperrt ist. Plunder bei höchstens zwei freien Plätzen und lohnendes Entzaubern stehen davor. Rechtsklick überspringt diese Art Behälter für die Session. Öffnest du in der automatischen Stadtpause einen erfassten Behälter über das HUD, zählen Münzen und Gegenstände für die Session und den ursprünglichen Farmspot. Dasselbe gilt für Materialien aus dem Entzaubern. Die Uhr bleibt stehen. Bei manueller Pause oder AFK sind beide Aktionen ausgeblendet.
- Wenn du einen Behälter direkt aus der Tasche öffnest, zählt sein Inhalt nur bei laufender Session. WoW verrät dabei nicht, welcher Behälter es war. Über **Öffnen** im HUD kann HIVE Farm seinen Wert durch den Inhalt ersetzen und ihn dem richtigen Farmspot zuordnen.

### Preise, HUD und Befehle

Du kannst TradeSkillMaster, Auctionator, NaowhForever, Goldwright, Auctioneer und auxForever in deine Reihenfolge ziehen. Der erste verfügbare Wert zählt. Der Händlerpreis funktioniert auch allein. Kompakt-Kachel und Micro-Leiste lassen sich mit oder ohne Hintergrund anzeigen. Schrift und Menüs unterstützen Englisch und Deutsch.

| Aktion im Spiel | Befehl |
| --- | --- |
| Zahnrad im HUD oder Rechtsklick auf das Minimap-Symbol | `/hf` oder `/hivefarm` |
| **Kurze Tour** unten im Fenster oder **Statistik** oben | `/hf tour` · `/hf stats` |
| **Start**, **Pause** oder **Neu** in der Session | `/hf start` · `/hf pause` · `/hf new` |
| Geladene Version, Session und Instanzlimit im Chat lesen | `/hf status` |
| **Reset** außerhalb der Instanz und des Kampfes, solo oder als Gruppenleiter | `/hf reset` führt zum Knopf |
| Linksklick auf das Minimap-Symbol blendet das HUD ein oder aus | `/hf show` · `/hf hide` · `/hf toggle` |
| Pfeile neben dem Zahnrad oder Umschalt-Klick auf das Minimap-Symbol | `/hf swap` · `/hf compact` · `/hf micro` |
| **HUD → Position sperren** | `/hf lock` · `/hf unlock` |
| **Teilen** für die Session oder Umschalt-Klick auf einen letzten Run für diesen Durchgang | `/hf share [run] [party\|raid\|guild\|say]` |
| Fundmeldung ausprobieren | `/hf testdrop` |

## Entwicklung

```sh
./tests/run.sh
./tools/lint.sh
python3 -I tools/build_media.py
./tools/preview/run.sh /tmp/hivefarm-preview
python3 -I tools/curseforge/sync_vorschau.py --check
python3 -I tools/package.py
python3 -I tools/sync_client.py --check
python3 -I tools/release.py 1.0.0 --dry-run
```

[Produktcheck und Spieltest](docs/FARM-1.0.md) · [Offline-Vorschau](tools/preview/README.md) · [CurseForge-Entwurf](docs/curseforge/LISTING.md) · [Lizenz](LICENSE)

Für einen Neubau der enthaltenen Inter-Schriften das [Originalarchiv 4.1](https://github.com/rsms/inter/releases/download/v4.1/Inter-4.1.zip) außerhalb des Projekts ablegen und `python3 -I tools/build_fonts.py /pfad/zu/Inter-4.1.zip` mit fontTools 4.69.1 ausführen. Das Skript prüft den SHA-256-Wert. Das fertige Addon braucht weder Python noch andere Addons.
