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

## The launcher (PC2): `bin/ade-computer`
- **Commands:** `up <name> [--project <dir>] [--cpus N] [--memory SIZE] [--image REF]`, `list`, `open <name>`,
  `shell <name>`, `stop <name>`, `rm <name> [--keep-home] [--yes]`. `ade computer` in ade-cli will call this script.
- **Exit codes:** 0 done; 1 Docker failed (or the computer did not turn healthy); 2 usage, or an input refused (name,
  folder, option, `rm` without a terminal and without `--yes`); 3 Docker missing or not running (one line on stderr);
  4 no such computer.
- **Names:** a computer's name is `[a-z0-9][a-z0-9-]{0,30}`. Container `ade-computer-<name>`, home volume
  `ade-computer-<name>-home`, hostname `<name>`.
- **Labels** on the container: `ade-computer.name`, `ade-computer.port` (the host port), `ade-computer.project` (the
  shared folder's real path, or empty), `ade-computer.image`. `list` and port choice read them.
- **Address:** `http://127.0.0.1:<port>/`, the port the first free one from 6080 to 6179 that no other computer has,
  chosen once and kept across restarts. Published as `-p 127.0.0.1:<port>:6080` only.
- **Password:** `~/.config/ade/computers/<name>/password` (folder 0700; file 0600, 24 random letters and digits),
  mounted read-only at `/run/ade-computer/password` (from PC3: inside a tmpfs at `/run/ade-computer`) with
  `ADE_COMPUTER_PASSWORD_FILE` naming that path. On a Linux host
  whose user is not uid 1000 the file is 0640 and the container gets `--group-add <this user's gid>` so `ade` can read
  it (the 0700 folder still keeps every other user out). Removed by `rm` (not by `rm --keep-home`).
- **Given to a computer:** its home volume, its password file, the `--project` folder (at
  `/home/ade/Project/<its name>`) if named, `--cpus` (default 2), `--memory` (default 4g), `--shm-size 1g`,
  `--restart unless-stopped`. Never `--privileged`, the Docker socket, `--pid=host`, `--cap-add`, the host network, or
  another host folder.
- **Default image:** `ghcr.io/better-ade/ade-computer:<VERSION of this repo>` (`ADE_COMPUTER_IMAGE` or `--image`
  change it; a local build: `--image ade-computer:dev`).
- **Settings for tests and other callers:** `ADE_COMPUTER_DOCKER` (the docker command); `ADE_COMPUTER_TEST=1` with
  `ADE_COMPUTER_TEST_TTY` (a file standing in for the terminal's answer; tests only).

## Drivers (later: a cloud computer)
The launcher's Docker calls are the `drv_*` functions in `bin/ade-computer`. A second driver (a cloud desktop, later)
provides the same, for a computer named `<name>`:
- `drv_ready`: the driver can be used here (else one line, exit 3);
- `drv_create`: start a new computer with its home, its password hand-off, its limits and (if named) the project;
- `drv_start`, `drv_stop`, `drv_remove`, `drv_remove_home`: start a stopped one, stop it, remove it, remove its home;
- `drv_state`, `drv_health`, `drv_label`: running or not, healthy or not, its recorded settings (port, project);
- `drv_list`: every computer, one line each: name, state, address port, age, project;
- `drv_shell`: a login shell as `ade`;
- the desktop address (`http://127.0.0.1:<port>/` here; for a remote computer, the address the owner opens, never
  reachable without the password) and the **password hand-off**: the password reaches the computer as a file only
  `ade` reads, never on a command line, in an environment a status command shows, or in a saved image.
A driver's machine is installed with `image/install.sh --tools` (and `--desktop` where it has no desktop).

## Task computers and saved images (PC3)
- **More of `up`:** `--task <ref>` (`[A-Za-z0-9][A-Za-z0-9._#-]{0,63}`, label `ade-computer.task`), `--ephemeral` (label
  `ade-computer.ephemeral=1`, `--restart no`, needs a home volume that does not exist yet; `stop` and `rm` remove the
  container, the home volume and the password folder without a question), `--from <tag>` (the image
  `ade-computer-saved:<tag>`; not with `--image`). `list` columns: NAME STATE ADDRESS TASK PROJECT AGE.
- **Saved images:** `save <name> [<tag>]` commits (paused) to `ade-computer-saved:<tag>`, tag `[a-z0-9][a-z0-9._-]{0,63}`,
  default the name; refused (exit 1) unless the password is a bind mount at `/run/ade-computer/password` inside a tmpfs
  at `/run/ade-computer`, the environment has no `ADE_COMPUTER_PASSWORD`, and `docker diff` shows nothing under
  `/run/ade-computer/` and no `vncpw`.
  `images` lists TAG SIZE AGE; `rmi <tag> [--yes]` asks first. Never pushed, tagged for a registry or signed in
  anywhere. `ADE_COMPUTER_SAVED_REPO` names another local repository (tests).
- **Driver additions:** `drv_save`, `drv_saved_exists`, `drv_images`, `drv_rmi`, and what `save` checks: `drv_mounts`,
  `drv_env`, `drv_diff` (a cloud driver's save must make the same promise: no home, no password, no login).
