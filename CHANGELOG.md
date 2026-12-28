# Changelog

## Unreleased

- The desktop's Chromium has the ADE Browser extension 0.2.0, so an agent can use a tab you share. Its switches start
  off, the agents' Playwright does not load it, and a file turns it off (README).

## 0.1.14

- Computers on Fly.io (PC29): `upgrade <name>` replaces the Machine with the released image (or `--image`) and keeps
  the home volume; `backup <name>` takes a snapshot of it, `--daily` / `--no-daily` sets a schedule, both only after a
  yes. New guide: [Host it yourself](docs/self-host.md). `up` now records the image in the computer's record; an older
  launcher refuses a record with the new keys: update that launcher rather than removing what the record names. The home
  is not converted between versions.
- Computers on Fly.io, safer removal: `rm` stops, with nothing deleted and the record kept, when Fly does not list the
  app's volumes, and when the app's delete fails it drops the record only if Fly then says it cannot find that app (it
  used to trust a list that lacked it, so a billed volume could be forgotten). `list` shows `unknown`, not `half-made`,
  when Fly does not answer. An interrupt early in `up` says what may cost money. What `fly` prints on standard error
  reaches the terminal without control characters (the C1 ones too). `stop` no longer says stopped when `fly machine
  stop` failed and Fly's list is empty, cut or an error. `rm` keeps a record that another terminal made while it asked.
  An interrupted first write no longer leaves a record that `up` and `rm` both refuse, and a refused record, a full
  disk and an unclear answer from Fly each say what to do by hand. An exported `SHELLOPTS=xtrace` no longer prints the desktop password.

## 0.1.13

- The image gets ade-cli 0.2.26 (from 0.2.24; optional usage sharing, off unless you say yes, sent to the new metrics address) and the ADE terminal
  0.47.0 (from 0.41.0) (PC27).

## 0.1.12

- Fly computers run the released image (PC26): with no `--image`, `up <name> --on fly` runs
  `ghcr.io/better-ade/computer:<VERSION>`, which Fly downloads; nothing is built and no builder app is made. The
  question names the image. `--image` also takes `ghcr.io/better-ade/computer:<x.y.z>` and
  `ghcr.io/better-ade/computer@sha256:<64 hex>`. `--build` keeps the old path (Fly's builder builds `image/`), for an
  image not released yet. A `VERSION` that is not x.y.z refuses `up --on fly` before anything is made.
- A hung Docker stops nothing (PC26): every `docker info` waits at most `ADE_COMPUTER_DOCKER_WAIT` seconds (1 to 120,
  default 10), then ends the `docker` it started. `list` still lists the computers on Fly.io, `up --on fly` goes on,
  and local commands exit 3 and say to restart Docker.

## 0.1.11

- Computers on Fly.io (PC4): `up <name> --on fly` makes a Fly app, Machine and home volume in the organisation and
  region the owner names (`ADE_COMPUTER_FLY_ORG`, `ADE_COMPUTER_FLY_REGION`), with no public address, after saying
  what it creates and what Fly charges (`lib/fly-prices.txt`, 2026-11-22) and asking; `list`, `open` (a tunnel on
  127.0.0.1), `shell`, `stop` and `rm` work for it. The password reaches the Machine as a file through a Fly secret
  sent on standard input. The Fly driver is `lib/ade-computer-fly.sh`, loaded only for a computer on Fly.
  After review: each app on its own private network; `rm` deletes only this computer's own app and Machines whose
  metadata name it; a failed `up` stops its Machine; every `up` checks for an address and the health; `up` of a
  stopped computer shows the price and asks; the tunnel ends with `open` however it ends; `--image` only from
  `registry.fly.io`; an interrupted `up` stops its Machine; `up` says who can reach the desktop; noVNC on Fly takes
  the tunnel's origins (ports 6180 to 6279). Fix round 4: a second `rm` finishes one that stopped part way (a Machine
  or volume Fly no longer has counts as deleted); a second `up` of a name whose `up` is still running is refused
  before its question; the Machine gets the host's time zone (`TZ`); `image/.dockerignore` keeps Python's caches out
  of the build. Fix round 5: the record keeps the Fly account that made the computer (`account`, what
  `fly auth whoami` prints); when Fly says the app does not exist, `rm` forgets the record only if that account is the
  one signed in, else it deletes nothing, keeps the record and says which account to sign in to; `up` stops before
  making anything when `fly auth whoami` does not print an email address, and an empty answer counts as not signed
  in. Fix round 6: `rm` never forgets a made computer's record by itself: when Fly says the app does not exist, it
  deletes nothing, keeps the record and says which account to sign in to; `rm <name> --forget` removes only the local
  record, after a yes, deleting nothing at Fly, and is refused when Fly has the app. `up` reads `fly auth whoami`
  again after the yes and stops, making nothing, if the account changed while it asked.

## 0.1.10

- `ade-desktop-mcp`: agents can see and use the desktop, with four checks before each act. No agent has it until a
  hub turns it on (PC19).
- `ade-desktop-mcp` also refuses Default Applications, Session and Startup, the Settings Manager and the Settings
  Editor: each can set a command (PC23).
- `ade-desktop-mcp` also refuses "Choose Preferred Application" (`xfce4-mime-helper`), which runs the command it is
  given at once (PC24).

## 0.1.9

- The image is public on GitHub's registry, as `ghcr.io/better-ade/computer`: starting a computer needs no registry
  sign-in (PC18, PC21).
- VSCodium 1.143.17232 replaces Visual Studio Code, whose licence does not let us publish it. `code` still starts it;
  extensions come from the Open VSX shop: install yours again. Older VS Code settings stay in `~/.config/Code`,
  unused (PC18).
- One open Chromium 159 replaces Brave and the agents' Google-built browser: it opens links, and agents drive it through
  the Playwright MCP. `brave` is gone (PC18).
- **Before you move a computer that used Brave:** export its bookmarks and passwords. They are not moved; the old profile
  stays in `~/.config/BraveSoftware`. Chromium here has no Safe Browsing (PC18).
- Claude Code is downloaded, at its pin and checked, when a computer first starts: the first start needs the internet
  (about 400 MB), and a hub's schedule and Telegram chat begin once it has arrived (PC18).
- A computer that keeps its home gets the new launchers once; a launcher you removed stays removed (PC18).
- The release tests the image on both architectures, and publishes those very images (PC18).
- `third-party.txt`, in the image, names every bundled program, its licence and its source (PC18).
- ade-cli 0.2.24: its install opens a short wizard (PC18).
- The ADE terminal 0.41.0 (PC20): the sub-terminal strip sits beside the terminal, a ring shows a working agent, a
  sub-terminal closes from a right-click menu, the lead agent wears a crown, and a faded edge shows more to scroll.

## 0.1.8

- The hub's schedule and its Telegram chat run on the computer (CT1): after `bin/schedule install` in a hub, the start
  script keeps `bin/schedule run` for it, with no terminal open, and starts it again after a restart. A new computer gets
  this machine's time zone. Needs ade-brain with `bin/schedule run`.
  `docker stop`, and `rm --keep-home`, give the hub's jobs 20 seconds to end. Old zone names (Asia/Calcutta) work.
- The ADE terminal 0.39.1 (PC16): a Recent tab lists the changed files by date, the image view zooms,
  and a splash screen plays on opening.
- Go 1.27.5, Rust 1.100.1, Java 25 (Eclipse Temurin) and Python's `pip` and `venv` are in the image, with a C compiler
  (PC17).
- Current tools (PC16): ade-cli 0.2.23, Node 24.24.0, Bun 1.4.5, Playwright MCP 0.0.87, the Gemini CLI 0.73.0, VS Code
  1.150.0, DBeaver 26.3.0, Brave 1.101.63, and the current Ubuntu 24.04 base.
- The README says it plainly: one computer holds one engagement or several, and runs many tasks at once (PC16).

## 0.1.7

- A PDF viewer and LibreOffice on the desktop (PC15): Atril, as "PDF viewer", and LibreOffice Writer, Calc and Impress
  with its GTK 3 look (no Base, no Java), each in the menu and on the Desktop. A PDF opens in Atril; `.odt` and
  `.docx` in Writer, `.ods` and `.xlsx` in Calc, `.odp` and `.pptx` in Impress (`/etc/xdg/mimeapps.list`).
  `soffice --headless --convert-to pdf` works for agents. `ade-computer-apps` lists both.

## 0.1.6

- The ADE terminal 0.38.0 (PC14): the Scratchpad attaches a PDF, sub-terminals sit in a strip on the right, and at a
  hub the Code trail lists the hub's projects. Redis connections open redis-cli.
- redis-cli (the `redis-tools` package, no Redis server) joins psql, mysql and sqlite3 in the image.

## 0.1.5

- The ADE terminal 0.35.0 (PC13) on amd64 and arm64: Code trail's explorer fills the window and a click pops the file
  out, the Preview pops out, and saved SSH sessions open ssh in a tab.

## 0.1.4

- The ADE terminal 0.34.1 (PC12) on arm64 too: an Apple Silicon Mac's computer has it. Each architecture's `.deb` is
  pinned by its own sha256.

## 0.1.3

- The ADE terminal 0.34.0 (PC8), on amd64: a click on a file in Code trail pops it out, and the pop-out reads the
  file in its language, with changes side by side. arm64 still has none: 0.34.0's Linux arm64 build failed.

## 0.1.2

- A browser on the desktop (PC7): Brave 1.100.62 (its release zip, sha256 pinned per architecture), in the menu and on
  the Desktop, as `brave`, and the default for links (`x-www-browser`, and `http`, `https` and `text/html` in
  `/etc/xdg/mimeapps.list`). Its managed policies turn off its usage pings and statistics and its default-browser
  check; its cron job, which would add Brave's apt repository, is removed. An existing home gets the launcher at its
  next start. Playwright's Chromium stays, for the agents.
- CI and the release free the runner's disk before they build the image, which outgrew a stock runner.

## 0.1.1

- Current ADE (PC6): `ade` from ade-cli's release v0.2.22, Claude Code 2.1.332 (the stable channel's release), the ADE
  terminal 0.33.1.
- The Gemini CLI (`gemini`, `@google/gemini-cli` 0.72.1): the registry's tarball, checked against its pinned sha512
  integrity, then unpacked as it is: npm does not install it, since its optional native packages would come unpinned.
  In the image its self-update, its update check and its usage statistics are off (`/etc/gemini-cli/settings.json`).
  No sign-in or key is in the image.

## 0.1.0

- The image (PC1): Ubuntu 24.04 pinned by digest, an XFCE desktop through noVNC on port 6080 behind a password
  (`ADE_COMPUTER_PASSWORD_FILE`), the user `ade` (uid 1000, sudo), `/home/ade` a volume, a health check.
- Inside: `ade` (ade-cli's release v0.2.2, checked against its release.json), Claude Code, git, python3, node, bun,
  tmux, gh, gitleaks, Playwright's Chromium, bat, poppler, chafa; and the desktop apps the owner asked for: VS Code,
  the terminal, the ADE terminal (amd64 only), PuTTY, DBeaver Community, DB Browser for SQLite, psql, mysql, sqlite3.
- `image/install.sh --tools | --desktop`: the whole installation, also for a plain Ubuntu 24.04 machine.
- The launcher (PC2): `bin/ade-computer up <name> [--project <dir>] [--cpus N] [--memory SIZE] [--image REF]`, `list`,
  `open`, `shell`, `stop`, `rm`: one container and home volume per computer, its own password file and its own port on
  127.0.0.1, nothing else of the host unless a project folder is named.
- Task computers and saved images (PC3): `up --task <ref>`, `up --ephemeral` (removed with its home by `stop` or `rm`),
  `save <name> [<tag>]` (docker commit to the local `ade-computer-saved:<tag>`, never the home or the password),
  `up --from <tag>`, `images`, `rmi`.
- CI builds and tests the image (linux/amd64); the release publishes both architectures to ghcr.io as a private package.

## 0.0.1

- The repo, and the stories for the image (PC1) and the launcher (PC2).
