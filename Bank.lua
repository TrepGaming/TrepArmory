-- TrepArmory: Bank
-- Moves an Equipment Manager set's items between your bags and your character
-- bank, while the bank is open. Items you're wearing are never moved: if the
-- set shares pieces with what you have on, those stay on. If you're wearing the
-- whole set, you're asked to equip something else first. Item positions come from
-- C_EquipmentSet.GetItemLocations, decoded the same way Blizzard's own
-- EquipmentManager_GetLocationData does. Moves run one at a time and wait for
-- the server to release item locks between steps.

local _, ns = ...
local Bank = {}
ns.Bank = Bank

local STEP_INTERVAL = 0.15   -- seconds between mover ticks
local LOCK_TIMEOUT = 3       -- give up waiting on a locked item after this long

local FIRST_BANK_BAG = Enum.BagIndex.CharacterBankTab_1
local LAST_BANK_BAG = Enum.BagIndex.CharacterBankTab_9 or (FIRST_BANK_BAG + 8)
local BAG_FIRST, BAG_LAST = Enum.BagIndex.Backpack, Enum.BagIndex.Bag_4   -- gear can't go in the reagent bag

Bank.isOpen = false

---------------------------------------------------------------------------
-- Where are a set's items?
---------------------------------------------------------------------------

-- Mirrors EquipmentManager_GetLocationData (Blizzard_FrameXML/Shared/EquipmentManager.lua).
local function decode(location)
    local d = {}
    d.isPlayer = bit.band(location, ITEM_INVENTORY_LOCATION_PLAYER) ~= 0
    d.isBank = bit.band(location, ITEM_INVENTORY_LOCATION_BANK) ~= 0
    d.isBags = bit.band(location, ITEM_INVENTORY_LOCATION_BAGS) ~= 0
    local slot = location
    if d.isPlayer then
        slot = slot - ITEM_INVENTORY_LOCATION_PLAYER
    elseif d.isBank then
        slot = slot - ITEM_INVENTORY_LOCATION_BANK
    end
    if d.isBags then
        slot = slot - ITEM_INVENTORY_LOCATION_BAGS
        local bag = bit.rshift(slot, ITEM_INVENTORY_BAG_BIT_OFFSET)
        slot = slot - bit.lshift(bag, ITEM_INVENTORY_BAG_BIT_OFFSET)
        if d.isBank then bag = bag + ITEM_INVENTORY_BANK_BAG_OFFSET end
        d.bag = bag
    end
    d.slot = slot
    return d
end
Bank.Decode = decode

local function isBankBag(bag) return bag >= FIRST_BANK_BAG and bag <= LAST_BANK_BAG end

-- Returns a list of { invSlot, itemID, where = "worn"|"bags"|"bank"|"missing", bag, slot }.
function Bank:GetSetItems(setID)
    local items = {}
    if not ns.Sets:Exists(setID) then return items end
    local locations = C_EquipmentSet.GetItemLocations(setID) or {}
    local itemIDs = C_EquipmentSet.GetItemIDs(setID) or {}
    for invSlot = INVSLOT_FIRST_EQUIPPED, INVSLOT_LAST_EQUIPPED do
        local location = locations[invSlot]
        if location and location ~= EQUIPMENT_SET_EMPTY_SLOT and location ~= EQUIPMENT_SET_IGNORED_SLOT then
            local entry = { invSlot = invSlot, itemID = itemIDs[invSlot] }
            if location == EQUIPMENT_SET_ITEM_MISSING or location < 0 then
                entry.where = "missing"
            else
                local d = decode(location)
                if d.isBags and d.bag then
                    entry.bag, entry.slot = d.bag, d.slot
                    entry.where = isBankBag(d.bag) and "bank" or "bags"
                elseif d.isPlayer then
                    entry.slot = d.slot
                    entry.where = "worn"
                else
                    entry.where = "missing"   -- a location this client doesn't use
                end
            end
            table.insert(items, entry)
        end
    end
    return items
end

function Bank:Summarize(setID)
    local counts = { worn = 0, bags = 0, bank = 0, missing = 0, total = 0 }
    for _, item in ipairs(self:GetSetItems(setID)) do
        counts[item.where] = counts[item.where] + 1
        counts.total = counts.total + 1
    end
    return counts
end

---------------------------------------------------------------------------
-- Free space
---------------------------------------------------------------------------
local function bankBags()
    local bags = {}
    if C_Bank and C_Bank.FetchPurchasedBankTabIDs then
        for _, bag in ipairs(C_Bank.FetchPurchasedBankTabIDs(Enum.BankType.Character) or {}) do
            table.insert(bags, bag)
        end
    end
    if #bags == 0 then
        for bag = FIRST_BANK_BAG, LAST_BANK_BAG do table.insert(bags, bag) end
    end
    return bags
end

local function playerBags()
    local bags = {}
    for bag = BAG_FIRST, BAG_LAST do
        -- Skip profession bags (bagType ~= 0); gear can't go in them.
        local _, bagType = C_Container.GetContainerNumFreeSlots(bag)
        if bag == BAG_FIRST or bagType == 0 then table.insert(bags, bag) end
    end
    return bags
end

local function findFreeSlot(bags, reserved)
    for _, bag in ipairs(bags) do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            if not C_Container.GetContainerItemID(bag, slot) and not reserved[bag .. ":" .. slot] then
                return bag, slot
            end
        end
    end
end

---------------------------------------------------------------------------
-- The mover
---------------------------------------------------------------------------
local job   -- the move in progress, if any

local function locked(place)
    if place.bag then
        local info = C_Container.GetContainerItemInfo(place.bag, place.slot)
        return info and info.isLocked
    end
    return IsInventoryItemLocked(place.slot)
end

local function currentItemID(place)
    if place.bag then return C_Container.GetContainerItemID(place.bag, place.slot) end
    return GetInventoryItemID("player", place.slot)
end

local function finish(reason)
    if not job then return end
    local j = job
    job = nil
    if j.ticker then j.ticker:Cancel() end
    ClearCursor()
    local verb = j.toBank and "to the bank" or "to your bags"
    if reason then
        ns:Print("Stopped moving '%s' %s: %s.", j.setName, verb, reason)
    end
    if j.moved > 0 or #j.failed > 0 then
        ns:Print("Moved %d item%s of |cffffd100%s|r %s%s.", j.moved, j.moved == 1 and "" or "s",
            j.setName, verb, #j.failed > 0 and (", |cffff8040" .. #j.failed .. " couldn't|r") or "")
        for i = 1, math.min(#j.failed, 5) do ns:Print("  " .. j.failed[i]) end
    elseif not reason then
        ns:Print("Nothing of '%s' to move %s.", j.setName, verb)
    end
    if j.keptWorn > 0 then
        ns:Print("Left %d item%s of '%s' on you, since you're wearing them.", j.keptWorn,
            j.keptWorn == 1 and "" or "s", j.setName)
    end
    Bank.lastResult = { moved = j.moved, failed = j.failed, keptWorn = j.keptWorn }
    ns:Fire("BANK_JOB_CHANGED")
    ns:Fire("SETS_CHANGED")
end

local function step()
    if not job then return end
    if not Bank.isOpen then return finish("the bank closed") end
    if InCombatLockdown() then return finish("you entered combat") end

    -- Wait for the previous move to settle.
    local w = job.waitingOn
    if w then
        if (locked(w.src) or locked(w.dst)) and GetTime() - w.since < LOCK_TIMEOUT then return end
        job.waitingOn = nil
        if currentItemID(w.dst) == w.itemID then
            job.moved = job.moved + 1
        else
            table.insert(job.failed, ("%s didn't move"):format(w.label))
        end
        job.reserved[w.dst.bag .. ":" .. w.dst.slot] = nil
    end

    local item = table.remove(job.queue, 1)
    if not item then return finish() end

    local src = { bag = item.bag, slot = item.slot }
    local label = C_Item.GetItemNameByID(item.itemID) or ("item " .. tostring(item.itemID))
    if currentItemID(src) ~= item.itemID then
        table.insert(job.failed, label .. " wasn't where the set expected it")
        return
    end
    if locked(src) then
        table.insert(job.queue, 1, item)   -- try again next tick
        return
    end

    local dstBag, dstSlot = findFreeSlot(job.destBags, job.reserved)
    if not dstBag then
        table.insert(job.failed, label .. ": " .. (job.toBank and "bank" or "bags") .. " full")
        for _, rest in ipairs(job.queue) do
            local n = C_Item.GetItemNameByID(rest.itemID) or ("item " .. tostring(rest.itemID))
            table.insert(job.failed, n .. ": no space")
        end
        job.queue = {}
        return
    end

    ClearCursor()
    if src.bag then
        C_Container.PickupContainerItem(src.bag, src.slot)
    else
        PickupInventoryItem(src.slot)
    end
    C_Container.PickupContainerItem(dstBag, dstSlot)
    if GetCursorInfo() then
        ClearCursor()   -- the drop was refused; the item goes back where it was
        table.insert(job.failed, label .. " couldn't be placed")
        return
    end

    local dst = { bag = dstBag, slot = dstSlot }
    job.reserved[dstBag .. ":" .. dstSlot] = true
    job.waitingOn = { src = src, dst = dst, itemID = item.itemID, label = label, since = GetTime() }
end

-- toBank = true: bag items go to the bank. false: bank items go to your bags.
function Bank:Move(setID, toBank)
    if not ns.Sets:Exists(setID) then return end
    local setName = ns.Sets:GetName(setID)
    if not self.isOpen then
        ns:Print("Open your bank first.")
        return
    end
    if InCombatLockdown() then
        ns:Print("Can't move items in combat.")
        return
    end
    if job then
        ns:Print("Still moving '%s'; try again in a moment.", job.setName)
        return
    end

    if toBank and ns.Sets:IsEquipped(setID) then
        ns.W.Alert(("You're wearing |cffffd100%s|r.\n\nEquip the set you want to wear first, "
            .. "then use To Bank to put this one away."):format(setName))
        return
    end

    local queue, keptWorn = {}, 0
    for _, item in ipairs(self:GetSetItems(setID)) do
        if toBank and item.where == "bags" then
            table.insert(queue, item)
        elseif toBank and item.where == "worn" then
            keptWorn = keptWorn + 1   -- shared with what you have on; leave it on
        elseif not toBank and item.where == "bank" then
            table.insert(queue, item)
        end
    end

    job = {
        setName = setName, toBank = toBank, queue = queue, moved = 0, failed = {}, reserved = {},
        keptWorn = keptWorn, total = #queue, destBags = toBank and bankBags() or playerBags(),
    }
    ns:Fire("BANK_JOB_CHANGED")
    if #queue == 0 then return finish() end
    job.ticker = C_Timer.NewTicker(STEP_INTERVAL, step)
    step()
end

function Bank:Deposit(setID) self:Move(setID, true) end
function Bank:Withdraw(setID) self:Move(setID, false) end
function Bank:IsBusy() return job ~= nil end
-- While a move runs: items handled so far, items to move, and whether it's going to the bank.
function Bank:Progress()
    if not job then return nil end
    return job.moved + #job.failed, job.total or 0, job.toBank
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
ns:On("BANKFRAME_OPENED", function()
    Bank.isOpen = true
    ns:Fire("BANK_STATE_CHANGED")
end)
ns:On("BANKFRAME_CLOSED", function()
    Bank.isOpen = false
    if job then finish("the bank closed") end
    ns:Fire("BANK_STATE_CHANGED")
end)
