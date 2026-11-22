#!/bin/bash
# PC1 static checks (no Docker): the image's pins, its two architectures and the CI that builds and publishes it.
# One function per acceptance criterion, named as the story names it; the last line is `ok` when every one passed.
set -u
cd "$(dirname "$0")/.." || exit 1
FAILS=0
fail() { echo "FAIL $T: $*"; FAILS=$((FAILS + 1)); }
pass() { echo "ok   $T"; }
D=image/Dockerfile; P=image/packages.txt; V=image/versions.env; I=image/install.sh
# the files that make the image (what a download or an apt install could hide in)
build_files() { echo "$D $I"; ls image/*.sh 2> /dev/null | grep -v "^$I\$"; }

static_pins() { T=static_pins; local n=0 f bad line f0="$FAILS"
  for f in "$D" "$P" "$V" "$I"; do [ -f "$f" ] || { fail "$f is missing"; return; }; done
  # the base: ubuntu:24.04 pinned by digest, and the only FROM
  [ "$(grep -c '^FROM ' "$D")" = 1 ] || fail "the Dockerfile has more or fewer than one FROM"
  grep -Eq '^FROM ubuntu:24\.04@sha256:[0-9a-f]{64}$' "$D" || fail "the base is not ubuntu:24.04@sha256:<digest>"
  # apt: one fixed list, one package per line
  bad="$(grep -Ev '^(#.*)?$' "$P" | grep -Ev '^[a-z0-9][a-z0-9.+-]*$' || true)"
  [ -z "$bad" ] || fail "packages.txt has a line that is not one package name: $bad"
  [ "$(grep -Evc '^(#.*)?$' "$P")" -gt 10 ] || fail "packages.txt is (nearly) empty"
  # the only apt install is the one that reads packages.txt, without recommended packages; nothing else installs from apt
  n="$(cat $(build_files) | grep -Ec 'apt(-get)? +(-[a-z-]+ +)*install')"
  [ "$n" = 1 ] || fail "$n apt installs in the build files; there must be exactly one (packages.txt)"
  grep -E 'apt-get +(-[a-z-]+ +)*install' "$I" | grep -q -- '--no-install-recommends' || fail "the apt install keeps recommended packages"
  grep -E 'apt-get +(-[a-z-]+ +)*install' "$I" | grep -q '"\${PKGS\[@\]}"' || fail "the apt install does not install PKGS"
  grep -Eq '^ *PKGS=\(\$\(apt_section "\$1"\)\)' "$I" && grep -Eq '^apt_section\(\).*"\$here/packages\.txt"' "$I" ||
    fail "PKGS is not read from packages.txt"
  for n in tools desktop; do grep -qx "# \[$n\]" "$P" || fail "packages.txt has no [$n] section"; done
  grep -Eq -- '--with-deps|install-deps' $(build_files) && fail "Playwright installs its own apt packages (--with-deps / install-deps)"
  # versions.env: NAME=value lines only; each tool's version; every sha256 is 64 hex
  bad="$(grep -Ev '^(#.*)?$' "$V" | grep -Ev '^[A-Z][A-Z0-9_]*(_amd64|_arm64)?=[A-Za-z0-9.@/:_-]+$' || true)"
  [ -z "$bad" ] || fail "versions.env has a line that is not NAME=value: $bad"
  for n in UBUNTU_DIGEST ADE_CLI_COMMIT ADE_CLI_SHA256 ADE_CLI_INSTALL_SHA256 CLAUDE_VERSION NODE_VERSION BUN_VERSION \
           GITLEAKS_VERSION PLAYWRIGHT_MCP_VERSION; do
    grep -q "^$n=" "$V" || fail "versions.env has no $n"; done
  grep -Eq '^ADE_CLI_COMMIT=[0-9a-f]{40}$' "$V" || fail "ADE_CLI_COMMIT is not a full commit id"
  bad="$(grep -E '_SHA256(_amd64|_arm64)?=' "$V" | grep -Ev '=[0-9a-f]{64}$' || true)"
  [ -z "$bad" ] || fail "a sha256 in versions.env is not 64 hex: $bad"
  grep -q "^UBUNTU_DIGEST=$(sed -n 's/^FROM ubuntu:24\.04@//p' "$D")\$" "$V" || fail "the FROM digest is not versions.env's UBUNTU_DIGEST"
  # nothing fetched and piped to a shell; no ADD from a URL; wget is not used
  grep -Eq '(curl|wget)[^|#]*\|[[:space:]]*(sudo[[:space:]]+)?(ba|z|da)?sh\b' $(build_files) && fail "something is piped to a shell"
  grep -Eqi '^ADD[[:space:]]+https?:' "$D" && fail "the Dockerfile ADDs a URL"
  grep -q 'wget' $(build_files) && fail "wget is used; every download goes through fetch"
  # every download goes through fetch(), which checks the sha256 before the file is used
  # (a curl to the container's own 127.0.0.1, the health check, downloads nothing)
  [ "$(cat $(build_files) | grep 'curl ' | grep -vc 'http://127\.0\.0\.1:')" = 1 ] || fail "curl is used outside fetch()"
  grep -Eq '^fetch\(\) \{.*curl .*--proto .=https.*sha256sum -c' "$I" || fail "fetch() does not take https only and check the sha256"
  while IFS= read -r line; do
    # fetch <url> <file> <sha256>: the url names a pinned version or commit, the sha256 comes from versions.env
    printf '%s\n' "$line" | grep -Eq '^ *fetch "https://[^"]*\$\{[A-Z_]+(_VERSION|_COMMIT)\}[^"]*" "[^"]+" "(\$\{?[A-Z_]+_SHA256\}?|\$\(sha [A-Z_]+\))"' ||
      fail "a download without its pinned version or sha256: $line"
  done < <(grep -E '^ *fetch ' "$I")
  # sha NAME takes NAME_SHA256_<arch>: each one it names is pinned for both architectures
  for n in $(grep -Eo '\$\(sha [A-Z_]+\)' "$I" | awk '{print $2}' | tr -d ')' | sort -u); do
    grep -Eq "^${n}_SHA256_amd64=" "$V" && grep -Eq "^${n}_SHA256_arm64=" "$V" || fail "sha $n has no pin for amd64 and arm64"; done
  [ "$(grep -Ec '^ *fetch ' "$I")" -ge 6 ] || fail "fewer downloads than the pinned tools (ade, install.sh, node, bun, gitleaks, claude)"
  # npm installs name their version from versions.env
  bad="$(grep -E 'npm +(-[a-z-]+ +)*(install|i) ' $(build_files) | grep -Ev '@\$\{[A-Z_]+_VERSION\}' || true)"
  [ -z "$bad" ] || fail "an npm install without a pinned version: $bad"
  [ "$FAILS" = "$f0" ] && pass; }

static_arch() { T=static_arch; local s other f0="$FAILS"
  [ -f "$I" ] && [ -f "$V" ] && [ -f "$D" ] || { fail "the image files are missing"; return; }
  # the architecture comes from dpkg inside the build, and only amd64 and arm64 are known
  grep -q 'dpkg --print-architecture' "$I" || fail "install.sh does not read the architecture from dpkg"
  grep -Eq 'amd64\) ' "$I" && grep -Eq 'arm64\) ' "$I" || fail "install.sh does not name both amd64 and arm64"
  grep -Eq '\*\) .*exit' "$I" || fail "install.sh does not stop on an architecture it has no pins for"
  # each architecture-specific sha256 has its twin for the other architecture
  for s in $(grep -Eo '^[A-Z0-9_]+_SHA256_(amd64|arm64)=' "$V" | tr -d '='); do
    case "$s" in *_amd64) other="${s%_amd64}_arm64" ;; *) other="${s%_arm64}_amd64" ;; esac
    grep -q "^$other=" "$V" || fail "$s has no $other"; done
  [ "$(grep -Ec '_SHA256_(amd64|arm64)=' "$V")" -ge 8 ] || fail "fewer architecture pins than node, bun, gitleaks and claude need"
  # the Dockerfile itself is the same for both: no platform and no architecture name in it
  grep -Eiq -- '--platform|x86_64|amd64|aarch64|arm64' "$D" && fail "the Dockerfile names a platform or an architecture"
  # CI (a private repo: minutes count) builds linux/amd64 on its Ubuntu runner through the image tests; the release
  # builds and publishes both architectures from the same Dockerfile
  grep -q 'ADE_COMPUTER_IMAGE_TESTS=1' .github/workflows/ci.yml || fail "CI does not build the image"
  grep -Eq 'ubuntu-[0-9.]+-arm|linux/arm64' .github/workflows/ci.yml && fail "CI builds a second architecture (one, amd64, on a private repo)"
  grep -q 'linux/amd64,linux/arm64' .github/workflows/release.yml || fail "the release does not publish both architectures"
  [ "$FAILS" = "$f0" ] && pass; }

static_ci() { T=static_ci; local c=.github/workflows/ci.yml r=.github/workflows/release.yml f0="$FAILS"
  [ -f "$c" ] && [ -f "$r" ] || { fail "a workflow is missing"; return; }
  grep -Eq '^  pull_request:' "$c" || fail "ci does not run on pull requests"
  grep -q 'uses: better-ade/.github/.github/workflows/verify.yml@v1' "$c" || fail "ci does not call the shared verify workflow at v1"
  grep -q 'command: "ADE_COMPUTER_IMAGE_TESTS=1 bash tests/run.sh"' "$c" || fail "ci's command does not set ADE_COMPUTER_IMAGE_TESTS=1"
  grep -Eq 'runs-on: ubuntu-[0-9]' "$c" || fail "ci does not name an Ubuntu runner"
  grep -Eq 'runs-on: (macos|windows)' "$c" "$r" && fail "a job runs on a runner that is not Ubuntu"
  # ci never publishes
  grep -Eq 'ghcr\.io|docker login|--push|push: true|packages: write' "$c" && fail "ci can publish an image"
  # publishing: only the release workflow, never from a pull request, only for the tag the release made at this commit
  grep -q 'ghcr.io/better-ade/ade-computer' "$r" || fail "the release does not publish ghcr.io/better-ade/ade-computer"
  grep -Eq 'pull_request' "$r" && fail "the release workflow runs on pull requests"
  grep -Eq '^  push: \{ branches: \[main\], paths: \[VERSION\] \}' "$r" || fail "the release does not run only on a VERSION change on main"
  grep -q 'needs: release' "$r" || fail "publishing does not wait for the release"
  grep -q "if: github.ref == 'refs/heads/main'" "$r" || fail "publishing is not held to main"
  grep -q 'git rev-list -n 1 "v$V"' "$r" && grep -q '"$GITHUB_SHA"' "$r" || fail "publishing does not check that the released tag is this commit"
  grep -q 'packages: write' "$r" || fail "the publish job has no packages: write"
  # the package stays private: nothing changes its visibility
  grep -Eqi 'visibility|/packages/.*public' "$r" && fail "the release changes the package's visibility"
  [ "$(grep -c 'packages: write' "$r")" = 1 ] || fail "packages: write is given more than once"
  ls .github/workflows/ | grep -Ev '^(ci|release)\.yml$' | grep -q . && fail "a workflow other than ci and release exists"
  # every action is pinned by commit
  grep -E '^ *- uses: |^ *uses: [a-z]' "$c" "$r" | grep -v 'better-ade/.github/' | grep -Evq '@[0-9a-f]{40}' && fail "an action is not pinned by commit"
  [ "$FAILS" = "$f0" ] && pass; }

# install_script_alone (static half; the real run is in test_image.sh): the Dockerfile installs only through
# image/install.sh, whose two parts a plain Ubuntu machine runs too
install_script_alone() { T=install_script_alone; local f0="$FAILS" bad f
  [ -f "$D" ] && [ -f "$I" ] || { fail "the image files are missing"; return; }
  bad="$(grep -E '^RUN ' "$D" | grep -Ev '^RUN (ADE_COMPUTER_IMAGE=1 )?bash /usr/local/lib/ade-computer/install\.sh --(tools|desktop)$' || true)"
  [ -z "$bad" ] || fail "the Dockerfile runs something other than install.sh: $bad"
  grep -Eq '^RUN bash /usr/local/lib/ade-computer/install\.sh --desktop$' "$D" && grep -Eq '^RUN ADE_COMPUTER_IMAGE=1 bash /usr/local/lib/ade-computer/install\.sh --tools$' "$D" ||
    fail "the Dockerfile does not run both parts"
  grep -Eq '^(ADD|ARG) ' "$D" && fail "the Dockerfile has an ADD or an ARG"
  bad="$(grep -E '^COPY ' "$D" | grep -Ev '^COPY ([a-z]+\.(sh|txt|env) )+/usr/local/lib/ade-computer/$' || true)"
  [ -z "$bad" ] || fail "the Dockerfile copies something other than the image's files: $bad"
  grep -Eiq '\b(apt|apt-get|curl|wget|dpkg|npm|pip|useradd)\b' <(grep -Ev '^#' "$D") && fail "the Dockerfile installs something itself"
  # every file the script installs from its folder is one the Dockerfile copies, and is in the repo
  for f in $(grep -Eo '\$here/[a-z]+\.(sh|txt|env)' "$I" | sed 's|\$here/||' | sort -u); do
    [ -f "image/$f" ] || fail "install.sh uses image/$f, which is missing"
    grep -E '^COPY ' "$D" | grep -qw "$f" || fail "the Dockerfile does not copy $f"; done
  grep -q 'id -u)" = 0' "$I" || fail "install.sh does not insist on root"
  grep -q 'DEBIAN_FRONTEND=noninteractive' "$I" || fail "install.sh can ask a question"
  # outside the image build no user is removed
  grep -E 'userdel' "$I" | grep -qv 'ADE_COMPUTER_IMAGE:-}" = 1' && fail "install.sh can remove a user outside the image build"
  [ "$FAILS" = "$f0" ] && pass; }

static_pins; static_arch; static_ci; install_script_alone
[ "$FAILS" = 0 ] && echo ok
