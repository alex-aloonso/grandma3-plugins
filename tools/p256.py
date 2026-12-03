"""ECDSA P-256 / SHA-256 en Python puro (sin dependencias). Firma determinista RFC 6979."""
import hashlib, hmac, os, base64

P = 0xFFFFFFFF00000001000000000000000000000000FFFFFFFFFFFFFFFFFFFFFFFF
N = 0xFFFFFFFF00000000FFFFFFFFFFFFFFFFBCE6FAADA7179E84F3B9CAC2FC632551
A = P - 3
B = 0x5AC635D8AA3A93E7B3EBBD55769886BC651D06B0CC53B0F63BCE3C3E27D2604B
G = (0x6B17D1F2E12C4247F8BCE6E563A440F277037D812DEB33A0F4A13945D898C296,
     0x4FE342E2FE1A7F9B8EE7EB4A7C0F9E162BCE33576B315ECECBB6406837BF51F5)

def _add(p, q):
    if p is None: return q
    if q is None: return p
    if p[0] == q[0]:
        if (p[1] + q[1]) % P == 0: return None
        l = (3 * p[0] * p[0] + A) * pow(2 * p[1], -1, P) % P
    else:
        l = (q[1] - p[1]) * pow(q[0] - p[0], -1, P) % P
    x = (l * l - p[0] - q[0]) % P
    return (x, (l * (p[0] - x) - p[1]) % P)

def _mul(k, pt):
    r = None
    while k:
        if k & 1: r = _add(r, pt)
        pt = _add(pt, pt); k >>= 1
    return r

def _h(msg): return int.from_bytes(hashlib.sha256(msg).digest(), "big")

def _rfc6979(d, h1):
    x = d.to_bytes(32, "big"); hb = (h1 % N).to_bytes(32, "big")
    V = b"\x01" * 32; K = b"\x00" * 32
    K = hmac.new(K, V + b"\x00" + x + hb, hashlib.sha256).digest(); V = hmac.new(K, V, hashlib.sha256).digest()
    K = hmac.new(K, V + b"\x01" + x + hb, hashlib.sha256).digest(); V = hmac.new(K, V, hashlib.sha256).digest()
    while True:
        V = hmac.new(K, V, hashlib.sha256).digest()
        k = int.from_bytes(V, "big")
        if 1 <= k < N: return k
        K = hmac.new(K, V + b"\x00", hashlib.sha256).digest(); V = hmac.new(K, V, hashlib.sha256).digest()

def generate():
    while True:
        d = int.from_bytes(os.urandom(32), "big")
        if 1 <= d < N: return d

def public(d): return _mul(d, G)

def sign(d, msg):
    z = _h(msg)
    k = _rfc6979(d, z)
    while True:
        x, _ = _mul(k, G)
        r = x % N
        s = pow(k, -1, N) * (z + r * d) % N
        if r and s: break
        k = (k + 1) % N
    if s > N // 2: s = N - s   # low-S
    return r, s

def verify(pub, msg, r, s):
    if not (1 <= r < N and 1 <= s < N): return False
    z = _h(msg); w = pow(s, -1, N)
    pt = _add(_mul(z * w % N, G), _mul(r * w % N, pub))
    return pt is not None and pt[0] % N == r

def _der_int(v):
    b = v.to_bytes((v.bit_length() + 8) // 8, "big")
    return b"\x02" + bytes([len(b)]) + b

def sig_der(r, s):
    body = _der_int(r) + _der_int(s)
    return b"\x30" + bytes([len(body)]) + body

def sig_raw(r, s): return r.to_bytes(32, "big") + s.to_bytes(32, "big")

SPKI_PREFIX = bytes.fromhex("3059301306072a8648ce3d020106082a8648ce3d030107034200")

def pub_pem(pt):
    der = SPKI_PREFIX + b"\x04" + pt[0].to_bytes(32, "big") + pt[1].to_bytes(32, "big")
    b = base64.b64encode(der).decode()
    return "-----BEGIN PUBLIC KEY-----\n" + "\n".join(b[i:i+64] for i in range(0, len(b), 64)) + "\n-----END PUBLIC KEY-----\n"

def pub_der_b64(pt):
    return base64.b64encode(SPKI_PREFIX + b"\x04" + pt[0].to_bytes(32, "big") + pt[1].to_bytes(32, "big")).decode()

def pub_cng_b64(pt):  # BCRYPT_ECCPUBLIC_BLOB 'ECS1' (P-256)
    return base64.b64encode(b"ECS1" + (32).to_bytes(4, "little") + pt[0].to_bytes(32, "big") + pt[1].to_bytes(32, "big")).decode()
