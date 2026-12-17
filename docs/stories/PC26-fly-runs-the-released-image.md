# PC26: Fly computers run the released image, and a hung Docker stops nothing

Status: **Approved** (2026-12-17, the owner: "yes please", to build PC26 as written).
Risk: **high** (it changes the image that runs on the owner's Fly.io account, on machines that cost money).
Verification: `bash tests/run.sh`.
After: PC4 (Fly driver, 0.1.11).

## Why
On 2026-12-17 the owner's first real `up demo --on fly` (personal org, region sin) failed twice in the same step.
- The error was "remote builder app unavailable": Fly's builder could not build `image/`. The network was fine (`fly ping`).
- Both half-made computers were removed with `rm`.
- Fly's builder app (`fly-builder-...`, with a 50 GB volume) was left in the org.

The image does not need building. Since PC21 the released image is public at
`ghcr.io/better-ade/computer:<version>`, with a `linux/amd64` build (0.1.11:
`sha256:2c09f939...bcca`). The release workflow never replaces a published version (`.ade/context/computer.md`).

During the same test, Docker Desktop on the Mac was hung. `docker info` never answered, so:
- `ade-computer list` waited forever, even though it only needed the computers on Fly;
- `up --on fly` waited the same way.

## The change
1. **Fly runs the released image.** With no `--image`, `up --on fly` runs `ghcr.io/better-ade/computer:<VERSION>`,
   the same version as the launcher. Nothing is built and no builder app is made.
   - `--build` keeps today's path (Fly's builder builds `image/`), for an unreleased image.
2. **Docker gets a time limit.** Every `docker info` the launcher runs goes through one helper.
   - A Docker that does not answer within `ADE_COMPUTER_DOCKER_WAIT` seconds (default 10) counts as not answering.
   - The helper stops the `docker` process it started.

`bin/ade-computer:251`
```
    fly_load; [ "$has_img" = 1 ] || img=""
```
```diff
-    fly_load; [ "$has_img" = 1 ] || img=""
+    fly_load; [ "$has_img" = 1 ] || img="$(fly_released_image)"   # ghcr.io/better-ade/computer:<VERSION>; --build: ""
```

`lib/ade-computer-fly.sh:31`
```
FLY_RE_IMAGE='^registry\.fly\.io/[a-z0-9][a-z0-9._/:@-]{0,237}$'
```
```diff
-FLY_RE_IMAGE='^registry\.fly\.io/[a-z0-9][a-z0-9._/:@-]{0,237}$'
+FLY_RE_IMAGE='^(registry\.fly\.io/[a-z0-9][a-z0-9._/:@-]{0,237}|ghcr\.io/better-ade/computer(:[0-9]+\.[0-9]+\.[0-9]+|@sha256:[0-9a-f]{64}))$'
```

`bin/ade-computer:83`, `bin/ade-computer:287` and `lib/ade-computer-fly.sh:288` (the three `docker info` calls)
```
  "$DOCKER" info > /dev/null 2>&1 || die 3 "Docker is not running; start Docker Desktop, or the docker service, then try again"
    { command -v "$DOCKER" > /dev/null 2>&1 && "$DOCKER" info > /dev/null 2>&1; } || { say "Docker is not running here: ...
  if command -v "$DOCKER" > /dev/null 2>&1 && "$DOCKER" info > /dev/null 2>&1; then
```
```diff
-  "$DOCKER" info > /dev/null 2>&1 || die 3 "Docker is not running; start Docker Desktop, or the docker service, then try again"
+  docker_answers || die 3 "$DOCKER_WHY"   # "not running" or "does not answer (waited 10 s): restart Docker Desktop ..."
-    { command -v "$DOCKER" > /dev/null 2>&1 && "$DOCKER" info > /dev/null 2>&1; } || { say "Docker is not running here: ...
+    docker_answers || { say "$DOCKER_WHY: only the computers on Fly.io are listed" >&2; ...
-  if command -v "$DOCKER" > /dev/null 2>&1 && "$DOCKER" info > /dev/null 2>&1; then
+  if docker_answers; then
```

## Decisions (coordinator defaults; the owner can change any of them)
- **The tag, as for local computers.** Local `up` already runs `ghcr.io/better-ade/computer:<VERSION>`.
  - Fly runs the same reference, and the release never replaces a version.
  - `--image ghcr.io/better-ade/computer@sha256:<digest>` pins a digest for whoever wants one.
- **`ADE_COMPUTER_IMAGE` stays local.** It names a local test image (such as `ade-computer:dev`) that Fly cannot pull,
  so Fly ignores it.
- **Only our own repository on ghcr.io.** `--image` takes `ghcr.io/better-ade/computer` (a version or a digest) or Fly's
  registry, as before. Anything else is refused.
- **10 seconds for Docker.** A healthy `docker info` answers in under a second. Docker Desktop that is still starting
  fails at once.

## Acceptance criteria (`tests/test_fly.sh` and `tests/test_launcher.sh`, with the fake `fly` and fake `docker`; no network)
| AC | Criterion | Test |
|---|---|---|
| 1 | `up --on fly` with no `--image` runs `machine run ... -- ghcr.io/better-ade/computer:<VERSION>`. It never runs `-- .` and never changes into `image/`, also with `ADE_COMPUTER_IMAGE` set. The price question names the image and says Fly downloads it, with no build | `fly_released_image` |
| 2 | With no `VERSION`, or one that is not x.y.z, `up --on fly` refuses before anything is made, naming `--build` and `--image` | `fly_released_image` |
| 3 | `up --on fly --build` builds from `image/` as today. `--build` with `--image`, and `--build` without `--on fly`, are refused | `fly_build_option` |
| 4 | `--image` on Fly takes `ghcr.io/better-ade/computer:x.y.z` and `ghcr.io/better-ade/computer@sha256:<64 hex>` besides `registry.fly.io/...`. `:latest`, any other ghcr.io path and any other registry are refused before `fly` is called | `fly_hostile` |
| 5 | With a fake `docker info` that hangs, `list` with Fly computers prints them and one line that Docker did not answer. It ends within the wait plus 3 seconds | `docker_hangs_list` |
| 6 | With a hung Docker, `up --on fly` goes on, as it does when Docker is not running | `docker_hangs_fly_up` |
| 7 | With a hung Docker, a local `up` and a local `list` exit 3 with one line that says to restart Docker, within the wait plus 3 seconds. No `docker` process they started is left | `docker_hangs_local` |
| 8 | `bin/` and `lib/` run `docker info` in one place only (the helper). `ADE_COMPUTER_DOCKER_WAIT` takes 1 to 120 and nothing else | `docker_info_one_place` (test_static.sh) |
| 9 | README and `.ade/context/computer.md` say that Fly runs the released image from ghcr.io, what `--build` is for, and what `ADE_COMPUTER_DOCKER_WAIT` does | `docs_fly_image` (test_static.sh) |

## Owner check (needs the owner's Fly.io account and costs a few cents; each run needs a yes)
1. `ade-computer up demo --on fly`: read the price, which names `ghcr.io/better-ade/computer:<version>`, and say yes.
2. Note how long the first start takes.
3. `ade-computer open demo`: see the desktop.
4. `ade-computer stop demo`, then `ade-computer rm demo`.
5. `fly apps list` shows no `ade-computer-demo-*` app and no new `fly-builder-*` app.

## Out of scope (later, each its own yes)
- Finishing a half-made computer in place (today `rm`, then `up` again).
- Remembering the org and region after the first `up`.
- Deleting the builder app the 2026-12-17 test left behind.
- The dated image size in `lib/fly-prices.txt` (0.1.10).
- The hosted service (SV epic, ade-computer#35).
