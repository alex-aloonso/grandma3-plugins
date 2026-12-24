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

local UPD_VERSION = "0.6.4"
local SELF_ID = "plugin-updater"
local BASE_URL = "__BASE_URL__"
local PUB_PEM = [==[__PUBKEY_PEM__]==]
local PUB_CNG = "__PUBKEY_CNG__"
local TIMEOUT = 40
local LICENSE_URL = "__LICENSE_URL__"       -- servidor de licencias (Apps Script); vacio = sin plugins de licencia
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

--@@INCLUDE common.lua@@
--@@INCLUDE google_ca.lua@@
--@@INCLUDE lic_block@@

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

--@@INCLUDE logo.lua@@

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
