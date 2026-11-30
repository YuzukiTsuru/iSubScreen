# artifacts/

Generated and external binaries live here. The directory is gitignored except
for this README.

| Path | Producer |
|---|---|
| `kernel/Image.gz` | `scripts/build-kernel.sh` |
| `kernel/t8010-d101.dtb` | `scripts/build-kernel.sh` |
| `m1n1/m1n1.bin` | `scripts/build-m1n1.sh` |
| `rootfs/rootfs.cpio.gz` | `scripts/build-rootfs.sh` |
| `m1n1-linux-buildroot-pongo.bin` | `scripts/build-payload.sh` |
| `pongoterm` | `scripts/build-pongoterm.sh`, or a release asset |
| `Pongo.bin` | `release/Pongo.bin`, or a release asset |
| `palera1n` | downloaded by `scripts/quickstart.sh`, or upstream release |

A release tarball only needs `m1n1-linux-buildroot-pongo.bin` and `pongoterm`.
Put them here and boot with `REBUILD_PAYLOAD=0 sudo scripts/pongo-usbdisp.sh`.
`pongoterm` is dynamically linked against libusb-1.0 and libudev; install the
runtime packages if the binary reports missing libraries.
