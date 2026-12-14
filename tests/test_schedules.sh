#!/bin/bash
# CT1: image/schedules.sh, the part of the start script that runs each hub's recorded schedule, with fake hubs in a
# temporary home (no Docker needed). The last line is `ok` when every test passed.
set -u
cd "$(dirname "$0")/.." || exit 1
R="$(pwd)"; S="$R/image/schedules.sh"; FAILS=0; SUP=""
TMP="$(mktemp -d "${TMPDIR:-/tmp}/ade-computer-sched-XXXXXX")" || exit 1; TMP="$(cd "$TMP" && pwd -P)"
cleanup() { local p; [ -z "$SUP" ] || kill "$SUP" 2> /dev/null
  for p in $(cat "$TMP"/home-*/.agent-hub/*/schedule/lock/pid 2> /dev/null); do ps -o args= -p "$p" | grep -q 'bin/schedule run$' && kill -KILL "$p"; done; sleep 0.3; rm -rf "$TMP"; }
trap cleanup EXIT
fail() { echo "FAIL $T: $*"; FAILS=$((FAILS + 1)); }
pass() { echo "ok   $T"; }
# soon <command...>: true within 10 seconds
soon() { local i=0; until "$@"; do i=$((i + 1)); [ "$i" -lt 100 ] || return 1; sleep 0.1; done; }
# hub <name> [<exit code>]: a fake hub in a folder with a space; its bin/schedule notes each start and its end by TERM,
# then stays (or exits at once with the code)
hub() { local h="$HOME/Project/my $1"; mkdir -p "$h/bin" "$HOME/.agent-hub/$1/schedule"
  cat > "$h/bin/schedule" <<HUB
#!/bin/bash
echo "start \$* uid=\$(id -u) pwd=\$PWD" >> "$TMP/$1.calls"
echo "a line from $1"
mkdir -p "$HOME/.agent-hub/$1/schedule/lock"; echo \$\$ > "$HOME/.agent-hub/$1/schedule/lock/pid"
[ -z "${2:-}" ] || exit ${2:-0}
trap 'echo term >> "$TMP/$1.calls"; sleep 1; echo ended >> "$TMP/$1.calls"; exit 0' TERM
while :; do sleep 0.1; done
HUB
  chmod +x "$h/bin/schedule"; printf '%s\n' "$h" > "$HOME/.agent-hub/$1/hub-path"; }
record() { echo "briefing monitor" > "$HOME/.agent-hub/$1/schedule/run"; }
starts() { if [ -f "$TMP/$1.calls" ]; then grep -c '^start ' "$TMP/$1.calls"; else echo 0; fi; }
started() { [ "$(starts "$1")" -ge "${2:-1}" ]; }
has() { grep -q "$2" "$TMP/$1.calls" 2> /dev/null; }
gone() { ! kill -0 "$1" 2> /dev/null; }
fresh() { HOME="$TMP/home-$1"; export HOME; rm -f "$TMP"/*.calls; mkdir -p "$HOME"; }
up() { cd "$HOME" || exit 1; ADE_COMPUTER_SCHEDULES_EVERY=1 ADE_COMPUTER_SCHEDULES_RETRY="${1:-1}" bash "$S" > "$TMP/out" 2>&1 & SUP=$!; cd "$R" || exit 1; }
down() { kill -TERM "$SUP"; soon gone "$SUP" || fail "it does not stop on TERM"; wait "$SUP" 2> /dev/null; SUP=""; }

# one runner for each recorded hub, in its folder, its lines in the hub's own log; none for a hub with no record
schedules_one_each() { T=schedules_one_each; local f0="$FAILS" l
  fresh each; hub acme; hub beta; hub quiet; record acme; record beta; up
  soon started acme && soon started beta || fail "a recorded hub's runner did not start: $(cat "$TMP/out")"
  sleep 2
  [ "$(starts acme)" = 1 ] && [ "$(starts beta)" = 1 ] || fail "a hub has more than one runner"
  [ "$(cat "$TMP/acme.calls")" = "start run uid=$(id -u) pwd=$HOME/Project/my acme" ] || fail "not bin/schedule run in the hub: $(cat "$TMP/acme.calls")"
  [ ! -e "$TMP/quiet.calls" ] || fail "a hub with no record was started"
  l="$HOME/.agent-hub/acme/logs/schedule.log"; grep -qx 'a line from acme' "$l" 2> /dev/null || fail "the runner's lines are not in $l"
  down; [ "$FAILS" = "$f0" ] && pass; }

# install can come long after the boot
schedules_later_install() { T=schedules_later_install; local f0="$FAILS"
  fresh later; up; sleep 1.5; hub acme; sleep 1.5; [ ! -e "$TMP/acme.calls" ] || fail "started before install"
  record acme; soon started acme || fail "a hub installed after the boot is not started"
  down; [ "$FAILS" = "$f0" ] && pass; }

# a runner that ends is started again, not before the wait; a broken record or a moved hub starts nothing and harms nothing
schedules_again_after_wait() { T=schedules_again_after_wait; local f0="$FAILS"
  fresh again; hub bad 2; record bad; hub ok1; record ok1
  mkdir -p "$HOME/.agent-hub/moved/schedule" "$HOME/.agent-hub/nopath/schedule" "$HOME/.agent-hub/rel/schedule"
  record moved; record nopath; record rel; echo "$HOME/Project/gone" > "$HOME/.agent-hub/moved/hub-path"; hub rel; echo "Project/my rel" > "$HOME/.agent-hub/rel/hub-path"; record rel
  up 4; soon started bad || fail "the refusing hub was not tried"
  sleep 2; [ "$(starts bad)" = 1 ] || fail "tried again without the wait"
  soon started bad 2 || fail "never tried again"
  started ok1 && [ "$(starts ok1)" = 1 ] || fail "another hub's trouble reached this one"
  [ ! -e "$TMP/rel.calls" ] || fail "a hub-path that is no absolute path was used"
  grep -v '^ade-computer-schedules: ' "$TMP/out" && fail "a hub with no hub-path writes errors"
  down; [ "$FAILS" = "$f0" ] && pass; }

# the wait grows with each quick end; install writing the record again ends it; with no record a hub is not tried again
schedules_wait_grows() { T=schedules_wait_grows; local f0="$FAILS" n
  fresh grows; hub bad 2; record bad; up 2; soon started bad 3 || fail "not tried three times"   # at 0, 2 and 6 s: the next is at 12 s
  sleep 3; [ "$(starts bad)" = 3 ] || fail "the wait does not grow"
  down; rm "$TMP/bad.calls"; up 60; soon started bad || fail "not tried"; sleep 1.2
  echo chat > "$TMP/new"; mv "$TMP/new" "$HOME/.agent-hub/bad/schedule/run"; soon started bad 2 || fail "a new install waits out the old delay"
  down; rm "$TMP/bad.calls"; up; soon started bad || fail "not tried"; rm "$HOME/.agent-hub/bad/schedule/run"; sleep 1.2; n="$(starts bad)"
  sleep 3; [ "$(starts bad)" = "$n" ] || fail "a hub whose record is gone is tried again"
  down; [ "$FAILS" = "$f0" ] && pass; }

# this script killed outright leaves its runners: the next one keeps each (no second one) and stops them at its own stop;
# a stale lock naming another hub's runner does not count
schedules_keep_a_left_runner() { T=schedules_keep_a_left_runner; local f0="$FAILS" p
  fresh left; hub acme; record acme; up; soon started acme || fail "not started"; kill -KILL "$SUP"; wait "$SUP" 2> /dev/null
  p="$(cat "$HOME/.agent-hub/acme/schedule/lock/pid")"; gone "$p" && fail "the test's runner is gone too"
  up; sleep 2.5; [ "$(starts acme)" = 1 ] || fail "a second runner was started beside the one that was left"
  hub beta; mkdir -p "$HOME/.agent-hub/beta/schedule/lock"; echo "$p" > "$HOME/.agent-hub/beta/schedule/lock/pid"; record beta
  soon started beta || fail "another hub's runner was taken for this hub's"
  down; has acme ended || fail "the stop does not reach, or does not wait for, the runner that was left"
  up; soon started acme 2 || fail "not started after the stop"; kill -KILL "$SUP"; wait "$SUP" 2> /dev/null; up; sleep 1.5
  kill -TERM "$(cat "$HOME/.agent-hub/acme/schedule/lock/pid")"; soon started acme 3 || fail "a kept runner that ends is not started again"
  down; [ "$FAILS" = "$f0" ] && pass; }

# a lock that names another program's pid (the runner's, given out again after a reboot) is not a runner that was left
schedules_reused_pid() { T=schedules_reused_pid; local f0="$FAILS" other
  fresh reused; hub acme; record acme; sleep 300 & other=$!
  mkdir -p "$HOME/.agent-hub/acme/schedule/lock"; echo "$other" > "$HOME/.agent-hub/acme/schedule/lock/pid"
  up; soon started acme || fail "the program with the reused pid was taken for the runner: $(cat "$TMP/out")"
  down; kill -0 "$other" 2> /dev/null || fail "the other program was stopped"
  kill "$other" 2> /dev/null; wait "$other" 2> /dev/null; [ "$FAILS" = "$f0" ] && pass; }

# TERM reaches each runner, and this script ends only after they have
schedules_stop() { T=schedules_stop; local f0="$FAILS"
  fresh stop; hub acme; hub beta; record acme; record beta; up; soon started acme && soon started beta || fail "not started"
  kill -TERM "$SUP"; soon has acme term && soon has beta term || fail "TERM does not reach the runners"
  soon gone "$SUP" || fail "it does not stop"
  has acme ended && has beta ended || fail "it ended before its runners"
  wait "$SUP"; [ $? = 0 ] || fail "a stop is not exit 0"; SUP=""
  [ "$FAILS" = "$f0" ] && pass; }

# never as root: a fake id says root
schedules_never_root() { T=schedules_never_root; local f0="$FAILS" rc
  fresh root; hub acme; record acme; mkdir -p "$TMP/rootbin"; printf '#!/bin/bash\necho 0\n' > "$TMP/rootbin/id"; chmod +x "$TMP/rootbin/id"
  PATH="$TMP/rootbin:$PATH" bash "$S" > "$TMP/out" 2>&1 & SUP=$!
  soon gone "$SUP" || { fail "it runs as root"; kill "$SUP"; }; wait "$SUP"; rc=$?; SUP=""
  [ "$rc" = 2 ] && grep -q 'never as root' "$TMP/out" || fail "exit $rc: $(cat "$TMP/out")"
  [ ! -e "$TMP/acme.calls" ] || fail "a runner was started as root"
  [ "$FAILS" = "$f0" ] && pass; }

# the image carries it, and the start script starts it apart from the desktop's parts: its end never takes the desktop
# down, the desktop's lock and password variable never reach it, and a stop waits for it
schedules_wired() { T=schedules_wired; local f0="$FAILS" b=image/start.sh
  grep -q '^COPY install.sh .* schedules.sh .*/usr/local/lib/ade-computer/$' image/Dockerfile || fail "the Dockerfile does not copy schedules.sh"
  grep -qx '  install -m 755 "$here/schedules.sh" /usr/local/bin/ade-computer-schedules' image/install.sh || fail "install.sh does not install it"
  grep -qE '^ *part .*schedules' "$b" && fail "it is one of the desktop's parts"
  grep -q '/usr/local/bin/ade-computer-schedules .*9>&-' "$b" || fail "start.sh does not start it without the lock"
  [ "$(grep -n '^unset ADE_COMPUTER_PASSWORD$' "$b" | cut -d: -f1)" -lt "$(grep -n 'bin/ade-computer-schedules' "$b" | grep -v ':#' | head -1 | cut -d: -f1)" ] || fail "started before the password is unset"
  [ "$FAILS" = "$f0" ] && pass; }

schedules_one_each; schedules_later_install; schedules_again_after_wait; schedules_wait_grows; schedules_keep_a_left_runner; schedules_reused_pid; schedules_stop; schedules_never_root; schedules_wired
[ "$FAILS" = 0 ] && echo ok
