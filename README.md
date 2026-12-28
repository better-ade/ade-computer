# ade-computer

An isolated computer for ADE: a Docker image of an Ubuntu desktop with ADE and everything it needs already installed.
One container is one computer. Run a project in it, watch its desktop in your browser, throw it away when you are done.

Status: version `0.1.15`. The image (PC1), the launcher (PC2), task computers with saved images (PC3) and computers
on Fly.io (PC4) are built.
See `docs/stories/`. Clone this repo (`git clone https://github.com/better-ade/ade-computer`) and run the commands below in it.

Where it fits: ade-computer (this repo) is an isolated desktop to run ADE in. The rest of ADE:
[ade](https://github.com/better-ade/ade-cli), the command (in the image); [ade-brain](https://github.com/better-ade/ade-brain), the
hub; [ade-method](https://github.com/better-ade/ade-method), the rules; [ade-skills](https://github.com/better-ade/ade-skills),
the skills; [ade-secrets](https://github.com/better-ade/ade-secrets), the keys; and
[ade-terminal](https://github.com/better-ade/ade-terminal), the desktop app (in the image). More at [ade.ardata.tech](https://ade.ardata.tech/).

| Part | What it is |
|---|---|
| **Image** | Ubuntu 24.04 with an XFCE desktop (seen in the browser, on your own machine only), `ade`, the Gemini CLI, tmux, git, Go, Rust, Java, Python, Node, Bun, a browser for you and your agents, and desktop apps; Claude Code is downloaded when a computer first starts |
| **Launcher** | `bin/ade-computer up <name>` starts a computer, for one engagement or several; `list`, `open`, `shell`, `stop`, `rm` manage them; `save`, `images`, `rmi` keep installed states as local images; several can run at once |

A computer is not given your home folder, your keys or the Docker socket, and a project folder is shared with it only
when you name one. It can reach the internet and, on Docker Desktop, services on this machine that listen on localhost:
see "What a computer can reach" below.

## Quick start

You need Docker. The image is public, for linux/amd64 and linux/arm64, so no sign-in:

```
docker pull ghcr.io/better-ade/computer:0.1.15
```

Start a computer with the launcher, from a clone of this repo. It makes the computer's password, starts it, and prints
its address and where the password is:

```
bin/ade-computer up try
```

Or with Docker alone:

```
mkdir -p ~/.config/ade/computers/try && chmod 700 ~/.config/ade/computers/try
( umask 077; head -c 12 /dev/urandom | base64 | tr -d '/+=' > ~/.config/ade/computers/try/password )
docker run -d --name ade-computer-try -v ade-computer-try-home:/home/ade -p 127.0.0.1:6080:6080 \
  -v ~/.config/ade/computers/try/password:/run/ade-computer/password:ro \
  -e ADE_COMPUTER_PASSWORD_FILE=/run/ade-computer/password ghcr.io/better-ade/computer:0.1.15
```

Then open http://127.0.0.1:6080 and type the password from `~/.config/ade/computers/try/password`. On first start it
downloads Claude Code (about 400 MB); sign in to Claude and GitHub inside the computer.

## The image

```
docker build -t ade-computer image
```

The launcher (below) does all this for you. By hand: the desktop password is a file (at least 8 characters) that
only the container reads; the desktop is published on `127.0.0.1` only:

```
mkdir -p ~/.config/ade/computers/try && chmod 700 ~/.config/ade/computers/try
( umask 077; head -c 12 /dev/urandom | base64 | tr -d '/+=' > ~/.config/ade/computers/try/password )
docker run -d --name ade-computer-try -v ade-computer-try-home:/home/ade -p 127.0.0.1:6080:6080 \
  -e ADE_COMPUTER_PASSWORD_FILE=/run/ade-computer/password \
  -v ~/.config/ade/computers/try/password:/run/ade-computer/password:ro ade-computer
# then open http://127.0.0.1:6080 and type the password from that file
```

Without a password the container refuses to start its desktop, says why, and exits 2. The container reports `healthy`
only when the desktop and noVNC both answer.

### What is inside

Every download is pinned: apt packages are named in `image/packages.txt` (Ubuntu 24.04's own versions, by name, not
pinned to a version), everything else is in `image/versions.env`, downloaded over https from its publisher and checked
against a sha256 before use (the Gemini CLI, from npm, against the registry's sha512 integrity). `image/third-party.txt`
(in the image at `/usr/local/share/ade-computer/third-party.txt`) lists each program, its licence and where it comes from.

- **ADE:** `ade` from ade-cli's release v0.2.26, checked against the pinned sha256 and against the one that release's
  own `release.json` (itself pinned) names. `/etc/ade-computer` (one line: this image's version) tells `ade` it runs in
  an ADE Computer.
- **Claude Code** is not in the image: each new computer downloads it from Anthropic when it first starts (about
  400 MB, so it needs the internet), at a pinned version, checked against its sha256. So does an `--ephemeral` one, and
  one made again after `rm --keep-home`; a restart does not. Its own updater and ade's daily
  `claude update` are off (`DISABLE_AUTOUPDATER=1`, `ADE_NO_CLAUDE_UPDATE=1`), so the pin holds. Sign in inside the
  computer; the login stays in that computer's home volume.
- **Gemini CLI** (`gemini`, Google's `@google/gemini-cli`) at a pinned version: the registry's tarball, checked against
  the pinned integrity, then unpacked as it is: npm does not install it, since its optional native packages would come
  unpinned from the registry. Its system settings (`/etc/gemini-cli/settings.json`) turn off its self-update, its
  update check and its usage statistics. No sign-in or key is in the image: sign in inside the computer.
- **Languages:** Go 1.27, Rust 1.100 (with clippy and rustfmt), Java 25 and Python 3.12 (with `pip` and `venv`), beside
  Node and Bun, ready in every terminal, with a C compiler. Java is Eclipse Temurin's JDK, the long-term release, with
  `JAVA_HOME` set. Ubuntu keeps `pip` out of its own Python, so make a `python3 -m venv` per project. `rustup`, Maven
  and Gradle are not included; a project can add them to its home.
- **Tools:** git, python3, node, bun, tmux, gh, gitleaks, and ade's viewer extras that apt has (bat, poppler, chafa).
- **Browser:** Chromium, in the menu and on the Desktop, as `chromium`, and it opens links (`x-www-browser` and the
  `http`, `https` and `text/html` defaults). Your agents use the same one through the pinned Playwright MCP, headless or
  on the desktop. It is ungoogled-chromium, the open build without Google's services, so it has no Google sign-in or
  sync. Its policies (`/etc/chromium/policies/managed/ade-computer.json`) turn off usage reports and the
  default-browser check. Nothing updates it: a new version comes with a new image. **It has no Safe Browsing**: that
  list is Google's, so nothing warns you, or an agent, about a site known to be dangerous.
- **ADE Browser extension:** already in the desktop's Chromium, so an agent can use a tab you share from its popup. Until
  you share one an agent can do nothing with it, and its two switches per folder (any site, automation mode) are off.
  While automation mode is on, the agent acts in this browser, with your sign-ins, without asking. The switches are no
  wall against an agent on this computer: one that can use the desktop could press them, and one with a shell could
  change them in Chromium's profile, which is as much its own as yours. The agents' own Playwright sessions do
  not load it. Chromium connects it to your hub when it starts, if the hub has run its schedules, chat or `bin/work`
  here and is the only one; otherwise run `bin/browser extension install --chromium` in the hub you want. To turn it off:
  `mkdir -p ~/.config/ade-computer && touch ~/.config/ade-computer/no-browser-extension`, then restart Chromium.
- **Coming from a computer before 0.1.9:** Brave's bookmarks, passwords and sign-ins are not moved to Chromium. Export
  them in Brave before you move to the new image. The old profile stays in `~/.config/BraveSoftware`, unused; it holds
  those sign-ins, so delete it when you are done (`rm -rf ~/.config/BraveSoftware`). VS Code's extensions are not moved
  either: install them again in VSCodium, from the Open VSX shop.
- **Desktop apps** (each in the menu and on the Desktop): VSCodium (`code`: the open build of VS Code, with the
  Open VSX extension shop; `--password-store=basic` because there is no keyring; telemetry off in a new home; an older
  computer's VS Code settings stay in `~/.config/Code`, unused), the desktop's terminal, the ADE terminal (`better-ade/ade-terminal`), PuTTY (`putty`, `plink`,
  `puttygen`), DBeaver Community, DB Browser for SQLite, a PDF viewer (Atril), LibreOffice Writer, Calc and Impress, and the clients `psql`, `mysql` and `sqlite3`.
- **The browser's and the editor's sandbox:** `chromium` and `code` (from the menu or typed in a terminal) keep their own
  sandbox wherever the computer can make a user namespace (Docker Desktop on a Mac can). Where it cannot (Docker's
  default seccomp profile on a Linux machine refuses them), they run with `--no-sandbox`: then a hostile web page, or a
  preview of a hostile file, runs with the rights of `ade`, who has `sudo`, next to the sign-ins in the home.

### Who you are inside

You are the user `ade` (uid 1000), with `sudo` and no password, so agents can install what a project needs. **The
container is the wall**: anything inside it can become root inside it. Do not give a computer anything you would not
give the agents in it. Nothing in the computer runs as root unless you or an agent use `sudo`, with one exception: the
first start's download of Claude Code, which installs it for the whole computer. `/home/ade` is a
volume: it survives `docker rm`, and a new container on the same volume finds it.

### The desktop

XFCE on a virtual display, served by x11vnc on the container's own loopback and by noVNC on port 6080, the one way in.
The first terminal opens in the home folder with three lines: what this is, that `ade setup` walks you through signing
in to Claude and GitHub and making your hub, and that sign-ins stay in this computer's home; then it runs `ade`. The
"Start here" launcher on the Desktop opens a terminal running `ade setup`. The container can be stopped and started, or
restarted, any number of times. It reports `healthy` only while the display, the XFCE session, its panel and its
desktop, VNC and noVNC all answer.

**The hub's schedule and Telegram.** The computer has no systemd. Run `bin/schedule install` in a hub inside it, once:
the computer then keeps that hub's jobs running (the morning briefing, the monitor, the sync and, with
`HUB_CHAT=telegram` in `hub.conf`, the Telegram chat), with no terminal open, and starts them again after a restart. It
needs a hub whose `bin/schedule` has `run`; `bin/schedule uninstall` ends it. The runner's lines are in
`~/.agent-hub/<hub>/logs/schedule.log`. The launcher gives a new computer this machine's time zone, so the briefing
comes at your hour; a computer made before 0.1.8 stays on UTC. On a new computer the jobs begin once Claude Code has
arrived, since they use it. While a computer is stopped, or this machine sleeps,
nothing runs.

The desktop password (at least 8 characters) reaches x11vnc as a VNC password file, so no character in it means
anything special; a password that starts with `#`, contains `__` or holds a control character is refused anyway.

**The desktop's port.** noVNC listens beyond loopback only inside the image's container, and the launcher publishes it on
this machine's `127.0.0.1` only. There, the desktop password is the only barrier: VNC checks only its first 8
characters, neither x11vnc nor websockify slows down or locks out wrong guesses, and a web page open in your own browser
can try to connect to that port. noVNC accepts a connection only from the desktop's own page (an Origin check), which
stops a page from elsewhere from trying passwords through your browser; any program on this machine can still try.

### The desktop tool for agents

`ade-desktop-mcp` lets an agent use the desktop you see: an MCP server with `screenshot`, `zoom`, `windows`, `click`,
`drag`, `scroll`, `type` and `key`. It sees the whole desktop, so close what an agent should not see first. Before each
act, and again before each line and key of one, it checks four things: the act names its app and that app's window is
really there; the window does not run commands (terminals, the ADE terminal, VSCodium, PuTTY, the Run dialog, the
launcher and shortcut editors, Default Applications and its Choose Preferred Application window, Session and Startup,
the Settings Manager and the Settings Editor: use Bash); the mouse has not moved since the last screenshot (your hand
wins); and no other agent session is using it. Typed text never appears in a process list or a log. No agent has it
until a hub turns it on.

### Without Docker

The whole installation is one script. On a plain Ubuntu 24.04 machine (a cloud desktop that has its own desktop and
VNC, for example), as root:

```
sudo bash image/install.sh --tools      # ade, Claude Code, the Gemini CLI, the tools, the desktop apps, the user ade
sudo bash image/install.sh --desktop    # only where there is no desktop: XFCE, x11vnc, noVNC, the start script
```

It asks nothing and is safe to run again; a second run needs no network. **It creates a user `ade` with `sudo` and no
password** when there is none (an `ade` account that already exists keeps its own sudo rules). It never removes a user:
where uid 1000 is taken, `ade` gets the next free uid. It leaves the machine's other things alone: a Node already in
`/usr/local` is used, not replaced; apt lists, other packages' apt sources and their menu entries stay as they are; no
login-wide settings or wrappers are added (those are image-only, the Gemini CLI's settings too). Chromium goes in
`/opt/chromium`, and the Playwright folders that lead to it in `/opt/ms-playwright`; where `/opt/chromium` already holds
something else, the script stops and leaves it. On such a machine the desktop listens on
`127.0.0.1:6080` only: reach it through an SSH tunnel (`ssh -N -L 6080:127.0.0.1:6080 <you>@<machine>`, then
`http://localhost:6080`).

### The published image

The release workflow publishes `ghcr.io/better-ade/computer:<version>` (and `:latest`) on GitHub's registry, for
linux/amd64 and linux/arm64. Each is built and tested on a machine of its own kind first, and the tested image is the one
published. It is public, so you need no sign-in:

```
docker pull ghcr.io/better-ade/computer:0.1.15
```

The same release is kept as a private copy at `ghcr.io/better-ade/ade-computer`.

## The launcher

`bin/ade-computer` starts and manages computers, one container each. It runs on macOS (bash 3.2) and Linux, and needs
only Docker.

```
bin/ade-computer up web --image ade-computer:dev                   # a computer named web, from your local build
bin/ade-computer up shop --project ~/Project/shop --image ade-computer:dev   # shares that one folder, nothing else
bin/ade-computer list                                              # every computer: state, address, project, age
bin/ade-computer open web                                          # its address and where its password is
bin/ade-computer shell web                                         # a terminal in it, as ade
bin/ade-computer stop web                                          # stopped; its home and installs are kept
bin/ade-computer rm web                                            # asks, then removes it and its home
```

Without `--image` it uses `ghcr.io/better-ade/computer:<this version>` (public, no sign-in) or `ADE_COMPUTER_IMAGE`. `--image` pulls from whatever registry it names: name only images you trust.

Each computer gets:
- its own container `ade-computer-<name>` and home volume `ade-computer-<name>-home` (kept until `rm`; `rm --keep-home`
  keeps it for a later `up`);
- its own random desktop password in `~/.config/ade/computers/<name>/password` (folder 0700, file 0600), handed to the
  container as a read-only file, never on a command line or in its environment, and never printed: open the file to
  copy it;
- its own port on `127.0.0.1` (the first free one from 6080), kept across restarts: `http://127.0.0.1:<port>/`;
- its own Docker network `ade-computer-<name>-net` (made at `up`, removed at `rm`), so computers cannot reach each other;
- limits: 2 CPUs and 4 GB of memory unless `--cpus` and `--memory` say otherwise.

No other folder of this machine is shared, nor the Docker socket, nor any extra privilege. `--project` refuses a folder
that does not exist, a path with a control character, and any folder that is, or holds: your home (as `$HOME` says and
as the system records it, in any capitals), the launcher's store, `~/.config`, `~/.ssh`, `~/.docker`, `~/.gnupg`,
`~/.aws`, `~/.claude*`, the Docker socket's folder, or a system folder (`/`, `/etc`, `/run`, `/var`, `/usr`, `/bin`,
`/sbin`, and on macOS `/private/var`, `/private/etc`, `/Library`, `/System`). `up` on a running computer changes nothing
and prints its address; on a stopped one it starts it again, same home. Either way a computer keeps the options it was
made with (`rm` and `up` again to change them). `stop`, `rm` and `shell` act only on computers this launcher made here.

Exit codes: 0 done; 1 Docker failed; 2 usage or an input refused; 3 Docker missing, not running or not answering; 4 no
such computer. `ADE_COMPUTER_DOCKER_WAIT` is how many seconds the launcher waits for `docker info` to answer (1 to 120,
default 10): a Docker that has not answered by then (a hung Docker Desktop) counts as not answering, and the `docker`
the launcher started is ended. Local commands then exit 3 and say to restart Docker; `list` still lists the computers
on Fly.io, and `up --on fly` goes on.

### One computer, many engagements

One computer holds one engagement or several, each with its own hub and projects (`ade hub new`, `ade hub use`), and
runs many tasks at once (`ade dispatch`). It is long-lived, named by you, its home kept until `rm`. Engagements in one
computer share its user, files, sign-ins and network: start another computer for a customer you must keep apart.

You can also start one for a single task:

```
bin/ade-computer up fix-login --task PROJ-123 --project ~/Project/shop --image ade-computer:dev   # labelled with its ticket
bin/ade-computer up try-it --ephemeral --image ade-computer:dev   # a throwaway: stop or rm deletes it with its home, no question
```

The ephemeral mark is kept on this machine, beside the computer's password, never read from the container; `rm
--keep-home` on an ephemeral computer is refused (it has no home to keep).

`list` shows each computer's task next to its project.

### Saved images

```
bin/ade-computer save web                 # web's installed state as the local image ade-computer-saved:web
bin/ade-computer save web base-v2         # ... with a tag of your choice
bin/ade-computer up web2 --from base-v2   # a new computer from it (its own home, password and port)
bin/ade-computer images                   # the saved images, with size and age
bin/ade-computer rmi base-v2              # asks, then removes it
```

`save` uses `docker commit`, which pauses the computer while it copies. A saved image never holds the home volume (the
Claude login, your keys and the project files live there, and a commit does not include a volume), and the launcher's
own password hand-off is never in it: `save` refuses when the desktop password could be inside. **But a saved image
holds everything changed outside the home**: an image saved from a computer an agent used is only as trusted as that
agent, and a computer started from it runs whatever that agent left in it, at start, with the same rights as any
computer. Saved images stay on this machine: the launcher never pushes them anywhere, and `--from` never pulls.

## What a computer can reach

A computer is a container, not a separate machine, and it is not fully walled off from this one:

- **The internet.** A computer can reach any address on the internet.
- **Services on this machine.** On Docker Desktop (macOS, Windows) a computer can reach services on this machine that
  listen only on localhost (127.0.0.1), through the name `host.docker.internal`. That includes the other computers'
  desktop ports, where the desktop password is the only barrier. On Linux a computer can reach services on this
  machine that listen on every interface or on Docker's bridge.
- **Other computers.** Each computer has its own Docker network (`ade-computer-<name>-net`), so computers cannot reach
  each other directly; they can still reach each other's desktop ports through this machine, as above.
- **The desktop's port.** Each desktop is published on this machine's 127.0.0.1 only, so other machines on your network
  cannot reach it. On this machine the desktop password is the only barrier: VNC checks only its first 8 characters,
  nothing slows down or locks out wrong guesses, and a web page open in your own browser can try to connect to that
  port (noVNC refuses a connection that does not come from the desktop's own page, so a page from elsewhere cannot try
  passwords through your browser; any program on this machine still can).
- **Not built:** full isolation from this machine. Closing the route to this machine's local services is a later
  decision.
- **Meanwhile:** while a computer runs an agent you do not trust, do not run sensitive services on this machine that
  listen on localhost (databases, admin pages, development servers holding real data), and stop the computers you do
  not need.

### On Fly.io

A computer can run on a [Fly.io](https://fly.io) Machine instead of this machine: the same image, its home on a Fly
volume, its desktop reached only through a tunnel to `127.0.0.1` here. **It costs money while it exists**, and you
sign in to Fly.io yourself (`fly auth login`); the launcher never sees, prints or stores a token.

```
export ADE_COMPUTER_FLY_ORG=<your organisation slug>   # fly orgs list; named once, never guessed
export ADE_COMPUTER_FLY_REGION=ams                     # fly platform regions
bin/ade-computer up demo --on fly        # says what it creates and what Fly charges, then asks
bin/ade-computer list                    # demo  started  fly:ams  ...
bin/ade-computer open demo               # http://127.0.0.1:6180/ through a tunnel, open until Ctrl-C
bin/ade-computer shell demo              # a terminal in it, as ade
bin/ade-computer stop demo               # stopped; the volume still costs money while it exists
bin/ade-computer rm demo                 # names the Machine, the volume and the app, asks, deletes exactly those
bin/ade-computer rm demo --forget        # only when rm says Fly has no app of demo: removes the local record, asks
```

What `up --on fly` makes, in your organisation and region: one Fly app `ade-computer-<name>-<6 hex>` (app names are
global on Fly), one Machine (`shared-cpu-2x`, 4096 MB unless `--cpus`, `--memory`, `--cpu-kind performance`) and one
10 GB volume `ade_home` at `/home/ade` (`--home-size`; snapshots off unless you turn them on with `backup`; see
[Host it yourself](docs/self-host.md)). Fly runs the released image of
this launcher's version, `ghcr.io/better-ade/computer:<version>` (public, with an x86_64 build, as Fly's Machines are;
a release never replaces a published version): Fly downloads it, nothing is built and nothing is pushed from here.
`--image` takes another release (`ghcr.io/better-ade/computer:<x.y.z>`), a digest of one
(`ghcr.io/better-ade/computer@sha256:<64 hex>`), or an image in Fly's registry,
`registry.fly.io/<an app of your organisation>:<tag>`, that you put there yourself (images are shared within an
organisation); nothing else. `--build` is for an image not released yet: Fly's builder builds this repo's `image/`,
on Depot's builders (Fly's default builder service) or on a Fly builder app (`fly-builder-...`) that Fly makes in your
organisation and keeps after the build; building is free on the day of the prices below. `up` refuses `--build` with
`--image`, and without `--on fly`. Without a terminal `up` refuses unless `--yes`.
`up` of a stopped Fly computer shows what it costs while it runs and asks too.

- **No public address:** no IP is allocated and no public service is declared; every `up` checks `fly ips list` and
  stops the Machine if an address is there. **Who can reach the desktop:** the app is on a private network of its
  own (`fly apps create --network=<app>`), so no other app on Fly, yours or anyone's, can reach it; the members of
  your Fly organisation (and any token for it) can, with `fly proxy` or `fly ssh console`, and still need the desktop
  password, of which VNC checks only the first 8 characters. `open` reaches it with `fly proxy`, bound to
  `127.0.0.1`, and the tunnel ends when `open` ends, even if it is killed. `up` says this before it asks. noVNC
  accepts the desktop's connection only from a page on `127.0.0.1` or `localhost` at the ports `open` uses (6180 to
  6279), so a web page from elsewhere cannot try passwords through your browser.
- **A failed `up` leaves nothing running:** once a Machine exists, any failure (no health in 10 minutes, an address,
  a failed `machine run`, Ctrl-C or a closed terminal) stops it and says the volume still costs money until `rm`.
  `up` of a computer already running checks the address and the health too, and stops it if they fail.
- **The password** is made as for a local computer (`~/.config/ade/computers/<name>/password`) and reaches the Machine
  as a file, through a Fly secret sent on standard input (`fly secrets import`), never on a command line. Fly never
  shows a secret's value, but anyone who can `fly ssh console` into the app is root there and can read the file.
- **What it costs** (Fly's pricing page on 2026-11-22, kept in `lib/fly-prices.txt` and printed before `up` creates
  anything): about $25.40 per 30 days while the default Machine runs in iad or ewr (other regions up to about 1.6
  times that; `performance` with 2 CPUs and 4 GB: $66.00); the volume $0.15/GB/month, $1.50 for 10 GB, running,
  stopped or detached; a stopped Machine $0.15/GB/month of its root filesystem (about $0.80 for this image: 0.1.10 on
  amd64 is about 5.3 GB unpacked, measured on 2026-12-17). So a stopped computer **still costs money** (about $2.30 a
  month) until `rm`. Check Fly's pricing page for today's price.
- **When Fly says there is no such app:** `rm` deletes nothing and keeps the record. Usually you are signed in to
  another Fly account than the one that made the computer (or a token sees fewer organisations): `rm` names both
  accounts; sign in to the one that made it (`fly auth login`) and run `rm` again. If the app is really gone (its
  create failed, or you deleted it by hand), `rm <name> --forget` removes only the local record (the password with
  it), after a yes (or `--yes`), and deletes nothing at Fly: if the app still exists somewhere, it costs money until
  you delete it in Fly's dashboard. `rm --forget` is refused while Fly has the app for the account signed in, and for
  a computer on this machine. `up` reads `fly auth whoami` again after you say yes, and makes nothing if the account
  changed while it asked.
- **Not on Fly:** no `save`, no `--from`, no `--project`, `--task` or `--ephemeral`, no `rm --keep-home`.
- **Where it is recorded:** `~/.config/ade/computers/<name>/fly` (0600): the app, organisation, region, the Fly
  account that made it (`account`, what `fly auth whoami` printed; only named in `rm`'s messages), sizes and ids,
  written before anything is made, so a computer half made by a failed `up` is listed (`half-made`) and `rm` removes
  what was made. The record stays until Fly has deleted the app or says it cannot find it; `unknown` in `list` means
  that Fly did not answer, or that its answer does not show this computer's Machine.
- **If the launcher is lost:** in Fly's dashboard (fly.io/dashboard), open the organisation and delete each app named
  `ade-computer-...`; deleting an app deletes its Machine, volume, snapshots and secrets. From a terminal:
  `fly apps list`, then `fly apps destroy <app>`.

#### Owner check

This needs your Fly.io account and costs a little (cents for an hour). From a clone of this repo:

1. `fly auth login` (in your browser), then `fly auth whoami` shows you.
2. `export ADE_COMPUTER_FLY_ORG=<your org slug> ADE_COMPUTER_FLY_REGION=<a region near you>`.
3. `bin/ade-computer up demo --on fly`: read what it creates and the price (it names
   `ghcr.io/better-ade/computer:<version>`), type `yes`. Fly downloads the image first (note how long the first start
   takes); `up` ends with `demo is up on Fly.io`.
4. `fly ips list --app=<the app it named>` shows no address.
5. `bin/ade-computer open demo`: open the `http://127.0.0.1:...` address it prints, type the password from
   `~/.config/ade/computers/demo/password`, see the desktop. Ctrl-C ends the tunnel.
6. `bin/ade-computer shell demo`: `whoami` says `ade`; `exit`.
7. `bin/ade-computer stop demo`, then `bin/ade-computer list` shows it `stopped`.
8. `bin/ade-computer rm demo`, type `yes`.
9. In Fly's dashboard, the organisation has no `ade-computer-demo-...` app, Machine or volume left, and no new
   `fly-builder-...` app (`fly apps list` agrees).

## Checks

```
bash tests/run.sh                                 # this repo's own check (no Docker needed)
ADE_COMPUTER_IMAGE_TESTS=1 bash tests/run.sh      # also builds the image and starts computers from it (CI does this)
```

CI runs the second form on an Ubuntu runner for linux/amd64 on every pull request; the release builds both
architectures.
