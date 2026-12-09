local G = HelpingHandGuild
local C = {}
G.Crypto = C

local floor = math.floor
local byte = string.byte
local char = string.char
local sub = string.sub
local concat = table.concat
local rep = string.rep

-- 32-bit bitwise ops: use WoW's C `bit` library when present, pure Lua 5.1 arithmetic fallback otherwise.
local band, bor, bxor, bnot, rshift, lshift

if type(bit) == "table" and bit.band and bit.bor and bit.bxor and bit.bnot and bit.rshift and bit.lshift then
    local _band, _bor, _bxor, _bnot, _rshift, _lshift = bit.band, bit.bor, bit.bxor, bit.bnot, bit.rshift, bit.lshift
    band = function(a, b) return _band(a, b) % 4294967296 end
    bor = function(a, b) return _bor(a, b) % 4294967296 end
    bxor = function(a, b) return _bxor(a, b) % 4294967296 end
    bnot = function(a) return _bnot(a) % 4294967296 end
    rshift = function(a, n) return _rshift(a, n) % 4294967296 end
    lshift = function(a, n) return _lshift(a, n) % 4294967296 end
else
    -- 256-entry lookup table makes pure-Lua bytewise ops fast and 100% Lua 5.1/5.5 compatible
    local xorByte = {}
    local andByte = {}
    for a = 0, 255 do
        local xRow, aRow = {}, {}
        for b = 0, 255 do
            local x, n, pa, pb, p = 0, 0, a, b, 1
            for _ = 1, 8 do
                local ba = pa % 2
                local bb = pb % 2
                if ba ~= bb then x = x + p end
                if ba == 1 and bb == 1 then n = n + p end
                pa = floor(pa / 2)
                pb = floor(pb / 2)
                p = p * 2
            end
            xRow[b] = x
            aRow[b] = n
        end
        xorByte[a] = xRow
        andByte[a] = aRow
    end
    band = function(a, b)
        a = a % 4294967296
        b = b % 4294967296
        local a0, b0 = a % 256, b % 256
        a, b = floor(a / 256), floor(b / 256)
        local a1, b1 = a % 256, b % 256
        a, b = floor(a / 256), floor(b / 256)
        local a2, b2 = a % 256, b % 256
        local a3, b3 = floor(a / 256), floor(b / 256)
        return andByte[a0][b0]
            + andByte[a1][b1] * 256
            + andByte[a2][b2] * 65536
            + andByte[a3][b3] * 16777216
    end
    bxor = function(a, b)
        a = a % 4294967296
        b = b % 4294967296
        local a0, b0 = a % 256, b % 256
        a, b = floor(a / 256), floor(b / 256)
        local a1, b1 = a % 256, b % 256
        a, b = floor(a / 256), floor(b / 256)
        local a2, b2 = a % 256, b % 256
        local a3, b3 = floor(a / 256), floor(b / 256)
        return xorByte[a0][b0]
            + xorByte[a1][b1] * 256
            + xorByte[a2][b2] * 65536
            + xorByte[a3][b3] * 16777216
    end
    bor = function(a, b)
        a = a % 4294967296
        b = b % 4294967296
        return a + b - band(a, b)
    end
    bnot = function(a)
        return 4294967295 - (a % 4294967296)
    end
    local POW2 = {}
    for i = 0, 32 do POW2[i] = 2 ^ i end
    rshift = function(a, n)
        return floor((a % 4294967296) / POW2[n])
    end
    lshift = function(a, n)
        return ((a % 4294967296) * POW2[n]) % 4294967296
    end
end

local function rrotate(x, n)
    return bor(rshift(x, n), lshift(x, 32 - n))
end

-- FIPS 180-4 SHA-256
local SHA256_K = {
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

local function u32ToBytes(v)
    v = v % 4294967296
    local b4 = v % 256; v = floor(v / 256)
    local b3 = v % 256; v = floor(v / 256)
    local b2 = v % 256; v = floor(v / 256)
    local b1 = v % 256
    return char(b1, b2, b3, b4)
end

function C.SHA256Raw(msg)
    msg = tostring(msg or "")
    local msgLen = #msg
    local bitLen = msgLen * 8
    local padLen = (55 - (msgLen % 64)) % 64
    local hiBits = floor(bitLen / 4294967296)
    local loBits = bitLen % 4294967296
    local padded = msg .. "\128" .. rep("\0", padLen) .. u32ToBytes(hiBits) .. u32ToBytes(loBits)

    local h0, h1, h2, h3 = 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
    local h4, h5, h6, h7 = 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
    local w = {}

    for chunk = 1, #padded, 64 do
        for i = 0, 15 do
            local b1, b2, b3, b4 = byte(padded, chunk + i * 4, chunk + i * 4 + 3)
            w[i + 1] = b1 * 16777216 + b2 * 65536 + b3 * 256 + b4
        end
        for i = 17, 64 do
            local w15 = w[i - 15]
            local w2 = w[i - 2]
            local s0 = bxor(bxor(rrotate(w15, 7), rrotate(w15, 18)), rshift(w15, 3))
            local s1 = bxor(bxor(rrotate(w2, 17), rrotate(w2, 19)), rshift(w2, 10))
            w[i] = (w[i - 16] + s0 + w[i - 7] + s1) % 4294967296
        end

        local a, b, c, d, e, f, g, h = h0, h1, h2, h3, h4, h5, h6, h7
        for i = 1, 64 do
            local S1 = bxor(bxor(rrotate(e, 6), rrotate(e, 11)), rrotate(e, 25))
            local ch = bxor(band(e, f), band(bnot(e), g))
            local t1 = (h + S1 + ch + SHA256_K[i] + w[i]) % 4294967296
            local S0 = bxor(bxor(rrotate(a, 2), rrotate(a, 13)), rrotate(a, 22))
            local maj = bxor(bxor(band(a, b), band(a, c)), band(b, c))
            local t2 = (S0 + maj) % 4294967296

            h = g; g = f; f = e
            e = (d + t1) % 4294967296
            d = c; c = b; b = a
            a = (t1 + t2) % 4294967296
        end

        h0 = (h0 + a) % 4294967296
        h1 = (h1 + b) % 4294967296
        h2 = (h2 + c) % 4294967296
        h3 = (h3 + d) % 4294967296
        h4 = (h4 + e) % 4294967296
        h5 = (h5 + f) % 4294967296
        h6 = (h6 + g) % 4294967296
        h7 = (h7 + h) % 4294967296
    end

    return u32ToBytes(h0) .. u32ToBytes(h1) .. u32ToBytes(h2) .. u32ToBytes(h3)
        .. u32ToBytes(h4) .. u32ToBytes(h5) .. u32ToBytes(h6) .. u32ToBytes(h7)
end

local HEX_CHARS = "0123456789abcdef"
function C.BytesToHex(raw)
    local out = {}
    for i = 1, #raw do
        local v = byte(raw, i)
        local hi = floor(v / 16) + 1
        local lo = (v % 16) + 1
        out[i] = sub(HEX_CHARS, hi, hi) .. sub(HEX_CHARS, lo, lo)
    end
    return concat(out)
end

function C.SHA256Hex(msg)
    return C.BytesToHex(C.SHA256Raw(msg))
end

-- Strict Base64url decoder (RFC 4648 Section 5, optional '=' padding)
local B64_MAP = {}
do
    local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
    for i = 1, #alphabet do
        B64_MAP[byte(alphabet, i)] = i - 1
    end
end

function C.Base64UrlDecode(str)
    if type(str) ~= "string" then return nil end
    local clean = str:gsub("=+$", "")
    local len = #clean
    local rem = len % 4
    if rem == 1 then return nil end
    local out = {}
    local o = 0
    local i = 1
    while i + 3 <= len do
        local v1 = B64_MAP[byte(clean, i)]
        local v2 = B64_MAP[byte(clean, i + 1)]
        local v3 = B64_MAP[byte(clean, i + 2)]
        local v4 = B64_MAP[byte(clean, i + 3)]
        if not (v1 and v2 and v3 and v4) then return nil end
        local n = v1 * 262144 + v2 * 4096 + v3 * 64 + v4
        o = o + 1
        out[o] = char(floor(n / 65536), floor(n / 256) % 256, n % 256)
        i = i + 4
    end
    if rem == 2 then
        local v1 = B64_MAP[byte(clean, i)]
        local v2 = B64_MAP[byte(clean, i + 1)]
        if not (v1 and v2) then return nil end
        local n = v1 * 64 + v2
        o = o + 1
        out[o] = char(floor(n / 16))
    elseif rem == 3 then
        local v1 = B64_MAP[byte(clean, i)]
        local v2 = B64_MAP[byte(clean, i + 1)]
        local v3 = B64_MAP[byte(clean, i + 2)]
        if not (v1 and v2 and v3) then return nil end
        local n = v1 * 4096 + v2 * 64 + v3
        o = o + 1
        out[o] = char(floor(n / 1024), floor(n / 4) % 256)
    end
    return concat(out)
end

-- Pure LZSS decompressor matching src/server/addonP2p.mjs
local MAX_LZSS_OUT = 512 * 1024

function C.LZSSDecompress(raw)
    if type(raw) ~= "string" or #raw < 1 then return nil, "empty" end
    local mode = byte(raw, 1)
    if mode == 0x52 then
        return sub(raw, 2)
    end
    if mode ~= 0x4C or #raw < 5 then
        return nil, "bad header"
    end
    local b1, b2, b3, b4 = byte(raw, 2, 5)
    local origLen = b1 + b2 * 256 + b3 * 65536 + b4 * 16777216
    if origLen > MAX_LZSS_OUT then
        return nil, "too large"
    end
    local out = {}
    local outLen = 0
    local pos = 6
    local rawLen = #raw

    while outLen < origLen and pos <= rawLen do
        local flags = byte(raw, pos)
        pos = pos + 1
        local bitMask = 1
        for _ = 1, 8 do
            if outLen >= origLen or pos > rawLen then break end
            if floor(flags / bitMask) % 2 == 0 then
                outLen = outLen + 1
                out[outLen] = byte(raw, pos)
                pos = pos + 1
            else
                if pos + 1 > rawLen then return nil, "truncated match" end
                local m1, m2 = byte(raw, pos, pos + 1)
                pos = pos + 2
                local dist = m1 + floor(m2 / 16) * 256 + 1
                local mlen = (m2 % 16) + 3
                if dist > outLen then return nil, "bad distance" end
                for _ = 1, mlen do
                    if outLen >= origLen then break end
                    outLen = outLen + 1
                    out[outLen] = out[outLen - dist]
                end
            end
            bitMask = bitMask * 2
        end
    end

    if outLen ~= origLen then
        return nil, "length mismatch"
    end
    local parts = {}
    local pIdx = 0
    local i = 1
    while i <= outLen do
        local chunkEnd = i + 4095
        if chunkEnd > outLen then chunkEnd = outLen end
        local tmp = {}
        local t = 0
        for j = i, chunkEnd do
            t = t + 1
            tmp[t] = char(out[j])
        end
        pIdx = pIdx + 1
        parts[pIdx] = concat(tmp)
        i = chunkEnd + 1
    end
    return concat(parts)
end

-- RSA-2048 (e = 65537) PKCS#1 v1.5 + SHA-256 verifier using CIOS Montgomery multiplication in base 2^16
local RSA_BYTES = 256
local RSA_LIMBS = 128
local BASE = 65536
local SHA256_DIGESTINFO_PREFIX = char(
    0x30, 0x31, 0x30, 0x0d, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01,
    0x65, 0x03, 0x04, 0x02, 0x01, 0x05, 0x00, 0x04, 0x20
)
local PKCS1_PAD_PREFIX = "\0\1" .. rep("\255", 202) .. "\0" .. SHA256_DIGESTINFO_PREFIX

local function bytesToLimbs(s)
    local limbs = {}
    local idx = 1
    for i = #s, 1, -2 do
        local lo = byte(s, i)
        local hi = byte(s, i - 1)
        limbs[idx] = hi * 256 + lo
        idx = idx + 1
    end
    return limbs
end

local function limbsToBytes(limbs)
    local parts = {}
    local p = 0
    for i = RSA_LIMBS, 1, -1 do
        local v = limbs[i] or 0
        p = p + 1
        parts[p] = char(floor(v / 256), v % 256)
    end
    return concat(parts)
end

local function cmpLimbs(a, b)
    for i = RSA_LIMBS, 1, -1 do
        if a[i] ~= b[i] then
            return a[i] > b[i] and 1 or -1
        end
    end
    return 0
end

local function subInPlace(a, b)
    local borrow = 0
    for i = 1, RSA_LIMBS do
        local diff = a[i] - b[i] - borrow
        if diff < 0 then
            a[i] = diff + BASE
            borrow = 1
        else
            a[i] = diff
            borrow = 0
        end
    end
end

local function isZeroLimbs(a)
    for i = 1, RSA_LIMBS do
        if a[i] ~= 0 then return false end
    end
    return true
end

local function computeN0Inv(n0)
    -- Compute -n0^(-1) mod 65536 using Newton's method (requires odd n0)
    local x = 1
    for _ = 1, 4 do
        local nx = (n0 * x) % BASE
        x = (x * ((2 - nx) % BASE)) % BASE
    end
    return (BASE - x) % BASE
end

local montCache = {}

local function getMontParams(modB64Url)
    local cached = montCache[modB64Url]
    if cached ~= nil then return cached or nil end

    local modBytes = C.Base64UrlDecode(modB64Url)
    if not modBytes or #modBytes ~= RSA_BYTES then
        montCache[modB64Url] = false
        return nil
    end
    -- Require high bit set (true 2048-bit modulus) and odd modulus
    if byte(modBytes, 1) < 128 or (byte(modBytes, RSA_BYTES) % 2) == 0 then
        montCache[modB64Url] = false
        return nil
    end

    local N = bytesToLimbs(modBytes)
    local n0inv = computeN0Inv(N[1])

    -- Compute R mod N = 2^2048 - N, then double 2048 times mod N to get R^2 mod N
    local r = {}
    local borrow = 0
    for i = 1, RSA_LIMBS do
        local diff = -N[i] - borrow
        if diff < 0 then
            r[i] = diff + BASE
            borrow = 1
        else
            r[i] = diff
            borrow = 0
        end
    end
    for _ = 1, 2048 do
        local carry = 0
        for j = 1, RSA_LIMBS do
            local v = r[j] * 2 + carry
            if v >= BASE then
                r[j] = v - BASE
                carry = 1
            else
                r[j] = v
                carry = 0
            end
        end
        if carry == 1 or cmpLimbs(r, N) >= 0 then
            subInPlace(r, N)
        end
    end

    local one = {}
    one[1] = 1
    for i = 2, RSA_LIMBS do one[i] = 0 end

    local params = { N = N, n0inv = n0inv, R2 = r, ONE = one, keyId = sub(C.SHA256Hex(modBytes), 1, 8) }
    montCache[modB64Url] = params
    return params
end

local function montMul(a, b, N, n0inv)
    local t = {}
    for i = 1, RSA_LIMBS + 2 do t[i] = 0 end

    for i = 1, RSA_LIMBS do
        local ai = a[i]
        local carry = 0
        for j = 1, RSA_LIMBS do
            local v = t[j] + ai * b[j] + carry
            t[j] = v % BASE
            carry = floor(v / BASE)
        end
        local vTop = t[RSA_LIMBS + 1] + carry
        t[RSA_LIMBS + 1] = vTop % BASE
        t[RSA_LIMBS + 2] = t[RSA_LIMBS + 2] + floor(vTop / BASE)

        local m = (t[1] * n0inv) % BASE
        local v0 = t[1] + m * N[1]
        carry = floor(v0 / BASE)
        for j = 2, RSA_LIMBS do
            local vj = t[j] + m * N[j] + carry
            t[j - 1] = vj % BASE
            carry = floor(vj / BASE)
        end
        local vk = t[RSA_LIMBS + 1] + carry
        t[RSA_LIMBS] = vk % BASE
        t[RSA_LIMBS + 1] = t[RSA_LIMBS + 2] + floor(vk / BASE)
        t[RSA_LIMBS + 2] = 0
    end

    if t[RSA_LIMBS + 1] > 0 or cmpLimbs(t, N) >= 0 then
        subInPlace(t, N)
    end
    t[RSA_LIMBS + 1] = nil
    t[RSA_LIMBS + 2] = nil
    return t
end

function C.KeyIdFromModulus(modB64Url)
    local params = getMontParams(modB64Url)
    return params and params.keyId or nil
end

function C.VerifyRSASHA256(message, sigB64Url, modB64Url, exp)
    if type(message) ~= "string" or type(sigB64Url) ~= "string" or type(modB64Url) ~= "string" then
        return false
    end
    if exp ~= nil and exp ~= 65537 then
        return false
    end
    local params = getMontParams(modB64Url)
    if not params then return false end

    local sigBytes = C.Base64UrlDecode(sigB64Url)
    if not sigBytes or #sigBytes ~= RSA_BYTES then return false end

    local sig = bytesToLimbs(sigBytes)
    if isZeroLimbs(sig) or cmpLimbs(sig, params.N) >= 0 then return false end

    local N, n0inv = params.N, params.n0inv
    local x = montMul(sig, params.R2, N, n0inv)
    local y = x
    for _ = 1, 16 do
        y = montMul(y, y, N, n0inv)
    end
    y = montMul(y, x, N, n0inv)
    local em = montMul(y, params.ONE, N, n0inv)

    local emBytes = limbsToBytes(em)
    local expected = PKCS1_PAD_PREFIX .. C.SHA256Raw(message)
    return emBytes == expected
end
