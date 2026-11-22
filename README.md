# ade-computer

An isolated computer for ADE: a Docker image of an Ubuntu desktop with ADE and everything it needs already installed.
One container is one computer. Run a project in it, watch its desktop in your browser, throw it away when you are done.

Status: the image (PC1) is built; the launcher (PC2) is next. See `docs/stories/`.

| Part | What it is |
|---|---|
| **Image** | Ubuntu 24.04 with an XFCE desktop (seen in the browser, on your own machine only), `ade`, Claude Code, tmux, git, node, bun, python3, a browser for agents, and desktop apps |
| **Launcher** | `bin/ade-computer up <name>` starts a computer; `list`, `open`, `shell`, `stop`, `rm` manage them; several can run at once (PC2) |

What a computer is not given: your home folder, your keys, the Docker socket, or a port anyone else can reach.
A project folder is shared with it only when you name one.

## The image

```
docker build -t ade-computer image
```

Until the launcher exists, start one computer by hand. The desktop password is a file (at least 8 characters) that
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

## Checks

```
bash tests/run.sh                                 # this repo's own check (no Docker needed)
ADE_COMPUTER_IMAGE_TESTS=1 bash tests/run.sh      # also builds the image and starts computers from it (CI does this)
```

CI runs the second form on an Ubuntu runner for linux/amd64 on every pull request; the repo is private, so CI builds
one architecture and the release builds both.
