#!/bin/bash
# chromium: the open Chromium (ungoogled-chromium) for ade, from a terminal, the menu and a link alike: the desktop's
# browser, and the same one the pinned Playwright MCP drives for the agents. Its sandbox stays on where this computer
# can make a user namespace; where it cannot (Docker's default seccomp on a Linux kernel refuses them), it runs without
# it, and a hostile page then runs as ade (README). It has no Safe Browsing: ungoogled-chromium takes Google's list of
# dangerous sites out, so nothing warns about a known bad page. There is no keyring here: its saved passwords stay in its profile
# (--password-store=basic).
set -u
c=/opt/chromium/chrome
[ -x "$c" ] || { echo "chromium: it is not in ${c%/*}" >&2; exit 1; }
if unshare -U true 2> /dev/null; then exec "$c" --password-store=basic "$@"; fi
exec "$c" --no-sandbox --password-store=basic "$@"
