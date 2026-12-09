#!/bin/sh
# Build zips/neuralese-ada-vX.Y.zip from VERSION.
# The archive extracts to neuralese-ada-vX.Y/.
set -eu

CDPATH=
ROOT=$(cd -- "$(dirname "$0")/.." && pwd)
VERSION=$(tr -d '[:space:]' < "$ROOT/VERSION")

case $VERSION in
  *[!0-9.]*|.*|*.|*..*|*.*.*|"")
    echo "VERSION must be X.Y (found $VERSION)" >&2
    exit 1
    ;;
  *.*) ;;
  *)
    echo "VERSION must be X.Y (found $VERSION)" >&2
    exit 1
    ;;
esac

if ! command -v zip >/dev/null 2>&1; then
  echo "zip is not installed. Install it with: sudo apt install zip" >&2
  exit 1
fi

NAME="neuralese-ada-v${VERSION}"
OUT="$ROOT/zips/${NAME}.zip"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/$NAME"

tar -C "$ROOT" \
  --exclude .git \
  --exclude obj \
  --exclude bin \
  --exclude zips \
  --exclude results.txt \
  --exclude __pycache__ \
  --exclude ./example \
  --exclude '*.zip' \
  -cf - . | tar -C "$STAGE/$NAME" -xf -

mkdir -p "$ROOT/zips"
rm -f "$OUT"
(
  cd "$STAGE"
  zip -r -q "$OUT" "$NAME"
)
echo "$OUT"
