# Third-party components

This repository contains original code under the MIT license (see `LICENSE`),
plus one vendored Linux kernel module under GPL-2.0.

## Vendored

| Path | Component | License | Source |
|---|---|---|---|
| `host/linux-driver/` | xfz1986 USB display DRM driver | GPL-2.0 (`host/linux-driver/LICENSE`) | https://github.com/chuanjinpang/win10_idd_xfz1986_usb_graphic_driver_display |
| `release/Pongo.bin` | PongoOS 2.6.3 payload | MIT (`release/PongoOS-LICENSE.md`) | https://github.com/checkra1n/pongoOS |

`host/linux-driver/` is a Linux port of the vendor driver. The working tree
contains small compatibility changes for Linux 7.0 (`dma_buf_map` to
`iosys_map`, removal of `drm_fbdev_generic_setup`, probe checks). Those
changes are covered by the same GPL-2.0 license.

`patches/linux/` contains patches against the Hoolock kernel and is
GPL-2.0. `patches/m1n1/` contains patches against m1n1 and is MIT.

## Fetched at build time, not redistributed

These are cloned or downloaded by `scripts/bootstrap.sh`; they stay under
`src/` or `build/`, which are gitignored.

| Component | License | Source |
|---|---|---|
| Hoolock Linux kernel | GPL-2.0 | https://github.com/HoolockLinux/linux |
| Hoolock m1n1 | MIT | https://github.com/HoolockLinux/m1n1 |
| pongoOS | MIT | https://github.com/checkra1n/pongoOS |
| Buildroot | GPL-2.0 | https://buildroot.org |
| palera1n | see upstream | https://github.com/palera1n/palera1n |

## Linked or installed separately

- libjpeg-turbo (IJG/BSD-3-Clause) — device-side JPEG decoder.
- libusb (LGPL-2.1) — host test sender.
- xfz1986 Windows driver and signed installer — distributed by the upstream
  repository, not included here.
