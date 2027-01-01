# Kernel for Xiaomi Redmi 9C NFC (xiaomi-angelican)

- Downstream kernel: Linux 4.9.196 from
  [steftim/kernel_xiaomi_angelican](https://github.com/steftim/kernel_xiaomi_angelican),
  pinned to commit `7b1c75eac39a268307812e9f3aec3fe32dd87af1`.
- Tarball: `https://github.com/steftim/kernel_xiaomi_angelican/archive/7b1c75eac39a268307812e9f3aec3fe32dd87af1.tar.gz`,
  SHA-512
  `ae1c4a05dcff18114b921e99267d4ac4af30fcdc414d0052acdbb1ed114bd72c94136a41b2c70906363bffebf7af04e27a39eadc19b7830bfaacd034a98a4a7f`.
  `build.sh` downloads this tarball and checks the hash before it copies
  anything into pmaports. `APKBUILD` lists the same hash in `sha512sums`.
- Config: `config-xiaomi-angelican.aarch64` (generated from
  `arch/arm64/configs/angelican_defconfig`).
- Package: `APKBUILD` builds `linux-xiaomi-angelican`.
- Mainline work in progress: [TheKnightSky/linux-mt6765](https://github.com/TheKnightSky/linux-mt6765),
  see `../mainline/`.

## Verified build (WSL, GCC 13.3.0)

- The full kernel builds with no modules (everything is built in):
  `arch/arm64/boot/Image.gz-dtb` is 11 359 268 B (Image.gz 11 262 083 B plus
  the 97 185 B DTB), `vmlinux` is 107 MB and `System.map` has 135 375
  symbols.
- Version string:
  `Linux version 4.9.196-shironeko+ (cheip@PC) (gcc version 13.3.0 ...)`.
- The build output stayed on the WSL machine and is not committed.
- Not tested on the phone yet.

## Patches (they apply cleanly to the pinned commit)

| Patch | What it does |
|---|---|
| `0001-gcc10-extern-YYLOC-global-declaration.patch` | Declares `extern YYLTYPE yylloc;` in `scripts/dtc/dtc-lexer.l` for GCC 10 and newer. |
| `0002-Port-drvgen-scripts-to-Python3.patch` | Moves `tools/dct` (DrvGen) and its Makefile to Python 3: shebang, print, except, `cmp()`, `int()`, imports, `ConfigParser(strict=False)`. With this, `drvgen` writes `arch/arm64/boot/dts/angelican/cust.dtsi`. The warning `read md1_eint content fail!` is harmless. |
| `0003-gcc13-build-fixes.patch` | Fixes the array comparison in `adj_init_size` in `mm/page_alloc.c` and renames `free()` to `xts_free()` in `crypto/xts.c`. |

I did not patch the roughly 96 Makefiles that carry `-Werror`.
`downstreamkernel_prepare` from `devicepkg-dev` removes `-Werror` and replaces
`include/linux/compiler-gcc.h`. A manual build without pmbootstrap has to do
that step first.

## Manual build on WSL

```bash
SRC=~/CheipOS/angelican/kernel_xiaomi_angelican
OUT=~/CheipOS/angelican/k-out
cd "$SRC"
```

Apply the three patches, then run:

```bash
make O="$OUT" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j2
```

Notes from the build:

- Use `-j2` or `-j3`. With `-j6` I hit false races
  (`ld: cannot open linker script file mm/.tmp_compaction.ver`) that went away
  on a retry. `-j3` saturated WSL on my machine and I had to run
  `wsl --shutdown`; `-j2` finished without problems.
- The host needs `aarch64-linux-gnu-gcc`, `bc`, `bison`, `flex`, `python3`,
  OpenSSL headers and `perl`. Without `bison` and `flex` the build falls back
  to the bundled `dtc-lexer.lex.c_shipped`.
- Errors fixed by the patches: drvgen on Python 2, `DuplicateOptionError` in
  `YuSu.cmp`, `-Werror=array-compare` in `page_alloc.c`, `free` as a builtin
  in `xts.c`, and `-Werror=array-bounds` in `cmpxchg.h` (this one goes away
  when `-Werror` is removed).

## Boot data from the stock boot.img (MIUI 12.0.14.0.QCSEUXM)

| Field | Value |
|---|---|
| Header | Android v2, page 2048, header_size 1660 |
| kernel | 0x40080000 (base offset 0x40078000, kernel 0x00008000) |
| ramdisk | 0x51B00000 (0x11A88000) |
| second | 0x40F00000 (0x00E88000) |
| tags and dtb | 0x47880000 (0x07808000) |
| stock cmdline | `bootopt=64S3,32N2,64N2 buildvariant=user` |

The stock kernel (4.9.190-perf-g726745c074e7, clang 9.0.3) is gzipped with the
DTB (97 418 B) appended to the kernel block. The dtb field of the boot.img is
a `dt_table_header` with that same DTB. The port config uses
`CONFIG_BUILD_ARM64_APPENDED_DTB_IMAGE_NAMES="mediatek/mt6765"` and
`CONFIG_BUILD_ARM64_DTB_OVERLAY_IMAGE_NAMES="mediatek/angelican"`, so it
produces `Image.gz-dtb` like the stock image.

## Open items

- Test the boot on the phone with `fastboot flash boot boot.img` and capture
  logs.
- Check whether the downstream kernel exposes DRM/KMS for the shell. The
  PowerVR GE8320 has no mainline Mesa driver.
- Vendor firmware (Wi-Fi/BT, GPU, audio, camera, modem) comes from `super.img`
  and still needs to be wired up.
