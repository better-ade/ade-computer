#!/bin/bash
# PC18, PC21: .github/publish.sh with a fake docker that keeps the registries in a folder: what is published under which
# name, and what a second run, an old release or a registry that gives no answer does. A fake curl answers the check that
# the public version can be pulled without sign-in. No network and no Docker.
set -u
cd "$(dirname "$0")/.." || exit 1
TMP="$(mktemp -d "${TMPDIR:-/tmp}/ade-publish-test-XXXXXX")" || exit 1; trap 'rm -rf "$TMP"' EXIT
FAILS=0; fail() { echo "FAIL $T: $*"; FAILS=$((FAILS + 1)); }; pass() { echo "ok   $T"; }
P="$PWD/.github/publish.sh" G=ghcr.io/better-ade/ade-computer H=ghcr.io/better-ade/computer SECRET=gh-token-not-for-curl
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
# ghcr.io for someone who is not signed in: a token for anyone (none when $REG/no-token), then a manifest for that token,
# unless the package is private ($REG/private). Each call is one line of $REG/curl.
cat > "$TMP/bin/curl" <<'F'
#!/bin/bash
printf '%s\n' "$*" >> "$REG/curl"; url="" auth="" out=""
while [ $# -gt 0 ]; do case "$1" in -H) [ "${2%%:*}" = Authorization ] && auth="$2"; shift 2 ;; -o) out="$2"; shift 2 ;; -m) shift 2 ;; -*) shift ;; *) url="$1"; shift ;; esac; done
no() { echo "curl: (22) The requested URL returned error: $1" >&2; exit 22; }
case "$url" in
  https://ghcr.io/token\?scope=repository:*:pull) [ ! -e "$REG/no-token" ] || no 403; r="${url#*repository:}"; echo "{\"token\":\"anon-${r%:pull}\"}" ;;
  https://ghcr.io/v2/*/manifests/*) r="${url#https://ghcr.io/v2/}"; r="${r%/manifests/*}"; t="${url##*/}"
    [ "$auth" = "Authorization: Bearer anon-$r" ] || no 401; [ ! -e "$REG/private" ] || no 401
    [ -s "$REG/$(printf '%s' "ghcr.io/$r:$t" | tr '/:' '__')" ] || no 404
    echo '{"schemaVersion":2}' > "${out:-/dev/stdout}" ;;
  *) echo "unexpected: curl $url" >&2; exit 9 ;;
esac
F
chmod +x "$TMP/bin/docker" "$TMP/bin/curl"
( cd "$TMP/repo" && git init -q . && git -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m one && git tag v0.1.8 && git tag v0.1.9 ) || exit 1
reg() { REG="$(mktemp -d "$TMP/reg-XXXX")"; export REG; : > "$REG/written"; : > "$REG/curl"; }
put() { printf '%s\n' "${@:2}" > "$REG/$(printf '%s' "$1" | tr '/:' '__')"; }
got() { cat "$REG/$(printf '%s' "$1" | tr '/:' '__')" 2> /dev/null; }
run() { OUT="$(cd "$TMP/repo" && PATH="$TMP/bin:$PATH" V="$1" GITHUB_SHA="$2" GH_TOKEN="$SECRET" GITHUB_TOKEN="$SECRET" bash "$P" 2>&1)"; RC=$?; }
tested() { put "$G:$1-amd64" "linux/amd64 $1"; put "$G:$1-arm64" "linux/arm64 $1"; }

publish_new() { T=publish_new; local f0="$FAILS" n want
  reg; tested abc; run 0.1.9 abc; want="$(printf 'linux/amd64 abc\nlinux/arm64 abc')"
  [ "$RC" = 0 ] || fail "exit $RC: $OUT"
  for n in "$G:0.1.9" "$G:latest" "$H:0.1.9" "$H:latest"; do [ "$(got "$n")" = "$want" ] || fail "$n is not the two tested images: $(got "$n")"; done
  [ "$FAILS" = "$f0" ] && pass; }

publish_again() { T=publish_again; local f0="$FAILS"
  # the private copy is there, the public one's push failed the first time: the second run adds it, from the first one's image
  reg; put "$G:0.1.9" 'linux/amd64 first' 'linux/arm64 first'; tested abc; run 0.1.9 abc
  [ "$RC" = 0 ] && [ "$(got "$G:0.1.9" | head -1)" = 'linux/amd64 first' ] || fail "a published version was replaced (exit $RC): $OUT"
  [ "$(got "$H:0.1.9" | head -1)" = 'linux/amd64 first' ] || fail "the public package did not get the published version: $(got "$H:0.1.9")"
  grep -qx "$G:0.1.9" "$REG/written" && fail "the published version was written again"
  run 0.1.9 abc; [ "$RC" = 0 ] && [ "$(grep -cx "$H:0.1.9" "$REG/written")" = 1 ] || fail "a third run wrote the public version again"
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
  reg; put "$G:0.1.9" 'linux/amd64 half'; run 0.1.9 abc; [ "$RC" != 0 ] && [ ! -s "$REG/written" ] || fail "half a version went to the public package: $OUT"
  reg; run "" abc; [ "$RC" != 0 ] || fail "it runs without a version"
  [ "$FAILS" = "$f0" ] && pass; }

publish_private_stops() { T=publish_private_stops; local f0="$FAILS" u bad
  # GitHub makes a new package private: published, but nobody can pull it without sign-in, so publish stops and says what to do
  reg; tested abc; : > "$REG/private"; run 0.1.9 abc
  printf '%s\n' "$OUT" | grep -q "$H:0.1.9.*make the package public.*then run publish again" && [ "$RC" != 0 ] ||
    fail "a version nobody can pull without sign-in does not stop with what to do (exit $RC): $OUT"
  [ "$(got "$H:0.1.9" | head -1)" = 'linux/amd64 abc' ] || fail "the version was not published before the check: $(got "$H:0.1.9")"
  # the check: an anonymous token for pulling the public package, then the version's manifest (an OCI index), nothing more
  grep -qxF -e '-q -fsS -m 30 https://ghcr.io/token?scope=repository:better-ade/computer:pull' "$REG/curl" || fail "no anonymous token is asked for: $(cat "$REG/curl")"
  grep -F 'https://ghcr.io/v2/better-ade/computer/manifests/0.1.9' "$REG/curl" | grep -qF 'Accept: application/vnd.oci.image.index.v1+json' ||
    fail "the version's manifest is not asked for as an OCI index: $(cat "$REG/curl")"
  bad="$(grep -vE '^-q -fsS -m 30 (-o /dev/null -H Authorization: Bearer [^ ]+ -H Accept: [^ ]+(, [^ ]+)* )?https://ghcr\.io/(token\?scope=repository:better-ade/computer:pull|v2/better-ade/computer/manifests/0\.1\.9)$' "$REG/curl" || true)"
  [ -z "$bad" ] || fail "curl is called other than to read the public version: $bad"
  grep -qF "$SECRET" "$REG/curl" && fail "the check signs in with GitHub's token"
  # the owner makes it public and runs publish again: nothing published is written again, and it exits 0
  rm "$REG/private"; : > "$REG/written"; run 0.1.9 abc
  [ "$RC" = 0 ] || fail "a version anyone can pull does not exit 0 (exit $RC): $OUT"
  for u in "$G:0.1.9" "$H:0.1.9"; do grep -qx "$u" "$REG/written" && fail "$u was written again"; done
  # no token for someone not signed in is not a version anyone can pull either
  reg; tested abc; : > "$REG/no-token"; run 0.1.9 abc
  printf '%s\n' "$OUT" | grep -q 'make the package public' && [ "$RC" != 0 ] || fail "no anonymous token, yet it does not stop (exit $RC): $OUT"
  [ "$FAILS" = "$f0" ] && pass; }

publish_new; publish_again; publish_old; publish_stops; publish_private_stops
[ "$FAILS" = 0 ] && echo ok
