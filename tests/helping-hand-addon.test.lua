local root = ...
local env = setmetatable({}, {__index = _G})
env.HelpingHandDB = {}
env.UnitName = function() return "First", "Surname" end
env.RegionalUniqueNamesEnabled = function() return true end
env.GetRealmName = function() return "Realm" end
env.UnitGUID = function() return "Player-test" end
env.GetGuildInfo = function() return "Guild", "Owner", 0 end
env.GetCurrentRegion = function() return 1 end
env.GetServerTime = function() return 1700000000 end
env.UnitLevel = function() return 30 end
env.UnitClass = function() return "Mage" end
env.GetNumGuildMembers = function() return 2 end
env.GetGuildRosterInfo = function(i)
    if i == 1 then return "First Surname", "Owner", 0, 30, "Mage" end
    return "Bank Surname", "Member", 3, 20, "Warrior"
end
assert(loadfile(root .. "/addon/HelpingHand/Core.lua", "t", env))()
assert(loadfile(root .. "/addon/HelpingHand/Collect.lua", "t", env))()
local H = env.HelpingHand
H.Initialize()
assert(H.Identity().name == "First Surname")
assert(H.Capture(false))
assert(env.HelpingHandDB.outbox.roster == nil)
assert(env.HelpingHandDB.outbox.banks == nil)
assert(env.HelpingHandDB.outbox.token == nil)
assert(env.HelpingHandDB.outbox.characters[1].name == "First Surname")
local previous = env.HelpingHandDB.outbox.snapshotId
assert(H.Capture(false))
assert(env.HelpingHandDB.outbox.snapshotId ~= previous)
local calls = 0
env.TOGBankClassic_Guild = {
    Info = {name = "Guild"},
    IsBank = function(_, name) return name == "Bank Surname" end,
    IsViewOnlyBank = function() return true end,
    GetAltItems = function()
        calls = calls + 1
        return {{ID = 118, Count = 20, Suffix = -12, Enchant = 33, Info = {name = "Potion", rarity = 1}},
            {ID = 999, Count = 1, Hidden = true}}
    end,
    GetAltItemsWithOwnHidden = function() error("Never read private stock") end,
}
env.TOGBankClassic_Inventory_Store = {
    HasAlt = function(_, guildName, altName) return guildName == "Guild" and altName == "Bank Surname" end,
    IsAltComplete = function(_, guildName, altName) return guildName == "Guild" and altName == "Bank Surname" end,
}
assert(H.Capture(true))
local bank = env.HelpingHandDB.outbox.banks[1]
assert(bank.viewOnly and bank.sourceKind == "ultimate-bank" and bank.itemsKnown == true and bank.complete == false)
assert(bank.observedAt == nil)
assert(#bank.items == 1 and bank.items[1].itemId == 118)
assert(bank.items[1].suffixId == -12 and bank.items[1].enchantId == 33)
assert(calls == 1)
env.TOGBankClassic_Guild.GetAltItems = function() return {{ID = 118, Count = -1}} end
assert(H.Capture(true))
assert(env.HelpingHandDB.outbox.banks[1].itemsKnown == false)
env.TOGBankClassic_Guild.GetAltItems = function()
    return {{ID = 118, Count = 20}, "malformed row"}
end
assert(H.Capture(true))
assert(env.HelpingHandDB.outbox.banks[1].itemsKnown == false, "Malformed rows must preserve prior stock")
assert(#env.HelpingHandDB.outbox.banks[1].items == 1)
env.TOGBankClassic_Guild.GetAltItems = function()
    return {[1] = {ID = 118, Count = 20}, [3] = {ID = 999, Count = 2}}
end
assert(H.Capture(true))
assert(env.HelpingHandDB.outbox.banks[1].itemsKnown == false, "Sparse rows must preserve prior stock")
assert(#env.HelpingHandDB.outbox.banks[1].items == 2, "Keep valid records after a hole")
env.TOGBankClassic_Guild.GetAltItems = function() return {} end
assert(H.Capture(true))
assert(#env.HelpingHandDB.outbox.banks[1].items == 0)
assert(env.HelpingHandDB.outbox.banks[1].itemsKnown == true)
env.TOGBankClassic_Inventory_Store.IsAltComplete = function() return false end
assert(H.Capture(true))
assert(env.HelpingHandDB.outbox.banks[1].itemsKnown == false)
env.TOGBankClassic_Guild.GetAltItems = function() error("Unavailable") end
assert(H.Capture(true))
assert(env.HelpingHandDB.outbox.banks[1].viewOnly == true and env.HelpingHandDB.outbox.banks[1].itemsKnown == false)
env.GetGuildRosterMOTD = function() return "Raid night Friday!" end
env.GetGuildInfoText = function() return "Be kind and help each other." end
env.GetGuildInfo = function() return "Guild", "Member", 3 end
assert(H.Capture(true))
assert(env.HelpingHandDB.outbox.guildMeta.motd == "Raid night Friday!")
assert(env.HelpingHandDB.outbox.guildMeta.infoText == "Be kind and help each other.")
env.C_SkillInfo = {GetSkillLineInfoByID = function(id)
    if id == 171 then return {name = "Alchemy", rank = 150, maxRank = 225} end
end}
env.C_TradeSkillUI = {
    IsTradeSkillReady = function() return true end,
    IsTradeSkillLinked = function() return false end,
    IsTradeSkillGuild = function() return false end,
    IsTradeSkillGuildMember = function() return false end,
    IsNPCCrafting = function() return false end,
    GetBaseProfessionInfo = function() return {professionID = 171} end,
    GetAllRecipeIDs = function() return {2330, 999} end,
    GetRecipeInfo = function(id) return {name = "Potion", learned = id == 2330} end,
    GetRecipeItemLink = function() return "item:118" end,
}
assert(#H.Professions()[1].recipes == 1)
env.C_TradeSkillUI.IsTradeSkillLinked = function() return true end
assert(H.Professions()[1].recipes == nil)
env.C_TradeSkillUI.IsTradeSkillLinked = function() return false end
env.C_TradeSkillUI.GetAllRecipeIDs = function() error("Incomplete") end
assert(H.Professions()[1].recipes == nil)
print("Helping Hand collector checks passed.")

local handler
env.CreateFrame = function()
    return {RegisterEvent = function() end, SetScript = function(_, _, callback) handler = callback end}
end
env.GetNumGuildBankTabs = function() return 2 end
env.GetCurrentGuildBankTab = function() return 1 end
env.GetGuildBankTabInfo = function(tab) return "Materials", nil, tab == 1, true, 0 end
env.GetItemInfo = function() return "Potion", nil, 1 end
local occupied = true
env.GetGuildBankItemInfo = function(_, slot)
    if occupied and slot <= 2 then return "texture", 3 end
end
env.GetGuildBankItemLink = function() return "item:118:2:0:0:0:0:-7" end
env.QueryGuildBankTab = function(tab) assert(tab == 1) end
env.QueryGuildBankLog = function(tab) assert(tab == 1) end
env.GetNumGuildBankTransactions = function() return 1 end
env.GetGuildBankTransaction = function()
    return "deposit", "Member", "item:118:2:0:0:0:0:-7", 3, 0, 0, 0, 0, 0, 1
end
assert(loadfile(root .. "/addon/HelpingHand/GuildBank.lua", "t", env))()
handler(nil, "GUILDBANKFRAME_OPENED")
handler(nil, "GUILDBANKBAGSLOTS_CHANGED", 1)
handler(nil, "GUILDBANKLOG_UPDATE", 1)
local tabs, history = H.GuildBankExport()
assert(#tabs == 1 and tabs[1].viewOnly == true)
assert(tabs[1].items[1].count == 6 and tabs[1].items[1].suffixId == -7)
assert(history[1].entries[1].ageSeconds == 3600)
occupied = false
handler(nil, "GUILDBANKBAGSLOTS_CHANGED", 1)
tabs = H.GuildBankExport()
assert(#tabs[1].items == 0 and tabs[1].complete)
handler(nil, "GUILDBANKFRAME_CLOSED")
occupied = true
handler(nil, "GUILDBANKBAGSLOTS_CHANGED", 1)
tabs = H.GuildBankExport()
assert(#tabs[1].items == 0)
print("Shared guild-bank checks passed.")

-- Lightweight WoW Frame/Texture/FontString fakes for Scout status badge and Kit minimap button
local function makeTextureFake()
    local t = { points = {}, size = {}, color = nil, texture = nil, texCoord = nil, mask = nil }
    function t:SetSize(w, h) self.size = { w, h } end
    function t:SetHeight(h) self.size[2] = h end
    function t:SetWidth(w) self.size[1] = w end
    function t:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function t:ClearAllPoints() self.points = {} end
    function t:SetAllPoints() self.allPoints = true end
    function t:SetColorTexture(r, g, b, a) self.color = { r, g, b, a } end
    function t:SetTexture(tex) self.texture = tex end
    function t:SetTexCoord(a, b, c, d) self.texCoord = { a, b, c, d } end
    function t:SetBlendMode(m) self.blendMode = m end
    function t:SetMask(m) self.mask = m end
    function t:Hide() self.hidden = true end
    function t:Show() self.hidden = false end
    return t
end

local function makeFontStringFake()
    local fs = { points = {}, text = "", color = nil }
    function fs:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function fs:ClearAllPoints() self.points = {} end
    function fs:SetWidth(w) self.width = w end
    function fs:SetJustifyH(j) self.justifyH = j end
    function fs:SetJustifyV(j) self.justifyV = j end
    function fs:SetWordWrap(v) self.wordWrap = v end
    function fs:SetTextColor(r, g, b) self.color = { r, g, b } end
    function fs:SetText(s) self.text = s end
    function fs:GetText() return self.text end
    function fs:GetStringHeight() return 40 end
    function fs:Hide() self.hidden = true end
    function fs:Show() self.hidden = false end
    return fs
end

local function makeFrameFake(frameType, name, parent, template)
    local f = {
        frameType = frameType,
        name = name,
        parent = parent,
        template = template,
        scripts = {},
        attributes = {},
        points = {},
        textures = {},
        fontStrings = {},
        shown = true,
        enabled = true,
        size = { 0, 0 },
        children = {},
    }
    if parent and type(parent) == "table" and type(parent.children) == "table" then
        parent.children[#parent.children + 1] = f
    end
    function f:SetSize(w, h) self.size = { w, h } end
    function f:SetWidth(w) self.size[1] = w end
    function f:SetHeight(h) self.size[2] = h end
    function f:GetWidth() return self.size[1] end
    function f:GetHeight() return self.size[2] end
    function f:SetFrameStrata(s) self.strata = s end
    function f:SetFrameLevel(l) self.level = l end
    function f:SetFixedFrameStrata(v) self.fixedStrata = v end
    function f:SetFixedFrameLevel(v) self.fixedLevel = v end
    function f:SetClampedToScreen(v) self.clamped = v end
    function f:SetMovable(v) self.movable = v end
    function f:EnableMouse(v) self.mouseEnabled = v end
    function f:RegisterForDrag(...) self.dragButtons = { ... } end
    function f:RegisterForClicks(...) self.clickButtons = { ... } end
    function f:SetHighlightTexture(tex) self.highlightTexture = tex end
    function f:LockHighlight() self.highlightLocked = true end
    function f:UnlockHighlight() self.highlightLocked = false end
    function f:SetBackdrop(bd) self.backdrop = bd end
    function f:SetBackdropColor(r, g, b, a) self.backdropColor = { r, g, b, a } end
    function f:SetBackdropBorderColor(r, g, b, a) self.backdropBorderColor = { r, g, b, a } end
    function f:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function f:ClearAllPoints() self.points = {} end
    function f:GetPoint()
        local p = self.points[#self.points]
        if not p then return "CENTER", nil, "CENTER", 0, 0 end
        return p[1], p[2], p[3], p[4], p[5]
    end
    function f:GetCenter() return 1000, 600 end
    function f:StartMoving() self.moving = true end
    function f:StopMovingOrSizing() self.moving = false end
    function f:CreateTexture(_, layer)
        local t = makeTextureFake()
        t.layer = layer
        self.textures[#self.textures + 1] = t
        return t
    end
    function f:CreateFontString(_, layer, font)
        local fs = makeFontStringFake()
        fs.layer = layer
        fs.font = font
        self.fontStrings[#self.fontStrings + 1] = fs
        return fs
    end
    function f:SetScript(event, fn) self.scripts[event] = fn end
    function f:HookScript(event, fn) self.scripts[event] = fn end
    function f:SetAttribute(k, v) self.attributes[k] = v end
    function f:GetAttribute(k) return self.attributes[k] end
    function f:IsProtected() return type(self.template) == "string" and self.template:find("SecureActionButtonTemplate", 1, true) ~= nil end
    function f:RegisterEvent() end
    function f:Show() self.shown = true end
    function f:Hide() self.shown = false end
    function f:IsShown() return self.shown end
    function f:Enable() self.enabled = true end
    function f:Disable() self.enabled = false end
    function f:SetAutoFocus() end
    function f:SetScrollChild() end
    function f:SetVerticalScroll() end
    function f:SetChecked(v) self.checked = v end
    function f:GetChecked() return self.checked end
    function f:SetID(id) self.id = id end
    function f:SetText(s) self.text = s end
    function f:GetChildren() return table.unpack(self.children) end
    function f:GetRegions() return end
    return f
end

-- Scout status notification badge checks
local scoutFrames = {}
env.UIParent = { GetWidth = function() return 1920 end }
env.SlashCmdList = {}
env.GameTooltip = {
    lines = {},
    SetOwner = function(self, owner, anchor) self.owner = owner; self.anchor = anchor; self.lines = {} end,
    AddLine = function(self, text) self.lines[#self.lines + 1] = text end,
    Show = function(self) self.shown = true end,
    Hide = function(self) self.shown = false end,
}
env.CreateFrame = function(frameType, name, parent, template)
    local f = makeFrameFake(frameType, name, parent, template)
    if name then scoutFrames[name] = f end
    return f
end
assert(loadfile(root .. "/addon/HelpingHand/UI.lua", "t", env))()

-- Verify BankSyncStatus labels across states
H.needsReload = false
H.bankDirty = false
env.HelpingHandDB.nativeBanks = {}
assert(H.BankSyncStatus().label == "Scan Bank")
H.needsReload = true
assert(H.BankSyncStatus().label == "/reload")
H.needsReload = false
env.HelpingHandDB.nativeBanks = {
    Guild = {
        ["Bank Surname"] = { bankScannedAt = 1700000000, mailScannedAt = 1700000000 }
    }
}
assert(H.BankSyncStatus().label == "Synced")

H.InitStatusIcon()
local statusIcon = scoutFrames.HelpingHandStatusIcon
assert(statusIcon, "Scout status icon should be created")
assert(statusIcon.size[1] == 144 and statusIcon.size[2] == 38)
assert(statusIcon.backdrop and statusIcon.backdrop.edgeFile == "Interface\\Tooltips\\UI-Tooltip-Border")
assert(statusIcon.fontStrings[1].text == "Helping Hand")
assert(statusIcon.fontStrings[2].text == "Synced")

H.needsReload = true
H.UpdateStatusIcon()
assert(statusIcon.fontStrings[2].text == "/reload")
assert(statusIcon.backdropBorderColor[3] > 0.9, "Reload state uses sky-blue border")

H.needsReload = false
env.HelpingHandDB.nativeBanks = {}
H.UpdateStatusIcon()
assert(statusIcon.fontStrings[2].text == "Scan Bank")
assert(statusIcon.backdropBorderColor[1] > 0.9, "Action state uses amber-gold border")

-- Verify tooltip smart anchor (right half of screen -> ANCHOR_LEFT)
statusIcon.scripts.OnEnter(statusIcon)
assert(env.GameTooltip.anchor == "ANCHOR_LEFT")
assert(env.GameTooltip.shown == true)
print("Scout status notification box checks passed.")

-- Scout Guild Chat Composer direction announcement checks
local sentGuildMsgs = {}
local chatPreviewMsgs = {}
env.SendChatMessage = function(msg, channel)
    sentGuildMsgs[#sentGuildMsgs + 1] = { msg = msg, channel = channel }
end
env.DEFAULT_CHAT_FRAME = {
    AddMessage = function(_, msg)
        chatPreviewMsgs[#chatPreviewMsgs + 1] = msg
    end,
}
assert(type(H.DIRECTION_ANNOUNCEMENTS) == "table" and #H.DIRECTION_ANNOUNCEMENTS == 4, "Expected 4 direction announcement presets")
for i, preset in ipairs(H.DIRECTION_ANNOUNCEMENTS) do
    local rendered = H.RenderAnnouncementLines(preset)
    assert(type(rendered) == "table" and #rendered >= 1, "Preset " .. i .. " must render at least one line")
    for j, line in ipairs(rendered) do
        assert(type(line) == "string" and #line > 0, "Preset " .. i .. " line " .. j .. " must be non-empty")
        assert(#line <= 255, "Preset " .. i .. " line " .. j .. " exceeds 255-byte WoW chat limit (" .. tostring(#line) .. ")")
    end
end
local defaultCommunityLink = H.CommunityInviteLink()
assert(defaultCommunityLink:find("|HclubTicket:5ppRYE5ieN5|h", 1, true) ~= nil, "Community invite link must include clubTicket:5ppRYE5ieN5")
assert(#H.RenderAnnouncementLines(H.DIRECTION_ANNOUNCEMENTS[1]) == 3, "New direction preset should be a complete 3-part announcement")
assert(H.RenderAnnouncementLines(H.DIRECTION_ANNOUNCEMENTS[1])[3]:find(defaultCommunityLink, 1, true) ~= nil, "New direction preset should embed clickable link")
assert(H.RenderAnnouncementLines(H.DIRECTION_ANNOUNCEMENTS[3])[1]:find(defaultCommunityLink, 1, true) ~= nil, "Community & bank preset should embed clickable link")
assert(H.RenderAnnouncementLines(H.DIRECTION_ANNOUNCEMENTS[4])[1]:find(defaultCommunityLink, 1, true) ~= nil, "Site & invite preset should embed clickable link")

-- Opening window with no synced composer data creates checkboxes + Clear/Defaults buttons
env.HelpingHand_SyncedRecap = nil
env.HelpingHandDB.composer = nil
H.Toggle()
local win = scoutFrames.HelpingHandWindow
assert(win and win:IsShown(), "Scout window should open")
assert(win.size[1] == 480 and win.size[2] == 504, "Scout window should accommodate 6 checkbox rows")

local function findCheckboxes(rootFrame, out)
    out = out or {}
    for _, child in ipairs(rootFrame.children or {}) do
        if child.frameType == "CheckButton" and child.label then
            out[child.label.text] = child
        end
        findCheckboxes(child, out)
    end
    return out
end

local function findButtons(rootFrame, out)
    out = out or {}
    for _, child in ipairs(rootFrame.children or {}) do
        if child.frameType == "Button" and child.text then
            out[child.text] = child
        end
        findButtons(child, out)
    end
    return out
end

local cbs = findCheckboxes(win)
for _, preset in ipairs(H.DIRECTION_ANNOUNCEMENTS) do
    local cb = cbs[preset.label]
    assert(cb, "Missing composer checkbox: " .. preset.label)
    assert(cb:GetChecked() == false, "Direction preset should default unchecked: " .. preset.label)
end

-- Postfix checkbox must sit below all announcement checkboxes in the composer layout
local postfixY = cbs["Postfix"].points[1][5]
for _, preset in ipairs(H.DIRECTION_ANNOUNCEMENTS) do
    local presetY = cbs[preset.label].points[1][5]
    assert(postfixY < presetY, "Postfix (" .. tostring(postfixY) .. ") must sit below " .. preset.label .. " (" .. tostring(presetY) .. ")")
end

-- Checking New direction + Payout without synced recap posts all 4 lines in order
sentGuildMsgs = {}
cbs["New direction"]:SetChecked(true)
cbs["New direction"].scripts.OnClick(cbs["New direction"])
cbs["Payout & keep in touch"]:SetChecked(true)
cbs["Payout & keep in touch"].scripts.OnClick(cbs["Payout & keep in touch"])
local okPost = H.PostComposed(false)
assert(okPost == true, "Standalone direction announcements should post without synced recap")
local dirLines = H.RenderAnnouncementLines(H.DIRECTION_ANNOUNCEMENTS[1])
local payoutLines = H.RenderAnnouncementLines(H.DIRECTION_ANNOUNCEMENTS[2])
assert(#sentGuildMsgs == 4, "Expected 4 posted /g lines, got " .. tostring(#sentGuildMsgs))
assert(sentGuildMsgs[1].channel == "GUILD" and sentGuildMsgs[1].msg == dirLines[1])
assert(sentGuildMsgs[2].channel == "GUILD" and sentGuildMsgs[2].msg == dirLines[2])
assert(sentGuildMsgs[3].channel == "GUILD" and sentGuildMsgs[3].msg == dirLines[3])
assert(sentGuildMsgs[4].channel == "GUILD" and sentGuildMsgs[4].msg == payoutLines[1])

-- Clear button unchecks every composer option
local btns = findButtons(win)
assert(btns["Clear"], "Clear button should exist")
btns["Clear"].scripts.OnClick(btns["Clear"])
assert(env.HelpingHandDB.composer.includePrefix == false)
assert(env.HelpingHandDB.composer.includeDirectionFull == false)
assert(env.HelpingHandDB.composer.includeDirectionPayout == false)

-- Combining with synced composer data + Defaults reset
env.HelpingHand_SyncedRecap = {
    composer = {
        prefix = { "Hello guild!" },
        recap = { ["7"] = { "7d recap line" } },
        quotes = { ["7"] = {} },
        bank = {},
        liquidation = {},
        leaderboard = { "Top helper" },
        leaderboardRepOnly = {},
        postfix = { "Visit bandofthehelpinghand.com" },
        separator = "--- === ---",
        defaults = {
            days = "7",
            includePrefix = true,
            includeRecap = true,
            includeQuotes = false,
            includeBank = false,
            includeLiquidation = false,
            includeLeaderboard = true,
            includePostfix = true,
            liquidationDays = 7,
        },
    },
}
-- Re-render tab with synced composer data
H.Toggle()
H.Toggle()
cbs = findCheckboxes(win)
btns = findButtons(win)
btns["Defaults"].scripts.OnClick(btns["Defaults"])
assert(env.HelpingHandDB.composer.includePrefix == true)
assert(env.HelpingHandDB.composer.includeDirectionFull == false)
cbs["Community & bank"]:SetChecked(true)
cbs["Community & bank"].scripts.OnClick(cbs["Community & bank"])
sentGuildMsgs = {}
assert(H.PostComposed(false) == true)
assert(#sentGuildMsgs == 6, "Expected prefix + direction + recap + separator + leaderboard + postfix, got " .. tostring(#sentGuildMsgs))
assert(sentGuildMsgs[1].msg == "Hello guild!")
assert(sentGuildMsgs[2].msg == H.RenderAnnouncementLines(H.DIRECTION_ANNOUNCEMENTS[3])[1])
assert(sentGuildMsgs[2].msg:find("|HclubTicket:5ppRYE5ieN5|h", 1, true) ~= nil, "sanitizeChat must preserve valid clubTicket hyperlink")
assert(sentGuildMsgs[3].msg == "7d recap line")
assert(sentGuildMsgs[4].msg == "--- === ---")
assert(sentGuildMsgs[5].msg == "Top helper")
assert(sentGuildMsgs[6].msg == "Visit bandofthehelpinghand.com")

-- /hh announce default posts the 4-part transition announcement (3-part New direction + Payout); /hh announce payout posts payout only; preview prints without sending
sentGuildMsgs = {}
chatPreviewMsgs = {}
H.Toggle("announce")
assert(#sentGuildMsgs == 4, "/hh announce should post 4-part transition message")
assert(sentGuildMsgs[1].msg == dirLines[1])
assert(sentGuildMsgs[2].msg == dirLines[2])
assert(sentGuildMsgs[3].msg == dirLines[3])
assert(sentGuildMsgs[3].msg:find("|HclubTicket:5ppRYE5ieN5|h", 1, true) ~= nil)
assert(sentGuildMsgs[4].msg == payoutLines[1])

-- Verify Blizzard's GetClubTicketLink is preferred when available
env.GetClubTicketLink = function(ticketId, name)
    return "|cffffd200|HclubTicket:" .. ticketId .. "|h[Club: " .. name .. "]|h|r"
end
sentGuildMsgs = {}
H.Toggle("announce link")
assert(#sentGuildMsgs == 1 and sentGuildMsgs[1].msg:find("|HclubTicket:5ppRYE5ieN5|h[Club: Band of the Helping Hand]|h|r", 1, true) ~= nil)
env.GetClubTicketLink = nil

sentGuildMsgs = {}
H.Toggle("announce payout")
assert(#sentGuildMsgs == 1 and sentGuildMsgs[1].msg == payoutLines[1])

sentGuildMsgs = {}
chatPreviewMsgs = {}
H.Toggle("announce 4 preview")
assert(#sentGuildMsgs == 0, "Preview must not send to guild chat")
assert(#chatPreviewMsgs >= 2, "Preview must print to local chat")

local okBad = H.PostAnnouncement("nonexistent", false)
assert(okBad == false, "Unknown announcement key should return false")
print("Scout Guild Chat Composer direction announcement checks passed.")

-- Scout Initiate -> Member promotion prompt & SecureActionButton workflow checks
local liveRoster = {
    { "Aldric-Realm", "Initiate", 4, 34, "Paladin", true },
    { "Aldricalt-Realm", "Initiate", 4, 14, "Mage", false },
    { "AlreadyMember-Realm", "Member", 3, 40, "Warrior", true },
}
local openedChatCmds = {}
local combatLocked = false
env.CanGuildPromote = function() return true end
env.InCombatLockdown = function() return combatLocked end
env.GuildControlGetNumRanks = function() return 5 end
env.GuildControlGetRankName = function(i)
    local names = { "Guild Master", "Officer", "Veteran", "Member", "Initiate" }
    return names[i]
end
env.GetNumGuildMembers = function() return #liveRoster end
env.GetGuildRosterInfo = function(i)
    local row = liveRoster[i]
    if not row then return nil end
    return row[1], row[2], row[3], row[4], row[5], "Stormwind", "", "", row[6]
end
env.GuildPromote = function()
    error("Scout must never call protected GuildPromote() directly from insecure Lua")
end
env.ChatFrame_OpenChat = function(text)
    openedChatCmds[#openedChatCmds + 1] = text
end
env.HelpingHand_SyncedRecap = {
    promotions = {
        { name = "Aldric", level = 34, currentRank = "Initiate", currentRankIndex = 4, targetRank = "Member", targetRankIndex = 3, mainName = "Aldric", mainLevel = 34, isAlt = false },
        { name = "Aldricalt", level = 14, currentRank = "Initiate", currentRankIndex = 4, targetRank = "Member", targetRankIndex = 3, mainName = "Aldric", mainLevel = 34, isAlt = true },
        { name = "AlreadyMember", level = 40, currentRank = "Initiate", currentRankIndex = 4, targetRank = "Member", targetRankIndex = 3, mainName = "AlreadyMember", mainLevel = 40, isAlt = false },
    },
}
H.ResetPromotionState()

-- Live roster check filters out AlreadyMember automatically
local pendingPromos = H.PendingPromotions()
assert(#pendingPromos == 2, "Expected 2 pending initiates, got " .. tostring(#pendingPromos))
assert(pendingPromos[1].name == "Aldric" and pendingPromos[1].liveFullName == "Aldric-Realm")
assert(pendingPromos[2].name == "Aldricalt" and pendingPromos[2].isAlt == true)

-- Floating status icon shows Promote (2) when bank is up to date
H.needsReload = false
H.bankDirty = false
env.HelpingHandDB.nativeBanks = {
    Guild = { ["Bank Surname"] = { bankScannedAt = 1700000000, mailScannedAt = 1700000000 } }
}
local syncStatus = H.BankSyncStatus()
assert(syncStatus.label == "Promote (2)", "Expected Promote (2) status label, got " .. tostring(syncStatus.label))
assert(syncStatus.hasPromotions == true and syncStatus.promotionCount == 2)
H.UpdateStatusIcon()
assert(statusIcon.fontStrings[2].text == "Promote (2)")

-- Chat prompt fires once per unique pending set
chatPreviewMsgs = {}
assert(H.CheckPromotionPrompt() == true)
assert(#chatPreviewMsgs == 1 and chatPreviewMsgs[1]:find("Aldric", 1, true) ~= nil)
assert(H.CheckPromotionPrompt() == false, "Duplicate prompt for identical set must be suppressed")

-- Clicking status icon while window is hidden opens directly to Promotions tab with secure Promote next (2)
if win:IsShown() then H.Toggle() end
statusIcon.scripts.OnClick(statusIcon)
assert(win:IsShown() == true)
local promoNext = scoutFrames.HelpingHandPromoteNextButton
assert(promoNext, "Secure Promote next button should be created")
assert(promoNext:IsProtected(), "Promote next must inherit SecureActionButtonTemplate")
assert(promoNext.scripts.OnClick == nil, "SecureActionButton must not overwrite OnClick")
assert(promoNext:GetAttribute("type1") == "macro")
assert(promoNext:GetAttribute("macrotext1") == "/gpromote Aldric-Realm")
assert(promoNext.text == "Promote next (2)")

-- PostClick marks Aldric in-flight and immediately arms Promote next for Aldricalt
promoNext.scripts.PostClick(promoNext, "LeftButton")
assert(H.MarkPromotionInFlight("Aldric") == false, "Double-promoting an in-flight character must be blocked")
assert(promoNext:GetAttribute("macrotext1") == "/gpromote Aldricalt-Realm", "Promote next should advance to Aldricalt")
assert(promoNext.text == "Promote next (1)")

-- Right-click / /hh promote chat opens /gpromote in chat box without calling GuildPromote()
openedChatCmds = {}
assert(H.Toggle("promote chat") == true)
assert(#openedChatCmds == 1 and openedChatCmds[1] == "/gpromote Aldricalt-Realm")

-- Completing Aldricalt clears attributes on Promote next
promoNext.scripts.PostClick(promoNext, "LeftButton")
assert(promoNext:GetAttribute("macrotext1") == nil)

-- Simulate GUILD_ROSTER_UPDATE confirming both promotions reached Member (rankIndex 3)
liveRoster[1][2] = "Member"; liveRoster[1][3] = 3
liveRoster[2][2] = "Member"; liveRoster[2][3] = 3
assert(#H.PendingPromotions() == 0, "Promoted members should disappear once live roster updates")
assert(H.BankSyncStatus().label == "Synced", "Status icon should return to Synced once queue clears")

-- Combat lockdown must skip secure UI refresh safely
liveRoster[1][2] = "Initiate"; liveRoster[1][3] = 4
H.ResetPromotionState()
combatLocked = true
H.RefreshPromotionsUI()
combatLocked = false

-- Without CanGuildPromote permission, pending list is always empty
env.CanGuildPromote = function() return false end
assert(#H.PendingPromotions() == 0)
assert(H.NextPendingPromotion() == nil)
print("Scout promotion prompt and secure button workflow checks passed.")

-- Kit minimap button checks
local kitEnv = setmetatable({}, { __index = _G })
local kitFrames = {}
local minimapShape = "ROUND"
local cursorX, cursorY = 1000, 700
kitEnv.HelpingHandGuildDB = {}
kitEnv.HelpingHandGuild_Data = { guildName = "Band of the Helping Hand", bank = {}, recipes = {}, members = {} }
kitEnv.UIParent = { GetWidth = function() return 1920 end }
kitEnv.Minimap = {
    GetWidth = function() return 140 end,
    GetHeight = function() return 140 end,
    GetCenter = function() return 1000, 600 end,
    GetEffectiveScale = function() return 1 end,
}
kitEnv.GetMinimapShape = function() return minimapShape end
kitEnv.GetCursorPosition = function() return cursorX, cursorY end
kitEnv.SlashCmdList = {}
kitEnv.GameTooltip = {
    lines = {},
    SetOwner = function(self, owner, anchor) self.owner = owner; self.anchor = anchor; self.lines = {} end,
    AddLine = function(self, text) self.lines[#self.lines + 1] = text end,
    Show = function(self) self.shown = true end,
    Hide = function(self) self.shown = false end,
}
kitEnv.CreateFrame = function(frameType, name, parent, template)
    local f = makeFrameFake(frameType, name, parent, template)
    if name then kitFrames[name] = f end
    return f
end
assert(loadfile(root .. "/addon/HelpingHandGuild/Core.lua", "t", kitEnv))()
assert(loadfile(root .. "/addon/HelpingHandGuild/UI.lua", "t", kitEnv))()

local G = kitEnv.HelpingHandGuild
G.InitLauncherIcon()
local mmBtn = kitFrames.HelpingHandGuildMinimapButton
assert(mmBtn, "Kit minimap button should be created")
assert(mmBtn.parent == kitEnv.Minimap, "Kit minimap button must be parented to Minimap")
assert(mmBtn.size[1] == 31 and mmBtn.size[2] == 31, "Standard 31x31 minimap button size")
assert(mmBtn.highlightTexture == "Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
assert(mmBtn.background and mmBtn.background.texture == "Interface\\Minimap\\UI-Minimap-Background")
assert(mmBtn.border and mmBtn.border.texture == "Interface\\Minimap\\MiniMap-TrackingBorder")
assert(mmBtn.icon and mmBtn.icon.texture == "Interface\\Icons\\Spell_Holy_LayOnHands")
assert(mmBtn.icon.mask == "Interface\\CharacterFrame\\TempPortraitAlphaMask")

-- Verify round minimap orbit positioning (angle 220 -> bottom-left quadrant)
local p = mmBtn.points[#mmBtn.points]
assert(p[1] == "CENTER" and p[2] == kitEnv.Minimap and p[3] == "CENTER")
assert(p[4] < 0 and p[5] < 0, "Default angle 220 places button in bottom-left quadrant")

-- Verify drag around minimap updates angle to 90 deg (directly above minimap center)
mmBtn.scripts.OnDragStart(mmBtn)
assert(mmBtn.highlightLocked == true)
assert(type(mmBtn.scripts.OnUpdate) == "function")
mmBtn.scripts.OnUpdate(mmBtn)
assert(kitEnv.HelpingHandGuildDB.minimapAngle == 90, "Expected angle 90, got " .. tostring(kitEnv.HelpingHandGuildDB.minimapAngle))
mmBtn.scripts.OnDragStop(mmBtn)
assert(mmBtn.highlightLocked == false and mmBtn.scripts.OnUpdate == nil)

-- Verify square minimap flat-edge clamping and corner symmetry
minimapShape = "SQUARE"
kitEnv.HelpingHandGuildDB.minimapAngle = 20
G.UpdateMinimapButtonPosition()
local sqEdge = mmBtn.points[#mmBtn.points]
assert(math.abs(sqEdge[4] - 75) < 0.01, "Square minimap right edge should clamp x to radius 75")
assert(sqEdge[5] > 0 and sqEdge[5] < 75, "Square minimap y should slide along the flat edge")

kitEnv.HelpingHandGuildDB.minimapAngle = 45
G.UpdateMinimapButtonPosition()
local sqCorner = mmBtn.points[#mmBtn.points]
assert(math.abs(sqCorner[4] - sqCorner[5]) < 0.01 and sqCorner[4] > 65 and sqCorner[4] <= 75, "Square minimap corner should sit symmetrically near the corner")

-- Verify /hhg minimap resets angle back to 220 and shows button
mmBtn:Hide()
kitEnv.HelpingHandGuildDB.showLauncherIcon = false
G.Toggle("minimap")
assert(kitEnv.HelpingHandGuildDB.showLauncherIcon == true)
assert(kitEnv.HelpingHandGuildDB.minimapAngle == 220)
assert(mmBtn:IsShown() == true)

-- Verify right-click opens Settings tab, left-click toggles window
mmBtn.scripts.OnClick(mmBtn, "RightButton")
assert(kitFrames.HelpingHandGuildFrame and kitFrames.HelpingHandGuildFrame:IsShown() == true)
mmBtn.scripts.OnClick(mmBtn, "LeftButton")
assert(kitFrames.HelpingHandGuildFrame:IsShown() == false)
print("Kit minimap button checks passed.")

-- Kit Chat.lua honor-only badge & alt main prefix checks (no gold/debt or [0 · 0g] leakage)
local registeredFilters = {}
kitEnv.ChatFrame_AddMessageEventFilter = function(event, fn)
    registeredFilters[event] = fn
end
kitEnv.HelpingHandGuild_Data = {
    guildName = "Band of the Helping Hand",
    bank = {},
    recipes = {},
    members = {
        { name = "Lyra Alt", main = "Lyra Crafter", rank = "Member", level = 18, rep = 45, repQ = 3, standing = "Honored", net = "-25g", netNeg = true, donated = "5g" },
        { name = "Newbie Hero", main = "", rank = "Initiate", level = 12, rep = 0, repQ = 0, standing = "Neutral", net = "-10g", netNeg = true, donated = "" },
        { name = "Quiet Alt", main = "Lyra Crafter", rank = "Member", level = 10, rep = 0, repQ = 0, standing = "Neutral" },
        { name = "Lyra Crafter", main = "", rank = "Graduate", level = 60, rep = 45, repQ = 3, standing = "Honored" },
    },
}
assert(loadfile(root .. "/addon/HelpingHandGuild/Chat.lua", "t", kitEnv))()
G.Init()
local chatFilter = registeredFilters.CHAT_MSG_GUILD
assert(type(chatFilter) == "function", "Kit Chat.lua must register CHAT_MSG_GUILD filter")

-- Alt with rolled-up honor gets (GraduatedMain) [45] with zero gold/debt numbers
local blocked, outMsg = chatFilter(nil, "CHAT_MSG_GUILD", "Need a tank for DM!", "Lyra Alt-Realm")
assert(blocked == false)
assert(outMsg:find("(Lyra Crafter)", 1, true) ~= nil, "Should show graduated main name in chat prefix")
assert(outMsg:find("45", 1, true) ~= nil, "Should show positive rolled-up honor")
assert(outMsg:find("-25g", 1, true) == nil, "Must never show negative net debt in chat")
assert(outMsg:find("5g", 1, true) == nil, "Must never show donated gold in chat")

-- Newbie with 0 honor gets NO badge and NO 0g/-10g prefix
local blocked2, outMsg2 = chatFilter(nil, "CHAT_MSG_GUILD", "Hello everyone!", "Newbie Hero-Realm")
assert(blocked2 == false and outMsg2 == nil, "Zero-rep non-alt member should pass through unmodified with no [0 · 0g] or debt badge")

-- Zero-rep alt still gets (MainName) alt recognition without [0] badge
local blocked3, outMsg3 = chatFilter(nil, "CHAT_MSG_GUILD", "On my alt!", "Quiet Alt-Realm")
assert(blocked3 == false)
assert(outMsg3:find("(Lyra Crafter)", 1, true) ~= nil, "Zero-rep alt should still display main name")
assert(outMsg3:find("[", 1, true) == nil, "Zero-rep alt should not render [0] badge")
print("Kit honor-only chat badge checks passed.")
