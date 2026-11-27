#!/bin/sh
# Runs the smoke binary, the CLI checks and tests/ref.py (exact Python
# cross-check), checks the static runtime, and writes results.txt in the directory this script was started from.
set -eu
OUT_DIR=$(pwd)
cd "$(dirname "$0")/.."
BIN=./bin/neuralese
SMOKE=./obj/tests/smoke
DRIVER=${ADA_DRIVER:-gcc}
VERSION=$(tr -d '[:space:]' < VERSION)
RESULTS="$OUT_DIR/results.txt"

fail() {
  echo "summary: FAIL ($1)" >> "$RESULTS"
  echo "FAIL: $1" >&2
  exit 1
}

{
  echo "name: neuralese-ada"
  echo "version: v$VERSION"
  echo "command: make test"
  echo "gnat: $("$DRIVER" --version 2>/dev/null | head -1)"
} > "$RESULTS"

[ -x "$BIN" ] || fail "missing $BIN"
[ -x "$SMOKE" ] || fail "missing $SMOKE"

if ldd "$BIN" 2>/dev/null | grep -q libgnat; then
  fail "libgnat is dynamically linked"
fi
echo "libgnat: static" >> "$RESULTS"

"$SMOKE" >> "$RESULTS" 2>&1 || fail "smoke binary"

got=$("$BIN" --version)
[ "$got" = "neuralese-ada v$VERSION" ] || fail "--version printed '$got'"
echo "cli --version: PASS" >> "$RESULTS"

set +e
err=$("$BIN" --test-last-chance 2>&1 >/dev/null)
code=$?
set -e
[ "$code" -eq 2 ] || fail "last-chance exit code $code"
echo "$err" | grep -q 'neuralese_cli\.adb:[0-9]' || fail "last-chance report has no file:line: $err"
echo "cli last-chance: PASS" >> "$RESULTS"

python3 tests/ref.py "$BIN" >> "$RESULTS" 2>&1 || fail "tests/ref.py"

echo "summary: PASS" >> "$RESULTS"
cat "$RESULTS"
