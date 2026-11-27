# neuralese-ada — design

Draft 0.3, 2026-11-27. Written by an AI assistant (Grok Bot) for Robert Boettcher; not Robert's own wording. Paper summaries are paraphrases, not quotations. Items 1 and 2 have Robert's Go (2026-11-27); each later item waits for its own Go (D-010).

## 1. Purpose and audience

"Neuralese" is the dense vector language models use when they reason or talk without words: agent messages, continuous thoughts fed back as inputs, hidden states shared between models. It is rich but hard to check, translate or monitor.

neuralese-ada gives **human and machine-born coders** small, exact tools for handling such vectors: import them from real model dumps, measure them, quantise them to symbols and back, serialise them, translate them, probe them, and audit latent reasoning loops. Every tool is Plain Ada with contracts (D-014, D-001), so SPARK can later prove it without a refactor (D-008). Results are deterministic and bit-identical on every machine.

No model or weights are bundled; toy agents and stand-ins are labelled as not real models (PRACTICES).

Repo: `RobertBoettcherSF/neuralese-ada`, public, MIT. Delivery: a terminal tool plus a browser page on GitHub Pages, tested through a commit-pinned githack link (INSTRUCTIONS, Delivery).

## 2. Paper survey

Ids checked against the arXiv API, 2026-11-27. Priority: **A** first items, **B** later, **C** background.

| arXiv | Title (short) | Year | Tool it implies for us | Pri |
| --- | --- | --- | --- | --- |
| [1704.06960](https://arxiv.org/abs/1704.06960) | Translating Neuralese (Andreas, Dragan, Klein) | 2017 | Translate a message by matching the beliefs it causes in a listener, not by co-occurrence: `Translate` | A |
| [2412.06769](https://arxiv.org/abs/2412.06769) | Coconut: reasoning in a continuous latent space (Hao) | 2024 | The last hidden state is fed back as the next input: `Loop` trace and replay | A |
| [2502.05171](https://arxiv.org/abs/2502.05171) | Recurrent-depth latent reasoning (Geiping) | 2025 | A block iterated many times at test time: `Loop` with step limit and convergence check | A |
| [2502.21074](https://arxiv.org/abs/2502.21074) | CODI: CoT compressed into continuous space (Shen) | 2025 | Few continuous thoughts stand in for a text chain: `Messages` with step sequences | B |
| [2505.15778](https://arxiv.org/abs/2505.15778) | Soft Thinking (Zhang) | 2025 | A probability-weighted mix of token embeddings as one "soft token": `Vectors.Mix` | A |
| [1711.00937](https://arxiv.org/abs/1711.00937) | VQ-VAE (van den Oord) | 2017 | Nearest-code vector quantisation: `Codebook` | A |
| [2309.15505](https://arxiv.org/abs/2309.15505) | Finite Scalar Quantization (Mentzer) | 2023 | Per-dimension rounding to a few levels, no table: `Codebook.FSQ`, scales to 8192 dims | A |
| [1905.12322](https://arxiv.org/abs/1905.12322) | A study of bfloat16 (Kalamkar) | 2019 | Real dumps are bf16/f32: exact bit-level import and export: `Fixed` | A |
| [1605.06676](https://arxiv.org/abs/1605.06676) | Learning to communicate, DIAL/RIAL (Foerster) | 2016 | Learned message channel between agents: `Messages` wire format | B |
| [1605.07736](https://arxiv.org/abs/1605.07736) | CommNet (Sukhbaatar) | 2016 | Agents pool continuous messages each step: `Vectors.Mean`, `Game` | B |
| [1612.07182](https://arxiv.org/abs/1612.07182) | Multi-agent cooperation and emergent language (Lazaridou) | 2016 | Referential game, speaker and listener: `Game` | B |
| [1706.08502](https://arxiv.org/abs/1706.08502) | Language does not emerge "naturally" (Kottur) | 2017 | Emergent codes are often not compositional: a compositionality score in `Game` | B |
| [1710.06922](https://arxiv.org/abs/1710.06922) | Emergent translation in multi-agent communication (Lee) | 2017 | Translation grounded in a shared task: second test case for `Translate` | B |
| [2006.02419](https://arxiv.org/abs/2006.02419) | Emergent communication survey (Lazaridou, Baroni) | 2020 | Game metrics vocabulary | C |
| [2511.20639](https://arxiv.org/abs/2511.20639) | LatentMAS: latent collaboration (Zou) | 2025 | Agents share hidden states instead of text: `Messages` headers carry model id, layer, dim | B |
| [2510.20733](https://arxiv.org/abs/2510.20733) | Thought communication (Zheng) | 2025 | Shared vs private latent thoughts between agents: `Messages` tags, `Probe` | C |
| [1610.01644](https://arxiv.org/abs/1610.01644) | Linear classifier probes (Alain, Bengio) | 2016 | Integer linear probe on a vector: `Probe` | A |
| [2303.08112](https://arxiv.org/abs/2303.08112) | Tuned Lens (Belrose) | 2023 | Project a hidden state to top-k vocabulary ids, with an optional affine translator: `Lens` | A |
| [2309.08600](https://arxiv.org/abs/2309.08600) | Sparse autoencoder features (Cunningham) | 2023 | Encode a vector into sparse features (ReLU of an affine map, top-k): `Probe.SAE` | B |
| [2311.01460](https://arxiv.org/abs/2311.01460) | Implicit CoT via distillation (Deng) | 2023 | Reasoning moved into hidden states: `Loop` audit data | C |
| [2405.14838](https://arxiv.org/abs/2405.14838) | Internalising CoT step by step (Deng) | 2024 | Same, step by step | C |
| [2404.15758](https://arxiv.org/abs/2404.15758) | Let's think dot by dot (Pfau) | 2024 | Hidden computation in filler tokens: `Monitor` must not trust visible text alone | B |
| [2604.04902](https://arxiv.org/abs/2604.04902) | Are latent reasoning models easily interpretable? (Dilgren) | 2026 | Latent steps often decode to the expected trace via vocabulary projection: `Lens` + `Monitor` | A |
| [2606.12689](https://arxiv.org/abs/2606.12689) | Observable patterns are not explanations (Aswal) | 2026 | Decodability is not causation; use ablation with controls: `Monitor.Ablate` | A |
| [2507.11473](https://arxiv.org/abs/2507.11473) | CoT monitorability (Korbak et al.) | 2025 | Monitoring is fragile once reasoning leaves text: why `Monitor` exists | B |
| [2505.16782](https://arxiv.org/abs/2505.16782) | Survey: latent chain-of-thought (Chen) | 2025 | Naming in our docs | C |
| [2507.06203](https://arxiv.org/abs/2507.06203) | Survey on latent reasoning (Zhu) | 2025 | Loop taxonomy | C |

Overlap: arxiv-ada's BitNet, KIVI and interval-bound candidates are not duplicated here. ai-island could later let agents talk through `Messages`.

## 3. Modules

All core packages are children of `Neuralese`. Core = no I/O; the CLI and the wasm host are thin edges.

| Package | Does | Key contracts | Papers |
| --- | --- | --- | --- |
| `Scaled`, `Floats` | Block floating point: Q16.16 mantissas plus one power-of-two exponent per vector; bf16/f16/f32/f64 bit import and export | Mantissas in ±2³⁰; exponent in −160..160; NaN/Inf and target-range overflow are errors with the element index; round-half-even; every finite bf16/f16 value round-trips exactly | 1905.12322 |
| `Vectors` | `Dot`, `Sq_Distance`, `Cosine` (integer square root), `Add`, `Scale`, `Mean`, `Mix`, across different exponents | Equal lengths; results are wide (64-bit mantissa, own exponent); `Sq_Distance (V, V) = 0`; symmetric; non-negative; `Add` renormalises instead of clamping; `Mix` weights sum to one | 2505.15778, 1605.07736 |
| `Codebook` | VQ `Encode`/`Decode` (one shared codebook exponent); `FSQ` per-dimension levels; `Fidelity` | `Encode` result no farther than every code (`for all`, exact compare); ties to lowest index; `Encode (Decode (S)) = S` for distinct codes | 1711.00937, 2309.15505 |
| `Messages` | Header (magic, format version, model tag, layer, dim, steps) plus one exponent and the mantissas per step; CRC-32 ([FORMAT.md](FORMAT.md)) | `Decode (Encode (M)) = M`; bad length, exponent or CRC reported, never swallowed | 1605.06676, 2511.20639, 2502.21074 |
| `Lens` | Hidden state × vocabulary matrix → top-k ids; optional affine translator | k ≤ vocab; result sorted, scores non-increasing | 2303.08112, 2604.04902 |
| `Probe` | Linear probe; sparse-autoencoder encode, top-k features | Weight and bias ranges proved to keep sums in `Accum` | 1610.01644, 2309.08600 |
| `Translate` | Belief vectors over world states; nearest message by L1 / total variation (KL later, needs logs) | Beliefs sum to a fixed scale; result minimises distance | 1704.06960, 1710.06922 |
| `Game` | Seeded referential game, toy speaker and listener over a latent channel; accuracy and compositionality | Same seed gives same hash | 1612.07182, 1706.08502 |
| `Loop` | Iterates a step function on a state; records trace; stops at step limit or convergence | Steps ≤ limit; trace length = steps done | 2412.06769, 2502.05171 |
| `Monitor` | Decodes each loop step via `Lens`; flags drift; `Ablate` zeroes one step and measures output change | Reports every flagged step; no averaging away | 2606.12689, 2507.11473, 2404.15758 |
| `Rng` | Integer PRNG, state passed in | No globals | — |

## 4. Data types and sizes

Real hidden sizes run from 768 to 8192 and beyond, so sizes are **run-time values with large proven bounds**. Small sizes are test presets only. Rare huge activations must not make import fail (Robert, 2026-11-27).

**Numbers: block floating point, one exponent per vector.**

- A vector is a mantissa array plus one exponent `E`. Element *i* means `M(i) × 2^(E − 16)`: a Q16.16 mantissa shifted by `E`. Mantissas are 32-bit integers ranged ±2³⁰; `E` is ranged −160 .. 160. That covers every finite bf16, f16 and f32 value, from tiny to about 3.4 × 10³⁸. Plain integers, not Ada `delta` types (PRACTICES, SPARK proofs).
- **Import** picks, per vector, the smallest `E` that keeps every mantissa within ±2³⁰, so the largest element uses the top bits (about 30 bits of precision relative to the largest element). bf16, f16, f32 and f64 are decoded from their bits with integer arithmetic only, rounding half to even, so results are deterministic. NaN and Inf are errors naming the element. The report counts elements that lost low bits (`rounded`) and those that became 0 (`flushed`); nothing is hidden. bf16 `.npy` files stored as `<u2` or `|V2` need `--dtype bf16`. An option fixes one exponent for a whole file (codebooks, datasets); a value that does not fit is then an error naming the element.
- **Rounding:** every right shift rounds half to even (Robert, 2026-11-27).
- **Dot product:** the sum of `Ma(i) × Mb(i)` shifted right by 16, in a 64-bit accumulator. Each product is at most 2⁶⁰, so each shifted term is at most 2⁴⁴, and the sum of at most `Max_Dim = 65_536` terms stays at most 2⁶⁰. The result is a wide value (64-bit mantissa, exponent `Ea + Eb`). Exponents only add, so no pair of exponents can overflow it.
- **Distance across exponents:** first align both vectors to the larger exponent by shifting the smaller one's mantissas right by `|Ea − Eb|`. Shifts of 32 or more give 0. Each difference is then at most 2³¹ and its square at most 2⁶², at most 2⁴⁶ after the shift, so 65,536 terms stay at most 2⁶² < 2⁶³. Bits lost in alignment are below 2⁻³⁰ of the larger vector's largest element.
- **Add / Mean / Mix** align the same way. When any sum would leave ±2³⁰, every mantissa shifts right by one and `E` goes up by one: renormalising, never clamping. `Pre` requires `E < 160`. Reaching the top is an error, not a wrap.
- **Comparing wide values** (nearest code, top-k) is exact. With `d = E1 − E2 ≥ 0`, `M1 × 2^d > M2` exactly when `M1 > floor (M2 / 2^d)`, so nothing overflows. A codebook shares one exponent, so distances to a query share one too.
- **Export** to bf16/f16/f32 rounds half-even. A value beyond the target's range (for example above 65,504 for f16) is an error naming the element.

**Sizes and storage.** Dimension ≤ 65,536; codebook ≤ 65,536 codes (16-bit symbol); message ≤ 4,096 steps; vocabulary ≤ 262,144 rows. Arrays are unconstrained, indexed by ranged subtypes. Callers own the storage, and the core never allocates. The CLI uses static buffers sized by a build preset (`-XCAPACITY`, default 64 Mi mantissas = 256 MiB). The browser preset stays small (e.g. 1024 dims × 1024 codes). Formats: raw little-endian `.bin` and `.npy` first, safetensors later (decided 2026-11-27). Test presets: `Tiny` (8), `GPT2` (768), `Large` (4096), `Huge` (8192).

## 5. SPARK-readiness rules

From D-001, D-014 and the PRACTICES web-safe checklist, ticked in this file once code lands:

- `Pre`/`Post`, ranged subtypes and `pragma Assert` written with the code; `pragma Loop_Invariant` where cheap.
- No access types, no heap, no tasking, no exception handlers and no `Text_IO` in the core; fixed-size or caller-owned arrays only.
- Functions without side effects; RNG and buffers passed in; no hidden globals.
- No silent clamps or fallbacks: failures carry a code and an element index; overflow is avoided by renormalising, with bounds stated in `Pre`/`Post`.
- No `Elementary_Functions` or `Float'Floor` in the core (wasm pitfalls); integer square root instead.
- Proofs only after Robert freezes features (D-008); no `Annotate`/`Assume` (D-011); AdaCore level names (D-022); Robert's GNATprove 15.0 run counts.

## 6. CLI and browser page

**CLI** `neuralese` (native, static runtime, D-002; checks on, D-003): `import`, `export`, `stats`, `dot`, `dist`, `vq-train`, `encode`, `decode`, `fsq`, `lens`, `probe`, `translate`, `game`, `loop`, `monitor`, `--version`. One line per result, plain integers and hex, a JSON option, and exit code ≠ 0 on any error.

**Page** (`docs/index.html` on GitHub Pages, plus a commit-pinned githack link). It runs the same Ada core as wasm, built with `-gnatp` and checked by a native `-gnata` smoke (D-027), through an integer-only host interface (D-004). JS does only the UI and file picking (D-014). On a phone: load or generate a small vector set, see the VQ/FSQ round-trip error, top-k lens output and a game run. The page has a stamp and `version.txt` (D-005), en-GB/de/es/fr, a sound toggle, reduced motion and a Debug button (D-025), and an F9 light JSON report (D-009). It must work at 320 px and when wasm is served as `application/octet-stream`. The AdaWebPack toolchain is installed once per computer, only after Robert agrees (D-016).

## 7. Testing

- `make test` on a fresh clone: GNAT 12.3 from `/usr/bin`, `-gnat2022 -gnata -gnatwa -gnatwe` (D-012, D-015), `ldd` shows no libgnat, writes `results.txt`. CI runs the same target.
- Smoke calls every unit once with contracts on (D-027).
- Exhaustive bf16 and f16 checks: every bit pattern imports and exports exactly; NaN and Inf patterns give errors.
- Huge activations (bf16 maximum, f16 65,504, f32 3e38, f64 1e50/1e60), exponent extremes ±160, alignment gaps 30/31/32, and `Add`/`Scale` edges (smoke). `tests/ref.py` checks import, dot, distance and export bit for bit against Python's exact fractions (standard library only).
- Golden hashes: seed plus command log gives a known hash; native and wasm must match.
- Worst-case overflow run at dim 65,536 with every mantissa at ±2³⁰.
- Bug fixes start with a failing test (INSTRUCTIONS).
- Page: headless smoke at 390×844 and 320 px; stamp equals `version.txt`.

## 8. Roadmap

One item at a time, each with its own numbered plan and Go:

1. **Scaffold:** public repo, MIT, Makefile, `.gpr`, smoke, CI, `VERSION` 0.1, this file.
2. **`Fixed` + `Vectors` + `Messages` + CLI `import/export/stats/dot/dist`.**
3. **`Codebook`** (VQ, FSQ, fidelity) + CLI.
4. **Browser page v1** (wasm, Pages, githack) over items 2–3.
5. **`Lens` + `Probe`** (linear, SAE).
6. **`Translate` + `Game` + `Rng`.**
7. **`Loop` + `Monitor`** (trace, convergence, ablation with controls).
8. Page v2 over items 5–7; optional ai-island bridge.
9. SPARK, after Robert freezes features (D-008).

## 9. Decided 2026-11-27 (Robert)

1. Huge activations: a per-vector power-of-two exponent (section 4). Robert: "Better code is more complex but doesnt fail when rare huge activation."
2. Page timing: item 4, as in the roadmap.
3. Input formats: `.bin` and `.npy` first, safetensors later; bf16 `.npy` as `<u2`/`|V2` with `--dtype bf16`; f64 `.npy` accepted.
4. Rounding: half to even after every shift.

Items 1 and 2 got Robert's Go on 2026-11-27.
