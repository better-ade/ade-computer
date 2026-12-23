# RT1: Rattle on an ADE Computer

Status: **Approved** (owner, 2026-12-19: "yes let's do it i.e rattle", "I'd like it to be a tool along side or
accessible via ADE"; on this story: "yes to all. prioritize the ade-extension"). Built after the ADE Browser extension work.
Risk: **medium** (pinned downloads and a research-preview compiler on the person's computer; nothing touches secrets,
sign-in or a live system).
Verification: `bash tests/run.sh`. The real Rattle run is a separate workflow (AC8), not part of the verification command.

## Today
Rattle is Anthropic's Rust-like language whose compiler proves a program meets its contracts down to the x86 bytes
(github.com/anthropics/rattle, Apache-2.0, first posted 2026-12-17). Its own README limits where it can run and what
it is for:
- "We currently only support x86-64 Linux with no glibc." Using it needs AVX2, 16 GiB of memory, about 10 GB of disk,
  gcc and Bazelisk. There are no releases; programs live in its Bazel monorepo and build with `bazel run //<target>`.
- "Research preview. Not maintained and not accepting contributions." "Please do not use either for production use
  cases." It "is not security audited".

ADE runs on the person's Mac (no Rattle there) and on ADE Computers: Ubuntu containers, amd64 or arm64, on Docker or on
Fly.io (PC4). Nothing in ADE knows about Rattle.

## The change
An ADE Computer on amd64 can set Rattle up on demand, and the agents in it know how to use it.
- **`ade-rattle`**, a small script in the image (`image/rattle.sh`, linked as `/usr/local/bin/ade-rattle`). The image
  itself gains no Rattle and no Bazel, so it stays the same size for everyone else.
  - `ade-rattle setup [--yes]`: checks the computer, prints Rattle's status lines (quoted from its README), and asks
    first; without a terminal it refuses unless `--yes`. Then it installs Bazelisk (pinned, sha256) and clones
    anthropics/rattle at the commit pinned in `image/versions.env` into `~/rattle`, in the home volume, so it survives a
    restart. It downloads into a temporary folder and moves into place only when all is checked.
  - `ade-rattle new <name>`: a new program in `~/rattle/user/<name>/`, made from Rattle's own `tests/programs/cat`
    example with its target renamed.
  - `ade-rattle check <name>`: builds it with proofs (`bazel build //user/<name>`) and says "proved" or shows where a proof
    failed.
  - `ade-rattle run <name>`: proves it, then runs it with stdin and stdout passed through.
  - It takes names only (`^[a-z][a-z0-9_]{0,31}$`), never Bazel flags, and never builds with `--unproved`.
- **The computer check.** Setup refuses, downloads nothing, and says what is missing and how to fix it when the computer
  is not amd64, has no `avx2` in `/proc/cpuinfo`, has under 15 GiB in `MemTotal` (a 16 GiB machine reports a little
  less), or has under 12 GB free in the home. The fix it prints is
  `ade-computer up <name> --on fly --memory 16g --home-size 20`, with "a local computer on a Mac runs arm64; Rattle
  needs amd64".
- **The agents know it.** Setup writes a Claude skill, `~/.claude/skills/rattle/SKILL.md`. It covers what Rattle is, the
  four commands, where its docs are (`~/rattle/rattle/README.md`, `docs/BY_HAND.md`), and the limits: research preview,
  never for production or for code from someone untrusted, and amd64 only. Setup rewrites the file each run, and its
  first line says so.
- **README**: a "Rattle (research preview)" section. It says what Rattle needs, gives the Fly line above with its hourly
  cost worked out from `lib/fly-prices.txt`, lists the four commands and quotes the warning.

### Source and change
New and changed files, as a sketch.
```diff
+++ image/rattle.sh
+#!/bin/bash
+# ade-rattle: set up and use Rattle (github.com/anthropics/rattle) on an amd64 ADE Computer (story RT1).
+#   setup [--yes] | new <name> | check <name> | run <name>
+# Research preview: never for production or untrusted code. Names only; never Bazel flags; never --unproved.
+set -u
+. /opt/ade-computer/versions.env            # BAZELISK_VERSION, BAZELISK_SHA256_amd64, RATTLE_COMMIT
+need_hardware() { ... }                     # amd64, avx2, MemTotal >= 15 GiB, >= 12 GB free in $HOME
+...
--- image/versions.env
+++ image/versions.env
+# Rattle (RT1): set up on demand by ade-rattle, never in the image
+BAZELISK_VERSION=<pinned>
+BAZELISK_SHA256_amd64=<from its release>
+RATTLE_COMMIT=<a commit of anthropics/rattle main>
--- image/install.sh
+++ image/install.sh
+  install -m 755 "$here/rattle.sh" /usr/local/bin/ade-rattle   # with the other tools (--tools)
+++ .github/workflows/rattle.yml               # AC8: by hand and weekly, never on a pull request
```

## Why these limits
- **On demand, not in the image.** Rattle needs about 10 GB and runs on amd64 only. Most computers will never use it.
- **Only on a computer that can run it.** On a Mac, Docker runs arm64 computers, and amd64 emulation of a proof build
  for hours is not worth trying. A Fly computer with 16 GiB is the place.
- **Names only, never `--unproved`.** Rattle "makes no guarantees for a program that's built without proofs"; a check that
  skips them would say "proved" for nothing.
- **A skill, not a new agent.** The agents already in the computer (Claude Code, ADE Terminal) only need to know Rattle is
  there and what it may be used for.

## Acceptance criteria (`tests/test_rattle.sh`, with fakes for `bazel`, `git` and the downloads)
1. **refuses_without_the_hardware**: With an arm64 machine, no `avx2`, 14 GiB in `MemTotal`, or 10 GB free, setup exits
   2. It names what is missing and prints the Fly line, and makes no download or folder. Tests point the script at fake
   `/proc` files only with `AGENT_PLATFORM_TEST=1`.
2. **warns_and_asks**: Setup prints Rattle's status lines before anything happens. Without a terminal and without `--yes`
   it refuses, with nothing changed.
3. **pinned_downloads**: Bazelisk is pinned by version and sha256, and Rattle by commit, in `versions.env`. A sha256
   mismatch or a commit that doesn't match stops setup, and `~/rattle` and `~/.local/bin/bazel` are untouched.
4. **setup_twice**: A second setup downloads nothing and says Rattle is ready. With a new pinned commit, it moves
   `~/rattle` to that commit and keeps `~/rattle/user/`.
5. **new_check_run**: `new hello` makes `~/rattle/user/hello/` from the cat example. `check hello` calls
   `bazel build //user/hello` and reports "proved", or the failure and exit 1. `run hello` passes stdin and stdout
   through.
6. **names_only_never_unproved**: A name with `/`, `..`, a space, a leading `-`, or 33 characters is refused. No call to
   `bazel` ever has `--unproved` or a flag from the person.
7. **agents_know_it**: After setup, `~/.claude/skills/rattle/SKILL.md` exists, names the four commands, and holds the
   research-preview and amd64-only limits.
8. **real_rattle_run**: `.github/workflows/rattle.yml` runs by hand and weekly on an amd64 runner. It runs `ade-rattle setup
   --yes`, `new hello`, `check hello`, and `echo hi | ade-rattle run hello` printing `hi`, and records how long each took.
   It is not part of `bash tests/run.sh` and is never required for a merge. A static test checks it has no secrets, no
   `pull_request` trigger, and a timeout. If GitHub's runner is too small, its first run says so, and the record notes
   that the run moves to a Fly computer by hand.
9. **readme_lists_it**: The README section exists, with the needs, the Fly line and its hourly cost from
   `lib/fly-prices.txt`, the commands and the warning.

## Not in this story
- Reaching Rattle from the hub on the Mac (an `ade-computer` command that runs one line in a computer, or an ade-mcp
  tool): a later story, if this one is kept.
- Rattle in the image itself, arm64 or the Mac (Rattle doesn't support them).
- Using Rattle for any part of ADE itself.

## Verification record
None yet.
