-- Offline test harness: mocks the slice of the WoW API TrepArmory uses and
-- runs the logic end to end. It cannot prove the real client behaves the same,
-- only that TrepArmory's own logic does what it should against that model.
--   lua5.1 tests/run.lua   (from the repo root)

local failures, passes = 0, 0
local function check(cond, msg)
    if cond then passes = passes + 1 else failures = failures + 1; print("FAIL: " .. msg) end
end

---------------------------------------------------------------------------
-- Generic frame/proxy mock: any method exists and returns another proxy.
---------------------------------------------------------------------------
local proxyMT
local function proxy() return setmetatable({}, proxyMT) end
proxyMT = {
    __index = function(t, k)
        if k == "GetChecked" or k == "HasFocus" or k == "IsShown" then return function() return false end end
        if k == "GetText" then return function() return "" end end
        local v = proxy()
        rawset(t, k, v)
        return v
    end,
    __call = function() return proxy() end,
}

local eventFrames = {}
function CreateFrame(kind, name)
    local f = proxy()
    local scripts = {}
    rawset(f, "SetScript", function(self, s, fn) scripts[s] = fn end)
    rawset(f, "HookScript", function(self, s, fn) scripts[s] = fn end)
    rawset(f, "GetScript", function(self, s) return scripts[s] end)
    rawset(f, "RegisterEvent", function(self, e) eventFrames[self] = true end)
    rawset(f, "IsShown", function(self) return rawget(self, "_shown") or false end)
    rawset(f, "Show", function(self) self._shown = true; if scripts.OnShow then scripts.OnShow(self) end end)
    rawset(f, "Hide", function(self) self._shown = false end)
    rawset(f, "SetShown", function(self, v) if v then self:Show() else self:Hide() end end)
    rawset(f, "_scripts", scripts)
    if name then _G[name] = f end
    return f
end

local function fire(event, ...)
    for f in pairs(eventFrames) do
        local fn = f._scripts.OnEvent
        if fn then fn(f, event, ...) end
    end
end

---------------------------------------------------------------------------
-- World state
---------------------------------------------------------------------------
local W = {
    combat = false, mounted = false, swimming = false, resting = false, casting = false,
    zone = "Elwynn Forest", subzone = "Goldshire", instance = "none", specGroup = 1, form = 0,
    bars = {}, sets = {}, nextSetID = 10, chat = {}, cursor = nil,
    spells = { [100] = "Fireball", [101] = "Fireball", [200] = "Frost Nova" },
    known = { [101] = true, [200] = true },  -- rank 2 Fireball known, rank 1 saved
    macros = { "MyMacro" },
}
local timers = {}

DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) table.insert(W.chat, m) end }
UIParent = proxy(); GameTooltip = proxy(); UISpecialFrames = {}; PaperDollFrame = proxy(); SlashCmdList = {}
function GameTooltip_Hide() end
function geterrorhandler() return function(e) failures = failures + 1; print("ERROR: " .. tostring(e)) end end
function hooksecurefunc(t, k, hook)
    local orig = t[k]
    t[k] = function(...) local r = { orig(...) }; hook(...); return unpack(r) end
end
function InCombatLockdown() return W.combat end
function UnitAffectingCombat() return W.combat end
function UnitCastingInfo() return W.casting and "Spell" or nil end
function UnitClass() return "Mage", "MAGE" end
function IsMounted() return W.mounted end
function IsSwimming() return W.swimming end
function IsResting() return W.resting end
function IsInGroup() return false end
function IsInRaid() return false end
function IsInInstance() return W.instance ~= "none", W.instance end
function GetShapeshiftForm() return W.form end
function GetRealZoneText() return W.zone end
function GetZoneText() return W.zone end
function GetSubZoneText() return W.subzone end
function GetMinimapZoneText() return W.subzone end
function issecretvalue() return false end
time, date = os.time, os.date

C_Timer = {
    After = function(_, fn) table.insert(timers, fn) end,
    NewTicker = function() return proxy() end,
}
local function flush()
    for _ = 1, 10 do
        if #timers == 0 then return end
        local run = timers; timers = {}
        for _, fn in ipairs(run) do fn() end
    end
end

C_SpecializationInfo = { GetActiveSpecGroup = function() return W.specGroup end }
C_AddOns = { GetAddOnMetadata = function() return "test" end }

-- Action bars
function GetActionInfo(slot)
    local a = W.bars[slot]
    if not a then return nil end
    return a[1], a[2], a[3]
end
function GetMacroInfo(i) local n = W.macros[i]; if n then return n, 1, "/cast Fireball" end end
function GetMacroIndexByName(n) for i, m in ipairs(W.macros) do if m == n then return i end end return 0 end
function ClearCursor() W.cursor = nil end
function GetCursorInfo() return W.cursor and W.cursor[1] or nil end
function PickupMacro(i) W.cursor = { "macro", i } end
function PickupAction(slot) W.cursor = W.bars[slot]; W.bars[slot] = nil end
function PlaceAction(slot)
    assert(not W.combat, "PlaceAction in combat")
    local old = W.bars[slot]; W.bars[slot] = W.cursor; W.cursor = old
end
C_Spell = {
    GetSpellName = function(id) return W.spells[id] end,
    GetSpellInfo = function(name)
        local best
        for id, n in pairs(W.spells) do if n == name and W.known[id] and (not best or id > best) then best = id end end
        return best and { spellID = best } or nil
    end,
    PickupSpell = function(id) if W.known[id] then W.cursor = { "spell", id } end end,
}
C_SpellBook = { IsSpellKnown = function(id) return W.known[id] == true end }
C_Item = { PickupItem = function(id) W.cursor = { "item", id } end }

-- Equipment Manager
local function addSet(name)
    local id = W.nextSetID; W.nextSetID = id + 1
    W.sets[id] = { name = name, equipped = false }
    return id
end
C_EquipmentSet = {
    GetEquipmentSetIDs = function()
        local ids = {}; for id in pairs(W.sets) do table.insert(ids, id) end; table.sort(ids); return ids
    end,
    GetEquipmentSetInfo = function(id)
        local s = W.sets[id]; if not s then return nil end
        return s.name, 1, id, s.equipped, 10, s.equipped and 10 or 0, 10, 0
    end,
    GetEquipmentSetID = function(name) for id, s in pairs(W.sets) do if s.name == name then return id end end end,
    EquipmentSetContainsLockedItems = function() return false end,
    UseEquipmentSet = function(id)
        assert(not W.combat, "UseEquipmentSet in combat")
        for sid, s in pairs(W.sets) do s.equipped = (sid == id) end
        W.useCount = (W.useCount or 0) + 1
        fire("EQUIPMENT_SWAP_FINISHED", true, id)
        return true
    end,
    SaveEquipmentSet = function() end,
    CreateEquipmentSet = function(name) addSet(name) end,
    PickupEquipmentSet = function(id) W.cursor = { "equipmentset", W.sets[id].name } end,
}

---------------------------------------------------------------------------
-- Load the addon
---------------------------------------------------------------------------
local ns = {}
for _, file in ipairs({ "Core.lua", "Sets.lua", "Bars.lua", "Conditions.lua", "Rules.lua", "UI.lua" }) do
    local chunk = assert(loadfile(file))
    chunk("TrepArmory", ns)
end

local RAID = addSet("Raid")
local RIDING = addSet("Riding")
W.sets[RAID].equipped = true

fire("ADDON_LOADED", "TrepArmory")
fire("PLAYER_LOGIN")
flush()
check(ns.db and ns.char, "saved variables initialised")

---------------------------------------------------------------------------
-- 1. Save bars to a set; equipping restores them
---------------------------------------------------------------------------
W.bars = { [1] = { "spell", 100 }, [2] = { "spell", 200 }, [3] = { "macro", 1 }, [145] = { "item", 6948 } }
ns.Sets:SaveBars(RAID)
check(ns.Sets:HasBars(RAID), "bars saved to Raid")
check(ns.Bars:CountFilled(ns.char.links[RAID].bars) == 4, "4 filled slots captured (incl. slot 145)")
check(ns.char.links[RAID].bars.slots[130] == nil, "vehicle/override slots 121-144 are not captured")

W.bars = { [2] = { "item", 1234 }, [7] = { "spell", 200 } }   -- mess the bars up
W.sets[RAID].equipped = false
C_EquipmentSet.UseEquipmentSet(RAID)                             -- equip via "Blizzard UI"
check(W.bars[1] and W.bars[1][1] == "spell" and W.bars[1][2] == 101,
    "slot 1 restored, upgraded from rank 1 (100) to known rank 2 (101)")
check(W.bars[2] and W.bars[2][2] == 200, "slot 2 restored")
check(W.bars[3] and W.bars[3][1] == "macro", "macro restored by name")
check(W.bars[145] and W.bars[145][2] == 6948, "slot 145 restored")
check(W.bars[7] == nil, "slot empty when saved was cleared")

-- loadBars off: equip should not touch bars
ns.Sets:SetLoadBars(RAID, false)
W.bars[1] = nil
W.sets[RAID].equipped = false
C_EquipmentSet.UseEquipmentSet(RAID)
check(W.bars[1] == nil, "auto-load disabled leaves bars alone")
ns.Sets:SetLoadBars(RAID, true)

-- missing macro is reported, not fatal
W.macros = {}
ns.Bars:Load(ns.char.links[RAID].bars, "Raid")
check(#ns.Bars.lastResult.failed == 1, "missing macro reported as one skipped slot")
W.macros = { "MyMacro" }

---------------------------------------------------------------------------
-- 2. Combat queue
---------------------------------------------------------------------------
W.combat = true
local before = W.useCount
ns.Sets:Equip(RAID, "test")
check(W.useCount == before, "no equip attempted in combat")
check(ns:IsQueued("equip"), "equip queued")
ns.Sets:Equip(RIDING, "test")   -- newer request replaces older
W.combat = false
fire("PLAYER_REGEN_ENABLED")
check(W.sets[RIDING].equipped and W.useCount == before + 1, "only the latest queued equip ran after combat")
check(not ns:IsQueued("equip"), "queue drained")
C_EquipmentSet.UseEquipmentSet(RAID)

---------------------------------------------------------------------------
-- 3. Rules: mounted -> Riding, then back to Raid
---------------------------------------------------------------------------
local rule = ns.Rules:Create()
rule.name = "Riding gear"
ns.Rules:SetSet(rule, RIDING)
ns.Rules:SetCondition(rule, "mounted", { negate = false })
flush()
check(W.sets[RAID].equipped, "rule doesn't fire while unmounted")

W.mounted = true; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); flush()
check(W.sets[RIDING].equipped, "mounting equips Riding")
check(ns.Rules.state.returnSetID == RAID, "remembers Raid to return to")

-- manual swap while rule still active is respected (no fighting)
local n = W.useCount
fire("ZONE_CHANGED"); flush()
check(W.useCount == n, "no re-equip while the same rule stays active")

W.mounted = false; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); flush()
check(W.sets[RAID].equipped, "dismounting returns to Raid")
check(ns.Rules.state.activeRuleID == nil, "no active rule after dismount")

-- priority: zone rule above mounted rule
local zoneRule = ns.Rules:Create()
ns.Rules:SetSet(zoneRule, RAID)
ns.Rules:SetCondition(zoneRule, "zone", { negate = false, arg = "Molten Core, Blackwing Lair" })
ns.Rules:Move(zoneRule.id, -1)
check(ns.char.rules[1].id == zoneRule.id, "rule moved to top")
W.zone = "Molten Core"; W.mounted = true; fire("ZONE_CHANGED_NEW_AREA"); flush()
check(ns.Rules.state.activeRuleID == zoneRule.id, "higher-priority zone rule wins over mounted rule")
W.zone = "Elwynn Forest"; W.mounted = false; flush(); fire("ZONE_CHANGED_NEW_AREA"); flush()

-- negated condition + rules off
ns.Rules:SetCondition(rule, "mounted", nil)
ns.Rules:SetCondition(rule, "resting", { negate = true })
check(ns.Rules:Matches(rule), "'not resting' matches when not resting")
W.resting = true
check(not ns.Rules:Matches(rule), "'not resting' fails when resting")

-- Lua condition: errors are false, valid code works
ns.Rules:SetCondition(rule, "resting", nil)
ns.Rules:SetCondition(rule, "lua", { arg = "nil_table.field" })
check(not ns.Rules:Matches(rule), "erroring Lua test counts as false")
ns.Rules:SetCondition(rule, "lua", { arg = "GetShapeshiftForm() == 0" })
check(ns.Rules:Matches(rule), "valid Lua test passes")
ns.Rules:SetCondition(rule, "lua", { arg = "this is not lua" })
check(not ns.Rules:Matches(rule), "uncompilable Lua test counts as false")

-- spec group
ns.Rules:SetCondition(rule, "lua", nil)
ns.Rules:SetCondition(rule, "specgroup", { arg = "2" })
check(not ns.Rules:Matches(rule), "spec group 2 false on primary")
W.specGroup = 2
check(ns.Rules:Matches(rule), "spec group 2 true on secondary")
W.specGroup = 1

-- empty rule never matches
local empty = ns.Rules:Create(); ns.Rules:SetSet(empty, RAID)
check(not ns.Rules:Matches(empty), "rule with no conditions never matches")

---------------------------------------------------------------------------
-- 4. Reconciliation: rename, then delete & recreate
---------------------------------------------------------------------------
W.sets[RAID].name = "Raid BiS"
fire("EQUIPMENT_SETS_CHANGED")
check(ns.char.links[RAID].name == "Raid BiS", "link follows a rename")
check(zoneRule.setName == "Raid BiS", "rule follows a rename")

W.sets[RAID] = nil
fire("EQUIPMENT_SETS_CHANGED")
check(ns.char.links[RAID].orphan, "link kept (orphaned) after delete")
local NEW = addSet("Raid BiS")
fire("EQUIPMENT_SETS_CHANGED")
check(ns.char.links[NEW] and ns.char.links[NEW].bars and not ns.char.links[RAID],
    "bars re-attach to a recreated set with the same name")
check(zoneRule.setID == NEW, "rule re-points to the recreated set")

---------------------------------------------------------------------------
-- 5. snapshotOnSave hook
---------------------------------------------------------------------------
ns.db.options.snapshotOnSave = true
ns.char.links[RIDING] = nil
C_EquipmentSet.SaveEquipmentSet(RIDING)
check(ns.Sets:HasBars(RIDING), "saving in Equipment Manager captures bars when option on")

---------------------------------------------------------------------------
-- 6. Slash commands and UI smoke test
---------------------------------------------------------------------------
SlashCmdList.TREPARMORY("save riding")
SlashCmdList.TREPARMORY("status")
SlashCmdList.TREPARMORY("bogus")
SlashCmdList.TREPARMORY("")          -- builds + shows the window
for i = 1, 3 do ns.UI:ShowPanel(i) end
ns.UI.current = 2
ns:Fire("RULES_CHANGED")
check(TrepArmoryFrame ~= nil, "window built")

print(("%d passed, %d failed"):format(passes, failures))
os.exit(failures == 0 and 0 or 1)
