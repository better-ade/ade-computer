# PC21: the public image on GitHub's registry

Status: **Approved** (owner, 2026-12-15: "can we push this to public ghcr instead?", "free", then "yes" to the proposal).
Risk: **high** (publishes to a public registry). Replaces PC18's Docker Hub copy; nothing else in PC18 changes.
Verification: `bash tests/run.sh`. CI's `pull_request` run builds the image (`ADE_COMPUTER_IMAGE_TESTS=1`, amd64).

## Why
PC18 publishes the open image on Docker Hub, as `betterade/ade-computer`. That needs a Docker Hub account and two
secrets, and neither exists. GitHub's registry hosts public packages for free, and the release already signs in to it
with GitHub's own token.

The existing package `ghcr.io/better-ade/ade-computer` cannot simply be made public: it holds 0.1.0 to 0.1.8, which
bundle Visual Studio Code and Brave, programs we may not publish (PC18). So the public image gets a package of its own.

## The change
- **Public:** `ghcr.io/better-ade/computer:<version>` (and `:latest`). It replaces `docker.io/betterade/ade-computer`.
- **Private, unchanged:** `ghcr.io/better-ade/ade-computer`, with the tested `<commit>-<arch>` images and the old versions.
- `.github/publish.sh`:
  - `public=ghcr.io/better-ade/computer`.
  - After publishing, it checks that the public version can be pulled **without sign-in**: an anonymous token from
    `ghcr.io/token`, then the version's manifest.
  - When it can't (GitHub makes a new package private), it stops non-zero with: make the package public (Package settings
    → Change visibility), then run publish again. A second run adds only what is missing, as today.
- `.github/workflows/release.yml`:
  - No Docker Hub secret, no `docker.io` login, and no secret gate in `ready`.
  - The publish job signs in to ghcr.io only, with `GITHUB_TOKEN`, on standard input.
  - The release still never changes a package's visibility; the owner does that by hand, once.
- `bin/ade-computer`: the default image is `ghcr.io/better-ade/computer:${VERSION:-latest}`.
- `README.md`, `CHANGELOG.md` (0.1.9, not released yet) and `.ade/context/computer.md`: the new name. No sign-in is
  needed to pull.

## Acceptance criteria
1. The release names no Docker Hub, no `docker.io` and no secret, and its `ready` job has no secret gate
   (`static_release`).
2. Every registry sign-in in the release is `docker login ghcr.io` with GitHub's token on standard input; no password on a
   command line (`static_release`).
3. publish.sh joins the two tested images and copies them to `ghcr.io/better-ade/computer:<V>`, and to `:latest` only for
   the newest tag. A published version is never replaced (`publish_new`, `publish_again`, `publish_old`, `publish_stops`,
   retargeted).
4. When the public version can't be pulled without sign-in, publish.sh exits non-zero with the "make the package public,
   then run publish again" message; when it can, it exits 0 (`publish_private_stops`, new).
5. The launcher's default image, the README's pull line and `.ade/context/computer.md` name
   `ghcr.io/better-ade/computer`, and the README asks for no sign-in (`static_release`).
6. `bash tests/run.sh` is green.

## The owner's own steps
- The org allows public container packages (org Settings → Packages).
- After the first release run creates `ghcr.io/better-ade/computer`: Package settings → Change visibility → Public. Then
  publish is run again.

## Not in this story
- Deleting the old private versions, or the Docker Hub account (never made).
- Releasing 0.1.9 (its own step, after this merges).
