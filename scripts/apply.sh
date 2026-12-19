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

# A dry-run must still be sequential: patches after the first one depend on the
# changes made by earlier ones, and a plain `patch --dry-run` never modifies anything.
# So dry-run = copy the tree to a temp dir and apply for real there.
TARGET="$SRC"
if [ -n "$DRY" ]; then
  TARGET=$(mktemp -d)
  trap 'rm -rf "$TARGET"' EXIT
  cp -a "$SRC/." "$TARGET/"
fi

# forward order; paths are relative to $DIR
PATCHES="upstream/nvidia-470xx-fix-linux-7.0.patch
upstream/nvidia-470xx-fix-linux-7.2-part1.patch
upstream/nvidia-470xx-fix-linux-7.2-part2.patch
upstream/nvidia-470xx-fix-linux-7.2-part3.patch
upstream/nvidia-470xx-fix-linux-7.3.patch
upstream/nvidia-470xx-fix-linux-7.4.patch
local/0001-fix-debian-0071-vma-lock-for-linux7.patch
local/0002-local-fixes-drm-modeset-linux7.patch
local/0004-helper-c-ref-counting-rename.patch"

if [ -n "$REVERT" ]; then
  ORDER=$(printf '%s\n' $PATCHES | awk '{a[NR]=$0} END{for(i=NR;i>=1;i--) print a[i]}')
  echo "== reverting (local fixes first, then upstream) =="
else
  ORDER="$PATCHES"
  echo "== applying (upstream chain first, then local fixes) =="
fi

for p in $ORDER; do
  printf '  %-58s' "$(basename "$p")"
  # No -dry-run passed to patch(1): in dry-run mode $TARGET is already a throwaway
  # copy, so the patches must actually modify it for the sequence to be meaningful.
  if [ -n "$REVERT" ]; then
    # Idempotent: undo what is actually there. A patch that is not applied (for
    # example a newer patch after the tree was last patched) is skipped, and only a
    # real mismatch is a failure.
    if patch -p1 -R -d "$TARGET" -i "$DIR/$p" --no-backup-if-mismatch >/dev/null 2>&1; then
      echo "reverted"
    elif patch -p1 -d "$TARGET" -i "$DIR/$p" --no-backup-if-mismatch >/dev/null 2>&1; then
      echo "skipped (not applied)"
    else
      echo "FAILED"; exit 1
    fi
  else
    if patch -p1 -d "$TARGET" -i "$DIR/$p" --no-backup-if-mismatch >/dev/null 2>&1; then
      echo "ok"
    else
      echo "FAILED"; exit 1
    fi
  fi
done

if [ -n "$DRY" ]; then
  echo "dry-run: all patches apply cleanly"
elif [ -n "$REVERT" ]; then
  echo "reverted"
else
  echo "applied. Next: dkms install -m nvidia-tesla-470 -v 470.256.02 -k <kernelver>"
fi
