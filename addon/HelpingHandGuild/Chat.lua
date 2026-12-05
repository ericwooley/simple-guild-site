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

    local badgeParts = {}
    local rep = tonumber(member.rep) or 0
    local hasNet = type(member.net) == "string" and member.net ~= ""
    local hasDonated = type(member.donated) == "string" and member.donated ~= ""
    local showZero = HelpingHandGuildDB and HelpingHandGuildDB.showZeroBadges ~= false

    if rep > 0 or hasNet or hasDonated or showZero then
        local q = rep > 0 and (type(member.repQ) == "number" and member.repQ or (STANDING_FALLBACK_Q[member.standing] or 0)) or 0
        local hex = QUALITY_HEX[q] or QUALITY_HEX[0]
        badgeParts[#badgeParts + 1] = "|c" .. hex .. tostring(rep) .. "|r"

        if hasNet then
            local netHex = member.netNeg and "fff08a7e" or (QUALITY_HEX[type(member.donatedQ) == "number" and member.donatedQ or 2] or "ffe6cc80")
            badgeParts[#badgeParts + 1] = "|c" .. netHex .. member.net .. "|r"
        elseif hasDonated then
            local donHex = QUALITY_HEX[type(member.donatedQ) == "number" and member.donatedQ or 2] or "ffe6cc80"
            badgeParts[#badgeParts + 1] = "|c" .. donHex .. member.donated .. "|r"
        elseif showZero then
            badgeParts[#badgeParts + 1] = "|c" .. QUALITY_HEX[0] .. "0g|r"
        end
    end
    if #badgeParts > 0 then
        prefixParts[#prefixParts + 1] = "|cff7c7566[|r" .. table.concat(badgeParts, "|cff7c7566 · |r") .. "|cff7c7566]|r"
    end

    if #prefixParts == 0 then
        return false
    end
    return false, table.concat(prefixParts, " ") .. " " .. tostring(msg or ""), author, ...
end

local addFilter = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
if type(addFilter) == "function" then
    addFilter("CHAT_MSG_GUILD", guildChatFilter)
    addFilter("CHAT_MSG_OFFICER", guildChatFilter)
end
