# neuralese-ada

[![test](https://github.com/RobertBoettcherSF/neuralese-ada/actions/workflows/test.yml/badge.svg)](https://github.com/RobertBoettcherSF/neuralese-ada/actions/workflows/test.yml)

Plain Ada tools for **neuralese**: the dense vectors AI models use when they reason or talk without words. The toolkit is for human and machine-born coders. It will import real hidden-state dumps (bf16, f16, f32), measure and compare vectors, quantise them to symbols and back, serialise latent messages, translate and probe them, and audit latent reasoning loops. Results are deterministic and bit-identical on every machine.

The code is Plain Ada with contracts (`Pre`/`Post`, ranged types, `pragma Assert`), so SPARK can prove it later without a rewrite. There are no SPARK proofs yet; they wait until features are frozen. No model or weights are bundled.

**Status: v0.1, item 1 (scaffold).** The root package `Neuralese` holds the shared size bounds and number types, with compile-time checks of the overflow bounds. The CLI has only `--version`. The tools come in later items, listed in the design document.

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

Build with warnings as errors (`-gnat2022 -gnata -gnatwa -gnatwe`, static GNAT runtime), run the smoke test, and write `results.txt` in the current directory:

```
make test
```

If your Ada compiler has another name:

```
make test ADA_DRIVER=gcc-14
```

Remove build output and `results.txt`:

```
make clean
```

Build the local zip (needs `zip`). It writes `zips/neuralese-ada-v0.1.zip` while `VERSION` is `0.1`, and the zip extracts to `neuralese-ada-v0.1/`:

```
make zip
```

## Local zip

Unpack the zip, then run one command per step:

```
cd neuralese-ada-v0.1
```

```
make test
```

Upload the `results.txt` that this writes. It contains these lines in order: `name`, `version`, `command`, `gnat`, `libgnat: static`, `smoke: PASS`, `cli --version: PASS`, `cli last-chance: PASS`, `summary: PASS`.

## Layout

```
src/neuralese.ads        root package: sizes, number types, bound checks
src/cli/                 the neuralese command and its last-chance report
tests/                   smoke.adb (contracts on), smoke.sh (writes results.txt)
tools/make-zip.sh        builds the local zip
tools/build-docs.py      renders docs/DESIGN.md to docs/index.html with a stamp
docs/                    design document and the GitHub Pages copy
neuralese.gpr            build modes: dev and test
VERSION                  X.Y used by the zip and the stamp
```

## Credit and AI use

This repository, including this README, the design document and the code, was written by an AI assistant (Grok Bot) for Robert Boettcher, following his plan and his Go. It is not Robert's own wording.

MIT License, © 2026 Robert Boettcher.
