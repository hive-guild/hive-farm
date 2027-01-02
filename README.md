# HIVE Farm

Gold per hour, loot value, run timer and the 5/hour instance limit for **World of Warcraft: Forever**. Compare farming spots and dungeon routes.

[CurseForge](https://www.curseforge.com/wow/addons/hive-farm) · [Releases](https://github.com/hive-guild/hive-farm/releases/latest) · [Changelog](CHANGELOG.md) · [Report a bug](https://github.com/hive-guild/hive-farm/issues)

![HIVE Farm HUD listing loot by value beside an item tooltip](.previews/01-gallery-loot-en.png)

## Install

- **CurseForge:** search for HIVE Farm.
- **WowUp:** search for HIVE Farm, or Get Addons → Install from URL → `https://github.com/hive-guild/hive-farm`
- **By hand:** unzip the [latest release](https://github.com/hive-guild/hive-farm/releases/latest) into `_forever_/Interface/AddOns`.

Restart WoW once, then press **Start** before your first pull. HIVE Farm follows your game language (English, Deutsch, 한국어).

## What it shows

- **Gold per hour:** looted coins and vendor value as safe gold, auction estimates marked with `*`.
- **Loot list:** one row per item, worth most first, with WoW's own tooltip.
- **Dungeon routes:** click a dungeon in Stats to compare your shortcuts and longer runs at five entries per hour.
- **Instance limit:** account-wide 5/hour counter with one-click reset and wait countdown at 5/5.
- **Rare mobs:** silver dragon alert for nearby rares in dungeons, raids and the open world, with click-to-target outside combat.
- **Bag actions & vendor:** one-click disenchant and clam opening in the HUD, plus 12-stack vendor previews (includes grey items already in your bags).

Works with vendor prices alone, or reads TradeSkillMaster, Auctionator, BootyBayBroker and five more auction addons. Mail and AH payouts aren't tracked. [Everything in detail](docs/guide.md)

## Commands

| Command | |
| --- | --- |
| `/hf` | Window |
| `/hf start` · `/hf pause` · `/hf new` | Session |
| `/hf swap` | Tile or micro bar |
| `/hf stats` | Compare farms |
| `/hf gold` | Gold you actually received |
| `/hf reset` | Show the Reset button |

## Development

The addon is plain Lua in `HIVEFarm/` and needs no build step or library.

```sh
sh tests/run.sh                 # Lua 5.1 tests against a small stand-in for the client
sh tools/lint.sh                # luacheck, Lua 5.1 limits, wowlua_ls
python3 -I tools/package.py     # dist/HIVEFarm-<version>.zip
```

`tools/build_fonts.py` builds the fonts from `tools/fonts`.

## How it's made

Most of the code is written with AI tools. I decide what goes in and what stays out.

[MIT](LICENSE), except for the fonts, the HIVE logo and Blizzard's artwork. See also [HIVE Combat](https://github.com/hive-guild/hive-combat).

Both HIVE addons are free. If you’d like to say thanks, you can [buy me a coffee](https://ko-fi.com/hiveaddons).
