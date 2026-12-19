#!/usr/bin/env python3
"""Pasa un plugin YA publicado (libre) a plugin de LICENCIA.

  py tools/make_premium.py <id> --product <ProductID>

Mueve plugins/<id>/ a premium/plugins/<id>/ (carpeta ignorada por git), apunta el ProductID en plugin.json
y te dice los pasos siguientes. Las versiones antiguas seguiran en el historial de Git: ver README (seccion
"Quitar versiones antiguas del historial").
"""
import argparse, json, re, shutil, sys
from pathlib import Path
ROOT = Path(__file__).resolve().parent.parent
ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument("id"); ap.add_argument("--product", required=True, help="ProductID de licencia que da acceso (ALL siempre vale)")
a = ap.parse_args()
if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9 _\-]*", a.product): sys.exit("--product: letras, numeros, espacios, _ y -")
src = ROOT / "plugins" / a.id
dst = ROOT / "premium" / "plugins" / a.id
if not src.is_dir(): sys.exit(f"No existe plugins/{a.id}")
if dst.exists(): sys.exit(f"Ya existe premium/plugins/{a.id}")
dst.parent.mkdir(parents=True, exist_ok=True)
shutil.move(str(src), str(dst))
mp = dst / "plugin.json"
meta = json.loads(mp.read_text(encoding="utf-8")) if mp.exists() else {"id": a.id, "name": a.id, "category": "General", "author": "Alex Alonso Del Hoyo", "description": "", "releases": {}}
meta["product"] = a.product
mp.write_text(json.dumps(meta, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
print(f"Movido a premium/plugins/{a.id} (producto {a.product}).\n\nSiguientes pasos:\n"
      "  1) py tools/publish.py                  (regenera docs/ SIN este plugin y firma las filas de licencia)\n"
      f"  2) py tools/push_premium.py --id {a.id}   (sube el XML y la fila al servidor de licencias)\n"
      "  3) git add -A\n"
      f"     git commit -m \"{a.id} pasa a licencia\"\n"
      "     git push")
