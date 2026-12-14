#!/bin/bash
# ade-computer-start: the computer's desktop, as the container's command (under tini), run as ade, never as root.
#   1. the desktop password: the one line of the file ADE_COMPUTER_PASSWORD_FILE names (the supported route), else
#      ADE_COMPUTER_PASSWORD. At least 8 characters (VNC itself checks only the first 8); refused when it starts with #,
#      contains __, or holds a control character or a second line. Without a usable one nothing starts and nothing
#      listens: one clear line and exit 2. ADE_COMPUTER_PASSWORD is unset before the desktop's programs start, but the
#      container's first process (tini) keeps it in its environment, which any process running as ade can read; the
#      file route does not have that weakness.
#   2. Xvfb on :1 (no TCP), the XFCE session (its autostart opens a terminal running ade), x11vnc on loopback only
#      (127.0.0.1:5900) behind that password (as an -rfbauth file: no sequence in it means anything to x11vnc), and
#      noVNC (websockify, with no directory listings) on port 6080: the one way in. noVNC listens on every interface
#      only inside the image's container (/etc/ade-computer-image), where the launcher publishes 6080 on the host's
#      127.0.0.1; anywhere else it listens on 127.0.0.1:6080 (reach it through an SSH tunnel). It accepts a WebSocket
#      only from an Origin in ADE_COMPUTER_ORIGINS (default: http://127.0.0.1:6080 http://localhost:6080), so a web
#      page from elsewhere cannot try passwords through the owner's browser.
#   3. it stays in front: when any part stops, it stops the rest and exits 1 (Docker's restart policy decides what
#      next); SIGTERM (docker stop) stops them all and exits 0.
#   4. beside the desktop it keeps ade-computer-schedules, which runs the hubs' schedules and Telegram chats (story CT1).
#      It is no part of the desktop: when it ends it is started again and the desktop stays. A stop waits up to 16
#      seconds for it, inside the launcher's 20. In the image it starts only once Claude Code is there (5.): a hub's
#      chat that cannot start Claude a few times gives up for good, and a briefing that fails counts as sent.
#   5. Claude Code is not in the image: the first start downloads it once, at its pinned version and checked against its
#      sha256 (install.sh --claude), trying again until it works. The desktop doesn't wait for it.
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
# characters x11vnc's password files treat specially (# comments, __COMM__, __SKIP__ and the like), and control
# characters, are refused outright, whatever route the password took
case "$pw" in
  "#"*) say "the desktop password must not start with #; the desktop is not started"; exit 2 ;;
  *__*) say "the desktop password must not contain __; the desktop is not started"; exit 2 ;;
esac
[ "$(printf '%s' "$pw" | LC_ALL=C tr -d '[:cntrl:]')" = "$pw" ] || { say "the desktop password must not hold a control character; the desktop is not started"; exit 2; }
if [ -n "${ADE_COMPUTER_PASSWORD_FILE:-}" ] && [ "$(grep -c '' "$ADE_COMPUTER_PASSWORD_FILE")" -gt 1 ]; then
  say "the desktop password file must hold one line; the desktop is not started"; exit 2; fi
# where noVNC listens, and the Origins it accepts a WebSocket from
LISTEN=127.0.0.1:6080; [ -f /etc/ade-computer-image ] && LISTEN=6080
ORIGINS="${ADE_COMPUTER_ORIGINS:-http://127.0.0.1:6080 http://localhost:6080}"
printf '%s' "$ORIGINS" | grep -Eq '^[A-Za-z0-9:/. -]+$' || { say "ADE_COMPUTER_ORIGINS holds something that is not an origin; the desktop is not started"; exit 2; }

export DISPLAY=:1 HOME=/home/ade USER=ade LOGNAME=ade SHELL=/bin/bash
cd "$HOME" || exit 1
mkdir -p "$HOME/Project" "$HOME/Desktop" "$HOME/.config"
# the desktop launchers of the image's apps, on a home that has none yet (a launcher the owner removed stays removed:
# the marker says which were put there once); VSCodium's telemetry off until the owner changes it. A home from
# before 0.1.9 has launchers of Brave and VS Code, which are gone: Brave's goes (Chromium's arrives below), VS Code's
# becomes VSCodium's
rm -f "$HOME/Desktop/ade-computer-brave.desktop"
if grep -qx 'Name=Visual Studio Code' "$HOME/Desktop/ade-computer-code.desktop" 2> /dev/null && [ -f /usr/share/applications/ade-computer-code.desktop ]; then
  cp /usr/share/applications/ade-computer-code.desktop "$HOME/Desktop/ade-computer-code.desktop"; fi
for f in /usr/share/applications/ade-computer-*.desktop; do
  [ -f "$f" ] || continue; b="${f##*/}"
  grep -qxF "$b" "$HOME/.config/ade-computer-launchers" 2> /dev/null && continue
  cp "$f" "$HOME/Desktop/$b" && chmod 755 "$HOME/Desktop/$b" && echo "$b" >> "$HOME/.config/ade-computer-launchers"
done
if [ ! -e "$HOME/.config/VSCodium/User/settings.json" ]; then
  mkdir -p "$HOME/.config/VSCodium/User"
  printf '%s\n' '{' '  "telemetry.telemetryLevel": "off",' '  "workbench.startupEditor": "none"' '}' > "$HOME/.config/VSCodium/User/settings.json"
fi
PIDS=""; NAMES=""; SCHED=""; CLAUDE=""
stop_all() { local p i=0; [ -z "$SCHED" ] || kill "$SCHED" 2> /dev/null; [ -z "$CLAUDE" ] || kill "$CLAUDE" 2> /dev/null
  for p in $PIDS; do kill "$p" 2> /dev/null; done; sleep 1; for p in $PIDS; do kill -9 "$p" 2> /dev/null; done
  while [ -n "$SCHED" ] && kill -0 "$SCHED" 2> /dev/null && [ "$i" -lt 150 ]; do i=$((i + 1)); sleep 0.1; done; }
trap 'stop_all; exit 0' TERM INT
# part <name> <command...>: started in the background with its log in RUN, without the lock
part() { local n="$1"; shift; "$@" > "$RUN/$n.log" 2>&1 9>&- & PIDS="$PIDS $!"; NAMES="$NAMES $n:$!"; }
# the hubs' schedules: its own line, not a part, so its end never takes the desktop down
no_claude_yet() { [ -f /etc/ade-computer-image ] && [ ! -x /usr/local/bin/claude ]; }
schedules() { no_claude_yet && return 0; /usr/local/bin/ade-computer-schedules >> "$RUN/schedules.log" 2>&1 9>&- & SCHED=$!; }
# Claude Code's one download (5. above): not a part either; a longer pause after each failure, up to 5 minutes
claude_code() { no_claude_yet || return 0
  ( n=10; until sudo -n bash /usr/local/lib/ade-computer/install.sh --claude; do sleep "$n"; n=$((n * 2)); [ "$n" -le 300 ] || n=300; done
  ) >> "$RUN/claude.log" 2>&1 9>&- & CLAUDE=$!; }
down() { say "$1; the desktop is going down"; stop_all; exit 1; }

# a stale display from before a docker stop (this script holds the lock, so it is no live desktop of ours)
rm -f /tmp/.X1-lock /tmp/.X11-unix/X1
part Xvfb Xvfb :1 -screen 0 "${ADE_COMPUTER_SCREEN:-1600x900x24}" -nolisten tcp
i=0; until xdpyinfo -display :1 > /dev/null 2>&1; do i=$((i + 1)); [ "$i" -lt 100 ] || down "the virtual display did not start"; sleep 0.1; done
# the VNC password goes to x11vnc as an -rfbauth file (VNC's own format: its first 8 bytes, DES with VNC's fixed key),
# never as an argument; x11vnc reads it at each connection, so it stays, 0600, in RUN
( umask 077; LC_ALL=C; p8="${pw:0:8}"; printf '%s' "$p8" | openssl enc -des-ecb -nopad -K E84AD660C4721AE0 \
    -provider legacy -provider default > "$RUN/vncauth" ) || down "the VNC password file could not be made"
pw=""
part x11vnc x11vnc -display :1 -localhost -rfbport 5900 -rfbauth "$RUN/vncauth" -forever -shared -noxdamage -quiet
part websockify python3 /usr/local/share/ade-computer/novnc-proxy.py --web /usr/share/novnc \
  --auth-plugin ExpectOrigin --auth-source "$ORIGINS" "$LISTEN" 127.0.0.1:5900
part xfce dbus-launch --exit-with-session startxfce4
claude_code
schedules
echo "ade-computer: the desktop is up (noVNC on $LISTEN, password required)"
while :; do
  for np in $NAMES; do kill -0 "${np#*:}" 2> /dev/null || down "${np%%:*} stopped"; done
  { [ -n "$SCHED" ] && kill -0 "$SCHED" 2> /dev/null; } || schedules
  sleep 2 & wait $!
done
