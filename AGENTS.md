# HIVE Farm – Agent-Regeln

Schlankes Gold-per-Hour-, Run-Timer- & Instanz-Lockout-Addon exklusiv für **World of Warcraft: Forever** (Client 1.60.1, Interface `16001`), eigenständig neben `HIVE Guild Tools` (`../Addon`) und `HIVE Combat` (`../Combat`).

## Produkt-Invarianten

- **Nur WoW Forever (`16001`):** Keine Retail-, Classic-Era- oder Fremd-Client-Schalter, keine Retail-only Preisquellen. Instanzlimit ist das feste Forever-Limit (**5 Instanzen/Stunde**).
- **Schlank bleiben (kein Menü-Bloat):** Fokus auf die Kernfunktionen (Live-GPH & Loot-Bewertung, Multi-Preisquellen-Priorität, 5/h-Lockouts + 1-Klick-Reset, stille Logout-/Relog-Session-Persistenz, Instanz-Run-Timer mit Bestzeit-Vergleich, kompakter & individualisierbarer Farm-HUD mit direktem Swap-Button auf Ultra-Micro). Kein Undermine-Real-Tracking, keine aufgeblähten Untermenüs.
- **Stille Session-Persistenz:** Läuft über Logout, kurzen Charakterwechsel (z. B. Gruppen-Reset), `/reload` und Disconnect einfach nahtlos weiter — ohne extra Popups, Banner oder Alt-Sync-Zirkus. Zurückgesetzt wird erst auf ausdrücklichen Klick des Spielers.
- **Textformulierung (Grundregel):** Alle nutzersichtbaren Texte (UI, Tooltips, Chat-Hinweise, Doku, Changelogs) **warm, locker, direkt, nicht technisch und absolut Anti-AI-Slop** — keine Werbefloskeln, keine Deko-Emojis, kein `!!`. Addon zweisprachig **EN + `deDE`**.
- **Logo:** Entwürfe liegen in `docs/art/`; das finale Logo wählt Christian.
- **Optik & Schrift (EULA):** HIVE-Designsprache (`#0b0d11`/`#0e1116` Obsidian, `#272e39` Haarlinien, `#f02d4b` HIVE-Rot, `#ffcf54` Gold, `#3ad078` Smaragd, `#756044` Bronze-Itemrand). Nur mitgelieferte `HIVEHighway.ttf` & `Overpass-Bold.ttf` (OFL 1.1 / CC0) — **Expressway niemals mitliefern oder ins Repo legen**. Alles wirkt sofort ohne `/reload`.

## WoW-Forever-16001-Sicherheit

- **Load-Time-Silence:** Keine Frames erstellen und keine Events registrieren, bevor `ADDON_LOADED` / `PLAYER_LOGIN` läuft (Ausnahme: der eine kleine Boot-Event-Frame in `Core.lua`).
- **Kein `CLEU` / Secret-frei:** Kein `COMBAT_LOG_EVENT_UNFILTERED`, keine unsicheren Secret-Reads im Kampf. Inventar-Tracking über `C_Container` + `BAG_UPDATE_DELAYED`, Item-Metadaten über `C_Item` (async-sicher), Instanz-Erkennung über `PLAYER_ENTERING_WORLD`/`ZONE_CHANGED_NEW_AREA` + `PLAYER_REGEN_DISABLED`/`LOOT_OPENED`/`ENCOUNTER_END` + `CHAT_MSG_SYSTEM`.
- **Combat-Lockdown & `ResetInstances()`:** `ResetInstances()` nur direkt aus einem echten Button-Klick (`OnClick`) und strikt außerhalb des Kampfes (`InCombatLockdown()`), außerhalb der Instanz und als Gruppenleiter/Solo.
- **Preisquellen `pcall`-kapseln:** Externe Addons (`TSM_API`, `Auctionator.API.v1`, `AucAdvanced`, `aux`) immer geschützt aufrufen; bei Ausfall sauber auf die nächste Quelle bis `vendor` fallen.

## Prüfen & Client-Sync

- `./tests/run.sh` (Lua 5.1 + Forever-16001-Stub)
- `./tools/lint.sh` (`luacheck` + Lua-5.1-Headroom ≤ 185 Slots / ≤ 52 Upvalues)
- `python3 -I tools/sync_client.py` (verlinkt `HIVEFarm/` in `_forever_/Interface/AddOns/HIVEFarm`)
- `AI-STATUS.md` bleibt lokal über `.git/info/exclude` und wird nie committet.
