-- Offline test harness: mocks the slice of the WoW API TrepArmory uses and
-- runs the logic end to end. It cannot prove the real client behaves the same,
-- only that TrepArmory's own logic does what it should against this model.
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
        if k == "GetChecked" or k == "HasFocus" then return function() return false end end
        if k == "GetText" then return function() return "" end end
        local v = proxy()
        rawset(t, k, v)
        return v
    end,
    __call = function() return proxy() end,
}

-- Textures and font strings remember what's set on them.
local function region()
    local r = proxy()
    rawset(r, "SetTexture", function(self, t) self._tex = t end)
    rawset(r, "SetDesaturated", function(self, v) self._desat = v end)
    rawset(r, "SetText", function(self, t) self._text = t end)
    rawset(r, "GetText", function(self) return self._text end)
    rawset(r, "Show", function(self) self._shown = true end)
    rawset(r, "Hide", function(self) self._shown = false end)
    rawset(r, "SetShown", function(self, v) self._shown = v and true or false end)
    rawset(r, "IsShown", function(self) return self._shown or false end)
    return r
end

local MOCK = { cx = 500, cy = 200 }   -- where frames say their centre is (UIParent is 1600 x 800)

local eventFrames = {}
local frameLog, uiChildren = {}, {}
function CreateFrame(kind, name, parent, template)
    local f = proxy()
    table.insert(frameLog, { frame = f, kind = kind, template = template, parent = parent })
    if parent ~= nil and parent == UIParent then table.insert(uiChildren, f) end
    rawset(f, "GetName", function() return name end)
    rawset(f, "SetSize", function(self, w, h) self._w, self._h = w, h end)
    rawset(f, "GetWidth", function(self) return self._w or 0 end)
    rawset(f, "GetHeight", function(self) return self._h or 0 end)
    rawset(f, "IsVisible", function(self) return rawget(self, "_shown") or false end)
    rawset(f, "IsForbidden", function() return false end)
    rawset(f, "SetText", function(self, t) self._text = t end)
    rawset(f, "GetText", function(self) return self._text or "" end)
    if kind == "DropdownButton" then
        -- Like Blizzard's DropdownButton: SetupMenu generates the menu right away, and every
        -- GenerateMenu walks the description calling each radio's isSelected (for the
        -- selection text). Menu code must cope with being run at any time.
        local function newRoot()
            local root = {}
            function root:CreateRadio(text, isSelected, setSelected, data)
                isSelected(data)
                local desc = { text = text, setSelected = setSelected, data = data }
                function desc:SetEnabled() end
                table.insert(self, desc)
                return desc
            end
            function root:CreateButton(text) local sub = newRoot(); sub.text = text; table.insert(self, sub); return sub end
            function root:CreateTitle() end
            function root:CreateDivider() end
            return root
        end
        rawset(f, "SetupMenu", function(self, gen) self._gen = gen; self:GenerateMenu() end)
        rawset(f, "GenerateMenu", function(self)
            if self._gen then self._menu = newRoot(); self._gen(self, self._menu) end
        end)
        rawset(f, "SetSelectionTranslator", function() end)
    end
    local scripts = {}
    rawset(f, "SetScript", function(_, s, fn) scripts[s] = fn end)
    rawset(f, "HookScript", function(_, s, fn) scripts[s] = fn end)
    rawset(f, "RegisterEvent", function(self) eventFrames[self] = true end)
    rawset(f, "IsShown", function(self) return rawget(self, "_shown") or false end)
    rawset(f, "Show", function(self) self._shown = true; if scripts.OnShow then scripts.OnShow(self) end end)
    rawset(f, "Hide", function(self) self._shown = false end)
    rawset(f, "SetShown", function(self, v) if v then self:Show() else self:Hide() end end)
    rawset(f, "SetPoint", function(self, ...) self._point = { ... } end)
    rawset(f, "GetPoint", function(self) return unpack(self._dragPoint or self._point or {}) end)
    rawset(f, "SetMovable", function(self, v) self._movable = v end)
    rawset(f, "GetFrameLevel", function() return 5 end)
    rawset(f, "GetFrameStrata", function(self) return rawget(self, "_strata") or "MEDIUM" end)
    rawset(f, "SetFrameStrata", function(self, v)
        self._strata = v
        self._strataInCombat = InCombatLockdown() and true or false
    end)
    rawset(f, "GetCenter", function() return MOCK.cx, MOCK.cy end)
    rawset(f, "GetRight", function(self) return rawget(self, "_right") or 600 end)
    rawset(f, "GetLeft", function(self) return rawget(self, "_left") or 100 end)
    rawset(f, "GetBottom", function(self) return self._bottom end)
    rawset(f, "GetEffectiveScale", function() return 1 end)
    rawset(f, "IsMouseOver", function() return false end)
    rawset(f, "SetScale", function(self, v) self._scale = v end)
    rawset(f, "SetAttribute", function(self, k, v) self._attr = self._attr or {}; self._attr[k] = v end)
    rawset(f, "GetScript", function(_, sc) return scripts[sc] end)
    rawset(f, "CreateTexture", function() return region() end)
    rawset(f, "CreateFontString", function() return region() end)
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
    forms = {}, bars = {}, sets = {}, nextSetID = 10, chat = {}, cursor = nil, now = 0,
    spells = { [100] = "Fireball", [101] = "Fireball", [200] = "Frost Nova",
               [5487] = "Bear Form", [768] = "Cat Form", [1066] = "Aquatic Form" },
    known = { [101] = true, [200] = true },  -- rank 2 Fireball known, rank 1 saved
    macros = { "MyMacro" },
    worn = {},          -- [invSlot] = itemID
    containers = {},    -- [bag] = { size = n, items = { [slot] = itemID } }
    lockTicks = 0,      -- moved items stay locked for this many mover ticks
    locks = {},
    invLocks = {},      -- [invSlot] = true while an Equipment Manager swap is moving it
    asyncSwap = false,  -- UseEquipmentSet moves items and finishes on a later timer, like the real client
}
local timers, tickers = {}, {}

DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) table.insert(W.chat, m) end }
UIParent = proxy(); rawset(UIParent, "GetHeight", function() return 800 end)
rawset(UIParent, "GetEffectiveScale", function() return 1 end);
rawset(UIParent, "GetChildren", function() return unpack(uiChildren) end);
rawset(UIParent, "GetWidth", function() return 1600 end);
GameTooltip = proxy(); UISpecialFrames = {}; PaperDollFrame = proxy(); SlashCmdList = {}
rawset(GameTooltip, "SetPoint", function(self, ...) self._point = { ... } end)
rawset(GameTooltip, "ClearAllPoints", function() end)
rawset(GameTooltip, "Show", function(self) self._shown = true end)
rawset(GameTooltip, "SetOwner", function(self, owner, anchor) self._owner, self._anchor = owner, anchor end)
rawset(GameTooltip, "GetOwner", function(self) return self._owner end)
rawset(GameTooltip, "GetEffectiveScale", function() return 1 end)
rawset(GameTooltip, "GetLeft", function(self) return rawget(self, "_left") or 0 end)
rawset(GameTooltip, "GetRight", function(self) return rawget(self, "_right") or 300 end)
local function shoppingTip()
    local t = proxy()
    rawset(t, "IsShown", function(self) return rawget(self, "_hidden") ~= true end)
    rawset(t, "Hide", function(self) self._hidden = true end)
    rawset(t, "GetWidth", function() return 300 end)
    rawset(t, "GetEffectiveScale", function() return 1 end)
    rawset(t, "ClearAllPoints", function(self) self._point = nil end)
    rawset(t, "SetPoint", function(self, ...) self._point = { ... } end)
    return t
end
GameTooltip.shoppingTooltips = { shoppingTip(), shoppingTip() }
function GameTooltip_Hide() end
function StaticPopup_ShowGenericConfirmation(_, cb) cb() end   -- auto-accept
StaticPopupDialogs = {}; OKAY = "Okay"
local alerts = {}
function StaticPopup_Show(which, text) table.insert(alerts, { which, text }) end
function ReloadUI() end

-- EllesmereUI's public skinning API: record every primitive call.
local skinCalls, skinCallback = {}, nil
local function skinnedWith(kind, widget)
    for _, call in ipairs(skinCalls) do if call[1] == kind and call[2] == widget then return true end end
end
local function skinCount(kind) local n = 0; for _, c in ipairs(skinCalls) do if c[1] == kind then n = n + 1 end end; return n end
local facade = setmetatable({ apiVersion = 4, IsEnabled = function() return true end }, {
    __index = function(_, kind) return function(widget) table.insert(skinCalls, { kind, widget }) end end,
})
EllesmereUI = { RegisterSkin = function(name, fn) skinCallback = fn; return name == "TrepArmory" end }
function geterrorhandler() return function(e) failures = failures + 1; print("ERROR: " .. tostring(e)) end end
function hooksecurefunc(t, k, hook)
    if type(t) == "string" then return end
    local orig = t[k]
    t[k] = function(...) local r = { orig(...) }; hook(...); return unpack(r) end
end
function InCombatLockdown() return W.combat end
function IsShiftKeyDown() return false end
function UnitAffectingCombat() return W.combat end
function UnitCastingInfo() return W.casting and "Spell" or nil end
function UnitClass() return "Druid", "DRUID" end
function IsMounted() return W.mounted or W.taxi end
function UnitOnTaxi() return W.taxi or false end
function IsSwimming() return W.swimming end
function IsResting() return W.resting end
function IsInGroup() return false end
function IsInRaid() return false end
function IsInInstance() return W.instance ~= "none", W.instance end
function GetShapeshiftForm() return W.form end
function GetNumShapeshiftForms() return #W.forms end
function GetShapeshiftFormInfo(i) local id = W.forms[i]; return 1, W.form == i, true, id end
function GetRealZoneText() return W.zone end
function GetZoneText() return W.zone end
function GetSubZoneText() return W.subzone end
function GetMinimapZoneText() return W.subzone end
function GetTime() return W.now end
function issecretvalue() return false end
time, date = os.time, os.date

-- Lua 5.1 has no bit library; WoW does.
bit = {
    band = function(a, b)
        local r, p = 0, 1
        while a > 0 and b > 0 do
            if a % 2 == 1 and b % 2 == 1 then r = r + p end
            a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2
        end
        return r
    end,
    lshift = function(a, n) return a * 2 ^ n end,
    rshift = function(a, n) return math.floor(a / 2 ^ n) end,
}

C_Timer = {
    After = function(delay, fn) table.insert(timers, { delay = delay or 0, fn = fn, n = #timers }) end,
    NewTicker = function(_, fn)
        local t = { fn = fn, cancelled = false }
        function t:Cancel() self.cancelled = true end
        table.insert(tickers, t)
        return t
    end,
}
local function flush()
    for _ = 1, 10 do
        if #timers == 0 then return end
        local run = timers; timers = {}
        -- shorter delays first (stable), so a timeout never beats the thing it guards
        table.sort(run, function(a, b) if a.delay ~= b.delay then return a.delay < b.delay end return a.n < b.n end)
        for _, t in ipairs(run) do t.fn() end
    end
end
-- Run the bank mover's ticker until it stops (the rules ticker never stops; it isn't tagged).
local function runMover(maxTicks)
    for _ = 1, maxTicks or 200 do
        local live = false
        for _, t in ipairs(tickers) do
            if not t.cancelled and t.mover then
                live = true
                W.now = W.now + 0.15
                for key, n in pairs(W.locks) do W.locks[key] = n > 1 and n - 1 or nil end
                t.fn()
            end
        end
        if not live then return end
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
function CursorHasItem() return W.cursor ~= nil and W.cursor[1] == "item" end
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
C_Item = {
    PickupItem = function(id) W.cursor = { "item", id } end,
    GetItemNameByID = function(id) return "Item" .. id end,
    GetItemIconByID = function() return 1 end,
    GetItemQualityByID = function() return 3 end,
    GetItemInfoInstant = function(id)
        if type(id) == "string" then id = tonumber(id:match("item:(%d+)")) end
        return id, "Weapon", "x", W.equipLoc[id] or "INVTYPE_WEAPON"
    end,
}
W.equipLoc = {}          -- itemID -> INVTYPE_*
W.fits = {}              -- itemID -> { [invSlot] = true }
ITEM_QUALITY_COLORS = { [3] = { r = 0, g = 0.4, b = 1 } }
function GetInventoryItemTexture(_, slot) return W.worn[slot] and 1 or nil end
function GetInventorySlotInfo() return 0, "empty" end
function GetInventoryItemQuality(_, slot) return W.worn[slot] and 3 or nil end
function GetInventoryItemCooldown() return 0, 0, 1 end

-- Containers / inventory. Cursor holds { "item", itemID, from = {bag, slot} or {inv = slot} }.
Enum = { BagIndex = { Backpack = 0, Bag_4 = 4, ReagentBag = 5, CharacterBankTab_1 = 6, CharacterBankTab_9 = 14 },
         BankType = { Character = 0 } }
ITEM_INVENTORY_LOCATION_PLAYER = 0x00100000
ITEM_INVENTORY_LOCATION_BAGS = 0x00200000
ITEM_INVENTORY_LOCATION_BANK = 0x00400000
ITEM_INVENTORY_BAG_BIT_OFFSET = 8
ITEM_INVENTORY_BANK_BAG_OFFSET = 5
INVSLOT_FIRST_EQUIPPED, INVSLOT_LAST_EQUIPPED = 1, 19
EQUIPMENT_SET_EMPTY_SLOT, EQUIPMENT_SET_IGNORED_SLOT, EQUIPMENT_SET_ITEM_MISSING = 0, 1, -1

local function bag(b) W.containers[b] = W.containers[b] or { size = 0, items = {} }; return W.containers[b] end
C_Container = {
    GetContainerNumSlots = function(b) return bag(b).size end,
    GetContainerNumFreeSlots = function(b)
        local c, used = bag(b), 0
        for _ in pairs(c.items) do used = used + 1 end
        return c.size - used, 0
    end,
    GetContainerItemID = function(b, s) return bag(b).items[s] end,
    GetContainerItemInfo = function(b, s)
        local id = bag(b).items[s]
        return id and { itemID = id, isLocked = W.locks[b .. ":" .. s] ~= nil } or nil
    end,
    PickupContainerItem = function(b, s)
        if W.swapPending and W.locks[b .. ":" .. s] then W.conflict = true; return end
        local c = bag(b)
        if W.cursor and W.cursor[1] == "item" then
            if W.bankRefuses and b >= 6 then return end      -- leave it on the cursor
            if c.items[s] then return end                     -- (no swapping in this model)
            c.items[s] = W.cursor[2]
            local from = W.cursor.from
            if from.inv then W.worn[from.inv] = nil else bag(from[1]).items[from[2]] = nil end
            if W.lockTicks > 0 then W.locks[b .. ":" .. s] = W.lockTicks end
            W.cursor = nil
        elseif c.items[s] then
            W.cursor = { "item", c.items[s], from = { b, s } }
        end
    end,
}
C_Bank = { FetchPurchasedBankTabIDs = function() return { 6, 7 } end }
-- The real client returns no value at all (not nil) for an empty slot.
function GetInventoryItemID(_, slot) local id = W.worn[slot]; if id then return id end end
function IsInventoryItemLocked(slot) return W.invLocks[slot] ~= nil end
local WEAPON = { [16] = true, [17] = true, [18] = true }
function PickupInventoryItem(slot)
    assert(not W.combat or WEAPON[slot], "armor/trinket change in combat")
    if W.invLocks[slot] then W.conflict = true; return end   -- touching an item mid-swap
    if W.cursor and W.cursor[1] == "item" then   -- equip what's on the cursor, swapping
        local old = W.worn[slot]
        W.worn[slot] = W.cursor[2]
        local from = W.cursor.from
        if from.inv then W.worn[from.inv] = old else bag(from[1]).items[from[2]] = old end
        W.cursor = nil
    elseif W.worn[slot] then
        W.cursor = { "item", W.worn[slot], from = { inv = slot } }
    end
end
-- The real client fills this with item links, not IDs.
local function itemLink(id) return ("|cffa335ee|Hitem:%d::::::::80:::::|h[Item %d]|h|r"):format(id, id) end
function GetInventoryItemsForSlot(invSlot, out)
    for inv, id in pairs(W.worn) do
        if W.fits[id] and W.fits[id][invSlot] then out[ITEM_INVENTORY_LOCATION_PLAYER + inv] = itemLink(id) end
    end
    for b, c in pairs(W.containers) do
        for s, id in pairs(c.items) do
            if W.fits[id] and W.fits[id][invSlot] then
                if b >= 6 then
                    out[ITEM_INVENTORY_LOCATION_BANK + ITEM_INVENTORY_LOCATION_BAGS + (b - 5) * 256 + s] = itemLink(id)
                else
                    out[ITEM_INVENTORY_LOCATION_PLAYER + ITEM_INVENTORY_LOCATION_BAGS + b * 256 + s] = itemLink(id)
                end
            end
        end
    end
end

-- Equipment Manager: set.items[invSlot] = itemID; locations are computed from where the items are now.
local function locate(itemID)
    for inv, id in pairs(W.worn) do if id == itemID then return ITEM_INVENTORY_LOCATION_PLAYER + inv end end
    for b, c in pairs(W.containers) do
        for s, id in pairs(c.items) do
            if id == itemID then
                if b >= 6 then
                    return ITEM_INVENTORY_LOCATION_BANK + ITEM_INVENTORY_LOCATION_BAGS + (b - 5) * 256 + s
                end
                return ITEM_INVENTORY_LOCATION_PLAYER + ITEM_INVENTORY_LOCATION_BAGS + b * 256 + s
            end
        end
    end
    return EQUIPMENT_SET_ITEM_MISSING
end
local function addSet(name, items)
    local id = W.nextSetID; W.nextSetID = id + 1
    W.sets[id] = { name = name, equipped = false, items = items or {} }
    return id
end
C_EquipmentSet = {
    GetEquipmentSetIDs = function()
        local ids = {}; for id in pairs(W.sets) do table.insert(ids, id) end; table.sort(ids); return ids
    end,
    GetEquipmentSetInfo = function(id)
        local s = W.sets[id]; if not s then return nil end
        local equipped = s.equipped
        if W.asyncSwap then   -- worked out from what's worn, as the client does
            equipped = next(s.items) ~= nil
            for inv, item in pairs(s.items) do if W.worn[inv] ~= item then equipped = false end end
        end
        return s.name, 1, id, equipped, 10, equipped and 10 or 0, 10, 0
    end,
    GetEquipmentSetID = function(name) for id, s in pairs(W.sets) do if s.name == name then return id end end end,
    EquipmentSetContainsLockedItems = function() return false end,
    UseEquipmentSet = function(id)
        assert(not W.combat, "UseEquipmentSet in combat")
        if W.realSwap then
            -- What /ta trace showed on WoW: Forever: EQUIPMENT_SWAP_FINISHED ~50 ms
            -- after the call, no item locks at all, and the server swap lands
            -- ~400 ms later, exchanging whatever is in those two places by then.
            local moves = {}
            for inv, item in pairs(W.sets[id].items) do
                if W.worn[inv] ~= item then
                    for b, c in pairs(W.containers) do
                        for sl, it in pairs(c.items) do
                            if it == item then table.insert(moves, { inv = inv, b = b, s = sl }) end
                        end
                    end
                end
            end
            W.useCount = (W.useCount or 0) + 1
            C_Timer.After(0.05, function() fire("EQUIPMENT_SWAP_FINISHED", true, id) end)
            C_Timer.After(0.4, function()
                for _, m in ipairs(moves) do
                    local c = bag(m.b)
                    W.worn[m.inv], c.items[m.s] = c.items[m.s], W.worn[m.inv]
                end
            end)
            return true
        end
        if W.asyncSwap then
            -- lock every item the swap moves; it lands on a later frame, or fails if
            -- anything else picks those items up in the meantime
            local moves = {}
            for inv, item in pairs(W.sets[id].items) do
                if W.worn[inv] ~= item then
                    for b, c in pairs(W.containers) do
                        for sl, it in pairs(c.items) do
                            if it == item then table.insert(moves, { inv = inv, b = b, s = sl }) end
                        end
                    end
                end
            end
            for _, m in ipairs(moves) do W.invLocks[m.inv] = true; W.locks[m.b .. ":" .. m.s] = 1000 end
            W.swapPending = id; W.conflict = false
            W.useCount = (W.useCount or 0) + 1
            if W.optimistic then
                -- items show in their new places at once and the finish event fires
                -- inside this call, but they stay locked until the server confirms
                for _, m in ipairs(moves) do
                    local c = bag(m.b)
                    W.worn[m.inv], c.items[m.s] = c.items[m.s], W.worn[m.inv]
                end
                fire("EQUIPMENT_SWAP_FINISHED", true, id)
                C_Timer.After(0.5, function()
                    for _, m in ipairs(moves) do W.invLocks[m.inv] = nil; W.locks[m.b .. ":" .. m.s] = nil end
                    if W.conflict then W.swapFailed = true end
                    W.swapPending = nil
                end)
                return true
            end
            if W.finishEarly then fire("EQUIPMENT_SWAP_FINISHED", true, id) end
            C_Timer.After(0.5, function()
                local ok = not W.conflict
                for _, m in ipairs(moves) do
                    W.invLocks[m.inv] = nil; W.locks[m.b .. ":" .. m.s] = nil
                    if ok then
                        local c = bag(m.b)
                        W.worn[m.inv], c.items[m.s] = c.items[m.s], W.worn[m.inv]
                    end
                end
                if not ok then W.swapFailed = true end
                W.swapPending = nil
                if not W.finishEarly then fire("EQUIPMENT_SWAP_FINISHED", ok, id) end
            end)
            return true
        end
        for sid, s in pairs(W.sets) do s.equipped = (sid == id) end
        W.useCount = (W.useCount or 0) + 1
        fire("EQUIPMENT_SWAP_FINISHED", true, id)
        return true
    end,
    PickupEquipmentSet = function(id) W.cursor = { "equipmentset", W.sets[id].name } end,
    GetItemIDs = function(id) return W.sets[id].items end,
    GetItemLocations = function(id)
        local out = {}
        for inv = 1, 19 do
            local item = W.sets[id].items[inv]
            out[inv] = item and locate(item) or EQUIPMENT_SET_EMPTY_SLOT
        end
        return out
    end,
}

---------------------------------------------------------------------------
-- Load the addon, with v0.1-style saved data to migrate
---------------------------------------------------------------------------
TrepArmoryDB = { options = { theme = "ellesmere", bankPanel = { side = "RIGHT" } } }   -- an old (v1/v2) profile
TrepArmoryCharDB = {
    links = { [99] = { name = "Old Set", loadBars = true,
        bars = { slots = { [1] = { t = "spell", id = 200, name = "Frost Nova" } }, savedAt = 1 } } },
}

local ns = {}
for _, file in ipairs({ "Core.lua", "Skin.lua", "Widgets.lua", "Sets.lua", "Bars.lua", "Bank.lua", "ItemSets.lua",
    "Conditions.lua", "Rules.lua", "ArmoryBar.lua", "BankPanel.lua", "UI.lua" }) do
    local chunk = assert(loadfile(file))
    chunk("TrepArmory", ns)
end

-- An addon registering its Armory Bar button before TrepArmory has even loaded its settings
-- (BarButtons:Add before the bar is built).
local early = { active = false, label = "", desat = true, clicks = {} }
local earlySpec = {
    icon = "Interface\\Icons\\Early",
    onClick = function(button, mouseButton) table.insert(early.clicks, mouseButton) end,
    tooltip = function(tt) early.tooltipWith = tt end,
    active = function() return early.active end,
    desaturated = function() return early.desat end,
    label = function() return early.label end,
}
local addedEarly = ns.BarButtons:Add("Early", earlySpec)

CharacterFrame = CreateFrame("Frame", "CharacterFrame")
CharacterFrame.ModeTabs = { Tabs = {} }
for i = 1, 3 do
    local t = CreateFrame("Frame"); t:Show(); t._bottom = 500 - i * 60
    CharacterFrame.ModeTabs.Tabs[i] = t
end
CharacterFrame.ModeTabs.Tabs[3]:Hide()   -- e.g. a tab this character doesn't have
local RAID = addSet("Raid", { [1] = 1001, [5] = 1005, [13] = 1013 })
local RIDING = addSet("Riding", { [13] = 2013 })
local CAT = addSet("Cat", { [1] = 1001 })   -- shares its head piece with Raid
local BEAR = addSet("Bear")
W.sets[RAID].equipped = true

fire("ADDON_LOADED", "TrepArmory")
fire("PLAYER_LOGIN")
flush()
-- EllesmereUI hands over its facade at PLAYER_LOGIN, after our LOGIN work.
check(skinCallback ~= nil, "registered with EllesmereUI's skinning API")
skinCallback(facade)
-- Tag tickers created from here on (the bank mover's) so runMover can tell them from the rules ticker.
local origNewTicker = C_Timer.NewTicker
C_Timer.NewTicker = function(i, fn) local t = origNewTicker(i, fn); t.mover = true; return t end
check(ns.db and ns.char, "saved variables initialised")

---------------------------------------------------------------------------
-- 0. Migration from v0.1
---------------------------------------------------------------------------
check(ns.char.links == nil, "v0.1 links removed")
local migrated = ns.Bars:FindByName("Old Set")
check(migrated and migrated.slots[1].id == 200, "v0.1 set bars became a named layout")
check(migrated and migrated.autoLoad == false, "migrated layout does not auto-load")
ns.Bars:Delete(migrated.id)

---------------------------------------------------------------------------
-- 1. Bar layouts are independent of sets
---------------------------------------------------------------------------
W.bars = { [1] = { "spell", 100 }, [2] = { "spell", 200 }, [3] = { "macro", 1 }, [145] = { "item", 6948 } }
local layout = ns.Bars:Save("Raid bars")
check(layout and ns.Bars:CountFilled(layout) == 4, "layout saved with 4 filled slots (incl. 145)")
check(layout.slots[130] == nil, "vehicle/override slots 121-144 not captured")
check(not ns.Bars:Save("   "), "blank name refused")

W.bars = { [2] = { "item", 1234 }, [7] = { "spell", 200 } }
W.sets[RAID].equipped = false
C_EquipmentSet.UseEquipmentSet(RAID)
check(W.bars[1] == nil, "equipping a set does NOT load bars by default")

ns.Bars:LoadLayout(layout.id)
check(W.bars[1] and W.bars[1][2] == 101, "Load restores slot 1, upgraded from rank 1 (100) to rank 2 (101)")
check(W.bars[3] and W.bars[3][1] == "macro", "macro restored by name")
check(W.bars[145] and W.bars[145][2] == 6948, "slot 145 restored")
check(W.bars[7] == nil, "slot empty when saved was cleared")

-- overwrite by same name, rename, duplicate names
W.bars[9] = { "spell", 200 }
ns.Bars:Save("raid BARS")
check(#ns.Bars:All() == 1 and ns.Bars:CountFilled(layout) == 5, "saving under an existing name overwrites it")
local second = ns.Bars:Save("Leveling")
ns.Bars:Rename(second.id, "Raid bars")
check(second.name == "Leveling", "rename to an existing name refused")
ns.Bars:Rename(second.id, "Questing")
check(second.name == "Questing", "rename works")

-- optional automation: load when a set is equipped
ns.Bars:SetAutoSet(layout.id, RAID)
check(layout.autoLoad == false, "choosing a set doesn't switch automation on by itself")
ns.Bars:SetAutoLoad(layout.id, true)
W.bars = {}
W.sets[RAID].equipped = false
C_EquipmentSet.UseEquipmentSet(RAID)
check(W.bars[1] ~= nil, "auto-load on: equipping Raid loads the layout")
W.bars = {}
C_EquipmentSet.UseEquipmentSet(RIDING)
check(W.bars[1] == nil, "equipping a different set doesn't load it")
ns.Bars:SetAutoSet(layout.id, nil)
check(layout.autoLoad == false, "clearing the set turns automation off")

-- missing macro is reported, not fatal
W.macros = {}
ns.Bars:LoadLayout(layout.id)
check(#ns.Bars.lastResult.failed == 1, "missing macro reported as one skipped slot")
W.macros = { "MyMacro" }

---------------------------------------------------------------------------
-- 2. Combat queue
---------------------------------------------------------------------------
C_EquipmentSet.UseEquipmentSet(RAID)
W.combat = true
local before = W.useCount
ns.Sets:Equip(RAID, "test")
check(W.useCount == before, "no equip attempted in combat")
check(ns:IsQueued("equip"), "equip queued")
ns.Sets:Equip(RIDING, "test")   -- newer request replaces older
W.combat = false
fire("PLAYER_REGEN_ENABLED")
check(W.sets[RIDING].equipped and W.useCount == before + 1, "only the latest queued equip ran after combat")
C_EquipmentSet.UseEquipmentSet(RAID)

---------------------------------------------------------------------------
-- 3. Rules: mounted, forms, specializations
---------------------------------------------------------------------------
local rule = ns.Rules:Create()
rule.name = "Riding gear"
ns.Rules:SetSet(rule, RIDING)
ns.Rules:SetCondition(rule, "mounted", { negate = false })
flush()
check(W.sets[RAID].equipped, "rule doesn't fire while unmounted")
W.mounted = true; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); flush()
check(W.sets[RIDING].equipped, "mounting equips Riding")
W.mounted = false; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); flush()
check(W.sets[RAID].equipped, "dismounting returns to Raid")

-- Druid forms, chosen by spell
W.forms = { 5487, 768 }   -- Bear at 1, Cat at 2
local choices = ns.Conditions:Get("form").choices()
check(#choices == 3 and choices[2].text == "Bear Form" and choices[3].text == "Cat Form",
    "form choices list known forms by name (plus 'No form')")
local catRule = ns.Rules:Create(); ns.Rules:SetSet(catRule, CAT)
ns.Rules:SetCondition(catRule, "form", { arg = 768, argName = "Cat Form" })
local bearRule = ns.Rules:Create(); ns.Rules:SetSet(bearRule, BEAR)
ns.Rules:SetCondition(bearRule, "form", { arg = 5487, argName = "Bear Form" })

W.form = 2; fire("UPDATE_SHAPESHIFT_FORM"); flush()
check(W.sets[CAT].equipped, "cat form equips Cat set")
W.form = 1; fire("UPDATE_SHAPESHIFT_FORM"); flush()
check(W.sets[BEAR].equipped, "bear form equips Bear set")
W.form = 0; fire("UPDATE_SHAPESHIFT_FORM"); flush()
check(W.sets[RAID].equipped, "leaving form returns to Raid")

W.forms = { 5487, 1066, 768 }   -- learning Aquatic Form moves Cat to position 3
W.form = 3; fire("UPDATE_SHAPESHIFT_FORM"); flush()
check(W.sets[CAT].equipped, "cat rule still matches after stance-bar positions shift")
W.form = 0; fire("UPDATE_SHAPESHIFT_FORM"); flush()

check(ns.Conditions:Check({ key = "form", arg = 0 }), "'No form' matches when not shapeshifted")

-- Primary / Secondary specialization
local specChoices = ns.Conditions:Get("specgroup").choices()
check(specChoices[1].text == "Primary" and specChoices[2].text == "Secondary", "spec choices named")
local specRule = ns.Rules:Create(); ns.Rules:SetSet(specRule, BEAR)
ns.Rules:SetCondition(specRule, "specgroup", { arg = 2, argName = "Secondary" })
flush()
check(not W.sets[BEAR].equipped, "secondary-spec rule idle on primary")
W.specGroup = 2; fire("ACTIVE_TALENT_GROUP_CHANGED"); flush()
check(W.sets[BEAR].equipped, "switching to secondary spec equips its set")
W.specGroup = 1; fire("ACTIVE_TALENT_GROUP_CHANGED"); flush()
check(W.sets[RAID].equipped, "back to primary returns to Raid")

-- Lua tests fail closed
local luaRule = { enabled = true, setID = RAID, conditions = { { key = "lua", arg = "nil_table.field" } } }
check(not ns.Rules:Matches(luaRule), "erroring Lua test counts as false")
luaRule.conditions[1].arg = "this is not lua"
check(not ns.Rules:Matches(luaRule), "uncompilable Lua test counts as false")
luaRule.conditions[1].arg = "GetShapeshiftForm() == 0"
check(ns.Rules:Matches(luaRule), "valid Lua test passes")

---------------------------------------------------------------------------
-- 4. Bank moves
---------------------------------------------------------------------------
-- Raid: head 1001 worn, chest 1005 in backpack slot 3, trinket 1013 in bank tab 6 slot 1.
-- Cat shares the head (1001) and is what we're wearing.
W.worn = { [1] = 1001 }
bag(0).size = 16; bag(0).items = { [3] = 1005 }
bag(1).size = 0; bag(2).size = 0; bag(3).size = 0; bag(4).size = 0
bag(6).size = 4; bag(6).items = { [1] = 1013 }
bag(7).size = 4; bag(7).items = {}
for _, set in pairs(W.sets) do set.equipped = false end
W.sets[CAT].equipped = true

local c = ns.Bank:Summarize(RAID)
check(c.worn == 1 and c.bags == 1 and c.bank == 1, "summary: 1 worn, 1 in bags, 1 in bank")

W.chat = {}
ns.Bank:Deposit(RAID)
check(W.chat[#W.chat]:find("Open your bank"), "deposit refused while bank closed")

fire("BANKFRAME_OPENED")
flush()

-- wearing the whole set: refuse with a popup
ns.Bank:Deposit(CAT)
check(#alerts == 1 and alerts[1][2]:find("You're wearing") and not ns.Bank:IsBusy(),
    "To Bank on the set you're wearing shows the 'equip another set first' popup")
check(W.worn[1] == 1001, "nothing taken off")

W.lockTicks = 2   -- items stay locked for a couple of ticks after each move
ns.Bank:Deposit(RAID)
check(ns.Bank:IsBusy(), "mover running")
ns.Bank:Deposit(RIDING)
check(W.chat[#W.chat]:find("Still moving"), "second job refused while first runs")
runMover()
c = ns.Bank:Summarize(RAID)
check(c.bank == 2 and c.worn == 1 and c.bags == 0, "deposit moved the bagged piece; shared worn head stayed on")
check(ns.Bank.lastResult.moved == 1 and ns.Bank.lastResult.keptWorn == 1, "result: 1 moved, 1 kept on")
check(W.worn[1] == 1001, "worn head still equipped")

ns.Bank:Withdraw(RAID)
runMover()
c = ns.Bank:Summarize(RAID)
check(c.bags == 2 and c.bank == 0, "withdraw moved both banked items into bags")

-- bank full
bag(6).items = { 9, 9, 9, 9 }; bag(7).items = { 9, 9, 9 }   -- one free slot left, two items to move
ns.Bank:Deposit(RAID)
runMover()
check(ns.Bank.lastResult.moved == 1 and #ns.Bank.lastResult.failed == 1, "bank full: 1 moved, 1 reported")
for b = 6, 7 do for s, id in pairs(bag(b).items) do if id == 9 then bag(b).items[s] = nil end end end

-- bank closes mid-move
W.lockTicks = 5
ns.Bank:Deposit(RAID)
check(ns.Bank:IsBusy(), "mover running before close")
fire("BANKFRAME_CLOSED")
check(not ns.Bank:IsBusy(), "closing the bank stops the mover")
fire("BANKFRAME_OPENED")
W.lockTicks = 0
W.locks = {}

-- server refuses the drop: item stays put, reported
W.bankRefuses = true
ns.Bank:Withdraw(RAID); runMover()   -- put everything back in bags first
W.bankRefuses = true
local beforeRefuse = ns.Bank:Summarize(RAID)
check(beforeRefuse.bags == 2, "staged: 2 items in bags")
ns.Bank:Deposit(RAID)
runMover()
check(ns.Bank:Summarize(RAID).bank == beforeRefuse.bank and #ns.Bank.lastResult.failed > 0,
    "refused drop leaves items in place and is reported")
W.bankRefuses = false

-- combat blocks moves
W.combat = true
ns.Bank:Deposit(RAID)
check(not ns.Bank:IsBusy(), "no bank moves in combat")
W.combat = false

---------------------------------------------------------------------------
-- 5. Reconciliation: rename, then delete & recreate
---------------------------------------------------------------------------
ns.Bars:SetAutoSet(layout.id, RAID)
local zoneRule = ns.Rules:Create(); ns.Rules:SetSet(zoneRule, RAID)
W.sets[RAID].name = "Raid BiS"
fire("EQUIPMENT_SETS_CHANGED")
check(zoneRule.setName == "Raid BiS" and layout.setName == "Raid BiS", "rule and layout follow a rename")
local items = W.sets[RAID].items
W.sets[RAID] = nil
local NEW = addSet("Raid BiS", items)
fire("EQUIPMENT_SETS_CHANGED")
check(zoneRule.setID == NEW and layout.setID == NEW, "rule and layout re-point to a recreated set")

---------------------------------------------------------------------------
-- 5b. Bank panel placement
---------------------------------------------------------------------------
BankFrame = CreateFrame("Frame"); BankFrame:Show()
fire("BANKFRAME_CLOSED"); fire("BANKFRAME_OPENED"); flush()
local panel = TrepArmoryBankPanel
check(panel and panel:IsShown(), "bank panel opens with the bank")
check(panel._point[1] == "TOPLEFT" and panel._point[2] == BankFrame and panel._point[3] == "TOPRIGHT",
    "default: attached to the right side of the bank window")

local bpo = ns.db.options.bankPanel
check(bpo.side == "RIGHTTOP", "old 'RIGHT' setting migrated to Right Top (not Right Center)")
local expected = {
    TOPLEFT = { "BOTTOMLEFT", "TOPLEFT" }, TOP = { "BOTTOM", "TOP" }, TOPRIGHT = { "BOTTOMRIGHT", "TOPRIGHT" },
    BOTTOMLEFT = { "TOPLEFT", "BOTTOMLEFT" }, BOTTOM = { "TOP", "BOTTOM" }, BOTTOMRIGHT = { "TOPRIGHT", "BOTTOMRIGHT" },
    LEFTTOP = { "TOPRIGHT", "TOPLEFT" }, LEFT = { "RIGHT", "LEFT" }, LEFTBOTTOM = { "BOTTOMRIGHT", "BOTTOMLEFT" },
    RIGHTTOP = { "TOPLEFT", "TOPRIGHT" }, RIGHT = { "LEFT", "RIGHT" }, RIGHTBOTTOM = { "BOTTOMLEFT", "BOTTOMRIGHT" },
}
local nPositions = 0
for _, pos in ipairs(ns.BankPanel.POSITIONS) do if pos then nPositions = nPositions + 1 end end
check(nPositions == 12, "12 positions offered")
for key, want in pairs(expected) do
    bpo.side = key; ns:Fire("BANKPANEL_CHANGED")
    check(panel._point[1] == want[1] and panel._point[2] == BankFrame and panel._point[3] == want[2],
        "position " .. key .. " anchors " .. want[1] .. " to the bank window's " .. want[2])
end
bpo.side = "RIGHTTOP"; ns:Fire("BANKPANEL_CHANGED")
check(not panel._movable, "locked by default")
bpo.unlocked = true; ns:Fire("BANKPANEL_CHANGED")
check(panel._movable, "unlock makes it movable")
panel._dragPoint = { "CENTER", UIParent, "CENTER", 120, -40 }
panel._scripts.OnDragStart(panel); panel._scripts.OnDragStop(panel)
panel._dragPoint = nil
check(bpo.custom and bpo.custom[3] == 120 and panel._point[2] == UIParent, "dragging saves a custom position")
fire("BANKFRAME_CLOSED"); fire("BANKFRAME_OPENED"); flush()
check(panel._point[2] == UIParent and panel._point[4] == 120, "custom position is used next time the bank opens")
bpo.unlocked = false; ns:Fire("BANKPANEL_CHANGED")
check(not panel._movable and panel._point[4] == 120, "locking keeps the custom position")
bpo.custom = nil; ns:Fire("BANKPANEL_CHANGED")
check(panel._point[2] == BankFrame, "reset re-attaches to the bank window")

EUI_BankFrame = CreateFrame("Frame"); EUI_BankFrame:Show()
ns:Fire("BANKPANEL_CHANGED")
check(panel._point[2] == EUI_BankFrame, "prefers EllesmereUI's bank window when it's showing")
EUI_BankFrame:Hide(); BankFrame:Hide()
ns:Fire("BANKPANEL_CHANGED")
check(panel._point[2] == UIParent, "floats on its own when no bank window is showing")

-- Baganator (or any bag addon): found by name + size among UIParent's children
local guild = CreateFrame("Frame", "SomeGuildBankFrame", UIParent); guild:SetSize(600, 500); guild:Show()
local tiny = CreateFrame("Frame", "Baganator_BankTabButton", UIParent); tiny:SetSize(30, 30); tiny:Show()
local bagBank = CreateFrame("Frame", "Baganator_SingleViewBankViewFrameblizzard", UIParent)
bagBank:SetSize(500, 400)
ns:Fire("BANKPANEL_CHANGED")
check(panel._point[2] == UIParent, "a hidden bag-addon bank window isn't used")
bagBank:Show()
ns:Fire("BANKPANEL_CHANGED")
check(panel._point[2] == bagBank and ns.BankPanel.hostName == "Baganator_SingleViewBankViewFrameblizzard",
    "attaches to a bag addon's bank window (not a guild bank, not a small button)")
bpo.side = "LEFTTOP"; ns:Fire("BANKPANEL_CHANGED")
check(panel._point[2] == bagBank and panel._point[1] == "TOPRIGHT", "position choice applies to the bag addon's window")
bpo.side = "RIGHTTOP"
local bigger = CreateFrame("Frame", "OtherBankWindow", UIParent); bigger:SetSize(900, 700); bigger:Show()
ns:Fire("BANKPANEL_CHANGED")
check(panel._point[2] == bigger, "largest bank-named window wins")
bigger:Hide(); bagBank:Hide(); guild:Hide()
BankFrame:Show()

bpo.enabled = false; ns:Fire("BANKPANEL_CHANGED")
check(not panel:IsShown(), "disabling hides it")
bpo.enabled = true; ns:Fire("BANKPANEL_CHANGED")
check(panel:IsShown(), "re-enabling shows it")
fire("BANKFRAME_CLOSED")
check(not panel:IsShown(), "closes with the bank")
fire("BANKFRAME_OPENED"); flush()

---------------------------------------------------------------------------
-- 5c. Rule drafts: nothing changes until Save
---------------------------------------------------------------------------
local draft = ns.Rules:Copy(catRule)
draft.name = "Cat (edited)"
draft.conditions[1].arg, draft.conditions[1].argName = 5487, "Bear Form"
check(catRule.name ~= "Cat (edited)" and catRule.conditions[1].arg == 768, "editing a draft leaves the rule alone")
ns.Rules:Save(draft)
check(catRule.name == "Cat (edited)" and catRule.conditions[1].arg == 5487, "Save writes the draft back")

local nd = ns.Rules:NewDraft()
local countBefore = #ns.Rules:All()
nd.setID = RIDING
table.insert(nd.conditions, { key = "party", negate = false })
table.insert(nd.conditions, { negate = false })   -- unfinished row
local saved = ns.Rules:Save(nd)
check(#ns.Rules:All() == countBefore + 1 and #saved.conditions == 1, "new draft saved; unfinished rows dropped")
check(ns.Conditions:Get("party").parent == "Group" and ns.Conditions:Title("party") == "Group: Party (5-player)",
    "party sits under the Group parent")
check(ns.Conditions:Get("dungeon").parent == "Instance" and ns.Conditions:Get("arena").parent == "PvP",
    "dungeon under Instance, arena under PvP")
check(ns.Conditions:Get("mounted").ifText == "If mounted" and ns.Conditions:Get("mounted").ifNotText == "If not mounted",
    "If / If not wording")
ns.Rules:Delete(saved.id)

-- the rules tab: open, edit, discard vs save
local rp = ns.UI.rulesPanel
ns.UI:Open("rules")
rp:Open(catRule)
rp.draft.name = "Changed"; rp:MarkDirty()
check(rp.dirty and catRule.name == "Cat (edited)", "rules tab edits a draft and marks it unsaved")
rp:LeaveDraft(function() rp:Open(bearRule) end)   -- confirm auto-accepts in tests
check(catRule.name == "Cat (edited)" and rp.draft.id == bearRule.id, "switching rules discards unsaved edits")
rp:Open(nil)
check(rp.draft.id == nil and rp.dirty, "New opens an unsaved draft")
rp:Save()
check(alerts[#alerts][2]:find("Choose what"), "Save without a set asks for one")
rp.draft.setID = CAT; rp.draft.name = "From UI"
table.insert(rp.draft.conditions, { key = "mounted", negate = true })
rp:Save()
check(ns.Rules:All()[#ns.Rules:All()].name == "From UI" and not rp.dirty, "Save from the tab adds the rule")
ns.Rules:Delete(rp.draft.id)

---------------------------------------------------------------------------
-- 5d. Armory Bar
---------------------------------------------------------------------------
local AB = ns.ArmoryBar
local function same(a, b) return table.concat(a, ",") == table.concat(b, ",") end
W.worn = { [13] = 3001, [14] = 3002, [16] = 4001, [17] = 4002 }
W.fits = { [3001] = { [13] = true, [14] = true }, [3002] = { [13] = true, [14] = true },
           [3003] = { [13] = true, [14] = true }, [4001] = { [16] = true }, [4002] = { [17] = true },
           [4003] = { [16] = true } }
W.equipLoc[4003] = "INVTYPE_2HWEAPON"
bag(0).items[8] = 3003; bag(0).items[9] = 4003

check(TrepArmoryBar ~= nil and TrepArmoryBarSets ~= nil, "bar and its set button exist at login")
check(TrepArmoryBar._strata == "LOW" and TrepArmoryBar._strataInCombat == false,
    "bar sits on the LOW strata, set out of combat, so floating windows draw over it")
check(TrepArmoryBarFlyout == nil or TrepArmoryBarFlyout._strata == "DIALOG", "flyout (if built yet) stays on DIALOG")
check(TrepArmoryBar._point[1] == "CENTER" and TrepArmoryBar._point[3] == "CENTER" and TrepArmoryBar._movable,
    "bar starts unlocked in the middle of the screen")
check(same(AB:VisibleSlots(), { 13, 14, 16, 17 }), "default: trinkets + main hand + off hand")
local secure
for _, e in ipairs(frameLog) do if e.frame == TrepArmoryBarSlot13 then secure = e.template end end
check(secure == "SecureActionButtonTemplate" and TrepArmoryBarSlot13._attr.item == "13",
    "trinket button is a secure '/use 13' button")

local cands = AB:GetCandidates(13)
check(#cands == 2, "trinket 1 candidates: the bag trinket and the one in slot 14")
local fromBag
for _, cnd in ipairs(cands) do if cnd.bag then fromBag = cnd end end
AB:Equip(fromBag, 13)
check(W.worn[13] == 3003 and bag(0).items[8] == 3001, "equipping from the flyout swaps the trinket in")

W.combat = true
AB:Equip(AB:GetCandidates(13)[1], 13)
check(W.worn[13] == 3003 and ns:IsQueued("slot13"), "trinket swap in combat waits for combat to end")
local mh = AB:GetCandidates(16)[1]
AB:Equip(mh, 16)
check(W.worn[16] == 4003, "weapon swap happens in combat")
W.combat = false
fire("PLAYER_REGEN_ENABLED")
check(W.worn[13] ~= 3003, "queued trinket swap ran after combat")

check(AB:MainHandIsTwoHanded() and same(AB:VisibleSlots(), { 13, 14, 16 }), "two-hander hides the off-hand button")
ns.db.options.armoryBar.alwaysOffhand = true
check(same(AB:VisibleSlots(), { 13, 14, 16, 17 }), "'always show off-hand' brings it back")
ns.db.options.armoryBar.alwaysOffhand = false

ns.db.options.armoryBar.slots[13] = false
ns.db.options.armoryBar.slots[1] = true
check(same(AB:VisibleSlots(), { 14, 16, 1 }), "slots can be removed and added")
W.combat = true
ns:Fire("ARMORYBAR_CHANGED")
check(ns:IsQueued("armorybar"), "bar layout waits for combat to end (secure buttons)")
W.combat = false
fire("PLAYER_REGEN_ENABLED")
check(TrepArmoryBarSlot1 ~= nil and TrepArmoryBarSlot1:IsShown() and not TrepArmoryBarSlot13:IsShown(),
    "added slot gets a button; removed slot's button hides")

ns.db.options.armoryBar.scale = 1.5; ns.db.options.armoryBar.locked = true
ns:Fire("ARMORYBAR_CHANGED")
check(TrepArmoryBar._scale == 1.5 and not TrepArmoryBar._movable, "scale applies; locked bar can't be moved")
ns.db.options.armoryBar.locked = false
ns:Fire("ARMORYBAR_CHANGED")
check(TrepArmoryBar._movable, "unlocked bar can be dragged")
SlashCmdList.TREPARMORY("bar lock")
check(ns.db.options.armoryBar.locked, "/ta bar lock")
SlashCmdList.TREPARMORY("bar")
check(not TrepArmoryBar:IsShown(), "/ta bar hides it")
SlashCmdList.TREPARMORY("bar")
check(TrepArmoryBar:IsShown(), "/ta bar shows it again")

-- hover: Loadout-style list, tooltip beside it (not over it)
W.worn[13] = 3001; bag(0).items[30] = 3003; bag(0).size = 40
TrepArmoryBarSlot14._scripts.OnEnter(TrepArmoryBarSlot14)
local fly = TrepArmoryBarFlyout
check(fly._strata == "DIALOG", "flyout opens on DIALOG, above everything")
check(fly and fly:IsShown(), "hovering a slot opens the list")
local row1 = fly.buttons[1]
check(row1 ~= nil and row1:IsShown(), "the list has a row for the bag trinket")
check(GameTooltip._owner == fly and GameTooltip._point and GameTooltip._point[2] == fly
    and GameTooltip._point[1] == "BOTTOMLEFT" and GameTooltip._point[3] == "TOPLEFT",
    "equipped item's tooltip sits on top of the list, not over the button")
row1._scripts.OnEnter(row1)
check(GameTooltip._point[2] == fly and GameTooltip._point[1] == "BOTTOMLEFT" and GameTooltip._point[3] == "TOPLEFT",
    "hovering a list entry puts its tooltip on top of the list")
TrepArmoryBarSets._scripts.OnEnter(TrepArmoryBarSets)
check(fly.buttons[1]:IsShown(), "hovering the sets button lists the sets")

-- settings button: on by default, left of the sets button, can be turned off
check(ns.db.options.armoryBar.settingsButton == true and TrepArmoryBarSettings:IsShown()
    and TrepArmoryBarSets._point[4] > TrepArmoryBarSettings._point[4], "settings button shows left of the sets button")
ns.db.options.armoryBar.settingsButton = false; ns:Fire("ARMORYBAR_CHANGED")
check(not TrepArmoryBarSettings:IsShown() and TrepArmoryBarSets._point[4] == 4, "settings button can be turned off")
ns.db.options.armoryBar.settingsButton = true; ns:Fire("ARMORYBAR_CHANGED")

-- character sheet button sits under the lowest visible side tab
ns.UI.PlaceCharButton()
check(TrepArmoryCharacterButton._point[2] == CharacterFrame.ModeTabs.Tabs[2]
    and TrepArmoryCharacterButton._point[1] == "TOP", "character sheet button goes under the lowest visible side tab")

-- bank panel equip
local bankRow = TrepArmoryBankPanel.rows and TrepArmoryBankPanel.rows[1]
check(bankRow and bankRow.equip ~= nil, "bank panel rows have an Equip button")

---------------------------------------------------------------------------
-- 5f. Armory Bar: other addons' buttons (TrepArmory.BarButtons)
---------------------------------------------------------------------------
local API = TrepArmory and TrepArmory.BarButtons
check(API == ns.BarButtons and API.apiVersion == 1, "TrepArmory.BarButtons is public, API version 1")
check(addedEarly == true, "Add returns true")
local ext = AB.external
local function xb(id) return ext.buttons[id] end
-- the bar's button order is left to right on one row by default
local function xOf(b) return b._point and b._point[4] end
local function lastSlotX()
    local x = 0
    for _, invSlot in ipairs(AB:VisibleSlots()) do x = math.max(x, xOf(_G["TrepArmoryBarSlot" .. invSlot])) end
    return x
end
local EB = xb("Early")
check(EB ~= nil and EB:IsShown() and xOf(EB) > lastSlotX(), "Add before the bar is built: button appears after the slot buttons")
check(EB.icon._tex == "Interface\\Icons\\Early" and EB.icon._desat == true and EB.label._text == "" and not EB.glow:IsShown(),
    "icon, desaturation, label and glow read from the spec")

local late = { n = 0 }
local lateSpec = { icon = 111, onClick = function() late.n = late.n + 1 end }
check(API:Add("Late", lateSpec) == true, "Add after the bar is built")
local LB = xb("Late")
check(LB ~= nil and LB:IsShown() and xOf(LB) > xOf(EB), "added later: goes after the earlier addon button")
check(LB._w == AB:ButtonSize() and EB._w == AB:ButtonSize(), "addon buttons use the bar's button size")
local okBad, why = API:Add("NoClick", { icon = 1 })
check(okBad == false and why and ext.specs.NoClick == nil, "Add refuses a spec without onClick")
check(API:Add("", lateSpec) == false and API:Add("NoIcon", { onClick = function() end }) == false,
    "Add refuses an empty id or a missing icon")

-- clicks and tooltip
EB._scripts.OnClick(EB, "LeftButton"); EB._scripts.OnClick(EB, "RightButton")
check(early.clicks[1] == "LeftButton" and early.clicks[2] == "RightButton", "left and right clicks reach onClick")
GameTooltip._owner, GameTooltip._shown = nil, false
EB._scripts.OnEnter(EB)
check(early.tooltipWith == GameTooltip and GameTooltip._owner == EB and GameTooltip._anchor == "ANCHOR_RIGHT"
    and GameTooltip._shown, "tooltip: TrepArmory sets the owner (same anchor as the settings button), the spec fills it, then it shows")
TrepArmoryBarSettings._scripts.OnEnter(TrepArmoryBarSettings)
check(GameTooltip._owner == TrepArmoryBarSettings and GameTooltip._anchor == "ANCHOR_RIGHT", "settings button uses the same anchor")

-- Refresh re-reads icon, label, desaturation and glow, and never re-lays the bar out
early.active, early.label, early.desat = true, "12:34", false
earlySpec.icon = "Interface\\Icons\\Other"
local sizeBefore, ptBefore = TrepArmoryBar._w, EB._point
local layouts = 0
local origRun = ns.RunOutOfCombat
ns.RunOutOfCombat = function(self, key, fn) if key == "armorybar" then layouts = layouts + 1 end return origRun(self, key, fn) end
W.combat = true
API:Refresh("Early")
check(EB.icon._tex == "Interface\\Icons\\Other" and EB.label._text == "12:34" and EB.labelBand:IsShown()
    and EB.icon._desat == false and EB.glow:IsShown(), "Refresh(id) updates icon, label, desaturation and glow (in combat too)")
early.label = ""
API:Refresh()
check(EB.label._text == "" and not EB.labelBand:IsShown(), "Refresh() with no id refreshes every addon button; \"\" hides the label")
check(layouts == 0 and EB._point == ptBefore and TrepArmoryBar._w == sizeBefore, "Refresh never re-lays out the bar")
W.combat = false
ns.RunOutOfCombat = origRun

-- adding the same id again replaces its spec and keeps its place
local xLate = xOf(LB)
local replaced = { n = 0 }
API:Add("Late", { icon = 222, onClick = function() replaced.n = replaced.n + 1 end, label = function() return "new" end })
LB._scripts.OnClick(LB, "LeftButton")
check(xb("Late") == LB and xOf(LB) == xLate and LB.icon._tex == 222 and LB.label._text == "new"
    and replaced.n == 1 and late.n == 0, "Add with the same id replaces the spec, same button, same place")
local count = 0
for _, id in ipairs(ext.order) do if id == "Late" then count = count + 1 end end
check(count == 1, "replacing doesn't add a second entry")

-- errors in another addon's spec can't break the bar
local chatBefore = #W.chat
local boom = function() error("boom") end
check(API:Add("Broken", { icon = 333, onClick = boom, tooltip = boom, active = boom, desaturated = boom, label = boom }) == true,
    "Add accepts a spec whose functions throw")
local BB = xb("Broken")
check(BB:IsShown() and xOf(BB) > xOf(LB) and TrepArmoryBar._w > sizeBefore, "layout still includes the button after its errors")
API:Refresh(); API:Refresh("Broken")
BB._scripts.OnClick(BB, "LeftButton")
BB._scripts.OnEnter(BB)
check(GameTooltip._shown, "a tooltip that throws still shows (with the id)")
local reports = 0
for i = chatBefore + 1, #W.chat do if W.chat[i]:find("Broken", 1, true) then reports = reports + 1 end end
check(reports == 5, "each failing function is reported in chat once, not every refresh (got " .. reports .. ")")
check(not BB.glow:IsShown() and BB.label._text == "", "a failing active/label counts as off/empty")

-- Remove
local wBefore = TrepArmoryBar._w
check(API:Remove("Early") == true and not EB:IsShown(), "Remove hides the button")
check(xOf(LB) == xOf(EB) and TrepArmoryBar._w < wBefore, "the bar closes the gap and shrinks")
check(API:Remove("Early") == false, "removing an unknown id does nothing")
API:Refresh("Early")   -- harmless after removal

-- Add during combat waits until combat ends
W.combat = true
API:Add("Combat", { icon = 444, onClick = function() end })
local CB = xb("Combat")
check(CB ~= nil and not CB:IsShown() and ns:IsQueued("armorybar"), "Add in combat: button made but placed after combat")
API:Refresh("Combat")
check(CB.icon._tex == 444, "Refresh works on it in combat")
W.combat = false
fire("PLAYER_REGEN_ENABLED")
check(CB:IsShown() and xOf(CB) > xOf(BB), "after combat the button is placed at the end")
W.combat = true
API:Remove("Combat")
check(not CB:IsShown() and ns:IsQueued("armorybar"), "Remove in combat hides the button now, re-lays out after combat")
W.combat = false
fire("PLAYER_REGEN_ENABLED")
API:Remove("Broken"); API:Remove("Late")

-- buttons follow show/hide, scale and lock (they're children of the bar)
API:Add("Early", earlySpec)
EB = xb("Early")
check(EB:IsShown() and EB == ext.buttons.Early, "an id can come back after Remove")
local function mentions(t, word, seen)
    seen = seen or {}
    if seen[t] then return false end
    seen[t] = true
    for k, v in pairs(t) do
        if k == word or v == word then return true end
        if type(v) == "table" and mentions(v, word, seen) then return true end
    end
    return false
end
check(not mentions(TrepArmoryDB, "Early") and not mentions(TrepArmoryCharDB, "Early"),
    "addon buttons are not saved in SavedVariables")

-- TrepGathering's own calls (UI_Button.lua on its ui-overhaul branch): pcall(api.Add, api, id, spec) etc.
do
    local ta = rawget(_G, "TrepArmory")
    local api = type(ta) == "table" and ta.BarButtons
    check(type(api) == "table" and (tonumber(api.apiVersion) or 0) >= 1 and type(api.Add) == "function",
        "TrepGathering's version check finds the API")
    local session
    local hud, ended = 0, 0
    local ok = pcall(api.Add, api, "TrepGathering", {
        icon = "Interface\\Icons\\Trade_Herbalism",
        onClick = function(_, button)
            if button == "RightButton" then if session then session = nil; ended = ended + 1 else session = 0 end
            else hud = hud + 1 end
        end,
        tooltip = function(tt) tt:SetText("TrepGathering", 1, 0.82, 0) end,
        active = function() return session ~= nil end,
        desaturated = function() return session == nil end,
        label = function() return session and ("%d:%02d"):format(math.floor(session / 60), session % 60) or "" end,
    })
    local TG = xb("TrepGathering")
    check(ok and TG and TG:IsShown(), "TrepGathering's button goes on the bar")
    local ids = AB:ExternalIDs()
    check(ids[#ids] == "TrepGathering" and xOf(TG) == math.max(xOf(TG), xOf(EB)), "at the end of the bar")
    TG._scripts.OnClick(TG, "LeftButton")
    check(hud == 1, "left-click toggles its HUD")
    TG._scripts.OnClick(TG, "RightButton")
    session = 754
    pcall(api.Refresh, api, "TrepGathering")
    check(TG.glow:IsShown() and TG.label._text == "12:34" and TG.icon._desat == false,
        "right-click starts a session: glow, timer label, full colour")
    TG._scripts.OnClick(TG, "RightButton")
    check(ended == 1 and not TG.glow:IsShown() and TG.label._text == "" and TG.icon._desat == true,
        "right-click again ends it: no glow, no label, greyed out")
    pcall(api.Remove, api, "TrepGathering")
    check(not TG:IsShown(), "turning the setting off removes it")
end

---------------------------------------------------------------------------
-- 5g. Armory Bar layout: vertical, wrapping, size, spacing, scale
---------------------------------------------------------------------------
local o = ns.db.options.armoryBar
check(o.orientation == "horizontal" and o.buttonSize == 36 and o.spacing == 4 and o.perLine == 0,
    "layout defaults: horizontal, 36 px, 4 px spacing, one line")
local n = 2 + #AB:VisibleSlots() + #AB:ExternalIDs()
check(TrepArmoryBar._w == 8 + n * 36 + (n - 1) * 4 and TrepArmoryBar._h == 8 + 36, "horizontal bar: one row of buttons")

o.orientation = "vertical"; ns:Fire("ARMORYBAR_CHANGED")
check(TrepArmoryBar._w == 8 + 36 and TrepArmoryBar._h == 8 + n * 36 + (n - 1) * 4, "vertical bar: one column")
check(TrepArmoryBarSets._point[4] == 4 and TrepArmoryBarSets._point[5] == -(4 + 40), "vertical: buttons stack downwards")
-- flyout opens beside a vertical bar (to the right on the left half of the screen)
TrepArmoryBarSlot14._scripts.OnEnter(TrepArmoryBarSlot14)
check(TrepArmoryBarFlyout._point[3]:find("RIGHT") and TrepArmoryBarFlyout._point[1]:find("LEFT"),
    "vertical bar: the list opens to the side of the button")
check(GameTooltip._point[2] == TrepArmoryBarFlyout and GameTooltip._point[1] == "BOTTOMLEFT" and GameTooltip._point[3] == "TOPLEFT",
    "and its tooltip sits on top of the list, not over the bar")
EB._scripts.OnEnter(EB)
check(GameTooltip._anchor == "ANCHOR_RIGHT", "vertical bar on the left half: tooltips to the right")

-- Lists and tooltips open to the right (reading direction) unless there's no room; up or down by screen half.
check(o.compareTooltips == false, "\"Equipped\" comparison tooltips are off by default")
o.compareTooltips = true
local fl, tips = TrepArmoryBarFlyout, GameTooltip.shoppingTooltips
-- Hover the bar button, then the first item in its list (comparisons only show for list items).
local function hoverSlot(buttonOnly)
    tips[1]._hidden, tips[2]._hidden = nil, nil
    TrepArmoryBarSlot14._scripts.OnEnter(TrepArmoryBarSlot14)
    if not buttonOnly then
        tips[1]._hidden, tips[2]._hidden = nil, nil   -- the game shows them again for the list item
        fl.buttons[1]._scripts.OnEnter(fl.buttons[1])
    end
    return fl._point, GameTooltip._point, tips[1]._point, tips[2]._point
end
local cases = {
    -- orientation, centre x, centre y, list point, list's point on the button, tooltip point, its point on the list
    { "vertical", 900, 200, "BOTTOMLEFT", "BOTTOMRIGHT", "BOTTOMLEFT", "TOPLEFT", "near the centre, lower: right and up" },
    { "vertical", 300, 600, "TOPLEFT", "TOPRIGHT", "TOPLEFT", "BOTTOMLEFT", "left side, upper: right and down" },
    { "vertical", 1450, 600, "TOPRIGHT", "TOPLEFT", "TOPRIGHT", "BOTTOMRIGHT", "near the right edge, upper: left and down" },
    { "horizontal", 900, 200, "BOTTOMLEFT", "TOPLEFT", "BOTTOMLEFT", "TOPLEFT", "near the centre, lower: above, runs right" },
    { "horizontal", 1450, 600, "TOPRIGHT", "BOTTOMRIGHT", "TOPRIGHT", "BOTTOMRIGHT", "near the right edge, upper: below, runs left" },
}
GameTooltip._left, GameTooltip._right = 300, 600   -- room for the comparisons on the right
for _, c in ipairs(cases) do
    o.orientation = c[1]; ns:Fire("ARMORYBAR_CHANGED")
    MOCK.cx, MOCK.cy = c[2], c[3]
    if not c[6]:find("LEFT") then GameTooltip._left, GameTooltip._right = 1000, 1200 end   -- room on the left
    local lp, tp, s1, s2 = hoverSlot()
    check(lp[1] == c[4] and lp[2] == TrepArmoryBarSlot14 and lp[3] == c[5], c[1] .. " bar, " .. c[8] .. ": list")
    check(tp[1] == c[6] and tp[2] == fl and tp[3] == c[7], c[1] .. " bar, " .. c[8] .. ": tooltip on top of / below the list")
    local outward = c[6]:find("LEFT") and "RIGHT" or "LEFT"
    check(s1[2] == GameTooltip and s1[3]:find(outward) and s2[2] == tips[1] and s2[3]:find(outward),
        c[1] .. " bar, " .. c[8] .. ": comparison tooltips follow on the same side")
    GameTooltip._left, GameTooltip._right = 300, 600
end
-- hovering the bar button shows the equipped item alone: no comparisons
o.orientation = "vertical"; ns:Fire("ARMORYBAR_CHANGED")
MOCK.cx, MOCK.cy = 900, 200
hoverSlot(true)
check(tips[1]._hidden and tips[2]._hidden, "the bar button's equipped-item tooltip has no comparison tooltips")
hoverSlot()
check(rawget(tips[1], "_hidden") ~= true and tips[1]._point[2] == GameTooltip, "a list item's tooltip does get them")
-- comparisons that don't fit on the right go on the tooltip's other side (it's above the list, so that's clear)
o.orientation = "vertical"; ns:Fire("ARMORYBAR_CHANGED")
MOCK.cx, MOCK.cy = 900, 200
GameTooltip._left, GameTooltip._right = 1100, 1400
local _, _, s1, s2 = hoverSlot()
check(s1[1] == "BOTTOMRIGHT" and s1[2] == GameTooltip and s1[3] == "BOTTOMLEFT" and s2[2] == tips[1]
    and s2[3] == "BOTTOMLEFT", "no room on the right: comparisons go to the left of the item tooltip")
-- "Equipped" comparison tooltips can be turned off
ns.UI:Open("settings", "armorybar")
ns.ArmoryBar.OptionsPanel.compare._scripts.OnClick(ns.ArmoryBar.OptionsPanel.compare)
check(o.compareTooltips == false, "setting turns comparison tooltips off again")
hoverSlot()
check(tips[1]._hidden and tips[2]._hidden, "with it off, comparison tooltips beside a list are hidden")
o.compareTooltips = true
-- the bar's own button tooltips: right when there's room
MOCK.cx, MOCK.cy = 900, 600
EB._scripts.OnEnter(EB)
check(GameTooltip._anchor == "ANCHOR_BOTTOMRIGHT", "button tooltips: right when there's room (upper half: below)")
MOCK.cx = 1500
EB._scripts.OnEnter(EB)
check(GameTooltip._anchor == "ANCHOR_BOTTOMLEFT", "button tooltips: left near the right edge")
MOCK.cx, MOCK.cy = 500, 200
GameTooltip._left, GameTooltip._right = nil, nil
o.orientation = "vertical"; ns:Fire("ARMORYBAR_CHANGED")

o.perLine = 3; ns:Fire("ARMORYBAR_CHANGED")
local cols = math.ceil(n / 3)
check(TrepArmoryBar._w == 8 + cols * 36 + (cols - 1) * 4 and TrepArmoryBar._h == 8 + 3 * 36 + 2 * 4,
    "vertical with 3 per column wraps into columns")
o.orientation = "horizontal"; ns:Fire("ARMORYBAR_CHANGED")
check(TrepArmoryBar._w == 8 + 3 * 36 + 2 * 4 and TrepArmoryBar._h == 8 + cols * 36 + (cols - 1) * 4,
    "horizontal with 3 per row wraps into rows")
o.perLine = 99; ns:Fire("ARMORYBAR_CHANGED")
check(AB:PerLine() == AB.PERLINE_MAX, "buttons per line is clamped")
o.perLine = 0

o.buttonSize = 50; o.spacing = 0; ns:Fire("ARMORYBAR_CHANGED")
check(TrepArmoryBarSets._w == 50 and EB._w == 50 and TrepArmoryBar._w == 8 + n * 50, "button size and spacing apply to every button")
o.buttonSize = 5; o.spacing = 40; o.scale = 9; ns:Fire("ARMORYBAR_CHANGED")
check(AB:ButtonSize() == AB.SIZE_MIN and AB:Spacing() == AB.SPACING_MAX and TrepArmoryBar._scale == AB.SCALE_MAX,
    "size, spacing and scale are clamped to their ranges")
W.combat = true
o.orientation = "vertical"; ns:Fire("ARMORYBAR_CHANGED")
check(ns:IsQueued("armorybar") and TrepArmoryBar._w == 8 + n * 20 + (n - 1) * 16, "layout changes in combat wait")
W.combat = false
fire("PLAYER_REGEN_ENABLED")
check(TrepArmoryBar._h == 8 + n * 20 + (n - 1) * 16, "and apply when combat ends")
AB:ResetLayout(); ns:Fire("ARMORYBAR_CHANGED")
check(o.orientation == "horizontal" and o.buttonSize == 36 and o.spacing == 4 and o.scale == 1 and o.perLine == 0,
    "Reset layout restores the defaults")

-- settings tab sliders
ns.UI:Open("settings", "armorybar")
local panelAB = ns.ArmoryBar.OptionsPanel
panelAB.size.plus._scripts.OnClick()
check(o.buttonSize == 37, "+ grows the buttons one pixel")
panelAB.size.slider._scripts.OnValueChanged(panelAB.size.slider, 48.4)
check(o.buttonSize == 48, "dragging the slider sets the size (whole pixels)")
panelAB.size.slider._scripts.OnMouseWheel(panelAB.size.slider, -1)
check(o.buttonSize == 47, "mouse wheel steps it")
panelAB.scale.minus._scripts.OnClick()
check(math.abs(o.scale - 0.95) < 1e-9, "scale steps by 5%")
panelAB.vertical._scripts.OnClick(panelAB.vertical)
check(o.orientation == "vertical" and panelAB.perLine.label._text == "Buttons per column", "Vertical radio; label follows")
panelAB.resetLayout._scripts.OnClick()
check(o.orientation == "horizontal" and o.buttonSize == 36 and o.scale == 1, "Reset layout button")
check(panelAB.externalText._text == "Early", "settings list other addons' buttons")

---------------------------------------------------------------------------
-- 5e. Trinket / weapon rules (item sets)
---------------------------------------------------------------------------
check(ns.Skin:Resolve(nil) == "ellesmere" and ns.Skin:Resolve("default") == "default",
    "theme 'automatic' resolves to EllesmereUI when it's installed")

for _, r in ipairs(ns.Rules:All()) do r.enabled = false end   -- isolate from earlier rules
fire("ZONE_CHANGED"); flush()
W.mounted = false
W.worn[13], W.worn[14] = 3001, 3002
bag(0).items = { [1] = 5001 }                 -- Carrot on a Stick in the backpack
W.fits[5001] = { [13] = true, [14] = true }
local carrotDraft = ns.ItemSets:NewDraft("trinket")
carrotDraft.name = "Riding trinket"
carrotDraft.items[13] = { id = 5001, name = "Carrot on a Stick" }
carrotDraft.items[16] = { id = 4001 }          -- not a trinket slot: dropped on save
local carrot = ns.ItemSets:Save(carrotDraft)
check(carrot.items[13] and carrot.items[16] == nil, "trinket set keeps only trinket slots")

local rd = ns.Rules:NewDraft()
rd.name, rd.action, rd.itemSetID = "Carrot when mounted", "trinket", carrot.id
table.insert(rd.conditions, { key = "mounted", negate = false })
local carrotRule = ns.Rules:Save(rd)
check(ns.Rules:HasTarget(carrotRule) and carrotRule.setID == nil, "trinket rule points at the item set")

W.mounted = true; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); flush(); flush()
check(W.worn[13] == 5001 and W.worn[14] == 3002, "mounting puts the carrot in trinket 1 only")
check(ns.Rules:IsActive(carrotRule.id) and ns.Rules.state.activeRuleID == nil,
    "trinket rule is active without a whole-set rule")

-- a whole set equipped while mounted takes trinket 1; the carrot goes back on
W.sets[NEW].equipped = false
W.worn[13] = 3001; bag(0).items[1] = 5001   -- as if the set swap put its own trinket on
fire("EQUIPMENT_SWAP_FINISHED", true, NEW); flush(); flush()
check(W.worn[13] == 5001, "a set swap doesn't knock the carrot off while the rule holds")

W.mounted = false; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); flush(); flush()
check(W.worn[13] == 3001 and not ns.Rules:IsActive(carrotRule.id), "dismounting puts the previous trinket back")

W.combat = true
W.mounted = true; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); flush(); flush()
check(W.worn[13] == 3001 and ns:IsQueued("slot13"), "trinket rule in combat waits for combat to end")
W.combat = false; fire("PLAYER_REGEN_ENABLED"); flush()
check(W.worn[13] == 5001, "...and applies when it ends")
W.mounted = false; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); flush(); flush()

-- Carrot rule plus a whole-set rule that requires being unmounted (reported Dec 5):
-- on dismount the set swap and the trinket restore start together. The restore
-- must wait for the swap, not grab the same trinket while it's locked.
W.asyncSwap = true
W.worn[13], W.worn[14] = 3001, 3002
bag(0).items = { [1] = 5001 }
local RESTO = addSet("Resto", { [13] = 3001, [14] = 3002 })
local restoDraft = ns.Rules:NewDraft()
restoDraft.name, restoDraft.setID = "Resto when unmounted", RESTO
table.insert(restoDraft.conditions, { key = "mounted", negate = true })
local restoRule = ns.Rules:Save(restoDraft)
flush(); flush()
check(ns.Rules:IsActive(restoRule.id) and W.worn[13] == 3001, "resto rule active while unmounted")

W.mounted = true; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); flush(); flush()
check(W.worn[13] == 5001 and not W.swapFailed, "mounting with a set rule active: carrot on")

W.chat = {}
W.mounted = false; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); flush(); flush(); flush()
check(not W.swapFailed and not W.conflict, "dismounting: the trinket restore doesn't collide with the set swap")
check(W.worn[13] == 3001 and W.worn[14] == 3002 and bag(0).items[1] == 5001,
    "dismounting: resto trinkets back on, carrot back in the bag")
check(not W.invLocks[13] and not W.locks["0:1"], "nothing left locked")

-- a set that wants a different trinket 1 than the one worn before mounting keeps it
W.mounted = true; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); flush(); flush()
W.sets[RESTO].items[13] = 3003; bag(0).items[2] = 3003; W.fits[3003] = W.fits[3003] or { [13] = true, [14] = true }
W.mounted = false; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); flush(); flush(); flush()
check(W.worn[13] == 3003 and not W.swapFailed, "dismounting: the set's own trinket wins over the pre-mount one")

-- same again, but the client reports the swap finished before the items land
W.finishEarly = true
W.mounted = true; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); flush(); flush()
check(W.worn[13] == 5001, "finish-early: carrot on")
W.mounted = false; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); flush(); flush(); flush()
check(W.worn[13] == 3003 and not W.swapFailed and not W.conflict,
    "finish-early: restore waits on the item locks and leaves the set's trinket")
W.finishEarly = false

-- and again where the new trinket shows at once and the finish event fires inside
-- UseEquipmentSet, before the carrot rule has been marked as ended (Dec 5 retest)
W.optimistic = true
SlashCmdList.TREPARMORY("trace")
W.mounted = true; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); flush(); flush(); flush()
check(W.worn[13] == 5001 and not W.swapFailed, "optimistic: carrot on")
W.mounted = false; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); flush(); flush(); flush()
check(W.worn[13] == 3003 and not W.swapFailed and not W.conflict,
    "optimistic: the ended carrot rule isn't re-applied over the set's trinket")
W.optimistic = false

-- WoW: Forever timing (Dec 5 trace): every second dismount the restore swapped the
-- carrot out, then the set's late swap put it straight back in.
W.realSwap = true
W.worn[13] = 3003; bag(0).items = { [1] = 5001, [2] = 3001 }
for cycle = 1, 4 do
    W.mounted = true; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); for _ = 1, 4 do flush() end
    local mounted13 = W.worn[13]
    W.mounted = false; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); for _ = 1, 4 do flush() end
    check(mounted13 == 5001 and W.worn[13] == 3003,
        ("real timing, cycle %d: carrot on when mounted, set trinket on after dismount"):format(cycle))
end
W.realSwap = false

-- a flight path counts as mounted for IsMounted(), but not for the Mounted condition
W.taxi = true; fire("PLAYER_CONTROL_LOST"); for _ = 1, 4 do flush() end
check(W.worn[13] == 3003 and not ns.Rules:IsActive(carrotRule.id), "no carrot on a flight path")
W.taxi = false; fire("PLAYER_CONTROL_GAINED"); for _ = 1, 4 do flush() end
check(W.worn[13] == 3003, "...or after landing")

-- a carrot equip still waiting on a lock when you dismount must not land afterwards
-- (Dec 5 retest: every second dismount swapped the carrot out, then back in)
W.invLocks[13] = true                                   -- slot busy, so the carrot equip waits
W.mounted = true; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); flush()
check(W.worn[13] ~= 5001, "carrot equip is waiting on the lock")
W.mounted = false; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); flush()
W.invLocks[13] = nil                                    -- lock clears after the dismount
for _ = 1, 30 do flush() end
check(W.worn[13] ~= 5001 and not ns.Rules:IsActive(carrotRule.id),
    "a stale carrot equip is dropped once the rule has ended")
local traceText = table.concat(ns.char.trace or {}, "\n")
check(traceText:find("UseEquipmentSet returned true", 1, true) and traceText:find("no longer matches", 1, true)
    and traceText:find("MOUNT_DISPLAY_CHANGED", 1, true), "/ta trace records the swap, the rule decisions and events")
SlashCmdList.TREPARMORY("trace")
check(ns.char.trace == nil and ns.char.traceOff ~= nil, "/ta trace again turns it off and keeps the log")
ns.Rules:Delete(restoRule.id); W.asyncSwap = false; flush()

-- Dec 6: the carrot stayed locked in trinket 1 (only a logout cleared it). The set
-- swap gave up with a vague message, and the trinket rule saved the carrot itself
-- as the item to put back.
for _ = 1, 4 do flush() end
local realLocked = C_EquipmentSet.EquipmentSetContainsLockedItems
C_EquipmentSet.EquipmentSetContainsLockedItems = function() return true end
W.worn[13] = 5001; W.invLocks[13] = true; W.sets[RESTO].equipped = false
W.chat = {}
ns.Sets:Equip(RESTO, "test")
for _ = 1, 8 do flush() end
local lastMsg = W.chat[#W.chat] or ""
check(lastMsg:find("Item5001 is stuck locked", 1, true) and lastMsg:find("Log out", 1, true),
    "a lock that never clears names the item and says to log out")
C_EquipmentSet.EquipmentSetContainsLockedItems = realLocked
W.invLocks[13] = nil

ns:Fire("SET_EQUIPPED", RESTO)
check(ns.char.lastSetID == RESTO and ns.char.lastSetName == "Resto" and ns.Sets:GetLast() == RESTO,
    "the last equipped set is remembered by id and name")
W.worn[13] = 5001; bag(0).items = { [1] = 3003 }   -- carrot already on when mounting; Resto's trinket in bags
W.mounted = true; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); for _ = 1, 4 do flush() end
check(ns.Rules:IsActive(carrotRule.id) and ns.Rules.state.partial.trinket.returnItems[13] == 3003,
    "carrot already worn: the last set's trinket becomes the one to put back")
W.mounted = false; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); for _ = 1, 4 do flush() end
check(W.worn[13] == 3003 and bag(0).items[1] == 5001, "...and goes on when you dismount")

bag(0).items = {}; W.worn[13] = 5001                -- nothing to fall back to
W.mounted = true; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); for _ = 1, 4 do flush() end
check(ns.Rules.state.partial.trinket.returnItems[13] == false, "no fallback item in bags: nothing to put back")
W.mounted = false; fire("PLAYER_MOUNT_DISPLAY_CHANGED"); for _ = 1, 4 do flush() end
check(W.worn[13] == 5001, "...so the carrot just stays on")
W.worn[13] = 3003; bag(0).items = { [1] = 5001 }

-- weapon kind
local wd = ns.ItemSets:NewDraft("weapon")
wd.items[16] = { id = 4003 }
local wset = ns.ItemSets:Save(wd)
check(wset.kind == "weapon" and wset.items[16], "weapon set saved")
local badRule = ns.Rules:NewDraft(); badRule.action = "weapon"; badRule.itemSetID = carrot.id
check(not ns.Rules:HasTarget(badRule), "a weapon rule can't use a trinket set")

-- Item Sets tab: draft and save
local ip = ns.UI.itemSetsPanel
ns.UI:Open("itemsets")
ip:Open(nil)
check(ip.draft and ip.dirty and ip.draft.kind == "trinket", "New opens an unsaved trinket set")
ip.draft.name = "Engineering"; ip.draft.items[14] = { id = 3003 }
local nSets = #ns.ItemSets:All()
ip.saveButton._scripts.OnClick()
check(#ns.ItemSets:All() == nSets + 1 and not ip.dirty, "Save adds the item set")
local choices = ns.ItemSets:Choices(13)
check(#choices >= 1 and choices[1].worn, "editor offers the equipped item first")

-- character sheet: pane buttons and the TrepArmory button can be turned off
check(TrepArmoryCharacterButton ~= nil and TrepArmoryCharacterButton:IsShown(), "character sheet button exists")
ns.db.options.charButton = false; ns:Fire("CHARPANE_CHANGED")
check(not TrepArmoryCharacterButton:IsShown(), "character sheet button can be hidden")
ns.db.options.charButton = true; ns:Fire("CHARPANE_CHANGED")
ns.UI:Toggle()   -- close
TrepArmoryCharacterButton._scripts.OnClick()
check(TrepArmoryFrame:IsShown() and ns.UI.current == "sets", "character sheet button opens TrepArmory on the Sets page")

---------------------------------------------------------------------------
-- 6. Slash commands and UI smoke test
---------------------------------------------------------------------------
SlashCmdList.TREPARMORY("savebars Slash Test")
check(ns.Bars:FindByName("slash test") ~= nil, "/ta savebars")
SlashCmdList.TREPARMORY("loadbars nope")
SlashCmdList.TREPARMORY("withdraw raid bis")
runMover()
SlashCmdList.TREPARMORY("status")
SlashCmdList.TREPARMORY("bogus")
SlashCmdList.TREPARMORY("")          -- builds + shows the window
for _, pg in ipairs(ns.UI.PAGES) do ns.UI:ShowPage(pg[1]) end
local pageNames = {}
for _, pg in ipairs(ns.UI.PAGES) do pageNames[#pageNames + 1] = pg[3] end
check(table.concat(pageNames, "|") == "Equipment sets|Trinket & weapon sets|Rules|Bar layouts|Settings",
    "navigation: Equipment sets, Trinket & weapon sets, Rules, Bar layouts, Settings")
local tabTexts = {}
for _, e in ipairs(frameLog) do
    if e.kind == "Button" and skinnedWith("Tab", e.frame) then table.insert(tabTexts, e.frame._text or "?") end
end
check(table.concat(tabTexts, "|") == "Armory Bar|Bank|General", "settings tabs: Armory Bar, Bank, General")
local plainTabs = 0
for _, e in ipairs(frameLog) do
    if e.kind == "Button" and e.template == nil and skinnedWith("Tab", e.frame) then plainTabs = plainTabs + 1 end
end
check(plainTabs == 3, "with the EllesmereUI theme, tabs are plain buttons (no repainting template)")
for _, key in ipairs({ "armorybar", "bank", "general" }) do
    ns.UI:Open("settings", key)
    check(ns.UI.settingsPanel.tabs[key].frame:IsShown() and ns.UI.current == "settings", "settings opens on the " .. key .. " tab")
end
SlashCmdList.TREPARMORY("config")
check(ns.UI.current == "settings", "/ta config opens Settings")
ns:Fire("RULES_CHANGED"); ns:Fire("BARS_CHANGED"); ns:Fire("BANK_STATE_CHANGED")
check(TrepArmoryFrame ~= nil, "window built and every page refreshes")

-- EllesmereUI theme (requested in saved options before load)
check(skinnedWith("Shell", TrepArmoryFrame), "main window gets EllesmereUI's Shell")
check(skinnedWith("Shell", TrepArmoryBankPanel), "bank panel gets EllesmereUI's Shell")
check(skinCount("Button") > 10 and skinCount("Dropdown") > 5 and skinCount("Tab") == 3,
    "buttons, dropdowns and tabs skinned")
check(skinCount("SetTabSelection") > 0, "tab selection driven through SetTabSelection")
local beforeCount = #skinCalls
ns.Skin.loadedTheme = "default"
ns.W.Button(UIParent, "x", 10, function() end)
check(#skinCalls == beforeCount, "default theme leaves widgets alone")

-- No frame inside the Armory Bar (slot, sets, settings, external buttons, grip, edit
-- border, icon slots) sets its own strata: they all follow the bar's LOW.
local parentOf = {}
for _, e in ipairs(frameLog) do parentOf[e.frame] = e.parent end
local function insideBar(f)
    local p = parentOf[f]
    while p do
        if p == TrepArmoryBar then return true end
        p = parentOf[p]
    end
    return false
end
local barKids, ownStrata = 0, 0
for _, e in ipairs(frameLog) do
    if insideBar(e.frame) then
        barKids = barKids + 1
        if rawget(e.frame, "_strata") ~= nil then ownStrata = ownStrata + 1 end
    end
end
check(barKids > 10 and ownStrata == 0, "no frame inside the Armory Bar sets its own strata")

-- Emptying a trinket or weapon slot must not raise an error, whether or not
-- /ta trace is on (GetInventoryItemID returns no value for an empty slot).
do
    local before = failures
    for _, traceOn in ipairs({ false, true }) do
        ns.char.trace = traceOn and {} or nil
        for _, s in ipairs({ 13, 14, 16, 17 }) do
            local saved = W.worn[s]
            W.worn[s] = nil
            fire("PLAYER_EQUIPMENT_CHANGED", s, true)
            fire("ITEM_LOCK_CHANGED", s)
            W.worn[s] = saved
        end
    end
    ns.char.trace = nil
    check(failures == before, "empty trinket/weapon slot raises no error from the trace listeners")
end

print(("%d passed, %d failed"):format(passes, failures))
os.exit(failures == 0 and 0 or 1)
