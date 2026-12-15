#!/bin/sh
# test_build_env.sh — unit test for the per-kernel compiler selection in
# scripts/dkms-build-env.conf.  The file is sourced by DKMS with $kernelver set;
# here we emulate that for both kernel families.
set -u
HERE=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
CONF="$HERE/scripts/dkms-build-env.conf"
fail=0
note() { printf '  %-58s %s\n' "$1" "$2"; [ "$2" = OK ] || fail=1; }

[ -f "$CONF" ] && note "dkms-build-env.conf exists" OK || { note "dkms-build-env.conf exists" FAIL; exit 1; }

# the file must be valid POSIX sh
if sh -n "$CONF" 2>/dev/null; then note "parses as POSIX sh" OK; else note "parses as POSIX sh" FAIL; fi

# it must key off $kernelver (the only variable DKMS sets for us)
grep -q 'kernelver' "$CONF" && note "keys off \$kernelver" OK || note "keys off \$kernelver" FAIL

# it must export PATH
grep -q 'export PATH' "$CONF" && note "exports PATH" OK || note "exports PATH" FAIL

# it must not depend on IGNORE_CC_MISMATCH — but ignore lines that merely
# mention it in a comment
live=$(grep -vE '^[[:space:]]*#' "$CONF" | grep -c 'IGNORE_CC_MISMATCH' || true)
[ "$live" -eq 0 ] && note "conf does not rely on IGNORE_CC_MISMATCH" OK \
                  || note "conf does not rely on IGNORE_CC_MISMATCH" FAIL

check_path() {
  kver="$1"; want="$2"   # want = "llvm19" | "default"
  out=$(kernelver="$kver" PATH=/usr/bin:/bin sh -c ". '$CONF'; printf '%s' \"\$PATH\"" 2>/dev/null)
  case "$want" in
    llvm19)
      case "$out" in
        /usr/lib/llvm-19/bin:*) note "kernelver=$kver -> clang 19 first" OK ;;
        *)                      note "kernelver=$kver -> clang 19 first" FAIL ;;
      esac ;;
    default)
      case "$out" in
        /usr/lib/llvm-19/bin:*) note "kernelver=$kver -> default clang (21)" FAIL ;;
        *)                      note "kernelver=$kver -> default clang (21)" OK ;;
      esac ;;
  esac
}

echo "-- selection behaviour --"
check_path "7.3.9-x64v2-xanmod1"   default
check_path "7.4.0-x64v2-xanmod1"   default
check_path "6.18.68-x64v2-xanmod1" llvm19
check_path "6.6.139-antix.1"        llvm19

# a kernelver we have never seen must fall back to the safe (llvm19) branch
check_path ""                        llvm19

exit $fail
