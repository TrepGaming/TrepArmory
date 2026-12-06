-- TrepArmory: UI
-- The main window, laid out like TrepGathering's: a header with the version,
-- summary cards along the top (what you're wearing, rules, bank, Armory Bar),
-- navigation on the left in sections, and one page at a time on the right:
--   GEAR         Equipment sets, Trinket & weapon sets
--   AUTOMATION   Rules
--   ACTION BARS  Bar layouts
--   SETTINGS     Settings (Armory Bar, Bank and General tabs)
-- Plus To Bank / From Bank under Blizzard's Equipment Manager on the character
-- pane while the bank is open, and the TrepArmory button on the character
-- sheet. The bank-side panel lives in BankPanel.lua, the Armory Bar settings
-- tab in ArmoryBar.lua.

local _, ns = ...
local UI = {}
ns.UI = UI

local WIDTH, HEIGHT = 860, 612
local NAV_W = 170
local HEADER_H = 42
local CARDS_H = 50
local PAGE_W = WIDTH - 10 - NAV_W - 12 - 12          -- 656
local PAGE_H = HEIGHT - HEADER_H - CARDS_H - 10      -- 510
local BODY_TOP = 46                                   -- below a page's title and hint
local ICON = "Interface\\Icons\\INV_Chest_Plate16"

local frame

local W = ns.W
local C = W.C
local Button, Tooltip, Check, Label, EditBox = W.Button, W.Tooltip, W.Check, W.Label, W.EditBox
local Dropdown, ScrollArea, RowBackground, Confirm = W.Dropdown, W.ScrollArea, W.RowBackground, W.Confirm

local function formatDate(t)
    return t and date("%b %d %H:%M", t) or "?"
end

---------------------------------------------------------------------------
-- Equipment sets page: every set with its items, equip, and bank moves
---------------------------------------------------------------------------
local setsPanel = {}

local SET_ROW_HEIGHT = 78
local ITEM_SIZE = 24
local SETS_W = PAGE_W - 8 - 30
local WHERE_COLORS = {   -- strip under each item icon: where the item is right now
    worn = { 0.25, 1, 0.25 }, bags = { 0.85, 0.85, 0.85 }, bank = { 0.3, 0.6, 1 }, missing = { 1, 0.2, 0.2 },
}
local WHERE_TEXT = { worn = "Equipped", bags = "In your bags", bank = "In your bank", missing = "Missing" }

local function itemTooltip(icon)
    GameTooltip:SetOwner(icon, "ANCHOR_RIGHT")
    local it = icon.item
    if it.where == "worn" then
        GameTooltip:SetInventoryItem("player", it.slot)
    elseif it.bag then
        GameTooltip:SetBagItem(it.bag, it.slot)
    elseif it.itemID then
        GameTooltip:SetItemByID(it.itemID)
    end
    local c = WHERE_COLORS[it.where]
    GameTooltip:AddLine(WHERE_TEXT[it.where], c[1], c[2], c[3])
    GameTooltip:Show()
end

local function buildSetRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(SETS_W, SET_ROW_HEIGHT)
    RowBackground(row)

    row.iconFrame = W.IconSlot(CreateFrame("Frame", nil, row), 34)
    row.iconFrame:SetPoint("TOPLEFT", 6, -6)
    row.icon = row.iconFrame.icon

    row.name = Label(row, "", "GameFontNormal")
    row.name:SetPoint("TOPLEFT", row.iconFrame, "TOPRIGHT", 8, -2)

    row.status = Label(row, "", "GameFontHighlightSmall")
    row.status:SetPoint("BOTTOMLEFT", row.iconFrame, "BOTTOMRIGHT", 8, 2)

    row.fromBank = Button(row, "From Bank", 84, function() ns.Bank:Withdraw(row.setID) end)
    row.fromBank:SetPoint("TOPRIGHT", -6, -8)
    Tooltip(row.fromBank, "From Bank", "Move this set's items from your bank into your bags. The bank must be open.")
    row.toBank = Button(row, "To Bank", 76, function() ns.Bank:Deposit(row.setID) end)
    row.toBank:SetPoint("RIGHT", row.fromBank, "LEFT", -2, 0)
    Tooltip(row.toBank, "To Bank",
        "Move this set's items from your bags into your bank. Items you're wearing stay on. The bank must be open.")
    row.equip = Button(row, "Equip", 60, function() ns.Sets:Equip(row.setID, "manual") end)
    row.equip:SetPoint("RIGHT", row.toBank, "LEFT", -10, 0)

    -- the set's items, one icon per slot it uses
    row.items = {}
    for i = 1, 19 do
        local icon = CreateFrame("Frame", nil, row)
        icon:SetSize(ITEM_SIZE, ITEM_SIZE + 4)
        icon:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 6 + (i - 1) * (ITEM_SIZE + 6), 5)
        icon.slotFrame = W.IconSlot(CreateFrame("Frame", nil, icon), ITEM_SIZE)
        icon.slotFrame:SetPoint("TOP")
        icon.tex = icon.slotFrame.icon
        icon.where = icon:CreateTexture(nil, "OVERLAY")
        icon.where:SetSize(ITEM_SIZE - 4, 2)
        icon.where:SetPoint("BOTTOM")
        icon:EnableMouse(true)
        icon:SetScript("OnEnter", itemTooltip)
        icon:SetScript("OnLeave", GameTooltip_Hide)
        row.items[i] = icon
    end
    return row
end

function setsPanel:Build(p)
    self.frame = p
    W.PageTitle(p, "Equipment sets", "Under each item: |cff40ff40equipped|r · |cffd9d9d9bags|r · "
        .. "|cff4d99ffbank|r · |cffff3333missing|r. Make or change sets in the character pane's Equipment Manager.")
    self.bankState = Label(p, "", "GameFontNormalSmall")
    self.bankState:SetPoint("TOPRIGHT", 0, -6)
    self.bankState:SetJustifyH("RIGHT")

    local inset = W.Inset(p)
    inset:SetPoint("TOPLEFT", 0, -BODY_TOP)
    inset:SetPoint("BOTTOMRIGHT", 0, 0)
    self.scroll = ScrollArea(inset, SETS_W, PAGE_H - BODY_TOP - 16)
    self.scroll:SetPoint("TOPLEFT", 8, -8)

    self.empty = Label(inset, "No Equipment Manager sets yet.\n\nOpen your character pane (C), choose the "
        .. "Equipment Manager tab, and create a set. It will show up here.", "GameFontDisable")
    self.empty:SetPoint("CENTER")
    self.empty:SetJustifyH("CENTER")
    self.rows = {}
end

function setsPanel:Refresh()
    if not self.frame then return end
    local bankOpen = ns.Bank.isOpen and not ns.Bank:IsBusy()
    self.bankState:SetText(ns.Bank.isOpen and (C.good .. "Bank open|r")
        or (C.muted .. "Open your bank to use To Bank / From Bank|r"))

    local sets = ns.Sets:GetAll()
    local content = self.scroll.content
    for i, set in ipairs(sets) do
        local row = self.rows[i]
        if not row then
            row = buildSetRow(content)
            row:SetPoint("TOPLEFT", 0, -(i - 1) * (SET_ROW_HEIGHT + 4))
            self.rows[i] = row
        end
        row.setID = set.id
        row.icon:SetTexture(set.icon)
        row.name:SetText(set.name .. (set.isEquipped and "  |cff40ff40(equipped)|r" or ""))

        local items = ns.Bank:GetSetItems(set.id)
        local c = { worn = 0, bags = 0, bank = 0, missing = 0 }
        for j, it in ipairs(items) do
            c[it.where] = c[it.where] + 1
            local icon = row.items[j]
            if icon then
                icon.item = it
                icon.tex:SetTexture(it.itemID and C_Item.GetItemIconByID(it.itemID) or 134400)
                icon.tex:SetDesaturated(it.where == "missing")
                local wc = WHERE_COLORS[it.where]
                icon.where:SetColorTexture(wc[1], wc[2], wc[3], 1)
                local q = it.itemID and C_Item.GetItemQualityByID(it.itemID)
                local qc = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
                if qc then W.SetIconBorder(icon.slotFrame, qc.r, qc.g, qc.b) else W.SetIconBorder(icon.slotFrame) end
                icon:Show()
            end
        end
        for j = #items + 1, #row.items do row.items[j]:Hide() end

        local parts = { ("%d items"):format(#items) }
        if c.bank > 0 then table.insert(parts, ("|cff4d99ff%d in bank|r"):format(c.bank)) end
        if c.missing > 0 then table.insert(parts, ("|cffff3333%d missing|r"):format(c.missing)) end
        row.status:SetText(table.concat(parts, "  ·  "))

        row.equip:SetEnabled(not set.isEquipped)
        row.toBank:SetEnabled(bankOpen and (c.bags > 0 or set.isEquipped))
        row.fromBank:SetEnabled(bankOpen and c.bank > 0)
        row:Show()
    end
    for i = #sets + 1, #self.rows do self.rows[i]:Hide() end
    content:SetHeight(math.max(1, #sets * (SET_ROW_HEIGHT + 4)))
    self.empty:SetShown(#sets == 0)
end

---------------------------------------------------------------------------
-- Rules page
-- Left: the rule list (first match wins), with up/down arrows on each row and
-- New / Delete underneath. Right: an editor working on a copy of the rule;
-- nothing changes until Save.
---------------------------------------------------------------------------
local LIST_W = 220                         -- list inset on the Rules and Trinket & weapon sets pages
local LIST_SCROLL_W = LIST_W - 6 - 28
local EDITOR_X = LIST_W + 16
local RULE_ACTIONS = {
    { "set", "Equip a full set" }, { "trinket", "Equip trinkets" }, { "weapon", "Equip weapons" },
}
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
    if not ns.Rules:HasTarget(d) then
        ns.W.Alert("Choose what this rule should equip before saving.")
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
    b:SetSize(LIST_SCROLL_W - 2, LIST_ROW - 1)
    W.SelectableRow(b)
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
-- The list box shared by the Rules and Trinket & weapon sets pages.
local function listBox(p)
    local inset = W.Inset(p)
    inset:SetPoint("TOPLEFT", 0, -BODY_TOP)
    inset:SetPoint("BOTTOMLEFT", 0, 32)
    inset:SetWidth(LIST_W)
    local scroll = ScrollArea(inset, LIST_SCROLL_W, PAGE_H - BODY_TOP - 32 - 12)
    scroll:SetPoint("TOPLEFT", 6, -6)
    return scroll
end

function rulesPanel:Build(p)
    self.frame = p
    W.PageTitle(p, "Rules", "The first rule that matches wins. Full-set, trinket and weapon rules are checked "
        .. "separately, so a trinket rule (Carrot on a Stick while mounted) works on top of any set.")

    self.listScroll = listBox(p)
    self.listRows = {}

    local new = Button(p, "New", 80, function()
        self:LeaveDraft(function() self:Open(nil) end)
    end)
    new:SetPoint("BOTTOMLEFT", 0, 4)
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
    ed:SetPoint("TOPLEFT", EDITOR_X, -BODY_TOP)
    ed:SetPoint("BOTTOMRIGHT", 0, 0)
    self.editor = ed

    local nameLabel = Label(ed, "Name", "GameFontNormalSmall")
    nameLabel:SetPoint("TOPLEFT", 0, -6)
    self.nameBox = EditBox(ed, 200, function(text)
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

    local setLabel = Label(ed, "Then", "GameFontNormalSmall")
    setLabel:SetPoint("TOPLEFT", nameLabel, "BOTTOMLEFT", 0, -20)
    self.actionDropdown = Dropdown(ed, 140, "Equip a full set", function(_, root)
        for _, a in ipairs(RULE_ACTIONS) do
            root:CreateRadio(a[2],
                function(v) return self.draft and (self.draft.action or "set") == v end,
                function(v)
                    if (self.draft.action or "set") ~= v then
                        self.draft.action = v
                        self.draft.setID, self.draft.setName, self.draft.itemSetID = nil, nil, nil
                        self:MarkDirty()
                    end
                end,
                a[1])
        end
    end)
    self.actionDropdown:SetPoint("LEFT", setLabel, "RIGHT", 18, 0)
    self.setDropdown = Dropdown(ed, 150, "Choose…", function(_, root)
        local d = self.draft
        if not d then return end
        local action = d.action or "set"
        if action == "set" then
            local sets = ns.Sets:GetAll()
            if #sets == 0 then root:CreateTitle("No Equipment Manager sets") end
            for _, set in ipairs(sets) do
                root:CreateRadio(set.name,
                    function(id) return d.setID == id end,
                    function(id) d.setID, d.setName = id, ns.Sets:GetName(id); self:MarkDirty() end,
                    set.id)
            end
        else
            local sets = ns.ItemSets:All(action)
            if #sets == 0 then
                root:CreateTitle(("No %s sets yet: add one on the Trinket & weapon sets page"):format(action))
            end
            for _, set in ipairs(sets) do
                root:CreateRadio(set.name,
                    function(id) return d.itemSetID == id end,
                    function(id) d.itemSetID = id; self:MarkDirty() end,
                    set.id)
            end
        end
    end)
    self.setDropdown:SetPoint("LEFT", self.actionDropdown, "RIGHT", 6, 0)

    self.matchText = Label(ed, "", "GameFontHighlightSmall")
    self.matchText:SetPoint("TOPLEFT", setLabel, "BOTTOMLEFT", 0, -16)

    local condLabel = Label(ed, C.accent .. "Conditions|r " .. C.muted .. "(all must be true)|r", "GameFontNormal")
    condLabel:SetPoint("TOPLEFT", setLabel, "BOTTOMLEFT", 0, -40)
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
    self.saveButton:SetPoint("BOTTOMRIGHT", 0, 4)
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
            local active = ns.Rules:IsActive(rule.id)
            local color = not rule.enabled and "|cff777777" or (active and "|cff40ff40" or "|cffffffff")
            local kind = ns.Rules:Action(rule)
            local suffix = kind == "trinket" and " |cff999999(trinkets)|r" or kind == "weapon" and " |cff999999(weapons)|r" or ""
            b.text:SetText(("%s%d. %s|r%s"):format(color, e.index, rule.name, suffix))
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
    self.actionDropdown:GenerateMenu()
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
    if not ns.Rules:HasTarget(d) then
        text = "|cffff8040choose what to equip|r"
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
-- Trinket & weapon sets page: trinket-only and weapon-only sets for rules
---------------------------------------------------------------------------
local itemSetsPanel = { draft = nil, dirty = false }
UI.itemSetsPanel = itemSetsPanel
local KIND_ORDER = { "trinket", "weapon" }

function itemSetsPanel:Open(set)
    self.draft = set and ns.ItemSets:Copy(set) or ns.ItemSets:NewDraft("trinket")
    self.dirty = set == nil
    self:Refresh()
end

function itemSetsPanel:Leave(fn)
    if self.draft and self.dirty then
        Confirm(("Discard unsaved changes to '%s'?"):format(self.draft.name or "this set"), function()
            self.dirty = false
            fn()
        end)
    else
        fn()
    end
end

function itemSetsPanel:MarkDirty()
    self.dirty = true
    self:Refresh()
end

function itemSetsPanel:Build(p)
    self.frame = p
    W.PageTitle(p, "Trinket & weapon sets", "A trinket or weapon set changes only those slots. Use one in a rule "
        .. "(Then → Equip trinkets / Equip weapons). When the rule ends, what you had on goes back.")

    self.listScroll = listBox(p)
    self.listRows = {}

    local new = Button(p, "New", 80, function() self:Leave(function() self:Open(nil) end) end)
    new:SetPoint("BOTTOMLEFT", 0, 4)
    self.deleteButton = Button(p, "Delete", 80, function()
        local d = self.draft
        if d and d.id then
            Confirm(("Delete '%s'? Rules that use it will stop doing anything."):format(d.name), function()
                ns.ItemSets:Delete(d.id)
                self.draft, self.dirty = nil, false
                self:Refresh()
            end)
        elseif d then
            self.draft, self.dirty = nil, false
            self:Refresh()
        end
    end)
    self.deleteButton:SetPoint("LEFT", new, "RIGHT", 6, 0)

    local ed = CreateFrame("Frame", nil, p)
    ed:SetPoint("TOPLEFT", EDITOR_X, -BODY_TOP)
    ed:SetPoint("BOTTOMRIGHT", 0, 0)
    self.editor = ed

    local nameLabel = Label(ed, "Name", "GameFontNormalSmall")
    nameLabel:SetPoint("TOPLEFT", 0, -6)
    self.nameBox = EditBox(ed, 200, function(text)
        if self.draft and text ~= "" and text ~= self.draft.name then self.draft.name = text; self:MarkDirty() end
    end)
    self.nameBox:SetPoint("LEFT", nameLabel, "RIGHT", 14, 0)

    local kindLabel = Label(ed, "Type", "GameFontNormalSmall")
    kindLabel:SetPoint("TOPLEFT", nameLabel, "BOTTOMLEFT", 0, -20)
    self.kind = Dropdown(ed, 120, "Trinkets", function(_, root)
        for _, kind in ipairs(KIND_ORDER) do
            root:CreateRadio(ns.ItemSets.KINDS[kind].label,
                function(v) return self.draft and self.draft.kind == v end,
                function(v)
                    if self.draft.kind ~= v then self.draft.kind = v; self.draft.items = {}; self:MarkDirty() end
                end,
                kind)
        end
    end)
    self.kind:SetPoint("LEFT", kindLabel, "RIGHT", 18, 0)

    local slotsHead = Label(ed, C.accent .. "Items|r", "GameFontNormal")
    slotsHead:SetPoint("TOPLEFT", kindLabel, "BOTTOMLEFT", 0, -20)
    self.slotRows = {}
    for i = 1, 3 do
        local row = CreateFrame("Frame", nil, ed)
        row:SetSize(400, 26)
        row:SetPoint("TOPLEFT", slotsHead, "BOTTOMLEFT", 0, -8 - (i - 1) * 30)
        row.label = Label(row, "", "GameFontHighlightSmall")
        row.label:SetPoint("LEFT")
        row.label:SetWidth(80)
        row.item = Dropdown(row, 260, "Leave unchanged", function(_, root)
            -- Blizzard runs this as soon as the dropdown exists, before any set is open.
            local d, slot = self.draft, row.invSlot
            if not (d and slot) then return end
            root:CreateRadio("Leave unchanged",
                function() return d.items[slot] == nil end,
                function() d.items[slot] = nil; self:MarkDirty() end)
            for _, choice in ipairs(ns.ItemSets:Choices(slot)) do
                local text = (choice.name or ("item " .. choice.id)) .. (choice.worn and " (equipped)" or "")
                root:CreateRadio(text,
                    function(id) return d.items[slot] and d.items[slot].id == id end,
                    function(id) d.items[slot] = { id = id, name = choice.name }; self:MarkDirty() end,
                    choice.id)
            end
        end)
        row.item:SetPoint("LEFT", row.label, "RIGHT", 6, 0)
        self.slotRows[i] = row
    end

    self.useWorn = Button(ed, "Use what I'm wearing", 160, function()
        local d = self.draft
        for _, slot in ipairs(ns.ItemSets.KINDS[d.kind].slots) do
            local id = GetInventoryItemID("player", slot)
            d.items[slot] = id and { id = id, name = C_Item.GetItemNameByID(id) } or nil
        end
        self:MarkDirty()
    end)
    self.useWorn:SetPoint("TOPLEFT", slotsHead, "BOTTOMLEFT", 0, -106)

    self.saveButton = Button(ed, "Save", 90, function()
        local set = ns.ItemSets:Save(self.draft)
        self.dirty = false
        self:Open(set)
        ns:Print("Saved '%s'.", set.name)
    end)
    self.saveButton:SetPoint("BOTTOMRIGHT", 0, 4)
    self.revertButton = Button(ed, "Revert", 80, function()
        self.dirty = false
        local set = self.draft and self.draft.id and ns.ItemSets:Get(self.draft.id)
        if set then self:Open(set) else self.draft = nil; self:Refresh() end
    end)
    self.revertButton:SetPoint("RIGHT", self.saveButton, "LEFT", -6, 0)
    self.saveState = Label(ed, "", "GameFontHighlightSmall")
    self.saveState:SetPoint("RIGHT", self.revertButton, "LEFT", -10, 0)

    self.none = Label(p, "Select a set on the left, or click New.", "GameFontDisable")
    self.none:SetPoint("CENTER", ed, "CENTER")
end

function itemSetsPanel:Refresh()
    if not self.frame then return end
    if self.draft and self.draft.id and not ns.ItemSets:Get(self.draft.id) then self.draft, self.dirty = nil, false end

    -- list
    local entries = {}
    for _, set in ipairs(ns.ItemSets:All()) do table.insert(entries, set) end
    if self.draft and not self.draft.id then table.insert(entries, { new = true }) end
    local content = self.listScroll.content
    for i, e in ipairs(entries) do
        local b = self.listRows[i]
        if not b then
            b = CreateFrame("Button", nil, content)
            b:SetSize(LIST_SCROLL_W - 2, LIST_ROW - 1)
            b:SetPoint("TOPLEFT", 0, -(i - 1) * LIST_ROW)
            W.SelectableRow(b)
            b.text = Label(b, "", "GameFontHighlightSmall")
            b.text:SetPoint("LEFT", 6, 0); b.text:SetPoint("RIGHT", -4, 0); b.text:SetWordWrap(false)
            b:SetScript("OnClick", function(btn)
                if btn.setID and self.draft and self.draft.id == btn.setID then return end
                if not btn.setID then return end
                self:Leave(function() self:Open(ns.ItemSets:Get(btn.setID)) end)
            end)
            self.listRows[i] = b
        end
        if e.new then
            b.setID = nil
            b.text:SetText("|cffffd100" .. (self.draft.name or "New set") .. " (unsaved)|r")
            b.sel:Show()
        else
            b.setID = e.id
            b.text:SetText(e.name .. " |cff999999(" .. ns.ItemSets.KINDS[e.kind].label:lower() .. ")|r")
            b.sel:SetShown(self.draft and self.draft.id == e.id)
        end
        b:Show()
    end
    for i = #entries + 1, #self.listRows do self.listRows[i]:Hide() end
    content:SetHeight(math.max(1, #entries * LIST_ROW))

    -- editor
    local d = self.draft
    self.editor:SetShown(d ~= nil)
    self.none:SetShown(d == nil)
    self.deleteButton:SetEnabled(d ~= nil)
    if not d then return end
    if not self.nameBox:HasFocus() then self.nameBox:SetText(d.name or "") end
    self.kind:GenerateMenu()
    local slots = ns.ItemSets.KINDS[d.kind].slots
    for i, row in ipairs(self.slotRows) do
        local slot = slots[i]
        row:SetShown(slot ~= nil)
        if slot then
            row.invSlot = slot
            row.label:SetText(ns.ItemSets.SLOT_LABELS[slot])
            -- an item you no longer carry still shows by name
            row.item:SetDefaultText(d.items[slot] and (d.items[slot].name or ("item " .. d.items[slot].id))
                or "Leave unchanged")
            row.item:GenerateMenu()
        end
    end
    self.saveButton:SetEnabled(self.dirty)
    self.revertButton:SetEnabled(self.dirty)
    self.saveState:SetText(self.dirty and "|cffff9933Unsaved changes|r" or "|cff888888Saved|r")
end

---------------------------------------------------------------------------
-- Bar layouts page: saved action bar layouts, each with optional auto-load
---------------------------------------------------------------------------
local barsPanel = {}
local LAYOUT_ROW_H = 58

local function buildLayoutRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(SETS_W, LAYOUT_ROW_H - 4)
    RowBackground(row)

    row.name = EditBox(row, 170, function(text) ns.Bars:Rename(row.layoutID, text) end)
    row.name:SetPoint("TOPLEFT", 12, -5)
    Tooltip(row.name, "Layout name", "Click to rename.")

    row.status = Label(row, "", "GameFontHighlightSmall")
    row.status:SetPoint("LEFT", row.name, "RIGHT", 10, 0)

    row.delete = Button(row, "Delete", 60, function()
        local layout = ns.Bars:Get(row.layoutID)
        if layout then
            Confirm(("Delete bar layout '%s'?"):format(layout.name), function() ns.Bars:Delete(row.layoutID) end)
        end
    end)
    row.delete:SetPoint("TOPRIGHT", -6, -4)
    row.update = Button(row, "Update", 64, function() ns.Bars:Update(row.layoutID) end)
    row.update:SetPoint("RIGHT", row.delete, "LEFT", -2, 0)
    Tooltip(row.update, "Update", "Overwrite this layout with your current action bars.")
    row.load = Button(row, "Load", 56, function() ns.Bars:LoadLayout(row.layoutID) end)
    row.load:SetPoint("RIGHT", row.update, "LEFT", -2, 0)

    row.auto = Check(row, "Load automatically when this set is equipped:", function(checked)
        ns.Bars:SetAutoLoad(row.layoutID, checked)
    end)
    row.auto:SetPoint("BOTTOMLEFT", 4, 3)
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

function barsPanel:Build(p)
    self.frame = p
    W.PageTitle(p, "Action bar layouts", "Save your action bars under a name and load them whenever you like. "
        .. "A layout only loads by itself if you turn that on for a set.")

    local label = Label(p, "Save current bars as", "GameFontNormalSmall")
    label:SetPoint("TOPLEFT", 0, -BODY_TOP - 4)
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

    local inset = W.Inset(p)
    inset:SetPoint("TOPLEFT", 0, -BODY_TOP - 30)
    inset:SetPoint("BOTTOMRIGHT", 0, 0)
    self.scroll = ScrollArea(inset, SETS_W, PAGE_H - BODY_TOP - 30 - 16)
    self.scroll:SetPoint("TOPLEFT", 8, -8)
    self.empty = Label(inset, "No saved bar layouts yet.", "GameFontDisable")
    self.empty:SetPoint("CENTER")
    self.rows = {}
end

function barsPanel:Refresh()
    if not self.frame then return end
    local layouts = ns.Bars:All()
    local content = self.scroll.content
    for i, layout in ipairs(layouts) do
        local row = self.rows[i]
        if not row then
            row = buildLayoutRow(content)
            row:SetPoint("TOPLEFT", 0, -(i - 1) * LAYOUT_ROW_H)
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
    content:SetHeight(math.max(1, #layouts * LAYOUT_ROW_H))
    self.empty:SetShown(#layouts == 0)
end

---------------------------------------------------------------------------
-- Settings → General tab
---------------------------------------------------------------------------
local generalPanel = {}
UI.generalPanel = generalPanel
local COL_W, COL2 = 320, 340

local THEMES = {
    { nil, "Automatic (EllesmereUI if it's loaded)" },
    { "default", "WoW Forever" },
    { "ellesmere", "EllesmereUI" },
}

function generalPanel:Build(p)
    self.frame = p
    self.checks = {}
    local y = 0
    local function place(w, h, x) w:SetPoint("TOPLEFT", x or 0, y); y = y - (h or 26) end
    local function option(key, label, tip)
        local c = Check(p, label, function(checked)
            ns.db.options[key] = checked and true or false
            if key == "rulesEnabled" then ns.Rules:RequestEvaluate() end
            ns:Fire("OPTIONS_CHANGED")
        end, tip)
        place(c, 26)
        self.checks[key] = c
    end

    place(W.Header(p, "Rules"), 20)
    option("rulesEnabled", "Run automatic rules", "Equip sets and items automatically when a rule's conditions "
        .. "become true. Also /ta rules on|off, or the button under the navigation.")
    option("restorePrevious", "Go back to the previous set afterwards",
        "When the last matching rule stops matching, re-equip the set you wore before rules took over.")
    y = y - 6
    place(W.Header(p, "Action bar layouts"), 20)
    option("clearEmptySlots", "Clear slots that were empty when saved",
        "Loading a layout empties the slots that were empty when it was saved. Turn off to only add actions, "
        .. "never remove them.")
    option("useHighestRank", "Place the highest rank of saved spells",
        "If you've trained a higher rank since saving a layout, place that rank.")
    y = y - 6
    place(W.Header(p, "Chat"), 20)
    option("announce", "Say in chat when TrepArmory swaps gear or bars")
    y = y - 6
    place(W.Header(p, "Character sheet"), 20)
    local cb = Check(p, "TrepArmory button on the character sheet", function(v)
        ns.db.options.charButton = v and true or false
        ns:Fire("CHARPANE_CHANGED")
    end, "Under the character sheet's side tabs. Opens this window.")
    place(cb, 26)
    self.charButton = cb
    local paneNote = Label(p, "To Bank / From Bank on the Equipment Manager: Settings → Bank.", "GameFontDisableSmall")
    place(paneNote, 20, 4)

    -- Right column
    y = 0
    local function place2(w, h, x) w:SetPoint("TOPLEFT", COL2 + (x or 0), y); y = y - (h or 26) end
    place2(W.Header(p, "Look"), 22)
    self.themeRadios = {}
    for _, t in ipairs(THEMES) do
        local value = t[1]
        local r = W.Radio(p, t[2], function()
            ns.db.options.theme = value
            self:Refresh()
        end)
        r.value = value
        place2(r, 24, 2)
        table.insert(self.themeRadios, r)
    end
    self.reload = Button(p, "Reload UI", 90, function() ReloadUI() end)
    place2(self.reload, 30)
    self.themeNote = Label(p, "", "GameFontDisableSmall")
    self.themeNote:SetPoint("LEFT", self.reload, "RIGHT", 10, 0)
    self.themeNote:SetWidth(COL_W - 100)

    y = y - 6
    place2(W.Header(p, "Windows"), 22)
    local resetPos = Button(p, "Reset window positions", 180, function()
        ns.db.window = nil
        if frame then UI:RestorePosition() end
        ns.db.options.armoryBar.point = nil
        ns.db.options.bankPanel.custom = nil
        ns:Fire("ARMORYBAR_CHANGED")
        ns:Fire("BANKPANEL_CHANGED")
    end)
    place2(resetPos, 30)
    Tooltip(resetPos, "Reset window positions", "Puts this window, the Armory Bar and the bank panel back in "
        .. "their starting places.")

    local about = Label(p, ("TrepArmory %s. Type /ta help for commands.\n\nGear always lives in Blizzard's "
        .. "Equipment Manager sets. TrepArmory stores only your rules, trinket & weapon sets, bar layouts "
        .. "and settings."):format(tostring(ns.version)), "GameFontDisableSmall")
    place2(about, 60)
    about:SetWidth(COL_W - 10)
end

function generalPanel:Refresh()
    if not self.frame then return end
    local o = ns.db.options
    for key, c in pairs(self.checks) do c:SetChecked(o[key]) end
    self.charButton:SetChecked(o.charButton)
    for _, r in ipairs(self.themeRadios) do
        r:SetChecked(r.value == o.theme)
        if r.value == "ellesmere" then r:SetEnabled(ns.Skin:IsAvailable()) end
    end
    local pendingReload = ns.Skin:Resolve(o.theme) ~= (ns.Skin.loadedTheme or "default")
    if pendingReload then
        self.themeNote:SetText(C.warn .. "Reload to switch the look.|r")
    elseif not ns.Skin:IsAvailable() then
        self.themeNote:SetText(C.muted .. "EllesmereUI not loaded.|r")
    elseif ns.Skin.loadedTheme == "ellesmere" then
        self.themeNote:SetText(C.muted .. "If it looks unstyled, turn on EllesmereUI's Third-Party Addons "
            .. "skinning for TrepArmory.|r")
    else
        self.themeNote:SetText("")
    end
    self.reload:SetEnabled(pendingReload)
end

---------------------------------------------------------------------------
-- Settings page: Armory Bar, Bank and General tabs
---------------------------------------------------------------------------
local settingsPanel = { tabs = {}, order = {} }
UI.settingsPanel = settingsPanel
local SETTINGS_TABS = {
    { "armorybar", "Armory Bar", ns.ArmoryBar.OptionsPanel },
    { "bank", "Bank", ns.BankPanel.OptionsPanel },
    { "general", "General", generalPanel },
}

function settingsPanel:Build(p)
    self.frame = p
    W.PageTitle(p, "Settings")
    local x = 0
    for _, t in ipairs(SETTINGS_TABS) do
        local key, panel = t[1], t[3]
        local tab = W.Tab(p, t[2], function() self:ShowTab(key) end)
        tab:SetPoint("TOPLEFT", x, -28)
        x = x + tab:GetWidth() + 4
        local body = CreateFrame("Frame", nil, p)
        body:SetPoint("TOPLEFT", 0, -62)
        body:SetPoint("BOTTOMRIGHT", 0, 0)
        body:Hide()
        panel:Build(body)
        self.tabs[key] = { button = tab, frame = body, panel = panel }
        table.insert(self.order, key)
    end
end

function settingsPanel:ShowTab(key)
    if not self.tabs[key] then key = self.order[1] end
    self.current = key
    for k, t in pairs(self.tabs) do
        local shown = k == key
        t.frame:SetShown(shown)
        if shown then t.button:Disable() else t.button:Enable() end
        t.button:SetAlpha(shown and 1 or 0.7)
        ns.Skin:SetTabSelection(t.button, shown)
    end
    self.tabs[key].panel:Refresh()
end

function settingsPanel:Refresh()
    if not self.frame then return end
    self:ShowTab(self.current or self.order[1])
end

---------------------------------------------------------------------------
-- Main window: header, summary cards, navigation
---------------------------------------------------------------------------
local PAGES = {   -- key, nav section, label, icon, panel
    { "sets", "gear", "Equipment sets", "Interface\\Icons\\INV_Chest_Plate16", setsPanel },
    { "itemsets", "gear", "Trinket & weapon sets", "Interface\\Icons\\INV_Jewelry_Talisman_07", itemSetsPanel },
    { "rules", "auto", "Rules", "Interface\\Icons\\INV_Misc_Note_01", rulesPanel },
    { "bars", "bars", "Bar layouts", "Interface\\Icons\\INV_Misc_Book_09", barsPanel },
    { "settings", "settings", "Settings", "Interface\\Icons\\Trade_Engineering", settingsPanel },
}
local SECTIONS = { { "gear", "GEAR" }, { "auto", "AUTOMATION" }, { "bars", "ACTION BARS" }, { "settings", "SETTINGS" } }
local pageFrames, navButtons, PANEL_OF = {}, {}, {}
for _, pg in ipairs(PAGES) do PANEL_OF[pg[1]] = pg[5] end
UI.PAGES = PAGES

function UI:RestorePosition()
    frame:ClearAllPoints()
    local p = ns.db.window
    if p then
        frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
end

---- summary cards --------------------------------------------------------
local cards = {}

local function card(parent, icon, onClick)
    local c = W.Inset(parent)
    c:SetHeight(CARDS_H - 6)
    c.iconFrame = W.IconSlot(CreateFrame("Frame", nil, c), 30)
    c.iconFrame:SetPoint("LEFT", 7, 0)
    c.icon = c.iconFrame.icon
    c.icon:SetTexture(icon)
    c.name = Label(c, "", "GameFontNormal")
    c.name:SetPoint("TOPLEFT", c.iconFrame, "TOPRIGHT", 8, 1)
    c.name:SetPoint("RIGHT", c, "RIGHT", -64, 0)
    c.name:SetWordWrap(false)
    c.value = Label(c, "", "GameFontHighlight")
    c.value:SetJustifyH("RIGHT")
    c.value:SetPoint("TOPRIGHT", -10, -7)
    c.sub = Label(c, "", "GameFontHighlightSmall")
    c.sub:SetPoint("BOTTOMLEFT", c.iconFrame, "BOTTOMRIGHT", 8, 0)
    c.sub:SetPoint("RIGHT", c, "RIGHT", -10, 0)
    c.sub:SetWordWrap(false)
    c.bar = CreateFrame("StatusBar", nil, c)
    c.bar:SetHeight(7)
    c.bar:SetPoint("BOTTOMLEFT", c.iconFrame, "BOTTOMRIGHT", 8, 2)
    c.bar:SetPoint("RIGHT", c, "RIGHT", -10, 0)
    c.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    c.bar:SetStatusBarColor(0.95, 0.72, 0.1)
    c.bar:SetMinMaxValues(0, 1)
    local bg = c.bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.6)
    c.bar:Hide()
    c:EnableMouse(true)
    c:SetScript("OnEnter", function(self)
        if not self.tooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        self.tooltip(GameTooltip)
        GameTooltip:Show()
    end)
    c:SetScript("OnLeave", GameTooltip_Hide)
    c:SetScript("OnMouseUp", function() onClick() end)
    return c
end

-- Show the bar (fraction 0..1) or the second line of text.
local function cardLine(c, text, fraction)
    c.bar:SetShown(fraction ~= nil)
    c.sub:SetShown(fraction == nil)
    if fraction then c.bar:SetValue(fraction) else c.sub:SetText(text or "") end
end

local function activeRuleNames()
    local names = {}
    for _, rule in ipairs(ns.Rules:All()) do
        if ns.Rules:IsActive(rule.id) then names[#names + 1] = rule.name end
    end
    return names
end

local function refreshCards()
    if not cards.wearing then return end
    -- What you're wearing
    local c = cards.wearing
    local setID = ns.Sets:GetEquippedID()
    if setID then
        local name, icon = C_EquipmentSet.GetEquipmentSetInfo(setID)
        local s = ns.Bank:Summarize(setID)
        local total = s.worn + s.bags + s.bank + s.missing
        c.icon:SetTexture(icon or ICON)
        c.name:SetText(name or "?")
        c.value:SetText(("%d %s/ %d|r"):format(s.worn, C.muted, total))
        cardLine(c, nil, total > 0 and s.worn / total or 0)
        c.tooltip = function(tt)
            tt:SetText(name or "?", 1, 0.82, 0)
            tt:AddLine(("Worn %d  ·  Bags %d  ·  Bank %d"):format(s.worn, s.bags, s.bank), 1, 1, 1)
            if s.missing > 0 then tt:AddLine(("%d missing"):format(s.missing), 1, 0.25, 0.25) end
            tt:AddLine("Click: equipment sets", 0.6, 0.6, 0.6)
        end
    else
        c.icon:SetTexture(ICON)
        c.name:SetText("Wearing")
        c.value:SetText("")
        cardLine(c, C.muted .. "No complete set equipped|r")
        c.tooltip = function(tt)
            tt:SetText("Wearing", 1, 0.82, 0)
            tt:AddLine("None of your Equipment Manager sets is fully equipped.", 1, 1, 1, true)
            tt:AddLine("Click: equipment sets", 0.6, 0.6, 0.6)
        end
    end

    -- Rules
    c = cards.rules
    local on = ns.db.options.rulesEnabled
    local names = activeRuleNames()
    c.name:SetText("Rules")
    c.value:SetText(on and (C.good .. "On|r") or (C.warn .. "Paused|r"))
    cardLine(c, #names > 0 and table.concat(names, ", ") or (C.muted .. ("%d rule%s, none active|r"):format(
        #ns.Rules:All(), #ns.Rules:All() == 1 and "" or "s")))
    c.tooltip = function(tt)
        tt:SetText("Rules", 1, 0.82, 0)
        tt:AddLine(on and "Automatic swaps are on." or "Automatic swaps are paused.", 1, 1, 1)
        for _, n in ipairs(names) do tt:AddLine("Active: " .. n, 0.4, 1, 0.4) end
        tt:AddLine("Click: rules", 0.6, 0.6, 0.6)
    end

    -- Bank
    c = cards.bank
    c.name:SetText("Bank")
    local done, total, toBank = ns.Bank:Progress()
    if done then
        c.value:SetText(("%d / %d"):format(done, total))
        cardLine(c, nil, total > 0 and done / total or 1)
        c.tooltip = function(tt)
            tt:SetText("Bank", 1, 0.82, 0)
            tt:AddLine(toBank and "Moving items to the bank." or "Moving items to your bags.", 1, 1, 1)
        end
    else
        c.value:SetText(ns.Bank.isOpen and (C.good .. "Open|r") or (C.muted .. "Closed|r"))
        cardLine(c, ns.Bank.isOpen and "To Bank / From Bank on each set" or (C.muted .. "Open it to move sets|r"))
        c.tooltip = function(tt)
            tt:SetText("Bank", 1, 0.82, 0)
            tt:AddLine("With your bank open, each set's To Bank and From Bank move its items. Items you're "
                .. "wearing stay on.", 1, 1, 1, true)
            tt:AddLine("Click: bank settings", 0.6, 0.6, 0.6)
        end
    end

    -- Armory Bar
    c = cards.bar
    local o = ns.db.options.armoryBar
    local n = 2 + #ns.ArmoryBar:VisibleSlots() + #ns.ArmoryBar:ExternalIDs() - (o.settingsButton and 0 or 1)
    c.name:SetText("Armory Bar")
    c.value:SetText(o.shown and (C.good .. "Shown|r") or (C.muted .. "Hidden|r"))
    cardLine(c, ("%s · %s · %d buttons"):format(o.locked and "Locked" or "Unlocked",
        ns.ArmoryBar:IsVertical() and "Vertical" or "Horizontal", n))
    c.tooltip = function(tt)
        tt:SetText("Armory Bar", 1, 0.82, 0)
        tt:AddLine("Sets and slot buttons that stay on screen. /ta bar shows or hides it.", 1, 1, 1, true)
        tt:AddLine("Click: Armory Bar settings", 0.6, 0.6, 0.6)
    end
end

---- navigation -----------------------------------------------------------
local bottomButtons = {}

local function refreshBottomButtons()
    if not bottomButtons.bar then return end
    bottomButtons.bar:SetText(ns.db.options.armoryBar.shown and "Hide Armory Bar" or "Show Armory Bar")
    bottomButtons.rules:SetText(ns.db.options.rulesEnabled and "Pause rules" or "Resume rules")
end

local function buildNav(nav)
    local y = -10
    for _, sct in ipairs(SECTIONS) do
        local h = Label(nav, C.accent .. sct[2] .. "|r", "GameFontNormalSmall")
        h:SetPoint("TOPLEFT", 12, y)
        y = y - 18
        for _, pg in ipairs(PAGES) do
            if pg[2] == sct[1] then
                local key = pg[1]
                local b = CreateFrame("Button", nil, nav)
                b:SetSize(NAV_W - 8, 24)
                b:SetPoint("TOPLEFT", 4, y)
                local ic = b:CreateTexture(nil, "ARTWORK")
                ic:SetSize(18, 18)
                ic:SetPoint("LEFT", 8, 0)
                ic:SetTexture(pg[4])
                ic:SetTexCoord(0.07, 0.93, 0.07, 0.93)
                b.text = Label(b, pg[3], "GameFontHighlight")
                b.text:SetPoint("LEFT", ic, "RIGHT", 8, 0)
                b.text:SetPoint("RIGHT", -4, 0)
                b.text:SetWordWrap(false)
                b.sel = b:CreateTexture(nil, "BACKGROUND")
                b.sel:SetAllPoints()
                b.sel:SetColorTexture(1, 0.82, 0, 0.18)
                b.sel:Hide()
                b:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
                b:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.06)
                b:SetScript("OnClick", function() UI:ShowPage(key) end)
                navButtons[key] = b
                y = y - 26
            end
        end
        y = y - 8
    end

    -- Buttons at the bottom of the navigation
    bottomButtons.rules = Button(nav, "Pause rules", NAV_W - 24, function()
        ns.db.options.rulesEnabled = not ns.db.options.rulesEnabled
        ns:Print("Automatic rules %s.", ns.db.options.rulesEnabled and "|cff00ff00on|r" or "|cffff4040off|r")
        ns.Rules:RequestEvaluate()
        ns:Fire("OPTIONS_CHANGED")
    end)
    bottomButtons.rules:SetHeight(20)
    bottomButtons.rules:SetPoint("BOTTOMLEFT", 12, 8)
    bottomButtons.bar = Button(nav, "Hide Armory Bar", NAV_W - 24, function()
        local o = ns.db.options.armoryBar
        o.shown = not o.shown
        ns:Fire("ARMORYBAR_CHANGED")
    end)
    bottomButtons.bar:SetHeight(20)
    bottomButtons.bar:SetPoint("BOTTOMLEFT", 12, 32)
end

---- build ----------------------------------------------------------------
function UI:Build()
    if frame then return end
    frame = CreateFrame("Frame", "TrepArmoryFrame", UIParent, "BackdropTemplate")
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(f)
        f:StopMovingOrSizing()
        f:SetUserPlaced(false)
        local point, _, relPoint, x, y = f:GetPoint(1)
        ns.db.window = { point, relPoint, x, y }
    end)
    W.Window(frame)
    frame:Hide()
    table.insert(UISpecialFrames, "TrepArmoryFrame")

    -- Header: icon, title and version (like TrepGathering's); a smaller title on EllesmereUI's look.
    local title = Label(frame, C.accent .. "TrepArmory|r", "GameFontNormalLarge")
    local version = Label(frame, "v" .. tostring(ns.version), "GameFontDisableSmall")
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetScript("OnClick", function() frame:Hide() end)
    frame.CloseButton = close
    ns.Skin:Apply("CloseButton", close)
    if W.IsForever() then
        local icon = frame:CreateTexture(nil, "ARTWORK")
        icon:SetSize(24, 24)
        icon:SetTexture(ICON)
        icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        icon:SetPoint("TOPLEFT", 14, -10)
        title:SetPoint("LEFT", icon, "RIGHT", 8, 0)
        close:SetSize(32, 32)
        close:SetPoint("TOPRIGHT", -4, -4)
    else
        title:SetFontObject("GameFontNormal")
        title:SetPoint("LEFT", frame, "TOPLEFT", 12, -12.5)
        close:SetSize(22, 22)
        close:SetPoint("TOPRIGHT", -2, -2)
    end
    version:SetPoint("LEFT", title, "RIGHT", 8, -1)

    -- Summary cards along the top
    local strip = CreateFrame("Frame", nil, frame)
    strip:SetPoint("TOPLEFT", 10, -HEADER_H)
    strip:SetPoint("TOPRIGHT", -10, -HEADER_H)
    strip:SetHeight(CARDS_H - 6)
    local cardDefs = {
        { "wearing", ICON, function() UI:ShowPage("sets") end },
        { "rules", "Interface\\Icons\\INV_Misc_Note_01", function() UI:ShowPage("rules") end },
        { "bank", "Interface\\Icons\\INV_Misc_Bag_10", function() UI:Open("settings", "bank") end },
        { "bar", "Interface\\Icons\\INV_Misc_Gear_01", function() UI:Open("settings", "armorybar") end },
    }
    local gap = 8
    local cardW = (WIDTH - 20 - gap * (#cardDefs - 1)) / #cardDefs
    for i, def in ipairs(cardDefs) do
        local c = card(strip, def[2], def[3])
        c:SetWidth(cardW)
        c:SetPoint("TOPLEFT", (i - 1) * (cardW + gap), 0)
        cards[def[1]] = c
    end

    -- Navigation and pages
    local nav = W.Inset(frame)
    nav:SetPoint("TOPLEFT", 10, -(HEADER_H + CARDS_H))
    nav:SetPoint("BOTTOMLEFT", 10, 10)
    nav:SetWidth(NAV_W)
    buildNav(nav)

    local content = CreateFrame("Frame", nil, frame)
    content:SetPoint("TOPLEFT", nav, "TOPRIGHT", 12, 0)
    content:SetPoint("BOTTOMRIGHT", -12, 10)
    for _, pg in ipairs(PAGES) do
        local page = CreateFrame("Frame", nil, content)
        page:SetAllPoints()
        page:Hide()
        pageFrames[pg[1]] = page
        pg[5]:Build(page)
    end

    frame:SetScript("OnShow", function()
        UI:RestorePosition()
        UI:ShowPage(UI.current or "sets")
    end)

    -- Keep the live "true right now" readout and the cards current.
    local elapsed = 0
    frame:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed > 0.5 then
            elapsed = 0
            if UI.current == "rules" then rulesPanel:RefreshMatch() end
        end
    end)
end

function UI:ShowPage(key)
    self:Build()
    if not PANEL_OF[key] then key = "sets" end
    self.current = key
    for k, page in pairs(pageFrames) do
        page:SetShown(k == key)
        navButtons[k].sel:SetShown(k == key)
    end
    PANEL_OF[key]:Refresh()
    refreshCards()
    refreshBottomButtons()
end

function UI:Toggle()
    self:Build()
    if not frame:IsShown() then self.current = "sets" end   -- opens on Equipment sets
    frame:SetShown(not frame:IsShown())
end

-- Open (or switch) to a page; for "settings", tab picks Armory Bar / Bank / General.
function UI:Open(key, tab)
    self:Build()
    self.current = PANEL_OF[key] and key or "sets"
    if tab then settingsPanel.current = tab end
    if frame:IsShown() then self:ShowPage(self.current) else frame:Show() end
end

function UI:Refresh()
    if frame and frame:IsShown() and self.current then
        PANEL_OF[self.current]:Refresh()
        refreshCards()
        refreshBottomButtons()
    end
end

for _, msg in ipairs({ "SETS_CHANGED", "RULES_CHANGED", "RULE_STATE_CHANGED", "OPTIONS_CHANGED", "ITEMSETS_CHANGED",
    "BARS_CHANGED", "BANK_STATE_CHANGED", "BANKPANEL_CHANGED", "BANK_JOB_CHANGED", "ARMORYBAR_CHANGED" }) do
    ns:RegisterCallback(msg, function() UI:Refresh() end)
end

-- An entry in the game's Settings → AddOns list that opens these settings.
ns:RegisterCallback("LOGIN", function()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
    local p = CreateFrame("Frame")
    local t = Label(p, "TrepArmory", "GameFontNormalLarge")
    t:SetPoint("TOPLEFT", 16, -16)
    local b = Button(p, "Open TrepArmory settings", 220, function()
        if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
        UI:Open("settings")
    end)
    b:SetHeight(26)
    b:SetPoint("TOPLEFT", 16, -50)
    pcall(function()
        Settings.RegisterAddOnCategory(Settings.RegisterCanvasLayoutCategory(p, "TrepArmory"))
    end)
end)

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
    local open = ns.Bank.isOpen and ns.db.options.paneButtons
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

for _, msg in ipairs({ "BANK_STATE_CHANGED", "SETS_CHANGED", "BANK_JOB_CHANGED", "CHARPANE_CHANGED" }) do
    ns:RegisterCallback(msg, updatePaneButtons)
end

---------------------------------------------------------------------------
-- TrepArmory button on the character sheet (under its side tabs)
---------------------------------------------------------------------------
local charButton

-- Put the button under the lowest visible side tab (Character, Reputation,
-- Skills...). Those tabs hang off the sheet's top-right edge, and skins such as
-- EllesmereUI move them, so this is worked out each time the sheet opens.
local function placeCharButton()
    if not charButton then return end
    local anchor, lowest
    local sideTabs = CharacterFrame.ModeTabs and CharacterFrame.ModeTabs.Tabs
    for _, tab in ipairs(sideTabs or {}) do
        if tab:IsShown() then
            local bottom = tab:GetBottom()
            if bottom and (not lowest or bottom < lowest) then lowest, anchor = bottom, tab end
        end
    end
    charButton:ClearAllPoints()
    if anchor then
        charButton:SetPoint("TOP", anchor, "BOTTOM", 0, -8)
    else
        -- below the side-tab area (Forever: 384px tall, starting 30px down)
        charButton:SetPoint("TOPLEFT", CharacterFrame, "TOPRIGHT", 4, -420)
    end
    charButton:SetFrameStrata(CharacterFrame:GetFrameStrata())
    charButton:SetFrameLevel(CharacterFrame:GetFrameLevel() + 20)
end
UI.PlaceCharButton = placeCharButton

local function updateCharButton()
    if charButton then charButton:SetShown(ns.db.options.charButton) end
end

local function addCharButton()
    if charButton or not CharacterFrame then return end
    charButton = CreateFrame("Button", "TrepArmoryCharacterButton", CharacterFrame)
    placeCharButton()
    CharacterFrame:HookScript("OnShow", function()
        placeCharButton()
        C_Timer.After(0.2, placeCharButton)   -- after skins finish laying out the tabs
    end)
    W.IconSlot(charButton, 36)
    charButton.icon:SetTexture(ICON)
    charButton:SetScript("OnClick", function() UI:Open("sets") end)
    Tooltip(charButton, "TrepArmory", "Open your sets, rules and the Armory Bar settings.")
    updateCharButton()
end

ns:RegisterCallback("CHARPANE_CHANGED", updateCharButton)

ns:RegisterCallback("LOGIN", function()
    if PaperDollFrame then
        local ok, err = pcall(addPaneButtons)
        if not ok then ns:Debug("Couldn't add character pane buttons: %s", tostring(err)) end
    end
    local ok, err = pcall(addCharButton)
    if not ok then ns:Debug("Couldn't add the character sheet button: %s", tostring(err)) end
end)

-- Addon compartment (the addon list button by the minimap).
function TrepArmory_OnCompartmentClick()
    UI:Toggle()
end
