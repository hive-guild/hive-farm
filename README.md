# HIVE Farm

Schlanker, ruhiger Gold-pro-Stunde-Tracker, Instanz-Run-Timer mit Bestzeiten, 5/Std.-Lockout-Leiste, 1-Klick-Entzaubern und Big-Drop-Einblendung im HIVE-Design — exklusiv für **World of Warcraft: Forever** (Client 1.60.1 / Interface `16001`).

## Was es macht

- **Echter Session-Loot statt Taschen-Fehlalarm:** Zählt Rohgold und Drops sauber über `CHAT_MSG_LOOT` und `CHAT_MSG_MONEY`, startet entspannt auf `Bereit` und rührt dein bestehendes Gear in den Taschen niemals an. Ein Klick auf **Start** legt los — mit ruhiger 60-Sekunden-Anlaufzeit gegen wilde Anfangs-Spikes.
- **Preisquellen-Reihenfolge statt Fantasiewerten:** Prüft der Reihe nach **TSM 4.15+**, **Auctionator**, **NaowhForever**, **Goldwright**, **Auctioneer**, **auxForever** (inkl. Legacy-`aux-addon`) und zuletzt den **Händlerpreis** — zieht auf Wunsch 5 % AH-Gebühr und Reparaturen ab und bewertet Seelengebundenes nie über AH-Preise.
- **1-Klick-Entzaubern für Verzauberer:** Erkennt automatisch, wenn ein im laufenden Farm-Run gelootetes grünes oder blaues Ausrüstungsteil mehr Entzauber-Wert als Händler-/AH-Wert bringt — auch ohne TSM oder Auctionator über die eingebaute Forever-1.60.1-Materialtabelle mit deiner aktiven Preisquelle — und blendet einen sicheren 1-Klick-Knopf im HUD und Session-Fenster ein (Rechtsklick oder `×` überspringt das Item; eigenes Swap-Gear und Epics sind strikt geschützt).
- **Besonderer Fund (ab 20g):** Droppt ein Item mit mindestens 20 Gold Wert (AH oder Händler — im HUD-Tab auf 10g / 20g / 50g / 100g einstellbar), erscheint oben mittig eine kurze, klick-durchlässige Einblendung mit Icon, Name, Preisquelle und Goldwert.
- **Gesamt- & Instanz-Statistik (auf Abruf im Menü):** Der Tab **Statistik** zeigt Account-weit, wie viel Gold insgesamt gefarmt wurde und wie es sich auf Instanzen (mit Portal-Icon & Runs) und Open-World-Gebiete verteilt — ehrlich getrennt in sicheres Gold (Rohgold + Händler) und geschätzten AH-/Entzauber-Wert* (erst nach Verkauf realisiert).
- **Instanz-Run-Timer, Letzte Runs, 5/Std.-Lockouts & 1-Klick-Reset:** Stoppt deine Zeit pro Instanz gegen deine Bestzeit, merkt sich deine letzten 20 Runs samt Run-Ertrag (`Bestzeit | Letzte` im Session-Tab), behält das feste WoW-Forever-Limit (5 Instanzen pro Stunde) Account-weit im Blick und blendet die Instanz-Leiste im Modus `Auto` beim Open-World-Farmen komplett aus. Nutzt der Gruppenleiter ebenfalls HIVE Farm, synchronisiert sich sein Instanz-Reset automatisch per Addon-Kanal mit der Gruppe (ohne HIVE Farm beim Leiter erhält nur der Leiter die Server-Reset-Meldung). Per explizitem Klick auf **Teilen** (oder `/hf share`) lässt sich bei Bedarf ein kurzer Einzeiler an Gruppe, Raid oder Gilde schicken — niemals automatisch.
- **Stille Persistenz:** Einmal gestartet, läuft deine Session über Logout, Gruppen-Reset, kurzen Charakterwechsel und `/reload` einfach weiter.
- **Minimalistische Erststart-Tour & ruhiger Start:** Beim ersten Login startet der HUD bewusst ausgeblendet und eine einseitige Kurz-Tour mit Live-Vorschau zeigt das Wichtigste auf einen Blick — jederzeit erneut über `/hf tour` oder im Fenster-Footer aufrufbar.
- **Smart Händler-Verkauf & Taschen-Aktionen:** Kontextueller 1-Klick-Verkaufsknopf direkt am Händlerfenster (grauer Müll + Session-Händlerloot, max. 12 Slots/Klick als Rückkauf-Schutz) sowie ein geteilter, kontextueller Aktionsslot im HUD (Müll-Abwurf ab ≤ 2 freien Plätzen → Entzaubern → Session-Beutel öffnen).
- **Spot-Vergleich, Preis-Hygiene, Auto-Pause & Goldziel:** Zonen-GPH-Vergleich inkl. 5/Std.-Cap-Wert im Statistik-Tab, Schrott-BoE-Schutz & dauerhafte Shift+Klick-Händler-Overrides, AFK-/Stadt-Auto-Pause, Verbrauchskosten-Abzug (inkl. Köcher), Account-weiter „Slot frei!“-Hinweis bei 5/5 → 4/5 und 2px-Goldziel-Fortschrittslinie ohne zusätzliche HUD-Höhe.
- **Ruhiger, gestochen scharfer HUD:** Inter (OFL 1.1, mindestens 12px), eigene 64×64-Vektor-Icons inkl. Zahnrad für die Einstellungen, 26×26-Brand-Logo, feste Breiten ohne Zappeln, schneller Wechsel zwischen Kompakt-Kachel und 1-Zeilen-Micro-Leiste, optionaler rahmenloser Modus (`Frameless`) sowie ein Ausblend-Knopf (`×`) direkt am HUD. Alles wirkt sofort ohne `/reload`.

## Befehle im Spiel

- `/hf` oder `/hivefarm` — Session- & Einstellungsfenster öffnen
- `/hf show` / `/hf hide` / `/hf toggle` — HUD ein- oder ausblenden
- `/hf swap` / `/hf compact` / `/hf micro` — zwischen Kompakt-Kachel und Micro-Leiste wechseln oder Stil gezielt wählen
- `/hf start` / `/hf pause` — Session starten oder pausieren
- `/hf new` — frische Session starten
- `/hf status` — aktuellen Session- und Lockout-Stand kurz im Chat ausgeben
- `/hf share [run] [party|raid|guild|say]` — optional einen kurzen Session- oder Run-Einzeiler teilen
- `/hf reset` — Instanzen resetten
- `/hf lock` / `/hf unlock` — HUD-Position sperren oder entsperren
- `/hf tour` — kurze Erststart-Tour erneut öffnen
- `/hf testdrop` — kurze Vorschau der Big-Drop-Einblendung testen

## Entwicklung & Prüfung

```sh
./tests/run.sh
./tools/lint.sh
python3 -I tools/build_media.py
python3 -I tools/sync_client.py --check
```
