#!/bin/bash
# PC19: ade-desktop-mcp, the desktop tool for agents. Each criterion twice: its logic here, with a fake desktop
# (tests/desktop_mcp_unit.py, python3 alone: `ok   <criterion>_logic`), and for real in the image on a display :1
# (tests/desktop_scenes.py, piped into the computer's python3: `ok   <criterion>`). The image half runs only when
# ADE_COMPUTER_IMAGE_TESTS=1 (CI sets it); otherwise it prints `skip` and passes. Everything it makes is named
# ade-computer-test-* and removed at the end (ADE_COMPUTER_TEST_KEEP_IMAGE=1 keeps the image tag).
set -u
cd "$(dirname "$0")/.." || exit 1
TESTS="desktop_tool_only_here screenshot_fits click_lands act_names_its_app no_command_windows typed_text_is_private
  person_has_the_mouse one_agent_at_a_time"
FAILS=0
out="$(python3 tests/desktop_mcp_unit.py 2>&1)" || FAILS=$((FAILS + 1))
printf '%s\n' "$out" | sed '$d'
[ "$FAILS" = 0 ] || echo "FAIL the logic: $(printf '%s\n' "$out" | tail -1)"
if [ "${ADE_COMPUTER_IMAGE_TESTS:-}" != 1 ]; then
  for t in $TESTS; do echo "skip $t (ADE_COMPUTER_IMAGE_TESTS=1 runs it)"; done; [ "$FAILS" = 0 ] && echo ok; exit 0; fi
command -v docker > /dev/null 2>&1 && docker info > /dev/null 2>&1 || { echo "FAIL docker is not running"; exit 1; }
IMG="${ADE_COMPUTER_TEST_IMAGE:-ade-computer-test-image:pc1}"
S="$$"; CTRS=""; VOLS=""
TMP="$(mktemp -d "${TMPDIR:-/tmp}/ade-computer-test-XXXXXX")" || exit 1
cleanup() { local c v
  for c in $CTRS; do docker rm -f -v "$c" > /dev/null 2>&1; done
  for v in $VOLS; do docker volume rm -f "$v" > /dev/null 2>&1; done
  [ "${ADE_COMPUTER_TEST_KEEP_IMAGE:-}" = 1 ] || docker image rm "$IMG" > /dev/null 2>&1
  rm -rf "$TMP"; }
trap cleanup EXIT
PW="test-$(date +%s)-$S"; printf '%s\n' "$PW" > "$TMP/password"; chmod 644 "$TMP/password"
# scene <container> <scene> [args]: tests/desktop_scenes.py in the computer, as ade; its lines go to $TMP/scenes
scene() { local c="$1"; shift
  docker exec -i "$c" timeout 600 python3 - "$@" < tests/desktop_scenes.py 2>&1 | tee -a "$TMP/scenes" | grep -v '^pass ' || true; }
# light <name> <w> <h>: a computer with Xvfb alone on :1 at that size, and another display on :0
light() { CTRS="$CTRS $1"
  docker run -d --name "$1" --entrypoint /bin/bash "$IMG" -c "Xvfb :1 -screen 0 ${2}x${3}x24 -nolisten tcp & Xvfb :0 -screen 0 640x480x24 -nolisten tcp & exec sleep infinity" > /dev/null || return 1
  local i=0; until docker exec "$1" xdpyinfo -display :1 > /dev/null 2>&1; do i=$((i + 1)); [ "$i" -lt 100 ] || return 1; sleep 0.2; done; }

echo "building $IMG (image/)"
t0="$(date +%s)"
if ! docker build -q -t "$IMG" image > "$TMP/build.log" 2>&1; then tail -40 "$TMP/build.log"; echo "FAIL the image does not build"; exit 1; fi
echo "built in $(( $(date +%s) - t0 ))s"

# 1: no :1 (DISPLAY names a display that answers), or no marker: one line, exit 1
r="$(docker run --rm --entrypoint /bin/bash "$IMG" -c 'Xvfb :0 -screen 0 640x480x24 -nolisten tcp > /dev/null 2>&1 & sleep 2
  DISPLAY=:0 ade-desktop-mcp < /dev/null 2> /tmp/e; echo "exit $? lines $(wc -l < /tmp/e) $(cat /tmp/e)"' 2>&1)"
case "$r" in "exit 1 lines 1 "*:1*) echo "pass desktop_tool_only_here without :1: $r" >> "$TMP/scenes" ;;
  *) echo "FAIL desktop_tool_only_here: without :1 (DISPLAY=:0 answers): $r" | tee -a "$TMP/scenes" ;; esac
n=0
for size in 1600x900 2560x1440 900x1600; do w="${size%x*}"; h="${size#*x}"; n=$((n + 1)); c="ade-computer-test-x$n-$S"
  light "$c" "$w" "$h" || { echo "FAIL screenshot_fits: no light computer at $size" | tee -a "$TMP/scenes"; continue; }
  if [ "$n" = 1 ]; then
    r="$(docker exec --user 0 "$c" mv /etc/ade-computer-image /etc/ade-computer-image.off && docker exec "$c" sh -c 'ade-desktop-mcp < /dev/null 2> /tmp/e; echo "exit $? lines $(wc -l < /tmp/e) $(cat /tmp/e)"'; docker exec --user 0 "$c" mv /etc/ade-computer-image.off /etc/ade-computer-image)"
    case "$r" in "exit 1 lines 1 "*) echo "pass desktop_tool_only_here without the marker: $r" >> "$TMP/scenes" ;;
      *) echo "FAIL desktop_tool_only_here: without the marker: $r" | tee -a "$TMP/scenes" ;; esac
  fi
  scene "$c" fits "$w" "$h"; scene "$c" lands "$w" "$h"
  docker rm -f -v "$c" > /dev/null 2>&1
done

# 4 to 8 on a whole computer: XFCE, its window manager and its apps
d="ade-computer-test-dsk-$S"; CTRS="$CTRS $d"; VOLS="$VOLS $d-home"
if docker run -d --name "$d" -v "$d-home:/home/ade" --health-interval 2s --health-start-period 90s \
     -e ADE_COMPUTER_PASSWORD_FILE=/run/ade-computer/password -v "$TMP/password:/run/ade-computer/password:ro" "$IMG" > /dev/null; then
  i=0; until [ "$(docker inspect -f '{{.State.Health.Status}}' "$d" 2> /dev/null)" = healthy ] || [ "$i" -ge 120 ]; do i=$((i + 1)); sleep 1; done
  [ "$i" -lt 120 ] || echo "FAIL act_names_its_app: the computer is not healthy: $(docker logs "$d" 2>&1 | tail -3)" | tee -a "$TMP/scenes"
  sleep 5
  for s in names typing mouse one shells; do scene "$d" "$s"; done
else echo "FAIL act_names_its_app: the computer did not start" | tee -a "$TMP/scenes"; fi

# one line per criterion: ok when it passed somewhere and failed nowhere (a broken scene fails the criteria it holds)
crit_of() { case "$1" in fits) echo "screenshot_fits desktop_tool_only_here" ;; lands) echo click_lands ;;
  names) echo act_names_its_app ;; typing) echo typed_text_is_private ;; mouse) echo person_has_the_mouse ;;
  one) echo one_agent_at_a_time ;; shells) echo no_command_windows ;; esac; }
bad=" $(sed -n 's/^FAIL \([a-z_]*\):.*/\1/p' "$TMP/scenes" | while read -r x; do echo "$x $(crit_of "$x")"; done | tr '\n' ' ') "
for t in $TESTS; do
  case "$bad" in *" $t "*) FAILS=$((FAILS + 1)); echo "FAIL $t" ;;
    *) if grep -q "^pass $t " "$TMP/scenes"; then echo "ok   $t"; else FAILS=$((FAILS + 1)); echo "FAIL $t: it did not run"; fi ;; esac
done
[ "$FAILS" = 0 ] && echo ok
