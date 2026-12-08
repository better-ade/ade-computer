#!/bin/bash
# ade-computer-apps: the desktop apps of this computer, one line each: installed (with its version), or why it is not
# here on this architecture. Read-only.
set -u
ARCH="$(dpkg --print-architecture)"
ver() { dpkg-query -W -f '${Version}' "$1" 2> /dev/null; }
line() { printf '%s: %s\n' "$1" "$2"; }
app() { local v; v="$(ver "$2")"; if [ -n "$v" ]; then line "$1" "installed ($2 $v)"; else line "$1" "missing ($2)"; fi; }
app "Visual Studio Code" code
# Brave is its release zip, not a package: its version from the browser ("Brave Browser 158.1.100.62 ..." is 1.100.62)
v="$(/opt/brave.com/brave/brave --version 2> /dev/null | sed -nE '1s/^Brave Browser [0-9]+\.([0-9]+\.[0-9]+\.[0-9]+).*/\1/p')"
if [ -n "$v" ]; then line "Brave" "installed (brave $v)"; else line "Brave" "missing (/opt/brave.com/brave)"; fi
app "Terminal" xfce4-terminal
if [ "$ARCH" = amd64 ]; then app "ADE terminal" better-terminal
else line "ADE terminal" "not on $ARCH: better-ade/ade-terminal has no Linux $ARCH build (amd64 only)"; fi
app "PuTTY" putty
app "DBeaver Community" dbeaver-ce
app "DB Browser for SQLite" sqlitebrowser
app "psql" postgresql-client
app "mysql" default-mysql-client
app "sqlite3" sqlite3
