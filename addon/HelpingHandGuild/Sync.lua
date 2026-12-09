local G = HelpingHandGuild
local S = {}
G.Sync = S

local PREFIX = "HHGP2P1"
local SECTION_ORDER = { "meta", "bank", "members", "activity", "guild", "recipes" }
local SECTION_INDEX = {}
for i, name in ipairs(SECTION_ORDER) do SECTION_INDEX[name] = i end

local ELECTION_DELAY_SEC = 3.5
local WANT_COLLECT_DELAY_SEC = 1.5
local CHUNK_PAYLOAD_LEN = 205
local SEND_INTERVAL_SEC = 0.15

S.PREFIX = PREFIX
S.SECTION_ORDER = SECTION_ORDER
S.statusText = "Idle"

local function unescapeField(raw)
    if type(raw) ~= "string" or raw == "" then return "" end
    local out = {}
    local o = 0
    local i = 1
    local len = #raw
    while i <= len do
        local ch = raw:sub(i, i)
        if ch == "\\" and i < len then
            local nxt = raw:sub(i + 1, i + 1)
            if nxt == "n" then
                o = o + 1; out[o] = "\n"; i = i + 2
            elseif nxt == "t" then
                o = o + 1; out[o] = "\t"; i = i + 2
            elseif nxt == "\\" then
                o = o + 1; out[o] = "\\"; i = i + 2
            else
                o = o + 1; out[o] = ch; i = i + 1
            end
        else
            o = o + 1; out[o] = ch; i = i + 1
        end
    end
    return table.concat(out)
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

function S.ParseSection(secName, text)
    if type(text) ~= "string" then return nil end
    if secName == "meta" then
        local f = splitChar(text, "\t")
        return {
            guildName = unescapeField(f[1] or ""),
            summary = {
                bankGold = unescapeField(f[2] or ""),
                bankValue = unescapeField(f[3] or ""),
                uniqueItems = tonumber(f[4]) or 0,
                liquidationDays = tonumber(f[5]) or 7,
                liquidationCount = tonumber(f[6]) or 0,
                memberCount = tonumber(f[7]) or 0,
            },
        }
    elseif secName == "bank" then
        local items = {}
        if text == "" then return items end
        for _, line in ipairs(splitChar(text, "\n")) do
            if line ~= "" then
                local f = splitChar(line, "\t")
                local age = (f[10] and f[10] ~= "") and tonumber(f[10]) or nil
                items[#items + 1] = {
                    itemId = tonumber(f[1]) or 0,
                    suffixId = tonumber(f[2]) or 0,
                    enchantId = tonumber(f[3]) or 0,
                    name = unescapeField(f[4] or ""),
                    count = tonumber(f[5]) or 1,
                    q = tonumber(f[6]) or 1,
                    cls = unescapeField(f[7] or ""),
                    loc = unescapeField(f[8] or ""),
                    donor = unescapeField(f[9] or ""),
                    ageDays = age,
                    liq = (f[11] == "1") and true or nil,
                }
            end
        end
        return items
    elseif secName == "members" then
        local members = {}
        if text == "" then return members end
        for _, line in ipairs(splitChar(text, "\n")) do
            if line ~= "" then
                local f = splitChar(line, "\t")
                local titles = {}
                if f[13] and f[13] ~= "" then
                    for _, t in ipairs(splitChar(f[13], "\31")) do
                        if t ~= "" then titles[#titles + 1] = unescapeField(t) end
                    end
                end
                members[#members + 1] = {
                    name = unescapeField(f[1] or ""),
                    rank = unescapeField(f[2] or ""),
                    level = tonumber(f[3]) or 0,
                    standing = unescapeField(f[4] or "Neutral"),
                    rep = tonumber(f[5]) or 0,
                    repQ = tonumber(f[6]) or 0,
                    donated = unescapeField(f[7] or ""),
                    donatedQ = tonumber(f[8]) or 0,
                    net = unescapeField(f[9] or ""),
                    netNeg = (f[10] == "1"),
                    main = unescapeField(f[11] or ""),
                    plug = unescapeField(f[12] or ""),
                    titles = titles,
                }
            end
        end
        return members
    elseif secName == "activity" then
        local feed = {}
        if text == "" then return feed end
        for _, line in ipairs(splitChar(text, "\n")) do
            if line ~= "" then
                local f = splitChar(line, "\t")
                feed[#feed + 1] = {
                    kind = unescapeField(f[1] or ""),
                    actor = unescapeField(f[2] or ""),
                    target = unescapeField(f[3] or ""),
                    summary = unescapeField(f[4] or ""),
                    ageDays = tonumber(f[5]) or 0,
                }
            end
        end
        return feed
    elseif secName == "guild" then
        local out = { frontMessage = nil, news = {}, macros = {} }
        if text == "" then return out end
        for _, line in ipairs(splitChar(text, "\n")) do
            if line ~= "" then
                local f = splitChar(line, "\t")
                local kind = f[1]
                if kind == "F" then
                    out.frontMessage = { title = unescapeField(f[2] or ""), text = unescapeField(f[3] or "") }
                elseif kind == "N" then
                    out.news[#out.news + 1] = {
                        title = unescapeField(f[2] or ""),
                        author = unescapeField(f[3] or ""),
                        text = unescapeField(f[4] or ""),
                    }
                elseif kind == "M" then
                    out.macros[#out.macros + 1] = {
                        title = unescapeField(f[2] or ""),
                        body = unescapeField(f[3] or ""),
                    }
                end
            end
        end
        return out
    elseif secName == "recipes" then
        local recipes = {}
        if text == "" then return recipes end
        local lines = splitChar(text, "\n")
        local profs = {}
        local crafters = {}
        for _, line in ipairs(lines) do
            if line ~= "" then
                local f = splitChar(line, "\t")
                if f[1] == "P" then
                    for i = 2, #f do profs[i - 1] = unescapeField(f[i]) end
                elseif f[1] == "C" then
                    for i = 2, #f do crafters[i - 1] = unescapeField(f[i]) end
                else
                    local pIdx = tonumber(f[4]) or 0
                    local cList = {}
                    if f[5] and f[5] ~= "" then
                        for _, pairStr in ipairs(splitChar(f[5], ",")) do
                            local cIdStr, rStr = pairStr:match("^(%d+):(%d+)$")
                            local cId = tonumber(cIdStr)
                            if cId and crafters[cId] then
                                cList[#cList + 1] = { name = crafters[cId], rank = tonumber(rStr) or 0 }
                            end
                        end
                    end
                    recipes[#recipes + 1] = {
                        id = tonumber(f[1]) or 0,
                        itemId = tonumber(f[2]) or 0,
                        name = unescapeField(f[3] or ""),
                        prof = profs[pIdx] or "",
                        crafters = cList,
                    }
                end
            end
        end
        return recipes
    end
    return nil
end

function S.DecodeSectionWire(secName, wireB64Url)
    if not G.Crypto then return nil, "crypto unavailable" end
    local raw = G.Crypto.Base64UrlDecode(wireB64Url)
    if not raw then return nil, "bad base64url" end
    local plain, err = G.Crypto.LZSSDecompress(raw)
    if not plain then return nil, err or "decompress failed" end
    local parsed = S.ParseSection(secName, plain)
    if parsed == nil then return nil, "parse failed" end
    return parsed
end

function S.ParseManifest(manifest)
    if type(manifest) ~= "string" then return nil end
    local parts = splitChar(manifest, ";")
    if parts[1] ~= "HHG1" or #parts ~= (3 + #SECTION_ORDER) then return nil end
    local ts = tonumber(parts[2])
    local keyId = parts[3]
    if not ts or ts <= 0 or type(keyId) ~= "string" or keyId == "" then return nil end
    local hashes = {}
    for i, secName in ipairs(SECTION_ORDER) do
        local k, h = parts[3 + i]:match("^([a-z]+)=([0-9a-f]+)$")
        if k ~= secName or not h or #h ~= 64 then return nil end
        hashes[secName] = h
    end
    return { ts = math.floor(ts), keyId = keyId, hashes = hashes }
end

local function isValidKeyTable(k)
    return type(k) == "table" and type(k.pubMod) == "string" and #k.pubMod > 100
        and type(k.keyId) == "string" and #k.keyId >= 6
end

function S.GetPinnedPublicKey()
    -- 1. Pinned in PublicKey.lua (injected by Hub download or Bridge HTTPS sync)
    if isValidKeyTable(HelpingHandGuild_ServerPublicKey) then
        return HelpingHandGuild_ServerPublicKey
    end
    -- 2. Delivered directly in GuildData.lua by Bridge over HTTPS
    local bridgeP2p = type(HelpingHandGuild_Data) == "table" and HelpingHandGuild_Data.p2p or nil
    if isValidKeyTable(bridgeP2p) then
        local key = { keyId = bridgeP2p.keyId, pubMod = bridgeP2p.pubMod, pubExp = bridgeP2p.pubExp or 65537 }
        if type(HelpingHandGuildDB) == "table" then
            HelpingHandGuildDB.pinnedKey = key
        end
        return key
    end
    -- 3. Scout P2PData.lua delivered by Bridge over HTTPS
    local scoutP2p = type(HelpingHand_SyncedP2P) == "table" and HelpingHand_SyncedP2P or nil
    if isValidKeyTable(scoutP2p) then
        local key = { keyId = scoutP2p.keyId, pubMod = scoutP2p.pubMod, pubExp = scoutP2p.pubExp or 65537 }
        if type(HelpingHandGuildDB) == "table" then
            HelpingHandGuildDB.pinnedKey = key
        end
        return key
    end
    -- 4. Persisted key from a previous Bridge/Hub pin
    if type(HelpingHandGuildDB) == "table" and isValidKeyTable(HelpingHandGuildDB.pinnedKey) then
        return HelpingHandGuildDB.pinnedKey
    end
    return nil
end

local function isCompleteSeedBundle(b)
    if type(b) ~= "table" or type(b.ts) ~= "number" or b.ts <= 0 then return false end
    if type(b.manifest) ~= "string" or b.manifest == "" then return false end
    if type(b.sig) ~= "string" or b.sig == "" then return false end
    if type(b.keyId) ~= "string" or b.keyId == "" then return false end
    if type(b.sections) ~= "table" or type(b.hashes) ~= "table" then return false end
    for _, sec in ipairs(SECTION_ORDER) do
        if type(b.sections[sec]) ~= "string" or type(b.hashes[sec]) ~= "string" then
            return false
        end
    end
    return true
end

-- Returns the newest complete signed bundle we can serve to peers (Bridge GuildData, Scout P2PData, or verified P2P DB)
function S.GetSeedBundle()
    local best = nil
    local candidates = {
        type(HelpingHandGuild_Data) == "table" and HelpingHandGuild_Data.p2p or nil,
        type(HelpingHand_SyncedP2P) == "table" and HelpingHand_SyncedP2P or nil,
        type(HelpingHandGuildDB) == "table" and HelpingHandGuildDB.p2p or nil,
    }
    for _, c in ipairs(candidates) do
        if isCompleteSeedBundle(c) then
            if not best or c.ts > best.ts then
                best = c
            end
        end
    end
    return best
end

-- Returns the newest signed bundle directly written by Bridge/Scout (for proactive advertisement on new sync)
function S.GetBridgeBundle()
    local best = nil
    local candidates = {
        type(HelpingHandGuild_Data) == "table" and HelpingHandGuild_Data.p2p or nil,
        type(HelpingHand_SyncedP2P) == "table" and HelpingHand_SyncedP2P or nil,
    }
    for _, c in ipairs(candidates) do
        if isCompleteSeedBundle(c) then
            if not best or c.ts > best.ts then
                best = c
            end
        end
    end
    return best
end

function S.GetLocalHashes()
    local hashes = {}
    local bridge = S.GetBridgeBundle()
    local p2p = type(HelpingHandGuildDB) == "table" and HelpingHandGuildDB.p2p or nil
    local baseTs = 0
    if bridge and type(bridge.hashes) == "table" then
        baseTs = bridge.ts
        for _, sec in ipairs(SECTION_ORDER) do
            if type(bridge.hashes[sec]) == "string" and type(bridge.sections[sec]) == "string" then
                hashes[sec] = bridge.hashes[sec]
            end
        end
    end
    if type(p2p) == "table" and type(p2p.hashes) == "table" and (tonumber(p2p.ts) or 0) >= baseTs then
        for _, sec in ipairs(SECTION_ORDER) do
            if type(p2p.hashes[sec]) == "string" and type(p2p.sections) == "table" and type(p2p.sections[sec]) == "string" then
                hashes[sec] = p2p.hashes[sec]
            end
        end
    end
    return hashes
end

function S.GetCurrentTimestamp()
    local bridgeTs = (type(HelpingHandGuild_Data) == "table" and tonumber(HelpingHandGuild_Data.updatedAt)) or 0
    local bridgeP2pTs = (type(HelpingHandGuild_Data) == "table" and type(HelpingHandGuild_Data.p2p) == "table" and tonumber(HelpingHandGuild_Data.p2p.ts)) or 0
    local scoutP2pTs = (type(HelpingHand_SyncedP2P) == "table" and tonumber(HelpingHand_SyncedP2P.ts)) or 0
    local dbTs = (type(HelpingHandGuildDB) == "table" and type(HelpingHandGuildDB.p2p) == "table" and tonumber(HelpingHandGuildDB.p2p.ts)) or 0
    return math.max(bridgeTs, bridgeP2pTs, scoutP2pTs, dbTs)
end

local effectiveCache = nil
local effectiveVersion = 0

function S.InvalidateCache()
    effectiveVersion = effectiveVersion + 1
    effectiveCache = nil
end

function S.GetEffectiveData()
    if effectiveCache then return effectiveCache end
    local bridge = type(HelpingHandGuild_Data) == "table" and HelpingHandGuild_Data or {}
    local p2p = type(HelpingHandGuildDB) == "table" and type(HelpingHandGuildDB.p2p) == "table" and HelpingHandGuildDB.p2p or nil
    local bridgeTs = tonumber(bridge.updatedAt) or 0
    local p2pTs = (p2p and tonumber(p2p.ts)) or 0

    if not p2p or p2pTs <= bridgeTs or type(p2p.decoded) ~= "table" then
        effectiveCache = bridge
        return bridge
    end

    local dec = p2p.decoded
    local meta = type(dec.meta) == "table" and dec.meta or nil
    local guildSec = type(dec.guild) == "table" and dec.guild or nil
    local merged = {
        updatedAt = p2pTs,
        guildName = (meta and meta.guildName ~= "" and meta.guildName) or bridge.guildName or "Band of the Helping Hand",
        summary = (meta and meta.summary) or bridge.summary,
        bank = dec.bank or bridge.bank or {},
        recipes = dec.recipes or bridge.recipes or {},
        members = dec.members or bridge.members or {},
        activity = dec.activity or bridge.activity or {},
        frontMessage = (guildSec and guildSec.frontMessage ~= nil) and guildSec.frontMessage or bridge.frontMessage,
        news = (guildSec and guildSec.news) or bridge.news or {},
        -- Keep Bridge's personalized macros if present; fall back to guild-shared P2P macros otherwise
        macros = (type(bridge.macros) == "table" and #bridge.macros > 0) and bridge.macros or ((guildSec and guildSec.macros) or {}),
    }
    effectiveCache = merged
    return merged
end

function S.GetPeerId()
    if type(S.peerIdOverride) == "string" and S.peerIdOverride ~= "" then
        return S.peerIdOverride
    end
    if type(UnitGUID) == "function" then
        local ok, guid = pcall(UnitGUID, "player")
        if ok and type(guid) == "string" and guid ~= "" then
            return guid
        end
    end
    local name = type(UnitName) == "function" and UnitName("player") or "Unknown"
    local realm = type(GetRealmName) == "function" and GetRealmName() or "Realm"
    return tostring(name) .. "-" .. tostring(realm)
end

-- Overridable hooks for deterministic testing
function S.Schedule(delaySec, fn)
    if C_Timer and type(C_Timer.After) == "function" then
        C_Timer.After(delaySec, fn)
    else
        fn()
    end
end

function S.SendRaw(msg)
    local fn = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or SendAddonMessage
    if type(fn) ~= "function" then return false end
    local ok = pcall(fn, PREFIX, msg, "GUILD")
    return ok
end

-- Throttled outbound send queue so large transfers never trigger WoW chat throttling
local sendQueue = {}
local queueDraining = false

local function drainQueue()
    if #sendQueue == 0 then
        queueDraining = false
        return
    end
    queueDraining = true
    local msg = table.remove(sendQueue, 1)
    S.SendRaw(msg)
    if #sendQueue > 0 then
        S.Schedule(SEND_INTERVAL_SEC, drainQueue)
    else
        queueDraining = false
    end
end

local function enqueueMessage(msg)
    if type(msg) ~= "string" or #msg == 0 or #msg > 255 then return end
    sendQueue[#sendQueue + 1] = msg
    if not queueDraining then
        drainQueue()
    end
end

local function enqueueChunked(headerPrefix, payload)
    local total = math.max(1, math.ceil(#payload / CHUNK_PAYLOAD_LEN))
    for i = 1, total do
        local chunk = payload:sub((i - 1) * CHUNK_PAYLOAD_LEN + 1, i * CHUNK_PAYLOAD_LEN)
        enqueueMessage(headerPrefix .. ";" .. i .. ";" .. total .. ";" .. chunk)
    end
end

-- Election & transfer state
local election = nil -- { bestTs, bestPeerId, advertised, requested, token }
local electionSeq = 0
local serving = nil  -- { ts, wantMask = { bool... }, timerToken, sending }
local recentReqTs = {} -- [ts] = clock
local recentWantByTs = {} -- [ts] = { bool... }
local rxManifest = {} -- [ts] = { total, count, chunks = {} }
local pendingManifest = nil -- { ts, keyId, manifest, sig, hashes, needed = { [sec] = true }, receivedCount, totalNeeded, from }
local rxSections = {} -- [ts .. ":" .. secIdx] = { total, count, chunks = {} }

local function nowSec()
    if type(GetTime) == "function" then return GetTime() end
    if type(time) == "function" then return time() end
    return 0
end

local function makeMaskString(bools)
    local t = {}
    for i = 1, #SECTION_ORDER do
        t[i] = bools[i] and "1" or "0"
    end
    return table.concat(t)
end

local function isBetterCandidate(tsA, idA, tsB, idB)
    if tsA ~= tsB then return tsA > tsB end
    return tostring(idA) < tostring(idB)
end

local function notifyUI()
    if type(G.OnSyncUpdate) == "function" then
        pcall(G.OnSyncUpdate)
    end
end

local function beginBroadcastSections(bundle)
    if not serving or serving.ts ~= bundle.ts then return end
    serving.sending = true
    local anySent = false
    for idx, secName in ipairs(SECTION_ORDER) do
        if serving.wantMask[idx] and type(bundle.sections[secName]) == "string" then
            anySent = true
            enqueueChunked("SEC;" .. bundle.ts .. ";" .. idx, bundle.sections[secName])
        end
    end
    if anySent then
        S.statusText = "Seeding verified guild update..."
        notifyUI()
    end
    serving = nil
end

local function finishElection(token)
    if not election or election.token ~= token then return end
    local el = election
    election = nil
    local bundle = S.GetSeedBundle()
    local myId = S.GetPeerId()
    if not bundle then return end
    if el.bestTs ~= bundle.ts or el.bestPeerId ~= myId then
        -- Another peer with higher timestamp or lower ID won the election
        return
    end
    if not el.requested then
        -- Nobody online needed this timestamp
        return
    end

    -- Elected provider! Broadcast signed manifest, collect WANT masks, then stream only needed sections.
    serving = { ts = bundle.ts, wantMask = {}, sending = false }
    local manPayload = bundle.manifest .. "\t" .. bundle.sig
    enqueueChunked("MAN;" .. bundle.ts, manPayload)
    S.statusText = "Elected to seed guild sync"
    notifyUI()

    local capturedTs = bundle.ts
    S.Schedule(WANT_COLLECT_DELAY_SEC, function()
        if serving and serving.ts == capturedTs and not serving.sending then
            beginBroadcastSections(bundle)
        end
    end)
end

function S.JoinElection(requested, forceAdvertise)
    local bundle = S.GetSeedBundle()
    if not bundle then return false end
    local myId = S.GetPeerId()
    local hash16 = type(bundle.contentHash) == "string" and bundle.contentHash:sub(1, 16) or ""

    if not election or bundle.ts > election.bestTs then
        electionSeq = electionSeq + 1
        local token = electionSeq
        election = {
            bestTs = bundle.ts,
            bestPeerId = myId,
            advertised = false,
            requested = requested and true or false,
            token = token,
        }
        S.Schedule(ELECTION_DELAY_SEC, function()
            finishElection(token)
        end)
    else
        if requested then election.requested = true end
        if isBetterCandidate(bundle.ts, myId, election.bestTs, election.bestPeerId) then
            election.bestTs = bundle.ts
            election.bestPeerId = myId
        end
    end

    if (not election.advertised) or forceAdvertise then
        election.advertised = true
        enqueueMessage("ADV;" .. bundle.ts .. ";" .. myId .. ";" .. bundle.keyId .. ";" .. hash16)
    end
    return true
end

function S.IsCurrentTimestampIncomplete(ts)
    if type(HelpingHandGuildDB) ~= "table" or type(HelpingHandGuildDB.p2p) ~= "table" then return false end
    local p2p = HelpingHandGuildDB.p2p
    if tonumber(p2p.ts) ~= ts then return false end
    if type(p2p.sections) ~= "table" then return true end
    for _, sec in ipairs(SECTION_ORDER) do
        if type(p2p.sections[sec]) ~= "string" then
            return true
        end
    end
    return false
end

function S.RequestSync()
    local key = S.GetPinnedPublicKey()
    if not key then
        S.statusText = "No server public key pinned (download Kit from Hub or sync via Bridge)"
        notifyUI()
        return false
    end
    local myTs = S.GetCurrentTimestamp()
    if myTs > 0 and S.IsCurrentTimestampIncomplete(myTs) then
        myTs = myTs - 1
    end
    S.statusText = "Checking guild peers for updates..."
    notifyUI()
    enqueueMessage("HELLO;" .. myTs .. ";" .. key.keyId)
    return true
end

local function ensureDbP2p(ts, keyId, manifest, sig)
    G.Init()
    local existing = type(HelpingHandGuildDB.p2p) == "table" and HelpingHandGuildDB.p2p or nil
    local bridge = S.GetBridgeBundle()

    -- Carry over already-verified section payloads & decoded data from prior p2p or Bridge snapshot
    local prevSections = {}
    local prevHashes = {}
    local prevDecoded = {}
    if bridge and type(bridge.sections) == "table" and type(bridge.hashes) == "table" then
        for _, sec in ipairs(SECTION_ORDER) do
            if type(bridge.sections[sec]) == "string" and type(bridge.hashes[sec]) == "string" then
                prevSections[sec] = bridge.sections[sec]
                prevHashes[sec] = bridge.hashes[sec]
            end
        end
    end
    if existing and type(existing.sections) == "table" and type(existing.hashes) == "table" then
        for _, sec in ipairs(SECTION_ORDER) do
            if type(existing.sections[sec]) == "string" and type(existing.hashes[sec]) == "string" then
                prevSections[sec] = existing.sections[sec]
                prevHashes[sec] = existing.hashes[sec]
            end
        end
        if type(existing.decoded) == "table" then
            for _, sec in ipairs(SECTION_ORDER) do
                if existing.decoded[sec] ~= nil then
                    prevDecoded[sec] = existing.decoded[sec]
                end
            end
        end
    end

    local newP2p = {
        ver = 1,
        ts = ts,
        keyId = keyId,
        manifest = manifest,
        sig = sig,
        hashes = {},
        sections = {},
        decoded = {},
    }
    HelpingHandGuildDB.p2p = newP2p
    return newP2p, prevSections, prevHashes, prevDecoded
end

local function handleVerifiedManifest(ts, manifest, sig, parsed, sender)
    local localHashes = S.GetLocalHashes()
    local needed = {}
    local maskBools = {}
    local needCount = 0

    for idx, sec in ipairs(SECTION_ORDER) do
        if localHashes[sec] ~= parsed.hashes[sec] then
            needed[sec] = true
            maskBools[idx] = true
            needCount = needCount + 1
        else
            maskBools[idx] = false
        end
    end

    -- Pre-populate unchanged sections right away from local verified cache
    local dbP2p, prevSections, prevHashes, prevDecoded = ensureDbP2p(ts, parsed.keyId, manifest, sig)
    for _, sec in ipairs(SECTION_ORDER) do
        if not needed[sec] and prevHashes[sec] == parsed.hashes[sec] and type(prevSections[sec]) == "string" then
            dbP2p.hashes[sec] = prevHashes[sec]
            dbP2p.sections[sec] = prevSections[sec]
            if prevDecoded[sec] ~= nil then
                dbP2p.decoded[sec] = prevDecoded[sec]
            else
                local dec = S.DecodeSectionWire(sec, prevSections[sec])
                if dec ~= nil then dbP2p.decoded[sec] = dec end
            end
        end
    end

    if needCount == 0 then
        pendingManifest = nil
        S.InvalidateCache()
        G.RebuildIndex()
        S.statusText = "Synced (up to date · Key " .. parsed.keyId .. ")"
        notifyUI()
        return
    end

    pendingManifest = {
        ts = ts,
        keyId = parsed.keyId,
        manifest = manifest,
        sig = sig,
        hashes = parsed.hashes,
        needed = needed,
        receivedCount = 0,
        totalNeeded = needCount,
        from = sender or "guild peer",
    }

    -- Deduplicate WANT if another peer already requested a superset of our needed sections
    local covered = true
    local seenWant = recentWantByTs[ts]
    if not seenWant then
        covered = false
    else
        for idx = 1, #SECTION_ORDER do
            if maskBools[idx] and not seenWant[idx] then
                covered = false
                break
            end
        end
    end
    if not covered then
        local maskStr = makeMaskString(maskBools)
        recentWantByTs[ts] = recentWantByTs[ts] or {}
        for idx = 1, #SECTION_ORDER do
            if maskBools[idx] then recentWantByTs[ts][idx] = true end
        end
        enqueueMessage("WANT;" .. ts .. ";" .. maskStr)
    end
    S.statusText = "Receiving " .. needCount .. " updated section(s)..."
    notifyUI()
end

local function handleSectionComplete(ts, secIdx, wire)
    if not pendingManifest or pendingManifest.ts ~= ts then return end
    local secName = SECTION_ORDER[secIdx]
    if not secName or not pendingManifest.needed[secName] then return end

    -- Verify section hash against signature-verified manifest!
    local expectedHash = pendingManifest.hashes[secName]
    local actualHash = G.Crypto.SHA256Hex(wire)
    if actualHash ~= expectedHash then
        S.statusText = "Rejected corrupted P2P section (" .. secName .. ")"
        notifyUI()
        return
    end

    local decoded = S.DecodeSectionWire(secName, wire)
    if decoded == nil then
        S.statusText = "Failed to decode P2P section (" .. secName .. ")"
        notifyUI()
        return
    end

    G.Init()
    local dbP2p = HelpingHandGuildDB.p2p
    if type(dbP2p) ~= "table" or dbP2p.ts ~= ts then return end
    dbP2p.hashes[secName] = actualHash
    dbP2p.sections[secName] = wire
    dbP2p.decoded[secName] = decoded
    pendingManifest.needed[secName] = nil
    pendingManifest.receivedCount = pendingManifest.receivedCount + 1

    S.InvalidateCache()
    G.RebuildIndex()

    if pendingManifest.receivedCount >= pendingManifest.totalNeeded then
        local peerName = G.ShortName(pendingManifest.from)
        local keyId = pendingManifest.keyId
        pendingManifest = nil
        S.statusText = "Synced via " .. (peerName ~= "" and peerName or "guild") .. " · Key " .. keyId
    else
        S.statusText = "Receiving guild sync (" .. pendingManifest.receivedCount .. "/" .. pendingManifest.totalNeeded .. ")..."
    end
    notifyUI()
end

function S.OnAddonMessage(prefix, msg, channel, sender)
    if prefix ~= PREFIX or channel ~= "GUILD" or type(msg) ~= "string" then return end
    local parts = splitChar(msg, ";")
    local cmd = parts[1]

    if cmd == "HELLO" then
        local theirTs = tonumber(parts[2]) or 0
        local theirKeyId = parts[3] or ""
        local bundle = S.GetSeedBundle()
        if bundle and bundle.ts > theirTs and (theirKeyId == "" or theirKeyId == bundle.keyId) then
            S.JoinElection(true, false)
        end
        return
    end

    if cmd == "ADV" then
        local advTs = tonumber(parts[2]) or 0
        local advPeerId = parts[3] or ""
        local advKeyId = parts[4] or ""
        if advTs <= 0 or advPeerId == "" then return end

        local myBundle = S.GetSeedBundle()
        if myBundle and myBundle.keyId == advKeyId and myBundle.ts >= advTs then
            -- Participate in election if we have same or newer data
            if election then
                if isBetterCandidate(advTs, advPeerId, election.bestTs, election.bestPeerId) then
                    election.bestTs = advTs
                    election.bestPeerId = advPeerId
                end
                if not election.advertised then
                    S.JoinElection(election.requested, false)
                end
            elseif advPeerId ~= S.GetPeerId() then
                S.JoinElection(false, false)
                if election and isBetterCandidate(advTs, advPeerId, election.bestTs, election.bestPeerId) then
                    election.bestTs = advTs
                    election.bestPeerId = advPeerId
                end
            end
        end

        -- If we need newer data (and key matches our pinned server public key), send REQ
        local pinned = S.GetPinnedPublicKey()
        if pinned and pinned.keyId == advKeyId then
            local myTs = S.GetCurrentTimestamp()
            local incomplete = (pendingManifest and pendingManifest.ts == advTs) or S.IsCurrentTimestampIncomplete(advTs)
            if advTs > myTs or incomplete then
                local now = nowSec()
                if (now - (recentReqTs[advTs] or -999)) > 4 then
                    recentReqTs[advTs] = now
                    enqueueMessage("REQ;" .. advTs)
                end
            end
        end
        return
    end

    if cmd == "REQ" then
        local reqTs = tonumber(parts[2]) or 0
        if reqTs <= 0 then return end
        recentReqTs[reqTs] = nowSec()
        if election and election.bestTs >= reqTs then
            election.requested = true
        else
            local bundle = S.GetSeedBundle()
            if bundle and bundle.ts >= reqTs then
                S.JoinElection(true, false)
            end
        end
        return
    end

    if cmd == "MAN" then
        local tsStr, idxStr, totalStr, chunk = msg:match("^MAN;(%d+);(%d+);(%d+);(.*)$")
        local ts = tonumber(tsStr) or 0
        local idx = tonumber(idxStr) or 0
        local total = tonumber(totalStr) or 0
        chunk = chunk or ""
        if ts <= 0 or idx < 1 or total < 1 or idx > total or total > 16 then return end

        local pinned = S.GetPinnedPublicKey()
        if not pinned then return end
        local myTs = S.GetCurrentTimestamp()
        if ts < myTs then return end
        if ts == myTs and not (pendingManifest and pendingManifest.ts == ts) and not S.IsCurrentTimestampIncomplete(ts) then return end

        local buf = rxManifest[ts]
        if not buf or buf.total ~= total then
            buf = { total = total, count = 0, chunks = {} }
            rxManifest[ts] = buf
        end
        if not buf.chunks[idx] then
            buf.chunks[idx] = chunk
            buf.count = buf.count + 1
        end
        if buf.count < buf.total then return end

        local combined = table.concat(buf.chunks)
        rxManifest[ts] = nil
        local tabIdx = combined:find("\t", 1, true)
        if not tabIdx then return end
        local manifest = combined:sub(1, tabIdx - 1)
        local sig = combined:sub(tabIdx + 1)

        local parsed = S.ParseManifest(manifest)
        if not parsed or parsed.ts ~= ts or parsed.keyId ~= pinned.keyId then
            return
        end

        if not (G.Crypto and G.Crypto.VerifyRSASHA256(manifest, sig, pinned.pubMod, pinned.pubExp)) then
            S.statusText = "Rejected invalid P2P signature"
            notifyUI()
            return
        end

        handleVerifiedManifest(ts, manifest, sig, parsed, sender)
        return
    end

    if cmd == "WANT" then
        local ts = tonumber(parts[2]) or 0
        local mask = parts[3] or ""
        if ts <= 0 or #mask ~= #SECTION_ORDER then return end
        recentWantByTs[ts] = recentWantByTs[ts] or {}
        for i = 1, #SECTION_ORDER do
            if mask:sub(i, i) == "1" then
                recentWantByTs[ts][i] = true
                if serving and serving.ts == ts then
                    serving.wantMask[i] = true
                end
            end
        end
        return
    end

    if cmd == "SEC" then
        local tsStr, secIdxStr, idxStr, totalStr, chunk = msg:match("^SEC;(%d+);(%d+);(%d+);(%d+);(.*)$")
        local ts = tonumber(tsStr) or 0
        local secIdx = tonumber(secIdxStr) or 0
        local idx = tonumber(idxStr) or 0
        local total = tonumber(totalStr) or 0
        chunk = chunk or ""
        if ts <= 0 or secIdx < 1 or secIdx > #SECTION_ORDER or idx < 1 or total < 1 or idx > total or total > 600 then
            return
        end
        if not pendingManifest or pendingManifest.ts ~= ts then return end
        local secName = SECTION_ORDER[secIdx]
        if not pendingManifest.needed[secName] then return end

        local key = ts .. ":" .. secIdx
        local buf = rxSections[key]
        if not buf or buf.total ~= total then
            buf = { total = total, count = 0, chunks = {} }
            rxSections[key] = buf
        end
        if not buf.chunks[idx] then
            buf.chunks[idx] = chunk
            buf.count = buf.count + 1
        end
        if buf.count < buf.total then return end

        local wire = table.concat(buf.chunks)
        rxSections[key] = nil
        handleSectionComplete(ts, secIdx, wire)
    end
end

function S.OnLogin()
    G.Init()
    local reg = (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) or RegisterAddonMessagePrefix
    if type(reg) == "function" then
        pcall(reg, PREFIX)
    end

    -- Pin key from Bridge if available
    S.GetPinnedPublicKey()

    local bridge = S.GetBridgeBundle()
    local lastAdv = tonumber(HelpingHandGuildDB.lastAdvertisedTs) or 0
    if bridge and bridge.ts > lastAdv then
        HelpingHandGuildDB.lastAdvertisedTs = bridge.ts
        S.Schedule(2.5, function()
            S.JoinElection(false, true)
        end)
    else
        S.Schedule(4.5, function()
            S.RequestSync()
        end)
    end
end

local syncFrame = CreateFrame and CreateFrame("Frame")
if syncFrame then
    pcall(syncFrame.RegisterEvent, syncFrame, "PLAYER_LOGIN")
    pcall(syncFrame.RegisterEvent, syncFrame, "CHAT_MSG_ADDON")
    syncFrame:SetScript("OnEvent", function(_, event, a1, a2, a3, a4)
        if event == "PLAYER_LOGIN" then
            S.OnLogin()
        elseif event == "CHAT_MSG_ADDON" then
            S.OnAddonMessage(a1, a2, a3, a4)
        end
    end)
end
