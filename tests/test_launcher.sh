#!/bin/bash
# PC2: bin/ade-computer with a fake docker (tests/fake/docker; no Docker needed), one function per acceptance criterion.
# two_computers_real uses real Docker and runs only when ADE_COMPUTER_IMAGE_TESTS=1: everything it makes is named
# ade-computer-test-* and removed at the end. The last line is `ok` when every test passed.
set -u
cd "$(dirname "$0")/.." || exit 1
R="$(pwd)"; L="$R/bin/ade-computer"; FAILS=0; S="$$"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/ade-computer-test-XXXXXX")" || exit 1
TMP="$(cd "$TMP" && pwd -P)"
REAL_NAMES=""
cleanup() { local n
  for n in $REAL_NAMES; do docker rm -f -v "ade-computer-$n" > /dev/null 2>&1; docker volume rm -f "ade-computer-$n-home" > /dev/null 2>&1
    docker network rm "ade-computer-$n-net" > /dev/null 2>&1; done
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
  printf '%s' "run -d --name ade-computer-$1 --hostname $1 --restart unless-stopped --label ade-computer.name=$1 --label ade-computer.port=$2 --label ade-computer.project=$3 --label ade-computer.image=ade-computer:dev --network ade-computer-$1-net --mount type=volume,src=ade-computer-$1-home,dst=/home/ade --mount type=bind,src=$HOME/.config/ade/computers/$1/password,dst=/run/ade-computer/password,readonly -e ADE_COMPUTER_PASSWORD_FILE=/run/ade-computer/password -e ADE_COMPUTER_ORIGINS=http://127.0.0.1:$2 http://localhost:$2 -p 127.0.0.1:$2:6080 --cpus 2 --memory 4g --shm-size 1g ${b}${g}-- ade-computer:dev "; }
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
  [ "$(runcall | grep -o -- ' -e [A-Z_]*=' | tr -d ' ' | tr '\n' ' ')" = "-eADE_COMPUTER_PASSWORD_FILE= -eADE_COMPUTER_ORIGINS= " ] || fail "the environment holds more than the file's path and the origins: $(runcall)"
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
  printf '%s\n' "$OUT" | head -1 | grep -q 'NAME *STATE *ADDRESS *PROJECT *AGE' || fail "list has no header: $OUT"
  printf '%s\n' "$OUT" | grep -Eq '^web1 +exited +http://127\.0\.0\.1:[0-9]+/ +- +2 hours ago$' || fail "list does not show web1 stopped: $OUT"
  printf '%s\n' "$OUT" | grep -Eq "^shop +running +http://127\\.0\\.0\\.1:[0-9]+/ +$TMP/work/shop +2 hours ago\$" || fail "list does not show shop with its project: $OUT"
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

two_computers_real() { T=two_computers_real; local f0="$FAILS" img a b pa pb pwa pwb n
  if [ "${ADE_COMPUTER_IMAGE_TESTS:-}" != 1 ]; then echo "skip $T (ADE_COMPUTER_IMAGE_TESTS=1 runs it)"; return; fi
  img="${ADE_COMPUTER_TEST_IMAGE:-ade-computer-test-image:pc2}"
  if [ -z "${ADE_COMPUTER_TEST_IMAGE:-}" ]; then
    docker build -q -t "$img" image > "$TMP/build.log" 2>&1 || { tail -20 "$TMP/build.log"; fail "the image does not build"; return; }; fi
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
  [ -n "${ADE_COMPUTER_TEST_IMAGE:-}" ] || [ "${ADE_COMPUTER_TEST_KEEP_IMAGE:-}" = 1 ] || docker image rm "$img" > /dev/null 2>&1
  [ "$FAILS" = "$f0" ] && pass; }

up_names; up_localhost_only; up_shares_nothing_unasked; up_password_file; up_twice; list_no_secret; rm_asks
up_limits_and_no_docker; two_computers_real
[ "$FAILS" = 0 ] && echo ok
