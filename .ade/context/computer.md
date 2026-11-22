# Contract: the ade-computer image

What other code relies on (the launcher in this repo, and later `ade computer` in ade-cli). Changing a line here is a
breaking change and needs a new major version.

## The image (PC1)
- **Name:** `ghcr.io/better-ade/ade-computer:<version>` (and `:latest`), a private package, published only by the
  release workflow for the version in `VERSION`. A local build: `docker build -t ade-computer image`.
- **Platforms:** `linux/amd64`, `linux/arm64`, from one Dockerfile.
- **User:** `ade`, uid 1000, gid 1000, sudo without a password. The image's `USER` is `ade`; nothing runs as root.
- **Home:** `/home/ade` is a `VOLUME`. Projects go under `/home/ade/Project/<name>`.
- **Desktop port:** `6080/tcp` inside the container: noVNC (`/vnc.html`; `/` leads to it) over websockify. Publish it on
  the host's `127.0.0.1` only. The VNC server itself is on the container's loopback (`127.0.0.1:5900`) and is never
  published.
- **Password:** `ADE_COMPUTER_PASSWORD_FILE` = the path, inside the container, of a file whose first line is the desktop
  password (a launcher mounts it read-only, readable by uid 1000). `ADE_COMPUTER_PASSWORD` (the value itself) is the
  fallback; a launcher should not use it, since `docker inspect` shows environment values. At least 8 characters; VNC
  authentication uses the first 8.
- **No password:** the container prints `ade-computer: no desktop password: ...` and exits **2** before anything
  listens. A password shorter than 8 characters: exit 2 as well.
- **Command:** `ENTRYPOINT ["/usr/bin/tini", "--"]`, `CMD ["/usr/local/bin/ade-computer-start"]`. Run again in a
  running computer, `ade-computer-start` says `the desktop is already running` and exits 0. A part of the desktop that
  stops takes the container down with exit 1; `docker stop` exits 0.
- **Health:** `HEALTHCHECK` runs `/usr/local/bin/ade-computer-health` (exit 0 = the display, the XFCE session, the VNC
  server and noVNC all answer). A launcher waits for `healthy` before it prints the address.
- **Inside:** `ade` (ade-cli pinned in `image/versions.env`), `claude` (pinned, `DISABLE_AUTOUPDATER=1`, no login),
  `chromium` (Playwright's, headless or on the desktop), and the tools of `image/packages.txt` and `image/versions.env`.
  `ade-computer-apps` lists the desktop apps and says which this architecture lacks.
- **Secrets:** none in the image, its history or its build arguments (there are no build arguments). The Claude login
  is made inside a computer and lives in its home volume.
- **Installing without Docker:** another driver (a plain Ubuntu 24.04 machine, a cloud desktop) installs with
  `sudo bash image/install.sh --tools`, and `--desktop` only where the machine has no desktop of its own. It reads
  `image/packages.txt` (sections `[tools]`, `[desktop]`) and `image/versions.env`, asks nothing, is safe to run again,
  and never removes a user (`ade` is uid 1000 when free, else the next free uid).
