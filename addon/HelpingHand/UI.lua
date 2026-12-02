local H = HelpingHand
local window, content, status, statusIcon, iconLabel, iconBadge
local tabs = {}

local function label(parent, value, x, y, width)
    local field = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    field:SetPoint("TOPLEFT", x, y)
    field:SetWidth(width or 520)
    field:SetJustifyH("LEFT")
    field:SetTextColor(0.92, 0.92, 0.94)
    field:SetText(value)
    return field
end

local function button(parent, value, x, y, fn, width)
    local control = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    control:SetSize(width or 180, 32)
    control:SetPoint("TOPLEFT", x, y)
    control:SetText(value)
    control:SetScript("OnClick", fn)
    return control
end

local function clear()
    for _, child in ipairs({content:GetChildren()}) do child:Hide() end
    for _, region in ipairs({content:GetRegions()}) do region:Hide() end
end

local function printLocal(msg)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage("|cffd4af55[Helping Hand]|r " .. tostring(msg))
    end
end

local selectedRecapKey = "7"

local RECAP_PERIODS = {
    { key = "1", label = "24h", width = 64 },
    { key = "7", label = "7d", width = 64 },
    { key = "30", label = "30d", width = 64 },
    { key = "0", label = "All time", width = 88 },
}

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
    end
    return "7"
end

local function recapLabel(key)
    if key == "1" then return "24h" end
    if key == "30" then return "30d" end
    if key == "0" then return "All-time" end
    if key == "leaderboard" then return "Leaderboard" end
    return "7d"
end

function H.PostRecap(period, previewOnly)
    local key = normalizeRecapKey(period)
    local labelText = recapLabel(key)
    local data = type(HelpingHand_SyncedRecap) == "table" and HelpingHand_SyncedRecap or nil
    local lines = data and type(data[key]) == "table" and data[key] or nil
    if not lines or #lines == 0 then
        local msg = "No synced " .. labelText .. " recap found yet. Sync in the desktop app, then /reload."
        printLocal(msg)
        if status then status:SetText(msg) end
        return false, msg
    end
    if previewOnly then
        printLocal("Preview (" .. labelText .. " recap, " .. #lines .. " parts):")
        for _, line in ipairs(lines) do
            printLocal("/g " .. tostring(line))
        end
        if status then status:SetText("Previewed " .. #lines .. " " .. labelText .. " recap part(s) in your chat window.") end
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
    local doneMsg = "Posting " .. #lines .. " " .. labelText .. " recap part(s) to guild chat."
    printLocal(doneMsg)
    if status then status:SetText(doneMsg) end
    return true, doneMsg
end

local function capture(guild)
    local _, message = H.Capture(guild)
    status:SetText(message)
end

local function tab(name)
    clear()
    for title, control in pairs(tabs) do
        if title == name then control:LockHighlight() else control:UnlockHighlight() end
    end
    if name == "Characters" then
        local identity = H.Identity()
        label(content, "Character: " .. (identity and identity.name or "Unavailable"), 0, 0)
        label(content, "Realm: " .. (identity and identity.realm or "Unavailable"), 0, -28)
        local names = {}
        for _, p in ipairs(H.Professions() or {}) do names[#names + 1] = p.name .. " " .. p.rank .. "/" .. p.maxRank end
        label(content, #names > 0 and table.concat(names, "\n") or "Open your Skills window to load professions.", 0, -72)
        button(content, "Capture my data", 0, -184, function() capture(false) end)
        status:SetText("Auto-captures on /reload or logout. Use the desktop app to sync.")
    else
        local info = H.BankSyncStatus and H.BankSyncStatus() or { summary = "Ready.", lines = {} }
        label(content, "Bank status: " .. (info.summary or "Ready."), 0, 0)
        local detailText = #(info.lines or {}) > 0 and table.concat(info.lines, "\n") or "No native bank scans recorded yet."
        label(content, detailText, 0, -28)
        label(content, "Opening bank, mail, or trades on a gbank alt records inventory & donations.", 0, -82)

        local recapInfoLabel = label(content, "", 0, -144)
        local periodButtons = {}
        local postBtn
        local function refreshRecapControls()
            for _, p in ipairs(RECAP_PERIODS) do
                local btn = periodButtons[p.key]
                if btn then
                    if p.key == selectedRecapKey then btn:LockHighlight() else btn:UnlockHighlight() end
                end
            end
            local lbl = recapLabel(selectedRecapKey)
            local lines = type(HelpingHand_SyncedRecap) == "table" and type(HelpingHand_SyncedRecap[selectedRecapKey]) == "table" and HelpingHand_SyncedRecap[selectedRecapKey] or nil
            local count = lines and #lines or 0
            if count > 0 then
                recapInfoLabel:SetText(lbl .. " recap ready (" .. count .. " part" .. (count == 1 and "" or "s") .. "). Or /hh recap [24h|7d|30d|all]")
            else
                recapInfoLabel:SetText("No " .. lbl .. " recap synced yet. Sync in desktop app, then /reload.")
            end
            if postBtn then
                postBtn:SetText("Post " .. lbl .. " Recap")
            end
        end

        local px = 0
        for _, p in ipairs(RECAP_PERIODS) do
            local key = p.key
            local btn = button(content, p.label, px, -110, function()
                selectedRecapKey = key
                refreshRecapControls()
            end, p.width)
            btn:SetHeight(24)
            periodButtons[key] = btn
            px = px + p.width + 6
        end

        button(content, "Capture guild data", 0, -172, function() capture(true) end, 168)
        postBtn = button(content, "Post 7d Recap", 178, -172, function() H.PostRecap(selectedRecapKey, false) end, 178)
        button(content, "Preview Recap", 366, -172, function() H.PostRecap(selectedRecapKey, true) end, 146)

        local lbLines = type(HelpingHand_SyncedRecap) == "table" and type(HelpingHand_SyncedRecap["leaderboard"]) == "table" and HelpingHand_SyncedRecap["leaderboard"] or nil
        local lbCount = lbLines and #lbLines or 0
        local lbText = lbCount > 0 and ("Leaderboard ready (" .. lbCount .. " part" .. (lbCount == 1 and "" or "s") .. "). Or /hh leaderboard") or "No leaderboard synced yet. Sync in desktop app, then /reload."
        label(content, lbText, 0, -214)
        button(content, "Post Leaderboard", 0, -238, function() H.PostRecap("leaderboard", false) end, 178)
        button(content, "Preview Leaderboard", 188, -238, function() H.PostRecap("leaderboard", true) end, 178)

        refreshRecapControls()
        status:SetText("Use /hh recap [24h|7d|30d|all] or /hh leaderboard [preview].")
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
    statusIcon:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)

    H.UpdateStatusIcon()
end

function H.Toggle(msg)
    H.Initialize()
    local cmd, arg
    if type(msg) == "string" then
        cmd, arg = msg:match("^%s*(%S+)%s*(.*)$")
    end
    if cmd then cmd = cmd:lower() end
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
    if window then window:SetShown(not window:IsShown()) return end
    window = CreateFrame("Frame", "HelpingHandWindow", UIParent, "BackdropTemplate")
    window:SetSize(580, 468)
    window:SetPoint("CENTER")
    window:SetMovable(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)
    window:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
    window:SetBackdropColor(0.06, 0.07, 0.09, 0.98)
    window:SetBackdropBorderColor(0.3, 0.32, 0.38, 1)
    label(window, "Helping Hand", 16, -18)
    button(window, "X", 530, -8, function() window:Hide() end, 32)
    for i, name in ipairs({"Characters", "Guild"}) do
        tabs[name] = button(window, name, 16 + (i - 1) * 184, -56, function() tab(name) end, 176)
    end
    content = CreateFrame("Frame", nil, window)
    content:SetPoint("TOPLEFT", 24, -112)
    content:SetSize(532, 280)
    status = label(window, "", 24, -400, 532)
    tab("Guild")
end

SLASH_HELPINGHAND1 = "/hh"
SLASH_HELPINGHAND2 = "/helpinghand"
SlashCmdList.HELPINGHAND = H.Toggle
