# Changelog

## Unreleased

- Orgo (PC5): `bin/ade-computer install --on orgo <computer>` installs ADE onto an Orgo computer you already made,
  through Orgo's own CLI and sign-in: the install files of this checkout are copied to a new private folder there,
  their sha256 is checked, `install.sh --tools` runs, `ade version` and the computer's page are shown, the folder is
  removed. `--by-hand` prints the same as SSH commands. `list` shows these computers with the state `orgo`. No Orgo key
  is read, stored or passed on, and no Orgo computer is created, started, stopped or deleted.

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
