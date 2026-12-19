---------------------------------------------------------------------------------------------
--   A     L      EEEEE  X   X          A     L      OOO   N   N   SSS   OOO
--  A A    L      E       X X          A A    L     O   O  NN  N  S     O   O
-- AAAAA   L      EEEE     X          AAAAA   L     O   O  N N N   SSS  O   O
-- A   A   L      E       X X         A   A   L     O   O  N  NN      S O   O
-- A   A   LLLLL  EEEEE  X   X        A   A   LLLLL  OOO   N   N  SSSS   OOO
---------------------------------------------------------------------------------------------
---------------------------------------------------------------------------------------------
-- ALEXALONSO - GRANDMA3 PLUGINS
---------------------------------------------------------------------------------------------
---------------------------------------------------------------------------------------------
---------------------------------------------------------------------------------------------
-- PLUGIN PROTECTION & LEGAL NOTICE ---------------------------------------------------------
---------------------------------------------------------------------------------------------
-- PROTECTED PLUGIN
--
-- This plugin, including its source code, structure, logic, algorithms,
-- functions, components and associated materials, is proprietary and
-- protected by applicable intellectual property.
--
-- UNAUTHORIZED COPYING, CLONING, REPRODUCTION, MODIFICATION, DECOMPILATION,
-- DISASSEMBLY, REVERSE ENGINEERING OR REDISTRIBUTION OF THIS PLUGIN,
-- IN WHOLE OR IN PART, IS STRICTLY PROHIBITED.
--
-- No person or entity is permitted to extract, replicate, reproduce,
-- modify, distribute, sublicense, sell, lease, share, publish or otherwise
-- make this plugin, its code or any of its components available to third
-- parties without the prior express written authorization of the author.
--
-- Any attempt to bypass, remove, disable, manipulate or circumvent plugin
-- protection mechanisms, licensing restrictions, hardware identification
-- checks or other security measures is strictly prohibited.
--
-- ACCESS TO OR USE OF THIS PLUGIN DOES NOT GRANT ANY OWNERSHIP RIGHTS,
-- LICENSE RIGHTS OR PERMISSION TO COPY, MODIFY OR DISTRIBUTE ITS CONTENT.
--
-- By accessing or using this plugin, you acknowledge and agree to comply
-- with all applicable licensing terms.
---------------------------------------------------------------------------------------------
---------------------------------------------------------------------------------------------
-- AUTHOR & CONTACT -------------------------------------------------------------------------
---------------------------------------------------------------------------------------------
-- Author: Alex Alonso Del Hoyo
-- Email: admin@alexalonso.design
-- Website: https://www.alexalonso.design
--
-- Unauthorized reproduction, modification or distribution is strictly prohibited.
---------------------------------------------------------------------------------------------

-- ============================================================
-- Alonso Plugins  (Alex Alonso Del Hoyo)
-- Actualiza los plugins propios desde un catalogo estatico firmado.
-- Argumentos: (vacio)=ventana | "list" | "check" | "update all" | "update <id>"
-- ============================================================
local pluginName = select(1, ...)
local componentName = select(2, ...)
local signalTable = select(3, ...)
local myHandle = select(4, ...)

local UPD_VERSION = "0.5.0"
local SELF_ID = "plugin-updater"
local BASE_URL = "https://alex-aloonso.github.io/grandma3-plugins"
local PUB_PEM = [==[-----BEGIN PUBLIC KEY-----
MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAET9MBpVFTArQnIO9k/BXxbtxyGKS3
1172hqqlaT+mawuXaizaXgp5cSeN2hstgdTj5nk9oVHjSRUZWwppOLm6pg==
-----END PUBLIC KEY-----]==]
local PUB_CNG = "RUNTMSAAAABP0wGlUVMCtCcg72T8FfFu3HIYpLfXXvaGqqVpP6ZrC5dqLNpeCnlxJ43aGy2B1OPmeT2hUeNJFRlbCmk4ubqm"
local TIMEOUT = 40
local LICENSE_URL = "https://script.google.com/macros/s/AKfycbxmeZhp9jrGHKKdKgSCafAfO77x574DsgJABoCAOTgj9oBDcjsUVaK3MJhykSoxoh_R/exec"       -- servidor de licencias (Apps Script); vacio = sin plugins de licencia
local LICENSE_VAR = "AlonsoPlugins_RegisteredLicense"
local PREMIUM_CACHE_DAYS = 14               -- copia local del catalogo de licencia para verlo sin conexion
local function licenseEnabled() return LICENSE_URL:sub(1, 8) == "https://" end

local sep = "/"
pcall(function() sep = GetPathSeparator() or "/" end)
local isWin = (sep == "\\")
local workDir = "."
local dirPlugins = "."
local libRoot = "."
local logFile = nil
-- estado compartido entre ejecuciones
local S = rawget(_G, "PluginUpdaterState") or {}
rawset(_G, "PluginUpdaterState", S)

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
printf 'GET %s HTTP/1.0\r\nHost: %s\r\nUser-Agent: PluginUpdater\r\nAccept: */*\r\nConnection: close\r\n\r\n' '{PATH}' '{HOST}' | openssl s_client -quiet {VERIFY} -connect {HOST}:{PORT} -servername {HOST} > '{RAW}' 2>'{ERR}'
]]

-- descarga https con openssl s_client + GET HTTP/1.0 (cabeceras y cuerpo se separan en Lua)
local function dechunk(s)
  local out, i = {}, 1
  while true do
    local a, b, size = s:find("^(%x+)[^\n]*\n", i)
    if not a then return table.concat(out) end
    local n = tonumber(size, 16) or 0
    if n == 0 then return table.concat(out) end
    out[#out + 1] = s:sub(b + 1, b + n)
    i = b + n + 1
    if s:sub(i, i + 1) == "\r\n" then i = i + 2 elseif s:sub(i, i) == "\n" then i = i + 1 end
  end
end

local function urlEncode(s)
  return (tostring(s):gsub("[^%w%-_%.~]", function(c) return string.format("%%%02X", c:byte()) end))
end

-- caFile (opcional): verifica el certificado del servidor y su nombre (necesario si se envia la licencia)
local function fetchOpenssl(id, url, outF, caFile)
  local cur = url
  for hop = 0, 4 do
    local scheme, host, port, path = parseUrl(cur)
    if scheme ~= "https" then return false, "solo https: " .. tostring(cur) end
    if cur:find("'", 1, true) then return false, "url con comilla simple" end
    local raw = workDir .. sep .. id .. ".raw"
    local err = workDir .. sep .. id .. ".sslerr"
    os.remove(raw); os.remove(err)
    local verify = caFile and ("-verify_return_error -verify_hostname '" .. host .. "' -CAfile '" .. caFile .. "'") or ""
    local done, launchSecs, waited = runAsync("ossl_" .. id .. "_" .. hop, OPENSSL_GET, "",
      { HOST = host, PORT = port, PATH = path, RAW = raw, ERR = err, VERIFY = verify }, TIMEOUT)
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
      local cl = tonumber(hdr(head, "content-length"))
      if te and te:lower():find("chunked", 1, true) then body = dechunk(body); cl = nil end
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

-- raices publicas de Google Trust Services (mismas que usa ShowCloud en consola)
local GOOGLE_CA = [==[
-----BEGIN CERTIFICATE-----
MIIFVzCCAz+gAwIBAgINAgPlk28xsBNJiGuiFzANBgkqhkiG9w0BAQwFADBHMQsw
CQYDVQQGEwJVUzEiMCAGA1UEChMZR29vZ2xlIFRydXN0IFNlcnZpY2VzIExMQzEU
MBIGA1UEAxMLR1RTIFJvb3QgUjEwHhcNMTYwNjIyMDAwMDAwWhcNMzYwNjIyMDAw
MDAwWjBHMQswCQYDVQQGEwJVUzEiMCAGA1UEChMZR29vZ2xlIFRydXN0IFNlcnZp
Y2VzIExMQzEUMBIGA1UEAxMLR1RTIFJvb3QgUjEwggIiMA0GCSqGSIb3DQEBAQUA
A4ICDwAwggIKAoICAQC2EQKLHuOhd5s73L+UPreVp0A8of2C+X0yBoJx9vaMf/vo
27xqLpeXo4xL+Sv2sfnOhB2x+cWX3u+58qPpvBKJXqeqUqv4IyfLpLGcY9vXmX7w
Cl7raKb0xlpHDU0QM+NOsROjyBhsS+z8CZDfnWQpJSMHobTSPS5g4M/SCYe7zUjw
TcLCeoiKu7rPWRnWr4+wB7CeMfGCwcDfLqZtbBkOtdh+JhpFAz2weaSUKK0Pfybl
qAj+lug8aJRT7oM6iCsVlgmy4HqMLnXWnOunVmSPlk9orj2XwoSPwLxAwAtcvfaH
szVsrBhQf4TgTM2S0yDpM7xSma8ytSmzJSq0SPly4cpk9+aCEI3oncKKiPo4Zor8
Y/kB+Xj9e1x3+naH+uzfsQ55lVe0vSbv1gHR6xYKu44LtcXFilWr06zqkUspzBmk
MiVOKvFlRNACzqrOSbTqn3yDsEB750Orp2yjj32JgfpMpf/VjsPOS+C12LOORc92
wO1AK/1TD7Cn1TsNsYqiA94xrcx36m97PtbfkSIS5r762DL8EGMUUXLeXdYWk70p
aDPvOmbsB4om3xPXV2V4J95eSRQAogB/mqghtqmxlbCluQ0WEdrHbEg8QOB+DVrN
VjzRlwW5y0vtOUucxD/SVRNuJLDWcfr0wbrM7Rv1/oFB2ACYPTrIrnqYNxgFlQID
AQABo0IwQDAOBgNVHQ8BAf8EBAMCAYYwDwYDVR0TAQH/BAUwAwEB/zAdBgNVHQ4E
FgQU5K8rJnEaK0gnhS9SZizv8IkTcT4wDQYJKoZIhvcNAQEMBQADggIBAJ+qQibb
C5u+/x6Wki4+omVKapi6Ist9wTrYggoGxval3sBOh2Z5ofmmWJyq+bXmYOfg6LEe
QkEzCzc9zolwFcq1JKjPa7XSQCGYzyI0zzvFIoTgxQ6KfF2I5DUkzps+GlQebtuy
h6f88/qBVRRiClmpIgUxPoLW7ttXNLwzldMXG+gnoot7TiYaelpkttGsN/H9oPM4
7HLwEXWdyzRSjeZ2axfG34arJ45JK3VmgRAhpuo+9K4l/3wV3s6MJT/KYnAK9y8J
ZgfIPxz88NtFMN9iiMG1D53Dn0reWVlHxYciNuaCp+0KueIHoI17eko8cdLiA6Ef
MgfdG+RCzgwARWGAtQsgWSl4vflVy2PFPEz0tv/bal8xa5meLMFrUKTX5hgUvYU/
Z6tGn6D/Qqc6f1zLXbBwHSs09dR2CQzreExZBfMzQsNhFRAbd03OIozUhfJFfbdT
6u9AWpQKXCBfTkBdYiJ23//OYb2MI3jSNwLgjt7RETeJ9r/tSQdirpLsQBqvFAnZ
0E6yove+7u7Y/9waLd64NnHi/Hm3lCXRSHNboTXns5lndcEZOitHTtNCjv0xyBZm
2tIMPNuzjsmhDYAPexZ3FL//2wmUspO8IFgV6dtxQ/PeEMMA3KgqlbbC1j+Qa3bb
bP6MvPJwNQzcmRk13NfIRmPVNnGuV/u3gm3c
-----END CERTIFICATE-----
-----BEGIN CERTIFICATE-----
MIICCTCCAY6gAwIBAgINAgPluILrIPglJ209ZjAKBggqhkjOPQQDAzBHMQswCQYD
VQQGEwJVUzEiMCAGA1UEChMZR29vZ2xlIFRydXN0IFNlcnZpY2VzIExMQzEUMBIG
A1UEAxMLR1RTIFJvb3QgUjMwHhcNMTYwNjIyMDAwMDAwWhcNMzYwNjIyMDAwMDAw
WjBHMQswCQYDVQQGEwJVUzEiMCAGA1UEChMZR29vZ2xlIFRydXN0IFNlcnZpY2Vz
IExMQzEUMBIGA1UEAxMLR1RTIFJvb3QgUjMwdjAQBgcqhkjOPQIBBgUrgQQAIgNi
AAQfTzOHMymKoYTey8chWEGJ6ladK0uFxh1MJ7x/JlFyb+Kf1qPKzEUURout736G
jOyxfi//qXGdGIRFBEFVbivqJn+7kAHjSxm65FSWRQmx1WyRRK2EE46ajA2ADDL2
4CejQjBAMA4GA1UdDwEB/wQEAwIBhjAPBgNVHRMBAf8EBTADAQH/MB0GA1UdDgQW
BBTB8Sa6oC2uhYHP0/EqEr24Cmf9vDAKBggqhkjOPQQDAwNpADBmAjEA9uEglRR7
VKOQFhG/hMjqb2sXnh5GmCCbn9MN2azTL818+FsuVbu/3ZL3pAzcMeGiAjEA/Jdm
ZuVDFhOD3cffL74UOO0BzrEXGhF16b0DjyZ+hOXJYKaV11RZt+cRLInUue4X
-----END CERTIFICATE-----
-----BEGIN CERTIFICATE-----
MIICCTCCAY6gAwIBAgINAgPlwGjvYxqccpBQUjAKBggqhkjOPQQDAzBHMQswCQYD
VQQGEwJVUzEiMCAGA1UEChMZR29vZ2xlIFRydXN0IFNlcnZpY2VzIExMQzEUMBIG
A1UEAxMLR1RTIFJvb3QgUjQwHhcNMTYwNjIyMDAwMDAwWhcNMzYwNjIyMDAwMDAw
WjBHMQswCQYDVQQGEwJVUzEiMCAGA1UEChMZR29vZ2xlIFRydXN0IFNlcnZpY2Vz
IExMQzEUMBIGA1UEAxMLR1RTIFJvb3QgUjQwdjAQBgcqhkjOPQIBBgUrgQQAIgNi
AATzdHOnaItgrkO4NcWBMHtLSZ37wWHO5t5GvWvVYRg1rkDdc/eJkTBa6zzuhXyi
QHY7qca4R9gq55KRanPpsXI5nymfopjTX15YhmUPoYRlBtHci8nHc8iMai/lxKvR
HYqjQjBAMA4GA1UdDwEB/wQEAwIBhjAPBgNVHRMBAf8EBTADAQH/MB0GA1UdDgQW
BBSATNbrdP9JNqPV2Py1PsVq8JQdjDAKBggqhkjOPQQDAwNpADBmAjEA6ED/g94D
9J+uHXqnLrmvT/aDHQ4thQEd0dlq7A/Cr8deVl5c1RxYIigL9zC2L7F8AjEA8GE8
p/SgguMh1YQdc4acLa/KNJvxn7kjNuK8YAOdgLOaVsjh4rsUecrNIdSUtUlD
-----END CERTIFICATE-----
]==]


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
  libRoot = lib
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

local function caFile()
  local f = workDir .. sep .. "google_ca.pem"
  if fileSize(f) ~= #GOOGLE_CA then writeFile(f, GOOGLE_CA) end
  return f
end

-- secure = true: se envia la licencia, asi que el certificado del servidor se verifica siempre
local function fetchRaw(id, url, outF, secure)
  os.remove(outF)
  -- la URL va entre comillas en el script: solo se prohiben las que las romperian (en .bat el % se duplica)
  if url:find("[%s'\"]") then return false, "url no valida" end
  local urlSh = isWin and (url:gsub("%%", "%%%%")) or url
  if HAS_CURL == nil then HAS_CURL = hasTool(isWin and "curl.exe" or "curl") end
  if HAS_CURL then
    local meta = workDir .. sep .. id .. ".meta"
    local err = workDir .. sep .. id .. ".err"
    os.remove(meta)
    local done = runAsync("dl_" .. id, DL_POSIX, DL_WIN, { OUT = outF, URL = urlSh, ERR = err, META = meta }, TIMEOUT)
    if not done then return false, "sin respuesta en " .. TIMEOUT .. " s" end
    local rc = tonumber((readFile(meta) or ""):match("%-?%d+"))
    if rc ~= 0 or (fileSize(outF) or 0) == 0 then
      return false, "curl rc=" .. tostring(rc) .. " " .. printable((readFile(err) or ""):gsub("[\r\n]+", " "), 120)
    end
    return true
  end
  return fetchOpenssl(id, url, outF, secure and caFile() or nil)
end

-- cualquier fallo de descarga se reduce a "NET": nada de URL ni host en popups ni en el log
local function fetch(id, url, outF, secure)
  local ok, e = fetchRaw(id, url, outF, secure)
  if ok then return true end
  if e == "url no valida" then return false, e end
  return false, "NET"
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

-- ------------------------------------------------------------
-- Licencia (opcional): sin ella solo se ven los plugins libres; con ella, ademas, los que cubre su ProductID
-- ------------------------------------------------------------
local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

local function licenseFile() return workDir .. sep .. "license.txt" end

local function loadLicenseKey()
  local k = ""
  pcall(function() k = trim(GetVar(GlobalVars(), LICENSE_VAR) or "") end)
  if k == "" then k = trim(readFile(licenseFile()) or "") end
  return k
end

local function saveLicenseKey(k)
  k = trim(k)
  pcall(function() SetVar(GlobalVars(), LICENSE_VAR, k) end)
  if k == "" then os.remove(licenseFile()) else writeFile(licenseFile(), k .. "\n") end
end

local PS_VERIFY_BATCH = [==[
$ErrorActionPreference = 'Stop'
$dir = '{DIR}'
try {
  $blob = [Convert]::FromBase64String('{BLOB}')
  $key = [System.Security.Cryptography.CngKey]::Import($blob, [System.Security.Cryptography.CngKeyBlobFormat]::EccPublicBlob)
  $ec = New-Object System.Security.Cryptography.ECDsaCng($key)
  for ($i = 1; $i -le {N}; $i++) {
    try {
      $sig = [IO.File]::ReadAllBytes("$dir\prem_$i.sig")
      $msg = [IO.File]::ReadAllBytes("$dir\prem_$i.msg")
      if ($ec.VerifyData($msg, $sig, [System.Security.Cryptography.HashAlgorithmName]::SHA256)) { Write-Output "GOOD=$i" }
    } catch { }
  }
} catch { Write-Output ("ERROR: " + $_.Exception.Message) }
Write-Output "END"
]==]

local PREM_SH = [==[
i=1
while [ $i -le {N} ]; do
  if openssl dgst -sha256 -verify '{PUB}' -signature '{DIR}/prem_'$i'.der' '{DIR}/prem_'$i'.msg' >/dev/null 2>&1; then echo "GOOD=$i"; fi
  i=$((i+1))
done > '{RES}'
echo END >> '{RES}'
]==]

-- verifica la firma de cada fila (un solo proceso externo); devuelve {[i]=true} de las filas validas
local function verifyBatch(msgs, raws, ders)
  local n, good = #msgs, {}
  if n == 0 then return good end
  local res = workDir .. sep .. "prem_verify.txt"
  os.remove(res)
  for i = 1, n do writeFile(workDir .. sep .. "prem_" .. i .. ".msg", msgs[i]) end
  local done
  if isWin then
    for i = 1, n do writeFile(workDir .. sep .. "prem_" .. i .. ".sig", b64dec(raws[i])) end
    local ps1 = workDir .. sep .. "verify_batch.ps1"
    writeFile(ps1, render(PS_VERIFY_BATCH, { DIR = workDir, BLOB = PUB_CNG, N = tostring(n) }))
    done = runAsync("verifyb", "", 'powershell -NoProfile -ExecutionPolicy Bypass -File "{PS1}" > "{RES}" 2>&1',
      { PS1 = ps1, RES = res }, TIMEOUT)
  else
    local pub = workDir .. sep .. "pub.pem"
    writeFile(pub, PUB_PEM)
    for i = 1, n do writeFile(workDir .. sep .. "prem_" .. i .. ".der", b64dec(ders[i])) end
    done = runAsync("verifyb", PREM_SH, "", { N = tostring(n), PUB = pub, DIR = workDir, RES = res }, TIMEOUT)
  end
  local t = done and (readFile(res) or "") or ""
  for i in t:gmatch("GOOD=(%d+)") do good[tonumber(i)] = true end
  for i = 1, n do
    os.remove(workDir .. sep .. "prem_" .. i .. ".msg"); os.remove(workDir .. sep .. "prem_" .. i .. ".sig")
    os.remove(workDir .. sep .. "prem_" .. i .. ".der")
  end
  return good
end

-- respuesta del servidor: linea 1 "OK<TAB>hora<TAB>cliente<TAB>hasta<TAB>tipo" o "ERR<TAB>codigo"; despues una fila por version
local function applyPremium(cat, text, offline)
  local lines = {}
  for l in text:gmatch("[^\n]+") do lines[#lines + 1] = (l:gsub("\r$", "")) end
  local h = split(lines[1] or "")
  if h[1] ~= "OK" then
    S.licenseInfo = { state = "invalid", code = tostring(h[2] or "ERROR") }
    log("licencia no aceptada: " .. S.licenseInfo.code)
    return false
  end
  local rows, msgs, raws, ders = {}, {}, {}, {}
  for i = 2, #lines do
    local f = split(lines[i])
    if #f >= 14 and safeId(f[1]) and knownVer(f[5]) and (f[10] or ""):match("^%x+$") and #f[10] == 64
       and (f[13] or ""):match("^[%w+/=]+$") and (f[14] or ""):match("^[%w+/=]+$") then
      rows[#rows + 1] = f
      msgs[#msgs + 1] = "PREMIUM1\t" .. table.concat(f, "\t", 1, 12)
      raws[#raws + 1] = f[13]; ders[#ders + 1] = f[14]
    end
  end
  local good = verifyBatch(msgs, raws, ders)
  local nbad, added, seen = 0, 0, {}
  for i, f in ipairs(rows) do
    if good[i] then
      local id = f[1]
      local e = cat.byId[id]
      if e and not e.premium then
        log("premium ignorado (id duplicado con uno libre): " .. id)
      else
        if not e then
          e = { id = id, name = f[2], category = f[3], premium = true, product = f[4], releases = {} }
          cat.byId[id] = e; cat.entries[#cat.entries + 1] = e
        end
        e.releases[#e.releases + 1] = { id = id, version = normVer(f[5]), date = f[6], ma3_min = f[7], ma3_max = f[8],
          size = tonumber(f[9]), sha256 = f[10]:lower(), guid = f[11], changelog = f[12], premium = true, product = f[4] }
        if not seen[id] then seen[id] = true; added = added + 1 end
      end
    else
      nbad = nbad + 1
    end
  end
  for id in pairs(seen) do
    table.sort(cat.byId[id].releases, function(a, b) return vercmp(a.version, b.version) > 0 end)
  end
  if nbad > 0 then log(string.format("premium: %d fila(s) con firma no valida descartadas", nbad)) end
  S.licenseInfo = { state = "ok", customer = h[3] or "", validUntil = h[4] or "", type = h[5] or "", count = added,
                    offline = offline == true, rejected = nbad }
  log(string.format("licencia OK: %d plugin(s) de licencia%s", added, offline and " (copia local)" or ""))
  return true
end

local function loadPremium(cat)
  S.licenseInfo = nil
  local key = loadLicenseKey()
  if key == "" or not licenseEnabled() then return end
  local outF = workDir .. sep .. "premium.txt"
  local cacheF, cacheT = workDir .. sep .. "premium_cache.txt", workDir .. sep .. "premium_cache.ts"
  local ok, e = fetch("premium", LICENSE_URL .. "?action=catalog&license=" .. urlEncode(key), outF, true)
  if ok then
    local text = readFile(outF) or ""
    os.remove(outF)
    if applyPremium(cat, text, false) then
      writeFile(cacheF, text); writeFile(cacheT, tostring(os.time()))
    end
    return
  end
  -- sin conexion: copia local reciente (solo para ver el catalogo; instalar siempre requiere internet)
  local text = readFile(cacheF) or ""
  local ts = tonumber((readFile(cacheT) or ""):match("%d+")) or 0
  local hh = split((text:match("^[^\n]*") or ""):gsub("\r$", ""))
  local today = os.date("%Y-%m-%d")
  if hh[1] == "OK" and os.time() - ts <= PREMIUM_CACHE_DAYS * 86400 and (hh[4] or "") >= today then
    applyPremium(cat, text, true)
  else
    S.licenseInfo = { state = "offline" }
    log("licencia: sin conexion y sin copia local valida")
  end
end

local function licenseSummary()
  local key = loadLicenseKey()
  local li = S.licenseInfo
  if key == "" then return "Sin licencia: solo plugins libres. El botón LICENCIA añade los de tu licencia" end
  if not li then return "Licencia guardada" end
  if li.state == "ok" then
    local who = (li.customer ~= "" and (li.customer .. "  -  ") or "")
    local untilTxt = (li.validUntil ~= "" and ("hasta " .. li.validUntil .. "  -  ") or "")
    return string.format("Licencia válida  -  %s%s%d plugin(s) de licencia%s", who, untilTxt, li.count or 0,
      li.offline and "  (sin conexión)" or "")
  elseif li.state == "invalid" then
    if li.code == "EXPIRED" then return "Licencia caducada: solo plugins libres" end
    return "Licencia no válida: solo plugins libres"
  end
  return "No se pudo comprobar la licencia (sin conexión)"
end

local function loadCatalog()
  local t = tostring(os.time())
  local cat, sig = workDir .. sep .. "catalog.tsv", workDir .. sep .. "catalog.sig"
  local ok1, e1 = fetch("catalog", BASE_URL .. "/catalog.tsv?t=" .. t, cat)
  if not ok1 then return nil, e1 end
  local ok2, e2 = fetch("catsig", BASE_URL .. "/catalog.sig?t=" .. t, sig)
  if not ok2 then return nil, e2 end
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
  local okp, ep2 = pcall(loadPremium, c)
  if not okp then S.licenseInfo = { state = "offline" }; log("licencia: error interno") end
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
  -- primero los instalados en el show, despues los disponibles online; cada grupo por nombre
  table.sort(rows, function(a, b)
    local ai, bi = a.inst ~= nil, b.inst ~= nil
    if ai ~= bi then return ai end
    return a.entry.name:lower() < b.entry.name:lower()
  end)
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
  local okd, ed
  if rel.premium then
    -- paquete de licencia: el servidor lo entrega solo si la licencia sigue siendo valida (en base64)
    local tmp = pkg .. ".b64"
    okd, ed = fetch("pkgp", LICENSE_URL .. "?action=package&license=" .. urlEncode(loadLicenseKey())
      .. "&id=" .. urlEncode(e.id) .. "&version=" .. urlEncode(rel.version), tmp, true)
    if okd then
      local txt = readFile(tmp) or ""
      os.remove(tmp)
      local first = txt:match("^[^\n]*") or ""
      if not first:match("^OK") then return false, "licencia no valida o caducada" end
      local bin = b64dec(txt:sub(#first + 2))
      if #bin == 0 or not writeFile(pkg, bin) then return false, "paquete vacio o ilegible" end
    end
  else
    okd, ed = fetch("pkg", BASE_URL .. "/" .. rel.path, pkg)
  end
  if not okd then return false, (ed == "NET") and "sin conexion a internet" or ("descarga: " .. tostring(ed)) end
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
  -- nombre de fichero solo con letras, numeros y "_": el Import de MA3 no encuentra ficheros con guiones
  local fname = "PluginUpdater_" .. e.id:gsub("[^%w]", "_") .. ".xml"
  if not writeFile(dirPlugins .. sep .. fname, data) then return false, "no se pudo escribir " .. dirPlugins end
  writeFile(libRoot .. sep .. fname, data)   -- como en el diagnostico verificado: copia tambien en la raiz de la libreria
  os.remove(pkg)
  local function cleanFiles()
    os.remove(dirPlugins .. sep .. fname); os.remove(libRoot .. sep .. fname)
  end
  local function doImport()
    for attempt = 1, 3 do
      local okc, res = pcall(Cmd, 'Import Library "' .. fname .. '" At Plugin ' .. no .. ' /NoConfirmation')
      log("Import (intento " .. attempt .. ") -> " .. tostring(okc) .. " " .. tostring(res))
      local notFound = type(res) == "string" and res:lower():find("not found", 1, true)
      if okc and not notFound then return true end
      wait(2)   -- puede que MA3 aun no vea el fichero recien creado
    end
    return false
  end
  local reg, meta = loadRegistry()
  reg[e.id] = { no = no, name = e.name, version = rel.version }
  if deferImport then
    saveRegistry(reg, meta)
    local cmdText = 'Import Library "' .. fname .. '" At Plugin ' .. no .. ' /NoConfirmation'
    -- el import se lanza al terminar este plugin (finishSelf), nunca mientras esta en ejecucion;
    -- el XML se deja en la carpeta por si hay que importarlo a mano
    S.selfInfo = { cmd = cmdText, version = rel.version }
    log("autoactualizacion pendiente. Manual: " .. cmdText)
    return true, "autoactualizacion pendiente"
  end
  if not doImport() then cleanFiles(); return false, "Import fallo (MA3 no encuentra " .. fname .. ")" end
  local verified = false
  for _ = 1, 12 do
    wait(0.5)
    for _, p in ipairs(pluginList()) do
      if p.no == no and p.version == rel.version then verified = true end
    end
    if verified then break end
  end
  cleanFiles()
  if not verified then return false, "importado pero la version del pool no es " .. rel.version .. " (revisa el pool)" end
  saveRegistry(reg, meta)
  log(string.format("OK %s -> %s en Plugin %d", e.id, rel.version, no))
  return true
end

-- ------------------------------------------------------------
-- Ventana (estetica Alex Alonso: cabecera con logo y firma, ResizeCorner)
-- ------------------------------------------------------------

local PLUGIN_TITLE = "Alonso Plugins"
local PLUGIN_SIGNATURE = "Alex Alonso Del Hoyo"
local LOGO_NAME, LOGO_FILE = "PluginUpdaterLogo", "PluginUpdaterLogo.tga"
local WIN_W, WIN_H, WIN_MIN_W, WIN_MIN_H = 900, 640, 560, 360

local LOGO_B64 = [[
AAACAAAAAAAAAAAAQABAACAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA/wEAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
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
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAACq/wMAAAAADJz9uAqd/3YAAAAAAH//BAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAf/8CAP//AQCb+CkAm/8XAAAAAAAA/wEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAH//AgD//wEAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAVFJVRVZJU0lPTi1YRklMRS4A
]]


local function P(obj, key, val) return (pcall(function() obj[key] = val end)) end

-- color propio como objeto del tema (las cadenas "r,g,b,a" no se resuelven en BackColor/TextColor)
S.colors = S.colors or {}
local function colorObj(hex)
  if S.colors[hex] then
    local okv, valid = pcall(IsObjectValid, S.colors[hex])
    if okv and valid then return S.colors[hex] end
    S.colors[hex] = nil
  end
  local okc, c = pcall(function()
    local g = Root().ColorTheme.ColorGroups.Global
    local name = "PU_" .. hex
    local found
    local okk, kids = pcall(function() return g:Children() end)
    if okk and type(kids) == "table" then
      for _, ch in ipairs(kids) do if tostring(ch.Name) == name then found = ch; break end end
    end
    if not found then found = g:Acquire(); found:Set("name", name); found:Set("rgba", hex) end
    return found
  end)
  if okc and c then S.colors[hex] = c; return c end
  return nil
end

-- instala el logo como textura propia (si falla, la ventana funciona sin logo)
local function installLogo()
  local okp, res = pcall(function()
    local dir = GetPath(Enums.PathType.Textures, true)
    if type(dir) ~= "string" or dir == "" then return false end
    local path = dir .. sep .. LOGO_FILE
    if (fileSize(path) or 0) < 100 then
      if not writeFile(path, b64dec(LOGO_B64)) then return false end
    end
    local tex = FindTexture(LOGO_NAME)
    if tex == nil then
      tex = Root().GraphicsRoot.TextureCollect.Textures:Append("Texture")
      tex.Name = LOGO_NAME
    end
    tex.FileName = LOGO_FILE
    return FindTexture(LOGO_NAME) ~= nil
  end)
  S.logoOk = okp and res == true
  if not S.logoOk then log("logo no instalado: " .. tostring(res)) end
end

local LABEL = { NEW = "Nuevo: toca para instalar", UPDATE = "Actualización disponible", OK = "Al día",
                NEWER = "Más reciente que el catálogo", UNKNOWN = "Versión desconocida: toca para actualizar",
                INCOMPAT = "No compatible con esta MA3" }

local function rowText(r)
  local lic = r.entry.premium and "  [LICENCIA]" or ""
  local cur = r.version and ("v" .. r.version) or (r.inst and "v?" or "sin instalar")
  local tgt = r.target and ("v" .. r.target.version) or "-"
  if r.status == "UPDATE" or r.status == "UNKNOWN" then
    return string.format("%s%s     %s  >  %s     %s", r.entry.name, lic, cur, tgt, LABEL[r.status])
  elseif r.status == "NEW" then
    local cat = (r.entry.category or "") ~= "" and ("     " .. r.entry.category) or ""
    return string.format("%s%s%s     %s     %s", r.entry.name, lic, cat, tgt, LABEL[r.status])
  end
  return string.format("%s%s     %s     %s", r.entry.name, lic, cur, LABEL[r.status] or r.status)
end

local function closeUI()
  if S.popup then
    pcall(function()
      if IsObjectValid(S.popup) then
        S.w, S.h = tonumber(S.popup.W), tonumber(S.popup.H)  -- recuerda tamano y posicion
        S.x, S.y = tonumber(S.popup.X), tonumber(S.popup.Y)
        S.popup:Parent():Remove(S.popup:Index())
      end
    end)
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
  local ROW_H, BAR_W = 46, 26
  local disp = GetFocusDisplay()
  local dispW = tonumber(disp.W) or 1920
  local dispH = tonumber(disp.H) or 1080
  disp.ScreenOverlay:ClearUIChildren()
  local base = disp.ScreenOverlay:Append("BaseInput")
  base.Name = "PluginUpdaterPopup"
  base.W = math.min(S.w or WIN_W, dispW); base.H = math.min(S.h or WIN_H, dispH)
  P(base, "MinSize", string.format("%d,%d", WIN_MIN_W, WIN_MIN_H))
  P(base, "MaxSize", string.format("%d,%d", dispW, dispH))
  P(base, "AlignmentH", "Centre"); P(base, "AlignmentV", "Centre")
  if S.x and S.y then P(base, "X", S.x); P(base, "Y", S.y) end
  base.Columns = 1; base.Rows = 2
  base[1][1].SizePolicy = "Fixed"; base[1][1].Size = 52
  base[1][2].SizePolicy = "Stretch"
  P(base, "AutoClose", "No"); P(base, "CloseOnEscape", "Yes")

  -- cabecera: logo + titulo + firma | info | refrescar | cerrar
  local tb = base:Append("TitleBar"); tb.Columns = 5; tb.Rows = 1; tb.Anchors = "0,0"
  tb[1][1].SizePolicy = "Fixed"; tb[1][1].Size = 52
  tb[2][2].SizePolicy = "Fixed"; tb[2][2].Size = 150
  tb[2][3].SizePolicy = "Fixed"; tb[2][3].Size = 48
  tb[2][4].SizePolicy = "Fixed"; tb[2][4].Size = 48
  tb[2][5].SizePolicy = "Fixed"; tb[2][5].Size = 50
  local t = tb:Append("TitleButton"); t.Text = PLUGIN_TITLE; t.Texture = "corner1"; t.Anchors = "0,0"
  if S.logoOk then P(t, "Icon", LOGO_NAME) end
  P(t, "ShowAdditionalInfo", "Yes"); P(t, "AdditionalInfo", PLUGIN_SIGNATURE)
  if licenseEnabled() then
    local lb = tb:Append("Button"); lb.Text = "LICENCIA"; lb.Anchors = "1,0"; lb.W = 150; lb.H = "100%"; lb.Name = "license"
    P(lb, "Font", "Medium20"); P(lb, "HasHover", "Yes"); P(lb, "TextAutoAdjust", "Yes")
    lb.PluginComponent = myHandle; lb.Clicked = "UpdBtn"
  end
  local ib = tb:Append("Button"); ib.Text = ""; ib.Anchors = "2,0"; ib.W = 48; ib.H = "100%"
  P(ib, "Icon", "object_info"); P(ib, "HasHover", "Yes"); ib.Name = "info"
  ib.PluginComponent = myHandle; ib.Clicked = "UpdBtn"
  local rb = tb:Append("Button"); rb.Text = ""; rb.Anchors = "3,0"; rb.W = 48; rb.H = "100%"
  P(rb, "Icon", "refresh"); P(rb, "HasHover", "Yes"); rb.Name = "refresh"
  rb.PluginComponent = myHandle; rb.Clicked = "UpdBtn"
  local x = tb:Append("CloseButton"); x.Anchors = "4,0"; x.H = "100%"; x.Texture = "corner2"
  x.PluginComponent = myHandle; x.Clicked = "UpdClose"

  -- cuerpo: pestanas | lista con scroll | pie
  local tab = S.tab or "show"
  local inst, online = {}, {}
  for i, r in ipairs(rows) do
    if r.inst then inst[#inst + 1] = i else online[#online + 1] = i end
  end
  local idxs = (tab == "show") and inst or online

  local dlg = base:Append("DialogFrame"); dlg.H = "100%"; dlg.W = "100%"; dlg.Columns = 1; dlg.Rows = 3; dlg.Anchors = "0,1"
  dlg[1][1].SizePolicy = "Fixed"; dlg[1][1].Size = 56
  dlg[1][2].SizePolicy = "Stretch"
  dlg[1][3].SizePolicy = "Fixed"; dlg[1][3].Size = 58

  local tabs = dlg:Append("UILayoutGrid"); tabs.Anchors = "0,0"; tabs.Columns = 2; tabs.Rows = 1
  tabs[2][1].SizePolicy = "Stretch"; tabs[2][2].SizePolicy = "Stretch"
  local function mkTab(col, name, text, active)
    local tb2 = tabs:Append("Button"); tb2.Anchors = col .. ",0"; tb2.Name = name; tb2.Text = text
    P(tb2, "Font", "Medium20"); P(tb2, "HasHover", "Yes")
    if active then
      local bg, fg = colorObj("ffa84fff"), colorObj("1a1a1aff")   -- naranja del logo, texto oscuro
      if bg and fg then P(tb2, "BackColor", bg); P(tb2, "TextColor", fg)
      else P(tb2, "BackColor", "Global.Selected"); P(tb2, "TextColor", "Global.Black") end
    else
      P(tb2, "BackColor", "Button.Background"); P(tb2, "TextColor", "Global.Text")
    end
    tb2.PluginComponent = myHandle; tb2.Clicked = "UpdBtn"
  end
  mkTab(0, "tab_show", string.format("EN ESTE SHOW  (%d)", #inst), tab == "show")
  mkTab(1, "tab_online", string.format("DISPONIBLES ONLINE  (%d)", #online), tab == "online")

  local n = math.max(#idxs, 1)
  local holder = dlg:Append("UILayoutGrid"); holder.Anchors = "0,1"; holder.Columns = 2; holder.Rows = 1
  holder[2][1].SizePolicy = "Stretch"; holder[2][2].SizePolicy = "Fixed"; holder[2][2].Size = BAR_W
  local box = holder:Append("ScrollBox"); box.Anchors = "0,0"
  local bar = holder:Append("ScrollBarV"); bar.Anchors = "1,0"; bar.ScrollTarget = box
  local grid = box:Append("UILayoutGrid"); grid.Columns = 1; grid.Rows = n
  grid.W = tostring(dispW - 60 - BAR_W); grid.H = tostring(n * ROW_H)
  for k = 1, n do grid[1][k].SizePolicy = "Fixed"; grid[1][k].Size = ROW_H end
  grid[2][1].SizePolicy = "Stretch"
  if #idxs == 0 then
    local e = grid:Append("UIObject"); e.Anchors = "0,0"
    e.Text = (tab == "show") and "Ningún plugin del catálogo está instalado en este show" or "No hay más plugins online por instalar"
    P(e, "Font", "Regular18"); P(e, "HasHover", "No"); P(e, "TextalignmentH", "Left"); P(e, "Padding", "14,4")
    P(e, "TextColor", "Global.LabelText")
    pcall(function() e.BackColor = Root().ColorTheme.ColorGroups.Global.Transparent end)
  end
  for k, i in ipairs(idxs) do
    local r = rows[i]
    local btn = grid:Append("Button"); btn.Anchors = "0," .. (k - 1); btn.Name = "row_" .. i
    btn.Text = rowText(r)
    P(btn, "Font", "Regular18"); P(btn, "TextalignmentH", "Left"); P(btn, "HasHover", "Yes")
    local col = (r.status == "UPDATE" or r.status == "NEW" or r.status == "UNKNOWN") and "Global.Selected"
      or ((r.status == "INCOMPAT") and "Global.WarningText" or ((r.status == "OK") and "Global.SuccessText" or "Global.Text"))
    P(btn, "TextColor", col)
    btn.PluginComponent = myHandle; btn.Clicked = "UpdRow"
  end

  -- pie: ACTUALIZAR TODO (solo en la pestana del show) + estado
  local up = 0
  for _, i in ipairs(inst) do local st2 = rows[i].status; if st2 == "UPDATE" or st2 == "UNKNOWN" then up = up + 1 end end
  local defaultMsg = (tab == "show")
    and (up > 0 and string.format("%d por actualizar. Toca un plugin para ver sus novedades", up) or "Todo al día. Toca un plugin para ver sus novedades")
    or (licenseEnabled() and licenseSummary() or "Toca un plugin para ver sus novedades e instalarlo")
  local foot = dlg:Append("UILayoutGrid"); foot.Anchors = "0,2"; foot.Rows = 1
  local hintCol
  if tab == "show" then
    foot.Columns = 3
    foot[2][1].SizePolicy = "Fixed"; foot[2][1].Size = 260
    foot[2][2].SizePolicy = "Stretch"
    foot[2][3].SizePolicy = "Fixed"; foot[2][3].Size = 46   -- hueco para el ResizeCorner
    local b2 = foot:Append("Button"); b2.Anchors = "0,0"; b2.Text = "ACTUALIZAR TODO"; b2.Name = "all"
    b2.PluginComponent = myHandle; b2.Clicked = "UpdBtn"
    hintCol = 1
  else
    foot.Columns = 2
    foot[2][1].SizePolicy = "Stretch"
    foot[2][2].SizePolicy = "Fixed"; foot[2][2].Size = 46
    hintCol = 0
  end
  local hint = foot:Append("UIObject"); hint.Anchors = hintCol .. ",0"; hint.Text = S.statusText or defaultMsg
  P(hint, "Font", "Regular18"); P(hint, "HasHover", "No"); P(hint, "TextalignmentH", "Left"); P(hint, "Padding", "14,4")
  pcall(function() hint.BackColor = Root().ColorTheme.ColorGroups.Global.Transparent end)
  S.statusBtn = hint

  local rc = base:Append("ResizeCorner"); rc.Name = "PluginUpdaterResizeCorner"
  rc.W = 38; rc.H = 38; rc.Anchors = "0,1"; rc.AlignmentH = "Right"; rc.AlignmentV = "Bottom"

  S.popup = base
  S.rows = rows
  pcall(function() base:WaitInit() end)
end

-- aviso sencillo con el logo (sustituye a MessageBox)
local function showNotice(text)
  local ok, err = pcall(function()
    local disp = GetFocusDisplay()
    local dispW = tonumber(disp.W) or 1920
    disp.ScreenOverlay:ClearUIChildren()
    local base = disp.ScreenOverlay:Append("BaseInput")
    base.Name = "PluginUpdaterNotice"
    base.W = math.min(620, dispW); base.H = 300
    P(base, "AlignmentH", "Centre"); P(base, "AlignmentV", "Centre")
    base.Columns = 1; base.Rows = 2
    base[1][1].SizePolicy = "Fixed"; base[1][1].Size = 52
    base[1][2].SizePolicy = "Stretch"
    P(base, "AutoClose", "No"); P(base, "CloseOnEscape", "Yes")
    local tb = base:Append("TitleBar"); tb.Columns = 2; tb.Rows = 1; tb.Anchors = "0,0"
    tb[2][2].SizePolicy = "Fixed"; tb[2][2].Size = 50
    local t = tb:Append("TitleButton"); t.Text = PLUGIN_TITLE; t.Texture = "corner1"; t.Anchors = "0,0"
    if S.logoOk then P(t, "Icon", LOGO_NAME) end
    P(t, "ShowAdditionalInfo", "Yes"); P(t, "AdditionalInfo", PLUGIN_SIGNATURE)
    local x = tb:Append("CloseButton"); x.Anchors = "1,0"; x.H = "100%"; x.Texture = "corner2"
    x.PluginComponent = myHandle; x.Clicked = "UpdClose"
    local dlg = base:Append("DialogFrame"); dlg.H = "100%"; dlg.W = "100%"; dlg.Columns = 1; dlg.Rows = 2; dlg.Anchors = "0,1"
    dlg[1][1].SizePolicy = "Stretch"
    dlg[1][2].SizePolicy = "Fixed"; dlg[1][2].Size = 64
    local m = dlg:Append("UIObject"); m.Anchors = "0,0"; m.Text = text
    P(m, "Font", "Regular24"); P(m, "HasHover", "No"); P(m, "TextalignmentH", "Centre"); P(m, "Padding", "20,10")
    pcall(function() m.BackColor = Root().ColorTheme.ColorGroups.Global.Transparent end)
    local b = dlg:Append("Button"); b.Anchors = "0,1"; b.Text = "OK"; b.Name = "ok"
    P(b, "Font", "Medium20")
    b.PluginComponent = myHandle; b.Clicked = "UpdClose"
    S.notice = base
    pcall(function() base:WaitInit() end)
  end)
  if not ok then
    log("aviso sin logo")
    pcall(MessageBox, { title = PLUGIN_TITLE, message = text, commands = { { value = 1, name = "OK" } } })
    return
  end
  while not S.closed and S.notice and IsObjectValid(S.notice) do wait(0.2) end
  pcall(function()
    if S.notice and IsObjectValid(S.notice) then S.notice:Parent():Remove(S.notice:Index()) end
  end)
  S.notice = nil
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

local function run(displayHandle, argument)
  argument = tostring(argument or ""):lower()
  S.closed = false; S.pending = nil; S.tab = "show"; S.statusText = nil; S.x, S.y = nil, nil
  initEnv()
  log("Alonso Plugins " .. UPD_VERSION .. " arg='" .. argument .. "' MA3=" .. tostring(ma3Version()) .. " host=" .. (isWin and "win" or "posix"))
  if BASE_URL:find("__", 1, true) or BASE_URL:find("USUARIO", 1, true) then
    pcall(MessageBox, { title = PLUGIN_TITLE, message = "base_url sin configurar en el actualizador.", commands = { { value = 1, name = "OK" } } })
    return
  end

  installLogo()
  local cat, err = loadCatalog()
  if not cat then
    if err == "NET" then
      log("sin conexion a internet")
      showNotice("No se puede obtener el catálogo.\nComprueba la conexión a internet.")
    else
      log("ERROR: " .. tostring(err))
      showNotice("No se puede obtener el catálogo.")
    end
    return
  end
  local rows = evaluate(cat)
  for _, r in ipairs(rows) do log(rowText(r)) end

  if argument:find("check", 1, true) then
    local up, nw = summary(rows)
    log(string.format("check: %d actualizaciones, %d nuevos", up, nw))
    if up > 0 then pcall(MessageBox, { title = PLUGIN_TITLE, message = up .. " plugin(s) con actualizacion disponible.", commands = { { value = 1, name = "OK" } } }) end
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
    pcall(MessageBox, { title = PLUGIN_TITLE, message = table.concat(t, "\n"), commands = { { value = 1, name = "OK" } } })
    return
  end

  local okui, eui = xpcall(buildUI, debug.traceback, rows)
  if not okui then
    log("UI fallo: " .. tostring(eui))
    local t = {}
    for _, r in ipairs(rows) do t[#t + 1] = rowText(r) end
    pcall(MessageBox, { title = "Alonso Plugins (sin ventana)", message = table.concat(t, "\n") .. "\n\nUsa: Call Plugin n \"update all\"",
      commands = { { value = 1, name = "OK" } } })
    return
  end
  local up, nw = summary(rows)
  log(string.format("%d por actualizar, %d disponibles online", up, nw))

  while not S.closed do
    local a = S.pending; S.pending = nil
    if a then
      local okp, ep = xpcall(function()
        if a.kind == "row" then
          local r = S.rows[a.idx]
          if r and r.target and r.status ~= "OK" and r.status ~= "NEWER" then
            local from = r.inst and (r.version or "versión desconocida") or "no instalado"
            local msg = string.format("%s\n%s  >  %s\n\n- %s\n\n%s", r.entry.name, from, r.target.version, changelogOf(r),
              r.inst and "¿Actualizar?" or "¿Instalar en este show?")
            if r.status == "UNKNOWN" then msg = msg .. "\n(Se sobrescribira el plugin del pool)" end
            if ask(PLUGIN_TITLE, msg) then
              setStatus("Instalando " .. r.entry.name .. "...")
              local o, e2 = doRow(r)
              setStatus(o and (r.entry.name .. " " .. r.target.version .. " OK") or ("Error: " .. tostring(e2)))
              if o and r.entry.id ~= SELF_ID then S.rows = evaluate(cat); buildUI(S.rows) end
              if o and r.entry.id == SELF_ID then
                pcall(MessageBox, { title = PLUGIN_TITLE, commands = { { value = 1, name = "OK" } },
                  message = "Se instalará la versión " .. r.target.version .. " al cerrar esta ventana.\n\nSi después da error al abrirlo, ejecuta en la línea de comandos:\n" .. S.selfInfo.cmd })
                S.closed = true
              end
            end
          elseif r then
            setStatus(r.entry.name .. ": " .. (LABEL[r.status] or r.status))
          end
        elseif a.kind == "tab_show" or a.kind == "tab_online" then
          S.tab = (a.kind == "tab_show") and "show" or "online"
          S.statusText = nil
          buildUI(S.rows)
        elseif a.kind == "info" then
          pcall(MessageBox, { title = PLUGIN_TITLE .. " " .. UPD_VERSION,
            message = "EN ESTE SHOW lista los plugins que ya tienes instalados; DISPONIBLES ONLINE, los del catálogo que aún no tienes.\n\nToca un plugin para ver sus novedades e instalarlo o actualizarlo. El botón de refrescar de la cabecera vuelve a descargar el catálogo. ACTUALIZAR TODO actualiza los instalados.\n\nEl catálogo está firmado: si la firma no es válida se rechaza.\n\n" .. PLUGIN_SIGNATURE,
            commands = { { value = 1, name = "OK" } } })
        elseif a.kind == "license" then
          local okt, typed = pcall(TextInput, "Licencia (vacío = quitar)", loadLicenseKey())
          if okt and typed ~= nil then
            saveLicenseKey(typed)
            setStatus("Comprobando licencia...")
            local c2, e2 = loadCatalog()
            if c2 then
              cat = c2; S.rows = evaluate(cat); S.tab = "online"; buildUI(S.rows); setStatus(licenseSummary())
            else setStatus(e2 == "NET" and "Sin conexión a internet" or "No se pudo comprobar la licencia") end
          end
        elseif a.kind == "refresh" then
          setStatus("Descargando catalogo...")
          local c2, e2 = loadCatalog()
          if c2 then cat = c2; S.rows = evaluate(cat); buildUI(S.rows); setStatus("Catálogo actualizado")
          else setStatus(e2 == "NET" and "Sin conexión a internet" or ("Error: " .. tostring(e2))) end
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

-- la autoactualizacion se importa cuando este plugin ya ha terminado (CmdIndirect = cola de la linea de comandos)
local function main(displayHandle, argument)
  local okr, err = xpcall(run, debug.traceback, displayHandle, argument)
  if not okr then log("ERROR: " .. tostring(err)); if not logFile then initEnv() end end
  local si = S.selfInfo
  S.selfInfo = nil
  if si then
    log("autoactualizacion: " .. si.cmd)
    wait(3)   -- da tiempo a MA3 a ver el fichero nuevo
    if not pcall(CmdIndirect, si.cmd) then schedule(function() pcall(Cmd, si.cmd) end, 3) end
  end
  if logFile then pcall(function() logFile:close() end); logFile = nil end
end

return main
