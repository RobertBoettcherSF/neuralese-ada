# NLSE message format, version 1

Written by an AI assistant (Grok Bot) for Robert Boettcher. The format is defined by `src/neuralese-messages.ads`; this file describes it for other tools.

An `.nlse` file holds one latent message: a sequence of **steps**, each one vector of `dim` values with its own exponent (block floating point, see [DESIGN.md](DESIGN.md), section 4). All integers are little-endian.

| Offset | Size | Field | Rule |
| --- | --- | --- | --- |
| 0 | 4 | magic | ASCII `NLSE` |
| 4 | 2 | format version | u16, `1` |
| 6 | 2 | flags | u16, must be `0` (reserved) |
| 8 | 16 | model tag | free text, NUL padded (for example a model name) |
| 24 | 4 | layer | u32, `0` when unknown |
| 28 | 4 | dim | u32, 1 .. 65,536 |
| 32 | 4 | steps | u32, 1 .. 4,096 |
| 36 | 2 + 4 × dim, per step | step | exponent `E` (i16, −160 .. 160), then `dim` mantissas (i32, −2³⁰ .. 2³⁰) |
| end − 4 | 4 | CRC-32 | IEEE 802.3 (zlib `crc32`) of every byte before it |

Total size: `36 + steps × (2 + 4 × dim) + 4` bytes.

**Value of an element:** `mantissa × 2^(E − 16)`, exactly.

**Reading rules** (`Read_Header`, then `Decode`). Each failure has its own code and position, and nothing is repaired or clamped:

1. `BAD_MAGIC`, `BAD_VERSION`, `BAD_FLAGS`: header fields.
2. `BAD_SIZE`: dim or steps out of range.
3. `BAD_LENGTH`: the file length is not the total size above.
4. `BAD_CHECKSUM`: CRC-32 mismatch (checked before any value is used).
5. `BAD_EXPONENT` (step number) and `BAD_MANTISSA` (value number): ranges.

**Example in Python** (standard library only):

```python
import struct, zlib
d = open("x.nlse", "rb").read()
assert d[:4] == b"NLSE" and zlib.crc32(d[:-4]) == struct.unpack("<I", d[-4:])[0]
layer, dim, steps = struct.unpack_from("<III", d, 24)
p = 36
for s in range(steps):
    (e,) = struct.unpack_from("<h", d, p)
    m = struct.unpack_from("<%di" % dim, d, p + 2)
    values = [x * 2.0 ** (e - 16) for x in m]
    p += 2 + 4 * dim
```

## Input files for `neuralese import`

- **`.npy`** (NumPy format 1.0, 2.0 or 3.0), little-endian, C order. `<f2` (f16), `<f4` (f32) and `<f8` (f64) are read directly. bf16 stored as `<u2`, `|V2` or `<V2` needs `--dtype bf16`. The last axis is `dim`; all leading axes together are the steps, so a `(1, seq, hidden)` dump gives `seq` steps.
- **`.bin`**: raw little-endian values with `--dtype bf16|f16|f32|f64` and `--dim N`. The file size must be a whole number of rows.

`neuralese export` writes `.npy` (bf16 as `<u2`) when the output name ends in `.npy`, otherwise raw `.bin`.

# NLCB codebook format, version 1

Defined by `src/neuralese-book_files.ads`. A codebook is `K` codes of `dim` mantissas with **one shared exponent** `E`.

| Offset | Size | Field | Rule |
| --- | --- | --- | --- |
| 0 | 4 | magic | ASCII `NLCB` |
| 4 | 2 | format version | u16, `1` |
| 6 | 2 | flags | u16, `0` |
| 8 | 16 | tag | free text, NUL padded |
| 24 | 4 | K | u32, 1 .. 65,536 |
| 28 | 4 | dim | u32, 1 .. 65,536 |
| 32 | 2 | exponent `E` | i16, −160 .. 160 |
| 34 | 2 | reserved | u16, `0` |
| 36 | 4 × K × dim | codes | i32 mantissas, code after code |
| end − 4 | 4 | CRC-32 | of every byte before it |

The CRC-32 trailer is the **codebook id**. Symbol files store it, so `decode` refuses symbols made with another codebook.

# NLSY symbol format, version 1

| Offset | Size | Field | Rule |
| --- | --- | --- | --- |
| 0 | 4 | magic | ASCII `NLSY` |
| 4 | 2 | format version | u16, `1` |
| 6 | 2 | kind | u16: `1` VQ, `2` FSQ |
| 8 | 4 | steps | u32, 1 .. 4,096 |
| 12 | 4 | dim | u32, 1 .. 65,536 |
| 16 | 4 | codebook id | u32 (VQ), `0` (FSQ) |
| 20 | 4 | K | u32 (VQ), `0` (FSQ) |
| 24 | 2 | range exponent | i16 (FSQ), `0` (VQ) |
| 26 | 2 | reserved | u16, `0` |
| 28 | 4 | range mantissa | i32 > 0 (FSQ), `0` (VQ) |
| 32 | — | VQ payload | `steps` symbols, u16 each, every one below `K` |
| 32 | — | FSQ payload | `dim` bytes holding levels − 1 (so 2 .. 256 levels), then `steps × dim` level bytes, each below its dimension's levels |
| end − 4 | 4 | CRC-32 | of every byte before it |

**FSQ rule.** With range `R = Rm × 2^(Er − 16)` and `L` levels, level `j` means `R × (2j − (L − 1)) / (L − 1)`. Encoding picks the nearest level exactly; a value on a boundary goes to the even level; a value outside [−R, R] snaps to the end level and is counted (`--strict`: error `SATURATED`). Decoding writes each level rounded half to even at the exponent of `R` normalised (mantissa above 2²⁹).

**Reading errors** add `BAD_KIND`, `BAD_RANGE` (range ≤ 0, or a level count below 2) and `BAD_SYMBOL` (symbol not below `K`, or level byte not below its level count) to the NLSE codes above.

# Codebook inputs

`neuralese codebook import` and `codebook train` read `.npy`, raw `.bin` (with `--dtype` and `--dim`) or `.nlse` files; `train` takes several files of the same `dim` (up to 65,536 rows in total). All rows go onto one shared exponent, the largest row exponent: float rows are imported once straight at that exponent, `.nlse` rows are shifted to it; both round half to even once, and the report counts values that lost low bits.

# NLMX matrix format, version 1 (item 5)

Defined by `src/neuralese-matrix_files.ads`. One matrix of `rows × cols` with optional bias vectors and class names: a Tuned Lens translator (`rows = cols`), a linear probe (one row per class, at most 256) or an SAE encoder (one row per feature). The small sections come before the rows, so a reader can stream the rows.

| Offset | Size | Field | Rule |
| --- | --- | --- | --- |
| 0 | 4 | magic | ASCII `NLMX` |
| 4 | 2 | format version | u16, `1` |
| 6 | 2 | kind | u16: `1` translator, `2` probe, `3` SAE |
| 8 | 16 | tag | free text, NUL padded (`--tag`, for example `L20`) |
| 24 | 4 | rows | u32, 1 .. 262,144 |
| 28 | 4 | cols | u32, 1 .. 65,536 |
| 32 | 2 | flags | u16: bit 0 bias, bit 1 pre-bias; other bits `0` |
| 34 | 2 | trainer | u16: `0` imported, `1` class mean, `2` hinge SVM |
| 36 | 8 | seed | u64, the trainer's seed (`0` when imported) |
| 44 | 4 | names bytes | u32, size of the names section |
| 48 | 4 | reserved | u32, `0` |
| 52 | 2 + 4 × cols | pre-bias | if flag bit 1 (SAE only): exponent i16, `cols` mantissas i32 |
| … | 2 + 4 × rows | bias | if flag bit 0: exponent i16, `rows` mantissas i32 |
| … | names bytes | names | probe only: one line per class, each ending in LF, as written in the labels or names list |
| … | rows × (2 + 4 × cols) | rows | each row: its own exponent i16, then `cols` mantissas i32 |
| end − 4 | 4 | CRC-32 | of every byte before it; also the matrix **id** shown by `stats` |

Shape rules: a translator is square, imported, without pre-bias or names; a probe has no pre-bias; an SAE has no names and is imported. Reading errors are the NLSE codes (`BAD_MAGIC`, `BAD_VERSION`, `BAD_FLAGS` at byte 32/34/48, `BAD_SIZE`, `BAD_LENGTH`, `BAD_CHECKSUM`, `BAD_EXPONENT`, `BAD_MANTISSA`) plus `BAD_KIND` (kind not 1..3). `BAD_SIZE` at byte 6 means a shape rule failed.

**Meaning.** Translator: `h' = A·h + h + b`. Probe: class `c` scores `W_c·x + b_c`; the best score wins, ties to the lowest class. SAE: feature `f` is `W_f·(x − b_dec) + b_f`, kept when above 0.

# Text lists (item 5)

Vocabularies, target ids, labels and class names are UTF-8 text files with a version line:

```
# nlvocab v1 rows=N      (one token per line, row order of the unembedding)
# nlids v1 rows=N        (one id per step, or - for none)
# nllabels v1 rows=N     (one class name per sample row)
# nlnames v1 rows=N      (one name per probe class)
```

Then exactly `N` lines, each ending in LF. A line may hold any bytes except CR and LF; write them as `\\`, `\n`, `\t`, `\r` or `\xHH`. The text is kept as written (escapes are checked, not decoded), so labels match by their written form. `neuralese vocab check V.txt` validates a vocabulary list and prints its id (CRC-32 of the file). Errors name the line: `raw CR`, `unknown escape`, `bad \x escape`, `ends in '\'`, too many or too few lines, wrong first line.

# Mismatch errors (item 5)

The CLI checks that files belong together before computing anything. Each error names both files' numbers and exits with status 1:

| Message | When |
| --- | --- |
| `kind mismatch` | an `.nlmx` of another kind (for example a probe given to `sae encode`) |
| `dim mismatch` | matrix columns, gain, translator or SAE size differ from the hidden-state dim |
| `vocab mismatch` | `--vocab` rows differ from the unembedding rows |
| `ids mismatch` | `--target` rows differ from the message steps |
| `labels mismatch` | labels rows differ from the sample rows |
| `bias mismatch`, `pre-bias mismatch` | a bias has the wrong length |
| `names mismatch` | `--names` rows differ from the probe classes |
| `not a class of this probe` | a label in `probe eval` that the probe does not know |
| `BAD_CHECKSUM` | any file whose CRC-32 does not match |
