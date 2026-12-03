-- TrepArmory: UI
-- One window with three panels (Sets & Bars, Rules, Options), plus two small
-- buttons added under Blizzard's Equipment Manager on the character pane.

local _, ns = ...
local UI = {}
ns.UI = UI

local WIDTH, HEIGHT = 660, 500
local ROW_HEIGHT = 46

local frame, tabs = nil, {}

---------------------------------------------------------------------------
-- Small widget helpers
---------------------------------------------------------------------------
local function Button(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width or 80, 22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

local function Check(parent, label, onClick)
    local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    c:SetSize(24, 24)
    c.Text:SetText(label)
    c.Text:SetFontObject("GameFontHighlightSmall")
    c:SetScript("OnClick", function(self) onClick(self:GetChecked()) end)
    return c
end

local function Label(parent, text, font)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontNormal")
    fs:SetText(text or "")
    fs:SetJustifyH("LEFT")
    return fs
end

local function EditBox(parent, width, onCommit)
    local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    e:SetSize(width, 20)
    e:SetAutoFocus(false)
    local function commit(self)
        self:ClearFocus()
        onCommit(self:GetText())
    end
    e:SetScript("OnEnterPressed", commit)
    e:SetScript("OnEditFocusLost", function(self) onCommit(self:GetText()) end)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    return e
end

local function ScrollArea(parent, width, height)
    local sf = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    sf:SetSize(width, height)
    local content = CreateFrame("Frame", nil, sf)
    content:SetSize(width, 1)
    sf:SetScrollChild(content)
    sf.content = content
    return sf
end

local function formatDate(t)
    return t and date("%b %d %H:%M", t) or "?"
end

---------------------------------------------------------------------------
-- Sets & Bars panel
---------------------------------------------------------------------------
local setsPanel = {}

local function buildSetRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(WIDTH - 60, ROW_HEIGHT)

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetColorTexture(1, 1, 1, 0.04)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(36, 36)
    row.icon:SetPoint("LEFT", 4, 0)

    row.name = Label(row, "", "GameFontNormal")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, -2)

    row.status = Label(row, "", "GameFontHighlightSmall")
    row.status:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 8, 2)

    row.clear = Button(row, "Clear", 50, function() ns.Sets:ClearBars(row.setID) end)
    row.clear:SetPoint("TOPRIGHT", -4, -2)
    row.load = Button(row, "Load", 50, function() ns.Sets:LoadBars(row.setID) end)
    row.load:SetPoint("RIGHT", row.clear, "LEFT", -2, 0)
    row.save = Button(row, "Save Bars", 76, function() ns.Sets:SaveBars(row.setID) end)
    row.save:SetPoint("RIGHT", row.load, "LEFT", -2, 0)
    row.equip = Button(row, "Equip", 56, function() ns.Sets:Equip(row.setID, "manual") end)
    row.equip:SetPoint("RIGHT", row.save, "LEFT", -8, 0)

    row.auto = Check(row, "Load bars when equipped", function(checked)
        ns.Sets:SetLoadBars(row.setID, checked)
    end)
    row.auto:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -150, -2)

    return row
end

function setsPanel:Build(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints()
    self.frame = p

    local intro = Label(p, "Action bars saved here follow the set: equip it from the character pane, "
        .. "/equipset, a bar button or a rule, and its bars load too.", "GameFontHighlightSmall")
    intro:SetPoint("TOPLEFT", 12, -8)
    intro:SetWidth(WIDTH - 40)

    self.scroll = ScrollArea(p, WIDTH - 50, HEIGHT - 110)
    self.scroll:SetPoint("TOPLEFT", 10, -36)

    self.empty = Label(p, "No Equipment Manager sets yet.\n\nOpen your character pane (C), choose the "
        .. "Equipment Manager tab, and create a set. It will show up here.", "GameFontDisable")
    self.empty:SetPoint("CENTER")
    self.empty:SetJustifyH("CENTER")

    self.rows = {}
end

function setsPanel:Refresh()
    if not self.frame then return end
    local sets = ns.Sets:GetAll()
    local content = self.scroll.content
    for i, set in ipairs(sets) do
        local row = self.rows[i]
        if not row then
            row = buildSetRow(content)
            row:SetPoint("TOPLEFT", 0, -(i - 1) * (ROW_HEIGHT + 4))
            self.rows[i] = row
        end
        row.setID = set.id
        row.icon:SetTexture(set.icon)
        local suffix = set.isEquipped and "  |cff40ff40(equipped)|r" or ""
        if set.numLost and set.numLost > 0 then
            suffix = suffix .. ("  |cffff4040%d missing|r"):format(set.numLost)
        end
        row.name:SetText(set.name .. suffix)

        local link = ns.char.links[set.id]
        if link and link.bars then
            row.status:SetText(("Bars: %d slots, saved %s"):format(
                ns.Bars:CountFilled(link.bars), formatDate(link.bars.savedAt)))
            row.load:Enable()
            row.clear:Enable()
            row.auto:Enable()
        else
            row.status:SetText("|cff888888No bars saved|r")
            row.load:Disable()
            row.clear:Disable()
            row.auto:Disable()
        end
        row.auto:SetChecked(not link or link.loadBars ~= false)
        row:Show()
    end
    for i = #sets + 1, #self.rows do self.rows[i]:Hide() end
    content:SetHeight(math.max(1, #sets * (ROW_HEIGHT + 4)))
    self.empty:SetShown(#sets == 0)
end

---------------------------------------------------------------------------
-- Rules panel
---------------------------------------------------------------------------
local rulesPanel = { selectedID = nil }

local function setDropdownSetup(dropdown)
    dropdown:SetupMenu(function(_, root)
        local sets = ns.Sets:GetAll()
        if #sets == 0 then
            root:CreateTitle("No Equipment Manager sets")
        end
        for _, set in ipairs(sets) do
            root:CreateRadio(set.name,
                function(id) return rulesPanel:Selected() and rulesPanel:Selected().setID == id end,
                function(id) local r = rulesPanel:Selected(); if r then ns.Rules:SetSet(r, id) end end,
                set.id)
        end
    end)
end

local STATE_CHOICES = { { "any", "—" }, { "yes", "Yes" }, { "no", "No" } }

function rulesPanel:Selected()
    return self.selectedID and ns.Rules:Get(self.selectedID)
end

function rulesPanel:Build(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints()
    self.frame = p

    -- Left: rule list
    local listLabel = Label(p, "Rules (first match wins)", "GameFontNormalSmall")
    listLabel:SetPoint("TOPLEFT", 12, -8)

    self.listScroll = ScrollArea(p, 180, HEIGHT - 150)
    self.listScroll:SetPoint("TOPLEFT", 10, -26)
    self.listButtons = {}

    local new = Button(p, "New", 60, function()
        local rule = ns.Rules:Create()
        self.selectedID = rule.id
        self:Refresh()
    end)
    new:SetPoint("BOTTOMLEFT", 10, 34)
    local up = Button(p, "Up", 44, function() if self.selectedID then ns.Rules:Move(self.selectedID, -1) end end)
    up:SetPoint("LEFT", new, "RIGHT", 2, 0)
    local down = Button(p, "Down", 50, function() if self.selectedID then ns.Rules:Move(self.selectedID, 1) end end)
    down:SetPoint("LEFT", up, "RIGHT", 2, 0)
    local del = Button(p, "Delete", 60, function()
        if self.selectedID then
            ns.Rules:Delete(self.selectedID)
            self.selectedID = nil
            self:Refresh()
        end
    end)
    del:SetPoint("TOPLEFT", new, "BOTTOMLEFT", 0, -2)

    -- Right: editor
    local ed = CreateFrame("Frame", nil, p)
    ed:SetPoint("TOPLEFT", 220, -8)
    ed:SetPoint("BOTTOMRIGHT", -12, 8)
    self.editor = ed

    local nameLabel = Label(ed, "Name", "GameFontNormalSmall")
    nameLabel:SetPoint("TOPLEFT", 0, -4)
    self.nameBox = EditBox(ed, 220, function(text)
        local r = self:Selected()
        if r and text ~= "" and text ~= r.name then
            r.name = text
            ns:Fire("RULES_CHANGED")
        end
    end)
    self.nameBox:SetPoint("LEFT", nameLabel, "RIGHT", 14, 0)

    self.enabled = Check(ed, "Enabled", function(checked)
        local r = self:Selected()
        if r then
            r.enabled = checked
            ns:Fire("RULES_CHANGED")
            ns.Rules:RequestEvaluate()
        end
    end)
    self.enabled:SetPoint("LEFT", self.nameBox, "RIGHT", 10, 0)

    local setLabel = Label(ed, "Equip set", "GameFontNormalSmall")
    setLabel:SetPoint("TOPLEFT", nameLabel, "BOTTOMLEFT", 0, -18)
    self.setDropdown = CreateFrame("DropdownButton", nil, ed, "WowStyle1DropdownTemplate")
    self.setDropdown:SetWidth(200)
    self.setDropdown:SetDefaultText("Choose a set")
    self.setDropdown:SetPoint("LEFT", setLabel, "RIGHT", 10, 0)
    setDropdownSetup(self.setDropdown)

    self.matchText = Label(ed, "", "GameFontHighlightSmall")
    self.matchText:SetPoint("LEFT", self.setDropdown, "RIGHT", 10, 0)

    local condLabel = Label(ed, "Conditions — all set to Yes/No must hold", "GameFontNormalSmall")
    condLabel:SetPoint("TOPLEFT", setLabel, "BOTTOMLEFT", 0, -20)

    self.condRows = {}
    local y = -4
    for _, def in ipairs(ns.Conditions:All()) do
        local row = CreateFrame("Frame", nil, ed)
        row:SetSize(420, 24)
        row:SetPoint("TOPLEFT", condLabel, "BOTTOMLEFT", 0, y)
        y = y - 25
        row.def = def

        row.label = Label(row, def.label, "GameFontHighlightSmall")
        row.label:SetPoint("LEFT", 0, 0)
        row.label:SetWidth(130)

        row.state = CreateFrame("DropdownButton", nil, row, "WowStyle1DropdownTemplate")
        row.state:SetWidth(70)
        row.state:SetPoint("LEFT", 132, 0)
        row.state:SetupMenu(function(_, root)
            for _, choice in ipairs(STATE_CHOICES) do
                root:CreateRadio(choice[2],
                    function(value) return self:ConditionState(def.key) == value end,
                    function(value) self:SetConditionState(def.key, value) end,
                    choice[1])
            end
        end)

        if def.argType then
            row.arg = EditBox(row, def.argType == "lua" and 200 or 140, function(text)
                local r = self:Selected()
                local cond = r and ns.Rules:GetCondition(r, def.key)
                if cond and cond.arg ~= text then
                    cond.arg = text
                    if def.argType == "lua" and text ~= "" then
                        local fn, err = ns.Conditions:Compile(text)
                        if not fn then ns:Print("Lua test doesn't compile: %s", tostring(err)) end
                    end
                    ns:Fire("RULES_CHANGED")
                    ns.Rules:RequestEvaluate()
                end
            end)
            row.arg:SetPoint("LEFT", row.state, "RIGHT", 10, 0)
            if def.argHint then
                row.arg:SetScript("OnEnter", function(box)
                    GameTooltip:SetOwner(box, "ANCHOR_RIGHT")
                    GameTooltip:SetText(def.label)
                    GameTooltip:AddLine(def.argHint, 1, 1, 1, true)
                    GameTooltip:Show()
                end)
                row.arg:SetScript("OnLeave", GameTooltip_Hide)
            end
        end
        table.insert(self.condRows, row)
    end

    self.none = Label(p, "Select a rule on the left, or click New.", "GameFontDisable")
    self.none:SetPoint("CENTER", ed, "CENTER")
end

function rulesPanel:ConditionState(key)
    local r = self:Selected()
    local cond = r and ns.Rules:GetCondition(r, key)
    if not cond then return "any" end
    return cond.negate and "no" or "yes"
end

function rulesPanel:SetConditionState(key, value)
    local r = self:Selected()
    if not r then return end
    if value == "any" then
        ns.Rules:SetCondition(r, key, nil)
    else
        local old = ns.Rules:GetCondition(r, key)
        ns.Rules:SetCondition(r, key, { negate = (value == "no"), arg = old and old.arg or nil })
    end
end

function rulesPanel:Refresh()
    if not self.frame then return end
    local rules = ns.Rules:All()

    -- list
    local content = self.listScroll.content
    for i, rule in ipairs(rules) do
        local b = self.listButtons[i]
        if not b then
            b = CreateFrame("Button", nil, content)
            b:SetSize(176, 20)
            b:SetPoint("TOPLEFT", 0, -(i - 1) * 21)
            b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
            b.sel = b:CreateTexture(nil, "BACKGROUND")
            b.sel:SetAllPoints()
            b.sel:SetColorTexture(0.3, 0.6, 1, 0.25)
            b.text = Label(b, "", "GameFontHighlightSmall")
            b.text:SetPoint("LEFT", 4, 0)
            b.text:SetWidth(170)
            b:SetScript("OnClick", function(btn)
                self.selectedID = btn.ruleID
                self:Refresh()
            end)
            self.listButtons[i] = b
        end
        b.ruleID = rule.id
        local active = ns.Rules.state.activeRuleID == rule.id
        local color = not rule.enabled and "|cff777777" or (active and "|cff40ff40" or "|cffffffff")
        b.text:SetText(("%s%d. %s|r"):format(color, i, rule.name))
        b.sel:SetShown(rule.id == self.selectedID)
        b:Show()
    end
    for i = #rules + 1, #self.listButtons do self.listButtons[i]:Hide() end
    content:SetHeight(math.max(1, #rules * 21))

    -- editor
    local r = self:Selected()
    self.editor:SetShown(r ~= nil)
    self.none:SetShown(r == nil)
    if not r then return end

    if not self.nameBox:HasFocus() then self.nameBox:SetText(r.name) end
    self.enabled:SetChecked(r.enabled)
    self.setDropdown:GenerateMenu()

    for _, row in ipairs(self.condRows) do
        row.state:GenerateMenu()
        local cond = ns.Rules:GetCondition(r, row.def.key)
        if row.arg then
            if not row.arg:HasFocus() then row.arg:SetText(cond and cond.arg or "") end
            if cond then row.arg:Enable() else row.arg:Disable() end
            row.arg:SetAlpha(cond and 1 or 0.4)
        end
    end
    self:RefreshMatch()
end

function rulesPanel:RefreshMatch()
    local r = self:Selected()
    if not (r and self.matchText) then return end
    local text
    if not ns.Sets:Resolve(r.setID, r.setName) then
        text = "|cffff8040no set chosen|r"
    elseif #r.conditions == 0 then
        text = "|cff888888no conditions|r"
    elseif ns.Rules:Matches(r) then
        text = "|cff40ff40conditions true now|r"
    else
        text = "|cff888888conditions false now|r"
    end
    self.matchText:SetText(text)
end

---------------------------------------------------------------------------
-- Options panel
---------------------------------------------------------------------------
local optionsPanel = {}

local OPTIONS = {
    { "rulesEnabled", "Run automatic rules",
      "Equip sets automatically when a rule's conditions become true." },
    { "restorePrevious", "Go back to the previous set when no rule matches",
      "When the last matching rule stops matching, re-equip the set you wore before rules took over." },
    { "snapshotOnSave", "Saving a set in the Equipment Manager also saves my bars to it",
      "Clicking Save (or creating a set) on the character pane captures your current action bars too." },
    { "clearEmptySlots", "Loading bars empties slots that were empty when saved",
      "Turn off to only add actions, never remove them." },
    { "useHighestRank", "Use the highest rank I know of saved spells",
      "If you've trained a higher rank since saving, place that rank." },
    { "announce", "Print a chat message when TrepArmory swaps gear or bars", nil },
}

function optionsPanel:Build(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints()
    self.frame = p
    self.checks = {}
    local y = -12
    for _, opt in ipairs(OPTIONS) do
        local key, label, desc = opt[1], opt[2], opt[3]
        local c = Check(p, label, function(checked)
            ns.db.options[key] = checked and true or false
            if key == "rulesEnabled" then ns.Rules:RequestEvaluate() end
            ns:Fire("OPTIONS_CHANGED")
        end)
        c.Text:SetFontObject("GameFontHighlight")
        c:SetPoint("TOPLEFT", 14, y)
        if desc then
            local d = Label(p, desc, "GameFontDisableSmall")
            d:SetPoint("TOPLEFT", c, "BOTTOMLEFT", 26, 2)
            d:SetWidth(WIDTH - 80)
            y = y - 46
        else
            y = y - 32
        end
        self.checks[key] = c
    end
    local ver = Label(p, "TrepArmory " .. tostring(ns.version) .. "  •  /ta help for commands", "GameFontDisableSmall")
    ver:SetPoint("BOTTOMLEFT", 14, 12)
end

function optionsPanel:Refresh()
    if not self.frame then return end
    for key, c in pairs(self.checks) do c:SetChecked(ns.db.options[key]) end
end

---------------------------------------------------------------------------
-- Main window
---------------------------------------------------------------------------
local PANELS = {
    { "Sets & Bars", setsPanel },
    { "Rules", rulesPanel },
    { "Options", optionsPanel },
}

function UI:ShowPanel(index)
    for i, entry in ipairs(PANELS) do
        local shown = (i == index)
        entry[2].frame:SetShown(shown)
        if shown then
            tabs[i]:Disable()
            entry[2]:Refresh()
        else
            tabs[i]:Enable()
        end
    end
    self.current = index
end

function UI:Build()
    if frame then return end
    frame = CreateFrame("Frame", "TrepArmoryFrame", UIParent, "BasicFrameTemplateWithInset")
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("HIGH")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame.TitleText:SetText("TrepArmory")
    frame:Hide()
    table.insert(UISpecialFrames, "TrepArmoryFrame")

    local body = CreateFrame("Frame", nil, frame)
    body:SetPoint("TOPLEFT", 4, -56)
    body:SetPoint("BOTTOMRIGHT", -4, 4)

    for i, entry in ipairs(PANELS) do
        local tab = Button(frame, entry[1], 110, function() UI:ShowPanel(i) end)
        tab:SetPoint("TOPLEFT", 12 + (i - 1) * 114, -28)
        tabs[i] = tab
        entry[2]:Build(body)
    end

    frame:SetScript("OnShow", function() UI:ShowPanel(UI.current or 1) end)

    -- Keep the live "conditions true now" readout current while visible.
    local elapsed = 0
    frame:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed > 0.5 then
            elapsed = 0
            if UI.current == 2 then rulesPanel:RefreshMatch() end
        end
    end)
end

function UI:Toggle()
    self:Build()
    frame:SetShown(not frame:IsShown())
end

function UI:Refresh()
    if frame and frame:IsShown() and self.current then
        PANELS[self.current][2]:Refresh()
    end
end

for _, msg in ipairs({ "SETS_CHANGED", "RULES_CHANGED", "RULE_STATE_CHANGED", "OPTIONS_CHANGED" }) do
    ns:RegisterCallback(msg, function() UI:Refresh() end)
end

---------------------------------------------------------------------------
-- Character pane: "Save Bars" / "Load Bars" under Blizzard's Equip / Save.
-- They act on whichever set is selected in the Equipment Manager list.
---------------------------------------------------------------------------
local function selectedPaneSet()
    local pane = PaperDollFrame and PaperDollFrame.EquipmentManagerPane
    return pane and pane.selectedSetID
end

local function addPaneButtons()
    local pane = PaperDollFrame and PaperDollFrame.EquipmentManagerPane
    if not pane or pane.TrepArmorySave then return end

    local save = Button(pane, "Save Bars", 99, function()
        local id = selectedPaneSet()
        if id then ns.Sets:SaveBars(id) else ns:Print("Select a set in the list first.") end
    end)
    save:SetHeight(20)
    save:SetPoint("BOTTOM", pane, "BOTTOM", 50, 1)
    local load = Button(pane, "Load Bars", 99, function()
        local id = selectedPaneSet()
        if id then ns.Sets:LoadBars(id) else ns:Print("Select a set in the list first.") end
    end)
    load:SetHeight(20)
    load:SetPoint("BOTTOM", pane, "BOTTOM", -50, 1)

    for _, b in ipairs({ save, load }) do
        b:SetScript("OnEnter", function(btn)
            GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
            GameTooltip:SetText("TrepArmory")
            GameTooltip:AddLine("Acts on the set selected above. /ta for rules and options.", 1, 1, 1, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", GameTooltip_Hide)
    end

    pane:HookScript("OnUpdate", function()
        local id = selectedPaneSet()
        save:SetEnabled(id ~= nil)
        load:SetEnabled(id ~= nil and ns.Sets:HasBars(id))
    end)
    pane.TrepArmorySave, pane.TrepArmoryLoad = save, load
end

ns:RegisterCallback("LOGIN", function()
    if PaperDollFrame then
        local ok, err = pcall(addPaneButtons)
        if not ok then ns:Debug("Couldn't add character pane buttons: %s", tostring(err)) end
    end
end)

-- Addon compartment (the addon list button by the minimap).
function TrepArmory_OnCompartmentClick()
    UI:Toggle()
end
