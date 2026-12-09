HelpingHandGuild = { version = "0.3.0" }
local G = HelpingHandGuild

G.COLORS = {
    bg = { 0.06, 0.07, 0.09, 0.96 },
    panel = { 0.09, 0.10, 0.13, 0.95 },
    border = { 0.30, 0.32, 0.38, 1.0 },
    accent = { 0.84, 0.70, 0.36, 1.0 },
    text = { 0.92, 0.92, 0.94 },
    muted = { 0.64, 0.65, 0.70 },
    online = { 0.42, 0.88, 0.48 },
}

function G.Init()
    if type(HelpingHandGuildDB) ~= "table" then HelpingHandGuildDB = {} end
    if HelpingHandGuildDB.showAltMains == nil then HelpingHandGuildDB.showAltMains = true end
    if HelpingHandGuildDB.showZeroBadges == nil then HelpingHandGuildDB.showZeroBadges = true end
    if HelpingHandGuildDB.showTooltips == nil then HelpingHandGuildDB.showTooltips = true end
    if HelpingHandGuildDB.showLiquidationTooltips == nil then HelpingHandGuildDB.showLiquidationTooltips = true end
    if HelpingHandGuildDB.showLauncherIcon == nil then HelpingHandGuildDB.showLauncherIcon = true end
    if type(HelpingHandGuildDB.minimapAngle) ~= "number" then HelpingHandGuildDB.minimapAngle = 220 end
    G.RebuildIndex()
end

function G.ShortName(name)
    if type(name) ~= "string" then return "" end
    return name:match("^(.-)%-.+$") or name
end

function G.Norm(name)
    return G.ShortName(name):lower():gsub("^%s+", ""):gsub("%s+$", "")
end

function G.Print(msg)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage("|cffd4af55[Helping Hand]|r " .. tostring(msg))
    end
end

function G.Data()
    if G.Sync and type(G.Sync.GetEffectiveData) == "function" then
        return G.Sync.GetEffectiveData()
    end
    return type(HelpingHandGuild_Data) == "table" and HelpingHandGuild_Data or {}
end

function G.ItemVariantKey(itemId, suffixId, enchantId)
    return tostring(tonumber(itemId) or 0) .. ":" .. tostring(tonumber(suffixId) or 0) .. ":" .. tostring(tonumber(enchantId) or 0)
end

function G.ParseItemLink(link)
    if type(link) ~= "string" then return nil, 0, 0 end
    local itemStr = link:match("item:([^|]+)")
    if not itemStr then return nil, 0, 0 end
    local parts = {}
    for p in (itemStr .. ":"):gmatch("([^:]*):") do parts[#parts + 1] = p end
    local id = tonumber(parts[1])
    if not id or id < 1 then return nil, 0, 0 end
    local enchant = tonumber(parts[2]) or 0
    local suffix = tonumber(parts[7]) or 0
    return id, suffix, enchant
end

function G.BuildItemString(itemId, suffixId, enchantId)
    local id = tonumber(itemId) or 0
    local ench = tonumber(enchantId) or 0
    local suf = tonumber(suffixId) or 0
    if ench == 0 and suf == 0 then
        return "item:" .. id
    end
    return "item:" .. id .. ":" .. ench .. ":0:0:0:0:" .. suf
end

function G.GetItemIcon(itemId)
    if type(itemId) ~= "number" or itemId < 1 then return nil end
    local fn = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
    if type(fn) ~= "function" then return nil end
    local ok, icon = pcall(fn, itemId)
    return ok and icon or nil
end

function G.GetItemName(item)
    if type(item) ~= "table" then return "" end
    local raw = tostring(item.name or "")
    if item.itemId and (raw == "" or raw:match("^Item #%d+$")) then
        if C_Item and type(C_Item.GetItemNameByID) == "function" then
            local ok, n = pcall(C_Item.GetItemNameByID, item.itemId)
            if ok and type(n) == "string" and n ~= "" then return n end
        end
        local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
        if type(fn) == "function" then
            local ok, n = pcall(fn, item.itemId)
            if ok and type(n) == "string" and n ~= "" then return n end
        end
    end
    return raw
end

function G.GetItemLink(item)
    if type(item) ~= "table" or not item.itemId then return nil end
    local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if type(fn) ~= "function" then return nil end
    local itemStr = G.BuildItemString(item.itemId, item.suffixId, item.enchantId)
    local ok, _, link = pcall(fn, itemStr)
    if ok and link then return link end
    local ok2, _, link2 = pcall(fn, item.itemId)
    return ok2 and link2 or nil
end

function G.InsertChatLink(link)
    if type(link) ~= "string" or link == "" then return false end
    local fn = (ChatFrameUtil and ChatFrameUtil.InsertLink) or ChatEdit_InsertLink
    if type(fn) ~= "function" then return false end
    local ok, res = pcall(fn, link)
    return ok and res or false
end

function G.RebuildIndex()
    local d = G.Data()
    G.bankByVariant = {}
    G.bankByItemId = {}
    for _, item in ipairs(d.bank or {}) do
        if type(item.itemId) == "number" and item.itemId > 0 then
            local key = G.ItemVariantKey(item.itemId, item.suffixId, item.enchantId)
            G.bankByVariant[key] = item
            local list = G.bankByItemId[item.itemId]
            if not list then
                list = {}
                G.bankByItemId[item.itemId] = list
            end
            list[#list + 1] = item
        end
    end

    G.craftersByItemId = {}
    G.craftersByName = {}
    for _, recipe in ipairs(d.recipes or {}) do
        if type(recipe.itemId) == "number" and recipe.itemId > 0 then
            G.craftersByItemId[recipe.itemId] = recipe.crafters or {}
        end
        if type(recipe.name) == "string" and recipe.name ~= "" then
            G.craftersByName[recipe.name:lower()] = recipe.crafters or {}
        end
    end

    G.memberByNorm = {}
    for _, m in ipairs(d.members or {}) do
        if type(m.name) == "string" and m.name ~= "" then
            G.memberByNorm[G.Norm(m.name)] = m
        end
    end
end

function G.OnlineMap()
    local online = {}
    if type(GetNumGuildMembers) ~= "function" or type(GetGuildRosterInfo) ~= "function" then
        return online
    end
    local ok, total = pcall(GetNumGuildMembers)
    if not ok or type(total) ~= "number" then return online end
    for i = 1, math.min(total, 2000) do
        local rok, name, _, _, _, _, _, _, _, isOnline = pcall(GetGuildRosterInfo, i)
        if rok and type(name) == "string" and isOnline then
            online[G.Norm(name)] = true
        end
    end
    return online
end

function G.Whisper(target, text)
    if type(target) ~= "string" or target == "" then return end
    if text and text ~= "" and type(ChatFrame_OpenChat) == "function" then
        ChatFrame_OpenChat("/w " .. target .. " " .. text)
    elseif type(ChatFrame_SendTell) == "function" then
        ChatFrame_SendTell(target)
    end
end

function G.FormatAge(days)
    if type(days) ~= "number" or days < 0 then return "" end
    if days == 0 then return "today" end
    return days .. "d"
end

local boot = CreateFrame and CreateFrame("Frame")
if boot then
    boot:RegisterEvent("PLAYER_LOGIN")
    boot:SetScript("OnEvent", function()
        G.Init()
        if G.InitLauncherIcon then G.InitLauncherIcon() end
    end)
end
