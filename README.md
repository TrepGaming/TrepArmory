# TrepArmory

An addon for **WoW: Forever** (Interface 16001) that builds on Blizzard's own **Equipment Manager** rather than replacing it:

- **Action bars belong to sets.** Save your current bars onto any Equipment Manager set. When that set is equipped, by any route (the character pane, `/equipset`, an equipment-set button on your bars, or a TrepArmory rule), its bars load too.
- **Conditional auto-equip.** Ordered rules equip a set while their conditions hold, then put back what you were wearing when they stop.
- **No second set list.** Gear lives in Blizzard's sets. TrepArmory only stores the extra data (bars, rules), keyed to the set and kept in sync through renames, deletes and re-creates.

## Using it

| Where | What |
|---|---|
| Character pane → Equipment Manager | **Save Bars** / **Load Bars** under Blizzard's Equip / Save act on the selected set |
| `/ta` (or the addon compartment button) | Window with the **Sets & Bars**, **Rules** and **Options** tabs |
| `/ta save <set>` | Save current bars to a set |
| `/ta load <set>` | Load a set's bars without changing gear |
| `/ta equip <set>` | Equip a set (its bars follow) |
| `/ta rules on\|off` | Pause or resume automatic swaps |
| `/ta status` | Active rule, the set it will return to, and anything waiting for combat to end |

### Rule conditions

Mounted, Swimming, In combat, Resting, In a group, In a raid group, In a dungeon, In a raid instance, In a battleground, In an arena, Stance/form #, Talent group (1 = primary, 2 = secondary), Zone/subzone (exact names, comma-separated), and a Lua test.

Each condition can be set to **Yes**, **No** or **—** (ignored). A rule matches when every condition that is set holds, and a rule with no conditions never matches. Rules are checked top to bottom and the first match wins. TrepArmory only acts when the matching rule *changes*, so it won't undo a manual swap while a rule is still in effect.

Example: *Riding gear*, Mounted = Yes → equip "Riding" (carrot trinket, spurs). Dismount and your previous set comes back.

## How it behaves in combat

Armor can't be changed in combat, and placing actions on bars is blocked then too. Swaps and bar loads that happen during a fight are queued and run when combat ends. If several are queued, only the latest one runs. A "Will equip … when combat ends" message tells you when this happens.

## Status: v0.1, not yet tested in game

The code targets the Forever client's real API. Every function it calls was checked against Blizzard's UI source for build 1.60.1 (71139). It passes lint and an offline test suite that mocks the game API (`lua5.1 tests/run.lua`). It has **not** been run in the Forever client yet, so expect rough edges, especially in the window layout. Report bugs as issues.

Known gaps in v0.1:
- Flyout buttons (e.g. portal flyouts) on bars aren't restored. They're reported as skipped.
- Mounts are found through the Mount Journal's visible list. If a journal filter hides a mount, it's skipped.
- There's no in-combat weapon-only swap. The whole set waits for combat to end.
- "Highest rank" lookup goes by spell name. This hasn't been verified against every class spell on Forever.

## Install (from source)

Clone or download this repository into the Forever client's `Interface/AddOns` folder as `TrepArmory` (the folder name must match the `.toc`).

## Development

```
luacheck .            # lint (config in .luacheckrc)
lua5.1 tests/run.lua  # offline logic tests
```
