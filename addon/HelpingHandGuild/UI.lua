local G = HelpingHandGuild

local frame, searchBox, scrollFrame, scrollChild, emptyText, footerText, launcherIcon
local selectTab
local tabButtons = {}
local activeTab = "bank"
local searchQuery = ""
local rowPool = {}

local TABS = {
    { id = "bank", label = "Bank" },
    { id = "liquidation", label = "Liquidation" },
    { id = "crafters", label = "Crafters" },
    { id = "members", label = "Members" },
    { id = "activity", label = "Activity" },
    { id = "guild", label = "Guild" },
}

local QUALITY_RGB = {
    [0] = { 0.62, 0.62, 0.62 },
    [1] = { 0.92, 0.89, 0.80 },
    [2] = { 0.29, 0.85, 0.29 },
    [3] = { 0.31, 0.64, 1.00 },
    [4] = { 0.78, 0.49, 1.00 },
    [5] = { 1.00, 0.61, 0.16 },
}

local STANDING_COLORS = {
    Exalted = QUALITY_RGB[5],
    Revered = QUALITY_RGB[4],
    Honored = QUALITY_RGB[3],
    Friendly = QUALITY_RGB[2],
    Neutral = QUALITY_RGB[0],
}

local function qualityRGB(q)
    if type(GetItemQualityColor) == "function" and type(q) == "number" then
        local ok, r, g, b = pcall(GetItemQualityColor, q)
        if ok and r then return r, g, b end
    end
    if q == 4 then return 0.64, 0.21, 0.93 end
    if q == 3 then return 0.00, 0.44, 0.87 end
    if q == 2 then return 0.12, 1.00, 0.00 end
    if q == 0 then return 0.62, 0.62, 0.62 end
    return 0.96, 0.96, 0.96
end

local function releaseRows()
    for _, row in ipairs(rowPool) do
        row:Hide()
        row:SetScript("OnClick", nil)
        row:SetScript("OnEnter", nil)
        row:SetScript("OnLeave", nil)
    end
end

local function acquireRow(index, height)
    local row = rowPool[index]
    if not row then
        row = CreateFrame("Button", nil, scrollChild)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")

        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints()

        row.hl = row:CreateTexture(nil, "HIGHLIGHT")
        row.hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        row.hl:SetBlendMode("ADD")
        row.hl:SetAllPoints()

        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(20, 20)
        row.icon:SetPoint("LEFT", row, "LEFT", 6, 0)
        row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

        row.left = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.left:SetPoint("LEFT", row, "LEFT", 32, 0)
        row.left:SetJustifyH("LEFT")
        row.left:SetWordWrap(false)

        row.mid = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        row.mid:SetJustifyH("LEFT")
        row.mid:SetWordWrap(false)

        row.right = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.right:SetPoint("RIGHT", row, "RIGHT", -8, 0)
        row.right:SetJustifyH("RIGHT")
        row.right:SetWordWrap(false)

        rowPool[index] = row
    end

    row:SetHeight(height or 26)
    row:SetWidth(scrollChild:GetWidth())
    if index % 2 == 0 then
        row.bg:SetColorTexture(1, 1, 1, 0.035)
    else
        row.bg:SetColorTexture(0, 0, 0, 0)
    end
    row.icon:Hide()
    row.left:SetText("")
    row.mid:SetText("")
    row.right:SetText("")
    row.left:SetTextColor(0.95, 0.95, 0.95)
    row.mid:SetTextColor(0.75, 0.72, 0.64)
    row.right:SetTextColor(0.88, 0.85, 0.78)
    row:Show()
    return row
end

local function showTooltip(owner, buildFn)
    if not GameTooltip then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    buildFn(GameTooltip)
    GameTooltip:Show()
end

local function hideTooltip()
    if GameTooltip then GameTooltip:Hide() end
end

local function renderBank(q)
    local items = G.Data().bank or {}
    local shown = 0
    local y = 0
    for _, item in ipairs(items) do
        local name = G.GetItemName(item)
        local hay = (name .. " " .. tostring(item.cls or "") .. " " .. tostring(item.loc or "") .. " " .. tostring(item.donor or "")):lower()
        if q == "" or hay:find(q, 1, true) then
            shown = shown + 1
            local row = acquireRow(shown, 26)
            row:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -y)
            y = y + 26

            local tex = G.GetItemIcon(item.itemId)
            if tex then
                row.icon:SetTexture(tex)
                row.icon:Show()
                row.left:SetPoint("LEFT", row, "LEFT", 32, 0)
            else
                row.left:SetPoint("LEFT", row, "LEFT", 8, 0)
            end
            row.left:SetWidth(235)
            local r, g, b = qualityRGB(item.q)
            row.left:SetTextColor(r, g, b)
            row.left:SetText(name)

            row.mid:ClearAllPoints()
            row.mid:SetPoint("LEFT", row, "LEFT", 274, 0)
            row.mid:SetWidth(145)
            row.mid:SetText(item.loc or "")

            row.right:SetText("x" .. tostring(item.count or 1))

            local captured = item
            row:SetScript("OnEnter", function(self)
                showTooltip(self, function(tip)
                    local linked = false
                    if captured.itemId and tip.SetHyperlink then
                        linked = pcall(tip.SetHyperlink, tip, G.BuildItemString(captured.itemId, captured.suffixId, captured.enchantId))
                    end
                    if not linked and captured.itemId and tip.SetItemByID then
                        linked = pcall(tip.SetItemByID, tip, captured.itemId)
                    end
                    if not linked then
                        tip:AddLine(captured.name or "Item", r, g, b)
                    end
                    tip:AddLine(" ")
                    tip:AddDoubleLine("Guild Bank Stock:", tostring(captured.count or 1), 0.85, 0.72, 0.36, 1, 1, 1)
                    if captured.loc and captured.loc ~= "" then
                        tip:AddDoubleLine("Location:", captured.loc, 0.75, 0.72, 0.64, 0.95, 0.95, 0.95)
                    end
                    if captured.donor and captured.donor ~= "" then
                        tip:AddDoubleLine("Donated by:", captured.donor, 0.75, 0.72, 0.64, 0.95, 0.95, 0.95)
                    end
                    if type(captured.ageDays) == "number" then
                        tip:AddDoubleLine("In bank:", G.FormatAge(captured.ageDays), 0.75, 0.72, 0.64, 0.95, 0.95, 0.95)
                    end
                    tip:AddLine("Shift-click to link in chat", 0.55, 0.55, 0.58)
                end)
            end)
            row:SetScript("OnLeave", hideTooltip)
            row:SetScript("OnClick", function()
                if IsShiftKeyDown and IsShiftKeyDown() then
                    local link = G.GetItemLink(captured)
                    if link then G.InsertChatLink(link) end
                end
            end)
        end
    end
    return shown, y, "No guild bank items match your search."
end

local function renderLiquidation(q)
    local d = G.Data()
    local items = d.bank or {}
    local liqDays = (type(d.summary) == "table" and tonumber(d.summary.liquidationDays)) or 7
    local hasExplicitFlag = (type(d.summary) == "table" and type(d.summary.liquidationCount) == "number")
    if not hasExplicitFlag then
        for _, item in ipairs(items) do
            if item.liq == true then
                hasExplicitFlag = true
                break
            end
        end
    end

    local eligible = {}
    for _, item in ipairs(items) do
        local isLiq = false
        if hasExplicitFlag then
            isLiq = item.liq == true
        elseif type(item.ageDays) == "number" then
            isLiq = item.ageDays >= liqDays
        end
        if isLiq then
            eligible[#eligible + 1] = item
        end
    end
    table.sort(eligible, function(a, b)
        local aa = tonumber(a.ageDays) or 0
        local ba = tonumber(b.ageDays) or 0
        if aa ~= ba then return aa > ba end
        return G.GetItemName(a):lower() < G.GetItemName(b):lower()
    end)

    local shown = 0
    local y = 0
    for _, item in ipairs(eligible) do
        local name = G.GetItemName(item)
        local hay = (name .. " " .. tostring(item.cls or "") .. " " .. tostring(item.loc or "") .. " " .. tostring(item.donor or "")):lower()
        if q == "" or hay:find(q, 1, true) then
            shown = shown + 1
            local row = acquireRow(shown, 26)
            row:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -y)
            y = y + 26

            local tex = G.GetItemIcon(item.itemId)
            if tex then
                row.icon:SetTexture(tex)
                row.icon:Show()
                row.left:SetPoint("LEFT", row, "LEFT", 32, 0)
            else
                row.left:SetPoint("LEFT", row, "LEFT", 8, 0)
            end
            row.left:SetWidth(240)
            local r, g, b = qualityRGB(item.q)
            row.left:SetTextColor(r, g, b)
            row.left:SetText(name)

            row.mid:ClearAllPoints()
            row.mid:SetPoint("LEFT", row, "LEFT", 278, 0)
            row.mid:SetWidth(145)
            row.mid:SetText(item.loc or "")

            local ageStr = G.FormatAge(item.ageDays or 0)
            local cntStr = "x" .. tostring(item.count or 1)
            row.right:SetTextColor(0.98, 0.78, 0.36)
            row.right:SetText(ageStr .. " · " .. cntStr)

            local captured = item
            row:SetScript("OnEnter", function(self)
                showTooltip(self, function(tip)
                    local linked = false
                    if captured.itemId and tip.SetHyperlink then
                        linked = pcall(tip.SetHyperlink, tip, G.BuildItemString(captured.itemId, captured.suffixId, captured.enchantId))
                    end
                    if not linked and captured.itemId and tip.SetItemByID then
                        linked = pcall(tip.SetItemByID, tip, captured.itemId)
                    end
                    if not linked then
                        tip:AddLine(name or "Item", r, g, b)
                    end
                    tip:AddLine(" ")
                    tip:AddLine("Eligible for liquidation (" .. tostring(liqDays) .. "d+ in bank)", 0.98, 0.78, 0.36)
                    tip:AddDoubleLine("Guild Bank Stock:", tostring(captured.count or 1), 0.85, 0.72, 0.36, 1, 1, 1)
                    if captured.loc and captured.loc ~= "" then
                        tip:AddDoubleLine("Location:", captured.loc, 0.75, 0.72, 0.64, 0.95, 0.95, 0.95)
                    end
                    if captured.donor and captured.donor ~= "" then
                        tip:AddDoubleLine("Donated by:", captured.donor, 0.75, 0.72, 0.64, 0.95, 0.95, 0.95)
                    end
                    if type(captured.ageDays) == "number" then
                        tip:AddDoubleLine("In bank:", G.FormatAge(captured.ageDays), 0.75, 0.72, 0.64, 0.98, 0.78, 0.36)
                    end
                    tip:AddLine("Shift-click to link in chat", 0.55, 0.55, 0.58)
                end)
            end)
            row:SetScript("OnLeave", hideTooltip)
            row:SetScript("OnClick", function()
                if IsShiftKeyDown and IsShiftKeyDown() then
                    local link = G.GetItemLink(captured)
                    if link then G.InsertChatLink(link) end
                end
            end)
        end
    end
    return shown, y, "No guild bank items are currently over " .. tostring(liqDays) .. "d old."
end

local function renderCrafters(q)
    local recipes = G.Data().recipes or {}
    local online = G.OnlineMap()
    local shown = 0
    local y = 0
    for _, rec in ipairs(recipes) do
        local crafters = rec.crafters or {}
        local crafterNames = {}
        local firstOnline = nil
        local firstAny = nil
        for _, c in ipairs(crafters) do
            local cname = type(c) == "table" and c.name or tostring(c)
            if not firstAny then firstAny = cname end
            if online[G.Norm(cname)] then
                if not firstOnline then firstOnline = cname end
                crafterNames[#crafterNames + 1] = "|cff6be07a" .. cname .. "|r"
            else
                crafterNames[#crafterNames + 1] = cname
            end
        end
        local hay = (tostring(rec.name or "") .. " " .. tostring(rec.prof or "") .. " " .. table.concat(crafterNames, " ")):lower()
        if q == "" or hay:find(q, 1, true) then
            shown = shown + 1
            local row = acquireRow(shown, 26)
            row:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -y)
            y = y + 26

            row.left:SetPoint("LEFT", row, "LEFT", 8, 0)
            row.left:SetWidth(220)
            row.left:SetTextColor(1.0, 0.88, 0.55)
            row.left:SetText(rec.name or "")

            row.mid:ClearAllPoints()
            row.mid:SetPoint("LEFT", row, "LEFT", 234, 0)
            row.mid:SetWidth(105)
            row.mid:SetText(rec.prof or "")

            row.right:SetText(firstOnline and ("|cff6be07a●|r " .. firstOnline .. (#crafters > 1 and (" +" .. (#crafters - 1)) or "")) or (firstAny and (firstAny .. (#crafters > 1 and (" +" .. (#crafters - 1)) or "")) or ""))

            local captured = rec
            local target = firstOnline or firstAny
            row:SetScript("OnEnter", function(self)
                showTooltip(self, function(tip)
                    tip:AddLine(captured.name or "Recipe", 1.0, 0.88, 0.55)
                    if captured.prof then
                        tip:AddLine(captured.prof, 0.75, 0.72, 0.64)
                    end
                    tip:AddLine(" ")
                    for _, c in ipairs(captured.crafters or {}) do
                        local cname = type(c) == "table" and c.name or tostring(c)
                        local rankStr = type(c) == "table" and c.rank and ("(" .. c.rank .. ")") or ""
                        local isOn = online[G.Norm(cname)]
                        tip:AddDoubleLine(cname, (isOn and "Online " or "") .. rankStr, isOn and 0.42 or 0.9, isOn and 0.88 or 0.9, isOn and 0.48 or 0.9, 0.75, 0.75, 0.75)
                    end
                    if target then
                        tip:AddLine(" ")
                        tip:AddLine("Click to whisper " .. target, 0.55, 0.85, 0.55)
                    end
                end)
            end)
            row:SetScript("OnLeave", hideTooltip)
            row:SetScript("OnClick", function()
                if target then
                    G.Whisper(target, "Hey! Any chance you could craft " .. (captured.name or "this") .. "?")
                end
            end)
        end
    end
    return shown, y, "No guild recipes match your search."
end

local function renderMembers(q)
    local members = G.Data().members or {}
    local online = G.OnlineMap()
    local shown = 0
    local y = 0
    for _, m in ipairs(members) do
        local hay = (tostring(m.name or "") .. " " .. tostring(m.main or "") .. " " .. tostring(m.standing or "") .. " " .. tostring(m.plug or "") .. " " .. table.concat(m.titles or {}, " ")):lower()
        if q == "" or hay:find(q, 1, true) then
            shown = shown + 1
            local row = acquireRow(shown, 26)
            row:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -y)
            y = y + 26

            local isOn = online[G.Norm(m.name)]
            row.left:SetPoint("LEFT", row, "LEFT", 8, 0)
            row.left:SetWidth(200)
            row.left:SetText((isOn and "|cff6be07a●|r " or "|cff666666○|r ") .. (m.name or ""))

            row.mid:ClearAllPoints()
            row.mid:SetPoint("LEFT", row, "LEFT", 214, 0)
            row.mid:SetWidth(145)
            local sub = (m.main and m.main ~= "" and G.Norm(m.main) ~= G.Norm(m.name)) and ("Alt of " .. m.main) or (m.rank or "")
            row.mid:SetText(sub)

            local st = m.standing or "Neutral"
            local sc = (type(m.repQ) == "number" and QUALITY_RGB[m.repQ]) or STANDING_COLORS[st] or STANDING_COLORS.Neutral
            row.right:SetTextColor(sc[1], sc[2], sc[3])
            row.right:SetText(st .. (type(m.rep) == "number" and m.rep > 0 and (" (" .. m.rep .. ")") or ""))

            local captured = m
            row:SetScript("OnEnter", function(self)
                showTooltip(self, function(tip)
                    tip:AddLine(captured.name or "Member", 1, 0.88, 0.55)
                    if captured.rank and captured.rank ~= "" then
                        tip:AddLine(captured.rank .. (captured.level and (" · Level " .. captured.level) or ""), 0.82, 0.80, 0.75)
                    end
                    tip:AddDoubleLine("Guild Standing:", (captured.standing or "Neutral") .. " (" .. tostring(captured.rep or 0) .. " pts)", 0.75, 0.72, 0.64, sc[1], sc[2], sc[3])
                    if type(captured.donated) == "string" and captured.donated ~= "" then
                        local dc = (type(captured.donatedQ) == "number" and QUALITY_RGB[captured.donatedQ]) or QUALITY_RGB[2]
                        tip:AddDoubleLine("Bank Contributions:", captured.donated, 0.75, 0.72, 0.64, dc[1], dc[2], dc[3])
                    end
                    if type(captured.net) == "string" and captured.net ~= "" then
                        local nc = captured.netNeg and { 0.94, 0.54, 0.49 } or ((type(captured.donatedQ) == "number" and QUALITY_RGB[captured.donatedQ]) or QUALITY_RGB[2])
                        tip:AddDoubleLine("Net Contribution:", captured.net, 0.75, 0.72, 0.64, nc[1], nc[2], nc[3])
                    end
                    if captured.main and captured.main ~= "" and G.Norm(captured.main) ~= G.Norm(captured.name) then
                        tip:AddDoubleLine("Primary Character:", captured.main, 0.75, 0.72, 0.64, 0.95, 0.90, 0.75)
                    end
                    if type(captured.titles) == "table" and #captured.titles > 0 then
                        tip:AddLine("Titles: " .. table.concat(captured.titles, ", "), 0.48, 0.77, 0.88, true)
                    end
                    if type(captured.plug) == "string" and captured.plug ~= "" then
                        tip:AddLine(" ")
                        tip:AddLine("\"" .. captured.plug .. "\"", 0.92, 0.88, 0.78, true)
                    end
                    tip:AddLine(" ")
                    tip:AddLine("Click to whisper", 0.55, 0.85, 0.55)
                end)
            end)
            row:SetScript("OnLeave", hideTooltip)
            row:SetScript("OnClick", function()
                G.Whisper(captured.name)
            end)
        end
    end
    return shown, y, "No guild members match your search."
end

local copyFrame, copyEditBox
local function openMacroCopyBox(title, body)
    if not copyFrame then
        local cf = CreateFrame("Frame", "HelpingHandGuildCopyFrame", UIParent, "BasicFrameTemplateWithInset")
        cf:SetSize(460, 180)
        cf:SetPoint("CENTER")
        cf:SetFrameStrata("DIALOG")
        cf:SetMovable(true)
        cf:EnableMouse(true)
        cf:RegisterForDrag("LeftButton")
        cf:SetScript("OnDragStart", cf.StartMoving)
        cf:SetScript("OnDragStop", cf.StopMovingOrSizing)
        if UISpecialFrames then table.insert(UISpecialFrames, "HelpingHandGuildCopyFrame") end

        local sf = CreateFrame("ScrollFrame", "HelpingHandGuildCopyScroll", cf, "UIPanelScrollFrameTemplate")
        sf:SetPoint("TOPLEFT", cf, "TOPLEFT", 14, -34)
        sf:SetPoint("BOTTOMRIGHT", cf, "BOTTOMRIGHT", -32, 30)

        local eb = CreateFrame("EditBox", nil, sf)
        eb:SetMultiLine(true)
        eb:SetFontObject("ChatFontNormal")
        eb:SetWidth(400)
        eb:SetAutoFocus(true)
        eb:SetScript("OnEscapePressed", function() cf:Hide() end)
        sf:SetScrollChild(eb)

        local hint = cf:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        hint:SetPoint("BOTTOMLEFT", cf, "BOTTOMLEFT", 14, 10)
        hint:SetText("Press Ctrl+C / Cmd+C to copy, then paste into /macro (Esc to close)")
        hint:SetTextColor(0.75, 0.72, 0.64)

        copyEditBox = eb
        copyFrame = cf
    end
    if copyFrame.TitleText then copyFrame.TitleText:SetText(title or "Copy Macro") end
    copyEditBox:SetText(body or "")
    copyFrame:Show()
    copyEditBox:SetFocus()
    copyEditBox:HighlightText()
end

local function renderActivity(q)
    local feed = G.Data().activity or {}
    local shown = 0
    local y = 0
    for _, ev in ipairs(feed) do
        local isThanks = ev.kind == "thanks"
        local title = isThanks
            and (tostring(ev.actor or "Member") .. " -> " .. tostring(ev.target or "Guild"))
            or (tostring(ev.actor or "Member") .. " donated")
        local detail = tostring(ev.summary or "")
        local hay = (title .. " " .. detail .. " " .. tostring(ev.kind or "")):lower()
        if q == "" or hay:find(q, 1, true) then
            shown = shown + 1
            local row = acquireRow(shown, 28)
            row:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -y)
            y = y + 28

            row.left:SetPoint("LEFT", row, "LEFT", 8, 0)
            row.left:SetWidth(185)
            if isThanks then
                row.left:SetTextColor(1.0, 0.88, 0.55)
            else
                row.left:SetTextColor(0.29, 0.85, 0.29)
            end
            row.left:SetText(title)

            row.mid:ClearAllPoints()
            row.mid:SetPoint("LEFT", row, "LEFT", 198, 0)
            row.mid:SetWidth(215)
            row.mid:SetText(detail)

            row.right:SetTextColor(0.68, 0.66, 0.60)
            row.right:SetText(G.FormatAge(ev.ageDays or 0))

            local captured = ev
            local capTitle = title
            row:SetScript("OnEnter", function(self)
                showTooltip(self, function(tip)
                    tip:AddLine(capTitle, isThanks and 1.0 or 0.29, isThanks and 0.88 or 0.85, isThanks and 0.55 or 0.29)
                    tip:AddLine(isThanks and "Guild Thank-You" or "Bank Donation", 0.72, 0.70, 0.64)
                    tip:AddLine(" ")
                    tip:AddLine(tostring(captured.summary or ""), 0.95, 0.94, 0.90, true)
                    if type(captured.ageDays) == "number" then
                        tip:AddLine(" ")
                        tip:AddLine("Recorded " .. (captured.ageDays == 0 and "today" or (captured.ageDays .. "d ago")), 0.62, 0.60, 0.55)
                    end
                end)
            end)
            row:SetScript("OnLeave", hideTooltip)
        end
    end
    return shown, y, "No recent guild activity synced yet."
end

local function renderGuild(q)
    local d = G.Data()
    local shown = 0
    local y = 0

    local function addEntry(title, kind, body, onClickFn, hintText)
        local hay = (tostring(title or "") .. " " .. tostring(body or "")):lower()
        if q ~= "" and not hay:find(q, 1, true) then return end
        shown = shown + 1
        local row = acquireRow(shown, 28)
        row:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -y)
        y = y + 28

        row.left:SetPoint("LEFT", row, "LEFT", 8, 0)
        row.left:SetWidth(310)
        row.left:SetTextColor(1.0, 0.88, 0.55)
        row.left:SetText(title)

        row.right:SetText(kind)

        row:SetScript("OnEnter", function(self)
            showTooltip(self, function(tip)
                tip:AddLine(title, 1.0, 0.88, 0.55)
                tip:AddLine(" ")
                tip:AddLine(body, 0.94, 0.92, 0.88, true)
                if hintText then
                    tip:AddLine(" ")
                    tip:AddLine(hintText, 0.55, 0.85, 0.55)
                end
            end)
        end)
        row:SetScript("OnLeave", hideTooltip)
        if onClickFn then
            row:SetScript("OnClick", onClickFn)
        end
    end

    if type(d.summary) == "table" then
        local s = d.summary
        local parts = {}
        if s.bankGold and s.bankGold ~= "" then parts[#parts + 1] = "Gold: " .. s.bankGold end
        if s.bankValue and s.bankValue ~= "" then parts[#parts + 1] = "Items: " .. s.bankValue end
        parts[#parts + 1] = tostring(s.uniqueItems or 0) .. " unique items"
        if (s.liquidationCount or 0) > 0 then
            parts[#parts + 1] = tostring(s.liquidationCount) .. " items over " .. tostring(s.liquidationDays or 7) .. "d (liquidation eligible)"
        end
        addEntry("Guild Bank Treasury", tostring(s.uniqueItems or 0) .. " items", table.concat(parts, "\n"), function()
            selectTab("bank")
        end, "Click to browse the Bank tab")
    end

    if type(d.members) == "table" and #d.members > 0 then
        local topLines = {}
        local seen = {}
        for _, m in ipairs(d.members) do
            local key = G.Norm((m.main and m.main ~= "") and m.main or m.name)
            if key ~= "" and not seen[key] and (m.rep or 0) > 0 then
                seen[key] = true
                local label = (m.main and m.main ~= "") and m.main or m.name
                topLines[#topLines + 1] = "#" .. (#topLines + 1) .. " " .. label .. " — " .. (m.standing or "Neutral") .. " (" .. tostring(m.rep) .. " pts)"
                if #topLines >= 5 then break end
            end
        end
        if #topLines > 0 then
            addEntry("Guild Reputation Leaderboard", "Top " .. #topLines, table.concat(topLines, "\n"), function()
                selectTab("members")
            end, "Click to view all Members")
        end
    end

    if type(d.frontMessage) == "table" and d.frontMessage.text and d.frontMessage.text ~= "" then
        addEntry(d.frontMessage.title or "Guild Announcement", "Notice", d.frontMessage.text, nil, "Hover to read full announcement")
    end

    for _, item in ipairs(d.news or {}) do
        addEntry(item.title or "Guild News", "News", item.text or "", nil, item.author and ("Posted by " .. item.author) or nil)
    end

    for _, macro in ipairs(d.macros or {}) do
        local body = tostring(macro.body or "")
        local isMultiline = body:find("\n", 1, true) ~= nil
        addEntry(macro.title or "Guild Macro", "Macro", body, function()
            if isMultiline then
                openMacroCopyBox(macro.title or "Guild Macro", body)
            elseif ChatFrame_OpenChat then
                ChatFrame_OpenChat(body)
            end
        end, isMultiline and "Click to copy multiline macro for /macro" or "Click to load into your chat box")
    end

    return shown, y, "No guild announcements, news, or macros synced yet."
end

local function refreshList()
    if not frame then return end
    releaseRows()
    local q = searchQuery:lower():gsub("^%s+", ""):gsub("%s+$", "")
    local shown, height, emptyMsg = 0, 0, ""

    if activeTab == "bank" then
        shown, height, emptyMsg = renderBank(q)
    elseif activeTab == "liquidation" then
        shown, height, emptyMsg = renderLiquidation(q)
    elseif activeTab == "crafters" then
        shown, height, emptyMsg = renderCrafters(q)
    elseif activeTab == "members" then
        shown, height, emptyMsg = renderMembers(q)
    elseif activeTab == "activity" then
        shown, height, emptyMsg = renderActivity(q)
    else
        shown, height, emptyMsg = renderGuild(q)
    end

    scrollChild:SetHeight(math.max(height, 1))
    scrollFrame:SetVerticalScroll(0)
    if shown == 0 then
        local hasData = type(G.Data().updatedAt) == "number" and G.Data().updatedAt > 0
        emptyText:SetText(hasData and emptyMsg or "No guild data synced yet. Sync with the desktop app, then /reload.")
        emptyText:Show()
    else
        emptyText:Hide()
    end

    local d = G.Data()
    local countText = shown .. (shown == 1 and " entry" or " entries")
    local guildLabel = d.guildName or "Band of the Helping Hand"
    footerText:SetText(guildLabel .. "  ·  " .. countText)
end

selectTab = function(id)
    activeTab = id
    for idx, t in ipairs(TABS) do
        local btn = tabButtons[idx]
        if btn then
            if PanelTemplates_SelectTab and PanelTemplates_DeselectTab then
                if t.id == id then PanelTemplates_SelectTab(btn) else PanelTemplates_DeselectTab(btn) end
            else
                if t.id == id then btn:LockHighlight() else btn:UnlockHighlight() end
            end
        end
    end
    refreshList()
end

local function createTabButton(parent, idx, label)
    local name = "HelpingHandGuildFrameTab" .. idx
    local ok, btn = pcall(CreateFrame, "Button", name, parent, "PanelTabButtonTemplate")
    if not ok or not btn then
        ok, btn = pcall(CreateFrame, "Button", name, parent, "CharacterFrameTabButtonTemplate")
    end
    if not ok or not btn then
        btn = CreateFrame("Button", name, parent, "UIPanelButtonTemplate")
        btn:SetSize(96, 26)
    end
    btn:SetID(idx)
    btn:SetText(label)
    return btn
end

local function buildWindow()
    if frame then return end
    local f = CreateFrame("Frame", "HelpingHandGuildFrame", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(560, 440)
    f:SetPoint("CENTER")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()

    if UISpecialFrames then
        table.insert(UISpecialFrames, "HelpingHandGuildFrame")
    end

    if f.TitleText then
        f.TitleText:SetText("Helping Hand Guild")
    end

    searchBox = CreateFrame("EditBox", "HelpingHandGuildSearchBox", f, "SearchBoxTemplate")
    searchBox:SetSize(250, 22)
    searchBox:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -32)
    searchBox:SetAutoFocus(false)
    searchBox:HookScript("OnTextChanged", function(self)
        searchQuery = self:GetText() or ""
        refreshList()
    end)
    searchBox:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)

    local altCheck = CreateFrame("CheckButton", "HelpingHandGuildAltCheck", f, "UICheckButtonTemplate")
    altCheck:SetSize(22, 22)
    altCheck:SetPoint("LEFT", searchBox, "RIGHT", 14, 0)
    altCheck:SetChecked(HelpingHandGuildDB and HelpingHandGuildDB.showAltMains)
    altCheck:SetScript("OnClick", function(self)
        HelpingHandGuildDB.showAltMains = self:GetChecked() and true or false
    end)
    altCheck:SetScript("OnEnter", function(self)
        showTooltip(self, function(tip)
            tip:AddLine("Guild Chat Tags", 1, 0.88, 0.55)
            tip:AddLine("Shows main names on alts plus guild standing and bank contributions in /g.", 0.9, 0.9, 0.9, true)
        end)
    end)
    altCheck:SetScript("OnLeave", hideTooltip)
    local altLabel = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    altLabel:SetPoint("LEFT", altCheck, "RIGHT", 2, 0)
    altLabel:SetText("Rep & alts in /g")

    local tipCheck = CreateFrame("CheckButton", "HelpingHandGuildTipCheck", f, "UICheckButtonTemplate")
    tipCheck:SetSize(22, 22)
    tipCheck:SetPoint("LEFT", altLabel, "RIGHT", 12, 0)
    tipCheck:SetChecked(HelpingHandGuildDB and HelpingHandGuildDB.showTooltips)
    tipCheck:SetScript("OnClick", function(self)
        HelpingHandGuildDB.showTooltips = self:GetChecked() and true or false
    end)
    tipCheck:SetScript("OnEnter", function(self)
        showTooltip(self, function(tip)
            tip:AddLine("Guild Tooltips", 1, 0.88, 0.55)
            tip:AddLine("Adds Guild Bank stock & crafters to item tooltips, and standing/plugs to player tooltips.", 0.9, 0.9, 0.9, true)
        end)
    end)
    tipCheck:SetScript("OnLeave", hideTooltip)
    local tipLabel = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    tipLabel:SetPoint("LEFT", tipCheck, "RIGHT", 2, 0)
    tipLabel:SetText("Tooltips")

    scrollFrame = CreateFrame("ScrollFrame", "HelpingHandGuildScrollFrame", f, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -62)
    scrollFrame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -32, 32)

    scrollChild = CreateFrame("Frame", nil, scrollFrame)
    scrollChild:SetSize(512, 1)
    scrollFrame:SetScrollChild(scrollChild)

    emptyText = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    emptyText:SetPoint("CENTER", scrollFrame, "CENTER", 0, 0)
    emptyText:SetWidth(400)
    emptyText:SetJustifyH("CENTER")

    footerText = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    footerText:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 10)
    footerText:SetTextColor(0.74, 0.72, 0.66)

    for idx, t in ipairs(TABS) do
        local tabBtn = createTabButton(f, idx, t.label)
        if idx == 1 then
            tabBtn:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 12, 2)
        else
            tabBtn:SetPoint("LEFT", tabButtons[idx - 1], "RIGHT", -14, 0)
        end
        tabBtn:SetScript("OnClick", function()
            selectTab(t.id)
        end)
        if PanelTemplates_TabResize then
            pcall(PanelTemplates_TabResize, tabBtn, 0)
        end
        tabButtons[idx] = tabBtn
    end
    if PanelTemplates_SetNumTabs then
        pcall(PanelTemplates_SetNumTabs, f, #TABS)
    end

    local refreshPending = false
    f:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    f:SetScript("OnEvent", function(_, event)
        if event == "GET_ITEM_INFO_RECEIVED" and f:IsShown() and (activeTab == "bank" or activeTab == "liquidation") and not refreshPending then
            refreshPending = true
            if C_Timer and C_Timer.After then
                C_Timer.After(0.25, function()
                    refreshPending = false
                    if f:IsShown() and (activeTab == "bank" or activeTab == "liquidation") then refreshList() end
                end)
            else
                refreshPending = false
                refreshList()
            end
        end
    end)

    frame = f
    selectTab("bank")
end

function G.InitLauncherIcon()
    if launcherIcon or not CreateFrame or not UIParent then return end
    G.Init()
    launcherIcon = CreateFrame("Button", "HelpingHandGuildLauncherIcon", UIParent, "BackdropTemplate")
    launcherIcon:SetSize(44, 44)
    launcherIcon:SetFrameStrata("MEDIUM")
    launcherIcon:SetClampedToScreen(true)
    launcherIcon:SetMovable(true)
    launcherIcon:EnableMouse(true)
    launcherIcon:RegisterForDrag("LeftButton")
    launcherIcon:RegisterForClicks("LeftButtonUp")

    local pos = type(HelpingHandGuildDB) == "table" and HelpingHandGuildDB.iconPos or nil
    if type(pos) == "table" and pos.point and pos.x and pos.y then
        launcherIcon:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x, pos.y)
    else
        launcherIcon:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -272, -140)
    end

    launcherIcon:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 2})
    launcherIcon:SetBackdropColor(0.06, 0.07, 0.09, 0.92)
    launcherIcon:SetBackdropBorderColor(0.78, 0.64, 0.37, 1)

    local top = launcherIcon:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    top:SetPoint("TOP", launcherIcon, "TOP", 0, -5)
    top:SetTextColor(0.86, 0.78, 0.58)
    top:SetText("HH")

    local bot = launcherIcon:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    bot:SetPoint("BOTTOM", launcherIcon, "BOTTOM", 0, 5)
    bot:SetTextColor(0.62, 0.86, 1.0)
    bot:SetText("Guild")

    local dragged = false
    launcherIcon:SetScript("OnDragStart", function(self)
        dragged = true
        self:StartMoving()
    end)
    launcherIcon:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        G.Init()
        HelpingHandGuildDB.iconPos = { point = point, relPoint = relPoint, x = math.floor(x + 0.5), y = math.floor(y + 0.5) }
    end)
    launcherIcon:SetScript("OnClick", function()
        if dragged then dragged = false return end
        G.Toggle()
    end)
    launcherIcon:SetScript("OnEnter", function(self)
        showTooltip(self, function(tip)
            local d = G.Data()
            tip:AddLine(d.guildName or "Helping Hand Guild", 0.93, 0.86, 0.67)
            local bankCount = type(d.bank) == "table" and #d.bank or 0
            local memberCount = type(d.members) == "table" and #d.members or 0
            local recipeCount = type(d.recipes) == "table" and #d.recipes or 0
            tip:AddLine(bankCount .. " bank items · " .. recipeCount .. " recipes · " .. memberCount .. " members", 0.85, 0.84, 0.80)
            tip:AddLine("Left-click: Open Guild Hall (/hhg) · Drag: Move", 0.62, 0.58, 0.50)
        end)
    end)
    launcherIcon:SetScript("OnLeave", hideTooltip)
end

function G.Toggle(msg)
    G.Init()
    local arg = type(msg) == "string" and msg:lower():match("^%s*(%S+)") or ""
    if arg == "icon" then
        G.InitLauncherIcon()
        if launcherIcon then
            launcherIcon:ClearAllPoints()
            launcherIcon:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -272, -140)
            launcherIcon:Show()
            HelpingHandGuildDB.iconPos = nil
        end
        return
    end
    if arg == "liq" then arg = "liquidation" end
    if arg == "bank" or arg == "liquidation" or arg == "crafters" or arg == "members" or arg == "activity" or arg == "guild" then
        buildWindow()
        frame:Show()
        selectTab(arg)
        return
    end
    buildWindow()
    if frame:IsShown() then
        frame:Hide()
    else
        frame:Show()
        refreshList()
    end
end

SLASH_HELPINGHANDGUILD1 = "/hhg"
SLASH_HELPINGHANDGUILD2 = "/guildhall"
SlashCmdList.HELPINGHANDGUILD = G.Toggle
