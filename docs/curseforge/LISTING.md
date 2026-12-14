# CurseForge & WoWUp: Projektfelder & Release-Setup

Dieses Dokument bündelt die live gesetzten Projekt-Settings, die Dual-Rendering-Regeln (CurseForge Dark/Light + WoWUp) und die Galerie-/Release-Werkzeuge für **HIVE Farm** auf WoW Forever (`1.60.1`, Interface `16001`).

## 1. Live-Projektfelder (CurseForge Autorenportal)

| Feld | Wert |
| --- | --- |
| **Projekt-ID** | `1863739` (`## X-Curse-Project-ID: 1863739` in `HIVEFarm/HIVEFarm.toc`) |
| **URL-Slug** | `hive-farm` (`https://www.curseforge.com/wow/addons/hive-farm`) |
| **Projektname** | `HIVE Farm – Gold per Hour, Lockouts & Run Timer` |
| **Summary** (209 / 256 Z.) | `Honest gold per hour (GPH) for WoW Forever: counts only what you farm, tracks your 5/h lockouts, times your runs and shows which spot pays best. Works with TSM, Auctionator, NaowhForever, aux or vendor prices.` |
| **Hauptkategorie** | **Auction & Economy** |
| **Nebenkategorien** | **Bags & Inventory**, **Unit Frames > HUDs**, **Professions > Enchanting** |
| **Spielversion** | **World of Warcraft: Forever (`1.60.1`)** |
| **Lizenz** | **MIT License** (Name & Signet ausgenommen in `HIVEFarm/LICENSE.txt`, Schrift `Inter` unter SIL OFL 1.1 in `HIVEFarm/Media/Fonts/OFL.txt`) |
| **Third-Party Distribution** | **Allow distribution to 3rd party** (WoWUp-fähig) |
| **Kommentare** | **An** |
| **Avatar** | `docs/curseforge/art/avatar.png` (`https://media.forgecdn.net/avatars/2285/897/639324318200178566.png`) |
| **Beschreibung** | `docs/curseforge/description-draft.md` (`descriptionType: 1`, HTML, synchronisiert mit `docs/curseforge/vorschau.html` via `python3 -I tools/curseforge/sync_vorschau.py` und veröffentlicht via `node tools/curseforge/description.mjs`) |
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

## 3. Querverweise & Start-Hinweise

- **Gegenseitiger Querverweis:** Sowohl **HIVE Farm** (`description-draft.md`) als auch **HIVE Combat** (im Schwester-Repo HIVE Combat) tragen unten eine ruhige, einheitliche Obsidian-Karte mit direktem Link auf das jeweils andere Forever-Addon.
- **Nächster empfohlener Galerie-Feinschliff (optional):** Sobald du im Live-Client einen schönen ungeschönten Dungeon-Screenshot (z. B. Stratholme mit aktivem HUD) machst, kannst du ihn jederzeit als 4. Bild in `docs/curseforge/gallery.json` ergänzen.
