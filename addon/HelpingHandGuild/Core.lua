HelpingHandGuild = { version = "0.1.0" }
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

G.QUALITY_HEX = {
    [0] = "ff9d9d9d",
    [1] = "ffffffff",
    [2] = "ff1eff00",
    [3] = "ff0070dd",
    [4] = "ffa335ee",
    [5] = "ffff8000",
}

function G.Init()
    if type(HelpingHandGuildDB) ~= "table" then HelpingHandGuildDB = {} end
    if HelpingHandGuildDB.showAltMains == nil then HelpingHandGuildDB.showAltMains = true end
    if HelpingHandGuildDB.showTooltips == nil then HelpingHandGuildDB.showTooltips = true end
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
    return type(HelpingHandGuild_Data) == "table" and HelpingHandGuild_Data or {}
end

function G.RebuildIndex()
    local d = G.Data()
    G.bankByItemId = {}
    for _, item in ipairs(d.bank or {}) do
        if type(item.itemId) == "number" then
            G.bankByItemId[item.itemId] = item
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
    end)
end
