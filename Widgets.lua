-- TrepArmory: Widgets
-- Small factories shared by the main window, the bank panel and the Armory Bar.
--
-- Two looks, the same as TrepGathering's:
--   * WoW Forever (the default when EllesmereUI isn't loaded): the game's own
--     dialog, tooltip and button art, gold on dark stone.
--   * EllesmereUI: its public skinning API, through ns.Skin. Each widget made
--     here is handed to ns.Skin, which does nothing on the WoW Forever look.
-- The look is chosen at load (General settings), so the Forever backdrops are
-- only set when EllesmereUI's look isn't wanted.

local _, ns = ...
local W = {}
ns.W = W
local Skin = ns.Skin

W.C = {
    accent = "|cffffd100",
    muted = "|cff9d9d9d",
    good = "|cff40ff40",
    warn = "|cffff8040",
    bad = "|cffff3333",
}

W.WINDOW_BACKDROP = {
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 24,
    insets = { left = 6, right = 6, top = 6, bottom = 6 },
}
W.INSET_BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = false, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}
W.ICON_BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = false, edgeSize = 10,
    insets = { left = 2, right = 2, top = 2, bottom = 2 },
}
W.ICON_BORDER = { 0.8, 0.65, 0.25 }   -- gold edge of an icon slot on the Forever look

local function forever() return not Skin:Wanted() end
W.IsForever = forever

---------------------------------------------------------------------------
-- Containers
---------------------------------------------------------------------------
-- A main window (create it with the "BackdropTemplate" template).
function W.Window(frame)
    if forever() then
        frame:SetBackdrop(W.WINDOW_BACKDROP)
        frame:SetBackdropColor(1, 1, 1, 1)
        frame:SetBackdropBorderColor(1, 1, 1, 1)
    else
        Skin:Apply("Shell", frame)
    end
end

-- A sunken box for lists and cards.
function W.Inset(parent)
    local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    if forever() then
        f:SetBackdrop(W.INSET_BACKDROP)
        f:SetBackdropColor(0, 0, 0, 0.55)
        f:SetBackdropBorderColor(0.6, 0.5, 0.25, 0.8)
    else
        Skin:Apply("Panel", f, { inset = true })
    end
    return f
end

-- Title in gold at the top of a page, with an optional grey hint line under it.
function W.PageTitle(page, text, hint)
    local t = W.Label(page, W.C.accent .. text .. "|r", "GameFontNormalLarge")
    t:SetPoint("TOPLEFT", 0, -2)
    local h
    if hint then
        h = W.Label(page, hint, "GameFontDisableSmall")
        h:SetPoint("TOPLEFT", 0, -26)
        h:SetWidth(640)
    end
    return t, h
end

-- Section heading inside a settings column.
function W.Header(parent, text)
    return W.Label(parent, W.C.accent .. text .. "|r", "GameFontNormal")
end

---------------------------------------------------------------------------
-- Text
---------------------------------------------------------------------------
function W.Label(parent, text, font)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontNormal")
    fs:SetText(text or "")
    fs:SetJustifyH("LEFT")
    Skin:Apply("Font", fs)
    return fs
end

---------------------------------------------------------------------------
-- Controls
---------------------------------------------------------------------------
function W.Button(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width or 80, 22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    Skin:Apply("Button", b)
    Skin:Apply("StateButtonLabel", b)
    return b
end

function W.Tooltip(widget, title, body)
    widget:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title, 1, 1, 1)
        if body then GameTooltip:AddLine(body, nil, nil, nil, true) end
        GameTooltip:Show()
    end)
    widget:SetScript("OnLeave", GameTooltip_Hide)
end

-- Checkbox with its label. tooltip (optional) explains the setting on hover.
function W.Check(parent, label, onClick, tooltip)
    local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    c:SetSize(24, 24)
    c.Text:SetText(label)
    c.Text:SetFontObject("GameFontHighlight")
    c:SetScript("OnClick", function(self) onClick(self:GetChecked()) end)
    Skin:Apply("Checkbox", c)
    Skin:Apply("Font", c.Text)
    -- Keep a clear gap between box and label (the template's offset is ~1px,
    -- which runs the text into EllesmereUI's flat checkbox).
    c.Text:ClearAllPoints()
    c.Text:SetPoint("LEFT", c, "RIGHT", 4, 0)
    c.Text:SetJustifyH("LEFT")
    -- clicking the label toggles too
    c:SetHitRectInsets(0, -(tonumber(c.Text:GetStringWidth()) or 0) - 6, 0, 0)
    if tooltip then W.Tooltip(c, label, tooltip) end
    return c
end

-- Radio button with its label. Group them yourself (set the others unchecked).
function W.Radio(parent, label, onClick)
    local r = CreateFrame("CheckButton", nil, parent, "UIRadioButtonTemplate")
    r:SetSize(20, 20)
    r.label = W.Label(r, label, "GameFontHighlight")
    r.label:SetPoint("LEFT", r, "RIGHT", 4, 0)
    r:SetHitRectInsets(0, -(tonumber(r.label:GetStringWidth()) or 0) - 6, 0, 0)
    r:SetScript("OnClick", function(self) onClick(self) end)
    Skin:Apply("Checkbox", r)
    return r
end

function W.EditBox(parent, width, onCommit)
    local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    e:SetSize(width, 20)
    e:SetAutoFocus(false)
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEditFocusLost", function(self) if onCommit then onCommit(self:GetText()) end end)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    Skin:Apply("EditBox", e)
    return e
end

function W.Dropdown(parent, width, defaultText, generator)
    local d = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
    d:SetWidth(width)
    d:SetDefaultText(defaultText)
    d:SetupMenu(generator)
    Skin:Apply("Dropdown", d)
    return d
end

local function round(v, step)
    return math.floor(v / step + 0.5) * step
end

-- A number setting with fine and coarse control, in TrepGathering's stepper style:
--   Label ........................ [-] value [+]
--   [============ slider ==============]
-- -/+ move one step (Shift: five steps), the slider drags across the whole
-- range, and the mouse wheel over the slider steps too. opts:
--   label, width, min, max, step, get() -> number, set(number), format(number) -> text, tooltip
function W.Slider(parent, opts)
    local width = opts.width or 300
    local step = opts.step or 1
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, 42)

    f.label = W.Label(f, opts.label, "GameFontHighlight")
    f.label:SetPoint("TOPLEFT", 0, -3)
    f.plus = W.Button(f, "+", 22)
    f.plus:SetHeight(20)
    f.plus:SetPoint("TOPRIGHT", 0, 0)
    f.value = W.Label(f, "", "GameFontNormal")
    f.value:SetJustifyH("CENTER")
    f.value:SetWidth(56)
    f.value:SetPoint("RIGHT", f.plus, "LEFT", -2, 0)
    f.minus = W.Button(f, "-", 22)
    f.minus:SetHeight(20)
    f.minus:SetPoint("RIGHT", f.value, "LEFT", -2, 0)

    local s = CreateFrame("Slider", nil, f)
    s:SetOrientation("HORIZONTAL")
    s:SetHeight(14)
    s:SetPoint("BOTTOMLEFT", 0, 2)
    s:SetPoint("BOTTOMRIGHT", 0, 2)
    s:SetMinMaxValues(opts.min, opts.max)
    s:SetValueStep(step)
    s:SetObeyStepOnDrag(true)
    s:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
    local thumb = s:GetThumbTexture()
    thumb:SetSize(8, 14)
    thumb:SetVertexColor(1, 0.82, 0, 0.9)
    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT", 0, 0)
    track:SetPoint("RIGHT", 0, 0)
    track:SetHeight(4)
    track:SetColorTexture(1, 1, 1, 0.15)
    f.slider = s

    local updating = false
    local function apply(v)
        v = math.max(opts.min, math.min(opts.max, round(v, step)))
        if math.abs(v - opts.get()) > step / 1000 then opts.set(v) end
        f:Refresh()
    end
    s:SetScript("OnValueChanged", function(_, v)
        if not updating then apply(v) end
    end)
    s:EnableMouseWheel(true)
    s:SetScript("OnMouseWheel", function(_, delta) apply(opts.get() + delta * step) end)
    local function nudge(dir)
        return function() apply(opts.get() + dir * step * (IsShiftKeyDown() and 5 or 1)) end
    end
    f.minus:SetScript("OnClick", nudge(-1))
    f.plus:SetScript("OnClick", nudge(1))

    function f:Refresh()
        local v = opts.get()
        updating = true
        s:SetValue(v)
        updating = false
        f.value:SetText(opts.format and opts.format(v) or tostring(v))
    end
    function f:SetEnabled(on)
        f.minus:SetEnabled(on); f.plus:SetEnabled(on); s:SetEnabled(on)
        f:SetAlpha(on and 1 or 0.5)
    end
    if opts.tooltip then
        W.Tooltip(s, opts.label, opts.tooltip .. "\n\nDrag, use the mouse wheel, or click - / + (Shift: bigger steps).")
    end
    f:SetScript("OnShow", f.Refresh)
    return f
end

-- A tab button. On the EllesmereUI look tabs are plain buttons: Blizzard's
-- UIPanelButtonTemplate repaints its red art on every enable/show/mouse-up,
-- which would undo EllesmereUI's tab skin.
function W.Tab(parent, text, onClick)
    local tab
    if Skin:Wanted() then
        tab = CreateFrame("Button", nil, parent)
        tab:SetNormalFontObject("GameFontNormalSmall")
        tab:SetHighlightFontObject("GameFontHighlightSmall")
        tab:SetDisabledFontObject("GameFontHighlightSmall")
        tab:SetText(text)
        Skin:Apply("Tab", tab)
    else
        tab = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        tab:SetText(text)
    end
    local fs = tab:GetFontString()
    local textWidth = fs and tonumber(fs:GetStringWidth()) or 0
    tab:SetSize(math.max(96, textWidth + 28), 22)
    tab:SetScript("OnClick", onClick)
    return tab
end

-- Square icon in a slot with an even border (gold on the Forever look). Works on
-- secure buttons too: only regions and a mouse-transparent child frame are added.
-- Sets b.icon; W.SetIconBorder colors the edge.
function W.IconSlot(b, size)
    if size then b:SetSize(size, size) end
    local inset
    if forever() then
        local slot = CreateFrame("Frame", nil, b, "BackdropTemplate")
        slot:SetAllPoints()
        slot:SetBackdrop(W.ICON_BACKDROP)
        slot:SetBackdropColor(0, 0, 0, 0.75)
        slot:SetBackdropBorderColor(W.ICON_BORDER[1], W.ICON_BORDER[2], W.ICON_BORDER[3], 1)
        slot:SetFrameLevel(math.max(0, (tonumber(b:GetFrameLevel()) or 1) - 1))
        slot:EnableMouse(false)
        b.slot = slot
        inset = 3
    else
        b.border = b:CreateTexture(nil, "BACKGROUND")
        b.border:SetAllPoints()
        b.border:SetColorTexture(0.15, 0.15, 0.15, 1)
        inset = 1
    end
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", inset, -inset)
    b.icon:SetPoint("BOTTOMRIGHT", -inset, inset)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(b.icon)
    hl:SetColorTexture(1, 1, 1, 0.18)
    Skin:Apply("SquareIcon", b.icon, b)
    return b
end

-- Color an icon slot's edge (item quality, say). No color = the default edge.
function W.SetIconBorder(b, r, g, bl)
    if b.slot then
        if not r then r, g, bl = W.ICON_BORDER[1], W.ICON_BORDER[2], W.ICON_BORDER[3] end
        b.slot:SetBackdropBorderColor(r, g, bl, 1)
    elseif b.border then
        if not r then r, g, bl = 0.15, 0.15, 0.15 end
        b.border:SetColorTexture(r, g, bl, 1)
    end
end

-- A small key toggle for a title bar: full color while locked, faded while unlocked.
-- get() -> locked?; set(locked).
function W.LockButton(parent, get, set, what)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(18, 18)
    local t = b:CreateTexture(nil, "ARTWORK")
    t:SetAllPoints()
    t:SetTexture("Interface\\Icons\\INV_Misc_Key_03")
    t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    function b:Refresh()
        local locked = get()
        t:SetDesaturated(not locked)
        t:SetAlpha(locked and 1 or 0.55)
    end
    local function tip(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        local locked = get()
        GameTooltip:SetText(what .. (locked and " locked" or " unlocked"), 1, 1, 1)
        GameTooltip:AddLine(locked and "Click to unlock it, so you can drag it." or "Drag to move it. Click to lock it in place.",
            nil, nil, nil, true)
        GameTooltip:Show()
    end
    b:SetScript("OnClick", function(self)
        set(not get())
        self:Refresh()
        if self:IsMouseOver() then tip(self) end
    end)
    b:SetScript("OnEnter", tip)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:SetScript("OnShow", b.Refresh)
    return b
end

---------------------------------------------------------------------------
-- Lists
---------------------------------------------------------------------------
function W.ScrollArea(parent, width, height)
    local sf = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    sf:SetSize(width, height)
    local content = CreateFrame("Frame", nil, sf)
    content:SetSize(width, 1)
    sf:SetScrollChild(content)
    sf.content = content
    Skin:Apply("ScrollBar", sf.ScrollBar)
    return sf
end

-- Row background and hover, as in TrepGathering's lists.
function W.RowBackground(row)
    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(1, 1, 1, 0.04)
    return bg
end

-- Selected / hover textures for a clickable list row.
function W.SelectableRow(b)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.07)
    b.sel = b:CreateTexture(nil, "BACKGROUND")
    b.sel:SetAllPoints()
    b.sel:SetColorTexture(1, 0.82, 0, 0.15)
    b.sel:Hide()
end

---------------------------------------------------------------------------
-- Popups
---------------------------------------------------------------------------
function W.Confirm(text, callback)
    StaticPopup_ShowGenericConfirmation(text, callback)
end

StaticPopupDialogs.TREPARMORY_ALERT = {
    text = "%s", button1 = OKAY, timeout = 0, whileDead = true, hideOnEscape = true, showAlert = true,
}

-- A one-button message box.
function W.Alert(text)
    StaticPopup_Show("TREPARMORY_ALERT", text)
end
