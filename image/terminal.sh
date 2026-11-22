#!/bin/bash
# ade-computer-terminal: what the first terminal on the desktop runs. It says where you are, runs ade (its output is
# also kept in /tmp/ade-computer/terminal.log), then leaves a login shell open.
set -u
cd "$HOME" || exit 1
mkdir -p /tmp/ade-computer
cat <<'TXT'
This is an ADE computer: an isolated Ubuntu desktop in a container. You are ade, with sudo; the container is the wall.
Sign in to Claude here (claude, then /login); the login stays in this computer's home volume.
TXT
{ echo "ade $(date -u +%Y-%m-%dT%H:%M:%SZ)"; ade 2>&1; } | tee /tmp/ade-computer/terminal.log
bash -l
