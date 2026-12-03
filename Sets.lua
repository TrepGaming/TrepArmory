-- TrepArmory: Sets
-- Thin layer over Blizzard's Equipment Manager (C_EquipmentSet). TrepArmory never
-- stores gear itself; it stores extra data ("links") keyed by the Blizzard set ID,
-- with the set name kept as a fallback so data survives a delete-and-recreate.

local _, ns = ...
local Sets = {}
ns.Sets = Sets

local MAX_EQUIP_RETRIES = 5

---------------------------------------------------------------------------
-- Queries
---------------------------------------------------------------------------
function Sets:GetAll()
    local list = {}
    local ids = C_EquipmentSet.GetEquipmentSetIDs() or {}
    for _, id in ipairs(ids) do
        local name, icon, setID, isEquipped, numItems, numEquipped, numInInventory, numLost =
            C_EquipmentSet.GetEquipmentSetInfo(id)
        if name then
            table.insert(list, {
                id = setID or id, name = name, icon = icon, isEquipped = isEquipped,
                numItems = numItems, numEquipped = numEquipped,
                numInInventory = numInInventory, numLost = numLost,
            })
        end
    end
    table.sort(list, function(a, b) return a.name:lower() < b.name:lower() end)
    return list
end

function Sets:Exists(setID)
    return setID ~= nil and C_EquipmentSet.GetEquipmentSetInfo(setID) ~= nil
end

function Sets:GetName(setID)
    if not setID then return nil end
    return (C_EquipmentSet.GetEquipmentSetInfo(setID))
end

function Sets:IsEquipped(setID)
    if not setID then return false end
    local _, _, _, isEquipped = C_EquipmentSet.GetEquipmentSetInfo(setID)
    return isEquipped and true or false
end

-- Case-insensitive lookup by name.
function Sets:FindID(name)
    if not name or name == "" then return nil end
    local exact = C_EquipmentSet.GetEquipmentSetID(name)
    if exact then return exact end
    local lower = name:lower()
    for _, set in ipairs(self:GetAll()) do
        if set.name:lower() == lower then return set.id end
    end
    return nil
end

-- The first fully-equipped set, if any. Used to remember what to go back to.
function Sets:GetEquippedID()
    for _, set in ipairs(self:GetAll()) do
        if set.isEquipped then return set.id end
    end
    return nil
end

-- Resolve a (possibly stale) id + name pair to a live set ID.
function Sets:Resolve(setID, setName)
    if setID and self:Exists(setID) then return setID end
    if setName then return self:FindID(setName) end
    return nil
end

---------------------------------------------------------------------------
-- Links (TrepArmory's per-set data)
---------------------------------------------------------------------------
function Sets:GetLink(setID, create)
    local links = ns.char.links
    local link = links[setID]
    if not link and create then
        link = { name = self:GetName(setID), loadBars = true }
        links[setID] = link
    end
    return link
end

function Sets:HasBars(setID)
    local link = ns.char.links[setID]
    return link ~= nil and link.bars ~= nil
end

-- Keep links pointing at the right set after renames, deletes and re-creates.
function Sets:Reconcile()
    if not ns.char then return end
    local links = ns.char.links
    local live = {}
    for _, set in ipairs(self:GetAll()) do live[set.id] = set.name end

    -- Renames: same ID, new name.
    for id, link in pairs(links) do
        if live[id] then
            link.name = live[id]
            link.orphan = nil
        end
    end

    -- Deleted IDs: re-attach by name if a set with that name exists and is unlinked.
    for id, link in pairs(links) do
        if not live[id] then
            local newID = link.name and self:FindID(link.name)
            if newID and not links[newID] then
                links[newID] = link
                links[id] = nil
                link.orphan = nil
                ns:Debug("Re-attached saved data to set '%s'.", link.name)
            else
                link.orphan = true
            end
        end
    end

    ns.Rules:ReconcileSets(live)
    ns:Fire("SETS_CHANGED")
end

---------------------------------------------------------------------------
-- Bars on sets
---------------------------------------------------------------------------
function Sets:SaveBars(setID)
    if not self:Exists(setID) then return end
    local link = self:GetLink(setID, true)
    link.bars = ns.Bars:Snapshot()
    link.name = self:GetName(setID)
    ns:Print("Saved %d action slots to '%s'.", ns.Bars:CountFilled(link.bars), link.name)
    ns:Fire("SETS_CHANGED")
end

function Sets:ClearBars(setID)
    local link = ns.char.links[setID]
    if link then
        link.bars = nil
        ns:Print("Removed saved bars from '%s'.", link.name or "?")
        ns:Fire("SETS_CHANGED")
    end
end

function Sets:LoadBars(setID, quiet)
    local link = ns.char.links[setID]
    if not (link and link.bars) then
        if not quiet then ns:Print("'%s' has no saved action bars.", self:GetName(setID) or "?") end
        return
    end
    ns.Bars:Load(link.bars, link.name)
end

function Sets:SetLoadBars(setID, enabled)
    local link = self:GetLink(setID, true)
    link.loadBars = enabled and true or false
    ns:Fire("SETS_CHANGED")
end

---------------------------------------------------------------------------
-- Equipping
---------------------------------------------------------------------------
local function tryEquip(setID, reason, attempt)
    if not Sets:Exists(setID) then return end
    local name = Sets:GetName(setID)

    if Sets:IsEquipped(setID) then
        -- Gear already matches; the swap event may not fire, so apply bars ourselves.
        local link = ns.char.links[setID]
        if link and link.bars and link.loadBars ~= false then
            ns.Bars:Load(link.bars, name)
        end
        return
    end

    -- Same guard Blizzard's own EquipmentManager_EquipSet uses.
    if C_EquipmentSet.EquipmentSetContainsLockedItems(setID) or UnitCastingInfo("player") then
        if attempt < MAX_EQUIP_RETRIES then
            C_Timer.After(1, function() tryEquip(setID, reason, attempt + 1) end)
        else
            ns:Print("Couldn't equip '%s' (items locked or you were casting).", name)
        end
        return
    end

    ns:Debug("Equipping '%s' (%s).", name, reason or "?")
    C_EquipmentSet.UseEquipmentSet(setID)
    ns:Announce("Equipped |cffffd100%s|r%s.", name, reason and (" (" .. reason .. ")") or "")
end

-- Armor can't be changed in combat, so the whole set waits for combat to end.
function Sets:Equip(setID, reason)
    if not self:Exists(setID) then return end
    local ran = ns:RunOutOfCombat("equip", function() tryEquip(setID, reason, 1) end)
    if not ran then
        ns:Announce("Will equip |cffffd100%s|r when combat ends.", self:GetName(setID))
    end
end

---------------------------------------------------------------------------
-- Events and hooks
---------------------------------------------------------------------------

-- This fires for every Equipment Manager swap: Blizzard's character pane,
-- /equipset, action-bar set buttons, and TrepArmory itself. That is what makes
-- bars follow the set no matter how it was equipped.
ns:On("EQUIPMENT_SWAP_FINISHED", function(_, result, setID)
    if not (result and setID) then return end
    local link = ns.char and ns.char.links[setID]
    if link and link.bars and link.loadBars ~= false then
        ns.Bars:Load(link.bars, link.name)
    end
    ns:Fire("SETS_CHANGED")
end)

ns:On("EQUIPMENT_SETS_CHANGED", function() Sets:Reconcile() end)
ns:On("PLAYER_EQUIPMENT_CHANGED", function() ns:Fire("SETS_CHANGED") end)

ns:RegisterCallback("LOGIN", function()
    Sets:Reconcile()

    -- Optional: saving a set in Blizzard's Equipment Manager also saves the bars.
    hooksecurefunc(C_EquipmentSet, "SaveEquipmentSet", function(setID)
        if ns.db.options.snapshotOnSave and setID then
            Sets:SaveBars(setID)
        end
    end)
    hooksecurefunc(C_EquipmentSet, "CreateEquipmentSet", function(name)
        if ns.db.options.snapshotOnSave and name then
            -- The new ID is only available once the client has processed the create.
            C_Timer.After(0.5, function()
                local id = C_EquipmentSet.GetEquipmentSetID(name)
                if id then Sets:SaveBars(id) end
            end)
        end
    end)
end)
