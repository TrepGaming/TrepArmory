-- TrepArmory: Skin
-- Optional EllesmereUI theme through its public skinning API (SKINNING_API.md in
-- the EllesmereUI repo). The default Blizzard look is used unless the "Follow
-- EllesmereUI" theme is chosen in Options *and* EllesmereUI is installed with
-- third-party skinning on for TrepArmory. Skins can't be peeled off a frame
-- once applied, so changing the theme takes effect after a /reload.

local _, ns = ...
local Skin = {}
ns.Skin = Skin

local S              -- EllesmereUI's skinning facade, once it hands it to us
local pending = {}   -- widgets created before the facade arrived

function Skin:IsAvailable()
    return type(EllesmereUI) == "table" and type(EllesmereUI.RegisterSkin) == "function"
end

-- The theme chosen at load time (a change applies after /reload).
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
    Skin.loadedTheme = ns.db.options.theme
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
