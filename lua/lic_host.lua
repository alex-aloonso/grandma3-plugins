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
