-- ============================================================
-- Plugin Updater  (Alex Alonso Del Hoyo)
-- Actualiza los plugins propios desde un catalogo estatico firmado.
-- Argumentos: (vacio)=ventana | "list" | "check" | "update all" | "update <id>"
-- ============================================================
local pluginName = select(1, ...)
local componentName = select(2, ...)
local signalTable = select(3, ...)
local myHandle = select(4, ...)

local UPD_VERSION = "0.1.0"
local SELF_ID = "plugin-updater"
local BASE_URL = "https://alex-aloonso.github.io/grandma3-plugins"
local PUB_PEM = [==[-----BEGIN PUBLIC KEY-----
MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAET9MBpVFTArQnIO9k/BXxbtxyGKS3
1172hqqlaT+mawuXaizaXgp5cSeN2hstgdTj5nk9oVHjSRUZWwppOLm6pg==
-----END PUBLIC KEY-----]==]
local PUB_CNG = "RUNTMSAAAABP0wGlUVMCtCcg72T8FfFu3HIYpLfXXvaGqqVpP6ZrC5dqLNpeCnlxJ43aGy2B1OPmeT2hUeNJFRlbCmk4ubqm"
local TIMEOUT = 40

local sep = "/"
pcall(function() sep = GetPathSeparator() or "/" end)
local isWin = (sep == "\\")
local workDir = "."
local dirPlugins = "."
local logFile = nil

local function log(msg)
  msg = tostring(msg)
  if logFile then pcall(function() logFile:write(os.date("%H:%M:%S "), msg, "\n"); logFile:flush() end) end
  pcall(Printf, "[Updater] " .. msg)
end
local function info(msg) log(msg) end

-- ===== common (extraido del diag, verificado en onPC y consola) =====
local function wait(s)
  if coroutine.isyieldable() then coroutine.yield(s) else pcall(Sleep, s) end
end

-- ------------------------------------------------------------
-- Ficheros y shell
-- ------------------------------------------------------------
local function writeFile(path, data)
  local f, e = io.open(path, "wb")
  if not f then return false, e end
  f:write(data)
  f:close()
  return true
end

local function readFile(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local d = f:read("a")
  f:close()
  return d
end

local function fileSize(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local n = f:seek("end")
  f:close()
  return n
end

local function shell(cmd)
  local okp, p = pcall(io.popen, cmd, "r")
  if not okp or not p then return nil end
  local d = p:read("a")
  p:close()
  return d
end

local function mkdirp(path)
  if isWin then
    os.execute('mkdir "' .. path .. '" >nul 2>&1')
  else
    os.execute("mkdir -p '" .. path .. "' >/dev/null 2>&1")
  end
end

local function printable(s, n)
  s = tostring(s or ""):sub(1, n or 80)
  return (s:gsub("[^%g ]", "."))
end

local function render(tpl, vars)
  return (tpl:gsub("{([%u%d]+)}", function(k) return vars[k] end))
end

local K = {
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5,
  0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
  0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc,
  0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7,
  0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
  0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3,
  0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5,
  0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
  0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

local function rrot(x, n)
  return ((x >> n) | (x << (32 - n))) & 0xffffffff
end

local function sha256(msg)
  local h = {
  0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
  0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
  }
  local len = #msg
  msg = msg .. "\128" .. string.rep("\0", (55 - len) % 64) .. string.pack(">I8", len * 8)
  local w = {}
  for pos = 1, #msg, 64 do
    for i = 1, 16 do
      w[i] = string.unpack(">I4", msg, pos + (i - 1) * 4)
    end
    for i = 17, 64 do
      local w15, w2 = w[i - 15], w[i - 2]
      local s0 = rrot(w15, 7) ~ rrot(w15, 18) ~ (w15 >> 3)
      local s1 = rrot(w2, 17) ~ rrot(w2, 19) ~ (w2 >> 10)
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff
    end
    local a, b, c, d, e, f, g, hh = h[1], h[2], h[3], h[4], h[5], h[6], h[7], h[8]
    for i = 1, 64 do
      local S1 = rrot(e, 6) ~ rrot(e, 11) ~ rrot(e, 25)
      local ch = (e & f) ~ ((~e) & g)
      local t1 = (hh + S1 + ch + K[i] + w[i]) & 0xffffffff
      local S0 = rrot(a, 2) ~ rrot(a, 13) ~ rrot(a, 22)
      local maj = (a & b) ~ (a & c) ~ (b & c)
      local t2 = (S0 + maj) & 0xffffffff
      hh = g; g = f; f = e
      e = (d + t1) & 0xffffffff
      d = c; c = b; b = a
      a = (t1 + t2) & 0xffffffff
    end
    h[1] = (h[1] + a) & 0xffffffff
    h[2] = (h[2] + b) & 0xffffffff
    h[3] = (h[3] + c) & 0xffffffff
    h[4] = (h[4] + d) & 0xffffffff
    h[5] = (h[5] + e) & 0xffffffff
    h[6] = (h[6] + f) & 0xffffffff
    h[7] = (h[7] + g) & 0xffffffff
    h[8] = (h[8] + hh) & 0xffffffff
  end
  return string.format("%08x%08x%08x%08x%08x%08x%08x%08x",
    h[1], h[2], h[3], h[4], h[5], h[6], h[7], h[8])
end

-- extrae el primer hash de 64 hex de la salida de sha256sum / openssl / certutil
local function extractHash(text)
  for line in tostring(text or ""):gmatch("[^\r\n]+") do
    local s = (line:gsub("%s", ""))
    local hx = s:match("^(%x+)")
    if hx and #hx >= 64 then return hx:sub(1, 64):lower() end
    local tail = s:match("=(%x+)$") -- "SHA2-256(file)= hash"
    if tail and #tail == 64 then return tail:lower() end
  end
  return nil
end

local function toolHash(path)
  local cmd, o
  if isWin then
    o = shell('certutil -hashfile "' .. path .. '" SHA256 2>&1')
    return extractHash(o), "certutil"
  end
  o = shell("sha256sum '" .. path .. "' 2>/dev/null")
  local hsh = extractHash(o)
  if hsh then return hsh, "sha256sum" end
  o = shell("openssl dgst -sha256 '" .. path .. "' 2>/dev/null")
  hsh = extractHash(o)
  if hsh then return hsh, "openssl" end
  return nil, "ninguna"
end

-- version de 4 numeros: devuelve -1, 0, 1
local function parseVer(s)
  local t = {}
  for n in tostring(s or ""):gmatch("%d+") do t[#t + 1] = tonumber(n) end
  return t
end
local function vercmp(a, b)
  local x, y = parseVer(a), parseVer(b)
  local n = math.max(#x, #y, 4)
  for i = 1, n do
    local p, q = x[i] or 0, y[i] or 0
    if p ~= q then return (p < q) and -1 or 1 end
  end
  return 0
end

-- ------------------------------------------------------------
-- Objetos de grandMA3
-- ===== red =====
local function runAsync(id, bodyPosix, bodyWin, vars, timeoutS)
  local res = workDir .. sep .. id .. ".done"
  os.remove(res)
  vars = vars or {}
  vars.DONE = res
  local script, launch
  if isWin then
    script = workDir .. sep .. id .. ".bat"
    writeFile(script, "@echo off\r\n" .. render(bodyWin, vars)
      .. '\r\n(echo done)>"' .. res .. '.tmp"\r\nmove /Y "' .. res .. '.tmp" "' .. res .. '" >nul\r\n')
    launch = 'start "" /B "' .. script .. '"'
  else
    script = workDir .. sep .. id .. ".sh"
    writeFile(script, "#!/bin/sh\n" .. render(bodyPosix, vars)
      .. "\necho done > '" .. res .. ".tmp'\nmv '" .. res .. ".tmp' '" .. res .. "'\n")
    launch = "sh '" .. script .. "' >/dev/null 2>&1 &"
  end
  local t0 = os.time()
  os.execute(launch)
  local launchSecs = os.time() - t0
  local waited = 0
  while waited < timeoutS do
    local f = io.open(res, "rb")
    if f then
      f:close()
      return true, launchSecs, waited
    end
    wait(0.5)
    waited = waited + 0.5
  end
  return false, launchSecs, waited
end

local function hasTool(name)
  local o
  if isWin then o = shell("where " .. name .. " 2>nul")
  else o = shell("command -v " .. name .. " 2>/dev/null") end
  return (o or ""):find("%S") ~= nil
end

local function hex2bin(h)
  return (h:gsub("%x%x", function(x) return string.char(tonumber(x, 16)) end))
end

local function parseUrl(url)
  local scheme, host, port, path = url:match("^(%a+)://([^/:]+):?(%d*)(/?.*)$")
  if not scheme then return nil end
  if path == "" then path = "/" end
  if port == "" then port = (scheme == "https") and "443" or "80" end
  return scheme, host, port, path
end

local function hdr(head, name)
  name = name:lower()
  for line in head:gmatch("[^\r\n]+") do
    local k, v = line:match("^([^:]+):%s*(.*)$")
    if k and k:lower() == name then return v end
  end
  return nil
end

local OPENSSL_GET = [[
printf 'GET %s HTTP/1.0\r\nHost: %s\r\nUser-Agent: PluginUpdater\r\nAccept: */*\r\nConnection: close\r\n\r\n' '{PATH}' '{HOST}' | openssl s_client -quiet -connect {HOST}:{PORT} -servername {HOST} > '{RAW}' 2>'{ERR}'
]]

-- descarga https con openssl s_client + GET HTTP/1.0 (cabeceras y cuerpo se separan en Lua)
local function fetchOpenssl(id, url, outF)
  local cur = url
  for hop = 0, 4 do
    local scheme, host, port, path = parseUrl(cur)
    if scheme ~= "https" then return false, "solo https: " .. tostring(cur) end
    if cur:find("'", 1, true) then return false, "url con comilla simple" end
    local raw = workDir .. sep .. id .. ".raw"
    local err = workDir .. sep .. id .. ".sslerr"
    os.remove(raw); os.remove(err)
    local done, launchSecs, waited = runAsync("ossl_" .. id .. "_" .. hop, OPENSSL_GET, "",
      { HOST = host, PORT = port, PATH = path, RAW = raw, ERR = err }, TIMEOUT)
    info(string.format("  hop %d: lanzado en %d s, espera %.1f s", hop, launchSecs, waited))
    if not done then return false, "sin respuesta en " .. TIMEOUT .. " s" end
    local data = readFile(raw) or ""
    local hdrEnd = data:find("\r\n\r\n", 1, true)
    if not hdrEnd then
      return false, "respuesta sin cabeceras (" .. #data .. " bytes); stderr: "
        .. printable((readFile(err) or ""):gsub("[\r\n]+", " | "), 200)
    end
    local head = data:sub(1, hdrEnd - 1)
    local body = data:sub(hdrEnd + 4)
    local status = tonumber(head:match("^HTTP/%d%.%d (%d+)"))
    if status and status >= 300 and status < 400 then
      local loc = hdr(head, "location")
      if not loc then return false, "redireccion " .. status .. " sin Location" end
      if loc:sub(1, 1) == "/" then loc = scheme .. "://" .. host .. loc end
      info("  redireccion " .. status .. " -> " .. printable(loc, 90))
      cur = loc
    elseif status == 200 then
      local te = hdr(head, "transfer-encoding")
      if te and te:lower():find("chunked", 1, true) then return false, "respuesta chunked no soportada" end
      local cl = tonumber(hdr(head, "content-length"))
      if cl and cl ~= #body then
        return false, string.format("truncada: Content-Length=%d recibido=%d", cl, #body)
      end
      if not writeFile(outF, body) then return false, "no se pudo escribir " .. outF end
      return true, "openssl HTTP 200" .. (cl and " (Content-Length coincide)" or " (sin Content-Length)")
    else
      return false, "HTTP " .. tostring(status) .. ": " .. printable(head, 100)
    end
  end
  return false, "demasiadas redirecciones"
end


-- ------------------------------------------------------------
-- Utilidades
-- ------------------------------------------------------------
local B64D = {}
for i = 1, 64 do B64D[("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"):byte(i)] = i - 1 end
local function b64dec(s)
  s = s:gsub("[^%w+/]", "")
  local out = {}
  for i = 1, #s, 4 do
    local a, b, c, d = s:byte(i, i + 3)
    local v = (B64D[a] << 18) | (B64D[b] << 12) | ((c and B64D[c] or 0) << 6) | (d and B64D[d] or 0)
    local n = #s - i + 1
    local str = string.char((v >> 16) & 255, (v >> 8) & 255, v & 255)
    out[#out + 1] = (n >= 4) and str or str:sub(1, n - 1)
  end
  return table.concat(out)
end

local function split(s)
  local t, pos = {}, 1
  while true do
    local i = s:find("\t", pos, true)
    if not i then t[#t + 1] = s:sub(pos); break end
    t[#t + 1] = s:sub(pos, i - 1); pos = i + 1
  end
  return t
end

local function safeRel(p) return type(p) == "string" and p:match("^[%w%._%-/]+$") ~= nil and not p:find("..", 1, true) end
local function safeId(p) return type(p) == "string" and p:match("^[%w%-_]+$") ~= nil end

local function pget(o, k)
  local okp, v = pcall(function() return o[k] end)
  if okp and v ~= nil then return v end
  okp, v = pcall(function() return o:Get(k) end)
  if okp then return v end
  return nil
end

local function normVer(s)
  local t = parseVer(s)
  return string.format("%d.%d.%d.%d", t[1] or 0, t[2] or 0, t[3] or 0, t[4] or 0)
end
local function knownVer(s)
  s = tostring(s or "")
  if not s:find("%d") then return nil end
  local n = normVer(s)
  if n == "0.0.0.0" then return nil end
  return n
end

local function ma3Version()
  local okp, v = pcall(Version)
  if okp and v then return normVer(tostring(v)) end
  return nil
end

-- ------------------------------------------------------------
-- Entorno y ficheros
-- ------------------------------------------------------------
local function initEnv()
  local okl, lib = pcall(GetPath, Enums.PathType.Library)
  if not okl or type(lib) ~= "string" then lib = "." end
  workDir = lib .. sep .. "PluginUpdater"
  mkdirp(workDir)
  local okc, cpl = pcall(GetPath, Enums.PathType.CustomPluginLibrary)
  dirPlugins = (okc and type(cpl) == "string" and cpl ~= "") and cpl or (lib .. sep .. "datapools" .. sep .. "plugins")
  mkdirp(dirPlugins)
  if not logFile then
    local lp = workDir .. sep .. "PluginUpdater_" .. os.date("%Y%m%d") .. ".log"
    if (fileSize(lp) or 0) > 300000 then os.remove(lp) end
    logFile = io.open(lp, "ab")
  end
end

local function pluginList()
  local res = {}
  local okp, pool = pcall(function() return DataPool().Plugins end)
  if not okp or not pool then return res end
  local okc, kids = pcall(function() return pool:Children() end)
  if not okc or type(kids) ~= "table" then return res end
  for _, p in ipairs(kids) do
    res[#res + 1] = { obj = p, no = tonumber(pget(p, "No")), name = tostring(pget(p, "Name") or ""),
                      version = knownVer(pget(p, "Version")) }
  end
  return res
end

-- registro: id \t no \t nombre \t version
local function regPath() return workDir .. sep .. "registry.tsv" end
local function loadRegistry()
  local reg, meta = {}, {}
  for line in (readFile(regPath()) or ""):gmatch("[^\r\n]+") do
    local f = split(line)
    if f[1] == "#meta" then meta[f[2] or ""] = f[3]
    elseif f[1] and f[2] then reg[f[1]] = { no = tonumber(f[2]), name = f[3] or "", version = f[4] or "" } end
  end
  return reg, meta
end
local function saveRegistry(reg, meta)
  local t = {}
  for k, v in pairs(meta) do t[#t + 1] = "#meta\t" .. k .. "\t" .. tostring(v) end
  for id, r in pairs(reg) do t[#t + 1] = table.concat({ id, tostring(r.no), r.name or "", r.version or "" }, "\t") end
  table.sort(t)
  writeFile(regPath(), table.concat(t, "\n") .. "\n")
end

-- ------------------------------------------------------------
-- Red y verificacion
-- ------------------------------------------------------------
local HAS_CURL = nil
local DL_POSIX = "curl -fsSL --max-time 25 -o '{OUT}' '{URL}' 2>'{ERR}'\necho $? > '{META}'\n"
local DL_WIN = 'curl.exe -fsSL --max-time 25 -o "{OUT}" "{URL}" 2>"{ERR}"\r\n(echo %ERRORLEVEL%)>"{META}"\r\n'

local function fetch(id, url, outF)
  os.remove(outF)
  if url:find("[%s'\"%%&|<>^]") then return false, "url no valida" end
  if HAS_CURL == nil then HAS_CURL = hasTool(isWin and "curl.exe" or "curl") end
  if HAS_CURL then
    local meta = workDir .. sep .. id .. ".meta"
    local err = workDir .. sep .. id .. ".err"
    os.remove(meta)
    local done = runAsync("dl_" .. id, DL_POSIX, DL_WIN, { OUT = outF, URL = url, ERR = err, META = meta }, TIMEOUT)
    if not done then return false, "sin respuesta en " .. TIMEOUT .. " s" end
    local rc = tonumber((readFile(meta) or ""):match("%-?%d+"))
    if rc ~= 0 or (fileSize(outF) or 0) == 0 then
      return false, "curl rc=" .. tostring(rc) .. " " .. printable((readFile(err) or ""):gsub("[\r\n]+", " "), 120)
    end
    return true
  end
  return fetchOpenssl(id, url, outF)
end

local PS_VERIFY = [==[
$ErrorActionPreference = 'Stop'
try {
  $blob = [Convert]::FromBase64String('{BLOB}')
  $sig = [Convert]::FromBase64String('{SIGRAW}')
  $key = [System.Security.Cryptography.CngKey]::Import($blob, [System.Security.Cryptography.CngKeyBlobFormat]::EccPublicBlob)
  $ec = New-Object System.Security.Cryptography.ECDsaCng($key)
  $good = $ec.VerifyData([IO.File]::ReadAllBytes('{MSG}'), $sig, [System.Security.Cryptography.HashAlgorithmName]::SHA256)
  Write-Output ("GOOD=$good")
} catch { Write-Output ("ERROR: " + $_.Exception.Message) }
]==]

local function verifySignature(msgPath, sigText)
  local der = sigText:match("der=([%w+/=]+)")
  local raw = sigText:match("raw=([%w+/=]+)")
  local res = workDir .. sep .. "verify.txt"
  os.remove(res)
  if isWin then
    if not raw then return false, "firma sin campo raw" end
    local ps1 = workDir .. sep .. "verify.ps1"
    writeFile(ps1, render(PS_VERIFY, { BLOB = PUB_CNG, SIGRAW = raw, MSG = msgPath }))
    local done = runAsync("verify", "", 'powershell -NoProfile -ExecutionPolicy Bypass -File "{PS1}" > "{RES}" 2>&1',
      { PS1 = ps1, RES = res }, TIMEOUT)
    local t = readFile(res) or ""
    if done and t:find("GOOD=True", 1, true) then return true end
    return false, "PowerShell: " .. printable(t:gsub("[\r\n]+", " | "), 160)
  end
  if not der then return false, "firma sin campo der" end
  local pub = workDir .. sep .. "pub.pem"
  local sig = workDir .. sep .. "sig.der"
  writeFile(pub, PUB_PEM)
  writeFile(sig, b64dec(der))
  local done = runAsync("verify", "openssl dgst -sha256 -verify '{PUB}' -signature '{SIG}' '{MSG}' > '{RES}' 2>&1\n", "",
    { PUB = pub, SIG = sig, MSG = msgPath, RES = res }, TIMEOUT)
  local t = readFile(res) or ""
  if done and t:find("Verified OK", 1, true) then return true end
  return false, "openssl: " .. printable(t:gsub("[\r\n]+", " | "), 160)
end

local function fileSha256(path)
  local h = toolHash(path)
  if h then return h end
  local d = readFile(path)
  if d and #d <= 400000 then log("SHA-256 con Lua (lento)"); return sha256(d) end
  return nil
end

-- ------------------------------------------------------------
-- Catalogo
-- ------------------------------------------------------------
local function parseCatalog(text)
  local lines = {}
  for l in text:gmatch("[^\n]+") do lines[#lines + 1] = (l:gsub("\r$", "")) end
  local h = split(lines[1] or "")
  if h[1] ~= "catalog_version" or h[2] ~= "1" then return nil, "formato de catalogo desconocido" end
  local cols = split(lines[2] or "")
  local byId, order = {}, {}
  for i = 3, #lines do
    local f = split(lines[i])
    local r = {}
    for c, name in ipairs(cols) do r[name] = f[c] end
    if safeId(r.id) and safeRel(r.path) and knownVer(r.version) and (r.sha256 or ""):match("^%x+$") and #r.sha256 == 64 then
      r.version = normVer(r.version); r.size = tonumber(r.size)
      local e = byId[r.id]
      if not e then e = { id = r.id, name = r.name, category = r.category, releases = {} }; byId[r.id] = e; order[#order + 1] = e end
      e.releases[#e.releases + 1] = r
    else
      log("fila de catalogo ignorada (invalida): " .. printable(lines[i], 60))
    end
  end
  for _, e in ipairs(order) do
    table.sort(e.releases, function(a, b) return vercmp(a.version, b.version) > 0 end)
  end
  return { generated = h[3] or "", entries = order, byId = byId }
end

local function loadCatalog()
  local t = tostring(os.time())
  local cat, sig = workDir .. sep .. "catalog.tsv", workDir .. sep .. "catalog.sig"
  local ok1, e1 = fetch("catalog", BASE_URL .. "/catalog.tsv?t=" .. t, cat)
  if not ok1 then return nil, "no se pudo descargar el catalogo: " .. tostring(e1) end
  local ok2, e2 = fetch("catsig", BASE_URL .. "/catalog.sig?t=" .. t, sig)
  if not ok2 then return nil, "no se pudo descargar la firma: " .. tostring(e2) end
  local okv, ev = verifySignature(cat, readFile(sig) or "")
  if not okv then return nil, "FIRMA NO VALIDA, catalogo rechazado (" .. tostring(ev) .. ")" end
  local c, ep = parseCatalog(readFile(cat) or "")
  if not c then return nil, ep end
  local reg, meta = loadRegistry()
  if meta.last_generated and c.generated < meta.last_generated then
    return nil, "catalogo mas antiguo que el ultimo visto (" .. c.generated .. " < " .. meta.last_generated .. "): posible repeticion, rechazado"
  end
  meta.last_generated = c.generated
  saveRegistry(reg, meta)
  log("catalogo OK: " .. #c.entries .. " plugins, generado " .. c.generated)
  return c
end

-- compatible con esta version de MA3
local function compatible(rel, cur)
  if not cur then return true end
  if knownVer(rel.ma3_min) and vercmp(cur, rel.ma3_min) < 0 then return false end
  if knownVer(rel.ma3_max) and vercmp(cur, rel.ma3_max) > 0 then return false end
  return true
end

-- estado de cada entrada: instalado, version, objetivo, estado
local function evaluate(cat)
  local reg = loadRegistry()
  local pl = pluginList()
  local cur = ma3Version()
  local rows = {}
  for _, e in ipairs(cat.entries) do
    local inst
    local r = reg[e.id]
    if r and r.no then
      for _, p in ipairs(pl) do
        if p.no == r.no and (p.name:lower() == e.name:lower() or p.name == r.name or (p.version and p.version == knownVer(r.version))) then inst = p end
      end
    end
    if not inst then
      for _, p in ipairs(pl) do if p.name:lower() == e.name:lower() then inst = p; break end end
    end
    local target
    for _, rel in ipairs(e.releases) do if compatible(rel, cur) then target = rel; break end end
    local row = { entry = e, inst = inst, target = target, latest = e.releases[1] }
    if inst then row.version = inst.version or knownVer(r and r.version) end
    if not target then row.status = "INCOMPAT"
    elseif not inst then row.status = "NEW"
    elseif not row.version then row.status = "UNKNOWN"
    else
      local c = vercmp(row.version, target.version)
      row.status = (c < 0) and "UPDATE" or ((c == 0) and "OK" or "NEWER")
    end
    rows[#rows + 1] = row
  end
  return rows
end

-- ------------------------------------------------------------
-- Instalacion
-- ------------------------------------------------------------
local function schedule(fn, delay)
  local okt = pcall(Timer, fn, delay, 1)
  if not okt then
    local nm = "PluginUpdaterDeferred"
    _G[nm] = fn
    if not pcall(Timer, nm, delay, 1) then fn() end
  end
end

local function installRow(row, deferImport)
  local e, rel = row.entry, row.target
  if not rel then return false, "sin version compatible" end
  log(string.format("instalar %s %s", e.id, rel.version))
  local pkg = workDir .. sep .. "pkg_" .. e.id .. ".xml"
  local okd, ed = fetch("pkg", BASE_URL .. "/" .. rel.path, pkg)
  if not okd then return false, "descarga: " .. tostring(ed) end
  local sz = fileSize(pkg)
  if rel.size and sz ~= rel.size then os.remove(pkg); return false, string.format("tamano %s != %s", tostring(sz), tostring(rel.size)) end
  local h = fileSha256(pkg)
  if h ~= rel.sha256 then os.remove(pkg); return false, "SHA-256 no coincide (paquete rechazado)" end
  local data = readFile(pkg) or ""
  local xv = data:match("<UserPlugin[^>]-Version=\"([%d%.]+)\"")
  if not data:find("<GMA3", 1, true) or not xv or normVer(xv) ~= rel.version then
    os.remove(pkg); return false, "el XML no corresponde a la version " .. rel.version
  end
  local no
  if row.inst and row.inst.no then no = row.inst.no
  else
    local mx = 0
    for _, p in ipairs(pluginList()) do if p.no and p.no > mx then mx = p.no end end
    no = mx + 1
  end
  local fname = "PluginUpdater_" .. e.id .. ".xml"
  if not writeFile(dirPlugins .. sep .. fname, data) then return false, "no se pudo escribir " .. dirPlugins end
  os.remove(pkg)
  local function doImport()
    local okc, res = pcall(Cmd, 'Import Library "' .. fname .. '" At Plugin ' .. no .. ' /NoConfirmation')
    log("Import -> " .. tostring(okc) .. " " .. tostring(res))
    return okc
  end
  local reg, meta = loadRegistry()
  reg[e.id] = { no = no, name = e.name, version = rel.version }
  if deferImport then
    saveRegistry(reg, meta)
    schedule(function() doImport(); os.remove(dirPlugins .. sep .. fname) end, 0.5)
    return true, "importacion diferida (se actualiza a si mismo)"
  end
  if not doImport() then os.remove(dirPlugins .. sep .. fname); return false, "Import fallo" end
  local verified = false
  for _ = 1, 12 do
    wait(0.5)
    for _, p in ipairs(pluginList()) do
      if p.no == no and p.version == rel.version then verified = true end
    end
    if verified then break end
  end
  os.remove(dirPlugins .. sep .. fname)
  if not verified then return false, "importado pero la version del pool no es " .. rel.version .. " (revisa el pool)" end
  saveRegistry(reg, meta)
  log(string.format("OK %s -> %s en Plugin %d", e.id, rel.version, no))
  return true
end

-- ------------------------------------------------------------
-- Ventana
-- ------------------------------------------------------------
local S = rawget(_G, "PluginUpdaterState") or {}
rawset(_G, "PluginUpdaterState", S)

local function P(obj, key, val) return (pcall(function() obj[key] = val end)) end

local LABEL = { NEW = "NUEVO", UPDATE = "ACTUALIZAR", OK = "al dia", NEWER = "mas nueva que el catalogo",
                UNKNOWN = "version desconocida", INCOMPAT = "no compatible con esta MA3" }

local function rowText(r)
  local cur = r.version or (r.inst and "?" or "-")
  local tgt = r.target and r.target.version or "-"
  return string.format("%s    %s  >  %s    [%s]", r.entry.name, cur, tgt, LABEL[r.status] or r.status)
end

local function closeUI()
  if S.popup then
    pcall(function() if IsObjectValid(S.popup) then S.popup:Parent():Remove(S.popup:Index()) end end)
    S.popup = nil
  end
end

local function setStatus(msg)
  S.statusText = msg
  if S.statusBtn then P(S.statusBtn, "Text", msg) end
  log(msg)
end

local function buildUI(rows)
  closeUI()
  local W, ROW_H, BAR_W = 900, 44, 26
  local disp = GetFocusDisplay()
  disp.ScreenOverlay:ClearUIChildren()
  local b = disp.ScreenOverlay:Append("BaseInput")
  b.Name = "PluginUpdaterPopup"; b.W = W; b.H = 720; b.Columns = 1; b.Rows = 3
  b[1][1].SizePolicy = "Fixed"; b[1][1].Size = 60
  b[1][2].SizePolicy = "Stretch"
  b[1][3].SizePolicy = "Fixed"; b[1][3].Size = 60
  P(b, "AutoClose", "No"); P(b, "CloseOnEscape", "Yes")
  local tb = b:Append("TitleBar"); tb.Columns = 2; tb.Rows = 1; tb.Anchors = "0,0"; P(tb, "Texture", "corner2")
  tb[2][2].SizePolicy = "Fixed"; tb[2][2].Size = 50
  local t = tb:Append("TitleButton"); t.Text = "Plugin Updater " .. UPD_VERSION; t.Anchors = "0,0"; P(t, "Texture", "corner1")
  local x = tb:Append("CloseButton"); x.Anchors = "1,0"; P(x, "Texture", "corner2")
  x.PluginComponent = myHandle; x.Clicked = "UpdClose"

  local n = math.max(#rows, 1)
  local holder = b:Append("UILayoutGrid"); holder.Anchors = "0,1"; holder.Columns = 2; holder.Rows = 1
  holder[2][1].SizePolicy = "Stretch"; holder[2][2].SizePolicy = "Fixed"; holder[2][2].Size = BAR_W
  local box = holder:Append("ScrollBox"); box.Anchors = "0,0"
  local bar = holder:Append("ScrollBarV"); bar.Anchors = "1,0"; bar.ScrollTarget = box
  local grid = box:Append("UILayoutGrid"); grid.Columns = 1; grid.Rows = n
  grid.W = tostring(W - 40 - BAR_W); grid.H = tostring(n * ROW_H)
  for i = 1, n do grid[1][i].SizePolicy = "Fixed"; grid[1][i].Size = ROW_H end
  grid[2][1].SizePolicy = "Stretch"
  for i, r in ipairs(rows) do
    local btn = grid:Append("Button"); btn.Anchors = "0," .. (i - 1); btn.Name = "row_" .. i
    btn.Text = rowText(r)
    P(btn, "Font", "Regular18"); P(btn, "TextalignmentH", "Left")
    local col = (r.status == "UPDATE" or r.status == "NEW" or r.status == "UNKNOWN") and "Global.Selected"
      or ((r.status == "INCOMPAT") and "Global.WarningText" or "Global.Text")
    P(btn, "TextColor", col)
    btn.PluginComponent = myHandle; btn.Clicked = "UpdRow"
  end

  local foot = b:Append("UILayoutGrid"); foot.Anchors = "0,2"; foot.Columns = 3; foot.Rows = 1
  foot[2][1].SizePolicy = "Fixed"; foot[2][1].Size = 200
  foot[2][2].SizePolicy = "Fixed"; foot[2][2].Size = 220
  foot[2][3].SizePolicy = "Stretch"
  local b1 = foot:Append("Button"); b1.Anchors = "0,0"; b1.Text = "REFRESCAR"; b1.Name = "refresh"
  local b2 = foot:Append("Button"); b2.Anchors = "1,0"; b2.Text = "ACTUALIZAR TODO"; b2.Name = "all"
  for _, bb in ipairs({ b1, b2 }) do bb.PluginComponent = myHandle; bb.Clicked = "UpdBtn" end
  local st = foot:Append("Button"); st.Anchors = "2,0"; st.Text = S.statusText or ""; P(st, "TextalignmentH", "Left"); P(st, "HasHover", "No")
  S.statusBtn = st
  S.popup = b
  S.rows = rows
  pcall(function() b:WaitInit() end)
end

signalTable.UpdClose = function() S.closed = true end
signalTable.UpdRow = function(caller)
  local i = tonumber(tostring(caller.Name):match("row_(%d+)"))
  if i then S.pending = { kind = "row", idx = i } end
end
signalTable.UpdBtn = function(caller)
  S.pending = { kind = tostring(caller.Name) }
end

local function ask(title, text)
  local okc, r = pcall(Confirm, title, text, nil, true)
  if okc then return r == true or r == 1 end
  local okm, m = pcall(MessageBox, { title = title, message = text,
    commands = { { value = 1, name = "Instalar" }, { value = 0, name = "Cancelar" } } })
  if okm and type(m) == "table" then return (m.result or m.value) == 1 end
  return false
end

local function changelogOf(row)
  local t = row.target and row.target.changelog or ""
  return (t ~= "") and (t:gsub(" | ", "\n- ")) or "(sin notas)"
end

local function doRow(row)
  local isSelf = row.entry.id == SELF_ID
  local ok2, err = installRow(row, isSelf)
  return ok2, err
end

-- ------------------------------------------------------------
-- Principal
-- ------------------------------------------------------------
local function summary(rows)
  local up, nw = 0, 0
  for _, r in ipairs(rows) do
    if r.status == "UPDATE" or r.status == "UNKNOWN" then up = up + 1 elseif r.status == "NEW" then nw = nw + 1 end
  end
  return up, nw
end

local function updateAll(rows)
  local n, bad = 0, 0
  for _, r in ipairs(rows) do
    if r.status == "UPDATE" or r.status == "UNKNOWN" then
      setStatus("Actualizando " .. r.entry.name .. "...")
      local ok2, err = doRow(r)
      if ok2 then n = n + 1 else bad = bad + 1; log("FALLO " .. r.entry.id .. ": " .. tostring(err)) end
    end
  end
  return n, bad
end

local function main(displayHandle, argument)
  argument = tostring(argument or ""):lower()
  S.closed = false; S.pending = nil
  initEnv()
  log("Plugin Updater " .. UPD_VERSION .. " arg='" .. argument .. "' MA3=" .. tostring(ma3Version()) .. " host=" .. (isWin and "win" or "posix"))
  if BASE_URL:find("__", 1, true) or BASE_URL:find("USUARIO", 1, true) then
    pcall(MessageBox, { title = "Plugin Updater", message = "base_url sin configurar en el actualizador.", commands = { { value = 1, name = "OK" } } })
    return
  end

  local cat, err = loadCatalog()
  if not cat then
    log("ERROR: " .. tostring(err))
    pcall(MessageBox, { title = "Plugin Updater", message = tostring(err), commands = { { value = 1, name = "OK" } } })
    return
  end
  local rows = evaluate(cat)
  for _, r in ipairs(rows) do log(rowText(r)) end

  if argument:find("check", 1, true) then
    local up, nw = summary(rows)
    log(string.format("check: %d actualizaciones, %d nuevos", up, nw))
    if up > 0 then pcall(MessageBox, { title = "Plugin Updater", message = up .. " plugin(s) con actualizacion disponible.", commands = { { value = 1, name = "OK" } } }) end
    return
  end
  if argument:find("update all", 1, true) or argument:find("updateall", 1, true) then
    local n, bad = updateAll(rows)
    log(string.format("update all: %d OK, %d fallos", n, bad))
    return
  end
  local uid = argument:match("update%s+([%w%-_]+)")
  if uid then
    for _, r in ipairs(rows) do if r.entry.id == uid then local o, e2 = doRow(r); log(o and "OK" or ("FALLO: " .. tostring(e2))) end end
    return
  end
  if argument:find("list", 1, true) then
    local t = {}
    for _, r in ipairs(rows) do t[#t + 1] = rowText(r) end
    pcall(MessageBox, { title = "Plugin Updater", message = table.concat(t, "\n"), commands = { { value = 1, name = "OK" } } })
    return
  end

  local okui, eui = xpcall(buildUI, debug.traceback, rows)
  if not okui then
    log("UI fallo: " .. tostring(eui))
    local t = {}
    for _, r in ipairs(rows) do t[#t + 1] = rowText(r) end
    pcall(MessageBox, { title = "Plugin Updater (sin ventana)", message = table.concat(t, "\n") .. "\n\nUsa: Call Plugin n \"update all\"",
      commands = { { value = 1, name = "OK" } } })
    return
  end
  local up, nw = summary(rows)
  setStatus(string.format("%d actualizaciones, %d nuevos", up, nw))

  while not S.closed do
    local a = S.pending; S.pending = nil
    if a then
      local okp, ep = xpcall(function()
        if a.kind == "row" then
          local r = S.rows[a.idx]
          if r and r.target and r.status ~= "OK" and r.status ~= "NEWER" then
            local msg = string.format("%s\n%s  >  %s\n\n- %s\n\nInstalar?", r.entry.name, r.version or "version desconocida", r.target.version, changelogOf(r))
            if r.status == "UNKNOWN" then msg = msg .. "\n(Se sobrescribira el plugin del pool)" end
            if ask("Plugin Updater", msg) then
              setStatus("Instalando " .. r.entry.name .. "...")
              local o, e2 = doRow(r)
              setStatus(o and (r.entry.name .. " " .. r.target.version .. " OK") or ("Error: " .. tostring(e2)))
              if o and r.entry.id ~= SELF_ID then S.rows = evaluate(cat); buildUI(S.rows) end
              if o and r.entry.id == SELF_ID then S.closed = true end
            end
          elseif r then
            setStatus(r.entry.name .. ": " .. (LABEL[r.status] or r.status))
          end
        elseif a.kind == "refresh" then
          setStatus("Descargando catalogo...")
          local c2, e2 = loadCatalog()
          if c2 then cat = c2; S.rows = evaluate(cat); buildUI(S.rows); local u, n2 = summary(S.rows); setStatus(string.format("%d actualizaciones, %d nuevos", u, n2))
          else setStatus("Error: " .. tostring(e2)) end
        elseif a.kind == "all" then
          local n, bad = updateAll(S.rows)
          S.rows = evaluate(cat); buildUI(S.rows)
          setStatus(string.format("%d actualizados, %d con error", n, bad))
        end
      end, debug.traceback)
      if not okp then setStatus("Error interno (ver log)"); log(tostring(ep)) end
    end
    if S.popup and not IsObjectValid(S.popup) then break end
    wait(0.2)
  end
  closeUI()
  if logFile then pcall(function() logFile:close() end); logFile = nil end
end

return main
