OPENWRT IMAGEBUILDER WORKFLOW (UNIVERSAL)
========================================

A small, universal, shell-based workflow to:
- download OpenWrt ImageBuilder for a chosen release/target
- build sysupgrade images using simple "recipes" (pkgs.add / pkgs.del)
- verify that a running router matches the image manifest (package NAMES only)

This repository is intentionally generic: it works for any OpenWrt target/profile
that has an ImageBuilder published on downloads.openwrt.org.


WHAT THIS IS / IS NOT
---------------------

THIS IS:
- a lightweight wrapper around OpenWrt ImageBuilder
- recipe-driven builds (add/remove packages) with consistent output naming
- a read-only verify script: router installed package NAMES vs image manifest NAMES
- a clean layout suitable for GitHub

THIS IS NOT:
- a tool that flashes your router (you still do sysupgrade manually)
- a full OpenWrt build system / toolchain
- a guarantee that your router is safe to flash (it helps validation, not miracles)


REPOSITORY LAYOUT
-----------------

scripts/                helper scripts (fetch/build/info/verify/clean)
recipes/<name>/         per-recipe package lists
  pkgs.add              packages to add (one per line)
  pkgs.del              packages to remove (one per line, WITHOUT leading '-')
files/                  optional rootfs overlay (copied into the image)
version.env.example     optional local defaults (copy to version.env)
README.txt / README.md
LICENSE                 MIT


RECIPES
-------

A recipe is simply:
- recipes/<recipe>/pkgs.add : package names to install in the image
- recipes/<recipe>/pkgs.del : package names to remove from defaults
  (the build script automatically prefixes '-' when calling ImageBuilder)

You can create as many recipes as you want:
recipes/minimal
recipes/luci-openssl
recipes/my-custom-build


REQUIREMENTS
------------

On your build machine (Linux recommended):
- curl
- tar
- sha256sum
- zstd (or unzstd)
- awk, sed, sort, comm, mktemp, find

For verification (verify.sh):
- SSH access to the router
- router must have apk package manager (apk must exist)
- ubus is used for optional board sanity output

Note: Newer OpenWrt releases are moving from opkg to apk. This workflow assumes apk
for verification.


QUICK START
-----------

1) Clone and set local defaults (optional)
   version.env is local-only and should NEVER be committed.

   cp version.env.example version.env
   (edit version.env as needed)

2) Fetch ImageBuilder (downloads + checksum verify + extract)

   ./scripts/fetch_ib.sh

3) Inspect available profiles / target info (recommended)

   ./scripts/info.sh

4) Build using a recipe

   Example: build with recipes/luci-openssl

   ./scripts/build.sh --recipe recipes/luci-openssl

   Output files will be created in out/:
   - *.sysupgrade.bin
   - *.manifest
   - *.sha256
   - *.build.log

5) Verify a running router matches the image manifest (names only)

   ./scripts/verify.sh --img out/<your-image>.sysupgrade.bin --host 192.168.1.1

   If there are no differences, you will see:
   [OK] No differences: installed package names match the image manifest.


SCRIPTS OVERVIEW
----------------

scripts/fetch_ib.sh
  - Downloads ImageBuilder tarball for the selected release/target
  - Verifies checksum using sha256sums
  - Extracts to: work/ib-<ver>-<vendor>-<soc>/

  Uses defaults from version.env (if present):
  - OWRT_VER
  - TARGET_VENDOR
  - TARGET_SOC
  - HOST_ARCH

scripts/info.sh
  - Prints useful ImageBuilder metadata (profiles and/or target details)
  - Helps you confirm the correct PROFILE name before building

scripts/build.sh
  - Builds sysupgrade images via ImageBuilder using a chosen recipe
  - Recipe provides pkgs.add and pkgs.del
  - Optional overlay: files/ (copied into rootfs)
  - Artifacts go to out/ with a timestamped basename

  Typical usage:
    ./scripts/build.sh --recipe recipes/minimal

  Or override on CLI (recommended for sharing):
    ./scripts/build.sh \
      --ver 25.12.0-rc2 \
      --target qualcommax/ipq807x \
      --profile linksys_mx5300 \
      --recipe recipes/luci-openssl

scripts/verify.sh
  - Read-only verification:
    - reads image manifest locally (*.manifest)
    - reads installed packages on router via: apk list --manifest
    - compares package NAMES only (not versions)

  Flags:
    --img <path>        required (.sysupgrade.bin)
    --host <host>       router IP/hostname (or user@host)
    --user <user>       SSH user
    --port <port>       SSH port
    --identity <file>   SSH identity file
    --no-board          skip ubus board output

scripts/clean_all.sh
  - Removes local-only directories:
    cache/ work/ out/ archive/
  - Recreates them empty


SAFETY NOTES (IMPORTANT)
------------------------

- This repo does NOT flash anything automatically.
- Always validate target/profile match your hardware.
- Always keep a recovery path (serial/UART, recovery partition, etc.) if available.
- ImageBuilder is fast because it does NOT compile everything: it downloads
  prebuilt packages and assembles a firmware image.


TROUBLESHOOTING
---------------

1) "Unsupported target" on Attended Sysupgrade (ASU)
   ASU availability depends on what the server builds/supports.
   ImageBuilder works as long as OpenWrt publishes a matching ImageBuilder for
   the selected release/target.

2) apk conflicts (openssl vs mbedtls)
   Some packages are mutually exclusive variants, for example:
   - wpad-openssl vs wpad-basic-mbedtls
   Use pkgs.del to remove the default variant before adding your preferred one.

3) verify.sh reports differences
   "Present on router, but NOT in image manifest" usually means:
   - manual installs after flashing
   - leftovers from previous experiments

   "Present in image manifest, but NOT installed on router" usually means:
   - you flashed a different build than the one you're verifying against
   - your recipe expects packages not installed on that router


CONTRIBUTING
------------

Pull requests are welcome, especially for:
- improving portability (POSIX /bin/sh)
- better info.sh output across targets
- additional example recipes


LICENSE
-------

MIT (see LICENSE).
