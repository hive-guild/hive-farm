# HIVE Farm in detail

How each part counts, what the vendor button protects and all commands. The short version is in the [README](../README.md).

## Language

HIVE Farm follows your WoW client language (English, German or Korean) and falls back to English for other clients. Korean uses WoW's own fonts, with no extra download needed.

**Deutsch** · Gib vor dem ersten Pull `/hf start` ein. Der Run-Timer öffnet den Routenvergleich, ein Rechtsklick aufs Zahnrad die Optionen. Prüfe beim Händler auch graue Items, die schon vor dem Run in der Tasche waren.

**한국어** · 첫 전투 전에 `/hf start`를 입력하세요. 회차 타이머를 클릭하면 경로별 수익을 비교할 수 있고, 톱니바퀴를 우클릭하면 옵션이 열립니다. 별표(`*`)는 경매 또는 마력 추출 예상액이 포함된 금액이며, `/hf gold`로 실제 받은 골드와 상점 판매액을 확인할 수 있습니다. 원래 가방에 있던 회색 아이템도 판매 목록에 포함되니 판매 전에 확인하세요.

## Getting started

1. Press **Start** or type `/hf start` before your first pull. The dungeon timer starts at the portal, while loot counts once you start (turn on **Options → Session → Start in instances** if you want it automatic). GPH appears after 60 seconds.
2. Sessions survive `/reload`, logouts and quick alt swaps. Leaving a dungeon pauses the timer automatically and resumes inside the next one; a corpse run keeps counting (turn off **Options → Session → Pause by itself** to count waits too). Click **New** then **Sure?** for a fresh session.
3. Click the arrows next to the gear (or `/hf swap`) to switch between the compact tile and the micro bar. Both work without a background, and you can pick a custom HUD font (built-in game fonts or any font from `LibSharedMedia-3.0`) under **Options → Look**. Right-click the gear for **Options**, where rarely changed controls sit under **More HUD elements**.
4. Optional: show your rate in any LibDataBroker bar (such as XIV Databar Continued or EllesmereUI) by enabling **HIVE Farm** in that bar's settings, or set a gold goal with `/hf goal 150` (left-click the gold figure on the micro bar to edit it).

## Rare mobs

The silver dragon appears for ten seconds when WoW identifies a visible, attackable rare or rare elite in a dungeon, raid or the open world. Enemy nameplates help Farm spot rares as you approach. Your target, mouseover, focus and party members' targets can also trigger the alert. Farm cannot see the rest of the instance.

Outside combat, click the alert to target the rare within WoW's targeting range. Hovering keeps the alert open. If the rare briefly slips out of sight, the alert pauses and returns with the time you had left, without another chime. After you select the rare, its portrait stays on the nameplate until the enemy dies, you switch targets or the plate disappears. With HIVE Combat, the dragon leaves room for your hit cards.

If the dragon appears beside a health bar, click the bar itself. This happens in combat and when WoW hides the name and Farm cannot offer a reliable target. For 42 rare elites across 18 dungeons, Farm can use the localised names for that dungeon even when WoW only allows the add-on to display the name. If both targeting and the plate are unavailable, you still get a visual alert.

The first alert appears above the centre of your screen with a chime at normal volume. Drag it to move it. Farm remembers the position across logins. Under **Options → Alerts → Rare mobs**, click the sound name to choose **Move alert** or **Reset position**, change the sound or set the volume to **Off**. The switch turns off both the sound and the visual alert.

## Loot value, received gold & stats

- **Safe gold vs. estimates:** Hover over the gold figure to see the split, or enable **Options → More HUD elements → Earnings split** on the tile. **Safe** covers looted coins and vendor-valued items (including items still in your bags), minus repairs and consumables if cost tracking is on. An asterisk (`*`) marks auction or disenchant estimates. Missing auction prices are re-checked when the same item drops at least a minute later; addon updates apply right away. Without an auction addon, HIVE Farm uses vendor prices.
- **Loot list:** One row per item on the compact tile, with count beside the name, total value on the right and WoW's tooltip on hover (hold **Shift** to compare with your gear). Click the sort icon beside **Loot** to toggle value vs. newest; scrolling down holds your spot on new drops.
- **Valuable drops:** Drops at or above your custom gold threshold (default 20g, 1–10,000g under **Options → Alerts**) trigger an alert with stack total and price source. Test it with `/hf testdrop`.
- **Optional costs:** Deduct repairs and consumables under **Prices**. Runs and spots show loot before costs, while the **Stats** totals include costs across all spots even with the dungeon filter on. Repairs during auto-pause count; removing a spot removes its time and share of costs.
- **Gold actually received (`/hf gold`):** Hover **Received** in **Session** or run `/hf gold` for the copper-exact total. Only looted coins and confirmed vendor sales of this session's drops count (gross before expenses; older grey items, mail and auction payouts stay out). Selling a drop moves it from pending loot to **Received**, so it counts once; manual sales require a matching stack, buyback entry and payment, and buybacks leave the receipt untouched.
- **Runs and routes (`/hf stats`):** Leaving a dungeon shows a short recap, and **Session → Recent** keeps 20 runs. Stepping out and returning without a reset continues the same run without counting the break. Click a dungeon in **Stats → Spots** (or the HUD timer) to compare routes: early visits list individually, and at three priced runs **Stats** shows the median of the last three to five for **Active** and **At 5/h** (runs under 12 minutes count as 12). Each column takes its own median; **Safe gold only** hides estimates in both views.
- **Best times and shortcuts:** Your first route is provisional until repeated; boss order doesn't matter and extra rares are fine. Three runs with the same boss subset earn a separate best time if the longest is within 25% of the shortest, while your full route keeps its record. Bossless runs are timed separately (runs under half the median of the last ten are ignored). Click any run in **Session → Recent** to exclude or restore it from best times (`×` marks excluded runs) without changing its gold.
- **Past sessions (`Stats → Sessions`):** **New** saves the finished session (last 30 kept) with spot, time, gold received, active rate and net total (hover for the **With waits** rate covering online travel and waits, excluding manual or AFK pauses and offline time). Shift-click to share, right-click twice to remove. Clearing **Sessions** leaves **Spots** untouched; clearing **Spots** resets all spots and totals.

## Instance lockouts (5/hour) & group resets

- **Local 5/h counter:** Each new instance counts on entry (**Inside** while there) and stays on the counter for an hour after you leave or log out. Re-entering the same known copy uses the same slot; resetting never frees a slot. Characters without HIVE Farm aren't tracked, and WoW always decides on entry.
- **At 4/5 and 5/5:** At 4/5, hover the counter within a minute of leaving after a confirmed reset to compare loot and wait times between a shortcut and its longer route (needs two related boss routes with three priced runs each). At 5/5, both HUD layouts show an estimated countdown unless WoW has denied entry. When the local count drops below five, a soft sound and a brief message show the change, for example **5/5 → 4/5**.
- **Resetting on an alt:** If your farmer logged out inside a dungeon, logging back in after a group reset uses another entry. At 5/5, HIVE Farm warns and blocks a normal click on **Reset** so your farmer isn't sent to their hearthstone; **Shift-click** overrides it, and WoW's own reset menu stays available.
- **Reset while offline:** If you log out inside a dungeon and your second account resets it as group leader, HIVE Farm counts the new visit automatically when the leader runs 1.13.0 or later. Otherwise it asks (**Count new visit** or **Continue old run**) while another group leader is online outside the dungeon. Leaving the prompt open and walking out keeps the old count.
- **Entry denied:** Shown when WoW rejects entry and stays visible across resets and reloads until you enter a new instance or an hour passes after the denial. Outside an instance, **Shift-click** still tries a reset.

## Prices, runes & Zul'Farrak swords

- **Price source order:** Under **Prices**, drag installed addons into priority order. The first available price wins, and **Vendor** stays pinned at the bottom as fallback. Supported: TradeSkillMaster (`DBMinBuyout`, `DBMarket` or `DBRegionSaleAvg`), Auctionator, NaowhForever, Goldwright, AuctionDB (AHDB), Auctioneer, auxForever and BootyBayBroker.
- **BootyBayBroker:** Prices exact random-suffix variants ("of the Monkey") and refreshes on broker updates; prices two days old or of unknown age count as stale. BootyBayBroker item locks always apply even when its prices are off or ranked lower, skipping locked items for all vendor and bag actions.
- **Per-item price rules (click or `/hf price`):** Left-click or right-click any drop in **Session** (or right-click in the compact HUD loot list) to open the price menu: **Automatic**, **Market value (AH)**, **Vendor price**, **Custom price** (`2g 50s`, `1.5`, `50s`) or **Ignore** (counts as `0g`, handy for clams and boxes you open). **Shift-click** links the item in chat as usual in WoW.
  - **Vendor price** updates session value without enabling automatic vendor sales; check **Also offer at vendor** in the same menu if you want the vendor button to sell it.
  - **Market value** and **Custom price** rules persist across sessions, protect the item at the vendor and from junk deletion, and apply exact custom copper with no 5% auction cut.
  - Manage saved rules under **Prices → Item rules**, drag an item from your bags onto the rule bar, or use `/hf price [Item] auto | ah | vendor | sell | 2g50s | 0`.
- **Auction and disenchant margin:** Under **Prices → Advanced**, set **Minimum profit for auctions and disenchanting** (default **5%** on fresh installs) and whether to deduct the 5% auction cut from both auction and disenchant estimates. Hover any percentage button for a live example with your fee setting. Under **Advanced**, enchanters can also count material value directly for soulbound gear, and anyone can scale down session estimates for slow-selling BoEs.
- **Demonic Runes:** Off by default under **Prices → Item rules** (the toggle appears once you have a Demonic Rune in your bags or session, or after turning it on). Counts soulbound Demonic Runes at the full Dark Rune buy price without the 5% seller cut, even above your minimum loot quality filter.
- **Zul'Farrak swords (Sul'thraze):** If you can wield the swords and forging **Sul'thraze** pays more than selling or disenchanting **Sang'thraze** and **Jang'thraze** separately, HIVE Farm holds both back even across **New** (explicit sell rules still win). When both drop in the same session, click **Equip sword** in the HUD, wait 30 seconds, then click **Combine**. HIVE Farm re-equips your previous weapon and offers the new Sul'thraze at the vendor. Right-click to skip for this session; swords from separate sessions must be combined by hand.

## Vendor button & HUD actions

<details>
<summary>Vendor selling, review lists & per-item rules</summary>

- **Safe batches of 12:** Hover **Sell loot** at a vendor to preview up to 12 stacks, their value and why other drops stay back. **Grey items already in your bags are included** and sell first, followed by eligible drops from cheapest to priciest so better gear stays in buyback longer.
- **What stays protected:** Checks the reagent bag and tracks clean stack merges. Older gear, mixed stacks, quest items, epics, saved equipment sets and skipped disenchants stay untouched. Across characters, identical pieces show which character looted them.
- **Review loot:** Opens when soulbound drops have an unclear origin (**Unclear origin**) or tradeable drops lack an AH price (**No AH price**, also works without a price addon). Nothing starts selected; use the group **All** / **None** toggle or individual checkboxes, check the total (such as `+5s`), then click **Add to offer** for this visit. Selling still takes a separate click on **Sell loot** (labeled **Sell without AH prices** when unpriced gear is added). Materials, tradeable recipes and blue BoEs without an AH price stay in your bags. Bind-on-pickup recipes you loot during a session go straight into the sell offer.
- **Stale and random-suffix prices:** Unpriced green gear stays back if disenchanting beats vendor by your margin, and random-enchanted gear with only a base price stays out of auto-sell. If an auction price is two or more days old and shows the AH isn't worth it, tradeable recipes, materials and other non-gear drops join the vendor offer unless another source puts them at 1.5× vendor or higher after fees; weapons and armor with stale prices stay in your bags.
- **Filter and confirmed sales:** **Loot counts from** excludes lower-quality drops from session value, loot list and stats; vendor and bag actions stay available. Confirmed vendor sales lock in their vendor value, and group rolls won after leaving a dungeon still credit that run.

</details>

<details>
<summary>Disenchanting, opening containers & low-bag junk cleanup</summary>

- **HUD action order:** Prioritizes **Delete junk** (at two or fewer free bag slots; shows item name and stack size, requires a second click within 4 seconds and skips enchanted greys or saved sets), then **Disenchant** for enchanters on eligible green or blue session drops (right-click or **›** skips for the session), then **Open** for freshly looted clams and containers once bags unlock (right-click skips that type for the session).
- **In town and from bags:** Using HUD **Open** or **Disenchant** during an auto-pause in town credits coins, items and materials to the original spot while keeping the timer paused (hidden during manual pause or AFK). Disenchanting a session drop from your spellbook replaces it with its materials too, while older gear stays out. Opening containers directly from bags only counts while a session is running and cannot credit a previous dungeon.

</details>

## Optional Zul'Farrak standings

With HIVE Guild Tools, use **Guild → Rankings → Die Mine** to turn sharing on or off for this character and guild. Hover over Zul'Farrak in Farm's spot list to see your shared runs, gold and average rate. The spot list itself covers the whole account.

**Gold/h** divides the coins and vendor value from shared runs by the total time spent in those runs. You’ll see the rate after one minute of measured time. Waiting between runs, auction prices and expenses do not affect it. Pending rolls and missing vendor prices can change the total when they resolve. Your item list stays local.

The first sync imports complete runs that Farm can attribute to this character. As of 1.15.1, Farm also keeps their totals when they leave the 20 most recent runs. Older runs already lost from that history cannot be recovered. Runs made while sharing is off stay private.

## Commands

| In-game control | Slash command |
| --- | --- |
| Gear icon in the HUD or right-click the minimap button | `/hf` or `/hivefarm` |
| **Tour** at the bottom of the window or **Stats** at the top | `/hf tour` · `/hf stats` |
| **Start**, **Pause**, or **New** in Session | `/hf start` · `/hf pause` · `/hf new` |
| Print loaded version, session summary and lockout count in chat | `/hf status` |
| Show looted coins, vendor sales and remaining loot value to the copper | `/hf gold` |
| Set, check or clear a gold goal (left-click the gold figure on the micro bar) | `/hf goal 150` · `/hf goal` · `/hf goal 0` |
| Open **Prices → Item rules** or set a per-item price rule in chat | `/hf price` · `/hf price [Item] auto\|ah\|vendor\|sell\|2g50s\|0` |
| **Reset** outside an instance and combat, solo or as group leader | `/hf reset` (opens the button) |
| Left-click the minimap button to show or hide the HUD | `/hf show` · `/hf hide` · `/hf toggle` |
| Arrows next to the gear icon or Shift-click the minimap button | `/hf swap` · `/hf compact` · `/hf micro` |
| **Options → Lock position** | `/hf lock` · `/hf unlock` |
| **Share** for the session, or Shift-click a recent run to share that run | `/hf share [run] [party\|raid\|guild\|say]` |
| Preview the valuable-drop alert | `/hf testdrop` |

Shortcuts: right-click page arrows in long lists to jump to the first or last page, click a slider's percentage in **Options** to reset it to default, and click the HUD gold figure to open **Session** (right-click on the micro bar).
