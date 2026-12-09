# neuralese-ada — design

Draft 0.5, 2026-12-09 (first draft 2026-11-27). Written by an AI assistant (Grok Bot) for Robert Boettcher; not Robert's own wording. Paper summaries are paraphrases, not quotations. Items 1–3 have Robert's Go (2026-11-27), item 5 on 2026-12-09; item 4 is deferred; each later item waits for its own Go (D-010). Why the repo exists: [THESIS.md](THESIS.md).

## 1. Purpose and audience

"Neuralese" is the dense vector language models use when they reason or talk without words: agent messages, continuous thoughts fed back as inputs, hidden states shared between models. It is rich but hard to check, translate or monitor.

neuralese-ada gives **human and machine-born coders** small, exact tools for handling such vectors: import them from real model dumps, measure them, quantise them to symbols and back, serialise them, translate them, probe them, and audit latent reasoning loops. Every tool is Plain Ada with contracts (D-014, D-001), so SPARK can later prove it without a refactor (D-008). Results are deterministic and bit-identical on every machine.

No model or weights are bundled; toy agents and stand-ins are labelled as not real models (PRACTICES).

Repo: `RobertBoettcherSF/neuralese-ada`, public, MIT. Delivery: a terminal tool plus a browser page on GitHub Pages, tested through a commit-pinned githack link (INSTRUCTIONS, Delivery).

## 2. Paper survey

The paper table (24 papers, each with the tool it implies and a priority) is in [PAPERS.md](PAPERS.md).

## 3. Modules

All core packages are children of `Neuralese`. Core = no I/O; the CLI and the wasm host are thin edges.

| Package | Does | Key contracts | Papers |
| --- | --- | --- | --- |
| `Scaled`, `Floats` | Block floating point: Q16.16 mantissas plus one power-of-two exponent per vector; bf16/f16/f32/f64 bit import and export | Mantissas in ±2³⁰; exponent in −160..160; NaN/Inf and target-range overflow are errors with the element index; round-half-even; every finite bf16/f16 value round-trips exactly | 1905.12322 |
| `Vectors` | `Dot`, `Sq_Distance`, `Cosine` (integer square root), `Add`, `Scale`, `Mean`, `Mix`, across different exponents | Equal lengths; results are wide (64-bit mantissa, own exponent); `Sq_Distance (V, V) = 0`; symmetric; non-negative; `Add` renormalises instead of clamping; `Mix` weights sum to one | 2505.15778, 1605.07736 |
| `Codebook`, `FSQ`, `KMeans` | VQ nearest code (one shared codebook exponent), decode, usage; FSQ per-dimension levels on [−R, R]; seeded k-means; `.nlcb`/`.nlsy` files | `Nearest`: no code closer (`for all`, exact compare), ties to lowest index; FSQ: nearest level by exact boundary compare, ties to even, out-of-range snaps (counted) or `Saturated` with `--strict`; means round half-even | 1711.00937, 2309.15505 |
| `Messages` | Header (magic, format version, model tag, layer, dim, steps) plus one exponent and the mantissas per step; CRC-32 ([FORMAT.md](FORMAT.md)) | `Decode (Encode (M)) = M`; bad length, exponent or CRC reported, never swallowed | 1605.06676, 2511.20639, 2502.21074 |
| `Rows`, `Matrix_Files` | Top-k over scored rows (logit lens, SAE features, classes); wide add and `Pack` back to one vector; `.nlmx` matrix files | Top-k sorted best first, ties to the lowest row (`Better`); `Pack` picks the smallest fitting exponent, one half-even rounding | 2303.08112, 2604.04902 |
| `Probes` | Linear probe: class-mean or seeded hinge SVM trainer, classify, evaluate (confusion), seeded shuffle; SAE encode in the CLI over `Rows` | `Classify`: no class scores better; empty class is `Empty_Class`; sums stay in 64 bits (`Pre` bounds) | 1610.01644, 1909.03368, 2310.06824, 2309.08600 |
| `Translate` | Belief vectors over world states; nearest message by L1 / total variation (KL later, needs logs) | Beliefs sum to a fixed scale; result minimises distance | 1704.06960, 1710.06922 |
| `Game` | Seeded referential game, toy speaker and listener over a latent channel; accuracy and compositionality | Same seed gives same hash | 1612.07182, 1706.08502 |
| `Loop` | Iterates a step function on a state; records trace; stops at step limit or convergence | Steps ≤ limit; trace length = steps done | 2412.06769, 2502.05171 |
| `Monitor` | Decodes each loop step via `Lens`; flags drift; `Ablate` zeroes one step and measures output change | Reports every flagged step; no averaging away | 2606.12689, 2507.11473, 2404.15758 |
| `Rng` | SplitMix64, state passed in | No globals | — |

## 4. Data types and sizes

Real hidden sizes run from 768 to 8192 and beyond, so sizes are **run-time values with large proven bounds**. Small sizes are test presets only. Rare huge activations must not make import fail (Robert, 2026-11-27).

**Numbers: block floating point, one exponent per vector.**

- A vector is a mantissa array plus one exponent `E`. Element *i* means `M(i) × 2^(E − 16)`: a Q16.16 mantissa shifted by `E`. Mantissas are 32-bit integers ranged ±2³⁰; `E` is ranged −160 .. 160. That covers every finite bf16, f16 and f32 value. Plain integers, not `delta` types.
- **Import** picks, per vector, the smallest `E` that keeps every mantissa within ±2³⁰, so the largest element uses the top bits (about 30 bits of precision relative to the largest element). bf16, f16, f32 and f64 are decoded from their bits with integer arithmetic only, rounding half to even, so results are deterministic. NaN and Inf are errors naming the element. The report counts values that lost low bits (`rounded`) or became 0 (`flushed`). bf16 `.npy` files stored as `<u2` or `|V2` need `--dtype bf16`. `--exp` fixes one exponent for a whole file; a value that does not fit is an error.
- **Rounding:** every right shift rounds half to even (Robert, 2026-11-27).
- **Dot product:** the sum of `Ma(i) × Mb(i)` shifted right by 16, in a 64-bit accumulator. Each product is at most 2⁶⁰, so each shifted term is at most 2⁴⁴, and the sum of at most `Max_Dim = 65_536` terms stays at most 2⁶⁰. The result is a wide value (64-bit mantissa, exponent `Ea + Eb`). Exponents only add, so no pair of exponents can overflow it.
- **Distance across exponents:** first align both vectors to the larger exponent by shifting the smaller one's mantissas right by `|Ea − Eb|`. Shifts of 32 or more give 0. Each difference is then at most 2³¹ and its square at most 2⁶², at most 2⁴⁶ after the shift, so 65,536 terms stay at most 2⁶² < 2⁶³. Bits lost in alignment are below 2⁻³⁰ of the larger vector's largest element.
- **Add / Mean / Mix** align the same way. When any sum would leave ±2³⁰, every mantissa shifts right by one and `E` goes up by one: renormalising, never clamping. `Pre` requires `E < 160`. Reaching the top is an error, not a wrap.
- **Comparing wide values** (nearest code, top-k) is exact. With `d = E1 − E2 ≥ 0`, `M1 × 2^d > M2` exactly when `M1 > floor (M2 / 2^d)`, so nothing overflows. A codebook shares one exponent, so distances to a query share one too.
- **VQ distances** are `Sq_Distance` values: each squared term is rounded after its 16-bit shift, so differences below that resolution tie (lowest index wins). Imported mantissas sit near 2³⁰, so this matters only for near-identical codes.
- **Export** to bf16/f16/f32 rounds half-even. A value beyond the target's range (for example above 65,504 for f16) is an error naming the element.

**Sizes and storage.** Dimension ≤ 65,536; codebook ≤ 65,536 codes (16-bit symbol); message ≤ 4,096 steps; vocabulary ≤ 262,144 rows. Arrays are unconstrained, indexed by ranged subtypes. Callers own the storage, and the core never allocates. The CLI uses static buffers sized by a build preset (`-XCAPACITY`, default 64 Mi mantissas = 256 MiB). The browser preset stays small (e.g. 1024 dims × 1024 codes). Formats: raw little-endian `.bin` and `.npy` first, safetensors later (decided 2026-11-27).

## 5. SPARK-readiness rules

From D-001, D-014 and the PRACTICES web-safe checklist, ticked in this file once code lands:

- `Pre`/`Post`, ranged subtypes and `pragma Assert` written with the code; `pragma Loop_Invariant` where cheap.
- No access types, no heap, no tasking, no exception handlers and no `Text_IO` in the core; fixed-size or caller-owned arrays only.
- Functions without side effects; RNG and buffers passed in; no hidden globals.
- No silent clamps or fallbacks: failures carry a code and an element index; overflow is avoided by renormalising, with bounds stated in `Pre`/`Post`.
- No `Elementary_Functions` or `Float'Floor` in the core (wasm pitfalls); integer square root instead.
- Proofs only after Robert freezes features (D-008); no `Annotate`/`Assume` (D-011); AdaCore level names (D-022); Robert's GNATprove 15.0 run counts.

## 6. CLI and browser page

**CLI** `neuralese` (native, static runtime, D-002; checks on, D-003): `import`, `export`, `stats`, `dot`, `dist`, `codebook import/train/stats`, `encode`, `decode`, `fsq`, `fidelity`, `vocab check`, `lens`, `translator import/apply/stats/export`, `probe import/train/apply/eval/stats/export`, `sae import/encode/stats/export`, `translate`, `game`, `loop`, `monitor`, `--version`. One line per result, plain integers and hex, a JSON option, and exit code ≠ 0 on any error. A crash or failed check prints a compact Ada stack trace (`NEURALESE_TRACE=1` adds one to data errors). Item 5 commands ask "Are you sure?" before writing over a file (`--force` skips it).

**Page** (`docs/index.html` on GitHub Pages, plus a commit-pinned githack link). It runs the same Ada core as wasm, built with `-gnatp` and checked by a native `-gnata` smoke (D-027), through an integer-only host interface (D-004). JS does only the UI and file picking (D-014). On a phone: VQ/FSQ round-trip error, lens top-k, a game run. The page has a stamp and `version.txt` (D-005), en-GB/de/es/fr, a sound toggle, reduced motion and a Debug button (D-025), and an F9 light JSON report (D-009). It must work at 320 px and when wasm is served as `application/octet-stream`. The AdaWebPack toolchain is installed once per computer, only after Robert agrees (D-016).

## 7. Testing

- `make test` on a fresh clone: GNAT 12.3 from `/usr/bin`, `-gnat2022 -gnata -gnatwa -gnatwe` (D-012, D-015), `ldd` shows no libgnat, writes `results.txt`. CI runs the same target.
- Smoke calls every unit once with contracts on (D-027).
- Exhaustive bf16 and f16 checks: every bit pattern imports and exports exactly; NaN and Inf patterns give errors.
- Huge activations (bf16 maximum, f16 65,504, f32 3e38, f64 1e50/1e60), exponent extremes ±160, alignment gaps 30/31/32, and `Add`/`Scale` edges (smoke). `tests/ref.py` checks import, dot, distance and export bit for bit against Python's exact fractions (standard library only).
- Item 3: VQ ties and cross-exponent cases, FSQ level round trips for every L in 2..256, k-means convergence and means; `ref.py` re-implements k-means, VQ, FSQ and fidelity exactly, and checks that broken rules (ties high, ties up, floor means) would fail.
- Item 5: top-k ties and order, `Pack` rounding and the dim-65,536 worst case, `.nlmx` round trip and corruption, probes (smoke); `tests/ref_item5.py` recomputes lens, gain, translator, SAE encode, both probe trainers, split, controls and every mismatch error exactly, and checks that broken rules (ties high, floor rounding, unseeded shuffles) would fail. Ada mutation runs (ties, `Pack` rounding, unseeded `Shuffle`) failed both suites (v0.4).
- Golden hashes: seed plus command log gives a known hash; native and wasm must match.
- Worst-case overflow run at dim 65,536 with every mantissa at ±2³⁰.
- Bug fixes start with a failing test (INSTRUCTIONS).
- Page: headless smoke at 390×844 and 320 px; stamp equals `version.txt`.

## 8. Roadmap

One item at a time, each with its own numbered plan and Go:

1. **Scaffold:** public repo, MIT, Makefile, `.gpr`, smoke, CI, `VERSION` 0.1, this file.
2. **`Fixed` + `Vectors` + `Messages` + CLI `import/export/stats/dot/dist`.**
3. **`Codebook`** (VQ, FSQ, k-means, fidelity) + CLI. Done in v0.3.
4. **Browser page v1** (wasm, Pages, githack) over items 2–3. Deferred (Robert, 2026-12-09); folded into item 8.
5. **`Lens` + `Probe`** (linear, SAE). Done in v0.4 (section 10).
6. **`Translate` + `Game` + `Rng`.**
7. **`Loop` + `Monitor`** (trace, convergence, ablation with controls).
8. Page over items 2–7 (includes deferred item 4); optional ai-island bridge.
9. SPARK, after Robert freezes features (D-008).

Later (noted 2026-11-27, no build yet): per-block exponents inside a vector.

## 9. Decided 2026-11-27 (Robert)

1. Huge activations: a per-vector power-of-two exponent (section 4). Robert: "Better code is more complex but doesnt fail when rare huge activation."
2. Page timing: item 4, as in the roadmap.
3. Input formats: `.bin` and `.npy` first, safetensors later; bf16 `.npy` as `<u2`/`|V2` with `--dtype bf16`; f64 `.npy` accepted.
4. Rounding: half to even after every shift.
5. FSQ out of range: snap to the end level and count it; `--strict` makes it an error (close to the paper).
6. The seeded k-means trainer is part of item 3.

Items 1–3 got Robert's Go on 2026-11-27.

## 10. Item 5: lens and probes (v0.4, Go 2026-12-09)

Robert asked for best judgment ("I trust you will build something with benefit to future machine-born"). Choices made:

- **Logit lens.** `lens` scores every row of an unembedding matrix (`.npy`/`.bin`, bf16/f16/f32/f64, up to 262,144 rows) against selected steps of a message. It streams the file in 16 MiB blocks; each row is imported with its own exponent and scored for all steps in one pass, so the file is read once. Optional `--gain` (final RMSNorm weight; `--gain-plus-one` for Gemma's `1 + g`) is applied with `Mul_Pack`. Dividing by the RMS does not change the ranking, so it only scales the printed values (Long_Float at the CLI edge). LayerNorm with a bias comes later. `--target` ids give the exact rank of the expected token; `--vocab` adds token text.
- **Tuned Lens translator: load only.** `h' = A·h + h + b` (the Tuned Lens residual form) from a trained `A` and `b`; training needs a model and stays outside. Square, D ≤ 8,192 in the default build.
- **Probes.** Two seeded integer trainers: class mean (difference of means; bias `−½‖μ‖²`) and a one-vs-rest hinge SVM (bias as an extra feature, weight decay as a fixed factor `1 − 2^−shift`, Fisher–Yates order per epoch). Logistic regression later (needs `exp`). Reports always show the test split, the majority baseline and shuffled-label controls (Hewitt and Liang): selectivity = accuracy − control mean. A probe shows what is decodable, not what the model uses; ablation is item 7.
- **SAE encode.** `ReLU (W_enc (x − b_dec) + b_enc)`, active count and top-k features; `--transpose` reads SAELens-style `W_enc` (d × F). Training stays outside.
- **Files.** `.nlmx` holds one matrix (translator, probe or SAE) with its biases, class names and CRC-32; lists are small text files with version headers ([FORMAT.md](FORMAT.md)).
- **Speed** (8-core Xeon box, `-O1 -gnata`, 128,256 × 4,096 bf16): 22 s for one step, 54 s for 8, 5 min 4 s for 64 (about 18 s to import the matrix plus 4.6 s per step). Robert's laptop will differ.
