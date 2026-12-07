local H = HelpingHand
local open = false
local pendingTabs = {}
local pendingLogs = {}
local pendingMoneyLog = false

local function moneyLogTabIndex()
    return (type(MAX_GUILDBANK_TABS) == "number" and MAX_GUILDBANK_TABS or 8) + 1
end

local function currentGuild()
    local name = H.Call(GetGuildInfo, "player")
    local identity = H.Identity()
    if type(name) ~= "string" or not identity then return nil end
    H.Initialize()
    HelpingHandDB.guildBank = HelpingHandDB.guildBank or {}
    local key = name .. ":" .. identity.realm
    HelpingHandDB.guildBank[key] = HelpingHandDB.guildBank[key] or {tabs = {}, logs = {}}
    return HelpingHandDB.guildBank[key], name, identity.realm
end

local function itemFromLink(link, count)
    if type(link) ~= "string" or type(count) ~= "number" or count < 1 then return nil end
    local parts = {}
    local value = link:match("item:([^|]+)")
    if not value then return nil end
    for field in (value .. ":"):gmatch("([^:]*):") do parts[#parts + 1] = field end
    local id = tonumber(parts[1])
    if not id or id < 1 then return nil end
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name, _, quality
    if type(getInfo) == "function" then
        name, _, quality = H.Call(getInfo, link)
    end
    if not name or name == "" then
        name = link:match("%[(.-)%]")
    end
    if (not name or name == "") and C_Item and type(C_Item.GetItemNameByID) == "function" then
        name = H.Call(C_Item.GetItemNameByID, id)
    end
    return {itemId = id, suffixId = tonumber(parts[7]) or 0, enchantId = tonumber(parts[2]) or 0,
        count = count, name = (type(name) == "string" and name ~= "" and name) or ("Item #" .. id), quality = quality}
end

function H.ReadGuildBankTab(tab)
    if not open or not pendingTabs[tab] then return end
    local cache, guildName, realm = currentGuild()
    local tabName, _, viewable, _, withdrawals = H.Call(GetGuildBankTabInfo, tab)
    if not cache or viewable ~= true then return end
    local items, byKey = {}, {}
    for slot = 1, 98 do
        local ok, texture, count = H.SafeCall(GetGuildBankItemInfo, tab, slot)
        if not ok then return end
        if texture then
            local item = itemFromLink(H.Call(GetGuildBankItemLink, tab, slot), count)
            if not item then return end
            local key = item.itemId .. ":" .. item.suffixId .. ":" .. item.enchantId
            if byKey[key] then
                byKey[key].count = byKey[key].count + item.count
            else
                byKey[key] = item
                items[#items + 1] = item
            end
        end
    end
    cache.tabs[tab] = {name = "Guild bank tab " .. tab, realm = realm, guildName = guildName,
        sourceKind = "guild-bank", guildTabId = tab, guildTabName = tabName or ("Tab " .. tab),
        complete = true, observedAt = H.Call(GetServerTime), viewOnly = withdrawals == 0, items = items}
    H.needsReload = true
end

local function ageSeconds(years, months, days, hours)
    if type(years) ~= "number" or type(months) ~= "number"
        or type(days) ~= "number" or type(hours) ~= "number" then return nil end
    return math.floor((((years * 365 + months * 30 + days) * 24) + hours) * 3600)
end

function H.ReadGuildBankLog(tab)
    if not open or not pendingLogs[tab] then return end
    local cache = currentGuild()
    if not cache then return end
    local count = H.Call(GetNumGuildBankTransactions, tab)
    if type(count) ~= "number" or count < 0 or count > 1000 then return end
    local entries = {}
    for index = 1, count do
        local kind, actor, link, quantity, fromTab, toTab, years, months, days, hours =
            H.Call(GetGuildBankTransaction, tab, index)
        local item = itemFromLink(link, quantity)
        local age = ageSeconds(years, months, days, hours)
        if not item or not age or type(actor) ~= "string"
            or (kind ~= "deposit" and kind ~= "withdraw" and kind ~= "move") then return end
        entries[#entries + 1] = {type = kind, actor = actor, itemId = item.itemId, itemName = item.name,
            count = quantity, ageSeconds = age, fromTab = fromTab, toTab = toTab}
    end
    cache.logs[tab] = {tabId = tab, observedAt = H.Call(GetServerTime), entries = entries}
    H.needsReload = true
end

local function captureGuildBankMoney()
    if not open or type(GetGuildBankMoney) ~= "function" then return end
    local cache = currentGuild()
    if not cache then return end
    local money = H.Call(GetGuildBankMoney)
    if type(money) == "number" and money >= 0 and math.floor(money) == money then
        cache.moneyCopper = money
        H.needsReload = true
    end
end

function H.ReadGuildBankMoneyLog()
    if not open then return end
    if type(GetNumGuildBankMoneyTransactions) ~= "function" or type(GetGuildBankMoneyTransaction) ~= "function" then return end
    local cache = currentGuild()
    if not cache then return end
    local count = H.Call(GetNumGuildBankMoneyTransactions)
    -- Do not overwrite with an empty log when GUILDBANKLOG_UPDATE fires for an item tab before money logs arrive.
    if type(count) ~= "number" or count <= 0 or count > 1000 then return end
    local entries = {}
    for index = 1, count do
        local kind, actor, amount, years, months, days, hours = H.Call(GetGuildBankMoneyTransaction, index)
        local age = ageSeconds(years, months, days, hours)
        local mapped = nil
        if kind == "deposit" then
            mapped = "money-deposit"
        elseif kind == "withdraw" then
            mapped = "money-withdraw"
        end
        if mapped and type(actor) == "string" and actor ~= "" and type(amount) == "number" and amount > 0 and age then
            entries[#entries + 1] = {
                type = mapped,
                actor = actor,
                moneyCopper = math.floor(amount),
                count = 0,
                ageSeconds = age,
            }
        end
    end
    if #entries == 0 then return end
    cache.logs[0] = { tabId = 0, observedAt = H.Call(GetServerTime), entries = entries }
    pendingMoneyLog = false
    H.needsReload = true
end

local function queryMoneyLog()
    if not open or type(QueryGuildBankLog) ~= "function" or type(GetNumGuildBankMoneyTransactions) ~= "function" then return end
    pendingMoneyLog = true
    if type(MAX_GUILDBANK_TABS) == "number" then
        H.Call(QueryGuildBankLog, MAX_GUILDBANK_TABS + 1)
    else
        H.Call(QueryGuildBankLog, 7)
        H.Call(QueryGuildBankLog, 9)
    end
end

function H.QueryGuildBank()
    if not open then return end
    captureGuildBankMoney()
    local tabs = H.Call(GetNumGuildBankTabs) or 0
    for tab = 1, math.min(tabs, 8) do
        local _, _, viewable = H.Call(GetGuildBankTabInfo, tab)
        if viewable == true then
            pendingTabs[tab] = true
            pendingLogs[tab] = true
            H.Call(QueryGuildBankTab, tab)
            H.Call(QueryGuildBankLog, tab)
        end
    end
    -- Stagger money log query slightly after item tab queries so GUILDBANKLOG_UPDATE doesn't collide.
    if C_Timer and C_Timer.After then
        C_Timer.After(0.6, queryMoneyLog)
    else
        queryMoneyLog()
    end
end

function H.GuildBankExport()
    local cache = currentGuild()
    if not cache then return {}, nil end
    local tabs, logs = {}, {}
    local count = H.Call(GetNumGuildBankTabs) or 0
    local vaultMoney = type(cache.moneyCopper) == "number" and cache.moneyCopper >= 0 and math.floor(cache.moneyCopper) == cache.moneyCopper and cache.moneyCopper or nil
    for tab = 1, math.min(count, 8) do
        local _, _, viewable = H.Call(GetGuildBankTabInfo, tab)
        if viewable == true then
            if cache.tabs[tab] then
                -- Attach guild bank vault gold to the first exported tab only so multi-tab guilds never double-count.
                cache.tabs[tab].moneyCopper = (#tabs == 0) and vaultMoney or nil
                tabs[#tabs + 1] = cache.tabs[tab]
            end
            if cache.logs[tab] then logs[#logs + 1] = cache.logs[tab] end
        end
    end
    if cache.logs[0] then
        logs[#logs + 1] = cache.logs[0]
    end
    return tabs, #logs > 0 and logs or nil
end

local frame = CreateFrame and CreateFrame("Frame")
if frame then
    for _, event in ipairs({"GUILDBANKFRAME_OPENED", "GUILDBANKFRAME_CLOSED",
        "GUILDBANKBAGSLOTS_CHANGED", "GUILDBANKLOG_UPDATE", "GUILDBANK_UPDATE_TABS",
        "GUILDBANK_UPDATE_MONEY",
        "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE"}) do
        pcall(frame.RegisterEvent, frame, event)
    end
    frame:SetScript("OnEvent", function(_, event, tab)
        if event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" or event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
            if not Enum or not Enum.PlayerInteractionType or tab ~= Enum.PlayerInteractionType.GuildBanker then return end
            event = event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" and "GUILDBANKFRAME_OPENED" or "GUILDBANKFRAME_CLOSED"
        end
        if event == "GUILDBANKFRAME_OPENED" then
            open = true
            pendingTabs, pendingLogs = {}, {}
            captureGuildBankMoney()
            if C_Timer and C_Timer.After then
                C_Timer.After(0.5, H.QueryGuildBank)
            else
                H.QueryGuildBank()
            end
        elseif event == "GUILDBANK_UPDATE_TABS" then
            H.QueryGuildBank()
        elseif event == "GUILDBANK_UPDATE_MONEY" then
            captureGuildBankMoney()
            queryMoneyLog()
        elseif event == "GUILDBANKFRAME_CLOSED" then
            open = false
            pendingTabs, pendingLogs, pendingMoneyLog = {}, {}, false
        elseif event == "GUILDBANKBAGSLOTS_CHANGED" then
            captureGuildBankMoney()
            H.ReadGuildBankTab(tab or H.Call(GetCurrentGuildBankTab))
        elseif event == "GUILDBANKLOG_UPDATE" then
            H.ReadGuildBankMoneyLog()
            if type(tab) == "number" and tab ~= moneyLogTabIndex() then
                H.ReadGuildBankLog(tab)
            elseif type(tab) ~= "number" then
                for id in pairs(pendingLogs) do H.ReadGuildBankLog(id) end
            end
        end
    end)
end
