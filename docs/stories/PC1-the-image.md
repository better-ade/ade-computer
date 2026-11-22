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
| 1 | The base is `ubuntu:24.04` pinned by digest; apt packages come from one fixed list (`image/packages.txt`); every other tool has its version in `image/versions.env`; nothing is fetched and piped to a shell from an unpinned address; a download is checked against a sha256 where its publisher gives one | `static_pins` |
| 2 | On PATH for the user `ade`: `ade`, `claude`, `git`, `python3`, `node`, `bun`, `tmux`, `gitleaks`, `gh`, a Chromium that starts headless, and the viewer tools ade-cli's A15 names for apt | `image_tools` |
| 3 | The desktop runs on a virtual display and is served by noVNC on port 6080 in the container; the VNC server takes a password from `ADE_COMPUTER_PASSWORD_FILE` (or `ADE_COMPUTER_PASSWORD`) and the container refuses to start the desktop without one, with a clear message | `image_desktop_needs_password` |
| 4 | Processes run as `ade` (uid 1000), never root; `/home/ade` is a volume; the home survives `docker rm` and a new container with the same volume finds it | `image_user_and_home` |
| 5 | No secret in the image: gitleaks passes on the build context and on the image's files under `/home`, `/etc` and `/opt`; `docker history` holds no token, key or password; no build argument carries one | `image_no_secret` |
| 6 | First start opens a terminal on the desktop running `ade`; the start script can run twice without harm (restart, `docker start` after `docker stop`) | `image_start_twice` |
| 7 | The container reports healthy only when the desktop and noVNC both answer | `image_health` |
| 8 | Builds for `linux/amd64` and `linux/arm64` from the same Dockerfile (no architecture-specific download without its own pin) | `static_arch`, CI build |
| 9 | CI: `tests/run.sh` on every pull request with `ADE_COMPUTER_IMAGE_TESTS=1` on an Ubuntu runner; publishing to `ghcr.io/better-ade/ade-computer` happens only from the release workflow, on a version the owner released | `static_ci` |

## Out of scope
The launcher (PC2). `ade computer` in ade-cli (later story there). Cloud machines. GPU. Audio.

## Notes for the builder
- Read ade-brain's `docs/stories/V2-server-install.md` and `V3-browser-on-server.md` (repo `better-ade/ade-brain`) for
  the package list and the localhost-only noVNC pattern; read ade-cli's `install.sh` for how `ade` installs. Pin ade-cli
  to its newest release tag that exists; if the tool you need is only on `main`, pin the commit and say so.
- Keep the image small where it is cheap (no recommended packages, clean apt lists); do not chase size beyond that.
- Verification command (proposed; the owner approves it): `bash tests/run.sh`.
