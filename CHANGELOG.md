# Changelog

## Unreleased

- Computers on Fly.io (PC4): `up <name> --on fly` makes a Fly app, Machine and home volume in the organisation and
  region the owner names (`ADE_COMPUTER_FLY_ORG`, `ADE_COMPUTER_FLY_REGION`), with no public address, after saying
  what it creates and what Fly charges (`lib/fly-prices.txt`, 2026-11-22) and asking; `list`, `open` (a tunnel on
  127.0.0.1), `shell`, `stop` and `rm` work for it. The password reaches the Machine as a file through a Fly secret
  sent on standard input. The Fly driver is `lib/ade-computer-fly.sh`, loaded only for a computer on Fly.

## 0.1.0

- The image (PC1): Ubuntu 24.04 pinned by digest, an XFCE desktop through noVNC on port 6080 behind a password
  (`ADE_COMPUTER_PASSWORD_FILE`), the user `ade` (uid 1000, sudo), `/home/ade` a volume, a health check.
- Inside: `ade` (ade-cli pinned to a commit on main until v0.2.0 is released), Claude Code, git, python3, node, bun,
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
