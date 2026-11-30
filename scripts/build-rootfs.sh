#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Build the Buildroot initramfs from br2-external/.
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=../deps.lock
source "$ROOT/deps.lock"

BR2_DIR="$ROOT/build/buildroot-$BUILDROOT_VERSION"
EXT="$ROOT/br2-external"
OUT="$ROOT/build/output"
DL="$ROOT/downloads/buildroot"
JOBS=${JOBS:-$(nproc)}

log() { printf '[rootfs] %s\n' "$*"; }
die() { printf '[rootfs] error: %s\n' "$*" >&2; exit 1; }

[ -d "$BR2_DIR" ] || die "missing $BR2_DIR; run scripts/bootstrap.sh first"
[ -d "$EXT" ] || die "missing external tree: $EXT"

mkdir -p "$OUT" "$DL"

log "defconfig: iphone7_udisp"
make -C "$BR2_DIR" BR2_EXTERNAL="$EXT" O="$OUT" BR2_DL_DIR="$DL" iphone7_udisp_defconfig

log "building rootfs with $JOBS jobs"
make -C "$BR2_DIR" BR2_EXTERNAL="$EXT" O="$OUT" BR2_DL_DIR="$DL" -j"$JOBS"

[ -s "$OUT/images/rootfs.cpio.gz" ] || die "rootfs.cpio.gz was not produced"

mkdir -p "$ROOT/artifacts/rootfs"
install -m 0644 "$OUT/images/rootfs.cpio.gz" "$ROOT/artifacts/rootfs/rootfs.cpio.gz"

log "wrote $ROOT/artifacts/rootfs/rootfs.cpio.gz"
sha256sum "$ROOT/artifacts/rootfs/rootfs.cpio.gz"
