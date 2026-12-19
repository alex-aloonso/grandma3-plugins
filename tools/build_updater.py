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
