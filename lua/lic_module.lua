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
local PRODUCT = "ShowCloud"
local API_URL = "@@API_URL@@"
local PUBKEYS = @@PUBKEYS@@
local REFRESH_AFTER = 6 * 3600          -- renovar al abrir si el token tiene mas de 6 horas
local MAXROWS = 4
local FAR_FUTURE = 4102444799

---------------------------------------------------------------------------
-- Nucleo: SHA-256, base64url, RSA-2048 PKCS#1 v1.5, identidad USB, token y estados
---------------------------------------------------------------------------
local Core = (function()
@@CORE@@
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
    log("licencia:   USB VID=%s PID=%s serie=[%s] (%d caracteres) fabricante=[%s] modelo=[%s] -> %s",
      tostring(id.vid), tostring(id.pid), tostring(id.serial), #tostring(id.serial), tostring(d.manufacturer or ""),
      tostring(d.product or d.model or ""), id.ok and "valido" or ("NO VALIDO: " .. tostring(id.code)))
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

local function request(action, key, entry, timeout)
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
    message = PRODUCT .. " necesita una licencia vinculada a un USB.\n\n1) Escribe tu clave de licencia.\n2) Elige en la lista el USB que quieres vincular y pulsa REGISTRAR (hace falta Internet solo esta vez).\n\nDespues " .. PRODUCT .. " funciona sin conexion mientras la licencia sea valida y ese USB este conectado. Con Internet, la licencia se renueva sola al abrir el plugin.",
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
  productMatches = function(raw) return tostring(raw or ""):upper() == "ALL" or tostring(raw or ""):upper() == PRODUCT:upper() end,
  isValid = function() return ST.valid end,
  api = API_URL,
}
end)()
