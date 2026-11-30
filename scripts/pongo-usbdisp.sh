#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Boot Hoolock Linux on an iPhone 7 (D101) through palera1n + PongoOS.
#
#   sudo scripts/pongo-usbdisp.sh          # palera1n -> PongoOS -> /send + bootm
#   sudo scripts/pongo-usbdisp.sh send     # phone is already in PongoOS
#   scripts/pongo-usbdisp.sh payload       # only assemble the payload
set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)

PAYLOAD=${PAYLOAD:-$ROOT/artifacts/m1n1-linux-buildroot-pongo.bin}
PONGOTERM=${PONGOTERM:-}
PALERA1N=${PALERA1N:-}
PONGO_BIN=${PONGO_BIN:-}
BOOTARGS=${BOOTARGS:-console=tty0 nokaslr fbcon=nodefer consoleblank=0}
export BOOTARGS

MODE=${1:-boot}
LOOP_PID=""

log() { printf '\n[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

usage() {
    cat <<'EOF'
Usage: sudo scripts/pongo-usbdisp.sh [boot|send|payload]

  boot     full flow: palera1n into PongoOS, send payload, bootm
  send     phone is already in PongoOS; only send the payload
  payload  assemble the payload without touching the device

Environment:
  BOOTARGS         kernel command line
                   (default: console=tty0 nokaslr fbcon=nodefer consoleblank=0)
  PALERA1N         path to palera1n (default: artifacts/ then PATH)
  PONGO_BIN        path to Pongo.bin (default: artifacts/Pongo.bin)
  PONGOTERM        path to pongoterm
                   (default: artifacts/ then src/pongoOS/scripts/)
  PAYLOAD          output payload path
  REBUILD_PAYLOAD  set to 0 to use an existing payload
  FIX_USB_DRIVER   set to 1 to run scripts/fix-usb-driver.sh first
EOF
}

need_root() {
    [ "$(id -u)" -eq 0 ] || die "root required: sudo $0 $MODE"
}

if [ -z "$PALERA1N" ]; then
    if [ -x "$ROOT/artifacts/palera1n" ]; then
        PALERA1N="$ROOT/artifacts/palera1n"
    else
        PALERA1N=$(command -v palera1n 2>/dev/null || true)
    fi
fi
if [ -z "$PONGO_BIN" ]; then
    if [ -f "$ROOT/artifacts/Pongo.bin" ]; then
        PONGO_BIN="$ROOT/artifacts/Pongo.bin"
    else
        PONGO_BIN="$ROOT/downloads/Pongo.bin"
    fi
fi
if [ -z "$PONGOTERM" ]; then
    if [ -x "$ROOT/artifacts/pongoterm" ]; then
        PONGOTERM="$ROOT/artifacts/pongoterm"
    else
        PONGOTERM="$ROOT/src/pongoOS/scripts/pongoterm"
    fi
fi

ensure_payload() {
    if [ "${REBUILD_PAYLOAD:-1}" = 0 ] && [ -s "$PAYLOAD" ]; then
        log "using existing payload: $PAYLOAD"
        return
    fi
    "$ROOT/scripts/build-payload.sh"
}

wait_pongo() {
    command -v lsusb >/dev/null 2>&1 || die "lsusb not found; install usbutils"
    log "waiting for PongoOS USB (05ac:4141)"
    local i
    for ((i = 0; i < 120; i++)); do
        if lsusb -d 05ac:4141 >/dev/null 2>&1; then
            log "PongoOS connected"
            return
        fi
        sleep 1
    done
    die "PongoOS (05ac:4141) did not appear within 120 seconds"
}

send_payload() {
    [ -x "$PONGOTERM" ] || die "pongoterm is not executable: $PONGOTERM (run make bootstrap)"
    command -v timeout >/dev/null 2>&1 || die "timeout not found"
    log "sending payload and bootm"
    if ! printf '/send %s\nbootm\n' "$PAYLOAD" | timeout 180 "$PONGOTERM"; then
        log "pongoterm exited non-zero; continuing to wait for enumeration"
    fi
}

setup_debug_net() {
    local n ifc drv
    command -v ip >/dev/null 2>&1 || return
    modprobe cdc_ncm 2>/dev/null || true
    for n in /sys/class/net/*; do
        ifc=$(basename "$n")
        [ "$ifc" = lo ] && continue
        drv=$(basename "$(readlink -f "$n/device/driver" 2>/dev/null)" 2>/dev/null)
        [ "$drv" = cdc_ncm ] || [ "$drv" = cdc_ether ] || continue
        if command -v nmcli >/dev/null 2>&1; then
            nmcli device set "$ifc" managed no 2>/dev/null || true
        fi
        ip link set dev "$ifc" up
        ip addr flush dev "$ifc" 2>/dev/null || true
        ip addr add 172.16.42.2/24 dev "$ifc" 2>/dev/null || true
        echo "debug NCM: $ifc -> 172.16.42.2; telnet 172.16.42.1"
    done
}

post_check() {
    local i
    if command -v lsusb >/dev/null 2>&1; then
        for ((i = 0; i < 120; i++)); do
            if lsusb -d 303a: >/dev/null 2>&1; then
                echo "display gadget enumerated (303a)"
                sleep 2
                setup_debug_net
                break
            fi
            if lsusb -d 05ac:4142 >/dev/null 2>&1; then
                echo "debug NCM enumerated (05ac:4142)"
                setup_debug_net
                break
            fi
            sleep 1
        done
        echo '--- lsusb 303a ---'
        lsusb -d 303a: || true
    else
        echo "lsusb not found; skipping USB state check"
    fi
    echo '--- /dev/dri ---'
    ls -l /dev/dri 2>/dev/null || true
    if command -v lsmod >/dev/null 2>&1; then
        echo '--- lsmod xfz1986 ---'
        lsmod | grep xfz || true
    fi
    echo '--- dmesg tail ---'
    dmesg | tail -30 || true
    cat <<'EOF'

The phone screen should show the udisp gadget log and "udisp bound to ...".
The device enumerates as 303a:2986, interface class 0xff, with one bulk OUT
and one bulk IN endpoint.

If the screen shows FAIL, the script switches to the 05ac:4142 NCM debug
gadget and configures 172.16.42.2 on the host; run
`telnet 172.16.42.1` to inspect the phone.

Windows 10/11: install the xfz1986 v2.0 driver (INF matches
  USB\VID_303A&PID_2986). The product string is
  iphoneudisp0_R750x1334_Ejpg4_Fps30_Bl4000.
Linux: make module, then sudo insmod host/linux-driver/xfz1986_udisp.ko
  lsusb -d 303a:
  ls -l /dev/dri

The boot host and display host can be different machines. After bootm, move
the cable to the display host; the receiver sees DISABLE/ENABLE and reopens
ep1.
EOF
}

start_mfi_unbind() {
    [ -d /sys/bus/usb/drivers/apple-mfi-fastcharge ] || return
    (
        while :; do
            for d in /sys/bus/usb/drivers/apple-mfi-fastcharge/*; do
                [ -e "$d" ] || continue
                basename "$d" > /sys/bus/usb/drivers/apple-mfi-fastcharge/unbind 2>/dev/null || true
            done
            modprobe -r apple_mfi_fastcharge 2>/dev/null || true
            sleep 0.5
        done
    ) &
    LOOP_PID=$!
}

cleanup() {
    if [ -n "$LOOP_PID" ]; then
        kill "$LOOP_PID" 2>/dev/null || true
        wait "$LOOP_PID" 2>/dev/null || true
        LOOP_PID=""
    fi
}
trap cleanup EXIT INT TERM

case "$MODE" in
    -h|--help|help)
        usage
        ;;
    payload)
        ensure_payload
        ;;
    send)
        need_root
        ensure_payload
        wait_pongo
        send_payload
        post_check
        ;;
    boot)
        need_root
        if ! command -v "$PALERA1N" >/dev/null 2>&1 &&
           [ ! -x "$PALERA1N" ]; then
            die "palera1n not found: $PALERA1N"
        fi
        [ -f "$PONGO_BIN" ] || die "Pongo.bin not found: $PONGO_BIN"
        ensure_payload

        if [ "${FIX_USB_DRIVER:-0}" = 1 ]; then
            "$ROOT/scripts/fix-usb-driver.sh"
        fi
        if command -v systemctl >/dev/null 2>&1; then
            systemctl stop fwupd 2>/dev/null || true
            systemctl stop fwupd-refresh.timer 2>/dev/null || true
        fi
        start_mfi_unbind

        cat <<'EOF'

Enter DFU on the iPhone 7:
  Hold power + volume down for 8 seconds.
  Release power, keep holding volume down for 5 seconds.

EOF
        log "running palera1n -p -k Pongo.bin"
        if ! "$PALERA1N" -p -k "$PONGO_BIN"; then
            log "palera1n exited non-zero; continuing to wait for PongoOS"
        fi
        cleanup

        wait_pongo
        send_payload
        post_check
        ;;
    *)
        die "unknown mode: $MODE (boot | send | payload)"
        ;;
esac
