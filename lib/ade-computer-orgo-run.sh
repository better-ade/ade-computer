#!/bin/bash
# run.sh <--tools|--all>: copied to an Orgo computer beside install.sh (story PC5) and started detached by
# `ade-computer install --on orgo`. It runs install.sh once, as root (through sudo -n where the user is not root), and
# writes what the launcher's status checks read, in its own folder: pid (this process, the leader of its own group,
# so a run that is given up can be stopped) and status (install.sh's exit status, written whole or not at all).
d="$(cd "$(dirname "$0")" && pwd)" || exit 1
done_() { echo "$1" > "$d/status.tmp" && mv "$d/status.tmp" "$d/status"; exit "$1"; }
echo "$$" > "$d/pid"
case "${1:-}" in --tools|--all) ;; *) echo "run.sh: --tools or --all, nothing else" >&2; done_ 2 ;; esac
[ $# = 1 ] || { echo "run.sh: one argument" >&2; done_ 2; }
if [ "$(id -u)" = 0 ]; then bash "$d/install.sh" "$1"; rc=$?
else sudo -n bash "$d/install.sh" "$1"; rc=$?; fi
done_ "$rc"
