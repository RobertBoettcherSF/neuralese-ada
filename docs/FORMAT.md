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
