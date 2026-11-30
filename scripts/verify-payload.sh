#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Verify the assembled firmware payload without a device.
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
PAYLOAD=${1:-$ROOT/artifacts/m1n1-linux-buildroot-pongo.bin}

die() { printf 'error: %s\n' "$*" >&2; exit 1; }

[ -s "$PAYLOAD" ] || die "missing payload: $PAYLOAD"
size=$(stat -c %s "$PAYLOAD")
[ "$size" -ge 1048576 ] || die "payload is too small: $size bytes"

grep -a -q 'chosen.bootargs=console=tty0' "$PAYLOAD" ||
    die "payload has no chosen.bootargs line"

python3 - "$PAYLOAD" <<'PY'
import sys

path = sys.argv[1]
with open(path, "rb") as f:
    data = f.read()

bootargs = b"chosen.bootargs=console=tty0"
offset = data.find(bootargs)
if offset < 0:
    raise SystemExit("bootargs line not found")

gzip_offset = data.find(b"\x1f\x8b\x08", offset)
if gzip_offset < 0:
    raise SystemExit("no gzip stream after bootargs")

if len(data) < 1048576:
    raise SystemExit("payload is too small")

print(f"payload: {len(data)} bytes, bootargs at {offset}, gzip at {gzip_offset}")
PY

sha256sum "$PAYLOAD"
echo "payload verification passed"
