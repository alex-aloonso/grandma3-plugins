#!/usr/bin/env python3
"""Genera el catalogo publico (carpeta docs/) a partir de plugins/<id>/*.xml.

Estructura de entrada:
  plugins/<id>/plugin.json            metadatos y notas de cada version (se crea solo si falta)
  plugins/<id>/<id>-<version>.xml     paquete (XML de grandMA3, version de 4 numeros)

Salida (para GitHub Pages, carpeta /docs):
  docs/catalog.tsv    lo lee el actualizador dentro de grandMA3 (sin necesidad de parser JSON)
  docs/catalog.json   copia completa para otras herramientas
  docs/catalog.csv    para la hoja de Google (=IMPORTDATA)
  docs/index.html     pagina publica de novedades
  docs/packages/<id>/<id>-<version>.xml

Uso:  python3 tools/publish.py            (publica)
      python3 tools/publish.py --check    (solo valida, no escribe docs/)
"""
import argparse, base64, csv, datetime, hashlib, html, json, re, shutil, subprocess, sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PLUGINS = ROOT / "plugins"
DOCS = ROOT / "docs"
# Plugins de licencia: NUNCA dentro de docs/ ni de plugins/ (son publicos). Viven en premium/ (ignorado por git)
PREMIUM = ROOT / "premium"
PREMIUM_PLUGINS = PREMIUM / "plugins"
PREMIUM_OUT = PREMIUM / "out"
CATALOG_VERSION = 1
ID_RE = re.compile(r"^[a-z0-9][a-z0-9-]*$")
VER_RE = re.compile(r"^\d+\.\d+\.\d+\.\d+$")

errors, warnings = [], []
def err(m): errors.append(m)
def warn(m): warnings.append(m)

def vkey(v): return tuple(int(x) for x in v.split("."))

def load_config():
    p = ROOT / "config.json"
    cfg = {"base_url": "https://USUARIO.github.io/REPO", "ma3_min_default": "2.5.0.0",
           "site_title": "Plugins grandMA3 - Alex Alonso Del Hoyo"}
    if p.exists():
        cfg.update(json.loads(p.read_text(encoding="utf-8")))
    else:
        p.write_text(json.dumps(cfg, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        warn("Creado config.json: edita base_url con la URL real de GitHub Pages")
    cfg["base_url"] = cfg["base_url"].rstrip("/")
    return cfg

def inspect_xml(path: Path):
    """Valida el XML del plugin y devuelve (name, version, guid)."""
    try:
        root = ET.parse(path).getroot()
    except ET.ParseError as e:
        err(f"{path.name}: XML mal formado ({e})"); return None
    up = root.find("UserPlugin")
    if root.tag != "GMA3" or up is None:
        err(f"{path.name}: se esperaba <GMA3><UserPlugin>"); return None
    name, ver, guid = up.get("Name"), up.get("Version"), up.get("Guid")
    if not ver or not VER_RE.match(ver): err(f"{path.name}: Version '{ver}' no tiene 4 numeros")
    if not guid: warn(f"{path.name}: UserPlugin sin Guid (export de MA3 sin Guid; se instalara por slot)")
    comps = up.findall("ComponentLua")
    if not comps: err(f"{path.name}: sin ComponentLua")
    for c in comps:
        fc = c.find("FileContent")
        blocks = fc.findall("Block") if fc is not None else []
        if not blocks:
            err(f"{path.name}: ComponentLua sin bloques"); continue
        try:
            data = b"".join(base64.b64decode(b.get("Base64", ""), validate=True) for b in blocks)
        except Exception as e:
            err(f"{path.name}: Base64 invalido ({e})"); continue
        if fc.get("Size") != str(len(blocks)):
            warn(f"{path.name}: Size={fc.get('Size')} pero hay {len(blocks)} bloques "
                 "(en vuestra 2.5.1.1 Size = numero de bloques)")
        if not data.strip():
            err(f"{path.name}: el Lua esta vacio")
    return name, ver, guid

def clean(text, n=300):
    return re.sub(r"[\t\r\n]+", " ", str(text)).strip()[:n]

def collect(cfg, base=None, premium=False):
    base = base or PLUGINS
    plugins = []
    for pdir in sorted(p for p in base.iterdir() if p.is_dir()):
        pid = pdir.name
        if not ID_RE.match(pid):
            err(f"carpeta '{pid}': el id debe ser minusculas, numeros y guiones"); continue
        xmls = sorted(pdir.glob("*.xml"))
        if not xmls:
            warn(f"{pid}: sin ficheros .xml, se ignora"); continue
        meta_path = pdir / "plugin.json"
        meta = json.loads(meta_path.read_text(encoding="utf-8")) if meta_path.exists() else None
        guids, found = set(), {}
        for x in xmls:
            info = inspect_xml(x)
            if not info: continue
            name, ver, guid = info
            if x.stem != f"{pid}-{ver}":
                err(f"{x.name}: el nombre debe ser '{pid}-{ver}.xml' (Version del XML = {ver})")
                continue
            if guid: guids.add(guid)
            found[ver] = (x, name)
        if len(guids) > 1:
            err(f"{pid}: el Guid cambia entre versiones {sorted(guids)}; debe ser el mismo siempre")
        if not found: continue
        if meta is None:
            latest_name = found[max(found, key=vkey)][1]
            meta = {"id": pid, "name": latest_name or pid, "category": "General",
                    "author": "Alex Alonso Del Hoyo", "description": "", "releases": {}}
            warn(f"{pid}: creado plugin.json; completa categoria y descripcion")
        meta.setdefault("releases", {})
        if premium and not str(meta.get("product", "")).strip():
            err(f"{pid}: plugin de licencia sin \"product\" en plugin.json (ProductID, p. ej. TCcommanderPRO)"); continue
        changed = meta_path.exists() is False
        for ver in found:
            if ver not in meta["releases"]:
                meta["releases"][ver] = {"date": datetime.date.today().isoformat(),
                                         "ma3_min": cfg["ma3_min_default"], "ma3_max": "",
                                         "changelog": []}
                warn(f"{pid} {ver}: nueva version; anade changelog y ma3_min en plugin.json")
                changed = True
        for ver in list(meta["releases"]):
            if ver not in found:
                warn(f"{pid}: plugin.json describe {ver} pero no existe su XML (se ignora)")
        if changed:
            meta_path.write_text(json.dumps(meta, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        releases = []
        for ver in sorted(found, key=vkey, reverse=True):
            x, _ = found[ver]
            raw = x.read_bytes()
            r = meta["releases"][ver]
            if r.get("withdrawn"):
                continue
            releases.append({
                "version": ver, "date": r.get("date", ""), "ma3_min": r.get("ma3_min", ""),
                "ma3_max": r.get("ma3_max", ""), "size": len(raw),
                "sha256": hashlib.sha256(raw).hexdigest(),
                "path": f"packages/{pid}/{x.name}",
                "changelog": [clean(c) for c in r.get("changelog", [])],
                "_src": x})
        if not releases: continue
        plugins.append({"id": pid, "name": meta.get("name", pid), "category": meta.get("category", ""),
                        "author": meta.get("author", ""), "description": clean(meta.get("description", ""), 500),
                        "product": str(meta.get("product", "")).strip(),
                        "guid": next(iter(guids)) if guids else "",
                        "latest_version": releases[0]["version"], "releases": releases})
    return plugins

def write_outputs(cfg, plugins):
    if DOCS.exists():
        shutil.rmtree(DOCS)
    (DOCS / "packages").mkdir(parents=True)
    (DOCS / ".nojekyll").write_text("")
    now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    for p in plugins:
        dest = DOCS / "packages" / p["id"]
        dest.mkdir(parents=True, exist_ok=True)
        for r in p["releases"]:
            shutil.copyfile(r["_src"], dest / r["_src"].name)

    # TSV para Lua: linea 1 = cabecera de catalogo, linea 2 = nombres de columna
    cols = ["id", "name", "category", "version", "latest", "date", "ma3_min", "ma3_max",
            "size", "sha256", "path", "guid", "changelog"]
    with open(DOCS / "catalog.tsv", "w", encoding="utf-8", newline="\n") as f:
        f.write(f"catalog_version\t{CATALOG_VERSION}\t{now}\n")
        f.write("\t".join(cols) + "\n")
        for p in plugins:
            for r in p["releases"]:
                row = [p["id"], clean(p["name"], 80), clean(p["category"], 40), r["version"],
                       "1" if r["version"] == p["latest_version"] else "0", r["date"], r["ma3_min"],
                       r["ma3_max"], str(r["size"]), r["sha256"], r["path"], clean(p["guid"], 60),
                       " | ".join(r["changelog"])]
                f.write("\t".join(clean(c, 600) for c in row) + "\n")

    # JSON completo
    public = []
    for p in plugins:
        q = {k: v for k, v in p.items() if k != "releases"}
        q["releases"] = [{k: v for k, v in r.items() if k != "_src"} for r in p["releases"]]
        public.append(q)
    (DOCS / "catalog.json").write_text(json.dumps(
        {"catalog_version": CATALOG_VERSION, "generated_at": now, "base_url": cfg["base_url"],
         "plugins": public}, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    # CSV para la hoja de Google
    with open(DOCS / "catalog.csv", "w", encoding="utf-8", newline="") as f:
        w = csv.writer(f)
        w.writerow(["Plugin", "Categoria", "Version", "Ultima", "Fecha", "MA3 minima", "MA3 maxima",
                    "Tamano (KB)", "Novedades", "Descarga"])
        for p in plugins:
            for r in p["releases"]:
                w.writerow([p["name"], p["category"], r["version"],
                            "SI" if r["version"] == p["latest_version"] else "",
                            r["date"], r["ma3_min"], r["ma3_max"], round(r["size"] / 1024, 1),
                            " | ".join(r["changelog"]), f"{cfg['base_url']}/{r['path']}"])

    # pagina publica
    rows = []
    for p in plugins:
        for r in p["releases"]:
            cl = "".join(f"<li>{html.escape(c)}</li>" for c in r["changelog"])
            tag = ' <span class="tag">ultima</span>' if r["version"] == p["latest_version"] else ""
            rows.append(
                f"<tr><td><b>{html.escape(p['name'])}</b><br><small>{html.escape(p['category'])}</small></td>"
                f"<td>{r['version']}{tag}</td><td>{html.escape(r['date'])}</td>"
                f"<td>{html.escape(r['ma3_min'])}{(' - ' + html.escape(r['ma3_max'])) if r['ma3_max'] else '+'}</td>"
                f"<td><ul>{cl}</ul></td>"
                f"<td><a href=\"{r['path']}\">XML</a><br><small>{round(r['size'] / 1024, 1)} KB</small></td></tr>")
    title = html.escape(cfg["site_title"])
    (DOCS / "index.html").write_text(f"""<!doctype html>
<html lang="es"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>{title}</title>
<style>body{{font:15px system-ui,sans-serif;margin:2rem auto;max-width:1000px;padding:0 1rem;color:#222}}
table{{border-collapse:collapse;width:100%}}th,td{{border-bottom:1px solid #ddd;padding:.5rem;text-align:left;vertical-align:top}}
th{{background:#f4f4f4}}ul{{margin:0;padding-left:1.1rem}}.tag{{background:#1a7f37;color:#fff;border-radius:4px;padding:0 .4rem;font-size:.75rem}}
small{{color:#666}}</style></head><body>
<h1>{title}</h1>
<p>Novedades y descargas. Actualizado: {now}. Tambien disponible como <a href="catalog.csv">CSV</a> y <a href="catalog.json">JSON</a>.</p>
<table><tr><th>Plugin</th><th>Version</th><th>Fecha</th><th>grandMA3</th><th>Novedades</th><th>Descarga</th></tr>
{''.join(rows)}
</table></body></html>
""", encoding="utf-8")

def write_premium(plugins, private):
    """premium/out/: rows.tsv (filas FIRMADAS, 14 columnas) y packages/. Se sube al servidor, no a GitHub."""
    sys.path.insert(0, str(Path(__file__).parent))
    from sign import sign_bytes
    if PREMIUM_OUT.exists():
        shutil.rmtree(PREMIUM_OUT)
    (PREMIUM_OUT / "packages").mkdir(parents=True)
    lines = []
    for p in plugins:
        dest = PREMIUM_OUT / "packages" / p["id"]
        dest.mkdir(parents=True, exist_ok=True)
        for r in p["releases"]:
            shutil.copyfile(r["_src"], dest / r["_src"].name)
            f = [p["id"], clean(p["name"], 80), clean(p["category"], 40), clean(p["product"], 60), r["version"],
                 r["date"], r["ma3_min"], r["ma3_max"], str(r["size"]), r["sha256"], clean(p["guid"], 60),
                 " | ".join(r["changelog"])]
            f = [clean(c, 600) for c in f]
            raw, der = sign_bytes(("PREMIUM1\t" + "\t".join(f)).encode("utf-8"), private)
            lines.append("\t".join(f + [raw, der]))
    (PREMIUM_OUT / "rows.tsv").write_text("\n".join(lines) + ("\n" if lines else ""), encoding="utf-8", newline="\n")

def ensure_gitignore():
    gi = ROOT / ".gitignore"
    txt = gi.read_text(encoding="utf-8") if gi.exists() else ""
    if not re.search(r"^/?premium/?\s*$", txt, re.M):
        gi.write_text(txt + ("" if txt.endswith("\n") or not txt else "\n") + "premium/\n", encoding="utf-8")
        print("Anadido premium/ a .gitignore")
    try:
        r = subprocess.run(["git", "ls-files", "premium"], cwd=ROOT, capture_output=True, text=True)
        if r.returncode == 0 and r.stdout.strip():
            warn("premium/ ESTA en git (publico). Ejecuta: git rm -r --cached premium")
    except Exception:
        pass

def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--check", action="store_true", help="solo validar")
    ap.add_argument("--no-sign", action="store_true", help="publicar SIN firmar (los actualizadores rechazaran el catalogo)")
    ap.add_argument("--private", default=str(Path.home() / ".plugin-updater" / "private.key"))
    a = ap.parse_args()
    PLUGINS.mkdir(exist_ok=True)
    cfg = load_config()
    plugins = collect(cfg)
    premium = []
    if PREMIUM_PLUGINS.exists():
        premium = collect(cfg, PREMIUM_PLUGINS, premium=True)
        clash = {p["id"] for p in plugins} & {p["id"] for p in premium}
        for c in sorted(clash):
            err(f"{c}: existe como libre (plugins/) y de licencia (premium/plugins/); deja solo uno")
        ensure_gitignore()
    for w in warnings: print("AVISO:", w)
    for e in errors: print("ERROR:", e)
    if errors:
        sys.exit(1)
    if not a.check:
        if not a.no_sign and not Path(a.private).exists():
            sys.exit(f"ERROR: no existe la clave privada {a.private}. Ejecuta tools/keygen.py (o usa --no-sign).")
        write_outputs(cfg, plugins)
        if not a.no_sign:
            sys.path.insert(0, str(Path(__file__).parent))
            from sign import sign_file
            sign_file(DOCS / "catalog.tsv", DOCS / "catalog.sig", a.private)
            print("Catalogo firmado: docs/catalog.sig")
        if PREMIUM_PLUGINS.exists():
            if a.no_sign:
                print("AVISO: los plugins de licencia no se generan con --no-sign")
            else:
                write_premium(premium, a.private)
                print(f"Plugins de licencia firmados en premium/out/ ({sum(len(p['releases']) for p in premium)} versiones); subelos con tools/push_premium.py")
    n = sum(len(p["releases"]) for p in plugins)
    print(f"{'Validado' if a.check else 'Publicado'}: {len(plugins)} plugins libres, {n} versiones")

if __name__ == "__main__":
    main()
