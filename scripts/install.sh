#!/bin/sh
# install.sh — end-to-end: patch NVIDIA tesla-470 (and broadcom-sta) for a kernel > 7.x,
# then build the DKMS modules for it.  Run as root.
#
# Usage:
#   sudo scripts/install.sh <kernelver>              e.g. 7.3.9-x64v2-xanmod1
#   sudo scripts/install.sh <kernelver> --broadcom   also patch/build broadcom-sta
#   sudo scripts/install.sh <kernelver> --dry-run    patch only, no build
set -eu

KVER="${1:-}"
[ -n "$KVER" ] || { echo "usage: $0 <kernelver> [--broadcom] [--dry-run]" >&2; exit 2; }
shift || true
BROADCOM=""; DRY=""
for a in "$@"; do
  case "$a" in
    --broadcom) BROADCOM=1 ;;
    --dry-run)  DRY=1 ;;
    *) echo "unknown option: $a" >&2; exit 2 ;;
  esac
done

[ "$(id -u)" = 0 ] || { echo "run as root (sudo)" >&2; exit 1; }
[ -d "/usr/src/linux-headers-$KVER" ] || {
  echo "missing headers: install linux-headers-$KVER first" >&2; exit 1; }

HERE=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

# 1. compiler selection for DKMS (see scripts/dkms-build-env.conf for the why)
if [ ! -f /etc/dkms/build-env.conf ] || ! grep -q 'kernelver' /etc/dkms/build-env.conf; then
  echo "== installing per-kernel clang selection =="
  cp "$HERE/scripts/dkms-build-env.conf" /etc/dkms/build-env.conf
  mkdir -p /etc/dkms/framework.conf.d
  echo 'build_environment="/etc/dkms/build-env.conf"' \
    > /etc/dkms/framework.conf.d/10-clang-select.conf
fi

# 2. NVIDIA
NV=$(ls -d /usr/src/nvidia-tesla-470-* 2>/dev/null | head -1 || true)
[ -n "$NV" ] || { echo "nvidia-tesla-470 source not installed" >&2; exit 1; }
echo "== patching NVIDIA: $NV =="
if [ -n "$DRY" ]; then
  "$HERE/scripts/apply.sh" "$NV" --dry-run
else
  "$HERE/scripts/apply.sh" "$NV"
fi

# 3. broadcom-sta (optional; its `wl` module is only needed for Broadcom Wi-Fi)
if [ -n "$BROADCOM" ]; then
  BC=$(ls -d /usr/src/broadcom-sta-* 2>/dev/null | head -1 || true)
  if [ -n "$BC" ]; then
    echo "== patching broadcom-sta: $BC =="
    if [ -n "$DRY" ]; then "$HERE/scripts/apply-broadcom.sh" "$BC" --dry-run
    else "$HERE/scripts/apply-broadcom.sh" "$BC"; fi
  else
    echo "broadcom-sta source not installed, skipping"
  fi
fi

[ -n "$DRY" ] && { echo "dry-run done (no build)"; exit 0; }

# 4. build
echo "== building DKMS modules for $KVER =="
dkms install nvidia-tesla-470/470.256.02 -k "$KVER" --force
if [ -n "$BROADCOM" ]; then
  dkms install broadcom-sta/6.30.223.271 -k "$KVER" --force || \
    echo "WARN: broadcom-sta build failed (not needed unless you use Broadcom Wi-Fi)"
fi

echo "== result =="
dkms status | grep "$KVER" || true
echo
echo "modules: /lib/modules/$KVER/updates/dkms/"
echo "GRUB default was NOT changed. Boot manually: Esc -> Advanced options -> $KVER"
