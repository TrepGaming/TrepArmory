-- TrepArmory: Armory Bar
-- A small always-on bar. The first button (always present) pops out your
-- Equipment Manager sets on hover; click one to equip it. Each other button is
-- an equipment slot (trinkets and weapons by default; any slot can be added in
-- Options): it shows what's equipped there, clicking it uses the item (like
-- /use 13), and hovering pops out the other items in your bags that fit, click
-- one to equip it. The off-hand button only shows while your main hand isn't a
-- two-hander, unless "always show off-hand" is on.
--
-- Unlocked, the bar gets a grip on its left edge to drag it by; locked, the
-- grip disappears. The bar can be scaled. Slot buttons are secure (so clicking
-- can use items), which means the bar's layout only changes out of combat.

local _, ns = ...
local Bar = {}
ns.ArmoryBar = Bar
local W = ns.W

local BUTTON = 36
local GAP = 4
local PAD = 4
local GRIP_WIDTH = 14
local FLYOUT_ROW = 28
local FLYOUT_WIDTH = 230
local DEFAULT_ICON = "Interface\\Icons\\INV_Chest_Plate16"

-- Display order on the bar, and labels for Options.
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
local slotButtons = {}   -- [invSlot] = button

local function opts() return ns.db.options.armoryBar end

---------------------------------------------------------------------------
-- Items for a slot, and equipping one
---------------------------------------------------------------------------

-- Candidates and equipping live in ns.Gear (ItemSets.lua), shared with rules.
function Bar:GetCandidates(invSlot) return ns.Gear:Candidates(invSlot) end
function Bar:Equip(entry, invSlot) ns.Gear:EquipEntry(entry, invSlot) end

---------------------------------------------------------------------------
-- Flyout (shared by all bar buttons)
---------------------------------------------------------------------------
local function flyoutUp()
    local _, y = bar:GetCenter()
    return y and y < (UIParent:GetHeight() / 2)
end

local function hideFlyout()
    if flyout then flyout:Hide(); flyout.owner = nil end
    GameTooltip_Hide()
end

-- Tooltips go beside the list, never over it: to its right, or to its left
-- when there isn't room on the right. Item comparisons show like a bag tooltip.
local function placeTooltip(anchorRow, fill)
    GameTooltip:SetOwner(flyout, "ANCHOR_NONE")
    GameTooltip:ClearAllPoints()
    local right = flyout:GetRight() or 0
    local roomRight = right * flyout:GetEffectiveScale() + 320 < UIParent:GetWidth() * UIParent:GetEffectiveScale()
    local vPoint = flyoutUp() and "BOTTOM" or "TOP"
    if roomRight then
        GameTooltip:SetPoint(vPoint .. "LEFT", anchorRow or flyout, vPoint .. "RIGHT", anchorRow and (PAD + 4) or 4, 0)
    else
        GameTooltip:SetPoint(vPoint .. "RIGHT", anchorRow or flyout, vPoint .. "LEFT", anchorRow and -(PAD + 4) or -4, 0)
    end
    fill(GameTooltip)
    GameTooltip:Show()
    if GameTooltip_ShowCompareItem then pcall(GameTooltip_ShowCompareItem, GameTooltip) end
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
    flyout = CreateFrame("Frame", "TrepArmoryBarFlyout", UIParent)
    flyout:SetFrameStrata("DIALOG")
    flyout:SetClampedToScreen(true)
    flyout:EnableMouse(true)
    flyout.bg = flyout:CreateTexture(nil, "BACKGROUND")
    flyout.bg:SetAllPoints()
    flyout.bg:SetColorTexture(0, 0, 0, 0.85)
    flyout.empty = W.Label(flyout, "", "GameFontDisableSmall")
    flyout.empty:SetPoint("CENTER")
    flyout.buttons = {}
    flyout:Hide()
    ns.Skin:Apply("Panel", flyout)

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
    local up = flyoutUp()
    for i, e in ipairs(entries) do
        local b = flyoutRow(i)
        b.icon:SetTexture(e.icon or 134400)   -- 134400 = question mark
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
        -- first entry sits next to the bar; the list grows away from it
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
    if up then
        flyout:SetPoint("BOTTOMLEFT", owner, "TOPLEFT", 0, GAP)
    else
        flyout:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -GAP)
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
        showFlyout(flyout.owner, flyout.getEntries, flyout.emptyText)
    end
end

---------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------
local function decorate(b)
    b:SetSize(BUTTON, BUTTON)
    b.border = b:CreateTexture(nil, "BACKGROUND")
    b.border:SetAllPoints()
    b.border:SetColorTexture(0.15, 0.15, 0.15, 1)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 1, -1)
    b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(b.icon)
    hl:SetColorTexture(1, 1, 1, 0.2)
    ns.Skin:Apply("SquareIcon", b.icon, b)
end

local function createArmoryButton()
    local b = CreateFrame("Button", "TrepArmoryBarSets", bar)
    decorate(b)
    b:SetScript("OnClick", function() ns.UI:Open(1) end)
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
    if c then b.border:SetColorTexture(c.r, c.g, c.b, 1) else b.border:SetColorTexture(0.15, 0.15, 0.15, 1) end
    local start, duration, enable = GetInventoryItemCooldown("player", invSlot)
    pcall(function()
        if enable and enable ~= 0 and duration and duration > 0 then
            b.cooldown:SetCooldown(start, duration)
        else
            b.cooldown:Clear()
        end
    end)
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

local function doLayout()
    local o = opts()
    bar:SetScale(o.scale or 1)
    bar:ClearAllPoints()
    local p = o.point
    if p then
        bar:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        bar:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end

    local visible = Bar:VisibleSlots()
    local shown = {}
    local x = PAD
    settingsButton:SetShown(o.settingsButton)
    if o.settingsButton then
        settingsButton:ClearAllPoints()
        settingsButton:SetPoint("LEFT", bar, "LEFT", x, 0)
        x = x + BUTTON + GAP
    end
    armoryButton:ClearAllPoints()
    armoryButton:SetPoint("LEFT", bar, "LEFT", x, 0)
    x = x + BUTTON + GAP
    for _, invSlot in ipairs(visible) do
        local b = slotButtons[invSlot] or createSlotButton(invSlot)
        slotButtons[invSlot] = b
        b:ClearAllPoints()
        b:SetPoint("LEFT", bar, "LEFT", x, 0)
        b:Show()
        shown[invSlot] = true
        x = x + BUTTON + GAP
    end
    for invSlot, b in pairs(slotButtons) do
        if not shown[invSlot] then b:Hide() end
    end
    bar:SetSize(x - GAP + PAD, BUTTON + PAD * 2)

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
    grip:SetSize(GRIP_WIDTH, BUTTON + PAD * 2)
    grip:SetPoint("RIGHT", bar, "LEFT", -2, 0)
    grip:EnableMouse(true)
    grip:RegisterForDrag("LeftButton")
    local bg = grip:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.1, 0.1, 0.1, 0.9)
    grip.hl = grip:CreateTexture(nil, "HIGHLIGHT")
    grip.hl:SetAllPoints()
    grip.hl:SetColorTexture(1, 0.82, 0, 0.25)
    -- six dots, two columns of three: the usual "drag me" handle
    for col = 0, 1 do
        for row = -1, 1 do
            local dot = grip:CreateTexture(nil, "ARTWORK")
            dot:SetSize(3, 3)
            dot:SetColorTexture(0.85, 0.85, 0.85, 1)
            dot:SetPoint("CENTER", grip, "CENTER", (col == 0 and -2.5 or 2.5), row * 6)
        end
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
    W.Tooltip(grip, "Armory Bar", "Drag to move. Lock it in /ta → Armory Bar to hide this handle.")
end

function Bar:Build()
    if bar then return end
    bar = CreateFrame("Frame", "TrepArmoryBar", UIParent)
    bar:SetClampedToScreen(true)
    bar:SetFrameStrata("MEDIUM")
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.55)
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
    ns.Skin:Apply("Panel", bar)
    buildGrip()
    armoryButton = createArmoryButton()
    armoryButton:SetScript("OnEnter", function(btn)
        showFlyout(btn, setEntries, "No Equipment Manager sets")
    end)
    armoryButton:SetScript("OnLeave", function()
        if not (flyout and flyout:IsShown()) then GameTooltip_Hide() end
    end)

    -- Settings button (left of the sets button); can be turned off in the Armory Bar tab.
    settingsButton = CreateFrame("Button", "TrepArmoryBarSettings", bar)
    decorate(settingsButton)
    settingsButton.icon:SetTexture("Interface\\Icons\\INV_Misc_Gear_01")
    settingsButton:SetScript("OnClick", function() ns.UI:Toggle() end)
    W.Tooltip(settingsButton, "TrepArmory", "Open the TrepArmory window.")
end

---------------------------------------------------------------------------
-- Options tab
---------------------------------------------------------------------------
local panel = {}
Bar.OptionsPanel = panel
local SCALES = { 0.6, 0.75, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2 }

function panel:Build(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints()
    self.frame = p
    local changed = function() ns:Fire("ARMORYBAR_CHANGED") end

    local head = W.Label(p, "Armory Bar", "GameFontNormal")
    head:SetPoint("TOPLEFT", 14, -10)

    self.shown = W.Check(p, "Show the Armory Bar", function(v) opts().shown = v and true or false; changed() end)
    self.shown:SetPoint("TOPLEFT", 14, -32)
    self.locked = W.Check(p, "Lock the bar (hides the drag handle)", function(v)
        opts().locked = v and true or false; changed()
    end)
    self.locked:SetPoint("TOPLEFT", 14, -58)

    local scaleLabel = W.Label(p, "Scale", "GameFontHighlightSmall")
    scaleLabel:SetPoint("TOPLEFT", 20, -120)
    self.scale = W.Dropdown(p, 100, "100%", function(_, root)
        for _, sc in ipairs(SCALES) do
            root:CreateRadio(("%d%%"):format(sc * 100),
                function(v) return math.abs((opts().scale or 1) - v) < 0.001 end,
                function(v) opts().scale = v; changed() end,
                sc)
        end
    end)
    self.scale:SetPoint("LEFT", scaleLabel, "RIGHT", 12, 0)

    self.settingsBtn = W.Check(p, "Settings button (opens TrepArmory)", function(v)
        opts().settingsButton = v and true or false; changed()
    end)
    self.settingsBtn:SetPoint("TOPLEFT", 14, -84)
    self.offhand = W.Check(p, "Always show the off-hand slot", function(v)
        opts().alwaysOffhand = v and true or false; changed()
    end)
    self.offhand:SetPoint("TOPLEFT", 14, -150)
    local offNote = W.Label(p, "Otherwise it's hidden while you wield a two-handed weapon.", "GameFontDisableSmall")
    offNote:SetPoint("TOPLEFT", self.offhand.Text, "BOTTOMLEFT", 0, -3)
    offNote:SetWidth(270)

    self.reset = W.Button(p, "Reset position", 110, function() opts().point = nil; changed() end)
    self.reset:SetPoint("TOPLEFT", 20, -204)

    local help = W.Label(p, "Hover a button to pick from the sets or items that fit. Clicking a slot "
        .. "button uses that item (an on-use trinket, say). Trinkets and armor swapped in combat go on "
        .. "as soon as combat ends; weapons swap right away.", "GameFontDisableSmall")
    help:SetPoint("TOPLEFT", 20, -240)
    help:SetWidth(290)

    -- Right: which buttons are on the bar, grouped
    local col = 350
    local slotsHead = W.Label(p, "Buttons on the bar", "GameFontNormal")
    slotsHead:SetPoint("TOPLEFT", col, -10)
    local always = W.Check(p, "Equipment sets (always shown)", function() end)
    always:SetPoint("TOPLEFT", col, -32)
    always:SetChecked(true)
    always:Disable()

    self.slotChecks = {}
    local function group(title, slots, x, y)
        local h = W.Label(p, title, "GameFontNormalSmall")
        h:SetPoint("TOPLEFT", x, y)
        y = y - 18
        for _, invSlot in ipairs(slots) do
            local c = W.Check(p, SLOT_INFO[invSlot].label, function(v)
                opts().slots[invSlot] = v and true or false
                changed()
            end)
            c:SetPoint("TOPLEFT", x, y)
            self.slotChecks[invSlot] = c
            y = y - 23
        end
        return y - 8
    end
    local y = group("Trinkets & weapons", { 13, 14, 16, 17, 18 }, col, -64)
    group("Jewelry", { 2, 11, 12 }, col, y)
    group("Armor", { 1, 3, 15, 5, 4, 19, 9, 10, 6, 7, 8 }, col + 165, -64)
end

function panel:Refresh()
    if not self.frame then return end
    local o = opts()
    self.shown:SetChecked(o.shown)
    self.locked:SetChecked(o.locked)
    self.offhand:SetChecked(o.alwaysOffhand)
    self.settingsBtn:SetChecked(o.settingsButton)
    self.scale:GenerateMenu()
    self.reset:SetEnabled(o.point ~= nil)
    for invSlot, c in pairs(self.slotChecks) do c:SetChecked(o.slots[invSlot] and true or false) end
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
