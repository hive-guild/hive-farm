# Changelog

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
