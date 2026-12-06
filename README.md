# TrepArmory

An addon for **WoW: Forever** (Interface 16001) built around Blizzard's own **Equipment Manager** sets.

- **Automatic swaps.** Rules equip a whole set, or just trinkets or weapons, while their conditions hold: for example Carrot on a Stick in Trinket 1 while mounted, a set for Cat Form vs Bear Form, or one per specialization. When a rule stops matching, what you had on comes back.
- **Bank moves.** When you open the bank, a small TrepArmory panel opens beside it. One click moves a set's items from your bags into the bank, and another brings them back. Items you're wearing are never taken off.
- **Armory Bar.** A small floating bar: hover the first button to pick an equipment set, hover a trinket or weapon button to swap in another item from your bags, and click a slot to use it. You can add any equipment slot to it.
- **Saved action bar layouts (optional).** Save your bars under a name and load them whenever you like. A layout is not tied to gear. If you want it to follow a set, turn that on for that layout.

Gear always lives in Blizzard's sets. TrepArmory stores only your rules and bar layouts, and keeps them pointing at the right set through renames and delete-and-recreate.

## Using it

| Where | What |
|---|---|
| `/ta`, the addon compartment button, the **TrepArmory button** under the character sheet's side tabs, or the gear on the Armory Bar | The TrepArmory window. The navigation on the left has **Equipment sets** and **Trinket & weapon sets** (Gear), **Rules** (Automation), **Bar layouts** (Action bars) and **Settings** (Armory Bar, Bank and General tabs). It opens on **Equipment sets**: every Equipment Manager set with its items, and a colored strip under each item showing where it is (equipped, bags, bank, missing). |
| Armory Bar (always on screen) | Sets button + trinket and weapon slots; `/ta bar` shows/hides it, `/ta bar lock` / `unlock` |
| Bank panel (opens with the bank) | Every set with **Equip** / **To Bank** / **To Bags** |
| Character pane → Equipment Manager (bank open) | **To Bank** / **From Bank** under Blizzard's Equip / Save act on the selected set |
| `/ta equip <set>` | Equip a set |
| `/ta deposit <set>` / `/ta withdraw <set>` | Move a set's items into / out of the bank (bank must be open) |
| `/ta savebars <name>` / `/ta loadbars <name>` | Save / load a named action bar layout |
| `/ta rules on\|off` | Pause or resume automatic swaps (also a button under the window's navigation) |
| `/ta config` | Open Settings (also in the game's Settings → AddOns list) |
| `/ta status` | Active rule, the set it will return to, and anything waiting for combat to end |

### Rules

The **Rules** page lists your rules on the left. The first match wins, and each row's arrows move a rule up or down. **New** and **Delete** are underneath. Selecting a rule opens it on the right:

- **Name** and **Enabled**, plus a live *true right now* / *false right now* readout.
- **Then**: *Equip a full set* (an Equipment Manager set), *Equip trinkets*, or *Equip weapons* (a set from the **Trinket & weapon sets** page).
- **Conditions**, one per row: `[condition ▾] [If … / If not … ▾] [value]`. All of them must be true. **+ Add condition** adds a row and **×** removes one.
- **Save** keeps your edits; **Revert** throws them away. Nothing changes until you save. Switching to another rule with unsaved edits asks first.

The available conditions are:

- **Mounted**, **Swimming**, **In combat**, **Resting**
- **Group** → Any group, Party (5-player), Raid group
- **Instance** → Dungeon, Raid
- **PvP** → Battleground, Arena
- **Stance / form**: pick from the forms or stances you know (Cat Form, Bear Form, Battle Stance, Stealth…). It is stored by spell, so it keeps matching when learning a new form shifts your stance bar.
- **Specialization**: Primary or Secondary
- **Zone / subzone**: exact names, comma-separated
- **Lua test**: for anything else

Examples:
- *Riding*: Mounted → If mounted → equip "Riding" (carrot trinket, spurs)
- *Cat*: Stance / form → If in form / stance → Cat Form → equip "Feral DPS"
- *Healing*: Specialization → If using specialization → Secondary → equip "Resto"

Full-set, trinket and weapon rules are checked separately, and the first match of each kind wins. That way a trinket rule (Carrot on a Stick while mounted) works on top of whichever set you're wearing. If a set swap replaces the carrot while the rule still holds, the carrot goes back on. TrepArmory only acts when the matching rule *changes*, so it won't undo a manual swap while a rule is still in effect.

### Trinket & weapon sets

Trinket-only and weapon-only sets for rules to use. Give one a name, pick **Trinkets** or **Weapons**, and choose an item for each slot from what you're wearing or carrying, or *Leave unchanged*. **Use what I'm wearing** fills the slots from your current gear. **Save** keeps it. Trinket swaps in combat wait until combat ends (a game rule); weapons swap right away.

### Armory Bar

A small bar that stays on screen. It starts unlocked in the middle of the screen; drag it where you want and lock it.

- **Settings button** (gear, on by default; can be turned off in Settings → Armory Bar): opens TrepArmory.
- **Sets button (always there):** hover it to see your equipment sets as a list; click one to equip it.
- **Slot buttons:** trinkets, main hand and off hand by default. Each shows what's equipped. Hover one to see a list of the other items in your bags that fit (and, for trinkets and rings, the one in the other slot), and click one to equip it. The list opens to the right (to the left only when the bar is near the right edge of the screen), upwards in the lower half of the screen and downwards in the upper half. The tooltip of the item you hover sits on top of the list (below it when the list grows downwards), with the comparison against what you're wearing ("Equipped" tooltips) beside it, never over the list. Comparisons only show for items in the list, not for the item you're already wearing; and is off by default; turn it on in Settings → Armory Bar. Clicking the slot button itself uses the item, the same as `/use 13`.
- **Off hand** only shows while you aren't wielding a two-hander, unless *Always show the off-hand slot* is on.
- In combat, weapons swap right away. Trinkets and armor go on as soon as combat ends, because the game doesn't allow those swaps mid-fight.

In **Settings → Armory Bar** (`/ta config`) you can:
- show or hide the bar,
- lock or unlock it. Unlocked, a six-dot grip appears on its left edge (top edge when vertical) to drag it by, with a gold outline; locked, both disappear,
- run it **horizontally or vertically**,
- wrap it: **Buttons per row** (per column when vertical) makes a grid; *All* keeps one line,
- set the **button size** (20–64 px), the **spacing** between buttons (0–16 px) and the **scale** (50–200%). Each has a slider for big changes and − / + buttons for single steps (Shift-click for five), and shows the exact value,
- **Reset position** and **Reset layout** (horizontal, one row, 36 px, 4 px, 100%),
- tick any equipment slot to add it to the bar. The bar grows and shrinks to fit.

Other addons can add their own button at the end of the bar (TrepGathering's gathering button, for example). Settings → Armory Bar lists them under *From other addons*.

Because the slot buttons can use items, the bar only rearranges itself out of combat: a change made mid-fight applies when combat ends.

### Bank

With your bank open, **Equip** equips a set, **To Bank** moves a set's items from your bags into your character bank tabs. **To Bags** (or **From Bank**) moves the set's banked items into your bags; equip the set afterwards, or let a rule do it.

- **Worn items stay on.** If the set shares pieces with what you're wearing (say Resto and Cat share a ring), only the pieces in your bags go to the bank. If you're wearing the whole set, a message asks you to equip the set you want to wear first.
- Items move one at a time, so a full set takes a couple of seconds. The move stops if you close the bank or enter combat, and a chat summary lists anything that couldn't move (for example, because the bank or bags are full).

**The bank panel** opens at the bank window's right side, top end. **Settings → Bank** lets you:
- turn it off, and turn off the To Bank / From Bank buttons under the Equipment Manager,
- choose from 12 positions: Top Left / Center / Right, Bottom Left / Center / Right, Left Top / Center / Bottom, Right Top / Center / Bottom,
- **Unlock** it (or click the key on its title bar) and drag it anywhere. A dragged position is remembered, and stays put after you lock it again. Picking a side or **Reset position** attaches it to the bank window again.

It attaches to whichever bank window is open: Blizzard's, EllesmereUI's, or a bag addon's (Baganator, Bagnon…), which it finds as the large visible window with "bank" in its name. `/ta bankframe` (or Settings → Bank) shows which window it attached to. If none is found it opens in a default spot; unlock it and drag it where you want.

### Look

TrepArmory has the same two looks as TrepGathering. **WoW Forever** uses the game's own dialog, tooltip and button art: gold on dark stone. **EllesmereUI** styles TrepArmory through EllesmereUI's skinning API, including your accent color and font. **Automatic** (the default) uses EllesmereUI's look when it's loaded and WoW Forever otherwise. Change it in **Settings → General → Look**, then reload your UI. EllesmereUI can turn third-party skinning off per addon (*Blizzard Skins+ → Window Skins → Third-Party Addons*); if TrepArmory looks unstyled, check that setting.

### Action bar layouts

The **Bar layouts** page saves your current bars under a name. **Load**, **Update** (overwrite with your current bars), rename and delete are all there. A layout never loads on its own unless you tick *Load automatically when this set is equipped* and choose a set for it.

## In combat

Armor can't be changed in combat, and bars can't be edited then either. A rule that matches mid-fight (say, shifting from Cat to Bear) swaps your gear as soon as combat ends. If several swaps queue up, only the latest one runs.

## Status

The code targets the Forever client's real API. Every function it calls was checked against Blizzard's UI source for the Forever client. It passes lint and an offline test suite that mocks the game API (`lua5.1 tests/run.lua`), and has been tested in game since 0.1.1. Report bugs as issues.

Known gaps:
- No in-combat weapon-only swap. The whole set waits for combat to end.
- Bank moves use your character bank tabs only, not the account bank.
- On bar layouts: flyout buttons aren't restored, and a mount hidden by a Mount Journal filter is skipped.

## For addon authors

Other addons can put a button on the Armory Bar through `TrepArmory.BarButtons` (TrepArmory 0.2.0 and later). Buttons aren't saved: register yours every session, at `PLAYER_LOGIN` or later.

```lua
local api = TrepArmory and TrepArmory.BarButtons
if api and (api.apiVersion or 0) >= 1 then
    api:Add("MyAddon", {
        icon = "Interface\\Icons\\INV_Misc_QuestionMark",   -- required: texture path or file ID
        onClick = function(button, mouseButton) end,         -- required: "LeftButton" / "RightButton"
        tooltip = function(tooltip) tooltip:SetText("My addon") end,
        active = function() return false end,               -- true: glowing border
        desaturated = function() return false end,          -- true: greyed-out icon
        label = function() return "12:34" end,              -- short text on the icon; "" hides it
    })
end
```

| Call | What it does |
|---|---|
| `BarButtons.apiVersion` | `1` |
| `BarButtons:Add(id, spec)` | Adds your button and returns `true`. `id` is a unique string, such as your addon's name. Adding the same `id` again replaces its spec and keeps its place. `icon` and `onClick` are required; the rest are optional. |
| `BarButtons:Remove(id)` | Removes the button. |
| `BarButtons:Refresh(id)` | Re-reads `icon`, `active`, `desaturated` and `label` for that button; `Refresh()` with no id refreshes all of them. It's cheap and safe in combat, so calling it once a second is fine. |

- Buttons go after the equipment slot buttons, in the order they were added, at the bar's button size. They follow the bar's show/hide, scale, orientation and lock.
- For `tooltip`, TrepArmory sets the tooltip's owner (the same anchor as its other bar buttons) and shows it; your function only fills it.
- They're plain (non-secure) buttons. Adding or removing one rearranges the bar, which waits until combat ends.
- Every call into your spec is protected: an error is reported once in chat and can't break the bar.

The full reference is at the top of `ArmoryBar.lua`.

## Install (from source)

Clone or download this repository into the Forever client's `Interface/AddOns` folder as `TrepArmory`. The folder name must match the `.toc`.

## Development

```
luacheck .            # lint (config in .luacheckrc)
lua5.1 tests/run.lua  # offline logic tests
```
