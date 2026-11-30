# Local zip

Build notes moved from the README.

Build the local zip (needs `zip`). It writes `zips/neuralese-ada-v0.3.zip` while `VERSION` is `0.3`, and the zip extracts to `neuralese-ada-v0.3/`:

```
make zip
```

## Local zip

Unpack the zip, then run one command per step:

```
cd neuralese-ada-v0.3
```

```
make test
```

Upload the `results.txt` that this writes. It starts with `name`, `version`, `command`, `gnat` and `libgnat: static`, then one line per smoke group and `smoke: PASS`, the two CLI checks, the `ref.py` lines, and ends with `summary: PASS`.
