#!/bin/sh
# install-kernel-headers.sh — turn a kernel SOURCE tree into DKMS-ready headers.
#
# Use this when the kernel you want is not packaged for your distro (mainline rc,
# a custom build). It prepares the tree and wires up the two symlinks DKMS looks at:
#
#   /usr/src/linux-headers-<release>   -> the prepared source tree
#   /lib/modules/<release>/build        -> same tree
#   /lib/modules/<release>/source       -> same tree
#
# Usage:
#   sudo scripts/install-kernel-headers.sh /path/to/linux-7.4-rc7 [--config /path/.config]
#
# Notes:
#   * `make modules_prepare` is enough for out-of-tree modules; a full kernel build is
#     not required. Module.symvers stays empty, so modpost cannot check symbol CRCs —
#     that is normal for header-only trees and DKMS builds fine against them.
#   * run as root (writes under /usr/src and /lib/modules).
set -eu

SRC=""; CFG=""
prev=""
for a in "$@"; do
  if [ "$prev" = "--config" ]; then CFG="$a"; prev=""; continue; fi
  case "$a" in
    --config) prev="--config" ;;
    -*) echo "unknown option: $a" >&2; exit 2 ;;
    *)  SRC="$a" ;;
  esac
done
[ -n "$SRC" ] || { echo "usage: $0 <kernel-source-dir> [--config <.config>]" >&2; exit 2; }
[ -f "$SRC/Makefile" ] || { echo "$SRC is not a kernel source tree" >&2; exit 2; }
[ "$(id -u)" = 0 ] || { echo "run as root (sudo)" >&2; exit 1; }

SRC=$(CDPATH= cd -- "$SRC" && pwd)

# .config must exist first: `make kernelrelease` includes include/config/auto.conf
if [ -n "$CFG" ]; then
  cp "$CFG" "$SRC/.config"
else
  [ -f "$SRC/.config" ] || make -s -C "$SRC" defconfig
fi

# KERNELRELEASE = VERSION.PATCHLEVEL.SUBLEVEL + EXTRAVERSION (e.g. 7.4.0-rc7)
rel=$(make -s -C "$SRC" kernelrelease)
echo "kernel release: $rel"

echo "modules_prepare ..."
make -s -C "$SRC" -j"$(nproc)" modules_prepare

dest="/usr/src/linux-headers-$rel"
if [ -e "$dest" ] && [ ! -L "$dest" ]; then
  echo "refusing to overwrite non-symlink $dest" >&2; exit 1
fi
ln -sfn "$SRC" "$dest"

mkdir -p "/lib/modules/$rel"
ln -sfn "$SRC" "/lib/modules/$rel/build"
ln -sfn "$SRC" "/lib/modules/$rel/source"

# give depmod something to chew on so `dkms install` does not trip over it
depmod -a "$rel" 2>/dev/null || true

echo "installed:"
ls -ld "$dest" "/lib/modules/$rel/build" "/lib/modules/$rel/source"
echo
echo "verify: dkms install -m nvidia-tesla-470 -v 470.256.02 -k $rel --force"
