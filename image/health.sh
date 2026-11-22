#!/bin/bash
# ade-computer-health: the image's HEALTHCHECK. Healthy (exit 0) only when the desktop answers (the X display, the XFCE
# session, its panel and its desktop, and the VNC server's RFB greeting on 127.0.0.1:5900) and noVNC answers (vnc.html on port 6080). Otherwise it
# names the first part that does not and exits 1. Each probe waits 3 seconds at most.
set -u
no() { echo "unhealthy: $1"; exit 1; }
timeout 3 xdpyinfo -display :1 > /dev/null 2>&1 || no "the display :1 does not answer"
pgrep -u ade -x xfce4-session > /dev/null || no "the XFCE session is not running"
pgrep -u ade -x xfce4-panel > /dev/null || no "the XFCE panel is not running"
pgrep -u ade -x xfdesktop > /dev/null || no "the XFCE desktop is not running"
greet="$(timeout 3 bash -c 'exec 3<> /dev/tcp/127.0.0.1/5900 && head -c 12 <&3' 2> /dev/null)"
case "$greet" in "RFB 003."*) ;; *) no "the VNC server does not answer" ;; esac
timeout 3 curl -fsS -m 3 -o /dev/null http://127.0.0.1:6080/vnc.html 2> /dev/null || no "noVNC does not answer"
echo healthy
