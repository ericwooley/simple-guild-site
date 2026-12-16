local H = HelpingHand
local window, content, status, statusIcon, iconLabel, iconBadge, iconAccent, iconFrame, iconArt, iconDot
local previewBox, scrollFrame, scrollChild, previewText
local promoScrollFrame, promoScrollChild, promoNextBtn
local promoRowPool = {}
local tabButtons = {}
local activeTab = "Guild"
local selectedRecapKey = "7"

local TABS = {
    { id = "Guild", label = "Guild" },
    { id = "Promotions", label = "Promotions" },
    { id = "Characters", label = "Characters" },
}

local PERIOD_OPTIONS = {
    { key = "1", label = "24h" },
    { key = "7", label = "7d" },
    { key = "30", label = "30d" },
    { key = "0", label = "All" },
}

local COMMUNITY_TICKET_ID = "5ppRYE5ieN5"
local COMMUNITY_NAME = "Band of the Helping Hand"

function H.CommunityInviteLink()
    local clubType = (Enum and Enum.ClubType and Enum.ClubType.Character) or 1
    if type(GetClubTicketLink) == "function" then
        local ok, link = pcall(GetClubTicketLink, COMMUNITY_TICKET_ID, COMMUNITY_NAME, clubType)
        if ok and type(link) == "string" and link ~= "" then
            return link
        end
    end
    local labelText = "Join: " .. COMMUNITY_NAME
    if type(CLUB_INVITE_HYPERLINK_TEXT) == "string" and CLUB_INVITE_HYPERLINK_TEXT:find("%s", 1, true) then
        local okFmt, formatted = pcall(string.format, CLUB_INVITE_HYPERLINK_TEXT, COMMUNITY_NAME)
        if okFmt and type(formatted) == "string" and formatted ~= "" then
            labelText = formatted
        end
    end
    if LinkUtil and type(LinkUtil.FormatLink) == "function" then
        local ok, link = pcall(LinkUtil.FormatLink, "clubTicket", "[" .. labelText .. "]", COMMUNITY_TICKET_ID)
        if ok and type(link) == "string" and link ~= "" then
            if link:sub(1, 2) == "|c" then return link end
            return "|cffffd200" .. link .. "|r"
        end
    end
    return "|cffffd200|HclubTicket:" .. COMMUNITY_TICKET_ID .. "|h[" .. labelText .. "]|h|r"
end

local DIRECTION_ANNOUNCEMENTS = {
    {
        key = "includeDirectionFull",
        short = "full",
        aliases = { "1", "full", "direction", "charter", "intro" },
        label = "New direction",
        title = "New Direction Announcement",
        lines = {
            "I've been thinking a lot about the direction of this guild and where it fits with how people want to play. I want Band of the Helping Hand to be a leveling & mentorship guild: graduate from the guild, not the community!",
            "At 60, you're encouraged to join whichever endgame guild fits your goals - no pressure to stay. Keep an alt here, help the next wave of levelers, use the bank freely while leveling, and stay connected in our in-game Community!",
            "Join our in-game Community on your main & alts so we all stay together even across guilds: {{communityLink}} - More info at bandofthehelpinghand.com",
        },
    },
    {
        key = "includeDirectionPayout",
        short = "payout",
        aliases = { "2", "payout", "farewell", "contrib" },
        label = "Payout & keep in touch",
        title = "Contribution Payout & Farewell",
        lines = {
            "If this new direction doesn't fit why you joined the guild, no hard feelings at all - we're happy to pay you out for your contributions, and we truly hope you keep in touch in the community!",
        },
    },
    {
        key = "includeDirectionReminder",
        short = "reminder",
        aliases = { "3", "reminder", "community", "bank" },
        label = "Community & bank",
        title = "Community & Bank Reminder",
        lines = {
            "Reminder: Graduate from the guild, not the community! Level together, ask for help, use the bank freely while leveling, and join our Community on main & alts: {{communityLink}}",
        },
    },
    {
        key = "includeDirectionInvite",
        short = "invite",
        aliases = { "4", "invite", "site", "web", "link" },
        label = "Site & invite",
        title = "Community Link & Website",
        lines = {
            "Join our in-game Community on your main & alts so we stay connected even after 60: {{communityLink}} - Site: bandofthehelpinghand.com",
        },
    },
}

local function renderAnnouncementLine(rawLine)
    local raw = tostring(rawLine or "")
    if raw:find("{{communityLink}}", 1, true) then
        local link = H.CommunityInviteLink()
        raw = raw:gsub("{{communityLink}}", function() return link end)
    end
    return raw
end

local function renderAnnouncementLines(preset)
    local out = {}
    if type(preset) ~= "table" then
        local s = renderAnnouncementLine(preset)
        if s ~= "" then out[1] = s end
        return out
    end
    local src = type(preset.lines) == "table" and preset.lines or { preset.text }
    for _, line in ipairs(src) do
        local s = renderAnnouncementLine(line)
        if s ~= "" then
            out[#out + 1] = s
        end
    end
    return out
end

H.DIRECTION_ANNOUNCEMENTS = DIRECTION_ANNOUNCEMENTS
H.RenderAnnouncementLines = renderAnnouncementLines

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
    if key == "full" then return "Status Update" end
    return "7d"
end

local function syncedComposer()
    local data = type(HelpingHand_SyncedRecap) == "table" and HelpingHand_SyncedRecap or nil
    return data and type(data.composer) == "table" and data.composer or nil
end

local function recapLinesFor(key)
    local data = type(HelpingHand_SyncedRecap) == "table" and HelpingHand_SyncedRecap or nil
    local lines = data and type(data[key]) == "table" and data[key] or nil
    return (lines and #lines > 0) and lines or nil
end

local function composerDefaults()
    local c = syncedComposer()
    local d = c and type(c.defaults) == "table" and c.defaults or {}
    local days = d.days
    if days ~= "1" and days ~= "7" and days ~= "30" and days ~= "0" then
        days = "7"
    end
    return {
        days = days,
        includePrefix = d.includePrefix ~= false,
        includeRecap = d.includeRecap ~= false,
        includeQuotes = d.includeQuotes ~= false,
        includeBank = d.includeBank ~= false,
        includeLiquidation = d.includeLiquidation ~= false,
        includeLeaderboard = d.includeLeaderboard ~= false,
        includePostfix = d.includePostfix ~= false,
        includeDirectionFull = false,
        includeDirectionPayout = false,
        includeDirectionReminder = false,
        includeDirectionInvite = false,
        liquidationDays = tonumber(d.liquidationDays) or 7,
    }
end

local function getComposerState()
    H.Initialize()
    local def = composerDefaults()
    if type(HelpingHandDB.composer) ~= "table" then
        HelpingHandDB.composer = {
            days = def.days,
            includePrefix = def.includePrefix,
            includeRecap = def.includeRecap,
            includeQuotes = def.includeQuotes,
            includeBank = def.includeBank,
            includeLiquidation = def.includeLiquidation,
            includeLeaderboard = def.includeLeaderboard,
            includePostfix = def.includePostfix,
            includeDirectionFull = def.includeDirectionFull,
            includeDirectionPayout = def.includeDirectionPayout,
            includeDirectionReminder = def.includeDirectionReminder,
            includeDirectionInvite = def.includeDirectionInvite,
        }
    end
    local st = HelpingHandDB.composer
    if st.days ~= "1" and st.days ~= "7" and st.days ~= "30" and st.days ~= "0" then
        st.days = def.days
    end
    if st.includePrefix == nil then st.includePrefix = def.includePrefix end
    if st.includeRecap == nil then st.includeRecap = def.includeRecap end
    if st.includeQuotes == nil then st.includeQuotes = def.includeQuotes end
    if st.includeBank == nil then st.includeBank = def.includeBank end
    if st.includeLiquidation == nil then st.includeLiquidation = def.includeLiquidation end
    if st.includeLeaderboard == nil then st.includeLeaderboard = def.includeLeaderboard end
    if st.includePostfix == nil then st.includePostfix = def.includePostfix end
    for _, preset in ipairs(DIRECTION_ANNOUNCEMENTS) do
        if st[preset.key] == nil then st[preset.key] = false end
    end
    return st
end

local function selectedAnnouncementLines(st)
    local out = {}
    for _, preset in ipairs(DIRECTION_ANNOUNCEMENTS) do
        if st[preset.key] then
            for _, line in ipairs(renderAnnouncementLines(preset)) do
                table.insert(out, line)
            end
        end
    end
    return out
end

local function resolveAnnouncementLines(which)
    local token = type(which) == "string" and which:lower():gsub("^%s+", ""):gsub("%s+$", "") or ""
    if token == "" or token == "transition" or token == "all" then
        local out = {}
        for _, line in ipairs(renderAnnouncementLines(DIRECTION_ANNOUNCEMENTS[1])) do
            table.insert(out, line)
        end
        for _, line in ipairs(renderAnnouncementLines(DIRECTION_ANNOUNCEMENTS[2])) do
            table.insert(out, line)
        end
        return out, "New Direction Announcement"
    end
    for _, preset in ipairs(DIRECTION_ANNOUNCEMENTS) do
        for _, alias in ipairs(preset.aliases) do
            if token == alias then
                return renderAnnouncementLines(preset), preset.title
            end
        end
    end
    return nil, nil
end

local function appendLines(dst, src)
    if type(src) ~= "table" then return 0 end
    local added = 0
    for _, line in ipairs(src) do
        local s = type(line) == "string" and line or tostring(line or "")
        if s ~= "" then
            table.insert(dst, s)
            added = added + 1
        end
    end
    return added
end

local function buildComposedLines()
    local c = syncedComposer()
    local st = getComposerState()
    local announceLines = selectedAnnouncementLines(st)
    if not c then
        if #announceLines > 0 then
            return announceLines
        end
        return recapLinesFor("full") or recapLinesFor(st.days) or {}
    end
    local lines = {}
    if st.includePrefix then
        appendLines(lines, c.prefix)
    end
    local mainCount = 0
    mainCount = mainCount + appendLines(lines, announceLines)
    if st.includeRecap and type(c.recap) == "table" then
        mainCount = mainCount + appendLines(lines, c.recap[st.days])
    end
    if st.includeQuotes and type(c.quotes) == "table" then
        mainCount = mainCount + appendLines(lines, c.quotes[st.days])
    end
    if st.includeBank then
        mainCount = mainCount + appendLines(lines, c.bank)
    end
    if st.includeLiquidation then
        mainCount = mainCount + appendLines(lines, c.liquidation)
    end
    local lbSource = (st.includeRecap and type(c.leaderboardRepOnly) == "table" and #c.leaderboardRepOnly > 0)
        and c.leaderboardRepOnly
        or (type(c.leaderboard) == "table" and c.leaderboard or {})
    local lbLines = st.includeLeaderboard and lbSource or {}
    if mainCount > 0 and #lbLines > 0 and type(c.separator) == "string" and c.separator ~= "" then
        table.insert(lines, c.separator)
    end
    if st.includeLeaderboard then
        appendLines(lines, lbLines)
    end
    if st.includePostfix then
        appendLines(lines, c.postfix)
    end
    return lines
end

local function postLines(lines, labelText, previewOnly)
    if not lines or #lines == 0 then
        local msg = "Nothing to post for " .. labelText .. ". Check your selections or sync in the desktop app, then /reload."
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
        local preserved = {}
        local function stash(match)
            preserved[#preserved + 1] = match
            return "\1HH_LINK_" .. tostring(#preserved) .. "\2"
        end
        s = s:gsub("|c%x%x%x%x%x%x%x%x|HclubTicket:[^|\r\n]+|h%[[^|\r\n]+%]|h|r", stash)
        s = s:gsub("|HclubTicket:[^|\r\n]+|h%[[^|\r\n]+%]|h", stash)
        s = s:gsub("%s*|%s*", " - ")
        s = s:gsub("|", "/")
        s = s:gsub("\1HH_LINK_(%d+)\2", function(idx)
            return preserved[tonumber(idx)] or ""
        end)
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

function H.PostComposed(previewOnly)
    local st = getComposerState()
    local lines = buildComposedLines()
    return postLines(lines, "Status Update (" .. recapLabel(st.days) .. ")", previewOnly)
end

function H.PostAnnouncement(which, previewOnly)
    local lines, title = resolveAnnouncementLines(which)
    if not lines then
        local msg = "Unknown announcement option. Use: /hh announce [transition|1-4|full|payout|reminder|invite] [preview]"
        printLocal(msg)
        if status then status:SetText(msg) end
        return false, msg
    end
    return postLines(lines, title, previewOnly)
end

function H.PostRecap(period, previewOnly)
    local key = normalizeRecapKey(period)
    if key == "full" and syncedComposer() then
        return H.PostComposed(previewOnly)
    end
    local labelText = recapLabel(key)
    local lines = recapLinesFor(key)
    if not lines then
        local msg = "No synced " .. labelText .. " post found yet. Sync in the desktop app, then /reload."
        printLocal(msg)
        if status then status:SetText(msg) end
        return false, msg
    end
    return postLines(lines, labelText, previewOnly)
end

local function isInCombat()
    return (InCombatLockdown and InCombatLockdown()) and true or false
end

local function secureClickRegistration()
    local useKeyDown = (C_CVar and C_CVar.GetCVarBool and C_CVar.GetCVarBool("ActionButtonUseKeyDown"))
        or (GetCVarBool and GetCVarBool("ActionButtonUseKeyDown"))
    return useKeyDown and "LeftButtonDown" or "LeftButtonUp"
end

local function makeSecurePromoRow(parent, idx)
    local row = promoRowPool[idx]
    if not row then
        row = CreateFrame("Button", nil, parent, "SecureActionButtonTemplate")
        row:SetSize(parent:GetWidth(), 26)
        row:RegisterForClicks(secureClickRegistration(), "RightButtonUp")

        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        row._bg = bg

        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        hl:SetBlendMode("ADD")
        hl:SetAllPoints()

        local left = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        left:SetPoint("LEFT", row, "LEFT", 8, 0)
        left:SetWidth(272)
        left:SetJustifyH("LEFT")
        row._left = left

        local right = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        right:SetPoint("RIGHT", row, "RIGHT", -8, 0)
        right:SetJustifyH("RIGHT")
        row._right = right

        row:SetScript("PostClick", function(self, btn)
            local p = self._promo
            if not p then return end
            if btn == "RightButton" then
                local _, msg = H.OpenPromoteChat(p.name)
                if msg then
                    printLocal(msg)
                    if status then status:SetText(msg) end
                end
            elseif btn == "LeftButton" and not p.inFlight then
                local _, msg = H.MarkPromotionInFlight(p.name)
                if msg then
                    printLocal(msg)
                    if status then status:SetText(msg) end
                end
            end
        end)
        row:SetScript("OnEnter", function(self)
            local p = self._promo
            if not p then return end
            showTooltip(self, function(tip)
                tip:AddLine(p.name, 1, 0.88, 0.55)
                tip:AddLine(p.currentRank .. " -> " .. p.targetRank, 0.42, 0.88, 0.48)
                tip:AddLine("Qualifying main: " .. p.mainName .. " (Lv " .. tostring(p.mainLevel) .. ")", 0.9, 0.9, 0.9)
                tip:AddLine("Left-click: Promote (/gpromote)  ·  Right-click: Open in chat", 0.75, 0.72, 0.64)
            end)
        end)
        row:SetScript("OnLeave", hideTooltip)
        promoRowPool[idx] = row
    end
    return row
end

local function clearContent()
    local locked = isInCombat()
    for _, child in ipairs({content:GetChildren()}) do
        if not locked or not (child.IsProtected and child:IsProtected()) then
            child:Hide()
        end
    end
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

local function makeCheckbox(parent, x, y, labelText, checked, onChange, tooltipFn)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    cb:SetChecked(checked and true or false)

    local lbl = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lbl:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    lbl:SetWidth(182)
    lbl:SetJustifyH("LEFT")
    lbl:SetText(labelText)
    cb.label = lbl

    cb:SetScript("OnClick", function(self)
        onChange(self:GetChecked() and true or false)
    end)
    if tooltipFn then
        cb:SetScript("OnEnter", function(self) showTooltip(self, tooltipFn) end)
        cb:SetScript("OnLeave", hideTooltip)
    end
    return cb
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

    if name == "Promotions" then
        local promos = H.PendingPromotions and H.PendingPromotions() or {}
        local canPromote = H.CanPromote and H.CanPromote() or false
        local nextPromo = H.NextPendingPromotion and H.NextPendingPromotion() or nil
        local locked = isInCombat()
        local readyCount = 0
        for _, p in ipairs(promos) do
            if not p.inFlight then readyCount = readyCount + 1 end
        end

        local headingText = #promos > 0
            and (tostring(#promos) .. (#promos == 1 and " initiate ready for Member" or " initiates ready for Member"))
            or "No initiates waiting for promotion"
        makeLabel(content, headingText, 4, -4, 290, "GameFontNormal")
        local subText = locked
            and "Leave combat to promote guild members."
            or (not canPromote
                and "Your current character cannot promote guild members."
                or (#promos > 0
                    and "Signed into Hub with a Lv 30+ main. Click Promote next or any row."
                    or "Members appear here after signing into Hub with a Lv 30+ main and syncing Bridge."))
        local subLbl = makeLabel(content, subText, 4, -24, 290, "GameFontHighlightSmall")
        subLbl:SetTextColor(0.75, 0.72, 0.64)

        if not locked then
            if not promoNextBtn then
                promoNextBtn = CreateFrame("Button", "HelpingHandPromoteNextButton", content, "UIPanelButtonTemplate,SecureActionButtonTemplate")
                promoNextBtn:SetSize(136, 24)
                promoNextBtn:SetPoint("TOPRIGHT", content, "TOPRIGHT", -2, -4)
                promoNextBtn:RegisterForClicks(secureClickRegistration(), "RightButtonUp")
                promoNextBtn:SetScript("PostClick", function(self, btn)
                    local target = self._promo
                    if not target then return end
                    if btn == "RightButton" then
                        local _, msg = H.OpenPromoteChat(target.name)
                        if msg then
                            printLocal(msg)
                            if status then status:SetText(msg) end
                        end
                    elseif btn == "LeftButton" then
                        local _, msg = H.MarkPromotionInFlight(target.name)
                        if msg then
                            printLocal(msg)
                            if status then status:SetText(msg) end
                        end
                    end
                end)
            end
            promoNextBtn._promo = nextPromo
            promoNextBtn:SetText(readyCount > 0 and ("Promote next (" .. readyCount .. ")") or "Promote next")
            local nextMacro = (canPromote and nextPromo) and H.BuildPromoteMacro(nextPromo) or nil
            if nextMacro then
                promoNextBtn:SetAttribute("type1", "macro")
                promoNextBtn:SetAttribute("macrotext1", nextMacro)
                promoNextBtn:Enable()
            else
                promoNextBtn:SetAttribute("type1", nil)
                promoNextBtn:SetAttribute("macrotext1", nil)
                promoNextBtn:Disable()
            end
            promoNextBtn:Show()
        end

        makeDivider(content, -56)

        if not promoScrollFrame then
            promoScrollFrame = CreateFrame("ScrollFrame", "HelpingHandPromotionsScroll", content, "UIPanelScrollFrameTemplate")
            promoScrollFrame:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -64)
            promoScrollFrame:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", -24, 6)

            promoScrollChild = CreateFrame("Frame", nil, promoScrollFrame)
            promoScrollChild:SetSize(420, 350)
            promoScrollFrame:SetScrollChild(promoScrollChild)
        end
        promoScrollFrame:Show()
        for _, region in ipairs({ promoScrollChild:GetRegions() }) do region:Hide() end
        if not locked then
            for _, r in ipairs(promoRowPool) do r:Hide() end
        end

        if #promos > 0 and not locked then
            for i, p in ipairs(promos) do
                local who = p.name .. (p.level and p.level > 0 and (" (Lv" .. tostring(p.level) .. ")") or "")
                local context = p.isAlt
                    and (" - alt of " .. p.mainName .. " Lv" .. tostring(p.mainLevel))
                    or " - main"
                local rightLabel = p.inFlight and "Promoting..." or ("Promote -> " .. p.targetRank)
                local rightColor = p.inFlight and { 0.65, 0.62, 0.56 } or { 0.42, 0.88, 0.48 }
                local row = makeSecurePromoRow(promoScrollChild, i)
                row._promo = p
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", promoScrollChild, "TOPLEFT", 0, -(i - 1) * 28)
                if i % 2 == 0 then
                    row._bg:SetColorTexture(1, 1, 1, 0.035)
                else
                    row._bg:SetColorTexture(0, 0, 0, 0)
                end
                row._left:SetText(who .. context)
                row._right:SetTextColor(rightColor[1], rightColor[2], rightColor[3])
                row._right:SetText(rightLabel)
                local rowMacro = (canPromote and not p.inFlight) and H.BuildPromoteMacro(p) or nil
                if rowMacro then
                    row:SetAttribute("type1", "macro")
                    row:SetAttribute("macrotext1", rowMacro)
                else
                    row:SetAttribute("type1", nil)
                    row:SetAttribute("macrotext1", nil)
                end
                row:Show()
            end
            promoScrollChild:SetHeight(math.max(350, #promos * 28 + 8))
        elseif locked then
            local combatMsg = makeLabel(promoScrollChild, "In combat — promotion buttons unlock as soon as combat ends.", 8, -8, 400, "GameFontDisable")
            combatMsg:SetJustifyH("LEFT")
            promoScrollChild:SetHeight(350)
        else
            local emptyMsg = makeLabel(promoScrollChild, "No pending promotions.", 8, -8, 400, "GameFontDisable")
            emptyMsg:SetJustifyH("LEFT")
            promoScrollChild:SetHeight(350)
        end

        status:SetText("Left-click: Promote (/gpromote) · Right-click: Open in chat · /hh promote")
    elseif name == "Characters" then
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

        makeDivider(content, -72)
        makeLabel(content, "Guild Chat Composer", 4, -82, 180, "GameFontNormal")

        local st = getComposerState()
        local comp = syncedComposer()
        local def = composerDefaults()

        -- Preview box created once and reused across tab switches
        if not previewBox then
            previewBox = CreateFrame("Frame", nil, content, "BackdropTemplate")
            previewBox:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -254)
            previewBox:SetPoint("TOPRIGHT", content, "TOPRIGHT", -2, -254)
            previewBox:SetHeight(148)
            previewBox:SetBackdrop({
                bgFile = "Interface\\Buttons\\WHITE8X8",
                edgeFile = "Interface\\Buttons\\WHITE8X8",
                edgeSize = 1,
            })
            previewBox:SetBackdropColor(0.04, 0.04, 0.06, 0.85)
            previewBox:SetBackdropBorderColor(0.45, 0.38, 0.24, 0.75)

            scrollFrame = CreateFrame("ScrollFrame", "HelpingHandComposerScroll", previewBox, "UIPanelScrollFrameTemplate")
            scrollFrame:SetPoint("TOPLEFT", previewBox, "TOPLEFT", 6, -6)
            scrollFrame:SetPoint("BOTTOMRIGHT", previewBox, "BOTTOMRIGHT", -26, 6)

            scrollChild = CreateFrame("Frame", nil, scrollFrame)
            scrollChild:SetSize(400, 136)
            scrollFrame:SetScrollChild(scrollChild)

            previewText = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            previewText:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 2, -2)
            previewText:SetWidth(394)
            previewText:SetJustifyH("LEFT")
            previewText:SetJustifyV("TOP")
        end
        previewBox:Show()

        local postBtn = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
        postBtn:SetSize(156, 24)
        postBtn:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -410)
        postBtn:SetScript("OnClick", function()
            H.PostComposed(false)
        end)

        local previewBtn = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
        previewBtn:SetSize(102, 24)
        previewBtn:SetPoint("LEFT", postBtn, "RIGHT", 6, 0)
        previewBtn:SetText("Preview")
        previewBtn:SetScript("OnClick", function()
            H.PostComposed(true)
        end)

        local clearBtn = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
        clearBtn:SetSize(76, 24)
        clearBtn:SetPoint("LEFT", previewBtn, "RIGHT", 6, 0)
        clearBtn:SetText("Clear")
        clearBtn:SetScript("OnEnter", function(self)
            showTooltip(self, function(tip)
                tip:AddLine("Clear Selections", 1, 0.88, 0.55)
                tip:AddLine("Unchecks all composer options so you can pick a single announcement or section to post.", 0.9, 0.9, 0.9, true)
            end)
        end)
        clearBtn:SetScript("OnLeave", hideTooltip)

        local resetBtn = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
        resetBtn:SetSize(92, 24)
        resetBtn:SetPoint("LEFT", clearBtn, "RIGHT", 6, 0)
        resetBtn:SetText("Defaults")
        resetBtn:SetScript("OnEnter", function(self)
            showTooltip(self, function(tip)
                tip:AddLine("Reset to Site Defaults", 1, 0.88, 0.55)
                tip:AddLine("Restores checkboxes and timeline to your Guild Master settings from the website.", 0.9, 0.9, 0.9, true)
            end)
        end)
        resetBtn:SetScript("OnLeave", hideTooltip)

        local periodButtons = {}
        local function refreshPreview()
            for _, pb in ipairs(periodButtons) do
                if pb.periodKey == st.days then
                    pb:LockHighlight()
                else
                    pb:UnlockHighlight()
                end
            end
            local lines = buildComposedLines()
            local announceCount = #selectedAnnouncementLines(st)
            if #lines > 0 then
                local formatted = {}
                if not comp and announceCount == 0 then
                    table.insert(formatted, "|cffffc040(Update desktop app & Sync Now to enable checkboxes; showing full post)|r")
                end
                for _, line in ipairs(lines) do
                    table.insert(formatted, "|cff40ff40/g|r " .. tostring(line))
                end
                previewText:SetTextColor(0.25, 1.0, 0.25)
                previewText:SetText(table.concat(formatted, "\n\n"))
                postBtn:Enable()
                postBtn:SetText("Post to /g (" .. #lines .. ( #lines == 1 and " part)" or " parts)"))
            else
                previewText:SetTextColor(0.65, 0.62, 0.56)
                if comp then
                    previewText:SetText("No sections selected (or no synced data for the selected sections).")
                else
                    previewText:SetText("Select a guild announcement above, or click Sync Now in the desktop app and /reload.")
                end
                postBtn:Disable()
                postBtn:SetText("Post to /g (0 parts)")
            end
            local h = math.max(136, (previewText:GetStringHeight() or 120) + 12)
            scrollChild:SetHeight(h)
        end

        -- Timeline buttons: 24h | 7d | 30d | All
        local periodX = 242
        for idx, opt in ipairs(PERIOD_OPTIONS) do
            local pb = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
            pb:SetSize(48, 20)
            pb:SetPoint("TOPLEFT", content, "TOPLEFT", periodX + (idx - 1) * 51, -80)
            pb:SetText(opt.label)
            pb.periodKey = opt.key
            pb:SetScript("OnClick", function()
                st.days = opt.key
                selectedRecapKey = opt.key
                refreshPreview()
            end)
            periodButtons[idx] = pb
        end

        local function sectionTooltip(title, sectionLines, emptyHint)
            return function(tip)
                tip:AddLine(title, 1, 0.88, 0.55)
                if type(sectionLines) == "table" and #sectionLines > 0 then
                    for _, line in ipairs(sectionLines) do
                        tip:AddLine("/g " .. tostring(line), 0.25, 1.0, 0.25, true)
                    end
                else
                    tip:AddLine(emptyHint or "No synced lines for this section.", 0.75, 0.72, 0.64, true)
                end
            end
        end

        local liqLabel = "Liquidation (" .. tostring(def.liquidationDays or 7) .. "d+)"
        local cbPrefix = makeCheckbox(content, 2, -106, "Prefix", st.includePrefix, function(v)
            st.includePrefix = v
            refreshPreview()
        end, sectionTooltip("Prefix Message", comp and comp.prefix, "Set a prefix in Guild Master on the website."))

        local cbRecap = makeCheckbox(content, 2, -130, "Activity recap", st.includeRecap, function(v)
            st.includeRecap = v
            refreshPreview()
        end, function(tip)
            local lines = comp and comp.recap and comp.recap[st.days]
            sectionTooltip("Activity Recap (" .. recapLabel(st.days) .. ")", lines, "No synced recap for this timeframe.")(tip)
        end)

        local cbQuotes = makeCheckbox(content, 2, -154, "Thank-you quotes", st.includeQuotes, function(v)
            st.includeQuotes = v
            refreshPreview()
        end, function(tip)
            local lines = comp and comp.quotes and comp.quotes[st.days]
            sectionTooltip("Thank-You Quotes (" .. recapLabel(st.days) .. ", top 2)", lines, "No thank-you quotes for this timeframe.")(tip)
        end)

        local cbBank = makeCheckbox(content, 2, -178, "Bank treasury", st.includeBank, function(v)
            st.includeBank = v
            refreshPreview()
        end, sectionTooltip("Bank Treasury", comp and comp.bank, "No synced bank treasury data."))

        local cbLiq = makeCheckbox(content, 2, -202, liqLabel, st.includeLiquidation, function(v)
            st.includeLiquidation = v
            refreshPreview()
        end, sectionTooltip("Liquidation Notice (" .. tostring(def.liquidationDays or 7) .. "d+)", comp and comp.liquidation, "No bank items over " .. tostring(def.liquidationDays or 7) .. "d old (excluding mats). Edit threshold & exclusions on the website."))

        local cbLb = makeCheckbox(content, 2, -226, "Leaderboard", st.includeLeaderboard, function(v)
            st.includeLeaderboard = v
            refreshPreview()
        end, function(tip)
            local lines = (st.includeRecap and comp and comp.leaderboardRepOnly and #comp.leaderboardRepOnly > 0)
                and comp.leaderboardRepOnly
                or (comp and comp.leaderboard)
            sectionTooltip("Guild Leaderboard", lines, "No synced leaderboard data.")(tip)
        end)

        local announceSlots = {
            { x = 224, y = -106 },
            { x = 224, y = -130 },
            { x = 224, y = -154 },
            { x = 224, y = -178 },
        }
        local announceCheckboxes = {}
        for idx, preset in ipairs(DIRECTION_ANNOUNCEMENTS) do
            local pos = announceSlots[idx]
            announceCheckboxes[idx] = makeCheckbox(content, pos.x, pos.y, preset.label, st[preset.key], function(v)
                st[preset.key] = v
                refreshPreview()
            end, function(tip)
                sectionTooltip(preset.title, renderAnnouncementLines(preset))(tip)
            end)
        end

        local cbPostfix = makeCheckbox(content, 224, -226, "Postfix", st.includePostfix, function(v)
            st.includePostfix = v
            refreshPreview()
        end, sectionTooltip("Postfix Message", comp and comp.postfix, "Set a postfix in Guild Master on the website."))

        clearBtn:SetScript("OnClick", function()
            st.includePrefix = false
            st.includeRecap = false
            st.includeQuotes = false
            st.includeBank = false
            st.includeLiquidation = false
            st.includeLeaderboard = false
            st.includePostfix = false
            cbPrefix:SetChecked(false)
            cbRecap:SetChecked(false)
            cbQuotes:SetChecked(false)
            cbBank:SetChecked(false)
            cbLiq:SetChecked(false)
            cbLb:SetChecked(false)
            cbPostfix:SetChecked(false)
            for idx, preset in ipairs(DIRECTION_ANNOUNCEMENTS) do
                st[preset.key] = false
                if announceCheckboxes[idx] then announceCheckboxes[idx]:SetChecked(false) end
            end
            refreshPreview()
            status:SetText("Cleared all composer selections.")
        end)

        resetBtn:SetScript("OnClick", function()
            local d = composerDefaults()
            st.days = d.days
            st.includePrefix = d.includePrefix
            st.includeRecap = d.includeRecap
            st.includeQuotes = d.includeQuotes
            st.includeBank = d.includeBank
            st.includeLiquidation = d.includeLiquidation
            st.includeLeaderboard = d.includeLeaderboard
            st.includePostfix = d.includePostfix
            cbPrefix:SetChecked(st.includePrefix)
            cbRecap:SetChecked(st.includeRecap)
            cbQuotes:SetChecked(st.includeQuotes)
            cbBank:SetChecked(st.includeBank)
            cbLiq:SetChecked(st.includeLiquidation)
            cbLb:SetChecked(st.includeLeaderboard)
            cbPostfix:SetChecked(st.includePostfix)
            for idx, preset in ipairs(DIRECTION_ANNOUNCEMENTS) do
                st[preset.key] = d[preset.key]
                if announceCheckboxes[idx] then announceCheckboxes[idx]:SetChecked(st[preset.key]) end
            end
            refreshPreview()
            status:SetText("Reset composer selections to website defaults.")
        end)

        refreshPreview()
        status:SetText("Slash: /hh update · /hh announce [1-4] · /hh promote · Drag HH icon.")
    end
end

local STATUS_ICON_DEFAULT_X = -215
local STATUS_ICON_DEFAULT_Y = -135
local STATUS_STYLES = {
    action = {
        border = { 0.92, 0.72, 0.28, 1.0 },
        accent = { 0.98, 0.76, 0.28, 0.95 },
        iconBorder = { 0.88, 0.68, 0.26, 0.85 },
        text = { 1.0, 0.86, 0.45 },
        fallback = "Scan Bank",
    },
    reload = {
        border = { 0.42, 0.74, 0.96, 1.0 },
        accent = { 0.45, 0.78, 1.0, 0.95 },
        iconBorder = { 0.42, 0.72, 0.94, 0.85 },
        text = { 0.64, 0.88, 1.0 },
        fallback = "/reload",
    },
    ok = {
        border = { 0.56, 0.47, 0.30, 0.95 },
        accent = { 0.38, 0.80, 0.50, 0.85 },
        iconBorder = { 0.58, 0.48, 0.30, 0.75 },
        text = { 0.62, 0.88, 0.68 },
        fallback = "Synced",
    },
}

function H.UpdateStatusIcon()
    if not statusIcon or not H.BankSyncStatus then return end
    local info = H.BankSyncStatus()
    local style = STATUS_STYLES[info.state] or STATUS_STYLES.ok
    local label = (type(info.label) == "string" and info.label ~= "") and info.label or (info.badge or style.fallback)

    if statusIcon.SetBackdropBorderColor then
        statusIcon:SetBackdropBorderColor(style.border[1], style.border[2], style.border[3], style.border[4])
    end
    if iconAccent then
        iconAccent:SetColorTexture(style.accent[1], style.accent[2], style.accent[3], style.accent[4])
    end
    if iconFrame then
        iconFrame:SetColorTexture(style.iconBorder[1], style.iconBorder[2], style.iconBorder[3], style.iconBorder[4])
    end
    if iconDot then
        iconDot:SetColorTexture(style.accent[1], style.accent[2], style.accent[3], 1.0)
    end
    if iconBadge then
        iconBadge:SetTextColor(style.text[1], style.text[2], style.text[3])
        iconBadge:SetText(label)
    end
end

function H.InitStatusIcon()
    if statusIcon or not CreateFrame or not UIParent then return end
    H.Initialize()
    statusIcon = CreateFrame("Button", "HelpingHandStatusIcon", UIParent, "BackdropTemplate")
    statusIcon:SetSize(144, 38)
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
        statusIcon:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", STATUS_ICON_DEFAULT_X, STATUS_ICON_DEFAULT_Y)
    end

    if statusIcon.SetBackdrop then
        statusIcon:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true,
            tileSize = 16,
            edgeSize = 14,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        statusIcon:SetBackdropColor(0.06, 0.06, 0.08, 0.92)
        statusIcon:SetBackdropBorderColor(0.56, 0.47, 0.30, 0.95)
    end

    local sheen = statusIcon:CreateTexture(nil, "ARTWORK")
    sheen:SetHeight(1)
    sheen:SetPoint("TOPLEFT", statusIcon, "TOPLEFT", 6, -4)
    sheen:SetPoint("TOPRIGHT", statusIcon, "TOPRIGHT", -6, -4)
    sheen:SetColorTexture(1.0, 0.90, 0.65, 0.14)

    iconAccent = statusIcon:CreateTexture(nil, "ARTWORK")
    iconAccent:SetSize(3, 24)
    iconAccent:SetPoint("LEFT", statusIcon, "LEFT", 6, 0)
    iconAccent:SetColorTexture(0.38, 0.80, 0.50, 0.85)

    iconFrame = statusIcon:CreateTexture(nil, "BORDER")
    iconFrame:SetSize(24, 24)
    iconFrame:SetPoint("LEFT", statusIcon, "LEFT", 13, 0)
    iconFrame:SetColorTexture(0.58, 0.48, 0.30, 0.75)

    iconArt = statusIcon:CreateTexture(nil, "ARTWORK")
    iconArt:SetSize(22, 22)
    iconArt:SetPoint("CENTER", iconFrame, "CENTER", 0, 0)
    iconArt:SetTexture("Interface\\Icons\\Spell_Holy_LayOnHands")
    iconArt:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    local hl = statusIcon:CreateTexture(nil, "HIGHLIGHT")
    hl:SetPoint("TOPLEFT", statusIcon, "TOPLEFT", 4, -4)
    hl:SetPoint("BOTTOMRIGHT", statusIcon, "BOTTOMRIGHT", -4, 4)
    hl:SetColorTexture(1.0, 0.88, 0.55, 0.09)

    iconLabel = statusIcon:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    iconLabel:SetPoint("TOPLEFT", iconFrame, "TOPRIGHT", 7, 0)
    iconLabel:SetPoint("RIGHT", statusIcon, "RIGHT", -8, 0)
    iconLabel:SetJustifyH("LEFT")
    if iconLabel.SetWordWrap then iconLabel:SetWordWrap(false) end
    iconLabel:SetTextColor(0.95, 0.86, 0.60)
    iconLabel:SetText("Helping Hand")

    iconDot = statusIcon:CreateTexture(nil, "OVERLAY")
    iconDot:SetSize(5, 5)
    iconDot:SetPoint("BOTTOMLEFT", iconFrame, "BOTTOMRIGHT", 7, 4)
    iconDot:SetColorTexture(0.38, 0.80, 0.50, 1.0)

    iconBadge = statusIcon:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    iconBadge:SetPoint("LEFT", iconDot, "RIGHT", 5, 0)
    iconBadge:SetPoint("RIGHT", statusIcon, "RIGHT", -8, 0)
    iconBadge:SetJustifyH("LEFT")
    if iconBadge.SetWordWrap then iconBadge:SetWordWrap(false) end
    iconBadge:SetText("Synced")

    local dragging = false
    statusIcon:SetScript("OnMouseDown", function()
        dragging = false
        if iconArt then
            iconArt:ClearAllPoints()
            iconArt:SetPoint("CENTER", iconFrame, "CENTER", 1, -1)
        end
    end)
    statusIcon:SetScript("OnMouseUp", function()
        if iconArt then
            iconArt:ClearAllPoints()
            iconArt:SetPoint("CENTER", iconFrame, "CENTER", 0, 0)
        end
    end)
    statusIcon:SetScript("OnDragStart", function(self)
        dragging = true
        self:StartMoving()
    end)
    statusIcon:SetScript("OnDragStop", function(self)
        dragging = false
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        H.Initialize()
        HelpingHandDB.iconPos = { point = point, relPoint = relPoint, x = math.floor(x + 0.5), y = math.floor(y + 0.5) }
    end)
    statusIcon:SetScript("OnClick", function()
        if dragging then return end
        local pending = H.PendingPromotions and H.PendingPromotions() or {}
        if (not window or not window:IsShown()) and #pending > 0 then
            activeTab = "Promotions"
        end
        H.Toggle()
    end)
    statusIcon:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        local info = H.BankSyncStatus and H.BankSyncStatus() or { summary = "Helping Hand", lines = {} }
        local anchor = "ANCHOR_LEFT"
        if self.GetCenter and UIParent and UIParent.GetWidth then
            local cx = self:GetCenter()
            local sw = UIParent:GetWidth()
            if cx and sw and cx < (sw / 2) then anchor = "ANCHOR_RIGHT" end
        end
        GameTooltip:SetOwner(self, anchor)
        GameTooltip:AddLine("Helping Hand", 0.95, 0.86, 0.60)
        GameTooltip:AddLine(info.summary or "", 1, 1, 1, true)
        if #(info.lines or {}) > 0 then
            GameTooltip:AddLine(" ")
            for _, line in ipairs(info.lines) do
                GameTooltip:AddLine(line, 0.78, 0.75, 0.68)
            end
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Left-click: Open Helping Hand  ·  Drag: Move", 0.62, 0.58, 0.50)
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
    f:SetSize(480, 504)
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

function H.RefreshPromotionsUI()
    if window and window:IsShown() and activeTab == "Promotions" and not isInCombat() then
        renderTab("Promotions")
    end
end

function H.Toggle(msg)
    H.Initialize()
    local cmd, arg
    if type(msg) == "string" then
        cmd, arg = msg:match("^%s*(%S+)%s*(.*)$")
    end
    if cmd then cmd = cmd:lower() end
    if cmd == "promote" or cmd == "promotions" or cmd == "promos" then
        local trimmed = type(arg) == "string" and arg:gsub("^%s+", ""):gsub("%s+$", "") or ""
        if cmd == "promote" and trimmed ~= "" then
            local targetArg = trimmed:lower() == "chat" and "" or trimmed
            local ok, resultMsg = H.OpenPromoteChat(targetArg)
            if resultMsg then
                printLocal(resultMsg)
                if status then status:SetText(resultMsg) end
            end
            return ok
        end
        buildWindow()
        window:Show()
        renderTab("Promotions")
        return true
    end
    if cmd == "update" or cmd == "full" then
        local previewOnly = type(arg) == "string" and (arg:lower():find("preview", 1, true) ~= nil or arg:lower():find("test", 1, true) ~= nil)
        H.PostComposed(previewOnly)
        return
    end
    if cmd == "announce" or cmd == "direction" then
        local previewOnly = false
        local presetArg = nil
        if type(arg) == "string" then
            for token in arg:lower():gmatch("%S+") do
                if token == "preview" or token == "test" then
                    previewOnly = true
                elseif not presetArg then
                    presetArg = token
                end
            end
        end
        H.PostAnnouncement(presetArg, previewOnly)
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
            statusIcon:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", STATUS_ICON_DEFAULT_X, STATUS_ICON_DEFAULT_Y)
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
