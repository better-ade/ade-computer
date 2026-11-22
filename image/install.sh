#!/bin/bash
# install.sh --tools | --desktop | --all: the whole installation of an ADE computer, as root, on Ubuntu 24.04: the
# Dockerfile runs it (both parts), and so can a plain Ubuntu 24.04 machine (sudo bash image/install.sh --tools; another
# driver's machine that has its own desktop runs --tools only). It reads packages.txt and versions.env beside it, asks
# nothing, and is safe to run again (a pinned download already installed at its version is not fetched twice).
#   --tools    everything but the desktop: the [tools] packages of packages.txt (Ubuntu's versions, no recommended
#              packages); each pinned tool of versions.env from its publisher over https, checked against its sha256
#              before use (Node, bun, gitleaks, Claude Code, ade, the Playwright MCP and its Chromium); the desktop apps
#              (VS Code, DBeaver, the ADE terminal on amd64, PuTTY, DB Browser for SQLite, psql, mysql, sqlite3) with
#              their menu entries; the user ade with sudo. Nothing in it assumes a container.
#   --desktop  the [desktop] packages (XFCE, Xvfb, x11vnc, noVNC, websockify, tini) and the computer's own scripts:
#              ade-computer-start (the desktop behind its password), ade-computer-health, ade-computer-terminal.
# The user ade: uid 1000 when it is free. Building the image (ADE_COMPUTER_IMAGE=1, set by the Dockerfile only), the
# base image's own user ubuntu gives up uid 1000 to ade; on any other machine no user is ever removed, and ade takes
# the next free uid when 1000 is taken. Nothing here holds or takes a secret.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
say() { echo "install: $*"; }
die() { echo "install: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "run it as root: sudo bash $0 ${1:---tools}"
grep -q '^VERSION_ID="24.04"' /etc/os-release 2> /dev/null && grep -q '^ID=ubuntu' /etc/os-release || die "this installs on Ubuntu 24.04 only"
export DEBIAN_FRONTEND=noninteractive
# the architecture, from dpkg (so one Dockerfile serves both), and the name each publisher uses for it
ARCH="$(dpkg --print-architecture)"
case "$ARCH" in
  amd64) DBEAVER_ARCH=x86_64; NODE_ARCH=x64; BUN_BUILD=bun-linux-x64-baseline; GITLEAKS_ARCH=x64; CLAUDE_ARCH=x64 ;;
  arm64) DBEAVER_ARCH=aarch64; NODE_ARCH=arm64; BUN_BUILD=bun-linux-aarch64; GITLEAKS_ARCH=arm64; CLAUDE_ARCH=arm64 ;;
  *) die "no pins for the architecture $ARCH (amd64 and arm64 only)" ;;
esac
STAMPS=/var/lib/ade-computer/installed
# sha <NAME>: NAME_SHA256_<arch> from versions.env
sha() { local v="${1}_SHA256_${ARCH}"; printf '%s' "${!v}"; }
# fetch <url> <file> <sha256>: https only (redirects too); the file is removed unless its sha256 matches
fetch() { curl -fsSL --proto '=https' --proto-redir '=https' --tlsv1.2 --retry 3 -o "$2" "$1" && echo "$3  $2" | sha256sum -c --quiet - || { rm -f "$2"; die "$1 does not match its pinned sha256"; }; }
# have <key> / done_ <key>: a pinned install already made at this version and architecture (key = name-version)
have() { [ -f "$STAMPS/$1-$ARCH" ] && { say "$1 already installed"; return 0; }; return 1; }
done_() { mkdir -p "$STAMPS" && : > "$STAMPS/$1-$ARCH"; }
# apt_section <tools|desktop>: that section of packages.txt, one name per line
apt_section() { awk -v s="[$1]" '/^# \[/ {on = ($2 == s); next} on && !/^#/ && NF {print $1}' "$here/packages.txt"; }
apt_install() {
  PKGS=($(apt_section "$1"))
  [ "${#PKGS[@]}" -gt 0 ] || die "packages.txt has no [$1] section"
  apt-get update -q
  apt-get install -y -q --no-install-recommends -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold "${PKGS[@]}"
  rm -rf /var/lib/apt/lists/* /var/cache/apt/archives/*.deb
}
# entry <id> <name> <exec> <icon> <categories>: the menu entry /usr/share/applications/ade-computer-<id>.desktop (the
# start script also puts a copy on the Desktop)
entry() { local f="/usr/share/applications/ade-computer-$1.desktop"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' "Name=$2" "Exec=$3" "Icon=$4" 'Terminal=false' "Categories=$5" > "$f"
  if command -v desktop-file-validate > /dev/null; then desktop-file-validate "$f"; fi; }
# hide <file>: a package's own menu entry, hidden where ours replaces it
hide() { [ ! -f "$1" ] || desktop-file-edit --set-key=NoDisplay --set-value=true "$1"; }

install_tools() {
  # shellcheck source=/dev/null
  . "$here/versions.env"
  local t; t="$(mktemp -d)"
  apt_install tools
  # bat is batcat on Ubuntu; ade looks for both, people type bat
  ln -sf /usr/bin/batcat /usr/local/bin/bat
  sed -i 's/^# *\(en_US.UTF-8 UTF-8\)/\1/' /etc/locale.gen && locale-gen > /dev/null
  # Node (into /usr/local: node, npm, npx)
  if ! have "node-$NODE_VERSION"; then
    fetch "https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-${NODE_ARCH}.tar.xz" "$t/node.tar.xz" "$(sha NODE)"
    tar -xJf "$t/node.tar.xz" -C /usr/local --strip-components=1 --no-same-owner --exclude='*.md' --exclude=LICENSE
    done_ "node-$NODE_VERSION"; fi
  if ! have "bun-$BUN_VERSION"; then
    fetch "https://github.com/oven-sh/bun/releases/download/bun-v${BUN_VERSION}/${BUN_BUILD}.zip" "$t/bun.zip" "$(sha BUN)"
    unzip -q -o "$t/bun.zip" -d "$t" && install -m 755 "$t/$BUN_BUILD/bun" /usr/local/bin/bun && ln -sf bun /usr/local/bin/bunx
    done_ "bun-$BUN_VERSION"; fi
  if ! have "gitleaks-$GITLEAKS_VERSION"; then
    fetch "https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_linux_${GITLEAKS_ARCH}.tar.gz" "$t/gitleaks.tar.gz" "$(sha GITLEAKS)"
    tar -xzf "$t/gitleaks.tar.gz" -C "$t" gitleaks && install -m 755 "$t/gitleaks" /usr/local/bin/gitleaks
    done_ "gitleaks-$GITLEAKS_VERSION"; fi
  # Claude Code: the native build at the pin, kept in /opt (a home may be a volume) and never updated in place
  # (DISABLE_AUTOUPDATER); the owner signs in inside the computer, so no login is here
  if ! have "claude-$CLAUDE_VERSION"; then
    fetch "https://downloads.claude.ai/claude-code-releases/${CLAUDE_VERSION}/linux-${CLAUDE_ARCH}/claude" "$t/claude" "$(sha CLAUDE)"
    install -d /opt/claude && install -m 755 "$t/claude" "/opt/claude/claude-${CLAUDE_VERSION}"
    ln -sf "/opt/claude/claude-${CLAUDE_VERSION}" /usr/local/bin/claude
    done_ "claude-$CLAUDE_VERSION"; fi
  # ade: ade-cli's own install.sh, run from a folder holding the pinned commit's ade, install.sh and VERSION
  if ! have "ade-$ADE_CLI_COMMIT"; then
    mkdir -p "$t/ade-cli"
    fetch "https://raw.githubusercontent.com/better-ade/ade-cli/${ADE_CLI_COMMIT}/ade" "$t/ade-cli/ade" "$ADE_CLI_SHA256"
    fetch "https://raw.githubusercontent.com/better-ade/ade-cli/${ADE_CLI_COMMIT}/install.sh" "$t/ade-cli/install.sh" "$ADE_CLI_INSTALL_SHA256"
    printf '%s\n' "$ADE_CLI_VERSION" > "$t/ade-cli/VERSION"
    bash "$t/ade-cli/install.sh" /usr/local < /dev/null
    done_ "ade-$ADE_CLI_COMMIT"; fi
  # the Playwright MCP, and Chromium through its own Playwright, for every user (PLAYWRIGHT_BROWSERS_PATH)
  export PLAYWRIGHT_BROWSERS_PATH=/opt/ms-playwright
  if ! have "playwright-mcp-$PLAYWRIGHT_MCP_VERSION"; then
    npm install -g --no-fund --no-audit "@playwright/mcp@${PLAYWRIGHT_MCP_VERSION}"
    playwright-mcp install-browser chromium
    chmod -R a+rX /opt/ms-playwright
    npm cache clean --force > /dev/null 2>&1; rm -rf /root/.npm /root/.cache
    done_ "playwright-mcp-$PLAYWRIGHT_MCP_VERSION"; fi
  install -m 755 "$here/chromium.sh" /usr/local/bin/chromium
  install -m 755 "$here/apps.sh" /usr/local/bin/ade-computer-apps
  install_apps "$t"
  rm -rf "$t"
  # every login shell: the pins stay pinned, the browser is found
  printf '%s\n' '# ade-computer (image/install.sh): pinned tools stay at their pins; Playwright finds its Chromium' \
    'export PLAYWRIGHT_BROWSERS_PATH=/opt/ms-playwright DISABLE_AUTOUPDATER=1 ADE_NO_AUTO_UPDATE=1' > /etc/profile.d/ade-computer.sh
  install_user
}

install_apps() { local t="$1"
  # VS Code: its package would add Microsoft's apt repository; that is refused, so packages.txt stays the one apt list
  echo 'code code/add-microsoft-repo boolean false' | debconf-set-selections
  if ! have "vscode-$VSCODE_VERSION"; then
    fetch "https://update.code.visualstudio.com/${VSCODE_VERSION}/linux-deb-${NODE_ARCH}/stable" "$t/code.deb" "$(sha VSCODE)"
    dpkg -i --force-confdef --force-confold "$t/code.deb"; done_ "vscode-$VSCODE_VERSION"; fi
  rm -f /etc/apt/sources.list.d/vscode.* /etc/apt/trusted.gpg.d/microsoft.gpg /usr/share/keyrings/microsoft.gpg
  if ! have "dbeaver-$DBEAVER_VERSION"; then
    fetch "https://github.com/dbeaver/dbeaver/releases/download/${DBEAVER_VERSION}/dbeaver-ce-${DBEAVER_VERSION}-linux-${DBEAVER_ARCH}.deb" "$t/dbeaver.deb" "$(sha DBEAVER)"
    dpkg -i --force-confdef --force-confold "$t/dbeaver.deb"; done_ "dbeaver-$DBEAVER_VERSION"; fi
  [ -e /usr/bin/dbeaver ] || ln -sf /usr/share/dbeaver-ce/dbeaver /usr/local/bin/dbeaver
  # the ADE terminal: amd64 only (its release has no Linux arm64 build); ade-computer-apps says so on arm64
  if [ "$ARCH" = amd64 ] && ! have "ade-terminal-$ADE_TERMINAL_VERSION"; then
    fetch "https://github.com/better-ade/ade-terminal/releases/download/v${ADE_TERMINAL_VERSION}/Better.Terminal_${ADE_TERMINAL_VERSION}_amd64.deb" "$t/ade-terminal.deb" "$ADE_TERMINAL_SHA256"
    dpkg -i --force-confdef --force-confold "$t/ade-terminal.deb"; done_ "ade-terminal-$ADE_TERMINAL_VERSION"; fi
  [ "$ARCH" = amd64 ] || say "the ADE terminal is not installed: better-ade/ade-terminal has no Linux $ARCH build"
  # (dpkg -i, not apt: their dependencies are in packages.txt already, and a missing one fails here)
  # VS Code without Electron's own sandbox (Docker's default seccomp refuses its namespaces on a Linux kernel; the
  # computer is the wall, as for Chromium) and without a keyring (there is none: basic password store)
  entry code "Visual Studio Code" "/usr/share/code/code --no-sandbox --password-store=basic %F" vscode "Development;IDE;"
  entry putty "PuTTY" "putty" putty "Network;RemoteAccess;"
  entry dbeaver "DBeaver Community" "/usr/share/dbeaver-ce/dbeaver" /usr/share/dbeaver-ce/dbeaver.png "Development;Database;"
  entry sqlitebrowser "DB Browser for SQLite" "sqlitebrowser %f" sqlitebrowser "Development;Database;"
  [ "$ARCH" != amd64 ] || entry better-terminal "ADE terminal" "better-terminal" better-terminal "System;TerminalEmulator;"
  hide /usr/share/applications/code.desktop; hide /usr/share/applications/com.microsoft.VSCode.desktop
  hide /usr/share/applications/dbeaver-ce.desktop; hide "/usr/share/applications/Better Terminal.desktop"
  hide /usr/share/applications/putty.desktop; hide /usr/share/applications/sqlitebrowser.desktop
  update-desktop-database /usr/share/applications 2> /dev/null || true
}

install_user() { local u1000
  if ! id ade > /dev/null 2>&1; then
    u1000="$(getent passwd 1000 | cut -d: -f1)"
    if [ "${ADE_COMPUTER_IMAGE:-}" = 1 ] && [ "$u1000" = ubuntu ]; then userdel -r ubuntu > /dev/null 2>&1 || userdel ubuntu; u1000=""; fi
    if [ -z "$u1000" ]; then useradd -m -u 1000 -U -s /bin/bash ade
    else useradd -m -U -s /bin/bash ade; say "uid 1000 is $u1000's, so ade is uid $(id -u ade)"; fi
  fi
  # sudo without a password: the computer (container or machine) is the wall
  echo 'ade ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/ade && chmod 440 /etc/sudoers.d/ade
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
  install -m 755 "$here/terminal.sh" /usr/local/bin/ade-computer-terminal
  entry xfce4-terminal "Terminal" "xfce4-terminal --working-directory=/home/ade" utilities-terminal "System;TerminalEmulator;"
  # the first terminal: opened by the desktop session each time it starts
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=ADE' 'Comment=A terminal running ade' \
    'Exec=xfce4-terminal --title=ADE --working-directory=/home/ade --command=/usr/local/bin/ade-computer-terminal' \
    'Terminal=false' 'X-XFCE-Autostart-Override=true' > /etc/xdg/autostart/ade-computer-terminal.desktop
  # no screensaver or lock screen (the VNC password is the lock), no power manager
  rm -f /etc/xdg/autostart/xfce4-screensaver.desktop /etc/xdg/autostart/xscreensaver.desktop \
    /etc/xdg/autostart/light-locker.desktop /etc/xdg/autostart/xfce4-power-manager.desktop
}

case "${1:-}" in
  --tools) install_tools ;;
  --desktop) install_desktop ;;
  --all) install_desktop; install_tools ;;
  *) echo "usage: install.sh --tools | --desktop | --all" >&2; exit 2 ;;
esac
say "done ($1)"
