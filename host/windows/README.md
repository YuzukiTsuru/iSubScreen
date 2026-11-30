# Windows host

The Windows driver is not included in this repository. Use the upstream
project:

<https://github.com/chuanjinpang/win10_idd_xfz1986_usb_graphic_driver_display>

## Driver

- v2.0 INF: `bin/xfz1986_usb_graphic_windos10_driver-v2.0/`
- Match: `USB\VID_303A&PID_2986`
- Signed installer: `windows_driver_sign/xfz1986_usb_graphic_250224_rc_sign.exe`

Install the driver before or after booting the phone; Windows binds it when
the gadget enumerates. The device must be in the default display-only mode.
`udisp=composite` adds NCM interfaces and may stop the Windows driver from
binding the display function.

The driver parses the product string from `S99usbdisp`:

```
iphoneudisp0_R750x1334_Ejpg4_Fps30_Bl4000
```

If a newer driver package expects a single-function PID, change `idProduct` in
`br2-external/board/iphone7/rootfs/etc/init.d/S99usbdisp` (for example to
`0x2987`) and rebuild the rootfs.

## Quick check

After boot, Device Manager should show the display device without a warning.
If Windows reports an unknown device, check `lsusb` on a Linux host first:
the gadget should be `303a:2986` with interface class `0xff`.
