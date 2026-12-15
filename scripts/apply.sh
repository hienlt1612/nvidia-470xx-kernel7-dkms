#!/bin/sh
# apply.sh — apply the kernel-7.x patches to an NVIDIA tesla-470 DKMS source tree.
#
# Usage:
#   scripts/apply.sh /usr/src/nvidia-tesla-470-470.256.02 [--dry-run] [--revert]
#
# Order matters: the upstream chain (7.0 -> 7.2 -> 7.3) runs first, then the local
# fixes that depend on it.  On --revert the whole list runs backwards, because
# nvidia-drm-priv.h is touched by both upstream 7.2-part2 and the local fixes.
# Every patch uses -p1.
set -eu

SRC=""
DRY=""
REVERT=""
for a in "$@"; do
  case "$a" in
    --dry-run) DRY="--dry-run" ;;
    --revert)  REVERT="1" ;;
    -*)        echo "unknown option: $a" >&2; exit 2 ;;
    *)         SRC="$a" ;;
  esac
done

[ -n "$SRC" ] || { echo "usage: $0 <nvidia-source-dir> [--dry-run] [--revert]" >&2; exit 2; }
[ -d "$SRC" ] || { echo "no such directory: $SRC" >&2; exit 2; }
[ -f "$SRC/dkms.conf" ] || { echo "$SRC does not look like an NVIDIA DKMS tree (no dkms.conf)" >&2; exit 2; }

HERE=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
DIR="$HERE/patches"

# forward order; paths are relative to $DIR
PATCHES="upstream/nvidia-470xx-fix-linux-7.0.patch
upstream/nvidia-470xx-fix-linux-7.2-part1.patch
upstream/nvidia-470xx-fix-linux-7.2-part2.patch
upstream/nvidia-470xx-fix-linux-7.2-part3.patch
upstream/nvidia-470xx-fix-linux-7.3.patch
local/0001-fix-debian-0071-vma-lock-for-linux7.patch
local/0002-local-fixes-drm-modeset-linux7.patch"

if [ -n "$REVERT" ]; then
  ORDER=$(printf '%s\n' $PATCHES | awk '{a[NR]=$0} END{for(i=NR;i>=1;i--) print a[i]}')
  echo "== reverting (local fixes first, then upstream) =="
else
  ORDER="$PATCHES"
  echo "== applying (upstream chain first, then local fixes) =="
fi

for p in $ORDER; do
  printf '  %-58s' "$(basename "$p")"
  if [ -n "$REVERT" ]; then
    ok=$(patch -p1 -R $DRY -d "$SRC" -i "$DIR/$p" --no-backup-if-mismatch >/dev/null 2>&1 && echo y || echo n)
  else
    ok=$(patch -p1 $DRY -d "$SRC" -i "$DIR/$p" --no-backup-if-mismatch >/dev/null 2>&1 && echo y || echo n)
  fi
  if [ "$ok" = y ]; then echo "ok"; else echo "FAILED"; exit 1; fi
done

if [ -n "$DRY" ]; then
  echo "dry-run: all patches apply cleanly"
elif [ -n "$REVERT" ]; then
  echo "reverted"
else
  echo "applied. Next: dkms install -m nvidia-tesla-470 -v 470.256.02 -k <kernelver>"
fi
