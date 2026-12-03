local H = HelpingHand
local window, content, status, statusIcon, iconLabel, iconBadge
local tabButtons = {}
local activeTab = "Guild"
local selectedRecapKey = "7"

local TABS = {
    { id = "Guild", label = "Guild" },
    { id = "Characters", label = "Characters" },
}

local POST_ROWS = {
    { key = "full", label = "Full Update (7d + Leaderboard)", cmd = "/hh update" },
    { key = "1", label = "24-hour Guild Recap", cmd = "/hh recap 24h" },
    { key = "7", label = "7-day Guild Recap", cmd = "/hh recap 7d" },
    { key = "30", label = "30-day Guild Recap", cmd = "/hh recap 30d" },
    { key = "0", label = "All-time Guild Recap", cmd = "/hh recap all" },
    { key = "leaderboard", label = "Guild Leaderboard", cmd = "/hh leaderboard" },
}

local function printLocal(msg)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage("|cffd4af55[Helping Hand]|r " .. tostring(msg))
    end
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

local function normalizeRecapKey(period)
    local p = type(period) == "string" and period:lower() or ""
    if p == "1" or p == "24h" or p == "day" then
        return "1"
    elseif p == "30" or p == "30d" or p == "month" then
        return "30"
    elseif p == "0" or p == "all" or p == "alltime" or p == "all-time" then
        return "0"
    elseif p == "leaderboard" or p == "lb" or p == "ranks" or p == "top" then
        return "leaderboard"
    elseif p == "full" or p == "update" or p == "both" or p == "combined" then
        return "full"
    end
    return "7"
end

local function recapLabel(key)
    if key == "1" then return "24h" end
    if key == "30" then return "30d" end
    if key == "0" then return "All-time" end
    if key == "leaderboard" then return "Leaderboard" end
    if key == "full" then return "Full Update" end
    return "7d"
end

local function recapLinesFor(key)
    local data = type(HelpingHand_SyncedRecap) == "table" and HelpingHand_SyncedRecap or nil
    local lines = data and type(data[key]) == "table" and data[key] or nil
    return (lines and #lines > 0) and lines or nil
end

function H.PostRecap(period, previewOnly)
    local key = normalizeRecapKey(period)
    local labelText = recapLabel(key)
    local lines = recapLinesFor(key)
    if not lines then
        local msg = "No synced " .. labelText .. " post found yet. Sync in the desktop app, then /reload."
        printLocal(msg)
        if status then status:SetText(msg) end
        return false, msg
    end
    if previewOnly then
        printLocal("Preview (" .. labelText .. ", " .. #lines .. " parts):")
        for _, line in ipairs(lines) do
            printLocal("/g " .. tostring(line))
        end
        if status then status:SetText("Previewed " .. #lines .. " " .. labelText .. " part(s) in your chat window.") end
        return true
    end
    local sendChat = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if type(sendChat) ~= "function" then
        printLocal("SendChatMessage is unavailable.")
        return false
    end
    local function sanitizeChat(raw)
        local s = tostring(raw or "")
        s = s:gsub("%s*|%s*", " - ")
        s = s:gsub("|", "/")
        return s
    end
    local function sendOne(msgText)
        local ok, err = pcall(sendChat, msgText, "GUILD")
        if not ok then
            printLocal("Failed to post to /g: " .. tostring(err))
        end
    end
    for i, line in ipairs(lines) do
        local text = sanitizeChat(line)
        if i == 1 or not (C_Timer and C_Timer.After) then
            sendOne(text)
        else
            C_Timer.After((i - 1) * 0.7, function()
                sendOne(text)
            end)
        end
    end
    local doneMsg = "Posting " .. #lines .. " " .. labelText .. " part(s) to guild chat."
    printLocal(doneMsg)
    if status then status:SetText(doneMsg) end
    return true, doneMsg
end

local function clearContent()
    for _, child in ipairs({content:GetChildren()}) do child:Hide() end
    for _, region in ipairs({content:GetRegions()}) do region:Hide() end
end

local function makeLabel(parent, value, x, y, width, fontObj)
    local field = parent:CreateFontString(nil, "OVERLAY", fontObj or "GameFontHighlight")
    field:SetPoint("TOPLEFT", x, y)
    field:SetWidth(width or 430)
    field:SetJustifyH("LEFT")
    field:SetText(value)
    return field
end

local function makeDivider(parent, y)
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
    line:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, y)
    line:SetColorTexture(0.55, 0.46, 0.28, 0.35)
    return line
end

local function makeActionRow(parent, y, index, leftText, rightText, rightColor, onLeftClick, onRightClick, tooltipFn)
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(parent:GetWidth(), 26)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    if index % 2 == 0 then
        bg:SetColorTexture(1, 1, 1, 0.035)
    else
        bg:SetColorTexture(0, 0, 0, 0)
    end

    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    hl:SetBlendMode("ADD")
    hl:SetAllPoints()

    local left = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    left:SetPoint("LEFT", row, "LEFT", 8, 0)
    left:SetWidth(290)
    left:SetJustifyH("LEFT")
    left:SetText(leftText)

    local right = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    right:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    right:SetJustifyH("RIGHT")
    if rightColor then right:SetTextColor(rightColor[1], rightColor[2], rightColor[3]) end
    right:SetText(rightText)

    row:SetScript("OnClick", function(_, btn)
        if btn == "RightButton" and onRightClick then
            onRightClick()
        elseif onLeftClick then
            onLeftClick()
        end
    end)
    if tooltipFn then
        row:SetScript("OnEnter", function(self) showTooltip(self, tooltipFn) end)
        row:SetScript("OnLeave", hideTooltip)
    end
    return row
end

local function capture(guild)
    local _, message = H.Capture(guild)
    if status then status:SetText(message) end
end

local function renderTab(name)
    activeTab = name
    for idx, t in ipairs(TABS) do
        local btn = tabButtons[idx]
        if btn then
            if PanelTemplates_SelectTab and PanelTemplates_DeselectTab then
                if t.id == name then PanelTemplates_SelectTab(btn) else PanelTemplates_DeselectTab(btn) end
            else
                if t.id == name then btn:LockHighlight() else btn:UnlockHighlight() end
            end
        end
    end
    clearContent()

    if name == "Characters" then
        local identity = H.Identity()
        makeLabel(content, "Character: " .. (identity and identity.name or "Unavailable"), 4, -4, 300, "GameFontNormal")
        makeLabel(content, "Realm: " .. (identity and identity.realm or "Unavailable"), 4, -24, 300, "GameFontHighlightSmall")

        local capBtn = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
        capBtn:SetSize(136, 24)
        capBtn:SetPoint("TOPRIGHT", content, "TOPRIGHT", -2, -4)
        capBtn:SetText("Capture my data")
        capBtn:SetScript("OnClick", function() capture(false) end)

        makeDivider(content, -48)
        makeLabel(content, "Professions", 4, -58, 300, "GameFontNormal")

        local profs = H.Professions() or {}
        if #profs > 0 then
            for i, p in ipairs(profs) do
                makeActionRow(
                    content,
                    -78 - (i - 1) * 26,
                    i,
                    p.name or "Profession",
                    tostring(p.rank or 0) .. " / " .. tostring(p.maxRank or 0),
                    { 0.90, 0.80, 0.50 }
                )
            end
        else
            local empty = makeLabel(content, "Open your Skills window in-game to load professions.", 8, -84, 420, "GameFontDisable")
            empty:SetJustifyH("LEFT")
        end

        status:SetText("Auto-captures on /reload or logout. Sync via the desktop app.")
    else
        local info = H.BankSyncStatus and H.BankSyncStatus() or { summary = "Ready.", lines = {} }
        makeLabel(content, info.summary or "Ready.", 4, -4, 300, "GameFontNormal")
        local detailText = #(info.lines or {}) > 0 and table.concat(info.lines, "\n") or "No bank scans recorded yet."
        local detail = makeLabel(content, detailText, 4, -24, 300, "GameFontHighlightSmall")
        detail:SetTextColor(0.75, 0.72, 0.64)

        local capBtn = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
        capBtn:SetSize(136, 24)
        capBtn:SetPoint("TOPRIGHT", content, "TOPRIGHT", -2, -4)
        capBtn:SetText("Capture guild data")
        capBtn:SetScript("OnClick", function() capture(true) end)
        capBtn:SetScript("OnEnter", function(self)
            showTooltip(self, function(tip)
                tip:AddLine("Capture Guild Data", 1, 0.88, 0.55)
                tip:AddLine("Saves roster, bank inventory, and guild bank logs to SavedVariables for the desktop sync app.", 0.9, 0.9, 0.9, true)
            end)
        end)
        capBtn:SetScript("OnLeave", hideTooltip)

        makeDivider(content, -74)
        makeLabel(content, "Guild Chat Posts", 4, -84, 260, "GameFontNormal")
        local hint = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        hint:SetPoint("TOPRIGHT", content, "TOPRIGHT", -4, -85)
        hint:SetTextColor(0.65, 0.62, 0.56)
        hint:SetText("Left-click: Post /g  ·  Right-click: Preview")

        for i, item in ipairs(POST_ROWS) do
            local lines = recapLinesFor(item.key)
            local count = lines and #lines or 0
            local rightText = count > 0 and (count .. (count == 1 and " part" or " parts")) or "Not synced"
            local rightColor = count > 0 and { 0.42, 0.88, 0.48 } or { 0.55, 0.55, 0.58 }
            local key = item.key
            local rowLabel = item.label
            local cmdText = item.cmd

            makeActionRow(
                content,
                -106 - (i - 1) * 28,
                i,
                rowLabel,
                rightText,
                rightColor,
                function()
                    selectedRecapKey = key
                    H.PostRecap(key, false)
                end,
                function()
                    selectedRecapKey = key
                    H.PostRecap(key, true)
                end,
                function(tip)
                    tip:AddLine(rowLabel, 1, 0.88, 0.55)
                    tip:AddLine("Slash command: " .. cmdText, 0.65, 0.65, 0.68)
                    local synced = recapLinesFor(key)
                    if synced then
                        tip:AddLine(" ")
                        for _, line in ipairs(synced) do
                            tip:AddLine("/g " .. tostring(line), 0.25, 1.0, 0.25, true)
                        end
                        tip:AddLine(" ")
                        tip:AddLine("Left-click to post to /g  ·  Right-click to preview locally", 0.75, 0.72, 0.64)
                    else
                        tip:AddLine(" ")
                        tip:AddLine("Not synced yet. Click Sync Now in the desktop app, then /reload.", 0.85, 0.65, 0.45, true)
                    end
                end
            )
        end

        status:SetText("Hover any post to preview. Drag HH badge to reposition.")
    end
end

function H.UpdateStatusIcon()
    if not statusIcon or not H.BankSyncStatus then return end
    local info = H.BankSyncStatus()
    iconBadge:SetText(info.badge or "HH")
    if info.state == "action" then
        statusIcon:SetBackdropBorderColor(0.92, 0.72, 0.28, 1)
        iconBadge:SetTextColor(0.98, 0.82, 0.36)
    elseif info.state == "reload" then
        statusIcon:SetBackdropBorderColor(0.45, 0.76, 0.96, 1)
        iconBadge:SetTextColor(0.62, 0.86, 1.0)
    else
        statusIcon:SetBackdropBorderColor(0.32, 0.68, 0.42, 1)
        iconBadge:SetTextColor(0.56, 0.86, 0.62)
    end
end

function H.InitStatusIcon()
    if statusIcon or not CreateFrame or not UIParent then return end
    H.Initialize()
    statusIcon = CreateFrame("Button", "HelpingHandStatusIcon", UIParent, "BackdropTemplate")
    statusIcon:SetSize(44, 44)
    statusIcon:SetFrameStrata("MEDIUM")
    statusIcon:SetClampedToScreen(true)
    statusIcon:SetMovable(true)
    statusIcon:EnableMouse(true)
    statusIcon:RegisterForDrag("LeftButton")
    statusIcon:RegisterForClicks("LeftButtonUp")

    local pos = type(HelpingHandDB) == "table" and HelpingHandDB.iconPos or nil
    if type(pos) == "table" and pos.point and pos.x and pos.y then
        statusIcon:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x, pos.y)
    else
        statusIcon:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -220, -140)
    end

    statusIcon:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 2})
    statusIcon:SetBackdropColor(0.06, 0.07, 0.09, 0.92)
    statusIcon:SetBackdropBorderColor(0.78, 0.64, 0.37, 1)

    iconLabel = statusIcon:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    iconLabel:SetPoint("TOP", statusIcon, "TOP", 0, -5)
    iconLabel:SetTextColor(0.86, 0.78, 0.58)
    iconLabel:SetText("HH")

    iconBadge = statusIcon:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    iconBadge:SetPoint("BOTTOM", statusIcon, "BOTTOM", 0, 5)
    iconBadge:SetText("OK")

    local dragged = false
    statusIcon:SetScript("OnDragStart", function(self)
        dragged = true
        self:StartMoving()
    end)
    statusIcon:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        H.Initialize()
        HelpingHandDB.iconPos = { point = point, relPoint = relPoint, x = math.floor(x + 0.5), y = math.floor(y + 0.5) }
    end)
    statusIcon:SetScript("OnClick", function()
        if dragged then dragged = false return end
        H.Toggle()
    end)
    statusIcon:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        local info = H.BankSyncStatus and H.BankSyncStatus() or { summary = "Helping Hand", lines = {} }
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Helping Hand", 0.93, 0.86, 0.67)
        GameTooltip:AddLine(info.summary or "", 1, 1, 1, true)
        for _, line in ipairs(info.lines or {}) do
            GameTooltip:AddLine(line, 0.75, 0.72, 0.64)
        end
        GameTooltip:AddLine("Left-click: Open window  ·  Drag: Move icon", 0.62, 0.58, 0.50)
        GameTooltip:Show()
    end)
    statusIcon:SetScript("OnLeave", hideTooltip)

    H.UpdateStatusIcon()
end

local function createTabButton(parent, idx, labelText)
    local name = "HelpingHandWindowTab" .. idx
    local ok, btn = pcall(CreateFrame, "Button", name, parent, "PanelTabButtonTemplate")
    if not ok or not btn then
        ok, btn = pcall(CreateFrame, "Button", name, parent, "CharacterFrameTabButtonTemplate")
    end
    if not ok or not btn then
        btn = CreateFrame("Button", name, parent, "UIPanelButtonTemplate")
        btn:SetSize(96, 26)
    end
    btn:SetID(idx)
    btn:SetText(labelText)
    return btn
end

local function buildWindow()
    if window then return end
    local f = CreateFrame("Frame", "HelpingHandWindow", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(480, 368)
    f:SetPoint("CENTER")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()

    if UISpecialFrames then
        table.insert(UISpecialFrames, "HelpingHandWindow")
    end
    if f.TitleText then
        f.TitleText:SetText("Helping Hand")
    end

    content = CreateFrame("Frame", nil, f)
    content:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -34)
    content:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 30)

    status = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    status:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 10)
    status:SetWidth(448)
    status:SetJustifyH("LEFT")
    status:SetTextColor(0.74, 0.72, 0.66)

    for idx, t in ipairs(TABS) do
        local tabBtn = createTabButton(f, idx, t.label)
        if idx == 1 then
            tabBtn:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 12, 2)
        else
            tabBtn:SetPoint("LEFT", tabButtons[idx - 1], "RIGHT", -14, 0)
        end
        tabBtn:SetScript("OnClick", function()
            renderTab(t.id)
        end)
        if PanelTemplates_TabResize then
            pcall(PanelTemplates_TabResize, tabBtn, 0)
        end
        tabButtons[idx] = tabBtn
    end
    if PanelTemplates_SetNumTabs then
        pcall(PanelTemplates_SetNumTabs, f, #TABS)
    end

    window = f
    renderTab("Guild")
end

function H.Toggle(msg)
    H.Initialize()
    local cmd, arg
    if type(msg) == "string" then
        cmd, arg = msg:match("^%s*(%S+)%s*(.*)$")
    end
    if cmd then cmd = cmd:lower() end
    if cmd == "update" or cmd == "full" then
        local previewOnly = type(arg) == "string" and (arg:lower():find("preview", 1, true) ~= nil or arg:lower():find("test", 1, true) ~= nil)
        H.PostRecap("full", previewOnly)
        return
    end
    if cmd == "leaderboard" or cmd == "lb" then
        local previewOnly = type(arg) == "string" and (arg:lower():find("preview", 1, true) ~= nil or arg:lower():find("test", 1, true) ~= nil)
        H.PostRecap("leaderboard", previewOnly)
        return
    end
    if cmd == "recap" then
        local previewOnly = false
        local periodArg = nil
        if type(arg) == "string" then
            for token in arg:lower():gmatch("%S+") do
                if token == "preview" or token == "test" then
                    previewOnly = true
                elseif not periodArg then
                    periodArg = token
                end
            end
        end
        H.PostRecap(periodArg or selectedRecapKey or "7", previewOnly)
        return
    end
    if cmd == "icon" then
        H.InitStatusIcon()
        if statusIcon then
            statusIcon:ClearAllPoints()
            statusIcon:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -220, -140)
            statusIcon:Show()
            HelpingHandDB.iconPos = nil
        end
        return
    end
    buildWindow()
    if window:IsShown() then
        window:Hide()
    else
        window:Show()
        renderTab(activeTab)
    end
end

SLASH_HELPINGHAND1 = "/hh"
SLASH_HELPINGHAND2 = "/helpinghand"
SlashCmdList.HELPINGHAND = H.Toggle
