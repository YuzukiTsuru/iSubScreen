# iSubScreen

[![ci](https://github.com/YuzukiTsuru/iSubScreen/actions/workflows/ci.yml/badge.svg)](https://github.com/YuzukiTsuru/iSubScreen/actions/workflows/ci.yml)
[![firmware](https://github.com/YuzukiTsuru/iSubScreen/actions/workflows/firmware.yml/badge.svg)](https://github.com/YuzukiTsuru/iSubScreen/actions/workflows/firmware.yml)

Use an iPhone 7 (iPhone9,3 / D101 / T8010) as a USB secondary display. The
phone boots Hoolock Linux through palera1n and PongoOS, exposes a FunctionFS
gadget `303a:2986`, and receives JPEG or RGB565 frames over bulk OUT. The
receiver writes pixels straight to `/dev/fb0`; there is no compositor and no
LVGL.

Tested with an iPhone 7, Windows 10/11 (xfz1986 v2.0 driver), and Ubuntu
(with the DRM module in this repository). Booting is tethered: every power
cycle needs the host and the palera1n -> PongoOS sequence.

## Requirements

- iPhone 7 (D101). Other D10x/A10 devices are untested.
- Linux host for booting, with a direct USB-A port (no hub).
- A data-capable Lightning cable.
- Windows 10/11 or a Linux compositor for the display side.
- Linux x86_64 for the prebuilt `pongoterm`; other architectures can build it
  from source (see below). `quickstart.sh` downloads `palera1n`, `Pongo.bin`,
  and the firmware.

Build dependencies:

```bash
sudo apt install \
  build-essential git curl tar cpio rsync bc bison flex file unzip patch \
  bzip2 xz-utils python3 perl wget libncurses-dev libssl-dev \
  device-tree-compiler \
  gcc-aarch64-linux-gnu \
  pkg-config libusb-1.0-0-dev libturbojpeg0-dev shellcheck

# only needed for make module
sudo apt install linux-headers-$(uname -r)
```

m1n1 needs Rust:

```bash
rustup target add aarch64-unknown-none-softfloat
```

## Quick start

```bash
git clone https://github.com/YuzukiTsuru/iSubScreen.git
cd iSubScreen
sudo scripts/quickstart.sh
```

`scripts/quickstart.sh`:

- downloads the latest release payload, `pongoterm`, `Pongo.bin`, and
  `SHA256SUMS`
- verifies every checksum
- downloads `palera1n` for the host architecture if it is not already present
- runs the boot flow and prompts for DFU

Download without booting (no root required):

```bash
scripts/quickstart.sh download
```

If no release exists yet, it falls back to the latest `isubscreen-firmware`
CI artifact through `gh`. To reuse already verified local files:

```bash
SKIP_DOWNLOAD=1 sudo scripts/quickstart.sh
```

Releases: <https://github.com/YuzukiTsuru/iSubScreen/releases>

Enter DFU when prompted:

1. Hold **power + volume down** for 8 seconds.
2. Release power, keep holding volume down for 5 seconds.
3. The screen must stay black.

## Build from source

```bash
make bootstrap     # Buildroot, Hoolock Linux, m1n1, pongoOS
make kernel        # Image.gz + t8010-d101.dtb
make m1n1          # m1n1.bin
make pongoterm     # pongoterm
make rootfs        # rootfs.cpio.gz
make payload       # assembled payload
make verify-payload # structural check of the payload
make host          # udisp-send
```

`make all` runs the sequence above. For receiver or S99 changes:

```bash
make receiver      # usbdisp-recv, rootfs, payload
```

The kernel build copies `kernel/config-16k`, applies `patches/linux/`, and
produces `artifacts/kernel/`. The m1n1 patch under `patches/m1n1/` keeps the
m1n1 USB console and framebuffer alive.

## Boot

```bash
sudo scripts/pongo-usbdisp.sh          # full palera1n flow
sudo scripts/pongo-usbdisp.sh send     # already in PongoOS
scripts/pongo-usbdisp.sh payload       # payload only
```

Useful `BOOTARGS`:

```bash
# display + NCM debug port (telnet 172.16.42.1)
sudo BOOTARGS='console=tty0 nokaslr fbcon=nodefer consoleblank=0 udisp=composite' \
  scripts/pongo-usbdisp.sh

# receive frames without drawing
sudo BOOTARGS='console=tty0 nokaslr fbcon=nodefer consoleblank=0 udisp=noimage' \
  scripts/pongo-usbdisp.sh

# skip the display gadget entirely; NCM debug only
sudo BOOTARGS='console=tty0 nokaslr fbcon=nodefer consoleblank=0 udisp=debug' \
  scripts/pongo-usbdisp.sh
```

## Host side

### Windows

Use the external driver:
[chuanjinpang/win10_idd_xfz1986_usb_graphic_driver_display](https://github.com/chuanjinpang/win10_idd_xfz1986_usb_graphic_driver_display).
The v2.0 INF matches `USB\VID_303A&PID_2986`. See
[host/windows/README.md](host/windows/README.md).

Use the default display-only gadget. `udisp=composite` adds NCM interfaces and
may prevent the Windows driver from binding.

### Linux

```bash
make module
sudo insmod host/linux-driver/xfz1986_udisp.ko
ls -l /dev/dri
```

The module registers a DRM card. A compositor must actually use that card;
GNOME Wayland will not switch to it automatically. See
[host/linux-driver/README.md](host/linux-driver/README.md).

### Single-frame test without a driver

```bash
sudo host/udisp-send                  # RGB565 bars, twice
sudo host/udisp-send -n 1             # once
sudo host/udisp-send empty            # bars + empty frame
sudo host/udisp-send /tmp/test750.jpg # JPEG
```

The receiver drops the first URB after ENABLE, so the default repeat count is
2. Unload the DRM module first: both it and `udisp-send` claim interface 0.

`make check` only lints scripts, compiles host tools, and syntax-checks the
receiver. Hardware behavior is tested manually with
[docs/troubleshooting.md](docs/troubleshooting.md).

## CI

- `ci.yml` runs shellcheck, the host-tool build, and the receiver syntax check.
- `firmware.yml` builds the kernel, rootfs, m1n1, pongoterm, and payload, runs
  `make verify-payload`, and uploads the payload, `pongoterm`, `Pongo.bin`, and
  `SHA256SUMS`. It runs on pushes to `main`, on `v*` tags, and through
  `workflow_dispatch` (Actions -> Run workflow). A tag also creates a GitHub
  Release with those files.
- GitHub-hosted runners cannot boot an iPhone. The firmware is built and
  structurally verified in CI; the real boot test still runs on a phone.

## Debug

In composite or `udisp=debug` mode:

- Phone: `172.16.42.1/24`
- Host: `172.16.42.2/24` (the boot script configures cdc_ncm)
- `telnet 172.16.42.1`, user `root`, empty password

On the phone:

| Path | Contents |
|---|---|
| `/tmp/usbdisp.log` | URB and frame logs, JPEG errors |
| `/tmp/badframe.bin` | failed frame header + up to 64KB payload |
| `/tmp/pstore-dmesg` | previous boot's pstore console log |

See [docs/troubleshooting.md](docs/troubleshooting.md) for the full list.

## Layout

```
.
├── br2-external/        Buildroot external tree
├── kernel/              16K-page config and upstream commit
├── patches/             Linux and m1n1 patches
├── host/                udisp-send, Linux DRM driver, Windows notes
├── release/             Pongo.bin and its license
├── scripts/             bootstrap, build, quickstart, boot, checks
├── docs/                architecture, protocol, troubleshooting
├── artifacts/           generated payload/kernel/rootfs (gitignored)
├── build/               Buildroot source and output (gitignored)
└── src/                 fetched kernel/m1n1/pongoOS (gitignored)
```

## Constraints

- A10 needs a 16K-page kernel. Userspace ELF LOAD segments must be 64K aligned;
  Buildroot uses static linking and `-Wl,-z,max-page-size=0x10000`.
- `CONFIG_USB_FUNCTIONFS` (legacy `g_ffs`) must stay off, or configfs
  `ffs.*` returns `Resource busy`.
- Frame boundaries come from USB short packets, not from `payload_total`.
- The receiver drops the first URB after ENABLE.

## License

Original code is MIT. `host/linux-driver/` is GPL-2.0, and
`patches/linux/` carries GPL-2.0 kernel patches. The kernel, m1n1, pongoOS,
Buildroot, and palera1n are fetched at build time; `release/Pongo.bin` is a
prebuilt PongoOS payload under MIT (`release/PongoOS-LICENSE.md`). See
[NOTICE.md](NOTICE.md).
