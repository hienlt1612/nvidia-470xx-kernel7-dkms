#!/bin/sh
# test_apply.sh — apply the whole patch set to a PRISTINE source tree and assert
# the resulting content.  Fetches the Debian source .deb into a temp dir (no root,
# no modification of the installed tree).
#
# Skips (exit 0 with SKIP notice) only if the package cannot be downloaded at all,
# e.g. fully offline with an empty apt cache.
set -u
HERE=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
fail=0
note() { printf '  %-58s %s\n' "$1" "$2"; [ "$2" = OK ] || fail=1; }

echo "-- fetching pristine NVIDIA source --"
NV=""
if (cd "$TMP" && apt-get download nvidia-tesla-470-kernel-dkms >/dev/null 2>&1); then
  dpkg-deb -x "$TMP"/nvidia-tesla-470-kernel-dkms_*.deb "$TMP/nv"
  NV=$(ls -d "$TMP"/nv/usr/src/nvidia-tesla-470-* | head -1)
  note "pristine source downloaded + extracted" OK
  PRISTINE=1
else
  # The pinned sid/bookworm repo that carries this package is usually removed after
  # install, so the .deb is often undownloadable. Fall back to the installed tree:
  # it is already patched, so the meaningful check is that --revert dry-runs cleanly
  # and that every content assertion holds on the live tree.
  NV=$(ls -d /usr/src/nvidia-tesla-470-* 2>/dev/null | head -1 || true)
  if [ -n "$NV" ]; then
    note "download unavailable -> using installed tree (already patched)" OK
    PRISTINE=""
  else
    echo "  SKIP: no downloadable source and no installed nvidia-tesla-470 tree"
    exit 0
  fi
fi

if [ -n "${PRISTINE:-}" ]; then
echo "-- applying (must all succeed) --"
if "$HERE/scripts/apply.sh" "$NV" >"$TMP/apply.log" 2>&1; then
  note "apply.sh: 5 upstream + 2 local" OK
else
  note "apply.sh: 5 upstream + 2 local" FAIL
  sed 's/^/      /' "$TMP/apply.log"
fi
fi

echo "-- content assertions --"
P="$NV/patches/0071-backport-nv_vma_start_write-changes-from-570.169.patch"
grep -q 'VMA_LOCK_OFFSET' "$P" && note "0071: VMA_LOCK_OFFSET removed" FAIL \
                               || note "0071: VMA_LOCK_OFFSET removed" OK
grep -q 'VM_REFCNT_EXCLUDE_READERS_FLAG' "$P" && note "0071: uses VM_REFCNT_EXCLUDE_READERS_FLAG" OK \
                                              || note "0071: uses VM_REFCNT_EXCLUDE_READERS_FLAG" FAIL
grep -q '__is_vma_write_locked(vma)' "$P" && note "0071: 1-arg __is_vma_write_locked" OK \
                                          || note "0071: 1-arg __is_vma_write_locked" FAIL
grep -q '__vma_raw_mm_seqnum' "$P" && note "0071: seq via __vma_raw_mm_seqnum" OK \
                                   || note "0071: seq via __vma_raw_mm_seqnum" FAIL

grep -q 'drm_atomic_state_alloc[[:space:]]*drm_atomic_commit_alloc' \
  "$NV/nvidia-drm/nvidia-drm-priv.h" && note "priv.h: >=7.2 shim present" OK \
                                     || note "priv.h: >=7.2 shim present" FAIL
grep -q '#else' "$NV/nvidia-drm/nvidia-drm-priv.h" && note "priv.h: #else branch" OK \
                                                   || note "priv.h: #else branch" FAIL
grep -q 'drm_atomic_state_alloc[[:space:]]*drm_atomic_commit_alloc' \
  "$NV/nvidia-drm/nvidia-drm-helper.c" && note "helper.c: own shim (no priv.h include)" OK \
                                       || note "helper.c: own shim (no priv.h include)" FAIL
grep -q '#include <linux/version.h>' "$NV/nvidia-modeset/nvidia-modeset-linux.c" \
  && note "modeset-linux.c: linux/version.h included" OK \
  || note "modeset-linux.c: linux/version.h included" FAIL
grep -q 'drm_atomic_commit_put' "$NV/nvidia-drm/nvidia-drm-priv.h" \
  && note "priv.h: drm_atomic_state_free -> commit_put" OK \
  || note "priv.h: drm_atomic_state_free -> commit_put" FAIL

echo "-- revert check (patches are reversible) --"
# A dry-run revert is meaningless here: it evaluates every patch against the SAME
# fully-patched tree, so upstream 7.2-part2 sees the local #else block still in
# nvidia-drm-priv.h and reports "Unreversed patch detected".  A real revert must run
# sequentially, and it must never touch the live installed tree -> copy first.
REV="$TMP/rev"
if [ -n "${PRISTINE:-}" ]; then
  REV="$NV"                       # already a throwaway copy
else
  cp -a "$NV" "$REV"
fi
if "$HERE/scripts/apply.sh" "$REV" --revert >"$TMP/rev.log" 2>&1; then
  note "real revert (local first, then upstream)" OK
else
  note "real revert (local first, then upstream)" FAIL
  sed 's/^/      /' "$TMP/rev.log"
fi
if [ -n "${PRISTINE:-}" ]; then
  grep -q 'VMA_LOCK_OFFSET' "$REV/patches/0071-backport-nv_vma_start_write-changes-from-570.169.patch" \
    && note "after revert: Debian 0071 is pristine again" OK \
    || note "after revert: Debian 0071 is pristine again" FAIL
fi

exit $fail
