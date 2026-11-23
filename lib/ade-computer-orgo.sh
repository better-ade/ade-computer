# ade-computer-orgo.sh: `ade-computer install --on orgo <computer>` (story PC5; docs/stories/PC5-orgo-install.md says
# what Orgo's documentation gives and what it leaves open). bin/ade-computer sources it only for that command and for
# `list` when an Orgo record exists; otherwise nothing here is loaded and `orgo` is never run. Bash 3.2; no eval.
# What it does: onto an Orgo computer the person already made, it copies the install files of this checkout into a new
# private folder, compares their sha256 there with the files here, starts install.sh detached (Orgo ends a command
# after five minutes at most), asks for its status until it ends, runs `ade version`, and removes the folder. It never
# creates, resizes, starts, stops or deletes an Orgo computer: the one thing it runs is `orgo computers bash`.
# Sign-in is Orgo's own (`orgo login`): this file never reads, prints or stores a key, and starts `orgo` without the
# key and host variables of the environment, so neither is passed on.
# Every script it sends is fixed text plus this run's random hex, base64 and sha256 values. The computer's id or name
# is checked against a tight pattern and reaches `orgo` as one argument; it is in no script.

ORGO_CMD="${ADE_COMPUTER_ORGO:-orgo}"
ORGO_IMAGE_DIR="$here/../image"
ORGO_RUNNER="$here/../lib/ade-computer-orgo-run.sh"
# the files install.sh --tools reads, and those --desktop adds (a computer with no desktop gets both: --all)
ORGO_FILES_TOOLS="install.sh packages.txt versions.env apps.sh"
ORGO_FILES_DESKTOP="start.sh health.sh terminal.sh start-here.sh novnc-proxy.py"
# an id is a UUID as Orgo prints it; a name is Orgo's (80 characters at most) narrowed to what needs no quoting
ORGO_RE_ID='^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
ORGO_RE_NAME='^[A-Za-z0-9][A-Za-z0-9._-]{0,79}$'
ORGO_RE_LINK='^https://www\.orgo\.ai/(computers/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})?$'
ORGO_SITE=https://www.orgo.ai
# orgo_valid <pattern> <value>: one line of printable ASCII that matches (LC_ALL=C: no locale widens a range)
orgo_valid() { printf '%s' "$2" | LC_ALL=C grep -Eq -- "$1" && [ "$(printf '%s' "$2" | wc -l | tr -d ' ')" = 0 ] &&
  [ "$(printf '%s' "$2" | LC_ALL=C tr -d '\040-\176' | wc -c | tr -d ' ')" = 0 ]; }
orgo_computer_ok() { orgo_valid "$ORGO_RE_ID" "$1" || orgo_valid "$ORGO_RE_NAME" "$1"; }
# seconds between status checks, and how long an install may run (digits only; anything else keeps the default)
ORGO_POLL=10; orgo_valid '^[0-9]{1,4}$' "${ADE_COMPUTER_ORGO_POLL:-}" && ORGO_POLL="$ADE_COMPUTER_ORGO_POLL"
ORGO_WAIT=3600; orgo_valid '^[0-9]{1,5}$' "${ADE_COMPUTER_ORGO_WAIT:-}" && ORGO_WAIT="$ADE_COMPUTER_ORGO_WAIT"
ORGO_T=""; ORGO_MADE=0; ORGO_EXIT=1; ORGO_COMPUTER=""; ORGO_TOKEN=""; ORGO_MARK=""

# the local folder of a computer: ~/.config/ade/computers/orgo.<its id or name, lower case> (a dot is in no name of a
# computer on this machine, so the two kinds cannot meet)
orgo_dir() { printf '%s/orgo.%s' "$CONF" "$(printf '%s' "$ORGO_COMPUTER" | LC_ALL=C tr 'A-Z' 'a-z')"; }
orgo_remote() { printf '/tmp/ade-computer-install.%s' "$ORGO_TOKEN"; }
orgo_hex() { od -An -tx1 -N "$1" /dev/urandom | tr -d ' \n'; }
orgo_sha() { if command -v sha256sum > /dev/null 2>&1; then sha256sum < "$1" | cut -c1-64; else shasum -a 256 < "$1" | cut -c1-64; fi; }
# orgo_local <name on the computer>: the file of this checkout that is copied there under that name
orgo_local() { if [ "$1" = run.sh ]; then printf '%s' "$ORGO_RUNNER"; else printf '%s/%s' "$ORGO_IMAGE_DIR" "$1"; fi; }

# orgo_call <stage> <seconds>: sends the script in $ORGO_T/body to the computer, on stdin, and waits for it. The
# script's last line prints this run's mark and its exit status; ORGO_RC is that status, and the call fails when the
# line is missing (the CLI's own exit status cannot tell its failures from the command's). The output is in
# $ORGO_T/out, the CLI's own messages in $ORGO_T/err.
orgo_call() { local stage="$1" t="$2"
  { printf '# ade-computer %s %s\n' "$ORGO_MARK" "$stage"
    printf 'M=%s\nd=/tmp/ade-computer-install.%s\n(\n' "$ORGO_MARK" "$ORGO_TOKEN"
    cat "$ORGO_T/body"
    printf '\n) 2>&1\necho "$M end $?"\n'; } > "$ORGO_T/script"
  ORGO_RC=""
  env -u ORGO_API_KEY -u ORGO_API_BASE_URL -u ORGO_JSON NO_COLOR=1 "$ORGO_CMD" computers bash "$ORGO_COMPUTER" --timeout "$t" \
    < "$ORGO_T/script" > "$ORGO_T/out" 2> "$ORGO_T/err"; ORGO_CLI_RC=$?
  ORGO_RC="$(awk -v m="$ORGO_MARK" 'NF == 3 && $1 == m && $2 == "end" && $3 ~ /^[0-9]+$/ { rc = $3 } END { print rc }' "$ORGO_T/out")"
  [ -n "$ORGO_RC" ]; }
# orgo_val <key>: the value of the line "<mark> <key>=<value>" in the last answer, without control characters
orgo_val() { sed -n "s/^$ORGO_MARK $1=//p" "$ORGO_T/out" | head -n 1 | LC_ALL=C tr -d '[:cntrl:]'; }
# orgo_cli_why: ORGO_WHY for a call that did not reach its end, from the CLI's exit status (2.5.0: 3 not signed in,
# 4 payment, 5 unavailable) and the first line it printed, with anything shaped like a key taken out
orgo_cli_why() { local first
  first="$(grep -v '^[[:space:]]*$' "$ORGO_T/err" 2> /dev/null | head -n 1 | LC_ALL=C tr -d '[:cntrl:]' | sed -E 's/sk_[A-Za-z0-9_-]{4,}/[key removed]/g' | cut -c1-200)"
  case "$ORGO_CLI_RC" in
    3) ORGO_EXIT=3; ORGO_WHY="Orgo's CLI is not signed in here: run 'orgo login', then try again" ;;
    4) ORGO_WHY="Orgo says a payment or more credit is needed${first:+ ($first)}" ;;
    5) ORGO_WHY="Orgo could not be reached${first:+ ($first)}" ;;
    255) ORGO_WHY="the command did not finish on $ORGO_COMPUTER in the time Orgo allows${first:+ ($first)}" ;;
    *) ORGO_WHY="Orgo's CLI could not run a command on $ORGO_COMPUTER${first:+: $first}"; [ -n "$first" ] || ORGO_WHY="$ORGO_WHY (no answer came back)" ;;
  esac; }

# orgo_cleanup: the temporary folder removed from the computer (an install still running from it is stopped first:
# run.sh leads its own process group). Succeeds only when the computer says the folder is gone.
orgo_cleanup() { [ "$ORGO_MADE" = 1 ] || return 0
  cat > "$ORGO_T/body" <<'EOF'
if [ -f "$d/pid" ]; then p="$(head -n 1 "$d/pid")"
  case "$p" in ''|*[!0-9]*) ;; *) if [ "$p" -gt 1 ] && kill -TERM -- "-$p" 2> /dev/null; then sleep 1; fi ;; esac; fi
rm -rf "$d"
[ ! -e "$d" ] && echo "$M removed=1"
EOF
  orgo_call cleanup 60 && [ "$ORGO_RC" = 0 ] && [ "$(orgo_val removed)" = 1 ] && ORGO_MADE=0; }
# orgo_undo <what else is true>: removes the folder; ORGO_CHANGED then says what was and was not changed
orgo_undo() { if orgo_cleanup; then ORGO_CHANGED="$1; the temporary folder was removed from the computer"
  else ORGO_CHANGED="$1; the temporary folder may still be on the computer (Orgo did not confirm its removal): remove it there with: rm -rf $(orgo_remote)"; fi; }

# orgo_logdir: the computer's folder here, each level checked (no link, no file), private
orgo_logdir() { local x; for x in "$HOME/.config" "$HOME/.config/ade" "$CONF" "$(orgo_dir)"; do safe_dir "$x"; done
  chmod 700 "$(orgo_dir)" || die 1 "cannot make $(orgo_dir) private"; }
# orgo_show <path>: a path under the home folder, written with ~ (for a message)
orgo_show() { case "$1" in "$HOME"/*) printf '~/%s' "${1#"$HOME"/}" ;; *) printf '%s' "$1" ;; esac; }
orgo_file() { [ ! -L "$1" ] || die 1 "$1 is a link; remove it"; [ ! -e "$1" ] || [ -f "$1" ] || die 1 "$1 is not a file; remove it"; }

# orgo_once: one whole run. 0: installed. 1: not; ORGO_STAGE, ORGO_WHY and ORGO_CHANGED say where, why and what is left.
orgo_once() { local f files part os ver arch uid sudo desk who deskword n want got from st sent total fails deadline log shown ade marker link rec
  ORGO_TOKEN="$(orgo_hex 16)"; ORGO_MARK="$(orgo_hex 8)"; ORGO_MADE=0; ORGO_EXIT=1
  orgo_valid '^[0-9a-f]{32}$' "$ORGO_TOKEN" && orgo_valid '^[0-9a-f]{16}$' "$ORGO_MARK" || die 1 "cannot make this run's random names"

  # --- connect: what the computer is (asked, because Orgo's documentation does not say) -------------------------
  ORGO_STAGE=connect; ORGO_CHANGED="nothing was changed on the computer"
  command -v "$ORGO_CMD" > /dev/null 2>&1 || { ORGO_EXIT=3
    ORGO_WHY="Orgo's CLI (orgo) is not installed here: install it (https://docs.orgo.ai/guides/cli), run 'orgo login', then try again"; return 1; }
  cat > "$ORGO_T/body" <<'EOF'
os="$(sed -n 's/^ID=//p' /etc/os-release 2> /dev/null | tr -d '"' | head -n 1)"
ver="$(sed -n 's/^VERSION_ID=//p' /etc/os-release 2> /dev/null | tr -d '"' | head -n 1)"
arch="$(dpkg --print-architecture 2> /dev/null || uname -m)"
sudo=0
if [ "$(id -u)" = 0 ]; then sudo=1; elif command -v sudo > /dev/null 2>&1 && sudo -n true 2> /dev/null; then sudo=1; fi
desktop=0
if ls /tmp/.X11-unix/X* > /dev/null 2>&1 || pgrep -x 'Xorg|Xvfb|Xvnc|Xtigervnc|xfce4-session|gnome-shell' > /dev/null 2>&1; then desktop=1; fi
echo "$M os=$os"; echo "$M version=$ver"; echo "$M arch=$arch"; echo "$M uid=$(id -u)"; echo "$M sudo=$sudo"; echo "$M desktop=$desktop"
EOF
  orgo_call connect 60 || { orgo_cli_why; return 1; }
  [ "$ORGO_RC" = 0 ] || { ORGO_WHY="$ORGO_COMPUTER did not answer the first questions (status $ORGO_RC)"; return 1; }
  os="$(orgo_val os)"; ver="$(orgo_val version)"; arch="$(orgo_val arch)"; uid="$(orgo_val uid)"; sudo="$(orgo_val sudo)"; desk="$(orgo_val desktop)"
  orgo_valid '^[A-Za-z0-9._-]{1,32}$' "$os" || os="an unknown system"; orgo_valid '^[A-Za-z0-9._-]{1,32}$' "$ver" || ver=""
  orgo_valid '^[A-Za-z0-9_-]{1,32}$' "$arch" || arch=unknown
  [ "$os" = ubuntu ] && [ "$ver" = 24.04 ] || { ORGO_WHY="$ORGO_COMPUTER runs $os${ver:+ $ver}; ADE installs on Ubuntu 24.04 only"; return 1; }
  case "$arch" in amd64|arm64) ;; *) ORGO_WHY="$ORGO_COMPUTER is $arch; ADE installs on amd64 and arm64 only"; return 1 ;; esac
  [ "$sudo" = 1 ] || { ORGO_WHY="the user on $ORGO_COMPUTER is not root and has no sudo without a password; install.sh needs root"; return 1; }
  who="root"; [ "$uid" = 0 ] || who="not root, with sudo"
  files="$ORGO_FILES_TOOLS"; part=--tools; deskword="with a desktop"
  [ "$desk" = 1 ] || { files="$files $ORGO_FILES_DESKTOP"; part=--all; deskword="no desktop (it is installed too)"; }
  files="$files run.sh"
  say "connect: $ORGO_COMPUTER answers: Ubuntu 24.04, $arch, $who, $deskword"

  # --- copy: a new folder only its owner reads (mkdir fails if it is there already), one file per command --------
  ORGO_STAGE=copy; ORGO_MADE=1
  printf '%s\n' 'umask 077' 'mkdir "$d" && echo "$M made=1"' > "$ORGO_T/body"
  orgo_call mkdir 60 || { orgo_cli_why; orgo_undo "nothing was installed"; return 1; }
  [ "$ORGO_RC" = 0 ] && [ "$(orgo_val made)" = 1 ] || { ORGO_MADE=0
    ORGO_WHY="the folder $(orgo_remote) could not be made on $ORGO_COMPUTER"; ORGO_CHANGED="nothing was changed on the computer"; return 1; }
  n=0
  for f in $files; do
    { printf '%s\n' 'umask 077' "base64 -d > \"\$d/$f\" <<'ADE_COMPUTER_EOF'"
      base64 < "$(orgo_local "$f")" | tr -d '\n' | fold -w 76; printf '\n%s\n' ADE_COMPUTER_EOF; } > "$ORGO_T/body"
    orgo_call "put $f" 120 || { orgo_cli_why; orgo_undo "nothing was installed"; return 1; }
    [ "$ORGO_RC" = 0 ] || { ORGO_WHY="$f could not be written on $ORGO_COMPUTER (status $ORGO_RC)"; orgo_undo "nothing was installed"; return 1; }
    n=$((n + 1))
  done
  say "copy: $n files of this checkout to $(orgo_remote) on $ORGO_COMPUTER (a new folder only its owner reads)"

  # --- check: the sha256 of each file there against the file here, before anything runs ---------------------------
  ORGO_STAGE=check
  printf 'cd "$d" && sha256sum -- %s && echo "$M checked=1"\n' "$files" > "$ORGO_T/body"
  orgo_call check 60 || { orgo_cli_why; orgo_undo "nothing was installed"; return 1; }
  [ "$ORGO_RC" = 0 ] && [ "$(orgo_val checked)" = 1 ] || { ORGO_WHY="the files could not be read back on $ORGO_COMPUTER (status $ORGO_RC)"; orgo_undo "nothing was installed"; return 1; }
  cp "$ORGO_T/out" "$ORGO_T/sums"
  for f in $files; do
    want="$(orgo_sha "$(orgo_local "$f")")"; got="$(awk -v f="$f" 'NF == 2 && $2 == f && length($1) == 64 { print $1; exit }' "$ORGO_T/sums")"
    orgo_valid '^[0-9a-f]{64}$' "$want" || die 1 "cannot compute the sha256 of $(orgo_local "$f")"
    [ "$got" = "$want" ] || { ORGO_WHY="the sha256 of $f on $ORGO_COMPUTER is not that of this checkout's file: what arrived is not what was sent"
      orgo_undo "nothing was run and nothing was installed"; return 1; }
  done
  say "check: the sha256 of each of the $n files there is that of this checkout's file"

  # --- install: started detached (Orgo ends a command after five minutes at most), then asked about ----------------
  ORGO_STAGE=install
  orgo_logdir; log="$(orgo_dir)/install.log"; orgo_file "$log"
  ( umask 077; : > "$log" ) && chmod 600 "$log" || die 1 "cannot write $log"
  shown="$(orgo_show "$log")"
  printf '%s\n' "part=$part" 'cd "$d" || exit 1' 'nohup setsid bash "$d/run.sh" "$part" > "$d/install.log" 2>&1 < /dev/null &' 'echo "$M started=1"' > "$ORGO_T/body"
  orgo_call start 60 || { orgo_cli_why; orgo_undo "install.sh may have started: what it installed stays (it is safe to run again)"; return 1; }
  [ "$ORGO_RC" = 0 ] && [ "$(orgo_val started)" = 1 ] || { ORGO_WHY="install.sh could not be started on $ORGO_COMPUTER (status $ORGO_RC)"; orgo_undo "nothing was installed"; return 1; }
  say "install: install.sh $part is running on $ORGO_COMPUTER, for several minutes (its output: $shown)"
  from=0; fails=0; st=running; deadline=$(( $(date +%s) + ORGO_WAIT ))
  while :; do
    { printf 'from=%s\n' "$from"; cat <<'EOF'
log="$d/install.log"
[ -d "$d" ] || { echo "$M gone=1"; exit 0; }
st=running; [ ! -f "$d/status" ] || st="$(head -n 1 "$d/status")"
n="$(wc -l < "$log" 2> /dev/null | tr -d ' ')"; [ -n "$n" ] || n=0
to=$((from + 500)); [ "$to" -le "$n" ] || to="$n"; [ "$to" -ge "$from" ] || to="$from"
[ "$to" -le "$from" ] || sed -n "$((from + 1)),${to}p" "$log"
echo "$M lines=$to"; echo "$M total=$n"; echo "$M status=$st"
EOF
    } > "$ORGO_T/body"
    total=0
    if orgo_call poll 60 && [ "$ORGO_RC" = 0 ]; then
      [ "$(orgo_val gone)" != 1 ] || { ORGO_MADE=0; ORGO_WHY="the temporary folder disappeared from $ORGO_COMPUTER while install.sh ran (its output so far: $shown)"
        ORGO_CHANGED="what install.sh installed before that stays (it is safe to run again)"; return 1; }
      sent="$(orgo_val lines)"; total="$(orgo_val total)"; st="$(orgo_val status)"
      if orgo_valid '^[0-9]{1,9}$' "$sent" && orgo_valid '^[0-9]{1,9}$' "$total" && orgo_valid '^(running|[0-9]{1,3})$' "$st" && [ "$sent" -ge "$from" ]; then
        fails=0
        # the install's own lines: everything before the first line that carries the mark
        awk -v m="$ORGO_MARK" '$1 == m { exit } { print }' "$ORGO_T/out" >> "$log"
        from="$sent"
        [ "$st" = running ] || [ "$from" -lt "$total" ] || break
      else fails=$((fails + 1)); st=running; total=0; fi
    else fails=$((fails + 1)); [ -n "$ORGO_RC" ] || orgo_cli_why; fi
    [ "$fails" -lt 3 ] || { [ -z "$ORGO_RC" ] || ORGO_WHY="$ORGO_COMPUTER stopped answering about the install"
      ORGO_WHY="$ORGO_WHY (its output so far: $shown)"; orgo_undo "what install.sh installed so far stays (it is safe to run again); the install was stopped"; return 1; }
    [ "$(date +%s)" -lt "$deadline" ] || { ORGO_WHY="install.sh is still running on $ORGO_COMPUTER after $((ORGO_WAIT / 60)) minutes (its output so far: $shown)"
      orgo_undo "what install.sh installed so far stays (it is safe to run again); the install was stopped"; return 1; }
    [ "$from" -lt "$total" ] || sleep "$ORGO_POLL"
  done
  [ "$st" = 0 ] || { ORGO_WHY="install.sh ended with status $st on $ORGO_COMPUTER (its output: $shown)"
    orgo_undo "what install.sh installed before that stays (it is safe to run again)"; return 1; }

  # --- verify: the marker and `ade version` on the computer ---------------------------------------------------------
  ORGO_STAGE=verify
  cat > "$ORGO_T/body" <<'EOF'
echo "$M marker=$(head -n 1 /etc/ade-computer 2> /dev/null)"
v="$(/usr/local/bin/ade version 2> /dev/null)"; echo "$M aderc=$?"
echo "$M ade=$(printf '%s\n' "$v" | head -n 1)"
EOF
  orgo_call verify 60 || { orgo_cli_why; orgo_undo "install.sh finished: what it installed stays"; return 1; }
  marker="$(orgo_val marker)"; ade="$(orgo_val ade | LC_ALL=C tr -cd '\040-\176' | cut -c1-80)"
  [ "$ORGO_RC" = 0 ] && [ "$(orgo_val aderc)" = 0 ] && [ -n "$ade" ] || { ORGO_WHY="install.sh finished, but 'ade version' does not answer on $ORGO_COMPUTER (its output: $shown)"
    orgo_undo "what install.sh installed stays"; return 1; }
  orgo_valid '^[0-9A-Za-z.-]{1,20}$' "$marker" && [ "$marker" = "$VERSION" ] || { ORGO_WHY="install.sh finished, but /etc/ade-computer on $ORGO_COMPUTER does not say $VERSION (its output: $shown)"
    orgo_undo "what install.sh installed stays"; return 1; }
  say "verify: ade version on $ORGO_COMPUTER says: $ade (ADE Computer $marker)"

  # --- done: the folder removed, the record written (no secret is in it), where to go next ------------------------
  if orgo_cleanup; then say "ADE is installed on $ORGO_COMPUTER; the temporary folder is removed from it"
  else say "ADE is installed on $ORGO_COMPUTER"
    say "the temporary folder may still be on it (Orgo did not confirm its removal): remove it there with: rm -rf $(orgo_remote)" >&2; fi
  link="$ORGO_SITE/"; ! orgo_valid "$ORGO_RE_ID" "$ORGO_COMPUTER" || link="$ORGO_SITE/computers/$ORGO_COMPUTER"
  rec="$(orgo_dir)/orgo"; orgo_file "$rec"; orgo_file "$rec.new"
  ( umask 077; printf 'driver=orgo\ncomputer=%s\nlink=%s\nversion=%s\ninstalled=%s\n' "$ORGO_COMPUTER" "$link" "$marker" "$(date +%s)" > "$rec.new" ) &&
    chmod 600 "$rec.new" && mv "$rec.new" "$rec" || die 1 "cannot write $rec"
  if [ "$link" = "$ORGO_SITE/" ]; then say "next: open $link and the computer $ORGO_COMPUTER there, open a terminal, type: ade"
    say "(give the computer's id instead of its name and this prints the link to its own page)"
  else say "next: open $link, open a terminal, type: ade"; fi
  say "Orgo bills this computer by the hour while it runs; ade-computer does not stop it"
  return 0; }

# orgo_by_hand: the same by hand, over plain SSH with the person's own key (Orgo's SSH guide); it calls nothing
orgo_by_hand() { local f list=""
  for f in $ORGO_FILES_TOOLS; do list="$list $(printf '%q' "$(cd "$ORGO_IMAGE_DIR" && pwd)/$f")"; done
  say "by hand, over SSH with your own key (https://docs.orgo.ai/guides/ssh):"
  echo "  1. In Orgo, open the computer's menu, choose SSH, paste your public key and enable it. It shows a command"
  echo "     of the form  ssh -p <port> root@<host>  : use that port and that host below."
  echo "  2. Make a private folder there:"
  echo "       ssh -p <port> root@<host> 'umask 077; mkdir /root/ade-install'"
  echo "  3. Copy the install files of this checkout:"
  echo "       scp -P <port>$list root@<host>:/root/ade-install/"
  echo "  4. Check them there; each line must be exactly one of the lines below:"
  echo "       ssh -p <port> root@<host> 'cd /root/ade-install && sha256sum $ORGO_FILES_TOOLS'"
  for f in $ORGO_FILES_TOOLS; do echo "         $(orgo_sha "$ORGO_IMAGE_DIR/$f")  $f"; done
  echo "  5. Install (several minutes; safe to run again), remove the folder, and ask ade for its version:"
  echo "       ssh -p <port> root@<host> 'bash /root/ade-install/install.sh --tools && rm -rf /root/ade-install && ade version'"
  echo "  6. Open the computer in Orgo, open a terminal, type: ade"
  echo "  (Ubuntu 24.04 only. A computer with no desktop: copy every file of image/ and run install.sh --all.)"; }

# orgo_report: a failure: one plain line, what was and was not changed, the choices
orgo_report() { local again="$PROG install --on orgo $ORGO_COMPUTER"
  { echo "$PROG: the install on Orgo stopped at $ORGO_STAGE: $ORGO_WHY"
    echo "$PROG: $ORGO_CHANGED"
    if has_tty; then printf '  %s\n' '1  try again' '2  show the commands to run by hand' '3  stop here'
    else printf '  %-34s %s\n' 'try again:' "$again" 'show the commands to run by hand:' "$again --by-hand" 'stop here:' 'nothing more to do'; fi; } >&2; }
orgo_interrupt() { trap - INT TERM
  echo "$PROG: interrupted" >&2
  if [ "$ORGO_MADE" = 1 ]; then orgo_undo "what install.sh installed so far, if it had started, stays"; echo "$PROG: $ORGO_CHANGED" >&2; fi
  exit 130; }

# orgo_install <computer> <by hand: 0|1>
orgo_install() { local a f
  orgo_computer_ok "$1" || die 2 "an Orgo computer is its id (a UUID, lower case) or its name: 1 to 80 of letters, digits, . _ and -, starting with a letter or digit ('$(clean "$1" | cut -c1-90)' is not; for another name use its id)"
  ORGO_COMPUTER="$1"
  for f in $ORGO_FILES_TOOLS $ORGO_FILES_DESKTOP run.sh; do [ -f "$(orgo_local "$f")" ] && [ -r "$(orgo_local "$f")" ] || die 1 "this checkout has no $(orgo_local "$f")"; done
  if [ "$2" = 1 ]; then orgo_by_hand; return 0; fi
  ORGO_T="$(mktemp -d "${TMPDIR:-/tmp}/ade-computer-orgo.XXXXXX")" || die 1 "cannot make a temporary folder here"
  trap 'rm -rf "$ORGO_T"' EXIT; trap orgo_interrupt INT TERM
  while :; do
    if orgo_once; then return 0; fi
    orgo_report
    has_tty || exit "$ORGO_EXIT"
    printf '%s ' 'Type 1 to try again, 2 for the commands, 3 to stop:' > /dev/tty; a=""; IFS= read -r a < /dev/tty || exit "$ORGO_EXIT"
    case "$a" in 1) ;; 2) orgo_by_hand; exit "$ORGO_EXIT" ;; *) exit "$ORGO_EXIT" ;; esac
  done; }

# --- list: the computers installed through this command, from their local records; `orgo` is not called -----------
# orgo_rec_ok <file>: exactly the five lines this file writes, each of its form
orgo_rec_ok() { local line k v i=0
  [ "$(wc -l < "$1" | tr -d ' ')" = 5 ] || return 1
  while IFS= read -r line; do i=$((i + 1)); k="${line%%=*}"; v="${line#*=}"
    case "$i:$k" in
      1:driver) [ "$v" = orgo ] ;; 2:computer) orgo_computer_ok "$v" ;; 3:link) orgo_valid "$ORGO_RE_LINK" "$v" ;;
      4:version) orgo_valid '^[0-9A-Za-z.-]{1,20}$' "$v" ;; 5:installed) orgo_valid '^[0-9]{1,12}$' "$v" ;; *) false ;;
    esac || return 1
  done < "$1"; }
orgo_rec() { sed -n "s/^$2=//p" "$1" | head -n 1; }
orgo_age() { local s=$(( $(date +%s) - $1 ))
  if [ "$s" -lt 0 ]; then echo -; elif [ "$s" -lt 3600 ]; then echo "$((s / 60)) minutes"
  elif [ "$s" -lt 172800 ]; then echo "$((s / 3600)) hours"; else echo "$((s / 86400)) days"; fi; }
# orgo_list_rows: one row each (STATE says orgo: whether it runs is Orgo's to say); 1 when a record was not listed
orgo_list_rows() { local f c bad=0
  for f in "$CONF"/orgo.*/orgo; do [ -f "$f" ] || continue
    if [ -L "$f" ] || [ -L "${f%/orgo}" ] || ! orgo_rec_ok "$f"; then
      echo "$PROG: $(clean "$f") is not a record this launcher wrote; it is not listed" >&2; bad=1; continue; fi
    c="$(orgo_rec "$f" computer)"; ORGO_COMPUTER="$c"
    [ "$(orgo_dir)/orgo" = "$f" ] || { echo "$PROG: $(clean "$f") is the record of another computer ($c); it is not listed" >&2; bad=1; continue; }
    printf '%-20s %-9s %-24s %-14s %-24s %s\n' "$c" orgo "$(orgo_rec "$f" link)" - - "$(orgo_age "$(orgo_rec "$f" installed)")"
  done; return "$bad"; }
