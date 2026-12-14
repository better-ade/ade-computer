#!/bin/bash
# publish.sh: what the release's publish job runs, once the images of both architectures passed the image tests and the
# tag vVERSION is made. It builds nothing: it joins the two tested images (<commit>-amd64 and <commit>-arm64, on the
# private ghcr.io copy) into one name, and copies that to Docker Hub, the public one.
#   - a version that is already published is never replaced: a second run only adds what is missing
#   - :latest goes to the highest released version only, so running an old release again cannot move it back
# It reads V (the version), GITHUB_SHA and the repo's tags; docker is signed in to both registries before it.
set -eu
die() { echo "::error::$*"; exit 1; }
[ -n "${V:-}" ] && [ -n "${GITHUB_SHA:-}" ] || die "publish.sh needs V and GITHUB_SHA"
private=ghcr.io/better-ade/ade-computer public=docker.io/betterade/ade-computer
# there <image>: it is published (0) or not (1); when the registry gives no clear answer, stop
there() { local out; out="$(docker buildx imagetools inspect "$1" 2>&1)" && return 0
  printf '%s\n' "$out" | grep -Eqi 'not found|does not exist|manifest unknown' || die "cannot tell whether $1 is published: $out"
  return 1; }
join() { docker buildx imagetools create -t "$@"; }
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
