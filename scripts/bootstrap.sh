#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Fetch the pinned Buildroot, kernel, m1n1 and pongoOS sources.
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=../deps.lock
source "$ROOT/deps.lock"

log() { printf '[bootstrap] %s\n' "$*"; }
die() { printf '[bootstrap] error: %s\n' "$*" >&2; exit 1; }
need_cmd() { command -v "$1" >/dev/null 2>&1 || die "missing command: $1"; }

need_cmd git
need_cmd make
need_cmd gcc
need_cmd tar
need_cmd curl
if [ -n "$BUILDROOT_SHA256" ]; then
    need_cmd sha256sum
fi

mkdir -p "$ROOT/build" "$ROOT/src" "$ROOT/downloads" "$ROOT/artifacts"

fetch_git() {
    local name=$1 url=$2 commit=$3 dir=$4
    local head

    if [ -d "$dir/.git" ]; then
        head=$(git -C "$dir" rev-parse HEAD 2>/dev/null || true)
        if [ "$head" = "$commit" ]; then
            log "$name already at ${commit:0:12}"
            return
        fi
        if ! git -C "$dir" diff --quiet; then
            die "$dir has tracked modifications; commit or discard them before switching"
        fi
        log "$name: fetching ${commit:0:12}"
        if ! git -C "$dir" fetch --depth 1 origin "$commit"; then
            git -C "$dir" fetch origin
        fi
        git -C "$dir" checkout --detach "$commit"
        return
    fi

    [ ! -e "$dir" ] || die "$dir exists but is not a git repository"
    log "$name: cloning $url"
    git init -q -b main "$dir"
    git -C "$dir" remote add origin "$url"
    if ! git -C "$dir" fetch --depth 1 origin "$commit"; then
        git -C "$dir" fetch origin
    fi
    git -C "$dir" checkout --detach "$commit"
}

buildroot_fetch() {
    local dir="$ROOT/build/buildroot-$BUILDROOT_VERSION"
    local tarball="$ROOT/downloads/buildroot-$BUILDROOT_VERSION.tar.gz"
    local tmp

    if [ -d "$dir" ]; then
        log "buildroot already extracted"
        return
    fi
    if [ ! -s "$tarball" ]; then
        tmp="$tarball.part"
        log "downloading buildroot $BUILDROOT_VERSION"
        curl -fL --retry 3 --connect-timeout 15 -o "$tmp" "$BUILDROOT_URL"
        mv "$tmp" "$tarball"
    fi
    if [ -n "$BUILDROOT_SHA256" ]; then
        printf '%s  %s\n' "$BUILDROOT_SHA256" "$tarball" | sha256sum -c -
    fi
    log "extracting buildroot"
    tar -C "$ROOT/build" -xf "$tarball"
    [ -d "$dir" ] || die "unexpected buildroot tarball layout"
}

buildroot_fetch
fetch_git linux "$LINUX_REPO" "$LINUX_COMMIT" "$ROOT/src/linux"
fetch_git m1n1 "$M1N1_REPO" "$M1N1_COMMIT" "$ROOT/src/m1n1"
fetch_git pongoOS "$PONGOOS_REPO" "$PONGOOS_COMMIT" "$ROOT/src/pongoOS"

if [ ! -x "$ROOT/src/pongoOS/scripts/pongoterm" ]; then
    if command -v pkg-config >/dev/null 2>&1 && pkg-config --exists libusb-1.0; then
        log "building pongoterm"
        make -C "$ROOT/src/pongoOS/scripts" pongoterm
    else
        log "warning: libusb-1.0 development files not found; pongoterm not built"
    fi
fi

if ! command -v palera1n >/dev/null 2>&1 && [ ! -x "$ROOT/artifacts/palera1n" ]; then
    log "warning: palera1n not found; install it or put it in artifacts/"
    log "         $PALERA1N_URL"
fi
if [ ! -f "$ROOT/artifacts/Pongo.bin" ]; then
    log "warning: artifacts/Pongo.bin not found; put the PongoOS payload there"
fi

cat <<EOF

Sources are ready.

  make kernel     # build Image.gz and t8010-d101.dtb
  make rootfs     # build rootfs.cpio.gz with Buildroot
  make m1n1       # build m1n1.bin (needs Rust)
  make payload    # assemble the boot payload
  make host       # build udisp-send

If you already have a release payload, skip the build steps and run:
  REBUILD_PAYLOAD=0 sudo scripts/pongo-usbdisp.sh
EOF
