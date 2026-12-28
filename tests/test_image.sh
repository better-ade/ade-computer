#!/bin/bash
# PC1 with real Docker: builds the image and starts computers from it. Runs only when ADE_COMPUTER_IMAGE_TESTS=1 (CI
# sets it); otherwise it prints `skip` and passes. Everything it makes is named ade-computer-test-* and removed at the
# end (ADE_COMPUTER_TEST_KEEP_IMAGE=1 keeps the image tag, to iterate). Ports are published on 127.0.0.1 only.
set -u
cd "$(dirname "$0")/.." || exit 1
TESTS="image_tools install_script_alone image_desktop_needs_password image_health image_start_twice image_user_and_home image_desktop_apps image_no_secret
  image_has_gemini image_ade_current no_keys_in_image image_browser_default image_schedules
  image_open_only image_browser_extension image_switches_off image_agents_browser image_launchers_move
  image_claude_first_start"
if [ "${ADE_COMPUTER_IMAGE_TESTS:-}" != 1 ]; then
  for t in $TESTS; do echo "skip $t (ADE_COMPUTER_IMAGE_TESTS=1 runs it)"; done; echo ok; exit 0; fi
command -v docker > /dev/null 2>&1 && docker info > /dev/null 2>&1 || { echo "FAIL docker is not running"; exit 1; }
IMG="${ADE_COMPUTER_TEST_IMAGE:-ade-computer-test-image:pc1}"
S="$$"; CTRS=""; VOLS=""; IMGS=""; FAILS=0
TMP="$(mktemp -d "${TMPDIR:-/tmp}/ade-computer-test-XXXXXX")" || exit 1
cleanup() { local c v
  for c in $CTRS; do docker rm -f -v "$c" > /dev/null 2>&1; done
  for v in $VOLS; do docker volume rm -f "$v" > /dev/null 2>&1; done
  for c in $IMGS; do docker image rm "$c" > /dev/null 2>&1; done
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
# claude_here <name> <seconds>: the started computer's one download of Claude Code is done
claude_here() { local i=0; while [ "$i" -lt "$2" ]; do
    docker exec "$1" test -x /usr/local/bin/claude 2> /dev/null && return 0; sleep 1; i=$((i + 1)); done
  return 1; }
port_of() { docker port "$1" 6080/tcp | head -1; }
# no_part_logs <container>: its /tmp/ade-computer holds no part's log (nothing of the desktop started)
no_part_logs() { ! docker cp "$1:/tmp/ade-computer" - 2> /dev/null | tar -tf - 2> /dev/null | grep -q '\.log$'; }
# refused_pw <label> <password> <message>: a computer with that password exits 2 with the message, and nothing started
refused_pw() { local c="ade-computer-test-pw$1-$S"; CTRS="$CTRS $c"
  docker run -d --name "$c" -e "ADE_COMPUTER_PASSWORD=$2" "$IMG" > /dev/null
  stopped_within "$c" 20 && [ "$(docker inspect -f '{{.State.ExitCode}}' "$c")" = 2 ] && docker logs "$c" 2>&1 | grep -q -- "$3" &&
    no_part_logs "$c" || fail "the password '$2' is not refused before anything starts: $(docker logs "$c" 2>&1 | tail -2)"; }
# ws_code <container> <origin>: the HTTP status of a WebSocket upgrade to its noVNC with that Origin ("" for none)
# (the WebSocket key is 16 random bytes, base64, as RFC 6455 asks)
ws_code() { local k; k="$(head -c 16 /dev/urandom | base64)"
  docker exec "$1" curl -s -o /dev/null -w '%{http_code}' -m 3 -H 'Connection: Upgrade' -H 'Upgrade: websocket' \
  -H 'Sec-WebSocket-Version: 13' -H "Sec-WebSocket-Key: $k" ${2:+-H "Origin: $2"} http://127.0.0.1:6080/websockify; }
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
  for t in ade gemini git python3 node bun tmux gitleaks gh chromium bat pdftotext pdftoppm chafa; do
    command -v "$t" > /dev/null && echo "has $t" || echo "missing $t"; done
  ade help > /dev/null 2>&1 && echo "ade runs"
  echo "claude $(claude --version 2>&1 | head -1)"; echo "node $(node --version)"; echo "bun $(bun --version)"
  echo "gitleaks $(gitleaks version)"; git --version; tmux -V; gh --version | head -1
  chromium --headless --disable-gpu --dump-dom "data:text/html,<p>ade-headless-ok</p>" 2> /dev/null | grep -o ade-headless-ok
  echo "marker $(cat /etc/ade-computer 2> /dev/null)"; grep -o "^ADE_VERSION=\"[^\"]*\"" "$(command -v ade)"
  # PC17: each language compiles and runs a small program as ade, with no network
  echo "go-version $(go version 2>&1)"; echo "rust-version $(rustc --version 2>&1)"; echo "java-version $(java --version 2>&1 | head -1)"
  for t in gofmt cargo rustfmt cargo-clippy javac jar pip3 cc; do command -v "$t" > /dev/null || echo "missing $t"; done
  w="$(mktemp -d)" && cd "$w" || exit 1
  printf "package main\nimport \"fmt\"\nfunc main() { fmt.Println(\"go runs\") }\n" > a.go && go run a.go 2>&1
  cargo new -q --vcs none hi 2>&1 && (cd hi && cargo run -q 2>&1 | sed "s/^Hello, world!/rust runs/")
  printf "class A { public static void main(String[] a) { System.out.println(\"java runs\"); } }" > A.java && javac A.java 2>&1 && java -cp . A 2>&1
  python3 -m venv v 2>&1 && v/bin/pip --version > /dev/null 2>&1 && v/bin/python -c "print(\"python runs\")"
  cd / && rm -rf "$w"'
# tools_ok <output of TOOL_CHECKS> <uid or "any">
tools_ok() { local out="$1" t
  if [ "$2" = any ]; then printf '%s\n' "$out" | grep -q '^user ade ' || fail "the shell does not run as ade"
  else printf '%s\n' "$out" | grep -q "^user ade $2\$" || fail "the shell does not run as ade ($2)"; fi
  t="$(printf '%s\n' "$out" | sed -n 's/^missing //p' | tr '\n' ' ')"; [ -z "$t" ] || fail "not on PATH: $t"
  printf '%s\n' "$out" | grep -q '^ade runs$' || fail "ade does not run"
  printf '%s\n' "$out" | grep -q "^node v$(pin NODE_VERSION)\$" || fail "node is not $(pin NODE_VERSION)"
  printf '%s\n' "$out" | grep -q "^bun $(pin BUN_VERSION)\$" || fail "bun is not $(pin BUN_VERSION)"
  printf '%s\n' "$out" | grep -q "^gitleaks $(pin GITLEAKS_VERSION)" || fail "gitleaks is not $(pin GITLEAKS_VERSION)"
  printf '%s\n' "$out" | grep -q '^ade-headless-ok$' || fail "Chromium does not start headless"
  printf '%s\n' "$out" | grep -qx "marker $(tr -d ' \n' < VERSION)" || fail "/etc/ade-computer does not say $(tr -d ' \n' < VERSION): $(printf '%s\n' "$out" | grep '^marker')"
  printf '%s\n' "$out" | grep -qx "ADE_VERSION=\"$(pin ADE_CLI_VERSION)\"" || fail "ade is not the release $(pin ADE_CLI_VERSION): $(printf '%s\n' "$out" | grep ADE_VERSION)"
  printf '%s\n' "$out" | grep -qF "go-version go version go$(pin GO_VERSION) " || fail "go is not $(pin GO_VERSION): $(printf '%s\n' "$out" | grep '^go-version')"
  printf '%s\n' "$out" | grep -qF "rust-version rustc $(pin RUST_VERSION) " || fail "rustc is not $(pin RUST_VERSION): $(printf '%s\n' "$out" | grep '^rust-version')"
  t="$(pin JAVA_VERSION)"; printf '%s\n' "$out" | grep -qF "java-version openjdk ${t%_*} " || fail "java is not ${t%_*}: $(printf '%s\n' "$out" | grep '^java-version')"
  for t in go rust java python; do printf '%s\n' "$out" | grep -qx "$t runs" || fail "a small $t program does not build and run: $(printf '%s\n' "$out" | tail -8)"; done; }

image_tools() { T=image_tools; local out f0="$FAILS"
  CTRS="$CTRS ade-computer-test-tools-$S"
  out="$(docker run --rm --name "ade-computer-test-tools-$S" --entrypoint /bin/bash "$IMG" -lc "$TOOL_CHECKS
    echo \"env \${ADE_NO_CLAUDE_UPDATE:-} \${DISABLE_AUTOUPDATER:-}\"; echo \"java-home \$(\"\$JAVA_HOME/bin/java\" --version 2>&1 | head -1)\"
    case \":\$PATH:\" in *:/home/ade/go/bin:*) echo go-bin-on-path ;; esac; test -e /tmp/node-compile-cache && echo leftover-cache
    test -f /etc/ade-computer-image && echo container-marker" 2>&1)"
  tools_ok "$out" 1000
  printf '%s\n' "$out" | grep -Eq '^claude [0-9]' && fail "Claude Code is in the image: $(printf '%s\n' "$out" | grep '^claude')"
  printf '%s\n' "$out" | grep -q '^java-home openjdk ' || fail "JAVA_HOME has no java"
  printf '%s\n' "$out" | grep -qx 'go-bin-on-path' || fail "what go install makes (~/go/bin) is not on PATH"
  # ade's daily `claude update` and Claude Code's own updater are both off, so the pin holds; nothing of the build stays
  printf '%s\n' "$out" | grep -qx 'env 1 1' || fail "ADE_NO_CLAUDE_UPDATE and DISABLE_AUTOUPDATER are not both 1 in ade's shell"
  docker image inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$IMG" | grep -qx 'ADE_NO_CLAUDE_UPDATE=1' || fail "the image's environment lacks ADE_NO_CLAUDE_UPDATE=1"
  printf '%s\n' "$out" | grep -q '^leftover-cache$' && fail "the build left /tmp/node-compile-cache"
  printf '%s\n' "$out" | grep -q '^container-marker$' || fail "the image has no /etc/ade-computer-image"
  [ "$FAILS" = "$f0" ] && pass; }

# install.sh --tools on a plain ubuntu:24.04 (no Dockerfile, no desktop) that already has a user ade (no sudo rules) and
# a vscode apt source of its own; then a second run with no network at all; then the same tool checks as ade. On a plain
# machine nothing image-only happens (README "Without Docker").
install_script_alone() { T=install_script_alone; local f0="$FAILS" out base c="ade-computer-test-alone-$S" i="ade-computer-test-alone-img:$S"
  base="ubuntu:24.04@$(pin UBUNTU_DIGEST)"; CTRS="$CTRS $c ade-computer-test-alone2-$S"; IMGS="$IMGS $i"
  tar -C image -cf - . | docker run -i --name "$c" "$base" bash -c '
    mkdir -p /src && tar -xf - -C /src || exit 1
    useradd -m -s /bin/bash ade && echo "# the machine'"'"'s own, kept" > /etc/apt/sources.list.d/vscode.list
    bash /src/install.sh --tools > /tmp/1.log 2>&1 || { echo "first run failed"; tail -20 /tmp/1.log; exit 1; }' > "$TMP/alone1" 2>&1 ||
    { fail "$(tail -12 "$TMP/alone1")"; return; }
  docker commit "$c" "$i" > /dev/null || { fail "cannot keep the first run's machine"; return; }
  out="$(docker run --rm --network none --name "ade-computer-test-alone2-$S" "$i" bash -c '
    bash /src/install.sh --tools > /tmp/2.log 2>&1 || { echo "second run failed"; tail -20 /tmp/2.log; exit 1; }
    echo "again: $(grep -c "already installed" /tmp/2.log)"
    for t in Xvfb x11vnc websockify xfce4-session ade-computer-start; do command -v "$t" > /dev/null && echo "desktop $t"; done
    id ubuntu > /dev/null 2>&1 && echo "ubuntu kept"
    test -e /etc/sudoers.d/ade && echo "sudo given to the existing ade"
    test -e /etc/apt/sources.list.d/vscode.list || echo "the vscode source was removed"
    for f in /etc/profile.d/ade-computer.sh /usr/local/bin/chromium /usr/local/bin/code /etc/ade-computer-image /etc/gemini-cli/settings.json \
      /usr/local/share/ade-computer/third-party.txt /etc/chromium/policies/managed/ade-computer.json; do
      test -e "$f" && echo "image-only $f"; done
    ls /usr/share/applications/ade-computer-* > /dev/null 2>&1 && echo "image-only menu entries"
    for f in com.visualstudio.CodeOSS dbeaver-ce putty sqlitebrowser atril libreoffice-writer libreoffice-startcenter; do
      grep -q "^NoDisplay=true" "/usr/share/applications/$f.desktop" 2> /dev/null && echo "menu entries hidden ($f)"; done
    ls /var/lib/apt/lists | grep -q _Packages || echo "apt lists removed"
    chromium() { for c in /opt/ms-playwright/chromium-*/chrome-linux*/chrome; do "$c" --no-sandbox "$@"; return; done; }
    runuser -u ade -- bash -lc "$(declare -f chromium); $1"
    # a Chromium that is not this script'"'"'s is refused, never replaced
    rm -f /opt/chromium/.ade-computer /var/lib/ade-computer/installed/chromium-*; echo mine > /opt/chromium/mine
    bash /src/install.sh --tools > /tmp/3.log 2>&1 && echo "chromium taken over"
    grep -q "/opt/chromium is already there and is not from this script" /tmp/3.log && [ -e /opt/chromium/mine ] && echo "chromium kept"' _ "$TOOL_CHECKS" 2>&1)"
  printf '%s\n' "$out" | grep -q 'run failed' && { fail "$(printf '%s\n' "$out" | tail -12)"; return; }
  tools_ok "$out" any
  printf '%s\n' "$out" | grep -q "^claude $(pin CLAUDE_VERSION)" || fail "claude is not $(pin CLAUDE_VERSION): $(printf '%s\n' "$out" | grep '^claude')"
  printf '%s\n' "$out" | grep -Eq '^again: 1[3-8]$' || fail "a second run, with no network, does not skip what is installed: $(printf '%s\n' "$out" | grep '^again')"
  printf '%s\n' "$out" | grep -qx 'chromium kept' || fail "somebody else's /opt/chromium is not kept: $(printf '%s\n' "$out" | tail -2)"
  printf '%s\n' "$out" | grep -q '^ubuntu kept$' || fail "install.sh removed the machine's user ubuntu"
  printf '%s\n' "$out" | grep -q '^desktop ' && fail "--tools installed the desktop: $(printf '%s\n' "$out" | grep '^desktop ' | tr '\n' ' ')"
  printf '%s\n' "$out" | grep -Eq '^(sudo given|the vscode source|image-only|menu entries hidden|apt lists removed)' &&
    fail "a plain machine was changed beyond the job: $(printf '%s\n' "$out" | grep -E '^(sudo given|the vscode source|image-only|menu entries hidden|apt lists removed)' | tr '\n' ';')"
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
  # every part of the desktop logs to /tmp/ade-computer/<part>.log: after a refusal there is none
  no_part_logs "ade-computer-test-nopw-$S" || fail "without a password a part of the desktop started: $(docker cp "ade-computer-test-nopw-$S:/tmp/ade-computer" - 2> /dev/null | tar -tf - | tr '\n' ' ')"
  # passwords x11vnc's password files would read differently, or that hold control characters: refused, nothing starts
  refused_pw comm 'ab__COMM__cdefghijkl' 'must not contain __'
  refused_pw skip 'abcd__SKIP__efghij' 'must not contain __'
  refused_pw hash '#abcdefghijkl' 'must not start with #'
  refused_pw tab "$(printf 'abcdefgh\tijkl')" 'must not hold a control character'
  printf 'first-line-ok\nsecond-line\n' > "$TMP/twolines"; chmod 644 "$TMP/twolines"; CTRS="$CTRS ade-computer-test-twopw-$S"
  docker run -d --name "ade-computer-test-twopw-$S" -e ADE_COMPUTER_PASSWORD_FILE=/run/ade-computer/password \
    -v "$TMP/twolines:/run/ade-computer/password:ro" "$IMG" > /dev/null
  stopped_within "ade-computer-test-twopw-$S" 20 && docker logs "ade-computer-test-twopw-$S" 2>&1 | grep -q 'must hold one line' &&
    no_part_logs "ade-computer-test-twopw-$S" || fail "a password file of two lines is not refused"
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
  # a WebSocket only from the desktop's own origin (a page elsewhere cannot try passwords); no folder listings
  [ "$(ws_code "ade-computer-test-desk-$S" http://127.0.0.1:6080)" = 101 ] || fail "noVNC refuses its own origin"
  [ "$(ws_code "ade-computer-test-desk-$S" http://attacker.example)" = 403 ] || fail "noVNC accepts a WebSocket from another origin"
  [ "$(ws_code "ade-computer-test-desk-$S" "")" = 403 ] || fail "noVNC accepts a WebSocket without an origin"
  [ "$(docker exec "ade-computer-test-desk-$S" curl -s -o /dev/null -w '%{http_code}' -m 5 http://127.0.0.1:6080/app/)" = 404 ] ||
    fail "noVNC lists a folder"
  # outside the image's container (no /etc/ade-computer-image), noVNC listens on loopback only
  CTRS="$CTRS ade-computer-test-plain-$S"; VOLS="$VOLS ade-computer-test-plainhome-$S"
  docker run -d --name "ade-computer-test-plain-$S" -v "ade-computer-test-plainhome-$S:/home/ade" -e "ADE_COMPUTER_PASSWORD=$PW" \
    --entrypoint /bin/bash "$IMG" -c 'sudo rm -f /etc/ade-computer-image && exec /usr/bin/tini -- /usr/local/bin/ade-computer-start' > /dev/null
  if health_is "ade-computer-test-plain-$S" healthy 120; then
    ip="$(docker exec "ade-computer-test-plain-$S" hostname -I | awk '{print $1}')"
    docker exec "ade-computer-test-plain-$S" curl -fsS -m 3 -o /dev/null "http://$ip:6080/vnc.html" 2> /dev/null && fail "outside the container noVNC answers beyond loopback"
    docker exec "ade-computer-test-plain-$S" curl -fsS -m 3 -o /dev/null http://127.0.0.1:6080/vnc.html || fail "outside the container noVNC does not answer on loopback"
    docker logs "ade-computer-test-plain-$S" 2>&1 | grep -q 'noVNC on 127.0.0.1:6080' || fail "the start script does not say it listens on loopback"
  else fail "the desktop without the container marker is not healthy: $(docker logs "ade-computer-test-plain-$S" 2>&1 | tail -3)"; fi
  docker rm -f -v "ade-computer-test-plain-$S" > /dev/null 2>&1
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
  for what in "-x x11vnc" "-f novnc-proxy.py"; do
    # shellcheck disable=SC2086
    docker exec "$d" pkill -STOP $what || { fail "no $what to stop"; continue; }
    docker exec "$d" ade-computer-health > /dev/null 2>&1 && fail "healthy while $what does not answer"
    health_is "$d" unhealthy 30 || fail "the container does not turn unhealthy while $what does not answer"
    # shellcheck disable=SC2086
    docker exec "$d" pkill -CONT $what
    health_is "$d" healthy 30 || fail "the container does not turn healthy again after $what answers"
  done
  docker exec "$d" ade-computer-health > /dev/null 2>&1 || fail "the health check fails on a running desktop"
  # a desktop without its panel and its desktop process is not healthy; a restart brings it back
  docker exec "$d" sh -c 'pkill -x xfdesktop; pkill -x xfce4-panel; sleep 0.5; ade-computer-health' > /dev/null 2>&1 &&
    fail "healthy without the XFCE panel and desktop"
  docker restart -t 10 "$d" > /dev/null; health_is "$d" healthy 120 || fail "not healthy again after a restart"
  [ "$FAILS" = "$f0" ] && pass; }

image_start_twice() { T=image_start_twice; local f0="$FAILS" d="ade-computer-test-desk-$S" out x w
  # the first start opened one terminal running ade
  [ "$(terminals "$d")" = 1 ] || fail "not one terminal on the desktop: $(terminals "$d")"
  [ "$(count "$d" 'pgrep -c -f "^/bin/bash /usr/local/bin/ade-computer-terminal"')" = 1 ] || fail "the terminal does not run ade-computer-terminal"
  docker exec "$d" sh -c 'test -s /tmp/ade-computer/terminal.log && grep -q "^ade " /tmp/ade-computer/terminal.log' ||
    fail "the terminal did not run ade"
  # the welcome: three lines, naming ade setup (not ade hub new, which needs a GitHub sign-in first)
  out="$(docker exec "$d" head -3 /tmp/ade-computer/terminal.log)"
  printf '%s\n' "$out" | grep -q '^`ade setup` walks you through signing in to Claude and GitHub and making your hub\.$' &&
    printf '%s\n' "$out" | grep -q "^Your sign-ins stay in this computer's home\.$" || fail "the welcome is not the three lines: $out"
  docker exec "$d" grep -q 'ade hub new' /usr/local/bin/ade-computer-terminal && fail "the welcome still names ade hub new"
  # not maximised, and away from the left edge, where the remote-desktop page's side handle sits
  out="$(docker exec "$d" sh -c 'DISPLAY=:1 xwininfo -root -tree' | grep '"ADE": ("xfce4-terminal"' | head -1)"
  x="$(printf '%s' "$out" | awk '{print $NF}' | cut -d+ -f2)"; w="$(printf '%s' "$out" | grep -o '[0-9]*x[0-9]*+' | head -1 | cut -dx -f1)"
  [ -n "$x" ] && [ "$x" -ge 40 ] && [ -n "$w" ] && [ "$w" -lt 1500 ] || fail "the first terminal is not clear of the left edge, unmaximised: $out"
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
  # Claude Code's download is root's (install.sh --claude, through sudo), once; after it every process is ade's
  claude_here "$d" 300 || fail "Claude Code did not arrive: $(docker exec "$d" tail -3 /tmp/ade-computer/claude.log 2>&1)"; sleep 3
  # (docker's own start of an exec, runc:[...], is root for a moment: tests/not_ade.awk leaves it out, PC25)
  bad="$(docker exec "$d" ps -eo uid=,comm= | awk -f tests/not_ade.awk)"; [ -z "$bad" ] || fail "processes not of ade: $bad"
  bad="$(docker top "$d" -eo pid,uid,comm 2>&1)" || fail "docker top failed: $bad"
  [ "$(printf '%s\n' "$bad" | awk 'NR > 1 { print $2, $3 }' | awk -f tests/not_ade.awk | wc -l | tr -d ' ')" = 0 ] || fail "docker top shows a process that is not uid 1000: $bad"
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
app_process() { case "$1" in code) echo /usr/share/codium/codium ;; chromium) echo /opt/chromium/chrome ;; dbeaver) echo dbeaver ;; start-here) echo ade-computer-start-here ;; *) echo "$1" ;; esac; }
image_desktop_apps() { T=image_desktop_apps; local f0="$FAILS" d="ade-computer-test-desk2-$S" out app f
  out="$(docker run --rm --entrypoint /bin/bash "$IMG" -lc '
    code --version 2>&1 | head -1 | sed "s/^/code /"
    sed -n "s/^Exec=/code-exec /p" /usr/share/applications/ade-computer-code.desktop
    sed -n "s/^Exec=/start-here-exec /p" /usr/share/applications/ade-computer-start-here.desktop
    readlink -f "$(command -v code)" | sed "s/^/code-path /"
    dpkg-query -W -f "terminal xfce4-terminal \${Version}\n" xfce4-terminal
    plink -V 2>&1 | head -1 | sed "s/^/plink /"; puttygen --version 2>&1 | head -1 | sed "s/^/puttygen /"
    command -v putty > /dev/null && echo "putty there"
    dpkg-query -W -f "dbeaver \${Version}\n" dbeaver-ce 2>&1; command -v dbeaver > /dev/null && echo "dbeaver there"
    QT_QPA_PLATFORM=offscreen sqlitebrowser --version 2>&1 | grep -m1 -i "DB Browser" | sed "s/^/sqlitebrowser /"
    psql --version | sed "s/^/psql /"; mysql --version | sed "s/^/mysql /"; sqlite3 --version | sed "s/^/sqlite3 /"
    redis-cli --version | sed "s/^/redis-cli /"; command -v redis-server > /dev/null && echo "redis-server there"
    dpkg-query -W -f "ade-terminal \${Version}\n" better-terminal 2>/dev/null; command -v better-terminal > /dev/null && echo "ade-terminal there"
    atril --version 2>&1 | head -1 | sed "s/^/atril /"; soffice --version 2>&1 | head -1 | sed "s/^/soffice /"
    w="$(mktemp -d)"; printf "ade office converts this note\n" > "$w/note.txt"; echo "office-user $(id -un)"
    timeout 120 soffice --headless --convert-to pdf --outdir "$w" "$w/note.txt" > "$w/convert.log" 2>&1 || echo "convert failed: $(tail -2 "$w/convert.log")"
    pdftotext "$w/note.pdf" - 2>&1 | tr -s " \n\f" " " | sed "s/ *$//; s/^/pdf-text /"; echo
    for m in application/pdf application/vnd.oasis.opendocument.text application/vnd.openxmlformats-officedocument.wordprocessingml.document \
      application/vnd.oasis.opendocument.spreadsheet application/vnd.openxmlformats-officedocument.spreadsheetml.sheet \
      application/vnd.oasis.opendocument.presentation application/vnd.openxmlformats-officedocument.presentationml.presentation; do
      echo "default $m $(xdg-mime query default "$m")"; done
    for f in atril libreoffice-writer libreoffice-calc libreoffice-impress; do
      p="$(sed -n "s/^Exec=\([^ ]*\).*/\1/p" "/usr/share/applications/ade-computer-$f.desktop" 2> /dev/null)"
      [ -n "$p" ] && command -v "$p" > /dev/null && echo "exec-on-path $f"; done
    for f in atril libreoffice-writer libreoffice-calc libreoffice-impress libreoffice-draw libreoffice-startcenter; do
      grep -qx "NoDisplay=true" "/usr/share/applications/$f.desktop" 2> /dev/null && echo "hidden $f"; done
    ade-computer-apps
    for f in /usr/share/applications/ade-computer-*.desktop; do
      desktop-file-validate "$f" > /dev/null 2>&1 && echo "valid ${f##*/}" || echo "invalid ${f##*/}: $(desktop-file-validate "$f" 2>&1 | head -2)"; done
  ' 2>&1)"
  printf '%s\n' "$out" | grep -q "^code $(pin VSCODIUM_VERSION)\$" || fail "VSCodium is not $(pin VSCODIUM_VERSION): $(printf '%s\n' "$out" | grep '^code')"
  # Electron's own sandbox needs namespaces that Docker's default seccomp refuses on a Linux kernel (CI's runner; Docker
  # Desktop's VM lets them through): the menu entry and `code` typed in a terminal go through one wrapper, which drops
  # the sandbox only where a user namespace cannot be made (checked on the running process below)
  printf '%s\n' "$out" | grep -qx 'code-exec /usr/local/bin/code --password-store=basic %F' || fail "VSCodium's launcher is not the wrapper: $(printf '%s\n' "$out" | grep '^code-exec')"
  printf '%s\n' "$out" | grep -qx 'code-path /usr/local/bin/code' || fail "code typed in a terminal is not the wrapper: $(printf '%s\n' "$out" | grep '^code-path')"
  printf '%s\n' "$out" | grep -q '^start-here-exec xfce4-terminal .*--command=/usr/local/bin/ade-computer-start-here$' || fail "no Start here launcher running ade setup"
  docker run --rm --entrypoint grep "$IMG" -qx 'ade setup' /usr/local/bin/ade-computer-start-here || fail "Start here does not run ade setup"
  printf '%s\n' "$out" | grep -q '^terminal xfce4-terminal [0-9]' || fail "the desktop's terminal is not installed"
  printf '%s\n' "$out" | grep -q '^plink plink: Release' && printf '%s\n' "$out" | grep -q '^puttygen puttygen: Release' &&
    printf '%s\n' "$out" | grep -q '^putty there' || fail "PuTTY (putty, plink, puttygen) is not complete"
  printf '%s\n' "$out" | grep -q "^dbeaver $(pin DBEAVER_VERSION)" && printf '%s\n' "$out" | grep -q '^dbeaver there' || fail "DBeaver $(pin DBEAVER_VERSION) is not there"
  printf '%s\n' "$out" | grep -q '^sqlitebrowser .*DB Browser for SQLite' || fail "DB Browser for SQLite does not print its version"
  printf '%s\n' "$out" | grep -q '^psql psql (PostgreSQL)' || fail "psql does not run"
  printf '%s\n' "$out" | grep -Eq '^mysql mysql +Ver' || fail "mysql does not run"
  printf '%s\n' "$out" | grep -Eq '^sqlite3 3\.' || fail "sqlite3 does not run"
  # PC14: the Redis client, no server
  printf '%s\n' "$out" | grep -Eq '^redis-cli redis-cli [0-9]+\.[0-9]+' || fail "redis-cli does not run"
  printf '%s\n' "$out" | grep -q '^redis-server there' && fail "redis-server is on PATH"
  # PC12: the ADE terminal on every architecture
  printf '%s\n' "$out" | grep -q "^ade-terminal $(pin ADE_TERMINAL_VERSION)" && printf '%s\n' "$out" | grep -q '^ade-terminal there' ||
    fail "the ADE terminal $(pin ADE_TERMINAL_VERSION) is not there"
  printf '%s\n' "$out" | grep -q '^ADE terminal: installed (better-terminal ' || fail "ade-computer-apps does not list the ADE terminal: $(printf '%s\n' "$out" | grep '^ADE terminal')"
  # PC15: a PDF viewer (Atril) and LibreOffice (Writer, Calc, Impress); a document converts as ade; each has
  # its own valid menu entry in place of the package's, and opens its documents
  printf '%s\n' "$out" | grep -Eq '^atril .*[0-9]+\.[0-9]+' || fail "atril --version prints no version: $(printf '%s\n' "$out" | grep '^atril' | cut -c1-200)"
  printf '%s\n' "$out" | grep -Eq '^soffice LibreOffice [0-9]+\.[0-9]+' || fail "soffice --version is not LibreOffice <version>: $(printf '%s\n' "$out" | grep '^soffice' | cut -c1-200)"
  printf '%s\n' "$out" | grep -q '^PDF viewer: installed (atril ' || fail "ade-computer-apps does not list the PDF viewer: $(printf '%s\n' "$out" | grep '^PDF viewer')"
  printf '%s\n' "$out" | grep -q '^LibreOffice: installed (libreoffice-writer ' || fail "ade-computer-apps does not list LibreOffice: $(printf '%s\n' "$out" | grep '^LibreOffice')"
  printf '%s\n' "$out" | grep -qx 'office-user ade' || fail "the document is not converted as ade"
  printf '%s\n' "$out" | grep -qx 'pdf-text ade office converts this note' ||
    fail "soffice does not turn a .txt into a PDF that pdftotext reads back: $(printf '%s\n' "$out" | grep -E '^(convert failed|pdf-text)' | cut -c1-200)"
  for f in atril libreoffice-writer libreoffice-calc libreoffice-impress; do
    printf '%s\n' "$out" | grep -qxF "valid ade-computer-$f.desktop" || fail "no valid menu entry ade-computer-$f.desktop"
    printf '%s\n' "$out" | grep -qx "exec-on-path $f" || fail "the menu entry ade-computer-$f.desktop runs nothing on PATH"; done
  # the packages' own entries are hidden, Draw's and the Start Center's too (Impress pulls Draw in; neither is offered)
  for f in atril libreoffice-writer libreoffice-calc libreoffice-impress libreoffice-draw libreoffice-startcenter; do
    printf '%s\n' "$out" | grep -qx "hidden $f" || fail "the package's own menu entry $f.desktop is not hidden"; done
  while read -r m f; do
    printf '%s\n' "$out" | grep -qxF "default $m ade-computer-$f.desktop" || fail "$m does not open in ade-computer-$f.desktop: $(printf '%s\n' "$out" | grep -F "default $m ")"
  done <<'EOF'
application/pdf atril
application/vnd.oasis.opendocument.text libreoffice-writer
application/vnd.openxmlformats-officedocument.wordprocessingml.document libreoffice-writer
application/vnd.oasis.opendocument.spreadsheet libreoffice-calc
application/vnd.openxmlformats-officedocument.spreadsheetml.sheet libreoffice-calc
application/vnd.oasis.opendocument.presentation libreoffice-impress
application/vnd.openxmlformats-officedocument.presentationml.presentation libreoffice-impress
EOF
  printf '%s\n' "$out" | grep -q '^invalid' && fail "a .desktop file is not valid: $(printf '%s\n' "$out" | grep '^invalid')"
  [ "$(printf '%s\n' "$out" | grep -c '^valid ade-computer-')" -ge 5 ] || fail "fewer menu entries than the graphical apps"
  claude_here "$d" 300 || fail "Claude Code did not arrive, and Start here waits for it"
  # on the running desktop: the launchers are on the Desktop and each graphical app starts as ade from its launcher
  for app in code xfce4-terminal putty dbeaver sqlitebrowser start-here chromium better-terminal; do
    f="/home/ade/Desktop/ade-computer-$app.desktop"
    docker exec "$d" test -x "$f" || { fail "no desktop launcher $f"; continue; }
    docker exec -d "$d" sh -c "exec \$(sed -n 's/^Exec=//p' '$f' | sed 's/ %[A-Za-z]//g') > /tmp/ade-computer/app-$app.log 2>&1"
  done
  sleep 25
  for app in code xfce4-terminal putty dbeaver sqlitebrowser start-here chromium better-terminal; do
    docker exec "$d" pgrep -u ade -f "$(app_process "$app")" > /dev/null ||
      fail "$app did not start on the desktop: $(docker exec "$d" tail -3 "/tmp/ade-computer/app-$app.log" 2> /dev/null)"
  done
  docker exec "$d" pgrep -u ade -fx 'bash /usr/local/bin/ade setup|/bin/bash /usr/local/bin/ade setup' > /dev/null || fail "Start here is not running ade setup"
  # VSCodium's and Chromium's sandbox: dropped exactly when this computer cannot make a user namespace
  if docker exec "$d" unshare -U true 2> /dev/null; then
    docker exec "$d" pgrep -u ade -f '/usr/share/codium/codium .*--no-sandbox' > /dev/null && fail "VSCodium runs without its sandbox where a user namespace works"
    docker exec "$d" pgrep -u ade -f '/opt/chromium/chrome .*--no-sandbox' > /dev/null && fail "Chromium runs without its sandbox where a user namespace works"
  else
    docker exec "$d" pgrep -u ade -f '/usr/share/codium/codium .*--no-sandbox' > /dev/null || fail "VSCodium runs with a sandbox that cannot work here"
    docker exec "$d" pgrep -u ade -f '/opt/chromium/chrome .*--no-sandbox' > /dev/null || fail "Chromium runs with a sandbox that cannot work here"
  fi
  health_is "$d" healthy 30 || fail "the desktop is not healthy with the apps open"
  [ "$FAILS" = "$f0" ] && pass; }

image_no_secret() { T=image_no_secret; local f0="$FAILS" x="ade-computer-test-scan-$S" d bad conf
  conf="$(cat tests/gitleaks-image.toml)"
  # no build argument, and no image variable, that could carry a secret
  bad="$(grep -Ei '^ARG' image/Dockerfile | grep -Ei 'TOKEN|KEY|SECRET|PASS|AUTH|LOGIN|CRED' || true)"; [ -z "$bad" ] || fail "a build argument can carry a secret: $bad"
  bad="$(docker image inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "$IMG" | grep -Ei '^[A-Z_]*(TOKEN|SECRET|PASSWORD|API_KEY|OAUTH)[A-Z_]*=' || true)"
  [ -z "$bad" ] || fail "an image variable can carry a secret: $bad"
  # gitleaks (the image's own, as ade) on the build context, on the image's whole filesystem, and on its history
  tar -C image -cf - . | docker run -i --rm --entrypoint /bin/bash "$IMG" -c \
    'mkdir -p /tmp/s && tar -xf - -C /tmp/s && gitleaks dir /tmp/s --no-banner --redact --log-level warn' > "$TMP/gl" 2>&1 ||
    fail "gitleaks finds a secret in the build context: $(tail -5 "$TMP/gl")"
  CTRS="$CTRS $x ade-computer-test-scanfs-$S"; docker create --name "$x" "$IMG" > /dev/null
  # the whole filesystem of one device, scanned in place (nothing copied: a copy of a 5 GB image filled Docker's disk):
  # the image's own gitleaks, as root in a throwaway container, over each top-level folder but /proc, /sys and /dev.
  # A finding counts unless its file is, byte for byte, an installed package's own file (tests/scan_filter.py).
  docker run --rm --name "ade-computer-test-scanfs-$S" --user 0 --network none --entrypoint /bin/bash "$IMG" -c \
    'printf "%s\n" "$1" > /tmp/gl.toml; n=0; reports=""
     for d in /*; do case "$d" in /proc|/sys|/dev) continue ;; esac; [ -d "$d" ] && [ ! -L "$d" ] || continue
       mountpoint -q "$d" && continue
       n=$((n + 1)); reports="$reports /tmp/gl-$n.json"
       gitleaks dir "$d" --config /tmp/gl.toml --no-banner --redact --log-level error --max-target-megabytes 20 \
         --report-format json --report-path "/tmp/gl-$n.json" > /dev/null 2>&1
       case $? in 0|1) ;; *) echo "gitleaks could not scan $d"; exit 2 ;; esac
     done
     [ "$n" -ge 5 ] || { echo "only $n folders scanned"; exit 2; }
     python3 -c "$2" $reports' _ "$conf" "$(cat tests/scan_filter.py)" > "$TMP/gl" 2>&1 ||
    fail "gitleaks finds a secret in the image's filesystem: $(tail -5 "$TMP/gl")"
  # the same scan does find a token planted in a new file and one added to a package's file (the token is made here,
  # in a throwaway container; it is nobody's)
  docker run --rm --name "ade-computer-test-scanfs-$S" --user 0 --network none --entrypoint /bin/bash "$IMG" -c \
    'printf "%s\n" "$1" > /tmp/gl.toml; f="$(grep -m1 -o "usr/share/doc/[^ ]*copyright" /var/lib/dpkg/info/tini.md5sums)"
     t="gh""p_$(echo planted | sha256sum | cut -c1-36)"; echo "token = \"$t\"" > /usr/share/planted.txt; echo "token = \"$t\"" >> "/$f"
     gitleaks dir /usr/share --config /tmp/gl.toml --no-banner --redact --log-level error --max-target-megabytes 20 \
       --report-format json --report-path /tmp/gl.json > /dev/null 2>&1
     python3 -c "$2" /tmp/gl.json > /tmp/out; rc=$?; cat /tmp/out
     [ "$rc" = 1 ] && grep -q " /usr/share/planted.txt:" /tmp/out && grep -q " /$f:" /tmp/out && ! grep -q "$t" /tmp/out' \
    _ "$conf" "$(cat tests/scan_filter.py)" > "$TMP/gl" 2>&1 || fail "the filesystem scan misses a planted token, or prints it: $(tail -5 "$TMP/gl" | cut -c1-200)"
  # ADE Browser's public key is allowed in its manifest and nothing else is: a key planted in the same file, and the
  # public key's own shape under another path, are both found
  docker run --rm --name "ade-computer-test-scanext-$S" --user 0 --network none --entrypoint /bin/bash "$IMG" -c \
    'printf "%s\n" "$1" > /tmp/gl.toml; m=/opt/ade-browser-extension/manifest.json; k="$(echo planted | sha256sum | cut -c1-40)"
     scan() { gitleaks dir "$1" --config /tmp/gl.toml --no-banner --redact --log-level error --report-format json --report-path /tmp/gl.json > /dev/null 2>&1
       python3 -c "$2" /tmp/gl.json; }
     scan /opt/ade-browser-extension "$2" || { echo "the manifest as built is refused"; exit 1; }
     mkdir /tmp/other && cp "$m" /tmp/other/ && scan /tmp/other "$2" > /tmp/out && { echo "the key is allowed in another file"; exit 1; }
     sed -i "s/^{/{ \"api_key\": \"$k\",/" "$m" && grep -q "$k" "$m" || { echo "nothing planted"; exit 1; }
     scan /opt/ade-browser-extension "$2" > /tmp/out && { echo "a planted key is allowed"; exit 1; }
     cat /tmp/out; grep -q " $m:1$" /tmp/out && ! grep -q "$k" /tmp/out' \
    _ "$conf" "$(cat tests/scan_filter.py)" > "$TMP/gl" 2>&1 || fail "the extension's manifest is not scanned as it should be: $(tail -5 "$TMP/gl" | cut -c1-200)"
  for d in home; do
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

# PC6: the Gemini CLI at its pin, on PATH for ade; its system settings (they override every user's and project's, at
# the path the pinned bundle reads) turn its self-update, its update check and its usage statistics off; none of its
# files is outside the pinned tarball's file list (nothing was fetched or compiled at install, e.g. keytar or node-pty)
image_has_gemini() { T=image_has_gemini; local f0="$FAILS" out v
  v="$(pin GEMINI_CLI_VERSION)"
  out="$(docker run --rm --network none --entrypoint /bin/bash "$IMG" -lc '
    echo "user $(id -un)"; echo "path $(command -v gemini)"
    timeout 60 gemini --version 2>&1 | sed "s/^/version /"
    echo "system-path ${GEMINI_CLI_SYSTEM_SETTINGS_PATH:-unset}"
    p=/usr/local/lib/node_modules/@google/gemini-cli
    grep -rlqF "\"/etc/gemini-cli/settings.json\"" "$p/bundle" && echo "reads /etc/gemini-cli/settings.json"
    [ -s /usr/local/share/ade-computer/gemini-cli.files ] && echo "has file list"
    find "$p" ! -type d -printf "%P\n" | LC_ALL=C sort | LC_ALL=C comm -23 - /usr/local/share/ade-computer/gemini-cli.files | sed "s/^/extra /"
    stat -c "mode %a %U" /etc/gemini-cli/settings.json
    python3 -c "$1" /etc/gemini-cli/settings.json' _ 'import json, sys
d = json.load(open(sys.argv[1])); g = d.get("general", {}); p = d.get("privacy", {})
print("settings", g.get("enableAutoUpdate"), g.get("enableAutoUpdateNotification"), p.get("usageStatisticsEnabled"))' 2>&1)"
  printf '%s\n' "$out" | grep -qx 'user ade' || fail "the shell does not run as ade"
  printf '%s\n' "$out" | grep -qx 'path /usr/local/bin/gemini' || fail "gemini is not on ade's PATH: $(printf '%s\n' "$out" | grep '^path')"
  printf '%s\n' "$out" | grep -qx "version $v" || fail "gemini --version is not $v: $(printf '%s\n' "$out" | grep '^version' | cut -c1-200)"
  printf '%s\n' "$out" | grep -qx 'system-path unset' || fail "GEMINI_CLI_SYSTEM_SETTINGS_PATH moves the system settings: $(printf '%s\n' "$out" | grep '^system-path')"
  printf '%s\n' "$out" | grep -qx 'reads /etc/gemini-cli/settings.json' || fail "the Gemini CLI $v does not read /etc/gemini-cli/settings.json"
  printf '%s\n' "$out" | grep -qx 'mode 644 root' || fail "the settings are not root's, readable by all: $(printf '%s\n' "$out" | grep '^mode')"
  printf '%s\n' "$out" | grep -qx 'settings False False False' || fail "auto-update, the update check or usage statistics are not off: $(printf '%s\n' "$out" | grep -E '^settings|Error' | head -2)"
  printf '%s\n' "$out" | grep -qx 'has file list' || fail "the pinned tarball's file list is missing"
  printf '%s\n' "$out" | grep -q '^extra ' && fail "files outside the pinned tarball are installed: $(printf '%s\n' "$out" | grep '^extra ' | head -5 | tr '\n' ' ')"
  [ "$FAILS" = "$f0" ] && pass; }

# PC6: ade and the ADE terminal report PC6's pins themselves (the ADE terminal on every architecture, PC12)
image_ade_current() { T=image_ade_current; local f0="$FAILS" out
  out="$(docker run --rm --network none --entrypoint /bin/bash "$IMG" -lc '
    echo "arch $(dpkg --print-architecture)"; ade version 2>&1 | sed "s/^/ade-says /"
    dpkg-query -W -f "terminal-says \${Version}\n" better-terminal 2> /dev/null' 2>&1)"
  printf '%s\n' "$out" | grep -qx "ade-says ade $(pin ADE_CLI_VERSION)" || fail "ade is not $(pin ADE_CLI_VERSION): $(printf '%s\n' "$out" | grep '^ade-says')"
  printf '%s\n' "$out" | grep -qx "terminal-says $(pin ADE_TERMINAL_VERSION)" ||
    fail "the ADE terminal on $(printf '%s\n' "$out" | sed -n 's/^arch //p') is not $(pin ADE_TERMINAL_VERSION): $(printf '%s\n' "$out" | grep '^terminal-says')"
  [ "$FAILS" = "$f0" ] && pass; }

# PC6: no provider key and no Gemini credential in the image: no key-shaped variable in the image's shell or ade's login
# shell, no Gemini sign-in in any home, the Gemini settings hold the three settings only. The default rules skip every
# node_modules folder, so the whole-filesystem scan never reads the Gemini CLI: it is scanned here from a copy, every
# file within the scan's size limit; the same scan then finds tokens planted in that copy (made here; nobody's).
no_keys_in_image() { T=no_keys_in_image; local f0="$FAILS" out conf
  conf="$(cat tests/gitleaks-image.toml)"
  out="$(docker run --rm --network none --user 0 --entrypoint /bin/bash "$IMG" -c '
    { env; runuser -u ade -- bash -lc env; } | sed -n "s/=.*//p" | grep -E "API_KEY|TOKEN|SECRET|PASSWORD|OAUTH|CREDENTIALS" | sort -u | sed "s/^/variable /"
    for d in /home/* /root /etc/skel; do [ -e "$d/.gemini" ] && echo "sign-in $d/.gemini"; done
    ls -A /etc/gemini-cli | sed "s/^/etc-gemini /"
    python3 -c "$1" /etc/gemini-cli/settings.json' _ 'import json, sys
def keys(d, at=""):
    for k, v in d.items():
        yield from keys(v, at + k + ".") if isinstance(v, dict) else [at + k]
print("keys", " ".join(sorted(keys(json.load(open(sys.argv[1]))))))' 2>&1)"
  printf '%s\n' "$out" | grep -q '^variable ' && fail "a variable can carry a key: $(printf '%s\n' "$out" | grep '^variable ' | tr '\n' ' ')"
  printf '%s\n' "$out" | grep -q '^sign-in ' && fail "the image holds a Gemini sign-in: $(printf '%s\n' "$out" | grep '^sign-in ' | tr '\n' ' ')"
  [ "$(printf '%s\n' "$out" | grep '^etc-gemini ' | tr '\n' ' ')" = 'etc-gemini settings.json ' ] || fail "/etc/gemini-cli holds more than its settings: $(printf '%s\n' "$out" | grep '^etc-gemini ' | tr '\n' ' ')"
  printf '%s\n' "$out" | grep -qx 'keys general.enableAutoUpdate general.enableAutoUpdateNotification privacy.usageStatisticsEnabled' ||
    fail "the Gemini settings hold more than the three settings: $(printf '%s\n' "$out" | grep -E '^keys|Error' | head -2)"
  docker run --rm --network none --user 0 --entrypoint /bin/bash "$IMG" -c \
    'printf "%s\n" "$1" > /tmp/gl.toml; filter="$2"; mkdir -p /tmp/s && cp -a /usr/local/lib/node_modules/@google/gemini-cli /tmp/s/gemini-cli || exit 2
     big="$(find /tmp/s -type f -size +20M)"; [ -z "$big" ] || { echo "beyond the scan size limit: $big"; exit 2; }
     scan() { gitleaks dir /tmp/s --config /tmp/gl.toml --no-banner --redact --log-level error --max-target-megabytes 20 \
       --report-format json --report-path /tmp/gl.json > /dev/null 2>&1; case $? in 0|1) ;; *) echo "gitleaks could not scan"; exit 2 ;; esac
       python3 -c "$filter" /tmp/gl.json; }
     scan || { echo "found in the Gemini CLI"; exit 1; }
     f="$(grep -l OAUTH_CLIENT_SECRET /tmp/s/gemini-cli/bundle/chunk-*.js | head -1)"; [ -n "$f" ] || { echo "no chunk to plant in"; exit 2; }
     t="gh""p_$(echo planted | sha256sum | cut -c1-36)"; h="$(echo planted-key | sha256sum | cut -c1-40)"
     printf "\ntoken = \"%s\"\nprivateKey = \"%s\";\nOAUTH_CLIENT_SECRET = \"%s\"\n" "$t" "$h" "$h" >> "$f"
     echo "token = \"$t\"" > /tmp/s/gemini-cli/planted.txt
     scan > /tmp/out; rc=$?; cat /tmp/out
     [ "$rc" = 1 ] && [ "$(grep -c " $f:" /tmp/out)" = 3 ] && grep -q " /tmp/s/gemini-cli/planted.txt:" /tmp/out && ! grep -q "$t\|$h" /tmp/out ||
       { echo "the scan misses a planted token, or prints it"; exit 1; }' \
    _ "$conf" "$(cat tests/scan_filter.py)" > "$TMP/gl" 2>&1 ||
    fail "the Gemini CLI's files: $(tail -5 "$TMP/gl" | cut -c1-200)"
  [ "$FAILS" = "$f0" ] && pass; }

image_browser_default() { T=image_browser_default; local f0="$FAILS" out m v
  # PC7, PC18: the open Chromium at its pin, its menu entry valid and running the wrapper; links (http, https, a web
  # page) open in it; nothing that would update a browser or VSCodium (no apt repository, no cron job)
  v="$(pin CHROMIUM_VERSION)"; v="${v%-*}"
  out="$(docker run --rm --entrypoint /bin/bash "$IMG" -lc '
    f=/usr/share/applications/ade-computer-chromium.desktop
    desktop-file-validate "$f" > /dev/null 2>&1 && echo valid
    sed -n "s/^Exec=/exec /p" "$f"
    chromium --version 2>&1 | head -1 | sed "s/^/version /; s/ *\$//"
    readlink -f "$(command -v chromium)" | sed "s/^/path /"
    for m in x-scheme-handler/http x-scheme-handler/https text/html; do echo "default $m $(xdg-mime query default "$m")"; done
    echo "x-www-browser $(readlink -f /etc/alternatives/x-www-browser)"
    python3 -c "import json; [print(\"policy\", k, json.dumps(v)) for k, v in json.load(open(\"/etc/chromium/policies/managed/ade-computer.json\")).items()]"
    ls /etc/apt/sources.list.d /etc/cron.daily 2> /dev/null | grep -iE "brave|chrom|microsoft|vscod" | sed "s/^/updater /"
    ade-computer-apps | grep "^Chromium: "' 2>&1)"
  printf '%s\n' "$out" | grep -qx valid || fail "Chromium's menu entry is missing or not valid: $(printf '%s\n' "$out" | head -3)"
  printf '%s\n' "$out" | grep -qx 'exec /usr/local/bin/chromium %U' || fail "Chromium's launcher is not the wrapper: $(printf '%s\n' "$out" | grep '^exec')"
  printf '%s\n' "$out" | grep -qxF "version Chromium $v" || fail "chromium is not $v: $(printf '%s\n' "$out" | grep '^version')"
  printf '%s\n' "$out" | grep -qx 'path /usr/local/bin/chromium' || fail "chromium typed in a terminal is not the wrapper: $(printf '%s\n' "$out" | grep '^path')"
  for m in x-scheme-handler/http x-scheme-handler/https text/html; do
    printf '%s\n' "$out" | grep -qx "default $m ade-computer-chromium.desktop" ||
      fail "links of $m do not open in Chromium: $(printf '%s\n' "$out" | grep "^default $m")"; done
  printf '%s\n' "$out" | grep -qx 'x-www-browser /usr/local/bin/chromium' || fail "x-www-browser is not the wrapper: $(printf '%s\n' "$out" | grep '^x-www-browser')"
  for m in MetricsReportingEnabled DefaultBrowserSettingEnabled; do
    printf '%s\n' "$out" | grep -qx "policy $m false" || fail "Chromium's policy $m is not false"; done
  printf '%s\n' "$out" | grep -q '^updater ' && fail "something would update an app: $(printf '%s\n' "$out" | grep '^updater ')"
  printf '%s\n' "$out" | grep -qxF "Chromium: installed (chromium $v)" || fail "ade-computer-apps does not list Chromium: $(printf '%s\n' "$out" | grep '^Chromium')"
  [ "$FAILS" = "$f0" ] && pass; }

# CT1: the computer starts the recorded schedule of each hub by itself, as ade, in its home's time zone setting, and again
# after a stop and start; docker stop ends the runner with TERM, inside the launcher's 20 seconds; the schedule's own end
# does not take the desktop down
image_schedules() { T=image_schedules; local f0="$FAILS" d="ade-computer-test-sched-$S" i t0
  run_desk "$d" "ade-computer-test-sched-$S-home" $(with_pw_file) -e TZ=Asia/Tokyo || { fail "the computer did not start"; return; }
  health_is "$d" healthy 120 || fail "not healthy: $(docker logs "$d" 2>&1 | tail -3)"
  claude_here "$d" 300 || fail "Claude Code did not arrive, and the schedules wait for it: $(docker exec "$d" tail -3 /tmp/ade-computer/claude.log 2>&1)"
  docker exec -i "$d" bash -s <<'IN' || fail "the fake hub was not made"
mkdir -p ~/Project/hub/bin ~/.agent-hub/hub/schedule && cat > ~/Project/hub/bin/schedule <<'HUB'
#!/bin/bash
mkdir -p ~/.agent-hub/hub/schedule/lock; echo $$ > ~/.agent-hub/hub/schedule/lock/pid   # as the hub's runner does
echo "start $* $(id -un) $(date +%Z)" >> ~/calls
trap 'sleep 3; echo ended >> ~/calls; exit 0' TERM
while :; do sleep 0.2; done
HUB
chmod +x ~/Project/hub/bin/schedule; echo ~/Project/hub > ~/.agent-hub/hub/hub-path; echo monitor > ~/.agent-hub/hub/schedule/run
IN
  calls_are() { [ "$(docker exec "$d" cat /home/ade/calls 2> /dev/null | tr '\n' ',')" = "$1" ]; }
  i=0; until calls_are 'start run ade JST,' || [ "$i" -ge 20 ]; do i=$((i + 1)); sleep 1; done
  calls_are 'start run ade JST,' || fail "the hub's schedule was not started once, as ade, in the given zone: $(docker exec "$d" cat /home/ade/calls 2>&1)"
  t0=$SECONDS; docker stop -t 20 "$d" > /dev/null; [ $((SECONDS - t0)) -lt 19 ] || fail "docker stop took $((SECONDS - t0)) s: it was killed"
  [ "$(docker inspect -f '{{.State.ExitCode}}' "$d")" = 0 ] || fail "a stop with a schedule is not exit 0"
  docker start "$d" > /dev/null; i=0; until calls_are 'start run ade JST,ended,start run ade JST,' || [ "$i" -ge 30 ]; do i=$((i + 1)); sleep 1; done
  calls_are 'start run ade JST,ended,start run ade JST,' || fail "not ended by the stop and started by the start: $(docker exec "$d" cat /home/ade/calls 2>&1)"
  health_is "$d" healthy 120 || fail "not healthy after the start"
  docker exec "$d" bash -c 'kill -KILL "$(pgrep -xf "/bin/bash /usr/local/bin/ade-computer-schedules")"'; sleep 5
  [ "$(docker inspect -f '{{.State.Running}}' "$d")" = true ] || fail "the end of the schedules took the desktop down"
  docker exec "$d" pgrep -xf '/bin/bash /usr/local/bin/ade-computer-schedules' > /dev/null || fail "they were not started again"
  # the runner that was left is kept, not doubled, and a plain docker stop (no -t) ends it in time
  sleep 12; calls_are 'start run ade JST,ended,start run ade JST,' || fail "a second runner beside the one that was left: $(docker exec "$d" cat /home/ade/calls 2>&1)"
  docker stop "$d" > /dev/null; [ "$(docker inspect -f '{{.State.ExitCode}}' "$d")" = 0 ] || fail "the last stop is not exit 0"
  docker start "$d" > /dev/null; sleep 2; docker exec "$d" head -4 /home/ade/calls | tail -1 | grep -qx ended || fail "the stop did not reach the runner that was left"
  [ "$(docker exec -e TZ=Asia/Calcutta "$d" date +%Z)" = IST ] || fail "an old zone name is silently UTC"
  [ "$FAILS" = "$f0" ] && pass; }

# PC18: nothing in the image that its licence doesn't let us publish (Claude Code, VS Code, Brave, Google Chrome and its
# Widevine), and third-party.txt is in it: every file it points to is there
image_open_only() { T=image_open_only; local f0="$FAILS" out
  out="$(docker run --rm --network none --user 0 --entrypoint /bin/bash "$IMG" -c '
    for d in /usr/share/code /opt/brave.com /opt/google /opt/claude /usr/local/bin/claude /usr/local/bin/brave; do [ -e "$d" ] && echo "closed $d"; done
    find / -xdev \( -iname "*widevine*" -o -path "*/downloads.claude.ai*" \) -not -path "/proc/*" 2> /dev/null | sed "s/^/closed /"
    dpkg-query -W -f "\${Package}\n" | grep -E "^(code|code-insiders|brave.*|google-chrome.*|microsoft-edge.*)$" | sed "s/^/closed package /"
    grep -rliE "packages.microsoft.com|brave.com|dl.google.com" /etc/apt 2> /dev/null | sed "s/^/closed source /"
    find /opt/ms-playwright \( -type f -o -type l \) -name "chrome*" 2> /dev/null | while IFS= read -r p; do
      case "$(readlink -f "$p")" in /opt/chromium|/opt/chromium/*) ;; *) echo "closed browser $p" ;; esac; done
    . /usr/local/lib/ade-computer/versions.env
    f=/usr/local/share/ade-computer/third-party.txt; [ -s "$f" ] && echo "has notices"
    while IFS= read -r l; do
      case "$l" in *"/opt/go-"*) v="$GO_VERSION" ;; *"/opt/rust-"*) v="$RUST_VERSION" ;; *) v="" ;; esac
      for p in $l; do case "$p" in
        /usr/share/doc/*) ;;
        /opt/*|/usr/*) p="${p//<version>/$v}"; while :; do case "$p" in *[\;,.\)]) p="${p%?}" ;; *) break ;; esac; done; [ -e "$p" ] && echo "notice $p" || echo "lost $p" ;; esac; done
    done < "$f"' 2>&1)"
  printf '%s\n' "$out" | grep -q '^closed ' && fail "not ours to publish: $(printf '%s\n' "$out" | grep '^closed ' | head -5 | tr '\n' ';')"
  printf '%s\n' "$out" | grep -qx 'has notices' || fail "the image has no third-party.txt: $(printf '%s\n' "$out" | tail -3)"
  printf '%s\n' "$out" | grep -q '^lost ' && fail "third-party.txt points to what is not there: $(printf '%s\n' "$out" | grep '^lost ' | tr '\n' ';')"
  [ "$(printf '%s\n' "$out" | grep -c '^notice ')" -ge 9 ] || fail "third-party.txt names fewer than 9 files: $(printf '%s\n' "$out" | grep '^notice ' | tr '\n' ';')"
  [ "$FAILS" = "$f0" ] && pass; }

# image_browser_extension: a stub native host notes the origin Chromium starts it with, which says that the extension
# runs and under which id. The desktop's browser starts it. The agents' Playwright does not, though the stub is put where
# every profile looks; the last run, the same browser and place with the flag given by hand, shows the stub would tell
image_browser_extension() { T=image_browser_extension; local f0="$FAILS" out c id=mmhmbhbnfikpmdokbgodjaifppfhaneg
  out="$(docker run --rm --network none --user 0 --entrypoint /bin/bash "$IMG" -c '
    d=/opt/ade-browser-extension; sys=/etc/chromium/native-messaging-hosts
    echo "version $(python3 -c "import json; print(json.load(open(\"$d/manifest.json\"))[\"version\"])")"
    [ -z "$(find "$d" \( ! -user root -o -perm /022 \) -print)" ] && echo "root only"
    [ -s /usr/local/share/ade-computer/licenses/ade-browser-extension/LICENSE ] && echo licence
    [ ! -e "$sys" ] && echo "no system host"
    printf "#!/bin/sh\necho \"\$1\" >> /tmp/origin\nexec cat > /dev/null\n" > /tmp/host; chmod 755 /tmp/host
    m="{\"name\":\"dev.ade.browser\",\"description\":\"t\",\"path\":\"/tmp/host\",\"type\":\"stdio\",\"allowed_origins\":[\"chrome-extension://$1/\"]}"
    seen() { i=0; until [ -s /tmp/origin ] || [ "$i" -ge 30 ]; do i=$((i + 1)); sleep 1; done; echo "$2 $(sort -u /tmp/origin 2> /dev/null)"; rm -f /tmp/origin; }
    as() { runuser -u ade -- env HOME=/home/ade DISPLAY=:9 PLAYWRIGHT_BROWSERS_PATH=/opt/ms-playwright "$@"; }
    Xvfb :9 > /dev/null 2>&1 & sleep 2
    h=/home/ade/.config/chromium/NativeMessagingHosts; as mkdir -p "$h"; echo "$m" > "$h/dev.ade.browser.json"
    as chromium about:blank > /dev/null 2>&1 & seen x desktop; pkill -u ade -f /opt/chromium/chrome; sleep 2
    rm "$h/dev.ade.browser.json"; mkdir -p "$sys"; echo "$m" > "$sys/dev.ade.browser.json"
    cd /tmp && as timeout 120 python3 -c "$2" about:blank --browser=chromium 2>&1 | grep "^browser_navigate ok"; seen x agents
    as /opt/chromium/chrome --no-sandbox --user-data-dir=/tmp/p --load-extension="$d" about:blank > /dev/null 2>&1 & seen x control
    ' _ "$id" "$(cat tests/mcp_client.py)" 2>&1)"
  for c in "version $(pin ADE_BROWSER_EXTENSION_VERSION)" "root only" licence "no system host" "desktop chrome-extension://$id/" "agents " "control chrome-extension://$id/"; do
    printf '%s\n' "$out" | grep -qxF "$c" || fail "not so: '$c': $(printf '%s\n' "$out" | tail -8 | cut -c1-300)"; done
  printf '%s\n' "$out" | grep -q '^browser_navigate ok' || fail "the agents' browser did not run, so its lack of the extension says nothing"
  [ "$FAILS" = "$f0" ] && pass; }

# image_switches_off: a stub host says that one folder waits and asks for automation (auto_tabs) every second. In a new
# profile the real popup shows both switches off, nothing is stored or shared, and every auto_ command is refused. That
# refusal is for the tab that is not shared; the one for automation being off comes after a share, and the extension's own
# tests have it
image_switches_off() { T=image_switches_off; local f0="$FAILS" out c id=mmhmbhbnfikpmdokbgodjaifppfhaneg
  cat > "$TMP/host" <<'P'
#!/usr/bin/python3
import json, struct, sys, threading, time
out, log = sys.stdout.buffer, open("/tmp/replies", "a", buffering=1)
def send(m):
    b = json.dumps(m).encode(); out.write(struct.pack("=I", len(b)) + b); out.flush()
def ask():
    for i in range(1, 60):
        time.sleep(1); send({"id": i, "folder": "projects/a", "hub": "0123456789ab", "cmd": "auto_tabs", "args": {"action": "list"}})
send({"type": "waiting", "entries": [{"folder": "projects/a", "hub": "0123456789ab", "hubName": "hub-one", "code": "K7Q2"}]})
threading.Thread(target=ask, daemon=True).start()
while True:
    h = sys.stdin.buffer.read(4)
    if len(h) < 4: break
    m = json.loads(sys.stdin.buffer.read(struct.unpack("=I", h)[0]))
    if "id" in m: log.write("auto_tabs ok=%s %s\n" % (m.get("ok"), m.get("error")))
P
  chmod 755 "$TMP/host"
  out="$(docker run --rm --network none --user 0 -v "$TMP/host:/tmp/host:ro" -v "$PWD/tests/extension_popup.mjs:/tmp/popup.mjs:ro" --entrypoint /bin/bash "$IMG" -c '
    sys=/etc/chromium/native-messaging-hosts; mkdir -p "$sys"
    echo "{\"name\":\"dev.ade.browser\",\"description\":\"t\",\"path\":\"/tmp/host\",\"type\":\"stdio\",\"allowed_origins\":[\"chrome-extension://$1/\"]}" > "$sys/dev.ade.browser.json"
    Xvfb :9 > /dev/null 2>&1 & sleep 2
    runuser -u ade -- env HOME=/home/ade DISPLAY=:9 /opt/chromium/chrome --no-sandbox --user-data-dir=/tmp/p --remote-debugging-port=9333 --load-extension=/opt/ade-browser-extension about:blank > /dev/null 2>&1 &
    i=0; until [ -s /tmp/replies ] || [ "$i" -ge 40 ]; do i=$((i + 1)); sleep 1; done
    timeout 60 node /tmp/popup.mjs 9333 "$1"; sort -u /tmp/replies' _ "$id" 2>&1)"
  for c in "folder projects/a" "switches any-site=false automation=false sites=0 shared=false" "stored {}" "auto_tabs ok=False no tab is shared"; do
    printf '%s\n' "$out" | grep -qxF "$c" || fail "not so: '$c': $(printf '%s\n' "$out" | tail -8 | cut -c1-300)"; done
  printf '%s\n' "$out" | grep -q '^popup .*Turn on automation mode for projects/a' || fail "the popup does not offer automation as off"
  printf '%s\n' "$out" | grep -q 'ok=True' && fail "an auto_ command ran with nothing switched on"
  [ "$FAILS" = "$f0" ] && pass; }

# PC18: the agents' browser is that same Chromium: the pinned Playwright MCP drives a page with it, and ade shot url
# photographs one, with no network and nothing configured
image_agents_browser() { T=image_agents_browser; local f0="$FAILS" out c
  out="$(docker run --rm --network none --entrypoint /bin/bash "$IMG" -lc '
    mkdir -p /tmp/w/site && cd /tmp/w && git init -q . && echo "<title>ade-page</title><button>press</button>" > site/index.html
    (cd site && exec python3 -m http.server 8099 --bind 127.0.0.1 > /dev/null 2>&1) &
    i=0; until curl -fs -o /dev/null http://127.0.0.1:8099/ || [ "$i" -ge 20 ]; do i=$((i + 1)); sleep 0.5; done
    timeout 120 python3 -c "$1" http://127.0.0.1:8099/ --browser=chromium --headless --isolated 2>&1
    timeout 120 ade shot url http://127.0.0.1:8099/ --name page > shot.log 2>&1 || { echo "shot failed"; tail -3 shot.log; }
    find .ade/evidence -name "*-page.png" -size +1k | head -1 | xargs -r head -c 4 | tail -c 3 | sed "s/^/shot /"; echo
    for d in /opt/ms-playwright/chromium*; do find "$d/" -maxdepth 2 -type l -exec readlink -f {} \; ; readlink -f "$d"; done | grep -m1 "^/opt/chromium" | sed "s/^/same /"' \
    _ "$(cat tests/mcp_client.py)" 2>&1)"
  for c in browser_navigate browser_snapshot browser_click browser_evaluate browser_take_screenshot; do
    printf '%s\n' "$out" | grep -q "^$c ok " || fail "$c does not work: $(printf '%s\n' "$out" | grep -v ' ok ' | head -3 | cut -c1-300)"; done
  printf '%s\n' "$out" | grep -q '^browser_evaluate ok .*ade-page' || fail "the page's title is not read"
  printf '%s\n' "$out" | grep -qx 'shot PNG' || fail "ade shot url makes no picture: $(printf '%s\n' "$out" | tail -4 | cut -c1-300)"
  printf '%s\n' "$out" | grep -q '^same /opt/chromium' || fail "Playwright's Chromium is not the desktop's"
  [ "$FAILS" = "$f0" ] && pass; }

# PC18: a home from before 0.1.9: Brave's launcher goes, VS Code's becomes VSCodium's, Chromium's arrives; one the owner
# removed stays removed
image_launchers_move() { T=image_launchers_move; local f0="$FAILS" d="ade-computer-test-old-$S" v="ade-computer-test-old-$S-home" k
  VOLS="$VOLS $v"
  docker run --rm -v "$v:/home/ade" --entrypoint /bin/bash "$IMG" -c 'mkdir -p ~/Desktop ~/.config && cd ~/Desktop || exit 1
    printf "[Desktop Entry]\nType=Application\nName=Brave\nExec=/usr/local/bin/brave %%U\n" > ade-computer-brave.desktop
    printf "[Desktop Entry]\nType=Application\nName=Visual Studio Code\nExec=/usr/local/bin/code %%F\n" > ade-computer-code.desktop
    chmod 755 ./*.desktop; printf "ade-computer-%s.desktop\n" brave code putty > ~/.config/ade-computer-launchers' || { fail "the old home was not made"; return; }
  # shellcheck disable=SC2046
  run_desk "$d" "$v" $(with_pw_file) || { fail "the computer did not start"; return; }
  health_is "$d" healthy 120 || fail "not healthy on an old home: $(docker logs "$d" 2>&1 | tail -3)"
  k="$(docker exec "$d" sh -c 'cd ~/Desktop && ls && sed -n "s/^Name=/code-is /p" ade-computer-code.desktop && test -x ade-computer-code.desktop && echo code-runs')"
  printf '%s\n' "$k" | grep -q brave && fail "Brave's launcher is still there"
  printf '%s\n' "$k" | grep -qx 'code-is VSCodium' && printf '%s\n' "$k" | grep -qx code-runs || fail "VS Code's launcher did not become VSCodium's: $(printf '%s\n' "$k" | grep '^code')"
  printf '%s\n' "$k" | grep -qx ade-computer-chromium.desktop || fail "Chromium's launcher did not arrive"
  printf '%s\n' "$k" | grep -qx ade-computer-putty.desktop && fail "a launcher the owner had removed came back"
  docker exec "$d" rm -f /home/ade/Desktop/ade-computer-code.desktop; docker restart -t 10 "$d" > /dev/null; health_is "$d" healthy 120 || fail "not healthy after a restart"
  docker exec "$d" test -e /home/ade/Desktop/ade-computer-code.desktop && fail "the removed VSCodium launcher came back"
  [ "$FAILS" = "$f0" ] && pass; }

# PC18: Claude Code comes when a computer first starts: at its pin, root's, once; without internet the desktop is there
# all the same, and it keeps trying
image_claude_first_start() { T=image_claude_first_start; local f0="$FAILS" d="ade-computer-test-desk2-$S" n="ade-computer-test-off-$S" v i at
  claude_here "$d" 300 || { fail "Claude Code did not arrive: $(docker exec "$d" tail -3 /tmp/ade-computer/claude.log 2>&1)"; return; }
  v="$(docker exec "$d" bash -lc 'claude --version' 2>&1 | head -1)"
  case "$v" in "$(pin CLAUDE_VERSION) "*) ;; *) fail "claude is not $(pin CLAUDE_VERSION): $v" ;; esac
  [ "$(docker exec "$d" stat -Lc '%U %a' /usr/local/bin/claude)" = 'root 755' ] || fail "ade could change claude: $(docker exec "$d" stat -Lc '%U %a' /usr/local/bin/claude)"
  at="$(docker exec "$d" stat -Lc %Z /usr/local/bin/claude)"; docker exec "$d" rm -f /tmp/ade-computer/claude.log
  docker restart -t 10 "$d" > /dev/null; health_is "$d" healthy 120 || fail "not healthy after a restart"; sleep 3
  [ "$(docker exec "$d" stat -Lc %Z /usr/local/bin/claude)" = "$at" ] || fail "a restart downloads Claude Code again"
  docker exec "$d" pgrep -f 'install.sh --claude' > /dev/null && fail "a restart starts the download again"
  docker exec "$d" test -s /tmp/ade-computer/claude.log && fail "a restart starts the download again: $(docker exec "$d" tail -2 /tmp/ade-computer/claude.log)"
  CTRS="$CTRS $n"
  # shellcheck disable=SC2046
  docker run -d --name "$n" --network none --health-interval 2s $(with_pw_file) "$IMG" > /dev/null || { fail "the computer without internet did not start"; return; }
  health_is "$n" healthy 120 || fail "without internet the desktop is not healthy: $(docker logs "$n" 2>&1 | tail -3)"
  i=0; until [ "$(docker exec "$n" grep -c 'cannot download https' /tmp/ade-computer/claude.log 2> /dev/null || echo 0)" -ge 2 ] || [ "$i" -ge 90 ]; do i=$((i + 1)); sleep 1; done
  [ "$i" -lt 90 ] || fail "without internet it does not try again: $(docker exec "$n" tail -3 /tmp/ade-computer/claude.log 2>&1)"
  docker exec "$n" test -e /usr/local/bin/claude && fail "something is at /usr/local/bin/claude without a download"
  docker exec "$n" grep -q 'does not match its pinned' /tmp/ade-computer/claude.log && fail "no internet is reported as a wrong sha256"
  # a hub's schedule waits for Claude Code (its chat would give up for good without it), and starts once it is there
  docker exec "$n" pgrep -f ade-computer-schedules > /dev/null && fail "the hubs' schedules run before Claude Code is there"
  docker exec --user 0 "$n" sh -c 'printf "#!/bin/sh\n" > /usr/local/bin/claude && chmod 755 /usr/local/bin/claude'
  i=0; until docker exec "$n" pgrep -xf '/bin/bash /usr/local/bin/ade-computer-schedules' > /dev/null || [ "$i" -ge 15 ]; do i=$((i + 1)); sleep 1; done
  [ "$i" -lt 15 ] || fail "the hubs' schedules do not start once Claude Code is there"
  [ "$FAILS" = "$f0" ] && pass; }

image_tools; install_script_alone; image_desktop_needs_password; image_health; image_start_twice; image_user_and_home; image_desktop_apps; image_no_secret
image_has_gemini; image_ade_current; no_keys_in_image; image_browser_default; image_schedules
image_open_only; image_browser_extension; image_switches_off; image_agents_browser; image_launchers_move; image_claude_first_start
[ "$FAILS" = 0 ] && echo ok
