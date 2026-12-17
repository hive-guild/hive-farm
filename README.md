# HIVE Farm

Track **gold per hour, loot and dungeon runs in World of Warcraft: Forever** (1.60.1, Interface `16001`). Compare what your last run earned with a typical run, see how much depends on auction prices and keep track of the five-instance hourly limit.

[Download on CurseForge](https://www.curseforge.com/wow/addons/hive-farm) · [Changelog](CHANGELOG.md) · [Deutsch](#einstieg)

**Local test build 1.0.0-rc.1.** The public download may be an earlier version. The gallery below uses a simulated session.

1. Choose a HUD in the quick tour and press **Start** when you begin farming. Click the arrows next to the gear to switch layouts. The gear opens the menu, as do a right-click on the Farm minimap icon and `/hf`.
2. Follow the timer and your loot. An asterisk marks estimates. A reset does not clear an hourly entry. The countdown tracks a recorded visit. If WoW blocks entry, Farm keeps the warning even when that timer ends.
3. Open **Stats** or use `/hf stats` after three complete runs of the same dungeon. The typical run is the median of your last three to five measured runs there.
4. In **Prices**, choose one minimum profit for auctions and disenchanting. It starts at **5%** on a fresh install and keeps your previous disenchant setting on update. The 5% auction cut applies to both estimates before this comparison when enabled.
5. At a merchant, hover over **Sell vendor loot** before selling. One click sells up to 12 stacks. **Grey items already in your bags are included.** Other items need a matching loot record. Review permanent vendor rules before testing. Vendor prices work without another addon.
6. If an older session lost its item records, **Review soulbound gear** can show possible matches after the regular sale. Pick individual pieces carefully. An older item can look identical. **Add to sale** updates the preview. Selling still takes a separate click.

![Last and typical loot value after a Stratholme run](docs/curseforge/art/farm-1-0-en.png)

[Compare farming spots](docs/curseforge/art/showcase-overview-en.png) · [Check a merchant sale](docs/curseforge/art/gallery-session-en.png) · [Choose a HUD](docs/curseforge/art/gallery-hud-en.png)

## Einstieg

Wähle in der **Kurzen Tour** dein HUD und klicke vor dem Farmen auf **Start**. Mit den **Pfeilen neben dem Zahnrad** wechselst du zwischen Kachel und Leiste. Das **Zahnrad** öffnet das Menü. Dafür gehen auch ein Rechtsklick aufs Farm-Symbol an der Minimap oder `/hf`.

Die ersten 60 Sekunden beruhigen die Hochrechnung. Deine Session bleibt beim Neuladen, Ausloggen und kurzen Charakterwechseln erhalten. Mit **Neu** und **Sicher?** beginnst du eine neue Session. Bestzeiten und Statistik bleiben dabei erhalten.

**Was ist mein Run wert?** Sicheres Gold umfasst geplünderte Münzen und den Händlerwert der entsprechend bewerteten Beute. Ein Stern markiert geschätzte Auktions- oder Materialwerte. Reparaturen und Verbrauchskosten kannst du gesondert abziehen. Ein Minus bleibt sichtbar. Offene Preise können nachträglich eintreffen.

**Wie typisch war der Run?** Nach dem Verlassen erscheint kurz der letzte Durchgang. Unter **Session → Letzte** stehen die letzten 20 Runs. In **Statistik** siehst du ab drei vollständigen Messungen den Median aus bis zu fünf Runs pro Instanz. Der Tooltip zeigt die Spanne. Ein einzelner Glückstreffer fällt dadurch weniger ins Gewicht.

**Was zählt der Timer?** Jede neue Instanz zählt ab Eintritt 60 Minuten. Das Limit liegt bei fünf pro Stunde. Ein Reset lässt den Stundenplatz belegt. Ein Wiedereintritt in dieselbe erkannte Kopie kostet keinen weiteren Eintrag. Bei 4/5 steht **Fast am Limit**. WoW kann dich bereits abweisen. Bei 5/5 zeigt der Timer, wann ein gezählter Besuch abläuft.

**Eintritt abgelehnt** bedeutet, dass WoW den letzten Versuch gesperrt hat. Die genaue Restzeit liefert das Spiel nicht. Die Meldung bleibt über den lokalen Countdown, einen Reset und das Neuladen hinweg erhalten. Sie verschwindet bei Aktivität in einer erkannten neuen Instanz oder spätestens eine Stunde nach der letzten Ablehnung. Das ist keine neue Stunde Wartezeit. Im Tooltip stehen die einzelnen Zeiten. Mit Umschalt-Klick kannst du draußen trotzdem einen Reset versuchen.

### Wann lohnt sich das AH oder Entzaubern?

Unter **Preise → Mindestgewinn für AH und Entzaubern** stellst du beides zusammen ein. Bei der ersten Installation sind **5 %** gewählt. Beim Update bleibt deine bisherige Entzauber-Marge erhalten, auch 0 %. Fahr mit der Maus über eine Stufe, um ein Beispiel mit deiner Gebühreneinstellung zu sehen.

- Die aktivierte AH-Gebühr geht zuerst vom Auktionspreis des Gegenstands und vom geschätzten Materialwert ab, jeweils einmal. Den Händlerpreis bekommst du ohne Abzug.
- Bei 1g Händlerwert und 5 % Mindestgewinn muss das AH mindestens 1g 05s nach Gebühren bringen. Ein Angebot für 1g 10s bringt nach 5 % Gebühr nur 1g 04s 50c. Das reicht noch nicht.
- Lohnt sich das AH, vergleicht HIVE Farm das Entzaubern mit diesem Erlös. Sonst zählt der Händlerpreis. Bei 0 % reicht ein Kupfer mehr. Die **20-Gold-Schwelle** steuert allein die Fundmeldung.
- Bei normaler handelbarer Ausrüstung zeigt die Session den Verkaufswert und der Entzauberknopf den möglichen Mehrgewinn. Für seelengebundene Beute und schwer verkäufliche Ausrüstung kannst du den Materialwert direkt in die Schätzung einfließen lassen.

### Beim Händler

- Öffne den Tooltip über dem Verkaufsknopf. Dort stehen die nächsten Stapel, ihr Wert und Gründe für zurückgehaltene Beute. Ein Klick verkauft bis zu zwölf Stapel. **Weiterverkaufen** bietet den Rest an. Der Zähler steigt erst, wenn die betreffenden Stapel aus der Tasche verschwunden sind.
- **Graue Gegenstände aus dem Altbestand** kommen wie bisher mit in den Verkauf. Für andere Gegenstände braucht Farm eine eindeutige Zuordnung zur erfassten Beute. Das gilt auch im Reagenzienbeutel. Alte Ausrüstung, gemischte Stapel, Quests, Epics, Ausrüstungssets und übersprungene Entzauberungen bleiben aus dem normalen Angebot.
- Hat eine ältere Session die Zuordnung verloren, erscheint nach dem normalen Angebot gegebenenfalls **Gebundene Beute prüfen**. Die Liste enthält mögliche Treffer aus deinen Instanzruns. Auch ein älteres, gleiches Teil kann dabei sein. Nichts ist vorausgewählt. Prüfe jedes Stück und übernimm nur deine Auswahl mit **Zum Verkauf**. Erst der nächste Verkaufsklick verkauft sie. Beim Schließen des Händlers verfällt die Auswahl. Diese Liste erlaubt kein Entzaubern.
- Die Einstellung **Schwer verkäufliche BoEs** bewertet grüne und blaue Ausrüstung bei einer gemeldeten Verkaufsrate unter 3 % zum Händler- oder Materialwert. Schalte sie aus, wenn der AH-Preis auch bei geringer Nachfrage zählen soll.
- Fehlt ein verlässlicher AH-Preis, bleiben Materialien, Rezepte und blaue handelbare Ausrüstung im Zweifel in der Tasche. Für gewöhnliche und grüne Ausrüstung ohne bisherige AH-Bewertung kann der Händlerpreis ausreichen. Fällt ein zuvor erkannter Preis aus oder fehlt ein Teil der Materialpreise, hält der Händler den Fund zurück.
- Ein Klick auf eine Beutezeile ändert die Bewertung für die Session. **Umschalt-Klick** setzt oder entfernt die dauerhafte Händlerregel für diesen Gegenstand. Prüfe diese Regel vor dem Verkauf. Sie hat Vorrang vor den Preisquellen. Der Qualitätsfilter **Alle** erfasst die gesamte Beute.
- Verzauberer können passende neue grüne und blaue Ausrüstung direkt im HUD entzaubern. Rechtsklick oder **×** überspringt den Vorschlag. Das Löschen von grauem Plunder bei Platzmangel braucht einen zweiten Klick.
- Für frisch gelootete Muscheln erscheint **Öffnen** unter den HUD-Aktionen, sobald die Tasche lesbar und entsperrt ist. Plunder bei höchstens zwei freien Plätzen und lohnendes Entzaubern stehen davor. Rechtsklick überspringt diese Art Behälter für die Session.

### Preise, HUD und Befehle

Du kannst TradeSkillMaster, Auctionator, NaowhForever, Goldwright, Auctioneer und auxForever in deine Reihenfolge ziehen. Der erste verfügbare Wert zählt. Der Händlerpreis funktioniert auch allein. Kompakt-Kachel und Micro-Leiste lassen sich mit oder ohne Hintergrund anzeigen. Schrift und Menüs unterstützen Englisch und Deutsch.

| Aktion im Spiel | Befehl |
| --- | --- |
| Zahnrad im HUD oder Rechtsklick aufs Farm-Symbol an der Minimap | `/hf` oder `/hivefarm` |
| **Kurze Tour** unten im Fenster oder **Statistik** oben | `/hf tour` · `/hf stats` |
| **Start**, **Pause** oder **Neu** in der Session | `/hf start` · `/hf pause` · `/hf new` |
| Eigenen Stand und Instanzlimit im Chat lesen | `/hf status` |
| **Reset** außerhalb der Instanz und des Kampfes, solo oder als Gruppenleiter | `/hf reset` führt zum Knopf |
| Linksklick aufs Farm-Symbol an der Minimap blendet das HUD ein oder aus | `/hf show` · `/hf hide` · `/hf toggle` |
| Pfeile neben dem Zahnrad oder Umschalt-Klick aufs Farm-Symbol | `/hf swap` · `/hf compact` · `/hf micro` |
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
```

[Produktcheck und Spieltest](docs/FARM-1.0.md) · [Offline-Vorschau](tools/preview/README.md) · [CurseForge-Entwurf](docs/curseforge/LISTING.md) · [Lizenz](LICENSE)

Für einen Neubau der enthaltenen Inter-Schriften das [Originalarchiv 4.1](https://github.com/rsms/inter/releases/download/v4.1/Inter-4.1.zip) außerhalb des Projekts ablegen und `python3 -I tools/build_fonts.py /pfad/zu/Inter-4.1.zip` mit fontTools 4.69.1 ausführen. Das Skript prüft den SHA-256-Wert. Das fertige Addon braucht weder Python noch andere Addons.
