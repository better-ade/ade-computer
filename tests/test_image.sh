#!/bin/bash
# PC1 with real Docker: builds the image and starts computers from it. Runs only when ADE_COMPUTER_IMAGE_TESTS=1 (CI
# sets it); otherwise it prints `skip` and passes. Everything it makes is named ade-computer-test-* and removed at the
# end (ADE_COMPUTER_TEST_KEEP_IMAGE=1 keeps the image tag, to iterate). Ports are published on 127.0.0.1 only.
set -u
cd "$(dirname "$0")/.." || exit 1
if [ "${ADE_COMPUTER_IMAGE_TESTS:-}" != 1 ]; then echo "skip (ADE_COMPUTER_IMAGE_TESTS=1 runs the image tests)"; echo ok; exit 0; fi
command -v docker > /dev/null 2>&1 && docker info > /dev/null 2>&1 || { echo "FAIL docker is not running"; exit 1; }
IMG="${ADE_COMPUTER_TEST_IMAGE:-ade-computer-test-image:pc1}"
S="$$"; CTRS=""; VOLS=""; FAILS=0
TMP="$(mktemp -d "${TMPDIR:-/tmp}/ade-computer-test-XXXXXX")" || exit 1
cleanup() { local c v
  for c in $CTRS; do docker rm -f -v "$c" > /dev/null 2>&1; done
  for v in $VOLS; do docker volume rm -f "$v" > /dev/null 2>&1; done
  [ "${ADE_COMPUTER_TEST_KEEP_IMAGE:-}" = 1 ] || docker image rm "$IMG" > /dev/null 2>&1
  rm -rf "$TMP"; }
trap cleanup EXIT
fail() { echo "FAIL $T: $*"; FAILS=$((FAILS + 1)); }
pass() { echo "ok   $T"; }
pin() { sed -n "s/^$1=//p" image/versions.env; }
# the test's desktop password: a file the container's ade (uid 1000) can read whatever this runner's uid is
PW="test-$(date +%s)-$S"; printf '%s\n' "$PW" > "$TMP/password"; chmod 644 "$TMP/password"
WRONG="wrong-$S-xx"

# run_desk <name> <volume> [docker run args]: a computer on a named home volume, desktop on 127.0.0.1:<free port>, with
# a short health interval so the tests see a change in seconds; FIRST_STATUS is its health right after the start
run_desk() { local n="$1" v="$2"; shift 2; CTRS="$CTRS $n"; VOLS="$VOLS $v"
  docker run -d --name "$n" -v "$v:/home/ade" -p 127.0.0.1::6080 --health-interval 2s --health-retries 2 \
    --health-timeout 5s --health-start-period 90s "$@" "$IMG" > /dev/null || return 1
  FIRST_STATUS="$(docker inspect -f '{{.State.Health.Status}}' "$n" 2> /dev/null)"; }
with_pw_file() { echo "-e ADE_COMPUTER_PASSWORD_FILE=/run/ade-computer/password -v $TMP/password:/run/ade-computer/password:ro"; }
# health_is <name> <status> <seconds>
health_is() { local i=0; while [ "$i" -lt "$3" ]; do
    [ "$(docker inspect -f '{{.State.Health.Status}}' "$1" 2> /dev/null)" = "$2" ] && return 0; sleep 1; i=$((i + 1)); done
  return 1; }
# stopped_within <name> <seconds>: the container has exited
stopped_within() { local i=0; while [ "$i" -lt "$2" ]; do
    [ "$(docker inspect -f '{{.State.Running}}' "$1" 2> /dev/null)" = false ] && return 0; sleep 1; i=$((i + 1)); done
  return 1; }
port_of() { docker port "$1" 6080/tcp | head -1; }
rfb() { docker exec -i "$1" python3 - 127.0.0.1 5900 "$2" < tests/rfb_auth.py 2>&1; }
count() { docker exec "$1" sh -c "$2" 2> /dev/null | tr -d ' '; }
terminals() { count "$1" 'pgrep -c -x xfce4-terminal'; }
xservers() { count "$1" 'pgrep -c -x Xvfb'; }

echo "building $IMG (image/)"
t0="$(date +%s)"
if ! docker build -q -t "$IMG" image > "$TMP/build.log" 2>&1; then tail -40 "$TMP/build.log"; echo "FAIL the image does not build"; exit 1; fi
echo "built in $(( $(date +%s) - t0 ))s; $(docker image inspect -f '{{.Size}}' "$IMG" | awk '{printf "%.0f MB", $1 / 1000000}')"

# the tool checks of AC2, as one shell snippet for a login shell of ade (the image, and install.sh --tools alone)
TOOL_CHECKS='echo "user $(id -un) $(id -u)"
  for t in ade claude git python3 node bun tmux gitleaks gh chromium bat pdftotext pdftoppm chafa; do
    command -v "$t" > /dev/null && echo "has $t" || echo "missing $t"; done
  ade help > /dev/null 2>&1 && echo "ade runs"
  echo "claude $(claude --version 2>&1 | head -1)"; echo "node $(node --version)"; echo "bun $(bun --version)"
  echo "gitleaks $(gitleaks version)"; git --version; tmux -V; gh --version | head -1
  chromium --headless --disable-gpu --dump-dom "data:text/html,<p>ade-headless-ok</p>" 2> /dev/null | grep -o ade-headless-ok'
# tools_ok <output of TOOL_CHECKS> <uid or "any">
tools_ok() { local out="$1" t
  if [ "$2" = any ]; then printf '%s\n' "$out" | grep -q '^user ade ' || fail "the shell does not run as ade"
  else printf '%s\n' "$out" | grep -q "^user ade $2\$" || fail "the shell does not run as ade ($2)"; fi
  t="$(printf '%s\n' "$out" | sed -n 's/^missing //p' | tr '\n' ' ')"; [ -z "$t" ] || fail "not on PATH: $t"
  printf '%s\n' "$out" | grep -q '^ade runs$' || fail "ade does not run"
  printf '%s\n' "$out" | grep -q "^claude $(pin CLAUDE_VERSION)" || fail "claude is not $(pin CLAUDE_VERSION): $(printf '%s\n' "$out" | grep '^claude')"
  printf '%s\n' "$out" | grep -q "^node v$(pin NODE_VERSION)\$" || fail "node is not $(pin NODE_VERSION)"
  printf '%s\n' "$out" | grep -q "^bun $(pin BUN_VERSION)\$" || fail "bun is not $(pin BUN_VERSION)"
  printf '%s\n' "$out" | grep -q "^gitleaks $(pin GITLEAKS_VERSION)" || fail "gitleaks is not $(pin GITLEAKS_VERSION)"
  printf '%s\n' "$out" | grep -q '^ade-headless-ok$' || fail "Chromium does not start headless"; }

image_tools() { T=image_tools; local out f0="$FAILS"
  CTRS="$CTRS ade-computer-test-tools-$S"
  out="$(docker run --rm --name "ade-computer-test-tools-$S" --entrypoint /bin/bash "$IMG" -lc "$TOOL_CHECKS" 2>&1)"
  tools_ok "$out" 1000
  [ "$FAILS" = "$f0" ] && pass; }

# install.sh --tools on a plain ubuntu:24.04 (no Dockerfile, no desktop), twice, then the same tool checks as ade
install_script_alone() { T=install_script_alone; local f0="$FAILS" out base
  base="ubuntu:24.04@$(pin UBUNTU_DIGEST)"; CTRS="$CTRS ade-computer-test-alone-$S"
  out="$(tar -C image -cf - . | docker run -i --rm --name "ade-computer-test-alone-$S" "$base" bash -c '
    mkdir -p /src && tar -xf - -C /src || exit 1
    bash /src/install.sh --tools > /tmp/1.log 2>&1 || { echo "first run failed"; tail -20 /tmp/1.log; exit 1; }
    bash /src/install.sh --tools > /tmp/2.log 2>&1 || { echo "second run failed"; tail -20 /tmp/2.log; exit 1; }
    echo "again: $(grep -c "already installed" /tmp/2.log)"
    grep "uid 1000 is" /tmp/1.log
    for t in Xvfb x11vnc websockify xfce4-session ade-computer-start; do command -v "$t" > /dev/null && echo "desktop $t"; done
    id ubuntu > /dev/null 2>&1 && echo "ubuntu kept"
    runuser -u ade -- bash -lc "$1"' _ "$TOOL_CHECKS" 2>&1)"
  printf '%s\n' "$out" | grep -q 'run failed' && { fail "$(printf '%s\n' "$out" | tail -12)"; return; }
  tools_ok "$out" any
  printf '%s\n' "$out" | grep -Eq '^again: [7-9]$' || fail "a second run fetches the pinned tools again: $(printf '%s\n' "$out" | grep '^again')"
  printf '%s\n' "$out" | grep -q '^ubuntu kept$' || fail "install.sh removed the machine's user ubuntu"
  printf '%s\n' "$out" | grep -q '^desktop ' && fail "--tools installed the desktop: $(printf '%s\n' "$out" | grep '^desktop ' | tr '\n' ' ')"
  [ "$FAILS" = "$f0" ] && pass; }

image_desktop_needs_password() { T=image_desktop_needs_password; local f0="$FAILS" p out ip pid
  # no password: the desktop is refused with a clear line, the container stops, nothing ever listened
  CTRS="$CTRS ade-computer-test-nopw-$S"
  docker run -d --name "ade-computer-test-nopw-$S" -p 127.0.0.1::6080 "$IMG" > /dev/null
  stopped_within "ade-computer-test-nopw-$S" 20 || fail "without a password the container keeps running"
  [ "$(docker inspect -f '{{.State.ExitCode}}' "ade-computer-test-nopw-$S")" = 2 ] || fail "without a password the exit code is not 2"
  docker logs "ade-computer-test-nopw-$S" 2>&1 | grep -q 'no desktop password: give the container ADE_COMPUTER_PASSWORD_FILE' ||
    fail "without a password there is no clear message: $(docker logs "ade-computer-test-nopw-$S" 2>&1 | tail -2)"
  docker logs "ade-computer-test-nopw-$S" 2>&1 | grep -q 'Xvfb\|websockify\|x11vnc' && fail "without a password something of the desktop started"
  # a file that is missing or empty, and a password too short: refused the same way
  CTRS="$CTRS ade-computer-test-badpw-$S ade-computer-test-shortpw-$S"; : > "$TMP/empty"; chmod 644 "$TMP/empty"
  docker run -d --name "ade-computer-test-badpw-$S" -e ADE_COMPUTER_PASSWORD_FILE=/run/ade-computer/password \
    -v "$TMP/empty:/run/ade-computer/password:ro" "$IMG" > /dev/null
  docker run -d --name "ade-computer-test-shortpw-$S" -e ADE_COMPUTER_PASSWORD=short "$IMG" > /dev/null
  stopped_within "ade-computer-test-badpw-$S" 20 && docker logs "ade-computer-test-badpw-$S" 2>&1 | grep -q 'no desktop password' ||
    fail "an empty password file is not refused"
  stopped_within "ade-computer-test-shortpw-$S" 20 && docker logs "ade-computer-test-shortpw-$S" 2>&1 | grep -q 'at least 8 characters' ||
    fail "a short password is not refused"
  # with the file: the desktop comes up, noVNC answers on the published 127.0.0.1 port, VNC wants that password
  # shellcheck disable=SC2046
  run_desk "ade-computer-test-desk-$S" "ade-computer-test-home-$S" $(with_pw_file) || { fail "the desktop did not start"; return; }
  health_is "ade-computer-test-desk-$S" healthy 120 || { fail "the desktop is not healthy: $(docker logs "ade-computer-test-desk-$S" 2>&1 | tail -5)"; return; }
  p="$(port_of "ade-computer-test-desk-$S")"
  case "$p" in 127.0.0.1:*) ;; *) fail "the desktop is not published on 127.0.0.1 only: $p" ;; esac
  curl -fsS -m 5 "http://$p/vnc.html" | grep -q 'noVNC' || fail "noVNC does not answer on $p"
  curl -fsS -m 5 "http://$p/" | grep -q 'vnc.html' || fail "the address alone does not lead to the desktop"
  out="$(rfb "ade-computer-test-desk-$S" "$PW")"
  printf '%s\n' "$out" | grep -qx 'types 2' || fail "VNC does not offer only password authentication: $out"
  printf '%s\n' "$out" | grep -qx 'auth ok' || fail "VNC does not take the password from the file: $out"
  rfb "ade-computer-test-desk-$S" "$WRONG" | grep -qx 'auth failed' || fail "VNC takes a wrong password"
  # VNC itself listens on the container's loopback only; noVNC is the one way in
  ip="$(docker exec "ade-computer-test-desk-$S" hostname -I | awk '{print $1}')"
  docker exec -i "ade-computer-test-desk-$S" python3 - "$ip" 5900 "$PW" < tests/rfb_auth.py > /dev/null 2>&1 &&
    fail "VNC answers on the container's network address"
  docker inspect "ade-computer-test-desk-$S" | grep -q -- "$PW" && fail "docker inspect shows the password"
  # with ADE_COMPUTER_PASSWORD: the same, and the desktop's programs do not inherit the variable
  run_desk "ade-computer-test-envpw-$S" "ade-computer-test-envhome-$S" -e "ADE_COMPUTER_PASSWORD=$PW" || { fail "the env desktop did not start"; return; }
  if health_is "ade-computer-test-envpw-$S" healthy 120; then
    rfb "ade-computer-test-envpw-$S" "$PW" | grep -qx 'auth ok' || fail "VNC does not take the password from ADE_COMPUTER_PASSWORD"
    pid="$(docker exec "ade-computer-test-envpw-$S" pgrep -o -x xfce4-terminal)"
    [ -n "$pid" ] && docker exec "ade-computer-test-envpw-$S" sh -c "tr '\0' '\n' < /proc/$pid/environ" | grep -q '^ADE_COMPUTER_PASSWORD=' &&
      fail "the desktop's programs inherit ADE_COMPUTER_PASSWORD"
  else fail "the desktop with ADE_COMPUTER_PASSWORD is not healthy"; fi
  docker rm -f "ade-computer-test-envpw-$S" > /dev/null 2>&1
  [ "$FAILS" = "$f0" ] && pass; }

image_health() { T=image_health; local f0="$FAILS" d="ade-computer-test-desk-$S" what
  docker image inspect -f '{{json .Config.Healthcheck.Test}}' "$IMG" | grep -q ade-computer-health || fail "the image has no health check"
  [ "$FIRST_STATUS" != healthy ] || fail "the container was healthy before the desktop was up"
  # the health check fails while the desktop (VNC) or noVNC does not answer, and the container turns unhealthy
  for what in x11vnc websockify; do
    docker exec "$d" pkill -STOP -x "$what" || { fail "no $what to stop"; continue; }
    docker exec "$d" ade-computer-health > /dev/null 2>&1 && fail "healthy while $what does not answer"
    health_is "$d" unhealthy 30 || fail "the container does not turn unhealthy while $what does not answer"
    docker exec "$d" pkill -CONT -x "$what"
    health_is "$d" healthy 30 || fail "the container does not turn healthy again after $what answers"
  done
  docker exec "$d" ade-computer-health > /dev/null 2>&1 || fail "the health check fails on a running desktop"
  [ "$FAILS" = "$f0" ] && pass; }

image_start_twice() { T=image_start_twice; local f0="$FAILS" d="ade-computer-test-desk-$S" out
  # the first start opened one terminal running ade
  [ "$(terminals "$d")" = 1 ] || fail "not one terminal on the desktop: $(terminals "$d")"
  [ "$(count "$d" 'pgrep -c -f "^/bin/bash /usr/local/bin/ade-computer-terminal"')" = 1 ] || fail "the terminal does not run ade-computer-terminal"
  docker exec "$d" sh -c 'test -s /tmp/ade-computer/terminal.log && grep -q "^ade " /tmp/ade-computer/terminal.log' ||
    fail "the terminal did not run ade"
  # the start script again, in the running computer: refused, harmless
  out="$(docker exec "$d" ade-computer-start 2>&1)"; [ $? = 0 ] || fail "a second start script exits non-zero: $out"
  printf '%s\n' "$out" | grep -q 'already running' || fail "a second start script does not say the desktop is already running"
  [ "$(xservers "$d")" = 1 ] && [ "$(terminals "$d")" = 1 ] || fail "a second start script started a second desktop"
  health_is "$d" healthy 10 || fail "a second start script broke the desktop"
  # docker restart, then docker stop and docker start: each time one healthy desktop with one terminal
  docker restart -t 10 "$d" > /dev/null || fail "docker restart failed"
  health_is "$d" healthy 120 || fail "not healthy after docker restart: $(docker logs "$d" 2>&1 | tail -3)"
  [ "$(xservers "$d")" = 1 ] && [ "$(terminals "$d")" = 1 ] || fail "after docker restart: $(xservers "$d") X servers, $(terminals "$d") terminals"
  docker stop -t 10 "$d" > /dev/null && docker start "$d" > /dev/null || fail "docker stop and start failed"
  health_is "$d" healthy 120 || fail "not healthy after docker stop and start: $(docker logs "$d" 2>&1 | tail -3)"
  [ "$(xservers "$d")" = 1 ] && [ "$(terminals "$d")" = 1 ] || fail "after docker stop and start: $(xservers "$d") X servers, $(terminals "$d") terminals"
  rfb "$d" "$PW" | grep -qx 'auth ok' || fail "after a restart VNC does not take the password"
  [ "$FAILS" = "$f0" ] && pass; }

image_user_and_home() { T=image_user_and_home; local f0="$FAILS" d="ade-computer-test-desk-$S" bad
  [ "$(docker image inspect -f '{{.Config.User}}' "$IMG")" = ade ] || fail "the image's user is not ade"
  docker image inspect -f '{{json .Config.Volumes}}' "$IMG" | grep -q '"/home/ade"' || fail "/home/ade is not a volume"
  [ "$(docker exec "$d" id -u)" = 1000 ] && [ "$(docker exec "$d" id -un)" = ade ] || fail "docker exec does not run as ade (1000)"
  bad="$(docker exec "$d" ps -eo uid=,comm= | awk '$1 != 1000')"; [ -z "$bad" ] || fail "processes not of ade: $bad"
  bad="$(docker top "$d" -eo pid,uid 2>&1)" || fail "docker top failed: $bad"
  [ "$(printf '%s\n' "$bad" | awk 'NR > 1 && $2 != 1000' | wc -l | tr -d ' ')" = 0 ] || fail "docker top shows a process that is not uid 1000: $bad"
  # the home survives docker rm: a new computer on the same volume finds it, and its desktop comes up on it
  docker exec "$d" sh -c 'echo kept-across-rm > /home/ade/Project/kept.txt' || fail "cannot write in the home"
  docker rm -f "$d" > /dev/null
  # shellcheck disable=SC2046
  run_desk "ade-computer-test-desk2-$S" "ade-computer-test-home-$S" $(with_pw_file) || { fail "the second computer did not start"; return; }
  [ "$(docker exec "ade-computer-test-desk2-$S" cat /home/ade/Project/kept.txt 2> /dev/null)" = kept-across-rm ] || fail "the home did not survive docker rm"
  [ "$(docker exec "ade-computer-test-desk2-$S" stat -c %u /home/ade)" = 1000 ] || fail "the home is not ade's"
  health_is "ade-computer-test-desk2-$S" healthy 120 || fail "a desktop on a used home is not healthy"
  [ "$FAILS" = "$f0" ] && pass; }

# app_process <app>: what pgrep -f finds while that app runs (a function: bash 3.2 cannot parse a case in $(...))
app_process() { case "$1" in code) echo /usr/share/code/code ;; dbeaver) echo dbeaver ;; *) echo "$1" ;; esac; }
image_desktop_apps() { T=image_desktop_apps; local f0="$FAILS" d="ade-computer-test-desk2-$S" out arch app f
  arch="$(docker run --rm --entrypoint dpkg "$IMG" --print-architecture)"
  out="$(docker run --rm --entrypoint /bin/bash "$IMG" -lc '
    code --version 2>&1 | head -1 | sed "s/^/code /"
    sed -n "s/^Exec=/code-exec /p" /usr/share/applications/ade-computer-code.desktop
    dpkg-query -W -f "terminal xfce4-terminal \${Version}\n" xfce4-terminal
    plink -V 2>&1 | head -1 | sed "s/^/plink /"; puttygen --version 2>&1 | head -1 | sed "s/^/puttygen /"
    command -v putty > /dev/null && echo "putty there"
    dpkg-query -W -f "dbeaver \${Version}\n" dbeaver-ce 2>&1; command -v dbeaver > /dev/null && echo "dbeaver there"
    QT_QPA_PLATFORM=offscreen sqlitebrowser --version 2>&1 | grep -m1 -i "DB Browser" | sed "s/^/sqlitebrowser /"
    psql --version | sed "s/^/psql /"; mysql --version | sed "s/^/mysql /"; sqlite3 --version | sed "s/^/sqlite3 /"
    dpkg-query -W -f "ade-terminal \${Version}\n" better-terminal 2>/dev/null; command -v better-terminal > /dev/null && echo "ade-terminal there"
    ade-computer-apps
    for f in /usr/share/applications/ade-computer-*.desktop; do
      desktop-file-validate "$f" > /dev/null 2>&1 && echo "valid ${f##*/}" || echo "invalid ${f##*/}: $(desktop-file-validate "$f" 2>&1 | head -2)"; done
  ' 2>&1)"
  printf '%s\n' "$out" | grep -q "^code $(pin VSCODE_VERSION)\$" || fail "VS Code is not $(pin VSCODE_VERSION): $(printf '%s\n' "$out" | grep '^code')"
  # Electron's own sandbox needs namespaces that Docker's default seccomp refuses on a Linux kernel (CI's runner; Docker
  # Desktop's VM lets them through, so only CI sees the crash): the launcher starts VS Code without it
  printf '%s\n' "$out" | grep -q '^code-exec /usr/share/code/code --no-sandbox ' || fail "VS Code's launcher does not pass --no-sandbox: $(printf '%s\n' "$out" | grep '^code-exec')"
  printf '%s\n' "$out" | grep -q '^terminal xfce4-terminal [0-9]' || fail "the desktop's terminal is not installed"
  printf '%s\n' "$out" | grep -q '^plink plink: Release' && printf '%s\n' "$out" | grep -q '^puttygen puttygen: Release' &&
    printf '%s\n' "$out" | grep -q '^putty there' || fail "PuTTY (putty, plink, puttygen) is not complete"
  printf '%s\n' "$out" | grep -q "^dbeaver $(pin DBEAVER_VERSION)" && printf '%s\n' "$out" | grep -q '^dbeaver there' || fail "DBeaver $(pin DBEAVER_VERSION) is not there"
  printf '%s\n' "$out" | grep -q '^sqlitebrowser .*DB Browser for SQLite' || fail "DB Browser for SQLite does not print its version"
  printf '%s\n' "$out" | grep -q '^psql psql (PostgreSQL)' || fail "psql does not run"
  printf '%s\n' "$out" | grep -Eq '^mysql mysql +Ver' || fail "mysql does not run"
  printf '%s\n' "$out" | grep -Eq '^sqlite3 3\.' || fail "sqlite3 does not run"
  if [ "$arch" = amd64 ]; then
    printf '%s\n' "$out" | grep -q "^ade-terminal $(pin ADE_TERMINAL_VERSION)" && printf '%s\n' "$out" | grep -q '^ade-terminal there' ||
      fail "the ADE terminal $(pin ADE_TERMINAL_VERSION) is not there on amd64"
    printf '%s\n' "$out" | grep -q '^ADE terminal: installed (better-terminal ' || fail "ade-computer-apps does not list the ADE terminal"
  else
    printf '%s\n' "$out" | grep -q '^ade-terminal' && fail "an ADE terminal is there on $arch, which has no build of it"
    printf '%s\n' "$out" | grep -q "^ADE terminal: not on $arch: better-ade/ade-terminal has no Linux $arch build" ||
      fail "on $arch the image does not say it has no ADE terminal: $(printf '%s\n' "$out" | grep -i 'ade terminal')"
  fi
  printf '%s\n' "$out" | grep -q '^invalid' && fail "a .desktop file is not valid: $(printf '%s\n' "$out" | grep '^invalid')"
  [ "$(printf '%s\n' "$out" | grep -c '^valid ade-computer-')" -ge 5 ] || fail "fewer menu entries than the graphical apps"
  # on the running desktop: the launchers are on the Desktop and each graphical app starts as ade from its launcher
  for app in code xfce4-terminal putty dbeaver sqlitebrowser $([ "$arch" = amd64 ] && echo better-terminal); do
    f="/home/ade/Desktop/ade-computer-$app.desktop"
    docker exec "$d" test -x "$f" || { fail "no desktop launcher $f"; continue; }
    docker exec -d "$d" sh -c "exec \$(sed -n 's/^Exec=//p' '$f' | sed 's/ %[A-Za-z]//g') > /tmp/ade-computer/app-$app.log 2>&1"
  done
  sleep 25
  for app in code xfce4-terminal putty dbeaver sqlitebrowser $([ "$arch" = amd64 ] && echo better-terminal); do
    docker exec "$d" pgrep -u ade -f "$(app_process "$app")" > /dev/null ||
      fail "$app did not start on the desktop: $(docker exec "$d" tail -3 "/tmp/ade-computer/app-$app.log" 2> /dev/null)"
  done
  health_is "$d" healthy 30 || fail "the desktop is not healthy with the apps open"
  [ "$FAILS" = "$f0" ] && pass; }

image_no_secret() { T=image_no_secret; local f0="$FAILS" x="ade-computer-test-scan-$S" d bad conf
  conf="$(cat tests/gitleaks-image.toml)"
  # no build argument, and no image variable, that could carry a secret
  bad="$(grep -Ei '^ARG' image/Dockerfile | grep -Ei 'TOKEN|KEY|SECRET|PASS|AUTH|LOGIN|CRED' || true)"; [ -z "$bad" ] || fail "a build argument can carry a secret: $bad"
  bad="$(docker image inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$IMG" | grep -Ei '^[A-Z_]*(TOKEN|SECRET|PASSWORD|API_KEY|OAUTH)[A-Z_]*=' || true)"
  [ -z "$bad" ] || fail "an image variable can carry a secret: $bad"
  # gitleaks (the image's own, as ade) on the build context, on the image's /home, /etc and /opt, and on its history
  tar -C image -cf - . | docker run -i --rm --entrypoint /bin/bash "$IMG" -c \
    'mkdir -p /tmp/s && tar -xf - -C /tmp/s && gitleaks dir /tmp/s --no-banner --redact --log-level warn' > "$TMP/gl" 2>&1 ||
    fail "gitleaks finds a secret in the build context: $(tail -5 "$TMP/gl")"
  CTRS="$CTRS $x"; docker create --name "$x" "$IMG" > /dev/null
  for d in home etc opt; do
    docker cp "$x:/$d" - 2> /dev/null | docker run -i --rm --entrypoint /bin/bash "$IMG" -c \
      'printf "%s\n" "$1" > /tmp/gl.toml; mkdir -p /tmp/s && tar -xf - -C /tmp/s 2> /dev/null
       gitleaks dir /tmp/s --config /tmp/gl.toml --no-banner --redact --log-level error --max-target-megabytes 20' _ "$conf" > "$TMP/gl" 2>&1 ||
      fail "gitleaks finds a secret in the image's /$d: $(tail -5 "$TMP/gl")"
  done
  docker history --no-trunc --format '{{.CreatedBy}}' "$IMG" > "$TMP/history"
  docker run -i --rm --entrypoint gitleaks "$IMG" stdin --no-banner --redact --log-level warn < "$TMP/history" > "$TMP/gl" 2>&1 ||
    fail "gitleaks finds a secret in docker history: $(tail -5 "$TMP/gl")"
  grep -Eq 'sk-ant-|ghp_|gho_|github_pat_|AKIA[0-9A-Z]{12}|PRIVATE KEY|xox[abp]-' "$TMP/history" && fail "docker history holds a token or key"
  # no Claude login in the image
  docker run --rm --entrypoint /bin/sh "$IMG" -c 'ls -a /home/ade/.claude/.credentials.json /home/ade/.claude.json 2> /dev/null' | grep -q . &&
    fail "the image holds a Claude login"
  [ "$FAILS" = "$f0" ] && pass; }

image_tools; install_script_alone; image_desktop_needs_password; image_health; image_start_twice; image_user_and_home; image_desktop_apps; image_no_secret
[ "$FAILS" = 0 ] && echo ok
