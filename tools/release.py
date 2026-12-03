#!/usr/bin/env python3
"""Publica una version nueva de un plugin en un solo comando.

  py tools/release.py "C:\\ruta\\MiPlugin.xml" --id mi-plugin --note "Arreglado X" --note "Nuevo Y" --push
  py tools/release.py MiPlugin.lua --id mi-plugin --name "Mi Plugin" --version 1.5.0.0 --note "..." --push

- .xml (export de MA3): la version se lee del propio XML.
- .lua: hay que indicar --name y --version (4 numeros); se empaqueta con tu logo.
- Copia a plugins/<id>/<id>-<version>.xml, actualiza plugin.json (novedades, categoria...),
  regenera y firma el catalogo y, con --push, lo sube a GitHub.
"""
import argparse, json, re, shutil, subprocess, sys, xml.etree.ElementTree as ET
from pathlib import Path
ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(Path(__file__).parent))
import build_xml

def vkey(v): return tuple(int(x) for x in v.split("."))
def run(*cmd, check=True):
    r = subprocess.run(cmd, cwd=ROOT)
    if check and r.returncode: sys.exit(f"ERROR: fallo {' '.join(map(str, cmd))}")
    return r.returncode

ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument("file"); ap.add_argument("--id", required=True)
ap.add_argument("--name"); ap.add_argument("--version")
ap.add_argument("--note", action="append", default=[], help="linea de novedades (repetible)")
ap.add_argument("--category"); ap.add_argument("--description"); ap.add_argument("--ma3-min"); ap.add_argument("--ma3-max")
ap.add_argument("--no-appearance", action="store_true", help="(.lua) no incluir el logo en el paquete")
ap.add_argument("--push", action="store_true", help="git add/commit/push al terminar")
a = ap.parse_args()
if not re.fullmatch(r"[a-z0-9][a-z0-9\-]*", a.id): sys.exit("--id: solo minusculas, numeros y guiones")
src = Path(a.file)
if not src.exists(): sys.exit(f"No existe {src}")
pdir = ROOT / "plugins" / a.id; pdir.mkdir(parents=True, exist_ok=True)

if src.suffix.lower() == ".xml":
    up = ET.parse(src).getroot().find("UserPlugin")
    if up is None: sys.exit("El XML no contiene <UserPlugin>")
    ver = up.get("Version")
    name = a.name or up.get("Name") or a.id
    data = src.read_bytes()
elif src.suffix.lower() == ".lua":
    if not (a.name and a.version): sys.exit("Para un .lua indica --name y --version")
    ver, name = a.version, a.name
    ap_arg = None if a.no_appearance else ("ALEX ALONSO", (ROOT / "assets" / "appearance_alex_alonso.xml").read_text(encoding="utf-8"))
    data = build_xml.build(src.read_bytes(), name, ver, "Alex Alonso Del Hoyo",
                           build_xml.guid("plugin:" + name), build_xml.guid("component:" + name), None, ap_arg).encode("utf-8")
else:
    sys.exit("Solo .xml o .lua")
if not ver or not re.fullmatch(r"\d+\.\d+\.\d+\.\d+", ver): sys.exit(f"Version '{ver}' no tiene 4 numeros")
old = [p.stem[len(a.id) + 1:] for p in pdir.glob(f"{a.id}-*.xml")]
dest = pdir / f"{a.id}-{ver}.xml"
if old and vkey(ver) <= max(vkey(v) for v in old if re.fullmatch(r"[\d.]+", v)) and not dest.exists():
    sys.exit(f"La version {ver} no es mayor que las publicadas ({', '.join(sorted(old))}). Sube el numero de version.")
if dest.exists() and dest.read_bytes() != data:
    sys.exit(f"{dest.name} ya existe con otro contenido. Cada version publicada es inmutable: sube el numero de version.")
dest.write_bytes(data)
print(f"Copiado {dest.relative_to(ROOT)}")

run(sys.executable, "tools/publish.py", check=False)      # crea/actualiza plugin.json
mp = pdir / "plugin.json"
meta = json.loads(mp.read_text(encoding="utf-8"))
meta["name"] = name if not meta.get("name") or a.name else meta["name"]
for k in ("category", "description"):
    if getattr(a, k): meta[k] = getattr(a, k)
rel = meta.setdefault("releases", {}).setdefault(ver, {})
if a.note: rel["changelog"] = a.note
if a.ma3_min: rel["ma3_min"] = a.ma3_min
if a.ma3_max: rel["ma3_max"] = a.ma3_max
mp.write_text(json.dumps(meta, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
run(sys.executable, "tools/publish.py")
if not a.note: print("AVISO: sin --note: la version sale sin novedades.")
if a.push:
    run("git", "add", "-A")
    run("git", "commit", "-m", f"{name} {ver}")
    run("git", "push")
    print("Subido a GitHub. En 1-3 minutos estara disponible para los usuarios.")
else:
    print(f'\nPara subirlo:\n  git add -A\n  git commit -m "{name} {ver}"\n  git push')
