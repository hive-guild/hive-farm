# HIVE Farm im Spiel prüfen

**HIVE Farm 1.5.0 für WoW Forever 1.60.1.** Starte WoW nach dem Update einmal neu, es ist eine neue Datei dabei. Mit `/hf status` prüfst du die geladene Version.

## Neu in 1.5.0

1. Nach dem Update steht die Lootliste in der Kachel, auch wenn sie vorher aus war. Schalte sie unter **HUD → Lootliste** aus und gib `/reload` ein: Sie bleibt aus.
2. Plündere zweimal dasselbe Item. Es bleibt bei einer Zeile, die Anzahl am Namen und der Wert rechts steigen, und `+1` leuchtet ein paar Sekunden.
3. Klick über der Liste auf **nach Wert**. Oben stehen jetzt die neuesten Drops. Ein `/reload` ändert daran nichts.
4. Fahr über ein Item. Der Tooltip von WoW steht neben der Kachel, auch am linken und rechten Bildschirmrand und bei anderer HUD-Größe. Unter den Itemwerten stehen Wert, Anzahl, Zeitpunkt und Preisquelle, jede Zeile nur einmal, auch bei einem Item, das du nach dem Login zum ersten Mal siehst. Angelegte Ausrüstung steht nicht daneben, auch wenn WoW sonst immer vergleicht. Halte **Shift**: Jetzt erscheint, was du angelegt hast. Lass los: Der Vergleich verschwindet.
5. Rechtsklick auf eine Zeile öffnet das Preismenü, der Tooltip verschwindet. Zieh einen Gegner mit offenem Tooltip: Er schließt sich.
6. Schieb die Kachel ganz nach unten und klapp die Liste auf. Nichts ragt aus dem Bild.

## Neu in 1.5.4

1. Schalte in deiner Databar **HIVE Farm** ein (XIV Databar Continued: Modul **DataBroker** und darin HIVE Farm, EllesmereUI: Block für LibDataBroker). Vor dem Start steht dort **Bereit**, danach dein Gold pro Stunde, bei einer Pause zusätzlich **Pausiert**.
2. Fahr drüber: Der Tooltip öffnet sich an der Leiste. Linksklick zeigt oder versteckt das HUD, Rechtsklick öffnet das Fenster. Die Zahl läuft auch mit verstecktem HUD weiter.
3. Verkauf beim Händler. Passiert nach einem Klick nichts, steht der Grund im Chat.

## Neu in 1.5.5

1. Starte eine Session, geh in einen Dungeon und klick dort auf **Neu** und **Sicher?**. Die Uhr beginnt bei null und läuft, der nächste Drop steht in der Liste. Die Dungeon-Uhr läuft ohne Sprung weiter.
2. Pausiere im Dungeon von Hand und klick auf **Neu**. Jetzt steht dort **Bereit** mit dem Hinweis auf **Start**, in einer Zeile. Mit **HUD → In Instanzen automatisch starten** läuft die Session auch hier sofort los.
3. Klick draußen auf **Neu**. Die Session bleibt auf **Bereit**.

## Neu in 1.5.6

1. Fahr im Kampf über eine Zeile der Lootliste, die Rate, die Run-Uhr und die Instanzen. Überall erscheint der Tooltip, in der Kachel und in der Micro-Leiste. Ein schon offener bleibt beim Pull stehen.
2. Halte dabei die rechte Maustaste auf der Kachel und dreh die Kamera. Klick durch die Kachel auf einen Gegner. Beides kommt im Spiel an.
3. Sortieren, Aufklappen, Mausrad und das Kreuz gehen im Kampf. Es kommt keine Meldung über eine blockierte Aktion.

## Schrift im HUD vergleichen

Lass deine aktuelle Session weiterlaufen. Die Hinweise im Menü und in der Kurztour kannst du jederzeit mit `/hf` ansehen. Für die Startzeile warte bis zur nächsten frischen Session.

1. Wähle im Reiter **HUD** die **Kompakt-Kachel**. Schalte **Aufschlüsselung** und **Lootliste** ein. Vergleiche bei deiner üblichen Skalierung den Start-Hinweis mit „Noch keine Drops“.
2. Schau dir die Kachel mit und ohne Rahmen an. Nur ohne Rahmen haben die beiden Zeilen einen Schatten. Im Dungeon soll der Hinweis auf die laufende Uhr in eine Zeile passen.
3. Klick auf **Start**. Die Beträge sollen den Hinweis ersetzen, ohne dass die Kachel springt. Stell danach deine gewohnte Ansicht wieder ein.

## „Erhalten“ im Spiel prüfen

Deine aktuelle Session kann weiterlaufen. Lass **Neu** dafür in Ruhe.

1. Starte die Zählung bei Bedarf mit `/hf start`. Schau mit `/hf gold` nach, wie viel du bisher geplündert und vom Händler bekommen hast. Die Ausgabe siehst nur du.
2. Plündere Münzen und einen neuen grauen Gegenstand. Nimm einen eigenen Stapel, der sich nicht mit älterer Beute vermischt hat. Unter **Erhalten** kommen zunächst nur die Münzen dazu. **Sicher** kann schon den Händlerwert enthalten.
3. Öffne den Händler und merk dir den Preis des neuen Stapels. Verkauf nur diesen per Rechtsklick. Lass das Fenster offen, bis die Tasche aktualisiert ist. Gib noch einmal `/hf gold` ein. Die Zeile **Vom Händler** muss genau um den Verkaufspreis steigen. Der offene Beutewert sinkt entsprechend, sofern der Qualitätsfilter das Stück mitzählt.
4. Probiere bei Gelegenheit den HIVE-Knopf. Fahr zuerst mit der Maus darüber und verkaufe nur, wenn du alles im Angebot abgeben willst. Auch älterer Plunder kann darin liegen. Sein Erlös fehlt absichtlich unter **Erhalten**.
5. Prüfe den Betrag nach `/reload`. In der Kompaktansicht weicht er bei sechs oder weniger freien Plätzen der Taschenwarnung. Über dem Goldbetrag und unter **Session → Erhalten** stehen die Einzelbeträge bis aufs Kupfer.
6. Falls du ohnehin reparierst, verkauf direkt davor oder danach einen neuen Stapel. Unter **Erhalten** zählt der volle Verkaufspreis. Bei laufender Uhr geht die eigene Reparatur einmal von der Nettosumme ab, die Gildenreparatur gar nicht. Hast du selbst auf **Pause** gedrückt, zählt der Verkauf der bisherigen Beute weiter. Reparaturen in dieser Pause kosten die Session nichts.
7. Wenn du das Fenster direkt nach dem Verkauf schließt, kann eine bereits beobachtete Abgabe noch 1,5 Sekunden lang bestätigt werden. Dafür muss die Abgabe vor dem Schließen erkennbar sein. Bei einem manuellen Verkauf muss auch der Rückkaufeintrag passen. Wenn du gleichzeitig reparierst, braucht HIVE Farm dafür einen Hinweis, solange der Händler noch offen ist. Fehlt der Nachweis, bleibt der Wert offen.

**Ein Beispiel.** Bei 2g in Münzen und 3g Beute zum Händlerpreis steht vor dem Verkauf 2g unter **Erhalten** und 3g unter **Offen**. Danach sind es 5g und 0g. Der Sessionwert bleibt in beiden Fällen bei 5g.

**Was die Zahl erklärt.** Erhalten sind die Einnahmen vor Ausgaben. Ein Rückkauf zieht den Erlös hier nicht wieder ab. Geht dasselbe Stück erneut zum Händler, zählt es kein zweites Mal. Gefilterte oder später aus der Liste entfernte Beute kann Geld eingebracht haben. `/hf gold` weist diesen Anteil gesondert aus. AH-Auszahlungen und Post zählen nicht.

**Wann ein Verkauf offen bleibt.** Der HIVE-Knopf wartet auf den Abgang der angeklickten Stapel und die passende Zahlung. Bei einem Verkauf von Hand muss zusätzlich die Rückkaufliste den Wechsel zeigen. Bei geteilten oder gemischten Stapeln, einer unverändert vollen Liste mit zwölf identischen Einträgen oder mehreren überlappenden Zahlungen kann der Beleg fehlen. Auch Verkäufe nach **Neu** gehören nicht mehr zur vorherigen Session. Falls etwas fehlt, notier dir den Preis, den Klickweg und die beiden Ausgaben von `/hf gold`.

## Was sich geändert hat

- **Beim ersten Pull.** Die Run-Uhr läuft schon nach dem Eintritt. Die Kachel erklärt jetzt, dass du zum Zählen der Beute auf Start klickst. Beim Run-Timer gibt es den Hinweis auch im Tooltip. Tour, Preise und Händlerhilfe sind auf Deutsch und Englisch kürzer und genauer.
- **Goldziel.** `/hf goal 150` setzt 150 Gold. `/hf goal` zeigt das aktuelle Ziel, `/hf goal 0` schaltet es aus. In der Micro-Leiste lässt sich jetzt schon das erste Ziel direkt am Betrag setzen. Beide Eingabefelder und der Befehl folgen denselben Regeln. Das Ziel bezieht sich auf den Sessionwert, der Schätzungen enthalten kann.
- **Typischer Run.** Fahr in der Statistik über den Dungeon, um die letzten drei bis fünf Messwerte zu sehen. Der neueste steht vorn. Ein Stern markiert Schätzungen. Ein Run ohne Beute bleibt als 0g sichtbar.
- **Schwerter in Zul’Farrak.** Ein zweites Jang’thraze in der Tasche konnte einen alten Vorschlag für die inzwischen gewechselte Waffe scheinbar bestätigen. Beim Klick prüft HIVE Farm Waffe, Platz, Fund, geschützte Kopien und den aktuellen Preisvergleich erneut. Bei einem Wechsel des Angebots oder einem Druck während der Abklingzeit braucht es einen frischen Klick. Bei vorübergehend unlesbaren Taschen bleiben die beiden benötigten Schwerter zurückgestellt. Dauerhafte eigene Verkaufsregeln und bewusst übersprungene Vorschläge beachten.
- **Plunder.** Bei grauer Ausrüstung prüft HIVE Farm vor dem Löschen noch einmal verzauberte Stücke, gespeicherte Sets und fehlende Daten. Das normale Händlerangebot kann weiterhin grauen Altbestand enthalten.
- **Runs.** Die Uhr läuft nach einem Relog als Geist wieder richtig an. Beim direkten Portalwechsel zwischen Instanzen bleibt der Zustand der vorherigen Kopie erhalten. Eine Pause am Ausgang lässt einen fertig gemessenen Run gelten. Ein bei „Neu“ schon begonnener Durchgang erhöht den Zähler der neuen Session nicht. Späte Würfe und der erste Fund nach AFK gehen an den richtigen Run.
- **Preise.** Vollständige aktuelle Materialpreise einer bevorzugten Quelle zählen vor einem späteren direkten Entzauberwert. Ein alter Scan für einen Zufallsbonus lässt eine aktuelle Schätzung für Gold pro Stunde zu. Für Verkauf und Entzaubern bleibt die strengere Prüfung der genauen Variante bestehen.

## Kurzer Spieltest

Für die Vergleiche möglichst eine separate Testsitzung verwenden. `Neu` beendet die aktuelle Session nach Bestätigung. Bei laufender Farm zuerst deren Werte sichern. Zum Prüfen des Angebots genügt der Tooltip. Keinen wertvollen Gegenstand verkaufen, löschen, entzaubern oder kombinieren.

| Situation | Erwartung |
| --- | --- |
| Einloggen, `/hf status` und `/hf tour` | Lokale Version sichtbar. Eine neue Session steht auf Bereit. Eine bereits laufende geht weiter. Die Tour verdeckt keine Schaltfläche. |
| In eine frische Instanz gehen, noch nicht kämpfen | Uhr und Hinweis erscheinen. Noch kein vorhandener Tascheninhalt im Beutewert. Vor dem ersten Pull `/hf start`. |
| `/hf swap`, `/hf goal 150`, `/hf goal`, `/hf goal 0` | Anzeige, Menü und Chat stimmen überein. Nach dem Ausschalten lässt sich der Betrag in der Micro-Leiste wieder anklicken. `/hf goal falsch` ändert den Wert nicht. |
| Laufende Session, `/reload`, kurzer Charakterwechsel | Uhr und bisherige Beute bleiben erhalten. Die Taschen des anderen Charakters werden nicht als neue Funde bewertet. |
| Kurze AFK-Pause, dann ein Fund | Bei aktivierter automatischer Pause zählt in der Instanz der erste echte Fund nach Rückkehr genau einmal. Eine manuelle Pause bleibt bestehen. |
| Instanz verlassen, durch die Stadt, wieder hinein | Draußen steht **Pausiert (draußen)**, und die Uhr bleibt stehen, auch nach dem Verlassen der Stadt, nach AFK und bei Beute unterwegs. Drinnen läuft sie von selbst weiter. Als Geist auf dem Weg zur Leiche läuft sie durch. |
| Vor dem Ausgang pausieren, hinausgehen und dieselbe Kopie betreten | Der vollständig gemessene Run bleibt im Zähler. Die Fortsetzung erhält keinen zweiten Eintrag als vollständiger Run. |
| Direkter Portalwechsel oder Rückweg als Geist, falls er ohnehin anfällt | Die alte Runde liefert keine falsche neue Bestzeit. Der Leichenweg geht nicht auf die Run-Uhr. Beim Wiedereintritt läuft sie weiter. |
| Nach mindestens drei vollen Runs in derselben Instanz die Maus in der Statistik über die Zeile bewegen | Die jüngsten drei bis fünf Werte stehen in der Reihenfolge der abgeschlossenen Runs, neuester zuerst. Die angezeigte Spanne und der Median passen zu den Werten, abgesehen von der Rundung. |
| Preisquellen mit und ohne aktuelle Materialpreise | Mit Händlerpreisen allein ist die Statistik nutzbar. Beim Einschalten einer Quelle zeigen die Tooltips Herkunft und Schätzung. Stichprobe gegen den tatsächlichen Scan prüfen. |
| Kampf, Maus über HUD, Fenster schließen, danach Händler öffnen | Geschützte Aktionen im Kampf ausgeblendet. Keine Meldung über eine blockierte Aktion. Händlerliste und Tooltip vergleichen. Auch grauen Altbestand beachten. |
| Nur falls beide ZF-Schwerter frisch gefallen sind | Beim Anlegen, in der Abklingzeit und beim Kombinieren bleibt die silberne Klinge von Sul’thraze sichtbar. Waffe, Gewinn und Abklingzeit im Hinweis prüfen. Bei gesperrtem Taschenplatz oder nach einem Wechsel darf kein alter Klick die neue Aktion auslösen. Keine Kombination als Pflichtprobe. |
| Sprache und Skalierung | Bei kleiner und großer UI die Tour, den Timer und die Preis-Tooltips prüfen. Im jeweils anderen Client-Text prüfen, sobald verfügbar. Namen, Chat und Addon-Fehler vor dem Teilen anonymisieren. |

Wichtig bleiben Hardware-Klicks, echtes Timing bei Taschenereignissen, die Schutzregeln im Kampf, Anzeigen fremder Preis-Addons und die Serverentscheidung über Instanzen. Diese Punkte kann eine Simulation nur teilweise abdecken. Wenn ein Angebot den falschen Gegenstand zeigt oder ein geschützter Klick blockiert wird, den Test an dieser Stelle stoppen und Version, Zustand und Reihenfolge festhalten.

## Welche Funktion lohnt sich als Nächstes?

| Reihenfolge | Vorschlag | Warum und wie prüfen | Aufwand |
| --- | --- | --- | --- |
| 1 | **Eine Stunde mit Wegen und Pausen** in der Statistik | Die aktive Zeit neben der tatsächlich vergangenen Zeit zeigen. Vorher zwei echte Messprotokolle mit dem Stundentest vergleichen und festlegen, wie lange Logouts zählen. | Mittel |
| 2 | **Warum liegt das noch in der Tasche?** | Beim Händler einen konkreten Grund zeigen, etwa „Für diesen Zufallsbonus fehlt ein Preis“. Erst umsetzen, wenn die jetzige Erklärung wiederholt Fragen auslöst. | Klein bis mittel |
