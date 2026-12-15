#!/bin/sh
# apply-broadcom.sh — patch broadcom-sta (wl) for kernels that removed strncpy (v7.2+)
# and renamed the net_device / cfg80211 APIs (v7.4).
#
# Usage:
#   scripts/apply-broadcom.sh /usr/src/broadcom-sta-6.30.223.271 [--dry-run] [--revert]
#
# Dry-run copies the tree to a temp dir first: the patches are sequential, so testing
# them against an unmodified tree would fail for everything after the first one.
set -eu

SRC=""; DRY=""; REVERT=""
for a in "$@"; do
  case "$a" in
    --dry-run) DRY="--dry-run" ;;
    --revert)  REVERT="1" ;;
    -*)        echo "unknown option: $a" >&2; exit 2 ;;
    *)         SRC="$a" ;;
  esac
done
[ -n "$SRC" ] || { echo "usage: $0 <broadcom-sta-source-dir> [--dry-run] [--revert]" >&2; exit 2; }
[ -f "$SRC/src/wl/sys/wl_linux.c" ] || { echo "$SRC is not a broadcom-sta tree" >&2; exit 2; }

HERE=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
DIR="$HERE/patches/broadcom-sta"

TARGET="$SRC"
if [ -n "$DRY" ]; then
  TARGET=$(mktemp -d)
  trap 'rm -rf "$TARGET"' EXIT
  cp -a "$SRC/." "$TARGET/"
fi

PATCHES="0001-strncpy-removed-in-linux-7.2.patch
0002-linux7.4-api-updates.patch"

if [ -n "$REVERT" ]; then
  ORDER=$(printf '%s\n' $PATCHES | awk '{a[NR]=$0} END{for(i=NR;i>=1;i--) print a[i]}')
else
  ORDER="$PATCHES"
fi

for p in $ORDER; do
  printf '  %-56s' "$p"
  if [ -n "$REVERT" ]; then
    # idempotent: skip a patch that is not applied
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

if [ -n "$DRY" ]; then echo "dry-run: broadcom-sta patches apply cleanly"
elif [ -n "$REVERT" ]; then echo "broadcom-sta reverted"
else echo "broadcom-sta patched"; fi
