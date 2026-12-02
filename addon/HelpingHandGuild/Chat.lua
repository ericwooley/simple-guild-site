local G = HelpingHandGuild

local STANDING_HEX = {
    Exalted = "ffff8000",
    Revered = "ffa335ee",
    Honored = "ff4da6ff",
    Friendly = "ff1eff00",
    Neutral = "ffc8c8c8",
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
    if rep > 0 and type(member.standing) == "string" and member.standing ~= "" then
        local hex = STANDING_HEX[member.standing] or STANDING_HEX.Neutral
        badgeParts[#badgeParts + 1] = "|c" .. hex .. member.standing .. "|r"
    end
    if type(member.donated) == "string" and member.donated ~= "" then
        badgeParts[#badgeParts + 1] = "|cffe6cc80" .. member.donated .. "|r"
    end
    if #badgeParts > 0 then
        prefixParts[#prefixParts + 1] = "|cff7c7566[|r" .. table.concat(badgeParts, "|cff7c7566·|r") .. "|cff7c7566]|r"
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
