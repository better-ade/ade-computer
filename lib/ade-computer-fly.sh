# ade-computer-fly.sh: the Fly.io driver of bin/ade-computer (story PC4; design: docs/notes/PC4-fly-driver.md).
# bin/ade-computer sources it only for a computer on Fly (`up <name> --on fly`, or a name whose local record says
# fly); without one, nothing here is loaded and `fly` is never run. Bash 3.2; no eval.
# What it does: one Fly app per computer (ade-computer-<name>-<6 hex>) in ADE_COMPUTER_FLY_ORG, one Machine and one
# volume (ade_home at /home/ade) in ADE_COMPUTER_FLY_REGION, the released image ghcr.io/better-ade/computer:<VERSION>
# that Fly downloads (or --image; or, with --build, the image Fly's builder builds from image/), no public address,
# the desktop through `fly proxy` on 127.0.0.1 only. The owner signs in to Fly.io themselves; this driver never reads,
# prints or stores a token. Every name, region, size and id is checked against a tight pattern before `fly` sees it,
# and reaches it as --flag=value or after --, never as an option of its own.

FLY_CMD="${ADE_COMPUTER_FLY:-}"
if [ -z "$FLY_CMD" ]; then if command -v fly > /dev/null 2>&1; then FLY_CMD=fly; else FLY_CMD=flyctl; fi; fi
FLY_PRICES="$here/../lib/fly-prices.txt"
FLY_IMAGE_DIR="$here/../image"
FLY_VOLUME=ade_home
FLY_SECRET=ADE_COMPUTER_PW_B64
FLY_PW=/run/ade-computer/password
FLY_TUNNEL_FIRST=6180; FLY_TUNNEL_LAST=6279
FLY_POLL=5; [ "${ADE_COMPUTER_TEST:-}" = 1 ] && FLY_POLL=0
# how long up waits for a stop (or a listing) it runs in the background: 300 s; a test may set it (tests only)
FLY_BG_LIMIT=300
[ "${ADE_COMPUTER_TEST:-}" != 1 ] || ! printf '%s' "${ADE_COMPUTER_TEST_STOP_LIMIT:-}" | grep -Eqx '[1-9][0-9]{0,3}' || FLY_BG_LIMIT="$ADE_COMPUTER_TEST_STOP_LIMIT"
FLY_TUNNEL=""

# the patterns (LC_ALL=C: no locale widens a range; one line only: no line break or other control character passes)
FLY_RE_NAME='^[a-z0-9]([a-z0-9-]{0,29}[a-z0-9])?$'
FLY_RE_ORG='^[a-z0-9][a-z0-9-]{0,62}$'
FLY_RE_REGION='^[a-z]{3}$'
FLY_RE_APP='^ade-computer-[a-z0-9]([a-z0-9-]{0,29}[a-z0-9])?-[0-9a-f]{6}$'
FLY_RE_MACHINE='^[0-9a-f]{8,20}$'
FLY_RE_VOLUME='^vol_[a-z0-9]{4,40}$'
# an image on Fly: one in Fly's registry, or the released image on ghcr.io by version or digest (PC26), nothing else
FLY_RE_IMAGE='^(registry\.fly\.io/[a-z0-9][a-z0-9._/:@-]{0,237}|ghcr\.io/better-ade/computer(:[0-9]+\.[0-9]+\.[0-9]+|@sha256:[0-9a-f]{64}))$'
# the Fly account (what fly auth whoami prints: the email address it is signed in as): never given to fly; recorded
# by up (after a second read that must agree), named in rm's messages; no space, quote, = or control character, so it
# is one key=value line
FLY_RE_ACCOUNT='^[A-Za-z0-9][A-Za-z0-9._%+-]{0,63}@[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$'
fly_valid() { printf '%s' "$2" | LC_ALL=C grep -Eq -- "$1" && [ "$(printf '%s' "$2" | wc -l | tr -d ' ')" = 0 ] &&
  [ "$(printf '%s' "$2" | LC_ALL=C tr -d '\040-\176' | wc -c | tr -d ' ')" = 0 ]; }
fly_name_ok() { fly_valid "$FLY_RE_NAME" "$1" && case "$1" in *--*) false ;; *) true ;; esac; }

# --- the local record: ~/.config/ade/computers/<name>/fly (folder 0700, file 0600), key=value lines ---------------
fly_rec() { printf '%s/fly' "$(pwdir "$1")"; }
# fly_key_re <key>: the pattern a record's value must match (an unknown key matches nothing)
fly_key_re() { case "$1" in
    app) echo "$FLY_RE_APP" ;; org) echo "$FLY_RE_ORG" ;; region) echo "$FLY_RE_REGION" ;; machine) echo "$FLY_RE_MACHINE" ;;
    volume) echo "$FLY_RE_VOLUME" ;; made) echo '^[a-z,]{0,40}$' ;; cpus) echo '^[0-9]{1,2}$' ;; memory) echo '^[0-9]{3,6}$' ;;
    image|upgrading) echo "$FLY_RE_IMAGE" ;;
    kind) echo '^(shared|performance)$' ;; home) echo '^[0-9]{1,3}$' ;; driver) echo '^fly$' ;; account) echo "$FLY_RE_ACCOUNT" ;;
    *) return 1 ;; esac; }
# fly_check <name>: every line of the record is a known key with a value of its pattern, or the launcher stops here
# (a changed record cannot hand fly an option); every command on a Fly computer checks it first
fly_check() { local f k v re line seen=" " out; f="$(fly_rec "$1")"
  out="it is left as it is (remove what it names in Fly's dashboard, then the folder $(pwdir "$1"))"
  [ -f "$f" ] && [ ! -L "$f" ] && [ ! -L "$(pwdir "$1")" ] || die 1 "$f is not a plain file; $out"
  fly_name_ok "$1" || die 1 "$f: '$1' is not a Fly computer's name; $out"
  while IFS= read -r line || [ -n "$line" ]; do
    k="${line%%=*}"; v="${line#*=}"
    case "$line" in *=*) ;; *) die 1 "$f has a line that is not key=value; $out" ;; esac
    case "$seen" in *" $k "*) die 1 "$f has $k twice; $out" ;; esac; seen="$seen$k "
    [ "$k" != app ] || fly_valid "^ade-computer-$1-[0-9a-f]{6}\$" "$v" || die 1 "$f names the app '$v', which is not $1's (ade-computer-$1-<6 hex>); $out"
    [ -z "$v" ] && [ "$k" = made ] && continue
    re="$(fly_key_re "$k")" && fly_valid "$re" "$v" || die 1 "$f has a $k that is not one; $out"
  done < "$f"
  [ -n "$(fly_get "$1" app)" ] || die 1 "$f names no app; it is left as it is (if Fly's dashboard shows an app ade-computer-$1-<6 hex>, delete it there, then remove the folder $(pwdir "$1"))"; }
# fly_get <name> <key>: its value, if it matches its pattern (fly_check has stopped on any other)
fly_get() { local v re; v="$(sed -n "s/^$2=//p" "$(fly_rec "$1")" 2> /dev/null | head -1)"
  [ -n "$v" ] && re="$(fly_key_re "$2")" && fly_valid "$re" "$v" && printf '%s' "$v"; return 0; }
# fly_unwritable <file>: a write of the record failed. Once up has made something at Fly it names the app and what may
# cost money, and says rm only while there is a record rm can read (rm --forget in another terminal may have removed it)
fly_unwritable() { local how; [ "$FLY_STEP" = volume ] || die 1 "cannot write $1"
  if [ "$(fly_get "$FLY_UP_NAME" app)" = "$FLY_APP" ]; then how="ade-computer rm $FLY_UP_NAME removes them, or delete the app in Fly's dashboard (fly.io/dashboard)"
  else how="the record is gone, so delete the app in Fly's dashboard (fly.io/dashboard)"; fi
  die 1 "cannot write $1. The app $FLY_APP is at Fly.io and its volume costs money while it exists: $how"; }
# fly_first <name> <key=value>...: a new computer's first record, whole or not at all: one file, then moved into place
fly_first() { local f; f="$(fly_rec "$1")"; shift
  ( umask 077; printf '%s\n' "$@" > "$f.new" ) && [ "$(cat "$f.new")" = "$(printf '%s\n' "$@")" ] && mv -f "$f.new" "$f" && chmod 600 "$f" ||
    die 1 "cannot write $f; nothing was made at Fly.io"; }
fly_set() { local f="$(fly_rec "$1")"
  ( umask 077; { grep -v "^$2=" "$f" 2> /dev/null; printf '%s=%s\n' "$2" "$3"; } > "$f.new" ) && mv -f "$f.new" "$f" && chmod 600 "$f" ||
    fly_unwritable "$f"; }
# fly_drop <name> <key>: the record no longer has it
fly_drop() { local f; f="$(fly_rec "$1")"
  ( umask 077; { grep -v "^$2=" "$f"; [ $? -le 1 ]; } > "$f.new" ) && mv -f "$f.new" "$f" && chmod 600 "$f" || die 1 "cannot write $f"; }
# fly_unfinished <name>: what every command says of a computer whose upgrade did not finish. rm is never named: its
# home volume is what the upgrade kept
fly_unfinished() { echo "an upgrade of $1 did not finish; its home volume is kept: ade-computer upgrade $1 finishes it"; }
fly_made() { case ",$(fly_get "$1" made)," in *",$2,"*) return 0 ;; esac; return 1; }
fly_mark() { local m; m="$(fly_get "$1" made)"; fly_made "$1" "$2" || fly_set "$1" made "${m:+$m,}$2"; }
# fly_unmark <name> <machine|volume>: it is gone at Fly: its id leaves the record and made no longer names it
fly_unmark() { local f m; f="$(fly_rec "$1")"; m=",$(fly_get "$1" made),"; m="${m//,$2,/,}"; m="${m#,}"; m="${m%,}"
  ( umask 077; { grep -v -e "^$2=" -e '^made=' "$f"; printf 'made=%s\n' "$m"; } > "$f.new" ) && mv -f "$f.new" "$f" && chmod 600 "$f" ||
    fly_unwritable "$f"; }

# --- ready: installed and signed in (one line each, exit 3) ------------------------------------------------------
# FLY_WHO: what fly auth whoami prints, the account fly is signed in as (flyctl prints its email address on a line of
# its own); nothing printed counts as not signed in. It is never printed unless it is an account (fly_who_shown).
FLY_WHO=""
fly_ready() {
  command -v "$FLY_CMD" > /dev/null 2>&1 || die 3 "fly (flyctl) is not installed; install it (https://fly.io/docs/flyctl/install/), run fly auth login, then try again"
  FLY_WHO="$("$FLY_CMD" auth whoami < /dev/null 2> /dev/null)" || die 3 "you are not signed in to Fly.io (fly auth whoami fails); run fly auth login yourself, then try again"
  [ -n "$FLY_WHO" ] || die 3 "you are not signed in to Fly.io (fly auth whoami names no account); run fly auth login yourself, then try again"
}
fly_shown() { if fly_valid "$FLY_RE_ACCOUNT" "$1"; then printf '%s' "$1"; else printf 'an account fly auth whoami does not give as an email address'; fi; }
fly_who_shown() { fly_shown "$FLY_WHO"; }
# fly_who_again <name>: after up's yes (or --yes), before anything is recorded or made, fly auth whoami is read again;
# another account (another fly auth login while up waited, in another terminal), a failure or nothing printed stops up
# (exit 3), and its EXIT trap gives the name back: the app is made only in the account up showed and records
fly_who_again() { local now
  now="$("$FLY_CMD" auth whoami < /dev/null 2> /dev/null)" ||
    die 3 "you are no longer signed in to Fly.io (fly auth whoami fails now); nothing created: run fly auth login yourself, then up $1 again"
  [ -n "$now" ] || die 3 "fly auth whoami names no account now; nothing created: run fly auth login yourself, then up $1 again"
  [ "$now" = "$FLY_WHO" ] || die 3 "the Fly account signed in changed while up ran (it was $(fly_who_shown), it is now $(fly_shown "$now")); nothing created: sign in to the account that is to make $1 (fly auth login), then up $1 again"; }

# --- prices: lib/fly-prices.txt, never fetched -------------------------------------------------------------------
fly_price_field() { awk -v k="$1" -v n="$2" '$1 == k && $2 == n { print $3; exit }' "$FLY_PRICES"; }
# fly_monthly <kind> <cpus> <memory MB> <region>: USD per 30 days running, as the page's calculator makes it
fly_monthly() { local m; m="$(fly_price_field markup "$4")"
  awk -v kind="$1" -v c="$2" -v mb="$3" -v mk="${m:-1}" \
      -v sv="$(fly_price_field rate shared_vcpu_second)" -v pv="$(fly_price_field rate performance_vcpu_second)" \
      -v si="$(fly_price_field rate shared_ram_included_gb_per_vcpu)" -v pi="$(fly_price_field rate performance_ram_included_gb_per_vcpu)" \
      -v r="$(fly_price_field rate ram_gb_second)" 'BEGIN {
    v = (kind == "shared") ? sv : pv; inc = (kind == "shared") ? si : pi
    x = mb / 1024 - c * inc; if (x < 0) x = 0
    printf "%.2f", (c * v + x * r) * 2592000 * mk }'; }
fly_vol_monthly() { awk -v g="$1" -v p="$(fly_price_field rate volume_gb_month)" 'BEGIN { printf "%.2f", g * p }'; }
fly_price_lines() { local d p; d="$(awk '$1 == "date" { print $2; exit }' "$FLY_PRICES")"; p="$(awk '$1 == "page" { print $2; exit }' "$FLY_PRICES")"
  echo "  Fly's prices, from its pricing page on $d ($p):"
  sed -n 's/^text /    /p' "$FLY_PRICES"
  [ -n "$(fly_price_field markup "$1")" ] || echo "    the region $1 is not in the page's table on that day: the price above is iad's, and $1 may cost more"
  echo "  check Fly's pricing page for today's price: $p"; }

# --- the Machine's own start: hands the password file and the home to ade, forwards noVNC to the private network --
# (run by bash -c in the Machine; $1 is FLY_BRIDGE, $2 FLY_HEALTH, $3 and $4 the first and last port `open` may use on
# 127.0.0.1. Fly may run it as root or as the image's USER ade.) noVNC takes a WebSocket only from an Origin it is
# given (ADE_COMPUTER_ORIGINS): here those of the tunnel's ports, http://127.0.0.1:<port> and http://localhost:<port>.
# The secret is dropped from this shell's environment before anything is started from it (Fly documents the file
# only; if it is also in the environment Fly gives the Machine's first process, that stays readable by root there).
FLY_START='set -u
unset ADE_COMPUTER_PW_B64
P=/run/ade-computer/password; S=""; R=""
if [ "$(id -u)" = 0 ]; then R="setpriv --reuid=1000 --regid=1000 --init-groups"; else S="sudo -n"; fi
$S chown 1000:1000 /home/ade "$P" && $S chmod 0400 "$P" || { echo "ade-computer: cannot give the password file and the home to ade" >&2; exit 2; }
printf "%s\n" "$2" | $S tee /usr/local/bin/ade-computer-fly-health > /dev/null && $S chmod 0755 /usr/local/bin/ade-computer-fly-health || exit 2
[ -e /home/ade/.bashrc ] || $R cp -Rn /etc/skel/. /home/ade/
o=""; p="$3"; while [ "$p" -le "$4" ]; do o="$o http://127.0.0.1:$p http://localhost:$p"; p=$((p + 1)); done
export ADE_COMPUTER_ORIGINS="${o# }"
( while :; do $R python3 -c "$1"; sleep 2; done ) > /tmp/ade-computer-6pn.log 2>&1 &
exec $R /usr/local/bin/ade-computer-start'
# the health on Fly: the image's own, and the private-network forwarder answering
FLY_HEALTH='#!/bin/bash
out="$(/usr/local/bin/ade-computer-health)" || { echo "$out"; exit 1; }
python3 -c "import socket; socket.create_connection((\"fly-local-6pn\", 6080), 3).close()" 2> /dev/null ||
  { echo "unhealthy: the private-network forwarder (fly-local-6pn:6080) does not answer"; exit 1; }
echo healthy'
# noVNC listens on IPv4 only; fly proxy arrives on the Machine's private (6PN) address: fly-local-6pn:6080 -> 127.0.0.1:6080
FLY_BRIDGE='import socket, threading
slots = threading.BoundedSemaphore(32)
a = socket.getaddrinfo("fly-local-6pn", 6080, socket.AF_INET6, socket.SOCK_STREAM)[0][4]
s = socket.socket(socket.AF_INET6); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(a); s.listen(16)
def pipe(x, y):
    try:
        while True:
            d = x.recv(65536)
            if not d: break
            y.sendall(d)
    except OSError: pass
    for z in (x, y):
        try: z.shutdown(socket.SHUT_RDWR)
        except OSError: pass
def serve(c):
    try:
        try: u = socket.create_connection(("127.0.0.1", 6080))
        except OSError: c.close(); return
        t = threading.Thread(target=pipe, args=(c, u), daemon=True); t.start(); pipe(u, c); t.join()
    finally: slots.release()
while True:
    c, _ = s.accept()
    if not slots.acquire(blocking=False): c.close(); continue
    threading.Thread(target=serve, args=(c,), daemon=True).start()'

# --- questions: only a person at the terminal answers; no setting stands in for them ------------------------------
fly_has_tty() { { : < /dev/tty; } 2> /dev/null; }
fly_ask() { local a; printf '%s ' "$1" > /dev/tty; IFS= read -r a < /dev/tty || return 1; [ "$a" = yes ]; }

# --- fly's words ------------------------------------------------------------------------------------------------
# fly_words: standard input line by line without control characters (the launcher's clean). It reads to the end even
# when interrupted: fly may still have something to say
fly_words() { local l; trap '' INT TERM HUP; while IFS= read -r l || [ -n "$l" ]; do clean "$l"; echo; done; }
# fly_run <arguments>: fly, with what it prints on standard error passed through fly_words; its own exit status
fly_run() { { "$FLY_CMD" "$@" 2>&1 >&3 3>&- | fly_words >&2 3>&-; return "${PIPESTATUS[0]}"; } 3>&1; }

# --- state ------------------------------------------------------------------------------------------------------
# fly_entries <json> <ERE of an id>: a list as fly's --json prints one ([...], or null for none), one line an entry: its
# own id and state (- when it has none), never those of something inside it. 1 when the list is not whole or an entry
# has no such id: an empty or cut answer, an error page or an error in the list is no answer, not an empty list
fly_entries() { local out
  out="$(printf '%s\n' "$1" | LC_ALL=C grep -Eo '"([^"\\]|\\.)*"|[][{}:,]|[^][{}:,"[:space:]]+' | LC_ALL=C awk '
    function word(s) { gsub(/"/, "", s); return s ~ /^[a-z0-9_]+$/ ? s : "-" }
    NR == 1 { if ($0 == "null") { over = 1; next } if ($0 != "[") bad = 1 }
    over { bad = 1 }
    $0 == "{" || $0 == "[" { d++; if (d == 2) { if ($0 != "{") bad = 1; id = st = "-"; key = ""; val = 0 } next }
    $0 == "}" || $0 == "]" { if (d == 2) out = out id " " st "\n"; d--; if (d == 0) over = 1; next }
    d == 1 && $0 != "," { bad = 1 }
    d != 2 { next }
    $0 == ":" { val = 1; next }
    $0 == "," { val = 0; next }
    !val { key = $0; next }
    key == "\"id\"" { id = word($0) }
    key == "\"state\"" { st = word($0) }
    END { if (bad || !over) exit 1; printf "%s", out }')" || return 1
  [ -n "$out" ] || return 0
  [ "$(printf '%s\n' "$out" | cut -d ' ' -f 1 | LC_ALL=C grep -Evc -- "$2")" = 0 ] && printf '%s\n' "$out"; }
# fly_machines <app>: its Machines, one "<id> <state>" a line; 1 when fly cannot list them (not the same as none)
fly_machines() { local json; json="$("$FLY_CMD" machine list --app="$1" --json < /dev/null 2> /dev/null)" && fly_entries "$json" "$FLY_RE_MACHINE"; }
# fly_machine_ids <app>, fly_volume_ids <app>: the ids alone, one a line; 1 when fly cannot list them
fly_machine_ids() { local l; l="$(fly_machines "$1")" || return 1; [ -z "$l" ] || printf '%s\n' "$l" | cut -d ' ' -f 1; }
fly_volume_ids() { local json l; json="$("$FLY_CMD" volumes list --app="$1" --json < /dev/null 2> /dev/null)" && l="$(fly_entries "$json" "$FLY_RE_VOLUME")" || return 1
  [ -z "$l" ] || printf '%s\n' "$l" | cut -d ' ' -f 1 | sort -u; }
# fly_gone <app>: Fly itself says it cannot find <app>, to the account this run started with (0). It proves that the app
# is gone only right after that account listed the app's Machines: by itself it may be another account's app
fly_gone() { local st now; ! st="$("$FLY_CMD" status --app="$1" < /dev/null 2>&1)" || return 1
  printf '%s\n' "$st" | grep -i 'could not find app' | grep -qF -- "\"$1\"" || return 1
  now="$("$FLY_CMD" auth whoami < /dev/null 2> /dev/null)" && [ "$now" = "$FLY_WHO" ]; }
# fly_state <name> [<id>]: started|stopped|... as Fly says of the record's Machine, or of <id> (gone when Fly's list,
# whole, does not have <id>: a destroyed Machine may stay listed beside the new one, so the first one is not taken);
# half-made when Fly answers and lists no Machine for a computer whose record has none (a Machine the record missed is
# asked for, not trusted away); unknown when fly cannot say, or lists a Machine that does not name this computer
fly_state() { local app s l; app="$(fly_get "$1" app)"
  l="$(fly_machines "$app")" || { echo unknown; return; }
  s="$(printf '%s\n' "$l" | awk -v want="${2:-$(fly_get "$1" machine)}" -v asked="${2:-}" '
    first == "" { first = $2 }
    $1 != "" && $1 == want { mine = $2; exit }
    END { if (mine != "") print mine; else if (asked != "") print "gone"; else print first }')"
  if [ -n "$l" ] && ! fly_made "$1" machine; then
    fly_owned "$1" "$app" "$(printf '%s\n' "$l" | cut -d ' ' -f 1)" || { echo unknown; return; }
  elif [ -z "$l" ] && [ -z "${2:-}" ] && ! fly_made "$1" machine; then echo half-made; return; fi
  case "$s" in ""|-) echo unknown ;; *) echo "$s" ;; esac; }
# fly_owned <name> <app> <ids>: every Machine Fly lists in the app names this computer in its metadata
# (ade_computer=<name>), as many as <ids> (0); 1 when not; 2 when fly cannot list them
fly_owned() { local json want have other
  json="$("$FLY_CMD" machine list --app="$2" --json < /dev/null 2> /dev/null)" && fly_entries "$json" "$FLY_RE_MACHINE" > /dev/null || return 2
  want="$(printf '%s\n' $3 | grep -c .)"
  have="$(printf '%s\n' "$json" | LC_ALL=C grep -Eo "\"ade_computer\": *\"$1\"" | grep -c .)"
  other="$(printf '%s\n' "$json" | LC_ALL=C grep -Eo '"ade_computer": *"[^"]*"' | LC_ALL=C grep -Evc "\"ade_computer\": *\"$1\"")"
  [ "$have" = "$want" ] && [ "$other" = 0 ]; }
# fly_adopt <name>: a Machine Fly lists in the app that the record missed, and that names this computer in its
# metadata, is recorded (0); 1 when Fly lists none, 2 when fly cannot list them, 3 (said) when one names another
fly_adopt() { local id app; fly_made "$1" machine && return 0; app="$(fly_get "$1" app)"
  id="$(fly_machine_ids "$app")" || return 2
  [ -n "$id" ] || return 1
  fly_owned "$1" "$app" "$id"; case $? in 0) ;; 2) return 2 ;;
    *) say "a Machine in $app does not name $1 in its metadata (ade_computer=$1); none is taken as $1's (check it in Fly's dashboard)" >&2; return 3 ;; esac
  id="$(printf '%s\n' "$id" | head -1)"
  fly_set "$1" machine "$id"; fly_mark "$1" machine; }
fly_healthy() { local app id out; app="$(fly_get "$1" app)"; id="$(fly_get "$1" machine)"
  out="$("$FLY_CMD" machine exec --app="$app" -- "$id" /usr/local/bin/ade-computer-fly-health < /dev/null 2> /dev/null)"
  printf '%s\n' "$out" | tr -d '\r' | grep -Eqx '[[:space:]]*healthy[[:space:]]*'; }
fly_wait_healthy() { local i=0 s
  while [ "$i" -lt 120 ]; do
    fly_healthy "$1" && return 0
    s="$(fly_state "$1")"
    case "$s" in stopped|failed|destroyed|suspended) fly_fail_stop "$1" "$1 stopped while starting ($s); fly logs --app=$(fly_get "$1" app) says why" ;; esac
    sleep "$FLY_POLL"; i=$((i + 1)); done
  fly_fail_stop "$1" "$1 did not turn healthy in 10 minutes; fly logs --app=$(fly_get "$1" app) says why"; }

# fly_machine_stop <name> [<id>]: stop its Machine (the record's, or <id>) and see that it is stopped (0), or say it
# may still run (1). A Machine Fly does not list is gone only if machine stop worked or said that it is not found
fly_machine_stop() { local app id i=0 s ok=0 out; app="$(fly_get "$1" app)"; id="${2:-$(fly_get "$1" machine)}"
  [ -n "$id" ] || return 0
  if out="$("$FLY_CMD" machine stop --app="$app" --timeout=20 -- "$id" < /dev/null 2>&1 > /dev/null)" ||
    printf '%s\n' "$out" | grep -Eqi 'machine not found|has already been destroyed'; then ok=1; fi
  while [ "$i" -lt 12 ]; do s="$(fly_state "$1" "$id")"
    case "$s" in stopped|suspended|destroyed) return 0 ;; gone) [ "$ok" = 0 ] || return 0 ;; esac
    sleep "$FLY_POLL"; i=$((i + 1)); done
  return 1; }
# fly_bg <command>...: run it in a process group of its own (a Ctrl-C at the terminal reaches only the launcher's)
# and wait for it, however often the launcher is interrupted meanwhile, but no longer than FLY_BG_LIMIT seconds (a
# fly that waits on the terminal is stopped in the background for good): its exit status, or 124 after the limit,
# when the job is ended and the caller says what may still be running
fly_bg() { local pid end; end=$((SECONDS + FLY_BG_LIMIT)); set -m; "$@" & pid=$!; set +m
  while kill -0 "$pid" 2> /dev/null; do
    [ "$SECONDS" -lt "$end" ] || { kill -TERM -- "-$pid" 2> /dev/null; kill -CONT -- "-$pid" 2> /dev/null; return 124; }
    sleep 0.2; done
  wait "$pid"; }
# fly_stopping <name>: from here on an interrupt does not end the launcher while it stops the Machine; it says so
# (a handler, not "ignore": an ignored INT is inherited, and fly may take it back)
# (while up makes the app or the volume there is no Machine to stop, and it says nothing)
fly_stopping() { FLY_STOP_NAME="$1"; case "$FLY_STEP" in app|volume) trap : INT TERM HUP; return ;; esac
  trap 'echo "$PROG: still stopping $FLY_STOP_NAME; its Machine may be running and billed until this ends (fly machine list --app=$(fly_get "$FLY_STOP_NAME" app))" >&2' INT TERM HUP; }
# fly_fail_stop <name> <why> [<id>]: up failed after the Machine was made: stop it, say what still costs, exit 1
fly_fail_stop() { local gb id="${3:-$(fly_get "$1" machine)}"; fly_stopping "$1"; gb="$(fly_get "$1" home)"
  [ -z "$(fly_get "$1" upgrading)" ] || fly_upgrade_failed "$1" "$2" "$id"
  if fly_bg fly_machine_stop "$1" "$id"; then
    die 1 "$2. Its Machine is stopped; the volume still costs money (\$$(fly_vol_monthly "${gb:-0}")/month) while it exists: ade-computer rm $1 removes it"
  else
    die 1 "$2. fly could not stop its Machine, which may still be running and billed: fly machine stop --app=$(fly_get "$1" app) $id, or ade-computer rm $1"; fi; }

# fly_no_public <name>: the app has no address at all, or its Machine is stopped and up fails
fly_no_public() { local app id out; app="$(fly_get "$1" app)"; id="$(fly_get "$1" machine)"
  out="$("$FLY_CMD" ips list --app="$app" --json < /dev/null 2> /dev/null)" ||
    fly_fail_stop "$1" "cannot check that $app has no public address (fly ips list failed)"
  case "$(printf '%s' "$out" | tr -d ' \t\r\n')" in
    ""|"[]"|null) return 0 ;; esac
  fly_fail_stop "$1" "$app has an IP address (fly ips list --app=$app; release it with fly ips release)"; }

# FLY_STEP: what up is making (app, volume, machine; empty: no new computer), for what a failure says about charges
FLY_STEP=""; FLY_APP=""   # FLY_APP: the app this up makes
fly_half() { local v=""
  # (another terminal's rm --forget may have removed the record while up ran)
  [ -e "$(fly_rec "$1")" ] || { [ "$FLY_STEP" = app ] || v=" (a volume or Machine in it costs money while it exists)"
    die 1 "$2; $1's record is gone, so delete the app $FLY_APP$v in Fly's dashboard (fly.io/dashboard)"; }
  ! fly_made "$1" volume || v=" (its volume costs money while it exists)"
  [ -n "$v" ] || [ "$FLY_STEP" != volume ] || v=" (its volume, if Fly made one after all, costs money while it exists)"
  die 1 "$2; $1 is half made$v: ade-computer list shows it, ade-computer rm $1 removes what was made"; }
# fly_guard <name>: from here until up ends, an interrupt (Ctrl-C, TERM, a closed terminal) stops the Machine as any
# other failure does, once fly has made it, and says what may cost money before that; fly_unguard ends that
fly_guard() { FLY_UP_NAME="$1"; trap 'fly_interrupted "$FLY_UP_NAME"' INT TERM HUP; }
fly_unguard() { trap - INT TERM HUP; }
# fly_free: the name up took (FLY_TAKEN) is given back unless its record was written: the password only if this run
# made it, then the folder only if that leaves it empty
fly_free() { [ -n "${FLY_TAKEN:-}" ] && [ ! -e "$FLY_TAKEN/fly" ] || return 0
  [ "${FLY_TAKEN_PW:-0}" = 0 ] || rm -f -- "$FLY_TAKEN/password"
  rm -f -- "$FLY_TAKEN/fly.new"; rmdir -- "$FLY_TAKEN" 2> /dev/null; FLY_TAKEN=""; return 0; }
fly_interrupted() { local id app t; fly_stopping "$1"; app="$(fly_get "$1" app)"; id="$(fly_get "$1" machine)"
  [ -z "$(fly_get "$1" upgrading)" ] || fly_upgrade_interrupted "$1"
  case "$FLY_STEP" in
    app) fly_half "$1" "up was interrupted while it made the app; no volume or Machine was made, so nothing is billed yet" ;;
    volume) fly_half "$1" "up was interrupted before the Machine was made" ;; esac
  if [ -z "$id" ]; then
    t="$(mktemp "${TMPDIR:-/tmp}/ade-computer-fly-XXXXXX")" ||
      die 1 "up was interrupted; cannot list $app's Machines, one of which may be running and billed (fly machine list --app=$app)"
    fly_bg fly_machine_ids "$app" > "$t" || { rm -f -- "$t"
      die 1 "up was interrupted; fly could not list $app's Machines, one of which may be running and billed: fly machine list --app=$app, then ade-computer stop $1 or ade-computer rm $1"; }
    id="$(head -1 "$t")"; rm -f -- "$t"
    [ -n "$id" ] || fly_half "$1" "up was interrupted while Fly made the Machine; Fly lists none yet, but one may exist and be billed, and ade-computer rm $1 deletes it"
    ( fly_set "$1" machine "$id" && fly_mark "$1" machine ) || true; fi
  fly_fail_stop "$1" "up was interrupted" "$id"; }

# --- up -----------------------------------------------------------------------------------------------------------
# fly_released_image: the image a new computer on Fly runs with no --image, this launcher's release on ghcr.io (the
# release never replaces a published version); refused, before anything is made, when VERSION is missing or not x.y.z
fly_released_image() { fly_valid '^[0-9]+\.[0-9]+\.[0-9]+$' "${VERSION:-}" ||
    die 2 "up --on fly runs the released image ghcr.io/better-ade/computer:<VERSION>, and this launcher's VERSION ('$(clean "${VERSION:-}")') is not x.y.z: --build has Fly's builder build image/, or --image names the image to run"
  printf 'ghcr.io/better-ade/computer:%s' "$VERSION"; }
# fly_up <name> <cpus> <memory as given> <image or ""> <cpu kind> <home GB> <yes 0|1> <other options 0|1> <build 0|1>
# (no image and no build: the released image)
fly_up() { local n="$1" cpus="$2" mem="$3" img="$4" kind="$5" gb="$6" yes="$7" opts="$8" build="${9:-0}" mb app org region out vol id price a rc i tz taken
  fly_name_ok "$n" || die 2 "--on fly: a Fly computer's name is 1 to 31 of a-z, 0-9 and -, not ending in - and without --: '$n' is not"
  [ -f "$(fly_rec "$n")" ] && { fly_up_again "$n" "$opts" "$yes"; return; }
  fly_valid '^(shared|performance)$' "$kind" || die 2 "--cpu-kind: shared or performance, not '$kind'"
  fly_valid '^(1|2|4|6|8|10|12|14|16)$' "$cpus" || die 2 "--cpus on Fly: 1, 2, 4, 6, 8 (and 10 to 16 for performance), not '$cpus'"
  [ "$kind" = performance ] || [ "$cpus" -le 8 ] || die 2 "--cpus on Fly: shared CPUs go up to 8, not '$cpus'"
  fly_valid '^[1-9][0-9]{0,5}[mMgG]$' "$mem" || die 2 "--memory: a size such as 4g or 2048m, not '$mem'"
  case "$mem" in *[gG]) mb=$(( ${mem%?} * 1024 )) ;; *) mb="${mem%?}" ;; esac
  [ $((mb % 256)) = 0 ] || die 2 "--memory on Fly: a multiple of 256 MB, not '$mem'"
  if [ "$kind" = shared ]; then [ "$mb" -ge $((cpus * 256)) ] && [ "$mb" -le $((cpus * 2048)) ] || die 2 "--memory on Fly: $cpus shared CPUs take $((cpus * 256))m to $((cpus * 2048))m, not '$mem'"
  else [ "$mb" -ge $((cpus * 2048)) ] && [ "$mb" -le $((cpus * 8192)) ] || die 2 "--memory on Fly: $cpus performance CPUs take $((cpus * 2048))m to $((cpus * 8192))m, not '$mem'"; fi
  fly_valid '^[1-9][0-9]{0,2}$' "$gb" && [ "$gb" -le 500 ] || die 2 "--home-size: the home volume's size in GB, 1 to 500, not '$gb'"
  if [ "$build" = 1 ]; then [ -z "$img" ] || die 2 "up --on fly: --build and --image are one or the other"
  else [ -n "$img" ] || img="$(fly_released_image)" || exit 2
    fly_valid "$FLY_RE_IMAGE" "$img" || die 2 "--image on Fly: ghcr.io/better-ade/computer:<x.y.z> or ghcr.io/better-ade/computer@sha256:<64 hex>, or an image in Fly's registry, registry.fly.io/<an app of your organisation>:<tag>; not '$(clean "$img")'"; fi
  org="${ADE_COMPUTER_FLY_ORG:-}"; region="${ADE_COMPUTER_FLY_REGION:-}"
  [ -n "$org" ] || die 2 "--on fly: name your Fly.io organisation once: export ADE_COMPUTER_FLY_ORG=<its slug> (fly orgs list shows it)"
  fly_valid "$FLY_RE_ORG" "$org" || die 2 "ADE_COMPUTER_FLY_ORG: an organisation slug is 1 to 63 of a-z, 0-9 and -, not '$org'"
  [ -n "$region" ] || die 2 "--on fly: name its region once: export ADE_COMPUTER_FLY_REGION=<three letters, such as ams> (fly platform regions lists them)"
  fly_valid "$FLY_RE_REGION" "$region" || die 2 "ADE_COMPUTER_FLY_REGION: a region is three letters a-z, such as ams, not '$region'"
  taken="$n is already a computer on this machine, or another up of it is running (ade-computer list); use another name for Fly"
  [ ! -e "$(pwdir "$n")" ] || die 2 "$taken"
  # a Docker computer of that name whose folder was removed (only asked when Docker answers here)
  if docker_answers; then
    [ -z "$(drv_state "$n")" ] && ! drv_home_exists "$n" || die 2 "$n is already a computer on this machine (its container or home volume is there); use another name for Fly"; fi
  fly_ready
  # the account is recorded (rm names it), so it must be one record line: else up stops here, before anything is made
  fly_valid "$FLY_RE_ACCOUNT" "$FLY_WHO" || die 3 "fly auth whoami does not print an email address up can record as the Fly account that makes $n (one line, such as you@example.com); sign in with fly auth login, then try again"
  # the name is taken here, in one step (mkdir, never -p): a second up of it stops now, before its question; a run that
  # ends before its record is written (a no, no terminal, Ctrl-C, a failure) gives it back (fly_free, at exit)
  for i in "$HOME/.config" "$HOME/.config/ade" "$CONF"; do safe_dir "$i"; done
  ( umask 077; mkdir "$(pwdir "$n")" ) 2> /dev/null || die 2 "$taken"
  FLY_TAKEN="$(pwdir "$n")"; FLY_TAKEN_PW=0; trap fly_free EXIT
  app="ade-computer-$n-$(head -c 1024 /dev/urandom | LC_ALL=C tr -dc 'a-f0-9' | head -c 6)"
  fly_valid "$FLY_RE_APP" "$app" || die 1 "cannot make an app name for $n"
  price="$(fly_monthly "$kind" "$cpus" "$mb" "$region")"
  say "up $n --on fly creates, at Fly.io, in the organisation $org and the region $region:"
  echo "  the app      $app (no public address: no IP, no public service)"
  if [ "$build" = 1 ]; then echo "  a Machine    $kind, $cpus CPUs, $mb MB, from this repo's image/, built by Fly's builder"
  else echo "  a Machine    $kind, $cpus CPUs, $mb MB, from $img (Fly downloads it; nothing is built)"; fi
  echo "  a volume     $FLY_VOLUME, $gb GB, the home at /home/ade"
  echo "  who reaches  its desktop: the members of $org and its tokens (fly proxy, fly ssh), with the desktop password, of"
  echo "               which VNC checks only the first 8 characters; no other app (its own private network), nothing public"
  echo "  it costs     about \$$price per 30 days while the Machine runs, and \$$(fly_vol_monthly "$gb")/month for the volume while it exists (running or stopped)"
  fly_price_lines "$region"
  if [ "$yes" = 0 ]; then
    fly_has_tty || die 2 "up --on fly asks before it spends money and there is no terminal to ask at; add --yes to create these"
    fly_ask "Create them? Type yes:" || { fly_free; say "nothing created"; return 0; }
  else say "creating them (--yes)"; fi
  # the account read again, before it is recorded and before apps create (it may have changed at the question)
  fly_who_again "$n"
  # the record first: a failure from here on leaves a half-made computer that list shows and rm removes
  [ -e "$(pwdir "$n")/password" ] || FLY_TAKEN_PW=1
  make_password "$n"; chmod 600 "$(pwdir "$n")/password"
  fly_first "$n" driver=fly "app=$app" "org=$org" "region=$region" "account=$FLY_WHO" "cpus=$cpus" "memory=$mb" "kind=$kind" "home=$gb" made=
  # marked first: a create that fails late (a timeout) may still have made the app; rm finds out
  fly_mark "$n" app; FLY_APP="$app"; FLY_STEP=app; fly_guard "$n"
  fly_run apps create --name="$app" --org="$org" --network="$app" < /dev/null > /dev/null || fly_half "$n" "fly could not create the app $app"
  # the password: base64 on standard input (printf is bash's own: no process has it in its arguments)
  { printf '%s=' "$FLY_SECRET"; base64 < "$(pwdir "$n")/password" | tr -d '\n'; printf '\n'; } |
    fly_run secrets import --stage --app="$app" > /dev/null || fly_half "$n" "fly could not store the desktop password as a secret of $app"
  FLY_STEP=volume
  out="$(fly_run volumes create --app="$app" --region="$region" --size="$gb" --scheduled-snapshots=false --yes --json -- "$FLY_VOLUME" < /dev/null)" ||
    fly_half "$n" "fly could not create the volume $FLY_VOLUME"
  vol="$(printf '%s\n' "$out" | LC_ALL=C grep -Eo 'vol_[a-z0-9]{4,40}' | head -1)"
  [ -n "$vol" ] || vol="$(fly_volume_ids "$app" | head -1)"
  [ -n "$vol" ] || fly_half "$n" "fly made no volume id known"
  fly_set "$n" volume "$vol"; fly_mark "$n" volume
  if [ "$build" = 1 ]; then say "making the Machine; Fly's builder builds the image first (the first time takes a while)"
  else say "making the Machine; Fly downloads $img first (the first time takes a while)"; fi
  # (the image of a --build is not known here: none is recorded)
  [ "$build" = 1 ] || fly_set "$n" image "$img"
  FLY_STEP=machine
  fly_machine_run "$n" "$img" "$FLY_VOLUME" "$build"
  rc=$?
  # a listing that fails right after the Machine is made is asked again before up gives up on it
  id=""; i=0; while [ -z "$id" ] && [ "$i" -lt 5 ]; do [ "$i" = 0 ] || sleep "$FLY_POLL"; id="$(fly_machine_ids "$app" | head -1)"; i=$((i + 1)); done
  [ -n "$id" ] || [ "$rc" != 0 ] || die 1 "fly made the Machine but cannot list it; it may be running and billed: fly machine list --app=$app shows it, ade-computer stop $n stops it, ade-computer rm $n deletes it"
  [ -n "$id" ] || fly_half "$n" "fly could not make the Machine (if Fly made one after all, ade-computer stop $n stops it and ade-computer rm $n deletes it)"
  # a record that cannot be written now stops the Machine, as any other failure does
  ( fly_set "$n" machine "$id" && fly_mark "$n" machine ) || fly_fail_stop "$n" "cannot record the Machine $id in $(fly_rec "$n")" "$id"
  [ "$rc" = 0 ] || fly_fail_stop "$n" "fly machine run failed after making the Machine $id"
  fly_no_public "$n"
  fly_wait_healthy "$n"; fly_unguard
  say "$n is up on Fly.io ($app, $region); ade-computer open $n opens its desktop through a tunnel on 127.0.0.1"
  echo "  password: $(pwdir "$n")/password (type it in the desktop's password box)"; }

# fly_machine_run <name> <image> <volume name or id> <build 0|1>: its Machine, made from the record's app, region and
# sizes, with the home volume, the password secret and the start above (up and upgrade): fly's exit status
fly_machine_run() { local n="$1" img="$2" app a tz; app="$(fly_get "$n" app)"
  a=(machine run --app="$app" --region="$(fly_get "$n" region)" --name="$app" --vm-cpu-kind="$(fly_get "$n" kind)" --vm-cpus="$(fly_get "$n" cpus)" --vm-memory="$(fly_get "$n" memory)"
    --volume="$3:/home/ade" --file-secret="$FLY_PW=$FLY_SECRET" --env="ADE_COMPUTER_PASSWORD_FILE=$FLY_PW"
    --restart=on-failure --metadata="ade_computer=$n")
  tz="$(time_zone)"; [ -z "$tz" ] || a+=(--env="TZ=$tz")
  if [ "$4" = 1 ]; then ( cd "$FLY_IMAGE_DIR" && fly_run "${a[@]}" -- . /bin/bash -c "$FLY_START" ade-computer-fly-start "$FLY_BRIDGE" "$FLY_HEALTH" "$FLY_TUNNEL_FIRST" "$FLY_TUNNEL_LAST" < /dev/null > /dev/null )
  else fly_run "${a[@]}" -- "$img" /bin/bash -c "$FLY_START" ade-computer-fly-start "$FLY_BRIDGE" "$FLY_HEALTH" "$FLY_TUNNEL_FIRST" "$FLY_TUNNEL_LAST" < /dev/null > /dev/null; fi; }

# --- upgrade: the Machine is replaced, the app, the password secret and the home volume stay ------------------------
# fly_account_again <name>: the account read again after the question, before anything is changed
fly_account_again() { local now; now="$("$FLY_CMD" auth whoami < /dev/null 2> /dev/null)" && [ -n "$now" ] ||
    die 3 "fly auth whoami fails now; nothing changed: run fly auth login yourself, then try again"
  [ "$now" = "$FLY_WHO" ] || die 3 "the Fly account signed in changed at the question (it was $(fly_who_shown), it is now $(fly_shown "$now")); nothing changed: sign in to the account that has $1 (fly auth login), then try again"; }
# fly_mine <name> <what>: its app and home volume are there for the account signed in, and every Machine in the app
# names this computer; else exit 1 and <what> is not done. FLY_IDS is left holding the Machines' ids
# Another account that cannot see the app is exit 3, both named (one that can, a member of the organisation, goes on)
fly_mine() { local app vol made; app="$(fly_get "$1" app)"; vol="$(fly_get "$1" volume)"
  FLY_IDS="$(fly_machine_ids "$app")" || { made="$(fly_get "$1" account)"
    [ -z "$made" ] || [ "$made" = "$FLY_WHO" ] ||
      die 3 "fly cannot list $app for the account signed in ($(fly_who_shown)); $1 was made by $(fly_shown "$made"); $2: sign in to that account (fly auth login), then try again"
    die 1 "fly could not list $app's Machines for the account signed in ($(fly_who_shown)); $2"; }
  [ -z "$FLY_IDS" ] || { fly_owned "$1" "$app" "$FLY_IDS"; case $? in 0) ;;
    2) die 1 "fly could not list $app's Machines; $2" ;;
    *) die 1 "the Machines of $app do not all name $1 in their metadata (ade_computer=$1); $2 (check it in Fly's dashboard)" ;; esac; }
  [ -n "$vol" ] && fly_volume_ids "$app" | grep -qx "$vol" || die 1 "fly does not list $1's home volume (${vol:-none recorded}) in $app; $2"; }
# fly_way_back <name>: how to return to the image the computer had before an upgrade
fly_way_back() { local old; old="$(fly_get "$1" image)"
  if [ -n "$old" ]; then echo "to go back to the image it had: ade-computer upgrade $1 --image $old"
  else echo "the old image is not recorded (the computer was made before up recorded it): ade-computer upgrade $1 --image <ref> runs another"; fi; }
# fly_upgrade_failed <name> <why> [<id>]: the new Machine <id>, when there is one, is stopped; exit 1. upgrading stays
fly_upgrade_failed() { local app; app="$(fly_get "$1" app)"; fly_stopping "$1"
  [ -z "${3:-}" ] || fly_bg fly_machine_stop "$1" "$3" ||
    die 1 "$2. fly could not stop the Machine $3, which may still be running and billed (fly machine stop --app=$app $3). $(fly_unfinished "$1")"
  die 1 "$2. $(fly_unfinished "$1"); $(fly_way_back "$1")"; }
# fly_upgrade_interrupted <name>: Ctrl-C, TERM or HUP during an upgrade: every Machine Fly lists now is stopped (the
# record's may be the destroyed one, or the new one may not be recorded yet). It always says one may still be billed:
# fly may have accepted a launch that is not listed yet
fly_upgrade_interrupted() { local app t ids i left="" may; fly_stopping "$1"; app="$(fly_get "$1" app)"
  may="A Machine may still be running and billed, also one that appears after this: fly machine list --app=$app shows it, ade-computer stop $1 stops it"
  t="$(mktemp "${TMPDIR:-/tmp}/ade-computer-fly-XXXXXX")" && fly_bg fly_machine_ids "$app" > "$t" || { [ -z "$t" ] || rm -f -- "$t"
    die 1 "upgrade was interrupted; fly could not list $app's Machines. $may. $(fly_unfinished "$1")"; }
  ids="$(cat "$t")"; rm -f -- "$t"
  if [ -n "$ids" ]; then
    if fly_owned "$1" "$app" "$ids"; then
      for i in $ids; do fly_bg fly_machine_stop "$1" "$i" || left="$left $i"; done
    else may="fly could not confirm that the Machines of $app are $1's (${ids//$'\n'/ }), so none was stopped. $may"; fi; fi
  [ -z "$left" ] || may="fly could not stop the Machine$left. $may"
  fly_upgrade_failed "$1" "upgrade was interrupted. $may"; }
# fly_upgrade <name> [--image REF] [--yes]
fly_upgrade() { local n="$1" yes=0 img="" app vol old now id i rc region gb; shift
  while [ $# -gt 0 ]; do case "$1" in
    --yes) yes=1; shift ;;
    --image) [ $# -ge 2 ] || die 2 "upgrade: --image needs an image"; img="$2"; fly_valid "$FLY_RE_IMAGE" "$img" ||
        die 2 "--image on Fly: ghcr.io/better-ade/computer:<x.y.z> or ghcr.io/better-ade/computer@sha256:<64 hex>, or an image in Fly's registry, registry.fly.io/<an app of your organisation>:<tag>; not '$(clean "$img")'"; shift 2 ;;
    *) die 2 "upgrade: unknown option '$(clean "$1")'" ;; esac; done
  fly_check "$n"; fly_ready; app="$(fly_get "$n" app)"; region="$(fly_get "$n" region)"; vol="$(fly_get "$n" volume)"; gb="$(fly_get "$n" home)"
  old="$(fly_get "$n" image)"; now="$(fly_get "$n" upgrading)"
  # an unfinished upgrade goes on to the image it named, unless another is given
  [ -n "$img" ] || img="$now"
  [ -n "$img" ] || img="$(fly_released_image)" || exit 2
  # a half-made computer has nothing to upgrade; an unfinished upgrade is not half made (its volume is checked below)
  [ -n "$now" ] || { fly_made "$n" machine && fly_made "$n" volume; } || die 1 "$n is half made on Fly.io; there is nothing to upgrade (ade-computer list)"
  fly_mine "$n" "nothing changed"
  say "upgrade $n replaces its Machine on Fly.io ($app, $region); its app, password and home volume $vol (${gb:-?} GB) stay:"
  echo "  old image    ${old:-not recorded (the computer was made before up recorded it)}"
  echo "  new image    $img"
  echo "  meanwhile    $n is down: its Machine is stopped and destroyed, then a new one is made from the new image"
  echo "  lost         what was installed or changed outside /home/ade, and settings changed by hand in Fly's dashboard"
  echo "  the home     is not converted between versions; ade-computer backup $n takes a snapshot of it first"
  echo "  it costs     about \$$(fly_monthly "$(fly_get "$n" kind)" "$(fly_get "$n" cpus)" "$(fly_get "$n" memory)" "$region") per 30 days while the Machine runs, and \$$(fly_vol_monthly "${gb:-0}")/month for the volume"
  fly_price_lines "$region"
  if [ "$yes" = 0 ]; then
    fly_has_tty || die 2 "upgrade asks first and there is no terminal to ask at; add --yes to replace $n's Machine"
    fly_ask "Upgrade it? Type yes:" || { say "nothing changed"; return 0; }
  else say "upgrading it (--yes)"; fi
  fly_account_again "$n"
  # asked again after the question: what was there before it may have changed while it waited
  fly_mine "$n" "nothing changed"
  # from here a failure leaves no Machine, or a new one: upgrading says so to every command until one is healthy
  fly_set "$n" upgrading "$img"; fly_guard "$n"
  for i in $FLY_IDS; do
    fly_machine_stop "$n" "$i" ||
      fly_upgrade_failed "$n" "fly could not stop the Machine $i, so it was not destroyed; it may still be running and billed (ade-computer stop $n, or fly machine stop --app=$app $i)"
    fly_destroy 'machine not found|has already been destroyed' machine destroy --app="$app" --force -- "$i" ||
      fly_upgrade_failed "$n" "fly could not destroy the Machine $i"
  done
  ( fly_unmark "$n" machine ) || fly_upgrade_failed "$n" "cannot write $(fly_rec "$n") (the old Machine is destroyed)"
  say "making the new Machine; Fly downloads $img first (the first time takes a while)"
  fly_machine_run "$n" "$img" "$vol" 0; rc=$?
  id=""; i=0; while [ -z "$id" ] && [ "$i" -lt 5 ]; do [ "$i" = 0 ] || sleep "$FLY_POLL"; id="$(fly_machine_ids "$app" | grep -vxF "$(printf '%s\n' $FLY_IDS)" | head -1)"; i=$((i + 1)); done
  [ -n "$id" ] || fly_upgrade_failed "$n" "fly could not make the new Machine (if Fly made one after all, it may be running and billed: fly machine list --app=$app)"
  ( fly_set "$n" machine "$id" && fly_mark "$n" machine ) || fly_upgrade_failed "$n" "cannot record the Machine $id in $(fly_rec "$n")" "$id"
  [ "$rc" = 0 ] || fly_upgrade_failed "$n" "fly machine run failed after making the Machine $id" "$id"
  fly_no_public "$n"; fly_wait_healthy "$n"; fly_unguard
  ( fly_set "$n" image "$img" && fly_drop "$n" upgrading ) ||
    fly_upgrade_failed "$n" "the new Machine runs $img, but that cannot be written to $(fly_rec "$n")" "$id"
  say "$n is up on Fly.io again with $img; ade-computer open $n opens its desktop"; }

# --- backup: snapshots of the home volume, only when asked -----------------------------------------------------------
# fly_backup <name> [--daily | --no-daily] [--yes]
fly_backup() { local n="$1" yes=0 daily="" app vol gb free price; shift
  while [ $# -gt 0 ]; do case "$1" in
    --yes) yes=1 ;;
    --daily) [ "$daily" != false ] || die 2 "backup: --daily and --no-daily are one or the other"; daily=true ;;
    --no-daily) [ "$daily" != true ] || die 2 "backup: --daily and --no-daily are one or the other"; daily=false ;;
    *) die 2 "backup: unknown option '$(clean "$1")'" ;; esac; shift; done
  fly_check "$n"; fly_ready; app="$(fly_get "$n" app)"; vol="$(fly_get "$n" volume)"; gb="$(fly_get "$n" home)"
  fly_mine "$n" "nothing changed"
  if [ "$daily" != false ]; then
    price="$(fly_price_field rate snapshot_gb_month)"; free="$(fly_price_field rate snapshot_free_gb)"
    if [ -n "$daily" ]; then say "backup $n --daily has Fly.io take a snapshot of its home volume $vol (${gb:-?} GB) every day"
    else say "backup $n takes one snapshot of its home volume $vol (${gb:-?} GB) at Fly.io"; fi
    echo "  it holds     the whole home, sign-ins included (the Claude login, keys, project files)"
    echo "  who reaches  it: whoever can reach the volume in its Fly organisation"
    echo "  kept         5 days by default, at Fly.io"
    echo "  it costs     \$$price/GB/month of what is stored, the first $free GB free"
    echo "  Fly's prices, from its pricing page on $(awk '$1 == "date" { print $2; exit }' "$FLY_PRICES"); check it for today's price"
    if [ "$yes" = 0 ]; then
      fly_has_tty || die 2 "backup asks first and there is no terminal to ask at; add --yes"
      fly_ask "$([ -n "$daily" ] && echo "Turn daily snapshots on?" || echo "Take it?") Type yes:" || { say "nothing changed"; return 0; }
    else say "going on (--yes)"; fi
    fly_account_again "$n"
  fi
  if [ -z "$daily" ]; then
    fly_run volumes snapshots create --app="$app" -- "$vol" < /dev/null > /dev/null || die 1 "fly could not take a snapshot of $vol; no snapshot was made"
    say "a snapshot of $n's home is scheduled; it is complete when fly volumes snapshots list --app=$app $vol says so"
  else
    fly_run volumes update --app="$app" --scheduled-snapshots="$daily" -- "$vol" < /dev/null > /dev/null ||
      die 1 "fly could not change the snapshot schedule of $vol; it is as it was"
    if [ "$daily" = true ]; then say "daily snapshots of $n's home are on; ade-computer backup $n --no-daily turns them off"
    else say "daily snapshots of $n's home are off; snapshots already taken stay until their retention ends"; fi
  fi; }

# fly_up_again <name> <options given 0|1> <yes 0|1>: a computer already on Fly
fly_up_again() { local n="$1" s app region; fly_check "$n"; fly_ready; app="$(fly_get "$n" app)"; region="$(fly_get "$n" region)"
  [ -z "$(fly_get "$n" upgrading)" ] || die 1 "$(fly_unfinished "$n")"
  fly_adopt "$n" || true; s="$(fly_state "$n")"
  case "$s" in
    half-made) die 1 "$n is half made on Fly.io; ade-computer rm $n removes what was made, then up it again" ;;
    started) [ "$2" = 0 ] || say "$n is already running on Fly.io; its options stay as they are" ;;
    stopped|suspended)
      say "up $n starts its Machine on Fly.io again ($app, $region): about \$$(fly_monthly "$(fly_get "$n" kind)" "$(fly_get "$n" cpus)" "$(fly_get "$n" memory)" "$region") per 30 days while it runs"
      fly_price_lines "$region"
      if [ "$3" = 0 ]; then
        fly_has_tty || die 2 "up asks before it starts a stopped Fly computer (which costs money while it runs) and there is no terminal to ask at; add --yes"
        fly_ask "Start it? Type yes:" || { say "nothing started"; return 0; }
      else say "starting it (--yes)"; fi
      fly_guard "$n"
      fly_run machine start --app="$app" -- "$(fly_get "$n" machine)" < /dev/null > /dev/null || fly_fail_stop "$n" "fly could not start $n" ;;
    unknown) die 1 "$n on Fly.io is unknown: Fly did not answer, or its answer does not show $n's Machine. fly machine list --app=$app shows what there is; ade-computer rm $n deletes $n" ;;
    *) die 1 "$n on Fly.io is $s; fly machine list --app=$app shows it" ;;
  esac
  fly_no_public "$n"; fly_wait_healthy "$n"; fly_unguard
  say "$n is up on Fly.io ($app); ade-computer open $n opens its desktop through a tunnel on 127.0.0.1"; }

# --- list: name <TAB> state <TAB> region, one line per Fly computer ------------------------------------------------
# a record that is not one is skipped with its line on stderr; fly_list then returns 1
fly_list() { local n bad=0; for n in "$@"; do
    if ( fly_check "$n" ); then printf '%s\t%s\t%s\n' "$n" "$([ -n "$(fly_get "$n" upgrading)" ] && echo upgrading || fly_state "$n")" "$(fly_get "$n" region)"; else bad=1; fi; done
  return "$bad"; }

# --- open: a tunnel on 127.0.0.1, until Ctrl-C ----------------------------------------------------------------------
fly_tunnel_end() { exec 7>&- 2> /dev/null; [ -z "$FLY_TUNNEL" ] || { kill "$FLY_TUNNEL" 2> /dev/null; wait "$FLY_TUNNEL" 2> /dev/null; FLY_TUNNEL=""; }; }
fly_open() { local n="$1" app s p i=0 a log fifo
  fly_check "$n"; fly_ready; app="$(fly_get "$n" app)"; [ -z "$(fly_get "$n" upgrading)" ] || die 1 "$(fly_unfinished "$n")"; s="$(fly_state "$n")"
  [ "$s" = started ] || die 1 "$n is not running on Fly.io ($s); ade-computer up $n starts it"
  p=$FLY_TUNNEL_FIRST; while [ "$p" -le "$FLY_TUNNEL_LAST" ] && port_busy "$p"; do p=$((p + 1)); done
  [ "$p" -le "$FLY_TUNNEL_LAST" ] || die 1 "no free port on 127.0.0.1 from $FLY_TUNNEL_FIRST to $FLY_TUNNEL_LAST"
  log="$(pwdir "$n")/tunnel.log"; fifo="$(pwdir "$n")/tunnel.pipe"
  rm -f "$fifo"; ( umask 077; mkfifo "$fifo" ) || die 1 "cannot make $fifo"
  trap fly_tunnel_end EXIT; trap 'exit 130' INT; trap 'exit 143' TERM HUP
  # --watch-stdin: the tunnel ends when its standard input closes, that is when this launcher ends, however it ends
  "$FLY_CMD" proxy --app="$app" --bind-addr=127.0.0.1 --quiet --watch-stdin -- "$p:6080" < "$fifo" > "$log" 2>&1 & FLY_TUNNEL=$!
  exec 7> "$fifo"; rm -f "$fifo"
  until port_busy "$p"; do
    kill -0 "$FLY_TUNNEL" 2> /dev/null || { FLY_TUNNEL=""; die 1 "the tunnel to $n did not open: $(clean "$(tail -3 "$log" | tr '\n' ' ')")"; }
    i=$((i + 1)); [ "$i" -lt 300 ] || die 1 "the tunnel to $n did not open in 30 seconds"
    sleep 0.1; done
  a="http://127.0.0.1:$p/"
  echo "$a"; echo "  password: $(pwdir "$n")/password"
  say "the tunnel to $n is open on 127.0.0.1 only, until you press Ctrl-C"
  (exec 7>&-; open_browser "$a")
  wait "$FLY_TUNNEL"; FLY_TUNNEL=""
  say "the tunnel to $n is closed"; }

# --- shell: a login shell as ade (Fly's SSH certificates are for root, so root becomes ade) -----------------------
fly_shell() { local n="$1" app s a; fly_check "$n"; fly_ready; app="$(fly_get "$n" app)"; [ -z "$(fly_get "$n" upgrading)" ] || die 1 "$(fly_unfinished "$n")"; s="$(fly_state "$n")"
  [ "$s" = started ] || die 1 "$n is not running on Fly.io ($s); ade-computer up $n starts it"
  a=(ssh console --app="$app" --machine="$(fly_get "$n" machine)" --user=root --quiet --command="su -l ade")
  [ -t 0 ] && [ -t 1 ] && a+=(--pty)
  exec "$FLY_CMD" "${a[@]}"; }

# --- stop ---------------------------------------------------------------------------------------------------------
fly_stop() { local n="$1" app gb; fly_check "$n"; fly_ready; app="$(fly_get "$n" app)"; gb="$(fly_get "$n" home)"
  # an unfinished upgrade: whatever Machine Fly lists is stopped, and the upgrade is still to be finished
  if [ -n "$(fly_get "$n" upgrading)" ]; then local id ids
    ids="$(fly_machine_ids "$app")" || die 1 "fly could not list $app's Machines; one may be running and billed (fly machine list --app=$app)"
    [ -z "$ids" ] || fly_owned "$n" "$app" "$ids" || die 1 "$n: a Machine in $app does not name $n in its metadata (ade_computer=$n); nothing stopped (check it in Fly's dashboard)"
    for id in $ids; do fly_machine_stop "$n" "$id" || die 1 "fly could not stop $n; it may still be running and billed (fly machine list --app=$app)"; done
    say "no Machine of $n is running; $(fly_unfinished "$n")"; return 0; fi
  # a half-made computer: Fly is asked whether there is a Machine after all (the record may have missed it)
  fly_adopt "$n"; case $? in
    1) die 1 "$n is half made on Fly.io; Fly lists no Machine in $app to stop (ade-computer rm $n removes what was made)" ;;
    2) die 1 "fly could not list $app's Machines; one may be running and billed (fly machine list --app=$app)" ;;
    3) die 1 "$n: a Machine in $app does not name $n in its metadata (ade_computer=$n); nothing stopped (check it in Fly's dashboard)" ;; esac
  fly_machine_stop "$n" || die 1 "fly could not stop $n; it may still be running and billed (fly machine list --app=$app)"
  say "$n is stopped on Fly.io; its home volume (${gb:-?} GB) still costs money while it exists (\$$(fly_vol_monthly "${gb:-0}")/month), and so does the stopped Machine's root filesystem (\$$(fly_price_field rate rootfs_gb_month)/GB/month); ade-computer rm $n deletes them, ade-computer up $n starts it again"; }

# --- rm: names everything, asks, deletes exactly those --------------------------------------------------------------
# fly_destroy <what Fly says when it has no such thing (an ERE)> <fly's arguments>: 0 when fly deleted it, or failed
# saying it has no such thing (a Machine or volume deleted in the dashboard, or by an rm that stopped part way: the
# Machines API's 404 "machine not found" / "volume not found", which flyctl prints); else fly's words on stderr and 1
fly_destroy() { local re="$1" out; shift
  out="$("$FLY_CMD" "$@" < /dev/null 2>&1 > /dev/null)" && { [ -z "$out" ] || printf '%s\n' "$out" | fly_words >&2; return 0; }
  printf '%s\n' "$out" | grep -Eqi -- "$re" && return 0
  [ -z "$out" ] || printf '%s\n' "$out" | fly_words >&2; return 1; }
# fly_still <name> <app> <what rm did>: the record, read again, is still <app>'s; else it is kept, said, exit 1: while rm
# asked or deleted, another terminal may have removed <name> and made it again
fly_still() { local now; now="$(fly_get "$1" app)"; [ "$now" != "$2" ] || return 0
  [ -e "$(fly_rec "$1")" ] || die 1 "$1's record of the app $2 is no longer there (another rm of $1 ran meanwhile); $3"
  die 1 "$1's record now names ${now:-no app}, not $2 (another rm and up of $1 ran meanwhile): that record is kept; $3"; }
# fly_forget <name> <app> <what rm did>: its local folder goes, if the record in it is still <app>'s
fly_forget() { fly_still "$@"; rm -rf "$(pwdir "$1")"; }
fly_rm() { local n="$1" yes=0 forget=0 app ids vols what i lost=0
  shift
  while [ $# -gt 0 ]; do case "$1" in
    --yes) yes=1 ;;
    --forget) forget=1 ;;
    --keep-home) die 2 "rm --keep-home: a Fly computer's home volume belongs to its app; rm deletes the Machine, the volume and the app together" ;;
    *) die 2 "rm: unknown option '$1'" ;; esac; shift; done
  fly_check "$n"; app="$(fly_get "$n" app)"
  if [ -z "$app" ] || ! fly_made "$n" app; then
    fly_forget "$n" "$app" "nothing deleted"; say "nothing of $n was made at Fly.io; its local record is removed"; return 0; fi
  fly_ready
  # a listing that fails is not an empty one: nothing at Fly is deleted then, ever. Fly saying the app does not exist
  # (fly status: "Could not find App") says only that the account signed in cannot see it: another account, a token
  # that sees fewer organisations, or a person removed from the organisation may still have it, billed. So rm never
  # forgets a made app by itself; rm --forget removes only the local record, asked for, and deletes nothing at Fly
  if ! ids="$(fly_machine_ids "$app")"; then
    local st acct made_by; st="$("$FLY_CMD" status --app="$app" < /dev/null 2>&1)" && {
      [ "$forget" = 0 ] || die 2 "rm --forget: Fly.io has the app $app for the account signed in ($(fly_who_shown)); nothing deleted and the record is kept: ade-computer rm $n without --forget deletes $n"
      die 1 "fly could not list $app's Machines; nothing deleted (ade-computer rm $n again)"; }
    printf '%s\n' "$st" | grep -qi 'could not find app' || die 1 "fly could not list $app's Machines, nor say that $app is gone; nothing deleted (ade-computer rm $n again). If it stays so, look for $app in Fly's dashboard (fly.io/dashboard), delete it there if it is there, then remove the folder $(pwdir "$n")"
    acct="$(fly_get "$n" account)"
    if [ -n "$acct" ]; then made_by="$n's record says the Fly account $acct made it"
    else made_by="$n's record does not say which Fly account made it (it was made before up recorded one)"; fi
    [ "$forget" = 1 ] || die 1 "the account signed in to Fly.io ($(fly_who_shown)) cannot see the app $app; $made_by. Nothing deleted and the record is kept: sign in to ${acct:-the account that made $n} (fly auth login), then run ade-computer rm $n again; if $app is really gone (its create failed, or it was deleted by hand), ade-computer rm $n --forget removes only the local record"
    what="Forget $n? The account signed in to Fly.io ($(fly_who_shown)) cannot see the app $app; $made_by. This removes only $n's local record (its folder $(pwdir "$n"), the desktop password with it); nothing at Fly.io is deleted, and if $app still exists in another account or organisation it costs money until it is deleted there."
    if [ "$yes" = 0 ]; then
      fly_has_tty || die 2 "rm --forget asks first and there is no terminal to ask at; add --yes to remove only $n's local record (nothing at Fly.io is deleted)"
      fly_ask "$what Type yes:" || { say "nothing removed"; return 0; }
    else say "$what (--yes)"; fi
    fly_forget "$n" "$app" "nothing removed"
    say "the local record of $n is removed; nothing at Fly.io was deleted: if the app $app still exists, delete it in Fly's dashboard (fly.io/dashboard), or with fly apps destroy $app signed in to the account that has it"; return 0; fi
  # Fly lists the app's Machines: the app is there for this account, and only rm (without --forget) deletes it
  [ "$forget" = 0 ] || die 2 "rm --forget: Fly.io lists the Machines of $app for the account signed in ($(fly_who_shown)), so $n is there; nothing deleted and the record is kept: ade-computer rm $n without --forget deletes $n"
  # up may have missed a volume (a create that failed late): without Fly's own list nothing is deleted
  vols="$(fly_volume_ids "$app")" || die 1 "fly could not list $app's volumes, one of which may exist and cost money; nothing deleted and the record is kept (ade-computer rm $n again)"
  # each Machine in the app must name this computer in its metadata (ade_computer=<name>), or nothing is deleted
  if [ -n "$ids" ]; then
    fly_owned "$n" "$app" "$ids"; case $? in 0) ;;
      2) die 1 "fly could not list $app's Machines; nothing deleted" ;;
      *) die 1 "the Machines of $app do not all name $n in their metadata (ade_computer=$n); nothing deleted (check it in Fly's dashboard)" ;; esac
  fi
  [ -n "$ids" ] || ! fly_made "$n" machine || ids="$(fly_get "$n" machine)"
  [ -n "$vols" ] || ! fly_made "$n" volume || vols="$(fly_get "$n" volume)"
  what="Remove the Fly computer $n? This deletes, at Fly.io:"
  for i in $ids; do what="$what the Machine $i,"; done
  for i in $vols; do what="$what the volume $i ($FLY_VOLUME: the home and everything in it),"; done
  what="$what and the app $app. Snapshots taken of the volume may stay at Fly.io until their retention ends."
  if [ "$yes" = 0 ]; then
    fly_has_tty || die 2 "rm asks first and there is no terminal to ask at; add --yes to delete $n's Machine, volume and app at Fly.io"
    fly_ask "$what Type yes:" || { say "nothing removed"; return 0; }
  else say "$what (--yes)"; fi
  fly_still "$n" "$app" "nothing deleted"
  for i in $ids; do fly_destroy 'machine not found|has already been destroyed' machine destroy --app="$app" --force -- "$i" ||
      die 1 "fly could not delete the Machine $i; nothing after it was deleted (ade-computer rm $n again)"
    [ "$(fly_get "$n" app)" != "$app" ] || [ "$i" != "$(fly_get "$n" machine)" ] || fly_unmark "$n" machine; done
  for i in $vols; do fly_destroy 'volume not found' volumes destroy --app="$app" --yes -- "$i" ||
      die 1 "fly could not delete the volume $i; the app $app is kept (ade-computer rm $n again)"
    [ "$(fly_get "$n" app)" != "$app" ] || [ "$i" != "$(fly_get "$n" volume)" ] || fly_unmark "$n" volume; done
  if ! fly_run apps destroy --yes -- "$app" < /dev/null > /dev/null; then
    # the delete may have worked and its answer been lost: forgotten only when Fly says it cannot find the app
    fly_gone "$app" || die 1 "fly could not delete the app $app, nor say that it is gone; the record is kept (ade-computer rm $n again, or Fly's dashboard)"
    lost=1
  fi
  if [ "$lost" = 1 ]; then what="fly could not say that it deleted the app $app, and Fly.io no longer shows the app $app to the account signed in ($(fly_who_shown)): look for it in Fly's dashboard (fly.io/dashboard), and delete it there if it is still there"
  else what="$n is removed from Fly.io: its Machine, its volume and its app"; fi
  fly_forget "$n" "$app" "$what"
  [ "$lost" = 0 ] || what="$what. $n's local record is removed"
  say "$what"; }
