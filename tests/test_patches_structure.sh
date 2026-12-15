#!/bin/sh
# test_patches_structure.sh — every patch must be portable: relative a/ b/ labels,
# no absolute paths, applies with -p1, and the vendored upstream chain is complete.
set -u
HERE=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
fail=0
note() { printf '  %-58s %s\n' "$1" "$2"; [ "$2" = OK ] || fail=1; }

# 1. required files exist
for f in \
  patches/upstream/nvidia-470xx-fix-linux-7.0.patch \
  patches/upstream/nvidia-470xx-fix-linux-7.2-part1.patch \
  patches/upstream/nvidia-470xx-fix-linux-7.2-part2.patch \
  patches/upstream/nvidia-470xx-fix-linux-7.2-part3.patch \
  patches/upstream/nvidia-470xx-fix-linux-7.3.patch \
  patches/upstream/nvidia-470xx-fix-linux-7.4.patch \
  patches/local/0001-fix-debian-0071-vma-lock-for-linux7.patch \
  patches/local/0002-local-fixes-drm-modeset-linux7.patch \
  patches/local/0003-timer-delete-symvers-fallback.patch \
  patches/broadcom-sta/0001-strncpy-removed-in-linux-7.2.patch \
  patches/broadcom-sta/0002-linux7.4-api-updates.patch \
  scripts/apply.sh scripts/apply-broadcom.sh scripts/install.sh \
  scripts/install-kernel-headers.sh scripts/apply-buildtime.sh \
  scripts/dkms-build-env.conf
do
  [ -f "$HERE/$f" ] && note "exists $f" OK || note "exists $f" MISSING
done

# 2. no absolute paths in any patch header (breaks -p1 portability)
bad=$(grep -h '^--- \|^+++ ' "$HERE"/patches/*/*.patch | grep -E '^--- /|^+++ /' || true)
[ -z "$bad" ] && note "no absolute paths in patch headers" OK \
              || { note "no absolute paths in patch headers" FAIL; echo "$bad"; }

# 3. every patch uses a/ b/ labels so -p1 works
for p in "$HERE"/patches/*/*.patch; do
  n=$(grep -cE '^--- a/' "$p")
  m=$(grep -cE '^\+\+\+ b/' "$p")
  base=$(basename "$p")
  [ "$n" -gt 0 ] && [ "$n" = "$m" ] && note "labels a/ b/ ($base)" OK \
                 || note "labels a/ b/ ($base) [$n/$m]" FAIL
done

# 4. local 0001 must patch Debian's patch file itself (path patches/0071-...)
grep -q '^--- a/patches/0071-backport-nv_vma_start_write' \
  "$HERE/patches/local/0001-fix-debian-0071-vma-lock-for-linux7.patch" \
  && note "0001 targets Debian patches/0071-*.patch" OK \
  || note "0001 targets Debian patches/0071-*.patch" FAIL

# 5. upstream chain is the full set we validated
n=$(ls "$HERE"/patches/upstream/nvidia-470xx-fix-linux-*.patch | wc -l)
[ "$n" -eq 6 ] && note "upstream chain has 6 patches" OK \
               || note "upstream chain has 6 patches (got $n)" FAIL

exit $fail
