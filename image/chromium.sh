#!/bin/bash
# chromium: Playwright's Chromium (the one the pinned Playwright MCP drives), for ade on the desktop or headless. Its
# own sandbox stays on where this computer can make a user namespace; where it cannot (Docker's default seccomp on a
# Linux kernel refuses them), it runs with --no-sandbox, the choice Playwright makes for its own launches (README).
set -u
for c in "${PLAYWRIGHT_BROWSERS_PATH:-/opt/ms-playwright}"/chromium-*/chrome-linux*/chrome; do
  [ -x "$c" ] || continue
  if unshare -U true 2> /dev/null; then exec "$c" "$@"; fi
  exec "$c" --no-sandbox "$@"
done
echo "chromium: Playwright's Chromium is not in ${PLAYWRIGHT_BROWSERS_PATH:-/opt/ms-playwright}" >&2; exit 1
