# PC27: the image has ade-cli 0.2.25 and the ADE terminal 0.47.0

Status: **Approved** (owner, 2026-12-26: "update ade-computer with latest release too please"). Risk: **low** (pinned
versions and their checksums, covered by the existing tests).
Verification: `bash tests/run.sh`. CI's `pull_request` run builds the image (`ADE_COMPUTER_IMAGE_TESTS=1`, amd64).

## Change
- `image/versions.env`: `ADE_CLI_VERSION` 0.2.24 -> 0.2.25 with the sha256s of its `ade` and `release.json`
  (`install.sh` at the tag is unchanged); `ADE_TERMINAL_VERSION` 0.41.0 -> 0.47.0 with the amd64 and arm64 `.deb`
  sha256s from v0.47.0's `SHA256SUMS`.
- `tests/test_static.sh`: `pins_current` requires both to be no older than these.
- `README.md` names ade-cli's release v0.2.25; `CHANGELOG.md` has a line under Unreleased.

## Acceptance criteria
1. **pins_current** (`tests/test_static.sh`): neither pin is older. Failed before the pins moved.
2. **The image's version checks** (`tests/test_image.sh`, CI): the image's `ade` and ADE terminal are the pinned ones.

## Not in this story
- `VERSION` and the release: a push to main that changes `VERSION` publishes the images.
- The third-party pins (Claude Code, Node, Chromium and the rest).
