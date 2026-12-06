## v0.2.0

- **Other addons can add buttons to the Armory Bar** through `TrepArmory.BarButtons` (API version 1). TrepGathering uses it for its gathering button. Their buttons go at the end of the bar, match its size and look, and can glow, grey out and show a short label such as a timer. An error in another addon's button is reported once in chat and can't break the bar. See "For addon authors" in the README.
- **Armory Bar layout:** horizontal or vertical, wrap into several rows or columns, and set the button size (20–64 px), spacing (0–16 px) and scale (50–200%). Each setting has a slider plus − / + buttons for single steps (Shift-click for five) and shows its exact value. Reset layout puts them back. On a vertical bar the item lists open beside the bar, the tooltips go further out, and the drag handle sits on top.
- **New window design, matching TrepGathering:** the WoW Forever look (gold on dark stone), the version in the title, cards along the top for the set you're wearing, rules, the bank and the Armory Bar, and navigation on the left: Equipment sets, Trinket & weapon sets, Rules, Bar layouts and Settings. Settings has Armory Bar, Bank and General tabs, with explanations in the tooltips. Buttons under the navigation pause or resume rules and show or hide the Armory Bar.
- The look options are now Automatic, WoW Forever and EllesmereUI (Settings → General). The Armory Bar, its lists, the bank panel and the character sheet button use the new look too.
- The bank panel has a key on its title bar to unlock and lock it.
- The window remembers where you dragged it; Settings → General → Reset window positions puts the window, the Armory Bar and the bank panel back.
- `/ta config` opens Settings, and TrepArmory has an entry in the game's Settings → AddOns list.
- Fix: the item tooltip beside an open Armory Bar list no longer disappears when your bags update.
