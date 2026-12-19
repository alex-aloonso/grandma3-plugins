#!/usr/bin/env python3
"""Sube los plugins de LICENCIA al servidor de licencias (Apps Script + carpeta privada de Drive).

  py tools/push_premium.py                 sube lo que falte o haya cambiado
  py tools/push_premium.py --id mi-plugin  solo ese plugin
  py tools/push_premium.py --id mi-plugin --withdraw 1.0.0.0   retira esa version del servidor

Necesita en config.json "license_url" (la URL /exec) y el secreto de administrador en
~/.plugin-updater/admin_secret.txt (o variable ALONSO_ADMIN_SECRET). Ese secreto NO va al repo ni a los plugins.
"""
import argparse, base64, json, os, subprocess, sys, urllib.request, urllib.error
from pathlib import Path
ROOT = Path(__file__).resolve().parent.parent

def call(url, secret, payload):
    body = json.dumps(dict(payload, secret=secret)).encode("utf-8")
    req = urllib.request.Request(url, data=body, method="POST", headers={"Content-Type": "text/plain;charset=utf-8"})
    try:
        with urllib.request.urlopen(req, timeout=180) as r:
            txt = r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        sys.exit(f"ERROR HTTP {e.code} del servidor")
    except Exception as e:
        sys.exit(f"ERROR de red: {e}")
    try:
        return json.loads(txt)
    except ValueError:
        sys.exit("ERROR: el servidor no devolvio JSON (revisa que la implementacion del script este actualizada):\n" + txt[:300])

def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--id"); ap.add_argument("--withdraw", metavar="VERSION")
    ap.add_argument("--no-publish", action="store_true", help="no regenerar premium/out antes de subir")
    a = ap.parse_args()
    cfg = json.loads((ROOT / "config.json").read_text(encoding="utf-8"))
    url = cfg.get("license_url", "").strip()
    if not url.startswith("https://"): sys.exit('Falta "license_url" en config.json (la URL /exec del servidor de licencias)')
    secret = os.environ.get("ALONSO_ADMIN_SECRET", "").strip()
    sf = Path.home() / ".plugin-updater" / "admin_secret.txt"
    if not secret and sf.exists(): secret = sf.read_text(encoding="utf-8").strip()
    if not secret: sys.exit(f"Falta el secreto de administrador: guardalo en {sf}")

    if a.withdraw:
        if not a.id: sys.exit("--withdraw necesita --id")
        r = call(url, secret, {"op": "remove", "id": a.id, "version": a.withdraw})
        print(r.get("status") or r.get("error")); sys.exit(0 if r.get("ok") else 1)

    if not a.no_publish:
        if subprocess.run([sys.executable, str(ROOT / "tools" / "publish.py")], cwd=ROOT).returncode:
            sys.exit("ERROR: publish.py fallo")
    rows_f = ROOT / "premium" / "out" / "rows.tsv"
    if not rows_f.exists(): sys.exit("No hay premium/out/rows.tsv (no hay plugins de licencia)")
    rows = [l.split("\t") for l in rows_f.read_text(encoding="utf-8").splitlines() if l.strip()]
    if a.id: rows = [r for r in rows if r[0] == a.id]
    if not rows: sys.exit("Nada que subir")

    lst = call(url, secret, {"op": "list"})
    if not lst.get("ok"): sys.exit("ERROR: " + str(lst.get("error")))
    have = {(i["id"], i["version"]): i for i in lst.get("items", [])}
    sent = same = 0
    for r in rows:
        key = (r[0], r[4])
        cur = have.get(key)
        if cur and cur.get("row") == "\t".join(r):
            same += 1; continue
        payload = {"op": "put", "row": r}
        if not cur:
            xml = ROOT / "premium" / "out" / "packages" / r[0] / f"{r[0]}-{r[4]}.xml"
            payload["xmlB64"] = base64.b64encode(xml.read_bytes()).decode()
        res = call(url, secret, payload)
        if not res.get("ok"):
            sys.exit(f"ERROR subiendo {r[0]} {r[4]}: {res.get('error')}")
        print(f"  {r[0]} {r[4]}: {res.get('status')}")
        sent += 1
    print(f"Listo: {sent} subido(s), {same} sin cambios.")

if __name__ == "__main__":
    main()
