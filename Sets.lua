-- TrepArmory: Sets
-- Thin layer over Blizzard's Equipment Manager (C_EquipmentSet). Gear lives in
-- Blizzard's sets; TrepArmory only equips them and moves their items around.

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

-- Resolve a (possibly stale) id + name pair to a live set ID. Anything that
-- refers to a set stores both, so it survives a rename (same ID) and a
-- delete-and-recreate under the same name (new ID).
function Sets:Resolve(setID, setName)
    if setID and self:Exists(setID) then return setID end
    if setName then return self:FindID(setName) end
    return nil
end

-- Refresh a stored { setID, setName } reference in place.
function Sets:RefreshRef(ref, idKey, nameKey, live)
    local id, name = ref[idKey], ref[nameKey]
    if id and live[id] then
        ref[nameKey] = live[id]
    elseif name then
        ref[idKey] = self:FindID(name) or id
    end
end

function Sets:Reconcile()
    if not ns.char then return end
    local live = {}
    for _, set in ipairs(self:GetAll()) do live[set.id] = set.name end
    ns.Rules:ReconcileSets(live)
    ns.Bars:ReconcileSets(live)
    ns:Fire("SETS_CHANGED")
end

---------------------------------------------------------------------------
-- Equipping
---------------------------------------------------------------------------
local function tryEquip(setID, reason, attempt)
    if not Sets:Exists(setID) then return end
    local name = Sets:GetName(setID)

    if Sets:IsEquipped(setID) then
        -- Gear already matches, so the swap event may not fire; run set hooks ourselves.
        ns:Fire("SET_EQUIPPED", setID)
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
-- Events
---------------------------------------------------------------------------

-- Fires for every Equipment Manager swap: the character pane, /equipset,
-- action-bar set buttons, and TrepArmory itself.
ns:On("EQUIPMENT_SWAP_FINISHED", function(_, result, setID)
    if result and setID then ns:Fire("SET_EQUIPPED", setID) end
    ns:Fire("SETS_CHANGED")
end)

ns:On("EQUIPMENT_SETS_CHANGED", function() Sets:Reconcile() end)
ns:On("PLAYER_EQUIPMENT_CHANGED", function() ns:Fire("SETS_CHANGED") end)
ns:On("BAG_UPDATE_DELAYED", function() ns:Fire("SETS_CHANGED") end)

ns:RegisterCallback("LOGIN", function() Sets:Reconcile() end)
