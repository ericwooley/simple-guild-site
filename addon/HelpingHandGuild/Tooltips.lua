local G = HelpingHandGuild

local function findBankMatch(itemId, suffixId, enchantId)
    if not itemId or not G.bankByVariant then return nil, 0 end
    local exact = G.bankByVariant[G.ItemVariantKey(itemId, suffixId, enchantId)]
    if exact then
        return exact, exact.count or 0
    end
    -- Match same item + suffix ignoring enchant if enchant differs
    if enchantId ~= 0 then
        local noEnch = G.bankByVariant[G.ItemVariantKey(itemId, suffixId, 0)]
        if noEnch then return noEnch, noEnch.count or 0 end
    end
    -- Match flipped-sign suffixId if Classic/Forever client link sign differs from stored suffix
    if suffixId ~= 0 then
        local flipped = G.bankByVariant[G.ItemVariantKey(itemId, -suffixId, enchantId)]
            or G.bankByVariant[G.ItemVariantKey(itemId, -suffixId, 0)]
        if flipped then return flipped, flipped.count or 0 end
    end
    -- Fall back to any stored variant of this itemId (picking the oldest / expired one first)
    if G.bankByItemId and G.bankByItemId[itemId] then
        local list = G.bankByItemId[itemId]
        if #list == 1 then
            return list[1], list[1].count or 0
        end
        local total = 0
        local maxAge = nil
        local anyLiq = false
        for _, it in ipairs(list) do
            total = total + (tonumber(it.count) or 0)
            if type(it.ageDays) == "number" and (not maxAge or it.ageDays > maxAge) then
                maxAge = it.ageDays
            end
            if it.liq == true then
                anyLiq = true
            end
        end
        if total > 0 then
            return {
                count = total,
                loc = #list > 1 and (#list .. " variants") or (list[1].loc or ""),
                ageDays = maxAge,
                liq = anyLiq,
            }, total
        end
    end
    return nil, 0
end

local function isGuildBankTooltip(tooltip)
    if GuildBankFrame and GuildBankFrame.IsShown and GuildBankFrame:IsShown() then
        return true
    end
    local owner = tooltip and tooltip.GetOwner and tooltip:GetOwner() or nil
    local depth = 0
    while owner and depth < 8 do
        local oname = owner.GetName and owner:GetName() or nil
        if type(oname) == "string" then
            local low = oname:lower()
            if low:find("guildbank", 1, true) or low:find("guildview", 1, true) then
                return true
            end
        end
        owner = owner.GetParent and owner:GetParent() or nil
        depth = depth + 1
    end
    return false
end

local function onItemTooltip(tooltip, data)
    if not (HelpingHandGuildDB and HelpingHandGuildDB.showTooltips) then return end
    if not tooltip then return end

    local itemId, suffixId, enchantId
    -- Prefer TooltipDataProcessor data.hyperlink / data.id first: on Recipes/Patterns,
    -- tooltip:GetItem() returns the *crafted* item instead of the Pattern itself.
    if type(data) == "table" then
        if type(data.hyperlink) == "string" then
            itemId, suffixId, enchantId = G.ParseItemLink(data.hyperlink)
        end
        if (not itemId) and type(data.id) == "number" and data.id > 0 then
            itemId, suffixId, enchantId = data.id, 0, 0
        end
    end

    local getItemName, getItemLink
    if tooltip.GetItem then
        getItemName, getItemLink = tooltip:GetItem()
    end
    local craftedId, craftedSuf, craftedEnch = G.ParseItemLink(getItemLink)
    if not itemId and craftedId then
        itemId, suffixId, enchantId = craftedId, craftedSuf, craftedEnch
    end
    if not itemId and not getItemName then return end

    local bankItem = findBankMatch(itemId, suffixId or 0, enchantId or 0)
    if not bankItem and craftedId and craftedId ~= itemId then
        bankItem = findBankMatch(craftedId, craftedSuf or 0, craftedEnch or 0)
    end

    local crafters = (craftedId and G.craftersByItemId and G.craftersByItemId[craftedId])
        or (itemId and G.craftersByItemId and G.craftersByItemId[itemId])
        or (getItemName and G.craftersByName and G.craftersByName[getItemName:lower()])
        or nil
    local inVault = isGuildBankTooltip(tooltip)

    if not bankItem and not inVault and (not crafters or #crafters == 0) then return end

    local online = G.OnlineMap()
    if crafters and #crafters > 0 then
        local parts = {}
        local seenCrafters = {}
        local totalUnique = 0
        for _, c in ipairs(crafters) do
            local cname = type(c) == "table" and c.name or tostring(c)
            local cnorm = G.Norm(cname)
            if cnorm ~= "" and not seenCrafters[cnorm] then
                seenCrafters[cnorm] = true
                totalUnique = totalUnique + 1
                if #parts < 4 then
                    if online[cnorm] then
                        parts[#parts + 1] = "|cff6be07a" .. cname .. " (online)|r"
                    else
                        parts[#parts + 1] = "|cffcccccc" .. cname .. "|r"
                    end
                end
            end
        end
        if totalUnique > #parts then
            parts[#parts + 1] = "|cff999999+" .. (totalUnique - #parts) .. " more|r"
        end
        if #parts > 0 then
            tooltip:AddLine("|cffd4af55Guild Crafters:|r " .. table.concat(parts, ", "), 1, 1, 1, true)
        end
    end

    local showLiq = (HelpingHandGuildDB and HelpingHandGuildDB.showLiquidationTooltips ~= false)
    if bankItem or (inVault and showLiq) then
        tooltip:AddLine(" ")
        if bankItem then
            local loc = bankItem.loc and bankItem.loc ~= "" and (" (" .. bankItem.loc .. ")") or ""
            tooltip:AddDoubleLine(
                "|cffd4af55Guild Bank:|r",
                "|cffffffff" .. tostring(bankItem.count or 0) .. " in stock" .. loc .. "|r"
            )
            if showLiq then
                local d = G.Data()
                local liqDays = (type(d.summary) == "table" and tonumber(d.summary.liquidationDays)) or 7
                local hasExplicitLiq = (type(d.summary) == "table" and type(d.summary.liquidationCount) == "number")
                local age = type(bankItem.ageDays) == "number" and bankItem.ageDays or nil
                local isExpired = false
                if hasExplicitLiq then
                    isExpired = bankItem.liq == true
                elseif age ~= nil then
                    isExpired = age >= liqDays
                end
                if isExpired then
                    local ageLabel = age and G.FormatAge(age) or (liqDays .. "d+")
                    tooltip:AddLine("|cffff4040>>> EXPIRED — LIQUIDATE (" .. ageLabel .. " / " .. liqDays .. "d+) <<<|r")
                elseif age ~= nil then
                    local ageLabel = G.FormatAge(age)
                    if hasExplicitLiq and age >= liqDays then
                        tooltip:AddLine("|cff4bd84b[KEEP] Excluded from liquidation (" .. ageLabel .. ")|r")
                    else
                        tooltip:AddLine("|cff7ac4e0[BANK] " .. ageLabel .. " in bank (expires at " .. liqDays .. "d)|r")
                    end
                else
                    tooltip:AddLine("|cffffd140[BANK] AGE UNKNOWN (resync needed)|r")
                end
            end
        else
            tooltip:AddLine("|cffffd140[BANK] UNKNOWN (not in last sync)|r")
        end
    end
end

local function isSecret(v)
    return issecretvalue and issecretvalue(v)
end

local function onUnitTooltip(tooltip)
    if not (HelpingHandGuildDB and HelpingHandGuildDB.showTooltips) then return end
    if not tooltip or not tooltip.GetUnit then return end
    local okUnit, _, unit = pcall(tooltip.GetUnit, tooltip)
    if not okUnit or not unit or isSecret(unit) or type(unit) ~= "string" then return end
    if not UnitIsPlayer then return end
    local okPlayer, isPlayer = pcall(UnitIsPlayer, unit)
    if not okPlayer or isSecret(isPlayer) or not isPlayer then return end
    if not UnitName then return end
    local okName, name = pcall(UnitName, unit)
    if not okName or not name or isSecret(name) or type(name) ~= "string" or not G.memberByNorm then return end
    local member = G.memberByNorm[G.Norm(name)]
    if not member then return end

    local standing = member.standing or "Member"
    local gradTag = member.rank == "Graduate" and " · Graduate" or ""
    local pts = type(member.rep) == "number" and member.rep > 0 and (" (" .. member.rep .. " pts)") or ""
    tooltip:AddLine("|cffd4af55Helping Hand:|r |cffffffff" .. standing .. pts .. gradTag .. "|r")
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

local hooked = false
local function hookTooltips()
    if hooked then return end
    hooked = true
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

-- Register slightly after PLAYER_LOGIN so our bank/liquidation banner renders at the very bottom after other tooltip addons.
local hookBoot = CreateFrame and CreateFrame("Frame")
if hookBoot then
    hookBoot:RegisterEvent("PLAYER_LOGIN")
    hookBoot:SetScript("OnEvent", function()
        if C_Timer and C_Timer.After then
            C_Timer.After(1, hookTooltips)
        else
            hookTooltips()
        end
    end)
else
    hookTooltips()
end
