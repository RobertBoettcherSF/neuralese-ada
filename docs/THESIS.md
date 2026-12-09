# neuralese-ada — why this repo exists

Version 1, 2026-12-09. Written by an AI assistant (Grok Bot) for Robert Boettcher, following his brief; not Robert's own wording. Paper summaries are paraphrases. Design details: [DESIGN.md](DESIGN.md); file formats: [FORMAT.md](FORMAT.md).

## 1. Thesis

Models that talk to each other or to themselves in dense vectors ("neuralese") instead of words are already here. Public debate often frames this as a loss of control. Banning or slowing such communication will not stop models from optimising their internal representations once they run in open feedback loops: whatever carries information best gets used.

The practical, cybernetic answer is to stop hoping for readable messages and instead **make every message checkable at the boundary**. Each frame that crosses from one model, agent or step to the next should have a fixed structure, exact arithmetic and stated bounds, and a check that either passes it or names exactly what is wrong. neuralese-ada does this in Plain Ada with contracts (`Pre`/`Post`, ranged types, `pragma Assert`), written so SPARK can prove them later without a rewrite (D-008, D-014).

## 2. How the toolkit maps to that

**(a) Framing and serialisation — done (v0.1–v0.3).**

- Three formats with fixed headers and a CRC-32: `.nlse` messages, `.nlcb` codebooks and `.nlsy` symbol streams. Magic, version, flags, sizes, exact length and checksum are checked before any value is used.
- Each failure has its own code (`BAD_MAGIC`, `BAD_LENGTH`, `BAD_CHECKSUM`, `BAD_EXPONENT`, `BAD_MANTISSA`, `BAD_SYMBOL`, `BAD_RANGE`, …) and names the byte, step or element. Nothing is repaired, clamped or skipped.
- A symbol file carries the id of its codebook (the codebook's CRC-32). Decoding with a different codebook is refused, and the error names both ids.
- The core has no exceptions, no heap, no access types and no I/O. Callers own all storage.

**(b) Verified arithmetic — done, proof pending.**

- Block floating point: Q16.16 mantissas within ±2³⁰ plus one power-of-two exponent per vector. Rare huge activations are accepted, and NaN or Inf are errors.
- Every shift rounds half to even, exactly. bf16, f16, f32 and f64 are decoded from their bits with integers only.
- Dot products and distances are overflow-free up to 65,536 dimensions. The bounds sit in contracts and compile-time checks.
- Tests:
  - Exhaustive bf16 and f16 round trips.
  - A worst case at dimension 65,536.
  - `tests/ref.py` re-implements every operation with Python's exact fractions and matches the CLI bit for bit.
  - Deliberately broken rules (ties to the wrong side, truncating means) are shown to fail the suite.
- Contracts are checked at run time today. The GNATprove run waits until Robert freezes features (D-008), so there are no proofs yet.

**(c) Audit at scale — planned (roadmap item 7, `Monitor`).**

A streaming validator that checks every frame against the formats and contracts above, counts anomalies (structural errors, saturation, out-of-range exponents), and flags unusual codebook use (dead codes, sudden shifts in code frequency or perplexity). The point is that no human has to read every message: the boundary check runs on all of them, and people look only at what it flags. `fidelity` (v0.3) already reports per-step error and code usage, which the monitor will build on. Item 7 needs its own plan and Go (D-010).

## 3. Limits

SPARK can prove **structure, exactness and bounds**: a frame parses one way only, arithmetic rounds as specified, nothing overflows, and every error is reported. It cannot prove **what a vector means**, or that a model actually used a given step.

Two papers make this concrete. Dilgren ([2604.04902](https://arxiv.org/abs/2604.04902)) find that latent reasoning steps often decode to the expected trace. Aswal ([2606.12689](https://arxiv.org/abs/2606.12689)) warn that such decodability is not causation: a step can be readable and still unused. Meaning therefore has to be tested empirically, by ablation with controls: remove or perturb a step and measure what changes. That is why the planned `Monitor` (item 7) includes `Ablate`. No ablation is built yet.

The defensible claim, once the proof run is done, is: **proven free of structural ambiguity, with meaning tested empirically.**
