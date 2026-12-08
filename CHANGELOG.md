# Changelog

## Unveröffentlicht

- **UI/UX-Feinschliff:** Neues, einheitliches Icon-Set (17 Icons, auch bei 12px klar) mit Trilinear-Mipmaps für gestochen scharfe Icons und Logo in jeder UI-Skalierung; HIVE-Wortmarke jetzt auch im HUD; ruhigere Zahlen (Gold/Stunde ab 10g ohne zappelnde Silberstellen, `0g` statt `0c`); Taschen-Symbol statt `4B`; Run-Zeile mit Instanzname; beschnittene Item-Icons mit feiner Kontur; besser lesbare blaue/lila Itemnamen; alle HUD-Texte im Rahmenlos-Modus mit Kontur.
- **Aufgeräumtes Fenster (680×500):** Einheitliche KPI-Karten und Abschnittskarten, Tabs mit Hover, Schalter statt `ON`/`OFF`-Knöpfen, Pfeil-Icons statt `^`/`v`, Segmente passen sich der Textbreite an, Schalter-Zeilen überlappen nicht mehr und sind komplett klickbar, beschriftete Statistik-Legende, `1 Run` statt `1 Runs`, `Neu` im Fenster jetzt ebenfalls mit `Sicher?`-Rückfrage, Goldziel mit Platzhalter und Hinweis.
- **Tour & Einblendungen:** Tour-Karte wächst mit ihrem Text (keine Überlappungen mehr), Big-Drop-Einblendung zeigt die Wertbasis in Klartext (`AH-Wert`/`Händler`/`Entzaubern`) statt interner Kürzel.

## 0.1.0 (2026-12-08)

- Erste vollständige Version von **HIVE Farm** exklusiv für WoW Forever (Interface `16001`).
- **Echter Session-Loot:** Tracking über `CHAT_MSG_LOOT` und `CHAT_MSG_MONEY` (inkl. Forever-16001-Farblinks), startet ruhig auf `Bereit` ohne bestehendes Gear einzulesen, 60-Sekunden-Anlaufzeit für ruhige GPH-Werte und stille Persistenz über Logout, Gruppen-Reset, Charakterwechsel und `/reload`.
- **Aufgeräumter HUD:** Kompakt-Kachel (Standard) und Ultra-Micro-Leiste mit festen Spaltenbreiten, Inter (OFL 1.1, `>= 12px`), eigenem 2C-Brand-Logo (128×128 TGA), 64×64-Vektor-Icons inkl. Zahnrad, randlosen Ghost-Header-Buttons, klaren Start/Pause- & Neu-Knöpfen (mit `Sicher?`-Rückfrage) sowie direktem Ausblend-Knopf (`×`).
- **Smart-1-Klick-Entzaubern:** Verzauberer-Helfer für im aktuellen Run gelootete grüne/blaue Ausrüstung mit echtem Mehrwert gegenüber Händler/AH — taint-frei als `UIParent`-Overlay mit Combat-Auto-Hide, striktem Schutz für eigenes Gear & Epics sowie automatischer Doppelzähl-Vermeidung nach erfolgreichem Entzaubern.
- **Big-Drop-Einblendung:** Kurzer, klick-durchlässiger Hinweis mit Item-Icon, Name, Quelle und Goldwert ab 20g (frei wählbar: 10g / 20g / 50g / 100g, plus `/hf testdrop`).
- **Gesamt- & Instanz-Statistik:** Neuer Tab **Statistik** im Hauptfenster mit Account-weiter Gesamtsumme, ehrlicher Trennung in sicheres Gold (Rohgold + Händler) vs. AH-/Entzauber-Schätzwert* sowie Instanz-/Gebiets-Verteilung mit eigenen Portal-/Welt-Icons, gestapelten Anteilsbalken und `Alle / Instanzen`-Filter.
- **Preisquellen & Instanzen:** Prioritäts-Kaskade (TSM 4.15+, Auctionator, Auctioneer, Aux, Händler) mit 5-%-AH-Gebühr, Reparaturabzug und BoP-Schutz; 5/Std.-Instanz-Lockouts im smarten `Auto`-Modus, 1-Klick-Reset inkl. automatischem Leiter-Reset-Sync über den WoW-Addon-Kanal (`PARTY`/`RAID`) und Instanz-Run-Timer mit Bestzeiten.
- **4-Tab-Fenster (`Session`, `Statistik`, `Preise`, `HUD`)**, Minimap-Knopf (EllesmereUI-kompatibel) und Addon-Compartment-Eintrag.
