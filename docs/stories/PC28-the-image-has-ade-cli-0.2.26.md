# PC28: the image has ade-cli 0.2.26

Status: **Approved** (owner, 2026-12-26: "yes" to pinning ade-cli 0.2.26, merging it and releasing 0.1.13). Risk:
**low** (a pinned version and its checksums, covered by the existing tests).

Verification: `bash tests/run.sh`. CI's `pull_request` run builds the image (`ADE_COMPUTER_IMAGE_TESTS=1`, amd64).

## Change

`image/versions.env` pins ade-cli 0.2.26 (from 0.2.25), which sends the opt-in usage sharing to the new metrics
address. The install script is unchanged at that tag.

## Acceptance criteria

1. `pins_current` requires ade-cli 0.2.26 or newer (it failed before the pin moved).
2. The image has that ade-cli (the version checks in `tests/test_image.sh`, run by CI).

## Not in this story

The release (VERSION) and any other pin.
