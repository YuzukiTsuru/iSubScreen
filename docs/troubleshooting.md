# Troubleshooting

Check the device state first:

```bash
watch -n1 'lsusb -d 05ac:1227 || lsusb -d 05ac:4141 || lsusb -d 303a: || lsusb -d 05ac:4142'
```

- `05ac:1227`: DFU
- `05ac:4141`: PongoOS
- `303a:2986`: display gadget
- `05ac:4142`: NCM debug gadget

## Cannot enter DFU / palera1n does not see the phone

- Use a rear USB-A port on the motherboard, not a hub. Try another data cable.
- Stop fwupd: `sudo systemctl stop fwupd fwupd-refresh.timer`.
- `apple_mfi_fastcharge` may claim the device. Try:

  ```bash
  sudo scripts/fix-usb-driver.sh
  ```

  This writes `/etc/modprobe.d/blacklist-apple-mfi-fastcharge.conf`. It is a
  persistent change to the host; run it deliberately.
- DFU sequence: hold power + volume down for 8 seconds, release power, keep
  holding volume down for 5 seconds. The screen must stay black.

## Black screen or immediate reboot after the kernel starts

The console shows:

```
Starting init: /bin/sh exists but couldn't execute it (error -8)
```

The user-space ELF does not meet the 16K-page kernel's 64K alignment
requirement. Check:

```bash
readelf -lW build/output/target/bin/busybox | grep LOAD
```

`Align` must be `0x10000`. The Buildroot defconfig must contain:

```
BR2_STATIC_LIBS=y
BR2_TARGET_LDFLAGS="-Wl,-z,max-page-size=0x10000"
```

The kernel itself must use 16K pages:

```bash
grep -E 'CONFIG_ARM64_16K_PAGES|CONFIG_PGTABLE_LEVELS|CONFIG_ARM64_VA_BITS' \
  kernel/config-16k
```

A 4K-page kernel dies silently after m1n1 prints `Vectoring...`.

## mkdir functions/ffs.*: Resource busy

Legacy `g_ffs` calls `ffs_single_dev()` during init, after which any configfs
`ffs.<name>` returns `-EBUSY`. The kernel config must contain:

```
# CONFIG_USB_FUNCTIONFS is not set
CONFIG_USB_F_FS=y
CONFIG_USB_CONFIGFS_F_FS=y
```

Rebuild the kernel and payload after changing it.

## usbdisp-recv did not publish descriptors

S99 never saw `ep1` or `/tmp/usbdisp-ready`; usually the receiver did not write
the FunctionFS descriptors. On the phone:

```bash
cat /tmp/usbdisp.log
mount | grep functionfs
ls -la /dev/usb-ffs/usbdisp0
dmesg | tail -30
```

Common causes:

- FunctionFS is not mounted, or `ep0` does not exist.
- The kernel still has legacy `g_ffs` (see above).
- The startup order is wrong: S99 must mount FunctionFS, start
  `usbdisp-recv`, and only then bind the UDC.
- Descriptor or strings write failed; the log contains `write ffs descriptors`
  or `write ffs strings`.

On failure S99 switches to the `05ac:4142` NCM debug gadget. Configure the host
at `172.16.42.2` and run `telnet 172.16.42.1` to inspect the phone.

## Only the first frame, then black / type=158 / false JPEG

This is a framing problem, not a driver problem. The receiver must use USB
short packets as frame boundaries:

- The first URB after ENABLE is discarded for synchronization.
- Only `n % 512 != 0` or `n == 0` ends a frame.
- `payload_total` selects the payload; it must not advance a byte stream.
- Padding at the end of a URB must be ignored.

If the log shows `urb bad type 158`, `urb bad jpeg so`, or `resync`, confirm
that the old byte-stream parser was not reintroduced. Hosts should end each
send with a short packet or a ZLP.

If only one frame appears, send again:

```bash
sudo host/udisp-send -n 2
```

`udisp-send` sends twice by default. If you changed it to `-n 1`, the second
frame is the one the receiver keeps.

## Wrong colors

- Check the `fb: ... r=... g=... b=...` line in `/tmp/usbdisp.log`.
- The iPhone 7 framebuffer is 32bpp BGRX: `red.offset=16`, `green=8`, `blue=0`.
- RGB565 and RGB888 use direct blits; JPEG decodes directly to `TJPF_BGRX`.
- Do not use LVGL's RGB888-to-XRGB path; the earlier blue-to-yellow bug came
  from that conversion.
- Verify with RGB565 bars: the third bar must be pure blue.

## Screen is too dark

S99 writes each backlight's `max_brightness`; the Apple PMIC maximum is 2047.
To dim it, change S99 to a percentage:

```sh
echo $((max * 70 / 100)) > "$bl/brightness"
```

Rebuild the rootfs afterwards.

## Windows does not bind the driver

- Use the default display-only gadget, not `udisp=composite`. Composite adds
  NCM interfaces and may stop the Windows driver from binding the display
  function.
- Confirm the INF matches `USB\VID_303A&PID_2986`.
- Confirm the product string is
  `iphoneudisp0_R750x1334_Ejpg4_Fps30_Bl4000`.
- Some newer driver packages expect the single-function PID `0x2987`. In that
  case change `PID` in S99 and rebuild the rootfs.
- Check `lsusb -d 303a:` on Linux first. If Linux cannot see the device, do not
  start by changing the Windows driver.

If the device log only shows empty frames (`w=0 h=0 len=0`), check the host's
screen capture and encoding path; the device ignores empty frames.

## Linux has no /dev/dri or no picture

```bash
make module
sudo insmod host/linux-driver/xfz1986_udisp.ko
dmesg | tail -40
ls -l /dev/dri
```

- The module is built against the running kernel; rebuild after a kernel
  update.
- `dmesg` should show the product string and the bulk OUT endpoint found during
  probe.
- A `/dev/dri/card1` node does not mean the desktop uses it. Xorg, wlroots, or
  another compositor must be configured for the second card. GNOME Wayland
  will not switch automatically.
- Unload the module before running `udisp-send`: both claim interface 0.

## telnet cannot connect

In composite or `udisp=debug` mode:

```bash
modprobe cdc_ncm
ip addr show
sudo ip addr add 172.16.42.2/24 dev <usb-iface>
sudo ip link set <usb-iface> up
telnet 172.16.42.1
```

- User `root`, empty password.
- `nmcli` may mark the USB interface unmanaged; `scripts/pongo-usbdisp.sh`
  handles that.
- A firewall may block port 23.
- `udisp=debug` uses a standalone `05ac:4142` gadget; composite keeps NCM
  inside the display gadget.
- If Buildroot's S50telnet already started telnetd, the prompt may be
  `(none) login:`; use root with an empty password.

## Low frame rate

- The receiver uses libjpeg-turbo with `TJFLAG_FASTDCT` and decodes JPEG
  directly into the framebuffer.
- Lower JPEG quality or resolution to reduce decode and USB pressure; update
  the product string in S99 at the same time.
- Do not reintroduce LVGL or full-frame software composition.
- Cables, hubs, and host ports all affect bulk throughput; connect directly to
  a rear USB-A port first.
