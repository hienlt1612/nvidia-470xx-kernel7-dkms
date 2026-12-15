#!/bin/sh
# apply-buildtime.sh — register a build-time patch with the NVIDIA DKMS package.
#
# Some fixes cannot live in the source tree: they patch code that Debian's own
# patches/NNNN-*.patch series *adds* during the build (dkms.conf PATCH=(...)), so the
# target text does not exist until those have run. Those fixes go into patches/local/
# and are wired in here instead of in apply.sh.
#
# Usage:
#   sudo scripts/apply-buildtime.sh [nvidia-source-dir]     # default: /usr/src/nvidia-tesla-470-*
#
# What it does (both idempotent):
#   1. copies the build-time patch into <src>/patches/   (DKMS resolves PATCH names there)
#   2. appends its filename to dkms.conf's PATCH=(...) list
set -eu

SRC="${1:-}"
if [ -z "$SRC" ]; then
  SRC=$(ls -d /usr/src/nvidia-tesla-470-* 2>/dev/null | head -1 || true)
fi
[ -n "$SRC" ] || { echo "nvidia-tesla-470 source not found under /usr/src" >&2; exit 1; }
[ -f "$SRC/dkms.conf" ] || { echo "$SRC is not an NVIDIA DKMS tree" >&2; exit 2; }
[ "$(id -u)" = 0 ] || { echo "run as root (sudo)" >&2; exit 1; }

HERE=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
NAME="0003-timer-delete-symvers-fallback.patch"
SRC_PATCH="$HERE/patches/local/$NAME"
[ -f "$SRC_PATCH" ] || { echo "missing $SRC_PATCH" >&2; exit 1; }

cp "$SRC_PATCH" "$SRC/patches/$NAME"
chmod 644 "$SRC/patches/$NAME"
echo "copied $NAME -> $SRC/patches/"

if grep -q "$NAME" "$SRC/dkms.conf"; then
  echo "dkms.conf already lists $NAME"
else
  NAME_TO_ADD="$NAME" SRC_CONF="$SRC/dkms.conf" python3 - <<'PY'
import os, re, pathlib
p = pathlib.Path(os.environ["SRC_CONF"]); name = os.environ["NAME_TO_ADD"]
t = p.read_text()
m = re.search(r"^PATCH=\((.*)\)\s*$", t, re.M)
if not m:
    raise SystemExit("PATCH=(...) not found in dkms.conf")
p.write_text(t[:m.start()] + "PATCH=(" + m.group(1).rstrip() + f" {name})" + t[m.end():])
print(f"appended {name} to dkms.conf PATCH=(...)")
PY
fi

bash -n "$SRC/dkms.conf" && echo "dkms.conf syntax OK"
echo "next: dkms install -m nvidia-tesla-470 -v 470.256.02 -k <kernelver> --force"
