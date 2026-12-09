# CurseForge & WoWUp: Projektfelder & Launch-Vorbereitung (Entwurf, noch nicht veröffentlicht)

Dieses Dokument bündelt alle empfohlenen Projekt-Settings, Dual-Rendering-Regeln (CurseForge + WoWUp) und den realistischen Start-Plan für **HIVE Farm** auf WoW Forever (`1.60.1`, Interface `16001`).

## 1. Projektfelder (CurseForge Autorenportal)

| Feld | Empfehlung | Warum so? |
| --- | --- | --- |
| **Projektname** | `HIVE Farm – Gold per Hour, Lockouts & Run Timer` | Klare HIVE-Linie (analog zu `HIVE Combat – Class HUD, Procs & Consumables`) plus genau die Suchbegriffe, nach denen WoW-Forever-Spieler tippen. |
| **URL-Slug** | `hive-farm` (`https://www.curseforge.com/wow/addons/hive-farm`) | Kurz, sauber, einheitlich neben `hive-combat` und `hive-guild-tools`. |
| **Summary** (max. 256 Zeichen) | `Honest gold per hour (GPH) for WoW Forever: counts only what you farm, tracks your 5/h lockouts, times your runs and shows which spot pays best. Works with TSM, Auctionator, aux or vendor prices.` *(195 Zeichen)* | Die ersten ~90 Zeichen sind in den Suchkarten der CurseForge-App direkt sichtbar. Sitzt sofort auf den Kernbegriffen ohne Tag-Salat. |
| **Hauptkategorie** | **Auction & Economy** | Zentrale Heimat für Gold- und Farm-Tracker. |
| **Nebenkategorien** (3 fokussierte Slots) | 1. **Loot**<br>2. **Bags & Inventory**<br>3. **Unit Frames > HUDs** | Klar und treffend ohne Verwässerung (`Professions` bewusst weggelassen, weil ein Entzaubern-Button kein Berufs-Addon macht). |
| **Spielversion** | **World of Warcraft: Forever (`1.60.1`)** | Kleiner, übersichtlicher Katalog — deutlich schneller sichtbar als in Retail/Classic Era. |
| **Release-Typ** | **Release** (nicht nur Beta/Alpha) | Projekte ohne `Release`-Datei blendet die CurseForge-App für Standard-Nutzer oft aus. |
| **Start-Version** | `0.9.0` (oder `1.0.0` erst nach echtem Abend-Test im Live-Client) | Ein ehrliches `0.9.0` als `Release` ist sicherer als ein `1.0.0`, falls am ersten Abend doch noch ein Live-Detail auftaucht. |
| **Lizenz** | **MIT** (inkl. Marken-Ausnahme für Name & Signet in `LICENSE`, Schrift `Inter` unter SIL OFL 1.1) | Identisch zu HIVE Combat. |
| **Third-Party Distribution** | **An (erlaubt)** | Pflicht für Sichtbarkeit und Updates über **WoWUp**. |
| **Kommentare** | **An** | Schnelle, freundliche Antworten auf die ersten Spieler-Kommentare schaffen sofort Vertrauen. |
| **Avatar** | `docs/curseforge/art/avatar.png` (400×400 vollflächiges Quadrat auf `#0b0d11`, ohne transparente Ecken) | CurseForge rundet Avatare selbst ab; vollflächige Ecken verhindern helle Blitz-Ecken in Listen. |
| **Beschreibung** | `docs/curseforge/description-draft.md` (`descriptionType: 1`, HTML, lokal doppelt geprüft in `docs/curseforge/vorschau.html` via `python3 -I tools/curseforge/sync_vorschau.py`) | Vor dem Live-Setzen `art/showcase-overview-en.png` durch die hochgeladene `media.forgecdn.net`-URL ersetzen. |
| **Quelltext-Link** | Leer lassen, solange `hive-guild/hive-farm` privat bleibt | Wie bei HIVE Combat. |

## 2. Dual-Rendering-Regeln (CurseForge + WoWUp + Light/Dark)

> **Live-Erkenntnis vom 09.12.2026 (gemessen gegen CurseForge-Projekte `1796230` HIVE Combat & `1746639` HIVE Guild Tools):**
> CurseForges serverseitiger HTML-Sanitizer stript live **nicht nur `padding` und `border-top`, sondern auch `margin`, `margin-top`/`-bottom`/`-left`/`-right`, `max-width` und `height`**.
> `docs/curseforge/description-draft.md` und `tools/curseforge/sync_vorschau.py` in HIVE Farm liegen aktuell noch auf dem älteren `margin:14px 16px`-/`height:1px`-Stand — bitte vor dem ersten CurseForge-Upload auf die untenstehenden live verifizierten Regeln umstellen (Referenz: `../Combat/docs/curseforge/description-draft.md` & `../Combat/tools/curseforge/sync_vorschau.py`).

- **Live erhaltene CurseForge-CSS-Allowlist (15 Properties):** `align-items`, `background-color`, `border`, `border-radius`, `color`, `display`, `flex`, `flex-wrap`, `font-size`, `font-weight`, `gap`, `line-height`, `min-width`, `text-align`, `width`. Alles andere (`padding`, `margin*`, `max-width`, `height`, `border-top`) wird beim `PUT` still entfernt.
- **Keine `<table>`-Layout-Karten:** WoWUp stript `style="..."`, zieht helle Rahmen um Tabellen und schrumpft sie auf Inhaltsbreite. Stattdessen Flex-Karten mit `display:flex;flex-wrap:wrap;gap:12px` und `flex:1 1 300px`.
- **Echter Karten-Innenabstand ohne `padding`/`margin`:** Da sowohl `padding` als auch `margin` live gestript werden (und `<h3>` auf `curseforge.com` fest `margin: 0 0 24px` erzwingt), liefert `<span style="display:block;border:14px solid #12161c;border-radius:7px">` innerhalb einer `<p>`-Karte symmetrische 14 px Innenabstand auf allen vier Seiten; Titel über `<strong style="font-size:15px;line-height:1.8;color:#eef1f6">...</strong><br/>`. In WoWUp fällt das sauber auf normale `<p>`-Absätze mit `<strong>Titel</strong><br/>Text` zurück.
- **Trennlinien (`<hr>`):** `<hr style="border:0;height:1px;..."/>` wird live zu `height:0` (unsichtbar), ein nacktes `<hr/>` zu einer 3D-Inset-Doppellinie. Stattdessen `<hr style="border:1px solid #2b3240"/>` verwenden (flache Linie auf CurseForge, natives `<hr>` in WoWUp).
- **Echte `curseforge.com`-Stylesheet-Defaults im Mock abbilden:** `h2`/`h3` haben `margin: 0 0 24px`, `p` hat `margin: 0 0 16px`, `hr` hat `margin: 0 0 12px`, `img` hat nativ `max-width: 100%` (daher feste Desktop-Breiten per `width:...px` statt `max-width`), `code` hat nativ `padding: 2px 4px` (innerhalb dunkler Karten explizit mit `color:#eef1f6;background-color:#202733;border:1px solid #354052;border-radius:3px` stylen, damit auch CurseForge Light Mode lesbar bleibt).
- **Keine `width`/`height`-HTML-Attribute an Vollbild-`<img>`:** Verhindert Stauchung oder Überlauf in WoWUp nach dem Style-Strip; `height:auto` entfällt im Inline-Style (wird von CurseForge gestript und ist nativ bereits aktiv).
- **Kein hartcodiertes Hellgrau auf freiem Text ohne Hintergrund:** Intro und Footer erben die Theme-Textfarbe (lesbar im CurseForge Dark- und Light-Mode sowie in WoWUp).
- **Keine `&nbsp;`-Abstandshalter, Fake-Pillen oder 22×22-Inline-Icons neben Text:** Verhindert Leerzeilen und umbrochene Mini-Icons in WoWUp (`img { display: block }`).

## 3. Vor dem ersten öffentlichen Upload

- **Beschreibung & Validator vor dem ersten Upload nachziehen:** `docs/curseforge/description-draft.md` und `tools/curseforge/sync_vorschau.py` auf die oben dokumentierten live verifizierten CurseForge-Properties umstellen (`border:14px solid #12161c` statt `margin:14px 16px`, `<hr style="border:1px solid #2b3240"/>` statt `border:0;height:1px`, kein `height:auto`/`margin*` im Inline-Style, reale `curseforge.com`-CSS-Regeln im Mock; Referenz: `../Combat/docs/curseforge/description-draft.md` & `../Combat/tools/curseforge/sync_vorschau.py`).
- **Version in `HIVEFarm.toc` & `Core.lua`** auf `0.9.0` (oder nach Live-Abendtest `1.0.0`) anheben und danach `showcase-overview-en.png` einmal frisch bauen (`HIVEFARM_ICON_CACHE=... ./tools/preview/run.sh /tmp/hf-prev enUS && python3 -I tools/curseforge/build_showcase.py /tmp/hf-prev`), damit auch im Fenster-Footer die Release-Version steht.
- **`## X-Curse-Project-ID:`** nach dem Anlegen in `HIVEFarm.toc` eintragen.
- **Paket-ZIP:** Nur den Ordner `HIVEFarm/` im ZIP (z. B. `HIVEFarm-0.9.0.zip`), ohne `docs/`, `tests/`, `tools/` oder `AI-STATUS.md`.
- **Statische Galerie (4–5 Bilder, kein GIF):**
  1. **Echter Ingame-Screenshot** (z. B. live in Stratholme mit Compact HUD) oder `showcase-overview-en.png` auf Platz 1 und das andere direkt auf Platz 2 — ein ungeschönter Ingame-Shot schafft sofort Vertrauen.
  2. Hauptfenster `Session`-Tab mit echtem Loot & Lockouts.
  3. Hauptfenster `Stats`-Tab (Spot-Vergleich).
  4. Händlerfenster mit 1-Klick-Verkaufsknopf + `Prices`-Tab.

## 4. Realistischer Start- & Traction-Plan

1. **Gilden-Launch + eingebauter Gruppen-Effekt:** Kurzer, lockerer Post in eurem Gilden-Discord. Der Reset-Sync in 5er-Farmgruppen (funktioniert, sobald mehrere das Addon haben) ist der natürlichste Grund, es beim gemeinsamen Farmen weiterzugeben.
2. **Erste 48 Stunden aktiv bleiben:** Release auf einen Abend legen, an dem du kurz auf die ersten Kommentare und Discord-Rückmeldungen reagieren kannst. Menschliche, schnelle Antworten wirken stärker als jeder Portal-Trick.
3. **Changelog wie für Menschen schreiben:** In WoWUp ist der Changelog oft das Erste, was Nutzer bei Updates lesen — kurz, warm, ohne Gedankenstrich-Rauschen. Updates nur bei echten Fixes/Verbesserungen schieben (kein künstliches Wochen-Spamming).
4. **WoW-Forever-Discord (1 Bild, ehrlicher Ton):** Einmal ruhig im passenden Addon-Kanal vorstellen mit einem scharfen Bild statt Werbetext.
5. **Wago Addons prüfen (optional):** Vorab kurz im Wago-Developer-Dashboard prüfen, ob `WoW Forever 1.60.1` dort direkt als Upload-Ziel wählbar ist. Nur mitnehmen, wenn der doppelte Upload-Aufwand gering bleibt (oder automatisiert).
6. **Dezenter Einzeiler bei HIVE Combat:** Unten im HIVE-Combat-Listing optional ein ruhiger Querverweis (*„Also for WoW Forever: HIVE Farm“*) — kein riesiger Hebel, aber kostenlos und sauber.
