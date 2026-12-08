# PC13: the image has ADE terminal 0.35.0

Status: **Approved** (owner, 2026-12-09: "yes all", to "Move ADE Computer to ade-terminal 0.35.0? It still installs
0.34.1."). Risk: **medium** (a pinned download in the image changes, as PC8's; nothing touches secrets, sign-in or a
live system). Verification: `bash tests/run.sh` (README, "Verification command"); CI's `pull_request` run builds the
image (`ADE_COMPUTER_IMAGE_TESTS=1`, amd64). The reviewer records both.

## Today
The image installs ADE terminal 0.34.1 on amd64 and arm64 (`image/versions.env:45-48`). 0.35.0 is out (CT17 to CT19
Code trail's explorer and pop-out, PO1 the Preview pops out, DT1 saved SSH sessions open ssh in a tab).

```
# the ADE terminal (better-ade/ade-terminal), amd64 and arm64; sha256 from its release's SHA256SUMS
ADE_TERMINAL_VERSION=0.34.1
ADE_TERMINAL_SHA256_amd64=e9c3f2c1db3c87c1f4d6f45b3b3cd17326abc42f3cd703c7c50aad270f5037e5
ADE_TERMINAL_SHA256_arm64=37ee0f375448c070d7c650a76c53a0d70d8cb18555eff1b3a0cf480f00d396bf
```

## The change
```diff
 # the ADE terminal (better-ade/ade-terminal), amd64 and arm64; sha256 from its release's SHA256SUMS
-ADE_TERMINAL_VERSION=0.34.1
-ADE_TERMINAL_SHA256_amd64=e9c3f2c1db3c87c1f4d6f45b3b3cd17326abc42f3cd703c7c50aad270f5037e5
-ADE_TERMINAL_SHA256_arm64=37ee0f375448c070d7c650a76c53a0d70d8cb18555eff1b3a0cf480f00d396bf
+ADE_TERMINAL_VERSION=0.35.0
+ADE_TERMINAL_SHA256_amd64=01d33555bed70977bc20561b52fa8bd01440cd71b8520b31aea8aa95c8868f98
+ADE_TERMINAL_SHA256_arm64=07a6fecf7179302a21594d83ec23795ec6318e28c0db3feff0b5bdc59e03cdad
```
- Each sha256 is that `.deb`'s line in v0.35.0's `SHA256SUMS`; the downloaded `.deb`s hash to the same.
- `tests/test_static.sh` `pins_current`: the floor `ADE_TERMINAL_VERSION 0.34.1` becomes `0.35.0`.
- `CHANGELOG.md`: an `## Unreleased` entry. `VERSION` stays 0.1.4: the release (0.1.5) is its own yes.

## Acceptance criteria
1. **pins_current** (`tests/test_static.sh`): the pin is no older than 0.35.0, each architecture's sha256 is 64 hex
   digits, and the fetch line is unchanged.
2. **The image test** (`tests/test_image.sh`, CI, amd64): `better-terminal` is installed at the pin and reports it
   (`terminal-says 0.35.0`).

## Not in this story
- The release (VERSION 0.1.5, the GHCR image): its own yes.
- An arm64 image run: CI builds amd64; PC12's arm64 check on a Mac is repeated after the release, as for 0.1.4.
