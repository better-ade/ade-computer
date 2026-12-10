# PC14: the image has ADE terminal 0.38.0, and redis-cli

Status: **Approved** (owner, 2026-12-10: "update ade-computer ok"). Risk: **medium** (a pinned download in the image
changes, and one apt package is added, as PC8 and PC13 did; nothing touches secrets, sign-in or a live system).
Verification: `bash tests/run.sh` (README, "Verification command"). CI's `pull_request` run builds the image
(`ADE_COMPUTER_IMAGE_TESTS=1`, amd64). The reviewer records both.

## Today
The image installs ADE terminal 0.35.0 on amd64 and arm64 (`image/versions.env:46-48`). Since then:

- 0.36.0: the pop-out shows each file in its viewer (CT20), and slides and sheets show in the app (CT21).
- 0.37.0: a connection tab is the user's alone (DT1b, DT1c), database connections open psql, mysql or sqlite3 (DT2),
  and Redis connections open redis-cli (DT3).
- 0.38.0: the Scratchpad attaches a PDF (AT1), sub-terminals sit in a strip on the right (FS1), and at a hub the Code
  trail lists the hub's projects (HP1).

The image already has psql, mysql and sqlite3 (`image/packages.txt:52-54`). It has no redis-cli, so DT3's Redis
connections can't open on the desktop. Claude Code (stable is still 2.1.332) and ade-cli (v0.2.22 is still the
latest) are already current.

```
# the ADE terminal (better-ade/ade-terminal), amd64 and arm64; sha256 from its release's SHA256SUMS
ADE_TERMINAL_VERSION=0.35.0
ADE_TERMINAL_SHA256_amd64=01d33555bed70977bc20561b52fa8bd01440cd71b8520b31aea8aa95c8868f98
ADE_TERMINAL_SHA256_arm64=07a6fecf7179302a21594d83ec23795ec6318e28c0db3feff0b5bdc59e03cdad
```

## The change
```diff
 # the ADE terminal (better-ade/ade-terminal), amd64 and arm64; sha256 from its release's SHA256SUMS
-ADE_TERMINAL_VERSION=0.35.0
-ADE_TERMINAL_SHA256_amd64=01d33555bed70977bc20561b52fa8bd01440cd71b8520b31aea8aa95c8868f98
-ADE_TERMINAL_SHA256_arm64=07a6fecf7179302a21594d83ec23795ec6318e28c0db3feff0b5bdc59e03cdad
+ADE_TERMINAL_VERSION=0.38.0
+ADE_TERMINAL_SHA256_amd64=0e31454cbbb54542564c4f5c1e841d2d274576f1c081a0d58c1ba473f9643126
+ADE_TERMINAL_SHA256_arm64=42b92c3a4fc0f4f29b31eb7dcb12ccf66a43c838e6feecfaf58bdf901bbb2257
```
```diff
 postgresql-client
 default-mysql-client
 sqlite3
+redis-tools
```
- Each sha256 is that `.deb`'s line in v0.38.0's `SHA256SUMS`. The builder downloads both `.deb`s and checks that
  they hash to the same values.
- `redis-tools` is Ubuntu 24.04's own package, in the `[tools]` section next to the other database clients. It is
  installed without recommended packages, so no Redis server comes with it.
- `tests/test_static.sh` `pins_current`: the floor `ADE_TERMINAL_VERSION 0.35.0` becomes `0.38.0`.
- `CHANGELOG.md`: an `## Unreleased` entry. `VERSION` stays 0.1.5, because the release (0.1.6) gets its own yes.

## Acceptance criteria
1. **pins_current** (`tests/test_static.sh`): the pin is no older than 0.38.0, each architecture's sha256 is 64 hex
   digits, and the fetch line is unchanged.
2. **redis_tools_listed** (`tests/test_static.sh`): `redis-tools` is in the `[tools]` section of
   `image/packages.txt`, and no `redis-server` package is listed.
3. **The image test, terminal** (`tests/test_image.sh` `image_ade_current`, CI, amd64): `better-terminal` is
   installed at the pin and reports it (`terminal-says 0.38.0`).
4. **The image test, redis-cli** (`tests/test_image.sh` `image_desktop_apps`, CI, amd64): `redis-cli --version`
   runs and prints `redis-cli` followed by a version, and `redis-server` is not on PATH.

## Not in this story
- The release (VERSION 0.1.6, the GHCR image): its own yes.
- An arm64 image run: CI builds amd64. PC12's arm64 check on a Mac is repeated after the release, as for 0.1.4 and
  0.1.5.
- Moving running computers to the new image: the owner's own step after the release (`ade-computer` keeps each
  computer's home volume).

## PC14 verification (reviewer, 2026-12-10)
Reviewer gate, clean tree on d82390a: `bash tests/run.sh`, exit 0.
```
ok    test_image.sh: 0 ran, 12 skipped
ok    test_launcher.sh: 19 ran, 2 skipped
ok    test_static.sh: 9 ran, 0 skipped
ok
exit=0
```
CI, PR #16, run https://github.com/better-ade/ade-computer/actions/runs/48559102384 (`ADE_COMPUTER_IMAGE_TESTS=1`,
amd64 image build):
```
ci / verify	pass	13m37s
ok    test_image.sh: 12 ran, 0 skipped
ok    test_launcher.sh: 21 ran, 0 skipped
ok    test_static.sh: 9 ran, 0 skipped
```
The runner prints only per-file lines, so AC3 and AC4 show as test_image.sh 12 ran, 0 skipped. `image_ade_current`
asserts `terminal-says` equals the pin (tests/test_image.sh:435); `image_desktop_apps` asserts `redis-cli` runs and
`redis-server` is not on PATH.

Hash check: `gh release download v0.38.0 -R better-ade/ade-terminal -p SHA256SUMS` matches image/versions.env:
- amd64 0e31454cbbb54542564c4f5c1e841d2d274576f1c081a0d58c1ba473f9643126 (Better.Terminal_0.38.0_amd64.deb)
- arm64 42b92c3a4fc0f4f29b31eb7dcb12ccf66a43c838e6feecfaf58bdf901bbb2257 (Better.Terminal_0.38.0_arm64.deb)

Review (medium, quick): AC1 pins_current and AC2 redis_tools_listed (tests/test_static.sh) run in the gate; AC3 and AC4
ran in CI. The diff stays in the story (CHANGELOG, packages.txt, versions.env, two test files, the story); VERSION is
unchanged. No findings. Not covered: arm64 (CI builds amd64 only, as the story says).
