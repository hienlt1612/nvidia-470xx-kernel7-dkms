#!/bin/sh
# test_broadcom.sh — the broadcom-sta (wl) patch: applies to pristine source and
# removes every live strncpy() call (kernel 7.2 deleted strncpy from the kernel).
set -u
HERE=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
fail=0
note() { printf '  %-58s %s\n' "$1" "$2"; [ "$2" = OK ] || fail=1; }

echo "-- fetching pristine broadcom-sta source --"
if ! (cd "$TMP" && apt-get download broadcom-sta-dkms >/dev/null 2>&1); then
  echo "  SKIP: cannot download broadcom-sta-dkms (offline?)"
  exit 0
fi
dpkg-deb -x "$TMP"/broadcom-sta-dkms_*.deb "$TMP/bc"
BC=$(ls -d "$TMP"/bc/usr/src/broadcom-sta-* | head -1)
note "pristine source extracted" OK

# brace counts BEFORE patching: the file is not balanced to begin with (braces inside
# string literals and comments), so the test compares the delta the patches introduce
OB=$(tr -cd '{' < "$BC/src/wl/sys/wl_linux.c" | wc -c)
OC=$(tr -cd '}' < "$BC/src/wl/sys/wl_linux.c" | wc -c)

# live = strncpy( call sites in .c files only, excluding comment lines.
# Headers are excluded on purpose: they contain conditional compat macros
# (#define strncpy(d,s,n) osl_strncpy(...)) that are not expanded on kernel 7.x.
live_strncpy() {  # $1 = source root
  grep -rnE '(^|[^_[:alnum:]])strncpy[[:space:]]*\(' "$1"/src --include='*.c' 2>/dev/null \
    | grep -vcE ':[[:space:]]*(\*|//|/\*)' || true
}

echo "-- before: live strncpy() calls in *.c --"
before=$(live_strncpy "$BC")
printf '  %-58s %s\n' "strncpy() calls before" "$before"
[ "$before" -eq 5 ] && note "expected 5 strncpy() calls" OK \
                   || note "expected 5 strncpy() calls (got $before)" FAIL

echo "-- applying --"
if "$HERE/scripts/apply-broadcom.sh" "$BC" >"$TMP/a.log" 2>&1; then
  note "apply-broadcom.sh" OK
else
  note "apply-broadcom.sh" FAIL; sed 's/^/      /' "$TMP/a.log"
fi

echo "-- after --"
after=$(live_strncpy "$BC")
printf '  %-58s %s\n' "live strncpy() calls after" "$after"
[ "$after" -eq 0 ] && note "no live strncpy() left in *.c" OK \
                   || note "no live strncpy() left in *.c (got $after)" FAIL

n=$(grep -rn 'strscpy(' "$BC/src" | wc -l)
printf '  %-58s %s\n' "strscpy() calls after" "$n"
[ "$n" -ge 5 ] && note "strscpy() replacements present" OK \
              || note "strscpy() replacements present (got $n)" FAIL

grep -q 'return (d);' "$BC/src/shared/linux_osl.c" \
  && note "osl_strncpy returns char* (strscpy returns ssize_t)" OK \
  || note "osl_strncpy returns char* (strscpy returns ssize_t)" FAIL

echo "-- 7.4 API updates (0002) --"
grep -q 'ndo_eth_ioctl = wl_ioctl' "$BC/src/wl/sys/wl_linux.c" \
  && note "ndo_do_ioctl -> ndo_eth_ioctl guarded" OK \
  || note "ndo_do_ioctl -> ndo_eth_ioctl guarded" FAIL
[ "$(grep -c 'ndo_do_ioctl = wl_ioctl' "$BC/src/wl/sys/wl_linux.c")" -eq 2 ] \
  && note "old ndo_do_ioctl kept in #else branch" OK \
  || note "old ndo_do_ioctl kept in #else branch" FAIL
grep -q 'enum nl80211_key_type type' "$BC/src/wl/sys/wl_cfg80211_hybrid.c" \
  && note "cfg80211 key ops take nl80211_key_type" OK \
  || note "cfg80211 key ops take nl80211_key_type" FAIL
grep -q 'wl_init_rfkill(wl) < 0) {' "$BC/src/wl/sys/wl_linux.c" \
  && note "empty-body ifs are braced" OK \
  || note "empty-body ifs are braced" FAIL

# braces: the patches must not change the file's brace balance (delta, not absolute —
# pristine wl_linux.c already has 5 more '{' than '}' because of braces in strings)
o=$(tr -cd '{' < "$BC/src/wl/sys/wl_linux.c" | wc -c)
c=$(tr -cd '}' < "$BC/src/wl/sys/wl_linux.c" | wc -c)
do_=$((o - OB)); dc=$((c - OC))
[ "$do_" -eq "$dc" ] && note "brace delta balanced (+$do_/{ +$dc/})" OK \
                     || note "brace delta balanced (+$do_/ vs +$dc/})" FAIL

exit $fail
