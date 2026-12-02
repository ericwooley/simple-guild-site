local G = HelpingHandGuild

local function guildChatFilter(_, _, msg, author, ...)
    if not (HelpingHandGuildDB and HelpingHandGuildDB.showAltMains) then
        return false
    end
    if type(author) ~= "string" or not G.memberByNorm then
        return false
    end
    local member = G.memberByNorm[G.Norm(author)]
    if member and type(member.main) == "string" and member.main ~= "" and G.Norm(member.main) ~= G.Norm(author) then
        local tag = "|cff9e9584(" .. member.main .. ")|r "
        return false, tag .. tostring(msg or ""), author, ...
    end
    return false
end

if ChatFrame_AddMessageEventFilter then
    ChatFrame_AddMessageEventFilter("CHAT_MSG_GUILD", guildChatFilter)
    ChatFrame_AddMessageEventFilter("CHAT_MSG_OFFICER", guildChatFilter)
end
