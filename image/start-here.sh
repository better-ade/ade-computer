#!/bin/bash
# ade-computer-start-here: what the desktop's "Start here" launcher runs: ade setup (signing in to Claude and GitHub,
# making your hub), then a login shell in the home folder. On a new computer it first waits for Claude Code, which
# ade-computer-start downloads once; after 5 minutes (no internet) it goes on without it.
set -u
cd "$HOME" || exit 1
if [ -f /etc/ade-computer-image ] && [ ! -x /usr/local/bin/claude ]; then
  echo "Claude Code is downloading: once, on a new computer, about 250 MB. ade setup starts when it is here."
  i=0; while [ ! -x /usr/local/bin/claude ] && [ "$i" -lt 300 ]; do i=$((i + 1)); sleep 1; done
  [ -x /usr/local/bin/claude ] || echo "Claude Code is not here yet (/tmp/ade-computer/claude.log says why); it keeps trying."
fi
ade setup
exec bash -l
