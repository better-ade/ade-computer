# PC8: the image has ADE terminal 0.34.0

Status: **Approved** (owner, 2026-12-08: "on the ade-computer, please pre-install ade-terminal as well", "latest", then
"Merge all, release 0.34.0" for the terminal, with PC8 after it). Risk: **medium** (a new pinned download in the image,
as PC6's; nothing touches secrets, sign-in or a live system). Verification: `bash tests/run.sh` (README, "Verification
command"); CI's `pull_request` run builds the image (`ADE_COMPUTER_IMAGE_TESTS=1`, amd64). The reviewer records both.

## Today
The image installs ADE terminal 0.33.1 on amd64 (`image/versions.env:45-47`). 0.34.0 is out (CT14 a click pops the file
out, CT16 the pop-out reads the file's language and shows changes side by side).

```
# the ADE terminal (better-ade/ade-terminal): amd64 only, the release has no Linux arm64 build; sha256 from its SHA256SUMS
ADE_TERMINAL_VERSION=0.33.1
ADE_TERMINAL_SHA256=504bb2723a40d826bc2e553d77b70a31079c71cdebd26d421d4e5db28327ebe0
```

## The change
```diff
-# the ADE terminal (better-ade/ade-terminal): amd64 only, the release has no Linux arm64 build; sha256 from its SHA256SUMS
-ADE_TERMINAL_VERSION=0.33.1
-ADE_TERMINAL_SHA256=504bb2723a40d826bc2e553d77b70a31079c71cdebd26d421d4e5db28327ebe0
+# the ADE terminal (better-ade/ade-terminal): amd64 only, the release has no Linux arm64 build yet (0.34.0's failed,
+# ade-terminal story CT15b); sha256 from its SHA256SUMS
+ADE_TERMINAL_VERSION=0.34.0
+ADE_TERMINAL_SHA256=1b9e470712062a5ef604ffa99d63f60e5c42e697b0a5f49be5a0e22c809369cc
```
- The sha256 is `Better.Terminal_0.34.0_amd64.deb`'s line in v0.34.0's `SHA256SUMS`.
- `tests/test_static.sh` `pins_current`: the floor `ADE_TERMINAL_VERSION 0.33.1` becomes `0.34.0`.
- `CHANGELOG.md`: an `## Unreleased` entry. `VERSION` stays 0.1.2: the release (0.1.3) is its own yes.
- Unchanged: arm64 still says it has no ADE terminal. It gets one once a terminal release has a Linux arm64 build
  (ade-terminal CT15b), in a later story.

## Acceptance criteria
1. **pins_current** (`tests/test_static.sh`): the pin is no older than 0.34.0 and its sha256 is 64 hex digits; the fetch
   line is unchanged.
2. **The image test** (`tests/test_image.sh`, CI): on amd64, `better-terminal` is installed at the pin and reports it
   (`terminal-says 0.34.0`); arm64 says it has none.
