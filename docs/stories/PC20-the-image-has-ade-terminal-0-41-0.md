# PC20: the image has the ADE terminal 0.41.0

Status: **Approved** (owner, 2026-12-15: "then release and update ade-computer then release", after ADE terminal 0.41.0
shipped). Risk: **low** (a pinned version and its two checksums, covered by the existing tests).
Verification: `bash tests/run.sh`. CI's `pull_request` run builds the image (`ADE_COMPUTER_IMAGE_TESTS=1`, amd64).

## Change
- `image/versions.env`: `ADE_TERMINAL_VERSION` 0.39.1 -> 0.41.0, with the amd64 and arm64 `.deb` sha256s from v0.41.0's
  `SHA256SUMS`.
- `tests/test_static.sh`: `pins_current` requires the ADE terminal to be no older than 0.41.0.
- `CHANGELOG.md`: a line under 0.1.9 (still unreleased).

## Acceptance criteria
1. **pins_current** (`tests/test_static.sh`): the ADE terminal is no older than 0.41.0. Failed before the pin moved.
2. **The ADE terminal pin check** (`tests/test_image.sh`, CI): the image's `better-terminal` is the pinned 0.41.0.

## Not in this story
- Any other tool's version, and the release itself (0.1.9 needs the owner's Docker Hub secrets).
