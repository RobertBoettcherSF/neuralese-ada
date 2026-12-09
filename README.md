# neuralese-ada

[![test](https://github.com/RobertBoettcherSF/neuralese-ada/actions/workflows/test.yml/badge.svg)](https://github.com/RobertBoettcherSF/neuralese-ada/actions/workflows/test.yml)

Plain Ada tools for **neuralese**: the dense vectors AI models use when they reason or talk without words. The toolkit is for human and machine-born coders. It will import real hidden-state dumps (bf16, f16, f32), measure and compare vectors, quantise them to symbols and back, serialise latent messages, translate and probe them, and audit latent reasoning loops. Results are deterministic and bit-identical on every machine.

The code is Plain Ada with contracts (`Pre`/`Post`, ranged types, `pragma Assert`), so SPARK can prove it later without a rewrite. There are no SPARK proofs yet; they wait until features are frozen. No model or weights are bundled.

**Read the design online:** https://robertboettchersf.github.io/neuralese-ada/

**What works today (v0.4).** Real hidden-state dumps can be imported, inspected, compared, exported, quantised to symbols and back, and read with a logit lens, linear probes and sparse-autoencoder features:

- `Neuralese.Scaled`: block floating point (Q16.16 mantissas, one power-of-two exponent per vector), exact comparison, rounding half to even.
- `Neuralese.Floats`: exact bit-level import and export of bf16, f16, f32 and f64. Rare huge activations (up to about 3.4 × 10³⁸) are accepted. NaN and Inf are errors naming the element, and the report counts values that lost low bits or became 0.
- `Neuralese.Vectors`: dot product, squared distance, add and scale across different exponents, with overflow bounds stated in the contracts.
- `Neuralese.Messages`: the `.nlse` file format with per-step exponents and a CRC-32 ([docs/FORMAT.md](docs/FORMAT.md)).
- `Neuralese.Codebook`: vector quantisation. The nearest code is found with an exact comparison across exponents (the contract states that no code is closer), and ties go to the lowest index.
- `Neuralese.FSQ`: finite scalar quantisation (arXiv 2309.15505), 2 to 256 levels per dimension, no table, so it scales to 8192+ dimensions. A value on a boundary goes to the even level. Out-of-range values snap to the end level and are counted, or are an error with `--strict`.
- `Neuralese.KMeans` and `Neuralese.Rng`: a seeded k-means codebook trainer (SplitMix64, integer means rounded half to even). The same seed gives the same codebook on every machine.
- `Neuralese.Book_Files`: `.nlcb` codebooks and `.nlsy` symbol files, with CRC-32 and a codebook id.
- `Neuralese.Rows` and `Neuralese.Matrix_Files` (item 5): exact top-k (ties to the lowest row), `Pack` back to one vector, and `.nlmx` files for translators, probes and SAE encoders.
- `Neuralese.Probes` (item 5): class-mean and seeded hinge-SVM probe trainers, classify and evaluate. Reports always show a majority baseline and shuffled-label controls, because a probe that decodes something does not prove the model uses it.

- Why this repo exists: [docs/THESIS.md](docs/THESIS.md), also at <https://robertboettchersf.github.io/neuralese-ada/thesis.html>
- Design document: [docs/DESIGN.md](docs/DESIGN.md), also on the web at <https://robertboettchersf.github.io/neuralese-ada/>
- How to build a release zip and check it: [docs/LOCAL-ZIP.md](docs/LOCAL-ZIP.md)
- Papers are cited by arXiv id and paraphrased; no paper text is copied.

## Commands

Run these from the repository root on a fresh clone. They use GNAT and gprbuild from `/usr/bin` (tested with GNAT 12.3; GNAT 14 also works). There is no Alire crate and no toolchain download.

Build the CLI into `bin/neuralese`:

```
make
```

Print the version:

```
./bin/neuralese --version
```

Import a dump (`.npy` with `<f2`, `<f4`, `<f8`, or bf16 as `<u2`/`|V2` plus `--dtype bf16`; or raw `.bin` with `--dtype` and `--dim`):

```
./bin/neuralese import hidden.npy -o hidden.nlse --tag gpt2 --layer 6
```

```
./bin/neuralese import hidden.bin --dtype bf16 --dim 4096 -o hidden.nlse
```

Show each step's exponent, largest value and squared length:

```
./bin/neuralese stats hidden.nlse
```

Dot product and distance between step 1 of one file and step 2 of another (`--json` for machine-readable output):

```
./bin/neuralese dot a.nlse b.nlse --step 1 --step-b 2
```

```
./bin/neuralese dist a.nlse b.nlse --step 1 --step-b 2 --json
```

Train a 256-code codebook from activation dumps (`.npy`, `.bin` or `.nlse`; several files allowed), then show it:

```
./bin/neuralese codebook train hidden.npy -o book.nlcb --k 256 --iters 20 --seed 1
```

```
./bin/neuralese codebook stats book.nlcb
```

Or import a codebook you already have, one code per row:

```
./bin/neuralese codebook import codes.npy -o book.nlcb
```

Turn each step of a message into a code number, and back into vectors:

```
./bin/neuralese encode hidden.nlse --codebook book.nlcb -o hidden.nlsy
```

```
./bin/neuralese decode hidden.nlsy --codebook book.nlcb -o back.nlse
```

How much was lost, step by step, and how many codes were used:

```
./bin/neuralese fidelity hidden.nlse back.nlse --symbols hidden.nlsy
```

FSQ with 8 levels per dimension on −3 .. 3 (or one level count per dimension, for example `--levels 8,5,5,5`). Add `--strict` to stop at the first value outside the range:

```
./bin/neuralese fsq hidden.nlse --levels 8 --range 3 -o hidden-fsq.nlsy
```

```
./bin/neuralese decode hidden-fsq.nlsy -o back-fsq.nlse
```

Speed: contracts stay on in every native build, so training is not fast. 4,096 rows × 768 dims × 256 codes takes about 20 seconds per iteration on a test machine.

### Lens, probes and SAE features (item 5)

Make a small made-up example (not a real model) to try them on:

```
python3 tools/make-example.py && cd example && ../bin/neuralese import thoughts.npy -o thoughts.nlse
```

Logit lens: which words each step is closest to, and the rank of the expected word (`--gain norm.npy` applies a final RMSNorm weight, `--gain-plus-one` for Gemma; `--translator T.nlmx` a Tuned Lens translator; `--steps 1,5`; `--json`):

```
../bin/neuralese lens thoughts.nlse --unembed unembed.npy --vocab vocab.txt --target expected.txt --k 3
```

Train a probe (class mean, or `--kind svm`) with a seeded 80/20 split; the report shows test accuracy, the majority baseline and shuffled-label controls:

```
../bin/neuralese probe train colours.npy colours.txt -o colours.nlmx --seed 7
```

```
../bin/neuralese probe apply colours.nlmx colours.npy
```

Sparse-autoencoder features (weights stored d × F, as SAELens does, need `--transpose`):

```
../bin/neuralese sae import sae_w.npy --transpose --bias sae_b.npy -o sae.nlmx && ../bin/neuralese sae encode sae.nlmx thoughts.nlse --k 3
```

Also: `translator import A.npy --bias b.npy`, `translator apply`, `probe import`, `probe eval`, `stats` and `export` for every matrix kind, and `vocab check`. Writing over a file asks "Are you sure?" first (`--force` skips it). File formats and every mismatch error: [docs/FORMAT.md](docs/FORMAT.md). On the test machine a lens over a 128,256-word × 4,096 bf16 unembedding takes about 22 s for one step and 4.6 s per extra step.

Export back to a float type (`.npy` or raw `.bin`, by the output name):

```
./bin/neuralese export hidden.nlse -o back.npy --dtype f32
```

Every result line also prints the exact value as `mantissa*2^exponent`. Errors name the file, step and element, and exit with status 1.

Build with warnings as errors (`-gnat2022 -gnata -gnatwa -gnatwe`, static GNAT runtime), then run the smoke test (exhaustive bf16/f16, huge activations, worst-case overflow, message corruption) and `tests/ref.py` (an exact cross-check against Python's fractions; needs `python3`, standard library only). Writes `results.txt` in the current directory:

```
make test
```

If your Ada compiler has another name:

```
make test ADA_DRIVER=gcc-14
```

On a small machine, build the CLI with 1 Mi-value buffers instead of 64 Mi:

```
make test CAPACITY=small
```

Remove build output and `results.txt`:

```
make clean
```

## Layout

```
src/neuralese.ads        root package: sizes, number types, status codes, bound checks
src/neuralese-*.ad[sb]   core: Scaled, Floats, Vectors, Messages, Codebook, FSQ,
                         KMeans, Rng, Bytes, Book_Files, Rows, Matrix_Files,
                         Probes (no I/O, no heap)
src/cli/                 the neuralese command, .npy reading/writing, static buffers
tests/                   smoke.adb + item3/item5_tests.adb (contracts on),
                         ref.py + ref_item5.py (exact Python check), smoke.sh
tools/make-example.py    writes the small made-up item 5 example
tools/make-zip.sh        builds the local zip
tools/build-docs.py      renders docs/DESIGN.md to docs/index.html with a stamp
docs/                    THESIS.md, DESIGN.md, PAPERS.md, FORMAT.md, Pages copy
neuralese.gpr            build modes: dev and test
VERSION                  X.Y used by the zip and the stamp
```

## Credit and AI use

This repository, including this README, the design document and the code, was written by an AI assistant (Grok Bot) for Robert Boettcher, following his plan. It is not Robert's own wording.

MIT License, © 2026 Robert Boettcher.
