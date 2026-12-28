# Contract: the ade-computer image

What other code relies on (the launcher in this repo, and later `ade computer` in ade-cli). Changing a line here is a
breaking change and needs a new major version.

## The image (PC1)
- **Name:** `ghcr.io/better-ade/computer:<version>` (and `:latest`), public, with a private copy at
  `ghcr.io/better-ade/ade-computer`; both published only by the release workflow for the version in `VERSION`,
  which publishes the images it tested (`.github/publish.sh`): a published version is never replaced, `:latest` is the
  highest released one, and `ghcr.io/better-ade/ade-computer:<commit>-<arch>` are the tested images themselves.
  Publishing fails until the public version can be pulled without sign-in; only the owner changes a package's
  visibility. A local build: `docker build -t ade-computer image`.
- **Platforms:** `linux/amd64`, `linux/arm64`, from one Dockerfile.
- **User:** `ade`, uid 1000, gid 1000, sudo without a password. The image's `USER` is `ade`; nothing runs as root,
  except the first start's download of Claude Code (`sudo install.sh --claude`).
- **Home:** `/home/ade` is a `VOLUME`. Projects go under `/home/ade/Project/<name>`.
- **Desktop port:** `6080/tcp`: noVNC (`/vnc.html`; `/` leads to it; no folder listings) over websockify. It listens
  on every interface only inside the image's container (marker `/etc/ade-computer-image`, written only by the image
  build); anywhere else on `127.0.0.1:6080`. Publish it on the host's `127.0.0.1` only. It accepts a WebSocket only
  from an Origin in `ADE_COMPUTER_ORIGINS` (space-separated; default `http://127.0.0.1:6080 http://localhost:6080`): a
  launcher that publishes another port passes `http://127.0.0.1:<port> http://localhost:<port>`. The VNC server is on
  loopback (`127.0.0.1:5900`) and is never published. Neither part delays or locks out wrong passwords.
- **Password:** `ADE_COMPUTER_PASSWORD_FILE` = the path, inside the container, of a file whose first line is the desktop
  password (a launcher mounts it read-only, readable by uid 1000; the file holds that one line). `ADE_COMPUTER_PASSWORD`
  (the value itself) is the fallback; a launcher should not use it: `docker inspect` shows environment values, and the
  container's first process keeps it in an environment any process of `ade` can read. At least 8 characters (VNC
  checks the first 8); refused when it starts with `#`, contains `__`, or holds a control character. x11vnc gets it as
  an `-rfbauth` file.
- **No password:** the container prints `ade-computer: no desktop password: ...` and exits **2** before anything
  listens or logs. A password refused for its length or characters: exit 2 as well, one line.
- **Command:** `ENTRYPOINT ["/usr/bin/tini", "--"]`, `CMD ["/usr/local/bin/ade-computer-start"]`. Run again in a
  running computer, `ade-computer-start` says `the desktop is already running` and exits 0. A part of the desktop that
  stops takes the container down with exit 1; `docker stop` exits 0.
- **The hubs' schedules (CT1):** beside the desktop, and once Claude Code is there, `ade-computer-start` keeps `/usr/local/bin/ade-computer-schedules`,
  which looks every 10 seconds for `~/.agent-hub/<name>/schedule/run` and keeps one `<hub>/bin/schedule run` for each, as
  `ade`, never as root; the hub's folder is the one absolute path in `~/.agent-hub/<name>/hub-path`. Its lines go to
  `~/.agent-hub/<name>/logs/schedule.log`. A runner that ends is tried again after a minute, up to ten when it keeps
  ending at once, or as soon as `install` writes `schedule/run` again. When this
  part itself was killed, the next one keeps a runner that is still there (the pid in `schedule/lock/pid`, while that is a
  `bin/schedule run`). It is no part of the desktop: it has no say in the health check, and its end never takes the
  container down. A stop sends each runner TERM and waits up to 15 seconds for it, so a container needs a
  stop timeout of 20 seconds or more (the launcher sets `--stop-timeout 20`). The other side of this contract is ade-brain's `.ade/context/platform.md`.
- **Health:** `HEALTHCHECK` runs `/usr/local/bin/ade-computer-health` (exit 0 = the display, the XFCE session, the XFCE
  panel and desktop processes, the VNC server and noVNC all answer). A launcher waits for `healthy` before it prints the address.
- **Marker:** `/etc/ade-computer`, one line: the version (this repo's `VERSION`). Written by `install.sh --tools` in the
  image and on a plain machine alike, so `ade` can tell it runs in an ADE Computer.
- **Inside:** `ade` (ade-cli release pinned in `image/versions.env`), `gemini` (the Gemini CLI, pinned with npm's sha512 integrity; in
  the image `/etc/gemini-cli/settings.json` turns off its self-update, its update check and its usage statistics; no
  sign-in, no key), `chromium` (ungoogled-chromium, the one browser,
  pinned in `image/versions.env`, in `/opt/chromium`; the agents' Playwright finds it through `/opt/ms-playwright`; the
  default for links, through `x-www-browser` and `/etc/xdg/mimeapps.list`;
  `/etc/chromium/policies/managed/ade-computer.json` turns off its usage reports and its default-browser check; in the
  image its wrapper loads the pinned ADE Browser extension from `/opt/ade-browser-extension`, in the desktop's own profile
  only, and registers the one hub's native host), `code`
  (VSCodium, image only), `atril` (Atril, the PDF viewer) and LibreOffice Writer, Calc
  and Impress (`soffice`; no Base, no Java; in the image the defaults for PDFs and for OpenDocument and Microsoft
  Office documents, through `/etc/xdg/mimeapps.list`), and the tools of `image/packages.txt` and `image/versions.env`.
  `ade-computer-apps` lists the desktop apps and says which this architecture lacks.
- **Claude Code:** not in the image. A computer downloads it, at the pin in `image/versions.env`, when it first starts
  (`install.sh --claude`, log `/tmp/ade-computer/claude.log`), so a caller waits for `/usr/local/bin/claude`.
  `DISABLE_AUTOUPDATER=1` and `ADE_NO_CLAUDE_UPDATE=1` are set in the image. `install.sh --tools` on a plain machine
  installs it at once.
- **Licences:** `/usr/local/share/ade-computer/third-party.txt` names every bundled program, its licence and its source.
- **Secrets:** none in the image, its history or its build arguments (there are no build arguments). The Claude login
  and the Gemini sign-in are made inside a computer and live in its home volume.
- **Installing without Docker:** another driver (a plain Ubuntu 24.04 machine, a cloud desktop) installs with
  `sudo bash image/install.sh --tools`, and `--desktop` only where the machine has no desktop of its own. It reads
  `image/packages.txt` (sections `[tools]`, `[desktop]`) and `image/versions.env`, asks nothing, is safe to run again,
  and never removes a user (`ade` is uid 1000 when free, else the next free uid). A user `ade` it creates gets sudo
  without a password; an existing one keeps its rules. Image-only (`ADE_COMPUTER_IMAGE=1`): the container marker, the
  `code` and `chromium` wrappers on PATH, Chromium's policies and link defaults, `third-party.txt`,
  `/etc/profile.d/ade-computer.sh`, `/etc/gemini-cli/settings.json`, the apps' menu entries replaced, apt lists removed. A Node already in `/usr/local` on a plain machine is used, not replaced.

## The launcher (PC2): `bin/ade-computer`
- **Commands:** `up <name> [--project <dir>] [--cpus N] [--memory SIZE] [--image REF]`, `list`, `open <name>`,
  `shell <name>`, `stop <name>`, `rm <name> [--keep-home] [--yes]`. `ade computer` in ade-cli will call this script.
- **Exit codes:** 0 done; 1 Docker failed (or the computer did not turn healthy); 2 usage, or an input refused (name,
  folder, option, `rm` without a terminal and without `--yes`); 3 Docker missing, not running, or not answering
  within `ADE_COMPUTER_DOCKER_WAIT` seconds (one line on stderr; it says to start Docker, or to restart it); 4 no
  such computer.
- **Names:** a computer's name is `[a-z0-9][a-z0-9-]{0,30}`. Container `ade-computer-<name>`, home volume
  `ade-computer-<name>-home`, network `ade-computer-<name>-net` (made at `up`, labelled `ade-computer.name`, removed with
  the container), hostname `<name>`.
- **Ownership:** `stop`, `rm` and `shell` act only on a computer this launcher made: its folder
  `~/.config/ade/computers/<name>/` (the host-side record) exists and, when its container exists, the container's
  `ade-computer.name` label is `<name>`. Otherwise exit 4, and nothing is touched.
- **Labels** on the container: `ade-computer.name`, `ade-computer.port` (the host port), `ade-computer.project` (the
  shared folder's real path, or empty), `ade-computer.image`. `list` and port choice read them.
- **Address:** `http://127.0.0.1:<port>/`, the port the first free one from 6080 to 6179 that no other computer has,
  chosen once and kept across restarts. Published as `-p 127.0.0.1:<port>:6080` only.
- **Password:** `~/.config/ade/computers/<name>/password` (folder 0700; file 0600, 24 random letters and digits),
  mounted read-only at `/run/ade-computer/password` (from PC3: inside a tmpfs at `/run/ade-computer`) with `ADE_COMPUTER_PASSWORD_FILE` naming that path, and
  `ADE_COMPUTER_ORIGINS=http://127.0.0.1:<port> http://localhost:<port>`; and `TZ`, this machine's time zone by name,
  when it has one (CT1; a `TZ` this machine does not know is not passed). Every folder level the launcher uses is checked
  (no link, no file) before it is made or changed. The password is made from bounded reads of `/dev/urandom` (it does
  not depend on SIGPIPE). On a Linux host
  whose user is not uid 1000 the file is 0640 and the container gets `--group-add <this user's gid>` so `ade` can read
  it (the 0700 folder still keeps every other user out). Removed by `rm` (not by `rm --keep-home`).
- **Given to a computer:** its home volume, its own network, its password file, the `--project` folder (at
  `/home/ade/Project/<its name>`) if named, `--cpus` (default 2), `--memory` (default 4g), `--shm-size 1g`,
  `--restart unless-stopped`. Never `--privileged`, the Docker socket, `--pid=host`, `--cap-add`, `--network host`, or
  another host folder. A project is refused when it is, or holds (compared by identity, `-ef`), a home (`$HOME` and
  the account's recorded home), the store, `~/.config`, `~/.ssh`, `~/.docker`, `~/.gnupg`, `~/.aws`, `~/.claude*`, the
  Docker socket's folder, `/`, `/etc`, `/run`, `/var/run`, `/var`, `/private/var`, `/private/etc`, `/Library`, `/System`,
  `/usr`, `/bin` or `/sbin`, or its path has a control character. A failed `docker run` leaves no container or network.
- **Default image:** `ghcr.io/better-ade/computer:<VERSION of this repo>` (`ADE_COMPUTER_IMAGE` or `--image`
  change it; a local build: `--image ade-computer:dev`).
- **Docker's time limit (PC26):** `ADE_COMPUTER_DOCKER_WAIT` is how many seconds the launcher waits for `docker info`
  to answer: 1 to 120 (unset or empty: default 10); any other value is refused at start (exit 2) before Docker is
  called. Every `docker info` of `bin/` and `lib/` is the one in `docker_answers`, which runs docker in a process
  group of its own and, when the time has passed (or the launcher is interrupted), ends it with all it started: TERM,
  then KILL a second later. A Docker that has not answered counts as not answering: local commands exit 3, `list`
  lists the computers on Fly.io with one line on stderr, `up --on fly` goes on (it skips the check for a Docker
  computer of that name, as when Docker is not running).
- **Settings for tests and other callers:** `ADE_COMPUTER_DOCKER` (the docker command). Nothing in the environment can
  answer `rm`'s question: it is asked at `/dev/tty`, or `--yes` is given. Labels and paths are printed without control
  characters.

## What a computer can reach
- The internet. On Docker Desktop, services on this machine that listen on localhost (`host.docker.internal`),
  including the other computers' desktop ports, where the desktop password is the only barrier; on Linux, services on
  this machine that listen on every interface or on Docker's bridge.
- Not other computers directly (one network each).
- The desktop port is published on the host's 127.0.0.1 only; VNC checks only the first 8 characters of the password;
  no part slows down or locks out wrong guesses; noVNC's Origin check stops other web pages, not other programs.
- Full isolation from the host is not built; closing the host route is a later decision for the owner.

## Drivers
Where a computer runs is chosen once, at `up`: on this machine (the Docker driver, the `drv_*` functions in
`bin/ade-computer`) or on Fly.io (`--on fly`: the `fly_*` functions in `lib/ade-computer-fly.sh`, loaded only for a
computer on Fly). A record `~/.config/ade/computers/<name>/fly` (0600) marks a Fly computer; every command looks for
it first, and without one nothing of the Fly driver is loaded and `fly` is never run. A driver provides, for a
computer named `<name>`:
- **ready:** it can be used here, else one line and exit 3 (`drv_ready`; `fly_ready`: `fly` installed and
  `fly auth whoami` succeeds and prints the account it is signed in as; printing nothing counts as not signed in);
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
- **`up <name> --on fly`** `[--cpus N] [--memory SIZE] [--cpu-kind shared|performance] [--home-size GB]
  [--image REF | --build] [--yes]`; the name is also a Fly name, and no Docker computer's: not ending in `-`, no `--`. Defaults: `shared`, 2 CPUs, 4096 MB, a 10 GB home.
- **The image on Fly (PC26):** Fly runs the released image `ghcr.io/better-ade/computer:<version>` (`VERSION` of this
  repo, x.y.z, which a release never replaces), which Fly downloads: nothing is built, `fly` never runs in `image/`, and
  `ADE_COMPUTER_IMAGE` (a local image) is not used. A `VERSION` that is missing or not x.y.z refuses `up --on fly`
  (exit 2, naming `--build` and `--image`) before anything is made. `--image` takes only
  `ghcr.io/better-ade/computer:<x.y.z>`, `ghcr.io/better-ade/computer@sha256:<64 hex>` or `registry.fly.io/...`
  (`FLY_RE_IMAGE`). `--build` has Fly's builder build `image/` (`fly machine run ... -- .` in `image/`), for an image
  not released yet; it is refused with `--image`, and without `--on fly`. `up` names the image (or the build) before
  it asks.
  It prints the app, the Machine's size, the volume's size, the region and the price from `lib/fly-prices.txt` (with
  its date and page) and asks; only a person at the terminal answers (`/dev/tty`; no setting, test or other, stands in
  for them); without a terminal it refuses (exit 2) unless `--yes`.
- **What it makes:** the app `ade-computer-<name>-<6 hex>` (`fly apps create`), the secret `ADE_COMPUTER_PW_B64`
  (`fly secrets import --stage`, the base64 password on standard input), the volume `ade_home` (`--scheduled-snapshots=false`),
  the Machine (`fly machine run`, named as the app, metadata `ade_computer=<name>`, `--restart=on-failure`, the
  image after `--`), the password as the file `/run/ade-computer/password`
  (`--file-secret`, with `ADE_COMPUTER_PASSWORD_FILE`), and the host's time zone as `TZ` (`--env=TZ=<zone>`, as a
  computer on this machine gets it; nothing when no zone is known). **No public address:** no `-p`, no services, no
  `fly ips allocate`; `fly ips list` is checked after the Machine is made, and an address stops it and fails `up`.
- **One `up` per name:** after the checks and before its question, `up` takes the name by making the computer's
  folder (`mkdir`, never `-p`); a second `up` of that name is refused then (exit 2). A run that ends before its
  record is written (a no, no terminal, Ctrl-C, a failure) gives the name back: the folder goes, with the password
  only if that run made it. After the yes (or `--yes`), before anything is recorded or made, `up` reads
  `fly auth whoami` again: if it fails, prints nothing, or names another account than `fly_ready` read, `up` stops
  (exit 3) with nothing made at Fly and gives the name back; only then is `account` written.
- **In the Machine:** its command first unsets `ADE_COMPUTER_PW_B64` in its own shell, so nothing it starts
  inherits it (if Fly also puts it in the environment of the Machine's first process, root can still read it there);
  gives `/home/ade` and the password file to uid 1000; writes `/usr/local/bin/ade-computer-fly-health`; keeps a
  forwarder from `fly-local-6pn:6080` to noVNC on `127.0.0.1:6080` running (restarted when it stops; 32 connections
  at most); sets `ADE_COMPUTER_ORIGINS` to `http://127.0.0.1:<port>` and `http://localhost:<port>` for every port
  `open` may use (6180 to 6279, given to the command as its last two arguments); and runs `ade-computer-start` as `ade`. `up` waits for `ade-computer-fly-health` (the image's health and
  the forwarder; through `fly machine exec`) to say `healthy`, at every `up`, first or again.
- **Who reaches the desktop:** the app is on its own private network (`--network=<app>`): no other Fly app reaches it;
  members of the organisation (and its tokens) do, through `fly proxy` or `fly ssh`, behind the desktop password.
  `up` says so in what it prints before it asks.
- **Failures:** once a Machine exists, a failed `up` (an interrupt included: INT, TERM, HUP) stops it (and checks that
  it stopped) and says the volume still costs money; `up` of a running computer whose check fails stops it too;
  `stop` also checks that the Machine stopped.
- **The record** `~/.config/ade/computers/<name>/fly`: `driver`, `app`, `org`, `region`, `account` (the Fly account
  that made it: what `fly auth whoami` printed, read twice, one line that is an email address, `FLY_RE_ACCOUNT` in
  `lib/ade-computer-fly.sh`; when it prints anything else, `up` stops, exit 3, before the name is taken or anything
  is made; used only in `rm`'s messages, never to decide), `cpus`, `memory`, `kind`,
  `home`, `made` (`app`, `volume`, `machine`: what exists at Fly), `machine`, `volume`. Written before anything is
  made, so a half-made computer is listed (`half-made`) and `rm` deletes exactly what was made. Checked in full before
  each command; a line that is not one of these, a key twice, or an app that is not `ade-computer-<this name>-<hex>`
  stops it before `fly` runs (`list` skips that computer with a line and exits 1). `rm` also requires every Machine of
  the app to carry `ade_computer=<name>` in its metadata. No token, no password.
- **No answer is not "none":** `half-made` needs a good answer from Fly that lists no Machine; a failed, empty or cut
  answer is `unknown`, and so is a Machine that names another computer. `rm` deletes nothing until Fly lists the app's
  volumes (`up` may have missed one), and when the app's delete fails it drops the record only if Fly then says it
  cannot find that app, to the same account that listed its Machines in that run; it then says that Fly no longer
  shows the app, not that it was removed. A list that lacks the app proves nothing. Every list is read from `--json`
  by `fly_entries`: whole, each entry with an id of its own, or it is no answer. `stop` takes a Machine that is not
  listed as gone only if `machine stop` worked or said that it is not found.
- **rm removes only the record it asked about:** it reads the record's app again after the yes and before it removes
  the folder (`fly_still`, `fly_forget`); a record that another terminal made meanwhile is kept, exit 1. The first
  record is written whole (`fly_first`), so none is left without its app.
- **Fly's words** on standard error (and the tunnel's log) pass through the launcher's `clean`, line by line
  (`fly_run`); fly's exit status is kept. New fly calls whose errors a person sees go through it.
- **up again:** on a stopped Fly computer, `up` shows the running price and asks (or `--yes`).
- **list:** a Fly computer's row is `NAME STATE fly:<region> - - -` (STATE as Fly says: `started`, `stopped`, ...).
- **open:** `fly proxy --bind-addr=127.0.0.1 --quiet --watch-stdin -- <port>:6080`, the first free port from 6180 to
  6279, until Ctrl-C; its standard input is a pipe `open` holds (and no browser it opens), so the tunnel ends with
  `open`, however it ends. **shell:** `fly ssh console --user=root --command="su -l ade"`.
- **stop** stops the Machine and says the volume (and the stopped Machine's root filesystem) still costs money.
  **rm** names the Machine, the volume and the app, asks, and deletes exactly those; `--keep-home` is refused. A
  Machine or volume Fly says it does not have (flyctl's `machine not found`, `has already been destroyed`,
  `volume not found`) counts as deleted, and each one deleted leaves the record (its id and its `made` mark), so a
  second `rm` finishes one that stopped part way. Any other failure stops `rm` there, with fly's words. When fly
  cannot list the app's Machines, nothing is deleted; when Fly then says the app does not exist (`fly status`:
  `Could not find App`), `rm` never forgets the record by itself, whatever account is signed in: it exits 1, deletes
  nothing, keeps the record, names the account signed in and the one the record says made it (or that it names
  none), says to sign in to that account and run `rm` again, and, if the app is really gone (its create failed, or it
  was deleted by hand), to run `rm <name> --forget`. **`rm <name> --forget`** removes only the local record (the
  folder, the password with it) and deletes nothing at Fly; it acts only in that case (Fly says the account signed in
  has no such app), asks first ("Type yes:" at a terminal, or `--yes`; neither: exit 2, the record kept), and then
  names the app and Fly's dashboard. When Fly lists the app's Machines, or `fly status` finds the app, `rm --forget`
  refuses (exit 2, nothing deleted) and says to run `rm` without `--forget`. A computer on this machine refuses
  `--forget` (exit 2). A record never marked as having made the app is removed without Fly, as before. Only `rm`
  forgets a record.
- **Not on Fly:** no `save`, no `--from`, no `--project`, `--task` or `--ephemeral`.
- **Exit codes** as for Docker, with fly in Docker's place: 1 fly failed (or a record is not one); 3 fly missing or
  not signed in.
- **If the launcher is lost:** everything is in the Fly app `ade-computer-<name>-<hex>`: in Fly's dashboard, open the
  organisation, delete each such app (which deletes its Machine, volume, snapshots and secrets), or
  `fly apps destroy <app>`.

## Task computers and saved images (PC3)
- **More of `up`:** `--task <ref>` (`[A-Za-z0-9][A-Za-z0-9._#-]{0,63}`, label `ade-computer.task`), `--ephemeral` (the
  mark is the file `~/.config/ade/computers/<name>/ephemeral`, never a label; `--restart no`; needs a home volume that
  does not exist yet; `stop` and `rm` remove the container, its network, the home volume and the computer's folder
  without a question; `rm --keep-home` on it is refused, exit 2), `--from <tag>` (the image `ade-computer-saved:<tag>`,
  run with `--pull never`; not with `--image`). `list` columns: NAME STATE ADDRESS TASK PROJECT AGE.
- **Saved images:** `save <name> [<tag>]` commits (paused) to `ade-computer-saved:<tag>`, tag `[a-z0-9][a-z0-9._-]{0,63}`,
  default the name; refused (exit 1) unless the password is a bind mount at `/run/ade-computer/password` inside a tmpfs
  at `/run/ade-computer`, the environment has no `ADE_COMPUTER_PASSWORD`, and `docker diff` shows nothing under
  `/run/ade-computer/` and no `vncpw`.
  `images` lists TAG SIZE AGE; `rmi <tag> [--yes]` asks first. Never pushed, tagged for a registry or signed in
  anywhere. `ADE_COMPUTER_SAVED_REPO` names another local repository, and only one named
  `ade-computer-<...>saved` (else exit 2), so `rmi` cannot remove anyone else's image. `save` acts only on a computer
  this launcher made (as stop, rm and shell). A saved image holds everything changed outside the home: it is as
  trusted as whatever used the computer it came from.
- **Driver additions:** `drv_save`, `drv_saved_exists`, `drv_images`, `drv_rmi`, and what `save` checks: `drv_mounts`,
  `drv_env`, `drv_diff` (a cloud driver's save must make the same promise: no home, no password, no login).

## The desktop tool for agents (PC19)
- **`ade-desktop-mcp`** (`/usr/local/bin`, from `image/desktop-mcp.py`): an MCP server over stdin and stdout, one JSON-RPC
  message per line, as `ade`. Only in the image's container (`/etc/ade-computer-image`) and only on display `:1`,
  whatever `DISPLAY` says; otherwise one line on stderr and exit 1. Nothing goes to stderr after the start.
- **Tools:** `screenshot` (the whole desktop as a PNG, scaled to at most 1568 pixels on the long side and 1.15
  megapixels: 1600x900 gives 1429x804), `zoom` (`x`, `y`, `width`, `height` of the last screenshot, returned at the
  desktop's full size within the same limits), `windows` (app and title, topmost first), `click` (`button` left,
  middle or right; `double`), `drag` (`to_x`, `to_y`), `scroll` (`direction` up, down, left, right; `amount` 1 to 20),
  `type` (`text`), `key` (`keys`: X keysym names joined by `+`, combinations separated by spaces; never a code such as
  `0x74`, `U0074` or a bare number, refused). Spots are pixels of the last screenshot. Every act carries `app`. A
  `params` that is not an object is a JSON-RPC error -32602; the server keeps serving.
- **An app's name** is the file name of the program that owns the window, as the X server knows it (XRes; a window's own
  `_NET_WM_PID` only when XRes is missing): `atril`, `soffice.bin`, `xfdesktop`. A menu or popup counts as the app
  that opened it. A window whose program cannot be told is `unknown` and refused.
- **Four checks before every `click`, `drag`, `scroll`, `type` or `key`**, and checks 1 to 3 again before every part of
  a `type` or `key` act (a refusal says why; one before the first part sends nothing, a later one says what was sent):
  1. the act names its app, and the window at the spot (both ends of a drag), or with the keyboard, is that app's;
  2. no window that can run commands: `xfce4-terminal`, `better-terminal`, `codium`/`vscodium`/`code`, `putty`,
     `xfce4-appfinder` (the Run dialog), `xterm`, `exo-desktop-item-edit` (a launcher's command),
     `xfce4-keyboard-settings` (a shortcut's command), `xfce4-mime-settings` (an app's command),
     `xfce4-session-settings` (an autostart command), `xfce4-settings-manager` (those dialogs in its own window),
     `xfce4-settings-editor` (any setting), `xfce4-mime-helper` ("Choose Preferred Application", an app's command),
     by program or window class, even when named;
  3. the person's hand wins: when the mouse has moved since the last screenshot, a new screenshot first;
  4. one agent session at a time: `~/.local/state/ade-computer/desktop.lock` (0600: pid, last use, and the holder's
     idle limit in seconds); another session's every tool is told the desktop is in use until the holder ends or has
     been idle for the holder's limit, 5 minutes (`ADE_DESKTOP_IDLE` seconds, for tests). The home is the account's
     (`pwd`), whatever `HOME` says.
- **Typing:** each run of text goes to `xdotool type --file -` on stdin, never in a process's arguments; each line
  break (`\n`, `\r` or `\r\n`) is pressed as Return and each `\t` as Tab, as its own checked part (xdotool 3.20160805
  drops a newline). A part-way stop says how many characters, and how many Returns, went out. `key` runs one checked
  combination per xdotool call (xdotool would read a command name in its arguments as a next command); a combination
  holding ctrl, alt, super, meta or hyper must be the act's last, else the act is refused before anything is sent (a
  shortcut can move the keyboard to a new window).
- **Log:** `~/.local/state/ade-computer/desktop.log`, 0600: UTC time, tool, `app=` (control characters dropped, at most
  40 characters), and the number of characters (type), keys (key) or the spot sent; refusals with their reason. Never
  the text, nor any key the agent gave.
- **Not a wall:** an app can start another program, a key can be a desktop shortcut, a yes to a wrong click is still a
  click; the container stays the wall. Which sessions get the tool, and the prompts, are the hub's (V8).
- **Upgrade and backup (PC29):** driver verbs `fly_upgrade` and `fly_backup`. The record has two more keys: `image`
  (written by `up` and `upgrade`; not by `--build`) and `upgrading` (the target image, set before the Machine is
  destroyed, removed once the new one is healthy). While `upgrading` is set, `list` says `upgrading`, `up`, `open` and
  `shell` refuse, and no message suggests `rm`; `upgrade` finishes it. Snapshots are off unless `backup` turns them on.
