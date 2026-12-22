# HIVE Farm – Agent-Regeln

Schlankes Gold-per-Hour-, Run-Timer-, Instanz-Lockout- & Smart-Disenchant-Addon exklusiv für **World of Warcraft: Forever** (Client 1.60.1, Interface `16001`), eigenständig neben `HIVE Guild Tools` (`../Addon`) und `HIVE Combat` (`../Combat`).

## Produkt-Invarianten

- **Nur WoW Forever (`16001`):** Keine Retail-, Classic-Era- oder Fremd-Client-Schalter, keine Retail-only Preisquellen. Instanzlimit ist das feste Forever-Limit (**5 Instanzen/Stunde**).
- **Schlank & hochperformant (kein Menü-Bloat):** Keine laufenden `OnUpdate`-Schleifen, Null-Arbeit im 1s-Ticker im Ruhezustand, Zero-Alloc-Fast-Path beim Lockout-Prunen. Kernfunktionen: Live-GPH (`CHAT_MSG_LOOT` + `CHAT_MSG_MONEY`, Start per Klick oder `/hf start`, Pause von Hand oder automatisch, niemals bestehendes Gear beim Login), Multi-Preisquellen-Priorität, Auto-5/h-Lockouts + 1-Klick-Reset, stille Session-Persistenz bei laufender Session, Instanz-Run-Timer mit Bestzeiten, Smart-1-Klick-Entzaubern für Verzauberer, 1-Klick-Öffnen und -Kombinieren im HUD (`BagActions.lua`), Verkaufsangebot beim Händler, Preisregeln pro Item (`ItemRules.lua`), ruhige Big-Drop-Einblendung ab 20g, Gesamt- & Instanz-Statistik auf Abruf im Menü (Sicher vs. AH-Wert*), Kompakt-Kachel, Micro-Leiste & optionaler rahmenloser HUD-Modus (`Frameless`) mit direktem Ausblend-Knopf.
- **Stille Session-Persistenz:** Frische Sessions starten ruhig im `Bereit`-Zustand (`running = false`). Einmal gestartet, läuft die Session über Logout, kurzen Charakterwechsel (z. B. Gruppen-Reset), `/reload` und Disconnect nahtlos weiter. Ausnahme ist die Auto-Pause bei AFK und in Ruhebereichen (`hud.autoPauseIdle`, standardmäßig an): Sie setzt danach von selbst fort, eine Pause von Hand bleibt bestehen. Zurückgesetzt wird erst per ausdrücklichem Klick (`Neu` mit Sicherheits-Rückfrage `Sicher?`).
- **Textformulierung (Grundregel):** Alle nutzersichtbaren Texte (UI, Tooltips, Chat-Hinweise, Doku, Changelogs) **warm, locker, direkt, nicht technisch und absolut Anti-AI-Slop** — keine Werbefloskeln, keine Deko-Emojis, kein `!!`. Addon zweisprachig **EN + `deDE`**.
- **Logo & Medien:** Finales 2C-Logo (`docs/art/logo-2c-ohne-text-ecke.png` -> `docs/art/logo-512.png` + Logo-Varianten `HIVEFarm/Media/Brand/icon*.tga`: `icon.tga`, `icon-64.tga`, `icon-round.tga`, `icon-frameless.tga`, Header-Atlas `header.tga`; statisches `wordmark.tga`), 20 64×64-Vektor-TGAs (24er-Raster, Strich 2.25; Diagonale wie `close` 2.4 / `chevron-*` 2.5, alle Pixel RGB rein weiß `255,255,255` auch bei Alpha 0 gegen TRILINEAR-Black-Fringes), 3 Shapes (`sheen`, `circle`, `ring`) & 29 Zone-TGAs aus `docs/art/zones/*.png` werden über `python3 -I tools/build_media.py` gebaut. Alle Addon-Texturen laufen über `ns.Media.SetTex`/`SetIcon` (Trilinear-Mipmaps, scharf bei 12–28px).
- **Optik & Schrift (EULA):** HIVE-Designsprache (`#0b0d11`/`#0e1116` Obsidian, dezenter Außen-Keyline-Rahmen ohne verschachtelte Innenkästen, `#f02d4b` HIVE-Rot, `#ffcf54` Gold, `#3ad078` Smaragd). Nur OFL-1.1-Schrift **Inter** (`Inter-Regular.ttf`, `Inter-SemiBold.ttf`), überall `>= 12px`, schattenfrei auf Obsidian; Schatten nur rahmenlos, Outline dort erst ab 20px (`UI.SetFloatingLegibility`), `UI.Unsnap` auf Icons, randlose Ghost-Header-Buttons. **Expressway niemals mitliefern oder ins Repo legen.**

## WoW-Forever-16001-Sicherheit

- **Blizzard-UI-Quelle (nur lesen, nie ändern):** Nachbar-Mirror `../wow-ui-source` (`Gethe/wow-ui-source`, Branch `forever`; aktualisieren via `git -C ../wow-ui-source pull --ff-only` bzw. `../bin/hive-wow-ui-sync`). Bei Blizzard-APIs, Events, Templates und `C_Secrets`-Grenzen immer zuerst in `../wow-ui-source/Interface/AddOns/` (v. a. `Blizzard_APIDocumentationGenerated/`) nachschlagen statt zu raten.
- **Load-Time-Silence:** Keine Frames erstellen und keine Events registrieren, bevor `ADDON_LOADED` / `PLAYER_LOGIN` läuft (Ausnahme: der eine kleine Boot-Event-Frame in `Core.lua`).
- **Kein `CLEU` / Secret-frei:** Kein `COMBAT_LOG_EVENT_UNFILTERED`, keine unsicheren Secret-Reads im Kampf. Loot über `CHAT_MSG_LOOT` (inkl. `|cnIQ2:`-Links & `LOOT_ITEM_BONUS_ROLL_SELF`; `LOOT_ITEM_PUSHED_SELF` bei Händler/Post/Handel/Bank/AH gefiltert) + `CHAT_MSG_MONEY`, freie Taschenplätze über `C_Container`, Item-Metadaten über `C_Item` (async-sicher inkl. `ITEM_DATA_LOAD_RESULT`/`GET_ITEM_INFO_RECEIVED`), Instanzen char-getrennt über `PLAYER_ENTERING_WORLD`/`ZONE_CHANGED_NEW_AREA`/`ZONE_CHANGED`/`ZONE_CHANGED_INDOORS` + `PLAYER_REGEN_DISABLED`/`LOOT_READY`/`LOOT_OPENED`/`CHAT_MSG_MONEY`/`ENCOUNTER_END` + `CHAT_MSG_SYSTEM` (`INSTANCE_RESET_SUCCESS` / `INSTANCE_RESET_FAILED`).
- **Taint-freier Combat-Lockdown (`SecureActionButtonTemplate` & `ResetInstances()`):**
  - Secure-1-Klick-Buttons (Entzaubern, Öffnen, Kombinieren; alle über `DE.CreateSecureButton`) hängen als eigene `UIParent`-Overlays (niemals als Kind von `HIVEFarmHUD` oder `HIVEFarmWindow`!) mit `RegisterStateDriver("[combat] hide; show")` und werden streng außerhalb des Kampfes positioniert/bewaffnet. So lösen weder HUD-Click-Through noch ESC auf dem Fenster jemals `ADDON_ACTION_BLOCKED` aus.
  - `Disenchant.lua` prüft ausschließlich im laufenden Session-Loot gefallene grüne/blaue Ausrüstung (nie eigenes Vorab-Gear, nie Epics).
  - `ResetInstances()` nur direkt aus einem echten Button-Klick (`OnClick`) und strikt außerhalb des Kampfes, außerhalb der Instanz und als Gruppenleiter/Solo.
- **Preisquellen `pcall`-kapseln:** Externe Addons (`TSM_API`, `Auctionator.API.v1`, `NaowhForever.AuctionPrice`, `GoldwrightAPI`, `AuctionDB`, `AucAdvanced`, `AuxForeverAPI`/`aux`) immer geschützt aufrufen; bei Ausfall sauber bis `vendor` durchfallen.

## Prüfen & Client-Sync

- `./tests/run.sh` (Lua 5.1 + Forever-16001-Stub inkl. Combat-Lockdown-Prüfung)
- `./tools/lint.sh` (`luacheck` + Lua-5.1-Headroom ≤ 185 Slots / ≤ 52 Upvalues)
- `python3 -I tools/build_media.py` (Logo-Varianten `icon*.tga`, `header.tga`, 20 Vektor-Icons, 3 Shapes, 29 Zone-TGAs; statisches `wordmark.tga`)
- `./tools/preview/run.sh [outdir]` (Offline-PNG-Vorschau von HUD, Fenster, Tour, Toast & Händler-Button in 1x/1x-mip/2x; Ausgabe nur außerhalb des Repos) — bei UI-Änderungen ansehen
- `python3 -I tools/sync_client.py` (verlinkt `HIVEFarm/` in `_forever_/Interface/AddOns/HIVEFarm`)
- `AI-STATUS.md` bleibt lokal über `.git/info/exclude` und wird nie committet.
