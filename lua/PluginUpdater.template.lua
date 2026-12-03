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
local BASE_URL = "__BASE_URL__"
local PUB_PEM = [==[__PUBKEY_PEM__]==]
local PUB_CNG = "__PUBKEY_CNG__"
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

--@@INCLUDE common.lua@@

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
