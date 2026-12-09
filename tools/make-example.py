#!/usr/bin/env python3
# make-example.py v1 (neuralese-ada 0.4): writes a small made-up example
# for the item 5 commands. Standard library only. Not a real model.
#   python3 tools/make-example.py [DIR]      (default: example)
import os, random, struct, sys

out = sys.argv[1] if len(sys.argv) > 1 else "example"
os.makedirs(out, exist_ok=True)
r = random.Random(2026)
D = 16
words = ["the", "cat", "sat", "on", "a", "warm", "mat", "and", "dog", "ran",
         "to", "red", "green", "blue", "sun", "moon", "is", "big", "small", "end"]


def npy(name, shape, values):
    dic = "{'descr': '<f4', 'fortran_order': False, 'shape': (%s), }" % (
        ", ".join(map(str, shape)) + ("," if len(shape) == 1 else ""))
    pad = (64 - (10 + len(dic) + 1) % 64) % 64
    head = (dic + " " * pad + "\n").encode()
    with open(os.path.join(out, name), "wb") as f:
        f.write(b"\x93NUMPY\x01\x00" + struct.pack("<H", len(head)) + head)
        f.write(struct.pack("<%df" % len(values), *values))


def text(name, kind, lines):
    with open(os.path.join(out, name), "w", newline="\n") as f:
        f.write("# nl%s v1 rows=%d\n" % (kind, len(lines)) + "".join(l + "\n" for l in lines))


# A toy "unembedding": one random row per word.
U = [[r.gauss(0, 1) for _ in range(D)] for _ in words]
npy("unembed.npy", (len(words), D), [x for row in U for x in row])
text("vocab.txt", "vocab", words)
# Six "thoughts": each is a word's row plus noise, so the lens can name it.
said = [1, 2, 3, 4, 5, 6]  # cat sat on a warm mat
H = [[U[w][d] + r.gauss(0, 0.4) for d in range(D)] for w in said]
npy("thoughts.npy", (len(H), D), [x for row in H for x in row])
text("expected.txt", "ids", [str(w) for w in said])
# Probe data: 120 vectors near one of three colour centres.
cols = ["red", "green", "blue"]
cent = [[r.gauss(0, 1) for _ in range(D)] for _ in cols]
X, L = [], []
for i in range(120):
    c = i % 3
    X.append([cent[c][d] + r.gauss(0, 0.8) for d in range(D)])
    L.append(cols[c])
npy("colours.npy", (len(X), D), [x for row in X for x in row])
text("colours.txt", "labels", L)
# A toy sparse autoencoder with 32 features, stored d x F (SAELens style).
F = 32
npy("sae_w.npy", (D, F), [r.gauss(0, 0.5) for _ in range(D * F)])
npy("sae_b.npy", (F,), [-0.5] * F)
print("example written to %s/ (made-up data, not a real model)" % out)
