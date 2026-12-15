#!/bin/bash
# publish.sh: what the release's publish job runs, once the images of both architectures passed the image tests and the
# tag vVERSION is made. It builds nothing: it joins the two tested images (<commit>-amd64 and <commit>-arm64, on the
# private ghcr.io copy) into one name, and copies that to ghcr.io/better-ade/computer, the public one.
#   - a version that is already published is never replaced: a second run only adds what is missing
#   - :latest goes to the highest released version only, so running an old release again cannot move it back
#   - last, the public version must be pullable without sign-in. GitHub makes a new package private: until the owner
#     makes it public (by hand, once), this stops non-zero; run it again after that
# It reads V (the version), GITHUB_SHA and the repo's tags; docker is signed in to ghcr.io before it, curl never is.
set -eu
die() { echo "::error::$*"; exit 1; }
[ -n "${V:-}" ] && [ -n "${GITHUB_SHA:-}" ] || die "publish.sh needs V and GITHUB_SHA"
private=ghcr.io/better-ade/ade-computer public=ghcr.io/better-ade/computer
# there <image>: it is published (0) or not (1); when the registry gives no clear answer, stop
there() { local out; out="$(docker buildx imagetools inspect "$1" 2>&1)" && return 0
  printf '%s\n' "$out" | grep -Eqi 'not found|does not exist|manifest unknown' || die "cannot tell whether $1 is published: $out"
  return 1; }
join() { docker buildx imagetools create -t "$@"; }
# anyone <repo> <tag>: it can be pulled without sign-in: an anonymous token from ghcr.io/token, then the tag's manifest.
# -q: no ~/.curlrc, so nothing can add a sign-in
anyone() { local t
  t="$(curl -q -fsS -m 30 "https://ghcr.io/token?scope=repository:$1:pull" | sed -n 's/.*"token" *: *"\([^"]*\)".*/\1/p')"
  [ -n "$t" ] && curl -q -fsS -m 30 -o /dev/null -H "Authorization: Bearer $t" \
    -H 'Accept: application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json' \
    "https://ghcr.io/v2/$1/manifests/$2"; }
# whole <image>: it has linux/amd64 and linux/arm64
whole() { local have p
  have=" $(docker buildx imagetools inspect --format '{{range .Manifest.Manifests}}{{.Platform.OS}}/{{.Platform.Architecture}} {{end}}' "$1")"
  for p in linux/amd64 linux/arm64; do case "$have" in *" $p "*) ;; *) die "$1 has no $p" ;; esac; done; }

if there "$private:$V"; then echo "::notice::$private:$V is already published; it is kept"
else join "$private:$V" "$private:$GITHUB_SHA-amd64" "$private:$GITHUB_SHA-arm64"; fi
whole "$private:$V"
if there "$public:$V"; then echo "::notice::$public:$V is already published; it is kept"
else join "$public:$V" "$private:$V"; fi
whole "$public:$V"
newest="$(git tag -l 'v[0-9]*' | sort -V | tail -1)"
if [ "$newest" = "v$V" ]; then join "$private:latest" "$private:$V"; join "$public:latest" "$public:$V"
else echo "::notice::$newest is newer than v$V: latest stays"; fi
anyone "${public#ghcr.io/}" "$V" || die "$public:$V cannot be pulled without sign-in: make the package public" \
  "(https://github.com/orgs/better-ade/packages/container/computer/settings, Change visibility), then run publish again"
