#!/bin/bash
# The verification command for this repo. Runs every tests/test_*.sh; each prints `ok` as its last line.
# Tests that need Docker run when ADE_COMPUTER_IMAGE_TESTS=1 (CI sets it); without it they say `skip` and pass.
cd "$(dirname "$0")/.."; rc=0
for f in bin/* image/*.sh tests/*.sh; do [ -f "$f" ] || continue; bash -n "$f" || { echo "FAIL syntax $f"; rc=1; }; done
for t in tests/test_*.sh; do [ -f "$t" ] || continue
  if out="$(bash "$t" 2>&1)" && [ "$(printf '%s\n' "$out" | tail -1)" = ok ]; then echo "ok    ${t#tests/}"
  else echo "FAIL  ${t#tests/}"; printf '%s\n' "$out" | tail -20; rc=1; fi
done
[ $rc = 0 ] && echo ok; exit $rc
