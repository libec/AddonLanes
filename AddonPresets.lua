-- Addon presets side by side: every preset is a column, every addon a row, a check means
-- "on in this preset". Switching to a preset enables its checked addons, disables the rest
-- and reloads. Presets are account-wide; which preset is current is per character.
-- (In the code a preset is a "set".)
-- The code never names its own folder: renaming the addon = renaming the folder, the TOC
-- file and the TOC's SavedVariables / AddonCompartmentFunc lines.

local ADDON = ...
local DB_NAME, OPEN_FUNC, POPUP = ADDON .. "DB", ADDON .. "_OpenWindow", ADDON .. "_DELETE_SET"
local TITLE = C_AddOns.GetAddOnMetadata(ADDON, "Title") or ADDON
local ICON = "Interface\\AddOns\\" .. ADDON .. "\\Media\\Icon" -- from Media/Icon.svg
-- Layout. The name column grows with the window up to NAME_MAX; CHROME_W is the frame's
-- own border, inset padding and scrollbar around the grid.
local NAME_W, NAME_MAX, COL_W, NEW_W, ROW_H, HEAD_H = 220, 340, 92, 116, 24, 78
local CHROME_W, MIN_H, DEFAULT_H = 42, 380, 640
local PLUS, MINUS = "Interface\\Buttons\\UI-PlusButton-Up", "Interface\\Buttons\\UI-MinusButton-Up"

local db, applied, frame, refresh
local ADDONS, TOPS, KIDS, DEPS, BY_LOWER = {}, {}, {}, {}, {}
local expanded, filter = {}, ""

local function char() return UnitGUID("player") end -- what the game's own AddOns list uses
local function enabled(name) return C_AddOns.GetAddOnEnableState(name, char()) > 0 end
local function byLower(a, b) return a:lower() < b:lower() end

-- Installed addons, their required dependencies, and the fold: an addon whose name starts
-- with another installed addon's name sits under the shortest such name (EllesmereUI*).
local function scan()
    for i = 1, C_AddOns.GetNumAddOns() do
        local name = C_AddOns.GetAddOnInfo(i)
        BY_LOWER[name:lower()] = name
        DEPS[name] = { C_AddOns.GetAddOnDependencies(name) }
        if name ~= ADDON then ADDONS[#ADDONS + 1] = name end
    end
    table.sort(ADDONS, byLower)
    local rows = { ADDON }
    for _, n in ipairs(ADDONS) do rows[#rows + 1] = n end
    table.sort(rows, byLower)
    for _, n in ipairs(rows) do
        local root
        if n ~= ADDON then
            for _, o in ipairs(ADDONS) do
                if #o < #n and n:sub(1, #o) == o and (not root or #o < #root) then root = o end
            end
        end
        if root then
            KIDS[root] = KIDS[root] or {}
            table.insert(KIDS[root], n)
        else
            TOPS[#TOPS + 1] = n
        end
    end
end

-- The first required dependency that keeps `name` from loading in `set`:
-- returns its name and "off" (unchecked in the set) or "missing" (not installed).
local function blocker(set, name, depth)
    depth = depth or 0
    if depth > 8 then return end
    for _, dep in ipairs(DEPS[name] or {}) do
        local real = BY_LOWER[dep:lower()]
        if real then
            if real ~= ADDON and not set.on[real] then return real, "off" end
            local deeper, why = blocker(set, real, depth + 1)
            if deeper then return deeper, why end
        elseif not C_AddOns.DoesAddOnExist(dep) then -- Blizzard's own addons exist but aren't listed
            return dep, "missing"
        end
    end
end

-- Sets ------------------------------------------------------------------------------------
local function setById(id)
    for _, s in ipairs(db.sets) do if s.id == id then return s end end
end

local function setByName(name)
    for _, s in ipairs(db.sets) do if s.name:lower() == name:lower() then return s end end
end

local function activeSet() return setById(db.current[char()]) end

local function newSet(name, on)
    local s = { id = db.nextId, name = name, on = {} }
    for k in pairs(on) do s.on[k] = true end
    db.nextId = db.nextId + 1
    db.sets[#db.sets + 1] = s
    return s
end

-- The set that differs least from what is enabled right now.
local function closest()
    local best, bestDiff
    for _, s in ipairs(db.sets) do
        local d = 0
        for _, n in ipairs(ADDONS) do
            if (s.on[n] == true) ~= enabled(n) then d = d + 1 end
        end
        if not bestDiff or d < bestDiff then best, bestDiff = s, d end
    end
    return best
end

-- On in some presets, off in others.
local function differs(name)
    local first = db.sets[1].on[name] == true
    for _, s in ipairs(db.sets) do
        if (s.on[name] == true) ~= first then return true end
    end
    return false
end

-- Swaps `set` with its neighbour: dir -1 = one column left, 1 = right.
local function moveSet(set, dir)
    local sets = db.sets
    for i, s in ipairs(sets) do
        if s == set then
            if sets[i + dir] then sets[i], sets[i + dir] = sets[i + dir], s end
            return
        end
    end
end

local function setAddon(name, on)
    if on then C_AddOns.EnableAddOn(name, char()) else C_AddOns.DisableAddOn(name, char()) end
end

local function switchTo(set)
    for _, n in ipairs(ADDONS) do setAddon(n, set.on[n]) end
    db.current[char()] = set.id
    C_AddOns.SaveAddOns()
    ReloadUI()
end

-- Ticks or unticks `members` in `set`: all on -> all off, otherwise all on. In the current
-- set the change goes to the game right away and loads with the next reload.
local function toggle(set, members)
    local all = true
    for _, m in ipairs(members) do if not set.on[m] then all = false end end
    local live = set == activeSet()
    for _, m in ipairs(members) do
        set.on[m] = (not all) or nil
        if live then setAddon(m, not all) end
    end
    if live then C_AddOns.SaveAddOns() end
end

-- Rows shown for the search and the Only differences box: plain addons, folded families,
-- and this addon itself. `diff` = the row's addons are not the same in every preset.
local function entries()
    local list = {}
    local function hit(n)
        return (filter == "" or n:lower():find(filter, 1, true)) and (differs(n) or not db.diffOnly)
    end
    for _, n in ipairs(TOPS) do
        local kids = KIDS[n]
        if n == ADDON then
            if hit(n) then list[#list + 1] = { kind = "self", name = n, label = n .. "  |cff888888always on|r" } end
        elseif not kids then
            if hit(n) then list[#list + 1] = { kind = "addon", name = n, label = n, members = { n }, diff = differs(n) } end
        else
            local members, hits, diff = { n }, {}, false
            for _, k in ipairs(kids) do members[#members + 1] = k end
            for _, m in ipairs(members) do
                if hit(m) then hits[#hits + 1] = m end
                diff = diff or differs(m)
            end
            if #hits > 0 then
                local open = filter ~= "" or expanded[n]
                list[#list + 1] = { kind = "group", name = n, members = members, open = open, diff = diff,
                    label = n .. "  |cff888888" .. #members .. "|r" }
                if open then
                    for _, m in ipairs(hits) do
                        local label = m == n and (n .. " (core)") or (m:sub(#n + 1):gsub("^_", ""))
                        list[#list + 1] = { kind = "addon", name = m, label = label, members = { m }, indent = true,
                            diff = differs(m) }
                    end
                end
            end
        end
    end
    return list
end

-- Window ----------------------------------------------------------------------------------
local function tooltip(owner, text)
    owner:SetScript("OnEnter", function(self)
        local t = text
        if type(t) == "function" then t = t() end
        if not t then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(t, 1, 1, 1) -- the call shape other Forever addons use
        GameTooltip:Show()
    end)
    owner:SetScript("OnLeave", GameTooltip_Hide)
end

local function startRename(c)
    c.Name:Hide()
    c.Edit:SetText(c.set.name)
    c.Edit:Show()
    c.Edit:SetFocus()
    c.Edit:HighlightText()
end

local function endRename(c, keep)
    if not c.Edit:IsShown() then return end
    local name = strtrim(c.Edit:GetText())
    c.Edit:Hide() -- before ClearFocus: its OnEditFocusLost lands here again and must stop
    c.Edit:ClearFocus()
    if keep and name ~= "" then c.set.name = name end
    c.Name:Show()
    refresh()
end

local function headerCol(j)
    local head = frame.Head
    if head.cols[j] then return head.cols[j] end
    local c = CreateFrame("Frame", nil, head)
    c:SetSize(COL_W, HEAD_H)
    c.Bg = c:CreateTexture(nil, "BACKGROUND")
    c.Bg:SetAllPoints()
    c.Bg:SetColorTexture(1, 0.82, 0, 0.1)

    c.Name = CreateFrame("Button", nil, c)
    c.Name:SetSize(COL_W - 18, 28)
    c.Name:SetPoint("TOP", 0, -5)
    c.Name.Text = c.Name:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    c.Name.Text:SetAllPoints()
    c.Name.Text:SetMaxLines(2)
    c.Name:SetScript("OnClick", function() startRename(c) end)
    tooltip(c.Name, function() return c.set.name .. "\n|cffaaaaaaClick to rename|r" end)

    c.Edit = CreateFrame("EditBox", nil, c, "InputBoxTemplate")
    c.Edit:SetSize(COL_W - 18, 20)
    c.Edit:SetPoint("TOP", 3, -8)
    c.Edit:SetAutoFocus(false)
    c.Edit:SetMaxLetters(40)
    c.Edit:Hide()
    c.Edit:SetScript("OnEnterPressed", function() endRename(c, true) end)
    c.Edit:SetScript("OnEscapePressed", function() endRename(c, false) end)
    c.Edit:SetScript("OnEditFocusLost", function() endRename(c, true) end)

    c.Count = c:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    c.Count:SetPoint("TOP", 0, -35)
    for dir, side in pairs({ [-1] = "Prev", [1] = "Next" }) do -- ‹ › either side of the count
        local b = CreateFrame("Button", nil, c)
        b:SetSize(18, 18)
        b:SetPoint("TOP", dir * 34, -31)
        b:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. side .. "Page-Up")
        b:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. side .. "Page-Down")
        b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
        b:SetScript("OnClick", function() moveSet(c.set, dir); refresh() end)
        tooltip(b, dir < 0 and "Move left" or "Move right")
        c[side] = b
    end
    c.Badge = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    c.Badge:SetPoint("BOTTOM", 0, 12)
    c.Badge:SetText("CURRENT")
    c.Switch = CreateFrame("Button", nil, c, "UIPanelButtonTemplate")
    c.Switch:SetSize(72, 20)
    c.Switch:SetPoint("BOTTOM", 0, 7)
    c.Switch:SetText("Switch")
    c.Switch:SetScript("OnClick", function() switchTo(c.set) end)
    c.Del = CreateFrame("Button", nil, c, "UIPanelCloseButtonNoScripts")
    c.Del:SetSize(20, 20)
    c.Del:SetPoint("TOPRIGHT", 2, 2)
    c.Del:SetScript("OnClick", function() StaticPopup_Show(POPUP, c.set.name, nil, c.set) end)
    tooltip(c.Del, "Delete this preset")
    head.cols[j] = c
    return c
end

local function getRow(i)
    if frame.rows[i] then return frame.rows[i] end
    local r = CreateFrame("Frame", nil, frame.Child)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    r:SetPoint("RIGHT")
    if i % 2 == 0 then
        local stripe = r:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, 0.03)
    end
    r.Diff = r:CreateTexture(nil, "BACKGROUND", nil, 1) -- marks a row that differs: tint + gold edge
    r.Diff:SetAllPoints()
    r.Diff:SetColorTexture(1, 0.82, 0, 0.08)
    r.Edge = r:CreateTexture(nil, "ARTWORK")
    r.Edge:SetPoint("TOPLEFT")
    r.Edge:SetPoint("BOTTOMLEFT")
    r.Edge:SetWidth(3)
    r.Edge:SetColorTexture(0.79, 0.64, 0)
    r.Fold = CreateFrame("Button", nil, r)
    r.Fold:SetHeight(ROW_H)
    r.Fold:SetPoint("LEFT")
    r.Fold.Icon = r.Fold:CreateTexture(nil, "ARTWORK")
    r.Fold.Icon:SetSize(14, 14)
    r.Fold.Icon:SetPoint("LEFT", 4, 0)
    r.Fold:SetScript("OnClick", function() expanded[r.entry.name] = not expanded[r.entry.name]; refresh() end)
    r.Label = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    r.Label:SetJustifyH("LEFT")
    r.Label:SetWordWrap(false)
    r.cells = {}
    frame.rows[i] = r
    return r
end

local function getCell(r, j)
    if r.cells[j] then return r.cells[j] end
    local cb = CreateFrame("CheckButton", nil, r, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb.Dash = cb:CreateTexture(nil, "OVERLAY")
    cb.Dash:SetSize(10, 3)
    cb.Dash:SetPoint("CENTER")
    cb:SetMotionScriptsWhileDisabled(true)
    cb:SetScript("OnClick", function(self) toggle(self.set, r.entry.members); refresh() end)
    tooltip(cb, function() return cb.tip end)
    r.cells[j] = cb
    return cb
end

-- One checkbox: ticked = all members on, dash = some on, red = ticked but a required
-- dependency is off in this set (or not installed), so it won't load there.
local function paintCell(cb, e, s)
    if e.kind == "self" then
        cb:SetChecked(true)
        cb:Disable()
        cb.Dash:Hide()
        cb:GetCheckedTexture():SetVertexColor(1, 1, 1)
        cb.tip = ADDON .. " is always on, so you can always switch back."
        return
    end
    cb:Enable()
    local on, blocked, why = 0, 0, nil
    for _, m in ipairs(e.members) do
        if s.on[m] then
            on = on + 1
            local dep, reason = blocker(s, m)
            if dep then
                blocked = blocked + 1
                why = why or string.format("%s needs %s, which is %s.", m, dep,
                    reason == "missing" and "not installed" or "off in this preset")
            end
        end
    end
    local all = on == #e.members
    cb:SetChecked(all)
    cb.Dash:SetShown(on > 0 and not all)
    if why then
        cb:GetCheckedTexture():SetVertexColor(1, 0.25, 0.25)
        cb.Dash:SetColorTexture(1, 0.25, 0.25)
        cb.tip = "|cffff4040Won't load in " .. s.name .. "|r\n" .. why
            .. (blocked > 1 and ("\n(+" .. (blocked - 1) .. " more)") or "")
    else
        cb:GetCheckedTexture():SetVertexColor(1, 1, 1)
        cb.Dash:SetColorTexture(1, 0.82, 0)
        cb.tip = nil
    end
end

local EDGE = "|TInterface\\Buttons\\WHITE8X8:13:3:0:0:8:8:0:8:0:8:201:163:0|t" -- the row mark, inline

local function paintFoot(active)
    local changes, diff = 0, 0
    for _, n in ipairs(ADDONS) do
        if (active.on[n] == true) ~= applied[n] then changes = changes + 1 end
        if differs(n) then diff = diff + 1 end
    end
    local same = #ADDONS - diff
    frame.Reload:SetEnabled(changes > 0)
    frame.DiffOnly:SetChecked(db.diffOnly)
    if changes > 0 then
        frame.Msg:SetFormattedText("%d change%s to |cffffd100%s|r take effect after a reload.",
            changes, changes == 1 and "" or "s", active.name)
    elseif db.diffOnly then
        frame.Msg:SetFormattedText("Hiding |cffffd100%d|r addon%s that %s the same in every preset.",
            same, same == 1 and "" or "s", same == 1 and "is" or "are")
    else
        frame.Msg:SetFormattedText("%s  |cffffd100%d|r addon%s differ%s between presets. |cff9a9080Switch turns a preset on and reloads.|r",
            EDGE, diff, diff == 1 and "" or "s", diff == 1 and "s" or "")
    end
end

refresh = function() -- may widen the window, which runs refresh once more at the new width
    if not (frame and frame.Body:IsVisible()) then return end
    local sets, active = db.sets, activeSet()
    local host = frame.Body:GetParent() -- the window, or the Options > AddOns page
    local minW = CHROME_W + NAME_W + #sets * COL_W + NEW_W
    if host == frame then
        frame:SetResizeBounds(minW, MIN_H)
        if frame:GetWidth() < minW then frame:SetWidth(minW) end -- a new preset widens the window
    end
    local gridW = host:GetWidth() - CHROME_W
    -- ponytail: the Options page can't widen, so with many presets its right columns are clipped;
    -- scroll sideways there if people keep that many.
    local nameW = math.max(120, math.min(NAME_MAX, gridW - #sets * COL_W - NEW_W))
    frame.Child:SetWidth(gridW)
    frame.Current:SetText("Current preset: |cffffffff" .. active.name .. "|r")
    frame.Who:SetText((UnitName("player") or "") .. " - switching applies to this character")

    local head, ai = frame.Head, 1
    for j, s in ipairs(sets) do
        local c, isActive = headerCol(j), s == active
        if isActive then ai = j end
        c.set = s
        c:ClearAllPoints()
        c:SetPoint("TOPLEFT", nameW + (j - 1) * COL_W, 0)
        c:Show()
        c.Name.Text:SetText(s.name)
        c.Name.Text:SetTextColor(1, isActive and 0.82 or 1, isActive and 0 or 1)
        local n = 0
        for _, a in ipairs(ADDONS) do if s.on[a] then n = n + 1 end end
        c.Count:SetText(n .. " on")
        c.Bg:SetShown(isActive)
        c.Badge:SetShown(isActive)
        c.Switch:SetShown(not isActive)
        c.Del:SetShown(not isActive)
        c.Prev:SetShown(j > 1)
        c.Next:SetShown(j < #sets)
    end
    for j = #sets + 1, #head.cols do head.cols[j]:Hide() end
    head.New:ClearAllPoints()
    head.New:SetPoint("TOPLEFT", nameW + #sets * COL_W + 6, -10)

    local child = frame.Child
    child.ActiveBg:ClearAllPoints()
    child.ActiveBg:SetPoint("TOPLEFT", nameW + (ai - 1) * COL_W, 0)
    child.ActiveBg:SetPoint("BOTTOMLEFT", nameW + (ai - 1) * COL_W, 0)
    child.ActiveBg:SetWidth(COL_W)

    local list = entries()
    for i, e in ipairs(list) do
        local r = getRow(i)
        r.entry = e
        r:Show()
        r.Fold:SetWidth(nameW)
        r.Fold:SetShown(e.kind == "group")
        if e.kind == "group" then r.Fold.Icon:SetTexture(e.open and MINUS or PLUS) end
        local x = e.indent and 34 or 22
        r.Label:ClearAllPoints()
        r.Label:SetPoint("LEFT", x, 0)
        r.Label:SetWidth(nameW - x - 6)
        r.Label:SetText(e.label)
        if e.indent or e.kind == "self" then r.Label:SetTextColor(0.75, 0.72, 0.66) else r.Label:SetTextColor(1, 1, 1) end
        local mark = e.diff and not db.diffOnly -- with the box ticked every row differs
        r.Diff:SetShown(mark)
        r.Edge:SetShown(mark)
        for j, s in ipairs(sets) do
            local cb = getCell(r, j)
            cb.set = s
            cb:ClearAllPoints()
            cb:SetPoint("CENTER", r, "LEFT", nameW + (j - 0.5) * COL_W, 0)
            cb:Show()
            paintCell(cb, e, s)
        end
        for j = #sets + 1, #r.cells do r.cells[j]:Hide() end
    end
    for i = #list + 1, #frame.rows do frame.rows[i]:Hide() end
    child:SetHeight(math.max(1, #list * ROW_H))
    paintFoot(active)
end

local function build()
    frame = CreateFrame("Frame", ADDON .. "Frame", UIParent, "ButtonFrameTemplate")
    if frame.SetPortraitToAsset then
        frame:SetPortraitToAsset(ICON)
    elseif ButtonFrameTemplate_HidePortrait then
        ButtonFrameTemplate_HidePortrait(frame)
    end
    local size = db.size or {}
    frame:SetSize(size[1] or 0, size[2] or DEFAULT_H) -- width 0 = narrowest that fits, set by refresh
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("HIGH") -- below StaticPopup (DIALOG), so the delete prompt shows on top
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:SetResizable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    if frame.SetTitle then frame:SetTitle(TITLE) end
    tinsert(UISpecialFrames, frame:GetName()) -- Esc closes it

    -- Everything but the window chrome lives in `body`, which dock() moves between the window
    -- and the Options > AddOns page.
    local body = CreateFrame("Frame", nil, frame)
    body:SetAllPoints()
    body:SetClipsChildren(true)
    frame.Body = body

    -- Header band between the title bar and the inset: current preset, character, search.
    frame.Inset:SetParent(body)
    frame.Inset:ClearAllPoints()
    frame.Inset:SetPoint("TOPLEFT", 4, -66)
    frame.Inset:SetPoint("BOTTOMRIGHT", -6, 26) -- the template's own bottom: 26 px button bar below
    frame.Current = body:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    frame.Current:SetPoint("TOPLEFT", 14, -29)
    frame.Who = body:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    frame.Who:SetPoint("TOPLEFT", frame.Current, "BOTTOMLEFT", 0, -3)
    local search = CreateFrame("EditBox", nil, body, "SearchBoxTemplate")
    search:SetSize(180, 20)
    search:SetPoint("TOPRIGHT", -14, -36)
    search:HookScript("OnTextChanged", function(self) filter = self:GetText():lower(); refresh() end)

    -- Grid inside the inset: column headers, then the scrolling rows.
    local head = CreateFrame("Frame", nil, body)
    head:SetPoint("TOPLEFT", frame.Inset, "TOPLEFT", 6, -4)
    head:SetPoint("TOPRIGHT", frame.Inset, "TOPRIGHT", -26, -4)
    head:SetHeight(HEAD_H)
    head.cols = {}
    frame.Head = head
    local label = head:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    label:SetPoint("BOTTOMLEFT", 8, 6)
    label:SetText("ADDON")
    local line = head:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.42, 0.35, 0.23, 0.9)
    line:SetHeight(1)
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    head.New = CreateFrame("Button", nil, head, "UIPanelButtonTemplate")
    head.New:SetSize(NEW_W - 12, 22)
    head.New:SetText("+ New preset")
    head.New:SetScript("OnClick", function()
        local name, i = "New preset", 2
        while setByName(name) do name, i = "New preset " .. i, i + 1 end
        newSet(name, activeSet().on) -- starts as a copy of the current preset
        refresh()
        startRename(head.cols[#db.sets])
    end)

    local scroll = CreateFrame("ScrollFrame", nil, body, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -2)
    scroll:SetPoint("BOTTOMRIGHT", frame.Inset, "BOTTOMRIGHT", -26, 30)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(1, 1)
    scroll:SetScrollChild(child)
    child.ActiveBg = child:CreateTexture(nil, "BACKGROUND")
    child.ActiveBg:SetColorTexture(1, 0.82, 0, 0.06)
    frame.Child, frame.rows = child, {}

    -- Message strip along the bottom of the inset, one line.
    local rule = body:CreateTexture(nil, "ARTWORK")
    rule:SetColorTexture(0.42, 0.35, 0.23, 0.6)
    rule:SetHeight(1)
    rule:SetPoint("BOTTOMLEFT", frame.Inset, "BOTTOMLEFT", 6, 28)
    rule:SetPoint("BOTTOMRIGHT", frame.Inset, "BOTTOMRIGHT", -6, 28)
    frame.Msg = body:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.Msg:SetPoint("LEFT", frame.Inset, "BOTTOMLEFT", 12, 14)
    frame.Msg:SetPoint("RIGHT", frame.Inset, "BOTTOMRIGHT", -12, 14)
    frame.Msg:SetJustifyH("LEFT")
    frame.Msg:SetWordWrap(false)

    -- Button bar below the inset; the resize grip takes the corner.
    local function barButton(text, width, onClick)
        local b = CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
        b:SetSize(width, 22)
        b:SetText(text)
        b:SetScript("OnClick", onClick)
        return b
    end
    frame.Reload = barButton("Reload UI", 110, function() switchTo(activeSet()) end)
    frame.Reload:SetPoint("BOTTOMRIGHT", -22, 4)
    local diffLabel = body:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    diffLabel:SetPoint("RIGHT", frame.Reload, "LEFT", -14, 0)
    diffLabel:SetText("Only differences")
    frame.DiffOnly = CreateFrame("CheckButton", nil, body, "UICheckButtonTemplate")
    frame.DiffOnly:SetSize(24, 24)
    frame.DiffOnly:SetPoint("RIGHT", diffLabel, "LEFT", -1, 0)
    frame.DiffOnly:SetHitRectInsets(0, -(diffLabel:GetStringWidth() + 2), 0, 0) -- the label clicks too
    frame.DiffOnly:SetScript("OnClick", function(self) db.diffOnly = self:GetChecked() or nil; refresh() end)
    tooltip(frame.DiffOnly, "Hide addons that are on in every preset, or off in every preset")

    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -3, 3)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing()
        db.size = { frame:GetWidth(), frame:GetHeight() }
    end)
    body:SetScript("OnSizeChanged", function() refresh() end) -- last: refresh needs all of the above
end

local function dock(host)
    frame.Body:SetParent(host)
    frame.Body:ClearAllPoints()
    frame.Body:SetAllPoints()
    frame.Current:SetPoint("TOPLEFT", host == frame and 62 or 14, -29) -- clear of the window's portrait
end

local function openWindow(stayOpen)
    if not db then return end
    if not frame then build() end
    if frame:IsShown() and not stayOpen then frame:Hide() return end
    if frame.Body:GetParent() ~= frame and frame.Body:IsVisible() then HideUIPanel(SettingsPanel) end -- take it off the Options page
    dock(frame)
    frame:Show()
    frame:Raise()
    refresh()
end

StaticPopupDialogs[POPUP] = {
    text = "Delete the preset \"%s\"?",
    button1 = DELETE,
    button2 = CANCEL,
    OnAccept = function(_, set)
        for i, s in ipairs(db.sets) do
            if s == set then table.remove(db.sets, i) break end
        end
        refresh()
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    showAlert = true,
}

-- Options > AddOns page: the window's grid itself, moved onto the page while it shows.
local function optionsPage()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
    local panel = CreateFrame("Frame")
    panel.name = TITLE
    panel:SetScript("OnShow", function(self)
        if not db then return end
        if not frame then build() end
        frame:Hide() -- one grid: the page takes it from the window
        dock(self)
        refresh()
    end)
    Settings.RegisterAddOnCategory(Settings.RegisterCanvasLayoutCategory(panel, TITLE))
end

-- Minimap button through LibDBIcon (bundled in Libs/), so minimap button collectors such
-- as EllesmereUI's pick it up. Its position lives in db.minimap.
local function minimapButton()
    local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
    local DBIcon = LibStub and LibStub("LibDBIcon-1.0", true)
    if not (LDB and DBIcon) then return end
    local launcher = LDB:NewDataObject(ADDON, {
        type = "launcher",
        label = TITLE,
        icon = ICON,
        OnClick = function() openWindow() end,
        OnTooltipShow = function(tt)
            tt:AddLine(TITLE)
            local s = activeSet()
            if s then tt:AddLine("Current preset: " .. s.name, 1, 1, 1) end
            tt:AddLine("Click to open", 0.2, 1, 0.2)
        end,
    })
    db.minimap = db.minimap or {}
    DBIcon:Register(ADDON, launcher, db.minimap)
end

local function init()
    _G[DB_NAME] = _G[DB_NAME] or {}
    db = _G[DB_NAME]
    db.sets, db.current, db.seen = db.sets or {}, db.current or {}, db.seen or {}
    db.nextId = db.nextId or 1
    scan()
    if #db.sets == 0 then -- first open: one preset holding what is on now
        local on = {}
        for _, n in ipairs(ADDONS) do
            db.seen[n] = true
            if enabled(n) then on[n] = true end
        end
        newSet("Default", on)
    end
    if not activeSet() then db.current[char()] = closest().id end
    local active = activeSet()
    applied = {}
    for _, n in ipairs(ADDONS) do
        applied[n] = enabled(n)
        if not db.seen[n] then -- installed since last time: goes into the preset you are in
            db.seen[n] = true
            if applied[n] then active.on[n] = true end
        end
    end
    minimapButton()
end

_G[OPEN_FUNC] = function() openWindow() end

_G["SLASH_" .. ADDON:upper() .. "1"] = "/" .. ADDON:lower()
SlashCmdList[ADDON:upper()] = function(msg) -- a preset's name switches to it; anything else opens the window
    local set = db and setByName(strtrim(msg or ""))
    if set then switchTo(set) else openWindow() end
end

optionsPage()
local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", init)

_G[ADDON] = { -- for tests/offline.lua
    init = init, open = function() openWindow(true) end, entries = entries,
    blocker = blocker, toggle = toggle, switchTo = switchTo, newSet = newSet, moveSet = moveSet,
    activeSet = activeSet, tops = TOPS, kids = KIDS,
}
