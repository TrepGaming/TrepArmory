## v0.1.1

- Fix: dismounting with a trinket rule (e.g. Carrot on a Stick) and a "not mounted" set rule no longer greys out both trinkets. The trinket restore now waits for the Equipment Manager swap to finish and for item locks to clear, and leaves any slot the new set changed.
- Fix: a set swap that finishes in the same pass that ends a trinket/weapon rule no longer puts the rule's item back on.
- Fix: a trinket/weapon swap still waiting on an item lock is dropped once its rule ends, so the carrot can't land after you dismount.
- Fix: on WoW: Forever, EQUIPMENT_SWAP_FINISHED arrives before the set's items move (and the move shows no item locks). TrepArmory now waits until the set actually shows as equipped (up to 2 s) before restoring trinkets or re-applying rule items. This stops the carrot coming back on every second dismount.
- Fix: the Mounted condition no longer counts a flight path (IsMounted() is true on a taxi). Rules also re-check when a flight starts and ends.
- `/ta trace`: records gear-swap decisions, swap events, item locks and UI errors to saved variables for troubleshooting.
- Single-item swaps (rules, Armory Bar) wait for item locks instead of grabbing a locked item.
- Fix: `GetInventoryItemsForSlot` returns item links on this client, which broke Armory Bar flyout clicks and trinket/weapon rules. Links are converted to item IDs, and a failed single-item equip retries from the item's current spot before printing a message.
