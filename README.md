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

Every download is pinned: apt packages are named in `image/packages.txt` (Ubuntu 24.04's own versions, by name, not
pinned to a version), everything else is in `image/versions.env`, downloaded over https from its publisher and checked
against a sha256 before use. One download has no published hash: the Chromium build that Playwright fetches for the
pinned Playwright MCP.

- **ADE:** `ade` from ade-cli's release v0.2.2, checked against the pinned sha256 and against the one that release's
  own `release.json` (itself pinned) names. `/etc/ade-computer` (one line: this image's version) tells `ade` it runs in
  an ADE Computer.
- **Claude Code** at a pinned version, with its own updater off and ade's daily `claude update` off
  (`DISABLE_AUTOUPDATER=1`, `ADE_NO_CLAUDE_UPDATE=1`), so the pin holds. No login is in the image: sign in inside the
  computer; the login stays in that computer's home volume.
- **Tools:** git, python3, node, bun, tmux, gh, gitleaks, and ade's viewer extras that apt has (bat, poppler, chafa).
- **Browser for agents:** Playwright's Chromium (through the pinned Playwright MCP), as `chromium`, headless or on the
  desktop.
- **Desktop apps** (each in the menu and on the Desktop): Visual Studio Code (Microsoft's package, `--password-store=basic`
  because there is no keyring; telemetry off in a new home; its first window offers a sign-in, which "Continue without
  Signing In" closes), the desktop's terminal, the ADE terminal (`better-ade/ade-terminal`; **amd64 only**: its release
  has no Linux arm64 build, so an arm64 computer does not have it and `ade-computer-apps` says so), PuTTY (`putty`,
  `plink`, `puttygen`), DBeaver Community, DB Browser for SQLite, and the clients `psql`, `mysql` and `sqlite3`.
- **The browser's and VS Code's sandbox:** `chromium` and `code` (from the menu or typed in a terminal) keep their own
  sandbox wherever the computer can make a user namespace (Docker Desktop on a Mac can). Where it cannot (Docker's
  default seccomp profile on a Linux machine refuses them), they run with `--no-sandbox`: then a hostile web page, or a
  preview of a hostile file, runs with the rights of `ade`, who has `sudo`, next to the sign-ins in the home.

### Who you are inside

You are the user `ade` (uid 1000), with `sudo` and no password, so agents can install what a project needs. **The
container is the wall**: anything inside it can become root inside it. Do not give a computer anything you would not
give the agents in it. Nothing in the computer runs as root unless you or an agent use `sudo`. `/home/ade` is a
volume: it survives `docker rm`, and a new container on the same volume finds it.

### The desktop

XFCE on a virtual display, served by x11vnc on the container's own loopback and by noVNC on port 6080, the one way in.
The first terminal opens in the home folder with three lines: what this is, that `ade setup` walks you through signing
in to Claude and GitHub and making your hub, and that sign-ins stay in this computer's home; then it runs `ade`. The
"Start here" launcher on the Desktop opens a terminal running `ade setup`. The container can be stopped and started, or
restarted, any number of times. It reports `healthy` only while the display, the XFCE session, its panel and its
desktop, VNC and noVNC all answer.

The desktop password (at least 8 characters) reaches x11vnc as a VNC password file, so no character in it means
anything special; a password that starts with `#`, contains `__` or holds a control character is refused anyway.

**The desktop's port.** noVNC listens beyond loopback only inside the image's container, and the launcher publishes it on
this machine's `127.0.0.1` only. There, the desktop password is the only barrier: VNC checks only its first 8
characters, neither x11vnc nor websockify slows down or locks out wrong guesses, and a web page open in your own browser
can try to connect to that port. noVNC accepts a connection only from the desktop's own page (an Origin check), which
stops a page from elsewhere from trying passwords through your browser; any program on this machine can still try.

### Without Docker

The whole installation is one script. On a plain Ubuntu 24.04 machine (a cloud desktop that has its own desktop and
VNC, for example), as root:

```
sudo bash image/install.sh --tools      # ade, Claude Code, the tools, the desktop apps, the user ade
sudo bash image/install.sh --desktop    # only where there is no desktop: XFCE, x11vnc, noVNC, the start script
```

It asks nothing and is safe to run again; a second run needs no network. **It creates a user `ade` with `sudo` and no
password** when there is none (an `ade` account that already exists keeps its own sudo rules). It never removes a user:
where uid 1000 is taken, `ade` gets the next free uid. It leaves the machine's other things alone: a Node already in
`/usr/local` is used, not replaced; apt lists, other packages' apt sources and their menu entries stay as they are; no
login-wide settings or wrappers are added (those are image-only). On such a machine the desktop listens on
`127.0.0.1:6080` only: reach it through an SSH tunnel (`ssh -N -L 6080:127.0.0.1:6080 <you>@<machine>`, then
`http://localhost:6080`).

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
