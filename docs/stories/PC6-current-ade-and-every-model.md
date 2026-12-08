# PC6: the image runs today's ADE, with every model the hub supports

Status: **Approved** (owner, 2026-11-30: "since we now support different models - maybe we should update?").
Refreshed 2026-12-08 at the owner's "ok please update ade computer image": today's versions, and the ADE terminal pin
added (coordinator's default, said to the owner).
Risk: **medium** (it changes what the image installs. Every download is pinned with its sha256, and nothing touches
secrets, sign-in or a live system). Verification: `bash tests/run.sh` (README, "Verification command"). It builds
the image only with `ADE_COMPUTER_IMAGE_TESTS=1`, as CI's `pull_request` run does (ubuntu-24.04, amd64); the reviewer
records the local run and that CI run. Its wait for an ade-cli release is over: ade-cli is at 0.2.22 (2026-12-07).

## Today
`image/versions.env` pins ade-cli 0.2.2, Claude Code 2.1.330 and the ADE terminal 0.24.0 (set 2026-11-22, story PC1).
Since then:
- ade-cli has reached 0.2.22 and gained the provider setup and keys (`ade setup` providers with live tests, `ade keys`).
- The ADE terminal has reached 0.33.1 (its release still has an amd64 `.deb` and `SHA256SUMS`).
- The hub runs other models. DeepSeek, GLM, Muse, Kimi and Qwen go through Claude Code with the provider's
  Anthropic-compatible URL, so they need nothing new in the image. Gemini runs on Google's Gemini CLI (ade-brain
  `bin/gemini-run`, `.ade/context/engines.md` "Gemini CLI engine"), which the image does not have.
Gemini cannot run on an ADE Computer at all, and the other providers need a newer ade.

## The change
- Pin the new ade-cli release: `ADE_CLI_VERSION` with its three sha256 pins, checked against its `release.json` as in
  PC1.
- Pin Claude Code at the current release (`CLAUDE_VERSION` and its sha256 per architecture).
- Pin the ADE terminal at its newest release (`ADE_TERMINAL_VERSION` and the sha256 its `SHA256SUMS` gives; amd64 only,
  as now).
- Install the Gemini CLI at a pinned version with its sha256, the same way the Playwright MCP is installed (npm, global,
  exact version, with the tarball's integrity checked). The hub's `bin/gemini-run` keeps every gate; the image only puts
  the CLI on PATH. Its own updater is off, like Claude Code's, and so are its usage statistics (nothing about use leaves
  the computer without a yes, as in ade-cli's A57).
- Set `ADE_COMPUTER_VERSION` to 0.1.1, and add a CHANGELOG entry.

## Acceptance criteria (each named by its test)
1. **pins_current** (test_static): `versions.env` pins the new ade-cli, Claude Code and ADE terminal. Every pin has a
   sha256 (the existing pin checks, extended to `GEMINI_CLI_VERSION` and its integrity).
2. **image_has_gemini** (test_image): in the built image, `gemini --version` prints the pinned version. The CLI is
   on PATH for the `ade` user, and its auto-update and usage statistics are off.
3. **image_ade_current** (test_image): the image's `ade`, `claude` and ADE terminal report the pinned versions, as the
   test already checks, now at the new pins.
4. **no_keys_in_image** (test_image): the image holds no provider key or Gemini credential (the existing secret scan
   covers the new files).

## After it merges (with the owner's yes, because it restarts them)
Rebuild the running computers (`demo`, `fresh`) on the new image. Their home folders are volumes and are kept.

## Out of scope
Other engines (Codex, Ollama), a key store other than the hub's file store (`pass` setup), and signing in to any
provider inside the image.

## Fix round, 2026-12-08
The owner picked A on 2026-12-08 ("pick A"). PR #7's CI failed in image_has_gemini: `npm install -g --omit=optional`
of the checked tarball still fetched keytar's and node-pty's native files from the registry, unpinned (the CI image
held `node_modules/@github/keytar/...` and `node_modules/@lydell/node-pty-linux-x64/pty.node`). The pinned 0.72.1
tarball is 473 files (LICENSE, README.md, package.json, bundle/), with no dependencies and no scripts, so npm no
longer installs it. `image/install.sh` now runs `npm pack`, checks the pinned integrity, unpacks the tarball with tar
into `/usr/local/lib/node_modules/@google/gemini-cli`, links `/usr/local/bin/gemini` to its `bundle/gemini.js`, and
keeps its file list in `/usr/local/share/ade-computer/gemini-cli.files`. image_has_gemini (test_image) now fails on any
file there that is outside that list, or on a missing list, rather than only on `*.node` files. A static half of
image_has_gemini (test_static) holds the rule without Docker: no npm install or npm ci of the Gemini CLI, and npm pack,
the integrity check, tar -x and the file list, in that order. The story's "the same way the Playwright MCP is
installed (npm, global ...)" now reads: fetched by npm pack, checked, unpacked where npm puts a global package.
