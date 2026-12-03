-- TrepArmory: Rules
-- Ordered rules; the first enabled rule whose conditions all hold decides which
-- Equipment Manager set should be worn. The engine only acts on *changes* in
-- which rule matches, so it never fights a manual swap you make while a rule
-- is still in effect.

local _, ns = ...
local Rules = {}
ns.Rules = Rules

local state = {
    activeRuleID = nil,   -- rule currently in effect
    returnSetID = nil,    -- set worn before the first rule took over
    returnSetName = nil,
}
Rules.state = state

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
             conditions = copyConditions(rule.conditions) }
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
    rule.setID = draft.setID
    rule.setName = draft.setID and ns.Sets:GetName(draft.setID) or draft.setName
    rule.conditions = conditions
    -- A rule that changed may no longer be the one in effect; let the engine re-decide.
    if self.state.activeRuleID == rule.id then self.state.activeRuleID = nil; self.state.reapply = true end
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
function Rules:Matches(rule)
    if not rule.enabled or #rule.conditions == 0 then return false end
    if not ns.Sets:Resolve(rule.setID, rule.setName) then return false end
    for _, cond in ipairs(rule.conditions) do
        if not ns.Conditions:Check(cond) then return false end
    end
    return true
end

function Rules:FindMatch()
    for _, rule in ipairs(ns.char.rules) do
        if self:Matches(rule) then return rule end
    end
end

function Rules:Evaluate()
    if not (ns.char and ns.db) then return end
    if not ns.db.options.rulesEnabled then
        state.activeRuleID = nil
        return
    end

    local match = self:FindMatch()
    local matchID = match and match.id

    if matchID == state.activeRuleID then return end  -- nothing changed

    local reapply = state.reapply   -- a just-saved active rule: keep the original return set
    state.reapply = nil
    if match then
        if not state.activeRuleID and not reapply then
            -- First rule taking over: remember what to go back to.
            state.returnSetID = ns.Sets:GetEquippedID()
            state.returnSetName = ns.Sets:GetName(state.returnSetID)
        end
        state.activeRuleID = matchID
        local setID = ns.Sets:Resolve(match.setID, match.setName)
        ns.Sets:Equip(setID, match.name)
    elseif state.activeRuleID or reapply then
        state.activeRuleID = nil
        local back = ns.Sets:Resolve(state.returnSetID, state.returnSetName)
        state.returnSetID, state.returnSetName = nil, nil
        if back and ns.db.options.restorePrevious then
            ns.Sets:Equip(back, "rule ended")
        end
    else
        return
    end
    ns:Fire("RULE_STATE_CHANGED")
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
