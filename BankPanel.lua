-- TrepArmory: BankPanel
-- A small panel that opens beside the bank window, listing your Equipment
-- Manager sets with To Bank / To Bags buttons. It attaches to the right side
-- by default; Options lets you pick any side, or unlock it and drag it to a
-- custom position (remembered).
--
-- It attaches to whichever known bank window is showing: Blizzard's BankFrame
-- or EllesmereUI Bags' EUI_BankFrame. With another bag addon it floats on its
-- own (default position, or wherever you drag it).

local _, ns = ...
local BankPanel = {}
ns.BankPanel = BankPanel
local W = ns.W

local WIDTH = 350
local ROW_HEIGHT = 30
local MAX_VISIBLE_ROWS = 10
local GAP = 4
local HOST_FRAMES = { "EUI_BankFrame", "BankFrame" }

local panel

local function opts() return ns.db.options.bankPanel end

function BankPanel:FindHost()
    for _, name in ipairs(HOST_FRAMES) do
        local f = _G[name]
        if f and f.IsShown and f:IsShown() then return f end
    end
end

---------------------------------------------------------------------------
-- Positioning
---------------------------------------------------------------------------
local ANCHORS = {   -- side = { panel point, host point, x, y }
    RIGHT  = { "TOPLEFT",     "TOPRIGHT",    GAP, 0 },
    LEFT   = { "TOPRIGHT",    "TOPLEFT",    -GAP, 0 },
    TOP    = { "BOTTOMLEFT",  "TOPLEFT",     0,  GAP },
    BOTTOM = { "TOPLEFT",     "BOTTOMLEFT",  0, -GAP },
}

function BankPanel:Place()
    if not panel then return end
    local o = opts()
    panel:ClearAllPoints()
    local host = self:FindHost()
    if o.custom then
        local c = o.custom
        panel:SetPoint(c[1], UIParent, c[2], c[3], c[4])
    elseif host then
        local a = ANCHORS[o.side] or ANCHORS.RIGHT
        panel:SetPoint(a[1], host, a[2], a[3], a[4])
    else
        panel:SetPoint("LEFT", UIParent, "CENTER", 200, 0)
    end
    if host then
        panel:SetFrameStrata(host:GetFrameStrata())
        panel:SetFrameLevel(host:GetFrameLevel() + 10)
    end
    panel:SetMovable(o.unlocked)
    panel.unlockHint:SetShown(o.unlocked)
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------
local function buildRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(WIDTH - 36, ROW_HEIGHT - 2)
    W.RowBackground(row)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(22, 22)
    row.icon:SetPoint("LEFT", 3, 0)

    row.name = W.Label(row, "", "GameFontNormalSmall")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, 1)
    row.name:SetWidth(110)
    row.name:SetWordWrap(false)
    row.counts = W.Label(row, "", "GameFontHighlightSmall")
    row.counts:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 6, -1)

    row.toBags = W.Button(row, "To Bags", 58, function() ns.Bank:Withdraw(row.setID) end)
    row.toBags:SetHeight(20)
    row.toBags:SetPoint("RIGHT", -2, 0)
    W.Tooltip(row.toBags, "To Bags", "Move this set's banked items into your bags.")
    row.toBank = W.Button(row, "To Bank", 58, function() ns.Bank:Deposit(row.setID) end)
    row.toBank:SetHeight(20)
    row.toBank:SetPoint("RIGHT", row.toBags, "LEFT", -2, 0)
    W.Tooltip(row.toBank, "To Bank", "Move this set's bagged items into your bank. Items you're wearing stay on.")
    row.equip = W.Button(row, "Equip", 48, function() ns.Sets:Equip(row.setID, "bank panel") end)
    row.equip:SetHeight(20)
    row.equip:SetPoint("RIGHT", row.toBank, "LEFT", -6, 0)
    W.Tooltip(row.equip, "Equip", "Equip this set. With the bank open, items in the bank can be equipped directly.")
    return row
end

function BankPanel:Build()
    if panel then return end
    panel = CreateFrame("Frame", "TrepArmoryBankPanel", UIParent, "BasicFrameTemplateWithInset")
    panel:SetWidth(WIDTH)
    panel:SetClampedToScreen(true)
    panel:EnableMouse(true)
    panel:RegisterForDrag("LeftButton")
    panel.TitleText:SetText("TrepArmory")
    panel:Hide()
    ns.Skin:Apply("Shell", panel)
    ns.Skin:Apply("CloseButton", panel.CloseButton)
    ns.Skin:Apply("Font", panel.TitleText)

    panel:SetScript("OnDragStart", function(f)
        if opts().unlocked then f:StartMoving() end
    end)
    panel:SetScript("OnDragStop", function(f)
        f:StopMovingOrSizing()
        if not opts().unlocked then return end
        -- Save relative to UIParent so it doesn't depend on the bank window.
        local point, _, relPoint, x, y = f:GetPoint(1)
        opts().custom = { point, relPoint, x, y }
        f:SetUserPlaced(false)
        BankPanel:Place()
        ns:Fire("BANKPANEL_CHANGED")
    end)

    panel.unlockHint = W.Label(panel, "Unlocked: drag to move", "GameFontDisableSmall")
    panel.unlockHint:SetPoint("BOTTOM", 0, 6)

    panel.scroll = W.ScrollArea(panel, WIDTH - 36, ROW_HEIGHT)
    panel.scroll:SetPoint("TOPLEFT", 10, -28)
    panel.empty = W.Label(panel, "No Equipment Manager sets.", "GameFontDisableSmall")
    panel.empty:SetPoint("TOP", 0, -36)
    panel.rows = {}
end

function BankPanel:Refresh()
    if not (panel and panel:IsShown()) then return end
    local sets = ns.Sets:GetAll()
    local busy = ns.Bank:IsBusy()
    local content = panel.scroll.content
    for i, set in ipairs(sets) do
        local row = panel.rows[i]
        if not row then
            row = buildRow(content)
            row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
            panel.rows[i] = row
        end
        row.setID = set.id
        row.icon:SetTexture(set.icon)
        row.name:SetText(set.name .. (set.isEquipped and " |cff40ff40(worn)|r" or ""))
        local c = ns.Bank:Summarize(set.id)
        row.counts:SetText(("Bags %d  ·  Bank %d"):format(c.bags, c.bank))
        row.toBank:SetEnabled(not busy and (c.bags > 0 or set.isEquipped))
        row.toBags:SetEnabled(not busy and c.bank > 0)
        row.equip:SetEnabled(not set.isEquipped)
        row:Show()
    end
    for i = #sets + 1, #panel.rows do panel.rows[i]:Hide() end

    local visible = math.max(1, math.min(#sets, MAX_VISIBLE_ROWS))
    content:SetHeight(math.max(1, #sets * ROW_HEIGHT))
    panel.scroll:SetHeight(visible * ROW_HEIGHT)
    panel:SetHeight(28 + visible * ROW_HEIGHT + (opts().unlocked and 24 or 10))
    panel.empty:SetShown(#sets == 0)
end

function BankPanel:Show()
    if not opts().enabled then return end
    self:Build()
    panel:Show()
    self:Place()
    self:Refresh()
end

function BankPanel:Hide()
    if panel then panel:Hide() end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
ns:RegisterCallback("BANK_STATE_CHANGED", function()
    if ns.Bank.isOpen then
        -- Bag addons show their own bank window in response to the same event,
        -- so wait a moment before looking for the window to attach to.
        C_Timer.After(0.1, function()
            if ns.Bank.isOpen then BankPanel:Show() end
        end)
        C_Timer.After(0.6, function()
            if ns.Bank.isOpen and panel and panel:IsShown() then BankPanel:Place() end
        end)
    else
        BankPanel:Hide()
    end
end)

ns:RegisterCallback("BANKPANEL_CHANGED", function()
    if not ns.Bank.isOpen then return end
    if opts().enabled then BankPanel:Show() else BankPanel:Hide() end
end)

for _, msg in ipairs({ "SETS_CHANGED", "BANK_JOB_CHANGED" }) do
    ns:RegisterCallback(msg, function() BankPanel:Refresh() end)
end
