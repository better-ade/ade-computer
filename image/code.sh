#!/bin/bash
# code: VSCodium for ade, from a terminal and from the menu alike (the image puts this beside /usr/bin/codium). Electron's
# sandbox stays on where this computer can make a user namespace; where it cannot (Docker's default seccomp on a Linux
# kernel refuses them), VSCodium runs without it, and a hostile page or preview then runs as ade (README).
set -u
if unshare -U true 2> /dev/null; then exec /usr/share/codium/bin/codium "$@"; fi
exec /usr/share/codium/bin/codium --no-sandbox "$@"
