#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Rebuild usbdisp-recv, refresh rootfs.cpio.gz, and re-assemble the payload.
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=../deps.lock
source "$ROOT/deps.lock"

BR2_DIR="$ROOT/build/buildroot-$BUILDROOT_VERSION"
EXT="$ROOT/br2-external"
OUT="$ROOT/build/output"
DL="$ROOT/downloads/buildroot"
JOBS=${JOBS:-$(nproc)}

log() { printf '[receiver] %s\n' "$*"; }
die() { printf '[receiver] error: %s\n' "$*" >&2; exit 1; }

[ -d "$BR2_DIR" ] || die "missing $BR2_DIR; run scripts/bootstrap.sh first"

log "rebuilding usbdisp-recv"
make -C "$BR2_DIR" BR2_EXTERNAL="$EXT" O="$OUT" BR2_DL_DIR="$DL" usbdisp-rebuild

log "regenerating rootfs.cpio.gz"
make -C "$BR2_DIR" BR2_EXTERNAL="$EXT" O="$OUT" BR2_DL_DIR="$DL" -j"$JOBS"

"$ROOT/scripts/build-payload.sh"
