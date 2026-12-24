#!/usr/bin/env python3
"""Compila el Plugin Updater: inyecta base_url, clave publica y constantes SHA-256, y empaqueta el XML."""
import json, os, re, subprocess, sys, math
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
sys.path.insert(0, os.path.dirname(__file__))
cfg = json.load(open(os.path.join(ROOT, "config.json"), encoding="utf-8"))
pub = open(os.path.join(ROOT, "keys", "public.pem")).read().strip()
cng = json.load(open(os.path.join(ROOT, "keys", "public.json")))["cng_b64"]
ver = sys.argv[1] if len(sys.argv) > 1 else "0.1.0.0"

def primes(n):
    p, c = [], 2
    while len(p) < n:
        if all(c % q for q in p): p.append(c)
        c += 1
    return p
def icbrt(x):
    lo, hi = 0, 1 << ((x.bit_length() // 3) + 2)
    while lo < hi:
        m = (lo + hi + 1) // 2
        if m ** 3 <= x: lo = m
        else: hi = m - 1
    return lo
P = primes(64)
K = [icbrt(p << 96) & 0xffffffff for p in P]
H = [math.isqrt(p << 64) & 0xffffffff for p in P[:8]]
fmt = lambda v: "\n".join("  " + ", ".join("0x%08x" % x for x in v[i:i+4]) + "," for i in range(0, len(v), 4))

src = open(os.path.join(ROOT, "lua", "PluginUpdater.template.lua"), encoding="utf-8").read()
common = open(os.path.join(ROOT, "lua", "common.lua"), encoding="utf-8").read()
logo = open(os.path.join(ROOT, "lua", "logo.lua"), encoding="utf-8").read()
gca = open(os.path.join(ROOT, "lua", "google_ca.lua"), encoding="utf-8").read()
src = src.replace("--@@INCLUDE common.lua@@", common).replace("--@@INCLUDE logo.lua@@", logo).replace("--@@INCLUDE google_ca.lua@@", gca)
# ---- modulo de licencias MA3 PROTECT (kit) + anfitrion de Alonso Plugins ----
def sub_once(text, old, new_, label):
    if text.count(old) != 1:
        raise SystemExit("No encuentro (o esta repetido) el punto a modificar en el modulo de licencias: %s [%d veces]" % (label, text.count(old)))
    return text.replace(old, new_)

def pubkeys_lua(path):
    d = json.load(open(path, encoding="utf-8"))
    n = d["n"].lower().strip()
    if not re.fullmatch(r"[0-9a-f]{512}", n):
        raise SystemExit("La clave publica no parece RSA-2048 (n debe tener 512 cifras hexadecimales)")
    out = '{\n  ["%s"] = {\n    n  = "%s",\n' % (d["kid"], n)
    if d.get("r2"):
        out += '    r2 = "%s",\n' % d["r2"].lower().strip()
    return out + "  },\n}"

CALL_FN = """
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


if __LIC_TEST then"""

def lic_block(cfg):
    host = open(os.path.join(ROOT, "lua", "lic_host.lua"), encoding="utf-8").read()
    mod = open(os.path.join(ROOT, "lua", "lic_module.lua"), encoding="utf-8").read()
    core = open(os.path.join(ROOT, "lua", "Ma3LicenseCore.lua"), encoding="utf-8").read().rstrip() + "\n"
    keyf = os.path.join(ROOT, "lua", "public_key.json")
    api = cfg.get("license_url", "")
    mod = mod.replace("@@CORE@@", core).replace("@@PUBKEYS@@", pubkeys_lua(keyf)).replace("@@API_URL@@", api)
    # Alonso Plugins: producto de aplicacion; cualquier licencia valida puede registrarse (el servidor lo permite)
    mod = sub_once(mod, 'local PRODUCT = "ShowCloud"', 'local PRODUCT = "AlonsoPlugins"', "PRODUCT")
    mod = sub_once(mod, 'if not okProd then return "WRONG_PRODUCT", info end',
                   'if not okProd and want ~= "ALONSOPLUGINS" then return "WRONG_PRODUCT", info end', "producto de aplicacion")
    mod = sub_once(mod, "local function request(action, key, entry, timeout)", "local function request(action, key, entry, timeout, extra)", "request: extra")
    mod = sub_once(mod, '  log("licencia: enviando %s al servidor", action)\n',
                   '  for _, kv in ipairs(extra or {}) do form[#form + 1] = kv end\n  log("licencia: enviando %s al servidor", action)\n', "request: campos extra")
    mod = sub_once(mod, ' necesita una licencia vinculada a un USB.', ' admite una licencia (opcional) vinculada a un USB para mostrar tus plugins de pago.', "texto de ayuda")
    # el numero de serie del USB no debe aparecer nunca en el monitor del sistema ni en los registros
    mod = sub_once(mod, '''    log("licencia:   USB VID=%s PID=%s serie=[%s] (%d caracteres) fabricante=[%s] modelo=[%s] -> %s",
      tostring(id.vid), tostring(id.pid), tostring(id.serial), #tostring(id.serial), tostring(d.manufacturer or ""),
      tostring(d.product or d.model or ""), id.ok and "valido" or ("NO VALIDO: " .. tostring(id.code)))''',
                   '''    log("licencia:   USB fabricante=[%s] modelo=[%s] -> %s",
      tostring(d.manufacturer or ""), tostring(d.product or d.model or ""), id.ok and "valido" or ("NO VALIDO: " .. tostring(id.code)))''', "log sin numero de serie")
    mod = sub_once(mod, "\nif __LIC_TEST then", CALL_FN, "funcion call")
    mod = sub_once(mod, "  gclient = gclient,\n", "  gclient = gclient,\n  call = call,\n  registered = registered,\n", "exportar call")
    return "local updLogoIcon = function() return nil end\nlocal LIC = (function()\n" + host.rstrip() + "\n" + mod.rstrip() + "\nreturn LIC\nend)()\n"

src = src.replace("--@@INCLUDE lic_block@@", lic_block(cfg))
if not cfg.get("license_url","").startswith("https://"):
    print("AVISO: config.json no tiene license_url (https). El boton LICENCIA no aparecera.")
src = src.replace("__K_TABLE__", fmt(K)).replace("__H_TABLE__", fmt(H))
src = src.replace("__BASE_URL__", cfg["base_url"].rstrip("/")).replace("__LICENSE_URL__", cfg.get("license_url", "")).replace("__PUBKEY_PEM__", pub).replace("__PUBKEY_CNG__", cng)
os.makedirs(os.path.join(ROOT, "build"), exist_ok=True)
out_lua = os.path.join(ROOT, "build", "PluginUpdater.lua")
open(out_lua, "w", encoding="utf-8", newline="\n").write(src)
os.makedirs(os.path.join(ROOT, "dist"), exist_ok=True)
subprocess.check_call([sys.executable, os.path.join(ROOT, "tools", "build_xml.py"), out_lua, "--name", "Alonso Plugins",
                       "--guid", "B5 44 78 A9 01 FB 52 50 93 33 A6 B5 48 88 BF 3F", "--component-guid", "FA 41 31 FA 58 63 59 45 9A 77 B0 24 AC 10 98 3F",
                       "--version", ver, "--appearance-file", os.path.join(ROOT, "assets", "appearance_alex_alonso.xml"), "--author", "Alex Alonso Del Hoyo", "-o", os.path.join(ROOT, "dist", "Plugin_Updater.xml")])
