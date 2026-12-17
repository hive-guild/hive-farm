# Changelog

## 1.0.0-rc.1 (local test build)

- **Is the next run worth it?** Review time and loot as you leave a dungeon. In Stats, compare your result with the median of your last three to five complete runs there. Hover for the range and the portion valued in coins and vendor loot.
- **Instance starts.** A new instance counts on entry, even before the first pull. At 4/5 the HUD says **Near the limit**. If WoW refuses entry sooner than expected, the HUD shows the lockout even if the wait is unknown. A reset never clears an hourly entry.
- **One minimum profit.** Open **Prices** to set the margin for auctions and disenchanting. New installs start at **5%**. Updates keep your previous disenchant margin. With the auction cut enabled, Farm deducts 5% from both auction and material estimates before comparing them. Hover over a percentage for an example.
- **Merchant sales.** Review up to 12 stacks per click, including eligible loot from the reagent bag. Check the next batch and see how many stacks were sold or kept. Farm checks current prices before selling. Grey items already in your bags still count. Older gear and mixed stacks stay protected.
- **Bag actions.** Farm checks individual drops again when you click. Sorting your bags, equipping gear or losing a price quote can cancel an offer. Dropping junk requires confirmation.
- **Session totals.** Separate vendor loot and coins from estimated earnings. See losses and pending prices, including drops that finish loading after the run. Timers resume separately for each character.
- **Quick tour.** Try the arrows next to the gear to switch between the compact tile and micro bar. Both previews show the Stratholme icon next to the timer. **Show HUD** applies your choice. The gear opens the menu. You can also use `/hf swap` and `/hf`.
- **HUD and menus.** Sharper logo and Inter text, larger instance icons, new portraits for The Barrow Deeps and Hyjal Summit and fewer updates while the window is open. Click **Stats** to compare runs or use `/hf stats`. Shift-click a recent run to share it. `/hf new` and `/hf reset` now lead to the relevant confirmation or button.

## 0.9.7

- **Goldwright & auxForever price support:** Added **Goldwright** (`GoldwrightAPI` v3 with live `READY`/`PRICES_CHANGED` refresh and native disenchant values) as a built-in price source in the **Prices** tab, and updated **aux** support to read **auxForever**'s official `AuxForeverAPI` (including price age checks, while keeping legacy `aux-addon` as fallback).
- **Disenchant values without TSM or Auctionator (and honest BoP pricing for non-enchanters):** Enchanters running **NaowhForever**, **Goldwright**, **auxForever** or **Auctioneer** alone now get the 1-click Disenchant button too, backed by a built-in WoW Forever (`1.60.1`) disenchant material table evaluated against your active price source. BoP disenchant pricing now applies strictly to Enchanters, so non-enchanters see true vendor value for soulbound drops instead of unreachable disenchant estimates.
- **Recent runs history & voluntary one-click share:** Toggle the **Runs** panel in the **Session** tab between **Best** and **Recent** to review your last 20 dungeon runs with duration, personal-best pace and gold earned. Click **Share** (or click any recent run / run `/hf share`) to post a clean one-liner to your party, raid or guild when you want to — never automatically and never to `/say` or `/trade` unasked.

## 0.9.6

- **Reliable Valuable Drop alerts even outside an active session:** Looting a valuable drop (such as a rare or epic BoE recipe) now triggers the Highlight Drop toast whenever **Highlight drops from** is enabled — even if your GPH session is still in **Ready** or paused — without starting or altering your session numbers. Pushed items and non-farm windows (AH, mail, merchant, trade, bank) stay safely filtered out.
- **NaowhForever price source & TSM Market fallback:** Added **NaowhForever** (`NaowhForever.AuctionPrice`) as a built-in price source in the **Prices** tab (with live cache refresh on scan updates and when closing the Auction House), and added an automatic `DBMarket` fallback when TSM's default `DBMinBuyout` has no current listing for rare items.
- **Hardened Forever 16001 loot parsing, async item loading & toast queue:** Added support for bonus-roll loot lines, bare `|Hitem:` links and plain `[Name]` loot lines, hooked `GET_ITEM_INFO_RECEIVED` alongside `ITEM_DATA_LOAD_RESULT` (with numeric `itemID` fallback) so first-time uncached drops never miss their toast, and hardened the toast queue against interrupted animations (`OnStop` / `OnHide` / timeout recovery).

## 0.9.5

- **Reset button always stays visible after leaving a dungeon:** Stepping outside after a long run (> 60 min, once the hourly lockout slot has expired) or a quick no-combat/fast-loot run now keeps the instance bar and **Reset** button visible until you reset the instance. Added live zone reconciliation (`ZONE_CHANGED`, 1s post-portal check and active ticker sync) plus `LOOT_READY` / `CHAT_MSG_MONEY` activity detection so portal timing or fast-loot addons can never leave the Reset state stuck.
- **Clearer, centered Valuable Drop alert:** Enlarged and vertically centered the item name alongside the icon in the big-drop toast so drops like **Destiny** stand out clearly at a glance.

## 0.9.4

- **Reliable, easy-to-hit disenchant skip button:** Hovering the **×** on the disenchant bar now stays cleanly highlighted while the session timer ticks, spans the full row height with a wider click area and clear HIVE-red hover frame, and leaves a neat gap below the tooltip.
- **Sharper icons at every UI scale:** Rebuilt the icon set so thin lines stay crisp and bright instead of looking dark or smudged when scaled down, and sized the disenchant **×** up to match the rest of the HUD.

## 0.9.3

- **Minimum profit for disenchanting (10% default):** HIVE Farm no longer asks you to disenchant items over tiny gains like a few copper. By default, disenchanting only shows up when the expected value beats vendor or auction prices by at least **10%**, and you can change that threshold anytime in the **Prices** tab (**0% / 5% / 10% / 20% / 30%**). BoP drops and slow-selling BoEs below the margin fall back to vendor pricing (items with outdated auction scans stay safely protected from automatic selling).
- **Skip button on disenchant:** Added an **×** button right on the disenchant bar in the Compact HUD, Micro Bar, Frameless HUD and Session window. One click removes the item from this session's disenchant list while keeping it safe in your bags (right-click still works too).
- **Pause and New usable during combat:** While **Click-through in combat** keeps the rest of the HUD out of your way, you can now click **Start / Pause** and **New → Sure?** right in the middle of a fight.

## 0.9.2

- **Steady HUD when clearing a session:** The HUD now anchors from its top edge (`TOPRIGHT` / `TOPLEFT`, migrating existing positions in place without moving them) and keeps the optional short drop list at a consistent height with a calm empty state instead of collapsing it away. Clicking **New → Sure?** simply clears your numbers back to zero while the window stays right where it is under your cursor, and the button tooltip updates right away.

## 0.9.1

- **Run timer row never clips or jitters:** Removed the fixed narrow width on the HUD run timer so durations like `04:48` or `01:04:48` are never truncated to `04:...` at any UI scale. Zone names, personal best times, deltas and the micro bar's low-bag badge now anchor to live-measured digit slots so the row stays completely steady as digits tick.

## 0.9.0

First public release of **HIVE Farm** for World of Warcraft: Forever (1.60.1).

- **Honest gold per hour:** Tracks only what drops after you press Start, with a calm 60-second ramp so early spikes do not skew your rate. Uses prices from TSM, Auctionator, Auctioneer or aux (or vendor prices alone), never values items below vendor, and subtracts the 5% auction cut, repair costs and optional consumables. Sessions keep running across `/reload`, disconnects and quick alt swaps.
- **Lockouts and run times:** Account-wide 5 instances per hour tracker with the next open slot countdown, per-dungeon run timer with personal bests, one-click reset button, and automatic group reset sync when your leader also runs HIVE Farm.
- **One-click disenchant and vendor sell:** Enchanters get a combat-safe HUD button whenever disenchanting session loot pays more than vendor or AH. At merchants, farmed vendor loot sells in safe 12-slot batches even after the session ends. Your own gear and epics are never touched.
- **Spot comparison:** Compare your dungeons and open-world zones side by side in the Stats tab, split into gold already in your bags and estimated AH or disenchant value.
- **Flexible HUD:** Switch anytime between the Compact HUD, Slim Micro Bar or box-free Frameless mode, with optional Gold Goal progress, 20g+ big-drop alerts, AFK and city auto-pause, a one-page quick tour, and full English and German (`deDE`) support.

## 0.1.0 (2026-12-08)

- Initial internal guild build for WoW Forever (`16001`).
