# neuralese-ada

[![test](https://github.com/RobertBoettcherSF/neuralese-ada/actions/workflows/test.yml/badge.svg)](https://github.com/RobertBoettcherSF/neuralese-ada/actions/workflows/test.yml)

Plain Ada tools for **neuralese**: the dense vectors AI models use when they reason or talk without words. The toolkit is for human and machine-born coders. It will import real hidden-state dumps (bf16, f16, f32), measure and compare vectors, quantise them to symbols and back, serialise latent messages, translate and probe them, and audit latent reasoning loops. Results are deterministic and bit-identical on every machine.

The code is Plain Ada with contracts (`Pre`/`Post`, ranged types, `pragma Assert`), so SPARK can prove it later without a rewrite. There are no SPARK proofs yet; they wait until features are frozen. No model or weights are bundled.

**Status: v0.2, item 2.** Real hidden-state dumps can be imported, inspected, compared and exported:

- `Neuralese.Scaled`: block floating point (Q16.16 mantissas, one power-of-two exponent per vector), exact comparison, rounding half to even.
- `Neuralese.Floats`: exact bit-level import and export of bf16, f16, f32 and f64. Rare huge activations (up to about 3.4 × 10³⁸) are accepted. NaN and Inf are errors naming the element, and the report counts values that lost low bits or became 0.
- `Neuralese.Vectors`: dot product, squared distance, add and scale across different exponents, with overflow bounds stated in the contracts.
- `Neuralese.Messages`: the `.nlse` file format with per-step exponents and a CRC-32 ([docs/FORMAT.md](docs/FORMAT.md)).

- Design document: [docs/DESIGN.md](docs/DESIGN.md), also on the web at <https://robertboettchersf.github.io/neuralese-ada/>
- Papers are cited by arXiv id and paraphrased; no paper text is copied.

## Commands

Run these from the repository root on a fresh clone. They use GNAT and gprbuild from `/usr/bin` (GNAT 12.3 on Robert's laptop; GNAT 14 also works). There is no Alire crate and no toolchain download.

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

Build the local zip (needs `zip`). It writes `zips/neuralese-ada-v0.2.zip` while `VERSION` is `0.2`, and the zip extracts to `neuralese-ada-v0.2/`:

```
make zip
```

## Local zip

Unpack the zip, then run one command per step:

```
cd neuralese-ada-v0.2
```

```
make test
```

Upload the `results.txt` that this writes. It starts with `name`, `version`, `command`, `gnat` and `libgnat: static`, then one line per smoke group and `smoke: PASS`, the two CLI checks, the `ref.py` lines, and ends with `summary: PASS`.

## Layout

```
src/neuralese.ads        root package: sizes, number types, status codes, bound checks
src/neuralese-*.ad[sb]   core: Scaled, Floats, Vectors, Messages (no I/O, no heap)
src/cli/                 the neuralese command, .npy reading/writing, static buffers
tests/                   smoke.adb (contracts on), ref.py (exact Python check), smoke.sh
tools/make-zip.sh        builds the local zip
tools/build-docs.py      renders docs/DESIGN.md to docs/index.html with a stamp
docs/                    DESIGN.md, FORMAT.md and the GitHub Pages copy
neuralese.gpr            build modes: dev and test
VERSION                  X.Y used by the zip and the stamp
```

## Credit and AI use

This repository, including this README, the design document and the code, was written by an AI assistant (Grok Bot) for Robert Boettcher, following his plan and his Go. It is not Robert's own wording.

MIT License, © 2026 Robert Boettcher.
