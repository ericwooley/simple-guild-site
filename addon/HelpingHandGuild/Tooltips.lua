local G = HelpingHandGuild

local function parseItemId(link)
    if type(link) ~= "string" then return nil end
    local id = link:match("item:(%d+)")
    return id and tonumber(id) or nil
end

local function onItemTooltip(tooltip)
    if not (HelpingHandGuildDB and HelpingHandGuildDB.showTooltips) then return end
    if not tooltip or not tooltip.GetItem then return end
    local name, link = tooltip:GetItem()
    local itemId = parseItemId(link)
    if not itemId and not name then return end

    local bankItem = itemId and G.bankByItemId and G.bankByItemId[itemId] or nil
    local crafters = (itemId and G.craftersByItemId and G.craftersByItemId[itemId])
        or (name and G.craftersByName and G.craftersByName[name:lower()])
        or nil

    if not bankItem and (not crafters or #crafters == 0) then return end

    local online = G.OnlineMap()
    if bankItem then
        local loc = bankItem.loc and bankItem.loc ~= "" and (" (" .. bankItem.loc .. ")") or ""
        tooltip:AddDoubleLine(
            "|cffd4af55Guild Bank:|r",
            "|cffffffff" .. tostring(bankItem.count or 0) .. " in stock" .. loc .. "|r"
        )
    end
    if crafters and #crafters > 0 then
        local parts = {}
        for i = 1, math.min(#crafters, 4) do
            local c = crafters[i]
            local cname = type(c) == "table" and c.name or tostring(c)
            if online[G.Norm(cname)] then
                parts[#parts + 1] = "|cff6be07a" .. cname .. " (online)|r"
            else
                parts[#parts + 1] = "|cffcccccc" .. cname .. "|r"
            end
        end
        if #crafters > 4 then
            parts[#parts + 1] = "|cff999999+" .. (#crafters - 4) .. " more|r"
        end
        tooltip:AddLine("|cffd4af55Guild Crafters:|r " .. table.concat(parts, ", "), 1, 1, 1, true)
    end
end

local function onUnitTooltip(tooltip)
    if not (HelpingHandGuildDB and HelpingHandGuildDB.showTooltips) then return end
    if not tooltip or not tooltip.GetUnit then return end
    local _, unit = tooltip:GetUnit()
    if not unit or not UnitIsPlayer or not UnitIsPlayer(unit) then return end
    local name = UnitName and UnitName(unit) or nil
    if not name or not G.memberByNorm then return end
    local member = G.memberByNorm[G.Norm(name)]
    if not member then return end

    local standing = member.standing or "Member"
    local pts = type(member.rep) == "number" and member.rep > 0 and (" (" .. member.rep .. " pts)") or ""
    tooltip:AddLine("|cffd4af55Helping Hand:|r |cffffffff" .. standing .. pts .. "|r")
    if member.main and member.main ~= "" and G.Norm(member.main) ~= G.Norm(name) then
        tooltip:AddLine("|cff999999Main:|r |cffe6d2a2" .. member.main .. "|r")
    end
    if type(member.titles) == "table" and #member.titles > 0 then
        tooltip:AddLine("|cff999999Titles:|r |cff7ac4e0" .. table.concat(member.titles, ", ") .. "|r", 1, 1, 1, true)
    end
    if type(member.plug) == "string" and member.plug ~= "" then
        tooltip:AddLine("|cffd9ccb0\"" .. member.plug .. "\"|r", 1, 1, 1, true)
    end
end

local function hookTooltips()
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Item, onItemTooltip)
        pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Unit, onUnitTooltip)
        return
    end
    if GameTooltip and GameTooltip.HookScript then
        pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", onItemTooltip)
        pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetUnit", onUnitTooltip)
    end
    if ItemRefTooltip and ItemRefTooltip.HookScript then
        pcall(ItemRefTooltip.HookScript, ItemRefTooltip, "OnTooltipSetItem", onItemTooltip)
    end
end

hookTooltips()
