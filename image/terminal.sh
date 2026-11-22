#!/bin/bash
# ade-computer-terminal: what the first terminal on the desktop runs, in the home folder: three lines on where you are
# and what to run first (ade setup), then ade (its offer appears; both kept in /tmp/ade-computer/terminal.log), then a
# login shell.
set -u
cd "$HOME" || exit 1
mkdir -p /tmp/ade-computer
{ cat <<'TXT'
This is an ADE computer: an Ubuntu desktop of its own, with ADE installed.
`ade setup` walks you through signing in to Claude and GitHub and making your hub.
Your sign-ins stay in this computer's home.
TXT
  echo "ade $(date -u +%Y-%m-%dT%H:%M:%SZ)"; ade 2>&1; } | tee /tmp/ade-computer/terminal.log
bash -l
