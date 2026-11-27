#!/usr/bin/env python3
"""Exact cross-check of the neuralese CLI against Python's fractions.

Standard library only (fractions, struct, zlib, random with a fixed seed).
Writes .bin/.npy inputs in a temporary directory, runs the CLI, and checks
import, stats, dot, dist and export bit for bit. Rounding is half to even
everywhere (Python's round() on a Fraction), as in docs/DESIGN.md.

Usage: python3 tests/ref.py bin/neuralese
Prints one line per group and 'ref.py: N checks, 0 failures' at the end;
exit status 1 on any failure.
"""
import json, os, random, struct, subprocess, sys, tempfile, zlib
from fractions import Fraction as Fr

CLI = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else "bin/neuralese")
BOUND, EMIN, EMAX, FRAC = 2**30, -160, 160, 16
checks = failures = 0


def check(cond, name):
    global checks, failures
    checks += 1
    if not cond:
        failures += 1
        print("FAIL:", name)


def run(*args, ok=True):
    p = subprocess.run([CLI, *args], capture_output=True, text=True)
    if ok and p.returncode != 0:
        print("CLI failed:", args, p.stderr.strip())
    return p


# --- reference decoding of input bits ------------------------------------
def decode(kind, b):
    """Exact Fraction for a bit pattern, or 'nan' / 'inf'."""
    if kind == "bf16":
        x = struct.unpack("<f", struct.pack("<I", b << 16))[0]
    elif kind == "f16":
        x = struct.unpack("<e", struct.pack("<H", b))[0]
    elif kind == "f32":
        x = struct.unpack("<f", struct.pack("<I", b))[0]
    else:
        x = struct.unpack("<d", struct.pack("<Q", b))[0]
    if x != x:
        return "nan"
    if x in (float("inf"), float("-inf")):
        return "inf"
    return Fr(x)


def ref_import(vals):
    """Smallest E in [-160, 160] with every |round(v / 2**(E-16))| <= 2**30."""
    top = max(abs(v) for v in vals)
    for e in range(EMIN, EMAX + 1):
        if abs(round(top / Fr(2) ** (e - FRAC))) <= BOUND:
            ms = [round(v / Fr(2) ** (e - FRAC)) for v in vals]
            flushed = sum(1 for v, m in zip(vals, ms) if v != 0 and m == 0)
            rounded = sum(1 for v, m in zip(vals, ms) if m * Fr(2) ** (e - FRAC) != v)
            return e, ms, flushed, rounded
    return None


def rshift(x, k):
    return round(Fr(x, 2**k))


def ref_dot(ma, ea, mb, eb):
    return sum(rshift(a * b, FRAC) for a, b in zip(ma, mb)), ea + eb


def ref_dist(ma, ea, mb, eb):
    top = max(ea, eb)
    s = 0
    for a, b in zip(ma, mb):
        d = rshift(a, top - ea) - rshift(b, top - eb)
        s += rshift(d * d, FRAC)
    return s, 2 * top


# --- reference encoding (independent of the Ada algorithm) ---------------
LAYOUT = {"bf16": (8, 7, 127, 16), "f16": (5, 10, 15, 16),
          "f32": (8, 23, 127, 32), "f64": (11, 52, 1023, 64)}


def encode(kind, v):
    """Round the exact Fraction v to kind, half to even. None if too large."""
    xb, fb, bias, width = LAYOUT[kind]
    sign = 1 << (width - 1) if v < 0 else 0
    a = abs(v)
    if a == 0:
        return 0
    emin = 1 - bias
    x = a.numerator.bit_length() - a.denominator.bit_length()
    while Fr(2) ** x > a:
        x -= 1
    while Fr(2) ** (x + 1) <= a:
        x += 1
    if x < emin:
        sig = round(a / Fr(2) ** (emin - fb))  # subnormal grid
        return sign | sig
    sig = round(a / Fr(2) ** (x - fb))
    if sig == 2 ** (fb + 1):
        sig //= 2
        x += 1
    if x > bias:
        return None
    return sign | ((x + bias) << fb) | (sig - 2**fb)


# --- message file parsing ------------------------------------------------
def read_nlse(path):
    d = open(path, "rb").read()
    check(d[:4] == b"NLSE", "magic in " + path)
    ver, flags = struct.unpack_from("<HH", d, 4)
    layer, dim, steps = struct.unpack_from("<III", d, 24)
    check(ver == 1 and flags == 0, "version and flags")
    check(len(d) == 36 + steps * (2 + 4 * dim) + 4, "message length")
    check(struct.unpack_from("<I", d, len(d) - 4)[0] == zlib.crc32(d[:-4]),
          "crc32 (zlib)")
    tag = d[8:24].rstrip(b"\0").decode()
    rows, p = [], 36
    for _ in range(steps):
        (e,) = struct.unpack_from("<h", d, p)
        ms = list(struct.unpack_from("<%di" % dim, d, p + 2))
        rows.append((e, ms))
        p += 2 + 4 * dim
    return tag, layer, dim, rows


def npy_bytes(descr, shape, payload):
    dic = "{'descr': '%s', 'fortran_order': False, 'shape': (%s), }" % (
        descr, ", ".join(str(s) for s in shape) + ("," if len(shape) == 1 else ""))
    pad = (64 - (10 + len(dic) + 1) % 64) % 64
    h = (dic + " " * pad + "\n").encode()
    return b"\x93NUMPY\x01\x00" + struct.pack("<H", len(h)) + h + payload


PACK = {"bf16": "H", "f16": "H", "f32": "I", "f64": "Q"}


def main():
    rnd = random.Random(20261127)
    tmp = tempfile.mkdtemp(prefix="neuralese-ref-")

    def path(n):
        return os.path.join(tmp, n)

    def rand_bits(kind):
        xb, fb, bias, width = LAYOUT[kind]
        while True:
            r = rnd.random()
            if r < 0.7:  # ordinary activations around 1
                x = rnd.gauss(0, 3)
                if kind == "bf16":
                    return struct.unpack("<I", struct.pack("<f", x))[0] >> 16
                if kind == "f16":
                    return struct.unpack("<H", struct.pack("<e", x))[0]
                if kind == "f32":
                    return struct.unpack("<I", struct.pack("<f", x))[0]
                return struct.unpack("<Q", struct.pack("<d", x))[0]
            b = rnd.getrandbits(width)  # any pattern, NaN/Inf excluded
            if decode(kind, b) not in ("nan", "inf"):
                if kind == "f64" and abs(decode(kind, b)) > Fr(2) ** 170:
                    continue
                return b

    cases = []
    # name, kind, container, rows of bit patterns
    for kind, container, dims in (("f32", "bin", (8, 768)), ("bf16", "npy", (16,)),
                                  ("f16", "npy", (12,)), ("f64", "npy", (8,))):
        for dim in dims:
            rows = [[rand_bits(kind) for _ in range(dim)] for _ in range(3)]
            cases.append((kind, container, dim, rows))
    # huge activations: one maximal value per row among ordinary ones
    huge = {"bf16": 0x7F7F, "f16": 0x7BFF, "f32": 0x7F61A5E6, "f64": 0x4A511B0EC57E649A}
    for kind in ("bf16", "f16", "f32", "f64"):
        rows = [[rand_bits(kind) for _ in range(10)] for _ in range(2)]
        rows[0][3] = huge[kind]
        cases.append((kind, "npy" if kind != "f32" else "bin", 10, rows))

    imported = []
    for n, (kind, container, dim, rows) in enumerate(cases):
        flat = [b for r in rows for b in r]
        payload = struct.pack("<%d%s" % (len(flat), PACK[kind]), *flat)
        src = path("in%d.%s" % (n, container))
        if container == "npy":
            descr = {"bf16": "<u2", "f16": "<f2", "f32": "<f4", "f64": "<f8"}[kind]
            open(src, "wb").write(npy_bytes(descr, (len(rows), dim), payload))
            args = [src, "-o", path("m%d.nlse" % n), "--json"]
            if kind == "bf16":
                args += ["--dtype", "bf16"]
        else:
            open(src, "wb").write(payload)
            args = [src, "-o", path("m%d.nlse" % n), "--dtype", kind,
                    "--dim", str(dim), "--json"]
        p = run("import", *args)
        check(p.returncode == 0, "import case %d" % n)
        out = json.loads(p.stdout)
        tag, layer, d, got = read_nlse(path("m%d.nlse" % n))
        check(d == dim and len(got) == len(rows), "shape case %d" % n)
        flushed = rounded = 0
        for r, (e, ms) in zip(rows, got):
            ref = ref_import([decode(kind, b) for b in r])
            check(ref is not None and (e, ms) == (ref[0], ref[1]),
                  "import exact case %d (%s)" % (n, kind))
            flushed += ref[2]
            rounded += ref[3]
        check(out["flushed"] == flushed, "flushed count case %d" % n)
        check(out["rounded"] == rounded, "rounded count case %d" % n)
        imported.append((n, kind, rows, got))
    print("ref.py import: %d files (bf16/f16/f32/f64, .bin/.npy, 4 huge)" % len(cases))

    # stats: squared norm per step
    for n, kind, rows, got in imported[:3]:
        st = json.loads(run("stats", path("m%d.nlse" % n), "--json").stdout)
        for (e, ms), s in zip(got, st["step"]):
            m, ex = ref_dot(ms, e, ms, e)
            check((s["sq_norm_mant"], s["sq_norm_exp2"]) == (m, ex - FRAC), "stats sq_norm")

    # dot and dist across files and exponents, same dim
    pairs = 0
    by_dim = {}
    for n, kind, rows, got in imported:
        by_dim.setdefault(len(got[0][1]), []).append((n, got))
    for dim, items in by_dim.items():
        for (na, ga) in items:
            for (nb, gb) in items:
                for sa in range(len(ga)):
                    sb = (sa + 1) % len(gb)
                    for op, fn in (("dot", ref_dot), ("dist", ref_dist)):
                        p = run(op, path("m%d.nlse" % na), path("m%d.nlse" % nb),
                                "--step", str(sa + 1), "--step-b", str(sb + 1), "--json")
                        j = json.loads(p.stdout)
                        m, ex = fn(ga[sa][1], ga[sa][0], gb[sb][1], gb[sb][0])
                        check((j["mant"], j["exp2"]) == (m, ex - FRAC),
                              "%s m%d:%d m%d:%d" % (op, na, sa + 1, nb, sb + 1))
                        pairs += 1
    print("ref.py dot/dist: %d exact comparisons" % pairs)

    # export to every type, compared with the reference encoder and struct
    exports = 0
    for n, kind, rows, got in imported:
        for out_kind in ("bf16", "f16", "f32", "f64"):
            dst = path("x%d_%s.bin" % (n, out_kind))
            p = run("export", path("m%d.nlse" % n), "-o", dst, "--dtype", out_kind,
                    ok=False)
            want = [[encode(out_kind, Fr(m) * Fr(2) ** (e - FRAC)) for m in ms]
                    for e, ms in got]
            if any(w is None for r in want for w in r):
                check(p.returncode == 1 and "TOO_LARGE" in p.stderr,
                      "export too large m%d %s" % (n, out_kind))
                check(not os.path.exists(dst), "no file after too-large export")
            else:
                check(p.returncode == 0, "export m%d %s" % (n, out_kind))
                flat = [w for r in want for w in r]
                data = open(dst, "rb").read()
                check(data == struct.pack("<%d%s" % (len(flat), PACK[out_kind]), *flat),
                      "export bits m%d %s" % (n, out_kind))
                if out_kind in ("f16", "f32", "f64"):
                    fmt = {"f16": "e", "f32": "f", "f64": "d"}[out_kind]
                    vals = [float(Fr(m) * Fr(2) ** (e - FRAC)) for e, ms in got for m in ms]
                    check(data == struct.pack("<%d%s" % (len(vals), fmt), *vals),
                          "export matches struct m%d %s" % (n, out_kind))
            exports += 1
    # .npy export header
    p = run("export", path("m0.nlse"), "-o", path("x.npy"), "--dtype", "f64")
    d = open(path("x.npy"), "rb").read()
    check(d[:6] == b"\x93NUMPY" and b"'<f8'" in d[:128] and (len(d) - 10 -
          struct.unpack_from("<H", d, 8)[0]) == 3 * 8 * 8, "npy export header")
    print("ref.py export: %d conversions checked" % exports)

    # error cases name the element
    nan_row = struct.pack("<4f", 1.0, 2.0, float("nan"), 3.0)
    open(path("nan.bin"), "wb").write(nan_row)
    p = run("import", path("nan.bin"), "--dtype", "f32", "--dim", "4", "-o", path("n.nlse"), ok=False)
    check(p.returncode == 1 and "NOT_A_NUMBER at step 1 element 3" in p.stderr, "NaN names element")
    open(path("inf.bin"), "wb").write(struct.pack("<2f", 1.0, float("-inf")))
    p = run("import", path("inf.bin"), "--dtype", "f32", "--dim", "2", "-o", path("n.nlse"), ok=False)
    check(p.returncode == 1 and "INFINITE at step 1 element 2" in p.stderr, "Inf names element")
    open(path("big.npy"), "wb").write(npy_bytes("<f8", (2,), struct.pack("<2d", 1.0, 1e60)))
    p = run("import", path("big.npy"), "-o", path("n.nlse"), ok=False)
    check(p.returncode == 1 and "OUT_OF_RANGE at step 1 element 2" in p.stderr, "1e60 out of range")
    open(path("u2.npy"), "wb").write(npy_bytes("<u2", (2,), struct.pack("<2H", 0x3F80, 0x4000)))
    p = run("import", path("u2.npy"), "-o", path("n.nlse"), ok=False)
    check(p.returncode == 1 and "needs --dtype bf16" in p.stderr, "<u2 needs --dtype bf16")
    d = bytearray(open(path("m0.nlse"), "rb").read())
    d[40] ^= 1
    open(path("bad.nlse"), "wb").write(bytes(d))
    p = run("stats", path("bad.nlse"), ok=False)
    check(p.returncode == 1 and "BAD_CHECKSUM" in p.stderr, "corrupt message detected")
    print("ref.py errors: NaN, Inf, out of range, <u2 without --dtype, bad checksum")

    print("ref.py: %d checks, %d failures" % (checks, failures))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
