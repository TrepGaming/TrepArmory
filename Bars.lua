-- TrepArmory: Bars
-- Snapshot and restore action bar contents. Placing actions is a protected
-- operation in combat, so loads that happen in combat wait for it to end.

local _, ns = ...
local Bars = {}
ns.Bars = Bars

-- Slots 1-120: main bar pages, the four classic multibars, and stance/form
-- bars (warrior stances, druid forms, rogue stealth). 121-144 are vehicle,
-- override and possess bars, which the game drives itself, so they are skipped.
-- 145-180: action bars 6-8 (MULTIBAR_5..7_ACTIONBAR_PAGE = 13..15).
local SLOT_RANGES = { { 1, 120 }, { 145, 180 } }

function Bars:EachSlot()
    local r, slot = 1, SLOT_RANGES[1][1] - 1
    return function()
        slot = slot + 1
        if slot > SLOT_RANGES[r][2] then
            r = r + 1
            if not SLOT_RANGES[r] then return nil end
            slot = SLOT_RANGES[r][1]
        end
        return slot
    end
end

---------------------------------------------------------------------------
-- Describing what is in a slot
---------------------------------------------------------------------------
local function describe(slot)
    local actionType, id, subType = GetActionInfo(slot)
    if not actionType then return false end

    if actionType == "spell" then
        return { t = "spell", id = id, name = C_Spell.GetSpellName(id) }
    elseif actionType == "item" then
        return { t = "item", id = id }
    elseif actionType == "macro" then
        local name, icon, body = GetMacroInfo(id)
        if not name then return false end
        return { t = "macro", name = name, icon = icon, body = body }
    elseif actionType == "equipmentset" then
        return { t = "equipmentset", name = id }
    elseif actionType == "summonmount" then
        return { t = "mount", id = id }
    elseif actionType == "summonpet" then
        return { t = "pet", id = id }
    elseif actionType == "companion" then
        return { t = "companion", id = id, sub = subType }
    elseif actionType == "flyout" then
        return { t = "flyout", id = id }
    end
    return { t = actionType, id = id, sub = subType, unsupported = true }
end
Bars.Describe = describe

-- A comparable identity so unchanged slots are left alone.
local function identity(entry)
    if not entry then return "empty" end
    if entry.t == "macro" or entry.t == "equipmentset" then
        return entry.t .. ":" .. tostring(entry.name)
    end
    return entry.t .. ":" .. tostring(entry.id)
end
Bars.Identity = identity

function Bars:Snapshot()
    local layout = {
        slots = {},
        savedAt = time(),
        class = select(2, UnitClass("player")),
        specGroup = C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup
            and C_SpecializationInfo.GetActiveSpecGroup() or nil,
    }
    for slot in self:EachSlot() do
        layout.slots[slot] = describe(slot)
    end
    return layout
end

function Bars:CountFilled(layout)
    local n = 0
    if layout and layout.slots then
        for _, entry in pairs(layout.slots) do
            if entry then n = n + 1 end
        end
    end
    return n
end

---------------------------------------------------------------------------
-- Picking things up onto the cursor
---------------------------------------------------------------------------
local function resolveSpell(entry)
    local id = entry.id
    if ns.db.options.useHighestRank and entry.name then
        -- Looking a spell up by name returns the player's current version of it,
        -- which is the highest trained rank on rank-based clients.
        local info = C_Spell.GetSpellInfo(entry.name)
        if info and info.spellID and C_SpellBook.IsSpellKnown(info.spellID) then
            id = info.spellID
        end
    end
    return id
end

local function findMountDisplayIndex(mountID)
    if not (C_MountJournal and C_MountJournal.GetNumDisplayedMounts) then return nil end
    for i = 1, C_MountJournal.GetNumDisplayedMounts() do
        if C_MountJournal.GetDisplayedMountID(i) == mountID then return i end
    end
    return nil
end

-- Returns the identity the slot will have after placing, or nil + reason.
local function target(entry)
    if entry.t == "spell" then
        local id = resolveSpell(entry)
        return "spell:" .. tostring(id), function() C_Spell.PickupSpell(id) end
    elseif entry.t == "item" then
        local id = entry.id
        if C_ToyBox and C_ToyBox.PickupToyBoxItem and PlayerHasToy and PlayerHasToy(id) then
            return "item:" .. id, function() C_ToyBox.PickupToyBoxItem(id) end
        end
        return "item:" .. id, function() C_Item.PickupItem(id) end
    elseif entry.t == "macro" then
        local index = GetMacroIndexByName(entry.name)
        if not index or index == 0 then return nil, "macro '" .. tostring(entry.name) .. "' not found" end
        return "macro:" .. entry.name, function() PickupMacro(index) end
    elseif entry.t == "equipmentset" then
        local setID = C_EquipmentSet.GetEquipmentSetID(entry.name)
        if not setID then return nil, "equipment set '" .. tostring(entry.name) .. "' not found" end
        return "equipmentset:" .. entry.name, function() C_EquipmentSet.PickupEquipmentSet(setID) end
    elseif entry.t == "mount" then
        local index = findMountDisplayIndex(entry.id)
        if not index then return nil, "mount not visible in the Mount Journal (check its filters)" end
        return "mount:" .. entry.id, function() C_MountJournal.Pickup(index) end
    elseif entry.t == "pet" then
        if not (C_PetJournal and C_PetJournal.PickupPet) then return nil, "pets unsupported" end
        return "pet:" .. tostring(entry.id), function() C_PetJournal.PickupPet(entry.id) end
    end
    return nil, entry.t .. " actions aren't supported yet"
end

---------------------------------------------------------------------------
-- Loading
---------------------------------------------------------------------------
local function doLoad(layout, label)
    local placed, cleared, failed = 0, 0, {}
    ClearCursor()

    for slot in Bars:EachSlot() do
        local want = layout.slots[slot]
        local have = describe(slot)

        if not want then
            if have and want == false and ns.db.options.clearEmptySlots then
                PickupAction(slot)
                ClearCursor()
                cleared = cleared + 1
            end
        else
            local wantID, pickup = target(want)
            if not wantID then
                table.insert(failed, ("slot %d: %s"):format(slot, pickup))
            elseif wantID ~= identity(have) then
                pickup()
                if GetCursorInfo() then
                    PlaceAction(slot)
                    ClearCursor()
                    placed = placed + 1
                else
                    local what = want.name or (want.t .. " " .. tostring(want.id))
                    table.insert(failed, ("slot %d: couldn't pick up %s"):format(slot, what))
                end
            end
        end
    end

    ClearCursor()
    if placed + cleared > 0 or #failed > 0 then
        ns:Announce("Loaded bars for |cffffd100%s|r: %d placed, %d cleared%s.", label or "?",
            placed, cleared, #failed > 0 and (", |cffff8040" .. #failed .. " skipped|r") or "")
    end
    if #failed > 0 then
        for i = 1, math.min(#failed, 5) do ns:Print("  " .. failed[i]) end
        if #failed > 5 then ns:Print("  ...and %d more (/ta debug for all).", #failed - 5) end
        for i = 6, #failed do ns:Debug("  " .. failed[i]) end
    end
    Bars.lastResult = { placed = placed, cleared = cleared, failed = failed }
    return placed, cleared, failed
end

function Bars:Load(layout, label)
    if not (layout and layout.slots) then return end
    local ran = ns:RunOutOfCombat("bars", function() doLoad(layout, label) end)
    if not ran then
        ns:Announce("Will load bars for |cffffd100%s|r when combat ends.", label or "?")
    end
end
