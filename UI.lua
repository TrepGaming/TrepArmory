-- TrepArmory: UI
-- One window with four tabs: Sets (equip + bank moves), Rules (automation),
-- Action Bars (saved layouts), Options. Plus To Bank / From Bank buttons under
-- Blizzard's Equipment Manager on the character pane while the bank is open.
-- The bank-side panel lives in BankPanel.lua.

local _, ns = ...
local UI = {}
ns.UI = UI

local WIDTH, HEIGHT = 680, 520
local ROW_HEIGHT = 46

local frame, tabs = nil, {}

local W = ns.W
local Button, Tooltip, Check, Label, EditBox = W.Button, W.Tooltip, W.Check, W.Label, W.EditBox
local Dropdown, ScrollArea, RowBackground, Confirm = W.Dropdown, W.ScrollArea, W.RowBackground, W.Confirm

local function formatDate(t)
    return t and date("%b %d %H:%M", t) or "?"
end

---------------------------------------------------------------------------
-- Sets panel: equip, and move items to/from the bank
---------------------------------------------------------------------------
local setsPanel = {}

local function buildSetRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(WIDTH - 60, ROW_HEIGHT)
    RowBackground(row)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(36, 36)
    row.icon:SetPoint("LEFT", 4, 0)

    row.name = Label(row, "", "GameFontNormal")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, -2)

    row.status = Label(row, "", "GameFontHighlightSmall")
    row.status:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 8, 2)

    row.fromBank = Button(row, "From Bank", 84, function() ns.Bank:Withdraw(row.setID) end)
    row.fromBank:SetPoint("RIGHT", -6, 0)
    Tooltip(row.fromBank, "From Bank", "Move this set's items from your bank into your bags. The bank must be open.")
    row.toBank = Button(row, "To Bank", 76, function() ns.Bank:Deposit(row.setID) end)
    row.toBank:SetPoint("RIGHT", row.fromBank, "LEFT", -2, 0)
    Tooltip(row.toBank, "To Bank",
        "Move this set's items from your bags into your bank. Items you're wearing stay on. The bank must be open.")
    row.equip = Button(row, "Equip", 60, function() ns.Sets:Equip(row.setID, "manual") end)
    row.equip:SetPoint("RIGHT", row.toBank, "LEFT", -10, 0)
    return row
end

function setsPanel:Build(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints()
    self.frame = p

    self.intro = Label(p, "", "GameFontHighlightSmall")
    self.intro:SetPoint("TOPLEFT", 12, -8)
    self.intro:SetWidth(WIDTH - 40)

    self.scroll = ScrollArea(p, WIDTH - 50, HEIGHT - 110)
    self.scroll:SetPoint("TOPLEFT", 10, -30)

    self.empty = Label(p, "No Equipment Manager sets yet.\n\nOpen your character pane (C), choose the "
        .. "Equipment Manager tab, and create a set. It will show up here.", "GameFontDisable")
    self.empty:SetPoint("CENTER")
    self.empty:SetJustifyH("CENTER")
    self.rows = {}
end

function setsPanel:Refresh()
    if not self.frame then return end
    local bankOpen = ns.Bank.isOpen and not ns.Bank:IsBusy()
    self.intro:SetText(ns.Bank.isOpen
        and "|cff40ff40Bank open|r: To Bank and From Bank move a set's items."
        or "Open your bank to move a set's items with To Bank and From Bank.")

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
        row.name:SetText(set.name .. (set.isEquipped and "  |cff40ff40(equipped)|r" or ""))

        local c = ns.Bank:Summarize(set.id)
        local parts = { ("Worn %d"):format(c.worn), ("Bags %d"):format(c.bags), ("Bank %d"):format(c.bank) }
        if c.missing > 0 then table.insert(parts, ("|cffff4040Missing %d|r"):format(c.missing)) end
        row.status:SetText(table.concat(parts, "  ·  "))

        -- Enabled for a worn set too, so clicking explains why it won't move.
        row.toBank:SetEnabled(bankOpen and (c.bags > 0 or set.isEquipped))
        row.fromBank:SetEnabled(bankOpen and c.bank > 0)
        row:Show()
    end
    for i = #sets + 1, #self.rows do self.rows[i]:Hide() end
    content:SetHeight(math.max(1, #sets * (ROW_HEIGHT + 4)))
    self.empty:SetShown(#sets == 0)
end

---------------------------------------------------------------------------
-- Rules panel
-- Left: the rule list (first match wins), with up/down arrows on each row and
-- New / Delete underneath. Right: an editor working on a copy of the rule;
-- nothing changes until Save.
---------------------------------------------------------------------------
local rulesPanel = { selectedID = nil, draft = nil, dirty = false }
UI.rulesPanel = rulesPanel
local MAX_CONDITIONS = 9
local LIST_ROW = 22

function rulesPanel:MarkDirty()
    self.dirty = true
    self:RefreshEditor()
end

-- Run fn now, or after confirming that unsaved edits may be thrown away.
function rulesPanel:LeaveDraft(fn)
    if self.draft and self.dirty then
        Confirm(("Discard unsaved changes to '%s'?"):format(self.draft.name or "this rule"), function()
            self.dirty = false
            fn()
        end)
    else
        fn()
    end
end

function rulesPanel:Open(rule)
    self.draft = rule and ns.Rules:Copy(rule) or ns.Rules:NewDraft()
    self.selectedID = rule and rule.id or nil
    self.dirty = rule == nil   -- a new rule isn't kept until it's saved
    self:Refresh()
end

function rulesPanel:Save()
    local d = self.draft
    if not d then return end
    if not ns.Sets:Resolve(d.setID, d.setName) then
        ns.W.Alert("Choose the set this rule should equip before saving.")
        return
    end
    local rule = ns.Rules:Save(d)
    self.dirty = false
    self:Open(rule)
    ns:Print("Saved rule '%s'.", rule.name)
end

---- condition rows -------------------------------------------------------
local function conditionTypeMenu(row)
    return function(_, root)
        local function add(menu, key)
            local def = ns.Conditions:Get(key)
            menu:CreateRadio(def.label,
                function(k) return row.cond and row.cond.key == k end,
                function(k)
                    if row.cond.key ~= k then
                        row.cond.key, row.cond.negate, row.cond.arg, row.cond.argName = k, false, nil, nil
                        rulesPanel:MarkDirty()
                    end
                end,
                key)
        end
        for _, entry in ipairs(ns.Conditions.MENU) do
            if type(entry) == "table" then
                local sub = root:CreateButton(entry[1])
                for _, key in ipairs(entry[2]) do add(sub, key) end
            else
                add(root, entry)
            end
        end
    end
end

local function buildConditionRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(420, 26)

    row.kind = Dropdown(row, 140, "Choose condition…", conditionTypeMenu(row))
    row.kind:SetPoint("LEFT", 0, 0)
    row.kind:SetSelectionTranslator(function(selection) return ns.Conditions:Title(selection.data) end)

    row.test = Dropdown(row, 140, "—", function(_, root)
        local def = row.cond and ns.Conditions:Get(row.cond.key)
        if not def then return end
        for _, choice in ipairs({ { false, def.ifText }, { true, def.ifNotText } }) do
            root:CreateRadio(choice[2],
                function(neg) return row.cond.negate == neg end,
                function(neg) row.cond.negate = neg; rulesPanel:MarkDirty() end,
                choice[1])
        end
    end)
    row.test:SetPoint("LEFT", row.kind, "RIGHT", 6, 0)

    row.choice = Dropdown(row, 104, "Choose…", function(_, root)
        local def = row.cond and ns.Conditions:Get(row.cond.key)
        if not (def and def.choices) then return end
        local choices = def.choices()
        if #choices == 0 then root:CreateTitle("None available") end
        for _, c in ipairs(choices) do
            root:CreateRadio(c.text,
                function(value) return tonumber(row.cond.arg) == value end,
                function(value) row.cond.arg, row.cond.argName = value, c.text; rulesPanel:MarkDirty() end,
                c.value)
        end
    end)
    row.choice:SetPoint("LEFT", row.test, "RIGHT", 6, 0)

    row.text = EditBox(row, 98, function(text)
        if row.cond and (row.cond.arg or "") ~= text then
            row.cond.arg = text
            if row.cond.key == "lua" and text ~= "" then
                local fn, err = ns.Conditions:Compile(text)
                if not fn then ns:Print("Lua test doesn't compile: %s", tostring(err)) end
            end
            rulesPanel:MarkDirty()
        end
    end)
    row.text:SetPoint("LEFT", row.test, "RIGHT", 12, 0)

    row.remove = CreateFrame("Button", nil, row, "UIPanelCloseButtonNoScripts")
    row.remove:SetSize(22, 22)
    row.remove:SetPoint("RIGHT", 0, 0)
    row.remove:SetScript("OnClick", function()
        local list = rulesPanel.draft.conditions
        for i, c in ipairs(list) do
            if c == row.cond then table.remove(list, i); break end
        end
        rulesPanel:MarkDirty()
    end)
    Tooltip(row.remove, "Remove this condition")
    ns.Skin:Apply("CloseButton", row.remove)
    return row
end

local function updateConditionRow(row, cond)
    row.cond = cond
    local def = cond.key and ns.Conditions:Get(cond.key)
    row.kind:GenerateMenu()
    row.test:SetShown(def ~= nil)
    if def then row.test:GenerateMenu() end
    local argType = def and def.argType
    row.choice:SetShown(argType == "choice")
    if argType == "choice" then
        row.choice:SetDefaultText(cond.argName or "Choose…")   -- a saved form you no longer know still shows
        row.choice:GenerateMenu()
    end
    row.text:SetShown(argType == "text" or argType == "lua")
    if row.text:IsShown() then
        if not row.text:HasFocus() then row.text:SetText(cond.arg or "") end
        if def.argHint then Tooltip(row.text, def.label, def.argHint) end
    end
    row:Show()
end

---- list rows ------------------------------------------------------------
local function arrowButton(parent, dir, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(14, 11)
    local atlas = dir == "up" and "minimal-scrollbar-arrow-top" or "minimal-scrollbar-arrow-bottom"
    b:SetNormalAtlas(atlas)
    b:SetHighlightAtlas(atlas .. "-over")
    b:SetPushedAtlas(atlas .. "-down")
    b:SetScript("OnClick", onClick)
    Tooltip(b, dir == "up" and "Move up (checked earlier)" or "Move down (checked later)")
    return b
end

local function buildListRow(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(184, LIST_ROW - 1)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.08)
    b.sel = b:CreateTexture(nil, "BACKGROUND")
    b.sel:SetAllPoints()
    b.sel:SetColorTexture(0.3, 0.6, 1, 0.25)
    b.text = Label(b, "", "GameFontHighlightSmall")
    b.text:SetPoint("LEFT", 6, 0)
    b.text:SetPoint("RIGHT", -36, 0)
    b.text:SetWordWrap(false)
    b.down = arrowButton(b, "down", function()
        ns.Rules:Move(b.ruleID, 1)
    end)
    b.down:SetPoint("RIGHT", -4, 0)
    b.up = arrowButton(b, "up", function()
        ns.Rules:Move(b.ruleID, -1)
    end)
    b.up:SetPoint("RIGHT", b.down, "LEFT", -2, 0)
    b:SetScript("OnClick", function()
        if b.ruleID == rulesPanel.selectedID and not b.isNew then return end
        rulesPanel:LeaveDraft(function() rulesPanel:Open(b.ruleID and ns.Rules:Get(b.ruleID)) end)
    end)
    return b
end

---- build ----------------------------------------------------------------
function rulesPanel:Build(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints()
    self.frame = p

    local listLabel = Label(p, "Rules (first match wins)", "GameFontNormalSmall")
    listLabel:SetPoint("TOPLEFT", 12, -8)
    self.listScroll = ScrollArea(p, 186, HEIGHT - 140)
    self.listScroll:SetPoint("TOPLEFT", 10, -26)
    self.listRows = {}

    local new = Button(p, "New", 80, function()
        self:LeaveDraft(function() self:Open(nil) end)
    end)
    new:SetPoint("BOTTOMLEFT", 10, 10)
    local del = Button(p, "Delete", 80, function()
        local rule = self.selectedID and ns.Rules:Get(self.selectedID)
        if rule then
            Confirm(("Delete rule '%s'?"):format(rule.name), function()
                ns.Rules:Delete(rule.id)
                self.draft, self.selectedID, self.dirty = nil, nil, false
                self:Refresh()
            end)
        elseif self.draft then   -- an unsaved new rule: just drop it
            self.draft, self.dirty = nil, false
            self:Refresh()
        end
    end)
    del:SetPoint("LEFT", new, "RIGHT", 6, 0)
    self.deleteButton = del

    -- Editor
    local ed = CreateFrame("Frame", nil, p)
    ed:SetPoint("TOPLEFT", 222, -8)
    ed:SetPoint("BOTTOMRIGHT", -12, 8)
    self.editor = ed

    local nameLabel = Label(ed, "Name", "GameFontNormalSmall")
    nameLabel:SetPoint("TOPLEFT", 0, -4)
    self.nameBox = EditBox(ed, 220, function(text)
        if self.draft and text ~= "" and text ~= self.draft.name then
            self.draft.name = text
            self:MarkDirty()
        end
    end)
    self.nameBox:SetPoint("LEFT", nameLabel, "RIGHT", 14, 0)
    self.nameBox:SetScript("OnTextChanged", function(box, userInput)
        if userInput and self.draft then self.draft.name = box:GetText(); self.dirty = true; self:RefreshSaveState() end
    end)

    self.enabled = Check(ed, "Enabled", function(checked)
        if self.draft then self.draft.enabled = checked and true or false; self:MarkDirty() end
    end)
    self.enabled:SetPoint("LEFT", self.nameBox, "RIGHT", 10, 0)

    local setLabel = Label(ed, "Equip set", "GameFontNormalSmall")
    setLabel:SetPoint("TOPLEFT", nameLabel, "BOTTOMLEFT", 0, -18)
    self.setDropdown = Dropdown(ed, 200, "Choose a set", function(_, root)
        local sets = ns.Sets:GetAll()
        if #sets == 0 then root:CreateTitle("No Equipment Manager sets") end
        for _, set in ipairs(sets) do
            root:CreateRadio(set.name,
                function(id) return self.draft and self.draft.setID == id end,
                function(id)
                    self.draft.setID, self.draft.setName = id, ns.Sets:GetName(id)
                    self:MarkDirty()
                end,
                set.id)
        end
    end)
    self.setDropdown:SetPoint("LEFT", setLabel, "RIGHT", 10, 0)

    self.matchText = Label(ed, "", "GameFontHighlightSmall")
    self.matchText:SetPoint("LEFT", self.setDropdown, "RIGHT", 10, 0)

    local condLabel = Label(ed, "Conditions (all must be true)", "GameFontNormalSmall")
    condLabel:SetPoint("TOPLEFT", setLabel, "BOTTOMLEFT", 0, -20)
    self.condLabel = condLabel

    self.condRows = {}
    for i = 1, MAX_CONDITIONS do
        local row = buildConditionRow(ed)
        row:SetPoint("TOPLEFT", condLabel, "BOTTOMLEFT", 0, -6 - (i - 1) * 28)
        row:Hide()
        self.condRows[i] = row
    end

    self.addCond = Button(ed, "+ Add condition", 130, function()
        table.insert(self.draft.conditions, { negate = false })
        self:MarkDirty()
    end)

    self.saveButton = Button(ed, "Save", 90, function() self:Save() end)
    self.saveButton:SetPoint("BOTTOMRIGHT", 0, 2)
    self.revertButton = Button(ed, "Revert", 80, function()
        self.dirty = false
        local rule = self.selectedID and ns.Rules:Get(self.selectedID)
        if rule then self:Open(rule) else self.draft = nil; self:Refresh() end
    end)
    self.revertButton:SetPoint("RIGHT", self.saveButton, "LEFT", -6, 0)
    self.saveState = Label(ed, "", "GameFontHighlightSmall")
    self.saveState:SetPoint("RIGHT", self.revertButton, "LEFT", -10, 0)

    self.none = Label(p, "Select a rule on the left, or click New.", "GameFontDisable")
    self.none:SetPoint("CENTER", ed, "CENTER")
end

---- refresh --------------------------------------------------------------
function rulesPanel:RefreshList()
    local rules = ns.Rules:All()
    local entries = {}
    for i, rule in ipairs(rules) do entries[i] = { rule = rule, index = i } end
    if self.draft and not self.draft.id then table.insert(entries, { new = true }) end

    local content = self.listScroll.content
    for i, e in ipairs(entries) do
        local b = self.listRows[i]
        if not b then
            b = buildListRow(content)
            b:SetPoint("TOPLEFT", 0, -(i - 1) * LIST_ROW)
            self.listRows[i] = b
        end
        b.isNew = e.new
        if e.new then
            b.ruleID = nil
            b.text:SetText("|cffffd100" .. (self.draft.name or "New rule") .. " (unsaved)|r")
            b.sel:Show()
            b.up:Hide(); b.down:Hide()
        else
            local rule = e.rule
            b.ruleID = rule.id
            local active = ns.Rules.state.activeRuleID == rule.id
            local color = not rule.enabled and "|cff777777" or (active and "|cff40ff40" or "|cffffffff")
            b.text:SetText(("%s%d. %s|r"):format(color, e.index, rule.name))
            b.sel:SetShown(rule.id == self.selectedID)
            b.up:SetShown(e.index > 1)
            b.down:SetShown(e.index < #rules)
        end
        b:Show()
    end
    for i = #entries + 1, #self.listRows do self.listRows[i]:Hide() end
    content:SetHeight(math.max(1, #entries * LIST_ROW))
end

function rulesPanel:RefreshSaveState()
    self.saveButton:SetEnabled(self.dirty)
    self.revertButton:SetEnabled(self.dirty)
    self.saveState:SetText(self.dirty and "|cffff9933Unsaved changes|r" or "|cff888888Saved|r")
    self:RefreshList()
end

function rulesPanel:RefreshEditor()
    local d = self.draft
    self.editor:SetShown(d ~= nil)
    self.none:SetShown(d == nil)
    self.deleteButton:SetEnabled(d ~= nil)
    if not d then return end

    if not self.nameBox:HasFocus() then self.nameBox:SetText(d.name or "") end
    self.enabled:SetChecked(d.enabled)
    self.setDropdown:GenerateMenu()

    local n = math.min(#d.conditions, MAX_CONDITIONS)
    for i, row in ipairs(self.condRows) do
        if i <= n then updateConditionRow(row, d.conditions[i]) else row:Hide() end
    end
    self.addCond:ClearAllPoints()
    self.addCond:SetPoint("TOPLEFT", self.condLabel, "BOTTOMLEFT", 0, -10 - n * 28)
    self.addCond:SetShown(n < MAX_CONDITIONS)

    self:RefreshSaveState()
    self:RefreshMatch()
end

function rulesPanel:Refresh()
    if not self.frame then return end
    -- The saved rule may have been deleted elsewhere.
    if self.draft and self.draft.id and not ns.Rules:Get(self.draft.id) then
        self.draft, self.selectedID, self.dirty = nil, nil, false
    end
    self:RefreshList()
    self:RefreshEditor()
end

function rulesPanel:RefreshMatch()
    local d = self.draft
    if not (d and self.matchText) then return end
    local complete = #d.conditions > 0
    for _, c in ipairs(d.conditions) do
        local def = c.key and ns.Conditions:Get(c.key)
        if not def or (def.argType and (c.arg == nil or c.arg == "")) then complete = false end
    end
    local text
    if not ns.Sets:Resolve(d.setID, d.setName) then
        text = "|cffff8040no set chosen|r"
    elseif #d.conditions == 0 then
        text = "|cff888888add a condition|r"
    elseif not complete then
        text = "|cff888888finish the conditions|r"
    elseif ns.Rules:Matches(d) then
        text = "|cff40ff40true right now|r"
    else
        text = "|cff888888false right now|r"
    end
    self.matchText:SetText(text)
end

---------------------------------------------------------------------------
-- Action Bars panel: saved layouts, each with optional auto-load
---------------------------------------------------------------------------
local barsPanel = {}

local function buildLayoutRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(WIDTH - 60, ROW_HEIGHT + 8)
    RowBackground(row)

    row.name = EditBox(row, 170, function(text) ns.Bars:Rename(row.layoutID, text) end)
    row.name:SetPoint("TOPLEFT", 10, -4)
    Tooltip(row.name, "Layout name", "Click to rename.")

    row.status = Label(row, "", "GameFontHighlightSmall")
    row.status:SetPoint("LEFT", row.name, "RIGHT", 10, 0)

    row.delete = Button(row, "Delete", 60, function()
        local layout = ns.Bars:Get(row.layoutID)
        if layout then
            Confirm(("Delete bar layout '%s'?"):format(layout.name), function() ns.Bars:Delete(row.layoutID) end)
        end
    end)
    row.delete:SetPoint("TOPRIGHT", -6, -3)
    row.update = Button(row, "Update", 64, function() ns.Bars:Update(row.layoutID) end)
    row.update:SetPoint("RIGHT", row.delete, "LEFT", -2, 0)
    Tooltip(row.update, "Update", "Overwrite this layout with your current action bars.")
    row.load = Button(row, "Load", 56, function() ns.Bars:LoadLayout(row.layoutID) end)
    row.load:SetPoint("RIGHT", row.update, "LEFT", -2, 0)

    row.auto = Check(row, "Load automatically when this set is equipped:", function(checked)
        ns.Bars:SetAutoLoad(row.layoutID, checked)
    end)
    row.auto:SetPoint("BOTTOMLEFT", 4, 2)
    row.autoSet = Dropdown(row, 170, "Choose a set", function(_, root)
        root:CreateRadio("None",
            function() local l = ns.Bars:Get(row.layoutID); return l ~= nil and not l.setID end,
            function() ns.Bars:SetAutoSet(row.layoutID, nil) end)
        for _, set in ipairs(ns.Sets:GetAll()) do
            root:CreateRadio(set.name,
                function(id) local l = ns.Bars:Get(row.layoutID); return l ~= nil and ns.Bars:GetAutoSetID(l) == id end,
                function(id) ns.Bars:SetAutoSet(row.layoutID, id) end,
                set.id)
        end
    end)
    row.autoSet:SetPoint("LEFT", row.auto.Text, "RIGHT", 8, 0)
    return row
end

function barsPanel:Build(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints()
    self.frame = p

    local label = Label(p, "Save current bars as", "GameFontNormalSmall")
    label:SetPoint("TOPLEFT", 12, -12)
    self.newName = EditBox(p, 180)
    self.newName:SetPoint("LEFT", label, "RIGHT", 12, 0)
    local save = Button(p, "Save", 70, function()
        if ns.Bars:Save(self.newName:GetText()) then
            self.newName:SetText("")
            self.newName:ClearFocus()
        end
    end)
    save:SetPoint("LEFT", self.newName, "RIGHT", 8, 0)
    self.newName:SetScript("OnEnterPressed", function() save:Click() end)

    local hint = Label(p, "Layouts only load when you click Load, unless you turn on automatic "
        .. "loading for a set.", "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -10)

    self.scroll = ScrollArea(p, WIDTH - 50, HEIGHT - 140)
    self.scroll:SetPoint("TOPLEFT", 10, -58)
    self.empty = Label(p, "No saved bar layouts yet.", "GameFontDisable")
    self.empty:SetPoint("CENTER")
    self.rows = {}
end

function barsPanel:Refresh()
    if not self.frame then return end
    local layouts = ns.Bars:All()
    local content = self.scroll.content
    local h = ROW_HEIGHT + 12
    for i, layout in ipairs(layouts) do
        local row = self.rows[i]
        if not row then
            row = buildLayoutRow(content)
            row:SetPoint("TOPLEFT", 0, -(i - 1) * h)
            self.rows[i] = row
        end
        row.layoutID = layout.id
        if not row.name:HasFocus() then row.name:SetText(layout.name) end
        row.status:SetText(("%d slots, saved %s"):format(ns.Bars:CountFilled(layout), formatDate(layout.savedAt)))
        local hasSet = ns.Bars:GetAutoSetID(layout) ~= nil
        row.auto:SetChecked(layout.autoLoad and hasSet)
        if hasSet then row.auto:Enable() else row.auto:Disable() end
        row.autoSet:GenerateMenu()
        row:Show()
    end
    for i = #layouts + 1, #self.rows do self.rows[i]:Hide() end
    content:SetHeight(math.max(1, #layouts * h))
    self.empty:SetShown(#layouts == 0)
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
    { "clearEmptySlots", "Loading a bar layout empties slots that were empty when it was saved",
      "Turn off to only add actions, never remove them." },
    { "useHighestRank", "Place the highest rank I know of saved spells",
      "If you've trained a higher rank since saving a layout, place that rank." },
    { "announce", "Print a chat message when TrepArmory swaps gear or bars", nil },
}

local SIDES = { { "RIGHT", "Right" }, { "LEFT", "Left" }, { "TOP", "Top" }, { "BOTTOM", "Bottom" } }

local function Header(parent, text)
    local h = Label(parent, text, "GameFontNormal")
    return h
end

function optionsPanel:Build(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetAllPoints()
    self.frame = p
    self.checks = {}

    -- Left column: general behaviour
    local general = Header(p, "General")
    general:SetPoint("TOPLEFT", 14, -10)
    local y = -32
    for _, opt in ipairs(OPTIONS) do
        local key, label, desc = opt[1], opt[2], opt[3]
        local c = Check(p, label, function(checked)
            ns.db.options[key] = checked and true or false
            if key == "rulesEnabled" then ns.Rules:RequestEvaluate() end
            ns:Fire("OPTIONS_CHANGED")
        end)
        c:SetPoint("TOPLEFT", 14, y)
        c.Text:SetWidth(270)
        if desc then
            local d = Label(p, desc, "GameFontDisableSmall")
            d:SetPoint("TOPLEFT", c, "BOTTOMLEFT", 26, 2)
            d:SetWidth(270)
            y = y - 54
        else
            y = y - 32
        end
        self.checks[key] = c
    end

    -- Right column: appearance
    local col = 350
    local appearance = Header(p, "Appearance")
    appearance:SetPoint("TOPLEFT", col, -10)
    local themeLabel = Label(p, "Theme", "GameFontHighlightSmall")
    themeLabel:SetPoint("TOPLEFT", col, -38)
    self.theme = Dropdown(p, 180, "Default", function(_, root)
        root:CreateRadio("Default",
            function() return ns.db.options.theme ~= "ellesmere" end,
            function() ns.db.options.theme = "default"; self:Refresh() end)
        local eui = root:CreateRadio("Follow EllesmereUI",
            function() return ns.db.options.theme == "ellesmere" end,
            function() ns.db.options.theme = "ellesmere"; self:Refresh() end)
        if not ns.Skin:IsAvailable() then eui:SetEnabled(false) end
    end)
    self.theme:SetPoint("LEFT", themeLabel, "RIGHT", 12, 0)
    self.themeNote = Label(p, "", "GameFontDisableSmall")
    self.themeNote:SetPoint("TOPLEFT", themeLabel, "BOTTOMLEFT", 0, -12)
    self.themeNote:SetWidth(300)
    self.reload = Button(p, "Reload UI", 90, function() ReloadUI() end)
    self.reload:SetPoint("TOPLEFT", self.themeNote, "BOTTOMLEFT", 0, -6)

    -- Right column: bank panel
    local bank = Header(p, "Bank panel")
    bank:SetPoint("TOPLEFT", col, -150)
    local bp = function() return ns.db.options.bankPanel end
    self.bankEnabled = Check(p, "Show the TrepArmory panel when the bank opens", function(checked)
        bp().enabled = checked and true or false
        ns:Fire("BANKPANEL_CHANGED")
    end)
    self.bankEnabled:SetPoint("TOPLEFT", col, -172)

    local sideLabel = Label(p, "Side of the bank window", "GameFontHighlightSmall")
    sideLabel:SetPoint("TOPLEFT", col + 4, -206)
    self.side = Dropdown(p, 110, "Right", function(_, root)
        for _, side in ipairs(SIDES) do
            root:CreateRadio(side[2],
                function(value) return bp().custom == nil and bp().side == value end,
                function(value)
                    bp().side = value
                    bp().custom = nil   -- picking a side snaps back from a custom position
                    ns:Fire("BANKPANEL_CHANGED")
                    self:Refresh()
                end,
                side[1])
        end
    end)
    self.side:SetPoint("LEFT", sideLabel, "RIGHT", 10, 0)

    self.unlock = Check(p, "Unlock (drag the panel anywhere)", function(checked)
        bp().unlocked = checked and true or false
        ns:Fire("BANKPANEL_CHANGED")
        self:Refresh()
    end)
    self.unlock:SetPoint("TOPLEFT", col, -232)
    self.resetPos = Button(p, "Reset position", 110, function()
        bp().custom = nil
        ns:Fire("BANKPANEL_CHANGED")
        self:Refresh()
    end)
    self.resetPos:SetPoint("TOPLEFT", col + 4, -262)
    self.posNote = Label(p, "", "GameFontDisableSmall")
    self.posNote:SetPoint("TOPLEFT", self.resetPos, "BOTTOMLEFT", 0, -8)
    self.posNote:SetWidth(300)

    local ver = Label(p, "TrepArmory " .. tostring(ns.version) .. "  •  /ta help for commands", "GameFontDisableSmall")
    ver:SetPoint("BOTTOMLEFT", 14, 12)
end

function optionsPanel:Refresh()
    if not self.frame then return end
    local o = ns.db.options
    for key, c in pairs(self.checks) do c:SetChecked(o[key]) end

    self.theme:GenerateMenu()
    local pendingReload = (o.theme or "default") ~= (ns.Skin.loadedTheme or "default")
    if not ns.Skin:IsAvailable() then
        self.themeNote:SetText("EllesmereUI isn't installed, so the default look is used.")
    elseif pendingReload then
        self.themeNote:SetText("|cffffd100Reload your UI to apply the new theme.|r")
    elseif o.theme == "ellesmere" then
        self.themeNote:SetText("Following EllesmereUI. If it looks unstyled, check that EllesmereUI's "
            .. "Third-Party Addons skinning is on for TrepArmory.")
    else
        self.themeNote:SetText("")
    end
    self.reload:SetShown(pendingReload)

    local b = o.bankPanel
    self.bankEnabled:SetChecked(b.enabled)
    self.side:GenerateMenu()
    if b.custom then self.side:SetDefaultText("Custom") end
    self.unlock:SetChecked(b.unlocked)
    self.resetPos:SetEnabled(b.custom ~= nil)
    local host = ns.BankPanel and ns.BankPanel.hostName
    local hostLine = host and ("Last attached to: " .. host)
        or "No bank window detected yet (open your bank)."
    if b.custom then
        self.posNote:SetText("Custom position (dragged). Pick a side or Reset position to attach it again.")
    elseif b.unlocked then
        self.posNote:SetText("Unlocked: open your bank and drag the panel where you want it.\n" .. hostLine)
    else
        self.posNote:SetText(hostLine)
    end
end

---------------------------------------------------------------------------
-- Main window
---------------------------------------------------------------------------
local PANELS = {
    { "Sets", setsPanel },
    { "Rules", rulesPanel },
    { "Action Bars", barsPanel },
    { "Armory Bar", ns.ArmoryBar.OptionsPanel },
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
        ns.Skin:SetTabSelection(tabs[i], shown)
    end
    self.current = index
end

-- Tabs. With the EllesmereUI theme they're plain buttons: Blizzard's
-- UIPanelButtonTemplate repaints its red art on every enable/show/mouse-up,
-- which undid EllesmereUI's tab skin on every tab except the selected
-- (disabled) one.
function UI:CreateTab(parent, text, onClick)
    local tab
    if ns.Skin:Wanted() then
        tab = CreateFrame("Button", nil, parent)
        tab:SetNormalFontObject("GameFontNormalSmall")
        tab:SetHighlightFontObject("GameFontHighlightSmall")
        tab:SetDisabledFontObject("GameFontHighlightSmall")
        tab:SetText(text)
        ns.Skin:Apply("Tab", tab)
    else
        tab = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        tab:SetText(text)
    end
    tab:SetSize(110, 22)
    tab:SetScript("OnClick", onClick)
    return tab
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
    ns.Skin:Apply("Shell", frame)
    ns.Skin:Apply("CloseButton", frame.CloseButton)
    ns.Skin:Apply("Font", frame.TitleText)
    frame:Hide()
    table.insert(UISpecialFrames, "TrepArmoryFrame")

    local body = CreateFrame("Frame", nil, frame)
    body:SetPoint("TOPLEFT", 4, -56)
    body:SetPoint("BOTTOMRIGHT", -4, 4)

    for i, entry in ipairs(PANELS) do
        local tab = UI:CreateTab(frame, entry[1], function() UI:ShowPanel(i) end)
        tab:SetPoint("TOPLEFT", 12 + (i - 1) * 114, -28)
        tabs[i] = tab
        entry[2]:Build(body)
    end

    frame:SetScript("OnShow", function() UI:ShowPanel(UI.current or 1) end)

    -- Keep the live "true right now" readout current while the Rules tab is visible.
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

for _, msg in ipairs({ "SETS_CHANGED", "RULES_CHANGED", "RULE_STATE_CHANGED", "OPTIONS_CHANGED",
    "BARS_CHANGED", "BANK_STATE_CHANGED", "BANKPANEL_CHANGED", "BANK_JOB_CHANGED" }) do
    ns:RegisterCallback(msg, function() UI:Refresh() end)
end

---------------------------------------------------------------------------
-- Character pane: To Bank / From Bank under Blizzard's Equip / Save, shown
-- while the bank is open. They act on the set selected in that list.
---------------------------------------------------------------------------
local paneButtons

local function selectedPaneSet()
    local pane = PaperDollFrame and PaperDollFrame.EquipmentManagerPane
    local id = pane and pane.selectedSetID
    return ns.Sets:Exists(id) and id or nil
end

local function updatePaneButtons()
    if not paneButtons then return end
    local id = selectedPaneSet()
    local open = ns.Bank.isOpen
    for _, b in ipairs(paneButtons) do b:SetShown(open) end
    if not open then return end
    local c = id and ns.Bank:Summarize(id)
    paneButtons[1]:SetEnabled(c ~= nil and (c.bags > 0 or ns.Sets:IsEquipped(id)) and not ns.Bank:IsBusy())
    paneButtons[2]:SetEnabled(c ~= nil and c.bank > 0 and not ns.Bank:IsBusy())
end

local function addPaneButtons()
    local pane = PaperDollFrame and PaperDollFrame.EquipmentManagerPane
    if not pane or paneButtons then return end

    local toBank = Button(pane, "To Bank", 99, function()
        local id = selectedPaneSet()
        if id then ns.Bank:Deposit(id) end
    end)
    toBank:SetHeight(20)
    toBank:SetPoint("BOTTOM", pane, "BOTTOM", -50, 1)
    local fromBank = Button(pane, "From Bank", 99, function()
        local id = selectedPaneSet()
        if id then ns.Bank:Withdraw(id) end
    end)
    fromBank:SetHeight(20)
    fromBank:SetPoint("BOTTOM", pane, "BOTTOM", 50, 1)
    Tooltip(toBank, "TrepArmory: To Bank", "Move the selected set's bagged items into your bank. Worn items stay on.")
    Tooltip(fromBank, "TrepArmory: From Bank", "Move the selected set's banked items into your bags.")

    paneButtons = { toBank, fromBank }
    pane:HookScript("OnShow", updatePaneButtons)
    hooksecurefunc("PaperDollEquipmentManagerPane_Update", updatePaneButtons)
    updatePaneButtons()
end

for _, msg in ipairs({ "BANK_STATE_CHANGED", "SETS_CHANGED", "BANK_JOB_CHANGED" }) do
    ns:RegisterCallback(msg, updatePaneButtons)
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
