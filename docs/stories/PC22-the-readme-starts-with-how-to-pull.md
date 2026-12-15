# PC22: the README starts with how to pull the image and start a computer

Status: **Approved** (owner, 2026-12-16: "we need to add instructions on how to pull it"). Risk: **low** (docs and a
static test; no secret, sign-in, data or money). Verification: `bash tests/run.sh`.

## Why
With PC21 the image is public at `ghcr.io/better-ade/computer`, but the README gives the pull line only deep in "The
published image", after the steps to build it yourself. GitHub's package page shows this README, so the first thing it
says should be how to pull and start one.

## The change
A "Quick start" section, the README's first: Docker is all you need, no sign-in; `docker pull
ghcr.io/better-ade/computer:<version>`; start one with `bin/ade-computer up try`, or with `docker run` alone (password
file, desktop on 127.0.0.1:6080); then open the address and type the password.

## Acceptance criteria
1. Quick start is the README's first section, pulls `ghcr.io/better-ade/computer:<VERSION>`, starts a computer with
   the launcher and with `docker run` from the published image and a password file, says no sign-in is needed, and
   neither signs in nor names the private package (`quick_start` in tests/test_static.sh).
2. `bash tests/run.sh` is green.

Added 2026-12-16, after the owner made the repo public: the README no longer says the repo is private (`quick_start`).
