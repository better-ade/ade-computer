#!/bin/bash
# PC4: bin/ade-computer on Fly.io, with a fake fly (tests/fake/fly) and the fake docker first on PATH: no network, no
# account, nothing spent. One function per acceptance criterion, named as the story names it; the last line is `ok`
# when every test passed. Questions are answered through a real pseudo-terminal (python3's pty), never a setting.
set -u
cd "$(dirname "$0")/.." || exit 1
R="$(pwd)"; L="$R/bin/ade-computer"; FAILS=0
TMP="$(mktemp -d "${TMPDIR:-/tmp}/ade-computer-test-pc4-XXXXXX")" || exit 1
TMP="$(cd "$TMP" && pwd -P)"
BIN="$TMP/bin"; mkdir -p "$BIN"; ln -s "$R/tests/fake/fly" "$BIN/fly"; ln -s "$R/tests/fake/docker" "$BIN/docker"
export PATH="$BIN:$PATH" ADE_COMPUTER_FLY="$BIN/fly"
unset ADE_COMPUTER_FLY_ORG ADE_COMPUTER_FLY_REGION ADE_COMPUTER_TEST_TTY ADE_COMPUTER_IMAGE
cleanup() { [ ! -e "${FAKE_FLY_DIR:-/nonexistent}/proxy.pid" ] || kill "$(cat "$FAKE_FLY_DIR/proxy.pid")" 2> /dev/null; rm -rf "$TMP"; }
trap cleanup EXIT
fail() { echo "FAIL $T: $*"; FAILS=$((FAILS + 1)); }
pass() { echo "ok   $T"; }
mode() { stat -c %a "$1" 2> /dev/null || stat -f %Lp "$1"; }
fresh() { export FAKE_FLY_DIR="$TMP/fly-$1" FAKE_DOCKER_DIR="$TMP/docker-$1" HOME="$TMP/home-$1"
  rm -rf "$FAKE_FLY_DIR" "$FAKE_DOCKER_DIR" "$HOME"; mkdir -p "$FAKE_FLY_DIR" "$FAKE_DOCKER_DIR" "$HOME"; }
ORG=myorg; REG=ams
# the launcher with no controlling terminal (its own session), the org and region named
NOTTY='import os, sys, signal
signal.signal(signal.SIGPIPE, signal.SIG_DFL)
pid = os.fork()
if pid == 0:
    os.setsid(); os.execvp(sys.argv[1], sys.argv[1:])
_, st = os.waitpid(pid, 0); sys.exit(os.waitstatus_to_exitcode(st))'
ac() { ADE_COMPUTER_FLY_ORG="${O-$ORG}" ADE_COMPUTER_FLY_REGION="${G-$REG}" ADE_COMPUTER_DOCKER="$BIN/docker" ADE_COMPUTER_TEST=1 \
    python3 -I -c "$NOTTY" "$L" "$@" > "$TMP/out" 2> "$TMP/err" < /dev/null; RC=$?
  OUT="$(cat "$TMP/out")"; ERR="$(cat "$TMP/err")"; }
# at <answer> <args>: the launcher at a pseudo-terminal, which types <answer> after "Type yes:"; OUT is all it showed
PTY='import os, sys, pty, signal
signal.signal(signal.SIGPIPE, signal.SIG_DFL)
ans = sys.argv[1].encode() + b"\n"; pid, fd = pty.fork()
if pid == 0:
    os.execvp(sys.argv[2], sys.argv[2:])
out = b""; sent = False
while True:
    try: d = os.read(fd, 4096)
    except OSError: break
    if not d: break
    out += d
    if not sent and b"Type yes:" in out: os.write(fd, ans); sent = True
sys.stdout.buffer.write(out); _, st = os.waitpid(pid, 0); sys.exit(os.waitstatus_to_exitcode(st))'
at() { local a="$1"; shift
  ADE_COMPUTER_FLY_ORG="$ORG" ADE_COMPUTER_FLY_REGION="$REG" ADE_COMPUTER_DOCKER="$BIN/docker" ADE_COMPUTER_TEST=1 \
    python3 -I -c "$PTY" "$a" "$L" "$@" > "$TMP/out" 2>&1 < /dev/null; RC=$?; OUT="$(tr -d '\r' < "$TMP/out")"; ERR=""; }
# at_held <answer> <h> <args>: as at, but at "Type yes:" it makes <h>.asked and answers only once <h>.go is there (at
# most 60 s); the launcher's pid is in <h>.pid, all it showed in <h>.out
PTYHELD='import os, sys, pty, signal, time
signal.signal(signal.SIGPIPE, signal.SIG_DFL)
ans = sys.argv[1].encode() + b"\n"; h = sys.argv[2]; pid, fd = pty.fork()
if pid == 0:
    os.execvp(sys.argv[3], sys.argv[3:])
open(h + ".pid", "w").write(str(pid))
out = b""; sent = False
while True:
    try: d = os.read(fd, 4096)
    except OSError: break
    if not d: break
    out += d
    if not sent and b"Type yes:" in out:
        open(h + ".asked", "w").close(); t = time.time() + 60
        while not os.path.exists(h + ".go") and time.time() < t: time.sleep(0.05)
        try: os.write(fd, ans)
        except OSError: pass
        sent = True
open(h + ".out", "wb").write(out); _, st = os.waitpid(pid, 0); sys.exit(os.waitstatus_to_exitcode(st))'
at_held() { local a="$1" h="$2"; shift 2
  ADE_COMPUTER_FLY_ORG="$ORG" ADE_COMPUTER_FLY_REGION="$REG" ADE_COMPUTER_DOCKER="$BIN/docker" ADE_COMPUTER_TEST=1 \
    python3 -I -c "$PTYHELD" "$a" "$h" "$L" "$@" > /dev/null 2>&1 < /dev/null; }
# asked <h>: wait (at most 30 s) until the held launcher asks; 1 when it did not
asked() { local i=0; until [ -e "$1.asked" ] || [ "$i" -gt 300 ]; do sleep 0.1; i=$((i + 1)); done; [ -e "$1.asked" ]; }
# the launcher in a process group of its own, Ctrl-C at its default (as at a terminal): `kill -s INT -- -<pid>` is a Ctrl-C
PGRP='import os, sys, signal
os.setpgid(0, 0); signal.signal(signal.SIGINT, signal.SIG_DFL); os.execvp(sys.argv[1], sys.argv[1:])'
calls() { cat "$FAKE_FLY_DIR/calls" 2> /dev/null; }
ncalls() { calls | grep -c -- "$1" | tr -d ' '; }
made() { calls | grep -E '^(apps create|secrets import|volumes create|machine run|ips allocate)' ; }
app_of() { sed -n 's/^app=//p' "$HOME/.config/ade/computers/$1/fly"; }
up_fly() { ac up "$1" --on fly --yes "${@:2}"; }
# docker_left: the processes of the fake docker's hung `info` (tests/fake/docker, hang) still there after at most 2 s
docker_left() { local i=0 p left
  while :; do left=""
    for p in $(cat "$FAKE_DOCKER_DIR/hang.pids" 2> /dev/null); do ! kill -0 "$p" 2> /dev/null || left="$left $p"; done
    [ -n "$left" ] && [ "$i" -lt 20 ] || break; sleep 0.1; i=$((i + 1)); done
  printf '%s' "$left"; }

fly_off_by_default() { T=fly_off_by_default; local f0="$FAILS" out
  fresh off
  # every PC2 and PC3 test, unchanged, with the fake fly first on PATH: they pass and fly is never run
  out="$(env -u ADE_COMPUTER_IMAGE_TESTS "$BASH" "$R/tests/test_launcher.sh" 2>&1)"
  [ "$(printf '%s\n' "$out" | tail -1)" = ok ] || fail "the PC2 and PC3 tests do not pass: $(printf '%s\n' "$out" | grep FAIL | head -3)"
  [ -z "$(calls)" ] || fail "fly was run by a PC2 or PC3 test: $(calls | head -2)"
  # local commands, with no --on fly: no fly
  ac up web1 --image ade-computer:dev; ac list; ac open web1; ac stop web1; ac up web1; ac rm web1 --yes
  [ -z "$(calls)" ] || fail "fly was run without --on fly: $(calls | head -2)"
  ac up web2 --yes; [ "$RC" = 2 ] || fail "--yes without --on fly is not refused"
  ac up web2 --home-size 5; [ "$RC" = 2 ] || fail "--home-size without --on fly is not refused"
  [ -z "$(calls)" ] || fail "fly was run for a refused local up"
  bash -n "$R/lib/ade-computer-fly.sh" || fail "lib/ade-computer-fly.sh does not parse"
  grep -q 'ade-computer-fly.sh' "$L" && ! grep -Eq '"\$FLY_CMD"|[^_]fly (machine|apps|proxy|ssh)' "$L" || fail "bin/ade-computer calls fly itself (the Fly code belongs in lib/)"
  [ "$FAILS" = "$f0" ] && pass; }

fly_preflight() { T=fly_preflight; local f0="$FAILS" n
  fresh pre
  ADE_COMPUTER_FLY="$TMP/no/fly" ac up web --on fly --yes
  [ "$RC" = 3 ] && [ "$(printf '%s\n' "$ERR" | wc -l | tr -d ' ')" = 1 ] && printf '%s\n' "$ERR" | grep -q 'fly (flyctl) is not installed' || fail "fly missing: exit $RC, $ERR"
  : > "$FAKE_FLY_DIR/signed_out"; ac up web --on fly --yes
  [ "$RC" = 3 ] && [ "$(printf '%s\n' "$ERR" | wc -l | tr -d ' ')" = 1 ] && printf '%s\n' "$ERR" | grep -q 'not signed in to Fly.io.*fly auth login' || fail "signed out: exit $RC, $ERR"
  [ "$(calls)" = "auth whoami " ] || fail "more than auth whoami ran while signed out: $(calls)"
  rm -f "$FAKE_FLY_DIR/signed_out"; : > "$FAKE_FLY_DIR/calls"
  O="" ac up web --on fly --yes
  [ "$RC" = 2 ] && [ "$(printf '%s\n' "$ERR" | wc -l | tr -d ' ')" = 1 ] && printf '%s\n' "$ERR" | grep -q 'ADE_COMPUTER_FLY_ORG' || fail "no organisation: exit $RC, $ERR"
  G="" ac up web --on fly --yes
  [ "$RC" = 2 ] && [ "$(printf '%s\n' "$ERR" | wc -l | tr -d ' ')" = 1 ] && printf '%s\n' "$ERR" | grep -q 'ADE_COMPUTER_FLY_REGION' || fail "no region: exit $RC, $ERR"
  for n in web- a--b -web Web; do ac up "$n" --on fly --yes
    [ "$RC" = 2 ] && [ "$(printf '%s\n' "$ERR" | wc -l | tr -d ' ')" = 1 ] || fail "the name '$n' is not refused in one line (exit $RC)"; done
  [ -z "$(calls)" ] || fail "fly was called for a refused organisation, region or name: $(calls | head -2)"
  [ ! -e "$HOME/.config/ade" ] || fail "a refused up left something in ~/.config/ade"
  # N7: a name a computer on this machine already has (its config folder deleted) is refused for Fly
  ac up web1 --image ade-computer:dev; rm -rf "$HOME/.config/ade/computers/web1"; : > "$FAKE_FLY_DIR/calls"
  ac up web1 --on fly --yes
  [ "$RC" = 2 ] && [ -z "$(made)" ] && printf '%s\n' "$ERR" | grep -q 'already a computer on this machine' || fail "a Docker computer's name is taken for Fly: exit $RC, $ERR"
  rm -rf "$HOME/.config/ade"
  [ "$FAILS" = "$f0" ] && pass; }

fly_asks_before_spending() { T=fly_asks_before_spending; local f0="$FAILS"
  fresh ask; local G=iad
  ac up web --on fly
  [ "$RC" = 2 ] && printf '%s\n' "$ERR" | grep -q -- 'add --yes' || fail "without a terminal or --yes up is not refused: exit $RC, $ERR"
  [ -z "$(made)" ] || fail "something was created without a yes: $(made)"
  printf '%s\n' "$OUT" | grep -q 'the app      ade-computer-web-[0-9a-f]\{6\} (no public address' || fail "the plan does not name the app: $OUT"
  printf '%s\n' "$OUT" | grep -q 'a Machine    shared, 2 CPUs, 4096 MB' || fail "the plan does not give the Machine's size: $OUT"
  printf '%s\n' "$OUT" | grep -q 'a volume     ade_home, 10 GB' || fail "the plan does not give the volume's size"
  # N1: up says who can reach the desktop
  printf '%s\n' "$OUT" | grep -q "who reaches  its desktop: the members of $ORG and its tokens" && printf '%s\n' "$OUT" | grep -q 'no other app (its own private network), nothing public' ||
    fail "the plan does not say who can reach the desktop: $OUT"
  printf '%s\n' "$OUT" | grep -q "in the organisation $ORG and the region iad:" || fail "the plan does not name the organisation and region"
  printf '%s\n' "$OUT" | grep -q 'about \$25.40 per 30 days while the Machine runs, and \$1.50/month for the volume' || fail "the price is not the page's (\$25.40, \$1.50): $OUT"
  printf '%s\n' "$OUT" | grep -q "Fly's prices, from its pricing page on 2026-11-22 (https://fly.io/docs/about/pricing/)" || fail "the price has no date and page"
  printf '%s\n' "$OUT" | grep -q "check Fly's pricing page for today's price" || fail "no 'check Fly's pricing page for today's price'"
  ac up web --on fly --cpu-kind performance --home-size 20
  printf '%s\n' "$OUT" | grep -q 'about \$66.00 per 30 days.*\$3.00/month for the volume' || fail "performance-2x 4GB is not \$66.00 or 20 GB not \$3.00: $OUT"
  G=gru ac up web --on fly; printf '%s\n' "$OUT" | grep -q 'about \$41.03 per 30 days' || fail "the region markup (gru) is not applied: $OUT"
  # at a terminal: anything but yes creates nothing; yes creates it
  at no up web --on fly
  printf '%s\n' "$OUT" | grep -q 'Create them? Type yes:' && printf '%s\n' "$OUT" | grep -q 'nothing created' || fail "at a terminal up does not ask, or a no creates: $OUT"
  [ -z "$(made)" ] || fail "a no created something: $(made)"
  # no setting stands in for the person: a test's answer file saying yes, without a terminal, is refused
  echo yes > "$TMP/yes"; ADE_COMPUTER_TEST_TTY="$TMP/yes" ac up web --on fly
  [ "$RC" = 2 ] && [ -z "$(made)" ] || fail "a test setting answered the question about spending"
  at yes up web --on fly
  [ "$RC" = 0 ] && [ "$(made | grep -c '^machine run')" = 1 ] || fail "a yes does not create it: exit $RC, $OUT"
  [ "$FAILS" = "$f0" ] && pass; }

fly_no_public_address() { T=fly_no_public_address; local f0="$FAILS" app
  fresh pub; up_fly web
  [ "$RC" = 0 ] || { fail "up --on fly failed: $ERR"; return; }
  calls | grep -Eq -- 'ips allocate|(^| )(-p|--port)( |=)|--autostart|--autostop|services|http_service|--flycast|allocate-v' && fail "a command allocates an address or declares a service: $(calls | grep -E 'ips allocate|--port|-p |auto')"
  app="$(app_of web)"
  calls | grep -q "^apps create --name=$app --org=$ORG --network=$app \$" || fail "the app is not created as data in $ORG: $(calls | grep 'apps create')"
  calls | grep -q "^ips list --app=$app --json \$" || fail "up does not check that the app has no address"
  # an address is there after all: the Machine is stopped and up fails
  fresh pub2; echo '[{"Address": "2a09:8280:1::1", "Type": "v6"}]' > "$FAKE_FLY_DIR/ips"; up_fly web
  [ "$RC" = 1 ] && printf '%s\n' "$ERR" | grep -q 'has an IP address' || fail "an app with an address is not refused: exit $RC, $ERR"
  [ "$(cat "$FAKE_FLY_DIR/apps/$(app_of web)/state")" = stopped ] || fail "the Machine of an app with an address is not stopped"
  # N1: the app is on its own private network
  fresh pub3; up_fly web; app="$(app_of web)"
  calls | grep -q "^apps create --name=$app --org=$ORG --network=$app \$" || fail "the app is not on a private network of its own: $(calls | grep 'apps create')"
  # B2: up again on a started computer checks the address and the health before it says it is up
  echo '[{"Address": "2a09:8280:1::1"}]' > "$FAKE_FLY_DIR/ips"; : > "$FAKE_FLY_DIR/calls"; ac up web
  [ "$RC" = 1 ] && calls | grep -q '^ips list' && [ "$(cat "$FAKE_FLY_DIR/apps/$app/state")" = stopped ] || fail "up of a running computer does not check for an address: exit $RC, $(calls)"
  rm -f "$FAKE_FLY_DIR/ips"
  # N9: a stop that does not take is not reported as done
  fresh pub4; echo '[{"Address": "2a09:8280:1::1"}]' > "$FAKE_FLY_DIR/ips"; : > "$FAKE_FLY_DIR/stop_noop"; up_fly web
  [ "$RC" = 1 ] && printf '%s\n' "$ERR" | grep -q 'could not stop' || fail "a stop that did not take is reported as done: $ERR"
  [ "$FAILS" = "$f0" ] && pass; }

fly_password_not_in_argv() { T=fly_password_not_in_argv; local f0="$FAILS" pw b64 app d f u py ex o
  fresh pw; up_fly web; d="$HOME/.config/ade/computers/web"; app="$(app_of web)"
  [ -s "$d/password" ] || { fail "no password file"; return; }
  [ "$(mode "$d")" = 700 ] && [ "$(mode "$d/password")" = 600 ] && [ "$(mode "$d/fly")" = 600 ] || fail "the folder, password or record is not 700/600/600"
  pw="$(cat "$d/password")"; b64="$(printf '%s' "$pw" | base64 | tr -d '\n')"
  printf '%s' "$pw" | grep -Eq '^[A-Za-z0-9]{24}$' || fail "the password is not 24 random letters and digits"
  calls | grep -qF -e "$pw" -e "$b64" && fail "the password is in an argument list"
  printf '%s\n%s\n' "$OUT" "$ERR" | grep -qF -e "$pw" -e "$b64" && fail "the launcher prints the password"
  grep -qF -e "$pw" -e "$b64" "$d/fly" && fail "the record holds the password"
  grep -rqF -e "$pw" -e "$b64" "$R/bin" "$R/lib" "$R/tests" "$R/docs" "$R/image" && fail "a file in the repo holds the password"
  [ "$(cat "$FAKE_FLY_DIR/apps/$app/secrets")" = "ADE_COMPUTER_PW_B64=$b64" ] || fail "the secret is not the base64 password on standard input"
  calls | grep -q "^secrets import --stage --app=$app \$" || fail "the secret is not imported staged: $(calls | grep secrets)"
  for f in "$FAKE_FLY_DIR"/stdin/*; do grep -qF "ADE_COMPUTER_PW_B64" "$f" && [ "$(grep -c . "$f")" = 1 ] && grep -q "^secrets import" <(sed -n "$(basename "$f")p" "$FAKE_FLY_DIR/calls") && continue
    grep -qF -e "$pw" -e "$b64" "$f" && fail "the password is on the standard input of $(sed -n "$(basename "$f")p" "$FAKE_FLY_DIR/calls")"; done
  calls | grep '^machine run' | grep -q -- '--file-secret=/run/ade-computer/password=ADE_COMPUTER_PW_B64 --env=ADE_COMPUTER_PASSWORD_FILE=/run/ade-computer/password ' ||
    fail "the Machine does not get the password as a file: $(calls | grep '^machine run' | cut -c1-300)"
  calls | grep -q 'ADE_COMPUTER_PASSWORD=' && fail "the password's value variable is given"
  grep -q 'unset ADE_COMPUTER_PW_B64' "$R/lib/ade-computer-fly.sh" || fail "the Machine's start does not drop the secret from its environment"
  # N6: the start step drops the secret from the environment before it starts anything
  ( here="$R/bin"; pwdir() { :; }; . "$R/lib/ade-computer-fly.sh"; printf '%s\n' "$FLY_START" ) > "$TMP/start"
  u="$(grep -n 'unset ADE_COMPUTER_PW_B64' "$TMP/start" | cut -d: -f1)"; py="$(grep -n 'python3 -c' "$TMP/start" | head -1 | cut -d: -f1)"
  ex="$(grep -n '^exec ' "$TMP/start" | cut -d: -f1)"
  [ -n "$u" ] && [ -n "$py" ] && [ -n "$ex" ] && [ "$u" -lt "$py" ] && [ "$u" -lt "$ex" ] || fail "the secret is not dropped before the forwarder and the desktop start ($u $py $ex)"
  bash -n "$TMP/start" || fail "the start step does not parse"
  # noVNC takes a WebSocket only from the origins it is given: those of every port open may use on 127.0.0.1
  calls | grep -q -- "^echo healthy 6180 6279 \$" || fail "the Machine's start is not given the tunnel's ports: $(calls | grep -A100 '^machine run' | grep -B1 -m1 '^[a-z]* [a-z]* --' | tail -c 80)"
  o="$(bash -c "$(grep -E '^(o=""|export ADE_COMPUTER_ORIGINS)' "$TMP/start"); printf '%s' \"\$ADE_COMPUTER_ORIGINS\"" _ x y 6180 6279)"
  for f in http://127.0.0.1:6180 http://localhost:6180 http://127.0.0.1:6279 http://localhost:6279; do
    case " $o " in *" $f "*) ;; *) fail "the origins do not hold $f: ${o:0:80}" ;; esac; done
  [ "$(printf '%s' "$o" | wc -w | tr -d ' ')" = 200 ] && printf '%s' "$o" | grep -Eq '^[A-Za-z0-9:/. -]+$' || fail "the origins are not 200 origins image/start.sh accepts"
  [ "$FAILS" = "$f0" ] && pass; }

fly_open_and_shell() { T=fly_open_and_shell; local f0="$FAILS" app p lp i
  fresh open; up_fly web; app="$(app_of web)"
  echo 2 > "$FAKE_FLY_DIR/proxy_seconds"; ac open web
  [ "$RC" = 0 ] || fail "open failed: $ERR"
  p="$(printf '%s\n' "$OUT" | sed -n 's|^http://127\.0\.0\.1:\([0-9]*\)/$|\1|p')"
  [ -n "$p" ] && [ "$p" -ge 6180 ] && [ "$p" -le 6279 ] || fail "open does not print a 127.0.0.1 address from 6180: $OUT"
  calls | grep -q "^proxy --app=$app --bind-addr=127.0.0.1 --quiet --watch-stdin -- $p:6080 \$" || fail "the tunnel is not bound to 127.0.0.1 and watching its standard input: $(calls | grep proxy)"
  printf '%s\n' "$OUT" | grep -q 'the tunnel to web is closed' || fail "open does not end with the tunnel"
  # a port in use is skipped
  python3 -I -c 'import socket, time
s = socket.socket(); s.bind(("127.0.0.1", 6180)); s.listen(1); time.sleep(20)' 2> /dev/null & lp=$!; sleep 1
  ac open web; calls | grep '^proxy' | tail -1 | grep -q -- '-- 6180:6080' && fail "a port in use was chosen"; kill "$lp" 2> /dev/null; wait "$lp" 2> /dev/null
  # open ends: the tunnel ends with it
  rm -f "$FAKE_FLY_DIR/proxy_seconds" "$FAKE_FLY_DIR/proxy.pid"
  ADE_COMPUTER_FLY_ORG=$ORG ADE_COMPUTER_FLY_REGION=$REG ADE_COMPUTER_TEST=1 "$L" open web > "$TMP/o2" 2>&1 < /dev/null & lp=$!
  i=0; until grep -q '^http://127' "$TMP/o2" || [ "$i" -gt 100 ]; do sleep 0.1; i=$((i + 1)); done
  [ -s "$FAKE_FLY_DIR/proxy.pid" ] || fail "no tunnel while open runs"
  kill -TERM "$lp"; wait "$lp" 2> /dev/null; sleep 0.5
  kill -0 "$(cat "$FAKE_FLY_DIR/proxy.pid" 2> /dev/null || echo 999999)" 2> /dev/null && fail "the tunnel outlives open"
  # shell: a login shell as ade
  : > "$FAKE_FLY_DIR/calls"; ac shell web
  calls | grep -q "^ssh console --app=$app --machine=0123456789abcd --user=root --quiet --command=su -l ade \$" || fail "shell is not a login shell as ade: $(calls)"
  ac stop web; : > "$FAKE_FLY_DIR/calls"; ac open web
  [ "$RC" = 1 ] && [ "$(ncalls '^proxy')" = 0 ] || fail "open of a stopped Fly computer makes a tunnel"
  # N4: the tunnel watches a pipe the launcher holds, so it ends even when the launcher is killed outright
  ac up web --yes; rm -f "$FAKE_FLY_DIR/proxy.pid"; : > "$TMP/o3"
  # (a browser it opens keeps running after it, and must not keep the tunnel open: the fake browser holds every
  # descriptor it is given for 20 seconds)
  mkdir -p "$TMP/browser"; printf '#!/bin/bash\nsleep 20 > /dev/null 2>&1 < /dev/null &\n' > "$TMP/browser/open"; chmod 755 "$TMP/browser/open"
  cp "$TMP/browser/open" "$TMP/browser/xdg-open"
  PATH="$TMP/browser:$PATH" DISPLAY=:99 ADE_COMPUTER_OPEN=1 ADE_COMPUTER_FLY_ORG=$ORG ADE_COMPUTER_FLY_REGION=$REG ADE_COMPUTER_TEST=1 "$L" open web > "$TMP/o3" 2>&1 < /dev/null & lp=$!
  i=0; until grep -q '^http://127' "$TMP/o3" || [ "$i" -gt 100 ]; do sleep 0.1; i=$((i + 1)); done
  kill -KILL "$lp"; wait "$lp" 2> /dev/null; sleep 1
  kill -0 "$(cat "$FAKE_FLY_DIR/proxy.pid" 2> /dev/null || echo 999999)" 2> /dev/null && fail "the tunnel outlives a killed launcher"
  # N5: the health check is the image's and the private-network forwarder's, and the forwarder is restarted
  calls | grep -q "^machine exec --app=$app -- 0123456789abcd /usr/local/bin/ade-computer-fly-health \$" || fail "the health check is not ade-computer-fly-health: $(calls | grep 'machine exec' | head -1)"
  ( here="$R/bin"; pwdir() { :; }; . "$R/lib/ade-computer-fly.sh"; printf '%s\n%s\n%s\n' "$FLY_START" "$FLY_HEALTH" "$FLY_BRIDGE" ) > "$TMP/start"
  grep -q 'while :; do' "$TMP/start" && grep -q 'fly-local-6pn' "$TMP/start" && grep -q 'ade-computer-health' "$TMP/start" && grep -q 'BoundedSemaphore' "$TMP/start" ||
    fail "the forwarder is not restarted, limited and checked"
  [ "$FAILS" = "$f0" ] && pass; }

fly_list() { T=fly_list; local f0="$FAILS" pw
  fresh list; ac up loc1 --image ade-computer:dev; up_fly web; up_fly shop; ac stop shop
  echo 1 > "$FAKE_FLY_DIR/rc.machine-run"; up_fly half; rm -f "$FAKE_FLY_DIR/rc.machine-run"
  ac list
  [ "$RC" = 0 ] || fail "list fails: $ERR"
  [ "$(printf '%s\n' "$OUT" | grep -c 'NAME *STATE *ADDRESS')" = 1 ] || fail "not one header: $OUT"
  printf '%s\n' "$OUT" | grep -Eq '^loc1 +running +http://127\.0\.0\.1:[0-9]+/ ' || fail "the local computer is not listed: $OUT"
  printf '%s\n' "$OUT" | grep -Eq "^web +started +fly:$REG +- +- +-\$" || fail "web is not listed as started on fly:$REG: $OUT"
  printf '%s\n' "$OUT" | grep -Eq "^shop +stopped +fly:$REG " || fail "shop is not listed as stopped: $OUT"
  printf '%s\n' "$OUT" | grep -Eq "^half +half-made +fly:$REG " || fail "a half-made computer is not listed: $OUT"
  for pw in "$HOME"/.config/ade/computers/*/password; do printf '%s\n%s\n' "$OUT" "$ERR" | grep -qF "$(cat "$pw")" && fail "list shows a password"; done
  printf '%s\n%s\n' "$OUT" "$ERR" | grep -q 'FAKE-TOKEN' && fail "list shows what fly auth whoami says"
  # Docker not running: the Fly computers are still listed, with one line saying why the others are not
  : > "$FAKE_DOCKER_DIR/down"; ac list
  [ "$RC" = 0 ] && printf '%s\n' "$OUT" | grep -q '^web ' && [ "$(printf '%s\n' "$ERR" | wc -l | tr -d ' ')" = 1 ] || fail "with Docker down, list does not show the Fly computers: $RC $OUT $ERR"
  # N8: one record that is not one is skipped with a line; the others are listed; list exits non-zero
  printf 'app=--evil\n' >> "$HOME/.config/ade/computers/shop/fly"; : > "$FAKE_DOCKER_DIR/../dummy"; rm -f "$FAKE_DOCKER_DIR/down"; ac list
  [ "$RC" = 1 ] && printf '%s\n' "$OUT" | grep -q '^web ' && printf '%s\n' "$OUT" | grep -q '^half ' && ! printf '%s\n' "$OUT" | grep -q '^shop ' &&
    printf '%s\n' "$ERR" | grep -q 'shop' || fail "a bad record is not skipped with a line and a non-zero exit: $RC, $OUT, $ERR"
  [ "$FAILS" = "$f0" ] && pass; }

fly_stop_rm_and_leftovers() { T=fly_stop_rm_and_leftovers; local f0="$FAILS" app lp i
  fresh rm; up_fly web; app="$(app_of web)"
  ac stop web
  [ "$RC" = 0 ] && calls | grep -q "^machine stop --app=$app --timeout=20 -- 0123456789abcd \$" || fail "stop does not stop the Machine: $(calls | tail -2)"
  printf '%s\n' "$OUT" | grep -q 'home volume (10 GB) still costs money while it exists (\$1.50/month)' || fail "stop does not say the volume still costs money: $OUT"
  : > "$FAKE_FLY_DIR/calls"; ac up web --yes
  [ "$RC" = 0 ] && calls | grep -q "^machine start --app=$app -- 0123456789abcd" && [ "$(ncalls '^machine run')" = 0 ] || fail "up on a stopped Fly computer does not start the same Machine: $(calls)"
  : > "$FAKE_FLY_DIR/calls"; ac rm web
  [ "$RC" = 2 ] && printf '%s\n' "$ERR" | grep -q -- '--yes' && [ "$(ncalls destroy)" = 0 ] || fail "rm without a terminal or --yes is not refused"
  echo yes > "$TMP/yes"; ADE_COMPUTER_TEST_TTY="$TMP/yes" ac rm web
  [ "$RC" = 2 ] && [ "$(ncalls destroy)" = 0 ] || fail "a test setting answered the question about deleting"
  ac rm web --keep-home; [ "$RC" = 2 ] && [ "$(ncalls destroy)" = 0 ] || fail "rm --keep-home on Fly is not refused"
  at no rm web
  printf '%s\n' "$OUT" | grep -q "the Machine 0123456789abcd, the volume vol_fake0123abcd (ade_home: the home and everything in it), and the app $app. Snapshots taken of the volume may stay at Fly.io until their retention ends. Type yes:" ||
    fail "the question does not name the Machine, the volume and the app: $OUT"
  [ "$(ncalls destroy)" = 0 ] || fail "a no deleted something"
  : > "$FAKE_FLY_DIR/calls"; at yes rm web
  [ "$RC" = 0 ] || fail "rm after yes failed: $OUT"
  [ "$(calls | grep destroy | sed "s/ $//")" = "machine destroy --app=$app --force -- 0123456789abcd
volumes destroy --app=$app --yes -- vol_fake0123abcd
apps destroy --yes -- $app" ] || fail "rm does not delete exactly the Machine, the volume and the app: $(calls | grep destroy)"
  [ ! -e "$HOME/.config/ade/computers/web" ] && [ ! -d "$FAKE_FLY_DIR/apps/$app" ] || fail "something of web is left"
  # a failure in the middle of up: listed, and removed with what was made
  echo 1 > "$FAKE_FLY_DIR/rc.machine-run"; up_fly half; rm -f "$FAKE_FLY_DIR/rc.machine-run"; app="$(app_of half)"
  [ "$RC" = 1 ] && printf '%s\n' "$ERR" | grep -q 'half is half made.*ade-computer rm half' || fail "a failed up does not say it is half made: $ERR"
  : > "$FAKE_FLY_DIR/calls"; ac rm half --yes
  [ "$RC" = 0 ] && [ "$(calls | grep destroy | sed "s/ $//")" = "volumes destroy --app=$app --yes -- vol_fake0123abcd
apps destroy --yes -- $app" ] || fail "rm of a half-made computer does not delete its volume and app: $(calls | grep destroy)"
  # (round 6) an app whose create failed: Fly says it cannot find it; rm keeps the record, rm --forget forgets it
  echo 1 > "$FAKE_FLY_DIR/rc.apps-create"; up_fly early; rm -f "$FAKE_FLY_DIR/rc.apps-create"
  app="$(app_of early)"; : > "$FAKE_FLY_DIR/calls"; ac rm early --yes
  [ "$RC" = 1 ] && [ "$(ncalls destroy)" = 0 ] && calls | grep -q "^status --app=$app \$" && [ -f "$HOME/.config/ade/computers/early/fly" ] ||
    fail "rm forgets, unasked, a computer whose app Fly cannot find: $RC $ERR [$(calls)]"
  : > "$FAKE_FLY_DIR/calls"; ac rm early --forget --yes
  [ "$RC" = 0 ] && [ "$(ncalls destroy)" = 0 ] && [ ! -e "$HOME/.config/ade/computers/early" ] ||
    fail "rm --forget --yes does not forget a computer whose app was never made: $RC $ERR [$(calls)]"
  # B2: a Machine that never turns healthy is stopped, and up says the volume still costs money
  fresh rm2; echo 'unhealthy: noVNC does not answer' > "$FAKE_FLY_DIR/health"; up_fly sick
  [ "$RC" = 1 ] && [ "$(cat "$FAKE_FLY_DIR/apps/$(app_of sick)/state")" = stopped ] && printf '%s\n' "$ERR" | grep -q 'Machine is stopped.*volume still costs' ||
    fail "an unhealthy Machine is left running: exit $RC, $ERR"
  rm -f "$FAKE_FLY_DIR/health"
  # B2: machine run fails after the Machine exists: stopped, recorded, removable
  : > "$FAKE_FLY_DIR/fail_after.machine-run"; up_fly late; rm -f "$FAKE_FLY_DIR/fail_after.machine-run"; app="$(app_of late)"
  [ "$RC" = 1 ] && [ "$(cat "$FAKE_FLY_DIR/apps/$app/state")" = stopped ] && grep -q '^machine=0123456789abcd$' "$HOME/.config/ade/computers/late/fly" ||
    fail "a Machine made by a failed machine run is left running or not recorded: exit $RC, $ERR"
  # B2: up interrupted (TERM) while it waits for the health, once the Machine exists: the Machine is stopped
  echo 'unhealthy: starting' > "$FAKE_FLY_DIR/health"; echo 1 > "$FAKE_FLY_DIR/exec_seconds"; : > "$FAKE_FLY_DIR/calls"
  ADE_COMPUTER_FLY_ORG=$ORG ADE_COMPUTER_FLY_REGION=$REG ADE_COMPUTER_TEST=1 "$L" up cut --on fly --yes > "$TMP/o4" 2>&1 < /dev/null & lp=$!
  i=0; until grep -q '^machine exec' "$FAKE_FLY_DIR/calls" || [ "$i" -gt 300 ]; do sleep 0.1; i=$((i + 1)); done
  kill -TERM "$lp"; wait "$lp"; RC=$?; rm -f "$FAKE_FLY_DIR/health" "$FAKE_FLY_DIR/exec_seconds"
  [ "$RC" = 1 ] && [ "$(cat "$FAKE_FLY_DIR/apps/$(app_of cut)/state")" = stopped ] && grep -q 'up was interrupted. Its Machine is stopped; the volume still costs' "$TMP/o4" ||
    fail "an interrupted up leaves its Machine running: exit $RC, $(cat "$TMP/o4")"
  # N3: up of a stopped computer shows the running price and asks
  : > "$FAKE_FLY_DIR/calls"; ac up late
  [ "$RC" = 2 ] && [ "$(ncalls '^machine start')" = 0 ] && printf '%s\n' "$OUT" | grep -q 'about \$26.38 per 30 days while it runs' || fail "up of a stopped computer does not show the price and refuse without --yes: $RC $OUT $ERR"
  at no up late; [ "$(ncalls '^machine start')" = 0 ] || fail "a no started it"
  at yes up late; [ "$RC" = 0 ] && [ "$(ncalls '^machine start')" = 1 ] && calls | grep -q '^ips list' || fail "a yes does not start it with the checks: $RC $OUT"
  # N9: an app whose create timed out (made after all) is removed; one never made is forgotten
  : > "$FAKE_FLY_DIR/fail_after.apps-create"; up_fly slow; rm -f "$FAKE_FLY_DIR/fail_after.apps-create"; app="$(app_of slow)"
  [ "$RC" = 1 ] && [ -d "$FAKE_FLY_DIR/apps/$app" ] || fail "the fake did not make the app"
  ac rm slow --yes; [ "$RC" = 0 ] && [ ! -d "$FAKE_FLY_DIR/apps/$app" ] || fail "an app made by a create that failed is not removed: $RC $ERR"
  # round 2, finding 1: two Ctrl-Cs (INT to the launcher's whole process group, as a terminal sends it), the second
  # while fly stops the Machine: the stop still reaches fly and the Machine is stopped (bash holds an INT that comes
  # while its INT trap runs, so the "still stopping" line shows only for an interrupt during a stop of another failure)
  fresh rm3; echo 'unhealthy: starting' > "$FAKE_FLY_DIR/health"; echo 1 > "$FAKE_FLY_DIR/exec_seconds"; echo 2 > "$FAKE_FLY_DIR/stop_seconds"
  ADE_COMPUTER_FLY_ORG=$ORG ADE_COMPUTER_FLY_REGION=$REG ADE_COMPUTER_TEST=1 python3 -I -c "$PGRP" "$L" up two --on fly --yes > "$TMP/o5" 2>&1 < /dev/null & lp=$!
  i=0; until grep -q '^machine exec' "$FAKE_FLY_DIR/calls" 2> /dev/null || [ "$i" -gt 300 ]; do sleep 0.1; i=$((i + 1)); done
  kill -s INT -- "-$lp"
  i=0; until grep -q '^machine stop' "$FAKE_FLY_DIR/calls" 2> /dev/null || [ "$i" -gt 300 ]; do sleep 0.1; i=$((i + 1)); done
  sleep 0.5; kill -s INT -- "-$lp"; wait "$lp"; RC=$?
  [ "$RC" = 1 ] && [ "$(cat "$FAKE_FLY_DIR/apps/$(app_of two)/state")" = stopped ] && grep -q 'up was interrupted. Its Machine is stopped' "$TMP/o5" ||
    fail "a second Ctrl-C during the stop leaves the Machine running: exit $RC, $(cat "$TMP/o5")"
  # finding 2: machine list fails once right after machine run: up lists again and records the Machine
  fresh rm4; echo 1 > "$FAKE_FLY_DIR/fail_next.machine-list"; up_fly blip
  [ "$RC" = 0 ] && grep -q '^machine=0123456789abcd$' "$HOME/.config/ade/computers/blip/fly" || fail "one failed listing after machine run fails up: exit $RC, $ERR"
  # it fails every time: up says a Machine may be running and billed; list and stop ask Fly, and stop stops it
  echo 99 > "$FAKE_FLY_DIR/fail_next.machine-list"; up_fly lost; rm -f "$FAKE_FLY_DIR/fail_next.machine-list"; app="$(app_of lost)"
  [ "$RC" = 1 ] && printf '%s\n' "$ERR" | grep -q 'may be running and billed' && printf '%s\n' "$ERR" | grep -q 'ade-computer stop lost' ||
    fail "up does not say a Machine it could not list may be running: exit $RC, $ERR"
  ac list; printf '%s\n' "$OUT" | grep -Eq "^lost +started +fly:$REG " || fail "list trusts the record over Fly for a Machine it could not list: $OUT"
  ac stop lost; [ "$RC" = 0 ] && [ "$(cat "$FAKE_FLY_DIR/apps/$app/state")" = stopped ] || fail "stop does not stop a Machine up could not list: exit $RC, $ERR"
  # finding 3: rm cannot list the Machines: nothing is deleted
  fresh rm5; up_fly keep; app="$(app_of keep)"; echo 1 > "$FAKE_FLY_DIR/rc.machine-list"; : > "$FAKE_FLY_DIR/calls"; ac rm keep --yes; rm -f "$FAKE_FLY_DIR/rc.machine-list"
  [ "$RC" = 1 ] && [ "$(ncalls destroy)" = 0 ] && [ -d "$FAKE_FLY_DIR/apps/$app" ] && [ -e "$HOME/.config/ade/computers/keep/fly" ] &&
    printf '%s\n' "$ERR" | grep -q 'nothing deleted' || fail "rm deletes without listing the Machines: exit $RC, $(calls | grep destroy), $ERR"
  # finding 5: the record cannot be written once the Machine exists: the Machine is stopped
  fresh rm6; printf 'chmod 500 "%s"\n' "$HOME/.config/ade/computers/ro" > "$FAKE_FLY_DIR/then.machine-run"; up_fly ro
  chmod 700 "$HOME/.config/ade/computers/ro"
  [ "$RC" = 1 ] && [ "$(cat "$FAKE_FLY_DIR/apps/$(app_of ro)/state")" = stopped ] && printf '%s\n' "$ERR" | grep -q 'Machine is stopped' ||
    fail "a record that cannot be written leaves the Machine running: exit $RC, $ERR"
  # round 3, N1: rm cannot list the Machines and the organisation's app list does not show the app as a line of its
  # own (a table, another app): Fly has not said the app is gone, so nothing is deleted, whatever the record names
  fresh rm7; up_fly demo; app="$(app_of demo)"; printf 'ade_computer=someone-else\n' > "$FAKE_FLY_DIR/apps/$app/meta"
  echo 1 > "$FAKE_FLY_DIR/rc.machine-list"; printf 'NAME OWNER STATUS\n%s myorg deployed\n' "$app" > "$FAKE_FLY_DIR/out.apps-list"
  : > "$FAKE_FLY_DIR/calls"; ac rm demo --yes; rm -f "$FAKE_FLY_DIR/rc.machine-list" "$FAKE_FLY_DIR/out.apps-list"
  [ "$RC" = 1 ] && [ "$(ncalls destroy)" = 0 ] && [ -d "$FAKE_FLY_DIR/apps/$app" ] && [ -e "$HOME/.config/ade/computers/demo/fly" ] &&
    printf '%s\n' "$ERR" | grep -q 'nothing deleted' || fail "rm deletes when it cannot list the Machines and the app list is not plain: exit $RC, $(calls | grep destroy), $ERR"
  # round 3, N2: a stop that never ends (fly waiting on the terminal, say) is waited for only so long; up says the
  # Machine may still be running and billed
  fresh rm8; echo '[{"Address": "2a09:8280:1::1"}]' > "$FAKE_FLY_DIR/ips"; echo 30 > "$FAKE_FLY_DIR/stop_seconds"; i=$SECONDS
  ADE_COMPUTER_TEST_STOP_LIMIT=2 up_fly hang; i=$((SECONDS - i)); rm -f "$FAKE_FLY_DIR/ips" "$FAKE_FLY_DIR/stop_seconds"
  [ "$RC" = 1 ] && [ "$i" -lt 15 ] && printf '%s\n' "$ERR" | grep -q 'may still be running and billed: fly machine stop --app=' ||
    fail "a stop that never ends is waited for past the limit: exit $RC after $i s, $ERR"
  # round 3, N3: a Machine Fly lists that names another computer in its metadata is not taken as this one's
  fresh rm9; echo 99 > "$FAKE_FLY_DIR/fail_next.machine-list"; up_fly own; rm -f "$FAKE_FLY_DIR/fail_next.machine-list"; app="$(app_of own)"
  printf 'ade_computer=someone-else\n' > "$FAKE_FLY_DIR/apps/$app/meta"; : > "$FAKE_FLY_DIR/calls"; ac stop own
  [ "$RC" = 1 ] && [ "$(ncalls '^machine stop')" = 0 ] && [ "$(cat "$FAKE_FLY_DIR/apps/$app/state")" = started ] &&
    ! grep -q '^machine=' "$HOME/.config/ade/computers/own/fly" && printf '%s\n' "$ERR" | grep -q 'does not name own' ||
    fail "stop takes a Machine whose metadata names another computer: exit $RC, $(calls | grep 'machine stop'), $ERR"
  [ "$FAILS" = "$f0" ] && pass; }

# round 4, finding 1: an rm that stopped part way (or a Machine deleted in Fly's dashboard) is finished by the next rm:
# Fly saying it has no such id counts as done, and each id leaves the record once it is gone
fly_rm_resumes() { T=fly_rm_resumes; local f0="$FAILS" app rec
  fresh resume; up_fly web; app="$(app_of web)"; rec="$HOME/.config/ade/computers/web/fly"
  # the volume delete fails once: the Machine is gone, the volume and the app are kept
  echo 1 > "$FAKE_FLY_DIR/fail_next.volumes-destroy"; ac rm web --yes
  [ "$RC" = 1 ] && printf '%s\n' "$ERR" | grep -q 'could not delete the volume vol_fake0123abcd' && [ ! -e "$FAKE_FLY_DIR/apps/$app/machine" ] &&
    [ -e "$FAKE_FLY_DIR/apps/$app/volume" ] || fail "the first rm did not stop at the volume: exit $RC, $ERR"
  grep -q '^machine=' "$rec" && fail "the record still names the Machine rm deleted: $(cat "$rec")"
  grep -q '^volume=vol_fake0123abcd$' "$rec" || fail "the record no longer names the volume that is still there: $(cat "$rec")"
  # rm again: the volume and the app are deleted, and the record with them
  : > "$FAKE_FLY_DIR/calls"; ac rm web --yes
  [ "$RC" = 0 ] && [ ! -d "$FAKE_FLY_DIR/apps/$app" ] && [ ! -e "$HOME/.config/ade/computers/web" ] ||
    fail "a second rm does not finish what the first left: exit $RC, $ERR [$(calls | grep destroy)]"
  [ "$(calls | grep destroy | sed "s/ $//")" = "volumes destroy --app=$app --yes -- vol_fake0123abcd
apps destroy --yes -- $app" ] || fail "the second rm does not delete exactly the volume and the app: $(calls | grep destroy)"
  # the Machine deleted by hand (Fly's dashboard): the record still names it, Fly says it has no such Machine
  fresh resume2; up_fly hand; app="$(app_of hand)"; rm -f "$FAKE_FLY_DIR/apps/$app/machine" "$FAKE_FLY_DIR/apps/$app/state"
  : > "$FAKE_FLY_DIR/calls"; ac rm hand --yes
  [ "$RC" = 0 ] && [ ! -d "$FAKE_FLY_DIR/apps/$app" ] && [ ! -e "$HOME/.config/ade/computers/hand" ] ||
    fail "rm stops at a Machine deleted by hand: exit $RC, $ERR [$(calls | grep destroy)]"
  [ "$(calls | grep destroy | sed "s/ $//")" = "machine destroy --app=$app --force -- 0123456789abcd
volumes destroy --app=$app --yes -- vol_fake0123abcd
apps destroy --yes -- $app" ] || fail "rm of a computer whose Machine was deleted by hand: $(calls | grep destroy)"
  # the volume deleted by hand too: the same
  fresh resume3; up_fly both; app="$(app_of both)"; rm -f "$FAKE_FLY_DIR/apps/$app/machine" "$FAKE_FLY_DIR/apps/$app/state" "$FAKE_FLY_DIR/apps/$app/volume"
  ac rm both --yes
  [ "$RC" = 0 ] && [ ! -d "$FAKE_FLY_DIR/apps/$app" ] && [ ! -e "$HOME/.config/ade/computers/both" ] || fail "rm stops at a volume deleted by hand: exit $RC, $ERR"
  # any other failure of a delete still stops rm there, with fly's words, and keeps the record
  fresh resume4; up_fly keep; app="$(app_of keep)"; echo 1 > "$FAKE_FLY_DIR/fail_next.machine-destroy"; : > "$FAKE_FLY_DIR/calls"; ac rm keep --yes
  [ "$RC" = 1 ] && [ "$(ncalls '^volumes destroy\|^apps destroy')" = 0 ] && [ -e "$FAKE_FLY_DIR/apps/$app/volume" ] &&
    grep -q '^machine=0123456789abcd$' "$HOME/.config/ade/computers/keep/fly" || fail "a delete that failed for another reason is taken as done: exit $RC, $ERR [$(calls | grep destroy)]"
  # a listing that fails still deletes nothing, whatever the record names
  echo 1 > "$FAKE_FLY_DIR/rc.machine-list"; : > "$FAKE_FLY_DIR/calls"; ac rm keep --yes; rm -f "$FAKE_FLY_DIR/rc.machine-list"
  [ "$RC" = 1 ] && [ "$(ncalls destroy)" = 0 ] || fail "rm deletes when it cannot list the Machines: exit $RC, $(calls | grep destroy)"
  [ "$FAILS" = "$f0" ] && pass; }

# round 4, finding 3: two runs of up for one name at once: the second stops before its question; a run that ends before
# its record is written (a no, no terminal, an interrupt) leaves the name free
fly_up_twice() { T=fly_up_twice; local f0="$FAILS" h="$TMP/held" d lp s
  fresh twice; d="$HOME/.config/ade/computers/web"
  at_held no "$h" up web --on fly & lp=$!
  asked "$h" || fail "the first up does not ask"
  : > "$FAKE_FLY_DIR/calls"; ac up web --on fly --yes
  [ "$RC" = 2 ] && [ -z "$(made)" ] && printf '%s\n' "$ERR" | grep -q 'another up of it is running' || fail "a second up of the name goes on: exit $RC, $ERR [$(made)]"
  printf '%s\n' "$OUT" | grep -q 'creates, at Fly.io' && fail "the second up shows its plan: $OUT"
  : > "$h.go"; wait "$lp"
  grep -q 'nothing created' "$h.out" 2> /dev/null || fail "the first up was not answered no: $(cat "$h.out" 2> /dev/null)"
  [ ! -e "$d" ] || fail "a no at the question leaves the name taken: $(ls -A "$d")"
  # no terminal to ask at
  ac up web --on fly; [ "$RC" = 2 ] && [ ! -e "$d" ] || fail "an up refused for want of a terminal leaves the name taken: exit $RC"
  # ended (Ctrl-C, TERM) at its question
  for s in INT TERM; do rm -f "$h".*; at_held no "$h" up web --on fly & lp=$!
    if asked "$h"; then kill -s "$s" "$(cat "$h.pid")"; else fail "the up to interrupt ($s) does not ask"; fi; : > "$h.go"; wait "$lp"
    [ ! -e "$d" ] || fail "an up ended ($s) at its question leaves the name taken: $(ls -A "$d")"; done
  # a yes: made, and the name stays taken
  at yes up web --on fly
  [ "$RC" = 0 ] && [ -f "$d/fly" ] && [ -s "$d/password" ] || fail "a yes after all that does not make web: exit $RC, $OUT"
  ac up web --on fly --yes; [ "$RC" = 0 ] && [ "$(made | grep -c '^apps create')" = 1 ] || fail "up of a computer that is up makes another: exit $RC, $(made)"
  [ "$FAILS" = "$f0" ] && pass; }

# round 5: two runs of up for one name started at the same moment: both pass the first check (no folder yet) and meet
# in fly auth whoami, where the fake holds each until both have come (a file each; 60 s at most). Then one takes the
# name and makes one app; the other stops there (exit 2) and makes nothing. mkdir -p in place of mkdir lets both on.
# (The launcher's folders exist already, as for anyone who has a computer: in a home with none, the second run can
# fail earlier, making ~/.config, with exit 1 and nothing made; see the story's "Left".)
fly_up_race() { T=fly_up_race; local f0="$FAILS" i rcs w p=""
  fresh race; ( umask 077; mkdir -p "$HOME/.config/ade/computers" )
  printf '%s\n' 'exec > /dev/null 2>&1; d="$FAKE_FLY_DIR/arrived"; mkdir -p "$d"; : > "$d/$$"; i=0' \
    'while [ "$(ls "$d" | wc -l)" -lt 2 ] && [ "$i" -lt 600 ]; do sleep 0.1; i=$((i + 1)); done' > "$FAKE_FLY_DIR/then.auth-whoami"
  for i in 1 2; do
    ( ADE_COMPUTER_FLY_ORG=$ORG ADE_COMPUTER_FLY_REGION=$REG ADE_COMPUTER_DOCKER="$BIN/docker" ADE_COMPUTER_TEST=1 \
        python3 -I -c "$NOTTY" "$L" up web --on fly --yes > "$TMP/race$i" 2>&1 < /dev/null; echo $? > "$TMP/race$i.rc" ) & p="$p $!"; done
  wait $p
  # (one file per fly auth whoami: two first reads, and since round 6 the one that goes on reads it again after the yes)
  [ "$(ls "$FAKE_FLY_DIR/arrived" 2> /dev/null | wc -l | tr -d ' ')" -ge 2 ] || fail "the two ups did not both reach fly auth whoami"
  rcs="$(cat "$TMP/race1.rc" "$TMP/race2.rc" | sort | tr '\n' ' ')"
  [ "$rcs" = "0 2 " ] || fail "two ups at once do not end one made (0), one refused (2): exits $rcs; $(cat "$TMP/race1" "$TMP/race2" | grep -v '^  ' | head -6)"
  w=1; [ "$(cat "$TMP/race1.rc")" = 2 ] || w=2
  grep -q 'another up of it is running' "$TMP/race$w" || fail "the up refused does not say another up of it is running: $(cat "$TMP/race$w")"
  grep -q 'creates, at Fly.io' "$TMP/race$w" && fail "the up refused shows its plan: $(cat "$TMP/race$w")"
  [ "$(made | grep -c '^apps create')" = 1 ] && [ "$(made | grep -c '^machine run')" = 1 ] && [ "$(ls "$FAKE_FLY_DIR/apps" | wc -l | tr -d ' ')" = 1 ] ||
    fail "two ups at once make more than one app: $(made | cut -c1-80)"
  [ "$(ls "$FAKE_FLY_DIR/apps")" = "$(app_of web)" ] || fail "the record does not name the one app made: $(ls "$FAKE_FLY_DIR/apps"), $(app_of web)"
  [ "$FAILS" = "$f0" ] && pass; }

# round 5: signed in to another Fly account (another fly auth login, or a token of another organisation), which cannot
# see the app, rm forgets nothing and deletes nothing; signed in to the account that made it, rm deletes it all. up
# records the account (what fly auth whoami prints), and stops before anything is made when it cannot record it.
# round 6: rm never forgets a made app by itself, whichever account is signed in: it points at rm --forget instead.
fly_rm_other_account() { T=fly_rm_other_account; local f0="$FAILS" a=alice@example.invalid b=bob@example.invalid app rec d v
  fresh acct; echo "$a" > "$FAKE_FLY_DIR/account"; up_fly web; app="$(app_of web)"; d="$HOME/.config/ade/computers/web"; rec="$d/fly"
  [ "$RC" = 0 ] || { fail "up as $a failed: $ERR"; return; }
  grep -qx "account=$a" "$rec" || fail "up does not record the account that made web: $(cat "$rec")"
  echo "$b" > "$FAKE_FLY_DIR/account"
  for v in --yes ""; do
    : > "$FAKE_FLY_DIR/calls"; ac rm web $v
    [ "$RC" = 1 ] && [ -f "$rec" ] && [ -s "$d/password" ] && [ "$(ncalls destroy)" = 0 ] ||
      fail "rm ${v:-with no terminal} signed in to $b forgets web, made by $a: exit $RC, $ERR [$(calls | grep destroy)]"
    [ -d "$FAKE_FLY_DIR/apps/$app" ] && [ -e "$FAKE_FLY_DIR/apps/$app/machine" ] && [ -e "$FAKE_FLY_DIR/apps/$app/volume" ] ||
      fail "rm ${v:-with no terminal} signed in to $b deletes what $a made"
    printf '%s\n' "$ERR" | grep -F "$a" | grep -F "$b" | grep -qF "sign in to $a" ||
      fail "rm ${v:-with no terminal} does not name both accounts and say to sign in to $a: $ERR"
    printf '%s\n' "$ERR" | grep -qF -- "ade-computer rm web --forget" || fail "rm ${v:-with no terminal} does not point at rm --forget: $ERR"
  done
  # a record with no account (made before up recorded one): the same, the record is kept, and rm says it names none
  cp "$rec" "$TMP/rec"; grep -v '^account=' "$TMP/rec" > "$rec"; : > "$FAKE_FLY_DIR/calls"; ac rm web --yes
  [ "$RC" = 1 ] && [ -f "$rec" ] && [ -d "$FAKE_FLY_DIR/apps/$app" ] && [ "$(ncalls destroy)" = 0 ] &&
    printf '%s\n' "$ERR" | grep -F "$b" | grep -qF 'sign in to the account that made web' ||
    fail "rm forgets a record with no account when $b cannot see the app: exit $RC, $ERR"
  printf '%s\n' "$ERR" | grep -qF 'does not say which Fly account made it' && printf '%s\n' "$ERR" | grep -qF -- "ade-computer rm web --forget" ||
    fail "rm of a record with no account does not say it names none and point at rm --forget: $ERR"
  cp "$TMP/rec" "$rec"
  # signed in to the account that made it: everything is deleted, and the record with it
  echo "$a" > "$FAKE_FLY_DIR/account"; : > "$FAKE_FLY_DIR/calls"; ac rm web --yes
  [ "$RC" = 0 ] && [ ! -d "$FAKE_FLY_DIR/apps/$app" ] && [ ! -e "$d" ] || fail "rm signed in to $a does not remove web: exit $RC, $ERR"
  [ "$(calls | grep destroy | sed "s/ $//")" = "machine destroy --app=$app --force -- 0123456789abcd
volumes destroy --app=$app --yes -- vol_fake0123abcd
apps destroy --yes -- $app" ] || fail "rm signed in to $a does not delete exactly the Machine, the volume and the app: $(calls | grep destroy)"
  # an app whose create failed, in the account signed in (the account the record names): rm does not forget it by
  # itself (exit 1, the record kept); rm --forget --yes removes only the record, with no destroy at all
  echo 1 > "$FAKE_FLY_DIR/rc.apps-create"; up_fly early; rm -f "$FAKE_FLY_DIR/rc.apps-create"; app="$(app_of early)"
  : > "$FAKE_FLY_DIR/calls"; ac rm early --yes
  [ "$RC" = 1 ] && [ -f "$HOME/.config/ade/computers/early/fly" ] && [ "$(ncalls destroy)" = 0 ] && printf '%s\n' "$ERR" | grep -F "$a" | grep -qF -- 'rm early --forget' ||
    fail "rm of an app whose create failed forgets it by itself, or does not point at rm --forget: exit $RC, $OUT $ERR"
  : > "$FAKE_FLY_DIR/calls"; ac rm early --forget --yes
  [ "$RC" = 0 ] && [ ! -e "$HOME/.config/ade/computers/early" ] && [ "$(ncalls destroy)" = 0 ] && printf '%s\n' "$OUT" | grep -qF "$app" &&
    ! printf '%s\n' "$OUT" | grep -q 'nothing of early was made' || fail "rm --forget --yes of an app whose create failed: exit $RC, $OUT $ERR [$(calls | grep destroy)]"
  # what fly auth whoami prints is recorded only if it is one line that is an email address: else up stops first
  for v in "$a FAKE-TOKEN-NEVER-SHOWN" "$(printf '%s\nx' "$a")" "-x@example.invalid" "a=b@example.invalid" "$(printf 'a\033@b')" "not-an-email" "a@b@c"; do
    printf '%s\n' "$v" > "$FAKE_FLY_DIR/out.auth-whoami"; : > "$FAKE_FLY_DIR/calls"; up_fly odd
    [ "$RC" = 3 ] && [ -z "$(made)" ] && [ ! -e "$HOME/.config/ade/computers/odd" ] && [ "$(printf '%s\n' "$ERR" | wc -l | tr -d ' ')" = 1 ] &&
      printf '%s\n' "$ERR" | grep -q 'fly auth whoami' || fail "up goes on when fly auth whoami prints '$v': exit $RC, $ERR [$(made)]"
    printf '%s\n%s\n' "$OUT" "$ERR" | grep -q 'FAKE-TOKEN' && fail "up shows what fly auth whoami printed: $ERR"; done
  # signed in, but fly auth whoami prints nothing: not signed in
  : > "$FAKE_FLY_DIR/out.auth-whoami"; : > "$FAKE_FLY_DIR/calls"; up_fly odd; rm -f "$FAKE_FLY_DIR/out.auth-whoami"
  [ "$RC" = 3 ] && [ -z "$(made)" ] && printf '%s\n' "$ERR" | grep -q 'not signed in' || fail "an empty fly auth whoami is taken as signed in: exit $RC, $ERR"
  [ "$FAILS" = "$f0" ] && pass; }

# round 6: rm --forget removes only the local record of a computer whose app Fly says the account signed in does not
# have, after a yes (a terminal, or --yes), and deletes nothing at Fly; when Fly has the app, --forget is refused
fly_rm_forget() { T=fly_rm_forget; local f0="$FAILS" a=alice@example.invalid b=bob@example.invalid app app2 d rec
  fresh forget; echo "$a" > "$FAKE_FLY_DIR/account"; up_fly web; app="$(app_of web)"; d="$HOME/.config/ade/computers/web"; rec="$d/fly"
  [ "$RC" = 0 ] || { fail "up as $a failed: $ERR"; return; }
  # the app is there for the account signed in: --forget is refused (exit 2), nothing deleted, rm without it named
  : > "$FAKE_FLY_DIR/calls"; ac rm web --forget --yes
  [ "$RC" = 2 ] && [ "$(ncalls destroy)" = 0 ] && [ -f "$rec" ] && [ -e "$FAKE_FLY_DIR/apps/$app/machine" ] && [ -e "$FAKE_FLY_DIR/apps/$app/volume" ] &&
    printf '%s\n' "$ERR" | grep -qF 'ade-computer rm web without --forget' || fail "rm --forget of an app Fly lists is not refused: exit $RC, $ERR [$(calls | grep destroy)]"
  # the listing fails, but fly status finds the app: refused too
  echo 1 > "$FAKE_FLY_DIR/rc.machine-list"; : > "$FAKE_FLY_DIR/calls"; ac rm web --forget --yes; rm -f "$FAKE_FLY_DIR/rc.machine-list"
  [ "$RC" = 2 ] && [ "$(ncalls destroy)" = 0 ] && [ -f "$rec" ] || fail "rm --forget of an app fly status finds is not refused: exit $RC, $ERR"
  # signed in to another account, which cannot see the app: no terminal and no --yes is refused, the record kept
  echo "$b" > "$FAKE_FLY_DIR/account"; : > "$FAKE_FLY_DIR/calls"; ac rm web --forget
  [ "$RC" = 2 ] && [ -f "$rec" ] && [ -s "$d/password" ] && [ "$(ncalls destroy)" = 0 ] && printf '%s\n' "$ERR" | grep -q -- 'add --yes' ||
    fail "rm --forget with no terminal and no --yes is not refused: exit $RC, $ERR"
  echo yes > "$TMP/yes"; ADE_COMPUTER_TEST_TTY="$TMP/yes" ac rm web --forget
  [ "$RC" = 2 ] && [ -f "$rec" ] || fail "a test setting answered rm --forget's question: exit $RC"
  # at a terminal: it asks, saying nothing at Fly is deleted; a no keeps the record
  at no rm web --forget
  printf '%s\n' "$OUT" | grep -qF "nothing at Fly.io is deleted" && printf '%s\n' "$OUT" | grep -q 'Type yes:' && printf '%s\n' "$OUT" | grep -q 'nothing removed' &&
    [ -f "$rec" ] || fail "rm --forget at a terminal does not ask, or a no forgets: exit $RC, $OUT"
  # a yes: only the record goes; the fake's log has no destroy at all, and the app, Machine and volume are still at Fly
  : > "$FAKE_FLY_DIR/calls"; at yes rm web --forget
  [ "$RC" = 0 ] && [ ! -e "$d" ] || fail "rm --forget with a yes does not remove the record: exit $RC, $OUT"
  [ "$(ncalls destroy)" = 0 ] && [ -d "$FAKE_FLY_DIR/apps/$app" ] && [ -e "$FAKE_FLY_DIR/apps/$app/machine" ] && [ -e "$FAKE_FLY_DIR/apps/$app/volume" ] ||
    fail "rm --forget deleted something at Fly: $(calls | grep destroy)"
  printf '%s\n' "$OUT" | grep -F "$app" | grep -qi 'dashboard' || fail "rm --forget does not point at Fly's dashboard for $app: $OUT"
  # --forget --yes with no terminal: the same
  echo "$a" > "$FAKE_FLY_DIR/account"; up_fly web2; app2="$(app_of web2)"; echo "$b" > "$FAKE_FLY_DIR/account"
  : > "$FAKE_FLY_DIR/calls"; ac rm web2 --forget --yes
  [ "$RC" = 0 ] && [ ! -e "$HOME/.config/ade/computers/web2" ] && [ "$(ncalls destroy)" = 0 ] && [ -e "$FAKE_FLY_DIR/apps/$app2/machine" ] ||
    fail "rm --forget --yes: exit $RC, $ERR [$(calls | grep destroy)]"
  # a computer on this machine refuses --forget, saying it is for a computer on Fly, and removes nothing
  ac up loc --image ade-computer:dev; : > "$FAKE_DOCKER_DIR/calls"; ac rm loc --forget --yes
  [ "$RC" = 2 ] && printf '%s\n' "$ERR" | grep -q 'rm --forget.*Fly.io' && ! grep -Eq '^(rm|volume rm|network rm)' "$FAKE_DOCKER_DIR/calls" &&
    [ -d "$HOME/.config/ade/computers/loc" ] || fail "a Docker computer does not refuse --forget clearly: exit $RC, $ERR [$(cat "$FAKE_DOCKER_DIR/calls")]"
  [ "$FAILS" = "$f0" ] && pass; }

# round 6: up reads the Fly account again after the yes (or --yes): another fly auth login meanwhile (in another
# terminal) stops up (exit 3) with nothing made at Fly, no record left and the name given back
fly_up_account_switch() { T=fly_up_account_switch; local f0="$FAILS" a=alice@example.invalid b=bob@example.invalid h="$TMP/switch" lp v
  fresh switch; echo "$a" > "$FAKE_FLY_DIR/account"
  at_held yes "$h" up web --on fly & lp=$!
  if asked "$h"; then echo "$b" > "$FAKE_FLY_DIR/account"; else fail "up does not ask"; fi
  : > "$h.go"; wait "$lp"; RC=$?
  [ "$RC" = 3 ] && [ -z "$(made)" ] && [ -z "$(ls -A "$FAKE_FLY_DIR/apps")" ] && [ ! -e "$HOME/.config/ade/computers/web" ] ||
    fail "up goes on after the account changed at its question: exit $RC, [$(made | cut -c1-60)], $(ls -A "$HOME/.config/ade/computers" 2> /dev/null)"
  tr -d '\r' < "$h.out" | grep -F "$a" | grep -F "$b" | grep -q 'nothing created' || fail "up does not say the account changed and nothing was made: $(tr -d '\r' < "$h.out" | tail -2)"
  # a later up of the name is not refused, and records the account that makes it
  up_fly web
  [ "$RC" = 0 ] && [ "$(made | grep -c '^apps create')" = 1 ] && grep -qx "account=$b" "$HOME/.config/ade/computers/web/fly" ||
    fail "up after the refused one is refused, or records another account: exit $RC, $ERR"
  # --yes: the account changes right after the first read (the fake switches it then); up stops the same way
  fresh switch2; echo "$a" > "$FAKE_FLY_DIR/account"
  printf 'echo %s > "$FAKE_FLY_DIR/account"; rm -f "$FAKE_FLY_DIR/then.auth-whoami"\n' "$b" > "$FAKE_FLY_DIR/then.auth-whoami"
  up_fly web
  [ "$RC" = 3 ] && [ -z "$(made)" ] && [ ! -e "$HOME/.config/ade/computers/web" ] && printf '%s\n' "$ERR" | grep -F "$a" | grep -qF "$b" ||
    fail "up --yes goes on after the account changed: exit $RC, $ERR [$(made | cut -c1-60)]"
  # signed out, or fly auth whoami printing nothing, at the question: up stops the same way
  for v in signed_out out.auth-whoami; do fresh "switch-$v"; rm -f "$h".*
    at_held yes "$h" up web --on fly & lp=$!
    if asked "$h"; then : > "$FAKE_FLY_DIR/$v"; else fail "up does not ask ($v)"; fi
    : > "$h.go"; wait "$lp"; RC=$?
    [ "$RC" = 3 ] && [ -z "$(made)" ] && [ ! -e "$HOME/.config/ade/computers/web" ] || fail "up goes on after $v at its question: exit $RC, [$(made | cut -c1-60)]"
  done
  [ "$FAILS" = "$f0" ] && pass; }

# round 4, finding 4: the Machine gets the host's time zone, as a computer on this machine does (CT1)
fly_time_zone() { T=fly_time_zone; local f0="$FAILS"
  fresh tz; TZ=Europe/Amsterdam up_fly web
  [ "$RC" = 0 ] && calls | grep '^machine run' | grep -q -- ' --env=TZ=Europe/Amsterdam ' || fail "the Machine does not get TZ: $(calls | grep '^machine run' | cut -c1-400)"
  fresh tz2; TZ="" ADE_COMPUTER_LOCALTIME="$TMP/no-localtime" up_fly web
  [ "$RC" = 0 ] || fail "no time zone stops up: exit $RC, $ERR"
  calls | grep '^machine run' | grep -q -- '--env=TZ' && fail "a time zone is passed when none is known: $(calls | grep '^machine run' | cut -c1-400)"
  [ "$FAILS" = "$f0" ] && pass; }

fly_hostile() { T=fly_hostile; local f0="$FAILS" v f d
  fresh hostile
  for v in "-x" "--app=evil" "a b" "\$(x)" "web;rm" "WEB" "wéb" "$(printf 'a\nb')" "$(printf 'a\tb')" "$(printf 'a\rb')"; do
    ac up "$v" --on fly --yes; [ "$RC" = 2 ] || fail "the name '$v' is not refused (exit $RC)"; done
  for v in "--org=evil" "ams;x" "AMS" "Ams" "am" "amsx" "-r" "$(printf 'ams\n')x" "$(printf 'am\001')"; do
    G="$v" ac up web --on fly --yes; [ "$RC" = 2 ] || fail "the region '$v' is not refused (exit $RC)"; done
  for v in "-o" "--app=x" "my org" "MyOrg" "org;x" "$(printf 'org\nx')" "$(printf 'org\033')"; do
    O="$v" ac up web --on fly --yes; [ "$RC" = 2 ] || fail "the organisation '$v' is not refused (exit $RC)"; done
  for v in "--cpus 3" "--cpus -2" "--cpus 2;x" "--cpus 16" "--memory 100m" "--memory 4t" "--memory --x" "--memory 4097m" "--memory 64g" \
           "--home-size 0" "--home-size -5" "--home-size 501" "--home-size 1e3" "--cpu-kind gpu" "--cpu-kind -x" "--image -v" "--image --x" "--image Bad:Ref"; do
    # shellcheck disable=SC2086
    ac up web --on fly --yes $v; [ "$RC" = 2 ] || fail "up --on fly $v is not refused (exit $RC)"; done
  [ -z "$(calls)" ] || fail "fly was called for a refused value: $(calls | head -3)"
  # a record changed by hand cannot hand fly an option
  up_fly web; f="$HOME/.config/ade/computers/web/fly"
  for v in "app=--org=evil" "app=ade-computer-WEB-abcdef" "app=ade-computer-other-abcdef" "machine=-x" "region=$(printf 'am\033')" "volume=vol_x --yes" "bogus=1" "region=fra"; do
    up_fly web; cp "$f" "$TMP/rec"; printf '%s\n' "$v" >> "$f"
    : > "$FAKE_FLY_DIR/calls"; ac stop web
    [ "$RC" = 1 ] && [ -z "$(calls)" ] || fail "a record line '$v' is not refused by stop before fly: exit $RC, $(calls | head -1)"
    : > "$FAKE_FLY_DIR/calls"; ac rm web --yes
    [ "$RC" = 1 ] && [ -z "$(calls)" ] || fail "a record line '$v' is not refused by rm before fly: exit $RC, $(calls | head -1)"
    cp "$TMP/rec" "$f"; done
  calls | grep -Eq ' --app=[^a]| --org=evil' && fail "a hostile value reached fly"
  # B1: rm deletes only this computer's own app, and only Machines whose metadata name it
  up_fly other; cp "$f" "$TMP/rec"; sed -i.bak "s/^app=.*/app=$(app_of other)/" "$f"; rm -f "$f.bak"
  : > "$FAKE_FLY_DIR/calls"; ac rm web --yes
  [ "$RC" = 1 ] && [ "$(ncalls destroy)" = 0 ] || fail "rm deletes another computer's app named in a changed record: exit $RC, $(calls | grep destroy)"
  cp "$TMP/rec" "$f"; printf 'ade_computer=other\n' > "$FAKE_FLY_DIR/apps/$(app_of web)/meta"; : > "$FAKE_FLY_DIR/calls"; ac rm web --yes
  [ "$RC" = 1 ] && [ "$(ncalls destroy)" = 0 ] && [ "$(printf '%s\n' "$ERR" | wc -l | tr -d ' ')" = 1 ] || fail "rm deletes a Machine whose metadata names another computer: exit $RC, $(calls | grep destroy)"
  printf 'ade_computer=web\n' > "$FAKE_FLY_DIR/apps/$(app_of web)/meta"
  # N2: on Fly, --image is an image in Fly's registry, after --
  for v in ade-computer:dev ghcr.io/better-ade/ade-computer:0.1.0 registry.fly.io registry.fly.io/; do
    : > "$FAKE_FLY_DIR/calls"; ac up img --on fly --yes --image "$v"; [ "$RC" = 2 ] && [ -z "$(made)" ] || fail "--image $v is not refused on Fly"; done
  ac up img --on fly --yes --image registry.fly.io/ade-computer-base:v1
  calls | grep '^machine run' | grep -q -- ' -- registry.fly.io/ade-computer-base:v1 /bin/bash -c ' || fail "--image is not passed after --: $(calls | grep '^machine run' | cut -c1-200)"
  # PC26 AC4: or the released image on ghcr.io, by version or by digest; nothing else on ghcr.io and no other registry,
  # refused before fly is called
  d="$(printf '%064d' 0 | tr 0 a)"
  for v in ghcr.io/better-ade/computer:latest ghcr.io/better-ade/computer ghcr.io/better-ade/computer: ghcr.io/better-ade/computer:0.1 \
           ghcr.io/better-ade/computer:0.1.11-rc1 ghcr.io/better-ade/computer:v0.1.11 ghcr.io/better-ade/computer:0.1.11.1 \
           "ghcr.io/better-ade/computer@sha256:${d%?}" "ghcr.io/better-ade/computer@sha256:${d}a" "ghcr.io/better-ade/computer@sha256:$(printf '%064d' 0 | tr 0 A)" \
           "ghcr.io/better-ade/computer:0.1.11@sha256:$d" ghcr.io/better-ade/computer-evil:0.1.11 ghcr.io/better-ade/computerx:0.1.11 \
           ghcr.io/better-ade/other:0.1.11 ghcr.io/better-ade/computer/x:0.1.11 ghcr.io/evil/computer:0.1.11 ghcr.io/better-ade/computer:0.1.11/x \
           GHCR.IO/better-ade/computer:0.1.11 docker.io/better-ade/computer:0.1.11 better-ade/computer:0.1.11 ghcr.io.evil.example/better-ade/computer:0.1.11 \
           quay.io/better-ade/computer:0.1.11 "ghcr.io/better-ade/computer:0.1.11 --app=x" "$(printf 'ghcr.io/better-ade/computer:0.1.11\nx')" \
           "$(printf 'x\nghcr.io/better-ade/computer:0.1.11')" "$(printf 'ghcr.io/better-ade/computer:0.1.11\r')" -ghcr.io/better-ade/computer:0.1.11; do
    : > "$FAKE_FLY_DIR/calls"; ac up gh1 --on fly --yes --image "$v"
    [ "$RC" = 2 ] && [ -z "$(calls)" ] && [ ! -e "$HOME/.config/ade/computers/gh1" ] || fail "--image '$v' is not refused on Fly before fly is called (exit $RC)"; done
  ac up gh2 --on fly --yes --image ghcr.io/better-ade/computer:0.1.9
  [ "$RC" = 0 ] && calls | grep '^machine run' | grep -q -- ' -- ghcr\.io/better-ade/computer:0\.1\.9 /bin/bash -c ' || fail "--image ghcr.io/better-ade/computer:0.1.9 is not run: exit $RC, $ERR"
  ac up gh3 --on fly --yes --image "ghcr.io/better-ade/computer@sha256:$d"
  [ "$RC" = 0 ] && calls | grep '^machine run' | grep -q -- " -- ghcr\\.io/better-ade/computer@sha256:$d /bin/bash -c " || fail "a digest of ghcr.io/better-ade/computer is not run: exit $RC, $ERR"
  [ "$FAILS" = "$f0" ] && pass; }

# PC26 AC1, AC2: with no --image, a new Fly computer runs this launcher's released image from ghcr.io, which Fly
# downloads (nothing is built, fly never runs in image/), also when ADE_COMPUTER_IMAGE names a local image; a VERSION
# that is missing or not x.y.z is refused before anything is made, naming --build and --image
fly_released_image() { T=fly_released_image; local f0="$FAILS" img v c="$TMP/copy" L="$L"
  img="ghcr.io/better-ade/computer:$(tr -d ' \n' < "$R/VERSION")"
  fresh rel; ADE_COMPUTER_IMAGE=ade-computer:dev up_fly web
  [ "$RC" = 0 ] && calls | grep '^machine run' | grep -qF -- " -- $img /bin/bash -c " || fail "the Machine does not run $img: exit $RC, $(calls | grep '^machine run' | cut -c1-300)"
  calls | grep '^machine run' | grep -q -- ' -- \. ' && fail "fly was asked to build image/"
  grep -q '/image$' "$FAKE_FLY_DIR/cwds" && fail "fly was run in image/"
  printf '%s\n' "$OUT" | grep -F -- "$img" | grep -q 'Fly downloads it; nothing is built' || fail "up does not say it runs $img, which Fly downloads: $OUT"
  printf '%s\n%s\n' "$OUT" "$ERR" | grep -Eq "built by Fly's builder|builder builds" && fail "up says Fly's builder builds the image: $OUT $ERR"
  # the question says so too, before anything is made
  fresh rel2; at no up web --on fly
  printf '%s\n' "$OUT" | grep -F -- "$img" | grep -q 'Fly downloads it; nothing is built' && printf '%s\n' "$OUT" | grep -q 'Type yes:' ||
    fail "the question does not name $img and that Fly downloads it: $OUT"
  [ -z "$(made)" ] || fail "a no made something: $(made)"
  # a copy of the launcher whose VERSION is missing or not x.y.z: refused before fly is called or the name is taken
  mkdir -p "$c/image"; cp -R "$R/bin" "$R/lib" "$c/"; L="$c/bin/ade-computer"
  for v in none "" latest 0.1 0.1.11-rc1 v0.1.11 0.1.11.1 "0.1.11 x" --app=x 1.2.x "$(printf '0.1.11\r')" "$(printf '0.1.11\t')"; do
    fresh relv; rm -f "$c/VERSION"; [ "$v" = none ] || printf '%s\n' "$v" > "$c/VERSION"
    up_fly web
    [ "$RC" = 2 ] && [ -z "$(calls)" ] && [ ! -e "$HOME/.config/ade/computers/web" ] || fail "VERSION '$v': up --on fly is not refused before anything is made (exit $RC, $(calls | head -2))"
    printf '%s\n' "$ERR" | grep -q -- '--build' && printf '%s\n' "$ERR" | grep -q -- '--image' || fail "VERSION '$v': the refusal does not name --build and --image: $ERR"
  done
  # there, --image and --build still work
  rm -f "$c/VERSION"; fresh relv2; up_fly web --image registry.fly.io/ade-computer-base:v1
  [ "$RC" = 0 ] || fail "with no VERSION, up --on fly --image fails: exit $RC, $ERR"
  up_fly web2 --build; [ "$RC" = 0 ] || fail "with no VERSION, up --on fly --build fails: exit $RC, $ERR"
  [ "$FAILS" = "$f0" ] && pass; }

# PC26 AC3: --build has Fly's builder build image/ (an image not released yet), as before PC26; with --image, or
# without --on fly, it is refused before fly or docker is called
fly_build_option() { T=fly_build_option; local f0="$FAILS" n a
  fresh build; up_fly web --build
  [ "$RC" = 0 ] && calls | grep '^machine run' | grep -q -- ' -- \. /bin/bash -c ' || fail "--build does not build image/: exit $RC, $(calls | grep '^machine run' | cut -c1-300)"
  n="$(grep -n '^machine run' "$FAKE_FLY_DIR/calls" | head -1 | cut -d: -f1)"
  [ -n "$n" ] && [ "$(sed -n "${n}p" "$FAKE_FLY_DIR/cwds")" -ef "$R/image" ] || fail "machine run . is not run in image/: $(sort -u "$FAKE_FLY_DIR/cwds")"
  printf '%s\n' "$OUT" | grep -q "this repo's image/, built by Fly's builder" || fail "up --build does not say Fly's builder builds image/: $OUT"
  fresh build2
  for a in "--on fly --yes --build --image registry.fly.io/ade-computer-base:v1" "--on fly --yes --image ghcr.io/better-ade/computer:0.1.11 --build" \
           "--build" "--build --yes" "--build --image ade-computer:dev"; do
    # shellcheck disable=SC2086
    ac up web $a; [ "$RC" = 2 ] || fail "up web $a is not refused (exit $RC)"; done
  [ -z "$(calls)" ] && [ ! -s "$FAKE_DOCKER_DIR/calls" ] || fail "fly or docker was called for a refused --build: $(calls | head -2) $(head -2 "$FAKE_DOCKER_DIR/calls" 2> /dev/null)"
  [ ! -e "$HOME/.config/ade/computers/web" ] || fail "a refused --build took the name"
  # a computer already on Fly: --build without --on fly is refused too
  up_fly web2; : > "$FAKE_FLY_DIR/calls"; ac up web2 --build
  [ "$RC" = 2 ] && [ -z "$(calls)" ] || fail "up web2 --build (a Fly computer, no --on fly) is not refused: exit $RC, $(calls | head -2)"
  [ "$FAILS" = "$f0" ] && pass; }

# PC26 AC5: a Docker that does not answer: list prints the computers on Fly and one line that Docker did not answer,
# within the wait plus 3 s, and ends the docker it started
docker_hangs_list() { T=docker_hangs_list; local f0="$FAILS" t
  fresh hang; up_fly web; up_fly shop
  : > "$FAKE_DOCKER_DIR/hang"; t=$SECONDS; ADE_COMPUTER_DOCKER_WAIT=1 ac list
  [ $((SECONDS - t)) -le 3 ] || fail "list took $((SECONDS - t)) s with a hung Docker and a wait of 1 s"
  [ "$RC" = 0 ] && printf '%s\n' "$OUT" | grep -q '^web ' && printf '%s\n' "$OUT" | grep -q '^shop ' || fail "with a hung Docker, list does not show the Fly computers: exit $RC, $OUT"
  [ "$(printf '%s\n' "$ERR" | wc -l | tr -d ' ')" = 1 ] && printf '%s\n' "$ERR" | grep -q 'Docker does not answer' || fail "list does not say in one line that Docker did not answer: $ERR"
  [ -s "$FAKE_DOCKER_DIR/hang.pids" ] || fail "the fake docker did not hang"
  [ -z "$(docker_left)" ] || fail "list left the hung docker running: $(docker_left)"
  [ "$FAILS" = "$f0" ] && pass; }

# PC26 AC6: a Docker that does not answer: up --on fly goes on, as when Docker is not running (it cannot check for a
# computer of that name on this machine, which it does only when Docker answers)
docker_hangs_fly_up() { T=docker_hangs_fly_up; local f0="$FAILS" t
  fresh hangup; : > "$FAKE_DOCKER_DIR/hang"; t=$SECONDS; ADE_COMPUTER_DOCKER_WAIT=1 up_fly web
  [ $((SECONDS - t)) -le 6 ] || fail "up --on fly took $((SECONDS - t)) s with a hung Docker and a wait of 1 s"
  [ "$RC" = 0 ] && [ "$(made | grep -c '^machine run')" = 1 ] || fail "with a hung Docker, up --on fly does not go on: exit $RC, $ERR"
  [ -s "$FAKE_DOCKER_DIR/hang.pids" ] || fail "the fake docker did not hang"
  [ -z "$(docker_left)" ] || fail "up left the hung docker running: $(docker_left)"
  [ "$FAILS" = "$f0" ] && pass; }

fly_docs() { T=fly_docs; local f0="$FAILS" c="$R/.ade/context/computer.md" r="$R/README.md"
  grep -q '^## Drivers' "$c" && grep -q 'fly_' "$c" || fail "the contract does not say what a driver provides"
  grep -q '^## The Fly.io driver (PC4)' "$c" || fail "the contract has no Fly.io section"
  grep -q '^### On Fly.io' "$r" || fail "the README has no Fly.io section"
  for f in "$c" "$r"; do
    grep -q 'no `save`' "$f" && grep -q -- '`--from`' "$f" || fail "$(basename "$f") does not say save and --from are not on Fly"
    grep -qi 'still costs\|costs money' "$f" || fail "$(basename "$f") does not say what leaving things costs"
    grep -qi 'dashboard' "$f" || fail "$(basename "$f") does not say how to remove everything in Fly's dashboard"
  done
  grep -q '^#### Owner check' "$r" || fail "the README has no owner check"
  grep -q 'PC4' "$R/CHANGELOG.md" || fail "the CHANGELOG does not name PC4"
  [ -s "$R/docs/notes/PC4-fly-driver.md" ] || fail "no design note"
  grep -q '^date 2026-11-22$' "$R/lib/fly-prices.txt" && grep -q '^page https://fly.io/docs/about/pricing/$' "$R/lib/fly-prices.txt" || fail "the prices have no date or page"
  [ "$FAILS" = "$f0" ] && pass; }

# --- PC29: upgrade in place, backup, self-host ----------------------------------------------------------------------
OLD=ghcr.io/better-ade/computer:0.1.12; NEW="ghcr.io/better-ade/computer:$(cat "$R/VERSION")"
VOL=vol_fake0123abcd; M1=1123456789abcd
rec_of() { sed -n "s/^$2=//p" "$HOME/.config/ade/computers/$1/fly"; }
# old_web <case>: a computer "web" on Fly made with the older image; the calls so far are forgotten
old_web() { fresh "$1"; up_fly web --image "$OLD"; app="$(app_of web)"; A="$FAKE_FLY_DIR/apps/$app"; : > "$FAKE_FLY_DIR/calls"; }
# knob_off <name>...: a fake-fly knob is set aside (moved, nothing is deleted)
knob_off() { local k; for k in "$@"; do [ ! -e "$FAKE_FLY_DIR/$k" ] || mv "$FAKE_FLY_DIR/$k" "$TMP/knob-off"; done; }
changed() { calls | grep -E '^(apps (create|destroy)|secrets |volumes (create|destroy|update|snapshots)|machine (run|destroy|stop|start)|ips allocate)'; }
no_rm_hint() { ! printf '%s\n%s\n' "$OUT" "$ERR" | grep -q 'ade-computer rm'; }
kept() { printf '%s\n%s\n' "$OUT" "$ERR" | grep -q 'home volume is kept: ade-computer upgrade web finishes it'; }

fly_upgrade_keeps_home() { T=fly_upgrade_keeps_home; local f0="$FAILS" app A run w
  old_web upk
  [ "$(rec_of web image)" = "$OLD" ] || fail "up does not record the image: $(rec_of web image)"
  ac upgrade web --yes; [ "$RC" = 0 ] || fail "upgrade --yes failed: $RC $ERR"
  [ "$(changed | awk '{print $1" "$2}' | tr '\n' ,)" = "machine stop,machine destroy,machine run," ] || fail "not stop, destroy, run only: $(changed)"
  [ "$(cat "$A/image")" = "$NEW" ] || fail "the new Machine does not run the released image: $(cat "$A/image")"
  [ "$(cat "$A/mounted")" = "$VOL:/home/ade" ] || fail "the recorded volume id is not mounted: $(cat "$A/mounted")"
  run="$(calls | grep '^machine run')"
  for w in "--app=$app" "--region=$REG" "--vm-cpu-kind=shared" "--vm-cpus=2" "--vm-memory=4096" "--file-secret=/run/ade-computer/password=ADE_COMPUTER_PW_B64" "--env=ADE_COMPUTER_PASSWORD_FILE=/run/ade-computer/password" "--restart=on-failure" "--metadata=ade_computer=web"; do
    printf '%s' "$run" | grep -qF -- "$w " || fail "machine run lacks $w"; done
  [ "$(rec_of web machine)" = "$M1" ] && [ "$(rec_of web image)" = "$NEW" ] && [ -z "$(rec_of web upgrading)" ] && [ "$(rec_of web volume)" = "$VOL" ] ||
    fail "the record does not hold the new ids and image: $(cat "$HOME/.config/ade/computers/web/fly")"
  : > "$FAKE_FLY_DIR/calls"; ac upgrade web --image "$OLD" --yes
  [ "$RC" = 0 ] && [ "$(cat "$A/image")" = "$OLD" ] && [ "$(rec_of web image)" = "$OLD" ] || fail "--image is not run: $RC $ERR"
  # a stopped computer is upgraded too
  ac stop web; ac upgrade web --yes; [ "$RC" = 0 ] && [ "$(cat "$A/state")" = started ] || fail "a stopped computer is not upgraded: $ERR"
  [ "$FAILS" = "$f0" ] && pass; }

fly_upgrade_asks() { T=fly_upgrade_asks; local f0="$FAILS" app A rec w
  old_web upa; rec="$(cat "$HOME/.config/ade/computers/web/fly")"
  ac upgrade web; [ "$RC" = 2 ] && printf '%s' "$ERR" | grep -q -- '--yes' || fail "no terminal and no --yes is not exit 2: $RC $ERR"
  at no upgrade web; [ "$RC" = 0 ] || fail "a no is not exit 0: $RC"
  printf '%s' "$OUT" | grep -q 'from its pricing page' || fail "the question does not say where the prices are from: $OUT"
  for w in "$OLD" "$NEW" 'is down' 'per 30 days' 'ade-computer backup web' 'dashboard' 'Type yes:' 'nothing changed'; do
    printf '%s' "$OUT" | grep -qF -- "$w" || fail "the question does not say '$w': $OUT"; done
  [ -z "$(changed)" ] && [ "$(cat "$HOME/.config/ade/computers/web/fly")" = "$rec" ] || fail "a no changed something: $(changed)"
  at yes upgrade web; [ "$RC" = 0 ] && [ "$(cat "$A/image")" = "$NEW" ] || fail "a yes does not upgrade: $OUT"
  [ "$FAILS" = "$f0" ] && pass; }

fly_upgrade_refuses() { T=fly_upgrade_refuses; local f0="$FAILS" app A f h="$TMP/upr" p
  # refused <why> <exit>: the command just run exited <exit> and changed nothing at Fly
  refused() { [ "$RC" = "$2" ] && [ -z "$(changed)" ] || fail "$1: exit $RC (wanted $2), $ERR, $(changed)"; }
  old_web upr; f="$HOME/.config/ade/computers/web/fly"
  ac up loc --image ade-computer:dev; ac upgrade loc --yes; refused "a computer on this machine" 2
  printf '%s' "$ERR" | grep -q 'rm loc --keep-home' && printf '%s' "$ERR" | grep -q 'up loc' || fail "a local computer is not told the way: $ERR"
  ac upgrade nothere --yes; refused "no such computer" 4
  ac upgrade web --image ubuntu:24.04 --yes; refused "an image outside FLY_RE_IMAGE" 2
  ac upgrade web --image --yes; refused "no image after --image" 2
  ac upgrade web --cpus 4 --yes; refused "an unknown option" 2
  echo bob@example.invalid > "$FAKE_FLY_DIR/account"
  ac upgrade web --yes; refused "another account" 3
  echo owner@example.invalid > "$FAKE_FLY_DIR/account"
  cp "$A/meta" "$TMP/meta"; echo ade_computer=other > "$A/meta"; ac upgrade web --yes; refused "a Machine that does not name web" 1; cp "$TMP/meta" "$A/meta"
  mv "$A/volume" "$TMP/volume"; ac upgrade web --yes; refused "the recorded volume is not at Fly" 1; mv "$TMP/volume" "$A/volume"
  cp "$f" "$TMP/rec"; mv "$A/machine" "$TMP/machine"
  grep -v '^machine=' "$TMP/rec" | sed 's/^made=.*/made=app,volume/' > "$f"; ac upgrade web --yes; refused "a half-made computer" 1
  printf '%s' "$ERR" | grep -q 'half made' || fail "half made is not said: $ERR"
  cp "$TMP/rec" "$f"; mv "$TMP/machine" "$A/machine"
  echo 1 > "$FAKE_FLY_DIR/rc.machine-list"; ac upgrade web --yes; refused "Fly cannot list" 1; knob_off rc.machine-list
  # the account changes at the question
  at_held yes "$h" upgrade web & p=$!
  if asked "$h"; then echo bob@example.invalid > "$FAKE_FLY_DIR/account"; else fail "upgrade did not ask"; fi; touch "$h.go"
  wait "$p"; RC=$?; ERR="$(cat "$h.out")"; refused "an account that changed at the question" 3
  [ "$FAILS" = "$f0" ] && pass; }

fly_upgrade_resume() { T=fly_upgrade_resume; local f0="$FAILS" app A how
  for how in rc.machine-destroy rc.machine-run fail_after.machine-run; do
    old_web "ups-$how"
    case "$how" in fail_after.*) : > "$FAKE_FLY_DIR/$how" ;; *) echo 1 > "$FAKE_FLY_DIR/$how" ;; esac
    ac upgrade web --yes
    [ "$RC" = 1 ] && kept && no_rm_hint || fail "$how: exit $RC: $OUT $ERR"
    [ "$(rec_of web upgrading)" = "$NEW" ] && [ "$(rec_of web image)" = "$OLD" ] || fail "$how: the record does not say it is upgrading"
    [ "$(cat "$A/volume" 2> /dev/null)" = "$VOL" ] && [ "$(ncalls '^volumes destroy')" = 0 ] || fail "$how: the volume is not kept"
    knob_off "$how"
    ac list; printf '%s\n' "$OUT" | grep -Eq '^web +upgrading ' || fail "$how: list does not say upgrading: $OUT"; no_rm_hint || fail "$how: list suggests rm"
    : > "$FAKE_FLY_DIR/calls"
    ac up web --yes; [ "$RC" = 1 ] && kept && no_rm_hint && [ -z "$(changed)" ] || fail "$how: up: $RC $ERR $(changed)"
    ac open web; [ "$RC" = 1 ] && kept && no_rm_hint || fail "$how: open: $ERR"
    ac shell web; [ "$RC" = 1 ] && kept && no_rm_hint || fail "$how: shell: $ERR"
    ac stop web; no_rm_hint && kept && [ "$(ncalls '^machine start')" = 0 ] || fail "$how: stop: $OUT $ERR"
    : > "$FAKE_FLY_DIR/calls"
    ac upgrade web --yes; [ "$RC" = 0 ] && [ "$(cat "$A/image")" = "$NEW" ] && [ "$(cat "$A/state")" = started ] && [ -z "$(rec_of web upgrading)" ] ||
      fail "$how: a second upgrade does not finish it: $RC $ERR"
    [ "$how" != fail_after.machine-run ] || [ "$(ncalls "^machine destroy .*$M1")" = 1 ] || fail "$how: the leftover Machine is not removed first: $(changed)"
  done
  # a resume with no --image goes to the image the unfinished upgrade named, not this launcher's
  old_web ups-target; echo 1 > "$FAKE_FLY_DIR/rc.machine-run"; ac upgrade web --image ghcr.io/better-ade/computer:0.1.11 --yes; knob_off rc.machine-run
  ac upgrade web --yes; [ "$(cat "$A/image")" = ghcr.io/better-ade/computer:0.1.11 ] || fail "a resume does not keep the target: $(cat "$A/image")"
  [ "$FAILS" = "$f0" ] && pass; }

fly_upgrade_rollback() { T=fly_upgrade_rollback; local f0="$FAILS" app A how f
  for how in health ips; do
    old_web "upb-$how"
    case "$how" in health) echo sick > "$FAKE_FLY_DIR/health" ;; ips) echo '[{"Address":"1.2.3.4"}]' > "$FAKE_FLY_DIR/ips" ;; esac
    ac upgrade web --yes
    [ "$RC" = 1 ] && kept && no_rm_hint && printf '%s' "$ERR" | grep -qF "ade-computer upgrade web --image $OLD" || fail "$how: the way back is not given: $RC $ERR"
    [ "$(cat "$A/state")" = stopped ] && [ "$(ncalls "^machine stop .*$M1")" -ge 1 ] || fail "$how: the new Machine is not stopped"
    knob_off health ips
    ac upgrade web --image "$OLD" --yes; [ "$RC" = 0 ] && [ "$(cat "$A/image")" = "$OLD" ] && [ -z "$(rec_of web upgrading)" ] || fail "$how: going back fails: $ERR"
  done
  # a computer made before the image was recorded
  old_web upb-norec; f="$HOME/.config/ade/computers/web/fly"; grep -v '^image=' "$f" > "$TMP/rec"; cp "$TMP/rec" "$f"
  echo '[{"Address":"1.2.3.4"}]' > "$FAKE_FLY_DIR/ips"; ac upgrade web --yes
  [ "$RC" = 1 ] && printf '%s' "$OUT$ERR" | grep -q 'old image is not recorded' || fail "an unrecorded old image is not said: $OUT $ERR"
  [ "$FAILS" = "$f0" ] && pass; }

fly_upgrade_interrupted() { T=fly_upgrade_interrupted; local f0="$FAILS" app A sig step p i
  for sig in INT TERM HUP; do for step in stop destroy run exec; do
    old_web "upi-$sig-$step"
    # the signal goes to the launcher's process group while that fly call is running
    printf 'touch "%s/reached"; sleep 1\n' "$FAKE_FLY_DIR" > "$FAKE_FLY_DIR/then.machine-$step"
    ADE_COMPUTER_DOCKER="$BIN/docker" ADE_COMPUTER_TEST=1 python3 -I -c "$PGRP" "$L" upgrade web --yes > "$TMP/out" 2> "$TMP/err" < /dev/null & p=$!
    i=0; until [ -e "$FAKE_FLY_DIR/reached" ] || [ "$i" -gt 300 ]; do sleep 0.1; i=$((i + 1)); done
    knob_off "then.machine-$step"; kill -s "$sig" -- "-$p" 2> /dev/null; wait "$p"; RC=$?; OUT="$(cat "$TMP/out")"; ERR="$(cat "$TMP/err")"
    [ "$RC" = 1 ] && kept && no_rm_hint || fail "$sig at $step: exit $RC: $ERR"
    [ ! -e "$A/machine" ] || [ "$(cat "$A/state")" = stopped ] || fail "$sig at $step: a Machine is left running"
    ac upgrade web --yes; [ "$RC" = 0 ] && [ "$(cat "$A/image")" = "$NEW" ] || fail "$sig at $step: not finished by a second upgrade: $ERR"
  done; done
  [ "$FAILS" = "$f0" ] && pass; }

# a signal to the launcher's process group while fly's machine <step> runs, in an upgrade of web
upgrade_signal() { local sig="$1" step="$2" p i
  printf 'touch "%s/reached"; sleep 1\n' "$FAKE_FLY_DIR" > "$FAKE_FLY_DIR/then.machine-$step"
  ADE_COMPUTER_DOCKER="$BIN/docker" ADE_COMPUTER_TEST=1 python3 -I -c "$PGRP" "$L" upgrade web --yes > "$TMP/out" 2> "$TMP/err" < /dev/null & p=$!
  i=0; until [ -e "$FAKE_FLY_DIR/reached" ] || [ "$i" -gt 300 ]; do sleep 0.1; i=$((i + 1)); done
  knob_off "then.machine-$step"; kill -s "$sig" -- "-$p" 2> /dev/null; wait "$p"; RC=$?; OUT="$(cat "$TMP/out")"; ERR="$(cat "$TMP/err")"; }
may_bill() { printf '%s' "$ERR" | grep -q 'may still be running and billed' && printf '%s' "$ERR" | grep -q 'ade-computer stop web'; }

fly_upgrade_old_machine_listed() { T=fly_upgrade_old_machine_listed; local f0="$FAILS" app A
  old_web upg; : > "$FAKE_FLY_DIR/linger"
  ac upgrade web --yes; [ "$RC" = 0 ] && [ "$(rec_of web machine)" = "$M1" ] && [ -z "$(rec_of web upgrading)" ] ||
    fail "the destroyed Machine still listed is taken as the new one: $RC $(rec_of web machine) $ERR"
  old_web upg2; : > "$FAKE_FLY_DIR/linger"
  upgrade_signal INT run
  [ "$RC" = 1 ] && kept && [ "$(cat "$A/state")" = stopped ] || fail "with the old Machine still listed the new one is left running: $RC $(cat "$A/state") $ERR"
  [ "$FAILS" = "$f0" ] && pass; }

fly_upgrade_interrupt_warns() { T=fly_upgrade_interrupt_warns; local f0="$FAILS" app A
  old_web upw; upgrade_signal INT run
  [ "$RC" = 1 ] && may_bill || fail "an interrupt at the launch does not say a Machine may still appear: $ERR"
  # the listing that asks whose the Machines are fails
  old_web upw2
  printf 'echo 1 > "%s/fail_next.machine-list"\n' "$FAKE_FLY_DIR" > "$FAKE_FLY_DIR/then.machine-list.later"
  printf 'mv "%s/then.machine-list.later" "%s/then.machine-list"; touch "%s/reached"; sleep 1\n' "$FAKE_FLY_DIR" "$FAKE_FLY_DIR" "$FAKE_FLY_DIR" > "$FAKE_FLY_DIR/then.machine-run"
  ADE_COMPUTER_DOCKER="$BIN/docker" ADE_COMPUTER_TEST=1 python3 -I -c "$PGRP" "$L" upgrade web --yes > "$TMP/out" 2> "$TMP/err" < /dev/null & p=$!
  i=0; until [ -e "$FAKE_FLY_DIR/reached" ] || [ "$i" -gt 300 ]; do sleep 0.1; i=$((i + 1)); done
  knob_off then.machine-run; kill -s INT -- "-$p" 2> /dev/null; wait "$p"; RC=$?; OUT="$(cat "$TMP/out")"; ERR="$(cat "$TMP/err")"
  [ "$RC" = 1 ] && kept && may_bill && printf '%s' "$ERR" | grep -q "$M1" || fail "when fly cannot say whose the Machine is, its id is not named: $RC $ERR"
  [ "$FAILS" = "$f0" ] && pass; }

fly_upgrade_stop_fails() { T=fly_upgrade_stop_fails; local f0="$FAILS" app A
  old_web upsf; : > "$FAKE_FLY_DIR/stop_noop"
  ac upgrade web --yes; [ "$RC" = 1 ] && may_bill && [ -z "$(calls | grep '^machine destroy')" ] || fail "a failed stop does not say the Machine may run: $RC $ERR"
  [ "$FAILS" = "$f0" ] && pass; }

# a record that cannot be written once the old Machine is gone still says the volume is kept and what finishes it
fly_upgrade_record_unwritable() { T=fly_upgrade_record_unwritable; local f0="$FAILS" app A step d
  for step in destroy exec; do
    old_web "upro-$step"; d="$HOME/.config/ade/computers/web"
    printf 'chmod 500 "%s"\n' "$d" > "$FAKE_FLY_DIR/then.machine-$step"
    ac upgrade web --yes; chmod 700 "$d"; knob_off "then.machine-$step"
    [ "$RC" = 1 ] && kept && no_rm_hint || fail "$step: $RC $ERR"
    ac upgrade web --yes; [ "$RC" = 0 ] && [ "$(cat "$A/image")" = "$NEW" ] && [ -z "$(rec_of web upgrading)" ] || fail "$step: a second upgrade does not finish it: $RC $ERR"
  done
  [ "$FAILS" = "$f0" ] && pass; }

fly_backup_account_switch() { T=fly_backup_account_switch; local f0="$FAILS" app A h="$TMP/bsw" p
  old_web bksw
  at_held yes "$h" backup web & p=$!
  asked "$h" || fail "backup did not ask"
  echo bob@example.invalid > "$FAKE_FLY_DIR/account"; : > "$h.go"; wait "$p"; RC=$?
  [ "$RC" = 3 ] && [ -z "$(changed)" ] || fail "an account that changed at the question: $RC $(changed)"
  [ "$FAILS" = "$f0" ] && pass; }

# a record that cannot be read is not replaced by an empty one
fly_record_kept() { T=fly_record_kept; local f0="$FAILS" f="$TMP/rec"
  printf 'app=a\nupgrading=b\n' > "$f"; chmod 000 "$f"
  bash -c 'die() { exit "$1"; }; . "$1"; F="$2"; fly_rec() { echo "$F"; }; fly_drop web upgrading' _ "$R/lib/ade-computer-fly.sh" "$f" > /dev/null 2>&1
  chmod 600 "$f"; [ "$(sed -n 1p "$f")" = app=a ] || fail "the record was replaced: $(cat "$f")"
  [ "$FAILS" = "$f0" ] && pass; }

fly_backup() { T=fly_backup; local f0="$FAILS" app A w
  old_web bk
  ac backup web; [ "$RC" = 2 ] && [ -z "$(changed)" ] || fail "no terminal and no --yes: $RC $(changed)"
  at no backup web
  for w in '$0.08/GB/month' '10 GB free' 'sign-ins' '5 days' 'Type yes:'; do printf '%s' "$OUT" | grep -qF -- "$w" || fail "the question does not say '$w': $OUT"; done
  [ -z "$(changed)" ] || fail "a no changed something: $(changed)"
  ac backup web --yes; [ "$RC" = 0 ] && [ "$(changed | sed 's/ $//')" = "volumes snapshots create --app=$app -- $VOL" ] || fail "not one snapshot of the recorded volume: $RC $ERR $(changed)"
  : > "$FAKE_FLY_DIR/calls"; cp "$A/meta" "$TMP/meta"; echo ade_computer=other > "$A/meta"
  ac backup web --yes; [ "$RC" = 1 ] && [ -z "$(changed)" ] || fail "a Machine that does not name web: $RC $(changed)"; cp "$TMP/meta" "$A/meta"
  echo bob@example.invalid > "$FAKE_FLY_DIR/account"; ac backup web --yes; [ "$RC" = 3 ] && [ -z "$(changed)" ] || fail "another account: $RC"
  echo owner@example.invalid > "$FAKE_FLY_DIR/account"
  echo 1 > "$FAKE_FLY_DIR/rc.volumes-snapshots"; ac backup web --yes; [ "$RC" = 1 ] && printf '%s' "$ERR" | grep -q 'no snapshot was made' || fail "a failure: $RC $ERR"
  ac up loc --image ade-computer:dev; : > "$FAKE_FLY_DIR/calls"; ac backup loc --yes; [ "$RC" = 2 ] && [ -z "$(calls)" ] && printf '%s' "$ERR" | grep -q 'rm loc --keep-home' || fail "a local computer: $RC $ERR"
  [ "$FAILS" = "$f0" ] && pass; }

fly_backup_daily() { T=fly_backup_daily; local f0="$FAILS" app A
  old_web bkd
  ac backup web --daily; [ "$RC" = 2 ] && [ -z "$(changed)" ] || fail "--daily does not ask: $RC $(changed)"
  at yes backup web --daily; [ "$RC" = 0 ] && printf '%s' "$OUT" | grep -q 'sign-ins' && [ "$(changed | sed 's/ $//')" = "volumes update --app=$app --scheduled-snapshots=true -- $VOL" ] || fail "--daily: $RC $OUT $(changed)"
  : > "$FAKE_FLY_DIR/calls"; ac backup web --no-daily; [ "$RC" = 0 ] && [ "$(changed | sed 's/ $//')" = "volumes update --app=$app --scheduled-snapshots=false -- $VOL" ] || fail "--no-daily: $RC $ERR $(changed)"
  : > "$FAKE_FLY_DIR/calls"; ac backup web --daily --no-daily --yes; [ "$RC" = 2 ] && [ -z "$(changed)" ] || fail "both is not refused: $RC"
  : > "$FAKE_FLY_DIR/calls"; up_fly web2; calls | grep -q '^volumes create .*--scheduled-snapshots=false' || fail "up no longer keeps snapshots off"
  [ "$FAILS" = "$f0" ] && pass; }

fly_rm_names_snapshots() { T=fly_rm_names_snapshots; local f0="$FAILS" app A
  old_web rmsn; at no rm web
  printf '%s' "$OUT" | grep -qF 'Snapshots taken of the volume may stay at Fly.io until their retention ends.' || fail "rm's question does not say snapshots may remain: $OUT"
  [ "$FAILS" = "$f0" ] && pass; }

# --- a computer that may still be billed is never forgotten ---------------------------------------------------------
# has_record <name> <app>: its record and the app are still there
has_record() { [ -f "$HOME/.config/ade/computers/$1/fly" ] && [ -d "$FAKE_FLY_DIR/apps/$2" ]; }
# rm deletes nothing unless Fly answers with the app's volumes: up may have missed one (a create that failed late)
fly_rm_needs_the_volumes() { T=fly_rm_needs_the_volumes; local f0="$FAILS" app how
  for how in fails empty garbage cut nolist; do
    fresh "rmv-$how"; : > "$FAKE_FLY_DIR/fail_after.volumes-create"; up_fly web; rm -f "$FAKE_FLY_DIR/fail_after.volumes-create"; app="$(app_of web)"
    [ "$RC" = 1 ] && [ -e "$FAKE_FLY_DIR/apps/$app/volume" ] && ! grep -q '^volume=' "$HOME/.config/ade/computers/web/fly" || fail "$how: the volume was not made unrecorded"
    printf '%s' "$ERR" | grep -q 'volume.*costs money while it exists' || fail "$how: up does not say a volume may cost money: $ERR"
    case "$how" in fails) echo 1 > "$FAKE_FLY_DIR/rc.volumes-list" ;; empty) : > "$FAKE_FLY_DIR/out.volumes-list" ;;
      garbage) echo '<html>502</html>' > "$FAKE_FLY_DIR/out.volumes-list" ;; cut) printf '[\n  {\n    "id": "vol_f' > "$FAKE_FLY_DIR/out.volumes-list" ;;
      nolist) echo '[{"error":"try again"}]' > "$FAKE_FLY_DIR/out.volumes-list" ;; esac
    echo 1 > "$FAKE_FLY_DIR/rc.apps-destroy"; : > "$FAKE_FLY_DIR/out.apps-list"; : > "$FAKE_FLY_DIR/calls"; ac rm web --yes
    [ "$RC" = 1 ] && has_record web "$app" && [ "$(ncalls destroy)" = 0 ] && printf '%s' "$ERR" | grep -q 'could not list.*volumes.*record is kept' ||
      fail "$how: rm goes on without the volumes: $RC $OUT $ERR [$(calls | grep destroy)]"
    rm -f "$FAKE_FLY_DIR"/rc.* "$FAKE_FLY_DIR"/out.*; ac rm web --yes
    [ "$RC" = 0 ] && [ ! -e "$HOME/.config/ade/computers/web" ] && [ ! -d "$FAKE_FLY_DIR/apps/$app" ] && calls | grep -q "^volumes destroy --app=$app" ||
      fail "$how: the next rm does not delete the volume up missed: $RC $ERR"; done
  # null is flyctl's word for no volumes, as [] is
  fresh rmv-null; echo 1 > "$FAKE_FLY_DIR/rc.volumes-create"; up_fly web; echo null > "$FAKE_FLY_DIR/out.volumes-list"; ac rm web --yes
  [ "$RC" = 0 ] && [ ! -e "$HOME/.config/ade/computers/web" ] || fail "rm stops at a computer with no volume (null): $RC $ERR"
  [ "$FAILS" = "$f0" ] && pass; }
# apps destroy failed: only Fly saying it cannot find that app, to the account that just listed it, drops the record
fly_rm_needs_proof() { T=fly_rm_needs_proof; local f0="$FAILS" app how
  for how in empty garbage other status_fails status_other; do
    fresh "rmp-$how"; up_fly web; app="$(app_of web)"; echo 1 > "$FAKE_FLY_DIR/rc.apps-destroy"
    case "$how" in empty) : > "$FAKE_FLY_DIR/out.apps-list" ;; garbage) echo '<html>502</html>' > "$FAKE_FLY_DIR/out.apps-list" ;;
      other) echo another-app > "$FAKE_FLY_DIR/out.apps-list" ;; status_fails) echo 1 > "$FAKE_FLY_DIR/rc.status---app=$app" ;;
      status_other) echo 1 > "$FAKE_FLY_DIR/rc.status---app=$app"; echo 'Error: Could not find App "another-app"' > "$FAKE_FLY_DIR/err.status---app=$app" ;; esac
    ac rm web --yes
    [ "$RC" = 1 ] && has_record web "$app" && printf '%s' "$ERR" | grep -q 'record is kept' && ! printf '%s' "$OUT" | grep -q 'is removed' ||
      fail "$how: rm forgets an app Fly did not say is gone: $RC $OUT $ERR"; done
  # the app went although apps destroy failed (a late error): Fly says it cannot find it
  fresh rmp-gone; up_fly web; : > "$FAKE_FLY_DIR/fail_after.apps-destroy"; ac rm web --yes
  [ "$RC" = 0 ] && [ ! -e "$HOME/.config/ade/computers/web" ] || fail "an app Fly says is gone is not forgotten: $RC $ERR"
  # the same words to another account prove nothing
  fresh rmp-acct; up_fly web; app="$(app_of web)"; echo 1 > "$FAKE_FLY_DIR/fail_next.apps-destroy"
  echo "echo bob@example.invalid > '$FAKE_FLY_DIR/account'" > "$FAKE_FLY_DIR/then.volumes-destroy"; ac rm web --yes
  [ "$RC" = 1 ] && has_record web "$app" || fail "another account not seeing the app makes rm forget it: $RC $OUT $ERR"
  [ "$FAILS" = "$f0" ] && pass; }
# list: half-made only when Fly answered and lists no Machine
fly_state_unknown() { T=fly_state_unknown; local f0="$FAILS" how want
  fresh unk; echo 1 > "$FAKE_FLY_DIR/rc.machine-run"; up_fly half; rm -f "$FAKE_FLY_DIR/rc.machine-run"
  for how in answered null fails empty garbage; do want=unknown; rm -f "$FAKE_FLY_DIR/rc.machine-list" "$FAKE_FLY_DIR/out.machine-list"
    case "$how" in answered) want=half-made ;; null) want=half-made; echo null > "$FAKE_FLY_DIR/out.machine-list" ;; fails) echo 1 > "$FAKE_FLY_DIR/rc.machine-list" ;;
      empty) : > "$FAKE_FLY_DIR/out.machine-list" ;; garbage) echo '<html>502</html>' > "$FAKE_FLY_DIR/out.machine-list" ;; esac
    ac list; printf '%s\n' "$OUT" | grep -Eq "^half +$want +fly:$REG " || fail "$how: list does not say $want: $OUT"
    [ "$want" = half-made ] || { ac up half --yes; [ "$RC" = 1 ] && ! printf '%s' "$ERR" | grep -q 'half made' || fail "$how: up says half made: $RC $ERR"; }; done
  # a Machine Fly lists that is not this computer's: not "no Machine"
  rm -f "$FAKE_FLY_DIR/out.machine-list"; echo abcdef0123456789 > "$FAKE_FLY_DIR/apps/$(app_of half)/machine"; echo started > "$FAKE_FLY_DIR/apps/$(app_of half)/state"
  echo ade_computer=someone-else > "$FAKE_FLY_DIR/apps/$(app_of half)/meta"; ac list
  printf '%s\n' "$OUT" | grep -Eq "^half +unknown +fly:$REG " || fail "another computer's Machine shows as: $OUT"
  [ "$FAILS" = "$f0" ] && pass; }
# Ctrl-C (INT to the process group) while fly makes the app, the volume or the Machine: up says what may cost money
fly_up_interrupted_early() { T=fly_up_interrupted_early; local f0="$FAILS" step lp i app want
  for step in apps-create volumes-create machine-run; do
    fresh "early-$step"; echo 'sleep 5' > "$FAKE_FLY_DIR/then.$step"
    ADE_COMPUTER_FLY_ORG=$ORG ADE_COMPUTER_FLY_REGION=$REG ADE_COMPUTER_TEST=1 python3 -I -c "$PGRP" "$L" up cut --on fly --yes > "$TMP/early" 2>&1 < /dev/null & lp=$!
    i=0; until grep -q "^$(echo "$step" | tr - ' ')" "$FAKE_FLY_DIR/calls" 2> /dev/null || [ "$i" -gt 300 ]; do sleep 0.1; i=$((i + 1)); done
    sleep 1; kill -s INT -- "-$lp"; wait "$lp"; RC=$?; app="$(app_of cut)"
    case "$step" in apps-create) want='up was interrupted.*no volume or Machine was made.*ade-computer rm cut' ;;
      volumes-create) want='up was interrupted.*volume.*costs money while it exists.*ade-computer rm cut' ;;
      *) want='up was interrupted. Its Machine is stopped; the volume still costs money' ;; esac
    [ "$RC" = 1 ] && has_record cut "$app" && grep -q "$want" "$TMP/early" || fail "$step: exit $RC, $(cat "$TMP/early")"
    [ "$step" != machine-run ] || [ "$(cat "$FAKE_FLY_DIR/apps/$app/state")" = stopped ] || fail "the Machine is left running"
    rm -f "$FAKE_FLY_DIR/then.$step"; ac rm cut --yes; [ "$RC" = 0 ] && [ ! -d "$FAKE_FLY_DIR/apps/$app" ] || fail "$step: rm does not remove what was made: $RC $ERR"; done
  [ "$FAILS" = "$f0" ] && pass; }
# what fly prints on standard error reaches the terminal line by line, with no control character, and its exit code counts
fly_words_cleaned() { T=fly_words_cleaned; local f0="$FAILS" k app
  # said <what>: ERR holds fly's two lines as text, and no control character but the line break
  said() { printf '%s\n' "$ERR" | grep -q '^\]0;owned\[31mline one$' && printf '%s\n' "$ERR" | grep -q '^line two$' || fail "$1: fly's words are lost: $ERR"
    [ "$(printf '%s' "$ERR" | tr -d '\n' | LC_ALL=C tr -dc '[:cntrl:]' | wc -c | tr -d ' ')" = 0 ] || fail "$1: control characters reach the terminal: $(printf '%s' "$ERR" | cat -v)"; }
  bad() { printf '\033]0;owned\007\033[31mline one\r\nline two' > "$FAKE_FLY_DIR/err.$1"; }
  for k in apps-create secrets-import volumes-create machine-run; do
    fresh "words-$k"; bad "$k"; up_fly web; said "$k"; [ "$RC" = 0 ] || fail "$k: a call that worked fails up: $RC $ERR"
    fresh "wordsf-$k"; bad "$k"; echo 7 > "$FAKE_FLY_DIR/rc.$k"; up_fly web; said "$k failing"; [ "$RC" = 1 ] || fail "$k: a failed call does not fail up: $RC"; done
  fresh words-build; bad machine-run; up_fly web --build; said "machine run --build"
  fresh words; up_fly web; app="$(app_of web)"
  bad volumes-snapshots; ac backup web --yes; said "backup"; bad volumes-update; ac backup web --daily --yes; said "backup --daily"
  bad "proxy---app=$app"; echo 1 > "$FAKE_FLY_DIR/rc.proxy---app=$app"; ac open web
  [ "$RC" = 1 ] && printf '%s' "$ERR" | grep -q 'did not open: .*line one.*line two' && [ "$(printf '%s' "$ERR" | LC_ALL=C tr -dc '\033\007\r' | wc -c | tr -d ' ')" = 0 ] || fail "open: $RC $(printf '%s' "$ERR" | cat -v)"
  ac stop web; bad machine-start; ac up web --yes; said "machine start"
  bad machine-destroy; ac upgrade web --yes; said "machine destroy"
  bad volumes-destroy; echo 1 > "$FAKE_FLY_DIR/rc.volumes-destroy"; ac rm web --yes; said "volumes destroy failing"; [ "$RC" = 1 ] || fail "a failed volumes destroy: $RC"
  rm -f "$FAKE_FLY_DIR"/err.* "$FAKE_FLY_DIR"/rc.*; bad apps-destroy; ac rm web --yes; said "apps destroy"
  [ "$FAILS" = "$f0" ] && pass; }
# an exported SHELLOPTS=xtrace (set -x in a shell that exports it) traces nothing: the trace would show the password
xtrace_off() { T=xtrace_off; local f0="$FAILS" pw
  fresh xtr; env SHELLOPTS=xtrace ADE_COMPUTER_FLY_ORG=$ORG ADE_COMPUTER_FLY_REGION=$REG ADE_COMPUTER_TEST=1 "$L" up web --on fly --yes > "$TMP/x" 2>&1 < /dev/null; RC=$?
  pw="$(cat "$HOME/.config/ade/computers/web/password")"
  [ "$RC" = 0 ] && [ -n "$pw" ] || fail "up under xtrace: $RC"
  ! grep -qF -- "$pw" "$TMP/x" || fail "the trace shows the desktop password"
  ! grep -q '^+' "$TMP/x" || fail "the launcher is traced: $(grep -m 3 '^+' "$TMP/x" | cut -c1-200)"
  [ "$FAILS" = "$f0" ] && pass; }

# --- the fix round: a new computer's record, a stop that did not happen, a first record cut short ---------------------
rec_f() { printf '%s/.config/ade/computers/%s/fly' "$HOME" "$1"; }
# rm drops the record only of the computer it asked about: another rm and up of the name may have run since
fly_rm_newer_record() { T=fly_rm_newer_record; local f0="$FAILS" h old new pid how
  for how in rm forget; do
    fresh "nrec-$how"; h="$TMP/nrec-$how"; up_fly web; old="$(app_of web)"
    if [ "$how" = rm ]; then at_held yes "$h" rm web & pid=$!
    else rm -rf "$FAKE_FLY_DIR/apps/$old"; at_held yes "$h" rm web --forget & pid=$!; fi
    asked "$h" || fail "$how: rm did not ask"
    if [ "$how" = rm ]; then ac rm web --yes; else ac rm web --forget --yes; fi; [ "$RC" = 0 ] || fail "$how: the other rm: $RC $ERR"
    up_fly web; new="$(app_of web)"; cp "$(rec_f web)" "$h.rec"; : > "$FAKE_FLY_DIR/calls"
    : > "$h.go"; wait "$pid"; RC=$?
    [ "$new" != "$old" ] && [ "$RC" = 1 ] && has_record web "$new" && cmp -s "$h.rec" "$(rec_f web)" && [ "$(ncalls destroy)" = 0 ] && grep -q "$new.*kept" "$h.out" ||
      fail "$how: the yes to the old computer reaches the new one: $RC $(cat "$h.out") [$(calls | grep destroy)]"; done
  # the folder gone and not made again: nothing to remove, and rm does not say it removed it
  fresh nrec-gone; h="$TMP/nrec-gone"; up_fly web; at_held yes "$h" rm web & pid=$!; asked "$h"; ac rm web --yes; : > "$h.go"; wait "$pid"; RC=$?
  [ "$RC" = 1 ] && ! grep -q 'is removed from Fly' "$h.out" || fail "a computer another rm removed: $RC $(cat "$h.out")"
  # changed while the deletes run (the last look, just before the folder goes)
  for how in machine-destroy volumes-destroy apps-destroy; do
    fresh "nrec-$how"; up_fly web; old="$(app_of web)"; new=ade-computer-web-abcdef
    printf 'sed "s/^app=.*/app=%s/" "%s" > "%s"; cp "%s" "%s"\n' "$new" "$(rec_f web)" "$TMP/swapped" "$TMP/swapped" "$(rec_f web)" > "$FAKE_FLY_DIR/then.$how"
    ac rm web --yes; [ "$RC" = 1 ] && cmp -s "$TMP/swapped" "$(rec_f web)" && printf '%s' "$ERR" | grep -q "$new.*kept" || fail "$how: the new record is changed or dropped: $RC $OUT $ERR"; done
  # nothing was made at Fly when rm looked, and the record is another's just before the folder goes
  fresh nrec-half; mkdir -p "$HOME/.config/ade/computers/web"; printf 'driver=fly\napp=ade-computer-web-000000\nmade=\n' > "$(rec_f web)"
  bash -c 'here="$1/bin"; PROG=t; die() { echo "$2" >&2; exit "$1"; }; say() { echo "$*"; }; clean() { printf "%s" "$1"; }; pwdir() { echo "$HOME/.config/ade/computers/$1"; }
    . "$1/lib/ade-computer-fly.sh"; fly_made() { sed "s/000000/abcdef/" "$2" > "$2.t"; mv "$2.t" "$2"; return 1; }
    f="$(fly_rec web)"; eval "$(declare -f fly_made | sed "s|\$2|$f|g")"; fly_rm web --yes' _ "$R" > "$TMP/out" 2> "$TMP/err"; RC=$?
  [ "$RC" = 1 ] && grep -q '^app=ade-computer-web-abcdef' "$(rec_f web)" && grep -q 'abcdef.*kept' "$TMP/err" || fail "half made: the new record is dropped: $RC $(cat "$TMP/out" "$TMP/err")"
  [ "$FAILS" = "$f0" ] && pass; }

# stop: a Machine missing from the list is gone only if machine stop worked or said it is not found, and the list is whole
fly_stop_needs_proof() { T=fly_stop_needs_proof; local f0="$FAILS" how rc
  for how in none null error noid cut empty; do for rc in 1 0; do
    case "$how-$rc" in none-0|null-0) continue ;; esac
    fresh "stp-$how-$rc"; up_fly web; [ "$rc" = 0 ] || echo 1 > "$FAKE_FLY_DIR/rc.machine-stop"; [ "$rc" = 1 ] || : > "$FAKE_FLY_DIR/stop_noop"
    case "$how" in none) echo '[]' ;; null) echo null ;; error) echo '[{"error":"x"}]' ;; empty) ;;
      noid) echo '[{"id":"ffffffffffffff","state":"stopped"},{"error":"x"}]' ;; cut) printf '[{"id":"ffffffffffffff","state":"stopped","config":{"a":[{}]' ;; esac > "$FAKE_FLY_DIR/out.machine-list"
    ac stop web; [ "$RC" = 1 ] && printf '%s' "$ERR" | grep -q 'may still be running and billed' && ! printf '%s' "$OUT" | grep -q 'is stopped' ||
      fail "$how, machine stop $rc: stop says it is stopped: $RC $OUT $ERR"; done; done
  # gone after all: machine stop says so, or worked, and Fly lists no Machine
  fresh stp-gone; up_fly web; echo 'Error: failed to get VM 0123456789abcd: machine not found' > "$FAKE_FLY_DIR/err.machine-stop"; echo 1 > "$FAKE_FLY_DIR/rc.machine-stop"
  echo '[]' > "$FAKE_FLY_DIR/out.machine-list"; ac stop web; [ "$RC" = 0 ] || fail "a Machine Fly says is not found: $RC $ERR"
  # a list whose strings hold brackets, quotes and an "id" of their own is still read as it is
  fresh stp-odd; up_fly web; echo '[{"name":"a]}\"id\"","config":{"id":"eeeeeeeeeeee","state":"started","x":[{"id":"y"}]},"state":"stopped","id":"0123456789abcd"}]' > "$FAKE_FLY_DIR/out.machine-list"
  ac list; printf '%s\n' "$OUT" | grep -Eq '^web +stopped ' || fail "a list with odd strings: $OUT"
  [ "$FAILS" = "$f0" ] && pass; }

# rm: a volumes list cut after its first id is no list
fly_rm_volumes_cut() { T=fly_rm_volumes_cut; local f0="$FAILS" app
  fresh rvc; up_fly web; app="$(app_of web)"; printf '[\n  {\n    "id": "vol_fake0123abcd",\n    "name": "ade_home"\n  },\n  {\n    "id": "vol_' > "$FAKE_FLY_DIR/out.volumes-list"
  : > "$FAKE_FLY_DIR/calls"; ac rm web --yes
  [ "$RC" = 1 ] && has_record web "$app" && [ "$(ncalls destroy)" = 0 ] || fail "a cut volumes list: $RC $OUT $ERR"
  # one entry without an id: a volume rm could not name
  echo '[{"id":"vol_fake0123abcd"},{"error":"x"}]' > "$FAKE_FLY_DIR/out.volumes-list"; ac rm web --yes
  [ "$RC" = 1 ] && has_record web "$app" && [ "$(ncalls destroy)" = 0 ] || fail "a volume with no id: $RC $OUT $ERR"
  # the Machines' own list, empty although fly exits 0
  rm -f "$FAKE_FLY_DIR/out.volumes-list"; : > "$FAKE_FLY_DIR/out.machine-list"; ac rm web --yes
  [ "$RC" = 1 ] && has_record web "$app" && [ "$(ncalls destroy)" = 0 ] || fail "an empty Machines answer: $RC $OUT $ERR"
  [ "$FAILS" = "$f0" ] && pass; }

# mv_fails <from> [kill]: a mv that fails (or ends the launcher) from the <from>th time a Fly record is put in place;
# while $TMP/mv/wait is there, it counts nothing
mv_fails() { mkdir -p "$TMP/mv"; rm -f "$TMP/mv/n" "$TMP/mv/wait"
  printf '#!/bin/bash\n[ ! -e "%s/wait" ] || exec /bin/mv "$@"\ncase "${@: -1}" in */fly) k=$(($(cat "%s/n" 2> /dev/null || echo 0) + 1)); echo $k > "%s/n"\n [ $k -lt %s ] || { %s exit 1; } ;; esac\nexec /bin/mv "$@"\n' \
    "$TMP/mv" "$TMP/mv" "$TMP/mv" "$1" "${2:+kill -9 \$PPID; }" > "$TMP/mv/mv"; chmod 755 "$TMP/mv/mv"; }
# the first record is there whole or not at all, and a record that names no app says how to get rid of it
fly_first_record() { T=fly_first_record; local f0="$FAILS" k how f
  for how in "" kill; do for k in 1 2; do
    [ "$how$k" != kill1 ] || continue
    fresh "frec-$how$k"; mv_fails "$k" $how; PATH="$TMP/mv:$PATH" up_fly web; [ "$RC" != 0 ] || fail "$how $k: up goes on"
    [ -z "$(calls | grep '^apps create')" ] || fail "$how $k: an app is made with no record"
    f="$(rec_f web)"; [ ! -e "$f" ] || grep -q '^app=ade-computer-web-' "$f" || fail "$how $k: a record without its app: $(cat "$f")"
    [ ! -e "$f" ] || { ac rm web --yes; [ "$RC" = 0 ] || fail "$how $k: rm is refused: $ERR"; }
    up_fly web; [ "$RC" = 0 ] || fail "$how $k: the name cannot be used again: $RC $ERR"; done; done
  # the records fly_check refuses: each says what to do, naming the folder
  for how in noapp otherapp symlink; do
    fresh "frec-$how"; up_fly web; f="$(rec_f web)"
    case "$how" in noapp) echo driver=fly > "$f" ;; otherapp) printf 'driver=fly\napp=ade-computer-other-abcdef\n' > "$f" ;; symlink) mv "$f" "$f.real"; ln -s "$f.real" "$f" ;; esac
    ac rm web --yes; [ "$RC" = 1 ] && printf '%s' "$ERR" | grep -q "Fly's dashboard.*$HOME/.config/ade/computers/web" || fail "$how: no way out: $RC $ERR"; done
  [ "$FAILS" = "$f0" ] && pass; }

# Ctrl-C while fly makes the Machine and Fly lists none yet: one may still come up, and up says so
fly_up_interrupted_unlisted() { T=fly_up_interrupted_unlisted; local f0="$FAILS" lp i
  fresh unl; echo 'sleep 3' > "$FAKE_FLY_DIR/then.machine-run"; echo '[]' > "$FAKE_FLY_DIR/out.machine-list"
  ADE_COMPUTER_FLY_ORG=$ORG ADE_COMPUTER_FLY_REGION=$REG ADE_COMPUTER_TEST=1 python3 -I -c "$PGRP" "$L" up cut --on fly --yes > "$TMP/unl" 2>&1 < /dev/null & lp=$!
  i=0; until calls | grep -q '^machine run' || [ "$i" -gt 300 ]; do sleep 0.1; i=$((i + 1)); done
  sleep 1; kill -s INT -- "-$lp"; wait "$lp"; RC=$?
  [ "$RC" = 1 ] && grep -q 'Machine.*may exist and be billed.*ade-computer rm cut' "$TMP/unl" && ! grep -q 'before the Machine was made' "$TMP/unl" || fail "exit $RC, $(cat "$TMP/unl")"
  # a second Ctrl-C says "still stopping" only when there may be a Machine
  for i in app volume machine; do
    lp="$(bash -c 'here="$1/bin"; . "$1/lib/ade-computer-fly.sh"; FLY_STEP="$2"; fly_stopping web; trap -p INT' _ "$R" "$i")"
    case "$i" in machine) printf '%s' "$lp" | grep -q 'still stopping' ;; *) [ -n "$lp" ] && ! printf '%s' "$lp" | grep -q 'still stopping' ;; esac || fail "a second Ctrl-C at the step $i: $lp"; done
  [ "$FAILS" = "$f0" ] && pass; }

# a record that cannot be written once the app is made: up names the app and what may cost money
fly_up_record_lost() { T=fly_up_record_lost; local f0="$FAILS" k app
  for k in 1 2 3; do   # after volumes create: the volume's id, that it was made, the image
    fresh "rlost-$k"; mv_fails "$k"; : > "$TMP/mv/wait"; echo "rm -f '$TMP/mv/wait'" > "$FAKE_FLY_DIR/then.volumes-create"; PATH="$TMP/mv:$PATH" up_fly web; app="$(app_of web)"
    [ "$RC" = 1 ] && [ -e "$FAKE_FLY_DIR/apps/$app/volume" ] && printf '%s' "$ERR" | grep -q "$app.*volume.*costs money.*ade-computer rm web" || fail "write $k: $RC $ERR"; done
  # rm --forget in another terminal while apps create runs: the record is gone
  fresh rlost-forget; echo "rm -rf '$HOME/.config/ade/computers/web'" > "$FAKE_FLY_DIR/then.volumes-create"; up_fly web; app="$(ls "$FAKE_FLY_DIR/apps")"
  [ "$RC" = 1 ] && printf '%s' "$ERR" | grep -q "$app.*volume.*costs money.*dashboard" && ! printf '%s' "$ERR" | grep -q 'ade-computer rm web' || fail "the record gone: $RC $ERR"
  # gone before the password is stored: that failure names the app too
  fresh rlost-early; echo "rm -rf '$HOME/.config/ade/computers/web'" > "$FAKE_FLY_DIR/then.apps-create"; echo 1 > "$FAKE_FLY_DIR/rc.secrets-import"; up_fly web; app="$(ls "$FAKE_FLY_DIR/apps")"
  [ "$RC" = 1 ] && printf '%s' "$ERR" | grep -q "$app.*dashboard" || fail "the record gone early: $RC $ERR"
  [ "$FAILS" = "$f0" ] && pass; }

# rm says what it knows: an app this account no longer sees is not "removed"; and words it does not know have a way out
fly_rm_says_what_it_knows() { T=fly_rm_says_what_it_knows; local f0="$FAILS" app how
  fresh say; up_fly web; app="$(app_of web)"; : > "$FAKE_FLY_DIR/fail_after.apps-destroy"; ac rm web --yes
  [ "$RC" = 0 ] && ! printf '%s' "$OUT" | grep -q 'is removed from Fly' && printf '%s' "$OUT" | grep -q "no longer shows.*$app.*owner@example.invalid.*dashboard" || fail "a lost answer: $RC $OUT $ERR"
  for how in "" --forget; do
    fresh "say2$how"; up_fly web; app="$(app_of web)"; echo 1 > "$FAKE_FLY_DIR/rc.machine-list"; echo 1 > "$FAKE_FLY_DIR/rc.status---app=$app"; echo 'Error: no such app' > "$FAKE_FLY_DIR/err.status---app=$app"
    ac rm web --yes $how; [ "$RC" = 1 ] && has_record web "$app" && printf '%s' "$ERR" | grep -q "$app.*dashboard.*$HOME/.config/ade/computers/web" || fail "reworded$how: no way out: $RC $ERR"; done
  fresh say3; up_fly web; echo 1 > "$FAKE_FLY_DIR/rc.machine-list"; ac up web --yes
  [ "$RC" = 1 ] && printf '%s' "$ERR" | grep -q 'is unknown.*ade-computer rm web' || fail "up on an unknown computer: $RC $ERR"
  [ "$FAILS" = "$f0" ] && pass; }

# clean: C1 control characters go (U+0080 to U+009F, and the bytes alone), every other character stays
clean_c1() { T=clean_c1; local f0="$FAILS" got
  got="$(bash -c "$(grep -E '^(CLEAN_RE=|clean\(\) )' "$L")"'; clean "$(printf "a\302\233b\233c\302\302\233\233d\033e \303\200\303\251\342\202\254\360\237\230\200\302\240")"' | od -An -tx1 | tr -d ' \n')"
  [ "$got" = "$(printf 'abc\302de \303\200\303\251\342\202\254\360\237\230\200\302\240' | od -An -tx1 | tr -d ' \n')" ] || fail "clean gives $got"
  [ "$FAILS" = "$f0" ] && pass; }

fly_off_by_default; fly_preflight; fly_asks_before_spending; fly_no_public_address; fly_password_not_in_argv
fly_open_and_shell; fly_list; fly_stop_rm_and_leftovers; fly_rm_resumes; fly_up_twice; fly_up_race; fly_rm_other_account
fly_rm_forget; fly_up_account_switch; fly_time_zone; fly_hostile; fly_docs
fly_released_image; fly_build_option; docker_hangs_list; docker_hangs_fly_up
fly_upgrade_keeps_home; fly_upgrade_asks; fly_upgrade_refuses; fly_upgrade_resume; fly_upgrade_rollback; fly_upgrade_interrupted
fly_upgrade_old_machine_listed; fly_upgrade_interrupt_warns; fly_upgrade_stop_fails; fly_record_kept
fly_upgrade_record_unwritable; fly_backup_account_switch
fly_backup; fly_backup_daily; fly_rm_names_snapshots
fly_rm_needs_the_volumes; fly_rm_needs_proof; fly_state_unknown; fly_up_interrupted_early; fly_words_cleaned; xtrace_off
fly_rm_newer_record; fly_stop_needs_proof; fly_rm_volumes_cut; fly_first_record; fly_up_interrupted_unlisted
fly_up_record_lost; fly_rm_says_what_it_knows; clean_c1
[ "$FAILS" = 0 ] && echo ok
