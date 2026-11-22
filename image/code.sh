#!/bin/bash
# code: VS Code for ade, from a terminal and from the menu alike (the image puts this ahead of /usr/bin/code). Electron's
# sandbox stays on where this computer can make a user namespace; where it cannot (Docker's default seccomp on a Linux
# kernel refuses them), VS Code runs without it, and a hostile page or preview then runs as ade (README).
set -u
if unshare -U true 2> /dev/null; then exec /usr/share/code/bin/code "$@"; fi
exec /usr/share/code/bin/code --no-sandbox "$@"
