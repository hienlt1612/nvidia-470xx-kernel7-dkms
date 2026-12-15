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

exit $fail
