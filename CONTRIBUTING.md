# Contributing

This project covers the Hoolock Linux USB display on the iPhone 7 (D101).
Before changing anything, check that the old Sandcastle, Debian chroot, and
LVGL routes are not being reintroduced. See [docs/legacy.md](docs/legacy.md).

## Development environment

```bash
make bootstrap
make kernel
make rootfs
make m1n1
make pongoterm
make payload
make host
```

For receiver or S99 changes:

```bash
make receiver
```

For host-side changes:

```bash
make host
make check
```

## Checks

Run this before submitting:

```bash
make check
```

It runs shellcheck, `bash -n`/`sh -n`, builds `host/udisp-send` with `-Werror`,
and syntax-checks `usbdisp-recv.c` when libturbojpeg headers are available.
CI runs the same command.

## Hardware validation

There is no automated hardware test. For device-side changes, confirm at least:

1. `sudo scripts/pongo-usbdisp.sh` enters PongoOS and boots.
2. The phone shows `udisp bound to ...`, and `lsusb -d 303a:` reports
   `303a:2986`.
3. `sudo host/udisp-send` shows correct color bars (the third bar is blue).
4. `sudo host/udisp-send /tmp/test750.jpg` displays a JPEG.
5. In composite mode, `telnet 172.16.42.1` works and `/tmp/usbdisp.log` has no
   `urb bad type` or `bad jpeg so` lines.
6. Windows or a Linux compositor keeps producing frames, not just the first
   one.

## Style

- C: gnu11, tab indentation, kernel-style braces. Keep the receiver main loop
  free of dynamic allocation.
- Shell: Bash scripts use `set -euo pipefail` and quoted variables; errors go
  to stderr. Buildroot init scripts are POSIX sh.
- Documentation: use concrete commands, paths, and observed behavior.
- Commit messages: `area: summary`, for example
  `receiver: drop first URB after ENABLE`.

## Do not commit

- Generated files under `artifacts/`, `build/`, `src/`, or `downloads/`.
- `.o`, `.ko`, `.cmd`, `Module.symvers`, `modules.order`.
- Full kernel, Buildroot, m1n1, or pongoOS source trees.
- Keys, tokens, device ECIDs, or absolute host paths.

## License

Contributions are licensed under MIT. Changes under `host/linux-driver/` are
GPL-2.0. Do not add third-party code with an incompatible license.
