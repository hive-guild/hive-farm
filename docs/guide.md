# HIVE Farm in detail

How each part counts, what the vendor button protects and all commands. The short version is in the [README](../README.md).

## Language

HIVE Farm uses English, German or Korean according to your WoW client. Other languages fall back to English. Korean uses WoW’s own fonts. You don’t need a font download.

**Deutsch** · Gib vor dem ersten Pull `/hf start` ein. Der Run-Timer öffnet den Routenvergleich. Ein Rechtsklick aufs Zahnrad bringt dich zu den HUD-Einstellungen. Prüfe beim Händler auch die grauen Items, die schon vor dem Run in der Tasche waren.

**한국어** · 첫 전투 전에 `/hf start`를 입력하세요. 회차 타이머를 클릭하면 경로별 수익을 비교할 수 있습니다. 톱니바퀴를 우클릭하면 HUD 설정이 열립니다. 별표(`*`)는 경매 또는 마력 추출 예상액이 포함된 금액입니다. `/hf gold`로 획득한 골드와 상점 판매액을 확인하세요. 원래 가방에 있던 회색 아이템도 판매 목록에 포함되니 판매 전에 확인하세요.

## Getting started

1. **Start your session:** On first login, compare both layouts with a run in Scholomance. Start, pause and sort inside the example without changing your session. Choose **Show & start** to count loot right away. **Show HUD** leaves the session ready. You can also press **Start** or type `/hf start` before your first pull. The dungeon timer starts automatically at the portal, while loot tracking only runs after you start a session. If you'd rather not think about it, turn on **HUD → Session → Start in instances** (off by default). HIVE Farm waits until at least 60 seconds have passed before projecting gold per hour.
2. **Keep farming across reloads:** Active sessions survive `/reload`, logouts, and quick character swaps. Click **New** then **Sure?** when you want a fresh session; your best times and lifetime stats stay untouched. Press it in the middle of a dungeon and the new session counts right away. If you had paused yourself, it waits for **Start**, unless **Start in instances** is on. When you leave an instance, the session pauses and goes on by itself in the next one. It also pauses while you rest or go AFK. To count the time in between, turn off **HUD → Session → Pause by itself**.
3. **Pick your layout:** Use the arrows next to the gear icon (or `/hf swap`) to switch between the compact tile and the micro bar. Both layouts work with or without a background (frameless mode). Click the gear or type `/hf` to open the main window. Right-click the gear for HUD settings.
4. **Read your loot at a glance:** The compact tile lists your loot with one row per item, the count next to its name and the value of all of them on the right. Click the icon next to **Loot** to switch between most valuable and newest first. A new drop shimmers for a few seconds, and the number at the top right adds up what the list doesn't show. Point at an item for WoW's own tooltip with the value and its price source under it, and hold **Shift** to compare it with your gear. Turn the list off under **HUD → Loot list**.
5. **Put it in your data bar:** Any bar that shows LibDataBroker plugins can show your gold per hour, for example XIV Databar Continued or EllesmereUI. Pick **HIVE Farm** in the bar's own settings (in XIV Databar, turn on the **DataBrokers** module and then HIVE Farm in it, both start out switched off). It has the same tooltip and clicks as the minimap button and works with the HUD hidden.
6. **Set an optional goal:** Click the gold figure on the micro bar or type `/hf goal 150`. The compact tile shows how long it will take at your current rate. Use `/hf goal` to check your target and `/hf goal 0` to turn it off.

## Finding your way around

- In **HUD**, scroll over the size or background slider to adjust it in 5% steps. Click the percentage to restore the default for that slider.
- Click the timer or the dungeon name next to **Session** to compare routes. In **Session**, you can also click a **Best** time or right-click a **Recent** run. Use **Open session** to return to the same runs, or click **Stats** again for the spot list with its filters.
- In **Session**, click the order beside **Loot** to put the newest drops first. The HUD keeps its own order. Both lists hold your place when you scroll down and new loot arrives above you.
- Each numbered visit shows how long it has left on the counter. While you're still inside, the hour hasn't started counting down yet.
- In **Stats → Spots**, choose **Safe gold only** to leave out auction and disenchant estimates. Sort by the hourly rate or the total in either view. Spots show earnings before costs. The average at the top includes any costs you deduct.
- In **Stats → Sessions**, the bars compare your active rate and your rate with waiting time across all pages. Pending prices stay out of the comparison.
- The trophy marks your best time on the same route. The micro bar shows it when there's room and gives bag warnings priority. Beat your time and you'll see a larger trophy for a few seconds.
- On the compact tile, the line beside the timer fills as you approach your best time. It turns amber when you reach it and grey while paused. It stays hidden without a matching time or in frameless mode.
- In a dungeon, compare **Active** with **At 5/h**. The second rate counts short runs as 12 minutes each. Both bars use the same scale across all pages. **Safe gold only** applies to spots and routes.
- Click the gold figure on the tile to open **Session**. On the micro bar, right-click the figure to open **Session** or left-click to edit your goal.
- In long lists, click an arrow for the next or previous page. Right-click it to go straight to the first or last page. The mouse wheel moves one row, or one page at the vendor.
- **Prices** keeps **Sources** and **Item rules** side by side. Click **Prices** again to get back to your sources.

## Loot value, received gold & stats

- **Safe gold vs. estimates:** Hover over the gold figure to see the split, or keep it in the compact tile with **HUD → Earnings split**. **Safe** covers looted coins and items valued at vendor prices (some of those items may still sit in your bags). In the compact tile, repairs and consumables are already taken off this part. An asterisk (`*`) marks auction or disenchant estimates. If your auction addon has no price yet, HIVE Farm checks again when the same item drops at least a minute after the last check. Price updates from your addon still apply right away. Without an auction addon, HIVE Farm uses vendor prices.
- **Valuable drops:** The alert shows what the whole drop is worth and how it was priced. For a stack, look below the name for the quantity. The default threshold is 20g. Try it with `/hf testdrop`.
- **Lifetime totals:** The four figures at the top of **Stats** cover all spots. The instance filter only changes the list below.
- **Optional costs:** You can deduct repairs and consumables from session and lifetime totals. Runs and spots show loot before costs. For example, 19g in loot and a 30g repair bill leave you at −11g for the session. Repairs you pay for during an automatic pause still count. Removing a spot from Stats removes its time and the same share of overall costs, even if some drops are still waiting for a price.
- **Gold actually received (`/hf gold`):** Hover over **Received** in the **Session** tab or type `/hf gold` for the breakdown down to the last copper. Selling a session drop at a vendor moves its value from pending loot to **Received**, so it only counts once.
  - Only looted coins and confirmed vendor sales of this session's drops count (even if a drop was hidden by your minimum quality filter). Older grey items, mail, and auction house payouts stay out.
  - Manual vendor sales require a matching stack, buyback entry, and payment. If the match is unclear, the loot value stays pending.
  - **Received** shows gross income before expenses. Buying an item back leaves the original sale receipt untouched.
- **Runs and spot comparison (`/hf stats`):** Leaving a dungeon shows a brief recap of that run, and **Session → Recent** keeps your last 20 runs. In **Stats**, once you finish at least three complete runs of a dungeon, HIVE Farm shows the **Typical run** median of your last three to five complete runs so one lucky drop does not skew the spot. Hover over a dungeon to inspect the individual values (newest first) and range. Step outside and come back without a reset, and both parts count as one run. The timer skips the break and your next exit updates the loot, bosses and time. A confirmed reset starts a new run.

- **Compare routes:** Click a dungeon in **Stats → Spots**. The first visits show individual times and earnings. Once a route has three fully priced runs, the table switches to medians for the last three to five runs on each route. Hover to see bosses, times and loot, newest first. An open roll or a missing price keeps that run out until it settles. Excluding a best time leaves the gold in place.
- **Active and At 5/h:** Each column shows its own median, so safe gold and estimates may not add up to the median loot value. **Active** uses each run’s actual time. **At 5/h** counts a run under 12 minutes as 12 minutes. Both rates are calculated per run before taking the median. Use them to compare routes over repeated runs.
- **Best times:** Your first route is provisional. Repeat it to confirm it. Boss order doesn't matter, and an extra rare on a similar-length run is fine. An old best without boss data stays until you finish two comparable runs. The timer starts with your latest regular route and switches when your kills point to another one.
- **Shortcuts:** Three runs with the same subset of bosses earn a separate time if the longest takes at most 25% longer than the shortest. Your full route keeps its time, even if you only farm the shortcut for weeks. Runs without bosses are timed separately. Once there's enough history, runs under half the median time of your last ten eligible bossless runs don't count.
- **Session → Recent:** Hover over a run to see which bosses you killed. A × marks a run you excluded from best times. Click a run to exclude it from best times or click again to restore it. Your gold and run history stay intact.
- **Past sessions (Stats → Sessions):** When you press **New**, the finished session joins this list with its main spot, time, gold received and gold per hour. The last 30 stay there. Shift-click one to share it, right-click twice to remove it. Clearing the list leaves your spot stats untouched. Clearing **Spots** resets all spots and totals, even with the dungeon filter on. Each session keeps the prices it had when you pressed **New**. **Prices missing** marks an incomplete estimate, including when you share it.

- **With waits:** Compare the same session on active time and on time spent online, including travel and waiting between runs until you press **New**. Manual pauses, automatic AFK pauses and time offline are excluded. If you turn off automatic pauses, AFK time counts in both columns. A dash means the timing or prices are incomplete, or you farmed for less than a minute. Older sessions have no record of waits.

## Optional Zul'Farrak standings

Starting with version 0.13.4, HIVE Guild Tools shares your Zul’Farrak totals with your guild by default. You can turn sharing off for this character in this guild under **Guild → Rankings → Die Mine**. If you already turned it off, it stays off. Start Farm with `/hf start` before your first pull or turn on **Start in instances**. Farm measures your runs locally. Guild Tools shares gold, time, run count and your best full hour with your guild. Your item list stays on your computer.

The first time you share, Farm checks the last 20 saved runs across all characters and dungeons. Only complete Zul’Farrak runs with this character’s ID count, using their saved safe gold. New runs count coins and vendor prices, regardless of your auction settings. Your best hour starts with new runs and includes time spent resetting. If a vendor price is missing or Farm can’t confirm a group roll, Guild Tools shows you the number of unresolved drops. Those minutes can’t count toward a record until the drop is confirmed.

## Instance lockouts (5/hour) & group resets

- **Local 5/h counter:** Each new instance counts as soon as you enter and shows **Inside** while you are in the dungeon. After you leave or log out inside, the visit stays on the counter for one hour. Re-entering the same known copy uses the same slot, and resetting an instance never frees a slot. Characters without HIVE Farm will not show up in the local count, and WoW always has the final say on entry.
- **One entry left:** At 4/5, hover over the instance count within a minute of leaving, after a confirmed reset. With enough runs on two clearly related boss routes, you’ll see the difference in loot and when you could start again. This assumes you enter a fresh copy now. The wait is the time left on the oldest local visit minus your usual run time, down to zero. A refusal from WoW hides the comparison.
- **At 5/5:** Both layouts show the estimated wait for the next slot. If WoW turns you away, the countdown disappears.
- **Resetting on an alt:** If your farm character logged out inside a dungeon, logging back in after a group reset uses another entry. At **4/5**, the local count still has room. At **5/5**, HIVE Farm warns in chat and on the **Reset** button and blocks a normal click, since your farmer could end up at their hearthstone location. **Shift-click** overrides the warning, and WoW's own reset menu remains available.
- **Reset while you’re offline:** Say you log out deep in a dungeon, your second account resets it as group leader, and you come back at the entrance. With HIVE Farm 1.13.0 or later on the leader’s account too, your farmer asks the group after logging in, counts the confirmed new visit once and shows where you stand. Without that confirmation, you get a short question with **Count new visit** and **Continue old run**. It only shows up if someone else leads the group, is online and isn’t in the same dungeon when you log in, so it’s best to leave your second account online outside until your farmer is back in. If you leave the question open and walk out of the dungeon, the count stays as it was. WoW doesn’t show addons your position in dungeons or a reliable ID for your copy, so HIVE Farm can’t work this out from where you stand.
- **Group reset detection:** A confirmed group reset starts a new run on your next entry, even if you stepped through the portal before logging out. Swapping characters or disconnecting alone does not start a new run. If someone resets while no character running HIVE Farm sees the confirmation message, the addon cannot reliably detect the new copy on login by itself.
- **Entry denied:** Appears when WoW rejects an instance entry. Because the client does not report the exact wait time, this warning stays visible even if a local timer expires, after a reset, or across reloads. It clears once you record activity in a new instance or one hour after the denial (this is not a fresh one-hour lockout). Outside an instance, you can still **Shift-click** to try a reset.

## Prices, runes & Zul'Farrak swords

- **Price source order:** Under **Prices**, drag your sources into order. The first available price wins. Only addons above **Vendor** can supply a price. Expand **Not installed** to see which addons are missing.
  - Supported addons include TradeSkillMaster, Auctionator, NaowhForever, Goldwright, AuctionDB (AHDB), Auctioneer, auxForever and BootyBayBroker. With TradeSkillMaster you can pick `DBMinBuyout`, `DBMarket`, `DBRegionSaleAvg` or `AHDBMinBuyout`.
- **BootyBayBroker** can price the exact version you looted, such as a pair of boots “of the Monkey”. The tooltip distinguishes an AH scan from prices supplied by the desktop app or BootyBayBroker Data. HIVE Farm checks again when the broker reports new prices. With older versions, the price updates when you loot that item again or look up its price. Prices at least two days old or of unknown age are treated as stale.
- **Item locks** in BootyBayBroker still apply if you turn off its prices or put another addon first. HIVE Farm skips locked items when selling, disenchanting, opening, combining or throwing away junk. If your version can’t report locks, update BootyBayBroker to use those buttons again.
- **Per-item price rules (right-click & `/hf price`):** Right-click any item in the **Session** loot list or compact HUD loot list to switch it between **Automatic**, **Market value (AH)**, **Vendor price**, or a **Custom price** per item (`2g 50s`, `1.5` or `50s`). The preview multiplies it by the number still unsold. To leave clams or boxes out of your total, choose **0g**. The rule carries over to future sessions.
  - **Vendor price** updates your session and gold per hour without authorizing automatic vendor sales or disenchanting. Turn on **Also offer at merchant** inside the same menu (or Shift-click a row) only when you want the vendor button to sell that item for you.
  - **Market value** and **Custom price** rules persist across sessions, keep the item protected at the merchant and from low-bag junk deletion, and apply exact custom copper with no 5% auction cut (counted as an estimate when above `0g`).
  - Review, edit, or clear saved rules under **Prices → Item rules**. Drag an item from your bags onto the empty list or the bar above your rules. Check its icon and name, then drop it to choose a price. You can also use `/hf price [Item] auto | ah | vendor | sell | 2g50s | 0`.
- **Auction and disenchant margin:** **Prices → Minimum profit for auctions and disenchanting** controls both checks together. Fresh installs start at **5%**, while updates keep your previous disenchant margin (including 0%). Hover any percentage button to see an example using your current fee setting.
  - When the 5% auction cut is enabled, it comes off both the item's auction price and the estimated disenchant material value once before comparing. Vendor value has no fee.
  - For example, with a 1g vendor value and a 5% minimum profit, an auction must clear at least 1g 05s after fees. A 1g 10s listing only nets 1g 04s 50c after the 5% cut, so it stays at vendor value.
  - If an auction beats the vendor price, disenchanting has to beat the auction proceeds by the same margin; otherwise it compares against vendor. At 0%, a single copper more is enough. The **20g** threshold only controls the valuable-drop alert.
  - For normal tradeable gear, **Session** shows the sale value while the HUD disenchant button shows the extra gain. You can also count material value directly for soulbound gear, or lower session estimates for slow-selling BoEs (vendor and disenchant checks still use the full auction value after fees).
- **Demonic Runes at the Dark Rune price (Prices → Item rules):** Off by default. When enabled, soulbound Demonic Runes count at the full Dark Rune auction buy price (when available) with no 5% seller cut, since you save yourself buying one. They still count even when your minimum stats quality is set higher.
- **Zul'Farrak swords (Sul'thraze)** — If you can wield the swords and forging **Sul'thraze** pays more than selling or disenchanting **Sang'thraze** and **Jang'thraze** separately, HIVE Farm holds both swords back. This works even if you press **New** between drops on the same character. An explicit sell rule still takes priority at the vendor.
  - If both swords drop in the same session, click **Equip sword** in the HUD. After 30 seconds, click **Combine**. HIVE Farm puts your previous weapon back on and offers the freshly forged Sul'thraze at the vendor. Right-click the prompt to skip the pair for this session.
  - If you found the swords in separate sessions, combine them by hand.

## Vendor button & HUD actions

<details>
<summary>Vendor selling, review lists & per-item rules</summary>

- **Safe batches of 12:** Hover over the vendor sell button to preview the next batch (up to 12 stacks), its value, and why other drops are held back. **Grey items already in your bags are included** and sell first, followed by eligible drops from lowest to highest stack value so pricier gear stays in buyback longer. Click again for remaining stacks; the sold counter updates once the stacks leave your bags.
- **What stays protected:** The offer checks the reagent bag too and keeps tracking clean stack merges from bag sorting. Older gear, stacks mixed with pre-existing items, quest items, epics, saved equipment sets, and skipped disenchants stay out of the normal offer.
- **Multi-character safety:** When you have identical gear pieces, the tooltip shows which character looted them. Starting **New** on an alt re-checks the farmer's queued items at the farmer's next vendor visit. Manual selections only apply to the current vendor visit, so review them before pressing **New**.
- **Review soulbound gear:** If an older session lost track of a soulbound drop, this list offers possible matches from your instance runs. Check every piece carefully, because older gear can look identical. Nothing is preselected; **Add to offer** adds your picks to the preview for this visit, and selling takes a separate click. Closing the vendor clears the selection, and this list never allows disenchanting.
- **Review unpriced loot:** Lets you pick common drops and tradeable white or green gear that have no known auction price (this also works without a price addon). Picking unpriced gear labels the sell button **Sell without AH prices**; when both lists apply, **Review loot** groups items under **Unclear origin** and **No AH price**. Hover over an item to see why it was held back. Materials, recipes, and tradeable blue gear without any auction price remain in your bags.
- **Unpriced & random-suffix gear:** Unpriced green gear stays in your bags if its disenchant material value beats vendor by your minimum profit margin. If a previously known price drops out, your active price source cannot price the materials, or an item has a random enchantment with only a base-item price, HIVE Farm keeps it out of automatic sales.
- **Older auction prices:** If a price is two days old or more and even that price says the auction house isn’t worth it, tradeable recipes, materials and other loot besides weapons and armor join the vendor offer. Anything that looked worth auctioning stays in your bags, and so do weapons and armor with an old price. An item also stays if another price source above **Vendor sell price** puts it at one and a half times the vendor price or more after fees.
- **Manual overrides in Session:** **Right-click** any loot row to open the pricing menu (**Automatic**, **Market value**, **Vendor price**, **Custom price / 0g**, **Also offer at merchant**, or **Remove from session**). **Left-click** still works as a quick toggle for session-only vendor pricing, and **Shift-click** toggles a permanent sale rule for that exact variant (unclear variants stay session-only).
- **Filter and confirmed sales:** The minimum quality setting filters stats only; hidden drops can still appear in HUD or vendor actions. Confirmed vendor sales lock in their vendor value for the running session, so later auction price updates only affect unsold loot. Group rolls won after leaving a dungeon still credit the run they came from.

</details>

<details>
<summary>Disenchanting, opening containers & low-bag junk cleanup</summary>

- **Deleting junk:** Check the name and stack size on the red button. Hover for the full name before you confirm.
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
| **HUD → Controls → Lock position** | `/hf lock` · `/hf unlock` |
| **Share** for the session, or Shift-click a recent run to share that run | `/hf share [run] [party\|raid\|guild\|say]` |
| Preview the valuable-drop alert | `/hf testdrop` |
