#!/bin/bash
# PC5: `ade-computer install --on orgo <computer>` with a fake orgo (tests/fake/orgo): no Orgo account, no network.
# One function per acceptance criterion of docs/stories/PC5-orgo-install.md. Every run has a scratch HOME. The last
# line is `ok` when every test passed.
set -u
cd "$(dirname "$0")/.." || exit 1
R="$(pwd)"; L="$R/bin/ade-computer"; FAILS=0
TMP="$(mktemp -d "${TMPDIR:-/tmp}/ade-computer-orgo-test-XXXXXX")" || exit 1
TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT
fail() { echo "FAIL $T: $*"; FAILS=$((FAILS + 1)); }
pass() { echo "ok   $T"; }
mode() { stat -c %a "$1" 2> /dev/null || stat -f %Lp "$1"; }
sha() { if command -v sha256sum > /dev/null 2>&1; then sha256sum < "$1" | cut -c1-64; else shasum -a 256 < "$1" | cut -c1-64; fi; }
ID=8e0c1d2f-3a4b-4c5d-9e6f-7a8b9c0d1e2f
# a made-up key of Orgo's shape, put together here so no secret scanner takes this file for one
KEY="sk_live""_TESTKEY0123456789abcdef"
unset ORGO_API_KEY ORGO_API_BASE_URL ORGO_PROFILE
# fresh <tag>: a new fake Orgo (and fake Docker) and a new home; the fake's settings of the test before are gone
fresh() { export FAKE_ORGO_DIR="$TMP/orgo-$1" FAKE_DOCKER_DIR="$TMP/docker-$1" HOME="$TMP/home-$1"
  rm -rf "$FAKE_ORGO_DIR" "$FAKE_DOCKER_DIR" "$HOME"; mkdir -p "$FAKE_ORGO_DIR" "$FAKE_DOCKER_DIR" "$HOME"
  unset FAKE_ORGO_OS FAKE_ORGO_VERSION FAKE_ORGO_ARCH FAKE_ORGO_UID FAKE_ORGO_SUDO FAKE_ORGO_DESKTOP FAKE_ORGO_INSTALL_RC
  unset FAKE_ORGO_RUNNING FAKE_ORGO_ADE FAKE_ORGO_MARKER FAKE_ORGO_CORRUPT FAKE_ORGO_FAIL FAKE_ORGO_FAIL_ONCE FAKE_ORGO_ADERC
  ORGO="$R/tests/fake/orgo"; DOCKER="$R/tests/fake/docker"; WAIT=60; }
# oc <args>: the launcher on the fakes, with no controlling terminal; OUT, ERR, RC
oc() { ADE_COMPUTER_ORGO="$ORGO" ADE_COMPUTER_DOCKER="$DOCKER" ADE_COMPUTER_ORGO_POLL=0 ADE_COMPUTER_ORGO_WAIT="$WAIT" \
    python3 "$R/tests/pty_run.py" --no-tty "$L" "$@" > "$TMP/out" 2> "$TMP/err" < /dev/null; RC=$?
  OUT="$(cat "$TMP/out")"; ERR="$(cat "$TMP/err")"; }
# at_tty <answer> <args>: the launcher on a pseudo-terminal, typing <answer> at its question; OUT (all it showed), RC
at_tty() { local a="$1"; shift
  OUT="$(ADE_COMPUTER_ORGO="$ORGO" ADE_COMPUTER_DOCKER="$DOCKER" ADE_COMPUTER_ORGO_POLL=0 ADE_COMPUTER_ORGO_WAIT="$WAIT" \
    python3 "$R/tests/pty_run.py" --answer "$a" --expect 'to stop:' "$L" "$@" < /dev/null 2>&1)"; RC=$?; }
calls() { ls "$FAKE_ORGO_DIR/calls" 2> /dev/null | grep -c '\.args$'; }
stages() { cat "$FAKE_ORGO_DIR"/calls/*.stage 2> /dev/null | tr '\n' ' ' | sed 's/ $//'; }
# puts: the files copied, in order (the fifth word of each copy script's first line)
puts() { local f; for f in "$FAKE_ORGO_DIR"/calls/*.stdin; do head -n 1 "$f" | awk '$4 == "put" {print $5}'; done | tr '\n' ' ' | sed 's/ $//'; }
# script <stage>: the first script sent for that stage
script() { local f; for f in "$FAKE_ORGO_DIR"/calls/*.stage; do [ "$(cat "$f")" = "$1" ] && { cat "${f%.stage}.stdin"; return; }; done; }
remote_left() { ls -A "$FAKE_ORGO_DIR/remote" 2> /dev/null | wc -l | tr -d ' '; }
rec() { printf '%s/.config/ade/computers/orgo.%s' "$HOME" "$1"; }

install_order() { T=install_order; local f0="$FAILS" f n bad d
  fresh order; FAKE_ORGO_RUNNING=2; export FAKE_ORGO_RUNNING
  oc install --on orgo "$ID"
  [ "$RC" = 0 ] || fail "exit $RC: $ERR"
  [ "$(stages)" = "connect mkdir put put put put put check start poll poll poll verify cleanup" ] || fail "stages: $(stages)"
  [ "$(puts)" = "install.sh packages.txt versions.env apps.sh run.sh" ] || fail "files copied: $(puts)"
  # every call is exactly: computers bash <computer> --timeout <n>
  bad=""; for f in "$FAKE_ORGO_DIR"/calls/*.args; do
    [ "$(sed -e '5s/^[0-9][0-9]*$/N/' "$f" | tr '\n' ' ')" = "computers bash $ID --timeout N " ] || bad="$bad $(tr '\n' ' ' < "$f");"; done
  [ -z "$bad" ] || fail "a call other than 'computers bash <computer> --timeout <n>': $bad"
  d="$(script mkdir | sed -n 's/^d=//p')"
  printf '%s' "$d" | grep -Eq '^/tmp/ade-computer-install\.[0-9a-f]{32}$' || fail "the folder: $d"
  script mkdir | grep -q 'umask 077' && script mkdir | grep -q 'mkdir "\$d"' || fail "the folder is not made private with a plain mkdir"
  script mkdir | grep -q 'mkdir -p' && fail "mkdir -p would accept a folder that is already there"
  script start | grep -qx 'part=--tools' || fail "the install is not --tools on a computer with a desktop"
  script start | grep -q 'nohup setsid bash "\$d/run.sh" "\$part"' || fail "the install is not started detached"
  [ "$(remote_left)" = 0 ] || fail "left on the computer: $(ls -A "$FAKE_ORGO_DIR/remote")"
  for n in connect copy check install verify; do
    [ "$(printf '%s\n' "$OUT" | grep -c "^ade-computer: $n: ")" = 1 ] || fail "not one line for the stage $n: $OUT"; done
  printf '%s\n' "$OUT" | grep -q 'ade 0.2.2' || fail "no ade version in: $OUT"
  printf '%s\n' "$OUT" | grep -q "https://www.orgo.ai/computers/$ID" || fail "no link to the computer's page"
  printf '%s\n' "$OUT" | grep -q 'open a terminal, type: ade' || fail "no next step"
  printf '%s\n' "$OUT" | grep -qi 'bills' || fail "it does not say Orgo bills the computer"
  f="$(rec "$ID")/install.log"
  [ -f "$f" ] && grep -q '^install: done (--tools)$' "$f" && [ "$(wc -l < "$f" | tr -d ' ')" = 3 ] || fail "the install's log is not kept whole in $f"
  [ "$(mode "$f")" = 600 ] && [ "$(mode "$(rec "$ID")")" = 700 ] || fail "the log's folder and file are not private"
  # a computer with no desktop: the desktop's files too, and --all
  fresh order2; FAKE_ORGO_DESKTOP=0; export FAKE_ORGO_DESKTOP
  oc install --on orgo "$ID"
  [ "$RC" = 0 ] || fail "no desktop: exit $RC: $ERR"
  [ "$(puts)" = "install.sh packages.txt versions.env apps.sh start.sh health.sh terminal.sh start-here.sh novnc-proxy.py run.sh" ] || fail "no desktop: files copied: $(puts)"
  script start | grep -qx 'part=--all' || fail "no desktop: the install is not --all"
  [ "$FAILS" = "$f0" ] && pass; }

runner_status() { T=runner_status; local f0="$FAILS" d="$TMP/runner" b="$TMP/runner-bin"
  rm -rf "$d" "$b"; mkdir -p "$d" "$b"
  bash -n "$R/lib/ade-computer-orgo-run.sh" 2> /dev/null || fail "lib/ade-computer-orgo-run.sh is not valid bash"
  cp "$R/lib/ade-computer-orgo-run.sh" "$d/run.sh" 2> /dev/null
  printf '%s\n' '#!/bin/bash' 'echo "fake install $*"' 'exit "$(cat "$(dirname "$0")/want")"' > "$d/install.sh"
  printf '%s\n' '#!/bin/bash' 'cat "$(dirname "$0")/uid"' > "$b/id"; printf '%s\n' '#!/bin/bash' 'echo "sudo $*" >> "$(dirname "$0")/sudo.log"; shift; exec "$@"' > "$b/sudo"
  chmod +x "$b/id" "$b/sudo"
  echo 0 > "$b/uid"; echo 7 > "$d/want"
  ( PATH="$b:$PATH" bash "$d/run.sh" --tools > "$d/log" 2>&1 )
  [ "$(cat "$d/status" 2> /dev/null)" = 7 ] || fail "a failed install's status is not written: $(cat "$d/status" 2>&1)"
  grep -q '^fake install --tools$' "$d/log" || fail "install.sh did not get --tools: $(cat "$d/log")"
  grep -Eq '^[0-9]+$' "$d/pid" 2> /dev/null || fail "no process id is written"
  [ ! -e "$b/sudo.log" ] || fail "root used sudo"
  echo 0 > "$d/want"; rm -f "$d/status"; ( PATH="$b:$PATH" bash "$d/run.sh" --all > "$d/log" 2>&1 )
  [ "$(cat "$d/status" 2> /dev/null)" = 0 ] && grep -q '^fake install --all$' "$d/log" || fail "--all: $(cat "$d/log")"
  echo 1000 > "$b/uid"; rm -f "$d/status"; ( PATH="$b:$PATH" bash "$d/run.sh" --tools > "$d/log" 2>&1 )
  [ "$(cat "$b/sudo.log" 2> /dev/null)" = "sudo -n bash $d/install.sh --tools" ] || fail "not root: $(cat "$b/sudo.log" 2>&1)"
  rm -f "$d/status"; ( PATH="$b:$PATH" bash "$d/run.sh" '--tools; id' > "$d/log" 2>&1 )
  [ "$(cat "$d/status" 2> /dev/null)" = 2 ] && ! grep -q 'fake install' "$d/log" || fail "another argument reached install.sh"
  [ "$FAILS" = "$f0" ] && pass; }

checksum_stops() { T=checksum_stops; local f0="$FAILS"
  fresh sum; FAKE_ORGO_CORRUPT=versions.env; export FAKE_ORGO_CORRUPT
  oc install --on orgo my-pc
  [ "$RC" = 1 ] || fail "exit $RC"
  [ "$(stages)" = "connect mkdir put put put put put check cleanup" ] || fail "stages: $(stages)"
  printf '%s\n' "$ERR" | grep -q 'versions.env' || fail "it does not name the file: $ERR"
  printf '%s\n' "$ERR" | grep -q 'nothing was installed' || fail "it does not say nothing was installed: $ERR"
  [ "$(remote_left)" = 0 ] || fail "the folder is still on the computer"
  [ ! -e "$(rec my-pc)/orgo" ] || fail "a record was written"
  [ "$FAILS" = "$f0" ] && pass; }

hostile_name_refused() { T=hostile_name_refused; local f0="$FAILS" n long
  long="$(printf 'a%.0s' 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60 61 62 63 64 65 66 67 68 69 70 71 72 73 74 75 76 77 78 79 80 81)"
  fresh hostile
  for n in 'my pc' 'pc;id' '$(id)' '`id`' '-c' '--workspace=x' "pc
id" "$long" '8E0C1D2F-3A4B-4C5D-9E6F-7A8B9C0D1E2F ' '../x' 'a/b' "pc'x" 'pc"x' '.pc' 'pc*' ''; do
    oc install --on orgo "$n"
    [ "$RC" = 2 ] || fail "'$n' gave exit $RC"
    oc install --on orgo "$n" --by-hand
    [ "$RC" = 2 ] || fail "'$n' with --by-hand gave exit $RC"
  done
  oc install --on fly my-pc; [ "$RC" = 2 ] || fail "--on fly gave exit $RC"
  oc install my-pc; [ "$RC" = 2 ] || fail "no --on gave exit $RC"
  oc install --on orgo my-pc other; [ "$RC" = 2 ] || fail "two computers gave exit $RC"
  [ "$(calls)" = 0 ] || fail "orgo was called $(calls) times for refused input"
  [ ! -d "$HOME/.config" ] || fail "something was written for refused input"
  # a name of the allowed form is one argument, and is in no script
  oc install --on orgo My.PC_1-x
  [ "$RC" = 0 ] || fail "My.PC_1-x gave exit $RC: $ERR"
  [ "$(sed -n 3p "$FAKE_ORGO_DIR/calls/001.args")" = My.PC_1-x ] || fail "the name is not the third argument"
  grep -l -i 'my\.pc_1' "$FAKE_ORGO_DIR"/calls/*.stdin > /dev/null 2>&1 && fail "the name is inside a script"
  # the scripts hold only fixed text and this run's hex, base64 and sha256: nothing of the folder's path but hex
  grep -h '^d=' "$FAKE_ORGO_DIR"/calls/*.stdin | grep -Evq '^d=/tmp/ade-computer-install\.[0-9a-f]{32}$' && fail "a folder path that is not hex"
  [ "$FAILS" = "$f0" ] && pass; }

no_key_anywhere() { T=no_key_anywhere; local f0="$FAILS" hit
  fresh key
  ORGO_API_KEY="$KEY" ORGO_API_BASE_URL=https://other.example.invalid oc install --on orgo "$ID"
  [ "$RC" = 0 ] || fail "exit $RC: $ERR"
  [ "$(calls)" -gt 5 ] || fail "only $(calls) calls"
  hit="$(grep -rl -e "$KEY" -e 'other.example.invalid' -e 'ORGO_API_KEY' -e 'ORGO_API_BASE_URL' "$FAKE_ORGO_DIR/calls" "$HOME" 2> /dev/null | head -n 3)"
  [ -z "$hit" ] || fail "the key, its variable or the other host reached: $hit"
  printf '%s\n%s\n' "$OUT" "$ERR" | grep -q -e "$KEY" -e 'other.example.invalid' && fail "the key or the other host was printed"
  grep -q '^HOME=' "$FAKE_ORGO_DIR/calls/001.env" || fail "the fake did not record its environment"
  # a key in the CLI's own error is not repeated
  fresh key2; FAKE_ORGO_FAIL=connect:1; export FAKE_ORGO_FAIL
  ORGO_API_KEY="$KEY" oc install --on orgo "$ID"
  printf '%s\n%s\n' "$OUT" "$ERR" | grep -q 'sk_live_' && fail "a key in the CLI's error was printed: $ERR"
  printf '%s\n' "$ERR" | grep -q 'Computer not found' || fail "the CLI's own reason is not shown: $ERR"
  grep -rq 'sk_live_FAKE' "$HOME" 2> /dev/null && fail "a key in the CLI's error was stored"
  # the launcher's code names no credential file and reads no key
  grep -n -E 'credentials\.json|\.orgo/|sk_live_[A-Za-z0-9]{4}|\$\{?ORGO_API_KEY' "$R/bin/ade-computer" "$R"/lib/ade-computer-orgo*.sh && fail "the code names a credential"
  [ "$FAILS" = "$f0" ] && pass; }

failure_choices() { T=failure_choices; local f0="$FAILS" x
  choices() { printf '%s\n' "$ERR" | grep -q 'try again' && printf '%s\n' "$ERR" | grep -q -- '--by-hand' && printf '%s\n' "$ERR" | grep -q 'stop here' || fail "$1: the three choices are not shown: $ERR"; }
  # not signed in
  fresh f1; FAKE_ORGO_FAIL=connect:3; export FAKE_ORGO_FAIL
  oc install --on orgo my-pc
  [ "$RC" = 3 ] || fail "not signed in: exit $RC"
  printf '%s\n' "$ERR" | grep -q 'orgo login' || fail "not signed in: no 'orgo login': $ERR"
  printf '%s\n' "$ERR" | grep -q 'nothing was changed' || fail "not signed in: it does not say nothing was changed: $ERR"
  choices "not signed in"; [ "$(stages)" = connect ] || fail "not signed in: stages: $(stages)"
  # no CLI
  fresh f2; ORGO="$TMP/no-such-orgo"
  oc install --on orgo my-pc
  [ "$RC" = 3 ] || fail "no CLI: exit $RC"
  printf '%s\n' "$ERR" | grep -q 'docs.orgo.ai/guides/cli' || fail "no CLI: it does not say where to get it: $ERR"
  # not Ubuntu 24.04: before any copy
  fresh f3; FAKE_ORGO_VERSION=22.04; export FAKE_ORGO_VERSION
  oc install --on orgo my-pc
  [ "$RC" = 1 ] || fail "22.04: exit $RC"
  [ "$(stages)" = connect ] || fail "22.04: stages: $(stages)"
  printf '%s\n' "$ERR" | grep -q 'Ubuntu 24.04' && printf '%s\n' "$ERR" | grep -q '22.04' || fail "22.04: $ERR"
  choices "22.04"
  fresh f3b; FAKE_ORGO_UID=1000 FAKE_ORGO_SUDO=0; export FAKE_ORGO_UID FAKE_ORGO_SUDO
  oc install --on orgo my-pc
  [ "$RC" = 1 ] && [ "$(stages)" = connect ] && printf '%s\n' "$ERR" | grep -q 'sudo' || fail "no root, no sudo: exit $RC, $(stages): $ERR"
  # install.sh fails
  fresh f4; FAKE_ORGO_INSTALL_RC=7; export FAKE_ORGO_INSTALL_RC
  oc install --on orgo my-pc
  [ "$RC" = 1 ] || fail "install fails: exit $RC"
  [ "$(stages)" = "connect mkdir put put put put put check start poll cleanup" ] || fail "install fails: stages: $(stages)"
  printf '%s\n' "$ERR" | grep -q 'status 7' || fail "install fails: no status: $ERR"
  printf '%s\n' "$ERR" | grep -q 'stays' && printf '%s\n' "$ERR" | grep -q 'removed' || fail "install fails: it does not say what stays and what was removed: $ERR"
  printf '%s\n' "$ERR" | grep -qF '~/.config/ade/computers/orgo.my-pc/install.log' && grep -q 'install: done' "$(rec my-pc)/install.log" || fail "install fails: the log is not kept and named"
  [ "$(remote_left)" = 0 ] || fail "install fails: the folder is still on the computer"
  [ ! -e "$(rec my-pc)/orgo" ] || fail "install fails: a record was written"
  choices "install fails"
  # still running after the wait: stopped, then removed
  fresh f5; FAKE_ORGO_RUNNING=999; export FAKE_ORGO_RUNNING; WAIT=0
  oc install --on orgo my-pc
  [ "$RC" = 1 ] || fail "wait: exit $RC"
  printf '%s\n' "$ERR" | grep -q 'still running' || fail "wait: $ERR"
  script cleanup | grep -q 'kill -TERM -- "-\$p"' || fail "wait: the removal does not stop the install first"
  [ "$(remote_left)" = 0 ] || fail "wait: the folder is still on the computer"
  # install.sh says it finished, but the computer's marker is not this version, or ade does not answer
  fresh f5b; FAKE_ORGO_MARKER=9.9.9; export FAKE_ORGO_MARKER
  oc install --on orgo my-pc
  [ "$RC" = 1 ] && printf '%s\n' "$ERR" | grep -q '/etc/ade-computer' || fail "marker: exit $RC: $ERR"
  [ "$(remote_left)" = 0 ] && [ ! -e "$(rec my-pc)/orgo" ] || fail "marker: the folder is left, or a record was written"
  fresh f5c; FAKE_ORGO_ADE=""; FAKE_ORGO_ADERC=127; export FAKE_ORGO_ADE FAKE_ORGO_ADERC
  oc install --on orgo my-pc
  [ "$RC" = 1 ] && printf '%s\n' "$ERR" | grep -q "ade version" && [ ! -e "$(rec my-pc)/orgo" ] || fail "ade does not answer: exit $RC: $ERR"
  # stopped by a signal while install.sh runs: the install is stopped and the folder removed before it leaves
  fresh f5d; FAKE_ORGO_RUNNING=999; export FAKE_ORGO_RUNNING
  ADE_COMPUTER_ORGO="$ORGO" ADE_COMPUTER_DOCKER="$DOCKER" ADE_COMPUTER_ORGO_POLL=1 "$L" install --on orgo my-pc > "$TMP/out" 2> "$TMP/err" < /dev/null &
  x=$!; n=0; while [ "$n" -lt 100 ] && ! stages | grep -q poll; do sleep 0.2; n=$((n + 1)); done
  kill -TERM "$x" 2> /dev/null; wait "$x"; RC=$?
  [ "$RC" = 130 ] || fail "signal: exit $RC: $(cat "$TMP/err")"
  stages | grep -q 'poll cleanup$' && [ "$(remote_left)" = 0 ] || fail "signal: the folder is still on the computer ($(stages))"
  grep -q 'removed' "$TMP/err" || fail "signal: it does not say the folder was removed: $(cat "$TMP/err")"
  # the CLI fails in the middle of the copy: the folder is removed
  fresh f6; FAKE_ORGO_FAIL=put:5; export FAKE_ORGO_FAIL
  oc install --on orgo my-pc
  [ "$RC" = 1 ] && [ "$(stages)" = "connect mkdir put cleanup" ] || fail "copy fails: exit $RC, stages: $(stages)"
  [ "$(remote_left)" = 0 ] || fail "copy fails: the folder is still on the computer"
  # the removal itself fails: it says the folder is still there and how to remove it
  fresh f7; FAKE_ORGO_FAIL=cleanup:5 FAKE_ORGO_INSTALL_RC=7; export FAKE_ORGO_FAIL FAKE_ORGO_INSTALL_RC
  oc install --on orgo my-pc
  x="$(script mkdir | sed -n 's/^d=//p')"
  [ "$RC" = 1 ] && printf '%s\n' "$ERR" | grep -q "rm -rf $x" || fail "removal fails: it does not say how to remove $x: $ERR"
  # --by-hand: the commands and each file's sha256; nothing is called
  fresh f8
  oc install --on orgo my-pc --by-hand
  [ "$RC" = 0 ] && [ "$(calls)" = 0 ] || fail "--by-hand: exit $RC, $(calls) calls"
  printf '%s\n' "$OUT" | grep -q 'scp -P' && printf '%s\n' "$OUT" | grep -q 'ssh -p' || fail "--by-hand: no ssh and scp commands: $OUT"
  for x in install.sh packages.txt versions.env apps.sh; do
    printf '%s\n' "$OUT" | grep -q "$(sha "$R/image/$x")  $x" || fail "--by-hand: no sha256 of $x"; done
  printf '%s\n' "$OUT" | grep -q 'install.sh --tools' || fail "--by-hand: no install command"
  # at a terminal the choices are asked: 2 shows the commands, 1 tries again, anything else stops
  fresh f9; FAKE_ORGO_FAIL=connect:1; export FAKE_ORGO_FAIL
  at_tty 2 install --on orgo my-pc
  [ "$RC" = 1 ] || fail "terminal, 2: exit $RC"
  printf '%s\n' "$OUT" | grep -q 'scp -P' || fail "terminal, 2: the commands are not shown: $OUT"
  [ "$(calls)" = 1 ] || fail "terminal, 2: $(calls) calls"
  fresh f10; FAKE_ORGO_FAIL=connect:1; export FAKE_ORGO_FAIL
  at_tty 3 install --on orgo my-pc
  [ "$RC" = 1 ] && [ "$(calls)" = 1 ] || fail "terminal, 3: exit $RC, $(calls) calls"
  printf '%s\n' "$OUT" | grep -q 'scp -P' && fail "terminal, 3: the commands are shown"
  fresh f11; FAKE_ORGO_FAIL=connect:1 FAKE_ORGO_FAIL_ONCE=1; export FAKE_ORGO_FAIL FAKE_ORGO_FAIL_ONCE
  at_tty 1 install --on orgo my-pc
  [ "$RC" = 0 ] && [ -f "$(rec my-pc)/orgo" ] || fail "terminal, 1: it did not try again and finish (exit $RC, $(calls) calls)"
  [ "$FAILS" = "$f0" ] && pass; }

second_run_harmless() { T=second_run_harmless; local f0="$FAILS" d
  fresh twice
  oc install --on orgo my-pc; [ "$RC" = 0 ] || fail "first run: exit $RC: $ERR"
  oc install --on orgo my-pc; [ "$RC" = 0 ] || fail "second run: exit $RC: $ERR"
  [ "$(stages)" = "connect mkdir put put put put put check start poll verify cleanup connect mkdir put put put put put check start poll verify cleanup" ] || fail "stages: $(stages)"
  d="$(grep -h '^d=' "$FAKE_ORGO_DIR"/calls/*.stdin | sort -u | wc -l | tr -d ' ')"
  [ "$d" = 2 ] || fail "$d folders for two runs"
  [ "$(remote_left)" = 0 ] || fail "a folder is still on the computer"
  [ "$(ls "$HOME/.config/ade/computers" | tr '\n' ' ')" = "orgo.my-pc " ] || fail "records: $(ls "$HOME/.config/ade/computers")"
  [ "$(grep -c '^computer=my-pc$' "$(rec my-pc)/orgo")" = 1 ] || fail "the record: $(cat "$(rec my-pc)/orgo")"
  [ "$(grep -c '^install: done' "$(rec my-pc)/install.log")" = 1 ] || fail "the log holds more than the last run"
  [ "$FAILS" = "$f0" ] && pass; }

list_orgo() { T=list_orgo; local f0="$FAILS" r n
  fresh list
  oc install --on orgo "$ID"; [ "$RC" = 0 ] || fail "install: exit $RC: $ERR"
  oc install --on orgo My-PC; [ "$RC" = 0 ] || fail "install by name: exit $RC: $ERR"
  r="$(rec "$ID")/orgo"
  [ "$(mode "$r")" = 600 ] || fail "the record's mode is $(mode "$r")"
  [ "$(cut -d= -f1 "$r" | tr '\n' ' ')" = "driver computer link version installed " ] || fail "the record's keys: $(cut -d= -f1 "$r" | tr '\n' ' ')"
  grep -qx 'driver=orgo' "$r" && grep -qx "computer=$ID" "$r" && grep -qx "link=https://www.orgo.ai/computers/$ID" "$r" || fail "the record: $(cat "$r")"
  grep -qx 'computer=My-PC' "$(rec my-pc)/orgo" && grep -qx 'link=https://www.orgo.ai/' "$(rec my-pc)/orgo" || fail "the record by name: $(cat "$(rec my-pc)/orgo")"
  n="$(calls)"
  oc list
  [ "$RC" = 0 ] || fail "list: exit $RC: $ERR"
  printf '%s\n' "$OUT" | grep -Eq "^$ID +orgo +https://www.orgo.ai/computers/$ID " || fail "list has no row for the computer: $OUT"
  printf '%s\n' "$OUT" | grep -Eq '^My-PC +orgo +https://www.orgo.ai/ ' || fail "list has no row for My-PC: $OUT"
  [ "$(printf '%s\n' "$OUT" | grep -c '^NAME ')" = 1 ] || fail "list has not one header"
  [ "$(calls)" = "$n" ] || fail "list called orgo"
  # Docker missing: the Orgo computers are still listed
  DOCKER="$TMP/no-such-docker"; oc list
  [ "$RC" = 0 ] && printf '%s\n' "$OUT" | grep -Eq "^$ID +orgo " || fail "without Docker: exit $RC: $OUT"
  printf '%s\n' "$ERR" | grep -q 'Docker' || fail "without Docker: it does not say so"
  DOCKER="$R/tests/fake/docker"
  # a record that is not of the form: named, and the rows after it are still shown
  mkdir -p "$HOME/.config/ade/computers/orgo.000bad"
  printf '%s\n' 'driver=orgo' 'computer=$(id)' 'link=https://www.orgo.ai/' 'version=0.1.0' 'installed=1' > "$HOME/.config/ade/computers/orgo.000bad/orgo"
  oc list
  [ "$RC" = 1 ] || fail "a bad record: exit $RC"
  printf '%s\n' "$ERR" | grep -q 'orgo.000bad' || fail "a bad record is not named: $ERR"
  printf '%s\n' "$OUT" | grep -Eq "^$ID +orgo " && printf '%s\n' "$OUT" | grep -Eq '^My-PC +orgo ' || fail "a bad record hides the rows after it: $OUT"
  printf '%s\n' "$OUT" | grep -q 'id)' && fail "a bad record's text is printed as a row"
  # with no Orgo record, list is as before: Docker missing is exit 3
  fresh list2; DOCKER="$TMP/no-such-docker"; oc list
  [ "$RC" = 3 ] || fail "no records, no Docker: exit $RC"
  [ "$FAILS" = "$f0" ] && pass; }

readme_orgo() { T=readme_orgo; local f0="$FAILS" s
  s="$(awk '/^### Install ADE on an Orgo computer$/ {on = 1; next} on && /^##/ {exit} on' "$R/README.md")"
  [ -n "$s" ] || fail "README has no section 'Install ADE on an Orgo computer'"
  printf '%s\n' "$s" | grep -q 'orgo login' || fail "README: no sign-in step"
  printf '%s\n' "$s" | grep -q 'ade-computer install --on orgo' || fail "README: no command"
  printf '%s\n' "$s" | grep -q 'by the hour' || fail "README: it does not say Orgo bills by the hour"
  printf '%s\n' "$s" | grep -Eqi 'does not stop' || fail "README: it does not say ADE does not stop the computer"
  printf '%s\n' "$s" | grep -qi 'open' || fail "README: no step to open the desktop"
  grep -q 'install --on orgo' "$R/bin/ade-computer" && grep -q 'PC5' "$R/.ade/context/computer.md" || fail "the usage text or the contract does not have it"
  [ "$FAILS" = "$f0" ] && pass; }

install_order; runner_status; checksum_stops; hostile_name_refused; no_key_anywhere; failure_choices
second_run_harmless; list_orgo; readme_orgo
[ "$FAILS" = 0 ] && echo ok
