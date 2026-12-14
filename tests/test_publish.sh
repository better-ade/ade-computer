#!/bin/bash
# PC18: .github/publish.sh with a fake docker that keeps the registries in a folder: what is published under which name,
# and what a second run, an old release or a registry that gives no answer does. No network and no Docker.
set -u
cd "$(dirname "$0")/.." || exit 1
TMP="$(mktemp -d "${TMPDIR:-/tmp}/ade-publish-test-XXXXXX")" || exit 1; trap 'rm -rf "$TMP"' EXIT
FAILS=0; fail() { echo "FAIL $T: $*"; FAILS=$((FAILS + 1)); }; pass() { echo "ok   $T"; }
P="$PWD/.github/publish.sh" G=ghcr.io/better-ade/ade-computer H=docker.io/betterade/ade-computer
mkdir -p "$TMP/bin" "$TMP/repo"
# one file per name, holding one line per architecture: `<os/arch> <whose build>`
cat > "$TMP/bin/docker" <<'F'
#!/bin/bash
f() { printf '%s/%s' "$REG" "$(printf '%s' "$1" | tr '/:' '__')"; }
[ "$1 $2" = "buildx imagetools" ] || { echo "unexpected: docker $*" >&2; exit 9; }; shift 2
case "$1" in
  inspect) fmt=""; [ "$2" = --format ] && { fmt=1; shift 2; }
    [ ! -e "$REG/down" ] || { echo "ERROR: dial tcp: i/o timeout" >&2; exit 1; }
    [ -s "$(f "$2")" ] || { echo "ERROR: $2: not found" >&2; exit 1; }
    [ -z "$fmt" ] || { cut -d' ' -f1 "$(f "$2")" | tr '\n' ' '; echo; } ;;
  create) [ "$2" = -t ] || exit 9; to="$3"; shift 3; for s in "$@"; do [ -s "$(f "$s")" ] || { echo "ERROR: $s: not found" >&2; exit 1; }; cat "$(f "$s")"; done > "$REG/new"
    mv "$REG/new" "$(f "$to")"; echo "$to" >> "$REG/written" ;;
esac
F
chmod +x "$TMP/bin/docker"
( cd "$TMP/repo" && git init -q . && git -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m one && git tag v0.1.8 && git tag v0.1.9 ) || exit 1
reg() { REG="$(mktemp -d "$TMP/reg-XXXX")"; export REG; : > "$REG/written"; }
put() { printf '%s\n' "${@:2}" > "$REG/$(printf '%s' "$1" | tr '/:' '__')"; }
got() { cat "$REG/$(printf '%s' "$1" | tr '/:' '__')" 2> /dev/null; }
run() { OUT="$(cd "$TMP/repo" && PATH="$TMP/bin:$PATH" V="$1" GITHUB_SHA="$2" bash "$P" 2>&1)"; RC=$?; }
tested() { put "$G:$1-amd64" "linux/amd64 $1"; put "$G:$1-arm64" "linux/arm64 $1"; }

publish_new() { T=publish_new; local f0="$FAILS" n want
  reg; tested abc; run 0.1.9 abc; want="$(printf 'linux/amd64 abc\nlinux/arm64 abc')"
  [ "$RC" = 0 ] || fail "exit $RC: $OUT"
  for n in "$G:0.1.9" "$G:latest" "$H:0.1.9" "$H:latest"; do [ "$(got "$n")" = "$want" ] || fail "$n is not the two tested images: $(got "$n")"; done
  [ "$FAILS" = "$f0" ] && pass; }

publish_again() { T=publish_again; local f0="$FAILS"
  # the private copy is there, Docker Hub's push failed the first time: the second run adds it, from the first one's image
  reg; put "$G:0.1.9" 'linux/amd64 first' 'linux/arm64 first'; tested abc; run 0.1.9 abc
  [ "$RC" = 0 ] && [ "$(got "$G:0.1.9" | head -1)" = 'linux/amd64 first' ] || fail "a published version was replaced (exit $RC): $OUT"
  [ "$(got "$H:0.1.9" | head -1)" = 'linux/amd64 first' ] || fail "Docker Hub did not get the published version: $(got "$H:0.1.9")"
  grep -qx "$G:0.1.9" "$REG/written" && fail "the published version was written again"
  run 0.1.9 abc; [ "$RC" = 0 ] && [ "$(grep -cx "$H:0.1.9" "$REG/written")" = 1 ] || fail "a third run wrote Docker Hub's version again"
  [ "$FAILS" = "$f0" ] && pass; }

publish_old() { T=publish_old; local f0="$FAILS"
  reg; tested old; put "$G:latest" 'linux/amd64 new' 'linux/arm64 new'; put "$H:latest" 'linux/amd64 new' 'linux/arm64 new'; run 0.1.8 old
  [ "$RC" = 0 ] && [ -n "$(got "$H:0.1.8")" ] || fail "an old version that was missing is not published (exit $RC): $OUT"
  [ "$(got "$H:latest" | head -1)" = 'linux/amd64 new' ] && [ "$(got "$G:latest" | head -1)" = 'linux/amd64 new' ] || fail "an old release moved latest back"
  [ "$FAILS" = "$f0" ] && pass; }

publish_stops() { T=publish_stops; local f0="$FAILS"
  # a registry that gives no answer is not "not published"; an architecture that is missing is never published
  reg; tested abc; : > "$REG/down"; run 0.1.9 abc; [ "$RC" != 0 ] && [ ! -s "$REG/written" ] || fail "it published although the registry gave no answer: $OUT"
  reg; put "$G:abc-amd64" 'linux/amd64 abc'; run 0.1.9 abc; [ "$RC" != 0 ] && [ ! -s "$REG/written" ] || fail "it published without the arm64 image: $OUT"
  reg; put "$G:0.1.9" 'linux/amd64 half'; run 0.1.9 abc; [ "$RC" != 0 ] && [ ! -s "$REG/written" ] || fail "half a version went to Docker Hub: $OUT"
  reg; run "" abc; [ "$RC" != 0 ] || fail "it runs without a version"
  [ "$FAILS" = "$f0" ] && pass; }

publish_new; publish_again; publish_old; publish_stops
[ "$FAILS" = 0 ] && echo ok
