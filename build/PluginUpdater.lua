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

local UPD_VERSION = "0.6.8"
local SELF_ID = "plugin-updater"
local BASE_URL = "https://alex-aloonso.github.io/grandma3-plugins"
local PUB_PEM = [==[-----BEGIN PUBLIC KEY-----
MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAET9MBpVFTArQnIO9k/BXxbtxyGKS3
1172hqqlaT+mawuXaizaXgp5cSeN2hstgdTj5nk9oVHjSRUZWwppOLm6pg==
-----END PUBLIC KEY-----]==]
local PUB_CNG = "RUNTMSAAAABP0wGlUVMCtCcg72T8FfFu3HIYpLfXXvaGqqVpP6ZrC5dqLNpeCnlxJ43aGy2B1OPmeT2hUeNJFRlbCmk4ubqm"
local TIMEOUT = 40
local LICENSE_URL = "https://script.google.com/macros/s/AKfycbwb6c-EIfpk5mI4U3IRs0eA_GP7sQBKMZlIdXljlIgu4QQxSBxf9v2L-be7UgQ_szZz/exec"       -- servidor de licencias (Apps Script); vacio = sin plugins de licencia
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

local updLogoIcon = function() return nil end
local LIC = (function()
-- ===== Anfitrion del modulo de licencias MA3 PROTECT (red, ficheros, scripts) para Alonso Plugins =====
-- Piezas tomadas de ShowCloud (probadas en onPC y consola). Todo vive dentro de este bloque para no ocupar
-- variables locales del plugin. El modulo de licencias (lic_module.lua del kit) va justo despues, sin cambios
-- salvo los parches que aplica tools/build_updater.py.
local updLog = log
local updS = S
local S = rawget(_G, "AlonsoPluginsLicState")
if not S then S = {}; rawset(_G, "AlonsoPluginsLicState", S) end
local VERSION = UPD_VERSION
local MAX_DISPLAYS = 8
local reqNo = 0
local E = setmetatable({}, { __index = function(_, k)
  if k == "work" then return workDir
  elseif k == "lib" then return libRoot:gsub("\\", "/")
  elseif k == "win" then return isWin
  elseif k == "os" then local okh, h = pcall(HostOS); return tostring((okh and h) or (isWin and "Windows" or "Linux"))
  end
end })

local function try(fn, ...)
  local ok, v = pcall(fn, ...)
  if ok then return v end
end

-- el registro nunca muestra direcciones web
local function log(fmt, ...)
  local line = select("#", ...) > 0 and string.format(fmt, ...) or tostring(fmt)
  if line:find("diag red", 1, true) then return end
  line = line:gsub("https?://%S+", "[servidor]")
  updLog(line)
end

local function sleep(s)
  if coroutine.isyieldable() then coroutine.yield(s) end
end

local function readFile(p)
  local f = io.open(p, "rb"); if not f then return nil end
  local d = f:read("a"); f:close(); return d
end
local function writeFile(p, d)
  local f, err = io.open(p, "wb"); if not f then return false, err end
  f:write(d); f:close(); return true
end
local function fileSize(p)
  local f = io.open(p, "rb"); if not f then return nil end
  local n = f:seek("end"); f:close(); return n
end
local function native(p) return E.win and (p:gsub("/", "\\")) or p end
local function quote(p)
  if E.win then return '"' .. native(p) .. '"' end
  return "'" .. p:gsub("'", "'\\''") .. "'"
end
local function urlenc(s)
  return (tostring(s):gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end))
end

local function runScript(command, timeout, tick)
  if not coroutine.isyieldable() then log("aviso: se evita una espera que bloquearia la consola"); return -1, "", "no disponible", 0 end
  reqNo = reqNo + 1
  local base = E.work .. "/job" .. reqNo
  local script = base .. (E.win and ".bat" or ".sh")
  local done, out, err = base .. ".done", base .. ".out", base .. ".err"
  os.remove(done)
  if E.win then
    writeFile(script, "@echo off\r\n" .. command .. " >" .. quote(out) .. " 2>" .. quote(err)
      .. "\r\n(echo %ERRORLEVEL%)>" .. quote(done) .. "\r\nexit\r\n")
    os.execute('start "" /B "' .. native(script) .. '"')
  else
    writeFile(script, command .. " >" .. quote(out) .. " 2>" .. quote(err) .. "\necho $? >" .. quote(done) .. "\n")
    os.execute("sh " .. quote(script) .. " >/dev/null 2>&1 &")
  end
  local waited, code, nextTick = 0, nil, 1
  while waited < timeout do
    local d = readFile(done)
    if d and d:match("%d") then code = tonumber(d:match("%-?%d+")); break end
    sleep(0.2); waited = waited + 0.2
    if tick and waited >= nextTick then nextTick = nextTick + 1; tick(waited, err) end
    if S.abort then break end
  end
  local o, e = readFile(out) or "", readFile(err) or ""
  os.remove(script); os.remove(done); os.remove(out); os.remove(err)
  return code, o, e, waited
end

local function cfgValue(v)
  local s = tostring(v):gsub("%c+", " "):gsub("\\", "\\\\"):gsub('"', '\\"')
  return '"' .. s .. '"'
end

local function curlReal(o)
  reqNo = reqNo + 1
  local cfg  = E.work .. "/req" .. reqNo .. ".cfg"
  local body = o.out or (E.work .. "/req" .. reqNo .. ".body")
  local head = E.work .. "/req" .. reqNo .. ".head"
  local t = { o.progress and "show-error" or "silent", "show-error", "connect-timeout = 15" }
  local function add(k, v) t[#t + 1] = k .. " = " .. cfgValue(v) end
  add("url", o.url)
  if o.long then add("speed-limit", 5000); add("speed-time", 90) else add("max-time", o.timeout or 40) end
  add("output", body); add("dump-header", head); add("write-out", "%{http_code}")
  if o.method then add("request", o.method) end
  if o.follow then t[#t + 1] = "location" end
  for _, h in ipairs(o.headers or {}) do add("header", h) end
  for _, kv in ipairs(o.form or {}) do add("data-urlencode", kv[1] .. "=" .. kv[2]) end
  os.remove(head)
  if not o.out then os.remove(body) end
  writeFile(cfg, table.concat(t, "\n") .. "\n")
  local code, stdout, stderr, secs = runScript((E.win and "curl.exe" or "curl") .. " -K " .. quote(cfg),
    (o.timeout or 40) + 10, o.tick)
  local res = { exit = code, http = tonumber(stdout:match("%d%d%d")) or 0,
    body = (not o.out) and (readFile(body) or "") or "", head = readFile(head) or "",
    err = (stderr:gsub("[\r\n]+", " ")), secs = secs }
  os.remove(cfg); os.remove(head)
  if not o.out then os.remove(body) end
  return res
end

-- HTTPS sin curl (consola grandMA3): openssl s_client con las raices de Google (siempre verifica certificado y nombre)
local REQ_SH = [==[
#!/bin/sh
HOST="$1"; PORT="$2"; REQ="$3"; BODY="$4"; OUT="$5"; HEAD="$6"; T="$7"; CA="$8"
RAW="$OUT.raw"
rm -f "$RAW" "$OUT" "$HEAD" "$OUT.status"
if [ "$BODY" = "-" ]; then
  cat "$REQ" | timeout "$T" openssl s_client -quiet -ign_eof -verify_return_error -verify_hostname "$HOST" -CAfile "$CA" -connect "$HOST:$PORT" -servername "$HOST" > "$RAW" 2> "$OUT.err"
else
  { cat "$REQ"; cat "$BODY"; } | timeout "$T" openssl s_client -quiet -ign_eof -verify_return_error -verify_hostname "$HOST" -CAfile "$CA" -connect "$HOST:$PORT" -servername "$HOST" > "$RAW" 2> "$OUT.err"
fi
RC=$?
SENT=$(wc -c < "$REQ"); [ "$BODY" = "-" ] || SENT=$((SENT+$(wc -c < "$BODY")))
echo "openssl rc=$RC enviados=$SENT recibidos=$(wc -c < "$RAW")" >> "$OUT.err"
if [ ! -s "$RAW" ]; then echo 0 > "$OUT.status"; exit 0; fi
OFF=$(head -c 16384 "$RAW" | od -An -v -tx1 | tr -d " \n" | awk '{ s=$0; n=length(s); for (i=1;i<=n-7;i+=2) if (substr(s,i,8)=="0d0a0d0a") { print (i-1)/2+4; exit } }')
if [ -z "$OFF" ]; then echo 0 > "$OUT.status"; exit 0; fi
head -c "$OFF" "$RAW" > "$HEAD"
tail -c +$((OFF+1)) "$RAW" > "$OUT"
rm -f "$RAW"
head -n 1 "$HEAD" | awk '{print $2}' > "$OUT.status"
]==]

local function urlParts(u)
  local scheme, host, port, path = tostring(u):match("^(%a+)://([^/:%?]+):?(%d*)(.*)$")
  if not host then return nil end
  if path == "" or path:sub(1, 1) == "?" then path = "/" .. path end
  return host, (port ~= "" and port or "443"), path, scheme
end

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

local function nocurlOnce(o, url, method, headers, bodyPath, bodyLen)
  reqNo = reqNo + 1
  local host, port, path = urlParts(url)
  if not host then return { exit = -1, http = 0, body = "", head = "", err = "URL no valida", secs = 0 } end
  local base = E.work .. "/net" .. reqNo
  local reqF, out, headF = base .. ".req", o.out or (base .. ".body"), base .. ".head"
  local lines = { method .. " " .. path .. " HTTP/1.0", "Host: " .. host .. (port ~= "443" and (":" .. port) or ""),
    "User-Agent: AlonsoPlugins", "Accept: */*", "Connection: close" }
  for _, h in ipairs(headers) do lines[#lines + 1] = h end
  if bodyPath then lines[#lines + 1] = "Content-Length: " .. math.floor(bodyLen)
  elseif method == "POST" or method == "PUT" then lines[#lines + 1] = "Content-Length: 0" end
  writeFile(reqF, table.concat(lines, "\r\n") .. "\r\n\r\n")
  local caF = E.work .. "/google_ca.pem"
  if fileSize(caF) ~= #GOOGLE_CA then writeFile(caF, GOOGLE_CA) end
  local shF = E.work .. "/net.sh"
  if readFile(shF) ~= REQ_SH then writeFile(shF, REQ_SH) end
  local T = o.timeout or 40
  local jobCode, jobOut, jobErr, secs = runScript("sh " .. quote(shF) .. " " .. quote(host) .. " " .. port .. " " .. quote(reqF) .. " "
    .. quote(bodyPath or "-") .. " " .. quote(out) .. " " .. quote(headF) .. " " .. tostring(T) .. " " .. quote(caF),
    T + 30, nil)
  local code = tonumber((readFile(out .. ".status") or ""):match("%d+")) or 0
  local err = (readFile(out .. ".err") or ""):gsub("depth=%d[^\r\n]*", ""):gsub("verify return:%d", "")
    :gsub("Connecting to [%d%.:%a]+", ""):gsub("[\r\n]+", " ")
  local res = { exit = (code > 0) and 0 or 1, http = code, head = readFile(headF) or "", err = err, secs = secs or 0 }
  res.body = (not o.out) and (readFile(out) or "") or ""
  if res.body ~= "" and res.head:lower():find("transfer%-encoding:%s*chunked") then res.body = dechunk(res.body) end
  if code == 0 and err:find("verify error") then res.err = "no se pudo verificar el certificado del servidor" end
  os.remove(reqF); os.remove(headF); os.remove(out .. ".status"); os.remove(out .. ".err"); os.remove(out .. ".raw")
  if not o.out then os.remove(out) end
  return res
end

local function curlShell(o)
  local method = o.method or (o.form and "POST") or "GET"
  local headers = {}
  for _, h in ipairs(o.headers or {}) do headers[#headers + 1] = h end
  local bodyPath, bodyLen, tmpBody
  if o.form then
    local t = {}
    for _, kv in ipairs(o.form) do t[#t + 1] = urlenc(kv[1]) .. "=" .. urlenc(kv[2]) end
    reqNo = reqNo + 1
    tmpBody = E.work .. "/net" .. reqNo .. ".form"
    local s = table.concat(t, "&"); writeFile(tmpBody, s)
    bodyPath, bodyLen = tmpBody, #s
    headers[#headers + 1] = "Content-Type: application/x-www-form-urlencoded"
  end
  local url, res = o.url, nil
  local host0 = urlParts(url)
  for hop = 1, 6 do
    res = nocurlOnce(o, url, method, headers, bodyPath, bodyLen)
    local loc = res.head:match("[\r\n][Ll]ocation:%s*([^\r\n]+)")
    if o.follow and loc and res.http >= 300 and res.http < 400 then
      if loc:sub(1, 1) == "/" then local h, p = urlParts(url); loc = "https://" .. h .. (p ~= "443" and (":" .. p) or "") .. loc end
      url, method, bodyPath = loc, "GET", nil
      local nh = {}
      for _, h in ipairs(headers) do
        if not h:lower():find("^content%-") then nh[#nh + 1] = h end
      end
      headers = nh
    else break end
  end
  if tmpBody then os.remove(tmpBody) end
  return res
end

local function curl(o)
  if E.nocurl == nil then
    if E.win then E.nocurl = false
    else
      local ok = os.execute("command -v curl >/dev/null 2>&1")
      E.nocurl = not (ok == true or ok == 0)
    end
  end
  if E.nocurl then return curlShell(o) end
  return curlReal(o)
end

local function logoIcon() return updLogoIcon() end

local function DL_FocusDisplay()
  local ok, d = pcall(GetFocusDisplay)
  if ok and d and d.ScreenOverlay then return d end
  for i = 1, MAX_DISPLAYS do
    local okD, dd = pcall(GetDisplayByIndex, i)
    if okD and dd and dd.ScreenOverlay then return dd end
  end
  return d
end
local LIC = (function()
---------------------------------------------------------------------------
-- Licencia de ShowCloud (MA3 PROTECT v1): token firmado con RSA-2048 + USB vinculado.
--   * Primer registro con Internet: clave de licencia + USB elegido de la lista.
--   * Despues funciona sin conexion hasta el plazo del token (180 dias) si el USB esta conectado.
--   * Con conexion se renueva el token (revocaciones y cambios de USB llegan en la siguiente renovacion).
-- Misma interfaz hacia fuera que el modulo anterior: hooks, info, change, startupGate, startWatch,
-- stopWatch, showRegistration, closePopup, productMatches, isValid, api (+ pump y gclient).
---------------------------------------------------------------------------
local hooks = { openMain = nil, isOpen = nil, onRevoked = nil }
local PRODUCT = "AlonsoPlugins"
local API_URL = "https://script.google.com/macros/s/AKfycbwb6c-EIfpk5mI4U3IRs0eA_GP7sQBKMZlIdXljlIgu4QQxSBxf9v2L-be7UgQ_szZz/exec"
local PUBKEYS = {
  ["1"] = {
    n  = "ccbcde02c190bced7cd70f36b39fdba640ced5c6bbabfc4598006347054627ac67c2cb3809a7836f017ae8debeff77f35765a6223fd448aa88c3816d208c4e8589bdbcc9bb45ebbb46b81e199de717967cbea9e290063835521dc5a043eabc95492c25e270d13cf9e8861dc557b44525f7e96a2dfc8e7aece032c04b67842668857f0b5a1c903993926702d575b59dad80e6408695aa293fb4d8c1e1a22e096013014293db7dab370e1eb00318d09df700f3af22657c08ad250d3503b21d788b1b7c9ee383b77aefed0d44bce1473b94138a987978e414565cfd9847cf7ab5d9bb89dca4237232e7b0a81948eee01e4c79161be458fcaed420850816cdaeed95",
    r2 = "a71cf5ba5ba5316f7c3a3765756372458001b8187d0cabb71aefd433fbd248da63c2c7fa989507e4225280e7c885e49dfa6676a402026072683f1acee1b0a4ff7fac001cba6784131b10a65854c9beca82cac59cac563f90812253d4c19aaccc5ba304467ddd3535acb3cba010a6bcbab649651ba6e9bd7130c993b4698550f631adf80fb2e5d74ee67b2e35929b7ffd8c7f0b249c10f023c63109a265333eaf75f1c341ad64cbceb63aa54aab45856b9dde41a91f22bf038cc3eefccac779f67d1011b2c7a520757dfbef913906a3a8aa803bfa861f637f934cb45b2cb305f13a9148a4a3df2bfc005ef4403f7e1106d758839e4041eff1470e4d713afc1e18",
  },
}
local REFRESH_AFTER = 6 * 3600          -- renovar al abrir si el token tiene mas de 6 horas
local MAXROWS = 4
local FAR_FUTURE = 4102444799

---------------------------------------------------------------------------
-- Nucleo: SHA-256, base64url, RSA-2048 PKCS#1 v1.5, identidad USB, token y estados
---------------------------------------------------------------------------
local Core = (function()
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
  if not okProd and want ~= "ALONSOPLUGINS" then return "WRONG_PRODUCT", info end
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

end)()

---------------------------------------------------------------------------
-- Utilidades
---------------------------------------------------------------------------
local function trim(s) s = tostring(s or ""); s = s:gsub("^%s+", ""); s = s:gsub("%s+$", ""); return s end
local function shq(s) return "'" .. (tostring(s):gsub("'", "'\\''")) .. "'" end
local function toWinPath(p) return (tostring(p):gsub("/", "\\")) end
local function stripBOM(s) if s:sub(1, 3) == "\239\187\191" then return s:sub(4) end return s end
local function splitTabs(line)
  local out = {}
  for field in (line .. "\t"):gmatch("(.-)\t") do out[#out + 1] = field end
  return out
end
local function fileExists(p) local f = io.open(p, "rb"); if f then f:close(); return true end return false end

local CACHE = {}   -- datos de grandMA3 leidos en el hilo del plugin
local function tempDir()
  if CACHE.temp then return CACHE.temp end
  local t
  pcall(function() t = GetPath("temp") end)
  if type(t) ~= "string" or t == "" then pcall(function() t = GetPath(Enums.PathType.Temp) end) end
  if type(t) ~= "string" or t == "" then t = os.getenv("TEMP") or os.getenv("TMP") or "/tmp" end
  t = tostring(t):gsub("\\", "/")
  t = t:gsub("/+$", "")
  return t
end

-- Ejecuta un comando redirigiendo la salida a un fichero (patron probado en USB Diag: no usa io.popen)
local function runShell(cmd, outFile)
  os.remove(outFile)
  local line
  if E.win then line = '"' .. cmd .. ' > "' .. toWinPath(outFile) .. '" 2>&1"'
  else line = cmd .. " > " .. shq(outFile) .. " 2>&1" end
  local ok = os.execute(line)
  local data = readFile(outFile) or ""
  os.remove(outFile)
  return stripBOM(data), ok
end

-- Ejecuta un comando SIN bloquear la consola: se lanza aparte (prioridad baja) y se espera con sleep()
-- (cada sleep cede el control). El plazo se mide en tiempo real. Solo desde una corrutina.
local asyncNo = 0
-- Lanza el comando y vuelve enseguida; shellPoll dice si ha terminado (no espera nunca)
local function shellStart(cmd)
  asyncNo = asyncNo + 1
  local base = E.work .. "/lic" .. asyncNo
  local j = { script = base .. (E.win and ".bat" or ".sh"), done = base .. ".done", out = base .. ".out",
    err = base .. ".err", t0 = os.time() }
  os.remove(j.done)
  if E.win then
    writeFile(j.script, "@echo off\r\n" .. cmd .. ' >"' .. toWinPath(j.out) .. '" 2>"' .. toWinPath(j.err)
      .. '"\r\n(echo %ERRORLEVEL%)>"' .. toWinPath(j.done) .. '"\r\nexit\r\n')
    log("licencia: lanzando proceso externo")
    os.execute('start "" /B /LOW "' .. toWinPath(j.script) .. '"')
    log("licencia: proceso externo lanzado")
  else
    writeFile(j.script, cmd .. " >" .. shq(j.out) .. " 2>" .. shq(j.err) .. "\necho $? >" .. shq(j.done) .. "\n")
    os.execute("nice sh " .. shq(j.script) .. " >/dev/null 2>&1 &")
  end
  return j
end

local function shellPoll(j, timeout)
  local d = readFile(j.done)
  local code = d and d:match("%d") and tonumber(d:match("%-?%d+")) or nil
  local secs = os.time() - j.t0
  if code == nil and secs < timeout then return false end
  local o, e = readFile(j.out) or "", readFile(j.err) or ""
  os.remove(j.script); os.remove(j.done); os.remove(j.out); os.remove(j.err)
  return true, code, o, e, secs
end

-- Version que espera (cediendo el control con sleep): solo para la ventana de registro y ajustes
local function asyncShell(cmd, timeout)
  if not coroutine.isyieldable() then return nil, "", "no se puede esperar sin bloquear" , 0 end
  local j = shellStart(cmd)
  while true do
    local ok, code, o, e, secs = shellPoll(j, timeout)
    if ok then return code, o, e, secs end
    sleep(0.2)
  end
end

local function newNonce()
  local t = {}
  for i = 1, 4 do t[i] = string.format("%08x", math.random(0, 0xffffffff)) end
  return table.concat(t)
end

---------------------------------------------------------------------------
-- Deteccion de USB (identica a USB Diag 0.2.0, verificada en onPC y en consola)
---------------------------------------------------------------------------
local PS_SCRIPT = [==[
$ErrorActionPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}
function Get-UsbRoot([string]$id) {
  $cur = $id
  for ($i = 0; $i -lt 12 -and $cur; $i++) {
    if ($cur -match '^USB\\VID_([0-9A-Fa-f]{4})&PID_([0-9A-Fa-f]{4})\\(.+)$') {
      return [pscustomobject]@{ Vid = $Matches[1]; ProdId = $Matches[2]; Serial = $Matches[3]; Id = $cur }
    }
    $cur = (Get-PnpDeviceProperty -InstanceId $cur -KeyName 'DEVPKEY_Device_Parent').Data
  }
  return $null
}
function Clean($v) { ([string]$v).Replace("`t", ' ').Replace("`r", ' ').Replace("`n", ' ') }
foreach ($dd in (Get-CimInstance Win32_DiskDrive)) {
  $root = Get-UsbRoot $dd.PNPDeviceID
  if (-not $root) { continue }
  $letters = @()
  $lab = @()
  foreach ($pt in (Get-CimAssociatedInstance -InputObject $dd -ResultClassName Win32_DiskPartition)) {
    foreach ($ld in (Get-CimAssociatedInstance -InputObject $pt -ResultClassName Win32_LogicalDisk)) {
      $l = ([string]$ld.DeviceID).TrimEnd(':')
      $letters += $l
      $lab += ($l + '=' + ([string]$ld.VolumeName).Replace(',', ';'))
    }
  }
  $f = @('USBDEV', $dd.Index, ($letters -join ','), $root.Vid, $root.ProdId, $root.Serial,
         $dd.Manufacturer, $dd.Model, $dd.Size, $dd.PNPDeviceID, $root.Id, ($lab -join ','))
  Write-Output (($f | ForEach-Object { Clean $_ }) -join "`t")
}
Write-Output 'END'
]==]

local function parseWindowsOutput(text)
  local devs, done = {}, false
  for line in stripBOM(text):gmatch("[^\r\n]+") do
    if line == "END" then
      done = true
    elseif line:sub(1, 7) == "USBDEV\t" then
      local f = splitTabs(line)
      local d = {
        key = "disk" .. (f[2] or "?"), mounts = {}, labels = {},
        vid = f[4] or "", pid = f[5] or "", serial = f[6] or "",
        manufacturer = f[7] or "", product = f[8] or "",
      }
      -- Windows antepone "MSFT30" al serial de ciertos dispositivos (UASP): se quita para igualarlo al de Linux
      local rest = d.serial:match("^[Mm][Ss][Ff][Tt]30(.+)$")
      if rest then d.serial = rest end
      d.manufacturer = trim(d.manufacturer)
      if d.manufacturer:sub(1, 1) == "(" then d.manufacturer = "" end
      d.product = trim(d.product)
      for l in (f[3] or ""):gmatch("[^,]+") do d.mounts[#d.mounts + 1] = l:upper() .. ":" end
      for pair in (f[12] or ""):gmatch("[^,]+") do
        local l, name = pair:match("^(%a)=(.*)$")
        if l then d.labels[l:upper() .. ":"] = name end
      end
      devs[#devs + 1] = d
    end
  end
  return devs, done
end

local psNo = 0
local function winScanPrepare()
  psNo = psNo + 1
  local ps = tempDir() .. "/ma3_showcloud_usb" .. psNo .. ".ps1"
  if not writeFile(ps, "\239\187\191" .. PS_SCRIPT) then return nil end
  return ps, 'powershell -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' .. toWinPath(ps) .. '"'
end

local function winScanResult(ps, code, text, errText, secs)
  text = stripBOM(text or "")
  local devs, done = parseWindowsOutput(text)
  log("licencia: busqueda de USB en %ss (codigo %s)", tostring(secs), tostring(code))
  if not done then
    log("licencia: PowerShell sin resultado: out=%s err=%s", (tostring(text):sub(1, 120):gsub("%s+", " ")),
      (tostring(errText or ""):sub(1, 200):gsub("%s+", " ")))
  end
  os.remove(ps)
  if not done then return devs, "PowerShell no termino correctamente" end
  return devs, ""
end

local function scanWindows()
  local ps, cmd = winScanPrepare()
  if not ps then return {}, "no se pudo escribir el script temporal" end
  return winScanResult(ps, asyncShell(cmd, 120))
end

local function decodeMountEscapes(s) return (s:gsub("\\(%d%d%d)", function(o) return string.char(tonumber(o, 8)) end)) end
local function readAttr(dir, name)
  local s = readFile(dir .. "/" .. name)
  if not s then return nil end
  return trim(s)
end
local function findUsbDir(real, sysRoot)
  local cur = real
  for _ = 1, 16 do
    cur = cur:match("^(.*)/[^/]+$")
    if not cur or cur == "" or #cur < #sysRoot then return nil end
    if fileExists(cur .. "/idVendor") then return cur end
  end
  return nil
end

local function scanLinux(cfg)
  cfg = cfg or {}
  local procMounts = cfg.procMounts or "/proc/mounts"
  local classBlock = cfg.classBlock or "/sys/class/block"
  local sysRoot = cfg.sysRoot or "/sys"
  local tmp = cfg.tmp or tempDir()
  local mtext = readFile(procMounts)
  if not mtext then return {}, "no se pudo leer " .. procMounts end
  local byUsb, order, seenDev = {}, {}, {}
  for line in mtext:gmatch("[^\n]+") do
    local dev, mp = line:match("^(%S+)%s+(%S+)")
    if dev and dev:sub(1, 5) == "/dev/" then
      mp = decodeMountEscapes(mp)
      local name = dev:match("([^/]+)$")
      if name and not name:match("^loop") and not name:match("^ram") and not name:match("^dm%-") then
        local info = seenDev[name]
        if not info then
          local real = trim(runShell("readlink -f " .. shq(classBlock .. "/" .. name), tmp .. "/ma3_showcloud_rl.txt"))
          local usbDir = (real ~= "" and real:sub(1, 1) == "/") and findUsbDir(real, sysRoot) or nil
          info = { usbDir = usbDir }
          seenDev[name] = info
        end
        if info.usbDir then
          local d = byUsb[info.usbDir]
          if not d then
            d = {
              key = info.usbDir, mounts = {}, labels = {},
              vid = readAttr(info.usbDir, "idVendor") or "", pid = readAttr(info.usbDir, "idProduct") or "",
              serial = readAttr(info.usbDir, "serial") or "",
              manufacturer = readAttr(info.usbDir, "manufacturer") or "", product = readAttr(info.usbDir, "product") or "",
            }
            byUsb[info.usbDir] = d
            order[#order + 1] = d
          end
          d.mounts[#d.mounts + 1] = mp
        end
      end
    end
  end
  return order, ""
end

-- Unidades que conoce grandMA3 (solo para mostrar el nombre del volumen en Linux)
local function readDriveCollect()
  if CACHE.drives then return CACHE.drives end
  local res = {}
  local okRoot, dc = pcall(function() return Root().Temp.DriveCollect end)
  if not okRoot or dc == nil then return res end
  local okc, cnt = pcall(function() return dc:Count() end)
  cnt = okc and tonumber(cnt) or 0
  for i = 1, cnt do
    local ok, item = pcall(function() return dc[i] end)
    if ok and item ~= nil then
      local function get(k)
        local okv, v = pcall(function() return item[k] end)
        if okv and v ~= nil then return tostring(v) end
        return ""
      end
      res[#res + 1] = { path = get("path"), name = get("name") }
    end
  end
  return res
end

local function normMount(p)
  p = tostring(p or ""):gsub("\\", "/")
  if #p > 1 then p = p:gsub("/+$", "") end
  return p
end
local function sameMount(a, b)
  a, b = normMount(a), normMount(b)
  if E.win or a:match("^%a:") then return a:sub(1, 2):upper() == b:sub(1, 2):upper() end
  return a == b
end

local REASON = {
  no_vid = "sin VID", no_pid = "sin PID", no_serial = "sin numero de serie",
  serial_win = "serial inventado por Windows", serial_chars = "serial con caracteres raros",
  serial_corto = "serial demasiado corto", serial_igual = "serial repetido", serial_deny = "serial generico",
}

local function buildEntries(devs, dc)
  local entries = {}
  for _, d in ipairs(devs) do
    local id = Core.evaluateIdentity(d.vid, d.pid, d.serial)
    local e = { ok = id.ok, reason = id.ok and "" or (REASON[id.code] or "no fiable"), canon = id.canon,
      vid = id.vid, pid = id.pid, serial = id.serial, mounts = d.mounts }
    local first = d.mounts[1] or "(sin montar)"
    local lbl = d.labels and d.labels[first] or ""
    if lbl == "" then
      for _, drv in ipairs(dc) do
        if drv.path ~= "" and sameMount(first, drv.path) then lbl = drv.name or "" end
      end
    end
    e.mount = first
    e.label = lbl
    e.model = trim((d.manufacturer or "") .. " " .. (d.product or ""))
    entries[#entries + 1] = e
  end
  table.sort(entries, function(a, b)
    if a.ok ~= b.ok then return a.ok end
    return (a.mount or "") < (b.mount or "")
  end)
  -- nombre visible del USB: etiqueta del volumen, si no el modelo, si no "USB" (sin numero de serie)
  local seen = {}
  for _, e in ipairs(entries) do
    local nm = (e.label ~= "" and e.label) or (e.model ~= "" and e.model) or "USB"
    nm = nm:gsub("[%c]", " "):sub(1, 30)
    seen[nm] = (seen[nm] or 0) + 1
    e.name = (seen[nm] > 1) and (nm .. " (" .. seen[nm] .. ")") or nm
  end
  return entries
end

---------------------------------------------------------------------------
-- Estado guardado: <Library>/ma3alonsolicense/license.dat (compartido por todos los plugins; clave + token + ultima fecha vista)
---------------------------------------------------------------------------
local ST = { key = "", localToken = nil, seen = 0, sync = 0, tried = 0, state = "NONE", info = {}, tok = nil,
  entries = {}, scanAt = 0, valid = false, scanNote = "", deny = 0, link = nil, fastCanon = nil, needVerify = false,
  noprod = {} }

-- La licencia es UNA y la comparten todos los plugins: mismo estado en el equipo y mismos ficheros en el USB
local LICDIR = ".ma3alonsolicense"   -- carpeta en la raiz del USB
local LICIDX = "licencia.idx"        -- dice como se llaman el .tok y el .key (nombre del cliente)
local OLDDIR = ".ma3license"         -- formato anterior (nombre del plugin): solo para migrarlo
local PKEY = PRODUCT:gsub("[^%w_%-]", "_")

local function sharedDir()
  local lib = E.lib or tostring(E.work):gsub("[/\\]+[^/\\]+$", "")
  return lib .. "/ma3alonsolicense"
end
local function stateFile() return sharedDir() .. "/license.dat" end
local function oldStateFile() return E.work .. "/license.dat" end

local function makeDir(dir)
  if CreateDirectoryRecursive and pcall(CreateDirectoryRecursive, dir) then
    local probeFile = dir .. "/.w"
    if writeFile(probeFile, "") then os.remove(probeFile); return end
  end
  if E.win then os.execute('if not exist "' .. toWinPath(dir) .. '" mkdir "' .. toWinPath(dir) .. '"')
  else os.execute("mkdir -p " .. shq(dir)) end
end

local ACCENTS = { ["\195\161"] = "a", ["\195\169"] = "e", ["\195\173"] = "i", ["\195\179"] = "o", ["\195\186"] = "u",
  ["\195\188"] = "u", ["\195\177"] = "n", ["\195\167"] = "c", ["\195\129"] = "A", ["\195\137"] = "E", ["\195\141"] = "I",
  ["\195\147"] = "O", ["\195\154"] = "U", ["\195\156"] = "U", ["\195\145"] = "N", ["\195\135"] = "C" }

-- Nombre de cliente convertido en nombre de fichero seguro (o nil)
local function safeName(v)
  local n = tostring(v or ""):gsub("\195[\128-\191]", ACCENTS)
  n = n:gsub("[^A-Za-z0-9 _%.%-]+", "_"):sub(1, 40):gsub("^[ %.]+", ""):gsub("[ %.]+$", "")
  if n == "" then return nil end
  local first = n:upper():match("^([^%.]*)"):gsub(" +$", "")   -- nombres reservados de Windows
  if first == "CON" or first == "PRN" or first == "AUX" or first == "NUL" or first:match("^COM%d$") or first:match("^LPT%d$") then
    n = "_" .. n
  end
  return n
end

local function usbRoot(mount)
  local m = tostring(mount or "")
  if m == "" then return nil end
  if m:match("^%a:$") then m = m .. "/" end
  return (m:gsub("\\", "/"):gsub("/+$", ""))
end

local function usbBase(root)
  local d = readFile(root .. "/" .. LICDIR .. "/" .. LICIDX)
  return d and safeName(trim(d)) or nil
end

-- Ruta del .tok o .key del cliente en el USB (nil si el USB todavia no tiene licencia)
local function usbFile(mount, ext)
  local root = usbRoot(mount)
  local base = root and usbBase(root)
  if not base then return nil end
  return root .. "/" .. LICDIR .. "/" .. base .. ext
end

local function oldUsbFile(mount, ext)
  local root = usbRoot(mount)
  return root and (root .. "/" .. OLDDIR .. "/" .. PRODUCT .. ext) or nil
end

-- Copia del token que lleva el USB (la nueva o, si no hay, la del formato anterior)
local function readCopy(mount)
  local path = usbFile(mount, ".tok")
  local d = path and readFile(path)
  if d and trim(d) ~= "" then return trim(d) end
  path = oldUsbFile(mount, ".tok")
  d = path and readFile(path)
  if d and trim(d) ~= "" then return trim(d) end
  return nil
end

-- XOR con un flujo derivado del USB: el fichero copiado a otro USB no sirve. No es cifrado fuerte.
local function wrapKey(data, canon)
  local stream = Core.licenseHash("KEYWRAP", canon)
  local out = {}
  for i = 1, #data do
    local j = ((i - 1) % 32) * 2 + 1
    out[i] = string.char(data:byte(i) ~ tonumber(stream:sub(j, j + 1), 16))
  end
  return table.concat(out)
end

local function readKeyFile(path, canon)
  local hex = path and canon and readFile(path)
  hex = hex and hex:match("^%s*(%x+)%s*$")
  if not hex or #hex % 2 ~= 0 or #hex > 200 then return nil end
  local raw = hex:gsub("%x%x", function(h) return string.char(tonumber(h, 16)) end)
  local key = wrapKey(raw, canon)
  if #key < 10 or not key:match("^[A-Z0-9%-]+$") then return nil end
  return key
end

local function readUsbKey(mount, canon)
  return readKeyFile(usbFile(mount, ".key"), canon) or readKeyFile(oldUsbFile(mount, ".key"), canon)
end

-- Si este equipo no tiene la clave guardada, se toma del USB (solo en memoria, no se guarda aqui)
local function adoptUsbKey(mount, canon)
  if ST.key ~= "" then return end
  local key = readUsbKey(mount, canon)
  if key then ST.key, ST.keyFromUsb = key, true end
end

local function readStateFile()
  local t = { noprod = {} }
  for line in (readFile(stateFile()) or readFile(oldStateFile()) or ""):gmatch("[^\r\n]+") do
    local p, at = line:match("^noprod%.([%w_%-]+)=(%d+)$")
    if p then t.noprod[p] = math.tointeger(tonumber(at))
    else
      local k, v = line:match("^(%w+)=(.*)$")
      if k then t[k] = v end
    end
  end
  return t
end

local function num(v) return math.tointeger(tonumber(v)) or 0 end

local function loadState()
  ST.keyFromUsb = false
  local t = readStateFile()
  ST.key, ST.localToken = trim(t.key), trim(t.token)
  if ST.localToken == "" then ST.localToken = nil end
  ST.seen, ST.sync, ST.tried, ST.deny, ST.noprod = num(t.seen), num(t.sync), num(t.tried), num(t.deny), t.noprod
  ST.link = nil
  local c, m, n = tostring(t.link or ""):match("^([^\t]*)\t([^\t]*)\t?(.*)$")
  if c and c ~= "" and m and m ~= "" then ST.link = { canon = c, mount = m, name = n or "" } end
  if ST.link then adoptUsbKey(ST.link.mount, ST.link.canon) end
end

-- Otro plugin puede haber escrito el fichero mientras este estaba abierto: no se pisa lo suyo
local function saveState()
  local disk = readStateFile()
  ST.seen, ST.deny = math.max(ST.seen, num(disk.seen)), math.max(ST.deny or 0, num(disk.deny))
  local other = trim(disk.token)
  if other ~= "" and other ~= ST.localToken then
    local theirs = Core.decodeToken(other, PUBKEYS)
    local mine = ST.localToken and Core.decodeToken(ST.localToken, PUBKEYS)
    if theirs and theirs.iat > ST.deny and (not mine or theirs.iat > mine.iat) then ST.localToken = other end
  end
  local noprod = disk.noprod
  noprod[PKEY] = ST.noprod[PKEY]
  ST.noprod = noprod
  local link = ST.link and (ST.link.canon .. "\t" .. ST.link.mount .. "\t" .. tostring(ST.link.name or ""):gsub("[%c]", " ")) or ""
  local data = string.format("MA3LIC1\r\nkey=%s\r\ntoken=%s\r\nseen=%d\r\nsync=%d\r\ntried=%d\r\ndeny=%d\r\nlink=%s\r\n",
    ST.keyFromUsb and "" or ST.key, ST.localToken or "", ST.seen, ST.sync, ST.tried, ST.deny, link)
  for p, at in pairs(noprod) do data = data .. string.format("noprod.%s=%d\r\n", p, at) end
  if not writeFile(stateFile(), data) then
    makeDir(sharedDir())
    if not writeFile(stateFile(), data) then log("licencia: no se pudo guardar el estado"); return end
  end
  os.remove(oldStateFile())
end

local scanBusy = false
local function applyScan(devs, note)
  ST.entries = buildEntries(devs, readDriveCollect())
  ST.scanAt, ST.scanNote = os.time(), note or ""
  ST.fastCanon = nil
  S.licScan = { at = os.time(), entries = ST.entries, note = ST.scanNote }
  log("licencia: %d USB detectados%s", #ST.entries, (note ~= "" and (" (" .. note .. ")") or ""))
  for _, d in ipairs(devs) do   -- diagnostico: identificacion de cada USB y por que se admite o no
    local id = Core.evaluateIdentity(d.vid, d.pid, d.serial)
    log("licencia:   USB fabricante=[%s] modelo=[%s] -> %s",
      tostring(d.manufacturer or ""), tostring(d.product or d.model or ""), id.ok and "valido" or ("NO VALIDO: " .. tostring(id.code)))
  end
end

local function scanUsb(force)
  local now = os.time()
  if scanBusy and now - scanBusy < 130 then   -- otro proceso ya esta escaneando: se espera su resultado
    local n = 0
    while scanBusy and n < 400 do
      sleep(0.1); n = n + 1
    end
    return ST.entries
  end
  if not force and S.licScan and now - S.licScan.at < 20 then
    ST.entries, ST.scanAt, ST.scanNote = S.licScan.entries, S.licScan.at, S.licScan.note
    ST.fastCanon = nil
    return ST.entries
  end
  scanBusy = now
  local ok, err = pcall(function()
    local devs, note = {}, ""
    if E.win then devs, note = scanWindows()
    elseif E.os:lower():find("mac", 1, true) then note = "macOS no esta soportado"
    else devs, note = scanLinux(S.licCfgLinux) end
    applyScan(devs, note)
  end)
  scanBusy = false
  if not ok then log("licencia: error al buscar USB: %s", tostring(err)) end
  return ST.entries
end

local function connectedCanon()
  if ST.fastCanon and #ST.entries == 0 then return { ST.fastCanon } end
  local t = {}
  for _, e in ipairs(ST.entries) do if e.ok then t[#t + 1] = e.canon end end
  return t
end

---------------------------------------------------------------------------
-- Copia del token en el USB:  <USB>/.ma3alonsolicense/<Cliente>.tok y .key
---------------------------------------------------------------------------
local function writeUsbKey(e)
  local mount = e.mounts and e.mounts[1]
  if ST.key == "" or not e.canon or not mount then return end
  local path = usbFile(mount, ".key")
  if not path or readKeyFile(path, e.canon) == ST.key then return end
  local hex = wrapKey(ST.key, e.canon):gsub(".", function(c) return string.format("%02x", c:byte()) end)
  writeFile(path, hex)
end

local function writeUsbCopy(e, token)
  local root = e.mounts and usbRoot(e.mounts[1])
  local f = root and Core.decodeToken(token, PUBKEYS)
  local base = f and (safeName(f.cust) or safeName(f.lid))
  if not base then return false end
  local dir = root .. "/" .. LICDIR
  local path, old = dir .. "/" .. base .. ".tok", usbBase(root)
  log("licencia: guardando copia del token en el USB")
  if not writeFile(path, token) then
    makeDir(dir)
    if not writeFile(path, token) then return false end
  end
  if old ~= base and not writeFile(dir .. "/" .. LICIDX, base) then return false end
  writeUsbKey(e)
  if old and old:lower() ~= base:lower() then   -- el cliente ha cambiado de nombre
    os.remove(dir .. "/" .. old .. ".tok"); os.remove(dir .. "/" .. old .. ".key")
  end
  -- limpieza del formato anterior (la clave antigua solo se borra si la nueva ya esta escrita)
  os.remove(oldUsbFile(e.mounts[1], ".tok"))
  if readKeyFile(dir .. "/" .. base .. ".key", e.canon) then os.remove(oldUsbFile(e.mounts[1], ".key")) end
  os.remove(root .. "/" .. OLDDIR)   -- solo se borra si ha quedado vacia
  log("licencia: copia guardada")
  return true
end

local function collectTokens()
  local t = {}
  if ST.localToken then t[#t + 1] = ST.localToken end
  for _, e in ipairs(ST.entries) do
    if e.ok and e.mounts then
      local d = readCopy(e.mounts[1])
      if d then t[#t + 1] = d end
    end
  end
  return t
end

---------------------------------------------------------------------------
-- Evaluacion
---------------------------------------------------------------------------
local VALID = { ACTIVE = true, ACTIVE_WARN = true }

local STATE_TEXT = {
  NONE = { "REGISTRO NECESARIO", "Introduce tu clave de licencia, elige el USB que quieres vincular y pulsa REGISTRAR. Hace falta conexion a Internet." },
  NO_USB = { "USB NO DETECTADO", "Esta licencia solo funciona con uno de sus USB vinculados conectado.\n\nConecta el USB y pulsa REFRESCAR USB. Si has cambiado de USB, pide al administrador que libere el anterior y registra el nuevo." },
  NEEDS_SYNC = { "HAY QUE CONECTARSE A INTERNET", "Ha pasado el plazo maximo de uso sin conexion.\n\nConecta el equipo a Internet y pulsa REFRESCAR USB." },
  EXPIRED = { "LICENCIA CADUCADA", "La licencia ha caducado. Renuevala con el administrador." },
  REVOKED = { "LICENCIA REVOCADA", "Esta licencia ha sido revocada. Contacta con el administrador." },
  SUSPENDED = { "LICENCIA SUSPENDIDA", "Esta licencia esta suspendida. Contacta con el administrador." },
  WRONG_PRODUCT = { "LICENCIA NO VALIDA PARA " .. PRODUCT:upper(), "La licencia registrada no incluye " .. PRODUCT .. "." },
  CLOCK_TAMPER = { "FECHA DEL EQUIPO INCORRECTA", "La fecha y hora del equipo son anteriores a la ultima conexion registrada.\n\nCorrige la fecha y pulsa REFRESCAR USB." },
  NOT_YET = { "LICENCIA AUN NO VIGENTE", "La licencia todavia no ha empezado su periodo de validez." },
}

local ERRMSG = {
  ERR_NOTFOUND = "Clave de licencia no encontrada. Revisa que este bien escrita.",
  ERR_INACTIVE = "La licencia no esta activa (suspendida, revocada o todavia no vigente).",
  ERR_EXPIRED = "La licencia ha caducado.",
  ERR_PRODUCT = "Esta licencia no incluye " .. PRODUCT .. ".",
  ERR_USBINVALID = "Este USB no se puede usar: no tiene un numero de serie fiable. Prueba con otro.",
  ERR_USBLIMIT = "Esta licencia ya tiene vinculados todos sus USB. Pide al administrador que libere uno.",
  ERR_USBINUSE = "Este USB ya esta vinculado a otra licencia.",
  ERR_NOUSB = "Este USB no esta vinculado a la licencia.",
  ERR_BUSY = "Demasiados intentos fallidos. Espera un minuto y vuelve a probar.",
  ERR_BADREQUEST = "Peticion no valida.",
  ERR_SERVER = "Error en el servidor de licencias. Avisa al administrador.",
}

-- USB vinculado (de los conectados) segun el ultimo token evaluado
local function linkedEntry()
  local tok = ST.tok
  if not tok then return nil end
  for _, e in ipairs(ST.entries) do
    if e.ok then
      local h = Core.licenseHash(tok.lid, e.canon)
      for _, t in ipairs(tok.usbList) do if t == h then return e end end
    end
  end
  return nil
end

-- Estado del token para ESTE plugin: el servidor puede haber dicho que la licencia ya no lo incluye
local function checkToken(tok, now, connected)
  local state, info = Core.check(tok, { now = now, lastSeen = ST.seen, product = PRODUCT, connected = connected })
  if VALID[state] and ST.noprod[PKEY] and tok.iat <= ST.noprod[PKEY] then state = "WRONG_PRODUCT" end
  return state, info
end

local function evaluate()
  local now = os.time()
  local best = Core.pickBest(collectTokens(), PUBKEYS)
  if best and best.iat <= (ST.deny or 0) then best = nil end    -- tokens anulados por el servidor
  if not best then ST.state, ST.info, ST.tok, ST.valid = "NONE", {}, nil, false; return ST.state end
  local state, info = checkToken(best, now, connectedCanon())
  ST.state, ST.info, ST.tok, ST.valid = state, info, best, VALID[state] == true
  local dirty = false
  if state ~= "CLOCK_TAMPER" and now > ST.seen + 60 then ST.seen = now; dirty = true end
  if VALID[state] then
    local le = linkedEntry()
    local m = le and le.mounts and le.mounts[1]
    if m then adoptUsbKey(m, le.canon) end
    if m and (not ST.link or ST.link.canon ~= le.canon or ST.link.mount ~= m or ST.link.name ~= le.name) then
      ST.link = { canon = le.canon, mount = m, name = le.name }; dirty = true
    end
  end
  if dirty then saveState() end
  return state
end

---------------------------------------------------------------------------
-- Red: activar / renovar / credenciales de Google
---------------------------------------------------------------------------
local function station()
  if CACHE.station then return CACHE.station end
  local a = tostring(try(HostType) or "")
  local b = tostring(try(SerialNumber) or "")
  return (a .. "-" .. b):gsub("[^%w%-_%.]", ""):sub(1, 40)
end

local function request(action, key, entry, timeout, extra)
  if API_URL:find("@@", 1, true) then
    return { http = 0, exit = -1, body = "", err = "el plugin no tiene configurada la URL del servidor de licencias" }
  end
  local nonce = newNonce()
  local form = {
    { "action", action }, { "license", key }, { "lid", (key == "" and ST.tok and ST.tok.lid) or "" },
    { "product", PRODUCT }, { "nonce", nonce },
    { "vid", entry.vid }, { "pid", entry.pid }, { "serial", entry.serial },
    { "mfr", "" }, { "model", entry.model or "" }, { "label", entry.label or "" },
    { "station", station() }, { "os", E.win and "windows" or "linux" }, { "ver", VERSION },
  }
  for _, kv in ipairs(extra or {}) do form[#form + 1] = kv end
  log("licencia: enviando %s al servidor", action)
  local r = curl({ url = API_URL, form = form, follow = true, timeout = timeout or 30 })
  log("licencia: respuesta del servidor (http %s)", tostring(r.http))
  if r.http == 0 and action == "activate" then   -- registro sin respuesta: un segundo intento
    sleep(1.5)
    log("licencia: reintentando %s", action)
    r = curl({ url = API_URL, form = form, follow = true, timeout = timeout or 30 })
    log("licencia: respuesta del servidor (http %s)", tostring(r.http))
  end
  r.nonce = nonce
  return r
end

-- Devuelve "OK", token | codigo ERR_xxx | "NET", texto
local function parseResponse(r)
  local body = tostring(r.body or ""):gsub("\r", "")
  if r.http ~= 200 or body == "" then
    return "NET", string.format("sin respuesta del servidor (http %s) %s", tostring(r.http), tostring(r.err or ""))
  end
  local first, rest = body:match("^%s*([^\n]*)\n?(.*)$")
  first = trim(first)
  if first == "OK" then
    local tk = rest:match("^%s*(%S+)")
    if tk then return "OK", tk end
  end
  if first:match("^ERR_%u+$") then return first end
  return "NET", "respuesta inesperada del servidor"
end

local function netMessage(detail)
  return "No se pudo conectar con el servidor de licencias. Comprueba la conexion a Internet.\n(" .. tostring(detail) .. ")"
end

-- Registra la clave con el USB elegido. Devuelve true | false, mensaje
local function activate(key, entry)
  local r = request("activate", key, entry, 40)
  local code, extra = parseResponse(r)
  if code == "NET" then return false, netMessage(extra) end
  if code ~= "OK" then return false, ERRMSG[code] or ("Respuesta del servidor: " .. tostring(code)) end
  local f, err = Core.decodeToken(extra, PUBKEYS)
  if not f then return false, "La respuesta del servidor no es valida (" .. tostring(err) .. ")." end
  if f.nonce ~= r.nonce then return false, "La respuesta del servidor no corresponde a esta peticion." end
  local state = Core.check(f, { now = os.time(), lastSeen = ST.seen, product = PRODUCT, connected = { entry.canon } })
  if not VALID[state] then
    local t = STATE_TEXT[state]
    return false, t and (t[1] .. ". " .. t[2]) or ("Estado de la licencia: " .. tostring(state))
  end
  ST.key, ST.localToken, ST.sync, ST.keyFromUsb = key, extra, os.time(), false
  ST.noprod[PKEY] = nil
  saveState()
  if not writeUsbCopy(entry, extra) then log("licencia: no se pudo escribir la copia del token en el USB") end
  evaluate()
  log("licencia: registrada (%s), %s", tostring(f.lid), tostring(ST.state))
  return true
end

-- Respuestas del servidor que significan "esta licencia o este USB ya no valen": se anula todo lo local
local DENY = { ERR_NOTFOUND = true, ERR_NOUSB = true, ERR_EXPIRED = true,
  ERR_USBINVALID = true, ERR_USBINUSE = true }
local function denyLocal(code)
  local iat = ST.tok and ST.tok.iat or 0
  for _, t in ipairs(collectTokens()) do
    local f = Core.decodeToken(t, PUBKEYS)
    if f and f.iat > iat then iat = f.iat end
  end
  ST.deny = math.max(ST.deny or 0, iat)
  local mounts = {}
  for _, e in ipairs(ST.entries) do if e.ok and e.mounts then mounts[#mounts + 1] = e.mounts[1] end end
  if ST.link then mounts[#mounts + 1] = ST.link.mount end
  for _, m in ipairs(mounts) do             -- se vacian token y clave de los USB conectados
    for _, ext in ipairs({ ".tok", ".key" }) do
      local path = usbFile(m, ext)
      if path and readFile(path) then writeFile(path, "") end
      os.remove(oldUsbFile(m, ext))
    end
  end
  ST.localToken, ST.link, ST.tok, ST.valid, ST.probe, ST.fastCanon = nil, nil, nil, false, nil, nil
  ST.state, ST.info = "NONE", {}
  ST.deniedMsg = ERRMSG[code] or "El servidor ya no reconoce esta licencia."
  saveState()
end

-- Renueva el token con el USB conectado. Devuelve "OK" | "NET" | "ERR_xxx", detalle
local function refresh(timeout)
  if ST.key == "" and not (ST.tok and ST.tok.lid) then return "NOKEY" end
  local entry
  local tok = ST.tok
  for _, e in ipairs(ST.entries) do
    if e.ok then
      entry = entry or e
      if tok then
        local h = Core.licenseHash(tok.lid, e.canon)
        for _, t in ipairs(tok.usbList) do if t == h then entry = e end end
      end
    end
  end
  if not entry and ST.link and ST.link.canon then
    -- sin escanear todavia: se usa el USB recordado (el servidor solo comprueba la vinculacion;
    -- la identidad real se verifica despues con la busqueda del USB)
    local v, p, sr = ST.link.canon:match("^(%x+)|(%x+)|(.+)$")
    if v then
      entry = { ok = true, canon = ST.link.canon, vid = v, pid = p, serial = sr, model = "", label = ST.link.name or "",
        mounts = { ST.link.mount }, mount = ST.link.mount }
    end
  end
  if not entry then return "NOUSB" end
  local r = request("refresh", ST.key, entry, timeout or 15)
  local code, extra = parseResponse(r)
  if code == "NET" then
    log("licencia: renovacion sin conexion (%s)", tostring(extra))
    ST.tried = os.time(); saveState()
    return "NET", extra
  end
  if code == "ERR_NOUSB" and tok and entry.canon then
    -- solo anula la licencia local si el USB rechazado era uno de los de la licencia (dado de baja);
    -- probar un USB todavia sin registrar no debe borrar nada
    local h, mine = Core.licenseHash(tok.lid, entry.canon), false
    for _, t in ipairs(tok.usbList) do if t == h then mine = true end end
    if not mine then log("licencia: este USB aun no esta registrado en la licencia"); return "NOUSB" end
  end
  if code == "ERR_PRODUCT" then
    -- la licencia sigue siendo buena para otros plugins: no se borra nada, solo se apunta para este
    local iat = tok and tok.iat or 0
    for _, t in ipairs(collectTokens()) do
      local f = Core.decodeToken(t, PUBKEYS)
      if f and f.iat > iat then iat = f.iat end
    end
    log("licencia: la licencia no incluye %s", PRODUCT)
    ST.noprod[PKEY], ST.valid = iat, false
    saveState()
    return code
  end
  if DENY[code] then
    log("licencia: el servidor rechaza esta licencia/USB (%s): se anula el token local", code)
    denyLocal(code)
    return code
  end
  if code ~= "OK" then log("licencia: renovacion rechazada %s", tostring(code)); return code end
  local f = Core.decodeToken(extra, PUBKEYS)
  if not f or f.nonce ~= r.nonce then log("licencia: token de renovacion no valido"); return "NET", "token no valido" end
  ST.localToken, ST.sync, ST.tried = extra, os.time(), 0
  ST.noprod[PKEY] = nil
  saveState()
  writeUsbCopy(entry, extra)
  return "OK"
end

-- Credenciales de Google de ShowCloud (solo con licencia valida y USB vinculado conectado)
local function gclient()
  loadState()
  if ST.key == "" then return { http = 0, exit = -1, body = "", err = "no hay licencia registrada" } end
  if #ST.entries == 0 or os.time() - ST.scanAt > 300 then scanUsb(true) end
  evaluate()
  local tok, entry = ST.tok, nil
  if tok then
    for _, e in ipairs(ST.entries) do
      if e.ok then
        local h = Core.licenseHash(tok.lid, e.canon)
        for _, t in ipairs(tok.usbList) do if t == h then entry = e end end
      end
    end
  end
  if not entry then return { http = 0, exit = -1, body = "", err = "el USB vinculado a la licencia no esta conectado" } end
  return request("gclient", ST.key, entry, 30)
end

---------------------------------------------------------------------------
-- Arranque
---------------------------------------------------------------------------
-- Comprobacion completa (arranque lento): busca el USB, evalua y renueva con Internet si hace falta.
-- Solo se usa cuando el arranque rapido no es posible; la ventana la ejecuta con barra de progreso.
local function fullGate()
  loadState()
  scanUsb(false)
  local state = evaluate()
  local now = os.time()
  if ST.tok then
    local old = state == "NEEDS_SYNC"
    local throttled = now - ST.tried < 3600
    local stale = VALID[state] and (now - ST.tok.iat >= REFRESH_AFTER) and not throttled
    -- licencia bloqueada por el servidor (revocada, suspendida, caducada...): puede haberse reactivado
    local retry = (state == "REVOKED" or state == "SUSPENDED" or state == "EXPIRED" or state == "NOT_YET"
      or state == "WRONG_PRODUCT") and not throttled
    if old or stale or retry then
      local res = refresh(old and 25 or 10)
      if res == "OK" or res == "ERR_NOTFOUND" or (res ~= "NET" and res ~= "NOUSB" and res ~= "NOKEY") then
        state = evaluate()
      end
    end
  end
  log("licencia: estado %s", tostring(state))
  return ST.valid
end

-- Arranque RAPIDO: si ya hay un token valido y la copia del token sigue en el USB de la ultima vez, el plugin
-- se abre al instante. La comprobacion real (buscar el USB, renovar con Internet) la hace despues startWatch
-- en segundo plano. Si no se puede, devuelve false y el plugin abre la ventana de registro/comprobacion.
local function startupGate()
  loadState()
  ST.entries, ST.fastCanon, ST.needVerify, ST.deniedMsg = {}, nil, false, nil
  if not ST.link then log("licencia: arranque normal (sin USB recordado)"); return false end
  local copy = readCopy(ST.link.mount)
  if not copy then log("licencia: arranque normal (no esta la copia del token)"); return false end
  local toks = { copy }
  if ST.localToken then toks[#toks + 1] = ST.localToken end
  local best = Core.pickBest(toks, PUBKEYS)
  if best and best.iat <= (ST.deny or 0) then best = nil end
  if not best then return false end
  local state, info = checkToken(best, os.time(), { ST.link.canon })
  if not VALID[state] then log("licencia: arranque normal (estado %s)", tostring(state)); return false end
  ST.tok, ST.state, ST.info, ST.valid = best, state, info, true
  ST.fastCanon, ST.needVerify = ST.link.canon, true
  log("licencia: arranque rapido, estado %s (se comprueba en segundo plano)", tostring(state))
  return true
end

---------------------------------------------------------------------------
-- Vigilancia: con la ventana abierta se revisan solo las fechas del token (sin tocar disco ni red)
---------------------------------------------------------------------------
local WATCH_SECS, WATCH_FAILS = 5, 2

local function failLicense(state, why)
  if ST.closed then return end
  ST.closed = true
  ST.valid = false
  if state then ST.state = state end
  log("licencia: se cierra el plugin (%s)", tostring(why or state))
  if hooks.onRevoked then pcall(hooks.onRevoked) end
end

-- Entrada del USB vinculado: la real (tras escanear) o, en arranque rapido, la recordada
local function probeEntry()
  local e = linkedEntry()
  if e then return e end
  if ST.fastCanon and ST.link then return { mounts = { ST.link.mount }, canon = ST.link.canon, ok = true } end
end

-- Sonda de presencia del USB vinculado: lee la copia del token que hay en el propio USB.
-- true = presente, false = ausente, nil = no se puede vigilar (USB de solo lectura, etc.)
local function ensureProbe()
  local e = probeEntry()
  if not e or not ST.tok then ST.probe = nil; return end
  local mount = e.mounts and e.mounts[1]
  if not mount then ST.probe = nil; return end
  if not readCopy(mount) or not usbFile(mount, ".tok") then   -- sin copia (o en formato anterior): se escribe
    if not writeUsbCopy(e, ST.tok.raw) then
      log("licencia: USB de solo lectura, no se puede vigilar su presencia")
      ST.probe = nil
      return
    end
  end
  writeUsbKey(e)                          -- si este equipo tiene la clave, el USB la lleva
  ST.probe = mount
end

local function probe()
  if not ST.probe then return nil end
  return readCopy(ST.probe) ~= nil
end

-- Comprobacion en segundo plano (corrutina propia que avanza con cada sleep del plugin):
-- 1) busca el USB de verdad  2) con Internet, renueva/valida la licencia con el servidor
-- Dos tareas en paralelo: renovar con el servidor (rapido, con el USB recordado) y buscar el USB real (lento)
local function bgNet()
  local t0 = os.time()
  local res, extra = refresh(12)
  log("licencia: comprobacion con el servidor: %s (%ss) %s", tostring(res), tostring(os.time() - t0),
    res == "NET" and tostring(extra or "") or "")
  if res == "OK" then
    local state = evaluate()
    if not VALID[state] then failLicense(state, "el servidor ha cambiado el estado de la licencia"); return end
    ensureProbe()
    if hooks.onUpdated then pcall(hooks.onUpdated) end
  elseif res == "ERR_PRODUCT" then
    failLicense("WRONG_PRODUCT", "la licencia ya no incluye " .. PRODUCT)
  elseif DENY[res] then
    failLicense("NONE", "el servidor ya no reconoce la licencia o el USB: " .. res)
  end
end

local function afterScan()
  local state = evaluate()
  if not VALID[state] then failLicense(state, "USB vinculado no encontrado o licencia no valida"); return end
  ensureProbe()
end

local inTick = false
local watching, fails, lastCheck = false, 0, 0
local pendingNet, pendingScan, scanJob, scanTries = false, false, nil, 0

-- Un paso de la busqueda del USB: en Windows solo consulta si PowerShell ha terminado
local function scanStep()
  if not E.win then
    pendingScan = false
    scanUsb(false)
    afterScan()
    return
  end
  if not scanJob then
    local ps, cmd = winScanPrepare()
    if not ps then pendingScan = false; log("licencia: no se pudo preparar la busqueda del USB"); return end
    scanTries = scanTries + 1
    scanJob = shellStart(cmd)
    scanJob.ps = ps
    return
  end
  local ok, code, out, err, secs = shellPoll(scanJob, 120)
  if not ok then return end
  local devs, note = winScanResult(scanJob.ps, code, out, err, secs)
  scanJob = nil
  if #devs == 0 and scanTries < 2 then return end      -- un segundo intento por si PowerShell fallo
  pendingScan = false
  applyScan(devs, note)
  afterScan()
end

local function stopWatch()
  watching, pendingNet, pendingScan, scanJob = false, false, false, nil
  CACHE = {}
end

local function presenceCheck()
  if not ST.valid or not ST.tok then return end
  local state = checkToken(ST.tok, os.time(), connectedCanon())
  if VALID[state] then
    if probe() == false then fails = fails + 1 else fails = 0 end
    if fails >= WATCH_FAILS then state = "NO_USB"; S.licScan = nil; log("licencia: USB vinculado desconectado") end
  end
  if not VALID[state] then
    ST.state = state
    if state == "NO_USB" then ST.entries = {}; ST.probe = nil end
    failLicense(state, state)
  end
end

-- Lo llama el bucle principal del plugin. Todo ocurre en el hilo del plugin: la consulta al servidor
-- espera cediendo el control (como las subidas a Drive) y la busqueda del USB solo se consulta.
local function tick()
  if not watching or inTick then return end
  if hooks.isOpen and not hooks.isOpen() then return end
  inTick = true
  local ok, err = pcall(function()
    if pendingNet then
      pendingNet = false
      -- mientras se espera al servidor la ventana sigue atendiendo botones
      if hooks.background then pcall(hooks.background, true) end
      local okN, errN = pcall(bgNet)
      if hooks.background then pcall(hooks.background, false) end
      if not okN then error(errN, 0) end
    end
    if pendingScan and watching then scanStep() end
    if os.time() - lastCheck >= WATCH_SECS then lastCheck = os.time(); presenceCheck() end
  end)
  inTick = false
  if not ok then log("licencia: error en la vigilancia: %s", tostring(err)) end
end

local function startWatch()
  stopWatch()
  watching, fails, lastCheck, inTick, ST.closed = true, 0, os.time(), false, false
  CACHE = {}
  CACHE.temp, CACHE.drives, CACHE.station = tempDir(), readDriveCollect(), station()
  ensureProbe()
  if ST.needVerify then
    ST.needVerify = false
    log("licencia: comprobando con el servidor y el USB en segundo plano")
    pendingNet, pendingScan, scanTries = true, true, 0
    if E.win then pcall(scanStep) end       -- la busqueda se lanza ya; la consulta, en el bucle principal
  end
end

---------------------------------------------------------------------------
-- Informacion para la vista Ajustes
---------------------------------------------------------------------------
local function dateText(ts)
  if not ts or ts <= 0 then return "-" end
  if ts >= FAR_FUTURE - 86400 then return "sin caducidad" end
  return os.date("%Y-%m-%d", ts)
end

local function usbText()
  if ST.tok then
    local e = linkedEntry()
    if e then return e.name or "USB" end
    if ST.fastCanon and ST.link and ST.link.name ~= "" then return ST.link.name end
    return "no conectado"
  end
  return ""
end

local function info()
  local d = { key = ST.key or "", display = ST.key or "", customer = "", usbName = "", productId = "", validUntil = "",
    state = "NOT_FOUND", days = nil, lastSync = "" }
  local tok = ST.tok
  if tok then
    d.productId = table.concat(tok.prodList, ",")
    d.validUntil = dateText(tok.exp)
    d.usbName = usbText()
    d.customer = tostring(tok.cust or "")
    if d.display == "" then d.display = tostring(tok.lid or "") end
    d.state = VALID[ST.state] and "VALID" or ST.state
    d.days = math.max((tok.exp - os.time()) // 86400, 0)
    local last = math.max(ST.sync or 0, tok.iat or 0)   -- iat = ultimo contacto con el servidor (tambien viaja en la copia del USB)
    if last > 0 then
      d.lastSync = os.date("%Y-%m-%d %H:%M", last) .. "  (sin conexion hasta " .. dateText(tok.rck) .. ")"
    end
  end
  return d
end

---------------------------------------------------------------------------
-- Ventana de registro (mismo aspecto que la anterior) + lista de USB conectados
---------------------------------------------------------------------------
local ui = { base = nil, rows = {}, frames = {}, key = nil, status = nil, details = nil, more = nil }
local reg = { key = "", sel = 0, done = false, ok = false, shown = {} }
local Q = {}
local function push(a) Q[#Q + 1] = a end
local function alive(o) return o ~= nil and IsObjectValid(o) == true end
local function setText(o, v) if alive(o) then o.Text = v end end
local function setVis(o, v)
  pcall(function() o.Visible = v end)
  pcall(function() o.Visible = v and "Yes" or "No" end)
end

local function setStatus(a, b)
  setText(ui.status, a or "")
  setText(ui.details, b or "")
end

local function rowText(i, e)
  local s = "  " .. (e.name or "USB")
  if not e.ok then s = s .. "   (no valido)" end
  return s
end

local function refreshRows()
  reg.shown = {}
  for i = 1, math.min(#ST.entries, MAXROWS) do reg.shown[i] = ST.entries[i] end
  -- nada preseleccionado: el marco solo marca el USB que elige el usuario (se sigue por su identidad,
  -- aunque la lista cambie de orden al refrescar)
  reg.sel = 0
  for i, e in ipairs(reg.shown) do
    if e.ok and e.canon == reg.selCanon then reg.sel = i; break end
  end
  for i = 1, MAXROWS do
    local b, e = ui.rows[i], reg.shown[i]
    if alive(b) then
      if e then
        b.Text = rowText(i, e)
        setVis(b, true)
        setVis(ui.frames[i], reg.sel == i)
      else
        b.Text = ""
        setVis(b, false)
        setVis(ui.frames[i], false)
      end
    end
  end
  local extra = #ST.entries - #reg.shown
  if #ST.entries == 0 then
    setText(ui.more, "No se detecta ningun USB. Conecta uno y pulsa REFRESCAR USB.")
  elseif extra > 0 then
    setText(ui.more, "(y " .. extra .. " USB mas que no caben en la lista)")
  else
    setText(ui.more, "")
  end
end

local function closePopup()
  pcall(function()
    if alive(ui.base) then ui.base:Parent():Remove(ui.base:Index()) end
  end)
  ui.base, ui.rows, ui.frames, ui.key, ui.status, ui.details, ui.more = nil, {}, {}, nil, nil, nil, nil
  ui.track, ui.fill, ui.busy = nil, nil, false
end

-- color dorado propio (se reutiliza por nombre); si falla, amarillo del tema
local function goldColor()
  local ok, c = pcall(function()
    local g = Root().ColorTheme.ColorGroups.Global
    for _, ch in ipairs(g:Children()) do
      if ch.Name == "SC_gold" then return ch end
    end
    local n = g:Acquire()
    n:Set("name", "SC_gold"); n:Set("rgba", "FFC107FF")
    return n
  end)
  if ok and c then return c end
  return "Global.Selected"
end

local animId = 0
local function setBusy(on)
  animId = animId + 1
  local id = animId
  ui.busy = on and true or false
  setVis(ui.track, ui.busy); setVis(ui.fill, ui.busy)
  if not ui.busy then return end
  local phase, dir = 0, 1
  local function anim()
    if id ~= animId or not ui.busy or not alive(ui.fill) then return end
    phase = phase + dir * 0.07
    if phase >= 1 then phase, dir = 1, -1 elseif phase <= 0 then phase, dir = 0, 1 end
    pcall(function() ui.fill.X = 40 + math.floor(phase * 640) end)
    Timer(anim, 0.2, 1)
  end
  Timer(anim, 0.2, 1)
end

local function buildWindow(hdrIcon)
  local display = DL_FocusDisplay()
  local overlay = display.ScreenOverlay
  local base = overlay:Append("BaseInput")
  ui.base = base
  base.Name = PRODUCT .. "Registration"
  base.W = 920; base.H = 900; base.Columns = 1; base.Rows = 2
  base[1][1].SizePolicy = "Fixed"; base[1][1].Size = 70
  base[1][2].SizePolicy = "Stretch"
  base.BackColor = "Global.Darkened"
  base.AutoClose = "No"; base.CloseOnEscape = "Yes"

  local titleBar = base:Append("TitleBar")
  titleBar.Columns = 3; titleBar.Rows = 2
  titleBar[1][1].SizePolicy = "Fixed"; titleBar[1][1].Size = 52
  titleBar[1][2].SizePolicy = "Fixed"; titleBar[1][2].Size = 23
  titleBar.Anchors = "0,0"
  titleBar[2][3].SizePolicy = "Fixed"; titleBar[2][3].Size = 50
  titleBar[2][2].SizePolicy = "Content"
  titleBar.Texture = "corner2"

  local title = titleBar:Append("TitleButton")
  title.Text = PRODUCT
  title.HasHover = "No"
  title.Texture = "corner1"; title.Anchors = "0,0"
  if hdrIcon then title.Icon = hdrIcon end
  title.ShowAdditionalInfo = "Yes"
  title.AdditionalInfo = "Alex Alonso Del Hoyo"

  local infoButton = titleBar:Append("Button")
  infoButton.Text = ""; infoButton.Icon = "object_info"
  infoButton.Anchors = "1,0"; infoButton.W = 70; infoButton.H = "100%"
  infoButton.HasHover = "Yes"
  infoButton.PluginComponent = myHandle
  infoButton.Clicked = "LIC_Info"

  local close = titleBar:Append("CloseButton")
  close.Anchors = "2,0"; close.H = "100%"; close.Texture = "corner2"
  close.PluginComponent = myHandle; close.Clicked = "LIC_Close"; close.HasHover = "No"

  local content = base:Append("DialogFrame")
  content.Anchors = "0,1"; content.Columns = 1; content.Rows = 1
  content.BackColor = "Global.Darkened"

  local function addText(x, y, w, h, text, align, font)
    local o = content:Append("UIObject")
    o.Anchors = "0,0"
    o.X = x; o.Y = y; o.W = w; o.H = h
    o.Text = text; o.Font = font or "Medium20"
    o.TextalignmentH = align or "Centre"; o.TextAutoAdjust = "Yes"
    o.BackColor = "Global.Darkened"; o.TextColor = "Global.Text"
    o.HasHover = false
    return o
  end
  local function addButton(x, y, w, h, text, handler)
    local o = content:Append("UIObject")
    o.Anchors = "0,0"; o.X = x; o.Y = y; o.W = w; o.H = h
    o.Text = text; o.Font = "Medium20"
    o.TextalignmentH = "Centre"; o.TextColor = "Global.Text"
    o.BackColor = "Global.Collected"
    o.HasHover = false; o.PluginComponent = myHandle; o.Clicked = handler
    return o
  end

  local band = content:Append("UIObject")
  band.Anchors = "0,0"; band.X = 0; band.Y = 0; band.W = 920; band.H = 64
  band.Text = "Registro"; band.Font = "Medium20"
  band.BackColor = "Global.Collected"; band.TextalignmentH = "Centre"
  band.TextAutoAdjust = "Yes"; band.TextColor = "Global.Text"; band.HasHover = false

  addText(70, 76, 780, 40, "Registra " .. PRODUCT .. " con tu clave de licencia y un USB.", "Centre", "Medium20")
  addText(70, 120, 780, 34, "Clave de licencia", "Centre", "Medium20")

  local key = content:Append("Button")
  key.Anchors = "0,0"; key.X = 180; key.Y = 158; key.W = 560; key.H = 52
  key.Text = reg.key; key.Font = "Medium20"
  key.TextalignmentH = "Centre"; key.TextColor = "Global.Text"
  key.Texture = "corner15"; key.BackColor = "Button.Background"
  key.HasHover = "Yes"; key.PluginComponent = myHandle; key.Clicked = "LIC_Key"
  ui.key = key

  addText(70, 222, 780, 34, "USB conectados: elige el que quieres vincular a la licencia", "Centre", "Medium20")

  ui.rows, ui.frames = {}, {}
  local gold = goldColor()
  -- marcos dorados (detras de cada fila; solo se ve el de la fila elegida)
  for i = 1, MAXROWS do
    local f = content:Append("UIObject")
    f.Anchors = "0,0"; f.X = 36; f.Y = 258 + (i - 1) * 56; f.W = 848; f.H = 58
    f.Text = ""; f.BackColor = gold; f.HasHover = false
    setVis(f, false)
    ui.frames[i] = f
  end
  for i = 1, MAXROWS do
    local b = content:Append("Button")
    b.Name = "u" .. i
    b.Anchors = "0,0"; b.X = 40; b.Y = 262 + (i - 1) * 56; b.W = 840; b.H = 50
    b.Text = ""; b.Font = "Regular18"; b.TextalignmentH = "Left"; b.TextColor = "Global.Text"
    b.Texture = "corner15"; b.BackColor = "Button.Background"
    b.HasHover = "Yes"; b.PluginComponent = myHandle; b.Clicked = "LIC_Row"
    ui.rows[i] = b
  end

  ui.more = addText(70, 492, 780, 32, "", "Centre", "Regular18")

  addButton(40, 528, 260, 52, "REFRESCAR USB", "LIC_Rescan")
  addButton(330, 528, 260, 52, "REGISTRAR", "LIC_Register")
  addButton(620, 528, 260, 52, "CERRAR", "LIC_Close")

  -- barra de progreso (indeterminada): se ve solo mientras se busca el USB o se habla con el servidor
  local track = content:Append("UIObject")
  track.Anchors = "0,0"; track.X = 40; track.Y = 594; track.W = 840; track.H = 8
  track.Text = ""; track.BackColor = "Button.Background"; track.HasHover = false
  local fill = content:Append("UIObject")
  fill.Anchors = "0,0"; fill.X = 40; fill.Y = 594; fill.W = 200; fill.H = 8
  fill.Text = ""; fill.BackColor = gold; fill.HasHover = false
  ui.track, ui.fill = track, fill
  setVis(track, false); setVis(fill, false)

  ui.status = addText(40, 610, 840, 44, "", "Centre", "Medium20")
  ui.details = addText(40, 658, 840, 150, "", "Centre", "Regular18")
end

-- Texto inicial segun el estado actual
local function initialMessage()
  if ST.deniedMsg then setStatus("LICENCIA ANULADA", ST.deniedMsg .. "\n\nSi crees que es un error, contacta con el administrador."); return end
  local t = STATE_TEXT[ST.state] or STATE_TEXT.NONE
  setStatus(t[1], t[2])
end

local function showRegistration(hdrIcon)
  if alive(ui.base) then closePopup() end
  if reg.key == "" then reg.key = ST.key or "" end
  reg.done, reg.ok, reg.sel, reg.selCanon, Q = false, false, 0, nil, {}
  buildWindow(hdrIcon)
  refreshRows()
  initialMessage()
  -- arranque normal (sin atajo): se busca el USB y se valida solo, con barra de progreso
  if ST.state == "NONE" and not ST.deniedMsg and not reg.noAuto then push({ kind = "rescan", auto = true }) end
end

signalTable.LIC_Info = function()
  MessageBox({
    title = "Registro - " .. PRODUCT,
    message = PRODUCT .. " admite una licencia (opcional) vinculada a un USB para mostrar tus plugins de pago.\n\n1) Escribe tu clave de licencia.\n2) Elige en la lista el USB que quieres vincular y pulsa REGISTRAR (hace falta Internet solo esta vez).\n\nDespues " .. PRODUCT .. " funciona sin conexion mientras la licencia sea valida y ese USB este conectado. Con Internet, la licencia se renueva sola al abrir el plugin.",
    commands = { { value = 1, name = "OK" } },
  })
end
signalTable.LIC_Key = function()
  local v = TextInput(PRODUCT .. " License Key", reg.key)
  if v and trim(v) ~= "" then
    reg.key = trim(v):upper()
    setText(ui.key, reg.key)
  end
end
signalTable.LIC_Row = function(caller)
  local i = tonumber(tostring(caller.Name):match("^u(%d+)$"))
  if i then push({ kind = "sel", i = i }) end
end
signalTable.LIC_Rescan = function() push({ kind = "rescan" }) end
signalTable.LIC_Register = function() push({ kind = "register" }) end
signalTable.LIC_Close = function() reg.done = true end

local function runAction(a)
  if a.kind == "sel" then
    local e = reg.shown[a.i]
    if not e then return end
    if not e.ok then
      setStatus("USB NO VALIDO", "Este USB no se puede vincular: " .. e.reason .. ".\nUsa otro USB (mejor uno de marca).")
      return
    end
    reg.sel, reg.selCanon = a.i, e.canon
    refreshRows()
    setStatus("USB ELEGIDO", "Pulsa REGISTRAR para vincular la licencia a " .. (e.name or "USB") .. ".")
  elseif a.kind == "rescan" then
    setStatus(a.auto and "COMPROBANDO LICENCIA..." or "BUSCANDO USB...", "Un momento, se esta buscando el USB.")
    local state
    if a.auto then
      fullGate()
      state = ST.state
    else
      scanUsb(true)
      state = evaluate()
    end
    refreshRows()
    if not a.auto and (state == "NEEDS_SYNC" or (VALID[state] == nil and ST.tok)) then
      local res = refresh(25)
      if res == "NET" then setStatus("SIN CONEXION", "No se pudo conectar con el servidor.") end
      state = evaluate()
    end
    if ST.valid then
      reg.ok = true
      ST.needVerify = (os.time() - (ST.sync or 0)) > 15               -- tras abrir, se valida con Internet en segundo plano
      if not a.auto then setStatus("LICENCIA VALIDA", PRODUCT .. " ya puede abrirse."); sleep(1) end
      reg.done = true
    else
      initialMessage()
    end
  elseif a.kind == "register" then
    local key = trim(reg.key)
    local e = reg.shown[reg.sel]
    if key == "" then setStatus("FALTA LA CLAVE", "Pulsa el cuadro de arriba y escribe tu clave de licencia."); return end
    if not e then setStatus("ELIGE UN USB", "Conecta un USB, pulsa REFRESCAR USB y elige uno de la lista."); return end
    if #key < 20 then setStatus("CLAVE INCOMPLETA", "La clave parece demasiado corta."); return end
    setStatus("REGISTRANDO...", "Conectando con el servidor de licencias.")
    local ok, msg = activate(key, e)
    if ok then
      reg.ok = true
      setStatus("LICENCIA REGISTRADA", "Vinculada a " .. (e.name or "USB") .. ".")
      sleep(1.2)
      reg.done = true
    else
      setStatus("NO SE HA PODIDO REGISTRAR", msg)
    end
  end
end

-- Bucle de la ventana: se llama desde la corrutina principal del plugin.
-- Devuelve true si al terminar hay una licencia valida registrada.
local function pump()
  while not reg.done and alive(ui.base) do
    local a = table.remove(Q, 1)
    if a then
      if a.kind ~= "sel" then setBusy(true) end
      local ok, err = pcall(runAction, a)
      setBusy(false)
      if not ok then log("licencia: ERROR %s", tostring(err)); setStatus("ERROR", "Detalle en el registro de " .. PRODUCT .. ".") end
    else
      sleep(0.2)
    end
  end
  closePopup()
  return reg.ok and ST.valid
end

-- Cambio de licencia desde Ajustes: abre la misma ventana con la clave ya escrita.
local function change(newKey, onDone)
  newKey = trim(newKey)
  if newKey == "" then if onDone then onDone(false, "Introduce una clave de licencia.") end return end
  loadState()
  scanUsb(true)
  reg.key = newKey:upper()
  showRegistration(logoIcon())
  setStatus("NUEVA LICENCIA", "Elige el USB que quieres vincular y pulsa REGISTRAR.")
  if pump() and onDone then onDone(true, "") end
end

-- ===== Alonso Plugins: peticiones de catalogo/descarga con la licencia registrada =====
-- Escanea los USB (asi tambien se toma la clave del USB: la consola no la guarda en su disco) y devuelve
-- la entrada del USB vinculado a la licencia, si esta conectado.
local function scanEntry()
  local entry
  CACHE = {}
  CACHE.temp, CACHE.drives, CACHE.station = tempDir(), readDriveCollect(), station()
  scanUsb(true)
  evaluate()
  local tok = ST.tok
  if tok then
    for _, e in ipairs(ST.entries) do
      if e.ok then
        local h = Core.licenseHash(tok.lid, e.canon)
        for _, t in ipairs(tok.usbList) do if t == h then entry = e end end
      end
    end
  end
  CACHE = {}
  return entry
end

local noLicUntil = 0
local function registered()
  loadState()
  if (ST.key or "") ~= "" or ST.tok ~= nil or ST.localToken ~= nil then return true end
  if os.time() < noLicUntil then return false end
  scanEntry()   -- puede haber una licencia solo en el USB (consola)
  if (ST.key or "") ~= "" or ST.tok ~= nil then return true end
  noLicUntil = os.time() + 20
  return false
end

-- Pide al servidor (action = catalog | package) con la clave registrada y el USB vinculado.
-- No bloquea nada: sin licencia devuelve nokey; sin el USB, nousb.
local function call(action, extra, timeout)
  loadState()
  local entry
  -- camino rapido: USB vinculado recordado, su copia del token presente y clave ya disponible
  if (ST.key or "") ~= "" and ST.link and ST.link.canon and ST.link.mount and readCopy(ST.link.mount) then
    local v, p, sr = ST.link.canon:match("^(%x+)|(%x+)|(.+)$")
    if v then entry = { ok = true, canon = ST.link.canon, vid = v, pid = p, serial = sr, model = "", label = ST.link.name or "" } end
  end
  if not entry then entry = scanEntry() end
  log("licencia: estado=%s clave=%s token=%s usb=%s", tostring(ST.state), (ST.key or "") ~= "" and "si" or "no",
    ST.tok and "si" or "no", entry and "si" or "no")
  if (ST.key or "") == "" then return { http = 0, body = "", nokey = true } end
  if not entry then return { http = 0, body = "", nousb = true } end
  if action == "catalog" then
    -- antes de pedir la lista se renueva la licencia: asi el USB queda igual que la base de licencias
    local code = refresh(20)
    log("licencia: renovacion %s", tostring(code))
    if code == "NET" then return { http = 0, body = "" } end
    if code == "NOUSB" then return { http = 0, body = "", nousb = true } end
    if code == "NOKEY" then return { http = 0, body = "", nokey = true } end
    if code ~= "OK" then return { http = 200, body = code } end
    evaluate()
  end
  return request(action, ST.key, entry, timeout or 40, extra)
end


if __LIC_TEST then
  return { Core = Core, ST = ST, reg = reg, ui = ui, Q = Q, parseWindowsOutput = parseWindowsOutput, buildEntries = buildEntries,
    scanLinux = scanLinux, hooks = hooks, info = info, change = change, startupGate = startupGate, fullGate = fullGate, startWatch = startWatch, stopWatch = stopWatch, tick = tick, probe = probe,
    showRegistration = showRegistration, pump = pump, gclient = gclient, evaluate = evaluate, loadState = loadState,
    scanUsb = scanUsb, refresh = refresh, closePopup = closePopup, usbFile = usbFile, safeName = safeName, stateFile = stateFile }
end

return {
  hooks = hooks,
  info = info,
  change = change,
  startupGate = startupGate,
  startWatch = startWatch,
  stopWatch = stopWatch,
  tick = tick,
  showRegistration = showRegistration,
  pump = pump,
  closePopup = closePopup,
  gclient = gclient,
  call = call,
  registered = registered,
  productMatches = function(raw) return tostring(raw or ""):upper() == "ALL" or tostring(raw or ""):upper() == PRODUCT:upper() end,
  isValid = function() return ST.valid end,
  api = API_URL,
}
end)()
return LIC
end)()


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

-- Peticion al servidor de licencias a traves del modulo MA3 PROTECT (licencia + USB vinculado).
-- Devuelve texto | nil, codigo ("NOKEY", "NOUSB", "NET" o el codigo ERR_ del servidor sin el prefijo)
local function licCall(action, extra)
  local okc, r = pcall(LIC.call, action, extra, 40)
  if not okc or type(r) ~= "table" then log("licencia: error interno"); return nil, "NET" end
  if r.nokey then return nil, "NOKEY" end
  if r.nousb then return nil, "NOUSB" end
  local body = tostring(r.body or ""):gsub("\r", "")
  if r.http ~= 200 or body == "" then log(string.format("licencia: sin respuesta util (http %s, %d bytes)", tostring(r.http), #body)); return nil, "NET" end
  local first = body:match("^[^\n]*") or ""
  if first:match("^ERR_%u+$") then return nil, first:sub(5) end
  if first:sub(1, 2) ~= "OK" then
    log(string.format("licencia: respuesta no reconocida (%d bytes): %s", #body, (body:gsub("%s+", " "):sub(1, 90))))
    return nil, "NET"
  end
  return body
end

local function licRegistered()
  local ok, v = pcall(LIC.registered)
  return ok and v == true
end

local function loadPremium(cat)
  S.licenseInfo = nil
  if not licenseEnabled() or not licRegistered() then return end
  local cacheF, cacheT = workDir .. sep .. "premium6_cache.txt", workDir .. sep .. "premium6_cache.ts"
  os.remove(workDir .. sep .. "premium_cache.txt"); os.remove(workDir .. sep .. "premium_cache.ts") -- copia de la 0.5.0 (otro sistema): nunca se usa
  local text, code = licCall("catalog")
  if text then
    if applyPremium(cat, text, false) then
      writeFile(cacheF, text); writeFile(cacheT, tostring(os.time()))
    end
    return
  end
  if code == "NOUSB" then
    S.licenseInfo = { state = "nousb" }
    log("licencia: el USB vinculado no esta conectado")
    return
  end
  if code ~= "NET" then
    S.licenseInfo = { state = "invalid", code = tostring(code) }
    log("licencia no aceptada: " .. tostring(code))
    return
  end
  -- sin conexion: copia local reciente (solo para ver el catalogo; instalar siempre requiere internet)
  local ctext = readFile(cacheF) or ""
  local ts = tonumber((readFile(cacheT) or ""):match("%d+")) or 0
  local hh = split((ctext:match("^[^\n]*") or ""):gsub("\r$", ""))
  local today = os.date("%Y-%m-%d")
  if hh[1] == "OK" and os.time() - ts <= PREMIUM_CACHE_DAYS * 86400 and (hh[4] or "") >= today then
    applyPremium(cat, ctext, true)
  else
    S.licenseInfo = { state = "offline" }
    log("licencia: sin conexion y sin copia local valida")
  end
end

local function licenseSummary()
  local li = S.licenseInfo
  if not licRegistered() then return "Sin licencia: solo plugins libres. El botón LICENCIA añade los de tu licencia" end
  if not li then return "Licencia registrada" end
  if li.state == "ok" then
    local who = (li.customer ~= "" and (li.customer .. "  -  ") or "")
    local untilTxt = (li.validUntil ~= "" and ("hasta " .. li.validUntil .. "  -  ") or "")
    return string.format("Licencia válida  -  %s%s%d plugin(s) de licencia%s", who, untilTxt, li.count or 0,
      li.offline and "  (sin conexión)" or "")
  elseif li.state == "nousb" then
    return "Conecta el USB vinculado a tu licencia para ver tus plugins"
  elseif li.state == "invalid" then
    if li.code == "EXPIRED" then return "Licencia caducada: solo plugins libres" end
    if li.code == "NOUSB" then return "Este USB no está vinculado a tu licencia: solo plugins libres" end
    if li.code == "NOKEY" then return "No se encuentra la clave de licencia en este equipo ni en el USB: pulsa LICENCIA > CAMBIAR LICENCIA y escríbela" end
    if li.code == "NOTFOUND" then return "Clave de licencia no encontrada en el servidor: pulsa LICENCIA > CAMBIAR LICENCIA" end
    if li.code == "SERVER" then return "El servidor de licencias dio un error (revisa la pestaña CATALOGO y Ejecuciones en Apps Script)" end
    if li.code == "BADREQUEST" then return "El servidor no reconoce la petición: ¿publicaste la Nueva versión del Código.gs?" end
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
    -- paquete de licencia: el servidor lo entrega solo con licencia valida y USB vinculado (en base64)
    local body, code = licCall("package", { { "id", e.id }, { "version", rel.version } })
    if not body then
      if code == "NET" then return false, "sin conexion a internet" end
      if code == "NOUSB" or code == "NOKEY" then return false, "conecta el USB vinculado a tu licencia" end
      return false, "licencia no valida o caducada"
    end
    local first = body:match("^[^\n]*") or ""
    local bin = b64dec(body:sub(#first + 2))
    if #bin == 0 or not writeFile(pkg, bin) then return false, "paquete vacio o ilegible" end
    okd = true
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
updLogoIcon = function() if S.logoOk then return LOGO_NAME end return nil end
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
          local doReg = true
          if licRegistered() then
            local oki, inf = pcall(LIC.info)
            if oki and type(inf) == "table" then
              local r = MessageBox({ title = "Licencia",
                message = "CLIENTE: " .. tostring(inf.customer ~= "" and inf.customer or "-") .. "\nPRODUCT ID: " .. tostring(inf.productId ~= "" and inf.productId or "-")
                  .. "\nFECHA LIMITE: " .. tostring(inf.validUntil ~= "" and inf.validUntil or "-") .. "\nUSB VINCULADO: " .. tostring(inf.usbName ~= "" and inf.usbName or "-"),
                commands = { { value = 2, name = "CAMBIAR LICENCIA" }, { value = 1, name = "OK" } } })
              doReg = type(r) == "table" and r.result == 2
            end
          end
          if doReg then
            setStatus("Licencia...")
            os.remove(workDir .. sep .. "premium6_cache.txt"); os.remove(workDir .. sep .. "premium6_cache.ts")
            local okw = pcall(LIC.showRegistration, updLogoIcon())
            if okw then pcall(LIC.pump) end
          end
          setStatus("Comprobando licencia...")
          local c2, e2 = loadCatalog()
          if c2 then
            cat = c2; S.rows = evaluate(cat); S.tab = "online"; buildUI(S.rows); setStatus(licenseSummary())
          else setStatus(e2 == "NET" and "Sin conexión a internet" or "No se pudo comprobar la licencia") end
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
