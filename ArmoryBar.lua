-- TrepArmory: Armory Bar
-- A small always-on bar. The sets button (always present) pops out your
-- Equipment Manager sets on hover; click one to equip it. Each slot button
-- (trinkets and weapons by default; any slot can be added in Settings) shows
-- what's equipped there, clicking it uses the item (like /use 13), and hovering
-- pops out the other items in your bags that fit; click one to equip it. The
-- off-hand button only shows while your main hand isn't a two-hander, unless
-- "always show off-hand" is on. Other addons can add buttons (see below).
--
-- The bar runs horizontally or vertically, and can wrap into several rows or
-- columns. Button size, spacing and scale are adjustable. Unlocked, it has a
-- grip to drag it by (left edge, or top edge when vertical); locked, the grip
-- disappears. Slot buttons are secure (so clicking can use items), which means
-- the bar's layout only changes out of combat.
--
-- ===========================================================================
-- For addon authors: TrepArmory.BarButtons (API version 1)
-- ===========================================================================
-- Put your own button on the Armory Bar. Buttons are not saved: register yours
-- every session (at PLAYER_LOGIN or later is fine, before or after the bar is
-- built).
--
--   local api = TrepArmory and TrepArmory.BarButtons
--   if api and (api.apiVersion or 0) >= 1 then
--       api:Add("MyAddon", {
--           icon = "Interface\\Icons\\INV_Misc_QuestionMark",   -- required: texture path or file ID
--           onClick = function(button, mouseButton) end,        -- required: "LeftButton" or "RightButton"
--           tooltip = function(tooltip) tooltip:SetText("My addon") end,  -- fill GameTooltip;
--                                                                -- TrepArmory sets the owner and shows it
--           active = function() return false end,              -- true: highlight (glow) border
--           desaturated = function() return false end,         -- true: grey the icon out
--           label = function() return "12:34" end,             -- short text at the bottom of the icon;
--                                                                -- "" or nil hides it
--       })
--   end
--
--   BarButtons.apiVersion       1
--   BarButtons:Add(id, spec)    -> true. id is a unique string (your addon's name). Adding the same id
--                               again replaces its spec and keeps its place. icon and onClick are
--                               required (Add returns false plus a reason if they're missing); the rest
--                               are optional. icon may also be a function returning a texture.
--   BarButtons:Remove(id)       removes the button.
--   BarButtons:Refresh(id)      re-reads icon, active, desaturated and label for that id; Refresh()
--                               with no id refreshes all. Cheap and safe in combat: call it as often
--                               as once a second.
--
-- Your buttons go after the equipment slot buttons, in the order you add them,
-- at the bar's button size, and follow its show/hide, scale, orientation and
-- lock. They're plain (non-secure) buttons. Adding or removing a button
-- rearranges the bar, which waits until combat ends. Every call into your spec
-- is protected: an error in it is reported once in chat and can't break the bar.
-- ===========================================================================

local _, ns = ...
local Bar = {}
ns.ArmoryBar = Bar
local W = ns.W

local PAD = 4
local GRIP_THICKNESS = 14
local FLYOUT_ROW = 28
local FLYOUT_WIDTH = 230
local DEFAULT_ICON = "Interface\\Icons\\INV_Chest_Plate16"
local QUESTION_MARK = 134400

Bar.SIZE_MIN, Bar.SIZE_MAX, Bar.SIZE_DEFAULT = 20, 64, 36
Bar.SPACING_MIN, Bar.SPACING_MAX, Bar.SPACING_DEFAULT = 0, 16, 4
Bar.SCALE_MIN, Bar.SCALE_MAX = 0.5, 2
Bar.PERLINE_MAX = 24

-- Display order on the bar, and labels for Settings.
Bar.SLOTS = {
    { 13, "Trinket 1", "Trinket0Slot" }, { 14, "Trinket 2", "Trinket1Slot" },
    { 16, "Main Hand", "MainHandSlot" }, { 17, "Off Hand", "SecondaryHandSlot" },
    { 18, "Ranged", "RangedSlot" },
    { 1, "Head", "HeadSlot" }, { 2, "Neck", "NeckSlot" }, { 3, "Shoulders", "ShoulderSlot" },
    { 15, "Back", "BackSlot" }, { 5, "Chest", "ChestSlot" }, { 4, "Shirt", "ShirtSlot" },
    { 19, "Tabard", "TabardSlot" }, { 9, "Wrists", "WristSlot" }, { 10, "Hands", "HandsSlot" },
    { 6, "Waist", "WaistSlot" }, { 7, "Legs", "LegsSlot" }, { 8, "Feet", "FeetSlot" },
    { 11, "Finger 1", "Finger0Slot" }, { 12, "Finger 2", "Finger1Slot" },
}
local SLOT_INFO = {}
for _, s in ipairs(Bar.SLOTS) do SLOT_INFO[s[1]] = { label = s[2], name = s[3] } end

local OFF_HAND, MAIN_HAND = 17, 16

local bar, grip, flyout
local armoryButton, settingsButton
local panel = {}         -- Settings → Armory Bar (built at the bottom of this file)
Bar.OptionsPanel = panel
local slotButtons = {}   -- [invSlot] = button

local function opts() return ns.db.options.armoryBar end

local function clamp(v, lo, hi, default)
    v = tonumber(v) or default
    return math.max(lo, math.min(hi, v))
end

function Bar:ButtonSize()
    return math.floor(clamp(opts().buttonSize, self.SIZE_MIN, self.SIZE_MAX, self.SIZE_DEFAULT) + 0.5)
end
function Bar:Spacing()
    return math.floor(clamp(opts().spacing, self.SPACING_MIN, self.SPACING_MAX, self.SPACING_DEFAULT) + 0.5)
end
function Bar:Scale() return clamp(opts().scale, self.SCALE_MIN, self.SCALE_MAX, 1) end
function Bar:IsVertical() return opts().orientation == "vertical" end
function Bar:PerLine() return math.floor(clamp(opts().perLine, 0, self.PERLINE_MAX, 0)) end

-- Layout settings back to their defaults (position, slots and the rest stay).
function Bar:ResetLayout()
    local o = opts()
    o.orientation, o.buttonSize, o.spacing, o.perLine, o.scale = "horizontal", self.SIZE_DEFAULT, self.SPACING_DEFAULT, 0, 1
end

---------------------------------------------------------------------------
-- Items for a slot, and equipping one
---------------------------------------------------------------------------

-- Candidates and equipping live in ns.Gear (ItemSets.lua), shared with rules.
function Bar:GetCandidates(invSlot) return ns.Gear:Candidates(invSlot) end
function Bar:Equip(entry, invSlot) ns.Gear:EquipEntry(entry, invSlot) end

---------------------------------------------------------------------------
-- Where things open.
--   left or right: to the right (reading direction), unless there isn't room for
--                  the list and a tooltip between the bar and the right edge of
--                  the screen; then to the left.
--   up or down:    in the lower half of the screen lists grow upwards, in the
--                  upper half downwards.
-- A vertical bar's lists open beside it; a horizontal bar's above or below it.
-- The tooltip of the item you hover sits on top of the list (below it when the
-- list grows downwards), lined up with the list's edge, so it never covers the
-- list or the bar. The item comparison ("Equipped") tooltips sit beside that
-- tooltip: on the same side as the list when they fit, otherwise the other side.
---------------------------------------------------------------------------
local TOOLTIP_ROOM = 340   -- screen pixels kept free for a tooltip

local function screenScale(f) return (f:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1) end

local function screenPos()
    local x, y = bar:GetCenter()
    local s = screenScale(bar)
    return (x or 0) * s, (y or 0) * s
end

-- Lower half of the screen: lists open upwards.
local function opensUp()
    local _, y = screenPos()
    return y < (UIParent:GetHeight() / 2)
end

-- Right, unless the list (or its tooltip, which sits on top of it) wouldn't fit to the right of the bar.
local function opensRight()
    local x = screenPos()
    local need = (bar:GetWidth() or 0) / 2 * screenScale(bar) + math.max(FLYOUT_WIDTH * screenScale(bar), TOOLTIP_ROOM)
    return x + need <= UIParent:GetWidth()
end
Bar.OpensUp, Bar.OpensRight = opensUp, opensRight

-- Tooltip anchor for the bar's own buttons (settings, addon buttons).
function Bar:TooltipAnchor()
    local x = screenPos()
    local right = x + (bar:GetWidth() or 0) / 2 * screenScale(bar) + TOOLTIP_ROOM <= UIParent:GetWidth()
    if opensUp() then return right and "ANCHOR_RIGHT" or "ANCHOR_LEFT" end
    return right and "ANCHOR_BOTTOMRIGHT" or "ANCHOR_BOTTOMLEFT"
end

---------------------------------------------------------------------------
-- Flyout (shared by the sets and slot buttons)
---------------------------------------------------------------------------
local function hideFlyout()
    if flyout then flyout:Hide(); flyout.owner = nil end
    GameTooltip_Hide()
end

local function compareWanted() return opts().compareTooltips == true end

-- The game puts the item comparison tooltips on whichever side of the tooltip has
-- more room. Place them ourselves beside the item's tooltip. They're hidden for
-- the equipped item's own tooltip (hovering the bar button: comparing it with
-- itself tells you nothing) and when they're turned off in Settings.
local function anchorComparisons()
    if not (flyout and flyout:IsShown()) then return end
    if GameTooltip.GetOwner and GameTooltip:GetOwner() ~= flyout then return end
    local tips = GameTooltip.shoppingTooltips
    if type(tips) ~= "table" then return end
    local shown, width = {}, 0
    for i = 1, 2 do
        local t = tips[i]
        if t and t:IsShown() then
            if compareWanted() and not flyout.ownerShowing then
                shown[#shown + 1] = t
                width = width + (t:GetWidth() or 0) * screenScale(t)
            else
                t:Hide()
            end
        end
    end
    if #shown == 0 then return end

    -- Lined up with the item tooltip's edge nearest the list.
    local v = flyout.vPoint == "BOTTOM" and "BOTTOM" or "TOP"
    local s = screenScale(GameTooltip)
    local tipLeft, tipRight = (GameTooltip:GetLeft() or 0) * s, (GameTooltip:GetRight() or 0) * s
    local goRight = flyout.toRight
    if goRight and tipRight + width > UIParent:GetWidth() then goRight = false
    elseif not goRight and tipLeft - width < 0 then goRight = true end
    local prev = GameTooltip
    for _, t in ipairs(shown) do
        t:ClearAllPoints()
        if goRight then
            t:SetPoint(v .. "LEFT", prev, v .. "RIGHT", 0, 0)
        else
            t:SetPoint(v .. "RIGHT", prev, v .. "LEFT", 0, 0)
        end
        prev = t
    end
end
Bar.AnchorComparisons = anchorComparisons
if type(TooltipComparisonManager) == "table" and TooltipComparisonManager.AnchorShoppingTooltips then
    hooksecurefunc(TooltipComparisonManager, "AnchorShoppingTooltips", anchorComparisons)
end

-- A tooltip for the list or one of its rows: on top of the list (below it when the
-- list grows downwards), lined up with the list's left edge (right edge when the
-- list opens to the left).
local function placeTooltip(anchorRow, fill)
    flyout.ownerShowing = anchorRow == nil   -- the bar button's own (equipped) item, not a list entry
    GameTooltip:SetOwner(flyout, "ANCHOR_NONE")
    GameTooltip:ClearAllPoints()
    local h = flyout.toRight and "LEFT" or "RIGHT"
    if flyout.vPoint == "BOTTOM" then   -- list grows upwards: tooltip above it
        GameTooltip:SetPoint("BOTTOM" .. h, flyout, "TOP" .. h, 0, 4)
    else
        GameTooltip:SetPoint("TOP" .. h, flyout, "BOTTOM" .. h, 0, -4)
    end
    fill(GameTooltip)
    GameTooltip:Show()
    if compareWanted() and not flyout.ownerShowing and GameTooltip_ShowCompareItem then
        pcall(GameTooltip_ShowCompareItem, GameTooltip)
    end
    anchorComparisons()
end
Bar.PlaceTooltip = placeTooltip

-- One row per choice: icon + name, Loadout-style.
local function flyoutRow(i)
    local b = flyout.buttons[i]
    if b then return b end
    b = CreateFrame("Button", nil, flyout)
    b:SetSize(FLYOUT_WIDTH - PAD * 2, FLYOUT_ROW)
    b.border = b:CreateTexture(nil, "BACKGROUND")
    b.border:SetSize(FLYOUT_ROW, FLYOUT_ROW)
    b.border:SetPoint("LEFT")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", b.border, "TOPLEFT", 1, -1)
    b.icon:SetPoint("BOTTOMRIGHT", b.border, "BOTTOMRIGHT", -1, 1)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.text = W.Label(b, "", "GameFontHighlight")
    b.text:SetPoint("LEFT", b.border, "RIGHT", 8, 0)
    b.text:SetPoint("RIGHT", -4, 0)
    b.text:SetWordWrap(false)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.12)
    b:SetScript("OnClick", function(self)
        if self.onClick then self.onClick() end
        hideFlyout()
    end)
    b:SetScript("OnEnter", function(self)
        if self.tooltip then placeTooltip(self, self.tooltip) end
    end)
    b:SetScript("OnLeave", function()
        -- back to the owner's tooltip (e.g. the equipped item) while the list stays open
        if flyout.ownerTooltip then placeTooltip(nil, flyout.ownerTooltip) else GameTooltip_Hide() end
    end)
    ns.Skin:Apply("SquareIcon", b.icon, b)
    flyout.buttons[i] = b
    return b
end

local function buildFlyout()
    flyout = CreateFrame("Frame", "TrepArmoryBarFlyout", UIParent, "BackdropTemplate")
    flyout:SetFrameStrata("DIALOG")
    flyout:SetClampedToScreen(true)
    flyout:EnableMouse(true)
    if W.IsForever() then
        flyout:SetBackdrop(W.INSET_BACKDROP)
        flyout:SetBackdropColor(0.03, 0.03, 0.03, 0.95)
        flyout:SetBackdropBorderColor(1, 0.82, 0.2, 0.9)
    else
        flyout.bg = flyout:CreateTexture(nil, "BACKGROUND")
        flyout.bg:SetAllPoints()
        flyout.bg:SetColorTexture(0, 0, 0, 0.85)
        ns.Skin:Apply("Panel", flyout)
    end
    flyout.empty = W.Label(flyout, "", "GameFontDisableSmall")
    flyout.empty:SetPoint("CENTER")
    flyout.buttons = {}
    flyout:Hide()

    -- Close shortly after the mouse leaves both the bar button and the list.
    local away = 0
    flyout:SetScript("OnUpdate", function(self, dt)
        if self:IsMouseOver() or (self.owner and self.owner:IsMouseOver()) then
            away = 0
        else
            away = away + dt
            if away > 0.25 then hideFlyout() end
        end
    end)
end

-- getEntries() returns { icon, name, quality, selected, tooltip = fn(tt), onClick = fn } items.
-- ownerTooltip (optional) fills the tooltip shown beside the list while hovering the bar button.
local function showFlyout(owner, getEntries, emptyText, ownerTooltip)
    if not flyout then buildFlyout() end
    flyout.owner, flyout.getEntries, flyout.emptyText, flyout.ownerTooltip = owner, getEntries, emptyText, ownerTooltip
    local entries = getEntries()
    local n = #entries
    flyout:SetScale(bar:GetEffectiveScale() / UIParent:GetEffectiveScale())
    local up, toRight = opensUp(), opensRight()
    flyout.toRight, flyout.vPoint = toRight, up and "BOTTOM" or "TOP"
    for i, e in ipairs(entries) do
        local b = flyoutRow(i)
        b.icon:SetTexture(e.icon or QUESTION_MARK)
        local r, g, bl = 0.15, 0.15, 0.15
        local tr, tg, tb = 1, 1, 1
        if e.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[e.quality] then
            local c = ITEM_QUALITY_COLORS[e.quality]
            r, g, bl, tr, tg, tb = c.r, c.g, c.b, c.r, c.g, c.b
        end
        if e.selected then r, g, bl, tr, tg, tb = 0.25, 1, 0.25, 0.25, 1, 0.25 end
        b.border:SetColorTexture(r, g, bl, 1)
        b.text:SetText(e.name or "")
        b.text:SetTextColor(tr, tg, tb)
        b.tooltip, b.onClick = e.tooltip, e.onClick
        b:ClearAllPoints()
        -- first entry sits next to the bar button; the list grows away from it
        if up then
            b:SetPoint("BOTTOMLEFT", PAD, PAD + (i - 1) * (FLYOUT_ROW + 2))
        else
            b:SetPoint("TOPLEFT", PAD, -PAD - (i - 1) * (FLYOUT_ROW + 2))
        end
        b:Show()
    end
    for i = n + 1, #flyout.buttons do flyout.buttons[i]:Hide() end
    flyout.empty:SetText(n == 0 and (emptyText or "") or "")
    local rows = math.max(1, n)
    flyout:SetSize(FLYOUT_WIDTH, PAD * 2 + rows * FLYOUT_ROW + (rows - 1) * 2)
    flyout:ClearAllPoints()
    -- Beside a vertical bar (clear of its edge), above or below a horizontal one; the
    -- list lines up with the button and runs towards the middle of the screen.
    local gap = PAD + 2
    local v = up and "BOTTOM" or "TOP"
    if Bar:IsVertical() then
        if toRight then flyout:SetPoint(v .. "LEFT", owner, v .. "RIGHT", gap, 0)
        else flyout:SetPoint(v .. "RIGHT", owner, v .. "LEFT", -gap, 0) end
    else
        local h = toRight and "LEFT" or "RIGHT"
        if up then flyout:SetPoint("BOTTOM" .. h, owner, "TOP" .. h, 0, gap)
        else flyout:SetPoint("TOP" .. h, owner, "BOTTOM" .. h, 0, -gap) end
    end
    flyout:Show()
    if ownerTooltip then placeTooltip(nil, ownerTooltip) else GameTooltip_Hide() end
end

local function setEntries()
    local entries = {}
    for _, set in ipairs(ns.Sets:GetAll()) do
        table.insert(entries, {
            icon = set.icon, name = set.name, selected = set.isEquipped,
            tooltip = function(tt)
                tt:SetText(set.name)
                local c = ns.Bank:Summarize(set.id)
                tt:AddLine(("Worn %d  ·  Bags %d  ·  Bank %d"):format(c.worn, c.bags, c.bank), 1, 1, 1)
                if c.missing > 0 then tt:AddLine(("%d missing"):format(c.missing), 1, 0.25, 0.25) end
                tt:AddLine(set.isEquipped and "Equipped" or "Click to equip", 0.5, 0.8, 1)
            end,
            onClick = function() ns.Sets:Equip(set.id, "Armory Bar") end,
        })
    end
    return entries
end

local function slotEntries(invSlot)
    local entries = {}
    for _, item in ipairs(Bar:GetCandidates(invSlot)) do
        table.insert(entries, {
            icon = C_Item.GetItemIconByID(item.itemID),
            name = C_Item.GetItemNameByID(item.itemID),
            quality = C_Item.GetItemQualityByID(item.itemID),
            tooltip = function(tt)
                if item.bag then
                    tt:SetBagItem(item.bag, item.slot)
                else
                    tt:SetInventoryItem("player", item.invSlot)
                end
            end,
            onClick = function() Bar:Equip(item, invSlot) end,
        })
    end
    return entries
end

-- Re-list the open flyout after gear or bags change (e.g. right after a swap).
function Bar:RefreshFlyout()
    if flyout and flyout:IsShown() and flyout.owner then
        showFlyout(flyout.owner, flyout.getEntries, flyout.emptyText, flyout.ownerTooltip)
    end
end

---------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------
-- The look shared by every bar button, including other addons' buttons.
local function decorate(b)
    W.IconSlot(b, Bar:ButtonSize())
end

-- A tooltip from one of the bar's own buttons. Closes any open list first, so
-- the list closing a moment later can't hide this tooltip.
local function barTooltip(owner, fill)
    hideFlyout()
    GameTooltip:SetOwner(owner, Bar:TooltipAnchor())
    fill(GameTooltip)
    GameTooltip:Show()
end

local function createArmoryButton()
    local b = CreateFrame("Button", "TrepArmoryBarSets", bar)
    decorate(b)
    b:SetScript("OnClick", function() ns.UI:Open("sets") end)
    return b
end

local function createSlotButton(invSlot)
    local b = CreateFrame("Button", "TrepArmoryBarSlot" .. invSlot, bar, "SecureActionButtonTemplate")
    decorate(b)
    b.invSlot = invSlot
    b:RegisterForClicks("AnyUp", "AnyDown")
    b:SetAttribute("type", "item")
    b:SetAttribute("item", tostring(invSlot))   -- same as /use <slot>
    b.cooldown = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
    b.cooldown:SetAllPoints(b.icon)
    b:HookScript("OnEnter", function(self)
        -- the list of alternatives, with the equipped item's tooltip beside it (not over it)
        showFlyout(self, function() return slotEntries(invSlot) end, "Nothing else in your bags fits",
            function(tt)
                if GetInventoryItemID("player", invSlot) then
                    tt:SetInventoryItem("player", invSlot)
                else
                    tt:SetText(SLOT_INFO[invSlot].label .. " (empty)")
                end
            end)
    end)
    b:HookScript("OnLeave", function()
        if not (flyout and flyout:IsShown()) then GameTooltip_Hide() end
    end)
    return b
end

local function updateSlotButton(b)
    local invSlot = b.invSlot
    local texture = GetInventoryItemTexture("player", invSlot)
    if not texture then
        local ok, _, empty = pcall(GetInventorySlotInfo, SLOT_INFO[invSlot].name)
        texture = ok and empty or nil
    end
    b.icon:SetTexture(texture)
    b.icon:SetDesaturated(GetInventoryItemID("player", invSlot) == nil)
    local q = GetInventoryItemQuality("player", invSlot)
    local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if c then W.SetIconBorder(b, c.r, c.g, c.b) else W.SetIconBorder(b) end
    local start, duration, enable = GetInventoryItemCooldown("player", invSlot)
    pcall(function()
        if enable and enable ~= 0 and duration and duration > 0 then
            b.cooldown:SetCooldown(start, duration)
        else
            b.cooldown:Clear()
        end
    end)
end

---------------------------------------------------------------------------
-- Other addons' buttons (TrepArmory.BarButtons; documented at the top)
---------------------------------------------------------------------------
local external = {
    order = {},     -- ids, in the order they were added
    specs = {},     -- [id] = spec
    buttons = {},   -- [id] = button (kept after Remove, reused if the id comes back)
    errors = {},    -- [id .. field] = true once reported
}
Bar.external = external

local function reportError(id, field, err)
    local key = id .. "\0" .. field
    if external.errors[key] then return end
    external.errors[key] = true
    ns:Print("|cffff8040The Armory Bar button from '%s' raised an error in %s():|r %s", id, field, tostring(err))
end

-- Call spec[field](...) safely. Returns ok, result (ok is nil when there's no such function).
local function callSpec(id, field, ...)
    local spec = external.specs[id]
    local fn = spec and spec[field]
    if type(fn) ~= "function" then return nil end
    local ok, result = pcall(fn, ...)
    if not ok then
        reportError(id, field, result)
        return false
    end
    return true, result
end

-- Re-read icon, glow, desaturation and label. Never moves anything, so it's safe in combat.
local function refreshExternal(id)
    local b, spec = external.buttons[id], external.specs[id]
    if not (b and spec) then return end
    local icon = spec.icon
    if type(icon) == "function" then
        local ok, v = callSpec(id, "icon")
        icon = ok and v or nil
    end
    icon = icon or QUESTION_MARK
    if b.iconValue ~= icon then
        b.icon:SetTexture(icon)
        b.iconValue = icon
    end
    local _, active = callSpec(id, "active")
    b.glow:SetShown(active and true or false)
    local _, desat = callSpec(id, "desaturated")
    b.icon:SetDesaturated(desat and true or false)
    local ok, label = callSpec(id, "label")
    label = (ok and label ~= nil) and tostring(label) or ""
    if b.labelValue ~= label then
        b.label:SetText(label)
        b.labelBand:SetShown(label ~= "")
        b.labelValue = label
    end
end

local function showExternalTooltip(b)
    local id = b.externalID
    local spec = id and external.specs[id]
    if not (spec and type(spec.tooltip) == "function") then hideFlyout(); return end
    barTooltip(b, function(tt)
        if not callSpec(id, "tooltip", tt) then tt:SetText(id, 1, 1, 1) end
    end)
end

local function createExternalButton(id)
    local b = CreateFrame("Button", nil, bar)
    decorate(b)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.externalID = id
    b:Hide()   -- placed and shown by the next layout

    b.glow = b:CreateTexture(nil, "OVERLAY")
    b.glow:SetPoint("TOPLEFT", -3, 3)
    b.glow:SetPoint("BOTTOMRIGHT", 3, -3)
    b.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    b.glow:SetBlendMode("ADD")
    b.glow:SetVertexColor(0.3, 1, 0.3, 0.9)
    b.glow:SetTexCoord(0.2, 0.8, 0.2, 0.8)
    b.glow:Hide()

    -- Short text (a timer, say) along the bottom of the icon, on a dark band so it
    -- reads over any icon. Inside the button, so it fits any bar layout.
    b.labelBand = b:CreateTexture(nil, "OVERLAY")
    b.labelBand:SetPoint("BOTTOMLEFT", b.icon, "BOTTOMLEFT", 0, 0)
    b.labelBand:SetPoint("BOTTOMRIGHT", b.icon, "BOTTOMRIGHT", 0, 0)
    b.labelBand:SetHeight(11)
    b.labelBand:SetColorTexture(0, 0, 0, 0.65)
    b.labelBand:Hide()
    b.label = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    b.label:SetPoint("BOTTOM", b.icon, "BOTTOM", 0, 1)
    b.label:SetText("")
    b.labelValue = ""

    b:SetScript("OnClick", function(self, mouseButton)
        callSpec(self.externalID, "onClick", self, mouseButton)
        refreshExternal(self.externalID)
        if self:IsMouseOver() then showExternalTooltip(self) end
    end)
    b:SetScript("OnEnter", showExternalTooltip)
    b:SetScript("OnLeave", GameTooltip_Hide)
    external.buttons[id] = b
    return b
end

local API = { apiVersion = 1 }
ns.BarButtons = API   -- reachable as TrepArmory.BarButtons

-- Methods take BarButtons:Add(...) or BarButtons.Add(...).
function API.Add(self, id, spec)
    if self ~= API then id, spec = self, id end
    if type(id) ~= "string" or id == "" then return false, "id must be a non-empty string" end
    if type(spec) ~= "table" then return false, "spec must be a table" end
    if spec.icon == nil then return false, "spec.icon is required" end
    if type(spec.onClick) ~= "function" then return false, "spec.onClick must be a function" end
    local isNew = external.specs[id] == nil
    external.specs[id] = spec
    for key in pairs(external.errors) do
        if key:sub(1, #id + 1) == id .. "\0" then external.errors[key] = nil end
    end
    if isNew then table.insert(external.order, id) end
    if bar then
        if not external.buttons[id] then createExternalButton(id) end
        refreshExternal(id)
        if isNew then Bar:Layout() end   -- waits for combat to end
    end
    if isNew then panel:Refresh() end
    return true
end

function API.Remove(self, id)
    if self ~= API then id = self end
    if id == nil or external.specs[id] == nil then return false end
    external.specs[id] = nil
    for i, eid in ipairs(external.order) do
        if eid == id then table.remove(external.order, i); break end
    end
    local b = external.buttons[id]
    if b then
        b:Hide()   -- a plain button, so this is fine in combat; the gap closes after combat
        if GameTooltip.IsOwned and GameTooltip:IsOwned(b) then GameTooltip_Hide() end
    end
    Bar:Layout()
    panel:Refresh()
    return true
end

function API.Refresh(self, id)
    if self ~= API then id = self end
    if id == nil then
        for _, eid in ipairs(external.order) do refreshExternal(eid) end
    else
        refreshExternal(id)
    end
end

-- Ids of the buttons other addons have added, in bar order.
function Bar:ExternalIDs()
    local list = {}
    for i, id in ipairs(external.order) do list[i] = id end
    return list
end

function Bar:UpdateIcons()
    if not bar then return end
    local equipped = ns.Sets:GetEquippedID()
    local icon = equipped and select(2, C_EquipmentSet.GetEquipmentSetInfo(equipped))
    armoryButton.icon:SetTexture(icon or DEFAULT_ICON)
    for _, b in pairs(slotButtons) do updateSlotButton(b) end
end

---------------------------------------------------------------------------
-- Layout (out of combat only: the slot buttons are secure)
---------------------------------------------------------------------------
function Bar:MainHandIsTwoHanded()
    local id = GetInventoryItemID("player", MAIN_HAND)
    if not id then return false end
    local _, _, _, equipLoc = C_Item.GetItemInfoInstant(id)
    return equipLoc == "INVTYPE_2HWEAPON"
end

function Bar:VisibleSlots()
    local o, list = opts(), {}
    for _, s in ipairs(self.SLOTS) do
        local invSlot = s[1]
        if o.slots[invSlot] then
            if invSlot ~= OFF_HAND or o.alwaysOffhand or not self:MainHandIsTwoHanded() then
                table.insert(list, invSlot)
            end
        end
    end
    return list
end

-- Grip: a six-dot handle on the left edge (top edge when vertical).
local function layoutGrip(vertical, w, h)
    grip:ClearAllPoints()
    if vertical then
        grip:SetSize(w, GRIP_THICKNESS)
        grip:SetPoint("BOTTOM", bar, "TOP", 0, 2)
    else
        grip:SetSize(GRIP_THICKNESS, h)
        grip:SetPoint("RIGHT", bar, "LEFT", -2, 0)
    end
    local i = 0
    for a = 0, 1 do
        for c = -1, 1 do
            i = i + 1
            local dot = grip.dots[i]
            dot:ClearAllPoints()
            local along, across = c * 6, (a == 0 and -2.5 or 2.5)
            if vertical then
                dot:SetPoint("CENTER", grip, "CENTER", along, across)
            else
                dot:SetPoint("CENTER", grip, "CENTER", across, along)
            end
        end
    end
end

local function doLayout()
    local o = opts()
    local size, gap, vertical = Bar:ButtonSize(), Bar:Spacing(), Bar:IsVertical()
    bar:SetScale(Bar:Scale())
    bar:ClearAllPoints()
    local p = o.point
    if p then
        bar:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        bar:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end

    -- Buttons in bar order: settings, sets, equipment slots, other addons'.
    local list = {}
    settingsButton:SetShown(o.settingsButton)
    if o.settingsButton then list[#list + 1] = settingsButton end
    list[#list + 1] = armoryButton
    local shown = {}
    for _, invSlot in ipairs(Bar:VisibleSlots()) do
        local b = slotButtons[invSlot] or createSlotButton(invSlot)
        slotButtons[invSlot] = b
        shown[b] = true
        list[#list + 1] = b
    end
    for _, b in pairs(slotButtons) do
        if not shown[b] then b:Hide() end
    end
    for _, id in ipairs(external.order) do
        local b = external.buttons[id] or createExternalButton(id)
        refreshExternal(id)
        list[#list + 1] = b
    end
    for id, b in pairs(external.buttons) do
        if not external.specs[id] then b:Hide() end
    end

    -- Fill each line (a row, or a column when vertical), then start the next.
    local perLine = Bar:PerLine()
    if perLine < 1 or perLine > #list then perLine = #list end
    local lines = math.ceil(#list / perLine)
    for i, b in ipairs(list) do
        local along, line = (i - 1) % perLine, math.floor((i - 1) / perLine)
        local col, row = along, line
        if vertical then col, row = line, along end
        b:SetSize(size, size)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", bar, "TOPLEFT", PAD + col * (size + gap), -(PAD + row * (size + gap)))
        b:Show()
    end
    local cols, rows = perLine, lines
    if vertical then cols, rows = lines, perLine end
    local w = PAD * 2 + cols * size + (cols - 1) * gap
    local h = PAD * 2 + rows * size + (rows - 1) * gap
    bar:SetSize(w, h)
    layoutGrip(vertical, w, h)

    local unlocked = not o.locked
    grip:SetShown(unlocked)
    bar:SetMovable(unlocked)
    bar.editBorder:SetShown(unlocked)
    bar:SetShown(o.shown)
    Bar:UpdateIcons()
end

function Bar:Layout()
    if not bar then return end
    ns:RunOutOfCombat("armorybar", doLayout)
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------
local function savePosition()
    local point, _, relPoint, x, y = bar:GetPoint(1)
    opts().point = { point, relPoint, x, y }
end

local function buildGrip()
    grip = CreateFrame("Frame", nil, bar)
    grip:EnableMouse(true)
    grip:RegisterForDrag("LeftButton")
    local bg = grip:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.1, 0.1, 0.1, 0.9)
    grip.hl = grip:CreateTexture(nil, "HIGHLIGHT")
    grip.hl:SetAllPoints()
    grip.hl:SetColorTexture(1, 0.82, 0, 0.25)
    grip.dots = {}
    for i = 1, 6 do
        local dot = grip:CreateTexture(nil, "ARTWORK")
        dot:SetSize(3, 3)
        dot:SetColorTexture(0.85, 0.85, 0.85, 1)
        grip.dots[i] = dot
    end
    grip:SetScript("OnDragStart", function()
        if not InCombatLockdown() then bar:StartMoving() end
    end)
    grip:SetScript("OnDragStop", function()
        bar:StopMovingOrSizing()
        bar:SetUserPlaced(false)
        savePosition()
        ns:Fire("ARMORYBAR_CHANGED")
    end)
    W.Tooltip(grip, "Armory Bar", "Drag to move. Lock it in /ta config → Armory Bar to hide this handle.")
end

function Bar:Build()
    if bar then return end
    bar = CreateFrame("Frame", "TrepArmoryBar", UIParent, "BackdropTemplate")
    bar:SetClampedToScreen(true)
    -- LOW, below the MEDIUM layer most floating windows use (other addons' HUDs, the
    -- bags), so they draw over the bar. Set here, before the secure slot buttons make
    -- the bar protected, and Build only runs at login (out of combat). The children
    -- inherit it; none sets its own. The flyout is its own DIALOG frame.
    bar:SetFrameStrata("LOW")
    if W.IsForever() then
        bar:SetBackdrop(W.ICON_BACKDROP)
        bar:SetBackdropColor(0, 0, 0, 0.55)
        bar:SetBackdropBorderColor(0.6, 0.5, 0.25, 0.8)
    else
        local bg = bar:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0, 0, 0, 0.55)
        ns.Skin:Apply("Panel", bar)
    end
    -- gold outline while unlocked, so it's clear the bar is in edit mode
    bar.editBorder = CreateFrame("Frame", nil, bar)
    bar.editBorder:SetPoint("TOPLEFT", -1, 1)
    bar.editBorder:SetPoint("BOTTOMRIGHT", 1, -1)
    for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" } }) do
        local t = bar.editBorder:CreateTexture(nil, "OVERLAY")
        t:SetColorTexture(1, 0.82, 0, 0.8)
        t:SetPoint(side[1]); t:SetPoint(side[2]); t:SetHeight(1)
    end
    for _, side in ipairs({ { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local t = bar.editBorder:CreateTexture(nil, "OVERLAY")
        t:SetColorTexture(1, 0.82, 0, 0.8)
        t:SetPoint(side[1]); t:SetPoint(side[2]); t:SetWidth(1)
    end
    buildGrip()
    armoryButton = createArmoryButton()
    armoryButton:SetScript("OnEnter", function(btn)
        showFlyout(btn, setEntries, "No Equipment Manager sets")
    end)
    armoryButton:SetScript("OnLeave", function()
        if not (flyout and flyout:IsShown()) then GameTooltip_Hide() end
    end)

    -- Settings button (before the sets button); can be turned off in Settings.
    settingsButton = CreateFrame("Button", "TrepArmoryBarSettings", bar)
    decorate(settingsButton)
    settingsButton.icon:SetTexture("Interface\\Icons\\INV_Misc_Gear_01")
    settingsButton:SetScript("OnClick", function() ns.UI:Toggle() end)
    settingsButton:SetScript("OnEnter", function(btn)
        barTooltip(btn, function(tt)
            tt:SetText("TrepArmory", 1, 0.82, 0)
            tt:AddLine("Open the TrepArmory window.", 1, 1, 1)
        end)
    end)
    settingsButton:SetScript("OnLeave", GameTooltip_Hide)

    -- Buttons other addons added before the bar existed.
    for _, id in ipairs(external.order) do
        if not external.buttons[id] then createExternalButton(id) end
    end
end

---------------------------------------------------------------------------
-- Settings tab (Settings → Armory Bar), in two columns like TrepGathering's
---------------------------------------------------------------------------
local COL_W = 320
local COL2 = 340

function panel:Build(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints()
    self.frame = p
    local function changed() ns:Fire("ARMORYBAR_CHANGED") end

    -- Left column: the bar and its layout
    local y = 0
    local function place(w, h, x) w:SetPoint("TOPLEFT", x or 0, y); y = y - (h or 26) end
    local function check(label, key, tip)
        local c = W.Check(p, label, function(v) opts()[key] = v and true or false; changed() end, tip)
        place(c, 26)
        return c
    end

    place(W.Header(p, "Bar"), 20)
    self.shown = check("Show the Armory Bar", "shown")
    self.locked = check("Lock the bar", "locked",
        "Locked, the drag handle and gold outline are hidden and the bar can't be moved.")
    self.settingsBtn = check("Settings button (opens TrepArmory)", "settingsButton")
    self.offhand = check("Always show the off-hand slot", "alwaysOffhand",
        "Otherwise the off-hand button is hidden while you wield a two-handed weapon.")
    self.compare = check("Show \"Equipped\" comparison tooltips", "compareTooltips",
        "When you hover an item in an Armory Bar list, also show the items you're wearing next to its tooltip.")

    y = y - 6
    place(W.Header(p, "Layout"), 22)
    self.horizontal = W.Radio(p, "Horizontal", function()
        opts().orientation = "horizontal"; changed()
    end)
    self.horizontal:SetPoint("TOPLEFT", 2, y)
    self.vertical = W.Radio(p, "Vertical", function()
        opts().orientation = "vertical"; changed()
    end)
    self.vertical:SetPoint("TOPLEFT", 130, y)
    y = y - 28

    local function slider(o)
        o.width = COL_W
        local s = W.Slider(p, o)
        place(s, 46)
        return s
    end
    self.perLine = slider({
        label = "Buttons per row", min = 0, max = Bar.PERLINE_MAX, step = 1,
        get = function() return Bar:PerLine() end,
        set = function(v) opts().perLine = v; changed() end,
        format = function(v) return v == 0 and "All" or tostring(v) end,
        tooltip = "How many buttons before the bar wraps onto a new row (a new column when it's vertical). "
            .. "All keeps every button in one line.",
    })
    self.size = slider({
        label = "Button size", min = Bar.SIZE_MIN, max = Bar.SIZE_MAX, step = 1,
        get = function() return Bar:ButtonSize() end,
        set = function(v) opts().buttonSize = v; changed() end,
        format = function(v) return v .. " px" end,
        tooltip = "The size of each button, before the bar's scale.",
    })
    self.spacing = slider({
        label = "Spacing", min = Bar.SPACING_MIN, max = Bar.SPACING_MAX, step = 1,
        get = function() return Bar:Spacing() end,
        set = function(v) opts().spacing = v; changed() end,
        format = function(v) return v .. " px" end,
        tooltip = "The gap between buttons.",
    })
    self.scale = slider({
        label = "Scale", min = Bar.SCALE_MIN, max = Bar.SCALE_MAX, step = 0.05,
        get = function() return Bar:Scale() end,
        set = function(v) opts().scale = math.floor(v * 100 + 0.5) / 100; changed() end,
        format = function(v) return ("%d%%"):format(math.floor(v * 100 + 0.5)) end,
        tooltip = "Scales the whole bar, including its lists.",
    })
    self.reset = W.Button(p, "Reset position", 120, function() opts().point = nil; changed() end)
    self.reset:SetPoint("TOPLEFT", 0, y - 2)
    self.resetLayout = W.Button(p, "Reset layout", 120, function() Bar:ResetLayout(); changed() end)
    self.resetLayout:SetPoint("LEFT", self.reset, "RIGHT", 8, 0)
    W.Tooltip(self.resetLayout, "Reset layout", "Horizontal, one row, 36 px buttons, 4 px spacing, 100% scale.")

    -- Right column: which buttons are on the bar
    local slotsHead = W.Header(p, "Buttons on the bar")
    slotsHead:SetPoint("TOPLEFT", COL2, 0)
    local always = W.Check(p, "Equipment sets (always shown)", function() end)
    always:SetPoint("TOPLEFT", COL2, -20)
    always:SetChecked(true)
    always:Disable()

    self.slotChecks = {}
    local function group(title, slots, x, gy)
        local h = W.Label(p, title, "GameFontNormalSmall")
        h:SetPoint("TOPLEFT", x, gy)
        gy = gy - 16
        for _, invSlot in ipairs(slots) do
            local c = W.Check(p, SLOT_INFO[invSlot].label, function(v)
                opts().slots[invSlot] = v and true or false
                changed()
            end)
            c:SetPoint("TOPLEFT", x, gy)
            self.slotChecks[invSlot] = c
            gy = gy - 22
        end
        return gy - 6
    end
    local gy = group("Trinkets & weapons", { 13, 14, 16, 17, 18 }, COL2, -50)
    group("Jewelry", { 2, 11, 12 }, COL2, gy)
    group("Armor", { 1, 3, 15, 5, 4, 19, 9, 10, 6, 7, 8 }, COL2 + 160, -50)

    local extHead = W.Label(p, "From other addons", "GameFontNormalSmall")
    extHead:SetPoint("TOPLEFT", COL2, -320)
    self.externalText = W.Label(p, "", "GameFontHighlightSmall")
    self.externalText:SetPoint("TOPLEFT", COL2, -336)
    self.externalText:SetWidth(COL_W - 10)

    local help = W.Label(p, "Hover a button to pick from the sets or items that fit. Clicking a slot button uses "
        .. "that item. Trinkets and armor swapped in combat go on as soon as combat ends; weapons swap right away. "
        .. "Layout changes made in combat apply when it ends.", "GameFontDisableSmall")
    help:SetPoint("TOPLEFT", COL2, -380)
    help:SetWidth(COL_W - 10)
end

function panel:Refresh()
    if not self.frame then return end
    local o = opts()
    self.shown:SetChecked(o.shown)
    self.locked:SetChecked(o.locked)
    self.offhand:SetChecked(o.alwaysOffhand)
    self.settingsBtn:SetChecked(o.settingsButton)
    self.compare:SetChecked(o.compareTooltips == true)
    local vertical = Bar:IsVertical()
    self.horizontal:SetChecked(not vertical)
    self.vertical:SetChecked(vertical)
    self.perLine.label:SetText(vertical and "Buttons per column" or "Buttons per row")
    for _, s in ipairs({ self.perLine, self.size, self.spacing, self.scale }) do s:Refresh() end
    self.reset:SetEnabled(o.point ~= nil)
    for invSlot, c in pairs(self.slotChecks) do c:SetChecked(o.slots[invSlot] and true or false) end
    local ids = Bar:ExternalIDs()
    self.externalText:SetText(#ids > 0 and table.concat(ids, ", ")
        or (W.C.muted .. "None. Addons such as TrepGathering can put a button here.|r"))
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
ns:RegisterCallback("LOGIN", function()
    Bar:Build()
    Bar:Layout()
end)
ns:RegisterCallback("ARMORYBAR_CHANGED", function()
    Bar:Layout()
    panel:Refresh()
end)
ns:RegisterCallback("SETS_CHANGED", function() Bar:UpdateIcons() end)

ns:On("PLAYER_EQUIPMENT_CHANGED", function(_, invSlot)
    Bar:UpdateIcons()
    -- A weapon change can show or hide the off-hand button.
    if invSlot == MAIN_HAND or invSlot == OFF_HAND then Bar:Layout() end
    Bar:RefreshFlyout()
end)
ns:On("BAG_UPDATE_DELAYED", function() Bar:RefreshFlyout() end)
ns:On("BAG_UPDATE_COOLDOWN", function() Bar:UpdateIcons() end)
