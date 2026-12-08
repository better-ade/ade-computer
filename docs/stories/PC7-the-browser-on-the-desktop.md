# PC7: Brave is the desktop's browser

Status: **Approved** (owner, 2026-12-08: "no browser inside vnc?", "yes please" to building it and releasing 0.1.2,
"we need to install it by default on ade-computer", then "can we install a brave or chrome browser"). The coordinator
picked Brave and said so: both have amd64 and arm64 builds, but Google removes old Chrome .debs from its repository,
so a pinned Chrome would stop building; every Brave release stays on GitHub with its sha256.
Risk: **medium** (a new pinned download in the image, as PC6's. Nothing touches secrets, sign-in or a live system).
Verification: `bash tests/run.sh` (README, "Verification command"). It builds the image only with
`ADE_COMPUTER_IMAGE_TESTS=1`, as CI's `pull_request` run does (ubuntu-24.04, amd64). The reviewer records the local
run and that CI run.

## Today
The image's only browser is Playwright's Chromium, behind the `chromium` wrapper, for the agents. A person on the
desktop finds no browser: the menu and the Desktop have none, and a link has nowhere to open
(`xdg-mime query default x-scheme-handler/https` names XFCE's helper; `x-www-browser` has no alternative).

## The change
- `versions.env`: `BRAVE_VERSION=1.100.62` with `BRAVE_SHA256_amd64` and `BRAVE_SHA256_arm64`, the sha256s of the
  release's `brave-browser-<version>-linux-<arch>.zip` (its `.zip.sha256` files).
- `install.sh`, image only (`install_brave`, before `install_apps`, whose `x-www-browser` needs the wrapper): `fetch` the zip (https, sha256 checked), unpack it into
  `/opt/brave.com/brave`, and remove its `cron` folder (the job that adds Brave's apt repository). Not the .deb: it
  depends on `brave-keyring`, which only Brave's apt repository has. Its libraries are Chromium's, already installed
  (checked on arm64: `ldd` finds them all). Not on a plain machine: Ubuntu 24.04's AppArmor refuses the user
  namespace its sandbox needs.
- `image/brave.sh`, installed by `install_brave` as `/usr/local/bin/brave`: the sandbox rule of the `chromium` and `code` wrappers, and
  `--password-store=basic` (no keyring).
- Managed policies, `/etc/brave/policies/managed/ade-computer.json`: `BraveP3AEnabled`, `BraveStatsPingEnabled`,
  `BraveWebDiscoveryEnabled`, `MetricsReportingEnabled` and `DefaultBrowserSettingEnabled` false (each name is in
  the pinned binary).
- The menu entry `ade-computer-brave.desktop` (`Exec=/usr/local/bin/brave %U`, its own logo, `Network;WebBrowser;`, the
  web MIME types; `entry` takes an optional sixth argument for them). The start script already copies every
  `ade-computer-*` entry to the Desktop, so an existing home gets it at its next start.
- Links open in Brave: `x-www-browser` is the wrapper (XFCE's helper and `sensible-browser` use it), and
  `/etc/xdg/mimeapps.list` names the entry for `http`, `https` and `text/html`.
- `ade-computer-apps` lists Brave. README, VERSION 0.1.2, CHANGELOG.

Checked by hand on arm64 before the build (a throwaway container from 0.1.1): the zip's sha256, its unpack (482 MB),
`brave --version` as `ade`, the image's gitleaks rules over it (nothing found), the policy names in the binary, and the
`xdg-mime` defaults. Then the whole `install.sh --tools` (image mode) rerun in a 0.1.1 container on arm64: exit 0,
the entry valid, `brave --version` 1.100.62 as `ade`, the three defaults and `x-www-browser` on the wrapper, the
policies in place, no cron folder; a second run exits 0 with nothing fetched.

## Acceptance criteria (each named by its test)
1. **browser_on_desktop** (test_static): install.sh installs the pinned zip through `fetch`, in the image only and
   before `install_apps`, with no apt and no .deb, and removes its cron job; `install_brave` installs the wrapper and
   the five policies. The
   entry runs the wrapper for the web's MIME types, `x-www-browser` is the wrapper, and mimeapps.list names the entry.
   The Dockerfile copies `brave.sh`. The README says so.
2. **image_browser_default** (test_image): in the built image, `brave --version` is the pin and `brave` is the wrapper.
   The entry is valid and runs the wrapper. `xdg-mime` names it for `http`, `https` and `text/html`, and `x-www-browser`
   resolves to the wrapper. The five policies are false. No apt source or cron job names Brave, and
   `ade-computer-apps` lists it.
3. **image_desktop_apps** (test_image): Brave's launcher is on the running desktop's Desktop and starts the browser as
   `ade`, as each other app's launcher does; it runs `--no-sandbox` exactly where a user namespace cannot be made.
4. **pins_current** (test_static): `ADE_COMPUTER_VERSION` is 0.1.2 and `BRAVE_VERSION` at least 1.100.62, as
   VERSION, README and CHANGELOG say.
5. **image_no_secret**, **no_keys_in_image** (test_image): the existing scans pass with Brave in the image.
6. **static_ci** (test_static): CI, the release's tests and its publish job free the runner's disk before they build
   the image. Added after CI run 47997317739 ran out of disk on the last image test ("Free space left: 94 MB"): the
   image with Brave no longer fits a stock runner beside its test containers.

## After it merges
The release publishes 0.1.2 (about 480 MB more). Restarting `demo` and `fresh` on it (with the owner's yes) puts the
launcher on their Desktops. Their homes are volumes and are kept.

## Out of scope
Showing the agents' own browser windows on the desktop (V6). Brave on a plain machine (`--tools` without the image).
Brave's other features (Rewards, Wallet, VPN, AI chat) keep Brave's defaults.
