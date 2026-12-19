#!/usr/bin/env python3
"""Firma un fichero: escribe <fichero>.sig con der=<b64> y raw=<b64>."""
import argparse, os, sys, base64
sys.path.insert(0, os.path.dirname(__file__))
import p256
def sign_file(path, out, private=os.path.expanduser("~/.plugin-updater/private.key")):
    d = int(open(private).read().strip(), 16)
    msg = open(path, "rb").read()
    r, s = p256.sign(d, msg)
    assert p256.verify(p256.public(d), msg, r, s)
    open(out, "w", newline="\n").write("der=%s\nraw=%s\n" % (
        base64.b64encode(p256.sig_der(r, s)).decode(), base64.b64encode(p256.sig_raw(r, s)).decode()))
def sign_bytes(msg, private=os.path.expanduser("~/.plugin-updater/private.key")):
    """Devuelve (raw_b64, der_b64) de la firma ECDSA P-256 de unos bytes."""
    d = int(open(private).read().strip(), 16)
    r, s = p256.sign(d, msg)
    assert p256.verify(p256.public(d), msg, r, s)
    return base64.b64encode(p256.sig_raw(r, s)).decode(), base64.b64encode(p256.sig_der(r, s)).decode()
if __name__ == "__main__":
    ap = argparse.ArgumentParser(); ap.add_argument("file"); ap.add_argument("-o")
    ap.add_argument("--private", default=os.path.expanduser("~/.plugin-updater/private.key"))
    a = ap.parse_args(); sign_file(a.file, a.o or a.file + ".sig", a.private); print("firmado")
