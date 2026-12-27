#!/bin/bash
# install.sh --tools | --desktop | --all | --claude: the whole installation of an ADE computer, as root, on Ubuntu
# 24.04: the Dockerfile runs it (both parts), and so can a plain Ubuntu 24.04 machine (sudo bash image/install.sh --tools; another
# driver's machine that has its own desktop runs --tools only). It reads packages.txt and versions.env beside it, asks
# nothing, and is safe to run again: what is already installed at its pin (stamps in /var/lib/ade-computer) is not
# fetched again, so a second run needs no network.
#   --tools    everything but the desktop: the [tools] packages of packages.txt (Ubuntu's versions, named, no
#              recommended packages); each pinned tool of versions.env from its publisher over https, checked against
#              its sha256 before use (Node, bun, gitleaks, ade, Chromium, and Claude Code outside the image) or,
#              for the Gemini CLI, against npm's sha512 integrity; the desktop apps (VSCodium, DBeaver, the ADE terminal,
#              PuTTY, DB Browser for SQLite, psql, mysql, sqlite3, Atril, LibreOffice); the marker /etc/ade-computer (the
#              version); the user ade. Nothing in it assumes a container.
#   --desktop  the [desktop] packages (XFCE, Xvfb, x11vnc, noVNC, websockify, tini) and the computer's own scripts:
#              ade-computer-start (the desktop behind its password), ade-computer-health, ade-computer-terminal, and the
#              "Start here" launcher.
#   --claude   Claude Code alone, at its pin: what a started image runs once (start.sh), because the image is public and
#              Claude Code's terms don't let us hand out a copy of it.
# Building the image (ADE_COMPUTER_IMAGE=1, set by the Dockerfile only) adds what only the image may do: the base
# image's user ubuntu gives up uid 1000 to ade; the container marker /etc/ade-computer-image; the apps' menu entries
# replaced by ours; Chromium in the menu, on the Desktop and where links open (its usage reports off); the code and
# chromium wrappers on PATH; what is in it, with its licences (/usr/local/share/ade-computer/third-party.txt);
# /etc/profile.d/ade-computer.sh; the Gemini CLI's system settings (/etc/gemini-cli/settings.json: no self-update, no usage statistics); the apt lists removed. On any other
# machine no user is removed, an existing ade account keeps its sudo rules, a Node already in /usr/local is used rather
# than replaced, apt lists and other packages' files are left alone. A user ade the script creates gets sudo without a
# password (README). Nothing here holds or takes a secret.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
say() { echo "install: $*"; }
die() { echo "install: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "run it as root: sudo bash $0 ${1:---tools}"
grep -q '^VERSION_ID="24.04"' /etc/os-release 2> /dev/null && grep -q '^ID=ubuntu' /etc/os-release || die "this installs on Ubuntu 24.04 only"
export DEBIAN_FRONTEND=noninteractive
IMAGE=0; [ "${ADE_COMPUTER_IMAGE:-}" = 1 ] && IMAGE=1
# the architecture, from dpkg (so one Dockerfile serves both), and the name each publisher uses for it
ARCH="$(dpkg --print-architecture)"
case "$ARCH" in
  amd64) CHROMIUM_ARCH=x86_64; PW_ARCH=64; DBEAVER_ARCH=x86_64; RUST_ARCH=x86_64; JAVA_ARCH=x64; NODE_ARCH=x64; BUN_BUILD=bun-linux-x64-baseline; GITLEAKS_ARCH=x64; CLAUDE_ARCH=x64 ;;
  arm64) CHROMIUM_ARCH=arm64; PW_ARCH=-arm64; DBEAVER_ARCH=aarch64; RUST_ARCH=aarch64; JAVA_ARCH=aarch64; NODE_ARCH=arm64; BUN_BUILD=bun-linux-aarch64; GITLEAKS_ARCH=arm64; CLAUDE_ARCH=arm64 ;;
  *) die "no pins for the architecture $ARCH (amd64 and arm64 only)" ;;
esac
STAMPS=/var/lib/ade-computer/installed
# the licences of programs whose own files don't carry them
LICENSES=/usr/local/share/ade-computer/licenses
# sha <NAME>: NAME_SHA256_<arch> from versions.env
sha() { local v="${1}_SHA256_${ARCH}"; printf '%s' "${!v}"; }
# fetch <url> <file> <sha256>: https only (redirects too); the file is removed unless its sha256 matches. A download that
# stalls for a minute is given up, and a failed download is not called a wrong sha256
fetch() { curl -fsSL --proto '=https' --proto-redir '=https' --tlsv1.2 --connect-timeout 20 --speed-limit 1024 --speed-time 60 --retry 3 -o "$2" "$1" || { rm -f "$2"; die "cannot download $1"; }; echo "$3  $2" | sha256sum -c --quiet - || { rm -f "$2"; die "$1 does not match its pinned sha256"; }; }
# integrity <file>: the file's sha512 as npm writes it (sha512-<base64>), to compare with a pinned registry integrity
integrity() { python3 -c 'import base64, hashlib, sys; print("sha512-" + base64.b64encode(hashlib.sha512(open(sys.argv[1], "rb").read()).digest()).decode())' "$1"; }
# have <key> / done_ <key>: a pinned install already made at this version and architecture (key = name-version)
have() { [ -f "$STAMPS/$1-$ARCH" ] && { say "$1 already installed"; return 0; }; return 1; }
done_() { mkdir -p "$STAMPS" && : > "$STAMPS/$1-$ARCH"; }
# link_bins <folder>: its programs on every user's PATH; one already in /usr/local/bin that is not our own link stays
link_bins() { local f d; for f in "$1"/*; do d="/usr/local/bin/${f##*/}"
  if { [ -e "$d" ] || [ -L "$d" ]; } && [[ ! "$(readlink "$d")" =~ ^/opt/(go|rust|java)-[0-9] ]]; then say "$d is already there; it is used, not replaced"
  else ln -sfn "$f" "$d"; fi; done; }
# apt_section <tools|desktop>: that section of packages.txt, one name per line
apt_section() { awk -v s="[$1]" '/^# \[/ {on = ($2 == s); next} on && !/^#/ && NF {print $1}' "$here/packages.txt"; }
# apt_install <section>: skipped (no network needed) when that exact list is stamped and every package is installed
apt_install() { local key
  # (PKGS: the section's names; the stamp holds only while every one of them is installed)
  PKGS=($(apt_section "$1"))
  [ "${#PKGS[@]}" -gt 0 ] || die "packages.txt has no [$1] section"
  key="apt-$1-$(printf '%s\n' "${PKGS[@]}" | sha256sum | cut -c1-12)"
  if [ -f "$STAMPS/$key-$ARCH" ] && [ "$(dpkg-query -W -f '${Status}\n' "${PKGS[@]}" 2> /dev/null | grep -c 'install ok installed')" != "${#PKGS[@]}" ]; then
    rm -f "$STAMPS/$key-$ARCH"; fi
  have "$key" && return 0
  apt-get update -q
  apt-get install -y -q --no-install-recommends -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold "${PKGS[@]}"
  [ "$IMAGE" = 0 ] || rm -rf /var/lib/apt/lists/* /var/cache/apt/archives/*.deb
  done_ "$key"
}
# apt_local <file.deb>: a fetched package through apt, which refuses before unpacking when a dependency is missing.
# Its dependencies come from packages.txt, never from here: a simulated install that would add any other package is
# refused first (apt's --no-download cannot be used with a local file).
apt_local() { local pkg extra
  pkg="$(dpkg-deb -f "$1" Package)"
  extra="$(apt-get install -s -q --no-install-recommends "$1" 2> /dev/null | awk '/^Inst / {print $2}' | grep -vx "$pkg" || true)"
  [ -z "$extra" ] || die "$pkg needs packages that are not in packages.txt: $(echo $extra)"
  apt-get install -y -q --no-install-recommends -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold "$1"; }
# entry <id> <name> <exec> <icon> <categories> [mime types]: the menu entry /usr/share/applications/ade-computer-<id>.desktop (the
# start script also puts a copy on the Desktop)
entry() { local f="/usr/share/applications/ade-computer-$1.desktop"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' "Name=$2" "Exec=$3" "Icon=$4" 'Terminal=false' "Categories=$5" ${6:+"MimeType=$6"} > "$f"
  if command -v desktop-file-validate > /dev/null; then desktop-file-validate "$f"; fi; }
# hide <file>: a package's own menu entry, hidden where ours replaces it (image only)
hide() { [ ! -f "$1" ] || desktop-file-edit --set-key=NoDisplay --set-value=true "$1"; }

install_tools() {
  # shellcheck source=/dev/null
  . "$here/versions.env"
  local t p; t="$(mktemp -d)"
  apt_install tools
  # bat is batcat on Ubuntu; ade looks for both, people type bat
  [ -e /usr/local/bin/bat ] || ln -s /usr/bin/batcat /usr/local/bin/bat
  sed -i 's/^# *\(en_US.UTF-8 UTF-8\)/\1/' /etc/locale.gen && locale-gen > /dev/null
  # Node (into /usr/local: node, npm, npx); on a plain machine a Node already in /usr/local that is not ours is used
  if [ "$IMAGE" = 0 ] && [ -x /usr/local/bin/node ] && [ ! -f "$STAMPS/node-$NODE_VERSION-$ARCH" ]; then
    say "a Node is already in /usr/local ($(/usr/local/bin/node --version 2> /dev/null || echo unknown)); it is used, not replaced by $NODE_VERSION"
    [ -x /usr/local/bin/npm ] || die "/usr/local/bin/node has no npm beside it; the Playwright MCP needs npm"
  elif ! have "node-$NODE_VERSION"; then
    fetch "https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-${NODE_ARCH}.tar.xz" "$t/node.tar.xz" "$(sha NODE)"
    tar -xJf "$t/node.tar.xz" -C /usr/local --strip-components=1 --no-same-owner --exclude='*.md' --exclude=LICENSE
    install -d "$LICENSES"; tar -xJOf "$t/node.tar.xz" "node-v${NODE_VERSION}-linux-${NODE_ARCH}/LICENSE" > "$LICENSES/node.txt"
    done_ "node-$NODE_VERSION"; fi
  if ! have "bun-$BUN_VERSION"; then
    fetch "https://github.com/oven-sh/bun/releases/download/bun-v${BUN_VERSION}/${BUN_BUILD}.zip" "$t/bun.zip" "$(sha BUN)"
    unzip -q -o "$t/bun.zip" -d "$t" && install -m 755 "$t/$BUN_BUILD/bun" /usr/local/bin/bun && ln -sf bun /usr/local/bin/bunx
    fetch "https://raw.githubusercontent.com/oven-sh/bun/bun-v${BUN_VERSION}/LICENSE.md" "$t/bun.txt" "$BUN_LICENSE_SHA256"
    install -d "$LICENSES"; install -m 644 "$t/bun.txt" "$LICENSES/bun.txt"
    done_ "bun-$BUN_VERSION"; fi
  # the languages (PC17), each in its own folder in /opt with its programs linked into /usr/local/bin; Python is apt's
  if ! have "go-$GO_VERSION"; then
    fetch "https://go.dev/dl/go${GO_VERSION}.linux-${ARCH}.tar.gz" "$t/go.tar.gz" "$(sha GO)"
    rm -rf "/opt/go-$GO_VERSION"; install -d "/opt/go-$GO_VERSION"
    tar -xzf "$t/go.tar.gz" -C "/opt/go-$GO_VERSION" --strip-components=1 --no-same-owner; rm -f "$t/go.tar.gz"
    link_bins "/opt/go-$GO_VERSION/bin"; done_ "go-$GO_VERSION"; fi
  # Rust: rustc, cargo, clippy and rustfmt, without its offline documentation; a project that needs rustup adds it to its home
  if ! have "rust-$RUST_VERSION"; then
    fetch "https://static.rust-lang.org/dist/rust-${RUST_VERSION}-${RUST_ARCH}-unknown-linux-gnu.tar.xz" "$t/rust.tar.xz" "$(sha RUST)"
    mkdir -p "$t/rust"; tar -xJf "$t/rust.tar.xz" -C "$t/rust" --strip-components=1 --no-same-owner; rm -f "$t/rust.tar.xz"; rm -rf "/opt/rust-$RUST_VERSION"
    bash "$t/rust/install.sh" --prefix="/opt/rust-$RUST_VERSION" --disable-ldconfig \
      --components="rustc,cargo,rust-std-${RUST_ARCH}-unknown-linux-gnu,clippy-preview,rustfmt-preview" > /dev/null
    rm -rf "$t/rust"; link_bins "/opt/rust-$RUST_VERSION/bin"; done_ "rust-$RUST_VERSION"; fi
  if ! have "java-$JAVA_VERSION"; then
    fetch "https://github.com/adoptium/temurin${JAVA_VERSION%%.*}-binaries/releases/download/jdk-${JAVA_VERSION%_*}%2B${JAVA_VERSION#*_}/OpenJDK${JAVA_VERSION%%.*}U-jdk_${JAVA_ARCH}_linux_hotspot_${JAVA_VERSION}.tar.gz" "$t/java.tar.gz" "$(sha JAVA)"
    rm -rf "/opt/java-$JAVA_VERSION"; install -d "/opt/java-$JAVA_VERSION"
    tar -xzf "$t/java.tar.gz" -C "/opt/java-$JAVA_VERSION" --strip-components=1 --no-same-owner; rm -f "$t/java.tar.gz"
    if [ ! -e /opt/java ] && [ ! -L /opt/java ] || [[ "$(readlink /opt/java)" == java-* ]]; then ln -sfn "java-$JAVA_VERSION" /opt/java
    else say "/opt/java is already there; it is kept"; fi
    link_bins "/opt/java-$JAVA_VERSION/bin"; done_ "java-$JAVA_VERSION"; fi
  if ! have "gitleaks-$GITLEAKS_VERSION"; then
    fetch "https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_linux_${GITLEAKS_ARCH}.tar.gz" "$t/gitleaks.tar.gz" "$(sha GITLEAKS)"
    tar -xzf "$t/gitleaks.tar.gz" -C "$t" gitleaks LICENSE && install -m 755 "$t/gitleaks" /usr/local/bin/gitleaks
    install -d "$LICENSES"; install -m 644 "$t/LICENSE" "$LICENSES/gitleaks.txt"
    done_ "gitleaks-$GITLEAKS_VERSION"; fi
  # Claude Code is not in the image: its terms don't let us hand out a copy. A started computer downloads it (--claude)
  [ "$IMAGE" = 1 ] || install_claude "$t"
  # ade: the release v<ADE_CLI_VERSION>: its ade must match both the pinned sha256 and the one its release.json (itself
  # pinned) names; ade-cli's own install.sh at that tag then stamps the version in. The environment cannot move the pin.
  if ! have "ade-$ADE_CLI_VERSION"; then
    unset ADE_CLI_REF ADE_CLI_BASE ADE_RELEASES_BASE
    mkdir -p "$t/ade-cli"
    fetch "https://github.com/better-ade/ade-cli/releases/download/v${ADE_CLI_VERSION}/release.json" "$t/release.json" "$ADE_CLI_RELEASE_SHA256"
    fetch "https://github.com/better-ade/ade-cli/releases/download/v${ADE_CLI_VERSION}/ade" "$t/ade-cli/ade" "$ADE_CLI_SHA256"
    fetch "https://raw.githubusercontent.com/better-ade/ade-cli/v${ADE_CLI_VERSION}/install.sh" "$t/ade-cli/install.sh" "$ADE_CLI_INSTALL_SHA256"
    python3 -c 'import json, sys
d = json.load(open(sys.argv[1]))
ok = d.get("component") == "ade-cli" and d.get("version") == sys.argv[2] and any(
    f.get("name") == "ade" and f.get("sha256") == sys.argv[3] for f in d.get("files", []))
sys.exit(0 if ok else 1)' "$t/release.json" "$ADE_CLI_VERSION" "$ADE_CLI_SHA256" || die "ade-cli's release.json for v$ADE_CLI_VERSION does not name the pinned ade"
    printf '%s\n' "$ADE_CLI_VERSION" > "$t/ade-cli/VERSION"
    bash "$t/ade-cli/install.sh" /usr/local < /dev/null
    done_ "ade-$ADE_CLI_VERSION"; fi
  # the Playwright MCP, for every user (PLAYWRIGHT_BROWSERS_PATH); then the one Chromium, where its Playwright looks
  export PLAYWRIGHT_BROWSERS_PATH=/opt/ms-playwright
  if ! have "playwright-mcp-$PLAYWRIGHT_MCP_VERSION"; then
    npm install -g --no-fund --no-audit "@playwright/mcp@${PLAYWRIGHT_MCP_VERSION}"
    npm cache clean --force > /dev/null 2>&1; rm -rf /root/.npm /root/.cache /tmp/node-compile-cache
    done_ "playwright-mcp-$PLAYWRIGHT_MCP_VERSION"; fi
  install_chromium "$t"
  # the Gemini CLI: the registry's tarball at the pin (npm pack writes it as published), checked against the pinned
  # integrity, then unpacked as it is, for every user. It has no dependencies; its optional ones (keytar, node-pty)
  # would come from the registry unpinned (npm fetched them even with --omit=optional), so npm does not install it.
  # Without them it keeps its sign-in in a file and runs commands without a pty. Its file list is kept for the image
  # test. No sign-in and no key are here.
  if ! have "gemini-cli-$GEMINI_CLI_VERSION"; then
    mkdir -p "$t/gemini"
    npm pack --loglevel=warn --pack-destination "$t/gemini" "@google/gemini-cli@${GEMINI_CLI_VERSION}" > /dev/null
    [ "$(integrity "$t/gemini/google-gemini-cli-${GEMINI_CLI_VERSION}.tgz")" = "$GEMINI_CLI_INTEGRITY" ] ||
      { rm -rf "$t/gemini"; die "@google/gemini-cli@$GEMINI_CLI_VERSION does not match its pinned integrity"; }
    p=/usr/local/lib/node_modules/@google/gemini-cli; rm -rf "$p"; install -d "$p" /usr/local/share/ade-computer
    tar -xzf "$t/gemini/google-gemini-cli-${GEMINI_CLI_VERSION}.tgz" -C "$p" --strip-components=1 --no-same-owner
    tar -tzf "$t/gemini/google-gemini-cli-${GEMINI_CLI_VERSION}.tgz" | sed -n 's|^package/||p' | LC_ALL=C sort > /usr/local/share/ade-computer/gemini-cli.files
    chmod -R a+rX "$p"; chmod 755 "$p/bundle/gemini.js"; ln -sf ../lib/node_modules/@google/gemini-cli/bundle/gemini.js /usr/local/bin/gemini
    npm cache clean --force > /dev/null 2>&1; rm -rf /root/.npm /root/.cache /tmp/node-compile-cache
    done_ "gemini-cli-$GEMINI_CLI_VERSION"; fi
  install -m 755 "$here/apps.sh" /usr/local/bin/ade-computer-apps
  install_apps "$t"
  rm -rf "$t"
  # the marker an ADE computer has, in the image and on a plain machine: one line, the version
  printf '%s\n' "$ADE_COMPUTER_VERSION" > /etc/ade-computer
  if [ "$IMAGE" = 1 ]; then
    # the container-only marker (the desktop listens beyond loopback only where it exists), the sandbox-aware wrappers
    # on PATH, and every login shell's settings: the pins stay pinned, the browser is found
    echo "$ADE_COMPUTER_VERSION" > /etc/ade-computer-image
    install -m 755 "$here/code.sh" /usr/local/bin/code
    install -D -m 644 "$here/third-party.txt" /usr/local/share/ade-computer/third-party.txt
    printf '%s\n' '# ade-computer (image/install.sh): pinned tools stay at their pins; Playwright finds its Chromium' \
      'export PLAYWRIGHT_BROWSERS_PATH=/opt/ms-playwright DISABLE_AUTOUPDATER=1 ADE_NO_AUTO_UPDATE=1 ADE_NO_CLAUDE_UPDATE=1' \
      '# Java, and what `go install` and `cargo install` put in the home (after everything else on PATH)' \
      'export JAVA_HOME=/opt/java PATH="$PATH:$HOME/go/bin:$HOME/.cargo/bin"' > /etc/profile.d/ade-computer.sh
    # the Gemini CLI's system settings (they override every user's and project's): it stays at its pin (no update and
    # no update check) and sends no usage statistics. The keys, for that version:
    # https://github.com/google-gemini/gemini-cli/blob/v0.73.0/docs/reference/configuration.md
    install -d -m 755 /etc/gemini-cli
    printf '%s\n' '{' '  "general": { "enableAutoUpdate": false, "enableAutoUpdateNotification": false },' \
      '  "privacy": { "usageStatisticsEnabled": false }' '}' > /etc/gemini-cli/settings.json
    chmod 644 /etc/gemini-cli/settings.json
  fi
  install_user
}

# install_claude <tmp>: Claude Code's native build at the pin, kept in /opt (a home may be a volume); in the image neither
# its own updater nor ade's daily `claude update` moves it (DISABLE_AUTOUPDATER, ADE_NO_CLAUDE_UPDATE); no login is here
install_claude() { local t="$1"
  if ! have "claude-$CLAUDE_VERSION"; then
    fetch "https://downloads.claude.ai/claude-code-releases/${CLAUDE_VERSION}/linux-${CLAUDE_ARCH}/claude" "$t/claude" "$(sha CLAUDE)"
    install -d /opt/claude && install -m 755 "$t/claude" "/opt/claude/claude-${CLAUDE_VERSION}"
    ln -sfn "/opt/claude/claude-${CLAUDE_VERSION}" /usr/local/bin/claude
    done_ "claude-$CLAUDE_VERSION"; fi
}
# install_browser_extension <tmp>: the ADE Browser extension at its pin, root's and read-only, in a folder of its own that
# only the chromium wrapper names. Never a policy or /usr/share/chromium/extensions: the agents' Playwright reads those too
install_browser_extension() { local t="$1" d=/opt/ade-browser-extension
  have "ade-browser-extension-$ADE_BROWSER_EXTENSION_COMMIT" && return 0
  fetch "https://github.com/better-ade/ade-browser-extension/archive/${ADE_BROWSER_EXTENSION_COMMIT}.tar.gz" "$t/ade-browser-extension.tar.gz" "$ADE_BROWSER_EXTENSION_SHA256"
  rm -rf "$t/abe" "$d"; install -d "$t/abe"; tar -xzf "$t/ade-browser-extension.tar.gz" -C "$t/abe" --strip-components=1 --no-same-owner
  python3 -c 'import json, sys
m = json.load(open(sys.argv[1])); sys.exit(not (m["version"] == sys.argv[2] and m.get("key")))' "$t/abe/extension/manifest.json" "$ADE_BROWSER_EXTENSION_VERSION" ||
    die "the ADE Browser extension is not version $ADE_BROWSER_EXTENSION_VERSION with its key"
  rm -rf "$t/abe/extension/test" "$t/abe/extension/store"
  install -D -m 644 "$t/abe/LICENSE" "$LICENSES/ade-browser-extension/LICENSE"
  mv "$t/abe/extension" "$d"; chown -R root:root "$d"; chmod -R u=rwX,go=rX "$d"
  done_ "ade-browser-extension-$ADE_BROWSER_EXTENSION_COMMIT"
}
# install_chromium <tmp>: the one browser, the desktop's and the agents'. It sits in /opt/chromium; the folder the Playwright
# MCP looks in (its own revision's name) points there, so the MCP and `ade shot` find it with nothing to configure
install_chromium() { local t="$1" d=/opt/chromium b=/opt/ms-playwright key full shell f
  if ! have "chromium-$CHROMIUM_VERSION"; then
    # a Chromium somebody else put there stays: ours is known by the file .ade-computer in it
    [ ! -e "$d" ] || [ -e "$d/.ade-computer" ] || die "$d is already there and is not from this script: move it away, then run this again"
    fetch "https://github.com/ungoogled-software/ungoogled-chromium-portablelinux/releases/download/${CHROMIUM_RELEASE}/ungoogled-chromium-${CHROMIUM_VERSION}-${CHROMIUM_ARCH}_linux.tar.xz" "$t/chromium.tar.xz" "$(sha CHROMIUM)"
    rm -rf "$d.ade-new"; install -d "$d.ade-new"; tar -xJf "$t/chromium.tar.xz" -C "$d.ade-new" --strip-components=1 --no-same-owner; rm -f "$t/chromium.tar.xz"
    rm -f "$d.ade-new/chromedriver" "$d.ade-new"/locales/*.pak.info; : > "$d.ade-new/.ade-computer"; chmod -R a+rX "$d.ade-new"
    rm -rf "$d"; mv "$d.ade-new" "$d"
    done_ "chromium-$CHROMIUM_VERSION"; fi
  key="chromium-$CHROMIUM_VERSION-mcp-$PLAYWRIGHT_MCP_VERSION"
  if ! have "$key"; then
    read -r full shell < <(python3 -c 'import json, sys
r = {b["name"]: b["revision"] for b in json.load(open(sys.argv[1]))["browsers"]}
print(r["chromium"], r["chromium-headless-shell"])' "$(npm root -g)/@playwright/mcp/node_modules/playwright-core/browsers.json") || die "the Playwright MCP names no Chromium revision"
    rm -rf "$b/chromium-$full" "$b/chromium_headless_shell-$shell"
    install -d "$b/chromium-$full" "$b/chromium_headless_shell-$shell/chrome-headless-shell-linux$PW_ARCH"
    ln -sfn "$d" "$b/chromium-$full/chrome-linux$PW_ARCH"
    ln -sfn "$d/chrome" "$b/chromium_headless_shell-$shell/chrome-headless-shell-linux$PW_ARCH/chrome-headless-shell"
    for f in "$b/chromium-$full" "$b/chromium_headless_shell-$shell"; do touch "$f/INSTALLATION_COMPLETE" "$f/DEPENDENCIES_VALIDATED"; done
    chmod -R a+rX "$b"; done_ "$key"; fi
  [ "$IMAGE" = 1 ] || return 0
  install_browser_extension "$t"
  install -m 755 "$here/chromium.sh" /usr/local/bin/chromium
  install -d -m 755 /etc/chromium/policies/managed
  printf '%s\n' '{' '  "MetricsReportingEnabled": false,' '  "DefaultBrowserSettingEnabled": false' '}' \
    > /etc/chromium/policies/managed/ade-computer.json
}

install_apps() { local t="$1" before f
  # VSCodium: its package would add Microsoft's apt repository; that is refused, so packages.txt stays the one apt list;
  # should it add one anyway, only the files it added are removed
  echo 'codium codium/add-microsoft-repo boolean false' | debconf-set-selections
  if ! have "vscodium-$VSCODIUM_VERSION"; then
    fetch "https://github.com/VSCodium/vscodium/releases/download/${VSCODIUM_VERSION}/codium_${VSCODIUM_VERSION}_${ARCH}.deb" "$t/codium.deb" "$(sha VSCODIUM)"
    before="$(ls /etc/apt/sources.list.d/vscode.* /etc/apt/trusted.gpg.d/microsoft.gpg /usr/share/keyrings/microsoft.gpg 2> /dev/null || true)"
    apt_local "$t/codium.deb"
    for f in /etc/apt/sources.list.d/vscode.* /etc/apt/trusted.gpg.d/microsoft.gpg /usr/share/keyrings/microsoft.gpg; do
      [ -e "$f" ] || continue
      printf '%s\n' "$before" | grep -qxF "$f" || rm -f "$f"
    done
    done_ "vscodium-$VSCODIUM_VERSION"; fi
  if ! have "dbeaver-$DBEAVER_VERSION"; then
    fetch "https://github.com/dbeaver/dbeaver/releases/download/${DBEAVER_VERSION}/dbeaver-ce-${DBEAVER_VERSION}-linux-${DBEAVER_ARCH}.deb" "$t/dbeaver.deb" "$(sha DBEAVER)"
    apt_local "$t/dbeaver.deb"; done_ "dbeaver-$DBEAVER_VERSION"; fi
  [ -e /usr/bin/dbeaver ] || [ -e /usr/local/bin/dbeaver ] || ln -s /usr/share/dbeaver-ce/dbeaver /usr/local/bin/dbeaver
  # the ADE terminal, from its release's .deb for this architecture
  if ! have "ade-terminal-$ADE_TERMINAL_VERSION"; then
    fetch "https://github.com/better-ade/ade-terminal/releases/download/v${ADE_TERMINAL_VERSION}/Better.Terminal_${ADE_TERMINAL_VERSION}_${ARCH}.deb" "$t/ade-terminal.deb" "$(sha ADE_TERMINAL)"
    apt_local "$t/ade-terminal.deb"; done_ "ade-terminal-$ADE_TERMINAL_VERSION"; fi
  [ "$IMAGE" = 1 ] || return 0
  # the image's own menu entries (and desktop launchers), in place of the packages' own; VSCodium goes through the code
  # wrapper (its sandbox only where a user namespace can be made) and uses no keyring (there is none)
  entry chromium "Chromium" "/usr/local/bin/chromium %U" /opt/chromium/product_logo_48.png "Network;WebBrowser;" "text/html;x-scheme-handler/http;x-scheme-handler/https;"
  entry code "VSCodium" "/usr/local/bin/code --password-store=basic %F" vscodium "Development;IDE;"
  entry putty "PuTTY" "putty" putty "Network;RemoteAccess;"
  entry dbeaver "DBeaver Community" "/usr/share/dbeaver-ce/dbeaver" /usr/share/dbeaver-ce/dbeaver.png "Development;Database;"
  entry sqlitebrowser "DB Browser for SQLite" "sqlitebrowser %f" sqlitebrowser "Development;Database;"
  entry better-terminal "ADE terminal" "better-terminal" better-terminal "System;TerminalEmulator;"
  # the PDF viewer and LibreOffice's Writer, Calc and Impress, each for its own documents
  entry atril "PDF viewer" "atril %U" atril "Office;Viewer;" "application/pdf;"
  entry libreoffice-writer "LibreOffice Writer" "libreoffice --writer %U" libreoffice-writer "Office;WordProcessor;" \
    "application/vnd.oasis.opendocument.text;application/vnd.openxmlformats-officedocument.wordprocessingml.document;"
  entry libreoffice-calc "LibreOffice Calc" "libreoffice --calc %U" libreoffice-calc "Office;Spreadsheet;" \
    "application/vnd.oasis.opendocument.spreadsheet;application/vnd.openxmlformats-officedocument.spreadsheetml.sheet;"
  entry libreoffice-impress "LibreOffice Impress" "libreoffice --impress %U" libreoffice-impress "Office;Presentation;" \
    "application/vnd.oasis.opendocument.presentation;application/vnd.openxmlformats-officedocument.presentationml.presentation;"
  hide /usr/share/applications/com.visualstudio.CodeOSS.desktop; hide /usr/share/applications/com.visualstudio.CodeOSS.UrlHandler.desktop
  hide /usr/share/applications/dbeaver-ce.desktop; hide "/usr/share/applications/Better Terminal.desktop"
  hide /usr/share/applications/putty.desktop; hide /usr/share/applications/sqlitebrowser.desktop
  hide /usr/share/applications/atril.desktop; hide /usr/share/applications/libreoffice-writer.desktop
  hide /usr/share/applications/libreoffice-calc.desktop; hide /usr/share/applications/libreoffice-impress.desktop
  # Impress pulls in Draw; neither Draw nor LibreOffice's Start Center is offered in the menu
  hide /usr/share/applications/libreoffice-draw.desktop; hide /usr/share/applications/libreoffice-startcenter.desktop
  # links open in Chromium: XFCE's helper and sensible-browser go through x-www-browser; xdg-mime reads mimeapps.list.
  # A PDF opens in Atril; the OpenDocument and Microsoft Office documents in the matching LibreOffice app.
  update-alternatives --install /usr/bin/x-www-browser x-www-browser /usr/local/bin/chromium 200
  install -d /etc/xdg
  printf '%s\n' '[Default Applications]' 'x-scheme-handler/http=ade-computer-chromium.desktop' \
    'x-scheme-handler/https=ade-computer-chromium.desktop' 'text/html=ade-computer-chromium.desktop' \
    'application/pdf=ade-computer-atril.desktop' \
    'application/vnd.oasis.opendocument.text=ade-computer-libreoffice-writer.desktop' \
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document=ade-computer-libreoffice-writer.desktop' \
    'application/vnd.oasis.opendocument.spreadsheet=ade-computer-libreoffice-calc.desktop' \
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet=ade-computer-libreoffice-calc.desktop' \
    'application/vnd.oasis.opendocument.presentation=ade-computer-libreoffice-impress.desktop' \
    'application/vnd.openxmlformats-officedocument.presentationml.presentation=ade-computer-libreoffice-impress.desktop' \
    > /etc/xdg/mimeapps.list
  update-desktop-database /usr/share/applications 2> /dev/null || true
}

install_user() { local u1000 made=0
  if ! id ade > /dev/null 2>&1; then
    u1000="$(getent passwd 1000 | cut -d: -f1)"
    if [ "$IMAGE" = 1 ] && [ "$u1000" = ubuntu ]; then userdel -r ubuntu > /dev/null 2>&1 || userdel ubuntu; u1000=""; fi
    if [ -z "$u1000" ]; then useradd -m -u 1000 -U -s /bin/bash ade
    else useradd -m -U -s /bin/bash ade; say "uid 1000 is $u1000's, so ade is uid $(id -u ade)"; fi
    made=1
  fi
  # sudo without a password for an ade this script made (and in the image): the computer is the wall. An ade account
  # that was already there keeps its own sudo rules.
  if [ "$made" = 1 ] || [ "$IMAGE" = 1 ]; then
    echo 'ade ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/ade && chmod 440 /etc/sudoers.d/ade
    say "the user ade has sudo without a password"
  else say "the user ade was already there; its sudo rules are left as they are"; fi
  install -d -o ade -g ade -m 755 /home/ade/Project /home/ade/Desktop /home/ade/.config
}

install_desktop() {
  apt_install desktop
  # noVNC: the address alone opens the desktop, scaled to the browser window
  printf '%s\n' '<!DOCTYPE html><meta http-equiv="refresh" content="0; url=vnc.html?autoconnect=1&amp;resize=remote">' \
    '<a href="vnc.html?autoconnect=1&amp;resize=remote">vnc.html</a>' > /usr/share/novnc/index.html
  # the X socket folder, writable by Xvfb as ade
  install -d -m 1777 /tmp/.X11-unix
  install -m 755 "$here/start.sh" /usr/local/bin/ade-computer-start
  install -m 755 "$here/health.sh" /usr/local/bin/ade-computer-health
  install -m 755 "$here/schedules.sh" /usr/local/bin/ade-computer-schedules
  install -m 755 "$here/terminal.sh" /usr/local/bin/ade-computer-terminal
  install -m 755 "$here/start-here.sh" /usr/local/bin/ade-computer-start-here
  install -m 755 "$here/desktop-mcp.py" /usr/local/bin/ade-desktop-mcp
  install -d /usr/local/share/ade-computer && install -m 644 "$here/novnc-proxy.py" /usr/local/share/ade-computer/novnc-proxy.py
  entry xfce4-terminal "Terminal" "xfce4-terminal --working-directory=/home/ade" utilities-terminal "System;TerminalEmulator;"
  entry start-here "Start here" "xfce4-terminal --title=Start-here --working-directory=/home/ade --geometry=110x32+70+60 --command=/usr/local/bin/ade-computer-start-here" utilities-terminal "System;"
  # the first terminal: opened by the desktop session each time it starts, not maximised and away from the left edge
  # (the remote-desktop page's side handle sits there)
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=ADE' 'Comment=A terminal running ade' \
    'Exec=xfce4-terminal --title=ADE --working-directory=/home/ade --geometry=110x32+70+40 --command=/usr/local/bin/ade-computer-terminal' \
    'Terminal=false' 'X-XFCE-Autostart-Override=true' > /etc/xdg/autostart/ade-computer-terminal.desktop
  # no screensaver or lock screen (the VNC password is the lock), no power manager
  rm -f /etc/xdg/autostart/xfce4-screensaver.desktop /etc/xdg/autostart/xscreensaver.desktop \
    /etc/xdg/autostart/light-locker.desktop /etc/xdg/autostart/xfce4-power-manager.desktop
}

case "${1:-}" in
  --tools) install_tools ;;
  --desktop) install_desktop ;;
  --all) install_desktop; install_tools ;;
  --claude) . "$here/versions.env"; t=/var/cache/ade-computer-claude; rm -rf "$t"; install -d -m 700 "$t"; trap 'rm -rf "$t"' EXIT; install_claude "$t" ;;
  *) echo "usage: install.sh --tools | --desktop | --all | --claude" >&2; exit 2 ;;
esac
say "done ($1)"
