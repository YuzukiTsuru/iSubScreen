# xfz1986 USB display DRM driver

Linux host driver for the `303a:2986` display gadget. It is a vendored copy of
the Linux port from
[chuanjinpang/win10_idd_xfz1986_usb_graphic_driver_display](https://github.com/chuanjinpang/win10_idd_xfz1986_usb_graphic_driver_display)
(commit `c2de0f5`), licensed GPL-2.0. See `LICENSE`.

The working tree carries small compatibility changes for Linux 7.0:

- `dma_buf_map` / `dma_buf_map_clear` replaced by `iosys_map` / `iosys_map_clear`.
- `drm_fbdev_generic_setup()` removed; the driver waits for a compositor.
- Probe checks for the vendor-specific interface and a non-NULL product string.
- USB ID table matches `303a:2986` (and the older `303a:1986`).

The module registers a DRM card. It does not display anything by itself:
Xorg, wlroots, GNOME/KDE, or another compositor must open the card and commit
frames. GNOME Wayland will usually stay on the internal GPU unless the second
card is configured explicitly.

## Build and load

Install the headers for the running kernel first:

```bash
sudo apt install linux-headers-$(uname -r)
```

```bash
make -C host/linux-driver
sudo insmod host/linux-driver/xfz1986_udisp.ko
dmesg | tail
ls -l /dev/dri
```

Rebuild after a kernel update; the module is built against
`/lib/modules/$(uname -r)/build`.

Unload before running `host/udisp-send`; both claim interface 0:

```bash
sudo rmmod xfz1986_udisp
```

The driver reads the product string to get resolution, encoder, JPEG quality,
FPS, and buffer limit. The device must advertise a string like
`iphoneudisp0_R750x1334_Ejpg4_Fps30_Bl4000`.
