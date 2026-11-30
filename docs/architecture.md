# Architecture

## Boot chain

```
DFU (05ac:1227)
  |  palera1n -p -k Pongo.bin
  v
PongoOS (05ac:4141)
  |  pongoterm: /send <payload>; bootm
  v
m1n1
  |  decompresses Image.gz, prepares the DTB and initramfs
  v
Hoolock Linux (6831bc7, 16K pages)
  |  /init -> BusyBox init -> /etc/init.d/S99usbdisp
  v
FunctionFS gadget 303a:2986
```

palera1n and PongoOS only load the payload into RAM and jump to it. The iOS
partitions are not modified; a power cycle returns the phone to iOS.

## Payload layout

`scripts/build-payload.sh` concatenates these parts in order:

```
m1n1.bin
chosen.bootargs=console=tty0 nokaslr fbcon=nodefer consoleblank=0\n
t8010-d101.dtb
Image.gz
rootfs.cpio.gz
```

`chosen.bootargs=` is a single ASCII line that m1n1 passes to the next stage.
The DTB is an FDT, the kernel is a gzip image, and the initramfs is a gzip cpio
archive. m1n1 treats the initramfs as the last payload.

The kernel config is `kernel/config-16k`; the upstream commit is in
`kernel/COMMIT`. The relevant options are:

- `CONFIG_ARM64_16K_PAGES=y`
- `CONFIG_PGTABLE_LEVELS=4`
- `CONFIG_ARM64_VA_BITS=48`
- `# CONFIG_USB_FUNCTIONFS is not set`
- `CONFIG_USB_F_FS=y`
- `CONFIG_USB_CONFIGFS_F_FS=y`
- `CONFIG_USB_CONFIGFS_NCM=y`
- `CONFIG_USB_DWC2=y`
- `CONFIG_DRM_ADP=y`

A10 requires 16K pages for its IOMMU and page-table setup. A 4K-page kernel
dies silently after m1n1 prints `Vectoring...`. A 16K-page kernel also rejects
user-space ELF LOAD segments that are only 4K aligned; `/bin/sh` then fails
with `error -8`, followed by a watchdog reset. The Buildroot defconfig pins
`BR2_STATIC_LIBS=y` and `BR2_TARGET_LDFLAGS="-Wl,-z,max-page-size=0x10000"`
for that reason.

## Rootfs and S99

Buildroot produces a read-only initramfs. `/init` starts BusyBox init, which
runs `/etc/init.d/S99usbdisp`. The script does this in order:

1. Set every `/sys/class/backlight/*/brightness` to its `max_brightness`.
2. Read `/proc/cmdline`:
   - `udisp=debug`: run `usbdisp-debug` and skip the display gadget.
   - `udisp=composite`: add an NCM function to the display gadget.
   - `udisp=noimage`: receive frames and log them, but do not draw.
3. Remove leftover gadgets, FunctionFS mounts, and configfs directories.
4. Wait for `/sys/class/udc`.
5. Create the configfs gadget:
   - `idVendor=0x303a`, `idProduct=0x2986`
   - product string `iphoneudisp0_R750x1334_Ejpg4_Fps30_Bl4000`
   - `functions/ffs.usbdisp0`
   - optional `functions/ncm.usb0`
   - link the functions into `configs/c.1`
6. Mount FunctionFS at `/dev/usb-ffs/usbdisp0`, unbind all vtconsole devices
   (so the kernel console does not repaint over frames), and start
   `usbdisp-recv`.
7. Wait for `ep1` or `/tmp/usbdisp-ready`, then bind the UDC.
8. In composite mode, assign `172.16.42.1/24` to NCM and start `udhcpd`.

If any step fails, S99 calls `usbdisp-debug`. That script unbinds the display
gadget, creates a standalone `05ac:4142` NCM gadget, configures DHCP and
`telnetd`, and prints the previous boot's pstore log.

## FunctionFS descriptors

`usbdisp-recv.c` writes descriptors v2 and an empty strings block to `ep0` at
startup:

- one interface, number 0, class `0xff` (vendor specific)
- two bulk endpoints: OUT 1 and IN 1
- full speed: 64-byte max packet
- high speed: 512-byte max packet

The Windows driver requires both bulk OUT and bulk IN on interface 0. The Linux
DRM module only looks for bulk OUT, but the descriptors keep both endpoints so
the same firmware works with either host.

## Receiver framing

The receiver does not advance through a byte stream using `payload_total`.
It follows CherryUSB `usbd_display`: a USB bulk transfer's short packet is the
frame boundary.

```
read(ep1, 16 KiB)
  n == 0 or n % 512 != 0  -> the URB ends here
```

After ENABLE:

1. Drop the first URB until a short packet is seen, to synchronize.
2. Append each later URB to an 8 MiB buffer.
3. On a boundary, call `process_urb()`.

`process_urb()` walks from the start of the buffer:

- The type must be 0, 1, 2, 3, or 0xff.
- `payload_total` must fit in the remaining bytes.
- A JPEG payload must start with `ff d8`.
- Empty headers (width, height, and payload all zero) and `0xff` ZLPs are
  ignored.
- After a frame, `off += 16 + payload_total`; one URB can contain several
  frames when the host did not send a ZLP.
- Padding after `payload_total` is ignored.

The Windows driver appends padding to its URBs. Advancing by `payload_total`
treats that padding or the next pixel as a header, which produced `type=158`,
false JPEG headers, and resync loops.

## Display

On the iPhone 7, `/dev/fb0` is 32bpp BGRX, 750x1334, stride 3000. The receiver:

- JPEG: reads the size with `tjDecompressHeader3`, then decodes directly into
  the mmap'ed framebuffer with `tjDecompress2` (`TJPF_BGRX` or `TJPF_RGBX`).
  It falls back to a temporary RGB buffer only when direct decode is not
  possible.
- RGB565: reads the framebuffer channel offsets and lengths and writes 32-bit
  pixels directly.
- RGB888: same direct blit.
- Decode failure: draws a 32x32 yellow square in the top-left corner and
  writes the header plus payload to `/tmp/badframe.bin`.

There is no LVGL and no intermediate compositor. LVGL's RGB888-to-XRGB
conversion did not match the framebuffer's BGRX order, which swapped red and
blue, and full-frame software rendering dropped the rate to about 20 fps.

## Host side

- Windows: the xfz1986 v2.0 driver matches `303A:2986`, parses the product
  string, encodes the desktop as JPEG or RGB565, and sends it over bulk OUT.
- Linux: `host/linux-driver/` registers a DRM card. A compositor must submit
  framebuffers to that card.
- `host/udisp-send.c`: a libusb test sender that does not need a driver.

The boot host and the display host can be different machines. After `bootm`,
move the cable to the display host; the receiver sees DISABLE/ENABLE, reopens
`ep1`, and synchronizes again.
