local G = HelpingHandGuild

local frame, searchBox, onlineOnlyCheck, onlineOnlyLabel, syncLabel
local headerBar, scrollFrame, scrollChild, emptyText, footerText, launcherIcon, settingsPane
local selectTab
local tabButtons = {}
local headerButtons = {}
local activeTab = "bank"
local searchQuery = ""
local onlineOnly = false
local rowPool = {}

local TABS = {
    { id = "bank", label = "Bank" },
    { id = "liquidation", label = "Liquidation" },
    { id = "crafters", label = "Crafters" },
    { id = "members", label = "Members" },
    { id = "activity", label = "Activity" },
    { id = "guild", label = "Guild" },
    { id = "settings", label = "Settings" },
}

local TAB_COLUMNS = {
    bank = {
        { key = "name", label = "Item", x = 8, width = 250, align = "LEFT", defaultDir = "asc" },
        { key = "loc", label = "Location", x = 264, width = 165, align = "LEFT", defaultDir = "asc" },
        { key = "age", label = "Age", x = 434, width = 62, align = "RIGHT", defaultDir = "desc" },
        { key = "count", label = "Qty", x = 502, width = 56, align = "RIGHT", defaultDir = "desc" },
    },
    liquidation = {
        { key = "name", label = "Item", x = 8, width = 250, align = "LEFT", defaultDir = "asc" },
        { key = "loc", label = "Location", x = 264, width = 165, align = "LEFT", defaultDir = "asc" },
        { key = "age", label = "Age", x = 434, width = 62, align = "RIGHT", defaultDir = "desc" },
        { key = "count", label = "Qty", x = 502, width = 56, align = "RIGHT", defaultDir = "desc" },
    },
    crafters = {
        { key = "name", label = "Recipe", x = 8, width = 255, align = "LEFT", defaultDir = "asc" },
        { key = "prof", label = "Profession", x = 268, width = 125, align = "LEFT", defaultDir = "asc" },
        { key = "crafters", label = "Crafters", x = 398, width = 160, align = "RIGHT", defaultDir = "desc" },
    },
    members = {
        { key = "name", label = "Member", x = 8, width = 188, align = "LEFT", defaultDir = "asc" },
        { key = "rank", label = "Rank / Main", x = 200, width = 148, align = "LEFT", defaultDir = "asc" },
        { key = "net", label = "Net", x = 352, width = 76, align = "RIGHT", defaultDir = "desc" },
        { key = "rep", label = "Rep", x = 434, width = 124, align = "RIGHT", defaultDir = "desc" },
    },
    activity = {
        { key = "actor", label = "Member", x = 8, width = 195, align = "LEFT", defaultDir = "asc" },
        { key = "summary", label = "Details", x = 208, width = 278, align = "LEFT", defaultDir = "asc" },
        { key = "age", label = "When", x = 492, width = 66, align = "RIGHT", defaultDir = "asc" },
    },
    guild = {
        { key = "title", label = "Entry", x = 8, width = 410, align = "LEFT", defaultDir = "asc" },
        { key = "kind", label = "Type", x = 424, width = 134, align = "RIGHT", defaultDir = "asc" },
    },
}

local sortState = {
    bank = { key = "name", dir = "asc" },
    liquidation = { key = "age", dir = "desc" },
    crafters = { key = "name", dir = "asc" },
    members = { key = "rep", dir = "desc" },
    activity = { key = "age", dir = "asc" },
    guild = { key = "default", dir = "asc" },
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

local function parseGoldCopper(s)
    if type(s) ~= "string" or s == "" then return 0 end
    local neg = s:sub(1, 1) == "-"
    local clean = s:gsub("^[+-]", "")
    local num, unit = clean:match("^(%d+)([gsc])$")
    local n = tonumber(num) or 0
    local copper = n
    if unit == "g" then copper = n * 10000
    elseif unit == "s" then copper = n * 100 end
    return neg and -copper or copper
end

local function formatSyncAge(ts)
    if type(ts) ~= "number" or ts <= 0 then return "Not synced" end
    local now = time and time() or 0
    if now <= 0 then return "Synced" end
    local diff = math.max(0, now - ts)
    if diff < 60 then return "Synced just now" end
    if diff < 3600 then return "Synced " .. math.floor(diff / 60) .. "m ago" end
    if diff < 86400 then return "Synced " .. math.floor(diff / 3600) .. "h ago" end
    return "Synced " .. math.floor(diff / 86400) .. "d ago"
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

        row.col3 = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.col3:SetJustifyH("RIGHT")
        row.col3:SetWordWrap(false)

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
    row.col3:SetText("")
    row.right:SetText("")
    row.left:SetTextColor(0.95, 0.95, 0.95)
    row.mid:SetTextColor(0.75, 0.72, 0.64)
    row.col3:SetTextColor(0.82, 0.79, 0.72)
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

local function cmpVal(a, b, desc)
    if a == b then return nil end
    if desc then return a > b end
    return a < b
end

local function renderBankList(q, onlyLiquidation)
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

    local function isLiqItem(item)
        if hasExplicitFlag then return item.liq == true end
        return type(item.ageDays) == "number" and item.ageDays >= liqDays
    end

    local filtered = {}
    for _, item in ipairs(items) do
        if (not onlyLiquidation) or isLiqItem(item) then
            local name = G.GetItemName(item)
            local hay = (name .. " " .. tostring(item.cls or "") .. " " .. tostring(item.loc or "") .. " " .. tostring(item.donor or "")):lower()
            if q == "" or hay:find(q, 1, true) then
                filtered[#filtered + 1] = { item = item, name = name, liq = isLiqItem(item) }
            end
        end
    end

    local st = sortState[onlyLiquidation and "liquidation" or "bank"]
    local desc = st.dir == "desc"
    table.sort(filtered, function(a, b)
        local r
        if st.key == "loc" then
            r = cmpVal((a.item.loc or ""):lower(), (b.item.loc or ""):lower(), desc)
        elseif st.key == "age" then
            r = cmpVal(tonumber(a.item.ageDays) or -1, tonumber(b.item.ageDays) or -1, desc)
        elseif st.key == "count" then
            r = cmpVal(tonumber(a.item.count) or 0, tonumber(b.item.count) or 0, desc)
        else
            r = cmpVal(a.name:lower(), b.name:lower(), desc)
        end
        if r ~= nil then return r end
        return a.name:lower() < b.name:lower()
    end)

    local shown = 0
    local y = 0
    for _, entry in ipairs(filtered) do
        local item = entry.item
        local name = entry.name
        shown = shown + 1
        local row = acquireRow(shown, 26)
        row:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -y)
        y = y + 26

        local tex = G.GetItemIcon(item.itemId)
        if tex then
            row.icon:SetTexture(tex)
            row.icon:Show()
            row.left:SetPoint("LEFT", row, "LEFT", 32, 0)
            row.left:SetWidth(226)
        else
            row.left:SetPoint("LEFT", row, "LEFT", 8, 0)
            row.left:SetWidth(250)
        end
        local r, g, b = qualityRGB(item.q)
        row.left:SetTextColor(r, g, b)
        row.left:SetText(name)

        row.mid:ClearAllPoints()
        row.mid:SetPoint("LEFT", row, "LEFT", 264, 0)
        row.mid:SetWidth(165)
        row.mid:SetText(item.loc or "")

        row.col3:ClearAllPoints()
        row.col3:SetPoint("LEFT", row, "LEFT", 434, 0)
        row.col3:SetWidth(62)
        if type(item.ageDays) == "number" then
            if entry.liq then
                row.col3:SetTextColor(0.98, 0.72, 0.28)
            else
                row.col3:SetTextColor(0.75, 0.72, 0.64)
            end
            row.col3:SetText(G.FormatAge(item.ageDays))
        else
            row.col3:SetText("—")
        end

        row.right:SetText("x" .. tostring(item.count or 1))

        local captured = item
        local isLiq = entry.liq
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
                if isLiq then
                    tip:AddLine("Eligible for liquidation (" .. tostring(liqDays) .. "d+ in bank)", 0.98, 0.72, 0.28)
                end
                tip:AddDoubleLine("Guild Bank Stock:", tostring(captured.count or 1), 0.85, 0.72, 0.36, 1, 1, 1)
                if captured.loc and captured.loc ~= "" then
                    tip:AddDoubleLine("Location:", captured.loc, 0.75, 0.72, 0.64, 0.95, 0.95, 0.95)
                end
                if captured.donor and captured.donor ~= "" then
                    tip:AddDoubleLine("Donated by:", captured.donor, 0.75, 0.72, 0.64, 0.95, 0.95, 0.95)
                end
                if type(captured.ageDays) == "number" then
                    tip:AddDoubleLine("In bank:", G.FormatAge(captured.ageDays), 0.75, 0.72, 0.64, isLiq and 0.98 or 0.95, isLiq and 0.72 or 0.95, isLiq and 0.28 or 0.95)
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
    local emptyMsg = onlyLiquidation
        and ("No guild bank items are currently over " .. tostring(liqDays) .. "d old.")
        or "No guild bank items match your search."
    return shown, y, emptyMsg
end

local function renderCrafters(q)
    local recipes = G.Data().recipes or {}
    local online = G.OnlineMap()
    local filtered = {}
    for _, rec in ipairs(recipes) do
        local crafters = rec.crafters or {}
        local crafterNames = {}
        local firstOnline = nil
        local firstAny = nil
        local onlineCount = 0
        for _, c in ipairs(crafters) do
            local cname = type(c) == "table" and c.name or tostring(c)
            if not firstAny then firstAny = cname end
            if online[G.Norm(cname)] then
                onlineCount = onlineCount + 1
                if not firstOnline then firstOnline = cname end
                crafterNames[#crafterNames + 1] = cname
            else
                crafterNames[#crafterNames + 1] = cname
            end
        end
        if (not onlineOnly) or onlineCount > 0 then
            local hay = (tostring(rec.name or "") .. " " .. tostring(rec.prof or "") .. " " .. table.concat(crafterNames, " ")):lower()
            if q == "" or hay:find(q, 1, true) then
                filtered[#filtered + 1] = {
                    rec = rec,
                    crafters = crafters,
                    firstOnline = firstOnline,
                    firstAny = firstAny,
                    onlineCount = onlineCount,
                }
            end
        end
    end

    local st = sortState.crafters
    local desc = st.dir == "desc"
    table.sort(filtered, function(a, b)
        local r
        if st.key == "prof" then
            r = cmpVal((a.rec.prof or ""):lower(), (b.rec.prof or ""):lower(), desc)
        elseif st.key == "crafters" then
            local scoreA = a.onlineCount * 1000 + #a.crafters
            local scoreB = b.onlineCount * 1000 + #b.crafters
            r = cmpVal(scoreA, scoreB, desc)
        else
            r = cmpVal((a.rec.name or ""):lower(), (b.rec.name or ""):lower(), desc)
        end
        if r ~= nil then return r end
        return (a.rec.name or ""):lower() < (b.rec.name or ""):lower()
    end)

    local shown = 0
    local y = 0
    for _, entry in ipairs(filtered) do
        local rec = entry.rec
        local crafters = entry.crafters
        local firstOnline = entry.firstOnline
        local firstAny = entry.firstAny
        shown = shown + 1
        local row = acquireRow(shown, 26)
        row:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -y)
        y = y + 26

        row.left:SetPoint("LEFT", row, "LEFT", 8, 0)
        row.left:SetWidth(255)
        row.left:SetTextColor(1.0, 0.88, 0.55)
        row.left:SetText(rec.name or "")

        row.mid:ClearAllPoints()
        row.mid:SetPoint("LEFT", row, "LEFT", 268, 0)
        row.mid:SetWidth(125)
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
    return shown, y, onlineOnly and "No online guild crafters match your search." or "No guild recipes match your search."
end

local function renderMembers(q)
    local members = G.Data().members or {}
    local online = G.OnlineMap()
    local filtered = {}
    for _, m in ipairs(members) do
        local isOn = online[G.Norm(m.name)] and true or false
        if (not onlineOnly) or isOn then
            local hay = (tostring(m.name or "") .. " " .. tostring(m.main or "") .. " " .. tostring(m.rank or "") .. " " .. tostring(m.standing or "") .. " " .. tostring(m.plug or "") .. " " .. table.concat(m.titles or {}, " ")):lower()
            if q == "" or hay:find(q, 1, true) then
                local sub = (m.main and m.main ~= "" and G.Norm(m.main) ~= G.Norm(m.name)) and ("Alt of " .. m.main) or (m.rank or "")
                filtered[#filtered + 1] = {
                    m = m,
                    isOn = isOn,
                    sub = sub,
                    netCopper = parseGoldCopper(m.net ~= "" and m.net or m.donated),
                }
            end
        end
    end

    local st = sortState.members
    local desc = st.dir == "desc"
    table.sort(filtered, function(a, b)
        local r
        if st.key == "name" then
            r = cmpVal((a.m.name or ""):lower(), (b.m.name or ""):lower(), desc)
        elseif st.key == "rank" then
            r = cmpVal(a.sub:lower(), b.sub:lower(), desc)
        elseif st.key == "net" then
            r = cmpVal(a.netCopper, b.netCopper, desc)
        else
            r = cmpVal(tonumber(a.m.rep) or 0, tonumber(b.m.rep) or 0, desc)
        end
        if r ~= nil then return r end
        return (a.m.name or ""):lower() < (b.m.name or ""):lower()
    end)

    local shown = 0
    local y = 0
    for _, entry in ipairs(filtered) do
        local m = entry.m
        local isOn = entry.isOn
        shown = shown + 1
        local row = acquireRow(shown, 26)
        row:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -y)
        y = y + 26

        row.left:SetPoint("LEFT", row, "LEFT", 8, 0)
        row.left:SetWidth(188)
        row.left:SetText((isOn and "|cff6be07a●|r " or "|cff666666○|r ") .. (m.name or ""))

        row.mid:ClearAllPoints()
        row.mid:SetPoint("LEFT", row, "LEFT", 200, 0)
        row.mid:SetWidth(148)
        row.mid:SetText(entry.sub)

        row.col3:ClearAllPoints()
        row.col3:SetPoint("LEFT", row, "LEFT", 352, 0)
        row.col3:SetWidth(76)
        local netStr = (type(m.net) == "string" and m.net ~= "") and m.net or ((type(m.donated) == "string" and m.donated ~= "") and m.donated or "0g")
        if m.netNeg then
            row.col3:SetTextColor(0.94, 0.54, 0.49)
        elseif netStr ~= "0g" then
            local dc = (type(m.donatedQ) == "number" and QUALITY_RGB[m.donatedQ]) or QUALITY_RGB[2]
            row.col3:SetTextColor(dc[1], dc[2], dc[3])
        else
            row.col3:SetTextColor(0.55, 0.55, 0.58)
        end
        row.col3:SetText(netStr)

        local stand = m.standing or "Neutral"
        local sc = (type(m.repQ) == "number" and QUALITY_RGB[m.repQ]) or STANDING_COLORS[stand] or STANDING_COLORS.Neutral
        row.right:SetTextColor(sc[1], sc[2], sc[3])
        row.right:SetText(stand)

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
    return shown, y, onlineOnly and "No online guild members match your search." or "No guild members match your search."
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
    local filtered = {}
    for idx, ev in ipairs(feed) do
        local isThanks = ev.kind == "thanks"
        local title = isThanks
            and (tostring(ev.actor or "Member") .. " -> " .. tostring(ev.target or "Guild"))
            or (tostring(ev.actor or "Member") .. " donated")
        local detail = tostring(ev.summary or "")
        local hay = (title .. " " .. detail .. " " .. tostring(ev.kind or "")):lower()
        if q == "" or hay:find(q, 1, true) then
            filtered[#filtered + 1] = { ev = ev, idx = idx, isThanks = isThanks, title = title, detail = detail }
        end
    end

    local st = sortState.activity
    local desc = st.dir == "desc"
    table.sort(filtered, function(a, b)
        local r
        if st.key == "actor" then
            r = cmpVal(a.title:lower(), b.title:lower(), desc)
        elseif st.key == "summary" then
            r = cmpVal(a.detail:lower(), b.detail:lower(), desc)
        else
            r = cmpVal(tonumber(a.ev.ageDays) or 0, tonumber(b.ev.ageDays) or 0, desc)
        end
        if r ~= nil then return r end
        return a.idx < b.idx
    end)

    local shown = 0
    local y = 0
    for _, entry in ipairs(filtered) do
        local ev = entry.ev
        local isThanks = entry.isThanks
        local title = entry.title
        shown = shown + 1
        local row = acquireRow(shown, 28)
        row:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -y)
        y = y + 28

        row.left:SetPoint("LEFT", row, "LEFT", 8, 0)
        row.left:SetWidth(195)
        if isThanks then
            row.left:SetTextColor(1.0, 0.88, 0.55)
        else
            row.left:SetTextColor(0.29, 0.85, 0.29)
        end
        row.left:SetText(title)

        row.mid:ClearAllPoints()
        row.mid:SetPoint("LEFT", row, "LEFT", 208, 0)
        row.mid:SetWidth(278)
        row.mid:SetText(entry.detail)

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
    return shown, y, "No recent guild activity synced yet."
end

local function renderGuild(q)
    local d = G.Data()
    local entries = {}

    local function pushEntry(title, kind, body, onClickFn, hintText)
        local hay = (tostring(title or "") .. " " .. tostring(body or "") .. " " .. tostring(kind or "")):lower()
        if q ~= "" and not hay:find(q, 1, true) then return end
        entries[#entries + 1] = {
            idx = #entries + 1,
            title = title,
            kind = kind,
            body = body,
            onClickFn = onClickFn,
            hintText = hintText,
        }
    end

    if type(d.summary) == "table" then
        local s = d.summary
        local parts = {}
        if s.bankGold and s.bankGold ~= "" then parts[#parts + 1] = "Gold: " .. s.bankGold end
        if s.bankValue and s.bankValue ~= "" then parts[#parts + 1] = "Est. assets (AH): " .. s.bankValue end
        parts[#parts + 1] = tostring(s.uniqueItems or 0) .. " unique items"
        if (s.liquidationCount or 0) > 0 then
            parts[#parts + 1] = tostring(s.liquidationCount) .. " items over " .. tostring(s.liquidationDays or 7) .. "d (liquidation eligible)"
        end
        pushEntry("Guild Bank Treasury", tostring(s.uniqueItems or 0) .. " items", table.concat(parts, "\n"), function()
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
                topLines[#topLines + 1] = "#" .. (#topLines + 1) .. " " .. label .. " — " .. (m.standing or "Neutral")
                if #topLines >= 5 then break end
            end
        end
        if #topLines > 0 then
            pushEntry("Guild Reputation Leaderboard", "Top " .. #topLines, table.concat(topLines, "\n"), function()
                selectTab("members")
            end, "Click to view all Members")
        end
    end

    if type(d.frontMessage) == "table" and d.frontMessage.text and d.frontMessage.text ~= "" then
        pushEntry(d.frontMessage.title or "Guild Announcement", "Notice", d.frontMessage.text, nil, "Hover to read full announcement")
    end

    for _, item in ipairs(d.news or {}) do
        pushEntry(item.title or "Guild News", "News", item.text or "", nil, item.author and ("Posted by " .. item.author) or nil)
    end

    for _, macro in ipairs(d.macros or {}) do
        local body = tostring(macro.body or "")
        local isMultiline = body:find("\n", 1, true) ~= nil
        pushEntry(macro.title or "Guild Macro", "Macro", body, function()
            if isMultiline then
                openMacroCopyBox(macro.title or "Guild Macro", body)
            elseif ChatFrame_OpenChat then
                ChatFrame_OpenChat(body)
            end
        end, isMultiline and "Click to copy multiline macro for /macro" or "Click to load into your chat box")
    end

    local st = sortState.guild
    if st.key ~= "default" then
        local desc = st.dir == "desc"
        table.sort(entries, function(a, b)
            local r
            if st.key == "kind" then
                r = cmpVal(a.kind:lower(), b.kind:lower(), desc)
            else
                r = cmpVal(a.title:lower(), b.title:lower(), desc)
            end
            if r ~= nil then return r end
            return a.idx < b.idx
        end)
    end

    local shown = 0
    local y = 0
    for _, e in ipairs(entries) do
        shown = shown + 1
        local row = acquireRow(shown, 28)
        row:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -y)
        y = y + 28

        row.left:SetPoint("LEFT", row, "LEFT", 8, 0)
        row.left:SetWidth(410)
        row.left:SetTextColor(1.0, 0.88, 0.55)
        row.left:SetText(e.title)

        row.right:SetText(e.kind)

        local cap = e
        row:SetScript("OnEnter", function(self)
            showTooltip(self, function(tip)
                tip:AddLine(cap.title, 1.0, 0.88, 0.55)
                tip:AddLine(" ")
                tip:AddLine(cap.body, 0.94, 0.92, 0.88, true)
                if cap.hintText then
                    tip:AddLine(" ")
                    tip:AddLine(cap.hintText, 0.55, 0.85, 0.55)
                end
            end)
        end)
        row:SetScript("OnLeave", hideTooltip)
        if e.onClickFn then
            row:SetScript("OnClick", e.onClickFn)
        end
    end

    return shown, y, "No guild announcements, news, or macros synced yet."
end

local function makeSettingsCheckbox(parent, x, y, labelText, checked, onChange, tipTitle, tipBody)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    cb:SetChecked(checked and true or false)
    local lbl = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    lbl:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    lbl:SetText(labelText)
    cb:SetScript("OnClick", function(self)
        onChange(self:GetChecked() and true or false)
    end)
    if tipTitle then
        cb:SetScript("OnEnter", function(self)
            showTooltip(self, function(tip)
                tip:AddLine(tipTitle, 1, 0.88, 0.55)
                tip:AddLine(tipBody or "", 0.9, 0.9, 0.9, true)
            end)
        end)
        cb:SetScript("OnLeave", hideTooltip)
    end
    return cb
end

local function makeSettingsSection(parent, x, y, title)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    fs:SetText(title)
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - 16)
    line:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -12, y - 16)
    line:SetColorTexture(0.55, 0.46, 0.28, 0.35)
    return fs
end

local function buildSettingsPane(parent)
    if settingsPane then return settingsPane end
    local p = CreateFrame("Frame", nil, parent)
    p:SetPoint("TOPLEFT", parent, "TOPLEFT", 14, -34)
    p:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -14, 32)
    p:Hide()

    makeSettingsSection(p, 4, -4, "Guild Chat")
    p.cbChat = makeSettingsCheckbox(
        p, 4, -26, "Show rep & net badges and alt mains in /g",
        HelpingHandGuildDB.showAltMains,
        function(v) HelpingHandGuildDB.showAltMains = v end,
        "Guild Chat Badges",
        "Prefixes /g messages with [rep · net] in website rarity colors and (MainName) on alts."
    )
    p.cbZero = makeSettingsCheckbox(
        p, 4, -54, "Show [0 · 0g] for members with no rep or bank activity yet",
        HelpingHandGuildDB.showZeroBadges ~= false,
        function(v) HelpingHandGuildDB.showZeroBadges = v end,
        "Zero-Activity Badges",
        "When unchecked, hides the badge for brand-new or unlinked members at 0 rep and 0g."
    )

    makeSettingsSection(p, 4, -92, "Tooltips")
    p.cbTips = makeSettingsCheckbox(
        p, 4, -114, "Show guild bank stock, crafters, and member info in tooltips",
        HelpingHandGuildDB.showTooltips,
        function(v) HelpingHandGuildDB.showTooltips = v end,
        "Guild Tooltips",
        "Adds Guild Bank stock & crafters to item tooltips, and standing/plugs to player tooltips."
    )
    p.cbLiqTips = makeSettingsCheckbox(
        p, 4, -142, "Show bank expiration / liquidation banner in item tooltips",
        HelpingHandGuildDB.showLiquidationTooltips ~= false,
        function(v) HelpingHandGuildDB.showLiquidationTooltips = v end,
        "Liquidation Banner",
        "Shows EXPIRED — LIQUIDATE, KEEP (excluded), or days in bank at the bottom of item tooltips."
    )

    makeSettingsSection(p, 4, -180, "Interface")
    p.cbLauncher = makeSettingsCheckbox(
        p, 4, -202, "Show minimap button",
        HelpingHandGuildDB.showLauncherIcon ~= false,
        function(v)
            HelpingHandGuildDB.showLauncherIcon = v
            if v then
                G.InitLauncherIcon()
                if launcherIcon then launcherIcon:Show() end
            elseif launcherIcon then
                launcherIcon:Hide()
            end
        end,
        "Minimap Button",
        "Toggle the Helping Hand Guild button on the minimap. You can always open this window with /hhg."
    )

    local resetIconBtn = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    resetIconBtn:SetSize(166, 24)
    resetIconBtn:SetPoint("TOPLEFT", p, "TOPLEFT", 8, -236)
    resetIconBtn:SetText("Reset minimap position")
    resetIconBtn:SetScript("OnClick", function()
        G.ResetMinimapButton()
        p.cbLauncher:SetChecked(true)
        G.Print("Reset Helping Hand Guild minimap button position.")
    end)

    local resetWinBtn = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    resetWinBtn:SetSize(166, 24)
    resetWinBtn:SetPoint("LEFT", resetIconBtn, "RIGHT", 10, 0)
    resetWinBtn:SetText("Center Guild Hall window")
    resetWinBtn:SetScript("OnClick", function()
        if frame then
            frame:ClearAllPoints()
            frame:SetPoint("CENTER")
        end
    end)

    makeSettingsSection(p, 4, -278, "Sync & Slash Commands")
    local syncNowBtn = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    syncNowBtn:SetSize(166, 24)
    syncNowBtn:SetPoint("TOPLEFT", p, "TOPLEFT", 8, -300)
    syncNowBtn:SetText("Sync with guild peers")
    syncNowBtn:SetScript("OnClick", function()
        if G.Sync and G.Sync.RequestSync then
            if G.Sync.RequestSync() then
                G.Print("Checking online guild peers for signed updates...")
            else
                G.Print("Server public key is not pinned yet. Download Kit from the guild website or sync via Bridge.")
            end
        end
    end)

    p.infoText = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    p.infoText:SetPoint("TOPLEFT", p, "TOPLEFT", 8, -332)
    p.infoText:SetWidth(570)
    p.infoText:SetJustifyH("LEFT")
    p.infoText:SetTextColor(0.82, 0.80, 0.74)

    settingsPane = p
    return p
end

local function refreshSettingsPane()
    local p = buildSettingsPane(frame)
    p.cbChat:SetChecked(HelpingHandGuildDB.showAltMains and true or false)
    p.cbZero:SetChecked(HelpingHandGuildDB.showZeroBadges ~= false)
    p.cbTips:SetChecked(HelpingHandGuildDB.showTooltips and true or false)
    p.cbLiqTips:SetChecked(HelpingHandGuildDB.showLiquidationTooltips ~= false)
    p.cbLauncher:SetChecked(HelpingHandGuildDB.showLauncherIcon ~= false)

    local d = G.Data()
    local bankCount = type(d.bank) == "table" and #d.bank or 0
    local recipeCount = type(d.recipes) == "table" and #d.recipes or 0
    local memberCount = type(d.members) == "table" and #d.members or 0
    local syncLine = formatSyncAge(d.updatedAt)
    local pinnedKey = G.Sync and G.Sync.GetPinnedPublicKey and G.Sync.GetPinnedPublicKey() or nil
    local keyLine = pinnedKey and ("Key " .. tostring(pinnedKey.keyId)) or "No server key pinned"
    local p2pStatus = (G.Sync and G.Sync.statusText) or "Idle"
    p.infoText:SetText(
        "Addon version: v" .. tostring(G.version or "0.3.0") .. "  ·  " .. syncLine .. "  ·  " .. keyLine .. "\n" ..
        "P2P status: " .. tostring(p2pStatus) .. "\n" ..
        "Synced data: " .. bankCount .. " bank items · " .. recipeCount .. " recipes · " .. memberCount .. " members\n" ..
        "Slash commands: /hhg [bank | liq | crafters | members | activity | guild | settings | sync | minimap]"
    )
end

local function refreshHeaders()
    for _, btn in ipairs(headerButtons) do
        btn:Hide()
    end
    local cols = TAB_COLUMNS[activeTab]
    if not cols or not headerBar then
        if headerBar then headerBar:Hide() end
        return
    end
    headerBar:Show()
    local st = sortState[activeTab] or { key = "", dir = "asc" }
    for idx, col in ipairs(cols) do
        local btn = headerButtons[idx]
        if not btn then
            btn = CreateFrame("Button", nil, headerBar)
            btn:SetHeight(20)
            btn.hl = btn:CreateTexture(nil, "HIGHLIGHT")
            btn.hl:SetColorTexture(1, 0.88, 0.55, 0.10)
            btn.hl:SetAllPoints()
            btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            btn.text:SetPoint("LEFT", btn, "LEFT", 2, 0)
            btn.text:SetPoint("RIGHT", btn, "RIGHT", -2, 0)
            headerButtons[idx] = btn
        end
        btn:ClearAllPoints()
        btn:SetPoint("LEFT", headerBar, "LEFT", col.x, 0)
        btn:SetWidth(col.width)
        btn.text:SetJustifyH(col.align or "LEFT")

        local arrow = ""
        if st.key == col.key then
            arrow = st.dir == "desc" and " |cffffd140v|r" or " |cffffd140^|r"
            btn.text:SetTextColor(1.0, 0.90, 0.58)
        else
            btn.text:SetTextColor(0.76, 0.72, 0.62)
        end
        btn.text:SetText(col.label .. arrow)

        local capturedCol = col
        btn:SetScript("OnClick", function()
            local cur = sortState[activeTab]
            if cur.key == capturedCol.key then
                cur.dir = cur.dir == "asc" and "desc" or "asc"
            else
                cur.key = capturedCol.key
                cur.dir = capturedCol.defaultDir or "asc"
            end
            refreshHeaders()
            if activeTab ~= "settings" then
                -- re-render list with new sort
                selectTab(activeTab)
            end
        end)
        btn:Show()
    end
end

local function refreshList()
    if not frame then return end
    local d = G.Data()
    if syncLabel then
        syncLabel:SetText(formatSyncAge(d.updatedAt))
    end

    if activeTab == "settings" then
        if searchBox then searchBox:Hide() end
        if onlineOnlyCheck then onlineOnlyCheck:Hide() end
        if onlineOnlyLabel then onlineOnlyLabel:Hide() end
        if syncLabel then syncLabel:Hide() end
        if headerBar then headerBar:Hide() end
        if scrollFrame then scrollFrame:Hide() end
        if emptyText then emptyText:Hide() end
        refreshSettingsPane()
        settingsPane:Show()
        footerText:SetText((d.guildName or "Band of the Helping Hand") .. "  ·  Settings")
        return
    end

    if settingsPane then settingsPane:Hide() end
    if searchBox then searchBox:Show() end
    if syncLabel then syncLabel:Show() end
    local showOnlineFilter = (activeTab == "crafters" or activeTab == "members")
    if onlineOnlyCheck then
        if showOnlineFilter then onlineOnlyCheck:Show() else onlineOnlyCheck:Hide() end
    end
    if onlineOnlyLabel then
        if showOnlineFilter then onlineOnlyLabel:Show() else onlineOnlyLabel:Hide() end
    end
    if scrollFrame then scrollFrame:Show() end
    refreshHeaders()

    releaseRows()
    local q = searchQuery:lower():gsub("^%s+", ""):gsub("%s+$", "")
    local shown, height, emptyMsg = 0, 0, ""

    if activeTab == "bank" then
        shown, height, emptyMsg = renderBankList(q, false)
    elseif activeTab == "liquidation" then
        shown, height, emptyMsg = renderBankList(q, true)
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
        local hasData = type(d.updatedAt) == "number" and d.updatedAt > 0
        emptyText:SetText(hasData and emptyMsg or "No guild data synced yet. Sync with the desktop app, then /reload.")
        emptyText:Show()
    else
        emptyText:Hide()
    end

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
        btn:SetSize(88, 26)
    end
    btn:SetID(idx)
    btn:SetText(label)
    return btn
end

local function buildWindow()
    if frame then return end
    local f = CreateFrame("Frame", "HelpingHandGuildFrame", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(620, 452)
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
    searchBox:SetSize(320, 22)
    searchBox:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -32)
    searchBox:SetAutoFocus(false)
    searchBox:HookScript("OnTextChanged", function(self)
        searchQuery = self:GetText() or ""
        refreshList()
    end)
    searchBox:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)

    onlineOnlyCheck = CreateFrame("CheckButton", "HelpingHandGuildOnlineCheck", f, "UICheckButtonTemplate")
    onlineOnlyCheck:SetSize(22, 22)
    onlineOnlyCheck:SetPoint("LEFT", searchBox, "RIGHT", 12, 0)
    onlineOnlyCheck:SetChecked(false)
    onlineOnlyCheck:SetScript("OnClick", function(self)
        onlineOnly = self:GetChecked() and true or false
        refreshList()
    end)
    onlineOnlyLabel = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    onlineOnlyLabel:SetPoint("LEFT", onlineOnlyCheck, "RIGHT", 2, 0)
    onlineOnlyLabel:SetText("Online only")

    syncLabel = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    syncLabel:SetPoint("TOPRIGHT", f, "TOPRIGHT", -16, -37)
    syncLabel:SetJustifyH("RIGHT")

    headerBar = CreateFrame("Frame", nil, f, "BackdropTemplate")
    headerBar:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -58)
    headerBar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -32, -58)
    headerBar:SetHeight(22)
    headerBar:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
    headerBar:SetBackdropColor(0.08, 0.07, 0.05, 0.72)
    local hLine = headerBar:CreateTexture(nil, "ARTWORK")
    hLine:SetHeight(1)
    hLine:SetPoint("BOTTOMLEFT", headerBar, "BOTTOMLEFT", 0, 0)
    hLine:SetPoint("BOTTOMRIGHT", headerBar, "BOTTOMRIGHT", 0, 0)
    hLine:SetColorTexture(0.62, 0.50, 0.28, 0.45)

    scrollFrame = CreateFrame("ScrollFrame", "HelpingHandGuildScrollFrame", f, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -82)
    scrollFrame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -32, 32)

    scrollChild = CreateFrame("Frame", nil, scrollFrame)
    scrollChild:SetSize(572, 1)
    scrollFrame:SetScrollChild(scrollChild)

    emptyText = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    emptyText:SetPoint("CENTER", scrollFrame, "CENTER", 0, 0)
    emptyText:SetWidth(420)
    emptyText:SetJustifyH("CENTER")

    footerText = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    footerText:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 10)
    footerText:SetTextColor(0.74, 0.72, 0.66)

    for idx, t in ipairs(TABS) do
        local tabBtn = createTabButton(f, idx, t.label)
        if idx == 1 then
            tabBtn:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 8, 2)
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

local DEFAULT_MINIMAP_ANGLE = 220
local MINIMAP_ICON_TEXTURE = "Interface\\Icons\\Spell_Holy_LayOnHands"
local atan2 = math.atan2 or math.atan

local MINIMAP_SHAPES = {
    ["ROUND"] = { true, true, true, true },
    ["SQUARE"] = { false, false, false, false },
    ["CORNER-TOPLEFT"] = { false, false, false, true },
    ["CORNER-TOPRIGHT"] = { false, false, true, false },
    ["CORNER-BOTTOMLEFT"] = { false, true, false, false },
    ["CORNER-BOTTOMRIGHT"] = { true, false, false, false },
    ["SIDE-LEFT"] = { false, true, false, true },
    ["SIDE-RIGHT"] = { true, false, true, false },
    ["SIDE-TOP"] = { false, false, true, true },
    ["SIDE-BOTTOM"] = { true, true, false, false },
    ["TRICORNER-TOPLEFT"] = { false, true, true, true },
    ["TRICORNER-TOPRIGHT"] = { true, false, true, true },
    ["TRICORNER-BOTTOMLEFT"] = { true, true, false, true },
    ["TRICORNER-BOTTOMRIGHT"] = { true, true, true, false },
}

local function computeMinimapOffset(angleDeg, width, height, shape)
    local rad = math.rad(tonumber(angleDeg) or DEFAULT_MINIMAP_ANGLE)
    local x, y = math.cos(rad), math.sin(rad)
    local w = ((tonumber(width) or 140) / 2) + 5
    local h = ((tonumber(height) or 140) / 2) + 5

    local isRound = true
    if shape == "SQUARE" then
        isRound = false
    elseif shape and shape ~= "ROUND" then
        local q = 1
        if x < 0 then q = q + 1 end
        if y > 0 then q = q + 2 end
        local quad = MINIMAP_SHAPES[shape]
        if quad then isRound = quad[q] end
    end

    if isRound then
        return x * w, y * h
    end
    local diagW = math.sqrt(2 * (w * w)) - 10
    local diagH = math.sqrt(2 * (h * h)) - 10
    return math.max(-w, math.min(x * diagW, w)), math.max(-h, math.min(y * diagH, h))
end

function G.UpdateMinimapButtonPosition()
    if not launcherIcon then return end
    local angle = tonumber(HelpingHandGuildDB and HelpingHandGuildDB.minimapAngle) or DEFAULT_MINIMAP_ANGLE
    if Minimap then
        local mw = Minimap.GetWidth and Minimap:GetWidth() or 140
        local mh = Minimap.GetHeight and Minimap:GetHeight() or 140
        local shape = type(GetMinimapShape) == "function" and GetMinimapShape() or "ROUND"
        local x, y = computeMinimapOffset(angle, mw, mh, shape)
        launcherIcon:ClearAllPoints()
        launcherIcon:SetPoint("CENTER", Minimap, "CENTER", x, y)
    elseif UIParent then
        launcherIcon:ClearAllPoints()
        launcherIcon:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -180, -140)
    end
end

function G.ResetMinimapButton()
    G.Init()
    HelpingHandGuildDB.showLauncherIcon = true
    HelpingHandGuildDB.minimapAngle = DEFAULT_MINIMAP_ANGLE
    HelpingHandGuildDB.iconPos = nil
    G.InitLauncherIcon()
    if launcherIcon then
        G.UpdateMinimapButtonPosition()
        launcherIcon:Show()
    end
end

local function onMinimapDragUpdate(self)
    if not Minimap or type(GetCursorPosition) ~= "function" or not Minimap.GetCenter then return end
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local scale = Minimap.GetEffectiveScale and Minimap:GetEffectiveScale() or 1
    if not mx or not my or not cx or not cy or scale <= 0 then return end
    cx, cy = cx / scale, cy / scale
    local angle = math.deg(atan2(cy - my, cx - mx))
    if angle < 0 then angle = angle + 360 end
    G.Init()
    HelpingHandGuildDB.minimapAngle = math.floor(angle + 0.5)
    G.UpdateMinimapButtonPosition()
end

function G.InitLauncherIcon()
    if not CreateFrame then return end
    local parent = Minimap or UIParent
    if not parent then return end
    G.Init()
    if launcherIcon then
        G.UpdateMinimapButtonPosition()
        if HelpingHandGuildDB.showLauncherIcon == false then
            launcherIcon:Hide()
        else
            launcherIcon:Show()
        end
        return
    end
    if HelpingHandGuildDB.showLauncherIcon == false then return end

    launcherIcon = CreateFrame("Button", "HelpingHandGuildMinimapButton", parent)
    launcherIcon:SetSize(31, 31)
    launcherIcon:SetFrameStrata("MEDIUM")
    launcherIcon:SetFrameLevel(8)
    if launcherIcon.SetFixedFrameStrata then launcherIcon:SetFixedFrameStrata(true) end
    if launcherIcon.SetFixedFrameLevel then launcherIcon:SetFixedFrameLevel(true) end
    launcherIcon:EnableMouse(true)
    launcherIcon:RegisterForDrag("LeftButton")
    launcherIcon:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    launcherIcon:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local background = launcherIcon:CreateTexture(nil, "BACKGROUND")
    background:SetSize(24, 24)
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    background:SetPoint("CENTER", launcherIcon, "CENTER", 0, 0)
    launcherIcon.background = background

    local icon = launcherIcon:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(MINIMAP_ICON_TEXTURE)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icon:SetPoint("CENTER", launcherIcon, "CENTER", 0, 0)
    local masked = false
    if icon.SetMask then
        masked = pcall(icon.SetMask, icon, "Interface\\CharacterFrame\\TempPortraitAlphaMask")
    end
    icon:SetSize(masked and 20 or 17, masked and 20 or 17)
    launcherIcon.icon = icon

    local overlay = launcherIcon:CreateTexture(nil, "OVERLAY")
    overlay:SetSize(53, 53)
    overlay:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    overlay:SetPoint("TOPLEFT", launcherIcon, "TOPLEFT", 0, 0)
    launcherIcon.border = overlay

    local dragging = false
    launcherIcon:SetScript("OnMouseDown", function()
        dragging = false
        icon:ClearAllPoints()
        icon:SetPoint("CENTER", launcherIcon, "CENTER", 1, -1)
    end)
    launcherIcon:SetScript("OnMouseUp", function()
        icon:ClearAllPoints()
        icon:SetPoint("CENTER", launcherIcon, "CENTER", 0, 0)
    end)
    launcherIcon:SetScript("OnDragStart", function(self)
        dragging = true
        if self.LockHighlight then self:LockHighlight() end
        self:SetScript("OnUpdate", onMinimapDragUpdate)
        hideTooltip()
    end)
    launcherIcon:SetScript("OnDragStop", function(self)
        dragging = false
        self:SetScript("OnUpdate", nil)
        if self.UnlockHighlight then self:UnlockHighlight() end
    end)
    launcherIcon:SetScript("OnClick", function(_, button)
        if dragging then return end
        if button == "RightButton" then
            G.Toggle("settings")
        else
            G.Toggle()
        end
    end)
    launcherIcon:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        local anchor = "ANCHOR_LEFT"
        if self.GetCenter and UIParent and UIParent.GetWidth then
            local cx = self:GetCenter()
            local sw = UIParent:GetWidth()
            if cx and sw and cx < (sw / 2) then anchor = "ANCHOR_RIGHT" end
        end
        GameTooltip:SetOwner(self, anchor)
        local d = G.Data()
        GameTooltip:AddLine(d.guildName or "Helping Hand Guild", 0.95, 0.86, 0.60)
        local bankCount = type(d.bank) == "table" and #d.bank or 0
        local memberCount = type(d.members) == "table" and #d.members or 0
        local recipeCount = type(d.recipes) == "table" and #d.recipes or 0
        GameTooltip:AddLine(bankCount .. " bank items · " .. recipeCount .. " recipes · " .. memberCount .. " members", 0.85, 0.84, 0.80)
        GameTooltip:AddLine(formatSyncAge(d.updatedAt), 0.70, 0.68, 0.62)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Left-click: Toggle Guild Hall  ·  Right-click: Settings", 0.62, 0.58, 0.50)
        GameTooltip:AddLine("Drag: Move around minimap", 0.62, 0.58, 0.50)
        GameTooltip:Show()
    end)
    launcherIcon:SetScript("OnLeave", hideTooltip)

    G.UpdateMinimapButtonPosition()
end

function G.OnSyncUpdate()
    if frame and frame:IsShown() then
        refreshList()
    end
end

function G.Toggle(msg)
    G.Init()
    local arg = type(msg) == "string" and msg:lower():match("^%s*(%S+)") or ""
    if arg == "icon" or arg == "minimap" then
        G.ResetMinimapButton()
        return
    end
    if arg == "sync" then
        if G.Sync and G.Sync.RequestSync then
            if G.Sync.RequestSync() then
                G.Print("Checking online guild peers for signed updates...")
            else
                G.Print("Server public key is not pinned yet. Download Kit from the guild website or sync via Bridge.")
            end
        end
        return
    end
    if arg == "liq" then arg = "liquidation" end
    if arg == "bank" or arg == "liquidation" or arg == "crafters" or arg == "members" or arg == "activity" or arg == "guild" or arg == "settings" then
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
