-- TrepArmory: Skin
-- EllesmereUI theme through its public skinning API (SKINNING_API.md in the
-- EllesmereUI repo). By default ("Automatic") TrepArmory follows EllesmereUI
-- when it's installed and uses the Blizzard look otherwise; Options can force
-- either. EllesmereUI's own per-addon third-party skinning switch still applies. Skins can't be peeled off a frame
-- once applied, so changing the theme takes effect after a /reload.

local _, ns = ...
local Skin = {}
ns.Skin = Skin

local S              -- EllesmereUI's skinning facade, once it hands it to us
local pending = {}   -- widgets created before the facade arrived

function Skin:IsAvailable()
    return type(EllesmereUI) == "table" and type(EllesmereUI.RegisterSkin) == "function"
end

-- nil ("automatic") means EllesmereUI's look when it's installed.
function Skin:Resolve(theme)
    if theme == "ellesmere" or (theme == nil and self:IsAvailable()) then return "ellesmere" end
    return "default"
end

-- The theme in effect since load (a change applies after /reload).
function Skin:Wanted()
    return self.loadedTheme == "ellesmere" and self:IsAvailable()
end

function Skin:IsActive()
    return S ~= nil and self:Wanted() and (not S.IsEnabled or S.IsEnabled())
end

local function run(kind, widget, ...)
    local fn = S and S[kind]
    if not fn or not widget then return end
    local ok, err = pcall(fn, widget, ...)
    if not ok then ns:Debug("EllesmereUI skin %s failed: %s", kind, tostring(err)) end
end

-- Paint a widget with an EllesmereUI primitive (Button, EditBox, Checkbox,
-- Dropdown, ScrollBar, Shell, Panel, CloseButton, Tab, Font...). No-op on the
-- default theme. Every EUI primitive is idempotent, so repeat calls are safe.
function Skin:Apply(kind, widget, ...)
    if not widget or not self:Wanted() then return end
    if S then
        if self:IsActive() then run(kind, widget, ...) end
    else
        table.insert(pending, { kind, widget, ... })
    end
end

function Skin:SetTabSelection(tab, selected)
    if self:IsActive() and S.SetTabSelection then run("SetTabSelection", tab, selected) end
end

ns:RegisterCallback("DB_READY", function()
    Skin.loadedTheme = Skin:Resolve(ns.db.options.theme)
end)

-- Registering is free: EllesmereUI only calls back if its third-party skinning
-- is enabled for us. It may load before or after TrepArmory (OptionalDeps puts
-- it first when installed).
if Skin:IsAvailable() then
    EllesmereUI.RegisterSkin("TrepArmory", function(facade)
        S = facade
        local queued = pending
        pending = {}
        if Skin:IsActive() then
            for _, entry in ipairs(queued) do run(unpack(entry)) end
        end
        ns:Fire("SKIN_READY")
    end)
end
