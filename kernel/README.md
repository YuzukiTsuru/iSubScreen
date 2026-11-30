# Kernel

- Upstream: `https://github.com/HoolockLinux/linux.git`
- Commit: see `COMMIT`
- Config: `config-16k`
- Patches: `../patches/linux/`

Options directly relevant to this project:

```
CONFIG_ARM64_16K_PAGES=y
CONFIG_PGTABLE_LEVELS=4
CONFIG_ARM64_VA_BITS=48
CONFIG_USB_DWC2=y
CONFIG_USB_F_FS=y
CONFIG_USB_CONFIGFS_F_FS=y
CONFIG_USB_CONFIGFS_NCM=y
CONFIG_DRM_ADP=y
CONFIG_DRM_SIMPLEDRM=y
# CONFIG_USB_FUNCTIONFS is not set
```

`CONFIG_USB_FUNCTIONFS` is legacy `g_ffs` and must stay off. It takes over
FunctionFS single-device mode during init, after which every configfs `ffs.*`
returns `Resource busy`.

`patches/linux/0001-apple-pmic-bl-return.patch` adds the missing return value
in `apple_pmic_bl_get_brightness()` for GCC 15. Without it the kernel build
fails under `-Werror`.

## Build

```bash
make bootstrap
make kernel
```

The script copies `config-16k` to `src/linux/.config`, applies every patch in
`patches/linux/`, and writes:

- `artifacts/kernel/Image.gz`
- `artifacts/kernel/t8010-d101.dtb`

Put DTS changes in `patches/linux/` as well. Do not edit files in `src/linux`
without recording a patch; `make bootstrap` may switch the checkout and lose
the change.

## 16K pages and user space

A10 requires 16K pages. A 4K-page kernel dies after m1n1 prints `Vectoring...`
without further output. A 16K-page kernel rejects user-space ELF LOAD segments
that are only 4K aligned, producing:

```
Starting init: /bin/sh exists but couldn't execute it (error -8)
```

The Buildroot side is pinned in
`br2-external/configs/iphone7_udisp_defconfig`:

```
BR2_STATIC_LIBS=y
BR2_TARGET_LDFLAGS="-Wl,-z,max-page-size=0x10000"
```

Any new binary that runs on the phone must satisfy this.
