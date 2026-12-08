# Changelog

## 0.1.0 (2026-12-08)

- Erste vollständige Version von **HIVE Farm** exklusiv für WoW Forever (Interface `16001`).
- **Echter Session-Loot:** Tracking über `CHAT_MSG_LOOT` und `CHAT_MSG_MONEY` (inkl. Forever-16001-Farblinks), startet ruhig auf `Bereit` ohne bestehendes Gear einzulesen, 60-Sekunden-Anlaufzeit für ruhige GPH-Werte und stille Persistenz über Logout, Gruppen-Reset, Charakterwechsel und `/reload`.
- **Aufgeräumter HUD:** Kompakt-Kachel (Standard) und Ultra-Micro-Leiste mit festen Spaltenbreiten, Inter (OFL 1.1, `>= 12px`), eigenem 2C-Brand-Logo (128×128 TGA), 64×64-Vektor-Icons inkl. Zahnrad, randlosen Ghost-Header-Buttons, klaren Start/Pause- & Neu-Knöpfen (mit `Sicher?`-Rückfrage) sowie direktem Ausblend-Knopf (`×`).
- **Smart-1-Klick-Entzaubern:** Verzauberer-Helfer für im aktuellen Run gelootete grüne/blaue Ausrüstung mit echtem Mehrwert gegenüber Händler/AH — taint-frei als `UIParent`-Overlay mit Combat-Auto-Hide, striktem Schutz für eigenes Gear & Epics sowie automatischer Doppelzähl-Vermeidung nach erfolgreichem Entzaubern.
- **Big-Drop-Einblendung:** Kurzer, klick-durchlässiger Hinweis mit Item-Icon, Name, Quelle und Goldwert ab 20g (frei wählbar: 10g / 20g / 50g / 100g, plus `/hf testdrop`).
- **Gesamt- & Instanz-Statistik:** Neuer Tab **Statistik** im Hauptfenster mit Account-weiter Gesamtsumme, ehrlicher Trennung in sicheres Gold (Rohgold + Händler) vs. AH-/Entzauber-Schätzwert* sowie Instanz-/Gebiets-Verteilung mit eigenen Portal-/Welt-Icons, gestapelten Anteilsbalken und `Alle / Instanzen`-Filter.
- **Preisquellen & Instanzen:** Prioritäts-Kaskade (TSM 4.15+, Auctionator, Auctioneer, Aux, Händler) mit 5-%-AH-Gebühr, Reparaturabzug und BoP-Schutz; 5/Std.-Instanz-Lockouts im smarten `Auto`-Modus, 1-Klick-Reset inkl. automatischem Leiter-Reset-Sync über den WoW-Addon-Kanal (`PARTY`/`RAID`) und Instanz-Run-Timer mit Bestzeiten.
- **4-Tab-Fenster (`Session`, `Statistik`, `Preise`, `HUD`)**, Minimap-Knopf (EllesmereUI-kompatibel) und Addon-Compartment-Eintrag.
