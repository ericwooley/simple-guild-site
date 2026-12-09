local H = HelpingHand
local P = {}
H.P2PSeed = P

local PREFIX = "HHGP2P1"
local SECTION_ORDER = { "meta", "bank", "members", "activity", "guild", "recipes" }
local ELECTION_DELAY_SEC = 3.5
local WANT_COLLECT_DELAY_SEC = 1.5
local CHUNK_PAYLOAD_LEN = 205
local SEND_INTERVAL_SEC = 0.15

local function kitHandlesP2p()
    return type(HelpingHandGuild) == "table" and type(HelpingHandGuild.Sync) == "table"
end

local function splitChar(str, sep)
    local out = {}
    if type(str) ~= "string" then return out end
    local start = 1
    local len = #str
    while true do
        local idx = str:find(sep, start, true)
        if not idx then
            out[#out + 1] = str:sub(start)
            break
        end
        out[#out + 1] = str:sub(start, idx - 1)
        start = idx + 1
        if start > len + 1 then break end
    end
    return out
end

local function getBundle()
    local b = type(HelpingHand_SyncedP2P) == "table" and HelpingHand_SyncedP2P or nil
    if not b or type(b.ts) ~= "number" or b.ts <= 0 then return nil end
    if type(b.manifest) ~= "string" or b.manifest == "" then return nil end
    if type(b.sig) ~= "string" or b.sig == "" then return nil end
    if type(b.keyId) ~= "string" or b.keyId == "" then return nil end
    if type(b.sections) ~= "table" then return nil end
    for _, sec in ipairs(SECTION_ORDER) do
        if type(b.sections[sec]) ~= "string" then return nil end
    end
    return b
end

local function getPeerId()
    if type(P.peerIdOverride) == "string" and P.peerIdOverride ~= "" then
        return P.peerIdOverride
    end
    if type(UnitGUID) == "function" then
        local ok, guid = pcall(UnitGUID, "player")
        if ok and type(guid) == "string" and guid ~= "" then return guid end
    end
    local name = type(UnitName) == "function" and UnitName("player") or "Unknown"
    local realm = type(GetRealmName) == "function" and GetRealmName() or "Realm"
    return tostring(name) .. "-" .. tostring(realm)
end

function P.Schedule(delaySec, fn)
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(delaySec, fn)
    else
        fn()
    end
end

function P.SendRaw(msg)
    local fn = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or SendAddonMessage
    if type(fn) ~= "function" then return false end
    return pcall(fn, PREFIX, msg, "GUILD")
end

local sendQueue = {}
local queueDraining = false

local function drainQueue()
    if #sendQueue == 0 then
        queueDraining = false
        return
    end
    queueDraining = true
    local msg = table.remove(sendQueue, 1)
    P.SendRaw(msg)
    if #sendQueue > 0 then
        P.Schedule(SEND_INTERVAL_SEC, drainQueue)
    else
        queueDraining = false
    end
end

local function enqueue(msg)
    if type(msg) ~= "string" or #msg == 0 or #msg > 255 then return end
    sendQueue[#sendQueue + 1] = msg
    if not queueDraining then drainQueue() end
end

local function enqueueChunked(headerPrefix, payload)
    local total = math.max(1, math.ceil(#payload / CHUNK_PAYLOAD_LEN))
    for i = 1, total do
        local chunk = payload:sub((i - 1) * CHUNK_PAYLOAD_LEN + 1, i * CHUNK_PAYLOAD_LEN)
        enqueue(headerPrefix .. ";" .. i .. ";" .. total .. ";" .. chunk)
    end
end

local election = nil
local electionSeq = 0
local serving = nil

local function isBetter(tsA, idA, tsB, idB)
    if tsA ~= tsB then return tsA > tsB end
    return tostring(idA) < tostring(idB)
end

local function finishElection(token)
    if not election or election.token ~= token then return end
    local el = election
    election = nil
    local b = getBundle()
    if not b or not el.requested then return end
    if el.bestTs ~= b.ts or el.bestPeerId ~= getPeerId() then return end

    serving = { ts = b.ts, wantMask = {}, sending = false }
    enqueueChunked("MAN;" .. b.ts, b.manifest .. "\t" .. b.sig)
    local capturedTs = b.ts
    P.Schedule(WANT_COLLECT_DELAY_SEC, function()
        if not serving or serving.ts ~= capturedTs or serving.sending then return end
        serving.sending = true
        for idx, secName in ipairs(SECTION_ORDER) do
            if serving.wantMask[idx] and type(b.sections[secName]) == "string" then
                enqueueChunked("SEC;" .. b.ts .. ";" .. idx, b.sections[secName])
            end
        end
        serving = nil
    end)
end

function P.JoinElection(requested, forceAdvertise)
    if kitHandlesP2p() then return false end
    local b = getBundle()
    if not b then return false end
    local myId = getPeerId()
    local hash16 = type(b.contentHash) == "string" and b.contentHash:sub(1, 16) or ""

    if not election or b.ts > election.bestTs then
        electionSeq = electionSeq + 1
        local token = electionSeq
        election = {
            bestTs = b.ts,
            bestPeerId = myId,
            advertised = false,
            requested = requested and true or false,
            token = token,
        }
        P.Schedule(ELECTION_DELAY_SEC, function() finishElection(token) end)
    else
        if requested then election.requested = true end
        if isBetter(b.ts, myId, election.bestTs, election.bestPeerId) then
            election.bestTs = b.ts
            election.bestPeerId = myId
        end
    end

    if (not election.advertised) or forceAdvertise then
        election.advertised = true
        enqueue("ADV;" .. b.ts .. ";" .. myId .. ";" .. b.keyId .. ";" .. hash16)
    end
    return true
end

function P.OnAddonMessage(prefix, msg, channel)
    if kitHandlesP2p() or prefix ~= PREFIX or channel ~= "GUILD" or type(msg) ~= "string" then return end
    local b = getBundle()
    if not b then return end
    local parts = splitChar(msg, ";")
    local cmd = parts[1]

    if cmd == "HELLO" then
        local theirTs = tonumber(parts[2]) or 0
        local theirKeyId = parts[3] or ""
        if b.ts > theirTs and (theirKeyId == "" or theirKeyId == b.keyId) then
            P.JoinElection(true, false)
        end
    elseif cmd == "ADV" then
        local advTs = tonumber(parts[2]) or 0
        local advPeerId = parts[3] or ""
        local advKeyId = parts[4] or ""
        if advTs > 0 and advPeerId ~= "" and advKeyId == b.keyId and b.ts >= advTs then
            if election then
                if isBetter(advTs, advPeerId, election.bestTs, election.bestPeerId) then
                    election.bestTs = advTs
                    election.bestPeerId = advPeerId
                end
                if not election.advertised then
                    P.JoinElection(election.requested, false)
                end
            elseif advPeerId ~= getPeerId() then
                P.JoinElection(false, false)
                if election and isBetter(advTs, advPeerId, election.bestTs, election.bestPeerId) then
                    election.bestTs = advTs
                    election.bestPeerId = advPeerId
                end
            end
        end
    elseif cmd == "REQ" then
        local reqTs = tonumber(parts[2]) or 0
        if reqTs > 0 and b.ts >= reqTs then
            if election and election.bestTs >= reqTs then
                election.requested = true
            else
                P.JoinElection(true, false)
            end
        end
    elseif cmd == "WANT" then
        local ts = tonumber(parts[2]) or 0
        local mask = parts[3] or ""
        if serving and serving.ts == ts and #mask == #SECTION_ORDER then
            for i = 1, #SECTION_ORDER do
                if mask:sub(i, i) == "1" then
                    serving.wantMask[i] = true
                end
            end
        end
    end
end

function P.OnLogin()
    if kitHandlesP2p() then return end
    H.Initialize()
    local reg = (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) or RegisterAddonMessagePrefix
    if type(reg) == "function" then pcall(reg, PREFIX) end
    local b = getBundle()
    if b and b.ts > (tonumber(HelpingHandDB.lastAdvertisedP2pTs) or 0) then
        HelpingHandDB.lastAdvertisedP2pTs = b.ts
        P.Schedule(2.5, function() P.JoinElection(false, true) end)
    end
end

local seedFrame = CreateFrame and CreateFrame("Frame")
if seedFrame then
    pcall(seedFrame.RegisterEvent, seedFrame, "PLAYER_LOGIN")
    pcall(seedFrame.RegisterEvent, seedFrame, "CHAT_MSG_ADDON")
    seedFrame:SetScript("OnEvent", function(_, event, a1, a2, a3)
        if event == "PLAYER_LOGIN" then
            P.OnLogin()
        elseif event == "CHAT_MSG_ADDON" then
            P.OnAddonMessage(a1, a2, a3)
        end
    end)
end
