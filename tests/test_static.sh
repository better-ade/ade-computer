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
pin() { sed -n "s/^$1=//p" "$V"; }
# older <a> <b>: version a (x.y.z) is older than version b
older() { [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -t. -k1,1n -k2,2n -k3,3n | head -1)" = "$1" ]; }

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
  # two apt installs: the packages of packages.txt, and a fetched .deb (apt_local: a simulation first refuses anything
  # it would add); dpkg -i is not used (a failed one leaves apt broken)
  n="$(cat $(build_files) | grep -E 'apt(-get)? +(-[a-z-]+ +)*install' | grep -vc 'install -s ')"
  [ "$n" = 2 ] || fail "$n apt installs in the build files; there must be two (packages.txt, and apt_local)"
  grep -q 'needs packages that are not in packages.txt' "$I" && grep -q "apt-get install -s -q --no-install-recommends \"\$1\"" "$I" ||
    fail "apt_local does not refuse a package whose dependencies are not in packages.txt"
  grep -Eq 'dpkg +(-[a-z-]+ +)*-i' $(build_files) && fail "dpkg -i is used"
  grep -E 'apt-get +(-[a-z-]+ +)*install' "$I" | grep -q -- '--no-install-recommends' || fail "the apt install keeps recommended packages"
  grep -E 'apt-get +(-[a-z-]+ +)*install' "$I" | grep -q '"\${PKGS\[@\]}"' || fail "the apt install does not install PKGS"
  grep -Eq '^ *PKGS=\(\$\(apt_section "\$1"\)\)' "$I" && grep -Eq '^apt_section\(\).*"\$here/packages\.txt"' "$I" ||
    fail "PKGS is not read from packages.txt"
  for n in tools desktop; do grep -qx "# \[$n\]" "$P" || fail "packages.txt has no [$n] section"; done
  grep -Eq -- '--with-deps|install-deps' $(build_files) && fail "Playwright installs its own apt packages (--with-deps / install-deps)"
  # versions.env: NAME=value lines only (an npm integrity, sha512-<base64>, may hold + and =); each tool's version;
  # every sha256 is 64 hex
  bad="$(grep -Ev '^(#.*)?$' "$V" | grep -Ev '^[A-Z][A-Z0-9_]*(_amd64|_arm64)?=[A-Za-z0-9.@/:_-]+$|^[A-Z][A-Z0-9_]*_INTEGRITY=sha512-[A-Za-z0-9+/]+={0,2}$' || true)"
  [ -z "$bad" ] || fail "versions.env has a line that is not NAME=value: $bad"
  for n in UBUNTU_DIGEST ADE_COMPUTER_VERSION ADE_CLI_VERSION ADE_CLI_SHA256 ADE_CLI_RELEASE_SHA256 ADE_CLI_INSTALL_SHA256 CLAUDE_VERSION NODE_VERSION BUN_VERSION \
           GITLEAKS_VERSION PLAYWRIGHT_MCP_VERSION GEMINI_CLI_VERSION GEMINI_CLI_INTEGRITY ADE_TERMINAL_VERSION; do
    grep -q "^$n=" "$V" || fail "versions.env has no $n"; done
  # ade-cli: a release tag, its ade checked against its release.json too; the marker's version is this repo's
  grep -Eq '^ADE_CLI_VERSION=[0-9]+\.[0-9]+\.[0-9]+$' "$V" || fail "ADE_CLI_VERSION is not a release version"
  grep -q 'releases/download/v${ADE_CLI_VERSION}/release.json' "$I" && grep -q 'releases/download/v${ADE_CLI_VERSION}/ade"' "$I" || fail "ade does not come from its release"
  grep -q 'does not name the pinned ade' "$I" || fail "ade is not checked against its release.json"
  grep -q "^ADE_COMPUTER_VERSION=$(tr -d ' \n' < VERSION)\$" "$V" || fail "ADE_COMPUTER_VERSION is not VERSION ($(tr -d ' \n' < VERSION))"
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
  grep -q '{ arch: amd64, on: ubuntu-24.04 }' .github/workflows/release.yml && grep -q '{ arch: arm64, on: ubuntu-24.04-arm }' .github/workflows/release.yml ||
    fail "the release does not build each architecture on a machine of its own"
  [ "$FAILS" = "$f0" ] && pass; }

static_ci() { T=static_ci; local c=.github/workflows/ci.yml r=.github/workflows/release.yml f0="$FAILS"
  [ -f "$c" ] && [ -f "$r" ] || { fail "a workflow is missing"; return; }
  grep -Eq '^  pull_request:' "$c" || fail "ci does not run on pull requests"
  grep -q 'uses: better-ade/.github/.github/workflows/verify.yml@v1' "$c" || fail "ci does not call the shared verify workflow at v1"
  grep -q 'command: "ADE_COMPUTER_IMAGE_TESTS=1 bash tests/run.sh"' "$c" || fail "ci's command does not set ADE_COMPUTER_IMAGE_TESTS=1"
  grep -Eq 'runs-on: ubuntu-[0-9]' "$c" || fail "ci does not name an Ubuntu runner"
  grep -Eq 'runs-on: (macos|windows)' "$c" "$r" && fail "a job runs on a runner that is not Ubuntu"
  # ci never publishes
  grep -Eq 'ghcr\.io|docker\.io|DOCKERHUB|docker login|--push|push: true|packages: write' "$c" && fail "ci can publish an image"
  # publishing: only the release workflow, never from a pull request, only for the tag the release made at this commit
  grep -q 'ghcr.io/better-ade/ade-computer' "$r" || fail "the release does not publish ghcr.io/better-ade/ade-computer"
  grep -Eq 'pull_request' "$r" && fail "the release workflow runs on pull requests"
  grep -Eq '^  push: \{ branches: \[main\], paths: \[VERSION\] \}' "$r" || fail "the release does not run only on a VERSION change on main"
  grep -q "if: github.ref == 'refs/heads/main'" "$r" || fail "the release is not held to main"
  grep -q 'git rev-list -n 1 "v$V"' "$r" && grep -q '"$GITHUB_SHA"' "$r" || fail "publishing does not check that the released tag is this commit"
  grep -q 'packages: write' "$r" || fail "the publish job has no packages: write"
  # visibility is the owner's, set by hand once: the release never changes it (publish.sh only checks the public one)
  grep -Eqi 'visibility|/packages/.*public' "$r" && fail "the release changes the package's visibility"
  [ "$(grep -c 'packages: write' "$r")" = 2 ] && [ "$(grep -c 'contents: write' "$r")" = 1 ] && grep -qx 'permissions: { contents: read }' "$r" ||
    fail "packages: write is not for image and publish alone, or contents: write not for release alone"
  # the image outgrew a stock runner's disk: each job that builds it frees the disk first
  local free='sudo rm -rf /usr/share/dotnet /usr/local/lib/android /opt/ghc /opt/hostedtoolcache/CodeQL'
  grep -qF "setup: \"$free" "$c" || fail "ci does not free the runner's disk before the image tests"
  awk -v f="$free" '/^  image:/ { p = 1 } p && index($0, f) && !d { d = NR } p && /ADE_COMPUTER_IMAGE_TESTS=1/ { b = NR }
    END { exit !(d && b && d < b) }' "$r" || fail "the release does not free the runner's disk before it builds"
  ls .github/workflows/ | grep -Ev '^(ci|release)\.yml$' | grep -q . && fail "a workflow other than ci and release exists"
  # every action is pinned by commit
  grep -E '^ *- uses: |^ *uses: [a-z]' "$c" "$r" | grep -v 'better-ade/.github/.*/verify.yml@v1$' | grep -Evq '@[0-9a-f]{40}' && fail "an action is not pinned by commit"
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
  bad="$(grep -E '^COPY ' "$D" | grep -Ev '^COPY ([a-z-]+\.(sh|txt|env|py) )+/usr/local/lib/ade-computer/$' || true)"
  [ -z "$bad" ] || fail "the Dockerfile copies something other than the image's files: $bad"
  grep -Eiq '\b(apt|apt-get|curl|wget|dpkg|npm|pip|useradd)\b' <(grep -Ev '^#' "$D") && fail "the Dockerfile installs something itself"
  # every file the script installs from its folder is one the Dockerfile copies, and is in the repo
  for f in $(grep -Eo '\$here/[a-z-]+\.(sh|txt|env|py)' "$I" | sed 's|\$here/||' | sort -u); do
    [ -f "image/$f" ] || fail "install.sh uses image/$f, which is missing"
    grep -E '^COPY ' "$D" | grep -qw "$f" || fail "the Dockerfile does not copy $f"; done
  grep -q 'id -u)" = 0' "$I" || fail "install.sh does not insist on root"
  grep -q 'DEBIAN_FRONTEND=noninteractive' "$I" || fail "install.sh can ask a question"
  # outside the image build no user is removed
  grep -q '^IMAGE=0; \[ "\${ADE_COMPUTER_IMAGE:-}" = 1 \] && IMAGE=1$' "$I" || fail "IMAGE does not come from ADE_COMPUTER_IMAGE=1 alone"
  grep -E 'userdel' "$I" | grep -qv '\[ "\$IMAGE" = 1 \]' && fail "install.sh can remove a user outside the image build"
  [ "$FAILS" = "$f0" ] && pass; }

# PC16: one computer holds one engagement or several. The README says so, and what they share, and not "one per" anything.
many_engagements() { T=many_engagements; local f0="$FAILS" t; t="$(tr '\n' ' ' < README.md | tr -s ' ')"
  printf '%s' "$t" | grep -q 'One computer holds one engagement or several' || fail "the README does not say one computer holds several engagements"
  printf '%s' "$t" | grep -q 'share its user, files, sign-ins and network' || fail "the README does not say what engagements in one computer share"
  ! printf '%s' "$t" | grep -qi 'per project or per task' || fail "the README says a computer is per project or per task"
  [ "$FAILS" = "$f0" ] && pass; }

# PC6: today's ADE and the Gemini CLI. ade-cli, Claude Code and the ADE terminal are no older than PC6's pins (ade-cli
# 0.2.22 has the provider setup and `ade keys`); every tool's version has its sha256 or, from npm, its integrity; the
# Gemini CLI comes as the registry's tarball at the pin, checked against the pinned integrity (how it is then installed:
# image_has_gemini below); in the image its updater, its update check and its usage statistics are off, with the keys
# its docs give for that version; the README and the CHANGELOG name the pins.
pins_current() { T=pins_current; local f0="$FAILS" n v floor bad pk ck VER
  [ -f "$V" ] && [ -f "$I" ] || { fail "the image files are missing"; return; }
  VER="$(tr -d ' \n' < VERSION)"
  while read -r n floor; do
    v="$(pin "$n")"
    printf '%s\n' "$v" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || { fail "$n is not a release version: '$v'"; continue; }
    ! older "$v" "$floor" || fail "$n is $v, older than $floor"
  done <<'EOF'
ADE_CLI_VERSION 0.2.26
CLAUDE_VERSION 2.1.332
ADE_TERMINAL_VERSION 0.47.0
ADE_COMPUTER_VERSION 0.1.15
VSCODIUM_VERSION 1.143.17232
EOF
  # PC18: the browser's version is Chromium's four numbers and the build's own, and it is at least PC18's Chromium
  for n in CHROMIUM_VERSION CHROMIUM_RELEASE; do pin "$n" | grep -Eq '^[0-9]+(\.[0-9]+){3}-[0-9]+$' || fail "$n is not <Chromium's version>-<build>: '$(pin "$n")'"; done
  v="$(pin CHROMIUM_VERSION)"; [ "${v%%.*}" -ge 159 ] 2> /dev/null || fail "CHROMIUM_VERSION is $v, older than 159"
  # every tool's version has its hash (this repo's own version has none; the Playwright MCP is checked by npm against
  # the registry only, as PC1 made it)
  for n in $(grep -Eo '^[A-Z0-9_]+_VERSION=' "$V" | sed 's/_VERSION=$//'); do
    case "$n" in ADE_COMPUTER|PLAYWRIGHT_MCP) continue ;; esac
    grep -Eq "^${n}_(SHA256|SHA256_amd64|INTEGRITY)=" "$V" || fail "$n has a version but no sha256 or integrity"; done
  # PC12: the ADE terminal has one sha256 per architecture, as the other per-arch pins; the single one is gone
  grep -q '^ADE_TERMINAL_SHA256=' "$V" && fail "versions.env still has the single ADE_TERMINAL_SHA256"
  for n in amd64 arm64; do grep -Eq "^CLAUDE_SHA256_$n=[0-9a-f]{64}\$" "$V" || fail "CLAUDE_SHA256_$n is not a sha256"
    grep -Eq "^ADE_TERMINAL_SHA256_$n=[0-9a-f]{64}\$" "$V" || fail "ADE_TERMINAL_SHA256_$n is not a sha256"; done
  # the ADE terminal's file name in its release, at the pin, for this architecture, checked against that one's sha256
  grep -qF 'releases/download/v${ADE_TERMINAL_VERSION}/Better.Terminal_${ADE_TERMINAL_VERSION}_${ARCH}.deb" "$t/ade-terminal.deb" "$(sha ADE_TERMINAL)"' "$I" ||
    fail "the ADE terminal is not fetched as Better.Terminal_<version>_<arch>.deb with \$(sha ADE_TERMINAL)"
  # the Gemini CLI: an exact version and npm's sha512 integrity
  grep -Eq '^GEMINI_CLI_VERSION=[0-9]+\.[0-9]+\.[0-9]+$' "$V" || fail "GEMINI_CLI_VERSION is not an exact release version"
  grep -Eq '^GEMINI_CLI_INTEGRITY=sha512-[A-Za-z0-9+/]{86}==$' "$V" || fail "GEMINI_CLI_INTEGRITY is not npm's sha512 integrity"
  grep -Eq '^integrity\(\) \{ python3 -c .*"sha512-" \+ base64\.b64encode\(hashlib\.sha512\(' "$I" || fail "install.sh has no integrity() that takes a file's sha512 as npm writes it"
  pk="$(grep -n 'npm pack .*--pack-destination "\$t/gemini" "@google/gemini-cli@\${GEMINI_CLI_VERSION}"' "$I" | head -1 | cut -d: -f1)"
  ck="$(grep -n '\[ "\$(integrity "\$t/gemini/google-gemini-cli-\${GEMINI_CLI_VERSION}\.tgz")" = "\$GEMINI_CLI_INTEGRITY" \] ||' "$I" | head -1 | cut -d: -f1)"
  [ -n "$pk" ] || fail "the Gemini CLI's tarball is not fetched by npm at GEMINI_CLI_VERSION"
  [ -n "$ck" ] && grep -q 'does not match its pinned integrity' "$I" || fail "the Gemini CLI's tarball is not checked against GEMINI_CLI_INTEGRITY"
  [ -n "$pk" ] && [ -n "$ck" ] && { [ "$pk" -lt "$ck" ] || fail "the Gemini CLI's tarball is checked before it is fetched"; }
  # its settings: the system file (it overrides every user's and project's), image only, the keys of the pinned version's docs
  grep -q 'if \[ "\$IMAGE" = 1 \]' "$I" && sed -n '/^  if \[ "\$IMAGE" = 1 \]; then$/,/^  fi$/p' "$I" | grep -q '/etc/gemini-cli/settings\.json' ||
    fail "the Gemini CLI's settings are not written in the image-only part"
  for n in '"enableAutoUpdate": false' '"enableAutoUpdateNotification": false' '"usageStatisticsEnabled": false'; do
    grep -q "$n" "$I" || fail "the Gemini CLI's settings lack $n"; done
  grep -q "github.com/google-gemini/gemini-cli/blob/v$(pin GEMINI_CLI_VERSION)/docs/reference/configuration.md" "$I" ||
    fail "install.sh does not name the configuration docs of Gemini CLI v$(pin GEMINI_CLI_VERSION)"
  # the version, and the docs naming the pins
  grep -q "^## $VER\$" CHANGELOG.md || fail "CHANGELOG.md has no entry for $VER"
  grep -q "^Status: version \`$VER\`" README.md || fail "README's status does not name version $VER"
  bad="$(grep -Eo 'ade-computer:[0-9]+\.[0-9]+\.[0-9]+' README.md | grep -v ":$VER\$" || true)"; [ -z "$bad" ] || fail "README names another image version: $bad"
  grep -q "ade-cli's release v$(pin ADE_CLI_VERSION)" README.md || fail "README does not name ade-cli's release v$(pin ADE_CLI_VERSION)"
  bad="$(grep -Eo "release v[0-9]+\.[0-9]+\.[0-9]+" README.md | grep -v "v$(pin ADE_CLI_VERSION)\$" || true)"; [ -z "$bad" ] || fail "README names another ade-cli release: $bad"
  grep -q 'Gemini CLI' README.md || fail "README does not say the image has the Gemini CLI"
  [ "$FAILS" = "$f0" ] && pass; }

# image_has_gemini (static half; the real run is in test_image.sh): npm only fetches the Gemini CLI's tarball (npm pack)
# and never installs it: npm install fetched keytar's and node-pty's native files from the registry, unpinned, even
# with --omit=optional. The tarball is checked against the pinned integrity, unpacked with tar as it is, and its file
# list is kept (/usr/local/share/ade-computer/gemini-cli.files) for the image test; gemini on PATH is its own bin.
image_has_gemini() { T=image_has_gemini; local f0="$FAILS" bad block pk ck xk lk
  [ -f "$I" ] || { fail "the image files are missing"; return; }
  bad="$(cat $(build_files) | grep -E 'npm +(-[a-z-]+ +)*(install|i|ci)( |$)' | grep -i 'gemini' || true)"
  [ -z "$bad" ] || fail "npm installs the Gemini CLI: $bad"
  block="$(sed -n '/if ! have "gemini-cli-\$GEMINI_CLI_VERSION"; then$/,/done_ "gemini-cli-\$GEMINI_CLI_VERSION"; fi$/p' "$I")"
  [ -n "$block" ] || { fail "install.sh has no Gemini CLI install behind have/done_ gemini-cli-\$GEMINI_CLI_VERSION"; return; }
  # each command of the block (split at ; & |): the only npm commands are npm pack and npm cache clean
  bad="$(printf '%s\n' "$block" | tr ';&|' '\n\n\n' | grep -E '(^|[[:space:](])npm ' | grep -Ev '^ *npm pack |^ *npm cache clean ' || true)"
  [ -z "$bad" ] || fail "the Gemini CLI's install runs npm for more than npm pack and its cache: $bad"
  pk="$(grep -n 'npm pack .*--pack-destination "\$t/gemini" "@google/gemini-cli@\${GEMINI_CLI_VERSION}"' "$I" | head -1 | cut -d: -f1)"
  ck="$(grep -n '\[ "\$(integrity "\$t/gemini/google-gemini-cli-\${GEMINI_CLI_VERSION}\.tgz")" = "\$GEMINI_CLI_INTEGRITY" \] ||' "$I" | head -1 | cut -d: -f1)"
  xk="$(grep -n '^ *tar -xzf "\$t/gemini/google-gemini-cli-\${GEMINI_CLI_VERSION}\.tgz" -C "\$p" --strip-components=1 --no-same-owner$' "$I" | head -1 | cut -d: -f1)"
  lk="$(grep -n '^ *tar -tzf "\$t/gemini/google-gemini-cli-\${GEMINI_CLI_VERSION}\.tgz" | .*> /usr/local/share/ade-computer/gemini-cli\.files$' "$I" | head -1 | cut -d: -f1)"
  [ -n "$xk" ] || fail "the checked tarball is not unpacked with tar (tar -xzf ... -C \"\$p\" --strip-components=1 --no-same-owner)"
  [ -n "$lk" ] || fail "the tarball's file list is not written to /usr/local/share/ade-computer/gemini-cli.files"
  [ -n "$pk" ] && [ -n "$ck" ] && [ -n "$xk" ] && [ -n "$lk" ] && { [ "$pk" -lt "$ck" ] && [ "$ck" -lt "$xk" ] && [ "$xk" -lt "$lk" ] ||
    fail "not in the order npm pack, the integrity check, tar -x, the file list (lines $pk $ck $xk $lk)"; }
  printf '%s\n' "$block" | grep -q '^ *p=/usr/local/lib/node_modules/@google/gemini-cli; ' || fail "the Gemini CLI is not unpacked where npm puts a global package"
  printf '%s\n' "$block" | grep -q 'ln -sf \.\./lib/node_modules/@google/gemini-cli/bundle/gemini\.js /usr/local/bin/gemini$' ||
    fail "gemini on PATH is not the tarball's own bin (bundle/gemini.js)"
  [ "$FAILS" = "$f0" ] && pass; }

# the ADE Browser extension: pinned to a commit and a sha256, loaded by the wrapper only (never by a policy, an external
# extensions folder or a system-wide native host, which the agents' Playwright reads too)
browser_extension_pinned() { T=browser_extension_pinned; local f0="$FAILS" m
  pin ADE_BROWSER_EXTENSION_COMMIT | grep -Eqx '[0-9a-f]{40}' || fail "the extension is not pinned to a commit"
  m="$(sed -n '/^install_browser_extension() {/,/^}/p' "$I")"
  printf '%s\n' "$m" | grep -q 'fetch "https://github.com/better-ade/ade-browser-extension/archive/${ADE_BROWSER_EXTENSION_COMMIT}.tar.gz".*"$ADE_BROWSER_EXTENSION_SHA256"' || fail "the extension is not fetched at its pin and checked"
  printf '%s\n' "$m" | grep -qF 'm["version"] == sys.argv[2] and m.get("key")' && printf '%s\n' "$m" | grep -q 'die "the ADE Browser extension is not version' || fail "a wrong version or a missing key does not stop the build"
  grep -rnE 'ExtensionInstallForcelist|ExtensionSettings|/etc/chromium/native-messaging-hosts|HUB_BROWSER_AUTO' image && fail "the image forces the extension, its host or automation on every profile"
  [ "$FAILS" = "$f0" ] && pass; }

# wrap <home> [arg...]: the wrapper with a stub browser, extension folder and unshare; prints the browser's arguments
wrap() { local h="$1"; shift; mkdir -p "$h"
  env -u XDG_CONFIG_HOME HOME="$h" PATH="$W/bin:$PATH" bash "$W/chromium.sh" "$@"; }
# a_hub <home> <name>: a hub recorded in that home, whose bin/browser notes how it was run and, as ade-brain's does,
# writes its manifest for every browser that has a folder, over whatever is there
a_hub() { local d="$W/hubs/$2"; mkdir -p "$d/bin" "$1/.agent-hub/$2"
  cat > "$d/bin/browser" <<'B'
#!/bin/sh
echo "$PWD $*" >> "$HOME/ran"
for b in google-chrome BraveSoftware/Brave-Browser chromium; do c="${XDG_CONFIG_HOME:-$HOME/.config}/$b"
  [ ! -d "$c" ] || { mkdir -p "$c/NativeMessagingHosts"; echo "$PWD" > "$c/NativeMessagingHosts/dev.ade.browser.json"; }; done
B
  cp "$d/bin/browser" "$d/bin/browser-host"
  chmod 755 "$d"/bin/*; echo "$d" > "$1/.agent-hub/$2/hub-path"; }
wrapper_stubs() { W="$(cd "$(mktemp -d)" && pwd -P)"; mkdir -p "$W/bin" "$W/x"; echo '{}' > "$W/x/manifest.json"
  printf '#!/bin/sh\necho "$*"\n' > "$W/chrome"; printf '#!/bin/sh\nexit 0\n' > "$W/bin/unshare"
  printf '#!/bin/sh\n[ "$1 $2 $3" = "-k 2 10" ] || exit 9\nshift 3; exec "$@"\n' > "$W/bin/timeout"; chmod 755 "$W/chrome" "$W"/bin/*
  sed "s|^c=/opt/chromium/chrome|c=$W/chrome|; s|^x=/opt/ade-browser-extension|x=$W/x|" image/chromium.sh > "$W/chromium.sh"; }

wrapper_loads_extension() { T=wrapper_loads_extension; local f0="$FAILS" W a
  wrapper_stubs
  [ "$(wrap "$W/h" https://a.test)" = "--password-store=basic --load-extension=$W/x https://a.test" ] || fail "the desktop's browser does not load the extension"
  for a in --headless --headless=new --user-data-dir=/q --remote-debugging-port=1 --remote-debugging-pipe --load-extension=/y --disable-extensions --version -headless -user-data-dir=/q -remote-debugging-port=1; do
    [ "$(wrap "$W/h" "$a")" = "--password-store=basic $a" ] || fail "the extension is loaded with $a"; done
  [ "$(CHROME_USER_DATA_DIR=/q wrap "$W/h")" = "--password-store=basic" ] || fail "the extension is loaded in the profile of CHROME_USER_DATA_DIR"
  mkdir -p "$W/off/.config/ade-computer"; : > "$W/off/.config/ade-computer/no-browser-extension"; a_hub "$W/off" one
  [ "$(wrap "$W/off")" = "--password-store=basic" ] && [ ! -e "$W/off/ran" ] || fail "the off file does not turn it off"
  rm "$W/x/manifest.json"; [ "$(wrap "$W/h")" = "--password-store=basic" ] || fail "the flag is given with no extension there"
  rm -rf "$W"; [ "$FAILS" = "$f0" ] && pass; }

wrapper_registers_one_hub() { T=wrapper_registers_one_hub; local f0="$FAILS" W m n=NativeMessagingHosts/dev.ade.browser.json
  wrapper_stubs
  a_hub "$W/one" a; wrap "$W/one" > /dev/null
  [ "$(cat "$W/one/ran" 2> /dev/null)" = "$W/hubs/a extension install --chromium" ] || fail "the one hub's host is not registered"
  [ "$(cat "$W/one/.config/chromium/$n" 2> /dev/null)" = "$W/hubs/a" ] || fail "Chromium does not get the hub's manifest"
  a_hub "$W/same" a; mkdir -p "$W/same/.agent-hub/old"; cp "$W/same/.agent-hub/a/hub-path" "$W/same/.agent-hub/old/"
  wrap "$W/same" > /dev/null; [ -e "$W/same/.config/chromium/$n" ] || fail "one hub under two names is not registered"
  a_hub "$W/brave" a; m="$W/brave/.config/BraveSoftware/Brave-Browser"; mkdir -p "${m}/NativeMessagingHosts" "$W/brave/.config/google-chrome"; echo mine > "$m/$n"
  wrap "$W/brave" > /dev/null; [ "$(cat "$m/$n")" = mine ] && [ ! -e "$W/brave/.config/google-chrome/$n" ] && [ -e "$W/brave/.config/chromium/$n" ] || fail "another browser's registration is changed"
  wrap "$W/none" > /dev/null; [ ! -e "$W/none/.config" ] || fail "something is written with no hub"
  a_hub "$W/two" a; a_hub "$W/two" b; wrap "$W/two" > /dev/null; [ ! -e "$W/two/ran" ] || fail "a hub is chosen out of two"
  a_hub "$W/kept" a; m="$W/kept/.config/chromium/NativeMessagingHosts"; mkdir -p "$m"; echo mine > "$m/dev.ade.browser.json"
  wrap "$W/kept" > /dev/null; [ ! -e "$W/kept/ran" ] && [ "$(cat "$m/dev.ade.browser.json")" = mine ] || fail "a registered host is replaced"
  a_hub "$W/bad" a; printf '#!/bin/sh\nexit 1\n' > "$W/hubs/a/bin/browser"
  wrap "$W/bad" | grep -q -- --load-extension || fail "a failed registration stops the browser"
  rm -rf "$W"; [ "$FAILS" = "$f0" ] && pass; }

browser_on_desktop() { T=browser_on_desktop; local f0="$FAILS" part m k
  # PC18: one open Chromium is the desktop's browser and the agents'. The image-only end of install_apps (after its
  # `[ "$IMAGE" = 1 ] || return 0`) makes its menu entry (the start script copies it to the Desktop) and makes it where
  # links open; the image-only end of install_chromium installs its wrapper and its policies
  part="$(sed -n '/^install_apps() {/,/^}$/p' "$I" | sed -n '/^  \[ "\$IMAGE" = 1 \] || return 0$/,$p')"
  [ -n "$part" ] || { fail "install_apps has no image-only end"; return; }
  printf '%s\n' "$part" | grep -qxF '  entry chromium "Chromium" "/usr/local/bin/chromium %U" /opt/chromium/product_logo_48.png "Network;WebBrowser;" "text/html;x-scheme-handler/http;x-scheme-handler/https;"' ||
    fail "no Chromium menu entry running the wrapper, for the web's MIME types"
  sed -n '/^entry() {/,/; }$/p' "$I" | grep -qF '${6:+"MimeType=$6"}' || fail "entry does not write a MimeType line"
  printf '%s\n' "$part" | grep -qxF '  update-alternatives --install /usr/bin/x-www-browser x-www-browser /usr/local/bin/chromium 200' ||
    fail "x-www-browser is not the wrapper"
  printf '%s\n' "$part" | grep -qF '> /etc/xdg/mimeapps.list' || fail "the defaults are not in /etc/xdg/mimeapps.list"
  for m in x-scheme-handler/http x-scheme-handler/https text/html; do
    printf '%s\n' "$part" | grep -qF "'$m=ade-computer-chromium.desktop'" || fail "links of $m do not open in Chromium's entry"; done
  # the install, before install_apps (whose x-www-browser needs the wrapper): the pinned archive through fetch (its
  # sha256 per architecture), then, image only, the wrapper and the policies
  awk '/^  install_chromium "\$t"$/ { b = NR } /^  install_apps "\$t"$/ { a = NR } END { exit !(b && a && b < a) }' "$I" ||
    fail "install_chromium does not run before install_apps"
  m="$(sed -n '/^install_chromium() {/,/^}$/p' "$I")"
  printf '%s\n' "$m" | grep -qF 'fetch "https://github.com/ungoogled-software/ungoogled-chromium-portablelinux/releases/download/${CHROMIUM_RELEASE}/ungoogled-chromium-${CHROMIUM_VERSION}-${CHROMIUM_ARCH}_linux.tar.xz" "$t/chromium.tar.xz" "$(sha CHROMIUM)"' ||
    fail "Chromium is not the pinned release archive, checked against its sha256"
  printf '%s\n' "$m" | grep -v '^ *#' | grep -Eq 'apt_local|apt-get|\.deb' && fail "Chromium is installed from apt or a .deb"
  part="$(printf '%s\n' "$m" | sed -n '/^  \[ "\$IMAGE" = 1 \] || return 0$/,$p')"
  printf '%s\n' "$part" | grep -qF 'install -m 755 "$here/chromium.sh" /usr/local/bin/chromium' || fail "the chromium wrapper is not on PATH, in the image only"
  for k in MetricsReportingEnabled DefaultBrowserSettingEnabled; do
    printf '%s\n' "$part" | grep -qF "\"$k\": false" || fail "Chromium's policies do not turn off $k"; done
  printf '%s\n' "$part" | grep -qF '> /etc/chromium/policies/managed/ade-computer.json' || fail "Chromium's policies are not its managed policies"
  grep -qx 'COPY versions.env chromium.sh code.sh apps.sh third-party.txt /usr/local/lib/ade-computer/' "$D" || fail "the Dockerfile does not copy the wrappers and third-party.txt"
  m="$(sed -n '/^- \*\*Browser:\*\*/,/^- \*\*[A-Z]/p' README.md | sed '$d' | tr '\n' ' ')"
  printf '%s\n' "$m" | grep -q 'Chromium' && printf '%s\n' "$m" | grep -q 'in the menu and on the Desktop' && printf '%s\n' "$m" | grep -q 'opens links' ||
    fail "README does not say Chromium is in the menu and on the Desktop and opens links"
  [ "$FAILS" = "$f0" ] && pass; }

# PC18: nothing that may not be in a public image: not VS Code, Brave or a Google-built browser, and not Claude Code,
# which a started computer downloads itself. The start script may name the old launchers it clears away; comments may too.
static_open_only() { T=static_open_only; local f0="$FAILS" bad f
  bad="$(for f in $(build_files) "$V" "$P"; do grep -v '^ *#' "$f" | grep -Ein 'brave|VSCODE_|visual.?studio|packages\.microsoft\.com|google-chrome|chrome-for-testing|playwright.*install|install-browser' |
    grep -vE 'ade-computer-brave\.desktop"$|Name=Visual Studio Code|com\.visualstudio\.CodeOSS' | sed "s|^|$f: |"; done)"
  [ -z "$bad" ] || fail "the build names a program that may not be published: $bad"
  [ ! -e image/brave.sh ] || fail "image/brave.sh is still there"
  [ "$(grep -v '^ *#' "$I" | grep -c 'install_claude "\$t"')" = 2 ] && grep -qxF '  [ "$IMAGE" = 1 ] || install_claude "$t"' "$I" ||
    fail "install.sh installs Claude Code in the image build"
  grep -Eq '^  --claude\) .*install_claude "\$t" ;;$' "$I" || fail "install.sh has no --claude part"
  grep -Eq -- '--claude' "$D" && fail "the Dockerfile downloads Claude Code"
  grep -q 'sudo -n bash /usr/local/lib/ade-computer/install\.sh --claude' image/start.sh || fail "a started computer does not download Claude Code"
  [ "$FAILS" = "$f0" ] && pass; }

# PC18, PC21: the release pushes to ghcr.io/better-ade/computer (public) and ghcr.io/better-ade/ade-computer (private),
# after the image tests and the secret scan, and what it pushes is the tested images (tests/test_publish.sh runs
# publish.sh). It needs no secret: every sign-in is to ghcr.io, with GitHub's own token on docker's standard input.
static_release() { T=static_release; local f0="$FAILS" r=.github/workflows/release.yml bad
  job() { awk -v j="  $1:" '$0 == j { p = 1; next } /^  [a-z]+:$/ { p = 0 } p' "$r"; }
  # ready, image, release, publish, each after the one before; the images are tested and pushed, and nothing is built later
  job image | grep -qx '    needs: ready' && job release | grep -qx '    needs: \[ready, image\]' && job publish | grep -qx '    needs: \[ready, release\]' ||
    fail "the release's jobs do not wait for one another"
  job image | awk '/ADE_COMPUTER_IMAGE_TESTS=1 ADE_COMPUTER_TEST_IMAGE="\$IMG" ADE_COMPUTER_TEST_KEEP_IMAGE=1 bash tests\/run.sh/ { t = NR } /docker push/ { p = NR }
    END { exit !(t && p && t < p) }' || fail "an image is pushed before its tests, or is not the tested one"
  grep -Eq 'docker (buildx )?build ' "$r" .github/publish.sh && fail "the release builds an image that is not tested"
  job publish | grep -qx '          bash .github/publish.sh' || fail "the publish job does not run publish.sh"
  # no Docker Hub and no secret: nothing for the ready job to wait for
  bad="$(grep -Ein 'docker\.io|docker ?hub|betterade|secrets[.:]' "$r" .github/publish.sh || true)"
  [ -z "$bad" ] || fail "the release names Docker Hub or a secret: $bad"
  job ready | grep -Eqi 'secret|::error::' && fail "the ready job has a secret gate"
  grep -q "public=ghcr.io/better-ade/computer\$" .github/publish.sh || fail "publish.sh does not publish ghcr.io/better-ade/computer"
  # every sign-in: ghcr.io, with GitHub's own token on docker's standard input; publish.sh itself never reads the token
  bad="$(grep 'docker login' "$r" | sed 's/^ *//' | grep -vxF "printf '%s' \"\$GH_TOKEN\" | docker login ghcr.io -u \"\$GITHUB_ACTOR\" --password-stdin" || true)"
  [ -z "$bad" ] || fail "a registry sign-in is not to ghcr.io with GitHub's token on standard input: $bad"
  job publish | grep -q 'docker login ghcr.io' || fail "the publish job does not sign in to ghcr.io"
  bad="$(grep 'GH_TOKEN' "$r" | grep -v 'docker login ghcr.io' | grep -vE '^ *(- )?(env: \{ )?GH_TOKEN: "\$\{\{ github\.token \}\}"( \})?$' || true)"
  [ -z "$bad" ] || fail "GH_TOKEN is not GitHub's token, or is used other than on docker login's standard input: $bad"
  grep -Eq 'docker login.* (-p|--password)[ =]' "$r" && fail "a registry password is on a command line"
  grep -Eq 'GH_TOKEN|GITHUB_TOKEN|github\.token|docker login' .github/publish.sh && fail "publish.sh signs in or reads GitHub's token"
  # the launcher, the README and the contract name the public image, and nobody is asked to sign in
  grep -qF 'DEFAULT_IMAGE="${ADE_COMPUTER_IMAGE:-ghcr.io/better-ade/computer:${VERSION:-latest}}"' bin/ade-computer ||
    fail "the launcher's default image is not ghcr.io/better-ade/computer"
  grep -q "^docker pull ghcr.io/better-ade/computer:$(tr -d ' \n' < VERSION)\$" README.md || fail "README does not say how to pull this version"
  grep -q 'docker login' README.md && fail "README still asks for a registry sign-in"
  grep -q 'no sign-in' README.md || fail "README does not say no sign-in is needed"
  grep -qF -- '- **Name:** `ghcr.io/better-ade/computer:<version>`' .ade/context/computer.md &&
    grep -qF -- '- **Default image:** `ghcr.io/better-ade/computer:<VERSION of this repo>`' .ade/context/computer.md ||
    fail ".ade/context/computer.md does not name ghcr.io/better-ade/computer"
  bad="$(grep -Ein 'docker\.io|docker ?hub|betterade' bin/ade-computer README.md .ade/context/computer.md || true)"
  [ -z "$bad" ] || fail "Docker Hub is still named: $bad"
  [ "$FAILS" = "$f0" ] && pass; }

# PC18: the notice in the image names every program of versions.env by its pin
static_third_party() { T=static_third_party; local f0="$FAILS" n t=image/third-party.txt
  [ -f "$t" ] || { fail "$t is missing"; return; }
  for n in $(grep -Eo '^[A-Z0-9_]+_VERSION=' "$V" | tr -d '='); do [ "$n" = ADE_COMPUTER_VERSION ] && continue
    grep -qF "($n)" "$t" || fail "$t does not name $n's program"; done
  for n in $(grep -Eo '\([A-Z0-9_]+_VERSION\)' "$t" | tr -d '()' | sort -u); do grep -q "^$n=" "$V" || fail "$t names $n, which is no pin"; done
  grep -qF 'install -D -m 644 "$here/third-party.txt" /usr/local/share/ade-computer/third-party.txt' "$I" || fail "the notice is not in the image"
  [ "$FAILS" = "$f0" ] && pass; }

# PC12: the ADE terminal on every architecture (its release has a .deb for amd64 and arm64 from v0.34.1). No line of
# install.sh or apps.sh that names it tests the architecture or names one; its install, its menu entry and its line in
# ade-computer-apps are those of any app; the README says nothing of it being amd64 only.
terminal_every_arch() { T=terminal_every_arch; local f0="$FAILS" A=image/apps.sh f bad m
  [ -f "$I" ] && [ -f "$A" ] || { fail "the image files are missing"; return; }
  for f in "$I" "$A"; do
    bad="$(grep -v '^ *#' "$f" | grep -Ei 'ade.terminal|better-terminal|ADE_TERMINAL' | grep -E 'amd64|arm64|"\$ARCH" *!?=' || true)"
    [ -z "$bad" ] || fail "$f holds the ADE terminal to an architecture: $bad"
    grep -q 'has no Linux \$ARCH build' "$f" && fail "$f still says the ADE terminal has no build for an architecture"; done
  grep -qxF '  if ! have "ade-terminal-$ADE_TERMINAL_VERSION"; then' "$I" || fail "the ADE terminal is not installed on every architecture"
  sed -n '/^install_apps() {/,/^}$/p' "$I" | grep -qxF '  entry better-terminal "ADE terminal" "better-terminal" better-terminal "System;TerminalEmulator;"' ||
    fail "the ADE terminal's menu entry is not made on every architecture"
  grep -qxF 'app "ADE terminal" better-terminal' "$A" || fail "ade-computer-apps does not list the ADE terminal as it lists any app"
  bad="$(grep -Ei 'ade.terminal' README.md | grep -Ei 'amd64|arm64' || true)"
  [ -z "$bad" ] || fail "README holds the ADE terminal to an architecture: $bad"
  m="$(sed -n '/^- \*\*Desktop apps\*\*/,/^- \*\*[A-Z]/p' README.md | sed '$d' | tr '\n' ' ')"
  [ -n "$m" ] || fail "README has no desktop apps"
  printf '%s\n' "$m" | grep -Eqi 'amd64 only|no Linux arm64 build' && fail "README says the ADE terminal is amd64 only"
  [ "$FAILS" = "$f0" ] && pass; }

# PC14: redis-cli for the terminal's Redis connections; the client only, no server
redis_tools_listed() { T=redis_tools_listed; local f0="$FAILS"
  sed -n '/^# \[tools\]$/,/^# \[desktop\]$/p' "$P" | grep -qx 'redis-tools' || fail "redis-tools is not in the [tools] section of packages.txt"
  grep -Eq '^redis(-server)?$|^redis-server' "$P" && fail "packages.txt lists a Redis server"
  [ "$FAILS" = "$f0" ] && pass; }

# PC15: a PDF viewer (Atril) and LibreOffice Writer, Calc and Impress with its GTK 3 look; not the whole suite, not Base,
# no Java runtime from apt (PC17's Java is Temurin's, in install.sh)
pdf_office_listed() { T=pdf_office_listed; local f0="$FAILS" n bad
  for n in atril libreoffice-writer libreoffice-calc libreoffice-impress libreoffice-gtk3; do
    sed -n '/^# \[tools\]$/,/^# \[desktop\]$/p' "$P" | grep -qx "$n" || fail "$n is not in the [tools] section of packages.txt"; done
  bad="$(grep -Ex 'libreoffice|libreoffice-base' "$P" || true)"; [ -z "$bad" ] || fail "packages.txt lists $(echo $bad)"
  bad="$(grep -Ev '^(#.*)?$' "$P" | grep -Ei 'java|^default-j(re|dk)|^openjdk-|-j(re|dk)(-headless)?$' || true)"
  [ -z "$bad" ] || fail "packages.txt lists a Java runtime: $(echo $bad)"
  [ "$FAILS" = "$f0" ] && pass; }

# PC17: Go, Rust, Java and Python for the people who work in the computer: the publishers' own builds at pinned versions
# (Python is Ubuntu's, with pip and venv), a C compiler for Rust and cgo, and the README and the shell know them
languages_listed() { T=languages_listed; local f0="$FAILS" n p bad tools
  tools="$(awk '/^# \[/ {on = ($2 == "[tools]"); next} on && !/^#/ && NF {print $1}' "$P")"
  for p in build-essential pkg-config libssl-dev python3 python3-pip python3-venv python3-dev; do
    printf '%s\n' "$tools" | grep -qx "$p" || fail "packages.txt [tools] has no $p"; done
  bad="$(grep -Ev '^(#.*)?$' "$P" | grep -E '^(golang|rustc|cargo|rustup)' || true)"; [ -z "$bad" ] || fail "apt's older Go or Rust is listed: $(echo $bad)"
  for n in GO RUST JAVA; do grep -q "\$(sha $n)" "$I" || fail "install.sh does not fetch $n against its pinned sha256"; done
  grep -q 'https://go\.dev/dl/go\${GO_VERSION}\.linux-' "$I" || fail "Go does not come from go.dev at its pin"
  grep -q 'https://static\.rust-lang\.org/dist/rust-\${RUST_VERSION}-' "$I" || fail "Rust does not come from rust-lang.org at its pin"
  grep -q 'https://github\.com/adoptium/temurin' "$I" || fail "Java does not come from Eclipse Temurin"
  # a plain machine keeps its own programs: link_bins, as written, on a folder with one of each kind
  local w fn; w="$(mktemp -d)"; fn="$(sed -n '/^link_bins() {/,/done; }$/p' "$I")"; mkdir -p "$w/src" "$w/bin"
  touch "$w/src/new" "$w/src/file" "$w/src/theirs" "$w/src/ours" "$w/bin/file"
  ln -s /opt/jdk-21/bin/theirs "$w/bin/theirs"; ln -s /opt/java-1.0_1/bin/ours "$w/bin/ours"
  ( say() { :; }; eval "${fn//\/usr\/local\/bin/$w/bin}"; link_bins "$w/src" ) 2> /dev/null
  [ "$(readlink "$w/bin/new")" = "$w/src/new" ] && [ "$(readlink "$w/bin/ours")" = "$w/src/ours" ] || fail "link_bins does not link a new program, or does not move our own link"
  [ ! -L "$w/bin/file" ] && [ "$(readlink "$w/bin/theirs")" = /opt/jdk-21/bin/theirs ] || fail "link_bins replaces a program the machine had"
  rm -rf "$w"
  grep -qF 'if [ ! -e /opt/java ] && [ ! -L /opt/java ] || [[ "$(readlink /opt/java)" == java-* ]]; then ln -sfn' "$I" || fail "a machine's own /opt/java is not kept"
  grep -q 'JAVA_HOME=/opt/java' "$D" || fail "the image does not set JAVA_HOME"
  grep -q '^- \*\*Languages:\*\* .*Go.*Rust.*Java.*Python' README.md || fail "the README does not list the languages"
  [ "$FAILS" = "$f0" ] && pass; }

# PC19: the desktop tool for agents. Its three packages are Ubuntu's, in [desktop]; it is in the image as
# ade-desktop-mcp; it imports Python's own modules and Pillow alone; the README says what it is and what it sees, and the
# context store has its name, its tools and its four checks.
desktop_tool_listed() { T=desktop_tool_listed; local f0="$FAILS" n bad C=.ade/context/computer.md
  for n in xdotool scrot python3-pil; do
    sed -n '/^# \[desktop\]$/,$p' "$P" | grep -qx "$n" || fail "$n is not in the [desktop] section of packages.txt"; done
  [ -f image/desktop-mcp.py ] || { fail "image/desktop-mcp.py is missing"; return; }
  grep -Eq '^COPY .* desktop-mcp\.py .*/usr/local/lib/ade-computer/$' "$D" || fail "the Dockerfile does not copy desktop-mcp.py"
  sed -n '/^install_desktop()/,/^}/p' "$I" | grep -qF 'install -m 755 "$here/desktop-mcp.py" /usr/local/bin/ade-desktop-mcp' ||
    fail "install_desktop does not install ade-desktop-mcp"
  head -1 image/desktop-mcp.py | grep -qx '#!/usr/bin/python3 -I' || fail "ade-desktop-mcp does not run Ubuntu's python3 in isolated mode"
  bad="$(grep -Eo '^ *(import [a-z0-9_., ]+|from [a-zA-Z_.]+ import)' image/desktop-mcp.py | sed -E 's/^ *(import|from) //; s/ import$//' |
    tr ', ' '\n\n' | grep -v '^$' | grep -Evx 'base64|ctypes|ctypes\.util|datetime|fcntl|io|json|math|os|pwd|subprocess|sys|tempfile|time|PIL|PIL\.Image' || true)"
  [ -z "$bad" ] || fail "ade-desktop-mcp imports more than Python's own modules and Pillow: $(echo $bad)"
  sed -n '/^### The desktop tool for agents/,/^##/p' README.md | grep -q 'ade-desktop-mcp' &&
    sed -n '/^### The desktop tool for agents/,/^##/p' README.md | grep -qi 'sees the whole desktop' || fail "the README has no section on ade-desktop-mcp and what it sees"
  [ -f "$C" ] || { fail "$C is missing"; return; }
  grep -q 'ade-desktop-mcp' "$C" || fail "$C does not name ade-desktop-mcp"
  for n in screenshot zoom windows click drag scroll type key; do grep -q "\`$n\`" "$C" || fail "$C does not list the tool $n"; done
  for n in 'names its app' 'run commands' 'mouse has moved' 'one agent session at a time'; do grep -qi "$n" "$C" || fail "$C does not have the check: $n"; done
  # PC23, PC24: the settings windows that take a command are named where the windows that run commands are
  for n in xfce4-mime-settings xfce4-session-settings xfce4-settings-manager xfce4-settings-editor xfce4-mime-helper; do
    grep -q "\`$n\`" "$C" || fail "$C does not name the window $n"; done
  for n in 'Default Applications' 'Choose Preferred Application' 'Session and Startup' 'the Settings Manager' \
    'the Settings Editor'; do
    sed -n '/^### The desktop tool for agents/,/^##/p' README.md | tr '\n' ' ' | grep -q "$n" || fail "the README's desktop tool section does not name $n"; done
  [ "$FAILS" = "$f0" ] && pass; }

# PC22: the README starts with how to pull the published image and start a computer from it, with no sign-in.
quick_start() { T=quick_start; local f0="$FAILS" VER q
  VER="$(tr -d ' \n' < VERSION)"
  q="$(sed -n '/^## Quick start$/,/^## /p' README.md)"
  [ -n "$q" ] || fail "the README has no Quick start section"
  [ "$(grep -n '^## ' README.md | head -1 | cut -d: -f2-)" = "## Quick start" ] || fail "Quick start is not the README's first section"
  printf '%s\n' "$q" | grep -qx "docker pull ghcr.io/better-ade/computer:$VER" || fail "Quick start does not pull ghcr.io/better-ade/computer:$VER"
  printf '%s\n' "$q" | grep -qx 'bin/ade-computer up try' || fail "Quick start does not start a computer with the launcher"
  printf '%s\n' "$q" | grep -q "ADE_COMPUTER_PASSWORD_FILE=.* ghcr.io/better-ade/computer:$VER\$" || fail "Quick start's docker run does not use the published image with a password file"
  printf '%s\n' "$q" | grep -qi 'no sign-in' || fail "Quick start does not say no sign-in is needed"
  ! printf '%s\n' "$q" | grep -Eq 'docker login|ghcr.io/better-ade/ade-computer' || fail "Quick start signs in or names the private package"
  ! grep -qi 'repo is private' README.md || fail "the README still says the repo is private"
  [ "$FAILS" = "$f0" ] && pass; }

not_ade_filter() { T=not_ade_filter; local f0="$FAILS" out n
  # PC25: the check that every process is ade's (test_image.sh, image_user_and_home) leaves out docker's own start of
  # an exec, runc:[...], and nothing else
  out="$(printf '%s\n' '1000 bash' '0 runc:[2:INIT]' '0 runc:[1:CHILD]' '0 sshd' '1001 node' '0 runc' | awk -f tests/not_ade.awk)"
  [ "$out" = "$(printf '%s\n' '0 sshd' '1001 node' '0 runc')" ] || fail "tests/not_ade.awk printed: $out"
  n="$(grep -c 'awk -f tests/not_ade.awk' tests/test_image.sh)"
  [ "$n" = 2 ] || fail "test_image.sh uses tests/not_ade.awk $n times, not 2 (ps and docker top)"
  [ "$FAILS" = "$f0" ] && pass; }

static_dockerignore() { T=static_dockerignore; local f0="$FAILS" f=image/.dockerignore
  # PC4 round 4: Python's caches in image/ (a test run leaves them) are not sent to a builder (docker build, or Fly's
  # builder from fly machine run .); nothing else is left out, so every file the Dockerfile copies is still there
  [ -f "$f" ] || { fail "there is no $f"; return; }
  [ "$(grep -Ev '^[[:space:]]*(#|$)' "$f")" = "$(printf '%s\n' '__pycache__/' '*.pyc')" ] ||
    fail "$f does not leave out exactly __pycache__/ and *.pyc: $(grep -Ev '^[[:space:]]*(#|$)' "$f" | tr '\n' ' ')"
  [ "$FAILS" = "$f0" ] && pass; }

# PC26 AC8: bin/ and lib/ run `docker info` in one place only (docker_answers, which ends it after its time limit), and
# ADE_COMPUTER_DOCKER_WAIT takes 1 to 120 (seconds; unset or empty: 10) and nothing else, refused before Docker is called
docker_info_one_place() { T=docker_info_one_place; local f0="$FAILS" hits v t rc
  hits="$(grep -rnE '(\$DOCKER"?|docker) +info([^a-z_-]|$)' bin lib | grep -Ev '^[^:]+:[0-9]+: *#')"
  [ "$(printf '%s\n' "$hits" | grep -c .)" = 1 ] && printf '%s\n' "$hits" | grep -q 'DOCKER_PID=\$!' ||
    fail "bin/ and lib/ run docker info elsewhere than in docker_answers: $hits"
  t="$(mktemp -d "${TMPDIR:-/tmp}/ade-computer-static-XXXXXX")" || { fail "no temporary folder"; return; }
  for v in 0 00 121 200 1000 -1 +5 05 010 1.5 1e2 0x10 10s abc " 5" "5 " "$(printf '5\n6')" "$(printf '5\r')" "$(printf '5\t')" 120.0 \
           99999999999999999999 '$(id)' "١٠"; do
    rm -rf "$t/d" "$t/err"; mkdir -p "$t/d"
    ADE_COMPUTER_DOCKER_WAIT="$v" HOME="$t" FAKE_DOCKER_DIR="$t/d" ADE_COMPUTER_DOCKER="$PWD/tests/fake/docker" bin/ade-computer list > /dev/null 2> "$t/err" < /dev/null; rc=$?
    [ "$rc" = 2 ] && [ "$(wc -l < "$t/err" | tr -d ' ')" = 1 ] && grep -q 'ADE_COMPUTER_DOCKER_WAIT' "$t/err" && [ ! -e "$t/d/calls" ] ||
      fail "ADE_COMPUTER_DOCKER_WAIT='$v' is not refused before Docker is called: exit $rc, $(cat "$t/err")"; done
  for v in 1 9 10 99 100 119 120 ""; do
    rm -rf "$t/d"; mkdir -p "$t/d"
    ADE_COMPUTER_DOCKER_WAIT="$v" HOME="$t" FAKE_DOCKER_DIR="$t/d" ADE_COMPUTER_DOCKER="$PWD/tests/fake/docker" bin/ade-computer list > /dev/null 2> "$t/err" < /dev/null; rc=$?
    [ "$rc" = 0 ] && grep -q '^info $' "$t/d/calls" || fail "ADE_COMPUTER_DOCKER_WAIT='$v' is not taken: exit $rc, $(cat "$t/err")"; done
  rm -rf "$t"
  [ "$FAILS" = "$f0" ] && pass; }

# PC26 AC9: the README and the contract say that Fly runs the released image from ghcr.io, what --build is for, and
# what ADE_COMPUTER_DOCKER_WAIT does; neither says any more that Fly's builder builds the image unless asked
docs_fly_image() { T=docs_fly_image; local f0="$FAILS" f t
  for f in README.md .ade/context/computer.md; do t="$(tr '\n' ' ' < "$f" | tr -s ' ')"
    printf '%s' "$t" | grep -Eq 'Fly runs the released image[^.]*`ghcr\.io/better-ade/computer:<version>`' || fail "$f does not say that Fly runs the released image from ghcr.io"
    printf '%s' "$t" | grep -Eq '`--build`[^.]*Fly.s builder[^.]*`image/`' || fail "$f does not say what --build is for"
    printf '%s' "$t" | grep -Eq '`ADE_COMPUTER_DOCKER_WAIT`[^.]*seconds[^.]*`docker info`' || fail "$f does not say what ADE_COMPUTER_DOCKER_WAIT does"
    printf '%s' "$t" | grep -Eq 'The image is built by Fly.s builder|Fly.s builder builds the image|built by Fly.s builder from `image/` unless' &&
      fail "$f still says Fly's builder builds the image unless asked"
  done
  [ "$FAILS" = "$f0" ] && pass; }

# PC29 AC10: the self-host guide is linked from the README, covers its topics, and prices a snapshot as the launcher does
docs_self_host() { T=docs_self_host; local f0="$FAILS" d=docs/self-host.md t w p free
  [ -f "$d" ] || { fail "$d is not there"; return; }
  grep -qF '](docs/self-host.md)' README.md || fail "the README does not link $d"
  t="$(tr '\n' ' ' < "$d" | tr -s ' ')"
  for w in 'Docker' 'Fly.io' 'Ubuntu 24.04' 'install.sh' 'first 8 characters' 'ade-computer upgrade ' 'ade-computer backup ' '--daily' \
      '--snapshot-id' '--scheduled-snapshots=false' 'upgrade <name> --image <current image>' 'ade-computer rm ' 'sign-ins' 'newer home'; do
    printf '%s' "$t" | grep -qF -- "$w" || fail "$d does not say '$w'"; done
  p="$(awk '$2 == "snapshot_gb_month" { print $3 }' lib/fly-prices.txt)"; free="$(awk '$2 == "snapshot_free_gb" { print $3 }' lib/fly-prices.txt)"
  [ -n "$p" ] && printf '%s' "$t" | grep -qF "\$$p/GB/month" && printf '%s' "$t" | grep -qF "first $free GB free" || fail "$d's snapshot price is not lib/fly-prices.txt's"
  grep -q "^text a snapshot: \$$p/GB/month .*first $free GB free" lib/fly-prices.txt || fail "lib/fly-prices.txt's text does not match its rate"
  [ "$FAILS" = "$f0" ] && pass; }

static_pins; static_arch; static_ci; install_script_alone; pins_current; image_has_gemini; browser_on_desktop; terminal_every_arch; redis_tools_listed
pdf_office_listed; many_engagements; languages_listed; static_open_only; static_release; static_third_party; quick_start; desktop_tool_listed
not_ade_filter; static_dockerignore; docker_info_one_place; docs_fly_image; docs_self_host
browser_extension_pinned; wrapper_loads_extension; wrapper_registers_one_hub
[ "$FAILS" = 0 ] && echo ok
