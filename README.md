# TrepArmory

An addon for **WoW: Forever** (Interface 16001) built around Blizzard's own **Equipment Manager** sets.

- **Automatic set swaps.** Rules equip a set while their conditions hold, for example when you're mounted, in Cat Form vs Bear Form, or on your Primary vs Secondary specialization. When a rule stops matching, the set you were wearing comes back.
- **Bank moves.** When you open the bank, a small TrepArmory panel opens beside it. One click moves a set's items from your bags into the bank, and another brings them back. Items you're wearing are never taken off.
- **Saved action bar layouts (optional).** Save your bars under a name and load them whenever you like. A layout is not tied to gear. If you want it to follow a set, turn that on for that layout.

Gear always lives in Blizzard's sets. TrepArmory stores only your rules and bar layouts, and keeps them pointing at the right set through renames and delete-and-recreate.

## Using it

| Where | What |
|---|---|
| `/ta` (or the addon compartment button) | Window with the **Sets**, **Rules**, **Action Bars** and **Options** tabs |
| Bank panel (opens with the bank) | Every set with **To Bank** / **To Bags** |
| Character pane → Equipment Manager (bank open) | **To Bank** / **From Bank** under Blizzard's Equip / Save act on the selected set |
| `/ta equip <set>` | Equip a set |
| `/ta deposit <set>` / `/ta withdraw <set>` | Move a set's items into / out of the bank (bank must be open) |
| `/ta savebars <name>` / `/ta loadbars <name>` | Save / load a named action bar layout |
| `/ta rules on\|off` | Pause or resume automatic swaps |
| `/ta status` | Active rule, the set it will return to, and anything waiting for combat to end |

### Rules

Each rule has an **Equip set** and a list of conditions. You can set each condition to **Yes**, **No** or **—** (ignored). A rule matches when every condition that is set holds, and a rule with no conditions never matches. Rules are checked top to bottom and the first match wins. TrepArmory only acts when the matching rule *changes*, so it won't undo a manual swap while a rule is still in effect.

The available conditions are:

- **Mounted**, **Swimming**, **In combat**, **Resting**
- **In a group**, **In a raid group**
- **In a dungeon**, **In a raid instance**, **In a battleground**, **In an arena**
- **Stance / form**: pick from the forms or stances you know (Cat Form, Bear Form, Battle Stance, Stealth…). It is stored by spell, so it keeps matching when learning a new form shifts your stance bar.
- **Specialization**: Primary or Secondary
- **Zone / subzone**: exact names, comma-separated
- **Lua test**: for anything else

Examples:
- *Riding*: Mounted = Yes → equip "Riding" (carrot trinket, spurs)
- *Cat*: Stance / form = Yes, Cat Form → equip "Feral DPS"
- *Bear*: Stance / form = Yes, Bear Form → equip "Feral Tank"
- *Healing*: Specialization = Yes, Secondary → equip "Resto"

### Bank

With your bank open, **To Bank** moves a set's items from your bags into your character bank tabs. **To Bags** (or **From Bank**) moves the set's banked items into your bags; equip the set afterwards, or let a rule do it.

- **Worn items stay on.** If the set shares pieces with what you're wearing (say Resto and Cat share a ring), only the pieces in your bags go to the bank. If you're wearing the whole set, a message asks you to equip the set you want to wear first.
- Items move one at a time, so a full set takes a couple of seconds. The move stops if you close the bank or enter combat, and a chat summary lists anything that couldn't move (for example, because the bank or bags are full).

**The bank panel** opens on the right side of the bank window. In **Options → Bank panel** you can:
- turn it off,
- attach it to the left, top or bottom side instead,
- **Unlock** it and drag it anywhere. A dragged position is remembered, and stays put after you lock it again. Picking a side or **Reset position** attaches it to the bank window again.

It attaches to Blizzard's bank window or EllesmereUI's bank. With another bag addon (Baganator, Bagnon…) it opens in a default spot; unlock it and drag it where you want.

### Theme

TrepArmory uses the default Blizzard look. If EllesmereUI is installed, **Options → Appearance → Theme → Follow EllesmereUI** styles TrepArmory's windows through EllesmereUI's skinning API, including your accent color and font. Reload your UI after changing the theme. EllesmereUI can turn third-party skinning off per addon (*Blizzard Skins+ → Window Skins → Third-Party Addons*); if TrepArmory looks unstyled, check that setting.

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
