#!/bin/bash
# ade-computer-apps: the desktop apps of this computer, one line each: installed (with its version), or why it is not
# here on this architecture. Read-only.
set -u
ARCH="$(dpkg --print-architecture)"
ver() { dpkg-query -W -f '${Version}' "$1" 2> /dev/null; }
line() { printf '%s: %s\n' "$1" "$2"; }
app() { local v; v="$(ver "$2")"; if [ -n "$v" ]; then line "$1" "installed ($2 $v)"; else line "$1" "missing ($2)"; fi; }
app "Visual Studio Code" code
app "Terminal" xfce4-terminal
if [ "$ARCH" = amd64 ]; then app "ADE terminal" better-terminal
else line "ADE terminal" "not on $ARCH: better-ade/ade-terminal has no Linux $ARCH build (amd64 only)"; fi
app "PuTTY" putty
app "DBeaver Community" dbeaver-ce
app "DB Browser for SQLite" sqlitebrowser
app "psql" postgresql-client
app "mysql" default-mysql-client
app "sqlite3" sqlite3
