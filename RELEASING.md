# Releasing

The `firmware` GitHub Actions workflow builds and verifies the firmware on
pushes to `main` and on `v*` tags. A tag also creates a GitHub Release with
the payload, `pongoterm`, and `SHA256SUMS`.

## Automatic release

1. Run `make check` and `make all` on a clean checkout.
2. Test the payload on the phone: boot, color bars, JPEG, and a real host.
3. Tag the release and push:

   ```bash
   git tag vX.Y.Z
   git push origin vX.Y.Z
   ```

4. The workflow builds `artifacts/m1n1-linux-buildroot-pongo.bin` and
   `artifacts/pongoterm`, collects `release/Pongo.bin`, runs
   `make verify-payload`, and publishes all three files with `SHA256SUMS`.

## Manual fallback

If CI is unavailable, attach the payload, the Linux x86_64 `pongoterm` binary,
and `release/Pongo.bin` to a release manually, plus a `SHA256SUMS` file. Do not
attach `palera1n`, the kernel source, or the Buildroot build tree. Link to
their upstream releases instead.

## Release notes

Record:

- the kernel commit from `kernel/COMMIT`
- the Buildroot version from `deps.lock`
- the product string from `S99usbdisp`
- the host systems tested (Windows version, Linux compositor)

The payload is self-contained: m1n1, bootargs, DTB, `Image.gz`, and
`rootfs.cpio.gz`. A user needs the payload, `pongoterm`, `palera1n`, and
`Pongo.bin` to boot; `quickstart.sh` downloads all of them.

CI can build and structurally verify the firmware, but GitHub-hosted runners
cannot boot an iPhone. Hardware validation remains local.
