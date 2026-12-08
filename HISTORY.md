# TrepArmory version history

Every version, newest first.

## v0.2.2

- The Armory Bar now sits behind floating windows such as other addons' HUDs and the bags, instead of drawing its buttons over them. Its item lists still open above everything.
- Fixed a Lua error ("bad argument #1 to 'tostring'") when a trinket or weapon slot was emptied, for example during a set swap or a bank move.

## v0.2.1

- When an equipment set can't be equipped because an item stays locked, the chat message now names the item and tells you to log out to the character screen and back in (a /reload doesn't clear a stuck lock). Previously it only said "items locked or you were casting".
- Fix: if a trinket or weapon rule starts while you're already wearing its item (for example the Carrot on a Stick was left on), it now puts the trinket or weapon from your last equipped set back when the rule ends, instead of leaving the rule's item on.

## v0.2.0

- **Other addons can add buttons to the Armory Bar** through `TrepArmory.BarButtons` (API version 1). TrepGathering uses it for its gathering button. Their buttons go at the end of the bar, match its size and look, and can glow, grey out and show a short label such as a timer. An error in another addon's button is reported once in chat and can't break the bar. See "For addon authors" in the README.
- **Armory Bar layout:** horizontal or vertical, wrap into several rows or columns, and set the button size (20–64 px), spacing (0–16 px) and scale (50–200%). Each setting has a slider plus − / + buttons for single steps (Shift-click for five) and shows its exact value. Reset layout puts them back. Item lists open to the right, unless the bar is too close to the right edge of the screen; they grow upwards in the lower half of the screen and downwards in the upper half (beside a vertical bar, above or below a horizontal one). The tooltip of the item you hover sits on top of the list (below it when the list grows downwards), and the item comparison ("Equipped") tooltips sit beside it, to the right when they fit, otherwise to the left, never over the list. Comparisons only show for items in the list, not for the equipped item on the bar button itself. They're off by default; turn them on in Settings → Armory Bar. On a vertical bar the drag handle sits on top.
- **New window design, matching TrepGathering:** the WoW Forever look (gold on dark stone), the version in the title, and navigation on the left: Equipment sets, Trinket & weapon sets, Rules, Bar layouts and Settings. Settings has Armory Bar, Bank and General tabs, with explanations in the tooltips. Buttons under the navigation pause or resume rules and show or hide the Armory Bar.
- The look options are now Automatic, WoW Forever and EllesmereUI (Settings → General). The Armory Bar, its lists, the bank panel and the character sheet button use the new look too.
- The bank panel has a key on its title bar to unlock and lock it.
- The window remembers where you dragged it; Settings → General → Reset window positions puts the window, the Armory Bar and the bank panel back.
- `/ta config` opens Settings, and TrepArmory has an entry in the game's Settings → AddOns list.
- Fix: the item tooltip beside an open Armory Bar list no longer disappears when your bags update.

## v0.1.1

- Fix: dismounting with a trinket rule (e.g. Carrot on a Stick) and a "not mounted" set rule no longer greys out both trinkets. The trinket restore now waits for the Equipment Manager swap to finish and for item locks to clear, and leaves any slot the new set changed.
- Fix: a set swap that finishes in the same pass that ends a trinket/weapon rule no longer puts the rule's item back on.
- Fix: a trinket/weapon swap still waiting on an item lock is dropped once its rule ends, so the carrot can't land after you dismount.
- Fix: on WoW: Forever, EQUIPMENT_SWAP_FINISHED arrives before the set's items move (and the move shows no item locks). TrepArmory now waits until the set actually shows as equipped (up to 2 s) before restoring trinkets or re-applying rule items. This stops the carrot coming back on every second dismount.
- Fix: the Mounted condition no longer counts a flight path (IsMounted() is true on a taxi). Rules also re-check when a flight starts and ends.
- `/ta trace`: records gear-swap decisions, swap events, item locks and UI errors to saved variables for troubleshooting.
- Single-item swaps (rules, Armory Bar) wait for item locks instead of grabbing a locked item.
- Fix: `GetInventoryItemsForSlot` returns item links on this client, which broke Armory Bar flyout clicks and trinket/weapon rules. Links are converted to item IDs, and a failed single-item equip retries from the item's current spot before printing a message.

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
