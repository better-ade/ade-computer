#!/bin/bash
# The verification command for this repo. Runs every tests/test_*.sh; each prints `ok` as its last line, and one line
# per test: `ok   <test>`, `skip <test> ...` or `FAIL <test>: ...`. Prints one line per file with how many tests ran
# and how many were skipped, so a run shows whether the Docker tests ran.
# Tests that need Docker run when ADE_COMPUTER_IMAGE_TESTS=1 (CI sets it); without it they say `skip` and pass.
cd "$(dirname "$0")/.."; rc=0
for f in bin/* image/*.sh tests/*.sh .github/*.sh; do [ -f "$f" ] || continue; bash -n "$f" || { echo "FAIL syntax $f"; rc=1; }; done
for t in tests/test_*.sh; do [ -f "$t" ] || continue
  out="$(bash "$t" 2>&1)"; trc=$?
  ran="$(printf '%s\n' "$out" | grep -c '^ok   [a-z]')"; skipped="$(printf '%s\n' "$out" | grep -c '^skip [a-z]')"
  if [ "$trc" = 0 ] && [ "$(printf '%s\n' "$out" | tail -1)" = ok ]; then echo "ok    ${t#tests/}: $ran ran, $skipped skipped"
  else echo "FAIL  ${t#tests/}: $ran passed, $skipped skipped"; printf '%s\n' "$out" | grep -v '^ok   ' | tail -20; rc=1; fi
done
[ $rc = 0 ] && echo ok; exit $rc
