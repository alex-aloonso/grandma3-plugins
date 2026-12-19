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
__K_TABLE__
}

local function rrot(x, n)
  return ((x >> n) | (x << (32 - n))) & 0xffffffff
end

local function sha256(msg)
  local h = {
__H_TABLE__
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
