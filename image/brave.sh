#!/bin/bash
# brave: the Brave browser for ade, from a terminal, the menu and a link alike (the desktop's browser; the agents keep
# Playwright's Chromium). Its sandbox stays on where this computer can make a user namespace; where it cannot (Docker's
# default seccomp on a Linux kernel refuses them), Brave runs without it, and a hostile page then runs as ade (README).
# There is no keyring here: its saved passwords stay in its profile (--password-store=basic).
set -u
if unshare -U true 2> /dev/null; then exec /opt/brave.com/brave/brave-browser --password-store=basic "$@"; fi
exec /opt/brave.com/brave/brave-browser --no-sandbox --password-store=basic "$@"
