-- TrepArmory: Sets
-- Thin layer over Blizzard's Equipment Manager (C_EquipmentSet). Gear lives in
-- Blizzard's sets; TrepArmory only equips them and moves their items around.

local _, ns = ...
local Sets = {}
ns.Sets = Sets

local MAX_EQUIP_RETRIES = 5
local SWAP_TIMEOUT = 3   -- seconds; give up waiting for EQUIPMENT_SWAP_FINISHED after this
local SETTLE_POLL = 0.1  -- after the finish event, check this often whether the gear has landed
local SETTLE_MAX = 20    -- ...for up to 2 seconds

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

-- The set most recently equipped (by anything), kept across logins. A trinket or
-- weapon rule falls back to its items when what it would put back is its own item.
function Sets:GetLast()
    local c = ns.char
    return c and self:Resolve(c.lastSetID, c.lastSetName)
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
-- Swap tracking. UseEquipmentSet moves items over the next few frames, and
-- they're locked until it finishes. Anything else that picks those items up in
-- the meantime (a trinket rule putting the old trinket back, say) makes both
-- moves fail and leaves the icons greyed out. Single-item swaps wait for this.
---------------------------------------------------------------------------
local swapToken = nil
local afterSwap = {}

function Sets:IsSwapping() return swapToken ~= nil end

-- Run fn once the swap TrepArmory started has finished (now, if there isn't one).
function Sets:AfterSwap(fn)
    if swapToken then table.insert(afterSwap, fn) else fn() end
end

local function finishSwap()
    swapToken = nil
    local list = afterSwap
    afterSwap = {}
    for _, fn in ipairs(list) do
        local ok, err = pcall(fn)
        if not ok then geterrorhandler()(err) end
    end
end

local function beginSwap()
    local token = {}
    swapToken = token
    C_Timer.After(SWAP_TIMEOUT, function()
        if swapToken == token then   -- the finish event never came
            ns:Trace("Sets: swap timed out waiting for EQUIPMENT_SWAP_FINISHED")
            finishSwap()
        end
    end)
end

---------------------------------------------------------------------------
-- Equipping
---------------------------------------------------------------------------
-- Why a set can't be equipped right now, in words for the chat message. An item
-- lock normally clears in well under a second; one that lasts through every retry
-- is stuck, and only a full logout clears it (seen Dec 6: the Carrot on a Stick
-- stayed locked in trinket 1 through a /reload).
local function lockedReason()
    if UnitCastingInfo("player") then return "you were casting" end
    for inv = 1, 19 do
        if IsInventoryItemLocked(inv) then
            local id = GetInventoryItemID("player", inv)
            return ("%s is stuck locked. Log out to the character screen and back in to clear it"
                .. " (a /reload doesn't)"):format(id and C_Item.GetItemNameByID(id) or ("slot " .. inv))
        end
    end
    return "an item in it is locked. If this keeps happening, log out and back in"
end

local function tryEquip(setID, reason, attempt)
    if not Sets:Exists(setID) then return end
    local name = Sets:GetName(setID)

    if Sets:IsEquipped(setID) then
        ns:Trace("Sets: '%s' already equipped (%s)", name, reason or "?")
        -- Gear already matches, so the swap event may not fire; run set hooks ourselves.
        ns:Fire("SET_EQUIPPED", setID)
        return
    end

    -- Same guard Blizzard's own EquipmentManager_EquipSet uses.
    if C_EquipmentSet.EquipmentSetContainsLockedItems(setID) or UnitCastingInfo("player") then
        ns:Trace("Sets: '%s' has locked items or casting, attempt %d", name, attempt)
        if attempt < MAX_EQUIP_RETRIES then
            C_Timer.After(1, function() tryEquip(setID, reason, attempt + 1) end)
        else
            local why = lockedReason()
            ns:Trace("Sets: giving up on '%s': %s", name, why)
            ns:Print("Couldn't equip '%s': %s.", name, why)
        end
        return
    end

    ns:Debug("Equipping '%s' (%s).", name, reason or "?")
    beginSwap()
    ns:Trace("Sets: UseEquipmentSet('%s') (%s) before: %s", name, reason or "?", ns:TraceGear())
    local ok = C_EquipmentSet.UseEquipmentSet(setID)
    ns:Trace("Sets: UseEquipmentSet returned %s, swapping=%s, after: %s", tostring(ok), tostring(swapToken ~= nil),
        ns:TraceGear())
    if not ok then finishSwap() end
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
--
-- On WoW: Forever this event arrives ~50-130 ms after UseEquipmentSet, but the
-- items only move 100-500 ms later, and the move is a server-side swap with no
-- item locks the addon can see. Anything that touches those slots in between
-- gets undone when the set's swap lands (seen in a /ta trace, Dec 5). So the
-- swap counts as done only once the set shows as equipped (or 2 s pass).
local function settled(setID, result)
    ns:Trace("Sets: swap settled (set=%s) %s", tostring(setID), ns:TraceGear())
    swapToken = nil
    if result and setID then ns:Fire("SET_EQUIPPED", setID) end
    finishSwap()
    ns:Fire("SETS_CHANGED")
end

ns:On("EQUIPMENT_SWAP_FINISHED", function(_, result, setID)
    ns:Trace("EQUIPMENT_SWAP_FINISHED result=%s set=%s ours=%s %s", tostring(result), tostring(setID),
        tostring(swapToken ~= nil), ns:TraceGear())
    if not (result and setID) then settled(setID, result); return end
    local token = {}
    swapToken = token   -- also holds single-item swaps back during a swap we didn't start
    local polls = 0
    local function check()
        if swapToken ~= token then return end   -- a newer swap took over
        polls = polls + 1
        if Sets:IsEquipped(setID) or polls > SETTLE_MAX then
            if polls > SETTLE_MAX then ns:Trace("Sets: set %s never showed as equipped; carrying on", tostring(setID)) end
            settled(setID, result)
        else
            C_Timer.After(SETTLE_POLL, check)
        end
    end
    check()
end)

ns:RegisterCallback("SET_EQUIPPED", function(setID)
    if ns.char and setID then ns.char.lastSetID, ns.char.lastSetName = setID, Sets:GetName(setID) end
end)

ns:On("EQUIPMENT_SETS_CHANGED", function() Sets:Reconcile() end)
ns:On("PLAYER_EQUIPMENT_CHANGED", function() ns:Fire("SETS_CHANGED") end)
ns:On("BAG_UPDATE_DELAYED", function() ns:Fire("SETS_CHANGED") end)

ns:RegisterCallback("LOGIN", function() Sets:Reconcile() end)
