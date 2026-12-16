local G = HelpingHandGuild

-- Exact quality/epicness hex colors from site.css (.quality-poor .. .quality-legendary)
local QUALITY_HEX = {
    [0] = "ff9d9d9d",
    [1] = "ffebe2cc",
    [2] = "ff4bd84b",
    [3] = "ff4fa3ff",
    [4] = "ffc77dff",
    [5] = "ffff9c2a",
}

local STANDING_FALLBACK_Q = {
    Exalted = 5,
    Revered = 4,
    Honored = 3,
    Friendly = 2,
    Neutral = 0,
}

local function guildChatFilter(_, _, msg, author, ...)
    if not (HelpingHandGuildDB and HelpingHandGuildDB.showAltMains) then
        return false
    end
    if type(author) ~= "string" or not G.memberByNorm then
        return false
    end
    local member = G.memberByNorm[G.Norm(author)]
    if not member then return false end

    local prefixParts = {}
    if type(member.main) == "string" and member.main ~= "" and G.Norm(member.main) ~= G.Norm(author) then
        prefixParts[#prefixParts + 1] = "|cff9e9584(" .. member.main .. ")|r"
    end

    local rep = tonumber(member.rep) or 0
    if rep > 0 then
        local q = type(member.repQ) == "number" and member.repQ or (STANDING_FALLBACK_Q[member.standing] or 0)
        local hex = QUALITY_HEX[q] or QUALITY_HEX[1]
        prefixParts[#prefixParts + 1] = "|cff7c7566[|r|c" .. hex .. tostring(rep) .. "|r|cff7c7566]|r"
    end

    if #prefixParts == 0 then
        return false
    end
    return false, table.concat(prefixParts, " ") .. " " .. tostring(msg or ""), author, ...
end

G.GuildChatFilter = guildChatFilter

local addFilter = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
if type(addFilter) == "function" then
    addFilter("CHAT_MSG_GUILD", guildChatFilter)
    addFilter("CHAT_MSG_OFFICER", guildChatFilter)
end
