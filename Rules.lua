-- TrepArmory: Rules
-- Ordered rules. Each rule does one of three things when its conditions hold:
--   "set"     equip a whole Equipment Manager set
--   "trinket" equip a trinket-only item set (ItemSets.lua)
--   "weapon"  equip a weapon-only item set
-- Each kind is its own channel: the first matching rule of that kind wins, so a
-- trinket rule (Carrot on a Stick while mounted) can apply on top of whatever
-- set rule is in effect. When a channel's rule stops matching, what was there
-- before goes back. The engine only acts on *changes* in which rule matches,
-- so it never fights a manual swap while a rule is still in effect.

local _, ns = ...
local Rules = {}
ns.Rules = Rules

local state = {
    activeRuleID = nil,   -- whole-set rule currently in effect
    returnSetID = nil,    -- set worn before the first whole-set rule took over
    returnSetName = nil,
    partial = {           -- trinket / weapon channels
        trinket = { activeRuleID = nil, returnItems = nil, gen = 0 },
        weapon  = { activeRuleID = nil, returnItems = nil, gen = 0 },
    },
}
Rules.state = state

function Rules:Action(rule) return rule.action or "set" end

function Rules:IsActive(id)
    return state.activeRuleID == id or state.partial.trinket.activeRuleID == id
        or state.partial.weapon.activeRuleID == id
end

---------------------------------------------------------------------------
-- CRUD
---------------------------------------------------------------------------
function Rules:All() return ns.char.rules end

function Rules:Get(id)
    for i, rule in ipairs(ns.char.rules) do
        if rule.id == id then return rule, i end
    end
end

function Rules:Create()
    local id = ns.char.nextRuleID
    ns.char.nextRuleID = id + 1
    local rule = { id = id, name = "New rule " .. id, enabled = true, conditions = {} }
    table.insert(ns.char.rules, rule)
    ns:Fire("RULES_CHANGED")
    return rule
end

-- Editing works on a copy ("draft"); nothing changes until Save.
local function copyConditions(list)
    local out = {}
    for _, c in ipairs(list or {}) do
        table.insert(out, { key = c.key, negate = c.negate and true or false, arg = c.arg, argName = c.argName })
    end
    return out
end

function Rules:Copy(rule)
    return { id = rule.id, name = rule.name, enabled = rule.enabled, setID = rule.setID, setName = rule.setName,
             action = rule.action, itemSetID = rule.itemSetID, conditions = copyConditions(rule.conditions) }
end

function Rules:NewDraft()
    return { id = nil, name = "New rule", enabled = true, conditions = {} }
end

-- Writes a draft back (or adds it, if new). Unfinished condition rows are dropped.
function Rules:Save(draft)
    local conditions = {}
    for _, c in ipairs(copyConditions(draft.conditions)) do
        if c.key and ns.Conditions:Get(c.key) then table.insert(conditions, c) end
    end
    local rule = draft.id and self:Get(draft.id)
    if not rule then
        rule = { id = ns.char.nextRuleID }
        ns.char.nextRuleID = rule.id + 1
        table.insert(ns.char.rules, rule)
    end
    rule.name = (draft.name and draft.name ~= "") and draft.name or ("Rule " .. rule.id)
    rule.enabled = draft.enabled and true or false
    rule.action = draft.action or "set"
    if rule.action == "set" then
        rule.setID = draft.setID
        rule.setName = draft.setID and ns.Sets:GetName(draft.setID) or draft.setName
        rule.itemSetID = nil
    else
        rule.itemSetID = draft.itemSetID
        rule.setID, rule.setName = nil, nil
    end
    rule.conditions = conditions
    -- A rule that changed may no longer be the one in effect; let the engine re-decide.
    if self.state.activeRuleID == rule.id then self.state.activeRuleID = nil; self.state.reapply = true end
    for _, ch in pairs(state.partial) do
        if ch.activeRuleID == rule.id then ch.activeRuleID = nil; ch.reapply = true end
    end
    ns:Fire("RULES_CHANGED")
    self:RequestEvaluate()
    return rule
end

function Rules:Delete(id)
    local _, index = self:Get(id)
    if index then
        table.remove(ns.char.rules, index)
        if state.activeRuleID == id then state.activeRuleID = nil end
        ns:Fire("RULES_CHANGED")
        self:RequestEvaluate()
    end
end

function Rules:Move(id, delta)
    local rules = ns.char.rules
    local _, index = self:Get(id)
    local newIndex = index and index + delta
    if not newIndex or newIndex < 1 or newIndex > #rules then return end
    rules[index], rules[newIndex] = rules[newIndex], rules[index]
    ns:Fire("RULES_CHANGED")
    self:RequestEvaluate()
end

function Rules:SetSet(rule, setID)
    rule.setID = setID
    rule.setName = ns.Sets:GetName(setID)
    ns:Fire("RULES_CHANGED")
    self:RequestEvaluate()
end

-- cond: { key, negate, arg } or nil to remove that key from the rule
function Rules:SetCondition(rule, key, cond)
    for i = #rule.conditions, 1, -1 do
        if rule.conditions[i].key == key then table.remove(rule.conditions, i) end
    end
    if cond then
        cond.key = key
        table.insert(rule.conditions, cond)
    end
    ns:Fire("RULES_CHANGED")
    self:RequestEvaluate()
end

function Rules:GetCondition(rule, key)
    for _, cond in ipairs(rule.conditions) do
        if cond.key == key then return cond end
    end
end

-- Keep rule set references valid after Equipment Manager renames/deletes.
function Rules:ReconcileSets(live)
    for _, rule in ipairs(ns.char.rules) do
        if rule.setID and live[rule.setID] then
            rule.setName = live[rule.setID]
        elseif rule.setName then
            rule.setID = ns.Sets:FindID(rule.setName) or rule.setID
        end
    end
end

---------------------------------------------------------------------------
-- Evaluation
---------------------------------------------------------------------------
-- Does the rule have something to equip?
function Rules:HasTarget(rule)
    local action = self:Action(rule)
    if action == "set" then return ns.Sets:Resolve(rule.setID, rule.setName) ~= nil end
    local set = rule.itemSetID and ns.ItemSets:Get(rule.itemSetID)
    return set ~= nil and set.kind == action
end

function Rules:Matches(rule)
    if not rule.enabled or #rule.conditions == 0 then return false end
    if not self:HasTarget(rule) then return false end
    for _, cond in ipairs(rule.conditions) do
        if not ns.Conditions:Check(cond) then return false end
    end
    return true
end

function Rules:FindMatch(action)
    action = action or "set"
    for _, rule in ipairs(ns.char.rules) do
        if self:Action(rule) == action and self:Matches(rule) then return rule end
    end
end

-- Each change on a channel bumps its generation; swaps started for an older
-- generation stop instead of landing late (e.g. the carrot after you dismounted).
local function newGen(ch)
    ch.gen = (ch.gen or 0) + 1
    local gen = ch.gen
    return function() return ch.gen == gen end
end

-- The last equipped set's item for a slot, if it isn't `except` and it's in your
-- bags (or the paired slot); false otherwise.
local function lastSetItem(slot, except)
    local setID = ns.Sets:GetLast()
    local ids = setID and C_EquipmentSet.GetItemIDs(setID)
    local itemID = ids and ids[slot]
    if type(itemID) == "number" and itemID ~= except and ns.Gear:Find(itemID, slot) then return itemID end
    return false
end

-- Trinket / weapon channel. returnItems holds what was in the slots before the
-- first rule of this kind took over.
local function evaluatePartial(kind)
    local ch = state.partial[kind]
    local match = Rules:FindMatch(kind)
    local matchID = match and match.id
    local reapply = ch.reapply
    ch.reapply = nil
    if matchID == ch.activeRuleID and not reapply then return false end

    if match then
        local set = ns.ItemSets:Get(match.itemSetID)
        local slots = ns.ItemSets.KINDS[kind].slots
        local plan = ns.ItemSets:Plan(set)
        if not ch.returnItems then
            ch.returnItems = ns.ItemSets:Snapshot(slots)
            -- Already wearing the rule's item (it was left on, e.g. by a stuck item
            -- lock, Dec 6): putting it "back" would do nothing, so go back to the last
            -- equipped set's item for that slot instead, if it's in your bags.
            for slot, itemID in pairs(ch.returnItems) do
                if itemID and plan[slot] == itemID then
                    ch.returnItems[slot] = lastSetItem(slot, itemID)
                    ns:Trace("Rules: %s slot %d already holds the rule's item; will put back %s", kind, slot,
                        tostring(ch.returnItems[slot]))
                end
            end
        end
        ch.activeRuleID = matchID
        -- slots the previous rule changed but this one doesn't: put them back
        for _, slot in ipairs(slots) do
            if not plan[slot] and ch.returnItems[slot] and GetInventoryItemID("player", slot) ~= ch.returnItems[slot] then
                plan[slot] = ch.returnItems[slot]
            end
        end
        ch.plan = ns.ItemSets:Plan(set)
        ns:Trace("Rules: %s rule '%s' starts: %s", kind, match.name, ns:TraceGear())
        ns:Announce("Equipping |cffffd100%s|r (%s).", set.name, match.name)
        ns.Gear:EquipMany(plan, set.name, nil, newGen(ch))
    elseif ch.activeRuleID or reapply then
        local held = ch.plan
        local current = newGen(ch)
        ch.activeRuleID, ch.plan = nil, nil
        local back = ch.returnItems
        ch.returnItems = nil
        ns:Trace("Rules: %s rule ended; swapping=%s %s", kind, tostring(ns.Sets:IsSwapping()), ns:TraceGear())
        if back and ns.db.options.restorePrevious then
            -- A set rule may have just started a swap in this same pass (dismounting
            -- into a "not mounted" set). Wait for it, then only put back slots that
            -- still hold the rule's item: if the set changed a slot, its item stays.
            ns.Sets:AfterSwap(function()
                if not current() then return end   -- a rule took over again meanwhile
                local plan = {}
                for slot, itemID in pairs(back) do
                    local worn = GetInventoryItemID("player", slot)
                    local stillHeld = not held or (held[slot] ~= nil and worn == held[slot])
                    if itemID and worn ~= itemID and stillHeld then plan[slot] = itemID end
                end
                ns:Trace("Rules: %s restore check: %s, %d slot(s) to put back", kind, ns:TraceGear(),
                    (function() local n = 0; for _ in pairs(plan) do n = n + 1 end; return n end)())
                if next(plan) then
                    ns:Announce("Putting your %s back.", ns.ItemSets.KINDS[kind].label:lower())
                    ns.Gear:EquipMany(plan, "Restore", held, current)
                end
            end)
        end
    else
        return false
    end
    return true
end

-- A whole-set swap can overwrite slots a trinket/weapon rule is holding. Treat
-- the new set's items as the ones to go back to, and put the rule's items on again.
ns:RegisterCallback("SET_EQUIPPED", function()
    if not (ns.db and ns.db.options.rulesEnabled) then return end
    for kind, ch in pairs(state.partial) do
        -- The swap can finish in the same pass that ended this rule (dismounting into
        -- a "not mounted" set): only put the rule's items back if it still applies.
        local match = ch.activeRuleID and Rules:FindMatch(kind)
        if ch.activeRuleID and not (match and match.id == ch.activeRuleID) then
            ns:Trace("SET_EQUIPPED: %s rule %s no longer matches; not re-applying", kind, tostring(ch.activeRuleID))
        elseif ch.activeRuleID and ch.plan then
            local redo = {}
            for slot, itemID in pairs(ch.plan) do
                local worn = GetInventoryItemID("player", slot)
                if worn ~= itemID then
                    ch.returnItems[slot] = worn or false
                    redo[slot] = itemID
                end
            end
            if next(redo) then
                ns:Trace("SET_EQUIPPED: re-applying %s rule items: %s", kind, ns:TraceGear())
                local gen = ch.gen
                ns.Gear:EquipMany(redo, "Re-apply", nil, function() return ch.gen == gen and ch.activeRuleID ~= nil end)
            end
        end
    end
end)

function Rules:Evaluate()
    if not (ns.char and ns.db) then return end
    if not ns.db.options.rulesEnabled then
        state.activeRuleID = nil
        state.partial.trinket.activeRuleID, state.partial.weapon.activeRuleID = nil, nil
        return
    end
    local changed = self:EvaluateSet()
    if evaluatePartial("trinket") then changed = true end
    if evaluatePartial("weapon") then changed = true end
    if changed then ns:Fire("RULE_STATE_CHANGED") end
end

function Rules:EvaluateSet()
    local match = self:FindMatch("set")
    local matchID = match and match.id

    if matchID == state.activeRuleID and not state.reapply then return false end  -- nothing changed

    local reapply = state.reapply   -- a just-saved active rule: keep the original return set
    state.reapply = nil
    if match then
        if not state.activeRuleID and not reapply then
            -- First rule taking over: remember what to go back to.
            state.returnSetID = ns.Sets:GetEquippedID()
            state.returnSetName = ns.Sets:GetName(state.returnSetID)
        end
        state.activeRuleID = matchID
        ns:Trace("Rules: set rule '%s' starts", match.name)
        local setID = ns.Sets:Resolve(match.setID, match.setName)
        ns.Sets:Equip(setID, match.name)
    elseif state.activeRuleID or reapply then
        state.activeRuleID = nil
        ns:Trace("Rules: set rule ended; return set %s", tostring(state.returnSetName))
        local back = ns.Sets:Resolve(state.returnSetID, state.returnSetName)
        state.returnSetID, state.returnSetName = nil, nil
        if back and ns.db.options.restorePrevious then
            ns.Sets:Equip(back, "rule ended")
        end
    else
        return false
    end
    return true
end

-- Debounce bursts of events into one evaluation.
local pending = false
function Rules:RequestEvaluate()
    if pending then return end
    pending = true
    C_Timer.After(0.25, function()
        pending = false
        Rules:Evaluate()
    end)
end

function Rules:PrintStatus()
    local active = state.activeRuleID and self:Get(state.activeRuleID)
    ns:Print("Rules: %s. Active rule: %s.",
        ns.db.options.rulesEnabled and "on" or "off",
        active and ("|cffffd100" .. active.name .. "|r") or "none")
    if state.returnSetName then
        ns:Print("Will return to '%s' when it ends.", state.returnSetName)
    end
    for kind, ch in pairs(state.partial) do
        local r = ch.activeRuleID and self:Get(ch.activeRuleID)
        if r then ns:Print("Active %s rule: |cffffd100%s|r.", kind, r.name) end
    end
    if ns:IsQueued("equip") then ns:Print("A gear swap is waiting for combat to end.") end
    if ns:IsQueued("bars") then ns:Print("A bar load is waiting for combat to end.") end
end

---------------------------------------------------------------------------
-- Triggers. Events cover most conditions; a slow ticker covers the ones
-- without a reliable event (swimming, Lua tests).
---------------------------------------------------------------------------
local TRIGGER_EVENTS = {
    "PLAYER_ENTERING_WORLD", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA",
    "PLAYER_MOUNT_DISPLAY_CHANGED", "PLAYER_UPDATE_RESTING", "GROUP_ROSTER_UPDATE",
    "UPDATE_SHAPESHIFT_FORM", "ACTIVE_TALENT_GROUP_CHANGED",
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
    "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED",   -- flight path start / end
}
for _, event in ipairs(TRIGGER_EVENTS) do
    ns:On(event, function() Rules:RequestEvaluate() end)
end

ns:RegisterCallback("LOGIN", function()
    C_Timer.NewTicker(1, function()
        if ns.db.options.rulesEnabled and #ns.char.rules > 0 then
            Rules:Evaluate()
        end
    end)
end)
