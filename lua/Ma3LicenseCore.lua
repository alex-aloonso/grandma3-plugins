--[[
  Ma3LicenseCore 0.1.0 - nucleo de licencias de MA3 PROTECT (Lua 5.5, sin dependencias)
  Firma: Alex Alonso Del Hoyo

  Contenido:
    - SHA-256 (cadenas cortas)
    - base64url
    - Verificacion RSA-2048 PKCS#1 v1.5 con SHA-256 (aritmetica de Montgomery, exponente 65537)
    - Identidad USB canonica v1 y su validacion
    - Token firmado MA3L1: lectura, verificacion y reglas de uso sin conexion

  Token:  base64url(payload) "." base64url(firma RSA-SHA256 sobre los bytes exactos del payload)
  Payload (UTF-8, lineas "clave=valor" separadas por \n, la primera es "MA3L1"):
    kid lid st prod feat nbf exp iat rck max usb nonce
]]

local L = {}

---------------------------------------------------------------------------
-- SHA-256
---------------------------------------------------------------------------
local K256 = {
  0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
  0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
  0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
  0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
  0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
  0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
  0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
  0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2,
}

local function rrot(x, n) return ((x >> n) | (x << (32 - n))) & 0xffffffff end

local function sha256hex(msg)
  local len = #msg
  msg = msg .. "\128" .. string.rep("\0", (55 - len) % 64) .. string.pack(">I8", len * 8)
  local h0, h1, h2, h3 = 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
  local h4, h5, h6, h7 = 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
  local fmt = ">I4I4I4I4I4I4I4I4I4I4I4I4I4I4I4I4"
  for pos = 1, #msg, 64 do
    local w = { string.unpack(fmt, msg, pos) }
    for i = 17, 64 do
      local a, b = w[i - 15], w[i - 2]
      local s0 = rrot(a, 7) ~ rrot(a, 18) ~ (a >> 3)
      local s1 = rrot(b, 17) ~ rrot(b, 19) ~ (b >> 10)
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff
    end
    local a, b, c, d, e, f, g, h = h0, h1, h2, h3, h4, h5, h6, h7
    for i = 1, 64 do
      local S1 = rrot(e, 6) ~ rrot(e, 11) ~ rrot(e, 25)
      local ch = (e & f) ~ ((~e & 0xffffffff) & g)
      local t1 = (h + S1 + ch + K256[i] + w[i]) & 0xffffffff
      local S0 = rrot(a, 2) ~ rrot(a, 13) ~ rrot(a, 22)
      local maj = (a & b) ~ (a & c) ~ (b & c)
      local t2 = (S0 + maj) & 0xffffffff
      h, g, f, e = g, f, e, (d + t1) & 0xffffffff
      d, c, b, a = c, b, a, (t1 + t2) & 0xffffffff
    end
    h0 = (h0 + a) & 0xffffffff; h1 = (h1 + b) & 0xffffffff
    h2 = (h2 + c) & 0xffffffff; h3 = (h3 + d) & 0xffffffff
    h4 = (h4 + e) & 0xffffffff; h5 = (h5 + f) & 0xffffffff
    h6 = (h6 + g) & 0xffffffff; h7 = (h7 + h) & 0xffffffff
  end
  return string.format("%08x%08x%08x%08x%08x%08x%08x%08x", h0, h1, h2, h3, h4, h5, h6, h7)
end
L.sha256hex = sha256hex

local function hexToBytes(hex)
  return (hex:gsub("%x%x", function(h) return string.char(tonumber(h, 16)) end))
end
L.hexToBytes = hexToBytes

---------------------------------------------------------------------------
-- base64url
---------------------------------------------------------------------------
local B64 = {}
do
  local alpha = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
  for i = 1, #alpha do B64[alpha:byte(i)] = i - 1 end
  B64[("+"):byte()] = 62; B64[("/"):byte()] = 63           -- tolerar base64 normal
end

function L.b64urlDecode(s)
  if type(s) ~= "string" then return nil end
  s = s:gsub("=+$", "")
  if #s % 4 == 1 then return nil end
  local out, acc, bits = {}, 0, 0
  for i = 1, #s do
    local v = B64[s:byte(i)]
    if v == nil then return nil end
    acc = (acc << 6) | v; bits = bits + 6
    if bits >= 8 then
      bits = bits - 8
      out[#out + 1] = string.char((acc >> bits) & 0xff)
      acc = acc & ((1 << bits) - 1)
    end
  end
  return table.concat(out)
end

---------------------------------------------------------------------------
-- RSA PKCS#1 v1.5 / SHA-256: verificacion con Montgomery (limbs de 24 bits)
---------------------------------------------------------------------------
local BITS = 24
local MASK = (1 << BITS) - 1

local function fromBytes(s, n)               -- big-endian -> limbs little-endian (n limbs)
  local limbs, acc, accBits = {}, 0, 0
  for i = #s, 1, -1 do
    acc = acc | (s:byte(i) << accBits); accBits = accBits + 8
    if accBits >= BITS then
      limbs[#limbs + 1] = acc & MASK; acc = acc >> BITS; accBits = accBits - BITS
    end
  end
  if accBits > 0 or #limbs == 0 then limbs[#limbs + 1] = acc end
  for i = #limbs + 1, n do limbs[i] = 0 end
  for i = n + 1, #limbs do if limbs[i] ~= 0 then return nil end limbs[i] = nil end
  return limbs
end

local function toBytes(limbs, n, k)          -- limbs -> k bytes big-endian
  local bytes, acc, accBits = {}, 0, 0
  for i = 1, n do
    acc = acc | (limbs[i] << accBits); accBits = accBits + BITS
    while accBits >= 8 do
      bytes[#bytes + 1] = acc & 0xff; acc = acc >> 8; accBits = accBits - 8
    end
  end
  while #bytes < k do bytes[#bytes + 1] = 0 end
  local t = {}
  for i = k, 1, -1 do t[#t + 1] = string.char(bytes[i] or 0) end
  return table.concat(t)
end

local function cmp(a, b, n)
  for i = n, 1, -1 do
    if a[i] ~= b[i] then return a[i] < b[i] and -1 or 1 end
  end
  return 0
end

local function subInPlace(a, b, n)           -- a = a - b (mod 2^(24n))
  local borrow = 0
  for i = 1, n do
    local v = a[i] - b[i] - borrow
    if v < 0 then v = v + (1 << BITS); borrow = 1 else borrow = 0 end
    a[i] = v
  end
end

local function montCtx(nBytes, r2hex)
  local n = (#nBytes * 8 + BITS - 1) // BITS
  local N = fromBytes(nBytes, n)
  if not N or N[1] % 2 == 0 then return nil end
  local x = N[1]
  for _ = 1, 5 do x = (x * (2 - N[1] * x)) & MASK end
  local ninv = (-x) & MASK
  assert(((N[1] * ninv) + 1) & MASK == 0, "ninv incorrecto")
  local ctx = { n = n, N = N, ninv = ninv, k = #nBytes }
  if r2hex and r2hex ~= "" then
    ctx.R2 = fromBytes(hexToBytes(r2hex), n)
  else                                           -- R^2 mod N por duplicaciones (lento: ~0,1-1 s)
    local v = {}
    for i = 1, n do v[i] = 0 end
    v[1] = 1
    for _ = 1, 2 * BITS * n do
      local carry = 0
      for j = 1, n do
        local t = (v[j] << 1) | carry
        v[j] = t & MASK; carry = t >> BITS
      end
      if carry == 1 or cmp(v, N, n) >= 0 then subInPlace(v, N, n) end
    end
    ctx.R2 = v
  end
  return ctx
end

local function montMul(a, b, ctx)
  local n, N, ninv = ctx.n, ctx.N, ctx.ninv
  local t = {}
  for i = 1, n + 2 do t[i] = 0 end
  for i = 1, n do
    local ai = a[i]
    local carry = 0
    for j = 1, n do
      local v = t[j] + ai * b[j] + carry
      t[j] = v & MASK; carry = v >> BITS
    end
    local v = t[n + 1] + carry
    t[n + 1] = v & MASK; t[n + 2] = v >> BITS
    local m = (t[1] * ninv) & MASK
    v = t[1] + m * N[1]
    carry = v >> BITS
    for j = 2, n do
      v = t[j] + m * N[j] + carry
      t[j - 1] = v & MASK; carry = v >> BITS
    end
    v = t[n + 1] + carry
    t[n] = v & MASK; carry = v >> BITS
    t[n + 1] = t[n + 2] + carry
    t[n + 2] = 0
  end
  local r = {}
  for i = 1, n do r[i] = t[i] end
  if t[n + 1] ~= 0 or cmp(r, N, n) >= 0 then subInPlace(r, N, n) end
  return r
end

-- DigestInfo de SHA-256 (RFC 8017, nota 1)
local DIGESTINFO_SHA256 = hexToBytes("3031300d060960864801650304020105000420")

local ctxCache = {}
function L.rsaVerifySha256(msg, sig, key)
  if type(sig) ~= "string" or type(key) ~= "table" or not key.n then return false end
  local ctx = ctxCache[key]
  if not ctx then
    ctx = montCtx(hexToBytes(key.n), key.r2)
    if not ctx then return false end
    ctxCache[key] = ctx
  end
  local k, n = ctx.k, ctx.n
  if #sig ~= k then return false end
  local s = fromBytes(sig, n)
  if not s or cmp(s, ctx.N, n) >= 0 then return false end
  local xm = montMul(s, ctx.R2, ctx)             -- s en forma de Montgomery
  for _ = 1, 16 do xm = montMul(xm, xm, ctx) end -- s^65536
  local res = montMul(xm, s, ctx)                -- s^65537 mod N (forma normal)
  local em = toBytes(res, n, k)
  local expected = "\0\1" .. string.rep("\255", k - 3 - #DIGESTINFO_SHA256 - 32) .. "\0"
      .. DIGESTINFO_SHA256 .. hexToBytes(sha256hex(msg))
  return em == expected
end

---------------------------------------------------------------------------
-- Identidad USB v1
---------------------------------------------------------------------------
local SPEC = "v1"
L.SPEC = SPEC

local function trim(s)
  s = tostring(s or ""); s = s:gsub("^%s+", ""); s = s:gsub("%s+$", ""); return s
end

L.DENY = {
  ["0123456789ABCDEF"] = true, ["1234567890ABCDEF"] = true, ["ABCDEF0123456789"] = true,
  ["123456789ABC"] = true, ["1234567890"] = true, ["12345678"] = true, ["123456789"] = true,
  ["FFFFFFFFFFFF"] = true, ["FFFFFFFF"] = true, ["AAAAAAAAAAAA"] = true,
}

-- Devuelve {ok, code, canon, vid, pid, serial}. Mismas reglas que USB Diag y el servidor.
function L.evaluateIdentity(vid, pid, serial)
  local r = { ok = false }
  vid, pid, serial = trim(vid):upper(), trim(pid):upper(), trim(serial):upper()
  r.vid, r.pid, r.serial = vid, pid, serial
  local function fail(code) r.code = code; return r end
  if not vid:match("^%x%x%x%x$") then return fail("no_vid") end
  if not pid:match("^%x%x%x%x$") then return fail("no_pid") end
  if serial == "" then return fail("no_serial") end
  if serial:find("&", 1, true) then return fail("serial_win") end
  if serial:find("[^%w%-_%.]") then return fail("serial_chars") end
  local core = serial:gsub("^0+", "")
  if #core < 6 then return fail("serial_corto") end
  if serial == string.rep(serial:sub(1, 1), #serial) then return fail("serial_igual") end
  if L.DENY[serial] then return fail("serial_deny") end
  r.ok = true
  r.canon = vid .. "|" .. pid .. "|" .. serial
  return r
end

function L.globalHash(canon) return sha256hex(SPEC .. "|" .. canon) end
function L.licenseHash(lid, canon) return sha256hex(SPEC .. "|" .. lid .. "|" .. canon) end

---------------------------------------------------------------------------
-- Token MA3L1
---------------------------------------------------------------------------
local REQUIRED = { "kid", "lid", "st", "prod", "feat", "nbf", "exp", "iat", "rck", "max", "usb", "nonce" }
local NUMERIC  = { nbf = true, exp = true, iat = true, rck = true, max = true }

local function parsePayload(payload)
  local first, rest = payload:match("^([^\n]*)\n?(.*)$")
  if first ~= "MA3L1" then return nil, "formato" end
  local f = {}
  for line in rest:gmatch("[^\n]+") do
    local k, v = line:match("^([%w_]+)=(.*)$")
    if not k then return nil, "linea" end
    if f[k] ~= nil then return nil, "duplicado" end
    f[k] = v
  end
  for _, k in ipairs(REQUIRED) do if f[k] == nil then return nil, "falta_" .. k end end
  for k in pairs(NUMERIC) do
    local n = math.tointeger(tonumber(f[k]))
    if not n then return nil, "numero_" .. k end
    f[k] = n
  end
  f.usbList, f.prodList = {}, {}
  for h in f.usb:gmatch("[^,]+") do f.usbList[#f.usbList + 1] = h end
  for p in f.prod:gmatch("[^,]+") do f.prodList[#f.prodList + 1] = p:upper() end
  return f
end

-- keys = { ["1"] = { n = "<hex 512>", r2 = "<hex opcional>" }, ... }
-- Devuelve campos del token (firma verificada) o nil, motivo.
function L.decodeToken(tok, keys)
  if type(tok) ~= "string" then return nil, "token" end
  tok = trim(tok)
  local p, s = tok:match("^([%w%-_]+)%.([%w%-_]+)$")
  if not p then return nil, "token" end
  local payload, sig = L.b64urlDecode(p), L.b64urlDecode(s)
  if not payload or not sig then return nil, "base64" end
  local f, err = parsePayload(payload)
  if not f then return nil, err end
  local key = keys and keys[f.kid]
  if not key then return nil, "kid_desconocido" end
  if not L.rsaVerifySha256(payload, sig, key) then return nil, "firma" end
  f.raw = tok
  return f
end

-- Elige entre varios tokens (variable del show, fichero local, ficheros de los USB) el valido mas reciente.
function L.pickBest(tokens, keys)
  local best
  for _, t in ipairs(tokens) do
    local f = L.decodeToken(t, keys)
    if f and (not best or f.iat > best.iat) then best = f end
  end
  return best
end

L.CLOCK_TOLERANCE = 3600
L.WARN_DAYS = 14

-- env = { now, lastSeen (0 si no hay), product, connected = { canon1, canon2, ... } }
-- Devuelve estado, info
function L.check(tok, env)
  local info = { lid = tok.lid, feat = tok.feat, exp = tok.exp, rck = tok.rck, iat = tok.iat }
  local now = env.now
  if tok.st ~= "OK" then return tok.st == "SUSPENDED" and "SUSPENDED" or "REVOKED", info end
  local okProd = false
  local want = tostring(env.product or ""):upper()
  for _, p in ipairs(tok.prodList) do if p == "ALL" or p == want then okProd = true end end
  if not okProd then return "WRONG_PRODUCT", info end
  if now + L.CLOCK_TOLERANCE < tok.iat then return "CLOCK_TAMPER", info end
  if now + L.CLOCK_TOLERANCE < (env.lastSeen or 0) then return "CLOCK_TAMPER", info end
  if now < tok.nbf then return "NOT_YET", info end
  if now > tok.exp then return "EXPIRED", info end
  local match
  for _, canon in ipairs(env.connected or {}) do
    local h = L.licenseHash(tok.lid, canon)
    for _, t in ipairs(tok.usbList) do if t == h then match = h end end
  end
  if not match then return "NO_USB", info end
  info.usbHash = match
  if now > tok.rck then return "NEEDS_SYNC", info end
  info.daysLeft = (tok.rck - now) // 86400
  if tok.rck - now < L.WARN_DAYS * 86400 then return "ACTIVE_WARN", info end
  return "ACTIVE", info
end

return L
