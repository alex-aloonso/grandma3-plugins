#!/usr/bin/env python3
"""Genera el par de claves de firma. La privada va FUERA del repo (por defecto ~/.plugin-updater/private.key)."""
import argparse, os, sys, json
sys.path.insert(0, os.path.dirname(__file__))
import p256
ap = argparse.ArgumentParser()
ap.add_argument("--private", default=os.path.expanduser("~/.plugin-updater/private.key"))
ap.add_argument("--keys-dir", default=os.path.join(os.path.dirname(__file__), "..", "keys"))
ap.add_argument("--force", action="store_true")
a = ap.parse_args()
if os.path.exists(a.private) and not a.force:
    sys.exit(f"Ya existe {a.private}. Si la regeneras, TODOS los usuarios deberán reinstalar el actualizador. Usa --force solo si es lo que quieres.")
d = p256.generate(); pt = p256.public(d)
os.makedirs(os.path.dirname(a.private), exist_ok=True)
with open(a.private, "w") as f: f.write("%064x\n" % d)
try: os.chmod(a.private, 0o600)
except OSError: pass
os.makedirs(a.keys_dir, exist_ok=True)
open(os.path.join(a.keys_dir, "public.pem"), "w", newline="\n").write(p256.pub_pem(pt))
json.dump({"spki_b64": p256.pub_der_b64(pt), "cng_b64": p256.pub_cng_b64(pt)},
          open(os.path.join(a.keys_dir, "public.json"), "w"), indent=1)
print("Clave privada:", a.private, "(HAZ COPIA DE SEGURIDAD, no la subas a GitHub)")
print("Clave pública en", os.path.abspath(a.keys_dir))
