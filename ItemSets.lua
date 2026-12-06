-- TrepArmory: Item Sets
-- Small sets that cover only trinkets or only weapons (e.g. "Riding": Carrot on
-- a Stick in Trinket 1, Trinket 2 left alone). Rules can equip one instead of a
-- whole Equipment Manager set; when the rule ends, the items that were there
-- before go back. Also home to the shared single-item equip helpers (ns.Gear)
-- used by the Armory Bar.

local _, ns = ...
local ItemSets = {}
ns.ItemSets = ItemSets
local Gear = {}
ns.Gear = Gear

ItemSets.KINDS = {
    trinket = { label = "Trinkets", slots = { 13, 14 } },
    weapon  = { label = "Weapons",  slots = { 16, 17, 18 } },
}
ItemSets.SLOT_LABELS = { [13] = "Trinket 1", [14] = "Trinket 2", [16] = "Main Hand", [17] = "Off Hand",
                         [18] = "Ranged" }
local IN_COMBAT_OK = { [16] = true, [17] = true, [18] = true }   -- INVSLOTS_EQUIPABLE_IN_COMBAT
local STEP_DELAY = 0.3   -- between swaps of a multi-slot set, so item locks clear
local LOCK_WAIT = 0.2    -- poll interval while an item or set swap is still in flight
local MAX_LOCK_WAITS = 25

---------------------------------------------------------------------------
-- Gear: find and equip single items
---------------------------------------------------------------------------

-- Items that fit invSlot, from your bags or the paired worn slot (the other
-- trinket / ring). Bank items aren't included.
function Gear:Candidates(invSlot)
    local found, list = {}, {}
    GetInventoryItemsForSlot(invSlot, found)
    for location, item in pairs(found) do
        -- The retail client fills this table with item links, not item IDs
        -- (Blizzard's own tutorials pass the values to C_Item.GetItemInfo), so
        -- turn each one into a numeric itemID before comparing it to anything.
        local itemID = type(item) == "number" and item or C_Item.GetItemInfoInstant(item)
        local d = ns.Bank.Decode(location)
        local entry = { location = location, itemID = itemID, link = type(item) == "string" and item or nil }
        if d.isBags and not d.isBank then
            entry.bag, entry.slot = d.bag, d.slot
        elseif d.isPlayer and not d.isBags and d.slot ~= invSlot then
            entry.invSlot = d.slot
        end
        if itemID and (entry.bag or entry.invSlot) then table.insert(list, entry) end
    end
    table.sort(list, function(a, b) return a.location < b.location end)
    return list
end

function Gear:Find(itemID, invSlot)
    for _, entry in ipairs(self:Candidates(invSlot)) do
        if entry.itemID == itemID then return entry end
    end
end

local function doEquip(entry, invSlot)
    ClearCursor()
    if entry.bag then
        if C_Container.GetContainerItemID(entry.bag, entry.slot) ~= entry.itemID then return false end
        C_Container.PickupContainerItem(entry.bag, entry.slot)
    else
        if GetInventoryItemID("player", entry.invSlot) ~= entry.itemID then return false end
        PickupInventoryItem(entry.invSlot)
    end
    -- If the pickup didn't take (item locked), don't lift the worn item onto the cursor.
    if not CursorHasItem() then
        ns:Trace("Gear: pickup of %s from %s refused; %s", tostring(entry.itemID),
            entry.bag and (entry.bag .. "/" .. entry.slot) or ("inv " .. tostring(entry.invSlot)), ns:TraceGear())
        ClearCursor()
        return false
    end
    PickupInventoryItem(invSlot)   -- equips it; whatever was there goes where it came from
    ns:Trace("Gear: placed %s into %d; %s", tostring(entry.itemID), invSlot, ns:TraceGear())
    ClearCursor()                  -- if the game refused, put it back
    return true
end

-- Equip a specific candidate entry. Trinkets and armor wait for combat to end.
function Gear:EquipEntry(entry, invSlot)
    if InCombatLockdown() and not IN_COMBAT_OK[invSlot] then
        ns:RunOutOfCombat("slot" .. invSlot, function()
            -- re-find it: bags may have shifted during the fight
            local fresh = Gear:Find(entry.itemID, invSlot)
            if fresh then doEquip(fresh, invSlot) end
        end)
        ns:Announce("Will equip %s when combat ends.", C_Item.GetItemNameByID(entry.itemID) or "item")
        return
    end
    if not doEquip(entry, invSlot) then
        -- the item moved since the list was built; try where it is now
        local fresh = Gear:Find(entry.itemID, invSlot)
        if not (fresh and doEquip(fresh, invSlot)) then
            ns:Print("Couldn't equip %s: it's no longer where it was.", C_Item.GetItemNameByID(entry.itemID) or "item")
        end
    end
end

-- Equip an item by ID into invSlot if it isn't there already. Returns false if
-- it can't be found in your bags or other slot.
function Gear:EquipItem(itemID, invSlot)
    if GetInventoryItemID("player", invSlot) == itemID then return true end
    local entry = self:Find(itemID, invSlot)
    if not entry then return false end
    self:EquipEntry(entry, invSlot)
    return true
end

-- Is the worn item, or the item we'd pick up, mid-move?
local function busy(invSlot, entry)
    if ns.Sets:IsSwapping() or IsInventoryItemLocked(invSlot) then return true end
    if entry and entry.bag then
        local info = C_Container.GetContainerItemInfo(entry.bag, entry.slot)
        return info and info.isLocked or false
    end
    return entry and entry.invSlot and IsInventoryItemLocked(entry.invSlot) or false
end

-- Equip { [invSlot] = itemID, ... } one slot at a time. Each step waits while an
-- Equipment Manager swap or an item lock is in flight, then re-checks the slot.
-- expect (optional): { [invSlot] = itemID } -- skip a slot once something other
-- than this is worn there (e.g. a set swap that landed while we waited).
-- valid (optional): function; checked before every step, so a swap that is still
-- waiting stops once whatever asked for it no longer applies (the rule ended).
function Gear:EquipMany(plan, label, expect, valid)
    local slots = {}
    for invSlot in pairs(plan) do table.insert(slots, invSlot) end
    table.sort(slots)
    local missing = {}
    local i, waits = 0, 0
    local function nextStep(again)
        if not again then i = i + 1; waits = 0 end
        if valid and not valid() then
            ns:Trace("Gear[%s]: no longer wanted; stopping", label or "?")
            return
        end
        local invSlot = slots[i]
        if not invSlot then
            if #missing > 0 then
                ns:Print("%s: couldn't find %s in your bags.", label or "Swap", table.concat(missing, ", "))
            end
            return
        end
        local itemID = plan[invSlot]
        local worn = GetInventoryItemID("player", invSlot)
        if expect and expect[invSlot] ~= nil and worn ~= expect[invSlot] and worn ~= itemID
            and not IsInventoryItemLocked(invSlot) then
            ns:Trace("Gear[%s]: slot %d now holds %s, not %s; leaving it", label or "?", invSlot, tostring(worn),
                tostring(expect[invSlot]))
            nextStep()   -- someone else changed this slot; leave it
        elseif worn ~= itemID then
            if not InCombatLockdown() and busy(invSlot, self:Find(itemID, invSlot)) and waits < MAX_LOCK_WAITS then
                waits = waits + 1
                if waits == 1 or waits % 5 == 0 then
                    ns:Trace("Gear[%s]: slot %d busy (swapping=%s), wait %d; %s", label or "?", invSlot,
                        tostring(ns.Sets:IsSwapping()), waits, ns:TraceGear())
                end
                C_Timer.After(LOCK_WAIT, function() nextStep(true) end)
                return
            end
            ns:Trace("Gear[%s]: equip %s into %d (was %s)", label or "?", tostring(itemID), invSlot, tostring(worn))
            if not self:EquipItem(itemID, invSlot) then
                table.insert(missing, C_Item.GetItemNameByID(itemID) or ("item " .. itemID))
            end
            C_Timer.After(STEP_DELAY, nextStep)
        else
            nextStep()
        end
    end
    nextStep()
end

---------------------------------------------------------------------------
-- Item set data
---------------------------------------------------------------------------
function ItemSets:All(kind)
    local list = {}
    for _, set in ipairs(ns.char.itemSets) do
        if not kind or set.kind == kind then table.insert(list, set) end
    end
    return list
end

function ItemSets:Get(id)
    for i, set in ipairs(ns.char.itemSets) do
        if set.id == id then return set, i end
    end
end

local function copyItems(items)
    local out = {}
    for slot, it in pairs(items or {}) do out[slot] = { id = it.id, name = it.name } end
    return out
end

function ItemSets:Copy(set)
    return { id = set.id, name = set.name, kind = set.kind, items = copyItems(set.items) }
end

function ItemSets:NewDraft(kind)
    return { id = nil, name = "New " .. (kind == "weapon" and "weapon" or "trinket") .. " set",
             kind = kind or "trinket", items = {} }
end

function ItemSets:Save(draft)
    local set = draft.id and self:Get(draft.id)
    if not set then
        set = { id = ns.char.nextItemSetID }
        ns.char.nextItemSetID = set.id + 1
        table.insert(ns.char.itemSets, set)
    end
    set.name = (draft.name and draft.name ~= "") and draft.name or ("Item set " .. set.id)
    set.kind = draft.kind
    -- keep only the slots that belong to this kind
    set.items = {}
    for _, slot in ipairs(self.KINDS[set.kind].slots) do
        if draft.items[slot] then set.items[slot] = { id = draft.items[slot].id, name = draft.items[slot].name } end
    end
    ns:Fire("ITEMSETS_CHANGED")
    return set
end

function ItemSets:Delete(id)
    local _, index = self:Get(id)
    if index then
        table.remove(ns.char.itemSets, index)
        ns:Fire("ITEMSETS_CHANGED")
    end
end

-- { [invSlot] = itemID } for the slots this set changes.
function ItemSets:Plan(set)
    local plan = {}
    for slot, it in pairs(set.items or {}) do plan[slot] = it.id end
    return plan
end

function ItemSets:Equip(set, reason)
    ns:Announce("Equipping |cffffd100%s|r%s.", set.name, reason and (" (" .. reason .. ")") or "")
    Gear:EquipMany(self:Plan(set), set.name)
end

-- The items you have on now, for some slots: { [invSlot] = itemID or false }.
function ItemSets:Snapshot(slots)
    local snap = {}
    for _, slot in ipairs(slots) do snap[slot] = GetInventoryItemID("player", slot) or false end
    return snap
end

-- Wearable choices for a slot in the editor: what's on now plus what's in your bags.
function ItemSets:Choices(invSlot)
    local seen, list = {}, {}
    local worn = GetInventoryItemID("player", invSlot)
    if worn then
        seen[worn] = true
        table.insert(list, { id = worn, name = C_Item.GetItemNameByID(worn), worn = true })
    end
    for _, e in ipairs(Gear:Candidates(invSlot)) do
        if not seen[e.itemID] then
            seen[e.itemID] = true
            table.insert(list, { id = e.itemID, name = C_Item.GetItemNameByID(e.itemID) })
        end
    end
    return list
end
