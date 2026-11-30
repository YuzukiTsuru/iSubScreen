#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Build m1n1 with the local "keep the USB console alive" patch.
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=../deps.lock
source "$ROOT/deps.lock"
M1N1_DIR=${M1N1_DIR:-$ROOT/src/m1n1}
JOBS=${JOBS:-$(nproc)}
OUT=${OUT:-$ROOT/artifacts/m1n1/m1n1.bin}

log() { printf '[m1n1] %s\n' "$*"; }
die() { printf '[m1n1] error: %s\n' "$*" >&2; exit 1; }

[ -d "$M1N1_DIR/.git" ] || die "missing $M1N1_DIR; run scripts/bootstrap.sh first"

actual=$(git -C "$M1N1_DIR" rev-parse HEAD)
if [ "$actual" != "$M1N1_COMMIT" ]; then
    log "warning: m1n1 HEAD is $actual, expected $M1N1_COMMIT"
fi

command -v cargo >/dev/null 2>&1 || die "cargo not found; install Rust"
command -v aarch64-linux-gnu-gcc >/dev/null 2>&1 ||
    die "aarch64-linux-gnu-gcc not found"

if command -v rustup >/dev/null 2>&1 &&
   ! rustup target list --installed | grep -qx aarch64-unknown-none-softfloat; then
    die "run: rustup target add aarch64-unknown-none-softfloat"
fi

for p in "$ROOT"/patches/m1n1/*.patch; do
    [ -e "$p" ] || continue
    if git -C "$M1N1_DIR" apply --reverse --check "$p" 2>/dev/null; then
        log "already applied: $(basename "$p")"
    elif git -C "$M1N1_DIR" apply --check "$p"; then
        git -C "$M1N1_DIR" apply "$p"
        log "applied: $(basename "$p")"
    else
        die "patch does not apply: $p"
    fi
done

log "building m1n1"
make -C "$M1N1_DIR" -j"$JOBS"

[ -s "$M1N1_DIR/build/m1n1.bin" ] || die "build/m1n1.bin was not produced"
mkdir -p "$(dirname "$OUT")"
install -m 0644 "$M1N1_DIR/build/m1n1.bin" "$OUT"

log "wrote $OUT"
sha256sum "$OUT"
