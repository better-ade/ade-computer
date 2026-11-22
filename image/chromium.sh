#!/bin/bash
# chromium: Playwright's Chromium (the one the pinned Playwright MCP drives), for ade on the desktop or headless.
# --no-sandbox: Chromium's own sandbox needs user namespaces, which Docker's default seccomp profile refuses; the
# container is the wall (the same choice Playwright makes for its own launches).
set -u
for c in "${PLAYWRIGHT_BROWSERS_PATH:-/opt/ms-playwright}"/chromium-*/chrome-linux*/chrome; do
  [ -x "$c" ] && exec "$c" --no-sandbox "$@"; done
echo "chromium: Playwright's Chromium is not in ${PLAYWRIGHT_BROWSERS_PATH:-/opt/ms-playwright}" >&2; exit 1
