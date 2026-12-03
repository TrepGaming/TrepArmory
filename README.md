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
| `/ta`, the addon compartment button, or the **TrepArmory button** under the character sheet's side tabs, or the gear on the Armory Bar | Window with the **Sets**, **Trinket / Weapon Sets**, **Rules**, **Action Bars**, **Armory Bar** and **Options** tabs. It opens on **Sets**: every Equipment Manager set with its items, and a colored strip under each item showing where it is (equipped, bags, bank, missing). |
| Armory Bar (always on screen) | Sets button + trinket and weapon slots; `/ta bar` shows/hides it, `/ta bar lock` / `unlock` |
| Bank panel (opens with the bank) | Every set with **Equip** / **To Bank** / **To Bags** |
| Character pane → Equipment Manager (bank open) | **To Bank** / **From Bank** under Blizzard's Equip / Save act on the selected set |
| `/ta equip <set>` | Equip a set |
| `/ta deposit <set>` / `/ta withdraw <set>` | Move a set's items into / out of the bank (bank must be open) |
| `/ta savebars <name>` / `/ta loadbars <name>` | Save / load a named action bar layout |
| `/ta rules on\|off` | Pause or resume automatic swaps |
| `/ta status` | Active rule, the set it will return to, and anything waiting for combat to end |

### Rules

The **Rules** tab lists your rules on the left. The first match wins, and each row's arrows move a rule up or down. **New** and **Delete** are underneath. Selecting a rule opens it on the right:

- **Name** and **Enabled**, plus a live *true right now* / *false right now* readout.
- **Then**: *Equip a full set* (an Equipment Manager set), *Equip trinkets*, or *Equip weapons* (a set from the **Trinket / Weapon Sets** tab).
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

### Trinket / Weapon Sets

Trinket-only and weapon-only sets for rules to use. Give one a name, pick **Trinkets** or **Weapons**, and choose an item for each slot from what you're wearing or carrying, or *Leave unchanged*. **Use what I'm wearing** fills the slots from your current gear. **Save** keeps it. Trinket swaps in combat wait until combat ends (a game rule); weapons swap right away.

### Armory Bar

A small bar that stays on screen. It starts unlocked in the middle of the screen; drag it where you want and lock it.

- **Settings button** (gear, on by default; can be turned off in the Armory Bar tab): opens TrepArmory.
- **Sets button (always there):** hover it to see your equipment sets as a list; click one to equip it.
- **Slot buttons:** trinkets, main hand and off hand by default. Each shows what's equipped. Hover one to see a list of the other items in your bags that fit (and, for trinkets and rings, the one in the other slot), and click one to equip it. Tooltips open beside the list, not over it, with the usual comparison against what you're wearing. Clicking the slot button itself uses the item, the same as `/use 13`.
- **Off hand** only shows while you aren't wielding a two-hander, unless *Always show the off-hand slot* is on.
- In combat, weapons swap right away. Trinkets and armor go on as soon as combat ends, because the game doesn't allow those swaps mid-fight.

In **/ta → Armory Bar** you can:
- show or hide the bar,
- lock or unlock it. Unlocked, a six-dot grip appears on its left edge to drag it by, with a gold outline; locked, both disappear.
- set its scale,
- reset its position,
- tick any equipment slot to add it to the bar. The bar grows and shrinks to fit.

Because the slot buttons can use items, the bar only rearranges itself out of combat.

### Bank

With your bank open, **Equip** equips a set, **To Bank** moves a set's items from your bags into your character bank tabs. **To Bags** (or **From Bank**) moves the set's banked items into your bags; equip the set afterwards, or let a rule do it.

- **Worn items stay on.** If the set shares pieces with what you're wearing (say Resto and Cat share a ring), only the pieces in your bags go to the bank. If you're wearing the whole set, a message asks you to equip the set you want to wear first.
- Items move one at a time, so a full set takes a couple of seconds. The move stops if you close the bank or enter combat, and a chat summary lists anything that couldn't move (for example, because the bank or bags are full).

**The bank panel** opens at the bank window's right side, top end. The **Bank** tab lets you:
- turn it off, and turn off the To Bank / From Bank buttons under the Equipment Manager,
- choose from 12 positions: Top Left / Center / Right, Bottom Left / Center / Right, Left Top / Center / Bottom, Right Top / Center / Bottom,
- **Unlock** it and drag it anywhere. A dragged position is remembered, and stays put after you lock it again. Picking a side or **Reset position** attaches it to the bank window again.

It attaches to whichever bank window is open: Blizzard's, EllesmereUI's, or a bag addon's (Baganator, Bagnon…), which it finds as the large visible window with "bank" in its name. `/ta bankframe` (or the Options tab) shows which window it attached to. If none is found it opens in a default spot; unlock it and drag it where you want.

### Theme

TrepArmory uses the default Blizzard look (the Armory Bar uses a simple dark style). If EllesmereUI is installed, **Options → Appearance → Theme → Follow EllesmereUI** styles TrepArmory's windows through EllesmereUI's skinning API, including your accent color and font. Reload your UI after changing the theme. EllesmereUI can turn third-party skinning off per addon (*Blizzard Skins+ → Window Skins → Third-Party Addons*); if TrepArmory looks unstyled, check that setting.

### Action bar layouts

The **Action Bars** tab saves your current bars under a name. **Load**, **Update** (overwrite with your current bars), rename and delete are all there. A layout never loads on its own unless you tick *Load automatically when this set is equipped* and choose a set for it.

## In combat

Armor can't be changed in combat, and bars can't be edited then either. A rule that matches mid-fight (say, shifting from Cat to Bear) swaps your gear as soon as combat ends. If several swaps queue up, only the latest one runs.

## Status: not yet tested in game

The code targets the Forever client's real API. Every function it calls was checked against Blizzard's UI source for build 1.60.1 (71139). It passes lint and an offline test suite that mocks the game API (`lua5.1 tests/run.lua`). It has **not** been run in the Forever client yet, so expect rough edges, especially in the window layout. Report bugs as issues.

Known gaps:
- No in-combat weapon-only swap. The whole set waits for combat to end.
- Bank moves use your character bank tabs only, not the account bank.
- On bar layouts: flyout buttons aren't restored, and a mount hidden by a Mount Journal filter is skipped.

## Install (from source)

Clone or download this repository into the Forever client's `Interface/AddOns` folder as `TrepArmory`. The folder name must match the `.toc`.

## Development

```
luacheck .            # lint (config in .luacheckrc)
lua5.1 tests/run.lua  # offline logic tests
```
