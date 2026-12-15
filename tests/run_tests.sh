#!/bin/sh
# run_tests.sh — run every test and print a summary. Exit 0 = all passed.
#
#   tests/run_tests.sh            # everything
#   tests/run_tests.sh --quick    # skip the tests that download a source package
set -u
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
QUICK=""
[ "${1:-}" = "--quick" ] && QUICK=1

TESTS="test_patches_structure.sh test_build_env.sh"
if [ -z "$QUICK" ]; then
  TESTS="$TESTS test_apply.sh test_broadcom.sh"
fi

pass=0; failed=0; skipped=0
results=""

for t in $TESTS; do
  printf '\n===== %s =====\n' "$t"
  out=$(sh "$HERE/$t" 2>&1); rc=$?
  printf '%s\n' "$out"
  case "$out" in
    *SKIP:*) skipped=$((skipped+1)); results="$results  SKIP  $t\n" ;;
    *) if [ $rc -eq 0 ]; then
         pass=$((pass+1)); results="$results  PASS  $t\n"
       else
         failed=$((failed+1)); results="$results  FAIL  $t\n"
       fi ;;
  esac
done

printf '\n================ SUMMARY ================\n'
printf '%b' "$results"
printf 'passed=%d failed=%d skipped=%d\n' "$pass" "$failed" "$skipped"

[ "$failed" -eq 0 ] || exit 1
exit 0
