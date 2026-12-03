# Changelog

## v0.1.0 (unreleased)

- Conditional auto-equip of Blizzard Equipment Manager sets, in priority order, with restore-previous.
- Conditions: mounted, swimming, combat, resting, group, raid group, dungeon, raid, battleground, arena, stance/form (picked by name, stored by spell), Primary/Secondary specialization, zone, Lua test.
- Bank moves: send a set's worn and bagged items to the character bank, or bring banked items back to your bags. Also available as To Bank / From Bank buttons on the character pane while the bank is open.
- Named action bar layouts, saved and loaded on demand, independent of gear. Each layout can be set to load automatically when a chosen set is equipped (off by default).
- Out-of-combat queue for gear swaps and bar loads.
- Rules and layouts stay attached to sets through renames and delete-and-recreate.
- Early development builds that stored bars directly on sets are migrated to named layouts with automatic loading off.
