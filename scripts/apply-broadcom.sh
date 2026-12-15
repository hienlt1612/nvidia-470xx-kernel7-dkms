#!/bin/sh
# apply-broadcom.sh — patch broadcom-sta (wl) for kernels that removed strncpy (v7.2+).
#
# Usage:
#   scripts/apply-broadcom.sh /usr/src/broadcom-sta-6.30.223.271 [--dry-run]
set -eu

SRC=""; DRY=""
for a in "$@"; do
  case "$a" in
    --dry-run) DRY="--dry-run" ;;
    -*)        echo "unknown option: $a" >&2; exit 2 ;;
    *)         SRC="$a" ;;
  esac
done
[ -n "$SRC" ] || { echo "usage: $0 <broadcom-sta-source-dir> [--dry-run]" >&2; exit 2; }
[ -f "$SRC/src/wl/sys/wl_linux.c" ] || { echo "$SRC is not a broadcom-sta tree" >&2; exit 2; }

HERE=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
P="$HERE/patches/broadcom-sta/0001-strncpy-removed-in-linux-7.2.patch"

if patch -p1 $DRY -d "$SRC" -i "$P" --no-backup-if-mismatch >/dev/null 2>&1; then
  if [ -n "$DRY" ]; then echo "dry-run: broadcom-sta patch applies cleanly"
  else echo "broadcom-sta patched"; fi
else
  echo "FAILED: broadcom-sta patch does not apply" >&2
  exit 1
fi
