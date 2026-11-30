#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Build pongoOS's host-side pongoterm.
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
PONGO_DIR=${PONGO_DIR:-$ROOT/src/pongoOS}

printf '[pongoterm] building in %s\n' "$PONGO_DIR/scripts"
[ -d "$PONGO_DIR/scripts" ] || {
    printf '[pongoterm] error: missing pongoOS source; run scripts/bootstrap.sh first\n' >&2
    exit 1
}

make -C "$PONGO_DIR/scripts" pongoterm
mkdir -p "$ROOT/artifacts"
install -m 0755 "$PONGO_DIR/scripts/pongoterm" "$ROOT/artifacts/pongoterm"

printf '[pongoterm] wrote %s\n' "$ROOT/artifacts/pongoterm"
