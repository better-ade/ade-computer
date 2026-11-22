# ade-computer

An isolated computer for ADE: a Docker image of an Ubuntu desktop with ADE and everything it needs already installed.
One container is one computer. Run a project in it, watch its desktop in your browser, throw it away when you are done.

Status: the image (PC1), the launcher (PC2), task computers with saved images (PC3) and computers on Fly.io (PC4) are
built. See `docs/stories/`.

| Part | What it is |
|---|---|
| **Image** | Ubuntu 24.04 with an XFCE desktop (seen in the browser, on your own machine only), `ade`, Claude Code, tmux, git, node, bun, python3, a browser for agents, and desktop apps |
| **Launcher** | `bin/ade-computer up <name>` starts a computer, per project or per task; `list`, `open`, `shell`, `stop`, `rm` manage them; `save`, `images`, `rmi` keep installed states as local images; several can run at once |

What a computer is not given: your home folder, your keys, the Docker socket, or a port anyone else can reach.
A project folder is shared with it only when you name one.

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

All versions are pinned: apt packages come from `image/packages.txt` (Ubuntu 24.04's own versions), everything else
from `image/versions.env`, downloaded over https from its publisher and checked against a sha256 before use.

- **ADE:** `ade` from ade-cli, pinned to a commit on ade-cli's `main` (the newest release tag, v0.1.0, does not have
  `ade ui` and the newer commands; v0.2.0 is not cut yet). The pin moves to the release tag when it exists.
- **Claude Code** at a pinned version, with its auto-updater off. No login is in the image: sign in inside the
  computer (`claude`, then `/login`); the login stays in that computer's home volume.
- **Tools:** git, python3, node, bun, tmux, gh, gitleaks, and ade's viewer extras that apt has (bat, poppler, chafa).
- **Browser for agents:** Playwright's Chromium (through the pinned Playwright MCP), as `chromium`, headless or on the
  desktop. It runs with `--no-sandbox`: Chromium's own sandbox needs user namespaces, which Docker's default seccomp
  profile refuses; the container is the wall.
- **Desktop apps** (each in the menu and on the Desktop): Visual Studio Code (Microsoft's package; its launcher passes
  `--no-sandbox`, because Electron's sandbox needs the same user namespaces Docker refuses Chromium, and
  `--password-store=basic`, because there is no keyring; telemetry off in a new home; its first window offers a
  sign-in, which "Continue without Signing In" closes), the desktop's terminal, the ADE
  terminal (`better-ade/ade-terminal`; **amd64 only**: its release has no Linux arm64 build, so an arm64 computer does
  not have it and `ade-computer-apps` says so), PuTTY (`putty`, `plink`, `puttygen`), DBeaver Community, DB Browser for
  SQLite, and the clients `psql`, `mysql` and `sqlite3`. `ade-computer-apps` lists them.

### Who you are inside

You are the user `ade` (uid 1000), with `sudo` and no password, so agents can install what a project needs. **The
container is the wall**: anything inside it can become root inside it. Do not give a computer anything you would not
give the agents in it. Nothing in the computer runs as root unless you or an agent use `sudo`. `/home/ade` is a
volume: it survives `docker rm`, and a new container on the same volume finds it.

### The desktop

XFCE on a virtual display, served by x11vnc on the container's own loopback and by noVNC on port 6080, the one way in.
VNC asks for the password; VNC passwords count only their first 8 characters, so the address is published on
`127.0.0.1` only and is never meant to be reachable from another machine. On first start a terminal opens running
`ade`. The container can be stopped and started, or restarted, any number of times.

### Without Docker

The whole installation is one script. On a plain Ubuntu 24.04 machine (a cloud desktop that has its own desktop and
VNC, for example), as root:

```
sudo bash image/install.sh --tools      # ade, Claude Code, the tools, the desktop apps, the user ade
sudo bash image/install.sh --desktop    # only where there is no desktop: XFCE, x11vnc, noVNC, the start script
```

It asks nothing and is safe to run again. It never removes a user: where uid 1000 is taken, `ade` gets the next free
uid.

### The published image is private

The release workflow publishes `ghcr.io/better-ade/ade-computer:<version>` for linux/amd64 and linux/arm64 as a private
package (it never changes the package's visibility). To pull it, sign in to the registry yourself, typing a token with
`read:packages` at the prompt (never put a token in a file or a command line):

```
docker login ghcr.io -u <your GitHub user>
docker pull ghcr.io/better-ade/ade-computer:0.1.0
```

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

Without `--image` it uses `ghcr.io/better-ade/ade-computer:<this version>` (private: `docker login ghcr.io` first; see
above) or `ADE_COMPUTER_IMAGE`.

Each computer gets:
- its own container `ade-computer-<name>` and home volume `ade-computer-<name>-home` (kept until `rm`; `rm --keep-home`
  keeps it for a later `up`);
- its own random desktop password in `~/.config/ade/computers/<name>/password` (folder 0700, file 0600), handed to the
  container as a read-only file, never on a command line or in its environment, and never printed: open the file to
  copy it;
- its own port on `127.0.0.1` (the first free one from 6080), kept across restarts: `http://127.0.0.1:<port>/`;
- limits: 2 CPUs and 4 GB of memory unless `--cpus` and `--memory` say otherwise.

It is given nothing else of your machine: no other folder, no Docker socket, no extra privilege, no host network.
`--project` refuses `/`, your home folder, any folder that holds your home folder, and a folder that does not exist.
`up` on a running computer changes nothing and prints its address; on a stopped one it starts it again, same home.

Exit codes: 0 done; 1 Docker failed; 2 usage or an input refused; 3 Docker missing or not running; 4 no such computer.

### Per project or per task

A computer per project is the default: long-lived, named by you, its home kept until `rm`. A computer per task:

```
bin/ade-computer up fix-login --task PROJ-123 --project ~/Project/shop --image ade-computer:dev   # labelled with its ticket
bin/ade-computer up try-it --ephemeral --image ade-computer:dev   # a throwaway: stop or rm deletes it with its home, no question
```

`list` shows each computer's task next to its project.

### Saved images

```
bin/ade-computer save web                 # web's installed state as the local image ade-computer-saved:web
bin/ade-computer save web base-v2         # ... with a tag of your choice
bin/ade-computer up web2 --from base-v2   # a new computer from it (its own home, password and port)
bin/ade-computer images                   # the saved images, with size and age
bin/ade-computer rmi base-v2              # asks, then removes it
```

`save` uses `docker commit`, which pauses the computer while it copies. **A saved image never holds the home volume**:
the Claude login, your keys and the project files live there, and a commit does not include a volume. `save` refuses
when the desktop password could be inside the image (it is only ever mounted as a file). Saved images stay on this
machine: the launcher never pushes them anywhere.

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
```

What `up --on fly` makes, in your organisation and region: one Fly app `ade-computer-<name>-<6 hex>` (app names are
global on Fly), one Machine (`shared-cpu-2x`, 4096 MB unless `--cpus`, `--memory`, `--cpu-kind performance`) and one
10 GB volume `ade_home` at `/home/ade` (`--home-size`; Fly's scheduled snapshots off). The image is built by Fly's
builder from this repo's `image/` (Fly's Machines are x86_64; nothing is pushed from here and nothing is made public);
`--image` takes one you put in `registry.fly.io/<app>` yourself. Without a terminal `up` refuses unless `--yes`.

- **No public address:** no IP is allocated and no public service is declared; `up` checks `fly ips list` and stops
  the Machine if an address is there. Inside your organisation's private network the desktop answers on port 6080,
  behind its password; `open` reaches it with `fly proxy`, bound to `127.0.0.1`.
- **The password** is made as for a local computer (`~/.config/ade/computers/<name>/password`) and reaches the Machine
  as a file, through a Fly secret sent on standard input (`fly secrets import`), never on a command line. Fly never
  shows a secret's value, but anyone who can `fly ssh console` into the app is root there and can read the file.
- **What it costs** (Fly's pricing page on 2026-11-22, kept in `lib/fly-prices.txt` and printed before `up` creates
  anything): about $25.40 per 30 days while the default Machine runs in iad or ewr (other regions up to about 1.6
  times that; `performance` with 2 CPUs and 4 GB: $66.00); the volume $0.15/GB/month, $1.50 for 10 GB, running,
  stopped or detached; a stopped Machine $0.15/GB/month of its root filesystem (about $0.90 for this image). So a
  stopped computer **still costs money** (about $2.40 a month) until `rm`. Check Fly's pricing page for today's price.
- **Not on Fly:** no `save`, no `--from`, no `--project`, `--task` or `--ephemeral`, no `rm --keep-home`.
- **Where it is recorded:** `~/.config/ade/computers/<name>/fly` (0600): the app, organisation, region, sizes and
  ids, written before anything is made, so a computer half made by a failed `up` is listed (`half-made`) and `rm`
  removes what was made.
- **If the launcher is lost:** in Fly's dashboard (fly.io/dashboard), open the organisation and delete each app named
  `ade-computer-...`; deleting an app deletes its Machine, volume, snapshots and secrets. From a terminal:
  `fly apps list`, then `fly apps destroy <app>`.

#### Owner check

This needs your Fly.io account and costs a little (cents for an hour). From a clone of this repo:

1. `fly auth login` (in your browser), then `fly auth whoami` shows you.
2. `export ADE_COMPUTER_FLY_ORG=<your org slug> ADE_COMPUTER_FLY_REGION=<a region near you>`.
3. `bin/ade-computer up demo --on fly`: read what it creates and the price, type `yes`. The first time, Fly's builder
   builds the image (several minutes); `up` ends with `demo is up on Fly.io`.
4. `fly ips list --app=<the app it named>` shows no address.
5. `bin/ade-computer open demo`: open the `http://127.0.0.1:...` address it prints, type the password from
   `~/.config/ade/computers/demo/password`, see the desktop. Ctrl-C ends the tunnel.
6. `bin/ade-computer shell demo`: `whoami` says `ade`; `exit`.
7. `bin/ade-computer stop demo`, then `bin/ade-computer list` shows it `stopped`.
8. `bin/ade-computer rm demo`, type `yes`.
9. In Fly's dashboard, the organisation has no `ade-computer-demo-...` app, Machine or volume left
   (`fly apps list` agrees).

## Checks

```
bash tests/run.sh                                 # this repo's own check (no Docker needed)
ADE_COMPUTER_IMAGE_TESTS=1 bash tests/run.sh      # also builds the image and starts computers from it (CI does this)
```

CI runs the second form on an Ubuntu runner for linux/amd64 on every pull request; the repo is private, so CI builds
one architecture and the release builds both.
