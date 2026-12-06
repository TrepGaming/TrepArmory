-- TrepArmory: BankPanel
-- A small panel that opens beside the bank window, listing your Equipment
-- Manager sets with Equip / To Bank / To Bags buttons. It attaches to the bank
-- window's right side, top corner, by default; the Bank tab offers 12
-- positions (each side's two corners and center), or unlock it and drag it to
-- a custom position (remembered).
--
-- It attaches to whichever bank window is showing: EllesmereUI Bags'
-- EUI_BankFrame or Blizzard's BankFrame by name, otherwise any bag addon's bank
-- window (Baganator, Bagnon...) found by looking for a large, visible top-level
-- frame with "bank" in its name. If none is found it floats on its own.

local _, ns = ...
local BankPanel = {}
ns.BankPanel = BankPanel
local W = ns.W
local C = W.C

local WIDTH = 350
local ROW_HEIGHT = 30
local MAX_VISIBLE_ROWS = 10
local GAP = 4
local HOST_FRAMES = { "EUI_BankFrame", "BankFrame" }

local panel

local function opts() return ns.db.options.bankPanel end

local function usable(f)
    return f and not (f.IsForbidden and f:IsForbidden()) and f.IsVisible and f:IsVisible()
end

-- A bag addon's bank window: a visible top-level frame named like "...Bank..."
-- (not a guild bank, not ours), big enough to be a window. Largest wins.
local function scanForBankWindow()
    local best, bestArea
    for _, f in ipairs({ UIParent:GetChildren() }) do
        if usable(f) and f ~= panel then
            local name = f.GetName and f:GetName()
            local lower = type(name) == "string" and name:lower()
            if lower and lower:find("bank", 1, true) and not lower:find("guild", 1, true)
                and not lower:find("trepar", 1, true) then
                local w, h = f:GetWidth() or 0, f:GetHeight() or 0
                if w >= 150 and h >= 100 and (not bestArea or w * h > bestArea) then
                    best, bestArea = f, w * h
                end
            end
        end
    end
    return best
end

function BankPanel:FindHost()
    for _, name in ipairs(HOST_FRAMES) do
        local f = _G[name]
        if usable(f) then return f end
    end
    return scanForBankWindow()
end

---------------------------------------------------------------------------
-- Positioning
---------------------------------------------------------------------------
-- Where the panel sits relative to the bank window. Each entry:
-- key, label, panel point, bank window point, x, y.
BankPanel.POSITIONS = {
    { "TOPLEFT",      "Top Left",      "BOTTOMLEFT",  "TOPLEFT",      0,    GAP },
    { "TOP",          "Top Center",    "BOTTOM",      "TOP",          0,    GAP },
    { "TOPRIGHT",     "Top Right",     "BOTTOMRIGHT", "TOPRIGHT",     0,    GAP },
    false,
    { "BOTTOMLEFT",   "Bottom Left",   "TOPLEFT",     "BOTTOMLEFT",   0,   -GAP },
    { "BOTTOM",       "Bottom Center", "TOP",         "BOTTOM",       0,   -GAP },
    { "BOTTOMRIGHT",  "Bottom Right",  "TOPRIGHT",    "BOTTOMRIGHT",  0,   -GAP },
    false,
    { "LEFTTOP",      "Left Top",      "TOPRIGHT",    "TOPLEFT",     -GAP,  0 },
    { "LEFT",         "Left Center",   "RIGHT",       "LEFT",        -GAP,  0 },
    { "LEFTBOTTOM",   "Left Bottom",   "BOTTOMRIGHT", "BOTTOMLEFT",  -GAP,  0 },
    false,
    { "RIGHTTOP",     "Right Top",     "TOPLEFT",     "TOPRIGHT",     GAP,  0 },
    { "RIGHT",        "Right Center",  "LEFT",        "RIGHT",        GAP,  0 },
    { "RIGHTBOTTOM",  "Right Bottom",  "BOTTOMLEFT",  "BOTTOMRIGHT",  GAP,  0 },
}
local BY_KEY = {}
for _, p in ipairs(BankPanel.POSITIONS) do if p then BY_KEY[p[1]] = p end end
function BankPanel:PositionKey()
    local side = opts().side
    return BY_KEY[side] and side or "RIGHTTOP"
end

function BankPanel:PositionLabel(key)
    return (BY_KEY[key] or BY_KEY.RIGHTTOP)[2]
end

function BankPanel:Place()
    if not panel then return end
    local o = opts()
    panel:ClearAllPoints()
    local host = self:FindHost()
    if o.custom then
        local c = o.custom
        panel:SetPoint(c[1], UIParent, c[2], c[3], c[4])
    elseif host then
        local a = BY_KEY[self:PositionKey()]
        panel:SetPoint(a[3], host, a[4], a[5], a[6])
        -- Follow the bank window if its addon moves or resizes it after opening.
        if not host.trepArmoryHooked then
            host.trepArmoryHooked = true
            host:HookScript("OnSizeChanged", function() if panel:IsShown() then BankPanel:Place() end end)
        end
    else
        panel:SetPoint("LEFT", UIParent, "CENTER", 200, 0)
    end
    if host then
        panel:SetFrameStrata(host:GetFrameStrata())
        panel:SetFrameLevel(host:GetFrameLevel() + 10)
    end
    self.hostName = host and host:GetName() or nil
    panel:SetMovable(o.unlocked)
    panel.unlockHint:SetShown(o.unlocked)
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------
local function buildRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(WIDTH - 44, ROW_HEIGHT - 2)
    W.RowBackground(row)

    row.iconFrame = W.IconSlot(CreateFrame("Frame", nil, row), 24)
    row.iconFrame:SetPoint("LEFT", 2, 0)
    row.icon = row.iconFrame.icon

    row.name = W.Label(row, "", "GameFontNormalSmall")
    row.name:SetPoint("TOPLEFT", row.iconFrame, "TOPRIGHT", 6, 0)
    row.name:SetWidth(104)
    row.name:SetWordWrap(false)
    row.counts = W.Label(row, "", "GameFontHighlightSmall")
    row.counts:SetPoint("BOTTOMLEFT", row.iconFrame, "BOTTOMRIGHT", 6, 0)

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
    panel = CreateFrame("Frame", "TrepArmoryBankPanel", UIParent, "BackdropTemplate")
    panel:SetWidth(WIDTH)
    panel:SetClampedToScreen(true)
    panel:EnableMouse(true)
    panel:RegisterForDrag("LeftButton")
    W.Window(panel)
    panel:Hide()

    panel.title = W.Label(panel, C.accent .. "TrepArmory|r", "GameFontNormal")
    panel.title:SetPoint("TOPLEFT", 14, -11)
    panel.CloseButton = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
    panel.CloseButton:SetSize(26, 26)
    panel.CloseButton:SetPoint("TOPRIGHT", -3, -3)
    panel.CloseButton:SetScript("OnClick", function() panel:Hide() end)
    ns.Skin:Apply("CloseButton", panel.CloseButton)
    panel.lock = W.LockButton(panel, function() return not opts().unlocked end, function(locked)
        opts().unlocked = not locked
        ns:Fire("BANKPANEL_CHANGED")
    end, "Bank panel")
    panel.lock:SetPoint("RIGHT", panel.CloseButton, "LEFT", -2, 0)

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
    panel.unlockHint:SetPoint("BOTTOM", 0, 9)

    panel.scroll = W.ScrollArea(panel, WIDTH - 44, ROW_HEIGHT)
    panel.scroll:SetPoint("TOPLEFT", 12, -32)
    panel.empty = W.Label(panel, "No Equipment Manager sets.", "GameFontDisableSmall")
    panel.empty:SetPoint("TOP", 0, -40)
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
    panel:SetHeight(34 + visible * ROW_HEIGHT + (opts().unlocked and 26 or 12))
    panel.lock:Refresh()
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
        -- Some bag addons build or position their bank window a little later.
        for _, delay in ipairs({ 0.5, 1.5 }) do
            C_Timer.After(delay, function()
                if ns.Bank.isOpen and panel and panel:IsShown() then BankPanel:Place() end
            end)
        end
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

---------------------------------------------------------------------------
-- Settings → Bank tab
---------------------------------------------------------------------------
local optionsPanel = {}
BankPanel.OptionsPanel = optionsPanel

function optionsPanel:Build(p)
    self.frame = p
    local changed = function() ns:Fire("BANKPANEL_CHANGED"); self:Refresh() end

    -- Left column: the panel beside the bank window
    local y = 0
    local function place(w, h, x) w:SetPoint("TOPLEFT", x or 0, y); y = y - (h or 26) end
    place(W.Header(p, "Bank panel"), 20)
    self.enabled = W.Check(p, "Show the panel when the bank opens", function(v)
        opts().enabled = v and true or false; changed()
    end, "A small panel beside your bank window with Equip, To Bank and To Bags for each set.")
    place(self.enabled, 30)

    local posLabel = W.Label(p, "Position", "GameFontHighlight")
    place(posLabel, 0, 4)
    self.position = W.Dropdown(p, 170, "Right Top", function(_, root)
        for _, pos in ipairs(BankPanel.POSITIONS) do
            if pos then
                root:CreateRadio(pos[2],
                    function(key) return opts().custom == nil and BankPanel:PositionKey() == key end,
                    function(key)
                        opts().side = key
                        opts().custom = nil   -- picking a position snaps back from a dragged one
                        changed()
                    end,
                    pos[1])
            else
                root:CreateDivider()
            end
        end
    end)
    self.position:SetPoint("LEFT", posLabel, "RIGHT", 12, 0)
    y = y - 22
    local posHint = W.Label(p, "Relative to the bank window: which side, then which end of that side.",
        "GameFontDisableSmall")
    place(posHint, 26, 4)

    self.unlock = W.Check(p, "Unlock (drag the panel anywhere)", function(v)
        opts().unlocked = v and true or false; changed()
    end, "Or use the key on the panel's title bar.")
    place(self.unlock, 30)
    self.reset = W.Button(p, "Reset position", 120, function() opts().custom = nil; changed() end)
    place(self.reset, 30)
    self.note = W.Label(p, "", "GameFontDisableSmall")
    self.note:SetWidth(310)
    place(self.note, 40)

    -- Right column: the character pane, and how moves work
    local col2 = 340
    local head = W.Header(p, "Character pane")
    head:SetPoint("TOPLEFT", col2, 0)
    self.paneButtons = W.Check(p, "To Bank / From Bank on the Equipment Manager", function(v)
        ns.db.options.paneButtons = v and true or false
        ns:Fire("CHARPANE_CHANGED")
    end, "Shown under Blizzard's Equip / Save buttons while the bank is open. They act on the set selected there.")
    self.paneButtons:SetPoint("TOPLEFT", col2, -20)
    local how = W.Header(p, "How moves work")
    how:SetPoint("TOPLEFT", col2, -64)
    local howText = W.Label(p, "To Bank moves a set's items from your bags into your character bank tabs. "
        .. "Items you're wearing always stay on: pieces shared with your current gear are left on you, and if "
        .. "you're wearing the whole set you're asked to equip another set first.\n\n"
        .. "To Bags (From Bank) brings a set's banked items back to your bags. Moves stop if the bank closes or "
        .. "combat starts.", "GameFontHighlightSmall")
    howText:SetPoint("TOPLEFT", col2, -86)
    howText:SetWidth(300)
end

function optionsPanel:Refresh()
    if not self.frame then return end
    local o = opts()
    self.enabled:SetChecked(o.enabled)
    self.position:GenerateMenu()
    self.position:SetDefaultText(o.custom and "Custom (dragged)" or BankPanel:PositionLabel(BankPanel:PositionKey()))
    self.unlock:SetChecked(o.unlocked)
    self.reset:SetEnabled(o.custom ~= nil)
    self.paneButtons:SetChecked(ns.db.options.paneButtons)
    local hostLine = BankPanel.hostName and ("Last attached to: " .. BankPanel.hostName)
        or "No bank window detected yet (open your bank)."
    if o.custom then
        self.note:SetText("Custom position (dragged). Pick a position or Reset position to attach it again.\n" .. hostLine)
    elseif o.unlocked then
        self.note:SetText("Unlocked: open your bank and drag the panel where you want it.\n" .. hostLine)
    else
        self.note:SetText(hostLine)
    end
end

ns:RegisterCallback("BANKPANEL_CHANGED", function() optionsPanel:Refresh() end)
