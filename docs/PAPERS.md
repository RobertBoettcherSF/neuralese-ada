# neuralese-ada — papers

Written by an AI assistant (Grok Bot) for Robert Boettcher. Moved here from [DESIGN.md](DESIGN.md) section 2 in v0.4 (D-021 size cap). Ids checked against the arXiv API (2026-11-27; 1909.03368 and 2310.06824 on 2026-12-09). Summaries are paraphrases, not quotations. Priority: **A** first items, **B** later, **C** background.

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
| [2511.20639](https://arxiv.org/abs/2511.20639) | LatentMAS: latent collaboration (Zou) | 2025 | Agents share hidden states instead of text: `Messages` headers carry model id, layer, dim | B |
| [1610.01644](https://arxiv.org/abs/1610.01644) | Linear classifier probes (Alain, Bengio) | 2016 | Integer linear probe on a vector: `Probe` | A |
| [2303.08112](https://arxiv.org/abs/2303.08112) | Tuned Lens (Belrose) | 2023 | Hidden state to top-k vocabulary ids, optional affine translator: `Lens` | A |
| [1909.03368](https://arxiv.org/abs/1909.03368) | Designing and interpreting probes with control tasks (Hewitt, Liang) | 2019 | A probe must beat a control with shuffled labels; report selectivity: `probe train --controls` | A |
| [2310.06824](https://arxiv.org/abs/2310.06824) | The geometry of truth (Marks, Tegmark) | 2023 | Difference-of-means ("mass-mean") probes are simple and often generalise: `probe train --kind mean` | A |
| [2309.08600](https://arxiv.org/abs/2309.08600) | Sparse autoencoder features (Cunningham) | 2023 | Encode a vector into sparse features (ReLU of an affine map, top-k): `Probe.SAE` | B |
| [2404.15758](https://arxiv.org/abs/2404.15758) | Let's think dot by dot (Pfau) | 2024 | Hidden computation in filler tokens: `Monitor` must not trust visible text alone | B |
| [2604.04902](https://arxiv.org/abs/2604.04902) | Are latent reasoning models easily interpretable? (Dilgren) | 2026 | Latent steps often decode to the expected trace: `Lens` + `Monitor` | A |
| [2606.12689](https://arxiv.org/abs/2606.12689) | Observable patterns are not explanations (Aswal) | 2026 | Decodability is not causation; use ablation with controls: `Monitor.Ablate` | A |
| [2507.11473](https://arxiv.org/abs/2507.11473) | CoT monitorability (Korbak et al.) | 2025 | Monitoring is fragile once reasoning leaves text: why `Monitor` exists | B |
| [2507.06203](https://arxiv.org/abs/2507.06203) | Survey on latent reasoning (Zhu) | 2025 | Loop taxonomy | C |

Overlap: arxiv-ada's BitNet, KIVI and interval-bound candidates are not duplicated here. ai-island could later let agents talk through `Messages`.
