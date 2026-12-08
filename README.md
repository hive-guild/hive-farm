# HIVE Farm

Aufgeräumter Gold-pro-Stunde-Tracker, Instanz-Run-Timer mit Bestzeiten, 5/Std.-Lockout-Leiste und 1-Klick-Reset im HIVE-Design — exklusiv für **World of Warcraft: Forever** (Client 1.60.1 / Interface `16001`).

## Was es macht

- **Live-GPH & Session-Wert:** Zählt Rohgold und gelootete Items zuverlässig über Inventar-Deltas (`C_Container`) und filtert Post, Händlerverkäufe, Bank, Handel und Auktionshaus sauber raus.
- **Preisquellen-Reihenfolge statt Fantasiewerten:** Prüft der Reihe nach **TSM 4.15+**, **Auctionator**, **Auctioneer**, **Aux** und zuletzt den **Händlerpreis** — zieht auf Wunsch 5 % AH-Gebühr und Reparaturen ab und bewertet Seelengebundenes nie über AH-Preise.
- **Instanz-Run-Timer & Bestzeiten:** Stoppt automatisch deine Zeit in jeder Instanz und zeigt dir live, ob du auf Bestzeit-Kurs liegst.
- **5/Std.-Lockouts & 1-Klick-Reset:** Behält das WoW-Forever-Limit (5 Instanzen pro Stunde) Account-weit im Blick, zeigt wann der nächste Slot frei wird und lässt dich Instanzen direkt per Klick im HUD resetten.
- **Stille Persistenz:** Wenn du ausloggst (z. B. weil jemand in der Gruppe resettet) oder kurz den Charakter wechselst, bleiben deine Session, Werte und GPH einfach da und laufen beim Zurückloggen weiter.
- **Kompakter, anpassbarer HUD:** Startet als kompakte Kachel — ein Klick auf den kleinen Swap-Knopf im HUD schaltet jederzeit auf die 1-Zeilen-Micro-Leiste um. Skalierung, Deckkraft, Rahmenlos-Modus, Bausteine und Durchklickbarkeit im Kampf wirken sofort ohne `/reload`.

## Befehle im Spiel

- `/hf` oder `/hivefarm` — Session- & Einstellungsfenster öffnen
- `/hf toggle` — HUD ein- oder ausblenden
- `/hf swap` — zwischen Kompakt-Kachel und Micro-Leiste wechseln
- `/hf pause` — Timer kurz pausieren (startet beim nächsten Loot von allein wieder)
- `/hf new` — frische Session starten
- `/hf reset` — Instanzen resetten
- `/hf lock` / `/hf unlock` — HUD-Position sperren oder entsperren

## Entwicklung & Prüfung

```sh
./tests/run.sh
./tools/lint.sh
python3 -I tools/sync_client.py
```
