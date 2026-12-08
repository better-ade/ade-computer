# PC12: the arm64 image has the ADE terminal

Status: **Approved** (owner, 2026-12-08: "there is no ade-terminal on the ade-computer yet?", then "Fix it properly":
merge ade-terminal #185, release 0.34.1, this story, then ade-computer 0.1.4). Risk: **medium** (a pinned download now
on both architectures, as PC8's; nothing touches secrets, sign-in or a live system). Verification: `bash tests/run.sh`
(README, "Verification command"); CI's `pull_request` run builds and tests the image on amd64
(`ADE_COMPUTER_IMAGE_TESTS=1`). The reviewer records both. Depends on: ade-terminal v0.34.1 published with a Linux arm64
`.deb` (ade-terminal CT15, CT15b).

## Today
An Apple Silicon Mac runs the arm64 image, which has no ADE terminal: the release had no Linux arm64 build.

```
image/install.sh:213-217
  # the ADE terminal: amd64 only (its release has no Linux arm64 build); ade-computer-apps says so on arm64
  if [ "$ARCH" = amd64 ] && ! have "ade-terminal-$ADE_TERMINAL_VERSION"; then
    fetch "https://github.com/better-ade/ade-terminal/releases/download/v${ADE_TERMINAL_VERSION}/Better.Terminal_${ADE_TERMINAL_VERSION}_amd64.deb" "$t/ade-terminal.deb" "$ADE_TERMINAL_SHA256"
    apt_local "$t/ade-terminal.deb"; done_ "ade-terminal-$ADE_TERMINAL_VERSION"; fi
  [ "$ARCH" = amd64 ] || say "the ADE terminal is not installed: better-ade/ade-terminal has no Linux $ARCH build"
```

## The change
`image/versions.env:45-48`, one sha256 per architecture, as the other per-arch pins (`sha()`, `install.sh:41`):
```diff
-# the ADE terminal (better-ade/ade-terminal): amd64 only, the release has no Linux arm64 build yet (0.34.0's failed,
-# ade-terminal story CT15b); sha256 from its SHA256SUMS
-ADE_TERMINAL_VERSION=0.34.0
-ADE_TERMINAL_SHA256=1b9e470712062a5ef604ffa99d63f60e5c42e697b0a5f49be5a0e22c809369cc
+# the ADE terminal (better-ade/ade-terminal), amd64 and arm64; sha256 from its release's SHA256SUMS
+ADE_TERMINAL_VERSION=0.34.1
+ADE_TERMINAL_SHA256_amd64=e9c3f2c1db3c87c1f4d6f45b3b3cd17326abc42f3cd703c7c50aad270f5037e5
+ADE_TERMINAL_SHA256_arm64=37ee0f375448c070d7c650a76c53a0d70d8cb18555eff1b3a0cf480f00d396bf
```
`image/install.sh:213-217` and `:226`:
```diff
-  # the ADE terminal: amd64 only (its release has no Linux arm64 build); ade-computer-apps says so on arm64
-  if [ "$ARCH" = amd64 ] && ! have "ade-terminal-$ADE_TERMINAL_VERSION"; then
-    fetch "https://github.com/better-ade/ade-terminal/releases/download/v${ADE_TERMINAL_VERSION}/Better.Terminal_${ADE_TERMINAL_VERSION}_amd64.deb" "$t/ade-terminal.deb" "$ADE_TERMINAL_SHA256"
+  # the ADE terminal, from its release's .deb for this architecture
+  if ! have "ade-terminal-$ADE_TERMINAL_VERSION"; then
+    fetch "https://github.com/better-ade/ade-terminal/releases/download/v${ADE_TERMINAL_VERSION}/Better.Terminal_${ADE_TERMINAL_VERSION}_${ARCH}.deb" "$t/ade-terminal.deb" "$(sha ADE_TERMINAL)"
     apt_local "$t/ade-terminal.deb"; done_ "ade-terminal-$ADE_TERMINAL_VERSION"; fi
-  [ "$ARCH" = amd64 ] || say "the ADE terminal is not installed: better-ade/ade-terminal has no Linux $ARCH build"
...
-  [ "$ARCH" != amd64 ] || entry better-terminal "ADE terminal" "better-terminal" better-terminal "System;TerminalEmulator;"
+  entry better-terminal "ADE terminal" "better-terminal" better-terminal "System;TerminalEmulator;"
```
`image/apps.sh:14-15`:
```diff
-if [ "$ARCH" = amd64 ]; then app "ADE terminal" better-terminal
-else line "ADE terminal" "not on $ARCH: better-ade/ade-terminal has no Linux $ARCH build (amd64 only)"; fi
+app "ADE terminal" better-terminal
```
- The asset names are v0.34.1's real ones: `Better.Terminal_0.34.1_amd64.deb` and `Better.Terminal_0.34.1_arm64.deb`.
  The sha256s are the release API's asset digests; the coordinator checks them against the release's SHA256SUMS
  before the PR.
- `README.md:71-72`: "**amd64 only** …" goes. `CHANGELOG.md`: an `## Unreleased` entry. `VERSION` stays 0.1.3: the
  release (0.1.4) is its own step, approved with this story.
- `tests/test_static.sh` `pins_current`: the floor becomes 0.34.1, and both per-arch sha256s are checked.
- `tests/test_image.sh:295-339, 434-439`: every architecture has the ADE terminal at the pin and its launcher; the
  "no build for this architecture" branch goes.

## Acceptance criteria
1. **pins_current** (`tests/test_static.sh`): the pin is no older than 0.34.1; `ADE_TERMINAL_SHA256_amd64` and
   `ADE_TERMINAL_SHA256_arm64` are 64 hex digits; the old single `ADE_TERMINAL_SHA256` is gone; the fetch line names
   `_${ARCH}.deb` and `$(sha ADE_TERMINAL)`.
2. **terminal_every_arch** (`tests/test_static.sh`): neither `install.sh` nor `apps.sh` gates the ADE terminal on
   amd64, and the README no longer says "amd64 only" for it.
3. **The image test** (`tests/test_image.sh`, CI on amd64): `better-terminal` is installed at the pin
   (`terminal-says 0.34.1`), `ade-computer-apps` lists it as installed, and its launcher is on the desktop.
4. **arm64, after the 0.1.4 release** (recorded evidence, no CI runner): on an Apple Silicon Mac, the released image
   reports `aarch64`, `dpkg-query -W better-terminal` gives 0.34.1, and `ade-computer-apps` lists it as installed.

## Out of scope
- An arm64 CI runner for the image test.
- PC10 (going public) and PC11 (the public link).
