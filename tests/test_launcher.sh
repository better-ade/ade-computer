#!/bin/bash
# PC2: bin/ade-computer with a fake docker (tests/fake/docker; no Docker needed), one function per acceptance criterion.
# two_computers_real uses real Docker and runs only when ADE_COMPUTER_IMAGE_TESTS=1: everything it makes is named
# ade-computer-test-* and removed at the end. The last line is `ok` when every test passed.
set -u
cd "$(dirname "$0")/.." || exit 1
export TZ=Asia/Tokyo   # this host's time zone, for every test but up_time_zone
R="$(pwd)"; L="$R/bin/ade-computer"; FAILS=0; S="$$"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/ade-computer-test-XXXXXX")" || exit 1
TMP="$(cd "$TMP" && pwd -P)"
REAL_NAMES=""
cleanup() { local n
  for n in $REAL_NAMES; do docker rm -f -v "ade-computer-$n" > /dev/null 2>&1; docker volume rm -f "ade-computer-$n-home" > /dev/null 2>&1
    docker network rm "ade-computer-$n-net" > /dev/null 2>&1; done
  [ -z "${REAL_SAVED:-}" ] || docker image rm "$REAL_SAVED" > /dev/null 2>&1
  # the test image built here (not one given in ADE_COMPUTER_TEST_IMAGE), removed once, at the end
  [ -z "${BUILT_IMAGE:-}" ] || [ "${ADE_COMPUTER_TEST_KEEP_IMAGE:-}" = 1 ] || docker image rm "$BUILT_IMAGE" > /dev/null 2>&1
  [ -z "${LISTENER:-}" ] || kill "$LISTENER" 2> /dev/null
  rm -rf "$TMP"; }
trap cleanup EXIT
fail() { echo "FAIL $T: $*"; FAILS=$((FAILS + 1)); }
pass() { echo "ok   $T"; }
# mode <file>: its permission bits; GNU stat first (on Linux, stat -f is "file system status" and succeeds), then BSD
mode() { stat -c %a "$1" 2> /dev/null || stat -f %Lp "$1"; }
# fresh: a new fake Docker and a new home for each test
fresh() { export FAKE_DOCKER_DIR="$TMP/fake-$1" HOME="$TMP/home-$1"; rm -rf "$FAKE_DOCKER_DIR" "$HOME"; mkdir -p "$FAKE_DOCKER_DIR" "$HOME"; }
# ac <args>: the launcher on the fake docker, with no controlling terminal (as in CI, whoever runs the suite); OUT, ERR, RC
ac() { ADE_COMPUTER_DOCKER="$R/tests/fake/docker" python3 "$R/tests/pty_run.py" --no-tty "$L" "$@" > "$TMP/out" 2> "$TMP/err" < /dev/null; RC=$?
  OUT="$(cat "$TMP/out")"; ERR="$(cat "$TMP/err")"; }
# at_tty <answer> <args>: the launcher on a real pseudo-terminal, typing <answer> at its question; OUT (all it showed), RC
at_tty() { local a="$1"; shift
  OUT="$(ADE_COMPUTER_DOCKER="$R/tests/fake/docker" python3 "$R/tests/pty_run.py" --answer "$a" --expect 'Type yes:' "$L" "$@" < /dev/null 2>&1)"; RC=$?; }
# want_run <name> <port> <project> [<group>]: the exact docker run the launcher makes for a computer from ade-computer:dev
# with the default limits (any flag added or changed fails the comparison)
want_run() { local g=""; [ -z "${4:-}" ] || g="--group-add $4 "
  local b=""; [ -z "$3" ] || b="--mount type=bind,src=$3,dst=/home/ade/Project/$(basename "$3") "
  printf '%s' "run -d --name ade-computer-$1 --hostname $1 --restart unless-stopped --stop-timeout 20 --label ade-computer.name=$1 --label ade-computer.port=$2 --label ade-computer.project=$3 --label ade-computer.task= --label ade-computer.image=ade-computer:dev --network ade-computer-$1-net --mount type=volume,src=ade-computer-$1-home,dst=/home/ade --mount type=tmpfs,dst=/run/ade-computer,tmpfs-mode=0755 --mount type=bind,src=$HOME/.config/ade/computers/$1/password,dst=/run/ade-computer/password,readonly -e ADE_COMPUTER_PASSWORD_FILE=/run/ade-computer/password -e ADE_COMPUTER_ORIGINS=http://127.0.0.1:$2 http://localhost:$2 -e TZ=Asia/Tokyo -p 127.0.0.1:$2:6080 --cpus 2 --memory 4g --shm-size 1g ${b}${g}-- ade-computer:dev "; }
pw_group() { [ "$(want_pw_mode)" = 640 ] && id -g; }
# runport: the host port of the last run (the first free one from 6080 on this machine)
runport() { runcall | sed -n 's/.* -p 127\.0\.0\.1:\([0-9]*\):6080 .*/\1/p'; }
calls() { cat "$FAKE_DOCKER_DIR/calls" 2> /dev/null; }
runcall() { grep '^run ' "$FAKE_DOCKER_DIR/calls" 2> /dev/null | tail -1; }
ncalls() { calls | grep -c "^$1 " | tr -d ' '; }
# the password mode this host gives: 600, or 640 with --group-add on Linux when this user is not uid 1000
want_pw_mode() { if [ "$(uname -s)" = Linux ] && [ "$(id -u)" != 1000 ]; then echo 640; else echo 600; fi; }

up_names() { T=up_names; local f0="$FAILS" n
  fresh names; ac up web1 --image ade-computer:dev
  [ "$RC" = 0 ] || { fail "up web1 failed: $ERR"; return; }
  runcall | grep -q -- '--name ade-computer-web1 ' || fail "the container is not ade-computer-web1"
  runcall | grep -q 'type=volume,src=ade-computer-web1-home,dst=/home/ade' || fail "the home is not the volume ade-computer-web1-home: $(runcall)"
  ac up a --image ade-computer:dev; [ "$RC" = 0 ] || fail "a one-letter name is refused"
  ac up 0123456789012345678901234567890 --image ade-computer:dev; [ "$RC" = 0 ] || fail "a 31-character name is refused"
  : > "$FAKE_DOCKER_DIR/calls"
  for n in "" Web1 -x web_1 web/1 "web 1" 01234567890123456789012345678901 --privileged "web1;rm" ".." "é" "$(printf 'a\nb')"; do
    ac up "$n" --image ade-computer:dev
    [ "$RC" = 2 ] || fail "the name '$n' is not refused with exit 2 (exit $RC)"
  done
  [ -z "$(calls)" ] || fail "Docker was called for a refused name: $(calls | head -2)"
  [ "$FAILS" = "$f0" ] && pass; }

up_localhost_only() { T=up_localhost_only; local f0="$FAILS" p1 p2 p3
  fresh ports; ac up one --image ade-computer:dev; ac up two --image ade-computer:dev
  p1="$(grep '^run ' "$FAKE_DOCKER_DIR/calls" | sed -n '1s/.* -p 127\.0\.0\.1:\([0-9]*\):6080 .*/\1/p')"
  p2="$(grep '^run ' "$FAKE_DOCKER_DIR/calls" | sed -n '2s/.* -p 127\.0\.0\.1:\([0-9]*\):6080 .*/\1/p')"
  [ -n "$p1" ] && [ -n "$p2" ] || fail "the desktop is not published as -p 127.0.0.1:<port>:6080: $(runcall)"
  [ "$p1" != "$p2" ] || fail "two computers share the port $p1"
  calls | grep -Eq -- '0\.0\.0\.0|--network (host|bridge|none|container:)|--network=|--net[ =]|-P |--publish-all|::|-p [0-9]+:|-p :' && fail "something is published beyond 127.0.0.1 or on the host network"
  [ "$(calls | grep '^run ' | grep -o -- ' -p ' | wc -l | tr -d ' ')" = 2 ] || fail "a computer publishes more than one port"
  # a port something else on this machine listens on is skipped
  LISTENER=""; python3 -c 'import socket, sys, time
s = socket.socket(); s.bind(("127.0.0.1", int(sys.argv[1]))); s.listen(5); time.sleep(60)' "$((p2 + 1))" 2> /dev/null & LISTENER=$!
  sleep 1; ac up three --image ade-computer:dev; { kill "$LISTENER"; wait "$LISTENER"; } 2> /dev/null; LISTENER=""
  p3="$(runcall | sed -n 's/.* -p 127\.0\.0\.1:\([0-9]*\):6080 .*/\1/p')"
  [ -n "$p3" ] && [ "$p3" != "$((p2 + 1))" ] && [ "$p3" != "$p1" ] && [ "$p3" != "$p2" ] || fail "a port in use was chosen ($p3; in use: $p1 $p2 $((p2 + 1)))"
  printf '%s\n' "$OUT" | grep -q "http://127.0.0.1:$p3/" || fail "up does not print the address on 127.0.0.1: $OUT"
  # each computer on its own network, made at up, so no two computers share one
  [ "$(grep '^run ' "$FAKE_DOCKER_DIR/calls" | grep -o -- '--network [^ ]*' | sort | uniq -d | wc -l | tr -d ' ')" = 0 ] || fail "two computers share a network"
  for n in one two three; do
    [ "$(grep "^run .*--name ade-computer-$n " "$FAKE_DOCKER_DIR/calls" | grep -o -- '--network [^ ]*')" = "--network ade-computer-$n-net" ] || fail "$n's network is not exactly ade-computer-$n-net"
    calls | grep -q "^network create --label ade-computer.name=$n ade-computer-$n-net \$" || fail "$n's network is not made, labelled, at up"
  done
  [ "$FAILS" = "$f0" ] && pass; }

up_shares_nothing_unasked() { T=up_shares_nothing_unasked; local f0="$FAILS" d binds acct up_home
  fresh share; ac up web1 --image ade-computer:dev
  # the run is exactly this list: any flag added (--user 0, a mount, a capability) fails here
  [ "$(runcall)" = "$(want_run web1 "$(runport)" "" "$(pw_group)")" ] || fail "the run is not exactly the expected list:
  got:  $(runcall)
  want: $(want_run web1 "$(runport)" "" "$(pw_group)")"
  calls | grep -Eq -- '--privileged|docker\.sock|--pid|--cap-add|--ipc|--userns|--security-opt|--device|--volumes-from|--uts| -v | --volume' &&
    fail "up passes a privilege, the socket or a host folder: $(runcall)"
  binds="$(runcall | grep -o 'type=bind[^ ]*' | grep -v "dst=/run/ade-computer/password" || true)"
  [ -z "$binds" ] || fail "without --project a host folder is shared: $binds"
  # --project: exactly that folder, at /home/ade/Project/<its name>; also when its name looks like an option
  mkdir -p "$TMP/work/myapp" "$TMP/work/-v"
  ac up web2 --project "$TMP/work/myapp" --image ade-computer:dev
  [ "$RC" = 0 ] || fail "--project of a real folder failed: $ERR"
  [ "$(runcall)" = "$(want_run web2 "$(runport)" "$TMP/work/myapp" "$(pw_group)")" ] || fail "the run with a project is not exactly the expected list: $(runcall)"
  ac up web3 --project "$TMP/work/-v" --image ade-computer:dev
  runcall | grep -q "src=$TMP/work/-v,dst=/home/ade/Project/-v" || fail "a folder named -v is not shared as data"
  ac up web4 --project "$TMP/work/./myapp/../myapp" --image ade-computer:dev
  runcall | grep -q "src=$TMP/work/myapp," || fail "the project is not shared by its real path"
  # a relative path, even one that looks like an option, is entered as ./<path>
  cd "$TMP/work" && ac up web5 --project -v --image ade-computer:dev; cd "$R" || exit 1
  [ "$RC" = 0 ] && runcall | grep -q "src=$TMP/work/-v,dst=/home/ade/Project/-v" || fail "a relative folder named -v is not shared as data: $ERR"
  : > "$FAKE_DOCKER_DIR/calls"
  # the folders a computer is never given, also typed in other capitals (macOS compares names without case), and the
  # account's own home from the system's record as well as $HOME
  mkdir -p "$HOME/.config/ade/computers" "$HOME/.ssh" "$HOME/.docker" "$HOME/.gnupg" "$HOME/.aws" "$HOME/.claude" "$HOME/.claude-other"
  up_home="$(printf '%s' "$HOME" | tr 'a-z' 'A-Z')"
  acct="$(if [ "$(uname -s)" = Darwin ]; then dscl . -read "/Users/$(id -un)" NFSHomeDirectory | sed -n 's/^NFSHomeDirectory: //p'; else getent passwd "$(id -un)" | cut -d: -f6; fi)"
  for d in / "$HOME" "$HOME/" "$(dirname "$HOME")" "$TMP/nothing-here" "$TMP/work/myapp/missing" "" \
           "$up_home" "$(dirname "$up_home")" "$(printf '%s' "$HOME" | tr 'a-z' 'A-Z' | sed 's|/HOME-SHARE$|/home-SHARE|')" \
           "$HOME/.config" "$HOME/.config/ade" "$HOME/.config/ade/computers" "$HOME/.ssh" "$HOME/.docker" "$HOME/.gnupg" \
           "$HOME/.aws" "$HOME/.claude" "$HOME/.claude-other" "$acct" "$(printf '%s' "$acct" | tr 'a-z' 'A-Z')" \
           /etc /usr /bin /sbin /var /run /var/run /private/var /private/etc /Library /System "$(printf 'x\ty')"; do
    case "$d" in /run|/var/run|/private/*|/Library|/System) [ -d "$d" ] || continue ;; esac
    ac up web9 --project "$d" --image ade-computer:dev
    [ "$RC" = 2 ] || fail "--project '$d' is not refused with exit 2 (exit $RC)"
  done
  mkdir -p "$TMP/work/a$(printf '\033')b"; ac up web9 --project "$TMP/work/a$(printf '\033')b" --image ade-computer:dev
  [ "$RC" = 2 ] || fail "a project path with a control character is not refused"
  ln -s "$HOME" "$TMP/work/home-link"; ac up web9 --project "$TMP/work/home-link" --image ade-computer:dev
  [ "$RC" = 2 ] || fail "a link to the home folder is not refused"
  [ -z "$(calls)" ] || fail "Docker was called for a refused folder"
  [ "$FAILS" = "$f0" ] && pass; }

up_password_file() { T=up_password_file; local f0="$FAILS" d pw pw2
  fresh pw; ac up web1 --image ade-computer:dev; d="$HOME/.config/ade/computers/web1"
  [ -f "$d/password" ] || { fail "no password file in $d"; return; }
  [ "$(mode "$d")" = 700 ] || fail "the folder is $(mode "$d"), not 700"
  [ "$(mode "$d/password")" = "$(want_pw_mode)" ] || fail "the password file is $(mode "$d/password"), not $(want_pw_mode)"
  pw="$(cat "$d/password")"
  printf '%s' "$pw" | grep -Eq '^[A-Za-z0-9]{24}$' || fail "the password is not 24 random letters and digits"
  calls | grep -qF -- "$pw" && fail "the password is on a docker command line"
  printf '%s\n%s\n' "$OUT" "$ERR" | grep -qF -- "$pw" && fail "up prints the password"
  runcall | grep -q "type=bind,src=$d/password,dst=/run/ade-computer/password,readonly" || fail "the password is not mounted read-only as a file: $(runcall)"
  [ "$(runcall | grep -o -- ' -e [A-Z_]*=' | tr -d ' ' | tr '\n' ' ')" = "-eADE_COMPUTER_PASSWORD_FILE= -eADE_COMPUTER_ORIGINS= -eTZ= " ] || fail "the environment holds more than the file's path, the origins and the time zone: $(runcall)"
  if [ "$(want_pw_mode)" = 640 ]; then runcall | grep -q -- "--group-add $(id -g)" || fail "the container cannot read the 0640 file (no --group-add)"
  else runcall | grep -q -- '--group-add' && fail "--group-add without need"; fi
  ac up web2 --image ade-computer:dev; pw2="$(cat "$HOME/.config/ade/computers/web2/password")"
  [ "$pw" != "$pw2" ] || fail "two computers have the same password"
  # a link where the launcher keeps a computer's folder (or its store) is refused before anything is made or changed
  mkdir -p "$TMP/elsewhere" && chmod 755 "$TMP/elsewhere"; ln -s "$TMP/elsewhere" "$HOME/.config/ade/computers/web8"
  ac up web8 --image ade-computer:dev
  [ "$RC" = 1 ] && [ "$(mode "$TMP/elsewhere")" = 755 ] && [ ! -e "$TMP/elsewhere/password" ] || fail "a link as the computer's folder was followed (exit $RC, mode $(mode "$TMP/elsewhere"))"
  fresh pwlink; mkdir -p "$HOME/.config"; ln -s "$TMP/elsewhere" "$HOME/.config/ade"; ac up web7 --image ade-computer:dev
  [ "$RC" = 1 ] && [ ! -e "$TMP/elsewhere/computers" ] || fail "a link as the launcher's store was followed"
  fresh pw; ac up web1 --image ade-computer:dev; ac up web2 --image ade-computer:dev; pw="$(cat "$HOME/.config/ade/computers/web1/password")"
  # started by a parent that ignores SIGPIPE (Python does, and passes it on), up still finishes: the password is made
  # from bounded reads, never by waiting for a pipe to break
  fresh pwpipe; ADE_COMPUTER_DOCKER="$R/tests/fake/docker" python3 -c 'import signal, subprocess, sys
signal.signal(signal.SIGPIPE, signal.SIG_IGN)
try:
    sys.exit(subprocess.run(sys.argv[1:], restore_signals=False, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, timeout=30).returncode)
except subprocess.TimeoutExpired:
    sys.exit(124)' "$L" up web6 --image ade-computer:dev 2> /dev/null; RC=$?
  [ "$RC" = 0 ] && [ "$(wc -c < "$HOME/.config/ade/computers/web6/password" | tr -d ' ')" = 24 ] || fail "up with SIGPIPE ignored does not finish with a password (exit $RC)"
  fresh pw; ac up web1 --image ade-computer:dev; ac up web2 --image ade-computer:dev; pw="$(cat "$HOME/.config/ade/computers/web1/password")"
  # an existing password is kept when the computer starts again
  echo exited > "$FAKE_DOCKER_DIR/c/ade-computer-web1/status"; ac up web1
  [ "$(cat "$d/password")" = "$pw" ] || fail "a restart changed the password"
  [ "$FAILS" = "$f0" ] && pass; }

# CT1: the computer runs in this host's time zone: TZ when this host knows that zone, else the zone /etc/localtime links to; a
# value that is no zone name is never passed on
up_time_zone() { T=up_time_zone; local f0="$FAILS" z
  fresh tz; TZ=Europe/Paris ac up a --image ade-computer:dev; runcall | grep -q -- ' -e TZ=Europe/Paris ' || fail "TZ is not passed: $(runcall)"
  ln -s /var/db/timezone/zoneinfo/America/Argentina/Salta "$TMP/lt"
  for z in "" "../../etc/passwd" ":/etc/localtime" "A B" Foo Not/AZone Asia; do rm -rf "$FAKE_DOCKER_DIR"/c/*
    TZ="$z" ADE_COMPUTER_LOCALTIME="$TMP/lt" ac up b --image ade-computer:dev
    runcall | grep -q -- ' -e TZ=America/Argentina/Salta ' || fail "TZ='$z' does not fall back to the host's zone: $(runcall)"; done
  TZ="" ADE_COMPUTER_LOCALTIME="$TMP/none" ac up c --image ade-computer:dev; [ "$RC" = 0 ] || fail "no zone stops up: $ERR"
  runcall | grep -q -- ' -e TZ=' && fail "a zone is passed when none is known: $(runcall)"
  [ "$FAILS" = "$f0" ] && pass; }

up_twice() { T=up_twice; local f0="$FAILS"
  fresh twice; ac up web1 --image ade-computer:dev; : > "$FAKE_DOCKER_DIR/calls"
  ac up web1
  [ "$RC" = 0 ] || fail "up on a running computer fails"
  [ "$(ncalls run)" = 0 ] && [ "$(ncalls start)" = 0 ] && [ "$(ncalls stop)" = 0 ] && [ "$(ncalls rm)" = 0 ] || fail "up on a running computer changed something: $(calls)"
  printf '%s\n' "$OUT" | grep -q 'web1 is up: http://127.0.0.1:[0-9]*/' || fail "up on a running computer does not print its address"
  ac up web1 --cpus 4; printf '%s\n' "$OUT" | grep -q 'already running' || fail "options on a running computer are silently ignored"
  # stop, then up: started again, same container and home, no new run
  ac stop web1; [ "$RC" = 0 ] && [ "$(ncalls stop)" = 1 ] || fail "stop does not stop it"
  printf '%s\n' "$OUT" | grep -q 'home is kept' || fail "stop does not say the home is kept"
  : > "$FAKE_DOCKER_DIR/calls"; ac up web1 --cpus 4
  [ "$RC" = 0 ] || fail "up on a stopped computer fails: $ERR"
  printf '%s\n' "$OUT" | grep -q 'keeps the options it was made with' || fail "up on a stopped computer ignores its options silently: $OUT"
  [ "$(ncalls start)" = 1 ] && [ "$(ncalls run)" = 0 ] || fail "up on a stopped computer does not start the same one: $(calls)"
  calls | grep -q '^start ade-computer-web1 $' || fail "the start is not of ade-computer-web1"
  [ -e "$FAKE_DOCKER_DIR/v/ade-computer-web1-home" ] || fail "the home volume is gone"
  # shell: a login shell as ade in that container
  : > "$FAKE_DOCKER_DIR/calls"; ac shell web1
  calls | grep -Eq '^exec -it? -u ade -w /home/ade ade-computer-web1 bash -l $' || fail "shell is not bash -l as ade: $(calls)"
  ac shell nope; [ "$RC" = 4 ] || fail "shell of a computer that does not exist is not exit 4"
  # a container this launcher did not make (no folder here, or another name in its label) is not touched
  mkdir -p "$FAKE_DOCKER_DIR/c/ade-computer-x"; echo running > "$FAKE_DOCKER_DIR/c/ade-computer-x/status"
  printf 'ade-computer.name=x\nade-computer.ephemeral=1\n' > "$FAKE_DOCKER_DIR/c/ade-computer-x/labels"; : > "$FAKE_DOCKER_DIR/calls"
  ac stop x; [ "$RC" = 4 ] || fail "stop of a foreign container is not exit 4"
  ac rm x --yes; [ "$RC" = 4 ] || fail "rm of a foreign container is not exit 4"
  ac shell x; [ "$RC" = 4 ] || fail "shell of a foreign container is not exit 4"
  calls | grep -Eq '^(stop|rm|exec|volume rm|network rm) ' && fail "a foreign container was acted on: $(calls | grep -E '^(stop|rm|exec)')"
  mkdir -p "$HOME/.config/ade/computers/x"; printf 'ade-computer.name=y\n' > "$FAKE_DOCKER_DIR/c/ade-computer-x/labels"
  ac stop x; [ "$RC" = 4 ] && [ "$(ncalls stop)" = 0 ] || fail "stop of a container whose name label is not x is not refused"
  [ "$FAILS" = "$f0" ] && pass; }

list_no_secret() { T=list_no_secret; local f0="$FAILS" p1 p2
  fresh list; mkdir -p "$TMP/work/shop"
  ac up web1 --image ade-computer:dev; ac up shop --project "$TMP/work/shop" --image ade-computer:dev; ac stop web1
  p1="$(cat "$HOME/.config/ade/computers/web1/password")"; p2="$(cat "$HOME/.config/ade/computers/shop/password")"
  ac list
  [ "$RC" = 0 ] || fail "list fails"
  printf '%s\n' "$OUT" | head -1 | grep -q 'NAME *STATE *ADDRESS *TASK *PROJECT *AGE' || fail "list has no header: $OUT"
  printf '%s\n' "$OUT" | grep -Eq '^web1 +exited +http://127\.0\.0\.1:[0-9]+/ +- +- +2 hours ago$' || fail "list does not show web1 stopped: $OUT"
  printf '%s\n' "$OUT" | grep -Eq "^shop +running +http://127\\.0\\.0\\.1:[0-9]+/ +- +$TMP/work/shop +2 hours ago\$" || fail "list does not show shop with its project: $OUT"
  printf '%s\n%s\n' "$OUT" "$ERR" | grep -qF -e "$p1" -e "$p2" && fail "list shows a password"
  # open: the address and where the password is, never the password; no browser without a terminal
  ac open shop
  printf '%s\n' "$OUT" | grep -q '^http://127.0.0.1:[0-9]*/$' && printf '%s\n' "$OUT" | grep -q "password: $HOME/.config/ade/computers/shop/password" ||
    fail "open does not print the address and the password's place: $OUT"
  printf '%s\n%s\n' "$OUT" "$ERR" | grep -qF -e "$p1" -e "$p2" && fail "open shows a password"
  ac open nope; [ "$RC" = 4 ] || fail "open of a computer that does not exist is not exit 4"
  # a label with control characters (an image can carry labels) is printed without them
  printf 'ade-computer.name=web1\nade-computer.port=6080\nade-computer.project=/x\033]0;owned\007y\n' > "$FAKE_DOCKER_DIR/c/ade-computer-web1/labels"
  ac list; printf '%s' "$OUT" | LC_ALL=C grep -q "$(printf '[\001-\010\013-\037]')" && fail "list prints a control character"
  printf '%s\n' "$OUT" | grep -q '/x]0;owned' || fail "list does not show the cleaned project: $OUT"
  [ "$FAILS" = "$f0" ] && pass; }

rm_asks() { T=rm_asks; local f0="$FAILS"
  fresh rm; ac up web1 --image ade-computer:dev; ac up web2 --image ade-computer:dev; : > "$FAKE_DOCKER_DIR/calls"
  # no terminal, no --yes: refused, nothing removed
  ac rm web1
  [ "$RC" = 2 ] || fail "rm without a terminal or --yes is not refused (exit $RC)"
  printf '%s\n' "$ERR" | grep -q -- '--yes' || fail "the refusal does not name --yes: $ERR"
  [ "$(ncalls rm)" = 0 ] && [ "$(calls | grep -c '^volume rm' | tr -d ' ')" = 0 ] || fail "something was removed without a yes"
  # at a terminal: the question says the home and everything in it will be deleted; anything but yes keeps it all
  at_tty no rm web1
  printf '%s\n' "$OUT" | grep -q 'Its home volume ade-computer-web1-home and everything in it will be deleted. Type yes:' || fail "the question does not say the home will be deleted: $OUT"
  [ "$(ncalls rm)" = 0 ] && [ -d "$FAKE_DOCKER_DIR/c/ade-computer-web1" ] || fail "a no removed the computer"
  at_tty yes rm web1
  [ "$RC" = 0 ] && calls | grep -q '^rm -f ade-computer-web1 $' && calls | grep -q '^volume rm ade-computer-web1-home $' ||
    fail "a yes typed at the terminal does not remove the computer and its home: $(calls)"
  calls | grep -q '^network rm ade-computer-web1-net $' || fail "rm leaves the computer's network"
  grep -q 'ADE_COMPUTER_TEST' bin/ade-computer && fail "the launcher still lets the environment answer for the owner"
  [ ! -e "$HOME/.config/ade/computers/web1" ] || fail "the password folder is left behind"
  # --keep-home --yes: the container goes, the volume stays
  : > "$FAKE_DOCKER_DIR/calls"; ac rm web2 --keep-home --yes
  [ "$RC" = 0 ] && calls | grep -q '^rm -f ade-computer-web2 $' || fail "rm --keep-home --yes does not remove the container"
  [ "$(calls | grep -E '^(stop|rm) ' | head -1 | cut -d" " -f1)" = stop ] || fail "rm --keep-home does not let the hubs' jobs end first: $(calls)"
  calls | grep -q '^volume rm' && fail "rm --keep-home removed the home"
  printf '%s\n' "$OUT" | grep -q 'ade-computer-web2-home is kept' || fail "rm --keep-home does not say the home is kept"
  ac rm nope --yes; [ "$RC" = 4 ] || fail "rm of a computer that does not exist is not exit 4"
  [ "$FAILS" = "$f0" ] && pass; }

up_limits_and_no_docker() { T=up_limits_and_no_docker; local f0="$FAILS" v
  fresh limits; ac up web1 --image ade-computer:dev
  runcall | grep -q -- '--cpus 2 --memory 4g ' || fail "the default limits are not --cpus 2 --memory 4g: $(runcall)"
  ac up web2 --cpus 1.5 --memory 512m --image ade-computer:dev
  runcall | grep -q -- '--cpus 1.5 --memory 512m ' || fail "--cpus and --memory do not change the limits"
  : > "$FAKE_DOCKER_DIR/calls"
  for v in "--cpus 0" "--cpus two" "--cpus -1" "--memory 4" "--memory 4t" "--memory -m" "--image -v" "--image Bad:Ref" "--bogus x"; do
    # shellcheck disable=SC2086
    ac up web3 $v; [ "$RC" = 2 ] || fail "up $v is not refused with exit 2 (exit $RC)"; done
  [ -z "$(calls)" ] || fail "Docker was called for a refused option"
  # Docker missing, and Docker not running: one clear line, exit 3
  ADE_COMPUTER_DOCKER="$TMP/no/docker" "$L" up web1 > "$TMP/out" 2> "$TMP/err" < /dev/null; RC=$?
  [ "$RC" = 3 ] && [ "$(wc -l < "$TMP/err" | tr -d ' ')" = 1 ] && grep -q 'Docker is not installed' "$TMP/err" || fail "a missing Docker: exit $RC, $(cat "$TMP/err")"
  : > "$FAKE_DOCKER_DIR/down"; ac list
  [ "$RC" = 3 ] && [ "$(printf '%s\n' "$ERR" | wc -l | tr -d ' ')" = 1 ] && printf '%s\n' "$ERR" | grep -q 'Docker is not running' || fail "a stopped Docker: exit $RC, $ERR"
  ac up web1; [ "$RC" = 3 ] || fail "up with a stopped Docker is not exit 3"
  # a docker run that fails after creating the container leaves nothing that blocks the next up
  rm -f "$FAKE_DOCKER_DIR/down"; : > "$FAKE_DOCKER_DIR/fail_run_created"; ac up web5 --image ade-computer:dev
  [ "$RC" = 1 ] && [ ! -d "$FAKE_DOCKER_DIR/c/ade-computer-web5" ] && [ ! -e "$FAKE_DOCKER_DIR/n/ade-computer-web5-net" ] ||
    fail "a failed run leaves its container or network (exit $RC)"
  rm -f "$FAKE_DOCKER_DIR/fail_run_created"; ac up web5 --image ade-computer:dev; [ "$RC" = 0 ] || fail "up after a failed run fails: $ERR"
  [ "$FAILS" = "$f0" ] && pass; }

# PC26 AC7: a Docker that does not answer (tests/fake/docker, hang): a local up and a local list exit 3 with one line
# that says to restart Docker, within the wait plus 3 s, and no docker process they started is left (one that ignores
# TERM too); nothing but `docker info` was asked
docker_hangs_local() { T=docker_hangs_local; local f0="$FAILS" t c h i p left
  for c in "up web1 --image ade-computer:dev" "list"; do
    for h in "" ignore-term; do
      fresh hang; printf '%s' "$h" > "$FAKE_DOCKER_DIR/hang"; t=$SECONDS
      # shellcheck disable=SC2086
      ADE_COMPUTER_DOCKER_WAIT=1 ac $c
      [ $((SECONDS - t)) -le 3 ] || fail "$c took $((SECONDS - t)) s with a hung Docker ($h) and a wait of 1 s"
      [ "$RC" = 3 ] && [ "$(printf '%s\n' "$ERR" | wc -l | tr -d ' ')" = 1 ] && printf '%s\n' "$ERR" | grep -q 'Docker does not answer.*restart Docker' ||
        fail "$c with a hung Docker ($h): exit $RC, $ERR"
      [ -s "$FAKE_DOCKER_DIR/hang.pids" ] || fail "the fake docker did not hang"
      i=0; while :; do left=""
        for p in $(cat "$FAKE_DOCKER_DIR/hang.pids" 2> /dev/null); do ! kill -0 "$p" 2> /dev/null || left="$left $p"; done
        [ -n "$left" ] && [ "$i" -lt 20 ] || break; sleep 0.1; i=$((i + 1)); done
      [ -z "$left" ] || fail "$c ($h) left a docker process running:$left"
      [ -z "$(calls | grep -v '^info $')" ] || fail "$c asked Docker for more than info: $(calls | grep -v '^info $' | head -2)"
    done; done
  [ "$FAILS" = "$f0" ] && pass; }

two_computers_real() { T=two_computers_real; local f0="$FAILS" img a b pa pb pwa pwb n
  if [ "${ADE_COMPUTER_IMAGE_TESTS:-}" != 1 ]; then echo "skip $T (ADE_COMPUTER_IMAGE_TESTS=1 runs it)"; return; fi
  img="${ADE_COMPUTER_TEST_IMAGE:-ade-computer-test-image:pc2}"
  if [ -z "${ADE_COMPUTER_TEST_IMAGE:-}" ]; then
    docker build -q -t "$img" image > "$TMP/build.log" 2>&1 || { tail -20 "$TMP/build.log"; fail "the image does not build"; return; }
    BUILT_IMAGE="$img"; fi
  export HOME="$TMP/home-real"; mkdir -p "$HOME"; unset FAKE_DOCKER_DIR
  a="test-a-$S"; b="test-b-$S"; REAL_NAMES="$a $b"
  "$L" up "$a" --image "$img" > "$TMP/a.out" 2>&1 || { fail "up $a: $(tail -5 "$TMP/a.out")"; return; }
  "$L" up "$b" --image "$img" > "$TMP/b.out" 2>&1 || { fail "up $b: $(tail -5 "$TMP/b.out")"; return; }
  pa="$(sed -n 's|.*is up: http://127\.0\.0\.1:\([0-9]*\)/.*|\1|p' "$TMP/a.out")"; pb="$(sed -n 's|.*is up: http://127\.0\.0\.1:\([0-9]*\)/.*|\1|p' "$TMP/b.out")"
  [ -n "$pa" ] && [ -n "$pb" ] && [ "$pa" != "$pb" ] || fail "not two addresses: $pa $pb"
  [ "$(docker port "ade-computer-$a" 6080/tcp)" = "127.0.0.1:$pa" ] || fail "$a is not published on 127.0.0.1:$pa only: $(docker port "ade-computer-$a")"
  for n in "$pa" "$pb"; do curl -fsS -m 5 "http://127.0.0.1:$n/vnc.html" | grep -q noVNC || fail "no desktop answers on 127.0.0.1:$n"; done
  pwa="$(cat "$HOME/.config/ade/computers/$a/password")"; pwb="$(cat "$HOME/.config/ade/computers/$b/password")"
  docker exec -i "ade-computer-$a" python3 - 127.0.0.1 5900 "$pwa" < tests/rfb_auth.py | grep -qx 'auth ok' || fail "$a does not take its own password"
  docker exec -i "ade-computer-$a" python3 - 127.0.0.1 5900 "$pwb" < tests/rfb_auth.py | grep -qx 'auth failed' || fail "$a takes $b's password"
  docker exec -i "ade-computer-$b" python3 - 127.0.0.1 5900 "$pwb" < tests/rfb_auth.py | grep -qx 'auth ok' || fail "$b does not take its own password"
  docker inspect "ade-computer-$a" "ade-computer-$b" | grep -qF -e "$pwa" -e "$pwb" && fail "docker inspect shows a password"
  # each on its own network, and neither can reach the other's container directly
  [ "$(docker inspect -f '{{range $k, $v := .NetworkSettings.Networks}}{{$k}} {{end}}' "ade-computer-$a")" = "ade-computer-$a-net " ] ||
    fail "$a is not on its own network only"
  n="$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "ade-computer-$b")"
  docker exec "ade-computer-$a" curl -fsS -m 3 -o /dev/null "http://$n:6080/vnc.html" 2> /dev/null && fail "$a reaches $b's container at $n"
  "$L" list | grep -q "^$a " || fail "list does not show $a"
  "$L" rm "$a" --yes > /dev/null 2>&1 && "$L" rm "$b" --yes > /dev/null 2>&1 || fail "rm failed"
  docker ps -a --format '{{.Names}}' | grep -q -e "ade-computer-$a" -e "ade-computer-$b" && fail "a container is left behind"
  docker volume ls --format '{{.Name}}' | grep -q -e "ade-computer-$a-home" -e "ade-computer-$b-home" && fail "a home volume is left behind"
  docker network ls --format '{{.Name}}' | grep -q -e "ade-computer-$a-net" -e "ade-computer-$b-net" && fail "a network is left behind"
  [ ! -e "$HOME/.config/ade/computers/$a" ] && [ ! -e "$HOME/.config/ade/computers/$b" ] || fail "a password folder is left behind"
  [ "$FAILS" = "$f0" ] && pass; }

# --- PC3: task computers and saved images ------------------------------------------------------------------------

up_task() { T=up_task; local f0="$FAILS" r
  fresh task; mkdir -p "$TMP/work/shop"
  ac up web1 --task 'PROJ-123' --project "$TMP/work/shop" --image ade-computer:dev
  [ "$RC" = 0 ] || { fail "up --task failed: $ERR"; return; }
  runcall | grep -q -- '--label ade-computer.task=PROJ-123 ' || fail "the task label is not set: $(runcall)"
  ac up web2 --task 'gh#42' --image ade-computer:dev; [ "$RC" = 0 ] || fail "a ref with # is refused"
  ac up web3 --image ade-computer:dev
  runcall | grep -q -- '--label ade-computer.task= ' || fail "a computer without a task has a task"
  : > "$FAKE_DOCKER_DIR/calls"
  for r in "" -x "a b" "a/b" "a;b" "\$(x)" "$(printf 'x%.0s' $(seq 1 65))" "--privileged" "é"; do
    ac up web9 --task "$r" --image ade-computer:dev; [ "$RC" = 2 ] || fail "the task '$r' is not refused with exit 2 (exit $RC)"; done
  [ -z "$(calls)" ] || fail "Docker was called for a refused task"
  ac list
  printf '%s\n' "$OUT" | head -1 | grep -q 'NAME *STATE *ADDRESS *TASK *PROJECT *AGE' || fail "list has no TASK column: $(printf '%s\n' "$OUT" | head -1)"
  printf '%s\n' "$OUT" | grep -Eq "^web1 +running +http://127\\.0\\.0\\.1:[0-9]+/ +PROJ-123 +$TMP/work/shop +2 hours ago\$" || fail "list does not show web1's task and project: $OUT"
  printf '%s\n' "$OUT" | grep -Eq '^web3 +running +http://127\.0\.0\.1:[0-9]+/ +- +- +2 hours ago$' || fail "list does not show web3 without task or project: $OUT"
  [ "$FAILS" = "$f0" ] && pass; }

up_ephemeral() { T=up_ephemeral; local f0="$FAILS"
  fresh eph; ac up t1 --ephemeral --image ade-computer:dev
  [ "$RC" = 0 ] || { fail "up --ephemeral failed: $ERR"; return; }
  # the mark is a file on this machine, beside the password; the container carries no ephemeral label
  [ -f "$HOME/.config/ade/computers/t1/ephemeral" ] || fail "the ephemeral mark is not kept beside the password"
  runcall | grep -q 'ade-computer.ephemeral' && fail "the ephemeral mark is a container label: $(runcall)"
  runcall | grep -q -- '--restart no ' || fail "an ephemeral computer restarts by itself: $(runcall)"
  [ "$(printf '%s\n' "$OUT" | grep -c 'ephemeral')" = 1 ] && printf '%s\n' "$OUT" | grep -q 'stop or rm deletes it with its home, without asking' ||
    fail "up does not say in one line what ephemeral means: $OUT"
  : > "$FAKE_DOCKER_DIR/calls"; ac stop t1
  [ "$RC" = 0 ] && calls | grep -q '^rm -f ade-computer-t1 $' && calls | grep -q '^volume rm ade-computer-t1-home $' ||
    fail "stop does not remove an ephemeral computer and its home: $(calls)"
  [ ! -e "$HOME/.config/ade/computers/t1" ] || fail "stop leaves an ephemeral computer's password folder"
  # rm: no question either, even without a terminal
  ac up t2 --ephemeral --image ade-computer:dev; : > "$FAKE_DOCKER_DIR/calls"; ac rm t2
  [ "$RC" = 0 ] && calls | grep -q '^volume rm ade-computer-t2-home $' || fail "rm of an ephemeral computer asks or keeps its home: $ERR"
  # rm --keep-home on an ephemeral computer: refused with exit 2, nothing removed (with or without --yes)
  ac up t4 --ephemeral --image ade-computer:dev; : > "$FAKE_DOCKER_DIR/calls"
  ac rm t4 --keep-home; [ "$RC" = 2 ] || fail "rm <ephemeral> --keep-home is not refused with exit 2 (exit $RC)"
  ac rm t4 --keep-home --yes; [ "$RC" = 2 ] || fail "rm <ephemeral> --keep-home --yes is not refused with exit 2 (exit $RC)"
  [ "$(ncalls rm)" = 0 ] && ! calls | grep -q '^volume rm' && [ -d "$FAKE_DOCKER_DIR/c/ade-computer-t4" ] && [ -f "$HOME/.config/ade/computers/t4/ephemeral" ] ||
    fail "a refused rm --keep-home removed something: $(calls)"
  # a home that is already there is not fresh: refused
  : > "$FAKE_DOCKER_DIR/v/ade-computer-t3-home"; : > "$FAKE_DOCKER_DIR/calls"; ac up t3 --ephemeral --image ade-computer:dev
  [ "$RC" = 2 ] && [ "$(ncalls run)" = 0 ] || fail "--ephemeral on an existing home is not refused"
  # without --ephemeral: stop keeps everything
  ac up p1 --image ade-computer:dev; : > "$FAKE_DOCKER_DIR/calls"; ac stop p1
  [ "$(ncalls rm)" = 0 ] && ! calls | grep -q '^volume rm' || fail "stop removed a computer that is not ephemeral"
  [ ! -e "$HOME/.config/ade/computers/p1/ephemeral" ] || fail "a computer is marked ephemeral without --ephemeral"
  # a label the container (or the image it came from) carries never makes it ephemeral: stop and rm treat it as kept
  echo 'ade-computer.ephemeral=1' >> "$FAKE_DOCKER_DIR/c/ade-computer-p1/labels"; : > "$FAKE_DOCKER_DIR/calls"; ac stop p1
  [ "$RC" = 0 ] && [ "$(ncalls rm)" = 0 ] && ! calls | grep -q '^volume rm' || fail "an ephemeral label on the container made stop remove it: $(calls)"
  ac rm p1; [ "$RC" = 2 ] && [ "$(ncalls rm)" = 0 ] || fail "an ephemeral label on the container made rm skip its question (exit $RC)"
  # a name used again without --ephemeral loses a stale mark
  ac up t5 --ephemeral --image ade-computer:dev; ac rm t5; mkdir -p "$HOME/.config/ade/computers/t5"; : > "$HOME/.config/ade/computers/t5/ephemeral"
  ac up t5 --image ade-computer:dev; [ ! -e "$HOME/.config/ade/computers/t5/ephemeral" ] || fail "a stale ephemeral mark outlives a new computer of that name"
  [ "$FAILS" = "$f0" ] && pass; }

save_commits() { T=save_commits; local f0="$FAILS" t
  fresh save; ac up web1 --image ade-computer:dev; : > "$FAKE_DOCKER_DIR/calls"
  ac save web1
  [ "$RC" = 0 ] || { fail "save failed: $ERR"; return; }
  calls | grep -q '^commit --pause=true ade-computer-web1 ade-computer-saved:web1 $' || fail "save does not commit (pausing) to ade-computer-saved:web1: $(calls)"
  printf '%s\n' "$OUT" | grep -q 'the home (the Claude login, keys and project files) is not in the saved image' || fail "save does not say the home is not saved: $OUT"
  ac save web1 base-v2; calls | grep -q '^commit --pause=true ade-computer-web1 ade-computer-saved:base-v2 $' || fail "save with a tag does not use it"
  : > "$FAKE_DOCKER_DIR/calls"
  for t in -x A "a b" "a/b" "a:b" "--change" "$(printf 'x%.0s' $(seq 1 65))"; do
    ac save web1 "$t"; [ "$RC" = 2 ] || fail "the tag '$t' is not refused with exit 2 (exit $RC)"; done
  [ -z "$(calls)" ] || fail "Docker was called for a refused tag"
  ac save nope; [ "$RC" = 4 ] || fail "save of a computer that does not exist is not exit 4"
  [ "$FAILS" = "$f0" ] && pass; }

save_refuses_password() { T=save_refuses_password; local f0="$FAILS"
  fresh savepw; ac up web1 --image ade-computer:dev
  # the password's folder is a tmpfs, so its mountpoint never lands in the computer's own layer
  runcall | grep -q -- '--mount type=tmpfs,dst=/run/ade-computer,tmpfs-mode=0755 --mount type=bind,src=' || fail "the password is not mounted inside a tmpfs: $(runcall)"
  printf 'C /run\nA /run/ade-computer\nC /tmp\n' > "$FAKE_DOCKER_DIR/c/ade-computer-web1/diff"; ac save web1
  [ "$RC" = 0 ] || fail "the tmpfs's own mountpoint is refused: $ERR"
  # the password in the computer's own layer (docker diff): refused
  printf 'A /run/ade-computer/password\n' > "$FAKE_DOCKER_DIR/c/ade-computer-web1/diff"; : > "$FAKE_DOCKER_DIR/calls"; ac save web1
  [ "$RC" = 1 ] && [ "$(ncalls commit)" = 0 ] || fail "a password in the computer's layer is not refused"
  printf 'C /tmp/ade-computer\nA /tmp/ade-computer/vncpw\n' > "$FAKE_DOCKER_DIR/c/ade-computer-web1/diff"; ac save web1
  [ "$RC" = 1 ] && [ "$(ncalls commit)" = 0 ] || fail "a VNC password file in the computer's layer is not refused"
  printf 'C /tmp\nA /opt/marker\n' > "$FAKE_DOCKER_DIR/c/ade-computer-web1/diff"; ac save web1
  [ "$RC" = 0 ] || fail "an ordinary change is refused: $ERR"
  # the password in the environment, or not mounted as a file: refused
  echo 'ADE_COMPUTER_PASSWORD=x' > "$FAKE_DOCKER_DIR/c/ade-computer-web1/env"; : > "$FAKE_DOCKER_DIR/calls"; ac save web1
  [ "$RC" = 1 ] && [ "$(ncalls commit)" = 0 ] || fail "a password in the environment is not refused"
  rm -f "$FAKE_DOCKER_DIR/c/ade-computer-web1/env"; : > "$FAKE_DOCKER_DIR/c/ade-computer-web1/mounts"; ac save web1
  [ "$RC" = 1 ] && [ "$(ncalls commit)" = 0 ] || fail "a computer without the password mount is not refused"
  printf 'volume /home/ade\nbind /run/ade-computer/password\n' > "$FAKE_DOCKER_DIR/c/ade-computer-web1/mounts"; : > "$FAKE_DOCKER_DIR/calls"; ac save web1
  [ "$RC" = 1 ] && [ "$(ncalls commit)" = 0 ] || fail "a computer whose password folder is not a tmpfs is not refused"
  [ "$FAILS" = "$f0" ] && pass; }

up_from_saved() { T=up_from_saved; local f0="$FAILS"
  fresh from; ac up web1 --image ade-computer:dev; ac save web1 base
  ac up web2 --from base
  [ "$RC" = 0 ] || { fail "up --from failed: $ERR"; return; }
  runcall | grep -q -- '--name ade-computer-web2 .* -- ade-computer-saved:base $' || fail "up --from does not start from ade-computer-saved:base: $(runcall)"
  runcall | grep -q -- ' --pull never -- ade-computer-saved:base $' || fail "up --from does not run with --pull never: $(runcall)"
  grep '^run ' "$FAKE_DOCKER_DIR/calls" | head -1 | grep -q -- '--pull' && fail "an ordinary up runs with --pull"
  runcall | grep -q 'src=ade-computer-web2-home,' || fail "up --from does not give the new computer its own home"
  [ -s "$HOME/.config/ade/computers/web2/password" ] && [ "$(cat "$HOME/.config/ade/computers/web2/password")" != "$(cat "$HOME/.config/ade/computers/web1/password")" ] ||
    fail "up --from does not give the new computer its own password"
  : > "$FAKE_DOCKER_DIR/calls"; ac up web3 --from nothere
  [ "$RC" = 2 ] && [ "$(ncalls run)" = 0 ] || fail "up --from a saved image that does not exist is not refused"
  ac up web3 --from base --image ade-computer:dev; [ "$RC" = 2 ] || fail "--from with --image is not refused"
  ac up web3 --from -x; [ "$RC" = 2 ] || fail "--from -x is not refused"
  [ "$FAILS" = "$f0" ] && pass; }

images_list() { T=images_list; local f0="$FAILS"
  fresh images; ac up web1 --image ade-computer:dev; ac save web1; ac save web1 base
  : > "$FAKE_DOCKER_DIR/calls"; ac images
  [ "$RC" = 0 ] || fail "images fails"
  calls | grep -q '^images ade-computer-saved ' || fail "images does not ask Docker for ade-computer-saved only: $(calls)"
  printf '%s\n' "$OUT" | head -1 | grep -q 'TAG *SIZE *AGE' || fail "images has no header"
  printf '%s\n' "$OUT" | grep -Eq '^base +1\.2GB +3 minutes ago$' && printf '%s\n' "$OUT" | grep -Eq '^web1 +1\.2GB +3 minutes ago$' || fail "images does not list both: $OUT"
  [ "$FAILS" = "$f0" ] && pass; }

rmi_asks() { T=rmi_asks; local f0="$FAILS"
  fresh rmi; ac up web1 --image ade-computer:dev; ac save web1; ac save web1 base; : > "$FAKE_DOCKER_DIR/calls"
  ac rmi base; [ "$RC" = 2 ] && ! calls | grep -q '^image rm' || fail "rmi without a terminal or --yes is not refused"
  # the test-terminal override of the first PC3 answers nothing, for rmi or for rm: only a real terminal does
  echo yes > "$TMP/answer"
  ADE_COMPUTER_TEST=1 ADE_COMPUTER_TEST_TTY="$TMP/answer" ac rmi base
  [ "$RC" = 2 ] && ! calls | grep -q '^image rm' || fail "ADE_COMPUTER_TEST_TTY answers rmi's question (exit $RC)"
  ADE_COMPUTER_TEST=1 ADE_COMPUTER_TEST_TTY="$TMP/answer" ac rm web1
  [ "$RC" = 2 ] && [ "$(ncalls rm)" = 0 ] && ! calls | grep -q '^volume rm' || fail "ADE_COMPUTER_TEST_TTY answers rm's question (exit $RC)"
  grep -q 'ADE_COMPUTER_TEST' bin/ade-computer && fail "the launcher still reads a test-terminal override"
  at_tty no rmi base
  printf '%s\n' "$OUT" | grep -q 'Remove the saved image ade-computer-saved:base? Type yes:' || fail "rmi does not ask: $OUT"
  calls | grep -q '^image rm' && fail "a no removed the image"
  at_tty yes rmi base
  [ "$RC" = 0 ] && calls | grep -q '^image rm ade-computer-saved:base $' || fail "a yes typed at the terminal does not remove ade-computer-saved:base: $(calls)"
  ac rmi web1 --yes; calls | grep -q '^image rm ade-computer-saved:web1 $' || fail "rmi --yes does not remove it"
  ac rmi nothere --yes; [ "$RC" = 4 ] || fail "rmi of a saved image that does not exist is not exit 4"
  ac rmi -x --yes; [ "$RC" = 2 ] || fail "rmi -x is not refused"
  [ "$FAILS" = "$f0" ] && pass; }

saved_stays_local() { T=saved_stays_local; local f0="$FAILS"
  # every Docker call the launcher can make, in its source: none pushes, signs in or tags for a registry
  grep -Eq '"\$DOCKER" (push|login|tag|logout)|docker (push|login|tag) ' bin/ade-computer && fail "the launcher can push, sign in or tag"
  fresh local; ac up web1 --image ade-computer:dev; ac save web1; ac images; ac up web2 --from web1; ac rmi web1 --yes
  calls | grep -Eq '^(push|login|tag|logout) ' && fail "a push, login or tag was called: $(calls | grep -E '^(push|login|tag)')"
  [ "$FAILS" = "$f0" ] && pass; }

# stop, rm, save and shell act only on a computer this launcher made: the container's name label is that name and its
# folder is on this machine; anything else is left alone, exit 4
owned_only() { T=owned_only; local f0="$FAILS" c
  fresh owned; ac up web1 --image ade-computer:dev; ac up web2 --image ade-computer:dev
  # a container named like a computer whose name label says something else
  sed 's/^ade-computer.name=.*/ade-computer.name=other/' "$FAKE_DOCKER_DIR/c/ade-computer-web1/labels" > "$TMP/l" && cp "$TMP/l" "$FAKE_DOCKER_DIR/c/ade-computer-web1/labels"
  # a container with the right label and no host-side record (as one a saved image's labels, or another machine's launcher, would give)
  rm -rf "$HOME/.config/ade/computers/web2"
  # a container with no label at all
  mkdir -p "$FAKE_DOCKER_DIR/c/ade-computer-web3" "$HOME/.config/ade/computers/web3"; echo running > "$FAKE_DOCKER_DIR/c/ade-computer-web3/status"
  : > "$FAKE_DOCKER_DIR/c/ade-computer-web3/labels"; : > "$FAKE_DOCKER_DIR/calls"
  for c in web1 web2 web3; do
    ac stop "$c"; [ "$RC" = 4 ] || fail "stop $c is not refused with exit 4 (exit $RC)"
    ac rm "$c" --yes; [ "$RC" = 4 ] || fail "rm $c --yes is not refused with exit 4 (exit $RC)"
    ac rm "$c" --keep-home --yes; [ "$RC" = 4 ] || fail "rm $c --keep-home --yes is not refused with exit 4 (exit $RC)"
    ac save "$c"; [ "$RC" = 4 ] || fail "save $c is not refused with exit 4 (exit $RC)"
    ac shell "$c"; [ "$RC" = 4 ] || fail "shell $c is not refused with exit 4 (exit $RC)"
    [ -d "$FAKE_DOCKER_DIR/c/ade-computer-$c" ] && [ "$(cat "$FAKE_DOCKER_DIR/c/ade-computer-$c/status")" = running ] || fail "$c was stopped or removed"
  done
  calls | grep -Eq '^(stop|rm|commit|exec|volume rm|network rm) ' && fail "Docker was told to act on a container that is not ours: $(calls | grep -E '^(stop|rm|commit|exec|volume rm|network rm) ')"
  # an ephemeral mark put beside nothing of ours does not get a foreign container removed either
  mkdir -p "$HOME/.config/ade/computers/web1"; : > "$HOME/.config/ade/computers/web1/ephemeral"; : > "$FAKE_DOCKER_DIR/calls"
  ac stop web1; [ "$RC" = 4 ] && [ "$(ncalls rm)" = 0 ] || fail "a mark on this machine got a container of another name removed"
  # a record that is a link is no record
  rm -rf "$HOME/.config/ade/computers/web2"; mkdir -p "$TMP/elsewhere"; ln -s "$TMP/elsewhere" "$HOME/.config/ade/computers/web2"
  ac stop web2; [ "$RC" = 4 ] || fail "a linked folder counts as this launcher's record (exit $RC)"
  # a computer of ours still works
  ac up web4 --image ade-computer:dev; ac save web4; [ "$RC" = 0 ] || fail "save of our own computer fails: $ERR"
  ac shell web4; [ "$RC" = 0 ] || fail "shell of our own computer fails: $ERR"
  ac stop web4; [ "$RC" = 0 ] || fail "stop of our own computer fails: $ERR"
  [ "$FAILS" = "$f0" ] && pass; }

# ADE_COMPUTER_SAVED_REPO: only a repository of the launcher's own kind, so rmi can never reach anyone else's image
saved_repo_names() { T=saved_repo_names; local f0="$FAILS" r
  fresh repo; ac up web1 --image ade-computer:dev; : > "$FAKE_DOCKER_DIR/calls"
  for r in ubuntu ade-computer postgres:16 ade-computer-saved:x ade-computer-Saved ade-computer-test_saved "ade-computer-saved " ghcr.io/x/ade-computer-saved \
           xade-computer-saved ade-computer-savedx -ade-computer-saved "$(printf 'ade-computer-saved\nubuntu')" "$(printf 'ubuntu\nade-computer-saved')"; do
    ADE_COMPUTER_SAVED_REPO="$r" ac rmi latest --yes; [ "$RC" = 2 ] || fail "ADE_COMPUTER_SAVED_REPO='$r' is not refused with exit 2 (exit $RC)"
    ADE_COMPUTER_SAVED_REPO="$r" ac images; [ "$RC" = 2 ] || fail "ADE_COMPUTER_SAVED_REPO='$r' is not refused by images (exit $RC)"
    ADE_COMPUTER_SAVED_REPO="$r" ac save web1 x; [ "$RC" = 2 ] || fail "ADE_COMPUTER_SAVED_REPO='$r' is not refused by save (exit $RC)"
  done
  [ -z "$(calls)" ] || fail "Docker was called with a refused repository: $(calls | head -2)"
  for r in ade-computer-saved ade-computer-test-saved ade-computer-team-2-saved; do
    ADE_COMPUTER_SAVED_REPO="$r" ac save web1 x; [ "$RC" = 0 ] && calls | grep -q "^commit --pause=true ade-computer-web1 $r:x \$" || fail "ADE_COMPUTER_SAVED_REPO=$r is not used: $ERR"
    ADE_COMPUTER_SAVED_REPO="$r" ac rmi x --yes; [ "$RC" = 0 ] && calls | grep -q "^image rm $r:x \$" || fail "rmi does not remove $r:x"
  done
  [ "$FAILS" = "$f0" ] && pass; }

# the README's saved-images paragraph says what a saved image does not hold, and how far to trust one
saved_readme() { T=saved_readme; local f0="$FAILS" p
  p="$(awk '/^### Saved images/ { on = 1; next } on && /^##/ { exit } on' README.md | tr '\n' ' ')"
  [ -n "$p" ] || { fail "the README has no Saved images section"; return; }
  printf '%s' "$p" | grep -q "the launcher's own password hand-off is never in it" || fail "the README does not say the password hand-off is never in a saved image"
  printf '%s' "$p" | grep -q 'an image saved from a computer an agent used is only as trusted as that agent' || fail "the README does not say a saved image is only as trusted as the agent that used the computer"
  printf '%s' "$p" | grep -q -- '`--from` never pulls' || fail "the README does not say --from never pulls"
  [ "$FAILS" = "$f0" ] && pass; }

save_real() { T=save_real; local f0="$FAILS" img a b base saved SR
  if [ "${ADE_COMPUTER_IMAGE_TESTS:-}" != 1 ]; then echo "skip $T (ADE_COMPUTER_IMAGE_TESTS=1 runs it)"; return; fi
  img="${ADE_COMPUTER_TEST_IMAGE:-ade-computer-test-image:pc2}"
  if ! docker image inspect "$img" > /dev/null 2>&1; then
    docker build -q -t "$img" image > "$TMP/build.log" 2>&1 || { fail "the image does not build"; return; }
    [ -n "${ADE_COMPUTER_TEST_IMAGE:-}" ] || BUILT_IMAGE="$img"; fi
  export HOME="$TMP/home-save"; mkdir -p "$HOME"; unset FAKE_DOCKER_DIR
  # the saved images of this test go to a repository named like everything else a test makes
  export ADE_COMPUTER_SAVED_REPO=ade-computer-test-saved; SR=ade-computer-test-saved
  a="test-s-$S"; b="test-f-$S"; saved="s$S"; REAL_NAMES="$REAL_NAMES $a $b"; REAL_SAVED="$SR:$saved"
  "$L" up "$a" --image "$img" > "$TMP/a.out" 2>&1 || { fail "up $a: $(tail -5 "$TMP/a.out")"; return; }
  docker exec "ade-computer-$a" sudo sh -c 'echo installed-outside-home > /opt/ade-marker' || fail "cannot install the marker"
  docker exec "ade-computer-$a" sh -c 'echo in-the-home > /home/ade/home-marker' || fail "cannot write in the home"
  "$L" save "$a" "$saved" > "$TMP/save.out" 2>&1 || { fail "save: $(tail -5 "$TMP/save.out")"; return; }
  "$L" up "$b" --from "$saved" > "$TMP/b.out" 2>&1 || { fail "up --from: $(tail -5 "$TMP/b.out")"; return; }
  [ "$(docker exec "ade-computer-$b" cat /opt/ade-marker 2> /dev/null)" = installed-outside-home ] || fail "the marker outside the home is not in the new computer"
  docker exec "ade-computer-$b" test -e /home/ade/home-marker && fail "the home's file is in the new computer"
  # the saved image itself: /home/ade as the base image has it, no password file anywhere it could be
  base="$(docker run --rm --entrypoint /bin/sh "$img" -c 'cd /home/ade && find . | sort' | cksum)"
  [ "$(docker run --rm --entrypoint /bin/sh "$SR:$saved" -c 'cd /home/ade && find . | sort' | cksum)" = "$base" ] ||
    fail "the saved image's /home/ade is not the base image's"
  docker run --rm --entrypoint /bin/sh "$SR:$saved" -c 'ls /run/ade-computer/password /tmp/ade-computer/vncpw 2> /dev/null' | grep -q . &&
    fail "the saved image holds a password file"
  "$L" rm "$a" --yes > /dev/null 2>&1; "$L" rm "$b" --yes > /dev/null 2>&1; "$L" rmi "$saved" --yes > /dev/null 2>&1 || fail "rmi failed"
  docker image inspect "$SR:$saved" > /dev/null 2>&1 && fail "the saved image is left behind"
  [ "$FAILS" = "$f0" ] && pass; }

up_names; up_localhost_only; up_shares_nothing_unasked; up_password_file; up_time_zone; up_twice; list_no_secret; rm_asks
up_limits_and_no_docker; docker_hangs_local; two_computers_real
up_task; up_ephemeral; save_commits; save_refuses_password; up_from_saved; images_list; rmi_asks; saved_stays_local; owned_only; saved_repo_names; saved_readme; save_real
[ "$FAILS" = 0 ] && echo ok
