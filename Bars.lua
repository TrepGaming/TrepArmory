-- TrepArmory: Bars
-- Named action bar layouts you save and load yourself. A layout is independent
-- of gear; each one can optionally be set to load when a chosen Equipment
-- Manager set is equipped (off by default). Placing actions is blocked in
-- combat, so loads during a fight wait for it to end.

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

---------------------------------------------------------------------------
-- Saved layouts
---------------------------------------------------------------------------
function Bars:All() return ns.char.barLayouts end

function Bars:Get(id)
    for i, layout in ipairs(ns.char.barLayouts) do
        if layout.id == id then return layout, i end
    end
end

function Bars:FindByName(name)
    if not name then return nil end
    local lower = name:lower()
    for _, layout in ipairs(ns.char.barLayouts) do
        if layout.name:lower() == lower then return layout end
    end
end

local function copyInto(dest, snap)
    dest.slots, dest.savedAt, dest.class, dest.specGroup = snap.slots, snap.savedAt, snap.class, snap.specGroup
end

-- Saves current bars under a name; overwrites a layout that already has that name.
function Bars:Save(name)
    name = name and name:gsub("^%s+", ""):gsub("%s+$", "") or ""
    if name == "" then
        ns:Print("Give the bar layout a name.")
        return
    end
    local layout = self:FindByName(name)
    if not layout then
        layout = { id = ns.char.nextLayoutID, name = name, autoLoad = false }
        ns.char.nextLayoutID = layout.id + 1
        table.insert(ns.char.barLayouts, layout)
    end
    copyInto(layout, self:Snapshot())
    ns:Print("Saved %d action slots as '%s'.", self:CountFilled(layout), layout.name)
    ns:Fire("BARS_CHANGED")
    return layout
end

function Bars:Update(id)
    local layout = self:Get(id)
    if not layout then return end
    copyInto(layout, self:Snapshot())
    ns:Print("Updated '%s' (%d action slots).", layout.name, self:CountFilled(layout))
    ns:Fire("BARS_CHANGED")
end

function Bars:Rename(id, name)
    local layout = self:Get(id)
    if not layout or not name or name == "" or name == layout.name then return end
    local other = self:FindByName(name)
    if other and other.id ~= id then
        ns:Print("A bar layout named '%s' already exists.", name)
        return
    end
    layout.name = name
    ns:Fire("BARS_CHANGED")
end

function Bars:Delete(id)
    local layout, index = self:Get(id)
    if index then
        table.remove(ns.char.barLayouts, index)
        ns:Print("Deleted bar layout '%s'.", layout.name)
        ns:Fire("BARS_CHANGED")
    end
end

function Bars:LoadLayout(id)
    local layout = self:Get(id)
    if layout then self:Load(layout, layout.name) end
end

---------------------------------------------------------------------------
-- Optional automation: load a layout when a chosen set is equipped.
---------------------------------------------------------------------------
function Bars:SetAutoSet(id, setID)
    local layout = self:Get(id)
    if not layout then return end
    layout.setID = setID
    layout.setName = ns.Sets:GetName(setID)
    if not setID then layout.autoLoad = false end
    ns:Fire("BARS_CHANGED")
end

function Bars:SetAutoLoad(id, enabled)
    local layout = self:Get(id)
    if not layout then return end
    layout.autoLoad = enabled and true or false
    ns:Fire("BARS_CHANGED")
end

function Bars:GetAutoSetID(layout)
    if not (layout.setID or layout.setName) then return nil end
    return ns.Sets:Resolve(layout.setID, layout.setName)
end

function Bars:ReconcileSets(live)
    for _, layout in ipairs(ns.char.barLayouts) do
        ns.Sets:RefreshRef(layout, "setID", "setName", live)
    end
end

ns:RegisterCallback("SET_EQUIPPED", function(setID)
    for _, layout in ipairs(ns.char.barLayouts) do
        if layout.autoLoad and Bars:GetAutoSetID(layout) == setID then
            Bars:Load(layout, layout.name)
            return  -- first matching layout only
        end
    end
end)

-- v0.1 stored bars directly on sets and loaded them automatically. Turn those
-- into named layouts with automation switched off.
ns:RegisterCallback("DB_READY", function()
    local links = ns.char.links
    if not links then return end
    for setID, link in pairs(links) do
        if link.bars and link.bars.slots then
            local layout = {
                id = ns.char.nextLayoutID, name = link.name or ("Set " .. tostring(setID)),
                setID = setID, setName = link.name, autoLoad = false,
            }
            ns.char.nextLayoutID = layout.id + 1
            copyInto(layout, link.bars)
            table.insert(ns.char.barLayouts, layout)
        end
    end
    ns.char.links = nil
end)
