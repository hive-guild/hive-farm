# HIVE Farm 1.0 · Produktcheck und Spieltest

Stand 18.12.2026 · WoW Forever 1.60.1 · Lokaler Kandidat `1.0.0-rc.11`

## Wann lohnt sich noch ein Run?

Beim Verlassen eines Dungeons stehen Zeit und Beutewert direkt im HUD. Beim Vergleich mehrerer Durchgänge hilft die Statistik. Sie zeigt den typischen Run und wie viel Gold du dort pro Stunde verdienst. Der mittlere Wert macht einzelne Glückstreffer weniger wichtig. Die [Galerie](curseforge/vorschau.html) trennt diese Ansichten. Das [Titelbild](curseforge/art/gallery-farms-en.png) zeigt nur die aktuelle Session. Im [Vergleich](curseforge/art/showcase-overview-en.png) steht die Rangfolge direkt neben den vier entsprechenden Zeilen der Statistik.

### Solo-Farmen im Vergleich

Die Beispiele stammen aus dem Testclient. Sie bilden vier unterschiedliche Routen ab. Welche davon für dich funktioniert, hängt unter anderem von Klasse, Ausrüstung, den aktuellen Gegnern und den Preisen auf deinem Realm ab. Die angegebenen Beträge sind weder gemessene Einnahmen anderer Spieler noch feste Ertragsprognosen.

| Instanz | Beispiel für die Galerie | Öffentliche Gegenprobe |
| --- | --- | --- |
| Zul’Farrak | Vier Bossrunden mit Magiestoff und gebundener Beute. Der Timer zeigt den vierten Run, die Ankündigung den Rückblick auf denselben Run. | [Solo-Route](https://www.youtube.com/watch?v=SqDX-u0sax0) · [Bericht](https://www.playcentral.de/wow-forever-zulfarrak-solo-goldfarm-55-85-gold/) · [Beute](https://wowtbc.gg/warcraftforever/loot-tables/dungeons/zul-farrak/) |
| Maraudon | Kräuter und einzelne Bosse auf einer kurzen Route | [Solo-Route](https://www.youtube.com/watch?v=K7vkYO9AFOc) · [Beute](https://wowtbc.gg/warcraftforever/loot-tables/dungeons/maraudon/) |
| Blackmaw Hold | Ausgewählte Gegnergruppen in der Schwarzschlundfeste. Ein kompletter Solodurchlauf wird nicht vorausgesetzt. | [Dungeon und Bosse](https://www.icy-veins.com/wow-forever/blackmaw-hold-guide) · [Solo als Feral](https://www.youtube.com/watch?v=OKfbj1SXZyA) · [Deutscher Name](https://wow.4fansites.de/wow-forever-dungeons-schwarzschlundfeste.php) |
| Blackrock Depths | Kurze Runden mit hohem Münzanteil | [Schurkenroute in den Schwarzfelstiefen](https://warcraftmaps.com/gold/farms/rogue-blackrock-depths-pickpocket) |

Die Quellen belegen den Kontext der Beispiele. Bei den Videos wurden öffentlich sichtbare Titel und Angaben zum Thema geprüft. Die konkreten Zeit- und Preiswerte setzt [der Testlauf](../tools/preview/capture.lua) selbst. Die Instanzrate zählt Zeit im Dungeon. Die laufende Session in Zul’Farrak umfasst auch die kurzen Wege zwischen den Durchgängen. Daher können sich beide Raten unterscheiden. Das Händlerbild zeigt eine separate Session desselben Dungeons. Beuteliste und drei Zustände des Händlerknopfs stammen dort aus einem zusammenhängenden Test.

## Was 1.0 ändert

| Bereich | Befund | Umsetzung und Abnahme |
| --- | --- | --- |
| Start | Viele Funktionen vor dem ersten Drop | Mit den Pfeilen neben dem Zahnrad zwischen Kachel und Leiste wechseln. **Zahnrad → Kurze Tour** öffnet die Vorschau erneut. Die Session startet erst mit **Start**. |
| Hauptfenster | Ähnliche Schriftgrößen, zu wenig Platz für deutsche Begriffe | Vier Reiter bleiben. Mehr Platz für die Werte, 752 × 548 UI-Einheiten, deutlicherer Text und reduzierte Trennlinien. Lange Beutenamen behalten einen Tooltip. |
| HUD | Gold, Inventarwert und möglicher Verkaufserlös waren schwer zu unterscheiden | Getrennte Werte für Münzen und Händlererlös sowie geschätzte Auktionen und Entzauberungen. Noch ungeklärte Preise, Kosten und Verluste bleiben sichtbar. Kompakt, Micro und rahmenlos bleiben verfügbar. |
| Runs | Eine Bestzeit beantwortet die Frage nach dem Ertrag nur teilweise | Rückblick beim Verlassen, letzte Runs zuerst, Bestzeiten separat. Der typische Run nutzt die mittleren Werte der letzten drei bis fünf vollständig gemessenen Durchgänge je Instanz. Im Tooltip stehen Spanne und sicherer Anteil. |
| Stundenlimit | Bei 4/5 konnte der Server bereits sperren | Ab Eintritt zählen und erst eine Stunde nach Verlassen oder Ausloggen austragen. Auf dem Gruppen-Alt ab 4/5 vor dem Rückport warnen und den normalen Resetklick abfangen. Nach einer Ablehnung bleibt **Eintritt abgelehnt** auch beim Ablauf eines gezählten Besuchs sichtbar. Ein Reset gibt keinen Stundenplatz zurück. |
| Preise | Zwei getrennte Entscheidungen für AH und Entzaubern | Unter **Zahnrad → Preise** gilt ein Mindestgewinn für beides. Bei einer Neuinstallation sind es 5 %, beim Update bleibt die bisherige Entzauber-Marge erhalten. Die aktivierte AH-Gebühr geht vor dem Vergleich von beiden Schätzungen ab. |
| Händler | Teilverkäufe sahen abgeschlossen aus, Materialien und einzelne Taschen fehlten | Stapel mit eindeutiger Herkunft einschließlich Reagenzienbeutel prüfen, Preis beim Klick neu bewerten, bestätigte Abgänge zählen und Folgestapel anbieten. |
| Ausrüstung | Gleichnamige Kopien, Sortieren und verspätete Preise gefährden die Zuordnung | Den konkreten Gegenstand und die Menge prüfen. Bei unklarer Zuordnung aus dem normalen Angebot lassen. Bei einer älteren Session gegebenenfalls gebundene Ausrüstung einzeln prüfen. Öffnen und Entzaubern bei geändertem Ziel abbrechen. Müll erst nach Bestätigung löschen. |
| Bilder und Schrift | Kleine Wortmarke, gemischte Icon-Qualität, unklare neue Raid-Motive | Kleine Logo-Varianten und Inter mit originalen TrueType-Hinweisen. 37 Instanz-IDs, passende Client-Texturen oder Bossbilder mit Ersatzgrafik. [Herkunft](art/zones/README.md) |
| Teilen | Ein versehentlicher Klick konnte eine Nachricht auslösen | Teilen über die eigene Schaltfläche, per Befehl oder mit Umschalt-Klick auf einen Run. Zum Testen genügt die Kontrolle der Hinweise. |

### Was bewusst klein bleibt

- Die Session ist die Hauptansicht. Preisquellen, selten geänderte Optionen und der Spotvergleich laden erst beim Öffnen. Keine zusätzliche Startseite, keine weitere permanente HUD-Zeile und kein separater Konfigurationsassistent.
- Für Bestzeiten muss die Run-Uhr auch während der Kämpfe und beim Plündern mitlaufen. Pausierst du im Kampf oder spielst in der Pause weiter, zählt der Durchgang weder als Bestzeit noch für den typischen Ertrag. Bei einer ruhigen Pause bleiben bisherige Zeit und Beute erhalten. Im Zustand **Bereit** misst die Run-Uhr auch ohne gestartete Goldmessung.
- Der Median lässt einen seltenen Glückstreffer weniger ins Gewicht fallen. Der 20er-Verlauf und bestehende Bestzeiten bleiben unabhängig. Nach einem Update wächst die Stichprobe mit neu gemessenen Runs. Alte oder unvollständige Runs zählen dafür nicht als Nullergebnisse.
- Ein Preis-Addon genügt. Die erste verfügbare Quelle gewinnt gemäß eingestellter Reihenfolge. Die Anzeige trennt Händlerwert und geschätzten Erlös. Einen tatsächlichen AH-Verkauf kann HIVE Farm daraus nicht ableiten.
- Eine eigene Auktionsdatenbank, ein Kontobuch, Killzähler, Weltkartenrouten und weitere feste Schalter würden Bedienung und Pflege verteuern. Diese Aufgaben decken andere Addons bereits ab. Beim nächsten Test zuerst die Lesbarkeit und die zwei Abläufe am Portal und Händler bewerten.

### Fünf Besuche und der Gruppenreset

Blizzard hat die Obergrenze im [Forever-Hotfix vom 20. November](https://us.forums.blizzard.com/en/wow/t/2403040/14) von zehn auf fünf Eintritte pro Dungeon und Stunde gesenkt. Der Beitrag nennt keinen genauen Zeitstempel und erklärt das Zusammenspiel mehrerer Dungeons oder Charaktere nicht.

HIVE Farm zählt die beobachteten Eintritte vorsichtshalber über alle Dungeons und Charaktere hinweg. Beim Verlassen oder Ausloggen im Dungeon beginnt für diesen Eintrag eine vorsichtige Stunde Nachlauf. Wer in einer erkannten Kopie bleibt, sieht **Im Run**. Der Tooltip und das Sessionfenster zeigen die lokalen Zeiten. Wann der Forever-Server den nächsten Eintritt erlaubt, ist nicht verlässlich bekannt. Der Ablauf des ersten Timers allein verspricht keinen Einlass. Eine gemeldete Ablehnung hat Vorrang, auch wenn sie vor dem vollständigen Login eintrifft.

Steht ein Gruppencharakter noch ausgeloggt im Dungeon, warnt HIVE Farm auf dem Gruppen-Alt ab 4/5 vor einem möglichen Rückport zum Ruhesteinort. Der Hinweis erscheint einmal im Chat und beim Überfahren des Resetknopfs. Er gilt, solange der Besuch noch zählt, auch nach einer längeren Pause in der Charakterauswahl. Ein normaler Klick hält an. Umschalt-Klick und WoWs eigenes Menü bleiben bedienbar. Beim Solo-Reset oder mit einer vollständig erkannten anderen Gruppe entfällt dieser Hinweis bei 4/5. Solange WoW noch Gruppenmitglieder lädt, bleibt die Warnung vorsichtshalber aktiv.

Ein bestätigter Reset schließt die alte Kopie ab. Warst du mit der Gruppe in mehreren Dungeons, zählt jede Bestätigung für den genannten Dungeon. Die Reihenfolge spielt dabei keine Rolle. Scheitert der Reset für einen davon, bleibt der bisherige Besuch dort auch nach `/reload` erhalten. Das gilt auch, wenn der Farmchar kurz vor dem Ausloggen schon durchs Portal gegangen ist oder der Besuch während der Pause aus dem Stundenzähler fällt. Bei einer unvollständigen Gruppenliste orientiert sich HIVE Farm am letzten passenden Gruppenbesuch. Der nächste Besuch zählt erst beim Eintritt. Eine Rückkehr direkt in die Stadt verbraucht keinen zusätzlichen Platz. Nach einer kurzen Trennung oder einem Charakterwechsel allein läuft dieselbe Runde weiter. Zeigt WoW dich beim Neuladen oder Wiederverbinden kurz draußen an, wartet HIVE Farm auf die nächste Prüfung, bevor der Run endet. Bei noch fehlender Karte wartet der Abgleich auf eine gültige Instanznummer. Die Nummer bezeichnet den Dungeon. Frühe Beute zählt sofort zur Session. Sobald die Karte feststeht, erhält der richtige Run seinen Anteil. Für Gold pro Stunde am Farmspot zählt nur die Zeit ab **Start** ohne Pausen. Wechselst du vor der Zuordnung schon wieder die Zone, kann ein Fund ohne eindeutige Karte nur in der Session stehen. Setzt ein anderer Gruppenleiter in deiner Abwesenheit zurück und HIVE Farm bekommt davon keine Bestätigung, lässt sich die neue Kopie nicht sicher erkennen.

Der [gemeinsame Test für Portal und Verkauf](../tests/bag_safety.lua) wechselt fünfmal zwischen zwei simulierten Charakteren mit demselben Anzeigenamen und leerem Realm. Der erste Eintritt liegt beim letzten Login bereits über eine Stunde zurück. Der Zähler bleibt bei fünf. Der Händler bietet fünfmal drei neue, gebundene Stücke in zwei Schritten an. Zwei alte Kopien bleiben liegen, die Muschel lässt sich weiter öffnen. Die [Zeitprüfungen](../tests/presentation.lua) decken auch den genauen Ablauf nach dem Verlassen, langsamen Zonenaufbau und den Wechsel aus älteren Spielständen ab.

## Öffentliche Sichtbarkeit

Am 17.12.2026 zeigte der [öffentliche Projektspiegel](https://api.cfwidget.com/1863739) für [HIVE Farm](https://www.curseforge.com/wow/addons/hive-farm) den neuen Titel mit „Gold per Hour, Loot & Instance Lockout Tracker“, die Forever-Version 1.60.1 und [Datei 10357462](https://www.curseforge.com/wow/addons/hive-farm/files/10357462) vom 16.12. um 15:32 UTC. Der Abgleich um 19:30 MEZ zeigte 532 Downloads für das Projekt und 200 für diese Datei. Die Zähler überschneiden sich und enthalten auch erneute Downloads. Sie sagen nichts über Klickrate oder aktive Spieler aus.

Bei Google war das Projekt unter seinem Namen und im Umfeld des Stundenlimits zu finden. Einzelne Treffer zeigten den früheren Titel und den Stand vom 11.12. Allgemeine Suchen nach Gold pro Stunde oder Farm-Addons lieferten zahlreiche Alternativen. Die direkte öffentliche Abfrage der CurseForge-Websuche war durch eine Zugriffsprüfung blockiert. Die Rangfolge in der App, Suchvolumen, Klicks und Abbruchraten sind unbekannt. Für die Annahme, dass nur Titel und Kurztext mit einer festen UND-Regel durchsucht werden, fehlt ein Nachweis.

### Vergleich im selben Client

Öffentliche Beschreibungen und für 1.60.1 markierte Dateien geprüft. Es gab keinen vergleichenden Spieltest der fremden Addons.

| Projekt | Öffentlich belegter Schwerpunkt | Folgerung für HIVE Farm |
| --- | --- | --- |
| [Gold Farm Tool](https://www.curseforge.com/wow/addons/gold-farm-tool) · [1.6.0](https://api.cfwidget.com/1863583) | Gold pro Stunde, Loot, Run-Timer, seltene Bosse, Resets | Größte direkte Überschneidung. Die laufende Rate und den Vergleich der Farmspots direkt nacheinander zeigen. |
| [GoldPerHour Forever](https://www.curseforge.com/wow/addons/goldperhour-forever) · [0.22.0](https://api.cfwidget.com/1834129) | Geldflüsse, Quellen, AH-Verkäufe und Kontoübersicht | Den Unterschied zwischen Händlerwert, Schätzung und tatsächlichem Verkauf klar benennen. |
| [Yield](https://www.curseforge.com/wow/addons/yield) · [0.8.8](https://api.cfwidget.com/1722333) | Spots, Drops und Mengen pro Stunde | Für Dungeons typische Runs und den sicheren Anteil herausstellen. |
| [ForeverInstanceGuard](https://www.curseforge.com/wow/addons/foreverinstanceguard) · [1.0.0](https://api.cfwidget.com/1837646) | Kleine, eigenständige Instanzanzeige | Die Micro-Leiste mit lokaler Zählung und Run-Zeit zeigen. |
| [LootAppraiser Reloaded](https://www.curseforge.com/wow/addons/lootappraiser-reloaded) · [3.5.3](https://api.cfwidget.com/1084464) | Beute und relativer Auktionswert in mehreren Clients | Den Ablauf vom Drop über den Preisvergleich bis zum Händler demonstrieren. |

### Prioritäten für die Auffindbarkeit

1. **Fehlenden Verzeichniseintrag vorbereiten.** In der [Kategorie für Gold und Auktionen](https://wowforeveraddons.com/category/auction) waren 22 von 32 Einträgen als Forever-kompatibel ausgewiesen. Im [Seitenverzeichnis](https://wowforeveraddons.com/sitemap.xml) fand sich HIVE Combat. Für HIVE Farm gab es weder dort einen Treffer noch eine Seite unter `/addons/hive-farm` (HTTP 404). [Kiwi Farm](https://wowforeveraddons.com/addons/kiwi-farm), [Nova Instance Tracker](https://wowforeveraddons.com/addons/nova-instance-tracker) und [LootAppraiser Reloaded](https://wowforeveraddons.com/addons/lootappraiser-reloaded) waren auffindbar. [Beitrag vorbereitet](curseforge/LISTING.md), kein Versand.
2. **Den vorhandenen Titel eine Weile stehen lassen.** Das Update ist erst einen Tag alt. Titel und Spielversion bleiben. Der [lokale Entwurf](curseforge/vorschau.html) zeigt die Session, den Farmvergleich und die Verkaufsentscheidung. Der Kurztext nennt die Solo-Farmen und den Einstieg ohne Preis-Addon. Bei den Kategorien bleiben Auction & Economy, Bags & Inventory und Enchanting.
3. **Den Weg aus dem Quellcode verkürzen.** Ein englischer Einstieg und ein direkter CurseForge-Link stehen in der [README](../README.md). Themen, vier Vorschaubilder und ein optionales GitHub-Release für den [WowUp Hub](https://wowup.io/guide/wowup/hub) sind lokal vorbereitet. Es wurden keine öffentlichen Einstellungen geändert.
4. **Den Timer im Spiel zeigen.** Das [Zul’Farrak-Motiv](curseforge/art/gallery-timer-en.png) verbindet einen anonymisierten Spielausschnitt mit der lokal gerenderten Micro-Leiste. Eine spätere unveränderte Spielaufnahme kann die Galerie ergänzen, wenn Schrift, Namen und Chat dafür passen.

### Suchvergleich nach Freigabe

In jedem Durchgang die ersten 20 Ergebnisse in CurseForge Web und der App getrennt ansehen. WoW Forever 1.60.1, gleiche Sprache und Sortierung nach Relevanz beibehalten. Datum, Suchbegriff, Platz oder „außerhalb der ersten 20“, angezeigten Titel, Dateiversion sowie die ersten drei Alternativen notieren. Bei Google dieselben Begriffe mit „WoW Forever“ wiederholen und veraltete Treffer gesondert markieren.

| Absicht | Suchbegriffe |
| --- | --- |
| Projekt finden | `HIVE Farm`, `hivefarm` |
| Farmen | `gold per hour`, `GPH`, `gold farming`, `loot tracker` |
| Dungeon | `instance lockout`, `dungeon reset`, `5 per hour`, `run timer` |
| Verkaufsentscheidung | `disenchant`, `vendor loot`, `Auctionator`, `TSM` |
| Deutsch | `Gold pro Stunde`, `Instanzlimit`, `Entzaubern` |

Vor der ersten Änderung einen Ausgangswert festhalten. Je 14 Tage mit denselben Wochentagen vergleichen. Veröffentlichungstage und Updates getrennt notieren. Der [Plan für 1.0](curseforge/LISTING.md) kombiniert Bilder, Beschreibung und Kurztext zum Versionswechsel. Erst nach der ersten Messphase einzelne Felder getrennt ausprobieren. Wenn der Titel bei allgemeinen Suchen fehlt, Filter und Dateizuordnung vor einer Umbenennung prüfen. Wenn gute Platzierungen kaum Downloads bringen, den ersten Bildausschnitt und Einstieg testen. Änderungen bei gleichzeitigem Versionssprung bleiben Hinweise, kein Beweis für eine einzelne Ursache.

Im [Autoren-Dashboard](https://blog.curseforge.com/new-author-dashboard/) eindeutige und gesamte Downloads getrennt beobachten. Seitenaufrufe und Klicks nur auswerten, wenn sie für dieses Projekt tatsächlich zur Verfügung stehen. Weitere Grundlagen liefern der [Projektseiten-Leitfaden](https://blog.curseforge.com/how-to-create-the-best-project-page/) und die [Hinweise zu Projektfeldern](https://support.curseforge.com/support/solutions/articles/9000197241-creating-and-submitting-a-project).

## Aufwand und Laufzeit

Im [lokalen Test](../tests/measure.lua) fielen zehn verschiedene Gegenstände auf einmal. Ein Verzauberer hatte 84 Taschenplätze, davon waren 64 belegt. Der Test zählt jeden Aufruf von `GetContainerItemInfo` für einen einzelnen Platz, einschließlich der kurzen Nachprüfungen. Alle drei Stände erkannten dieselben zehn Gegenstände und schlugen dieselben drei Stücke zum Entzaubern vor.

| Reihenfolge beim Plündern | 0.9.7 | 1.0 vor der letzten Optimierung | 1.0 RC 11 |
| --- | ---: | ---: | ---: |
| Beutemeldungen zuerst | 2.184 | 252 | 84 |
| Taschenänderung zuerst | 2.016 | 252 | 87 |

Für die [Projektseite](curseforge/description-draft.md) zählt die kleinere der beiden Verbesserungen gegenüber 0.9.7, auf ganze Prozent gerundet. Das sind 96 % weniger Abfragen in diesem Beispiel. Der [Veröffentlichungstest](../tests/test_release.py) wiederholt beide Fälle und gleicht die Zahl mit der Beschreibung ab. Vor dem Verkauf und dem Entzaubern bleiben die Prüfungen beim Klick bestehen.

Der zweite Messlauf verwendet das deutsche Addon mit Tour und danach 80 verschiedenen Beuteeinträgen. Nach drei Aufwärmtakten folgen 600 Takte im Leerlauf und je 120 Takte im aktiven HUD und mit geöffneten Reitern. Die automatische Speicherbereinigung pausiert während jeder Messung. Die KiB-Werte zeigen den neu angelegten Lua-Speicher pro Sekundentakt inklusive simulierter UI-Aufrufe. Daraus lassen sich weder der dauerhaft belegte Arbeitsspeicher noch die Bildrate in WoW ableiten.

| Beobachtung | 0.9.7 | 1.0 vor der letzten Optimierung | 1.0 RC 11 |
| --- | ---: | ---: | ---: |
| Erzeugte Frames nach Login mit Tour | 102 | 87 | 87 |
| Erzeugte Frames nach erstem Öffnen der Session | 308 | 149 | 149 |
| Leerlauf | 0 KiB | 0 KiB | 0 KiB |
| Aktives HUD | 19,85 KiB | 17,52 KiB | 1,82 KiB |
| Session | 76,44 KiB | 29,08 KiB | 2,86 KiB |
| Statistik | 46,90 KiB | 45,69 KiB | 3,22 KiB |
| Preise | 67,19 KiB | 21,46 KiB | 2,19 KiB |

Zum Nachmessen `lua5.1 tests/measure.lua` im Projekt aufrufen. Mit dem Pfad zu einem entpackten `HIVEFarm/` als Argument verwendet derselbe Messlauf die dortige Version. Die Vergleiche nutzen den veröffentlichten Stand `v0.9.7` und den Zwischenstand `9db08dd`.

### Verkauf mit vollen Taschen

Ein eigener [Verkaufstest](../tests/bag_safety.lua) stellt 72 von 84 belegten Hauptplätzen und 4 von 10 Plätzen im Reagenzienbeutel mit künstlichen Gegenständen nach. Von 26 geprüften Stapeln wurden 12 und anschließend 8 verkauft. Sechs blieben wegen besserer Werte, Questschutz, epischer Qualität oder gemischtem Bestand zurück. 50 alte Ausrüstungsteile blieben unberührt. Für die neu gefarmte Beute müssen Lootmeldung und Taschenänderung zeitnah zusammenpassen. Bei mehr als zwei Sekunden Abstand, unklarer Menge oder Beute direkt während des ersten Ladescans kann ein Stapel in der Tasche bleiben.

Der zweite Test bildet einen Gruppenwechsel, Rausport und eine Pause in der Stadt nach. Fünf bestätigte Einzelstücke müssen nach vorübergehend leeren Taschen oder fehlenden Kennungen wieder im Angebot stehen. Für ältere Sessions mit verlorenen Nachweisen gibt es eine getrennte Prüfung. Bei Runs aus 0.9.7 muss die gespeicherte Besuchszeit den Namen und Realm eindeutig zuordnen. Der Test wählt aus 38 passenden Stücken 13 aus, verkauft sie in zwei Klicks und prüft, dass 25 zurückbleiben. Diese Zahlen sind Testdaten. Verkaufte Stücke zählen beim nächsten Abgleich nicht mehr mit. Eine zusätzliche Kopie, ein anderes Set, ein besserer Materialpreis und ein geändertes Ziel werden gesondert geprüft.

Beim Händler kommt Graues zuerst, danach folgen die übrigen Stapel vom niedrigsten zum höchsten Gesamtwert. So bleiben teurere Teile länger im Rückkauf. Eine unbeteiligte Taschenmeldung verwirft keinen laufenden Verkauf. Der Zähler wartet auf den tatsächlichen Abgang. Bleibt eine Antwort aus, prüft HIVE Farm nach 1,5 Sekunden noch einmal. Gesperrte Stapel bleiben bis zur Rückmeldung vorgemerkt. Ein zweiter Verkauf braucht immer einen neuen Klick.

Beim Sortieren können acht und sechs frisch erfasste Einheiten einen gemeinsamen Stapel mit 14 ergeben. Dafür müssen alle Stapel dieser Variante vor und nach dem Sortieren vollständig lesbar und eindeutig zugeordnet sein. Nur ein schon bekannter Stapel darf wachsen. HIVE Farm überspringt diesen Abgleich bei Ausrüstung, ausgeblendeten Einheiten und Teilstapeln mit nicht eindeutig aufteilbarer Herkunft. Die Menge muss gleich bleiben. Die Abrechnung behält die Herkunft pro Run, auch beim Wegwerfen von Plunder über das HUD. Neue Kennungen, Altbestand oder offene Handelsfenster verhindern diese Übernahme.

### Wert und Herkunft der Beute

- Das Addon unterscheidet den angezeigten Farmwert von der Entscheidung beim Händler. Eine Verkaufsrate unter 3 % kann die Anzeige vorsichtiger machen. Beim Verkaufen und Entzaubern zählt trotzdem der volle verfügbare AH-Erlös nach Gebühren.
- In der Beuteliste verwendet **Linksklick** für diese Session den Händlerpreis. Das ändert nur die Schätzung. Auch wenn du auf einem anderen Charakter **Neu** wählst, bleibt für den Verkauf der Preisvergleich maßgeblich. Der goldene Rahmen markiert die manuelle Bewertung. Ein weiterer Klick stellt die automatische Bewertung wieder her. **Shift-Klick** setzt oder entfernt die dauerhafte Verkaufsregel. Diese Regel hat Vorrang vor dem Preisvergleich und gilt bei Zufallsboni nur für die gewählte Variante. Unter der Liste stehen die jeweils verfügbaren Aktionen.
- Fehlt der AH-Kurs, kannst du weißen Beifang und handelbare weiße oder grüne Ausrüstung ohne früheren Kurs für einen Händlerbesuch einzeln auswählen. Das gilt auch ohne Preis-Addon. Nichts ist vorausgewählt. Bei ausgewählter Ausrüstung weist der Knopf auf **Verkaufen ohne AH-Preis** hin. Lohnt sich das Entzaubern gegenüber dem Händler, bleibt ein grünes Teil ohne AH-Kurs geschützt, bis der Vergleich mit dem Auktionswert möglich ist. Handwerkswaren und Rezepte bleiben ohne verlässlichen Preis geschützt.
- Für eindeutig erfasste Verkäufe der laufenden Session bleibt der Händlererlös auch nach dem nächsten AH-Besuch stehen. Bei Teilverkäufen werden die übrigen Exemplare weiter bewertet. Der Rückblick auf abgeschlossene Runs bleibt eine Momentaufnahme. Ein später gewonnener Instanzwurf ergänzt den ursprünglichen Run. Fällt im nächsten Kampf ein identischer Gegenstand, braucht HIVE Farm die Gewinnmeldung von WoW, um ihn noch dem alten Wurf zuzuordnen. Die Zuordnung gilt für die von WoW gemeldete Würfeldauer und drei Sekunden Nachlauf. Meldet WoW den Abschluss früher, beginnen diese drei Sekunden schon dann. Der Gewinn korrigiert die Messung, ohne einen weiteren Run zu erzeugen. Für ältere Ausrüstung ohne eindeutigen Nachweis wird der damalige Schätzwert nicht rückwirkend ersetzt.
- Ziehst du Verbrauchskosten ab, wartet HIVE Farm bei unlesbaren Taschen auf den nächsten vollständigen Bestand. Sind von zehn Tränken danach noch neun da, zählt nur einer als verbraucht.
- Die Mindestqualität gilt für die Statistik. Für frische Muscheln und Verkäufe bleibt der Beleg erhalten. Nach einem Portal erscheint **Öffnen** erst, wenn HIVE Farm den Inhalt wieder von älterer Beute unterscheiden kann. Während der automatischen Stadtpause zählen Münzen und Gegenstände aus per HUD geöffneten Sessionbehältern, Materialien aus bestätigtem Entzaubern und noch offene Instanzwürfe zum ursprünglichen Farmspot. Die Uhr bleibt stehen. Eigene Reparaturkosten zählen in der Stadtpause weiter. Öffnest du erst nach dem Ausgang einen Behälter, bleibt sein früherer Wert im abgeschlossenen Run erhalten. In der Session ersetzt der Inhalt den Behälter. Öffnest du mehrere Muscheln direkt hintereinander, prüft HIVE Farm jede einzeln. Bei manueller Pause und AFK sind Öffnen und Entzaubern ausgeblendet. Ein vorher begonnener Zauber kann noch abschließen. Warte beim Entzaubern auf die Materialien, bevor du das nächste Stück anklickst. Ein zweiter Klick während der Verarbeitung löst keinen weiteren Zauber aus.
- Öffnest du direkt aus der Tasche, meldet WoW nur, dass die Beute aus einem Gegenstand stammt. Bei laufender Session zählen Münzen und Gegenstände dann zum Gesamtwert. Sie bleiben beim Löschen eines einzelnen Farmspots erhalten. Für die Zuordnung zum ursprünglichen Dungeon und das Ersetzen des Behälterwerts nutze **Öffnen** im HUD.

Hast du auf zwei Charakteren dieselbe grüne oder blaue Ausrüstung erbeutet, führt HIVE Farm die Stücke nach Charakter getrennt. In der Beuteliste und im kompakten HUD zeigt der Tooltip den Namen mit Realm. Fehlt der Realm oder sind beide Namen gleich, steht eine Nummer dabei. Bei Sessions aus RC.5 oder RC.6 kann bis zur nächsten Anmeldung dieses Charakters zum Beispiel „Charakter 2“ stehen. Für die Schätzung zählt, ob der jeweilige Charakter entzaubern kann. Eine feste Verkaufsregel gilt weiterhin für die genaue Variante auf beiden Charakteren. Sie bleibt auch nach **Neu** für schon vorgemerkte Stücke erhalten. Fehlen noch Gegenstandsdaten, holt HIVE Farm die Preisprüfung nach, sobald WoW die Daten liefert.

Bei laufenden Sessions aus 0.9.7 hilft der gespeicherte Run, die Beute dem Farmchar zuzuordnen. Bleibt die Herkunft offen, behält die alte Zeile ihre bisherige Bewertungsgrundlage. Neue Funde bekommen eine eigene Zeile. Für eine dauerhafte Verkaufsregel muss die Variante eindeutig sein. Das gilt auch bei frischer Beute mit einem verkürzten Link. Eine neue Regel ändert die Schätzung für zusammengefasste alte Funde mit unklaren Boni nicht. Das allein gibt keine Ausrüstung zum Verkauf oder zum Entzaubern frei.

Beim Charakterwechsel trennt HIVE Farm die Taschen anhand der von WoW gelieferten Spielerkennung. Enthält eine alte Session nur einen mehrdeutigen Namensschlüssel, ist für die Übernahme eines gebundenen Einzelstücks die exakt passende Gegenstandskennung nötig. Weitere plausible Treffer aus den früheren Runs erscheinen allenfalls einzeln zur Prüfung. Nichts ist vorausgewählt. Ein zu großer Bestand gleicher Stücke, ein anderer Satz Ausrüstung, eine Verzauberung oder ein Preisrisiko können die Auswahl verhindern.

### Gegenprobe mit Auctionator

Für den aktualisierten Kandidaten liefen die Preis- und Entzauberfunktionen von Auctionator 360 mit künstlichen Preisen im Lua-Testclient. Bei 231 Kombinationen aus Ausrüstungstyp, Qualität und Gegenstandsstufe bis 65 stimmte der Nettoerlös. In 703 Einzelproben wurde jeweils ein Preis auf drei Tage Alter gesetzt. HIVE Farm erkannte jedes Mal den veralteten Preis. Ein weiterer Test prüfte den Händlerklick, während sich der AH-Preis, der Materialwert oder das Alter des Preises für Nexuskristalle änderte.

26 weitere Proben mit der Preisabfrage und Schlüsselbildung von Auctionator 360 prüfen Ausrüstung mit Zufallsbonus bei künstlichen Kursen. Die Tests unterscheiden ältere Links mit Suffix und Forever-Links mit Bonusliste. Für die Verkaufsentscheidung genügt der Grundpreis einer solchen Variante nicht. Bei Auctionator muss sich die Variante über den Gegenstandslink und den zugehörigen Schlüssel bestätigen lassen. Bietet die Quelle eine Altersprüfung nur für die Gegenstands-ID an, kann sie einen alten Kurs sperren. Der Preis muss weiterhin zur Variante gehören. Fehlen einem Verzauberer bei aktiver Quelle die benötigten Materialpreise, bleibt auch gebundene Beute in der Tasche, bis der Vergleich wieder möglich ist.

Auctionator 360 berücksichtigt bei blauen Gegenständen schon ab Gegenstandsstufe 56 eine kleine Chance auf einen Nexuskristall. Ab Stufe 66 verwendet seine Tabelle Materialien einer späteren Erweiterung. HIVE Farm berechnet diesen Bereich mit der Forever-Tabelle und den gewählten Preisquellen. Liefert eine Quelle keine Altersangaben, lässt sich die Aktualität des Preises nicht prüfen.

## Spieltest vor der Entscheidung über 1.0

Beim ersten Wechsel von 0.9.7 wegen der neuen Schriften und Texturen WoW vollständig neu starten. Läuft schon der erste 1.0-Kandidat, reicht für die Lua-Änderungen `/reload`. Für die neuen Ersatzbilder von Stratholme und Blackmaw Hold WoW vollständig neu starten. Öffne das Menü über das **Zahnrad** oder per Rechtsklick auf das Minimap-Symbol. Die geladene Version steht unten im Fenster und im Ergebnis von `/hf status`. Vorhandene Statistiken und Einstellungen sollen bleiben. Für die folgenden Verkaufsfälle nach dem Update neu looten. Ungewisse Kopien gehören nicht zum normalen Angebot. Für die einmalige Nachprüfung einer älteren Session zuerst den Händler besuchen, bevor du mit **Neu** die Session leerst.

| Priorität | Ablauf | Erwartung |
| --- | --- | --- |
| 1 | Mit einem Verzauberer gebundene Beute aufnehmen. Auf einem anderen Charakter ohne Verzauberung Preise aktualisieren und zurückwechseln. | Bei gleichen Kursen behält die Beute ihren Materialwert. Der andere Charakter kann das Stück weder verkaufen noch entzaubern. |
| 1 | Vor dem Leeren einer Session auf dem Alt ein entbehrliches Stück im Händlerangebot des Farmchars prüfen. Auf dem Alt **Neu → Sicher?** wählen, wenn die Session abgeschlossen ist. Danach mit dem Farmchar wieder zum Händler gehen. | Das unveränderte Stück ist bei gleichen Preisen wieder im Angebot. Der Verkauf zählt für die neue Session keine zusätzliche Beute. Eine entfernte Verkaufsregel, ein getauschtes Stück oder ein inzwischen besserer AH-Preis ändern das Angebot. |
| 1 | Beim gewohnten Gruppenreset den Farmchar in der Instanz ausloggen und auf den Alt wechseln. Schon bei 4/5 vor dem Reset stoppen. Auch nach fünf Minuten in der Charakterauswahl prüfen. | Sobald die Gruppe erkannt ist, warnen Chat und Tooltip vor dem Rückport. Der normale Klick auf den Resetknopf hält an. Zähler und Tooltip beziehen den letzten Aufenthalt ein. |
| 1 | Mit reichlich Abstand zum Stundenlimit nach einem Run durchs Portal gehen und ausloggen. Auf dem Gruppen-Alt zurücksetzen und auf die Bestätigung von WoW achten. | Beim nächsten Eintritt beginnt ein eigener Run bei null. Der vorherige behält Zeit und Beutewert. Ohne Bestätigung den Wiedereintritt gesondert prüfen. |
| 1 | In Zul’Farrak vier Eintritte beobachten und das Limit prüfen. Falls WoW am Portal „You have entered too many instances recently.“ meldet, HUD und **Session → Instanzen** vergleichen. Den Chatstand liefert auch `/hf status`. | Bei 4/5 **Fast am Limit** und in der Micro-Leiste **4/5**. Bei WoW-Ablehnung 5/5 und **Eintritt abgelehnt**, auch mit fünf bekannten Zeiten. Kein grünes Signal beim Ablauf einer lokalen Zeit. Reset oder Rückkehr in dieselbe Kopie allein heben den Hinweis nicht auf. Aktivität in einer erkannten neuen Instanz oder spätestens eine Stunde nach der letzten Ablehnung beendet ihn. |
| 1 | Vor dem ersten Pull wieder hinausgehen, erneut dieselbe Instanz betreten. Im selben Run neu laden oder vom Friedhof zurückkehren. | Ein gezählter Besuch, keine leere Bestzeit und kein zusätzlicher Start für dieselbe Kopie. Ein bestätigter Reset und neuer Eintritt zählen getrennt. |
| 1 | Mit `Start` neue Ausrüstung und Materialien aufnehmen, darunter einen frischen Stapel im Reagenzienbeutel, einen alten Mischstapel und etwas mit höherem AH-Wert. Beim Händler zuerst den Tooltip lesen. | Nur die für diesen Klick angezeigten Stapel werden angeboten. Die 20g-Meldeschwelle entscheidet keinen Verkauf. Bei mehr als zwölf Stapeln folgt die nächste Menge. Einen eigenen grauen Gegenstand kann der Händlerknopf ebenfalls verkaufen. |
| 1 | In der Stadtpause den eigenen Reparaturbetrag vor dem Klick notieren und danach die Kosten der Session prüfen. | Der bezahlte Betrag zählt einmal. Die Sessionzeit bleibt stehen. |
| 1 | In einem neuen Run eine Großmaulmuschel looten. Ohne offene Handelsfenster und nach dem Kampf das HUD ansehen. | Bei **HUD → Behälter öffnen und Müll löschen** erscheint **Öffnen**, sobald WoW die Muschel freigibt. Vorschläge zum Wegwerfen bei Platzmangel und zum Entzaubern haben Vorrang. |
| 1 | Neue seelengebundene Beute nach Gruppenreset, Ladebildschirm und Rückkehr in die Stadt prüfen. Beim Händler vorher den Tooltip lesen. | Eindeutig erfasste, verkäufliche blaue und grüne Teile ohne lohnendes Entzaubern stehen im Angebot. Ein Rückkauf bleibt aus dem nächsten Angebot. |
| 1 | Bei einer älteren Session **Gebundene Beute prüfen** öffnen, ein eindeutiges Wegwerfstück auswählen und **Zum Verkauf** klicken. Händler schließen. | Nichts ist vorausgewählt. Die Auswahl aktualisiert nur das Angebot. Beim Wiederöffnen ist sie leer. Kein Verkauf bis zum echten Verkaufsklick. |
| 1 | **Preise → Mindestgewinn für AH und Entzaubern** öffnen. Den bisherigen Wert prüfen, für den Test 5 % wählen und mit der Maus über die Stufen fahren. Die 5 % AH-Gebühr ein- und ausschalten. | Das Beispiel im Tooltip für 10s Händlerwert wechselt von 11s 05c mit Gebühr auf 10s 50c ohne Gebühr. Bei 1g Händlerwert bringen 1g 10s im AH nach Gebühr nur 1g 04s 50c. Ab 1g 10s 53c bleiben die nötigen 1g 05s. Dann müssen die Materialien nach Gebühr mindestens 1g 10s 25c bringen. |
| 1 | Mit Verzauberung einen lohnenden Fund prüfen. Vor dem Klick umsortieren, ein anderes Stück anlegen, die Preisquelle wechseln und den Vorgang im Kampf beobachten. | Bei geändertem Ziel oder unklarem Preis kein Zugriff auf den Ersatz. Keine blockierte Aktion im Kampf. Verschobene Gegenstände bekommen höchstens ein neu geprüftes Angebot. |
| 1 | Eine Muschel mit Statistikfilter Grün+ aufnehmen. Nach dem Rückport über das HUD in der Stadt öffnen. | Der Knopf erscheint bei lesbarer Tasche. Die Statistik zählt nur Beute ab der gewählten Qualität. Die automatische Pause bleibt erhalten. |
| 1 | Eine grüne handelbare Waffe mit hoher AH-Bewertung und schwacher Nachfrage sowie eine andere Variante derselben Waffe prüfen. | Der höhere Nettoerlös schützt die wertvolle Variante bei Verkauf und Entzaubern. Die dauerhafte Händlerregel der anderen Variante ändert daran nichts. |
| 1 | Beim Händler weiße und grüne handelbare Ausrüstung und weißen Beifang ohne AH-Kurs zusammen mit neuem Bossloot prüfen. | Die eindeutig zugeordnete Beute steht zuerst im Angebot. Ausrüstung und Beifang ohne Kurs und ohne lohnendere Alternative sind anfangs abgewählt. Ein neuer höherer AH-Preis oder das Schließen des Händlers hebt die Wahl auf. |
| 2 | **Zahnrad → Kurze Tour** unten rechts öffnen. Die goldenen Pfeile in der Vorschau und die Hinweiszeile darüber anklicken. Dann **HUD einblenden** wählen und die Pfeile neben dem Zahnrad ausprobieren. | Beide Vorschauen zeigen das Stratholme-Bild mittig neben 09:42. Erst **HUD einblenden** übernimmt die Auswahl. Die Pfeile im echten HUD wechseln die Ansicht direkt. Die Session läuft unberührt weiter. |
| 2 | Drei vollständige Runs derselben Instanz mit laufender Session abschließen. Einen Drop erst nach dem Ausgang bewerten lassen. | Rückblick und **Statistik** stimmen überein. Der mittlere Wert bleibt bei einem einzelnen Glückstreffer plausibel. Das Sternchen und offene Preise sind erkennbar. |
| 2 | Kompakt, Micro und rahmenlos mit eigener UI-Skalierung sowie 100 % und 130 % vergleichen. Barrow Deeps, Mount Hyjal und einen Dungeon mit Modellporträt ansehen. | Münzen im Logo, Wortmarke und Zahlen sind lesbar. Keine dunklen Ränder, leeren Bilder oder Motive der vorherigen Zeile beim Scrollen. |
| 2 | Session pausieren, `/reload`, Charakter wechseln und wieder zurück. Das neue Fenster auch mit deutschen Texten ansehen. | Keine doppelte Beute, korrektes Fortsetzen und getrennte Run-Zeiten. Das Testen braucht weder eine Chatnachricht an andere noch einen Reset gespeicherter Statistiken. |

Eine echte Ablehnung liefert keinen verlässlichen Zeitstempel für verpasste Eintritte. Gruppenresets ohne beobachtbare Servermeldung, Client-Textfilterung, echte Händlerantworten und geschützte Zauber bleiben die entscheidenden Punkte für den Spieltest.
