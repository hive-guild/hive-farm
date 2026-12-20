# HIVE Farm im Spiel prüfen

**Lokaler Stand 1.1.3-rc.1 für WoW Forever 1.60.1.** Der vorhandene Link im AddOns-Ordner zeigt auf diesen Checkout. `/hf status` zeigt dir die geladene Version. Der letzte öffentlich geprüfte GitHub-Download ist 1.1.2. Ein Spieltest des neuen Stands steht aus.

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
| Kurze AFK-Pause, dann ein Fund | Bei aktivierter automatischer Pause zählt der erste echte Fund nach Rückkehr genau einmal. Eine manuelle Pause bleibt bestehen. |
| Vor dem Ausgang pausieren, hinausgehen und dieselbe Kopie betreten | Der vollständig gemessene Run bleibt im Zähler. Die Fortsetzung erhält keinen zweiten Eintrag als vollständiger Run. |
| Direkter Portalwechsel oder Rückweg als Geist, falls er ohnehin anfällt | Die alte Runde liefert keine falsche neue Bestzeit. Der Leichenweg geht nicht auf die Run-Uhr. Beim Wiedereintritt läuft sie weiter. |
| Nach mindestens drei vollen Runs in derselben Instanz die Maus in der Statistik über die Zeile bewegen | Die jüngsten drei bis fünf Werte stehen in der Reihenfolge der abgeschlossenen Runs, neuester zuerst. Die angezeigte Spanne und der Median passen zu den Werten, abgesehen von der Rundung. |
| Preisquellen mit und ohne aktuelle Materialpreise | Mit Händlerpreisen allein ist die Statistik nutzbar. Beim Einschalten einer Quelle zeigen die Tooltips Herkunft und Schätzung. Stichprobe gegen den tatsächlichen Scan prüfen. |
| Kampf, Maus über HUD, Fenster schließen, danach Händler öffnen | Geschützte Aktionen im Kampf ausgeblendet. Keine Meldung über eine blockierte Aktion. Händlerliste und Tooltip vergleichen. Auch grauen Altbestand beachten. |
| Nur falls beide ZF-Schwerter frisch gefallen sind | Waffe, Gewinn und Abklingzeit im Hinweis prüfen. Bei gesperrtem Taschenplatz oder nach einem Wechsel darf kein alter Klick die neue Aktion auslösen. Keine Kombination als Pflichtprobe. |
| Sprache und Skalierung | Bei kleiner und großer UI die Tour, den Timer und die Preis-Tooltips prüfen. Im jeweils anderen Client-Text prüfen, sobald verfügbar. Namen, Chat und Addon-Fehler vor dem Teilen anonymisieren. |

Wichtig bleiben Hardware-Klicks, echtes Timing bei Taschenereignissen, die Schutzregeln im Kampf, Anzeigen fremder Preis-Addons und die Serverentscheidung über Instanzen. Diese Punkte kann eine Simulation nur teilweise abdecken. Wenn ein Angebot den falschen Gegenstand zeigt oder ein geschützter Klick blockiert wird, den Test an dieser Stelle stoppen und Version, Zustand und Reihenfolge festhalten.

## Welche Funktion lohnt sich als Nächstes?

| Reihenfolge | Vorschlag | Warum und wie prüfen | Aufwand |
| --- | --- | --- | --- |
| 1 | **„Was habe ich wirklich bekommen?“** im Session-Tooltip | Münzen und bestätigte Verkäufe aus dieser Session getrennt von noch unverkaufter Beute zeigen. Bei Zuordnungslücken keine Beträge raten. Vier Prüffälle sind Altbestand, geteilte Stapel, Rückkauf und ein Verkauf erst nach „Neu“. Wenn der Rückkauf nicht sicher zuordenbar ist, die Zeile ausdrücklich als bestätigte Verkäufe kennzeichnen. | Mittel |
| 2 | **„Eine Stunde mit Wegen und Pausen“** in der Statistik | Zwei Zeiten auf Abruf gegenüberstellen. Die vorhandene aktive Zeit bleibt erhalten. Für die zweite Zahl müssen Zeitfenster, Logout und Wartepausen eindeutig definiert sein. Zuerst zwei echte Messprotokolle mit dem Stundentest vergleichen. | Mittel |
| 3 | **Warum liegt das noch in der Tasche?** | Die vorhandenen Gründe für zurückgehaltene Beute um eine konkrete Beispielzeile ergänzen, etwa „Für diesen Zufallsbonus fehlt ein Preis“. Nur bei geöffnetem Händler aufbauen. Erst umsetzen, wenn die jetzige Erklärung wiederholt Fragen auslöst. | Klein bis mittel |

**Meine Wahl für das nächste Update** ist die Trennung von Verkauf und Beutewert. Sie beantwortet genau die Frage, die beim Zeigen des Addons zuerst auftaucht. Dafür reichen der vorhandene Session-Tooltip und die bereits erfassten Verkaufsbestätigungen, sobald die Zuordnung geprüft ist.
