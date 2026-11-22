# PC1: the image, an Ubuntu desktop with ADE installed

Status: Ready for development (2026-11-22). Risk: high (a desktop that can be reached over a port; the place agents
run with wide rights). Owner's intent (2026-11-22): "add a ade-computer - it's basically an image with all the
installation. I want to isolate this tool and launch a computer with it. Use docker image (ubuntu desktop)."

## Goal
`docker build` makes one image: Ubuntu 24.04 with a desktop and ADE ready to use. A container from it is one isolated
computer. The desktop is seen in a browser through noVNC. Nothing in the image is a secret, and nothing it starts is
reachable without a password.

## Decisions (coordinator defaults; the owner can change any of them)
- **Base:** the official `ubuntu:24.04`, pinned by digest, with our own desktop on top (XFCE, a VNC server, noVNC). No
  third-party desktop image, so every package is one we listed.
- **User:** `ade` (uid 1000), not root, with `sudo` and no password inside the container. The container is the wall, so
  agents can install what a project needs. The README says so plainly.
- **Browser:** one that runs without snap (Ubuntu's own chromium is a snap and does not run in Docker): Playwright's
  Chromium, as ade-brain's V3 uses.
- **Sign-in:** the owner signs in to Claude inside the computer. The login lives in the home volume, never in the image.

## Acceptance criteria
`tests/test_static.sh` needs no Docker. `tests/test_image.sh` builds and starts the image; it runs when
`ADE_COMPUTER_IMAGE_TESTS=1` (CI sets it) and otherwise prints `skip` and passes.

| AC | Criterion | Test |
|---|---|---|
| 1 | The base is `ubuntu:24.04` pinned by digest; apt packages come from one fixed list (`image/packages.txt`); every other tool has its version in `image/versions.env`; nothing is fetched and piped to a shell from an unpinned address; a download is checked against a sha256 where its publisher gives one. The whole installation is one script, `image/install.sh`, that the Dockerfile runs and that also runs as root on a plain Ubuntu 24.04 machine, asks nothing, is safe to run twice, and has two parts: `--tools` (everything but the desktop, assuming no container) and `--desktop` | `static_pins`, `install_script_alone` |
| 2 | On PATH for the user `ade`: `ade`, `claude`, `git`, `python3`, `node`, `bun`, `tmux`, `gitleaks`, `gh`, a Chromium that starts headless, and the viewer tools ade-cli's A15 names for apt | `image_tools` |
| 3 | The desktop runs on a virtual display and is served by noVNC on port 6080 in the container; the VNC server takes a password from `ADE_COMPUTER_PASSWORD_FILE` (or `ADE_COMPUTER_PASSWORD`) and the container refuses to start the desktop without one, with a clear message | `image_desktop_needs_password` |
| 4 | Processes run as `ade` (uid 1000), never root; `/home/ade` is a volume; the home survives `docker rm` and a new container with the same volume finds it | `image_user_and_home` |
| 5 | No secret in the image: gitleaks passes on the build context and on the image's files under `/home`, `/etc` and `/opt`; `docker history` holds no token, key or password; no build argument carries one | `image_no_secret` |
| 6 | First start opens a terminal on the desktop running `ade`; the start script can run twice without harm (restart, `docker start` after `docker stop`) | `image_start_twice` |
| 7 | The container reports healthy only when the desktop and noVNC both answer | `image_health` |
| 8 | Builds for `linux/amd64` and `linux/arm64` from the same Dockerfile (no architecture-specific download without its own pin); CI builds `linux/amd64` (the repo is private, see below), the release builds both | `static_arch`, CI build |
| 9 | CI: `tests/run.sh` on every pull request with `ADE_COMPUTER_IMAGE_TESTS=1` on an Ubuntu runner; publishing to `ghcr.io/better-ade/ade-computer` happens only from the release workflow, on a version the owner released, as a private package whose visibility the workflow never changes | `static_ci` |
| 10 | Desktop apps: Visual Studio Code (Microsoft's `.deb`), the desktop's terminal, the ADE terminal (`better-ade/ade-terminal` v0.24.0 `.deb`, amd64 only: on arm64 the image says it has none), PuTTY (`putty`, `plink`, `puttygen`), DBeaver Community, DB Browser for SQLite, and `psql`, `mysql`, `sqlite3`; each graphical app has a menu entry and a desktop launcher (valid `.desktop` files) and starts as `ade`; each binary prints its version or help without a display where the tool allows | `image_desktop_apps` |

## Changes from the owner (2026-11-22)
- AC10, the owner's words: "On Ade computer - install visual code, terminal, ade terminal, putty, database viewer
  tools". Same rules as the rest: pinned, from the publisher, checked by sha256 where one is given, no secret. A `.deb`
  is installed with `dpkg -i` after its dependencies, which are in `image/packages.txt` like every other apt package.
- The owner made the repo private. Actions minutes on a private repo are counted, so CI builds one architecture
  (`linux/amd64`, Ubuntu runner) and the release publishes both to `ghcr.io/better-ade/ade-computer` as a private
  package; `linux/arm64` is also built and tested locally on an arm64 machine before a release.

- AC1, the owner's plan: "let's test first here on my local docker", then a cloud desktop service later, where a
  computer is a plain Ubuntu machine with its own desktop. So the installation runs outside Docker too:
  `sudo bash image/install.sh --tools` (and `--desktop` where there is no desktop). Nothing is built for a cloud now.

## Fix round (2026-11-22): the owner's own test, and the adversarial review
- The owner, after trying the image on a Mac: `ade` comes from the release (v0.2.0, then v0.2.2 for its guided first
  run; checked against its `release.json`);
  the first terminal's welcome is three lines naming `ade setup` (GitHub is now required, so `ade hub new` alone fails);
  `/etc/ade-computer` (one line, the version) marks an ADE Computer; the first terminal starts unmaximised, clear of the
  remote-desktop page's side handle; a "Start here" launcher runs `ade setup`.
- The review: a password that x11vnc's password files would read differently (`#…`, `…__COMM__…`, `…__SKIP__…`) or
  that holds a control character is refused, and x11vnc gets the password as an `-rfbauth` file; noVNC listens beyond
  loopback only inside the image's container (`/etc/ade-computer-image`), accepts a WebSocket only from its own Origin
  and lists no folders (websockify 0.10 has no `--file-only` flag: its server's own setting is applied); neither x11vnc
  0.9.16 nor websockify 0.10 has a delay or lockout after wrong passwords (README says so); ade's daily `claude update`
  is off; on a plain machine `install.sh` changes nothing beyond its job; fetched `.deb`s go through apt after a
  simulation that refuses any package not in `packages.txt`, and a second run needs no network; the whole filesystem is
  scanned for secrets; the browser's and VS Code's sandbox is dropped only where a user namespace cannot be made; the
  health check includes the XFCE panel and desktop. These sit within AC1, AC3, AC5, AC7 and AC10 and their tests.
- The whole-filesystem scan, once it ran (CI, linux/amd64): gitleaks' default rules match public telemetry keys, test
  vectors and key-shaped names in VS Code, DBeaver's Java, numpy and Node's headers. A finding now counts unless its
  file is, byte for byte, an installed package's own file (path and md5 in the package's own list:
  `tests/scan_filter.py`), or one of two public files named by exact path (`tests/gitleaks-image.toml`). A file the
  build wrote or changed still counts, and the test plants a token in a new file and in a package's file to show it.

## Out of scope
The launcher (PC2). `ade computer` in ade-cli (later story there). Cloud machines. GPU. Audio.

## Notes for the builder
- Read ade-brain's `docs/stories/V2-server-install.md` and `V3-browser-on-server.md` (repo `better-ade/ade-brain`) for
  the package list and the localhost-only noVNC pattern; read ade-cli's `install.sh` for how `ade` installs. Pin ade-cli
  to its newest release tag that exists; if the tool you need is only on `main`, pin the commit and say so.
- Keep the image small where it is cheap (no recommended packages, clean apt lists); do not chase size beyond that.
- Verification command (proposed; the owner approves it): `bash tests/run.sh`.
