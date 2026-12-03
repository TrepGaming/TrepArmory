-- TrepArmory: Widgets
-- Small factories shared by the main window and the bank panel. Each one hands
-- its widget to ns.Skin, which leaves it alone on the default theme.

local _, ns = ...
local W = {}
ns.W = W
local Skin = ns.Skin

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
        GameTooltip:SetText(title)
        if body then GameTooltip:AddLine(body, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    widget:SetScript("OnLeave", GameTooltip_Hide)
end

function W.Check(parent, label, onClick)
    local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    c:SetSize(24, 24)
    c.Text:SetText(label)
    c.Text:SetFontObject("GameFontHighlightSmall")
    c:SetScript("OnClick", function(self) onClick(self:GetChecked()) end)
    Skin:Apply("Checkbox", c)
    Skin:Apply("Font", c.Text)
    -- Keep a clear gap between box and label (the template's offset is ~1px,
    -- which runs the text into EllesmereUI's flat checkbox).
    c.Text:ClearAllPoints()
    c.Text:SetPoint("LEFT", c, "RIGHT", 6, 0)
    c.Text:SetJustifyH("LEFT")
    -- clicking the label toggles too
    c:SetHitRectInsets(0, -(tonumber(c.Text:GetStringWidth()) or 0) - 6, 0, 0)
    return c
end

function W.Label(parent, text, font)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontNormal")
    fs:SetText(text or "")
    fs:SetJustifyH("LEFT")
    Skin:Apply("Font", fs)
    return fs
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

function W.RowBackground(row)
    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(1, 1, 1, 0.04)
    return bg
end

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
