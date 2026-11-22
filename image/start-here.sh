#!/bin/bash
# ade-computer-start-here: what the desktop's "Start here" launcher runs: ade setup (signing in to Claude and GitHub,
# making your hub), then a login shell in the home folder.
set -u
cd "$HOME" || exit 1
ade setup
exec bash -l
