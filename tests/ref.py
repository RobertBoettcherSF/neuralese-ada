#!/usr/bin/env python3
"""Exact cross-check of the neuralese CLI against Python's fractions.

Standard library only (fractions, struct, zlib, random with a fixed seed).
Writes .bin/.npy inputs in a temporary directory, runs the CLI, and checks
import, stats, dot, dist and export bit for bit, and (item 3) codebook
import/train (k-means), VQ encode/decode, FSQ, fidelity, with checks
that deliberately broken rules would be caught. Rounding is half to even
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


# --- item 3: codebooks, VQ, FSQ, k-means, fidelity ------------------------
M64 = 2**64 - 1


def splitmix(state):
    state = (state + 0x9E3779B97F4A7C15) & M64
    z = state
    z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & M64
    z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & M64
    return state, z ^ (z >> 31)


def import_fixed(vals, e):
    ms = [round(v / Fr(2) ** (e - FRAC)) for v in vals]
    rounded = sum(1 for v, m in zip(vals, ms) if m * Fr(2) ** (e - FRAC) != v)
    return ms, rounded


def load_rows_floats(rows_vals):
    """Shared exponent = largest per-row import exponent; one rounding."""
    e = max(ref_import(r)[0] for r in rows_vals)
    out, rounded = [], 0
    for r in rows_vals:
        ms, rd = import_fixed(r, e)
        out.append(ms)
        rounded += rd
    return e, out, rounded


def dist_key(code, ec, q, eq):
    m, ex = ref_dist(code, ec, q, eq)
    return Fr(m) * Fr(2) ** ex


def ref_nearest(codes, ec, q, eq, lowest=True):
    ds = [dist_key(c, ec, q, eq) for c in codes]
    best = min(ds)
    idx = [k for k, d in enumerate(ds) if d == best]
    return idx[0] if lowest else idx[-1]


def ref_kmeans(rows, e, k, iters, seed, mean=lambda s, n: round(Fr(s, n))):
    n, st = len(rows), seed
    perm = list(range(n))
    codes = []
    for i in range(k):
        st, v = splitmix(st)
        j = i + v % (n - i)
        perm[i], perm[j] = perm[j], perm[i]
        codes.append(list(rows[perm[i]]))
    assign, empty = [0] * n, 0
    for it in range(1, iters + 1):
        changed = 0
        for r in range(n):
            s = ref_nearest(codes, e, rows[r], e)
            if it == 1 or s != assign[r]:
                changed += 1
            assign[r] = s
        if it > 1 and changed == 0:
            break
        empty = 0
        for c in range(k):
            mem = [rows[r] for r in range(n) if assign[r] == c]
            if not mem:
                empty += 1
            else:
                codes[c] = [mean(sum(col), len(mem)) for col in zip(*mem)]
    return codes, it, changed, empty


def ref_fsq(v, levels, r, half_even=True):
    """Index of v (Fraction) among L levels on [-r, r]; (index, snapped)."""
    if v > r:
        return levels - 1, 1
    if v < -r:
        return 0, 1
    x = (v + r) * (levels - 1) / (2 * r)
    if half_even:
        return round(x), 0
    return int(x + Fr(1, 2)), 0      # deliberately wrong: half up


def ref_dequant(j, levels, rm, er):
    rn, en = rm, er
    while rn * 2 <= 2**30 and en > EMIN:
        rn, en = rn * 2, en - 1
    return round(Fr(rn * (2 * j - (levels - 1)), levels - 1)), en


def read_nlcb(path):
    d = open(path, "rb").read()
    check(d[:4] == b"NLCB" and struct.unpack_from("<HH", d, 4) == (1, 0), "nlcb magic")
    k, dim = struct.unpack_from("<II", d, 24)
    (e,) = struct.unpack_from("<h", d, 32)
    check(len(d) == 36 + 4 * k * dim + 4, "nlcb length")
    crc = struct.unpack_from("<I", d, len(d) - 4)[0]
    check(crc == zlib.crc32(d[:-4]), "nlcb crc32 (zlib)")
    flat = struct.unpack_from("<%di" % (k * dim), d, 36)
    return e, [list(flat[i * dim:(i + 1) * dim]) for i in range(k)], crc


def read_nlsy(path):
    d = open(path, "rb").read()
    check(d[:4] == b"NLSY" and struct.unpack_from("<H", d, 4)[0] == 1, "nlsy magic")
    check(struct.unpack_from("<I", d, len(d) - 4)[0] == zlib.crc32(d[:-4]), "nlsy crc32")
    kind, steps, dim, book, k = struct.unpack_from("<HIIII", d, 6)
    (er,) = struct.unpack_from("<h", d, 24)
    (rm,) = struct.unpack_from("<i", d, 28)
    if kind == 1:
        return dict(kind="vq", book=book, k=k,
                    symbols=list(struct.unpack_from("<%dH" % steps, d, 32)))
    lv = [b + 1 for b in d[32:32 + dim]]
    idx = list(d[32 + dim:32 + dim + steps * dim])
    return dict(kind="fsq", rm=rm, er=er, levels=lv,
                idx=[idx[s * dim:(s + 1) * dim] for s in range(steps)])


def item3(rnd, path):
    f32 = lambda x: Fr(struct.unpack("<f", struct.pack("<f", x))[0])
    dim = 8
    # training data: 5 clusters, f32 .npy
    centres = [[rnd.gauss(0, 4) for _ in range(dim)] for _ in range(5)]
    train = [[f32(c + rnd.gauss(0, 0.3)) for c in centres[i % 5]] for i in range(120)]
    def save_npy(name, rows):
        flat = [float(v) for r in rows for v in r]
        open(path(name), "wb").write(npy_bytes("<f4", (len(rows), dim),
                                               struct.pack("<%df" % len(flat), *flat)))
    save_npy("train.npy", train)
    e_tr, rows_tr, rd_tr = load_rows_floats(train)
    broken = {}

    # k-means: two seeds, compared with the reference trainer
    books = {}
    for seed in (11, 12345):
        out = path("cb%d.nlcb" % seed)
        j = json.loads(run("codebook", "train", path("train.npy"), "-o", out, "--k", "6",
                           "--iters", "30", "--seed", str(seed), "--json").stdout)
        codes, it, changed, empty = ref_kmeans(rows_tr, e_tr, 6, 30, seed)
        e, got, crc = read_nlcb(out)
        check(e == e_tr and got == codes, "k-means codebook seed %d" % seed)
        check((j["iters"], j["moved_last"], j["empty"], j["rows"], j["rounded"])
              == (it, changed, empty, 120, rd_tr), "k-means report seed %d" % seed)
        check(j["id"] == "%08x" % crc, "codebook id seed %d" % seed)
        books[seed] = (e, got, crc)
        bad = ref_kmeans(rows_tr, e_tr, 6, 30, seed, mean=lambda s, n: s // n)[0]
        broken.setdefault("k-means mean floors instead of half-even", []).append(bad != got)
    check(books[11][1] != books[12345][1], "seeds give different books")
    j2 = run("codebook", "train", path("train.npy"), "-o", path("again.nlcb"), "--k", "6",
             "--iters", "30", "--seed", "11")
    check(open(path("again.nlcb"), "rb").read() == open(path("cb11.nlcb"), "rb").read(),
          "same seed, same file")

    # codebook import with duplicate rows (ties) from .npy
    base = [[f32(rnd.gauss(0, 2)) for _ in range(dim)] for _ in range(3)]
    book_rows = [base[0], base[1], base[0], base[2], base[1]]
    save_npy("book.npy", book_rows)
    j = json.loads(run("codebook", "import", path("book.npy"), "-o", path("dup.nlcb"),
                       "--json").stdout)
    e_b, rows_b, rd_b = load_rows_floats(book_rows)
    e, got, crc = read_nlcb(path("dup.nlcb"))
    check((e, got) == (e_b, rows_b) and j["rounded"] == rd_b, "codebook import exact")

    # codebook import from an .nlse message (rows rescaled to the top exponent)
    msg_rows = [[f32(rnd.gauss(0, 10 ** rnd.randint(-3, 3))) for _ in range(dim)]
                for _ in range(6)]
    save_npy("msgsrc.npy", msg_rows)
    run("import", path("msgsrc.npy"), "-o", path("src.nlse"))
    _, _, _, srows = read_nlse(path("src.nlse"))
    top = max(e for e, _ in srows)
    want = [[rshift(m, top - e) for m in ms] for e, ms in srows]
    rd = sum(1 for e, ms in srows for m in ms if m != 0 and m % 2 ** (top - e) != 0)
    j = json.loads(run("codebook", "import", path("src.nlse"), "-o", path("fromnlse.nlcb"),
                       "--json").stdout)
    e, got, _ = read_nlcb(path("fromnlse.nlcb"))
    check((e, got) == (top, want) and j["rounded"] == rd, "codebook import from .nlse")

    # VQ encode / decode / fidelity: queries hit duplicates and the trained books
    q_rows = [base[0], base[1], base[2]] + [[f32(rnd.gauss(0, 4)) for _ in range(dim)]
                                            for _ in range(9)]
    save_npy("q.npy", q_rows)
    run("import", path("q.npy"), "-o", path("q.nlse"))
    _, _, _, qrows = read_nlse(path("q.nlse"))
    vq_cases = 0
    for name, (eb, cb, crc) in (("dup", (e_b, rows_b, read_nlcb(path("dup.nlcb"))[2])),
                                ("k11", books[11]), ("k12345", books[12345])):
        cbf = path(name + ".nlcb") if name == "dup" else path("cb%s.nlcb" % name[1:])
        cbf = path("dup.nlcb") if name == "dup" else cbf
        j = json.loads(run("encode", path("q.nlse"), "--codebook", cbf, "-o",
                           path(name + ".nlsy"), "--json").stdout)
        want = [ref_nearest(cb, eb, ms, e) for e, ms in qrows]
        check(j["symbols"] == want, "vq symbols " + name)
        sy = read_nlsy(path(name + ".nlsy"))
        check(sy["symbols"] == want and sy["book"] == crc and sy["k"] == len(cb),
              "nlsy vq file " + name)
        hi = [ref_nearest(cb, eb, ms, e, lowest=False) for e, ms in qrows]
        broken.setdefault("VQ ties go to the highest index", []).append(hi != j["symbols"])
        run("decode", path(name + ".nlsy"), "--codebook", cbf, "-o", path(name + "b.nlse"))
        _, _, _, back = read_nlse(path(name + "b.nlse"))
        check(back == [(eb, cb[s]) for s in want], "vq decode " + name)
        f = json.loads(run("fidelity", path("q.nlse"), path(name + "b.nlse"), "--symbols",
                           path(name + ".nlsy"), "--json").stdout)
        errs = [ref_dist(a, ea, b, ebb) for (ea, a), (ebb, b) in zip(qrows, back)]
        check([(s["mant"], s["exp2"]) for s in f["per_step"]]
              == [(m, x - FRAC) for m, x in errs], "fidelity exact errors " + name)
        keys = [Fr(m) * Fr(2) ** x for m, x in errs]
        check(f["worst_step"] == keys.index(max(keys)) + 1, "fidelity worst step " + name)
        cnt = [want.count(c) for c in range(len(cb))]
        used = sum(1 for c in cnt if c)
        import math
        ppl = math.exp(-sum(c / len(want) * math.log(c / len(want)) for c in cnt if c))
        check(f["used"] == used and f["dead"] == len(cb) - used
              and abs(f["perplexity"] - ppl) < 1e-6 * ppl, "code usage " + name)
        vq_cases += len(want)
    p = run("decode", path("dup.nlsy"), "--codebook", path("cb11.nlcb"), "-o",
            path("x.nlse"), ok=False)
    check(p.returncode == 1 and "codebook id" in p.stderr, "wrong codebook refused")
    print("ref.py vq: %d symbols, 3 codebooks (k-means x2, duplicates), decode, fidelity"
          % vq_cases)

    # FSQ: per-dim levels, exact ties at boundaries, snapping, strict
    r_text = "2.5"
    r = Fr(r_text)
    er, (rm,), _, _ = ref_import([r])
    ties = [-r / 2, r / 2, Fr(0), r, -r, r * 3, -r * 2, Fr(1, 3)]   # L=3 ties at +-r/2
    f_rows = [ties] + [[f32(rnd.gauss(0, 2)) for _ in range(dim)] for _ in range(7)]
    save_npy("f.npy", [[f32(float(v)) for v in row] for row in f_rows])
    run("import", path("f.npy"), "-o", path("f.nlse"))
    _, _, _, frows = read_nlse(path("f.nlse"))
    fsq_n = 0
    for levels in ([3] * dim, [8, 5, 5, 5, 3, 4, 256, 2]):
        lv = ",".join(map(str, levels))
        p = run("fsq", path("f.nlse"), "--levels", lv, "--range", r_text, "-o",
                path("f.nlsy"), "--json")
        j = json.loads(p.stdout)
        idx, snapped, idx_up = [], 0, []
        for e, ms in frows:
            row, row_up = [], []
            for m, L in zip(ms, levels):
                v = Fr(m) * Fr(2) ** (e - FRAC)
                i, s = ref_fsq(v, L, r)
                row.append(i)
                row_up.append(ref_fsq(v, L, r, half_even=False)[0])
                snapped += s
            idx.append(row)
            idx_up.append(row_up)
        sy = read_nlsy(path("f.nlsy"))
        check(sy["idx"] == idx and sy["levels"] == levels and (sy["rm"], sy["er"]) == (rm, er),
              "fsq indices " + lv)
        check(j["snapped"] == snapped, "fsq snapped count " + lv)
        packed = []
        for row in idx:
            pk, radix = 0, 1
            for i, L in zip(row, levels):
                pk += i * radix
                radix *= L
            packed.append(pk)
        check(j["packed"] == packed, "fsq packed symbols " + lv)
        broken.setdefault("FSQ rounds ties up instead of to even", []).append(idx_up != idx)
        run("decode", path("f.nlsy"), "-o", path("fb.nlse"))
        _, _, _, back = read_nlse(path("fb.nlse"))
        want = []
        for row in idx:
            vals = [ref_dequant(i, L, rm, er) for i, L in zip(row, levels)]
            want.append((vals[0][1], [m for m, _ in vals]))
        check(back == want, "fsq decode " + lv)
        fsq_n += len(idx) * dim
        p = run("fsq", path("f.nlse"), "--levels", lv, "--range", r_text, "--strict",
                "-o", path("fs.nlsy"), ok=False)
        check(p.returncode == 1 and "SATURATED at step 1 element 6" in p.stderr
              and not os.path.exists(path("fs.nlsy")), "fsq --strict " + lv)
    p = run("fsq", path("f.nlse"), "--levels", "3,3", "--range", "1", "-o",
            path("z.nlsy"), ok=False)
    check(p.returncode == 1 and "--levels needs" in p.stderr, "fsq levels count")
    print("ref.py fsq: %d indices, ties at boundaries, snapping, --strict" % fsq_n)

    # sensitivity: each deliberately broken rule must disagree with the CLI
    found = 0
    for rule, hits in broken.items():
        ok = any(hits)
        found += ok
        check(ok, "sensitivity: suite would catch: " + rule)
    print("ref.py sensitivity: %d/%d broken rules detected (%s)"
          % (found, len(broken), "; ".join(broken)))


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

    item3(rnd, path)
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import ref_item5
    ref_item5.item5(sys.modules[__name__], rnd, path)

    print("ref.py: %d checks, %d failures" % (checks, failures))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
