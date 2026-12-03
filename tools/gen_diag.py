import sys, math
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
def fmt(vals, per):
    rows = []
    for i in range(0, len(vals), per):
        rows.append("  " + ", ".join("0x%08x" % v for v in vals[i:i+per]) + ",")
    return "\n".join(rows)
src = open(sys.argv[1], encoding="utf-8").read()
src = src.replace("__K_TABLE__", fmt(K, 4)).replace("__H_TABLE__", fmt(H, 4))
open(sys.argv[2], "w", encoding="utf-8", newline="\n").write(src)
