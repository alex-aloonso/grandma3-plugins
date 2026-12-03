#!/usr/bin/env python3
"""Empaqueta un .lua como plugin XML de grandMA3 (bloques Base64 de 1024 bytes).

Formato verificado en vuestra consola 2.5.1.1:
  <GMA3><UserPlugin Name Guid Version><ComponentLua Guid><FileContent Size="N">
  <Block Base64="..."/> ...   (N = numero de bloques, cada bloque se codifica por separado)

Uso:
  python3 tools/build_xml.py src.lua --name "Mi Plugin" --version 1.0.0.0 -o out.xml
Los GUID se derivan del nombre (estables entre versiones) salvo que se indiquen.
"""
import argparse, base64, uuid, sys
from xml.sax.saxutils import quoteattr

NS = uuid.UUID("6f1d2c0e-3b7a-4c55-9a1e-2d7e5a0c9b11")

def guid(seed: str) -> str:
    return " ".join("%02X" % b for b in uuid.uuid5(NS, seed).bytes)

def build(lua: bytes, name: str, version: str, author: str, plugin_guid: str,
          comp_guid: str, data_version: str | None, appearance: tuple | None = None) -> str:
    blocks = [lua[i:i + 1024] for i in range(0, len(lua), 1024)] or [b""]
    root = "<GMA3 DataVersion=%s>" % quoteattr(data_version) if data_version else "<GMA3>"
    lines = ['<?xml version="1.0" encoding="utf-8"?>', root,
             "  <UserPlugin Name=%s%s Author=%s Guid=%s Version=%s>" % (
                 quoteattr(name), (" Appearance=%s" % quoteattr(appearance[0])) if appearance else "",
                 quoteattr(author), quoteattr(plugin_guid), quoteattr(version)),
             ] + ([appearance[1].rstrip("\n")] if appearance else []) + [
             "    <ComponentLua Guid=%s>" % quoteattr(comp_guid),
             '      <FileContent Size="%d">' % len(blocks)]
    for b in blocks:
        lines.append('        <Block Base64="%s"/>' % base64.b64encode(b).decode("ascii"))
    lines += ["      </FileContent>", "    </ComponentLua>", "  </UserPlugin>", "</GMA3>", ""]
    return "\n".join(lines)

def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("lua")
    ap.add_argument("--name", required=True)
    ap.add_argument("--version", required=True, help="4 numeros, p. ej. 1.0.0.0")
    ap.add_argument("--author", default="Alex Alonso Del Hoyo")
    ap.add_argument("--guid"); ap.add_argument("--component-guid")
    ap.add_argument("--data-version", default=None)
    ap.add_argument("--appearance-file", help="XML <DependencyExport> con la apariencia (logo) del plugin")
    ap.add_argument("--appearance-name", default="ALEX ALONSO")
    ap.add_argument("-o", "--output", required=True)
    a = ap.parse_args()
    if len(a.version.split(".")) != 4 or not all(p.isdigit() for p in a.version.split(".")):
        sys.exit("La version debe tener 4 numeros (ej. 1.0.0.0)")
    lua = open(a.lua, "rb").read()
    xml = build(lua, a.name, a.version, a.author,
                a.guid or guid("plugin:" + a.name), a.component_guid or guid("component:" + a.name),
                a.data_version,
                (a.appearance_name, open(a.appearance_file, encoding="utf-8").read()) if a.appearance_file else None)
    open(a.output, "w", encoding="utf-8", newline="\n").write(xml)
    print("OK %s (%d bytes de Lua, %d bloques)" % (a.output, len(lua), xml.count("<Block ")))

if __name__ == "__main__":
    main()
