#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Download the latest iSubScreen release and boot the phone.
#
#   sudo scripts/quickstart.sh          # download, verify, and boot
#   sudo scripts/quickstart.sh send     # download, verify, phone already in PongoOS
#   scripts/quickstart.sh download      # download and verify only
#
# Environment:
#   REPO             GitHub repository (default: YuzukiTsuru/iSubScreen)
#   ARTIFACTS_DIR    output directory (default: <repo>/artifacts)
#   PALERA1N         existing palera1n path; otherwise use artifacts/ or download
#   PONGO_BIN        existing Pongo.bin path; otherwise use the release asset
#   PONGOTERM        existing pongoterm path; otherwise use the release asset
#   SKIP_DOWNLOAD    set to 1 to use already verified local files
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
ART=${ARTIFACTS_DIR:-$ROOT/artifacts}
REPO=${REPO:-YuzukiTsuru/iSubScreen}
BASE=${RELEASE_BASE:-https://github.com/$REPO/releases/latest/download}
PALERA1N_VERSION=${PALERA1N_VERSION:-v2.4}
MODE=${1:-boot}

log() { printf '\n[quickstart] %s\n' "$*"; }
die() { printf '[quickstart] error: %s\n' "$*" >&2; exit 1; }

usage() {
    cat <<'EOF'
Usage: sudo scripts/quickstart.sh [boot|send|download]

  boot      download the latest release, verify it, and boot the phone
  send      same, but the phone is already in PongoOS
  download  download and verify only; does not need root

Environment:
  REPO            GitHub repository (default: YuzukiTsuru/iSubScreen)
  ARTIFACTS_DIR   output directory (default: <repo>/artifacts)
  PALERA1N        existing palera1n path
  PALERA1N_VERSION  palera1n release to download (default: v2.4)
  PONGO_BIN       existing Pongo.bin path
  PONGOTERM       existing pongoterm path
  SKIP_DOWNLOAD   set to 1 to skip the download and use local files
EOF
}

case "$MODE" in
    -h|--help|help)
        usage
        exit 0
        ;;
    boot|send|download)
        ;;
    *)
        usage >&2
        die "unknown mode: $MODE"
        ;;
esac

need_cmd() {
    command -v "$1" >/dev/null 2>&1 || die "missing command: $1"
}

download_file() {
    local url=$1 out=$2
    log "downloading $(basename "$out")"
    if ! curl -fL --retry 3 --connect-timeout 15 --progress-bar \
        -o "$out.part" "$url"; then
        rm -f "$out.part"
        die "download failed: $url"
    fi
    mv "$out.part" "$out"
}

verify_local() {
    [ -s "$ART/SHA256SUMS" ] || return 1
    (
        cd "$ART" || exit 1
        sha256sum -c SHA256SUMS
    ) >/dev/null 2>&1
}

release_available() {
    curl -fsIL --connect-timeout 10 "$BASE/SHA256SUMS" >/dev/null 2>&1
}

download_release() {
    if [ "${SKIP_DOWNLOAD:-0}" = 1 ]; then
        verify_local || die "local firmware does not match SHA256SUMS"
        chmod +x "$ART/pongoterm"
        log "using verified local firmware"
        return
    fi

    mkdir -p "$ART"
    if release_available; then
        download_file "$BASE/SHA256SUMS" "$ART/SHA256SUMS"
        for f in m1n1-linux-buildroot-pongo.bin pongoterm Pongo.bin; do
            download_file "$BASE/$f" "$ART/$f"
        done
    elif command -v gh >/dev/null 2>&1; then
        log "release unavailable; downloading the latest CI artifact"
        gh run download --repo "$REPO" --name isubscreen-firmware --dir "$ART"
    else
        die "no release asset and no GitHub CLI; build from source or download manually"
    fi

    verify_local || die "downloaded firmware does not match SHA256SUMS"
    chmod +x "$ART/pongoterm"
    log "firmware verified"
}

download_palera1n() {
    local arch asset
    if [ -n "${PALERA1N:-}" ]; then
        [ -x "$PALERA1N" ] || die "PALERA1N is not executable: $PALERA1N"
        return
    fi
    if [ -x "$ART/palera1n" ]; then
        PALERA1N="$ART/palera1n"
        return
    fi
    if command -v palera1n >/dev/null 2>&1; then
        PALERA1N=$(command -v palera1n)
        return
    fi

    arch=$(uname -m)
    case "$arch" in
    x86_64|amd64) asset=palera1n-linux-x86_64 ;;
    aarch64|arm64) asset=palera1n-linux-arm64 ;;
    armv7l|armhf) asset=palera1n-linux-armel ;;
    *) die "unsupported architecture for palera1n: $arch" ;;
    esac

    log "downloading palera1n $PALERA1N_VERSION ($asset)"
    download_file "https://github.com/palera1n/palera1n/releases/download/$PALERA1N_VERSION/$asset" "$ART/palera1n"
    chmod +x "$ART/palera1n"
    PALERA1N="$ART/palera1n"
}

need_root() {
    [ "$(id -u)" -eq 0 ] || die "root required for $MODE: sudo $0 $MODE"
}

need_cmd curl
need_cmd sha256sum
need_cmd uname

if [ "$MODE" != download ]; then
    need_root
fi

mkdir -p "$ART"
download_release
if [ "$MODE" != download ]; then
    download_palera1n
fi

if [ "$MODE" != download ] && [ -z "${PONGOTERM:-}" ] &&
   [ "$(uname -m)" != "x86_64" ]; then
    die "the release pongoterm is x86_64; build it with 'make bootstrap && make pongoterm' and set PONGOTERM"
fi

PONGO_BIN=${PONGO_BIN:-$ART/Pongo.bin}
PONGOTERM=${PONGOTERM:-$ART/pongoterm}
PAYLOAD=${PAYLOAD:-$ART/m1n1-linux-buildroot-pongo.bin}

[ -s "$PONGO_BIN" ] || die "Pongo.bin not found: $PONGO_BIN"
[ -x "$PONGOTERM" ] || die "pongoterm is not executable: $PONGOTERM"
[ -s "$PAYLOAD" ] || die "payload not found: $PAYLOAD"

export PALERA1N PONGO_BIN PONGOTERM PAYLOAD REBUILD_PAYLOAD=0

if [ "$MODE" = download ]; then
    log "firmware is in $ART"
    ls -l "$PAYLOAD" "$PONGOTERM" "$PONGO_BIN"
    exit 0
fi

exec "$ROOT/scripts/pongo-usbdisp.sh" "$MODE"
