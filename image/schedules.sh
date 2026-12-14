#!/bin/bash
# ade-computer-schedules: runs each hub's schedule (the morning briefing, the monitor, the sync and the Telegram chat) on
# a computer with no systemd. Started by ade-computer-start, as ade, never as root; it stays in front until TERM.
# A hub is a state folder ~/.agent-hub/<name>/ in which the hub's `bin/schedule install` recorded its jobs (the file
# schedule/run) and its folder (hub-path). This looks for them every 10 seconds, as install can come long after the
# boot, and keeps one `<hub>/bin/schedule run` for each, its lines in <state folder>/logs/schedule.log. A runner that
# ends is tried again after a minute; one that ends at once again and again, after up to ten, or as soon as install writes
# its record again. A runner still there from before this one was killed is kept, not fought. The hub decides what runs and
# when (its .ade/context/platform.md); this only starts it. On TERM or INT each runner gets TERM, and this waits up to 15
# seconds for them: a runner ends its own jobs.
set -u
say() { echo "ade-computer-schedules: $*"; }
[ "$(id -u)" != 0 ] || { say "never as root"; exit 2; }
EVERY="${ADE_COMPUTER_SCHEDULES_EVERY:-10}"; RETRY="${ADE_COMPUTER_SCHEDULES_RETRY:-60}"
# one row for each state folder seen: its path, the runner's pid (empty: none), when it started, how many runs in a row
# ended within a minute, the time before which it is not tried again, and its record's stamp
DIRS=(); PIDS=(); BEGAN=(); QUICK=(); NEXT=(); SEEN=(); NAP=""
stop() { local i p t=0 left
  trap '' TERM INT; [ -z "$NAP" ] || kill "$NAP" 2> /dev/null
  for p in ${PIDS[@]+"${PIDS[@]}"}; do [ -z "$p" ] || kill -TERM "$p" 2> /dev/null; done
  while [ "$t" -lt 150 ]; do left=""
    for p in ${PIDS[@]+"${PIDS[@]}"}; do [ -z "$p" ] || ! kill -0 "$p" 2> /dev/null || left=1; done
    [ -n "$left" ] || break
    t=$((t + 1)); sleep 0.1; done
  exit 0; }
trap stop TERM INT
# row <state folder>: I = its row, made when it is new
row() { I=0; while [ "$I" -lt "${#DIRS[@]}" ]; do [ "${DIRS[I]}" != "$1" ] || return 0; I=$((I + 1)); done
  DIRS[I]="$1"; PIDS[I]=""; BEGAN[I]=0; QUICK[I]=0; NEXT[I]=0; SEEN[I]=""; }
# stamp <file>: changes each time install replaces it (GNU stat first, then BSD)
stamp() { stat -c '%i %Y' "$1" 2> /dev/null || stat -f '%i %m' "$1" 2> /dev/null; }
# runner <pid>: it runs, and it is a hub's runner (not a program that was given the pid of one that ended)
runner() { case "$(ps -o args= -p "$1" 2> /dev/null)" in *"bin/schedule run") ;; *) return 1 ;; esac; }
# holder <state folder>: the live runner its lock names, unless it is one of ours (a stale lock can name a reused pid)
holder() { local p="" q; [ -f "$1/schedule/lock/pid" ] || return 1
  IFS= read -r p < "$1/schedule/lock/pid"; case "$p" in ""|*[!0-9]*) return 1 ;; esac
  for q in ${PIDS[@]+"${PIDS[@]}"}; do [ "$p" != "$q" ] || return 1; done
  runner "$p" && echo "$p"; }
# ended: the runner of row I is gone; say so and set when it is tried again
ended() { local rc wait_s; wait "${PIDS[I]}" 2> /dev/null; rc=$?; PIDS[I]=""
  if [ $((SECONDS - BEGAN[I])) -lt 60 ]; then QUICK[I]=$((QUICK[I] + 1)); else QUICK[I]=1; fi
  wait_s=$((RETRY * QUICK[I])); [ "$wait_s" -le $((RETRY * 10)) ] || wait_s=$((RETRY * 10))
  NEXT[I]=$((SECONDS + wait_s)); say "${DIRS[I]##*/}: the runner ended (exit $rc)"; }
begin() { local d="${DIRS[I]}" h="" p
  if p="$(holder "$d")"; then PIDS[I]=$p; BEGAN[I]=$SECONDS; say "${d##*/}: its runner is still there, kept"; return 0; fi
  [ -f "$d/hub-path" ] || return 0
  IFS= read -r h < "$d/hub-path" || [ -n "$h" ] || return 0
  case "$h" in /*) ;; *) return 0 ;; esac
  [ -f "$h/bin/schedule" ] && [ -x "$h/bin/schedule" ] || return 0
  mkdir -p "$d/logs" && chmod 700 "$d/logs" || return 0
  ( cd "$h" && exec ./bin/schedule run ) < /dev/null >> "$d/logs/schedule.log" 2>&1 &
  PIDS[I]=$!; BEGAN[I]=$SECONDS; say "${d##*/}: started in $h"; }
while :; do
  for f in "$HOME"/.agent-hub/*/schedule/run; do [ -f "$f" ] || continue; row "${f%/schedule/run}"; s="$(stamp "$f")"
    [ "$s" = "${SEEN[I]}" ] || { SEEN[I]="$s"; QUICK[I]=0; NEXT[I]=0; }; done
  n=${#DIRS[@]}; i=0
  while [ "$i" -lt "$n" ]; do I=$i; i=$((i + 1))
    [ -z "${PIDS[I]}" ] || runner "${PIDS[I]}" || ended
    [ -n "${PIDS[I]}" ] || [ ! -f "${DIRS[I]}/schedule/run" ] || [ "$SECONDS" -lt "${NEXT[I]}" ] || begin; done
  sleep "$EVERY" & NAP=$!; wait "$NAP"
done
