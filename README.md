# HIVE Farm

Gold per hour, loot value, dungeon run times, and 5/hour instance lockouts for **World of Warcraft: Forever** (1.60.1, Interface `16001`). Track unsold loot estimates separately from the gold you actually receive, and open `/hf stats` to compare farming spots using your recent median run value and personal bests.

[Download on CurseForge](https://www.curseforge.com/wow/addons/hive-farm) · [GitHub Releases](https://github.com/hive-guild/hive-farm/releases/latest) · [Changelog](CHANGELOG.md) · [License](LICENSE)

**Using WowUp?** Open [Get Addons → Install from URL](https://wowup.io/guide/get-addons/overview), paste `https://github.com/hive-guild/hive-farm`, and pick your WoW Forever installation. Check your loaded version in game with `/hf status`.

![Know what your farming pays: the HIVE Farm HUD at 64g per hour with a session worth 52g 74s](docs/curseforge/art/gallery-farms-en.png)

[Compare farms](docs/curseforge/art/showcase-overview-en.png) · [Past sessions](docs/curseforge/art/gallery-sessions-en.png) · [Item price rules](docs/curseforge/art/gallery-item-rules-en.png) · [Vendor preview](docs/curseforge/art/gallery-session-en.png) · [Zul'Farrak swords](docs/curseforge/art/gallery-sulthraze-en.png) · [Run timer & lockouts](docs/curseforge/art/gallery-timer-en.png) · [Switch layouts](docs/curseforge/art/gallery-hud-en.png) · [Price settings](docs/curseforge/art/gallery-prices-hud-en.png)

*All screenshots use sample data. In-game menus and tooltips support English and German (`deDE`).*

## Getting started

> **Updating to 1.5.0?** Restart WoW once. A `/reload` isn't enough, because there is a new file. Confirm your version with `/hf status`.

1. **Start your session:** Press **Start** or type `/hf start` before your first pull. The dungeon timer starts automatically at the portal, while loot tracking only runs after you start a session. If you'd rather not think about it, turn on **HUD → Start in instances** (off by default). HIVE Farm waits until at least 60 seconds have passed before projecting gold per hour.
2. **Keep farming across reloads:** Active sessions survive `/reload`, logouts, and quick character swaps. Click **New** then **Sure?** when you want a fresh session; your best times and lifetime stats stay untouched. Press it in the middle of a dungeon and the new session counts right away. If you had paused yourself, it waits for **Start**, unless **Start in instances** is on. When you leave an instance, the session pauses and goes on by itself in the next one. It also pauses while you rest or go AFK. To count the time in between, turn off **HUD → Pause by itself**.
3. **Pick your layout:** Use the arrows next to the gear icon (or `/hf swap`) to switch between the compact tile and the micro bar. Both layouts work with or without a background (frameless mode). Click the gear icon or type `/hf` to open the main window.
4. **Read your loot at a glance:** The compact tile lists your loot with one row per item, the count next to its name and the value of all of them on the right. Click the icon next to **Loot** to switch between most valuable and newest first. A new drop shimmers for a few seconds, and the number at the top right adds up what the list doesn't show. Point at an item for WoW's own tooltip with the value and its price source under it, and hold **Shift** to compare it with your gear. Turn the list off under **HUD → Loot list**.
5. **Put it in your data bar:** Any bar that shows LibDataBroker plugins can show your gold per hour, for example XIV Databar Continued or EllesmereUI. Pick **HIVE Farm** in the bar's own settings (in XIV Databar, turn on the **DataBrokers** module and then HIVE Farm in it, both start out switched off). It has the same tooltip and clicks as the minimap button and works with the HUD hidden.
6. **Set an optional goal:** Click the gold figure on the micro bar or type `/hf goal 150`. The compact tile shows how long it will take at your current rate. Use `/hf goal` to check your target and `/hf goal 0` to turn it off.

## Loot value, received gold & stats

- **Safe gold vs. estimates:** Hover over the gold figure to see the split, or keep it in the compact tile with **HUD → Earnings split**. **Safe** covers looted coins and items valued at vendor prices (some of those items may still sit in your bags). In the compact tile, repairs and consumables are already taken off this part. An asterisk (`*`) marks auction or disenchant estimates. Missing prices fill in automatically once your price source has data, and vendor prices work on their own without any auction addon.
- **Optional costs:** Deducting self-paid repairs and consumables is optional. When enabled, a run that costs more than it yields shows as a negative net value. Self-paid repairs still count during an automatic pause in town or outside an instance.
- **Gold actually received (`/hf gold`):** Hover over **Received** in the **Session** tab or type `/hf gold` for the breakdown down to the last copper. Selling a session drop at a vendor moves its value from pending loot to **Received**, so it only counts once.
  - Only looted coins and confirmed vendor sales of this session's drops count (even if a drop was hidden by your minimum quality filter). Older grey items, mail, and auction house payouts stay out.
  - Manual vendor sales require a matching stack, buyback entry, and payment. If the match is unclear, the loot value stays pending.
  - **Received** shows gross income before expenses. Buying an item back leaves the original sale receipt untouched.
- **Runs and spot comparison (`/hf stats`):** Leaving a dungeon shows a brief recap of that run, and **Session → Recent** keeps your last 20 runs. In **Stats**, once you finish at least three complete runs of a dungeon, HIVE Farm shows the **Typical run** median of your last three to five complete runs so one lucky drop does not skew the spot. Hover over a dungeon to inspect the individual values (newest first) and range. Re-entering the same known dungeon copy continues that run instead of counting as a second full run.

- **Past sessions (Stats → Sessions):** When you press **New**, the finished session joins this list with its main spot, time, gold received and gold per hour. The last 30 stay there. Shift-click one to share it, right-click twice to remove it. Clearing the list leaves your spot stats untouched, and loot keeps the price it had when the session ended.

## Instance lockouts (5/hour) & group resets

- **Local 5/h counter:** Each new instance counts as soon as you enter and shows **Inside** while you are in the dungeon. After you leave or log out inside, the visit stays on the counter for one hour. Re-entering the same known copy uses the same slot, and resetting an instance never frees a slot. Characters without HIVE Farm will not show up in the local count, and WoW always has the final say on entry.
- **At 5/5:** The compact tile shows the estimated countdown to the next free slot, and the micro bar shows **5/5**.
- **Resetting on an alt:** If your farm character logged out inside a dungeon, logging back in after a group reset uses another entry. At **4/5**, the local count still has room. At **5/5**, HIVE Farm warns in chat and on the **Reset** button and blocks a normal click, since your farmer could end up at their hearthstone location. **Shift-click** overrides the warning, and WoW's own reset menu remains available.
- **Group reset detection:** A confirmed group reset starts a new run on your next entry, even if you stepped through the portal before logging out. Swapping characters or disconnecting alone does not start a new run. If someone resets while no character running HIVE Farm sees the confirmation message, the addon cannot reliably detect the new copy on login.
- **Entry denied:** Appears when WoW rejects an instance entry. Because the client does not report the exact wait time, this warning stays visible even if a local timer expires, after a reset, or across reloads. It clears once you record activity in a new instance or one hour after the denial (this is not a fresh one-hour lockout). Outside an instance, you can still **Shift-click** to try a reset.

## Prices, runes & Zul'Farrak swords

- **Price source order:** Under **Prices**, drag **TradeSkillMaster**, **Auctionator**, **NaowhForever**, **Goldwright**, **AuctionDB (AHDB)**, **Auctioneer**, **auxForever**, and the **Vendor sell price** fallback into your preferred order. The first available price wins. Price addons you don't have share one line below the list. With TradeSkillMaster installed you can pick `DBMinBuyout`, `DBMarket`, `DBRegionSaleAvg`, or `AHDBMinBuyout`.
- **Per-item price rules (right-click & `/hf price`):** Right-click any item in the **Session** loot list or compact HUD loot list to switch it between **Automatic**, **Market value (AH)**, **Vendor price**, or a **Custom price** (`2g 50s`, `1.5`, `50s`, or click **0g** to ignore clams and containers you open instead of selling).
  - **Vendor price** updates your session and gold per hour without authorizing automatic vendor sales or disenchanting. Turn on **Also offer at merchant** inside the same menu (or Shift-click a row) only when you want the vendor button to sell that item for you.
  - **Market value** and **Custom price** rules persist across sessions, keep the item protected at the merchant and from low-bag junk deletion, and apply exact custom copper with no 5% auction cut (counted as an estimate when above `0g`).
  - Open **Prices → Item rules** to review, edit, or clear every saved rule, drag an item straight from your bags onto the drop bar to price it before your first pull, or run `/hf price [Item] auto | ah | vendor | sell | 2g50s | 0`.
- **Auction and disenchant margin:** **Prices → Minimum profit for auctions and disenchanting** controls both checks together. Fresh installs start at **5%**, while updates keep your previous disenchant margin (including 0%). Hover any percentage button to see an example using your current fee setting.
  - When the 5% auction cut is enabled, it comes off both the item's auction price and the estimated disenchant material value once before comparing. Vendor value has no fee.
  - For example, with a 1g vendor value and a 5% minimum profit, an auction must clear at least 1g 05s after fees. A 1g 10s listing only nets 1g 04s 50c after the 5% cut, so it stays at vendor value.
  - If an auction beats the vendor price, disenchanting has to beat the auction proceeds by the same margin; otherwise it compares against vendor. At 0%, a single copper more is enough. The **20g** threshold only controls the valuable-drop alert.
  - For normal tradeable gear, **Session** shows the sale value while the HUD disenchant button shows the extra gain. You can also count material value directly for soulbound gear, or lower session estimates for slow-selling BoEs (vendor and disenchant checks still use the full auction value after fees).
- **Demonic Runes at the Dark Rune price (Prices → Item rules):** Off by default. When enabled, soulbound Demonic Runes count at the full Dark Rune auction buy price (when available) with no 5% seller cut, since you save yourself buying one. They still count even when your minimum stats quality is set higher.
- **Zul'Farrak swords (Sul'thraze):** If both **Sang'thraze** and **Jang'thraze** drop in the same session, combining pays more, and your character can equip swords, the HUD shows a two-step button. Click **Equip sword** to equip Jang'thraze, wait for the 30-second cooldown, then click the emerald **Combine** button to consume both swords and forge **Sul'thraze the Lasher** — your previous weapon is automatically re-equipped right afterwards, and the freshly forged Sul'thraze is included in the vendor sell offer (while all other epics stay protected). Right-click skips the prompt; while it is active, the vendor button holds both swords back. It also keeps holding them after you press **New**, as long as combining pays more.

## Vendor button & HUD actions

<details>
<summary>Vendor selling, review lists & per-item rules</summary>

- **Safe batches of 12:** Hover over the vendor sell button to preview the next batch (up to 12 stacks), its value, and why other drops are held back. **Grey items already in your bags are included** and sell first, followed by eligible drops from lowest to highest stack value so pricier gear stays in buyback longer. Click again for remaining stacks; the sold counter updates once the stacks leave your bags.
- **What stays protected:** The offer checks the reagent bag too and keeps tracking clean stack merges from bag sorting. Older gear, stacks mixed with pre-existing items, quest items, epics, saved equipment sets, and skipped disenchants stay out of the normal offer.
- **Multi-character safety:** When you have identical gear pieces, the tooltip shows which character looted them. Starting **New** on an alt re-checks the farmer's queued items at the farmer's next vendor visit. Manual selections only apply to the current vendor visit, so review them before pressing **New**.
- **Review soulbound gear:** If an older session lost track of a soulbound drop, this list offers possible matches from your instance runs. Check every piece carefully, because older gear can look identical. Nothing is preselected; **Add to sale** adds your picks to the preview for this visit, and selling takes a separate click. Closing the vendor clears the selection, and this list never allows disenchanting.
- **Review unpriced loot:** Lets you pick common drops and tradeable white or green gear that have no known auction price (this also works without a price addon). Picking unpriced gear labels the sell button **Sell without AH prices**; when both review lists apply, the button reads **Review loot**. Materials, recipes, and tradeable blue gear without a reliable price remain in your bags.
- **Unpriced & random-suffix gear:** Unpriced green gear stays in your bags if its disenchant material value beats vendor by your minimum profit margin. If a previously known price drops out, your active price source cannot price the materials, or an item has a random enchantment with only a base-item price, HIVE Farm keeps it out of automatic sales.
- **Manual overrides in Session:** **Right-click** any loot row to open the pricing menu (**Automatic**, **Market value**, **Vendor price**, **Custom price / 0g**, **Also offer at merchant**, or **Remove from session**). **Left-click** still works as a quick toggle for session-only vendor pricing, and **Shift-click** toggles a permanent sale rule for that exact variant (unclear variants stay session-only).
- **Filter and confirmed sales:** The minimum quality setting filters stats only; hidden drops can still appear in HUD or vendor actions. Confirmed vendor sales lock in their vendor value for the running session, so later auction price updates only affect unsold loot. Group rolls won after leaving a dungeon still credit the run they came from.

</details>

<details>
<summary>Disenchanting, opening containers & low-bag junk cleanup</summary>

- **HUD action order:** When multiple bag actions are available, HIVE Farm prioritizes **Delete junk** (at two or fewer free bag slots, requiring a second click within 4 seconds and skipping enchanted grey gear or saved set pieces), then **Disenchant** for enchanters on eligible green or blue session drops (right-click or **×** skips the item for the session), then **Open** for freshly looted clams and containers once bags are unlocked (right-click skips that container type for the session).
- **Using HUD actions in town:** Opening a tracked container or disenchanting through the HUD during an automatic pause in town or outside an instance credits coins, items, and materials to your session and the original farming spot while keeping the timer paused. Both actions hide during a manual pause or AFK.
- **Disenchanting from your spellbook:** A session drop is replaced by its materials, just like with the HUD button. Materials from older gear don't count as loot.
- **Opening directly from your bags:** Opening a container directly from your bags only counts while a session is running. Because WoW does not report which container was opened, only the HUD **Open** button can replace the container's value with its contents and credit the original dungeon.

</details>

## Commands

| In-game control | Slash command |
| --- | --- |
| Gear icon in the HUD or right-click the minimap button | `/hf` or `/hivefarm` |
| **Tour** at the bottom of the window or **Stats** at the top | `/hf tour` · `/hf stats` |
| **Start**, **Pause**, or **New** in Session | `/hf start` · `/hf pause` · `/hf new` |
| Print loaded version, session summary, and lockout count in chat | `/hf status` |
| Show looted coins, vendor sales, and remaining loot value to the copper | `/hf gold` |
| Set, check, or clear a gold goal (click the gold figure on the micro bar) | `/hf goal 150` · `/hf goal` · `/hf goal 0` |
| Open **Prices → Item rules** or set a per-item price rule in chat | `/hf price` · `/hf price [Item] auto\|ah\|vendor\|sell\|2g50s\|0` |
| **Reset** outside an instance and combat, solo or as group leader | `/hf reset` (opens the button) |
| Left-click the minimap button to show or hide the HUD | `/hf show` · `/hf hide` · `/hf toggle` |
| Arrows next to the gear icon or Shift-click the minimap button | `/hf swap` · `/hf compact` · `/hf micro` |
| **HUD → Lock position** | `/hf lock` · `/hf unlock` |
| **Share** for the session, or Shift-click a recent run to share that run | `/hf share [run] [party\|raid\|guild\|say]` |
| Preview the valuable-drop alert | `/hf testdrop` |

## Development

```sh
./tests/run.sh
./tools/lint.sh
python3 -I tools/build_media.py
./tools/preview/run.sh /tmp/hivefarm-preview
python3 -I tools/curseforge/sync_vorschau.py --check
python3 -I tools/package.py
python3 -I tools/sync_client.py --check
python3 -I tools/release.py X.Y.Z --dry-run
```

The bundled Inter fonts are fitted to the way WoW draws small text: it rounds every letter's width up to whole pixels and ignores hinting, which left gaps inside words. `python3 -I tools/build_fonts.py` rebuilds them from `tools/fonts/inter` with `fontTools 4.69.1`, `--check` compares the shipped files. The packaged addon requires neither Python nor any other addon.

## How it's made

Most of the code is written with AI tools. I decide what goes in and what stays out. If something looks wrong, tell me on [GitHub](https://github.com/hive-guild/hive-farm/issues).
