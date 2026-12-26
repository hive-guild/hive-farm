# HIVE Farm

Gold per hour, loot value, run timer and the five-instance limit for **World of Warcraft: Forever** (1.60.1). Afterwards you see which dungeon or zone paid best.

[CurseForge](https://www.curseforge.com/wow/addons/hive-farm) · [Releases](https://github.com/hive-guild/hive-farm/releases/latest) · [Changelog](CHANGELOG.md) · [Report a bug](https://github.com/hive-guild/hive-farm/issues)

![The HIVE Farm HUD at 64g per hour with a session worth 52g 74s](.previews/01-gallery-farms-en.png)

## Install

- **CurseForge:** search for HIVE Farm.
- **WowUp:** search for HIVE Farm, or Get Addons → Install from URL → `https://github.com/hive-guild/hive-farm`
- **By hand:** unzip the [latest release](https://github.com/hive-guild/hive-farm/releases/latest) into `_forever_/Interface/AddOns`.

Restart WoW once, then press **Start** before your first pull.

## What it shows

- **Gold per hour:** looted coins and vendor value as safe gold, auction estimates marked with `*`.
- **Loot list:** one row per item, worth most first, with WoW's own tooltip.
- **Dungeon routes:** click a dungeon in Stats to compare your shortcuts and longer runs at five entries per hour.
- **Instance limit:** at 4/5, hover after a reset to compare how long you’d wait after each route.
- **Vendor button:** sells this session's loot after a preview. Older gear stays.

Prices come from TradeSkillMaster, Auctionator, NaowhForever, Goldwright, AuctionDB, Auctioneer, auxForever, BootyBayBroker or the vendor, in your order. Mail and auction house payouts aren't tracked. [Everything in detail](docs/guide.md)

## Commands

| Command | |
| --- | --- |
| `/hf` | Window |
| `/hf start` · `/hf pause` · `/hf new` | Session |
| `/hf swap` | Tile or micro bar |
| `/hf stats` | Compare farms |
| `/hf gold` | Gold you actually received |
| `/hf reset` | Reset instances |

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

[MIT](LICENSE), except for the fonts, the HIVE logo and Blizzard's artwork. My other addon: [HIVE Combat](https://github.com/hive-guild/hive-combat).
