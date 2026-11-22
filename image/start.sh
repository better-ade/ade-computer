#!/bin/bash
# ade-computer-start: the computer's desktop, as the container's command (under tini), run as ade, never as root.
#   1. the desktop password: the first line of the file ADE_COMPUTER_PASSWORD_FILE names, else ADE_COMPUTER_PASSWORD
#      (at least 8 characters; VNC itself uses the first 8). Without one nothing starts: one clear line and exit 2.
#      ADE_COMPUTER_PASSWORD is removed from the environment before anything starts, so no program of the desktop has it.
#   2. Xvfb on :1 (no TCP), the XFCE session (its autostart opens a terminal running ade), x11vnc on the container's
#      loopback only (127.0.0.1:5900) behind that password, and noVNC (websockify) on port 6080: the one way in. The
#      launcher publishes 6080 on the host's 127.0.0.1 only.
#   3. it stays in front: when any part stops, it stops the rest and exits 1 (Docker's restart policy decides what
#      next); SIGTERM (docker stop) stops them all and exits 0.
# Run again while a desktop runs (docker exec), it says so and exits 0. A restart after docker stop clears the stale X
# lock first, so it can run any number of times.
set -u
RUN=/tmp/ade-computer
say() { echo "ade-computer: $*" >&2; }
[ "$(id -u)" != 0 ] || { say "the desktop runs as ade, never as root; start the container without --user root"; exit 2; }
umask 022; ( umask 077; mkdir -p "$RUN" && chmod 700 "$RUN" ) || exit 1
# one desktop per computer: the lock is held by this script alone (no part of the desktop inherits it)
exec 9> "$RUN/lock"
flock -n 9 || { say "the desktop is already running"; exit 0; }

pw=""
if [ -n "${ADE_COMPUTER_PASSWORD_FILE:-}" ]; then
  if [ -f "$ADE_COMPUTER_PASSWORD_FILE" ] && [ -r "$ADE_COMPUTER_PASSWORD_FILE" ]; then
    IFS= read -r pw < "$ADE_COMPUTER_PASSWORD_FILE" || true
  else say "ADE_COMPUTER_PASSWORD_FILE names $ADE_COMPUTER_PASSWORD_FILE, which is not a file ade (uid 1000) can read"; fi
elif [ -n "${ADE_COMPUTER_PASSWORD:-}" ]; then pw="$ADE_COMPUTER_PASSWORD"; fi
unset ADE_COMPUTER_PASSWORD
if [ -z "$pw" ]; then
  say "no desktop password: give the container ADE_COMPUTER_PASSWORD_FILE (a file holding it) or ADE_COMPUTER_PASSWORD; the desktop is not started and nothing listens"
  exit 2; fi
[ "${#pw}" -ge 8 ] || { say "the desktop password must be at least 8 characters; the desktop is not started"; exit 2; }

export DISPLAY=:1 HOME=/home/ade USER=ade LOGNAME=ade SHELL=/bin/bash
cd "$HOME" || exit 1
mkdir -p "$HOME/Project" "$HOME/Desktop" "$HOME/.config"
# the desktop launchers of the image's apps, on a home that has none yet (a launcher the owner removed stays removed:
# the marker says which were put there once); VS Code's telemetry off until the owner changes it
for f in /usr/share/applications/ade-computer-*.desktop; do
  [ -f "$f" ] || continue; b="${f##*/}"
  grep -qxF "$b" "$HOME/.config/ade-computer-launchers" 2> /dev/null && continue
  cp "$f" "$HOME/Desktop/$b" && chmod 755 "$HOME/Desktop/$b" && echo "$b" >> "$HOME/.config/ade-computer-launchers"
done
if [ ! -e "$HOME/.config/Code/User/settings.json" ]; then
  mkdir -p "$HOME/.config/Code/User"
  printf '%s\n' '{' '  "telemetry.telemetryLevel": "off",' '  "workbench.startupEditor": "none"' '}' > "$HOME/.config/Code/User/settings.json"
fi
PIDS=""; NAMES=""
stop_all() { local p; for p in $PIDS; do kill "$p" 2> /dev/null; done; sleep 1; for p in $PIDS; do kill -9 "$p" 2> /dev/null; done; }
trap 'stop_all; exit 0' TERM INT
# part <name> <command...>: started in the background with its log in RUN, without the lock
part() { local n="$1"; shift; "$@" > "$RUN/$n.log" 2>&1 9>&- & PIDS="$PIDS $!"; NAMES="$NAMES $n:$!"; }
down() { say "$1; the desktop is going down"; stop_all; exit 1; }

# a stale display from before a docker stop (this script holds the lock, so it is no live desktop of ours)
rm -f /tmp/.X1-lock /tmp/.X11-unix/X1
part Xvfb Xvfb :1 -screen 0 "${ADE_COMPUTER_SCREEN:-1600x900x24}" -nolisten tcp
i=0; until xdpyinfo -display :1 > /dev/null 2>&1; do i=$((i + 1)); [ "$i" -lt 100 ] || down "the virtual display did not start"; sleep 0.1; done
# the VNC password goes to x11vnc as a file it deletes once read (rm:), never as an argument
( umask 077; printf '%s\n' "$pw" > "$RUN/vncpw" ); pw=""
part x11vnc x11vnc -display :1 -localhost -rfbport 5900 -passwdfile "rm:$RUN/vncpw" -forever -shared -noxdamage -quiet
part websockify websockify --web /usr/share/novnc 6080 127.0.0.1:5900
part xfce dbus-launch --exit-with-session startxfce4
echo "ade-computer: the desktop is up (noVNC on port 6080, password required)"
while :; do
  for np in $NAMES; do kill -0 "${np#*:}" 2> /dev/null || down "${np%%:*} stopped"; done
  sleep 2 & wait $!
done
