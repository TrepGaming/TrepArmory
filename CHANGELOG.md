# Changelog

## v0.1.1

- Fix: dismounting with a trinket rule (e.g. Carrot on a Stick) and a "not mounted" set rule no longer greys out both trinkets. The trinket restore now waits for the Equipment Manager swap to finish and for item locks to clear, and leaves any slot the new set changed.
- Fix: a set swap that finishes in the same pass that ends a trinket/weapon rule no longer puts the rule's item back on.
- Fix: a trinket/weapon swap still waiting on an item lock is dropped once its rule ends, so the carrot can't land after you dismount.
- Fix: on WoW: Forever, EQUIPMENT_SWAP_FINISHED arrives before the set's items move (and the move shows no item locks). TrepArmory now waits until the set actually shows as equipped (up to 2 s) before restoring trinkets or re-applying rule items. This stops the carrot coming back on every second dismount.
- Fix: the Mounted condition no longer counts a flight path (IsMounted() is true on a taxi). Rules also re-check when a flight starts and ends.
- `/ta trace`: records gear-swap decisions, swap events, item locks and UI errors to saved variables for troubleshooting.
- Single-item swaps (rules, Armory Bar) wait for item locks instead of grabbing a locked item.
- Fix (hotfix from the installed test build, now in the repo): `GetInventoryItemsForSlot` returns item links on this client, which broke Armory Bar flyout clicks and trinket/weapon rules. Links are converted to item IDs, and a failed single-item equip retries from the item's current spot before printing a message. The test mock returns links too.

## v0.1.0

- Conditional auto-equip of Blizzard Equipment Manager sets, in priority order, with restore-previous.
- Conditions: mounted, swimming, combat, resting, group (any / party / raid group), instance (dungeon / raid), PvP (battleground / arena), stance/form (picked by name, stored by spell), Primary/Secondary specialization, zone, Lua test.
- Bank moves: send a set's bagged items to the character bank, or bring banked items back to your bags. Worn items are never taken off; moving the set you're wearing asks you to equip another set first.
- Bank panel that opens beside the bank window (right by default; left, top or bottom in Options; or unlock and drag to a custom position). Attaches to Blizzard's, EllesmereUI's, or a bag addon's bank window (Baganator, Bagnon…, detected by name), and follows it if it resizes. To Bank / From Bank are also on the character pane while the bank is open.
- Optional theme that follows EllesmereUI (via its skinning API) when it's installed; the default Blizzard look otherwise.
- Armory Bar: a floating, lockable, scalable bar with an equipment-set picker and slot buttons (trinkets and weapons by default; any slot can be added). Hover to swap in items from your bags; click to use the item. The off-hand button shows only when the main hand isn't a two-hander, unless set to always show.
- Rule editor reworked: per-rule Save / Revert, conditions as `[condition] [If / If not] [value]` rows, with Group / Instance / PvP sub-menus; rules reorder with arrows on each row.
- Bank panel rows have an Equip button.
- Trinket-only and weapon-only item sets (Item Sets tab). Rules can equip one instead of a whole set, layered on top of whatever set rule is active, with the previous items restored afterwards.
- Sets tab (the default page) shows each set's items and where each one is.
- TrepArmory button on the character sheet. It and the Equipment Manager To Bank / From Bank buttons can each be turned off.
- Theme defaults to Automatic: EllesmereUI's look when it's installed.
- Named action bar layouts, saved and loaded on demand, independent of gear. Each layout can be set to load automatically when a chosen set is equipped (off by default).
- Out-of-combat queue for gear swaps and bar loads.
- Rules and layouts stay attached to sets through renames and delete-and-recreate.
- Early development builds that stored bars directly on sets are migrated to named layouts with automatic loading off.
