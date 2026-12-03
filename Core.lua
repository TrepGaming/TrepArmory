-- TrepArmory: Core
-- Namespace, saved variables, event dispatch, and the out-of-combat queue.

local ADDON_NAME, ns = ...
_G.TrepArmory = ns

ns.name = ADDON_NAME
ns.version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version") or "dev"

local ACCOUNT_DEFAULTS = {
    dbVersion = 3,
    options = {
        rulesEnabled = true,        -- run the conditional auto-equip engine
        restorePrevious = true,     -- when no rule matches any more, re-equip what was worn before
        clearEmptySlots = true,     -- loading a bar layout empties slots that were empty when it was saved
        useHighestRank = true,      -- place the highest known rank of a saved spell
        announce = true,            -- chat messages when sets/bars change automatically
        theme = nil,                -- nil = automatic (EllesmereUI if installed), "default" or "ellesmere"
        paneButtons = true,         -- To Bank / From Bank under the character pane's Equipment Manager
        charButton = true,          -- TrepArmory button on the character sheet
        bankPanel = {
            enabled = true,         -- show the panel beside the bank window
            side = "RIGHTTOP",      -- see BankPanel.POSITIONS (side + end of that side)
            unlocked = false,       -- draggable
            custom = nil,           -- { point, relativePoint, x, y } once dragged
        },
        armoryBar = {
            shown = true,
            locked = false,         -- starts unlocked (drag handle showing) in the middle of the screen
            scale = 1,
            alwaysOffhand = false,  -- otherwise hidden while wielding a two-hander
            settingsButton = true,  -- gear button left of the sets button, opens TrepArmory
            -- slots on the bar (false = removed); trinkets and weapons by default
            slots = { [13] = true, [14] = true, [16] = true, [17] = true },
            point = nil,            -- { point, relativePoint, x, y } once dragged
        },
    },
}

local CHAR_DEFAULTS = {
    dbVersion = 1,
    itemSets = {},      -- trinket-only / weapon-only sets (ItemSets.lua)
    nextItemSetID = 1,
    barLayouts = {},    -- ordered list of named action bar layouts
    nextLayoutID = 1,
    rules = {},         -- ordered list; first match wins
    nextRuleID = 1,
}

local function applyDefaults(target, defaults)
    for k, v in pairs(defaults) do
        if target[k] == nil then
            if type(v) == "table" then
                target[k] = {}
                applyDefaults(target[k], v)
            else
                target[k] = v
            end
        elseif type(v) == "table" and type(target[k]) == "table" then
            applyDefaults(target[k], v)
        end
    end
end
ns.applyDefaults = applyDefaults

---------------------------------------------------------------------------
-- Output
---------------------------------------------------------------------------
local PREFIX = "|cff4fc3f7TrepArmory|r: "

function ns:Print(fmt, ...)
    local msg = select("#", ...) > 0 and fmt:format(...) or fmt
    DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg)
end

function ns:Announce(fmt, ...)
    if self.db and self.db.options.announce then
        self:Print(fmt, ...)
    end
end

function ns:Debug(fmt, ...)
    if self.debug then
        self:Print("|cff888888" .. fmt .. "|r", ...)
    end
end

---------------------------------------------------------------------------
-- Events: multiple handlers per event, registered by module.
---------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
local handlers = {}

function ns:On(event, fn)
    if not handlers[event] then
        handlers[event] = {}
        eventFrame:RegisterEvent(event)
    end
    table.insert(handlers[event], fn)
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], event, ...)
        if not ok then
            geterrorhandler()(err)
        end
    end
end)

-- Simple internal message bus so the UI can refresh when data changes.
local callbacks = {}
function ns:RegisterCallback(name, fn)
    callbacks[name] = callbacks[name] or {}
    table.insert(callbacks[name], fn)
end

function ns:Fire(name, ...)
    local list = callbacks[name]
    if not list then return end
    for i = 1, #list do
        list[i](...)
    end
end

---------------------------------------------------------------------------
-- Out-of-combat queue. Keyed so a newer request replaces an older one
-- (e.g. two equips queued during one fight: only the last one runs).
---------------------------------------------------------------------------
local queue, queueOrder = {}, {}

function ns:InCombat()
    return InCombatLockdown()
end

-- Runs fn now if possible, otherwise when combat ends. Returns true if it ran now.
function ns:RunOutOfCombat(key, fn)
    if not InCombatLockdown() then
        fn()
        return true
    end
    if not queue[key] then
        table.insert(queueOrder, key)
    end
    queue[key] = fn
    self:Debug("Queued '%s' until combat ends.", key)
    self:Fire("QUEUE_CHANGED")
    return false
end

function ns:IsQueued(key)
    return queue[key] ~= nil
end

ns:On("PLAYER_REGEN_ENABLED", function()
    local order = queueOrder
    local pending = queue
    queue, queueOrder = {}, {}
    for _, key in ipairs(order) do
        local fn = pending[key]
        if fn then
            local ok, err = pcall(fn)
            if not ok then geterrorhandler()(err) end
        end
    end
    ns:Fire("QUEUE_CHANGED")
end)

---------------------------------------------------------------------------
-- Init
---------------------------------------------------------------------------
ns:On("ADDON_LOADED", function(_, name)
    if name ~= ADDON_NAME then return end
    TrepArmoryDB = TrepArmoryDB or {}
    TrepArmoryCharDB = TrepArmoryCharDB or {}
    -- v1 builds saved theme = "default" for everyone; make that "automatic" so
    -- EllesmereUI users get its theme without having to pick it.
    if (TrepArmoryDB.dbVersion or 1) < 2 and TrepArmoryDB.options and TrepArmoryDB.options.theme == "default" then
        TrepArmoryDB.options.theme = nil
    end
    -- v2 stored the bank panel side as RIGHT / LEFT / TOP / BOTTOM, meaning that
    -- side's top or left end. v3 has 12 positions where RIGHT etc. mean "center".
    local bp = TrepArmoryDB.options and TrepArmoryDB.options.bankPanel
    if (TrepArmoryDB.dbVersion or 1) < 3 and bp and bp.side then
        bp.side = ({ RIGHT = "RIGHTTOP", LEFT = "LEFTTOP", TOP = "TOPLEFT", BOTTOM = "BOTTOMLEFT" })[bp.side] or bp.side
    end
    if TrepArmoryDB.dbVersion then TrepArmoryDB.dbVersion = math.max(TrepArmoryDB.dbVersion, 3) end
    applyDefaults(TrepArmoryDB, ACCOUNT_DEFAULTS)
    applyDefaults(TrepArmoryCharDB, CHAR_DEFAULTS)
    ns.db = TrepArmoryDB
    ns.char = TrepArmoryCharDB
    ns:Fire("DB_READY")
end)

ns:On("PLAYER_LOGIN", function()
    ns:Fire("LOGIN")
end)

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

local HELP = {
    "/ta  -  open or close the TrepArmory window",
    "/ta equip <set>  -  equip an Equipment Manager set",
    "/ta deposit <set>  -  move a set's worn and bagged items into the bank (bank open)",
    "/ta withdraw <set>  -  move a set's items from the bank into your bags (bank open)",
    "/ta savebars <name>  -  save your action bars as a named layout",
    "/ta loadbars <name>  -  load a saved bar layout",
    "/ta rules on|off  -  turn automatic rule swaps on or off",
    "/ta bar  -  show or hide the Armory Bar;  /ta bar lock|unlock",
    "/ta status  -  show which rule is active and what is queued",
}

SLASH_TREPARMORY1 = "/treparmory"
SLASH_TREPARMORY2 = "/ta"
SlashCmdList.TREPARMORY = function(msg)
    msg = trim(msg or "")
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()

    if cmd == "" then
        ns.UI:Toggle()
    elseif cmd == "equip" or cmd == "deposit" or cmd == "withdraw" then
        local setID = ns.Sets:FindID(rest)
        if not setID then
            ns:Print("No Equipment Manager set named '%s'.", rest)
            return
        end
        if cmd == "equip" then
            ns.Sets:Equip(setID, "slash command")
        elseif cmd == "deposit" then
            ns.Bank:Deposit(setID)
        else
            ns.Bank:Withdraw(setID)
        end
    elseif cmd == "savebars" then
        ns.Bars:Save(rest)
    elseif cmd == "loadbars" then
        local layout = ns.Bars:FindByName(rest)
        if layout then
            ns.Bars:LoadLayout(layout.id)
        else
            ns:Print("No bar layout named '%s'.", rest)
        end
    elseif cmd == "rules" then
        local arg = rest:lower()
        if arg == "on" then
            ns.db.options.rulesEnabled = true
        elseif arg == "off" then
            ns.db.options.rulesEnabled = false
        else
            ns.db.options.rulesEnabled = not ns.db.options.rulesEnabled
        end
        ns:Print("Automatic rules %s.", ns.db.options.rulesEnabled and "|cff00ff00on|r" or "|cffff4040off|r")
        ns.Rules:RequestEvaluate()
        ns:Fire("OPTIONS_CHANGED")
    elseif cmd == "bar" then
        local o = ns.db.options.armoryBar
        local arg = rest:lower()
        if arg == "lock" then o.locked = true
        elseif arg == "unlock" then o.locked = false; o.shown = true
        else o.shown = not o.shown end
        ns:Fire("ARMORYBAR_CHANGED")
    elseif cmd == "status" then
        ns.Rules:PrintStatus()
    elseif cmd == "bankframe" then
        ns:Print("Bank panel is attached to: %s", ns.BankPanel.hostName or "nothing (floating)")
    elseif cmd == "debug" then
        ns.debug = not ns.debug
        ns:Print("Debug %s.", ns.debug and "on" or "off")
    else
        for _, line in ipairs(HELP) do ns:Print(line) end
    end
end
