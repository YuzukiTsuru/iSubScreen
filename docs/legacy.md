# Legacy routes

This repository only keeps the current line: Hoolock Linux + Buildroot +
FunctionFS USB display. The routes below are not part of the build.

## Sandcastle / checkra1n 0.10.1

The first route used checkra1n 0.10.1 to enter PongoOS, then `load-linux` to
upload the official Sandcastle `Linux.lzma` and `dtbpack`. It depended on old
ncurses5, libirecovery, and libusbmuxd libraries. The scripts, libraries, and
images lived under the old workspace's `downloads/`, `images/`, `tools/`, and
`scripts/` directories.

That route had no 16K-page config, no Buildroot userland, and no USB display
receiver. It is replaced by palera1n + PongoOS + Hoolock.

## Debian chroot

`build-debian/` and `pongo-debian.sh` booted a Debian rootfs to run CoreMark,
ncnn, and neofetch for performance testing. It proved that 64K-aligned static
userland works on A10, but it is not the USB display line and its payload is
large (about 70 MB).

## LVGL

`build-buildroot/lvgl-build-br/`, `package/usbdisp/lvgl/`, and
`build-debian/lvgl*` were the old LVGL HUD. It had two problems:

- RGB888-to-XRGB conversion did not match the framebuffer's BGRX order, so blue
  became yellow.
- Full-frame software rendering reduced the rate to about 20 fps.

The current receiver writes `/dev/fb0` directly and decodes JPEG into the
framebuffer with libjpeg-turbo. It does not link LVGL. Do not add it back for a
HUD unless both the channel order and performance problems are solved.

## Why the old routes are not maintained

They make the repository large and conflict with the current 16K-page / 64K
alignment constraints. Keep them in an old workspace or a separate branch;
do not mix them into the current `br2-external`, `scripts`, or `host`.
