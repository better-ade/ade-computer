# PC29: a Fly computer you can keep: upgrade it in place, back up its home, host it yourself

Status: draft for the owner. Planning approved 2026-12-26 (self-hosting, option A: harden the Fly driver). Built on branch pc29-fly-upgrade-backup; G1 passed, G2 not run.
Risk: **high** (hosting, sign-in, cost, and a failure can cost the person their home volume).
Verification: `bash tests/run.sh` (fake `fly`, no network, no account).
After: PC4 (Fly driver), PC26 (Fly runs the released image).
Sources: line numbers are `origin/main` 8b31fde.

## Gates (not covered by the planning approval)
| Gate | When | What it spends | Needs |
|---|---|---|---|
| **G1: live `up --on fly` check** | **first, as soon as spend is approved**, before building | cents, the owner's Fly.io account | the owner's specific yes |
| G2: live upgrade and backup check | after the build passes, before release notes claim it works | cents plus snapshot storage | a second yes |

G1 is README "Owner check" (`README.md:362-378`) run on the released 0.1.13. PC26 records it as not yet done, and the
PC4 note says nothing was tried against a Fly.io account. Building `upgrade` on a driver never run live is building on
an assumption.

## Why
`up` on a computer that exists only starts it; the image it was made with stays. The one way to a newer image today is
`rm`, which deletes the home volume.

`lib/ade-computer-fly.sh:277`
```bash
  [ -f "$(fly_rec "$n")" ] && { fly_up_again "$n" "$opts" "$yes"; return; }
```

## The change

### 1. `upgrade <name> [--image REF] [--yes]`: replace the Machine, keep the volume
Order: checks, question, account read again, `stop`, `machine destroy`, `machine run` with the same arguments as `up`
(`lib/ade-computer-fly.sh:346-351`) but the new image and `--volume=<recorded volume id>:/home/ade`, then
`fly_no_public` and `fly_wait_healthy`. The app, its secret and the volume are not touched.

The record gets two keys: `image` (also written by `up` from now on) and `upgrading` (the target image, set before
`machine destroy`, removed once healthy).

`lib/ade-computer-fly.sh:45-49`
```bash
fly_key_re() { case "$1" in
    app) echo "$FLY_RE_APP" ;; org) echo "$FLY_RE_ORG" ;; region) echo "$FLY_RE_REGION" ;; machine) echo "$FLY_RE_MACHINE" ;;
    volume) echo "$FLY_RE_VOLUME" ;; made) echo '^[a-z,]{0,40}$' ;; cpus) echo '^[0-9]{1,2}$' ;; memory) echo '^[0-9]{3,6}$' ;;
    kind) echo '^(shared|performance)$' ;; home) echo '^[0-9]{1,3}$' ;; driver) echo '^fly$' ;; account) echo "$FLY_RE_ACCOUNT" ;;
    *) return 1 ;; esac; }
```
```diff
     kind) echo '^(shared|performance)$' ;; home) echo '^[0-9]{1,3}$' ;; driver) echo '^fly$' ;; account) echo "$FLY_RE_ACCOUNT" ;;
+    image|upgrading) echo "$FLY_RE_IMAGE" ;;
     *) return 1 ;; esac; }
```

A failed upgrade leaves no Machine, which `up` today answers with advice that would delete the home:

`lib/ade-computer-fly.sh:369`
```bash
    half-made) die 1 "$n is half made on Fly.io; ade-computer rm $n removes what was made, then up it again" ;;
```
```diff
+  [ -z "$(fly_get "$n" upgrading)" ] || die 1 "an upgrade of $n did not finish; its home volume is kept: ade-computer upgrade $n finishes it"
   case "$s" in
```
The same rule applies to `stop` (`:426`), `list` (state `upgrading`), the interrupt handler (`:256-263`) and `fly_half`
(`:245-246`): none may suggest `rm` for a computer with `upgrading` set.

`bin/ade-computer:453-460`
```bash
case "${1:-}" in
  up) shift; cmd_up "$@" ;;
  ...
  rm) shift; cmd_rm "$@" ;;
  save) shift; cmd_save "$@" ;;
```
```diff
   up) shift; cmd_up "$@" ;;
+  upgrade) shift; cmd_upgrade "$@" ;;
+  backup) shift; cmd_backup "$@" ;;
```
For a computer on this machine both commands exit 2 and name `rm --keep-home` then `up`.

### 2. `backup <name> [--daily | --no-daily] [--yes]`: opt-in snapshots
No option: `fly volumes snapshots create <volume id>`. `--daily`: `fly volumes update <volume id>
--scheduled-snapshots=true`; `--no-daily`: `=false`. `up` keeps snapshots off:

`lib/ade-computer-fly.sh:337` (unchanged)
```bash
  out="$("$FLY_CMD" volumes create --app="$app" --region="$region" --size="$gb" --scheduled-snapshots=false --yes --json -- "$FLY_VOLUME" < /dev/null)" ||
```
It says before asking: a snapshot holds the whole home, sign-ins included; Fly keeps it 5 days by default; storage is
$0.08/GB/month, first 10 GB free (`docs/notes/PC4-fly-driver.md` row 8, read 2026-11-22). Add the price to
`lib/fly-prices.txt` and reword its line 33.

`lib/fly-prices.txt:33`
```
text a volume: $0.15/GB/month of its size, running, stopped or detached; scheduled snapshots are off
```
```diff
-text a volume: $0.15/GB/month of its size, running, stopped or detached; scheduled snapshots are off
+text a volume: $0.15/GB/month of its size, running, stopped or detached; snapshots are off unless you turn them on
+text a snapshot: $0.08/GB/month of what is stored, the first 10 GB free
```

`rm` says that snapshots already taken may stay restorable until their retention ends:

`lib/ade-computer-fly.sh:485`
```bash
  what="$what and the app $app."
```
```diff
-  what="$what and the app $app."
+  what="$what and the app $app. Snapshots taken of the volume may stay at Fly.io until their retention ends."
```

### 3. Self-host guide: `docs/self-host.md`, linked from the README
One page: which to pick (this machine with Docker; Fly.io; your own Ubuntu 24.04 server with `install.sh`,
`README.md` "Without Docker"), who can reach the desktop and the 8-character VNC limit, what it costs, `upgrade`,
`backup`, restoring by hand (`fly volumes create ade_home --snapshot-id <id> -s <GB>`, marked not tried until G2), and
deleting everything. It links to the README for steps that are already there.

`README.md:313`
```
10 GB volume `ade_home` at `/home/ade` (`--home-size`; Fly's scheduled snapshots off). Fly runs the released image of
```
```diff
-10 GB volume `ade_home` at `/home/ade` (`--home-size`; Fly's scheduled snapshots off). Fly runs the released image of
+10 GB volume `ade_home` at `/home/ade` (`--home-size`; snapshots off unless you turn them on with `backup`; see
+[Host it yourself](docs/self-host.md)). Fly runs the released image of
```
Also: `bin/ade-computer:35-37` (usage), `.ade/context/computer.md` (driver verbs and record keys), `CHANGELOG.md`.

## Decisions (coordinator defaults; the owner can change any of them)
1. **Replace the Machine, not `fly machine update --image`.** `up` stores the start script in the Machine's command
   (`:351`), and Fly keeps settings you do not pass (https://docs.fly.io/flyctl/machine-update), so an image-only update
   would keep the old script, health check and bridge. Replacing reuses the `up` path. Cost: a new Machine id, a window
   with no Machine (covered by AC 4), and settings changed by hand in Fly's dashboard are lost (the question says so).
2. No automatic snapshot inside `upgrade`; the question names `backup`. Unverified: how long a snapshot takes.
3. Restore stays by hand in this story.
4. A launcher older than this one refuses a record with the new keys (`:60-61`). Accepted; the CHANGELOG says so.
5. A home is not converted between versions. Going back to an older image may meet a newer home; the guide says so.
6. Computers made before this story have no `image` in their record; the rollback line then says it is not recorded.

## Acceptance criteria
`tests/test_fly.sh` unless noted. `tests/fake/fly` gains `volumes snapshots create`, `volumes update`, and records the
image and `--volume` of `machine run`.

| AC | Criterion | Test |
|---|---|---|
| 1 | `upgrade` destroys the Machine and runs a new one with the released image (or `--image`), the recorded volume id, sizes, secret and metadata; no `volumes create`/`destroy`, no `apps create`/`destroy`; the record holds the new ids and image | `fly_upgrade_keeps_home` |
| 2 | It names the old and new image, the downtime and the price, then asks; "no", or no terminal without `--yes` (exit 2), changes nothing at Fly | `fly_upgrade_asks` |
| 3 | Refused before any change: not a Fly computer, a half-made one, a Machine that does not name the computer, another account, an account that changed at the question, an image outside `FLY_RE_IMAGE` | `fly_upgrade_refuses` |
| 4 | If anything fails after `machine destroy`, the message says the volume is kept and names `upgrade`; `up`, `stop`, `list` never suggest `rm`; a second `upgrade` finishes it, also when Fly did make the Machine | `fly_upgrade_resume` |
| 5 | An unhealthy new Machine or one with a public address is stopped, and the message gives `upgrade <name> --image <old image>` | `fly_upgrade_rollback` |
| 6 | Ctrl-C, TERM or HUP during `upgrade` leaves no running Machine unnamed, and says the same as AC 4 | `fly_upgrade_interrupted` |
| 7 | `backup` snapshots the recorded volume only, after the ownership check and the question with its price and sign-ins line; a failure exits 1 and says no snapshot was made | `fly_backup` |
| 8 | `--daily` and `--no-daily` change only the schedule; `--daily` asks, `--no-daily` does not; `up` still passes `--scheduled-snapshots=false` | `fly_backup_daily` |
| 9 | `rm`'s question says snapshots may remain until retention ends | `fly_rm_names_snapshots` |
| 10 | `docs/self-host.md` exists, is linked from the README, covers the topics in section 3, and its snapshot price matches `lib/fly-prices.txt` | `docs_self_host` (`tests/test_static.sh`) |

If the story is too big for one build, split after AC 6: upgrade first, backup and guide second.

## G1 and G2: what to record
- G1: the README steps, plus `fly machine list --app=<app> --json` output (the real shape the parsing relies on:
  state, metadata, image).
- G2: make a computer, write a file in the home, `backup`, `upgrade --image` another release, see the file, roll back,
  restore the snapshot by hand, `rm`, check the dashboard is empty.

## Unverified until G1/G2
`fly machine run --volume=<id>` on an existing volume after a destroy (documented, not tried); that the volume's host
has room for the new Machine; snapshot consistency while the Machine runs (the Fly page does not say:
https://docs.fly.io/volumes/snapshots).

## Out of scope
A hosted service (ade-computer#35), `--build` on upgrade, automatic restore, finishing a half-made `up`, remembering
org and region, changing CPU, memory or volume size.

## G1 result (2026-12-26): PASS
`up g1check --on fly --yes` from `8b31fde`, region iad, image `ghcr.io/better-ade/computer:0.1.13`: up in 2m8s, no
address (`fly ips list` `[]`), `shell` `whoami` `ade`, the desktop reached through `open` (VNC password accepted),
`stop`, `rm`. Afterwards the app and volume were gone at Fly.

## G2 result (2026-12-26): PASS
On `6874ae7`: `up` (0.1.12), `backup`, `upgrade` to 0.1.13 and back to 0.1.12, restore by hand from a snapshot,
`backup --daily` and `--no-daily`, `rm`. The home was kept across both upgrades and the restore returned the files as
they were before the backup. The restore was followed with `upgrade <name>`, which also moved the image to 0.1.13; the
guide now says to pass `--image`. Afterwards the app and volumes were gone at Fly; snapshots age out with their
retention.
