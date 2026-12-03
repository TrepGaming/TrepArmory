-- TrepArmory: Conditions
-- Each condition answers "is this true right now?". A rule holds a list of
-- { key = "...", negate = bool, arg = ... } entries, all of which must pass.

local _, ns = ...
local Conditions = {}
ns.Conditions = Conditions

local list, byKey = {}, {}

-- argType: nil (no argument), "choice" (pick from choices()), "text", "lua"
local function register(key, label, argType, eval, argHint, choices)
    local def = { key = key, label = label, argType = argType, eval = eval, argHint = argHint, choices = choices }
    table.insert(list, def)
    byKey[key] = def
end

local function instanceType()
    local inInstance, kind = IsInInstance()
    return inInstance and kind or "none"
end

local function zoneMatches(arg)
    if not arg or arg == "" then return false end
    local names = {
        (GetRealZoneText() or ""):lower(),
        (GetZoneText() or ""):lower(),
        (GetSubZoneText() or ""):lower(),
        (GetMinimapZoneText() or ""):lower(),
    }
    for want in arg:gmatch("[^,]+") do
        want = want:gsub("^%s+", ""):gsub("%s+$", ""):lower()
        if want ~= "" then
            for _, have in ipairs(names) do
                if have == want then return true end
            end
        end
    end
    return false
end

register("mounted",     "Mounted",               nil, function() return IsMounted() end)
register("swimming",    "Swimming",              nil, function() return IsSwimming() end)
register("combat",      "In combat",             nil, function() return UnitAffectingCombat("player") end)
register("resting",     "Resting (inn or city)", nil, function() return IsResting() end)
register("group",       "In a group",            nil, function() return IsInGroup() end)
register("raidgroup",   "In a raid group",       nil, function() return IsInRaid() end)
register("dungeon",     "In a dungeon",          nil, function() return instanceType() == "party" end)
register("raid",        "In a raid instance",    nil, function() return instanceType() == "raid" end)
register("battleground","In a battleground",     nil, function() return instanceType() == "pvp" end)
register("arena",       "In an arena",           nil, function() return instanceType() == "arena" end)
-- Forms/stances are stored by spell (ID + name), not by stance-bar position,
-- because a druid's bar positions shift as new forms are learned. The name is
-- compared too, so a form whose spell ID changes but keeps its name still
-- matches. A form with a new name (e.g. Bear Form -> Dire Bear Form) has to be
-- picked again.
local function activeForm()
    local index = GetShapeshiftForm()
    if not index or index == 0 then return 0, nil end
    local _, _, _, spellID = GetShapeshiftFormInfo(index)
    return spellID, spellID and C_Spell.GetSpellName(spellID)
end
Conditions.ActiveForm = activeForm

register("form", "Stance / form", "choice",
    function(arg, cond)
        local want = tonumber(arg)
        if want == nil then return false end
        local spellID, name = activeForm()
        if want == 0 then return spellID == 0 end
        return spellID == want or (name ~= nil and name == cond.argName)
    end,
    "Shows the forms or stances you know right now",
    function()
        local choices = { { value = 0, text = "No form / stance" } }
        for i = 1, GetNumShapeshiftForms() do
            local _, _, _, spellID = GetShapeshiftFormInfo(i)
            if spellID then
                table.insert(choices, { value = spellID, text = C_Spell.GetSpellName(spellID) or ("Form " .. i) })
            end
        end
        return choices
    end)

register("specgroup", "Specialization", "choice",
    function(arg)
        return tonumber(arg) ~= nil and C_SpecializationInfo.GetActiveSpecGroup() == tonumber(arg)
    end,
    "Primary or Secondary talents (dual spec)",
    function()
        return { { value = 1, text = "Primary" }, { value = 2, text = "Secondary" } }
    end)

register("zone", "Zone / subzone", "text", zoneMatches, "exact name, comma-separated for several")
register("lua", "Lua test", "lua", nil, "expression, e.g. UnitLevel('player') < 60")

---------------------------------------------------------------------------
-- Lua tests are compiled once and cached. Errors (including touching a
-- Midnight "secret" value in combat) count as false rather than breaking.
---------------------------------------------------------------------------
local compiled = {}

function Conditions:Compile(code)
    if compiled[code] ~= nil then return compiled[code] end
    local fn, err = loadstring("return " .. code, "TrepArmory rule")
    if not fn then fn, err = loadstring(code, "TrepArmory rule") end
    compiled[code] = fn or false
    return fn or false, err
end

byKey.lua.eval = function(arg)
    if not arg or arg == "" then return false end
    local fn = Conditions:Compile(arg)
    if not fn then return false end
    local ok, result = pcall(fn)
    if not ok then
        ns:Debug("Lua test error: %s", tostring(result))
        return false
    end
    -- A secret boolean can't be tested by addon code; treat it as false.
    if issecretvalue and issecretvalue(result) then return false end
    return result and true or false
end

---------------------------------------------------------------------------
-- Public
---------------------------------------------------------------------------
function Conditions:All() return list end
function Conditions:Get(key) return byKey[key] end

-- Evaluates one { key, negate, arg } entry. Unknown keys fail closed.
function Conditions:Check(cond)
    local def = byKey[cond.key]
    if not def then return false end
    local ok, value = pcall(def.eval, cond.arg, cond)
    if not ok then
        ns:Debug("Condition '%s' errored: %s", cond.key, tostring(value))
        return false
    end
    value = value and true or false
    if cond.negate then return not value end
    return value
end

function Conditions:Describe(cond)
    local def = byKey[cond.key]
    if not def then return "?" .. tostring(cond.key) end
    local text = def.label
    if def.argType and cond.arg and cond.arg ~= "" then
        text = text .. " = " .. tostring(cond.argName or cond.arg)
    end
    if cond.negate then text = "not " .. text end
    return text
end
