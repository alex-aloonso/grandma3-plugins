-- ============================================================
-- Updater_Diag  v0.3.1   (Etapa 0 del actualizador de plugins)
-- Autor: Alex Alonso Del Hoyo
--
-- Uso (linea de comandos de grandMA3):
--   Call Plugin <n>                  pruebas de solo lectura + red + hash
--   Call Plugin <n> "import"         ademas prueba Import en un slot libre
--   Call Plugin <n> "url=https://.." ademas descarga esa URL
--   Call Plugin <n> "forceopenssl"   fuerza la descarga por openssl s_client (Linux)
--
-- Log: <Library>/UpdaterDiag/UpdaterDiag_<HostType>_<fecha>.log (se escribe linea a linea y tambien sale por System Monitor)
-- ============================================================
local pluginName = select(1, ...)
local componentName = select(2, ...)
local signalTable = select(3, ...)
local myHandle = select(4, ...)

local DIAG_VERSION = "0.3.1"
local TIMEOUT = 40 -- segundos maximos por descarga

local TEST_URLS = {
  { id = "https_directo", url = "https://www.google.com/robots.txt" },
  { id = "redireccion",   url = "https://github.com/github/gitignore/raw/main/Go.gitignore" },
}

-- vector de prueba ECDSA P-256 (SHA-256) generado con openssl
local SIG_MSG = "UpdaterDiagSigTest"
local SIG_PEM = [==[-----BEGIN PUBLIC KEY-----
MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEEwQ2EKh3e/CRXZF8FOHoP4k3zCRz
efarDTfxfgcDsxxeeee6zv2/rTph1gaz3u38UVJ7mXqpCjUYA5udVTEiNQ==
-----END PUBLIC KEY-----
]==]
local SIG_DER_HEX = "3046022100cd5115976bb8833625c6e7d97eea126dcc7389c03a1d30f5e303eb148c45546a022100cbf00b4286c5e45a97a3a7230f8dc5f6a05b27330ce60cd74b5cb282076104f0"
local SIG_RAW_B64 = "zVEVl2u4gzYlxufZfuoSbcxzicA6HTD14wPrFIxFVGrL8AtChsXkWpejpyMPjcX2oFsnMwzmDNdLXLKCB2EE8A=="
local SIG_BLOB_B64 = "RUNTMSAAAAATBDYQqHd78JFdkXwU4eg/iTfMJHN59qsNN/F+BwOzHF5557rO/b+tOmHWBrPe7fxRUnuZeqkKNRgDm51VMSI1"

local PROBE_NAME = "UpdaterDiagProbe"
local PROBE_FILE = "UpdaterDiagProbe.xml"
local GUID_PLUGIN = "A1 B2 C3 D4 E5 F6 07 18 29 3A 4B 5C 6D 7E 8F 90"
local GUID_COMP   = "90 8F 7E 6D 5C 4B 3A 29 18 07 F6 E5 D4 C3 B2 A1"

-- ------------------------------------------------------------
-- Entorno basico
-- ------------------------------------------------------------
local sep = "/"
pcall(function() sep = GetPathSeparator() or "/" end)
local isWin = (sep == "\\")

local R = {}
local nOk, nFail = 0, 0

local logFile, logPath = nil, nil

local function out(line)
  R[#R + 1] = line
  if logFile then pcall(function() logFile:write(line, "\n"); logFile:flush() end) end
  pcall(Printf, "[Diag] " .. line)
end

-- abre el .log y vuelca lo escrito hasta ahora; a partir de aqui escribe linea a linea
local function openLog(path)
  local f = io.open(path, "wb")
  if not f then return false end
  f:write(table.concat(R, "\n"), "\n")
  f:flush()
  logFile, logPath = f, path
  return true
end
local function ok(msg)   nOk = nOk + 1;     out("[OK]   " .. msg) end
local function fail(msg) nFail = nFail + 1; out("[FAIL] " .. msg) end
local function info(msg) out("       " .. msg) end
local function head(t)   out(""); out("== " .. t .. " ==") end

local function tostr(v)
  local t = type(v)
  if t == "string" or t == "number" or t == "boolean" or t == "nil" then
    return tostring(v)
  end
  return "<" .. t .. ">"
end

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

-- ------------------------------------------------------------
-- Base64 / SHA-256 / versiones (codigo reutilizable en el actualizador)
-- ------------------------------------------------------------
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function b64enc(data)
  local parts = {}
  for i = 1, #data, 3 do
    local a, b, c = data:byte(i, i + 2)
    local v = (a << 16) | ((b or 0) << 8) | (c or 0)
    local c1 = (v >> 18) & 63
    local c2 = (v >> 12) & 63
    local c3 = (v >> 6) & 63
    local c4 = v & 63
    parts[#parts + 1] = B64:sub(c1 + 1, c1 + 1) .. B64:sub(c2 + 1, c2 + 1)
      .. (b and B64:sub(c3 + 1, c3 + 1) or "=")
      .. (c and B64:sub(c4 + 1, c4 + 1) or "=")
  end
  return table.concat(parts)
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
-- ------------------------------------------------------------
local function getPluginPool()
  local okp, pool = pcall(function() return DataPool().Plugins end)
  if okp and pool then return pool end
  return nil
end

local function listPlugins()
  local pool = getPluginPool()
  if not pool then return nil end
  local okc, kids = pcall(function() return pool:Children() end)
  if okc and type(kids) == "table" then return kids end
  return nil
end

local function pget(o, k)
  local okp, v = pcall(function() return o[k] end)
  if okp and v ~= nil then return v end
  okp, v = pcall(function() return o:Get(k) end)
  if okp then return v end
  return nil
end

local function dumpProps(o, label, limit)
  local okc, n = pcall(function() return o:PropertyCount() end)
  if not okc or type(n) ~= "number" then
    info(label .. ": sin PropertyCount")
    return
  end
  local top = math.min(n, limit or 60)
  for i = 0, top - 1 do
    local okn, nm = pcall(function() return o:PropertyName(i) end)
    if okn and nm then
      local okv, v = pcall(function() return o:Get(nm) end)
      info(string.format("%s.%s = %s", label, tostring(nm), okv and printable(tostr(v), 60) or "<err>"))
    end
  end
  info(label .. ": " .. tostring(n) .. " propiedades en total")
end

local function findProbes()
  local found = {}
  for _, p in ipairs(listPlugins() or {}) do
    local nm = pget(p, "Name")
    if type(nm) == "string" and nm:sub(1, #PROBE_NAME) == PROBE_NAME then
      found[#found + 1] = p
    end
  end
  return found
end

local function probeXml(ver)
  local blk = b64enc("return function() end")
  return '<?xml version="1.0" encoding="utf-8"?>\n<GMA3>\n'
    .. '  <UserPlugin Name="' .. PROBE_NAME .. '" Author="Alex Alonso Del Hoyo" Guid="'
    .. GUID_PLUGIN .. '" Version="' .. ver .. '">\n'
    .. '    <ComponentLua Guid="' .. GUID_COMP .. '">\n'
    .. '      <FileContent Size="1">\n'
    .. '        <Block Base64="' .. blk .. '"/>\n'
    .. '      </FileContent>\n'
    .. '    </ComponentLua>\n'
    .. '  </UserPlugin>\n</GMA3>\n'
end

-- ------------------------------------------------------------
-- Ejecucion asincrona (no bloquea el hilo de la consola)
-- ------------------------------------------------------------
local workDir = "."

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
printf 'GET %s HTTP/1.0\r\nHost: %s\r\nUser-Agent: UpdaterDiag\r\nAccept: */*\r\nConnection: close\r\n\r\n' '{PATH}' '{HOST}' | openssl s_client -quiet -connect {HOST}:{PORT} -servername {HOST} > '{RAW}' 2>'{ERR}'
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

local DL_POSIX = [[
rm -f '{OUT}'
if command -v curl >/dev/null 2>&1; then TOOL=curl; curl -fsSL --max-time 25 -o '{OUT}' '{URL}' 2>'{ERR}'; RC=$?
elif command -v wget >/dev/null 2>&1; then TOOL=wget; wget -q -T 25 -O '{OUT}' '{URL}' 2>'{ERR}'; RC=$?
else TOOL=none; RC=127; fi
echo "$TOOL $RC" > '{META}'
]]

local DL_WIN = [[
curl.exe -fsSL --max-time 25 -o "{OUT}" "{URL}" 2>"{ERR}"
(echo curl %ERRORLEVEL%)>"{META}"
]]

local TLS_POSIX = [[
if command -v openssl >/dev/null 2>&1; then
  echo | openssl s_client -connect www.google.com:443 -servername www.google.com > '{OUT}' 2>&1
else
  echo "sin openssl" > '{OUT}'
fi
]]

local TLS_GET_POSIX = [[
if command -v openssl >/dev/null 2>&1; then
  printf 'GET /robots.txt HTTP/1.0\r\nHost: www.google.com\r\nConnection: close\r\n\r\n' | openssl s_client -quiet -connect www.google.com:443 -servername www.google.com > '{OUT}' 2>&1
else
  echo "sin openssl" > '{OUT}'
fi
]]

-- ------------------------------------------------------------
-- Pruebas
-- ------------------------------------------------------------
local function testEntorno()
  head("T1 Entorno")
  info("Updater_Diag " .. DIAG_VERSION .. "  Lua: " .. tostring(_VERSION))
  for _, fn in ipairs({ "HostOS", "HostType", "HostSubType", "Version" }) do
    local okp, v = pcall(function() return _G[fn]() end)
    if okp then ok(fn .. "() = " .. printable(tostr(v), 60))
    else fail(fn .. "() no disponible") end
  end
  local okb, bd = pcall(BuildDetails)
  if okb and type(bd) == "table" then
    local keys = {}
    for k in pairs(bd) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    for _, k in ipairs(keys) do info("BuildDetails." .. k .. " = " .. printable(tostr(bd[k]), 60)) end
  else
    info("BuildDetails() no disponible")
  end
  info("separador de ruta: '" .. sep .. "'  isWin=" .. tostring(isWin))

  local okE = pcall(function()
    local names = {}
    for k in pairs(Enums.PathType) do names[#names + 1] = tostring(k) end
    table.sort(names)
    for _, nm in ipairs(names) do
      local okp, v = pcall(GetPath, Enums.PathType[nm])
      info("PathType." .. nm .. " = " .. (okp and tostr(v) or "<err>"))
    end
  end)
  if not okE then
    for _, nm in ipairs({ "Library", "Textures", "Temp", "Showfiles", "Plugins" }) do
      local okp, v = pcall(function() return GetPath(Enums.PathType[nm]) end)
      info("PathType." .. nm .. " = " .. (okp and tostr(v) or "<err>"))
    end
  end
end

local function testFicheros()
  head("T2 Ficheros y shell")
  local okl, lib = pcall(function() return GetPath(Enums.PathType.Library) end)
  if not okl or type(lib) ~= "string" or lib == "" then
    fail("GetPath(Library) no devuelve ruta; se usara el directorio actual")
    lib = "."
  else
    ok("Library = " .. lib)
  end
  workDir = lib .. sep .. "UpdaterDiag"
  mkdirp(workDir)
  local hostT = "host"
  pcall(function() hostT = tostring(HostType()):gsub("[^%w]", "") end)
  local stamp = "sinfecha"
  pcall(function() stamp = os.date("%Y%m%d_%H%M%S") end)
  local lp = workDir .. sep .. "UpdaterDiag_" .. hostT .. "_" .. stamp .. ".log"
  if openLog(lp) then ok("log abierto: " .. lp) else fail("no se pudo crear el log en " .. lp) end

  local tf = workDir .. sep .. "t2.tmp"
  local w, e = writeFile(tf, "hola")
  if w and readFile(tf) == "hola" then ok("io.open escritura/lectura en " .. workDir)
  else fail("no se puede escribir en " .. workDir .. " (" .. tostring(e) .. ")") end

  local rn = pcall(os.rename, tf, tf .. "2")
  if rn and readFile(tf .. "2") == "hola" then ok("os.rename") else fail("os.rename") end
  local rm = pcall(os.remove, tf .. "2")
  if rm and readFile(tf .. "2") == nil then ok("os.remove") else fail("os.remove") end

  local okx = pcall(os.execute, isWin and "echo x >nul" or "true")
  if okx then ok("os.execute ejecuta") else fail("os.execute no disponible") end

  local pop = shell(isWin and "echo marca" or "echo marca")
  if pop and pop:find("marca", 1, true) then ok("io.popen devuelve salida") else fail("io.popen sin salida") end

  local okd, dl = pcall(DirList, workDir)
  if okd and type(dl) == "table" then ok("DirList(" .. workDir .. "): " .. #dl .. " entradas") else fail("DirList") end

  if not isWin then
    local df = shell("df -k '" .. workDir .. "' 2>&1 | tail -n 2")
    info("df: " .. printable((df or ""):gsub("\n", " | "), 140))
  end
end

local function testHerramientas()
  head("T3 Herramientas del sistema")
  local o
  if isWin then
    o = shell("where curl.exe 2>nul & where certutil 2>nul & where tar 2>nul & where powershell 2>nul & ver")
  else
    o = shell([[for t in curl wget openssl sha256sum sha1sum unzip tar busybox gzip ssl_client; do p=$(command -v $t 2>/dev/null) && echo "$t=$p"; done; ls -l /bin/wget /usr/bin/wget /usr/bin/ssl_client /bin/ssl_client 2>&1 | head -n 6; echo '--openssl--'; openssl version 2>&1 | head -n 1; echo '--wget--'; (wget --help 2>&1 | head -n 3); echo '--certs--'; ls -d /etc/ssl/certs /etc/ssl/cert.pem /etc/pki/tls/certs /etc/ca-certificates 2>&1 | head -n 6; echo '--uname--'; uname -a; cat /etc/os-release 2>/dev/null | head -n 3]])
  end
  if not o or o == "" then fail("no se pudo ejecutar el sondeo de herramientas"); return end
  for line in o:gmatch("[^\r\n]+") do info(printable(line, 120)) end
end

local function testHash()
  head("T4 SHA-256")
  local vec = {
    { "", "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855" },
    { "abc", "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" },
  }
  for _, v in ipairs(vec) do
    local got = sha256(v[1])
    if got == v[2] then ok("SHA-256 Lua puro, vector '" .. v[1] .. "'") else fail("SHA-256 Lua puro, vector '" .. v[1] .. "' = " .. got) end
  end
  local big = string.rep("grandMA3 ", 5400) -- ~48 KB
  local c0 = os.clock()
  local hb = sha256(big)
  local dt = os.clock() - c0
  info(string.format("SHA-256 Lua de %d bytes: %.2f s de CPU", #big, dt))

  local tf = workDir .. sep .. "hash_test.bin"
  writeFile(tf, "abc")
  local th, tool = toolHash(tf)
  if th == vec[2][2] then ok("hash por herramienta (" .. tool .. ") coincide")
  else fail("hash por herramienta (" .. tool .. ") = " .. tostring(th)) end
  writeFile(tf, big)
  local th2 = toolHash(tf)
  if th2 == hb then ok("hash de 48 KB coincide entre Lua y herramienta")
  else info("hash 48 KB: Lua=" .. hb .. " herramienta=" .. tostring(th2)) end
  os.remove(tf)
end

local function testVersiones()
  head("T5 Comparador de versiones (4 componentes)")
  local cases = {
    { "1.4.4.0", "1.4.4.0", 0 },
    { "1.4.4.0", "1.4.10.0", -1 },
    { "2.5.1.1", "2.5.1", 1 },
    { "2.5.0.0", "2.5.1.1", -1 },
    { "10.0.0.0", "9.9.9.9", 1 },
  }
  local bad = 0
  for _, c in ipairs(cases) do
    if vercmp(c[1], c[2]) ~= c[3] then
      bad = bad + 1
      fail("vercmp(" .. c[1] .. "," .. c[2] .. ") esperado " .. c[3])
    end
  end
  if bad == 0 then ok("vercmp: " .. #cases .. " casos") end
end

local function reportDownloaded(id, outF, label)
  local size = fileSize(outF) or 0
  local data = readFile(outF) or ""
  ok(string.format("%s: %s, %d bytes", id, label, size))
  info("  inicio: " .. printable(data, 60))
  local th, tname = toolHash(outF)
  if #data <= 100000 then
    local lh = sha256(data)
    if th and th == lh then info("  SHA-256 Lua = " .. tname .. " (" .. lh:sub(1, 16) .. "...)")
    else info("  SHA-256 Lua=" .. lh:sub(1, 16) .. "... herramienta=" .. tostring(th)) end
  else
    info("  SHA-256 " .. tostring(tname) .. " = " .. tostring(th))
  end
end

local function testDescarga(extraUrl, forceOpenssl)
  head("T6 Descarga HTTPS no bloqueante")
  local urls = {}
  for _, u in ipairs(TEST_URLS) do urls[#urls + 1] = u end
  if extraUrl and extraUrl ~= "" then urls[#urls + 1] = { id = "url_usuario", url = extraUrl } end

  local useOpenssl = false
  if not isWin then
    local hasCurl = hasTool("curl")
    useOpenssl = forceOpenssl or ((not hasCurl) and hasTool("openssl"))
    info("curl=" .. tostring(hasCurl) .. "  metodo: " .. (useOpenssl and "openssl s_client + GET" or "curl/wget"))
  else
    info("metodo: curl.exe")
  end

  for _, u in ipairs(urls) do
    local outF = workDir .. sep .. u.id .. ".bin"
    local errF = workDir .. sep .. u.id .. ".err"
    local metaF = workDir .. sep .. u.id .. ".meta"
    os.remove(outF); os.remove(errF); os.remove(metaF)
    info(u.id .. ": " .. u.url)
    if useOpenssl then
      local okf, msg = fetchOpenssl(u.id, u.url, outF)
      if okf then reportDownloaded(u.id, outF, msg) else fail(u.id .. ": " .. msg) end
    else
      local vars = { OUT = outF, ERR = errF, META = metaF, URL = u.url }
      local done, launchSecs, waited = runAsync("dl_" .. u.id, DL_POSIX, DL_WIN, vars, TIMEOUT)
      info(string.format("  lanzado en %d s (0-1 = no bloquea), espera %.1f s", launchSecs, waited))
      if not done then
        fail(u.id .. ": sin respuesta en " .. TIMEOUT .. " s")
      else
        local meta = readFile(metaF) or ""
        local tool, rc = meta:match("(%S+)%s+(%S+)")
        local size = fileSize(outF)
        local err = readFile(errF) or ""
        if rc == "0" and size and size > 0 then
          reportDownloaded(u.id, outF, tostring(tool) .. " rc=0")
        else
          fail(string.format("%s: %s rc=%s size=%s", u.id, tostring(tool), tostring(rc), tostring(size)))
          if err ~= "" then info("  stderr: " .. printable(err:gsub("[\r\n]+", " | "), 200)) end
        end
      end
    end
  end

  if not isWin then
    local outF = workDir .. sep .. "tls_probe.txt"
    os.remove(outF)
    local done = runAsync("tls", TLS_POSIX, "", { OUT = outF }, TIMEOUT)
    if done then
      local t = readFile(outF) or ""
      local code, txt = t:match("Verify return code: (%d+) %(([^)]*)%)")
      if code == "0" then ok("TLS verificado con el almacen de CA del sistema (" .. txt .. ")")
      elseif code then info("TLS: sin almacen de CA utilizable (verify code " .. code .. ": " .. txt .. ")")
      else info("openssl s_client: " .. printable(t:gsub("[\r\n]+", " | "), 160)) end
    end
  end
end

local PS_VERIFY = [==[
$ErrorActionPreference = 'Stop'
try {
  $blob = [Convert]::FromBase64String('{BLOB}')
  $sig = [Convert]::FromBase64String('{SIGRAW}')
  $key = [System.Security.Cryptography.CngKey]::Import($blob, [System.Security.Cryptography.CngKeyBlobFormat]::EccPublicBlob)
  $ec = New-Object System.Security.Cryptography.ECDsaCng($key)
  $alg = [System.Security.Cryptography.HashAlgorithmName]::SHA256
  $good = $ec.VerifyData([IO.File]::ReadAllBytes('{MSG}'), $sig, $alg)
  $bad = $ec.VerifyData([IO.File]::ReadAllBytes('{BAD}'), $sig, $alg)
  Write-Output ("GOOD=$good BAD=$bad")
} catch { Write-Output ("ERROR: " + $_.Exception.Message) }
]==]

local function testFirma()
  head("T9 Verificacion de firma ECDSA P-256")
  local msg = workDir .. sep .. "sig_msg.txt"
  local bad = workDir .. sep .. "sig_bad.txt"
  local res = workDir .. sep .. "sig_res.txt"
  writeFile(msg, SIG_MSG)
  writeFile(bad, SIG_MSG .. "x")
  os.remove(res)
  if isWin then
    local ps1 = workDir .. sep .. "sig_verify.ps1"
    writeFile(ps1, render(PS_VERIFY, { BLOB = SIG_BLOB_B64, SIGRAW = SIG_RAW_B64, MSG = msg, BAD = bad }))
    local done, _, waited = runAsync("sigcheck", "", 'powershell -NoProfile -ExecutionPolicy Bypass -File "{PS1}" > "{RES}" 2>&1',
      { PS1 = ps1, RES = res }, TIMEOUT)
    local t = readFile(res) or ""
    if done and t:find("GOOD=True", 1, true) and t:find("BAD=False", 1, true) then
      ok(string.format("PowerShell ECDsaCng: firma valida OK y alterada rechazada (%.1f s)", waited))
    else
      fail("PowerShell ECDsaCng: " .. printable(t:gsub("[\r\n]+", " | "), 200))
    end
  else
    local pub = workDir .. sep .. "sig_pub.pem"
    local sig = workDir .. sep .. "sig.der"
    writeFile(pub, SIG_PEM)
    writeFile(sig, hex2bin(SIG_DER_HEX))
    local done = runAsync("sigcheck", [[
openssl dgst -sha256 -verify '{PUB}' -signature '{SIG}' '{MSG}' > '{RES}' 2>&1
openssl dgst -sha256 -verify '{PUB}' -signature '{SIG}' '{BAD}' >> '{RES}' 2>&1
]], "", { PUB = pub, SIG = sig, MSG = msg, BAD = bad, RES = res }, TIMEOUT)
    local t = readFile(res) or ""
    if done and t:find("Verified OK", 1, true) and t:lower():find("verification failure", 1, true) then
      ok("openssl dgst -verify: firma valida OK y alterada rechazada")
    else
      fail("openssl dgst -verify: " .. printable(t:gsub("[\r\n]+", " | "), 200))
    end
  end
end

local function testPlugins()
  head("T7 Plugins instalados")
  local kids = listPlugins()
  if not kids then fail("DataPool().Plugins no accesible"); return end
  ok("pool de plugins: " .. #kids .. " plugins")
  for i, p in ipairs(kids) do
    if i > 40 then info("..."); break end
    info(string.format("No=%s Name=%s Version=%s Author=%s", tostr(pget(p, "No")),
      printable(tostr(pget(p, "Name")), 40), printable(tostr(pget(p, "Version")), 16),
      printable(tostr(pget(p, "Author")), 24)))
  end

  -- este mismo plugin: aqui deberian verse Version/Guid
  local okm, me = pcall(function() return myHandle:Parent() end)
  if okm and me then
    info("--- propiedades de ESTE plugin (Version/Guid?) ---")
    dumpProps(me, "self", 60)
    local okc, comps = pcall(function() return me:Children() end)
    if okc and type(comps) == "table" and comps[1] then
      info("--- primer componente de este plugin ---")
      dumpProps(comps[1], "comp1", 40)
    end
  else
    info("myHandle:Parent() no disponible")
  end
  if kids[1] then
    info("--- primer plugin del pool ---")
    dumpProps(kids[1], "first", 40)
  end
end

local function cleanupProbes()
  for _, p in ipairs(findProbes()) do
    local no = pget(p, "No")
    pcall(Cmd, "Delete Plugin " .. tostr(no) .. " /NoConfirmation")
  end
  wait(1)
end

local function testImport()
  head("T8 Import en slot libre (modifica el show: usa un show de prueba)")
  local pool = getPluginPool()
  if not pool then fail("sin pool de plugins"); return end
  local libDir = (GetPath(Enums.PathType.Library))
  local dirPlugins = libDir .. sep .. "datapools" .. sep .. "plugins"
  local okc, cpl = pcall(function() return GetPath(Enums.PathType.CustomPluginLibrary) end)
  if okc and type(cpl) == "string" and cpl ~= "" then
    dirPlugins = cpl
    info("usando PathType.CustomPluginLibrary = " .. cpl)
  else
    info("CustomPluginLibrary no disponible; se usa " .. dirPlugins)
  end
  mkdirp(dirPlugins)

  local maxNo = 0
  for _, p in ipairs(listPlugins() or {}) do
    local n = tonumber(pget(p, "No"))
    if n and n > maxNo then maxNo = n end
  end
  local N = maxNo + 1
  info("slot de prueba: Plugin " .. N)

  local function putFiles(ver)
    local xml = probeXml(ver)
    local a = writeFile(dirPlugins .. sep .. PROBE_FILE, xml)
    local b = writeFile(libDir .. sep .. PROBE_FILE, xml)
    return a, b
  end
  local a, b = putFiles("1.0.0.0")
  info("XML de sonda escrito: datapools/plugins=" .. tostring(a) .. " library=" .. tostring(b))

  local cands = {
    { id = "C1", text = 'Import Library "' .. PROBE_FILE .. '" At Plugin ' .. N .. ' /NoConfirmation' },
    { id = "C2", text = 'Import Plugin ' .. N .. ' Library "' .. PROBE_FILE .. '" /NoConfirmation' },
    { id = "C3", lua = true },
    { id = "C4", text = 'Import "' .. PROBE_FILE .. '" At Plugin ' .. N .. ' /NoConfirmation' },
  }

  local winner
  for _, c in ipairs(cands) do
    cleanupProbes()
    local desc = c.text or ("pool:Create(" .. N .. "):Import(dirPlugins, file)")
    local okc, res
    if c.lua then
      okc, res = pcall(function()
        local obj = pool:Create(N)
        return obj:Import(dirPlugins, PROBE_FILE)
      end)
    else
      okc, res = pcall(Cmd, c.text)
    end
    wait(1.5)
    local found = findProbes()
    if #found > 0 then
      ok(c.id .. " funciona: " .. desc .. "  (retorno: " .. printable(tostr(res), 40) .. ")")
      winner = c
      info("version tras 1er import: " .. printable(tostr(pget(found[1], "Version")), 30))
      dumpProps(found[1], "probe", 30)
      break
    else
      info(c.id .. " sin efecto: " .. desc .. "  (pcall=" .. tostring(okc) .. ", retorno: " .. printable(tostr(res), 60) .. ")")
      pcall(Cmd, "Delete Plugin " .. N .. " /NoConfirmation")
      wait(0.5)
    end
  end

  if not winner then
    fail("ningun metodo de Import creo el plugin; revisa System Monitor para el feedback")
  else
    -- reimportar misma GUID con version nueva
    putFiles("1.0.1.0")
    local obj1 = findProbes()[1]
    if winner.lua then
      pcall(function() return obj1:Import(dirPlugins, PROBE_FILE) end)
    else
      pcall(Cmd, winner.text)
    end
    wait(2)
    local found = findProbes()
    local vers = {}
    for _, p in ipairs(found) do vers[#vers + 1] = printable(tostr(pget(p, "Version")), 20) end
    if #found == 1 then
      ok("reimportar misma GUID: 1 plugin (sobrescribe), Version=" .. (vers[1] or "?"))
    elseif #found > 1 then
      fail("reimportar misma GUID DUPLICA el plugin (" .. #found .. "): " .. table.concat(vers, ","))
    else
      fail("tras reimportar no hay ningun plugin de sonda")
    end
  end

  cleanupProbes()
  os.remove(dirPlugins .. sep .. PROBE_FILE)
  os.remove(libDir .. sep .. PROBE_FILE)
  if #findProbes() == 0 then ok("sonda eliminada del show") else fail("la sonda sigue en el pool: borrala a mano (" .. PROBE_NAME .. ")") end
end

-- ------------------------------------------------------------
-- Principal
-- ------------------------------------------------------------
local function main(displayHandle, argument)
  argument = tostring(argument or "")
  local doImport = argument:lower():find("import", 1, true) ~= nil
  local extraUrl = argument:match("url=(%S+)")
  local forceOpenssl = argument:lower():find("forceopenssl", 1, true) ~= nil

  out("Updater_Diag " .. DIAG_VERSION .. "  argumento: '" .. argument .. "'")
  local steps = { testEntorno, testFicheros, testHerramientas, testHash, testVersiones }
  for _, fn in ipairs(steps) do
    local okp, err = xpcall(fn, debug.traceback)
    if not okp then fail("excepcion: " .. printable(tostr(err), 300)) end
  end
  local okp, err = xpcall(function() testDescarga(extraUrl, forceOpenssl) end, debug.traceback)
  if not okp then fail("excepcion en descarga: " .. printable(tostr(err), 300)) end
  okp, err = xpcall(testFirma, debug.traceback)
  if not okp then fail("excepcion en firma: " .. printable(tostr(err), 300)) end
  okp, err = xpcall(testPlugins, debug.traceback)
  if not okp then fail("excepcion en plugins: " .. printable(tostr(err), 300)) end
  if doImport then
    okp, err = xpcall(testImport, debug.traceback)
    if not okp then fail("excepcion en import: " .. printable(tostr(err), 300)) end
  else
    head("T8 Import")
    info("omitido. Ejecuta: Call Plugin <n> \"import\" (en un show de prueba)")
  end

  head("Resumen")
  out(string.format("OK=%d  FAIL=%d", nOk, nFail))
  local report = logPath
  if not report then
    -- sin log abierto: ultimo intento de volcar todo en un fichero
    report = workDir .. sep .. "UpdaterDiag_fallback.log"
    writeFile(report, table.concat(R, "\n") .. "\n")
  end
  out("LOG: " .. tostring(report))
  if logFile then pcall(function() logFile:close() end); logFile = nil end

  pcall(MessageBox, {
    title = "Updater Diag " .. DIAG_VERSION,
    message = string.format("OK=%d  FAIL=%d\nLog: %s", nOk, nFail, tostring(report)),
    commands = { { value = 1, name = "OK" } },
  })
end

return main
