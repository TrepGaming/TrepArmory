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

---------------------------------------------------------------------------
-- Gear: find and equip single items
---------------------------------------------------------------------------

-- Items that fit invSlot, from your bags or the paired worn slot (the other
-- trinket / ring). Bank items aren't included.
function Gear:Candidates(invSlot)
    local found, list = {}, {}
    GetInventoryItemsForSlot(invSlot, found)
    for location, itemID in pairs(found) do
        local d = ns.Bank.Decode(location)
        local entry = { location = location, itemID = itemID }
        if d.isBags and not d.isBank then
            entry.bag, entry.slot = d.bag, d.slot
        elseif d.isPlayer and not d.isBags and d.slot ~= invSlot then
            entry.invSlot = d.slot
        end
        if entry.bag or entry.invSlot then table.insert(list, entry) end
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
    PickupInventoryItem(invSlot)   -- equips it; whatever was there goes where it came from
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
    doEquip(entry, invSlot)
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

-- Equip { [invSlot] = itemID, ... } one slot at a time.
function Gear:EquipMany(plan, label)
    local slots = {}
    for invSlot in pairs(plan) do table.insert(slots, invSlot) end
    table.sort(slots)
    local missing = {}
    local i = 0
    local function nextStep()
        i = i + 1
        local invSlot = slots[i]
        if not invSlot then
            if #missing > 0 then
                ns:Print("%s: couldn't find %s in your bags.", label or "Swap", table.concat(missing, ", "))
            end
            return
        end
        local itemID = plan[invSlot]
        if GetInventoryItemID("player", invSlot) ~= itemID then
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
