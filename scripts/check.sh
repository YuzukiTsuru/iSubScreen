#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Lightweight checks that do not need a device or a cross toolchain.
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
CC=${CC:-cc}
status=0

warn() { printf '[check] warning: %s\n' "$*" >&2; }
fail() { printf '[check] error: %s\n' "$*" >&2; status=1; }

if command -v shellcheck >/dev/null 2>&1; then
    if ! shellcheck -x -S warning \
        "$ROOT"/scripts/*.sh \
        "$ROOT"/br2-external/board/iphone7/rootfs/etc/init.d/S99usbdisp \
        "$ROOT"/br2-external/board/iphone7/rootfs/usr/local/bin/usbdisp-debug; then
        fail "shellcheck"
    fi
else
    warn "shellcheck not installed; skipping shell lint"
fi

for f in "$ROOT"/scripts/*.sh; do
    bash -n "$f" || fail "bash -n $f"
done
sh -n "$ROOT/br2-external/board/iphone7/rootfs/etc/init.d/S99usbdisp" ||
    fail "sh -n S99usbdisp"
sh -n "$ROOT/br2-external/board/iphone7/rootfs/usr/local/bin/usbdisp-debug" ||
    fail "sh -n usbdisp-debug"

if pkg-config --exists libusb-1.0; then
    make -C "$ROOT/host" check || fail "host sender"
else
    warn "libusb-1.0 development files not found; skipping udisp-send check"
fi

if pkg-config --exists libturbojpeg; then
    # shellcheck disable=SC2046
    "$CC" -std=gnu11 -Wall -Wextra -Werror -fsyntax-only \
        $(pkg-config --cflags libturbojpeg) \
        "$ROOT/br2-external/package/usbdisp/src/usbdisp-recv.c" ||
        fail "usbdisp-recv.c"
else
    warn "libturbojpeg development files not found; skipping receiver check"
fi

if [ "$status" -ne 0 ]; then
    printf '[check] failed\n' >&2
    exit 1
fi
printf '[check] ok\n'
