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
calls() { cat "$FAKE_FLY_DIR/calls" 2> /dev/null; }
ncalls() { calls | grep -c -- "$1" | tr -d ' '; }
made() { calls | grep -E '^(apps create|secrets import|volumes create|machine run|ips allocate)' ; }
app_of() { sed -n 's/^app=//p' "$HOME/.config/ade/computers/$1/fly"; }
up_fly() { ac up "$1" --on fly --yes "${@:2}"; }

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
  [ "$FAILS" = "$f0" ] && pass; }

fly_asks_before_spending() { T=fly_asks_before_spending; local f0="$FAILS"
  fresh ask; local G=iad
  ac up web --on fly
  [ "$RC" = 2 ] && printf '%s\n' "$ERR" | grep -q -- 'add --yes' || fail "without a terminal or --yes up is not refused: exit $RC, $ERR"
  [ -z "$(made)" ] || fail "something was created without a yes: $(made)"
  printf '%s\n' "$OUT" | grep -q 'the app      ade-computer-web-[0-9a-f]\{6\} (no public address' || fail "the plan does not name the app: $OUT"
  printf '%s\n' "$OUT" | grep -q 'a Machine    shared, 2 CPUs, 4096 MB' || fail "the plan does not give the Machine's size: $OUT"
  printf '%s\n' "$OUT" | grep -q 'a volume     ade_home, 10 GB' || fail "the plan does not give the volume's size"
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
  calls | grep -q "^apps create --name=$app --org=$ORG \$" || fail "the app is not created as data in $ORG: $(calls | grep 'apps create')"
  calls | grep -q "^ips list --app=$app --json \$" || fail "up does not check that the app has no address"
  # an address is there after all: the Machine is stopped and up fails
  fresh pub2; echo '[{"Address": "2a09:8280:1::1", "Type": "v6"}]' > "$FAKE_FLY_DIR/ips"; up_fly web
  [ "$RC" = 1 ] && printf '%s\n' "$ERR" | grep -q 'has an IP address' || fail "an app with an address is not refused: exit $RC, $ERR"
  [ "$(cat "$FAKE_FLY_DIR/apps/$(app_of web)/state")" = stopped ] || fail "the Machine of an app with an address is not stopped"
  [ "$FAILS" = "$f0" ] && pass; }

fly_password_not_in_argv() { T=fly_password_not_in_argv; local f0="$FAILS" pw b64 app d f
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
  [ "$FAILS" = "$f0" ] && pass; }

fly_open_and_shell() { T=fly_open_and_shell; local f0="$FAILS" app p lp i
  fresh open; up_fly web; app="$(app_of web)"
  echo 2 > "$FAKE_FLY_DIR/proxy_seconds"; ac open web
  [ "$RC" = 0 ] || fail "open failed: $ERR"
  p="$(printf '%s\n' "$OUT" | sed -n 's|^http://127\.0\.0\.1:\([0-9]*\)/$|\1|p')"
  [ -n "$p" ] && [ "$p" -ge 6180 ] && [ "$p" -le 6279 ] || fail "open does not print a 127.0.0.1 address from 6180: $OUT"
  calls | grep -q "^proxy --app=$app --bind-addr=127.0.0.1 --quiet -- $p:6080 \$" || fail "the tunnel is not bound to 127.0.0.1: $(calls | grep proxy)"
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
  [ "$FAILS" = "$f0" ] && pass; }

fly_stop_rm_and_leftovers() { T=fly_stop_rm_and_leftovers; local f0="$FAILS" app
  fresh rm; up_fly web; app="$(app_of web)"
  ac stop web
  [ "$RC" = 0 ] && calls | grep -q "^machine stop --app=$app --timeout=20 -- 0123456789abcd \$" || fail "stop does not stop the Machine: $(calls | tail -2)"
  printf '%s\n' "$OUT" | grep -q 'home volume (10 GB) still costs money while it exists (\$1.50/month)' || fail "stop does not say the volume still costs money: $OUT"
  : > "$FAKE_FLY_DIR/calls"; ac up web
  [ "$RC" = 0 ] && calls | grep -q "^machine start --app=$app -- 0123456789abcd" && [ "$(ncalls '^machine run')" = 0 ] || fail "up on a stopped Fly computer does not start the same Machine: $(calls)"
  : > "$FAKE_FLY_DIR/calls"; ac rm web
  [ "$RC" = 2 ] && printf '%s\n' "$ERR" | grep -q -- '--yes' && [ "$(ncalls destroy)" = 0 ] || fail "rm without a terminal or --yes is not refused"
  echo yes > "$TMP/yes"; ADE_COMPUTER_TEST_TTY="$TMP/yes" ac rm web
  [ "$RC" = 2 ] && [ "$(ncalls destroy)" = 0 ] || fail "a test setting answered the question about deleting"
  ac rm web --keep-home; [ "$RC" = 2 ] && [ "$(ncalls destroy)" = 0 ] || fail "rm --keep-home on Fly is not refused"
  at no rm web
  printf '%s\n' "$OUT" | grep -q "the Machine 0123456789abcd, the volume vol_fake0123abcd (ade_home: the home and everything in it), and the app $app. Type yes:" ||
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
  echo 1 > "$FAKE_FLY_DIR/rc.apps-create"; up_fly early; rm -f "$FAKE_FLY_DIR/rc.apps-create"
  : > "$FAKE_FLY_DIR/calls"; ac rm early --yes
  [ "$RC" = 0 ] && [ "$(ncalls destroy)" = 0 ] && [ ! -e "$HOME/.config/ade/computers/early" ] || fail "a computer whose app was never made is not just forgotten"
  [ "$FAILS" = "$f0" ] && pass; }

fly_hostile() { T=fly_hostile; local f0="$FAILS" v f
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
  for v in "app=--org=evil" "app=ade-computer-WEB-abcdef" "machine=-x" "region=$(printf 'am\033')" "volume=vol_x --yes" "bogus=1"; do
    up_fly web; cp "$f" "$TMP/rec"; printf '%s\n' "$v" >> "$f"
    : > "$FAKE_FLY_DIR/calls"; ac stop web
    [ "$RC" = 1 ] && [ -z "$(calls)" ] || fail "a record line '$v' is not refused before fly: exit $RC, $(calls | head -1)"
    cp "$TMP/rec" "$f"; done
  calls | grep -Eq ' --app=[^a]| --org=evil' && fail "a hostile value reached fly"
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

fly_off_by_default; fly_preflight; fly_asks_before_spending; fly_no_public_address; fly_password_not_in_argv
fly_open_and_shell; fly_list; fly_stop_rm_and_leftovers; fly_hostile; fly_docs
[ "$FAILS" = 0 ] && echo ok
