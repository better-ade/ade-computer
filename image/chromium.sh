#!/bin/bash
# chromium: the open Chromium (ungoogled-chromium) for ade, from a terminal, the menu and a link alike: the desktop's
# browser, and the same one the pinned Playwright MCP drives for the agents. Its sandbox stays on where this computer
# can make a user namespace; where it cannot (Docker's default seccomp on a Linux kernel refuses them), it runs without
# it, and a hostile page then runs as ade (README). It has no Safe Browsing: ungoogled-chromium takes Google's list of
# dangerous sites out, so nothing warns about a known bad page. There is no keyring here: its saved passwords stay in its profile
# (--password-store=basic).
# It loads the ADE Browser extension (/opt/ade-browser-extension) in the desktop's own profile only: not headless, not with
# another profile, not driven over a debugging port. The agents' Playwright runs /opt/chromium/chrome itself, so it never
# passes here. The file ~/.config/ade-computer/no-browser-extension turns it off.
set -u
c=/opt/chromium/chrome
[ -x "$c" ] || { echo "chromium: it is not in ${c%/*}" >&2; exit 1; }
x=/opt/ade-browser-extension home="${HOME:-/nonexistent}"; cfg="${XDG_CONFIG_HOME:-$home/.config}"
[ -f "$x/manifest.json" ] && [ ! -e "$home/.config/ade-computer/no-browser-extension" ] || x=""
[ -z "${CHROME_USER_DATA_DIR:-}" ] || x=""
for a in "$@"; do case "$a" in -*) a="${a#-}"; a="${a#-}"   # Chromium takes -switch as it takes --switch
  case "$a" in headless*|user-data-dir*|remote-debugging-*|load-extension*|disable-extensions*|version) x="" ;; esac ;; esac; done
# host: the one hub of this computer registers its native host for Chromium. A manifest that is there is left as it is;
# with no hub, or more than one, nothing is chosen here (bin/browser extension install --chromium in the hub does it).
# The hub writes for every browser it finds, over another hub's, so it is shown a folder with only Chromium in it
host() { local f h="" p t m=NativeMessagingHosts/dev.ade.browser.json
  [ ! -e "$cfg/chromium/$m" ] && [ ! -L "$cfg/chromium/$m" ] || return 0
  for f in "$home"/.agent-hub/*/hub-path; do [ -f "$f" ] || continue
    p=""; IFS= read -r p < "$f" || [ -n "$p" ] || continue
    case "$p" in /*) ;; *) continue ;; esac
    [ -x "$p/bin/browser" ] && [ -x "$p/bin/browser-host" ] && [ "$p" != "$h" ] || continue
    [ -z "$h" ] || return 0
    h="$p"; done
  [ -n "$h" ] && t="$(mktemp -d)" || return 0
  mkdir "$t/chromium" && ( cd "$h" && XDG_CONFIG_HOME="$t" timeout -k 2 10 ./bin/browser extension install --chromium ) < /dev/null > /dev/null 2>&1 &&
    [ -f "$t/chromium/$m" ] && mkdir -p "$cfg/chromium/${m%/*}" && mv -n "$t/chromium/$m" "$cfg/chromium/$m" 2> /dev/null
  rm -rf "$t"; }
if [ -n "$x" ]; then host || true; set -- "--load-extension=$x" "$@"; fi
if unshare -U true 2> /dev/null; then exec "$c" --password-store=basic "$@"; fi
exec "$c" --no-sandbox --password-store=basic "$@"
