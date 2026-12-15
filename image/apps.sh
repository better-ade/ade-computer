#!/bin/bash
# ade-computer-apps: the desktop apps of this computer, one line each: installed (with its version) or missing.
# Read-only.
set -u
ver() { dpkg-query -W -f '${Version}' "$1" 2> /dev/null; }
line() { printf '%s: %s\n' "$1" "$2"; }
app() { local v; v="$(ver "$2")"; if [ -n "$v" ]; then line "$1" "installed ($2 $v)"; else line "$1" "missing ($2)"; fi; }
app "VSCodium" codium
# Chromium is its release archive, not a package: its version from the browser
v="$(/opt/chromium/chrome --version 2> /dev/null | sed -nE '1s/^Chromium ([0-9.]+).*/\1/p')"
if [ -n "$v" ]; then line "Chromium" "installed (chromium $v)"; else line "Chromium" "missing (/opt/chromium)"; fi
app "Terminal" xfce4-terminal
app "ADE terminal" better-terminal
app "PuTTY" putty
app "DBeaver Community" dbeaver-ce
app "DB Browser for SQLite" sqlitebrowser
app "PDF viewer" atril
app "LibreOffice" libreoffice-writer
app "psql" postgresql-client
app "mysql" default-mysql-client
app "sqlite3" sqlite3
