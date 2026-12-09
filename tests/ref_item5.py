"""Item 5 part of tests/ref.py: lens, translator, SAE encode, probes.

Standard library only. Everything is recomputed with Python integers and
fractions from the input floats and compared with the CLI bit for bit
(JSON mantissa/exponent pairs and .nlmx/.nlse bytes). Run by ref.py.
"""
import json, math, os, random, re, struct, subprocess, zlib
from fractions import Fraction as Fr

R = None  # the ref.py module (check, run, ref_import, ...)


def val(m, e):
    """Value of a mantissa or a Wide: m * 2**(e - 16)."""
    return Fr(m) * Fr(2) ** (e - 16)


def add_wide(a, b, sh=None):
    """Align to the larger exponent, one half-even shift of the other."""
    sh = sh or R.rshift
    (ma, ea), (mb, eb) = a, b
    if ea >= eb:
        return ma + sh(mb, ea - eb), ea
    return sh(ma, eb - ea) + mb, eb


def pack(ws, rnd=round):
    """Smallest E in [-160, 160] with every |rnd(w / 2**(E-16))| <= 2**30."""
    vals = [val(m, e) for m, e in ws]
    top = max(abs(v) for v in vals)
    for e in range(-160, 161):
        if abs(rnd(top / Fr(2) ** (e - 16))) <= 2**30:
            return e, [rnd(v / Fr(2) ** (e - 16)) for v in vals]
    return None


def vec_add(a, ea, b, eb):
    """Vectors.Add: align to the larger exponent; one more shift if too big."""
    top = max(ea, eb)
    v = [R.rshift(x, top - ea) + R.rshift(y, top - eb) for x, y in zip(a, b)]
    if any(abs(x) > 2**30 for x in v):
        return [R.rshift(x, 1) for x in v], top + 1
    return v, top


def normalise(m, e):
    top = max(abs(x) for x in m)
    if top == 0:
        return m, e
    k = 0
    while top * 2 ** (k + 1) <= 2**30 and e - (k + 1) >= -160:
        k += 1
    return [x * 2**k for x in m], e - k


def shuffle(p, state, seeded=True):
    """Fisher-Yates with SplitMix64: j = next mod (i + 1), i from the top."""
    if not seeded:
        random.Random().shuffle(p)  # the broken rule: an unseeded shuffle
        return state
    for i in range(len(p) - 1, 0, -1):
        state, z = R.splitmix(state)
        j = z % (i + 1)
        p[i], p[j] = p[j], p[i]
    return state


def top_k(scores, k, lowest=True):
    order = sorted(range(len(scores)), key=lambda r: (-val(*scores[r]), r if lowest else -r))
    return order[:k]


def read_nlmx(path):
    d = open(path, "rb").read()
    R.check(d[:4] == b"NLMX", "nlmx magic")
    ver, kind = struct.unpack_from("<HH", d, 4)
    rows, cols = struct.unpack_from("<II", d, 24)
    flags, trainer = struct.unpack_from("<HH", d, 32)
    lo, hi, nb, res = struct.unpack_from("<IIII", d, 36)
    R.check(ver == 1 and res == 0, "nlmx version and reserved")
    R.check(struct.unpack_from("<I", d, len(d) - 4)[0] == zlib.crc32(d[:-4]), "nlmx crc32 (zlib)")
    p = 52

    def vec(n):
        nonlocal p
        (e,) = struct.unpack_from("<h", d, p)
        ms = list(struct.unpack_from("<%di" % n, d, p + 2))
        p += 2 + 4 * n
        return e, ms
    pre = vec(cols) if flags & 2 else None
    bias = vec(rows) if flags & 1 else None
    names = d[p:p + nb].decode().split("\n")[:-1] if nb else []
    p += nb
    body = [vec(cols) for _ in range(rows)]
    R.check(p + 4 == len(d), "nlmx length")
    return dict(kind=kind, rows=rows, cols=cols, trainer=trainer, seed=lo | hi << 32,
                pre=pre, bias=bias, names=names, body=body, id=zlib.crc32(d[:-4]))


def item5(ref, rnd, path):
    global R
    R = ref
    check, run, FR = R.check, R.run, Fr
    f32 = lambda x: Fr(struct.unpack("<f", struct.pack("<f", x))[0])
    bf16 = lambda x: struct.unpack("<I", struct.pack("<f", x))[0] >> 16
    broken = {}

    def brk(rule, hit):
        broken.setdefault(rule, []).append(hit)

    def npy(name, descr, shape, flat, fmt):
        open(path(name), "wb").write(R.npy_bytes(descr, shape, struct.pack("<%d%s" % (len(flat), fmt), *flat)))

    def lines(kind, items):
        return "# nl%s v1 rows=%d\n" % (kind, len(items)) + "".join(s + "\n" for s in items)

    def write(name, text):
        open(path(name), "w", newline="").write(text)
        return path(name)

    def runin(args, data):
        return subprocess.run([R.CLI, *args], input=data, capture_output=True, text=True)

    # ------------------------------------------------------------------ lens
    D, V, S = 24, 200, 6
    U = [[rnd.gauss(0, 1) for _ in range(D)] for _ in range(V)]
    for r in (7, 20, 150):  # duplicate rows: exact ties
        U[r] = list(U[3])
    ub = [[bf16(x) for x in row] for row in U]
    npy("U.npy", "<u2", (V, D), [b for row in ub for b in row], "H")
    uf = [[float(f32(x)) for x in row] for row in U]
    open(path("U.bin"), "wb").write(struct.pack("<%df" % (V * D), *[x for r in uf for x in r]))
    Hh = [[rnd.gauss(0, 2) for _ in range(D)] for _ in range(S)]
    Hh[0] = [2 * x for x in U[3]]
    npy("H.npy", "<f4", (S, D), [x for r in Hh for x in r], "f")
    run("import", path("H.npy"), "-o", path("H.nlse"))
    hs = [(e, ms) for e, ms in R.read_nlse(path("H.nlse"))[3]]
    toks = ["t%d" % i for i in range(V)]
    toks[3], toks[7], toks[20] = "a\\tb", "\\x41\\\\", "quote\"q"
    vocab = write("vocab.txt", lines("vocab", toks))
    tg = [3, None, 150, 0, 199, 7]
    ids = write("ids.txt", lines("ids", [str(t) if t is not None else "-" for t in tg]))
    rows_b = [R.ref_import([R.decode("bf16", b) for b in row])[:2] for row in ub]
    rows_f = [R.ref_import([FR(x) for x in row])[:2] for row in uf]

    def lens_ref(hs, rows, k, lowest=True):
        out = []
        for eh, mh in hs:
            sc = [R.ref_dot(mr, er, mh, eh) for er, mr in rows]
            out.append((sc, top_k(sc, k, lowest)))
        return out

    def lens_cmp(name, js, ref, steps, k):
        ok = len(js) == len(steps)
        for j, st in zip(js, steps):
            sc, top = ref[st]
            ok = ok and j["step"] == st + 1 and [t["id"] for t in j["top"]] == top
            ok = ok and all((t["mant"], t["exp"]) == sc[t["id"]] for t in j["top"])
            t = tg[st]
            if t is None:
                ok = ok and "target" not in j
            else:
                rank = 1 + sum(1 for r in range(V) if val(*sc[r]) > val(*sc[t])
                               or (val(*sc[r]) == val(*sc[t]) and r < t))
                ok = ok and j["target"] == {"id": t, "rank": rank, "mant": sc[t][0], "exp": sc[t][1]}
        check(ok, "lens " + name)
        return ok

    def lens(*args):
        p = run("lens", path("H.nlse"), *args, "--json", "--target", ids)
        return [json.loads(l) for l in p.stdout.splitlines() if l.startswith("{")]

    js = lens("--unembed", path("U.npy"), "--dtype", "bf16", "--k", "5", "--vocab", vocab)
    ref = lens_ref(hs, rows_b, 5)
    lens_cmp("bf16 .npy k=5", js, ref, range(S), 5)
    check(js[0]["top"][0]["id"] == 3 and [t["id"] for t in js[0]["top"][:4]] == [3, 7, 20, 150],
          "lens ties go to the lowest row")
    brk("lens ties go to the highest row", lens_ref(hs, rows_b, 5, lowest=False)[0][1]
        != [t["id"] for t in js[0]["top"]])
    toks_j = {t["id"]: t["tok"] for j in js for t in j["top"]}
    check(all(toks_j[i] == toks[i] for i in toks_j), "lens tok is the list text (JSON escaped)")
    js = lens("--unembed", path("U.bin"), "--dtype", "f32", "--k", "100", "--steps", "2,5")
    lens_cmp("f32 .bin k=100 --steps 2,5", js, lens_ref(hs, rows_f, 100), [1, 4], 100)
    p = run("lens", path("H.nlse"), "--unembed", path("U.npy"), "--dtype", "bf16", "--k", "3",
            "--vocab", vocab, "--target", ids)
    check(re.search(r"^step 1: 3 'a\\tb' [-0-9.]+, 7 '\\x41\\\\' ", p.stdout, re.M) is not None
          and "lens targets: top1=" in p.stdout, "lens text output")

    # gain (RMSNorm weight), plain and (1 + g)
    g = [1 + 0.3 * rnd.gauss(0, 1) for _ in range(D)]
    npy("g.npy", "<f4", (D,), g, "f")
    eg, mg = R.ref_import([f32(x) for x in g])[:2]
    for plus in (False, True):
        gm, ge = (mg, eg) if not plus else vec_add(mg, eg, [2**16] * D, 0)
        hs_g, hs_floor = [], []
        for eh, mh in hs:
            ws = [(R.rshift(a * b, 16), eh + ge) for a, b in zip(mh, gm)]
            hs_g.append(pack(ws))
            hs_floor.append(pack(ws, math.floor))
        js = lens("--unembed", path("U.npy"), "--dtype", "bf16", "--k", "7", "--gain", path("g.npy"),
                  *(["--gain-plus-one"] if plus else []))
        ok = lens_cmp("gain%s" % (" plus one" if plus else ""), js, lens_ref(hs_g, rows_b, 7), range(S), 7)
        r_floor = lens_ref(hs_floor, rows_b, 7)
        brk("Pack floors instead of half-even (gain)",
            any((t["mant"], t["exp"]) != r_floor[j["step"] - 1][0][t["id"]] for j in js for t in j["top"]))

    # ------------------------------------------------------------ translator
    A = [[0.1 * rnd.gauss(0, 1) for _ in range(D)] for _ in range(D)]
    b = [0.2 * rnd.gauss(0, 1) for _ in range(D)]
    npy("A.npy", "<f4", (D, D), [x for r in A for x in r], "f")
    npy("b.npy", "<f4", (D,), b, "f")
    run("translator", "import", path("A.npy"), "--bias", path("b.npy"), "--tag", "L5", "-o", path("T.nlmx"))
    T = read_nlmx(path("T.nlmx"))
    rows_a = [R.ref_import([f32(x) for x in r])[:2] for r in A]
    eb, mb = R.ref_import([f32(x) for x in b])[:2]
    check(T["kind"] == 1 and T["body"] == rows_a and T["bias"] == (eb, mb) and T["trainer"] == 0,
          "translator import exact")

    def translate(hs, sh=None):
        out = []
        for eh, mh in hs:
            ws = []
            for i, (ea, ma) in enumerate(rows_a):
                w = add_wide(R.ref_dot(ma, ea, mh, eh), (mh[i], eh), sh)
                ws.append(add_wide(w, (mb[i], eb), sh))
            out.append(pack(ws))
        return out
    run("translator", "apply", path("T.nlmx"), path("H.nlse"), "-o", path("HT.nlse"))
    got = [(e, ms) for e, ms in R.read_nlse(path("HT.nlse"))[3]]
    ht = translate(hs)
    check(got == ht, "translator apply exact")
    brk("sum alignment floors instead of half-even (translator)",
        got != translate(hs, lambda x, k: x >> k))
    js = lens("--unembed", path("U.npy"), "--dtype", "bf16", "--k", "4", "--translator", path("T.nlmx"))
    lens_cmp("--translator", js, lens_ref(ht, rows_b, 4), range(S), 4)
    run("translator", "export", path("T.nlmx"), "-o", path("A2.npy"), "--dtype", "f64",
        "--bias-out", path("b2.npy"))
    run("translator", "import", path("A2.npy"), "--bias", path("b2.npy"), "--tag", "L5", "-o", path("T2.nlmx"))
    T2 = read_nlmx(path("T2.nlmx"))
    check([[val(m, e) for m in ms] for e, ms in T2["body"]] == [[val(m, e) for m in ms] for e, ms in T["body"]]
          and [val(m, T2["bias"][0]) for m in T2["bias"][1]] == [val(m, eb) for m in mb],
          "translator export/import round trip (f64)")
    print("ref.py lens: ties, bf16/f32, steps, gain, (1+g), translator apply/export/import")

    # ------------------------------------------------------------------ SAE
    Fn = 60
    We = [[0.3 * rnd.gauss(0, 1) for _ in range(Fn)] for _ in range(D)]  # (d_in, d_sae)
    be = [0.2 * rnd.gauss(0, 1) - 0.1 for _ in range(Fn)]
    bd = [0.1 * rnd.gauss(0, 1) for _ in range(D)]
    npy("We.npy", "<f4", (D, Fn), [x for r in We for x in r], "f")
    npy("be.npy", "<f4", (Fn,), be, "f")
    npy("bd.npy", "<f4", (D,), bd, "f")
    run("sae", "import", path("We.npy"), "--transpose", "--bias", path("be.npy"), "--pre-bias",
        path("bd.npy"), "-o", path("S.nlmx"))
    Sx = read_nlmx(path("S.nlmx"))
    rows_s = [R.ref_import([f32(We[d][f]) for d in range(D)])[:2] for f in range(Fn)]
    ebe, mbe = R.ref_import([f32(x) for x in be])[:2]
    ebd, mbd = R.ref_import([f32(x) for x in bd])[:2]
    check(Sx["kind"] == 3 and Sx["body"] == rows_s and Sx["bias"] == (ebe, mbe)
          and Sx["pre"] == (ebd, mbd), "sae import --transpose exact")
    js = [json.loads(l) for l in run("sae", "encode", path("S.nlmx"), path("H.nlse"), "--k", "8",
                                     "--json").stdout.splitlines()]
    ok = len(js) == S
    for j, (eh, mh) in zip(js, hs):
        x, ex = vec_add(mh, eh, [-v for v in mbd], ebd)
        pre = [add_wide(R.ref_dot(x, ex, mr, er), (mbe[f], ebe)) for f, (er, mr) in enumerate(rows_s)]
        act = [f for f in range(Fn) if pre[f][0] > 0]
        top = top_k([pre[f] for f in act], 8)
        want = [{"feature": act[i], "mant": pre[act[i]][0], "exp": pre[act[i]][1]} for i in top]
        ok = ok and j["active"] == len(act) and [{k: t[k] for k in ("feature", "mant", "exp")}
                                                 for t in j["top"]] == want
    check(ok, "sae encode exact (pre-bias, bias, ReLU, top-k)")
    print("ref.py sae: import --transpose, encode with pre-bias and bias")

    # --------------------------------------------------------------- probes
    Dp, N = 12, 90
    names = ["cat", "dog\\tx", "fish"]
    cent = [[rnd.gauss(0, 1.2) for _ in range(Dp)] for _ in range(3)]
    X, L = [], []
    for i in range(N):
        c = rnd.randrange(3) if i >= 3 else i
        X.append([cent[c][d] + rnd.gauss(0, 1) for d in range(Dp)])
        L.append(c)
    npy("X.npy", "<f4", (N, Dp), [x for r in X for x in r], "f")
    labels = write("labels.txt", lines("labels", [names[c] for c in L]))
    Ex, Xm, _ = R.load_rows_floats([[f32(x) for x in r] for r in X])

    def split(seed, pct=80, seeded=True):
        p = list(range(N))
        shuffle(p, seed, seeded)
        nt = N * pct // 100
        return p[:nt], p[nt:]

    def train_mean(Xm, E, lab, use, mean=lambda s, n: round(Fr(s, n))):
        W, bw = [], []
        for c in range(3):
            rs = [r for r in use if lab[r] == c]
            w = [mean(sum(Xm[r][d] for r in rs), len(rs)) for d in range(Dp)]
            sq = R.ref_dot(w, E, w, E)
            W.append((E, w))
            bw.append((-R.rshift(sq[0], 1), sq[1]))
        return W, pack(bw), 0

    def train_svm(Xm, E, lab, use, epochs, shift, seed, seeded=True):
        kb = max([1] + [abs(v) for r in use for v in Xm[r]])
        F = 2**16 if shift == 0 else 2**16 - 2 ** (16 - shift)
        work, ew, upd, state = [[0] * (Dp + 1) for _ in range(3)], [E] * 3, 0, seed
        for _ in range(epochs):
            order = list(use)
            state = shuffle(order, state, seeded)
            for r in order:
                xa = Xm[r] + [kb]
                margin = R.ref_dot(xa, E, xa, E)
                for c in range(3):
                    sc = R.ref_dot(work[c], ew[c], xa, E)
                    if lab[r] != c:
                        sc = (-sc[0], sc[1])
                    if shift > 0:
                        work[c] = [R.rshift(a * F, 16) for a in work[c]]
                    if val(*sc) < val(*margin):
                        work[c], ew[c] = vec_add(work[c], ew[c],
                                                 xa if lab[r] == c else [-v for v in xa], E)
                        upd += 1
                    work[c], ew[c] = normalise(work[c], ew[c])
        W = [(ew[c], work[c][:Dp]) for c in range(3)]
        return W, pack([(R.rshift(work[c][Dp] * kb, 16), ew[c] + E) for c in range(3)]), upd

    def score(P, x, E, c):
        W, (eb, mb) = P[0], P[1]
        return add_wide(R.ref_dot(W[c][1], W[c][0], x, E), (mb[c], eb))

    def classify(P, x, E):
        sc = [score(P, x, E, c) for c in range(3)]
        return top_k(sc, 1)[0], sc

    def evaluate(P, Xm, E, lab, use):
        return sum(1 for r in use if classify(P, Xm[r], E)[0] == lab[r])

    def pct(a, b):
        v = round(Fr(10000 * a, b))
        return "%d.%02d%%" % (v // 100, v % 100)

    def file_probe(path_):
        P = read_nlmx(path_)
        return (P["body"], P["bias"], None), P

    def train_args(kind):
        return ["--epochs", "4", "--decay-shift", "6"] if kind == "svm" else []

    for kind, seed in (("mean", 7), ("svm", 7), ("svm", 2147483647)):
        out = path("P%s%d.nlmx" % (kind, seed))
        p = run("probe", "train", path("X.npy"), labels, "-o", out, "--kind", kind, "--seed",
                str(seed), "--controls", "3", "--tag", "probe5", *train_args(kind))
        tr, te = split(seed)
        trainer = (lambda Xm, E, lab, use: train_mean(Xm, E, lab, use)) if kind == "mean" else \
            (lambda Xm, E, lab, use: train_svm(Xm, E, lab, use, 4, 6, seed))
        Pm = trainer(Xm, Ex, L, tr)
        got, Pf = file_probe(out)
        check(Pf["names"] == names and Pf["trainer"] == (1 if kind == "mean" else 2)
              and Pf["seed"] == seed and Pf["kind"] == 2, "probe header %s seed %d" % (kind, seed))
        check(got[0] == Pm[0] and got[1] == Pm[1], "probe weights exact %s seed %d" % (kind, seed))
        if kind == "svm":
            check(" updates=%d " % Pm[2] in p.stdout, "svm update count")
        cor = evaluate(Pm, Xm, Ex, L, te)
        cnt = [sum(1 for r in tr if L[r] == c) for c in range(3)]
        maj = max(range(3), key=lambda c: (cnt[c], -c))
        base = sum(1 for r in te if L[r] == maj)
        ctl = []
        for r in range(1, 4):
            order = list(range(len(tr)))
            shuffle(order, seed + r)
            cl = list(L)
            for i in range(len(tr)):
                cl[tr[i]] = L[tr[order[i]]]
            ctl.append(evaluate(trainer(Xm, Ex, cl, tr), Xm, Ex, L, te))
        nt = len(te)
        want = ("accuracy %d/%d (%s) majority %d/%d (%s) shuffled-label control x3 mean %s max %d/%d"
                % (cor, nt, pct(cor, nt), base, nt, pct(base, nt), pct(sum(ctl), 3 * nt), max(ctl), nt))
        check(want in p.stdout, "probe report %s seed %d" % (kind, seed))
        if not (want in p.stdout):
            print("  want:", want, "\n  got: ", p.stdout.splitlines()[1])
        if kind == "mean":
            brk("class mean floors instead of half-even",
                train_mean(Xm, Ex, L, tr, mean=lambda s, n: s // n)[:2] != got[:2])
            u_tr = split(seed, seeded=False)[0]
            brk("unseeded split shuffle", train_mean(Xm, Ex, L, u_tr)[:2] != got[:2])
        else:
            brk("unseeded SVM order shuffle", train_svm(Xm, Ex, L, tr, 4, 6, seed, seeded=False)[:2] != got[:2])
    again = run("probe", "train", path("X.npy"), labels, "-o", path("again.nlmx"), "--kind", "svm",
                "--seed", "7", "--controls", "3", "--tag", "probe5", *train_args("svm"))
    check(open(path("again.nlmx"), "rb").read() == open(path("Psvm7.nlmx"), "rb").read(),
          "same seed, same probe file")
    Psvm = file_probe(path("Psvm7.nlmx"))[0]

    # apply and eval on all rows
    js = [json.loads(l) for l in run("probe", "apply", path("Psvm7.nlmx"), path("X.npy"),
                                     "--json").stdout.splitlines()]
    ok = len(js) == N
    for j, x in zip(js, Xm):
        c, sc = classify(Psvm, x, Ex)
        ok = ok and (j["class"], j["name"], j["mant"], j["exp"]) == (c, names[c], sc[c][0], sc[c][1])
    check(ok, "probe apply exact (class and score)")
    p = run("probe", "eval", path("Psvm7.nlmx"), path("X.npy"), labels)
    cor = evaluate(Psvm, Xm, Ex, L, range(N))
    check("accuracy %d/%d (%s)" % (cor, N, pct(cor, N)) in p.stdout, "probe eval all rows")

    # samples from an .nlse: rescaled to the largest step exponent
    run("import", path("X.npy"), "-o", path("X.nlse"))
    xs = R.read_nlse(path("X.nlse"))[3]
    En = max(e for e, _ in xs)
    Xn = [[R.rshift(m, En - e) for m in ms] for e, ms in xs]
    run("probe", "train", path("X.nlse"), labels, "-o", path("Pn.nlmx"), "--seed", "3")
    check(file_probe(path("Pn.nlmx"))[0][:2] == train_mean(Xn, En, L, split(3)[0])[:2],
          "probe train from .nlse exact")

    # probe import with names, export round trip
    run("probe", "export", path("Psvm7.nlmx"), "-o", path("PW.npy"), "--dtype", "f64",
        "--bias-out", path("PB.npy"))
    nm = write("names.txt", lines("names", names))
    run("probe", "import", path("PW.npy"), "--bias", path("PB.npy"), "--names", nm, "-o", path("Pi.nlmx"))
    js2 = [json.loads(l) for l in run("probe", "apply", path("Pi.nlmx"), path("X.npy"),
                                      "--json").stdout.splitlines()]
    check([(j["class"], j["name"], val(j["mant"], j["exp"])) for j in js2]
          == [(j["class"], j["name"], val(j["mant"], j["exp"])) for j in js], "probe export/import round trip")
    print("ref.py probes: mean, svm (2 seeds), split, controls, majority, apply, eval, .nlse, import/export")

    # --------------------------------------------------------------- errors
    def err(args, text, name, data=None):
        p = runin(args, data or "")
        check(p.returncode == 1 and text in p.stderr, "error: " + name)
        if not (p.returncode == 1 and text in p.stderr):
            print("  got:", p.returncode, p.stderr.strip()[:300])

    lensu = ["lens", path("H.nlse"), "--unembed", path("U.npy"), "--dtype", "bf16"]
    err(lensu + ["--vocab", write("v2.txt", lines("vocab", toks[:-1]))], "vocab mismatch", "vocab mismatch")
    err(lensu + ["--target", write("i2.txt", lines("ids", ["1"] * (S + 1)))], "ids mismatch", "ids mismatch")
    err(lensu + ["--target", write("i3.txt", lines("ids", ["1"] * (S - 1) + ["200"]))], "", "id out of range")
    err(lensu + ["--vocab", write("v3.txt", "# nlvocab v1 rows=2\na\r\nb\n")], "line 2 has a raw CR", "raw CR")
    err(lensu + ["--vocab", write("v4.txt", "# nlvocab v1 rows=2\na\nb\\q\n")], "line 3 has an unknown escape",
        "unknown escape")
    err(lensu + ["--vocab", write("v5.txt", "# nlvocab v1 rows=3\na\nb\n")], "rows=3 but 2 lines", "short list")
    err(lensu + ["--vocab", write("v6.txt", "# vocab\na\n")], "first line must be", "list header")
    err(lensu + ["--gain", path("b.npy"), "--k", "0"], "--k must be", "k range")
    err(["sae", "encode", path("Psvm7.nlmx"), path("H.nlse")], "kind mismatch", "kind mismatch")
    err(["translator", "apply", path("T.nlmx"), path("X.nlse"), "-o", path("z.nlse")], "dim mismatch",
        "translator dim mismatch")
    err(["probe", "eval", path("Psvm7.nlmx"), path("X.npy"), write("l2.txt", lines("labels", names * 2))],
        "labels mismatch", "labels mismatch")
    err(["probe", "eval", path("Psvm7.nlmx"), path("X.npy"),
         write("l3.txt", lines("labels", ["zebra"] + [names[c] for c in L[1:]]))],
        "not a class of this probe", "unknown label")
    err(["probe", "import", path("PW.npy"), "--names", write("n2.txt", lines("names", names[:2])), "-o",
         path("z.nlmx")], "names mismatch", "names mismatch")
    err(["probe", "import", path("PW.npy"), "--bias", path("b.npy"), "-o", path("z.nlmx")], "bias mismatch",
        "bias mismatch")
    err(["sae", "import", path("We.npy"), "--transpose", "--pre-bias", path("be.npy"), "-o", path("z.nlmx")],
        "pre-bias mismatch", "pre-bias mismatch")
    d = bytearray(open(path("Psvm7.nlmx"), "rb").read())
    d[60] ^= 4
    open(path("bad.nlmx"), "wb").write(bytes(d))
    err(["probe", "apply", path("bad.nlmx"), path("X.npy")], "BAD_CHECKSUM", "corrupt probe")
    open(path("short.nlmx"), "wb").write(bytes(d[:-9]))
    err(["probe", "stats", path("short.nlmx")], "BAD_LENGTH", "truncated probe")
    nan = [1.0] * (V * D)
    nan[5 * D + 2] = float("nan")
    open(path("nan.bin"), "wb").write(struct.pack("<%df" % (V * D), *nan))
    err(["lens", path("H.nlse"), "--unembed", path("nan.bin"), "--dtype", "f32"],
        "NOT_A_NUMBER at row 6 element 3", "NaN in unembedding")
    err(["probe", "train", path("X.npy"), write("l4.txt", lines("labels", ["a"] * N)), "-o", path("z.nlmx")],
        "at least 2 classes", "one class")

    # writing over a file asks first
    before = open(path("T.nlmx"), "rb").read()
    tr_args = ["translator", "import", path("A2.npy"), "-o", path("T.nlmx")]
    err(tr_args, "not replaced", "overwrite refused on EOF")
    err(tr_args, "not replaced", "overwrite refused on 'n'", "n\n")
    check(open(path("T.nlmx"), "rb").read() == before, "file unchanged after refusal")
    p = runin(tr_args, "y\n")
    check(p.returncode == 0 and "Are you sure" in p.stdout + p.stderr
          and open(path("T.nlmx"), "rb").read() != before, "overwrite after 'y'")
    p = runin(tr_args + ["--force"], "")
    check(p.returncode == 0 and "Are you sure" not in p.stdout + p.stderr, "--force skips the question")
    print("ref.py item 5 errors: mismatches, list syntax, checksum, length, NaN, overwrite question")

    found = 0
    for rule, hits in broken.items():
        ok = any(hits)
        found += ok
        check(ok, "sensitivity: suite would catch: " + rule)
    print("ref.py item 5 sensitivity: %d/%d broken rules detected (%s)"
          % (found, len(broken), "; ".join(broken)))
