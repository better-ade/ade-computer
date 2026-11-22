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

## Drivers
Where a computer runs is chosen once, at `up`: on this machine (the Docker driver, the `drv_*` functions in
`bin/ade-computer`) or on Fly.io (`--on fly`: the `fly_*` functions in `lib/ade-computer-fly.sh`, loaded only for a
computer on Fly). A record `~/.config/ade/computers/<name>/fly` (0600) marks a Fly computer; every command looks for
it first, and without one nothing of the Fly driver is loaded and `fly` is never run. A driver provides, for a
computer named `<name>`:
- **ready:** it can be used here, else one line and exit 3 (`drv_ready`; `fly_ready`: `fly` installed and
  `fly auth whoami` succeeds);
- **create:** a new computer with its home, its password hand-off and its limits (`drv_create`; `fly_up`, which
  first says what it creates and what it costs and asks);
- **start, stop, remove:** `drv_start`, `drv_stop`, `drv_remove`, `drv_remove_home`; `fly_up_again`, `fly_stop`,
  `fly_rm` (the Machine, the volume and the app, named and asked for together);
- **state and list:** `drv_state`, `drv_health`, `drv_label`, `drv_list`; `fly_state`, `fly_healthy`, `fly_list`
  (name, state, region);
- **address:** where the owner opens the desktop: `http://127.0.0.1:<port>/` (Docker: published there; Fly: a tunnel
  `fly_open` keeps open on 127.0.0.1 until Ctrl-C), never reachable without the password;
- **shell:** a login shell as `ade` (`drv_shell`; `fly_shell`);
- **the password hand-off:** the password reaches the computer as a file only `ade` reads, never on a command line,
  in an environment a status command shows, in the launcher's output, or in a saved image.
A machine with no image of its own is installed with `image/install.sh --tools` (and `--desktop` where it has no
desktop).

## The Fly.io driver (PC4)
- **Settings:** `ADE_COMPUTER_FLY_ORG` (an organisation slug, `[a-z0-9][a-z0-9-]{0,62}`) and
  `ADE_COMPUTER_FLY_REGION` (`[a-z]{3}`), named once by the owner, never guessed; `ADE_COMPUTER_FLY` (the fly command;
  default `fly`, else `flyctl`). Every value is checked with `LC_ALL=C` patterns that refuse any control character
  before `fly` is called, and reaches it as `--flag=value` or after `--`.
- **`up <name> --on fly`** `[--cpus N] [--memory SIZE] [--cpu-kind shared|performance] [--home-size GB] [--image REF]
  [--yes]`; the name is also a Fly name: not ending in `-`, no `--`. Defaults: `shared`, 2 CPUs, 4096 MB, a 10 GB home.
  It prints the app, the Machine's size, the volume's size, the region and the price from `lib/fly-prices.txt` (with
  its date and page) and asks; only a person at the terminal answers (`/dev/tty`; no setting, test or other, stands in
  for them); without a terminal it refuses (exit 2) unless `--yes`.
- **What it makes:** the app `ade-computer-<name>-<6 hex>` (`fly apps create`), the secret `ADE_COMPUTER_PW_B64`
  (`fly secrets import --stage`, the base64 password on standard input), the volume `ade_home` (`--scheduled-snapshots=false`),
  the Machine (`fly machine run`, named as the app, metadata `ade_computer=<name>`, `--restart=on-failure`, the image
  built by Fly's builder from `image/` unless `--image`), the password as the file `/run/ade-computer/password`
  (`--file-secret`, with `ADE_COMPUTER_PASSWORD_FILE`). **No public address:** no `-p`, no services, no
  `fly ips allocate`; `fly ips list` is checked after the Machine is made, and an address stops it and fails `up`.
- **In the Machine:** its command gives `/home/ade` and the password file to uid 1000, drops `ADE_COMPUTER_PW_B64`
  from the environment, forwards `fly-local-6pn:6080` to noVNC on `127.0.0.1:6080`, and runs `ade-computer-start` as
  `ade`. `up` waits for `ade-computer-health` (through `fly machine exec`) to say `healthy`.
- **The record** `~/.config/ade/computers/<name>/fly`: `driver`, `app`, `org`, `region`, `cpus`, `memory`, `kind`,
  `home`, `made` (`app`, `volume`, `machine`: what exists at Fly), `machine`, `volume`. Written before anything is
  made, so a half-made computer is listed (`half-made`) and `rm` deletes exactly what was made. Checked in full before
  each command; a line that is not one of these stops it before `fly` runs. No token, no password.
- **list:** a Fly computer's row is `NAME STATE fly:<region> - - -` (STATE as Fly says: `started`, `stopped`, ...).
- **open:** `fly proxy --bind-addr=127.0.0.1 -- <port>:6080`, the first free port from 6180 to 6279, until Ctrl-C;
  the tunnel ends with `open`. **shell:** `fly ssh console --user=root --command="su -l ade"`.
- **stop** stops the Machine and says the volume (and the stopped Machine's root filesystem) still costs money.
  **rm** names the Machine, the volume and the app, asks, and deletes exactly those; `--keep-home` is refused.
- **Not on Fly:** no `save`, no `--from`, no `--project`, `--task` or `--ephemeral`.
- **Exit codes** as for Docker, with fly in Docker's place: 1 fly failed (or a record is not one); 3 fly missing or
  not signed in.
- **If the launcher is lost:** everything is in the Fly app `ade-computer-<name>-<hex>`: in Fly's dashboard, open the
  organisation, delete each such app (which deletes its Machine, volume, snapshots and secrets), or
  `fly apps destroy <app>`.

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
