# HIVE Farm

Track **gold per hour, loot and dungeon runs in World of Warcraft: Forever** (1.60.1, Interface `16001`). Compare what your last run earned with a typical run, see how much depends on auction prices and keep track of the five-instance hourly limit.

[Download on CurseForge](https://www.curseforge.com/wow/addons/hive-farm) · [Changelog](CHANGELOG.md) · [Deutsch](#einstieg)

**Local test build 1.0.0-rc.1.** The public download may be an earlier version. The gallery below uses a simulated session.

1. Type `/hf`, choose a HUD and press **Start** when you begin farming. Vendor prices work without any other addon.
2. Follow the timer and your loot. An asterisk marks estimates. A reset does not clear an hourly entry. WoW can block a start earlier than the local estimate.
3. Open `/hf stats` after three complete runs of the same dungeon. The typical run is the median of your last three to five measured runs there.
4. At a merchant, hover over the button before selling. One click sells up to 12 stacks. **Grey items already in your bags are included.** Other items need a matching loot record. A higher auction or disenchant value can keep the item out of the sale. Review any permanent vendor overrides before testing.

![Compact HUD and spot comparison after a Stratholme run](docs/curseforge/art/showcase-overview-en.png)

## Einstieg

Mit `/hf` öffnest du die Session. Wähle dein HUD und klicke vor dem Farmen auf **Start**. Die ersten 60 Sekunden beruhigen die Hochrechnung. Deine Session bleibt über `/reload`, Ausloggen und kurze Charakterwechsel erhalten. Mit **Neu** und **Sicher?** beginnst du eine neue Session. Bestzeiten und Statistik bleiben dabei erhalten.

**Was ist mein Run wert?** Sicheres Gold umfasst geplünderte Münzen und den Händlerwert der entsprechend bewerteten Beute. Ein Stern markiert geschätzte Auktions- oder Materialwerte. Reparaturen und Verbrauchskosten kannst du gesondert abziehen. Ein Minus bleibt sichtbar. Offene Preise können nachträglich eintreffen.

**Wie typisch war der Run?** Nach dem Verlassen erscheint kurz der letzte Durchgang. Unter **Session → Letzte** stehen die letzten 20 Runs. In **Statistik** siehst du ab drei vollständigen Messungen den Median aus bis zu fünf Runs pro Instanz. Der Tooltip zeigt die Spanne. Ein einzelner Glückstreffer fällt dadurch weniger ins Gewicht.

**Kann ich wieder rein?** Eine neue Instanz zählt beim Eintritt. Das feste Limit liegt bei fünf pro Stunde. Ein Reset erneuert die Instanz und lässt den Stundenplatz belegt. Ein Wiedereintritt in dieselbe erkannte Kopie kostet keinen weiteren Eintrag. HIVE Farm schätzt das verbleibende Zeitfenster anhand deiner beobachteten Besuche. Bei einer Ablehnung durch WoW zeigt es 5/5 an. Fehlt ein Zeitstempel, steht dort **Gesperrt · Zeit offen**. Die nächste bekannte Frist oder ein erfolgreicher neuer Eintritt aktualisiert die Schätzung.

### Beim Händler

- Öffne den Tooltip über dem Verkaufsknopf. Dort stehen die nächsten Stapel, ihr Wert und Gründe für zurückgehaltene Beute. Ein Klick verkauft bis zu zwölf Stapel. **Weiterverkaufen** bietet den Rest an. Der Zähler steigt erst, wenn die betreffenden Stapel aus der Tasche verschwunden sind.
- **Graue Gegenstände aus dem Altbestand** kommen wie bisher mit in den Verkauf. Für andere Gegenstände braucht es eine eindeutige Zuordnung zur erfassten Beute. Auch neu angelegte Stapel im Reagenzienbeutel werden geprüft. Vorhandene Ausrüstung, gemischte Stapel, Questgegenstände, Epics und übersprungene Entzauberungen bleiben geschützt. Bei alten Sessions ohne Zuordnung können Gegenstände zurückbleiben.
- Bei neuen Funden zählt der bessere Wert. Die gewählte AH-Gebühr beträgt 5 %. Bei Ausrüstung, Rezepten und gewöhnlichem Plunder gilt ein Mehrwert von höchstens 5 % und höchstens 5 Silber noch als Händlerwert. Die Einstellung **Schwer verkäufliche BoEs** bewertet grüne und blaue Ausrüstung bei einer gemeldeten Verkaufsrate unter 3 % zum Händler- oder Materialwert. Schalte sie aus, wenn der AH-Preis auch bei geringer Nachfrage zählen soll.
- Bei Verzauberern zählen die erwarteten Materialien, sobald sich das Entzaubern mit der eingestellten Mindestmarge lohnt. Ausgangswert sind 10 %. Die **20-Gold-Schwelle** steuert allein die Fundmeldung.
- Fehlt ein verlässlicher Preis, bleiben Materialien, Rezepte und seltene handelbare Ausrüstung im Zweifel in der Tasche. Für gewöhnliche und grüne Ausrüstung ohne bisherige AH-Bewertung kann der Händlerpreis ausreichen. Ein späterer Preisausfall soll einen bereits erkannten höherwertigen Fund schützen.
- Ein Klick auf eine Beutezeile ändert die Bewertung für die Session. **Umschalt-Klick** setzt oder entfernt die dauerhafte Händlerregel für diesen Gegenstand. Prüfe diese Regel vor dem Verkauf. Sie hat Vorrang vor den Preisquellen. Der Qualitätsfilter **Alle** erfasst die gesamte Beute.
- Verzauberer können passende neue grüne und blaue Ausrüstung direkt im HUD entzaubern. Rechtsklick oder **×** überspringt den Vorschlag. Das Löschen von grauem Plunder bei Platzmangel braucht einen zweiten Klick.

### Preise, HUD und Befehle

Du kannst TradeSkillMaster, Auctionator, NaowhForever, Goldwright, Auctioneer und auxForever in deine Reihenfolge ziehen. Der erste verfügbare Wert zählt. Der Händlerpreis funktioniert auch allein. Kompakt-Kachel und Micro-Leiste lassen sich mit oder ohne Hintergrund anzeigen. Schrift und Menüs unterstützen Englisch und Deutsch.

| Befehl | Wirkung |
| --- | --- |
| `/hf` oder `/hivefarm` | Session und Einstellungen öffnen oder schließen |
| `/hf tour` · `/hf stats` | Kurze Tour oder Statistik öffnen |
| `/hf start` · `/hf pause` · `/hf new` | Starten, pausieren oder eine neue Session zur Bestätigung vorlegen |
| `/hf status` | Eigenen Stand und Instanzlimit im Chat lesen |
| `/hf reset` | Zur Reset-Schaltfläche wechseln. Der Reset selbst braucht einen Klick außerhalb der Instanz und des Kampfes, solo oder als Gruppenleiter. |
| `/hf show` · `/hf hide` · `/hf toggle` | HUD ein- und ausblenden |
| `/hf swap` · `/hf compact` · `/hf micro` | Stil wechseln oder direkt wählen |
| `/hf lock` · `/hf unlock` | HUD-Position sperren oder freigeben |
| `/hf share [run] [party\|raid\|guild\|say]` | Eine Zusammenfassung im gewählten Chat teilen. Ein Umschalt-Klick auf einen letzten Run teilt gezielt diesen Run. |
| `/hf testdrop` | Fundmeldung ansehen |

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
