# CurseForge & WoWUp: Projektfelder & Release-Setup

Dieses Dokument bündelt die Projekt-Settings, die Dual-Rendering-Regeln (CurseForge Dark/Light + WoWUp), die Galerie-/Release-Werkzeuge sowie die manuellen Sichtbarkeits-Schritte für **HIVE Farm** auf WoW Forever (`1.60.1`, Interface `16001`).

## 1. Projektfelder (CurseForge Autorenportal)

> **Warum Titel, Summary und Kategorien für 0.9.7 angepasst werden:** CurseForge indexiert in der Suche ausschließlich **Projektname + Summary** mit `UND`-Logik (die Beschreibung fließt nicht in die Suche ein). Die neue Kombination hält das klare Versprechen („The dungeon farming HUD for WoW Forever“) vorne und deckt alle fehlenden Suchbegriffe natürlich ab (`dungeon`, `farming`, `gold per hour`, `GPH`, `loot`, `tracker`, `5/h`, `instance`, `lockouts`, `reset`, `run timer`, `disenchant`, `vendor`, `TSM`, `Auctionator`, `NaowhForever`, `Goldwright`, `auxForever`). Bei den Kategorien ersetzt `Boss Encounters` das unpassende `Unit Frames > HUDs` (wie bei Nova Instance Tracker / Dungeon Routes).

| Feld | Wert |
| --- | --- |
| **Projekt-ID** | `1863739` (`## X-Curse-Project-ID: 1863739` in `HIVEFarm/HIVEFarm.toc`) |
| **URL-Slug** | `hive-farm` (`https://www.curseforge.com/wow/addons/hive-farm`) |
| **Projektname** (58 Z.) | `HIVE Farm – Gold per Hour, Loot & Instance Lockout Tracker` |
| **Summary** (236 / 256 Z.) | `The dungeon farming HUD for WoW Forever: honest gold per hour (GPH), loot tracker, 5/h instance lockouts, run timer, 1-click reset and disenchant. Works with TSM, Auctionator, NaowhForever, Goldwright, auxForever or vendor prices alone.` |
| **Hauptkategorie** | **Auction & Economy** |
| **Nebenkategorien** | **Bags & Inventory**, **Boss Encounters**, **Professions > Enchanting** *(ersetzt `Unit Frames > HUDs`; alternativ `Miscellaneous`)* |
| **Spielversion** | **World of Warcraft: Forever (`1.60.1`)** |
| **Lizenz** | **MIT License** (Name & Signet ausgenommen in `HIVEFarm/LICENSE.txt`, Schrift `Inter` unter SIL OFL 1.1 in `HIVEFarm/Media/Fonts/OFL.txt`) |
| **Third-Party Distribution** | **Allow distribution to 3rd party** (WoWUp-fähig) |
| **Kommentare** | **An** |
| **Avatar** | `docs/curseforge/art/avatar.png` (`https://media.forgecdn.net/avatars/2285/897/639324318200178566.png`) |
| **Beschreibung** | `docs/curseforge/description-draft.md` (`descriptionType: 1`, HTML, synchronisiert mit `docs/curseforge/vorschau.html` via `python3 -I tools/curseforge/sync_vorschau.py` und veröffentlicht via `node tools/curseforge/description.mjs`) |
| **Eingebettetes Bild** | `showcase-overview-en.png` (aktuell live unter `https://media.forgecdn.net/attachments/2374/565/showcase-overview-en-png.png`; **wichtig:** nach einem neuen 0.9.7-Upload via `gallery.mjs` die neue Attachment-URL in `description-draft.md` eintragen, `sync_vorschau.py` laufen lassen und erst danach `description.mjs` pushen!) |
| **Galerie** | `docs/curseforge/gallery.json` + `docs/curseforge/art/*.png` (gebaut mit `python3 -I tools/curseforge/build_showcase.py`, veröffentlicht via `node tools/curseforge/gallery.mjs`) |
| **Paket & Release** | `python3 -I tools/package.py` & `python3 -I tools/release.py <Version>` (mit `--dry-run` vorab lokal prüfbar) |

## 2. Live-verifizierte Dual-Rendering-Regeln (CurseForge + WoWUp + Dark/Light)

`tools/curseforge/sync_vorschau.py` prüft diese Regeln automatisch mit (`--check`):

- **Live erhaltene CurseForge-CSS-Allowlist (13 Properties):** `background-color`, `border`, `border-radius`, `color`, `display`, `flex`, `flex-wrap`, `font-size`, `font-weight`, `gap`, `line-height`, `text-align`, `width`. Alles andere (`padding`, `margin*`, `max-width`, `min-width`, `height`, `border-top`) wird beim `PUT` serverseitig gestript.
- **Keine `<table>`-Layout-Karten:** WoWUp stript `style="..."`, zieht helle Rahmen um Tabellen und schrumpft sie auf Inhaltsbreite. Stattdessen Flex-Karten mit `display:flex;flex-wrap:wrap;gap:12px` und `flex:1 1 260px`.
- **Symmetrischer Karten-Innenabstand ohne `padding`/`margin`:** `<span style="display:block;border:14px solid #12161c;border-radius:7px">` innerhalb einer `<p>`-Karte; Titel über `<strong style="font-size:15px;line-height:1.8;color:#eef1f6">...</strong><br/>`. Fällt in WoWUp sauber auf normale `<p>`-Absätze zurück.
- **Trennlinien:** `<hr style="border:1px solid #2b3240"/>` (flache Linie auf CurseForge, natives `<hr>` in WoWUp).
- **Keine `width`/`height`-HTML-Attribute an Vollbild-`<img>`:** Verhindert Stauchung oder Überlauf in WoWUp nach dem Style-Strip.
- **Kein hartcodiertes `color` auf freiem Text ohne dunklen Hintergrund:** Intro & Footer erben die Theme-Textfarbe (Dark & Light lesbar).
- **Keine `&nbsp;`-Abstandshalter, Fake-Pillen oder Gedankenstriche (`—`/`–`) im Beschreibungstext (`description-draft.md`).**

## 3. Querverweise & Galerie-Hinweis

- **Gegenseitiger Querverweis:** Sowohl **HIVE Farm** (`description-draft.md`) als auch **HIVE Combat** (im Schwester-Repo HIVE Combat) tragen unten eine ruhige, einheitliche Obsidian-Karte mit direktem Link auf das jeweils andere Forever-Addon.
- **Echter Ingame-Screenshot (starker Vertrauensanker):** Sobald im Live-Client ein ruhiger, ungeschönter Dungeon-Screenshot (z. B. Stratholme oder Maraudon mit aktivem HIVE Farm HUD & laufendem Run-Timer) vorliegt, als **1. oder 4. Bild** in `docs/curseforge/gallery.json` aufnehmen.

## 4. Manuelle Sichtbarkeits-Schritte (nur mit Freigabe)

Alle folgenden Schritte verändern externe Seiten oder schicken Nachrichten an Dritte — deshalb immer erst nach ausdrücklicher Freigabe ausführen.

### 4.1 Checkliste für den Live-Portal-Sync (CurseForge)

1. **Autorenportal -> Project Details (`authors.curseforge.com/#/projects/1863739`):**
   - **Project Name** setzen auf: `HIVE Farm – Gold per Hour, Loot & Instance Lockout Tracker`
   - **Summary** setzen auf: `The dungeon farming HUD for WoW Forever: honest gold per hour (GPH), loot tracker, 5/h instance lockouts, run timer, 1-click reset and disenchant. Works with TSM, Auctionator, NaowhForever, Goldwright, auxForever or vendor prices alone.`
   - **Categories** prüfen/setzen: Hauptkategorie `Auction & Economy`; Nebenkategorien `Bags & Inventory`, `Boss Encounters`, `Professions > Enchanting` (`Unit Frames > HUDs` entfernen).
   - **Source / Issues-Links** eintragen, sobald das GitHub-Repo öffentlich steht (stärkt Vertrauen & WoWUp-Metadaten).
2. **Galerie aktualisieren (0.9.7-Renderbilder):**
   - `gallery-prices-hud-en.png` ist bereits auf `0.9.7` (alle 7 Preisquellen inkl. NaowhForever & Goldwright). Für `showcase-overview-en.png` und `gallery-session-en.png` (mit 1:1-Blizzard-Icons) einmal `HIVEFARM_ICON_CACHE=<icon-dir> ./tools/preview/run.sh /tmp/hivefarm-preview enUS && python3 -I tools/curseforge/build_showcase.py /tmp/hivefarm-preview` laufen lassen (optional echten Ingame-Screenshot als 1. oder 4. Bild ergänzen).
   - `node tools/curseforge/gallery.mjs` ausführen und die neue Attachment-ID von `showcase-overview-en-png.png` notieren.
   - Neue Attachment-URL in `docs/curseforge/description-draft.md` einsetzen, `python3 -I tools/curseforge/sync_vorschau.py` laufen lassen.
3. **Beschreibung live synchronisieren:**
   - `python3 -I tools/curseforge/sync_vorschau.py --check`
   - `node tools/curseforge/description.mjs` (und mit `--check` gegenprüfen).

### 4.2 Crosslink-Baustein für `HIVE Guild Tools` & `hive-guild.de`

**Kurzbaustein für CurseForge (`HIVE Guild Tools` Beschreibung, EN, ohne Gedankenstriche):**

```html
<p style="background-color:#12161c;border:1px solid #222936;border-radius:8px;font-size:13px;line-height:1.55;color:#c3cad6"><span style="display:block;border:14px solid #12161c;border-radius:7px"><strong style="color:#eef1f6">More for WoW Forever:</strong> Track dungeon gold per hour, 5/h instance lockouts, run times and one-click disenchant with <strong><a href="https://www.curseforge.com/wow/addons/hive-farm" target="_blank">HIVE Farm →</a></strong>, or pair it with our lean proc and class HUD <strong><a href="https://www.curseforge.com/wow/addons/hive-combat" target="_blank">HIVE Combat →</a></strong>.</span></p>
```

**Kurzbaustein für `hive-guild.de` (DE):**

> **Unsere Addons für WoW Forever (1.60.1):**
> - **HIVE Farm** – Gold pro Stunde, 5/Std.-Instanz-Lockouts, Run-Timer mit Bestzeiten & 1-Klick-Entzaubern ([CurseForge](https://www.curseforge.com/wow/addons/hive-farm))
> - **HIVE Combat** – Ruhiges Kampf-HUD mit Proc-Karten, Klassen-Kacheln & Consumable-Leiste ([CurseForge](https://www.curseforge.com/wow/addons/hive-combat))
> - **HIVE Guild Tools** – Alles rund um unsere Gilde auf WoW Forever

### 4.3 Textentwurf für `wowforeveraddons.com` (lokaler Entwurf, NICHT abgeschickt)

> **Subject / Submission Note:** HIVE Addon Suite for WoW Forever (1.60.1) – HIVE Farm, HIVE Combat & HIVE Guild Tools
>
> Hi there,
>
> we maintain three lightweight, standalone addons built specifically for **World of Warcraft: Forever (1.60.1 / Interface 16001)** and would love to have them listed (and update the existing HIVE Combat entry):
>
> - **HIVE Farm** (`https://www.curseforge.com/wow/addons/hive-farm`): Dungeon farming HUD with honest gold per hour (GPH), 5/h instance lockouts, run timer with personal bests and recent runs, 1-click reset, 1-click disenchant, and price support for TSM, Auctionator, NaowhForever, Goldwright, Auctioneer and auxForever (EN/DE).
> - **HIVE Combat** (`https://www.curseforge.com/wow/addons/hive-combat`): Clean combat HUD with proc cards, lean class tiles for all nine classes, and a Consumable Bar (EN/DE).
> - **HIVE Guild Tools** *(add CurseForge URL before sending)*: Lean guild toolkit for WoW Forever (EN/DE).
>
> All three run without `COMBAT_LOG_EVENT_UNFILTERED`, are tested on Forever 1.60.1, and are available on CurseForge and WoWUp. Happy to share screenshots or details if needed.
>
> Best,
> flyleaf_ / HIVE
