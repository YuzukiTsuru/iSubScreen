#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Optional: blacklist apple_mfi_fastcharge so palera1n can claim the phone.
# This changes the host's /etc/modprobe.d. Run it deliberately, not from CI.
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "root required: sudo $0" >&2
    exit 1
fi

BLACKLIST=/etc/modprobe.d/blacklist-apple-mfi-fastcharge.conf

cat > "$BLACKLIST" <<'EOF'
blacklist apple_mfi_fastcharge
install apple_mfi_fastcharge /bin/true
EOF
echo "wrote $BLACKLIST"

if [ -d /sys/bus/usb/drivers/apple-mfi-fastcharge ]; then
    for d in /sys/bus/usb/drivers/apple-mfi-fastcharge/*; do
        [ -e "$d" ] || continue
        basename "$d" > /sys/bus/usb/drivers/apple-mfi-fastcharge/unbind 2>/dev/null || true
    done
fi

if command -v modprobe >/dev/null 2>&1; then
    modprobe -r apple_mfi_fastcharge 2>/dev/null || true
fi

if command -v lsmod >/dev/null 2>&1 && lsmod | grep -q '^apple_mfi_fastcharge'; then
    echo "apple_mfi_fastcharge is still in use. Unplug the phone and run this script again." >&2
    exit 1
fi

echo "apple_mfi_fastcharge unloaded and blocked from auto-loading"
