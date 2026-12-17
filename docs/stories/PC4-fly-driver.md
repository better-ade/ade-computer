# PC4: computers on Fly.io

Status: Ready for development (2026-11-22). Risk: high (it spends the owner's money, uses the owner's Fly.io account,
and puts a computer on someone else's machines). Depends on PC1 (the image), PC2 (the launcher) and PC3.
Owner's intent (2026-11-22): "I'm thinking we use fly.io or orgo", then "fly driver please".
Verification command: `bash tests/run.sh`.

## Goal
`ade-computer up <name> --on fly` starts the same computer on a Fly.io Machine, from the same image, with its home on
a Fly volume. Every other command works for it: `list`, `open`, `shell`, `stop`, `rm`. Nothing about a local computer
changes. The desktop is reached only through a tunnel to the owner's own machine, never a public address.

The owner signs in to Fly.io themselves (`fly auth login`); the launcher never sees a token. Anything that costs
money says so and asks first.

## Decisions (coordinator defaults; the owner can change any of them)
- **Fly Machines first** (they run our image unchanged). Fly's Sprites are a later story: they do not start from a
  Docker image, so they would install with `image/install.sh --tools`.
- **No public address.** The Machine gets no public IP and no public service. `open` and `shell` go through Fly's own
  tunnel from the owner's machine (the builder confirms the exact command), bound to `127.0.0.1`.
- **One Fly app per computer**, named from the computer's name with a fixed prefix, in the organisation and region the
  owner names once (`ADE_COMPUTER_FLY_ORG`, `ADE_COMPUTER_FLY_REGION`); nothing is guessed.
- **The image** is built by Fly's builder from this repo's `image/` into the app's own `registry.fly.io/<app>`, or is
  one the owner put in Fly's registry (`--image`). The package `ghcr.io/better-ade/computer` has been public since PC21
  (it was private when this story was written); running a Machine straight from it is not part of this story.
- **Stopped when idle is the owner's call**: `stop` stops the Machine (the volume and its cost remain); `rm` deletes
  the Machine, the volume and the app after the usual question.

## Acceptance criteria (`tests/test_fly.sh`, with a fake `fly` on PATH that records its arguments and standard input; no network, no account)
| AC | Criterion | Test |
|---|---|---|
| 1 | Without `--on fly` nothing changes: every PC2 and PC3 test passes unchanged, and no `fly` command is ever run | `fly_off_by_default` |
| 2 | `up <name> --on fly` refuses, with one line each and before anything is created: `fly` not installed, not signed in, no organisation or region named, a name Fly would not accept | `fly_preflight` |
| 3 | Before anything that costs money is created, `up` prints what will be created (app, Machine size, volume size, region) and what Fly charges for it as Fly's own pricing page states it on the day the story is built (with the date and the page), and asks; without a terminal it refuses unless `--yes` | `fly_asks_before_spending` |
| 4 | The Machine is created with no public IP and no public service; a test fails if any command the launcher runs allocates an address or declares a public service | `fly_no_public_address` |
| 5 | The desktop password is made as for a local computer and reaches the Machine without ever being in an argument list, a file in the repo, or the launcher's output; if Fly's tooling can only take it on a command line, the story stops there and says so | `fly_password_not_in_argv` |
| 6 | `open <name>` starts the tunnel bound to `127.0.0.1` on a free local port and prints the local address; `shell <name>` gives a terminal as `ade`; both end the tunnel when they end | `fly_open_and_shell` |
| 7 | `list` shows Fly computers beside local ones, with where each runs, its state and its region, and never a password or a token | `fly_list` |
| 8 | `stop` stops the Machine and says the volume still costs money while it exists; `rm` asks first, names everything it will delete (Machine, volume, app) and deletes exactly those; a half-made computer (a failure in the middle of `up`) is listed and can be removed | `fly_stop_rm_and_leftovers` |
| 9 | Names, regions, sizes and organisation names are data: nothing from them reaches `fly` as an option; hostile values are refused before `fly` is called | `fly_hostile` |
| 10 | README and `.ade/context/computer.md` say what a driver must provide, what the Fly driver does and does not do (no `save` or `--from` on Fly unless built here), what it costs to leave things running, and how the owner removes everything by hand in Fly's dashboard if the launcher is lost | `fly_docs` |

## Owner check (needs the owner's Fly.io account and costs a little)
`fly auth login`; `ade-computer up demo --on fly`; read the price and say yes; `ade-computer open demo` and see the
desktop at a `127.0.0.1` address; `ade-computer stop demo`; `ade-computer rm demo`; confirm in Fly's dashboard that
nothing is left.

## Out of scope
Sprites. Orgo. Saved images on Fly. Starting or stopping on a schedule. `ade computer` in ade-cli.

## Fix round (2026-11-29, after the adversarial review of 2026-11-22; risk high, one round)
Each fix has a regression test in `tests/test_fly.sh` that fails on the reviewed driver (fdbfbf2).
| Finding | Fix | Test |
|---|---|---|
| B1 `rm` trusted the record's app name | the record's app must be `ade-computer-<this name>-<6 hex>` (and no key twice); before deleting, every Machine in the app must carry `ade_computer=<name>` in its metadata, or nothing is deleted | `fly_hostile` (tampered `app=` refused by `rm`/`stop`; a Machine naming another computer refused) |
| B2 a failed `up` left a billed Machine; a second `up` skipped the checks | every failure after the Machine exists (no-public-address, health, `machine run` non-zero with a Machine found, Ctrl-C/TERM/HUP) stops it, waits until stopped and says the volume still costs; `up` of a running or stopped computer runs the no-public-address check and the health wait again | `fly_stop_rm_and_leftovers`, `fly_no_public_address` (fake answers unhealthy, `machine run` fails after making one, `up` interrupted) |
| N1 who can reach the desktop | each app on its own private network (`apps create --network=<app>`); `up` and the README say: the organisation's members and tokens, through `fly proxy`/`fly ssh`, with the password (VNC checks 8 characters) | `fly_asks_before_spending`, `fly_no_public_address`, `fly_docs` |
| N2 `--image` from any registry | only `registry.fly.io/...` | `fly_hostile` |
| N3 `up` of a stopped computer billed without asking | shows the price and asks; without a terminal refuses unless `--yes` | `fly_stop_rm_and_leftovers` |
| N4 tunnel survived kill -9 | `fly proxy --watch-stdin` reading a pipe the launcher holds; the browser is started with that pipe closed | `fly_open_and_shell` |
| N5 forwarder | restarted in a loop, part of the health check, at most 32 connections | `fly_password_not_in_argv` (start/health scripts), `fly_open_and_shell` |
| N6 password grep was a text check | the contract's claim softened to what the test shows | `fly_password_not_in_argv` |
| N7 same name as a Docker computer | refused when Docker has a container of that name | `fly_preflight` |
| N8 one bad record broke `list` | the bad row is skipped with a message, the others listed, exit 1 | `fly_list` |
| N9 `machine stop` unchecked; app made after a timeout lost; Depot; `--` | stop is polled until stopped; the app is recorded before it is made and `rm` finds it with `apps list`; the README says the build may go to Depot; the `--` before the image is checked in the calls | `fly_no_public_address`, `fly_stop_rm_and_leftovers`, `fly_hostile` |
| (rebase) noVNC's Origin check from PC1's fix round would refuse the tunnel | the Machine sets `ADE_COMPUTER_ORIGINS` to `127.0.0.1`/`localhost` on ports 6180-6279 | `fly_password_not_in_argv` |

Left, and why:
- `up` of a running computer that fails its health check stops it: chosen so a broken Machine never keeps billing.
- Two hubs in one organisation using the same computer name make different apps (random suffix) but `apps list`
  fallback in `rm` matches only this record's app name; not otherwise guarded (needs an account to see if it matters).
- A Machine Fly makes after `machine run` already failed and was not yet listed is not stopped by `up`; `up` says
  `ade-computer stop <name>` stops it (since round 2, `stop` asks Fly) and `ade-computer rm <name>` deletes it.
- Needs the owner's account to confirm: `USER ade` honoured, file-secret mode, the JSON state field, `--` accepted,
  amd64 image under 8 GB, websockify not also on IPv6 (bridge bind), `--network` with `fly proxy` on a custom private
  network, Machine metadata appearing once per Machine in `fly machine list --json`.
- (review of 4754b45, finding 4) The Machine's metadata carries only the computer's name, so two hubs' computers of
  the same name in one organisation cannot be told apart by it; and `rm` compares counts of metadata matches with
  the listed ids, which is fragile. Follow-up: put a per-hub id in the metadata and match per Machine.
- (review of 4754b45, finding 6) The health wait is counted (120 tries), not timed: a slow `machine exec` makes it
  far longer than the 10 minutes it says. Follow-up: a deadline from the clock.

## Fix round 2 (2026-11-29, owner-approved the same day; after the adversarial review of 4754b45; risk high)
A second fix round, approved by the owner on 2026-11-29 for findings 1, 2, 3 and 5; 4 and 6 are left above. Each fix
has a regression test in `fly_stop_rm_and_leftovers`, shown failing on 4754b45 and passing after.
| Finding | Fix | Test (in `fly_stop_rm_and_leftovers`) |
|---|---|---|
| 1 (blocking) Two Ctrl-Cs left the Machine started, silently | the stop runs in a process group of its own (`set -m`, a background job the launcher waits for), so a terminal's Ctrl-C cannot kill it; while it runs INT/TERM/HUP have a handler (not "ignore") that says the Machine may be running until the stop ends | INT to the launcher's process group during the health wait and again during a slowed `machine stop`: the Machine is stopped |
| 2 (blocking) One failed `machine list` after a good `machine run` made `up` say the Machine was not made | the listing is asked up to 5 times; if it still fails, `up` says a Machine may be running and billed, and how to stop it; for a record with no Machine, the state shown, `stop` and `up` ask Fly (`machine list --app`), and a Machine Fly lists is recorded and stopped | the fake's `machine list` fails once (up records the Machine), then on every try (up says so; `list` shows it started; `stop` stops it) |
| 3 `rm` failed open when it could not list the Machines | a failed `machine list` is not an empty one: `rm` deletes nothing ("nothing deleted"), unless the organisation's app list lacks the app (an app whose create failed) | `rc.machine-list=1`: `rm --yes` deletes nothing |
| 5 a record that could not be written after `machine run` left the Machine running | that failure stops the Machine (by its id) like any other | the record folder made read-only right after `machine run`: the Machine is stopped |

## Fix round 3 (2026-11-29, owner-approved the same day; after the adversarial review of ddf4d0c; risk high)
A third, small fix round, approved by the owner on 2026-11-29 for N1, N2 and N3. Each fix has a regression test in
`fly_stop_rm_and_leftovers`, shown failing on ddf4d0c and passing after.
| Finding | Fix | Test (in `fly_stop_rm_and_leftovers`) |
|---|---|---|
| N1 `rm` could still delete with no ownership check when `machine list` failed and the app list lacked the app | when the listing fails, `rm` deletes nothing at Fly, ever (no Machine, volume or app, and no fallback to the record's ids); it only forgets the local record when `fly status --app` fails with "Could not find App", and otherwise says "nothing deleted" | `rc.machine-list=1` and Machines naming someone else: `rm --yes` deletes nothing and keeps the record; an app never made is still forgotten (through `fly status`) |
| N2 the wait for a background stop could hang (a `fly` stopped on the terminal) | the wait is bounded by `$SECONDS` (300 s; `ADE_COMPUTER_TEST_STOP_LIMIT`, honoured only under `ADE_COMPUTER_TEST=1`); after it the job is ended and `up` says the Machine may still be running and billed, with the `fly machine stop` command, and exits 1 | a stop slowed to 30 s with a 2 s limit: `up` exits 1 within 15 s and says how to stop the Machine |
| N3 `stop`/`up` adopted any Machine in the app | a Machine is adopted only if every Machine Fly lists names this computer in its metadata (`ade_computer=<name>`), the check `rm` uses (`fly_owned`); otherwise nothing is adopted and `stop` says so | a Machine with `ade_computer=someone-else`: not adopted, and `stop` does not stop it |

## Rebase (2026-12-17)
Onto main a07354b (0.1.10): two conflicts, both in the first build commit: `CHANGELOG.md` (PC4's entry kept as `## Unreleased` above main's 0.1.1 to 0.1.10, which are unchanged) and the README's status line (main's kept, version `0.1.10` and the public clone, with "and computers on Fly.io (PC4)" added; the old "the repo is private" dropped); everything else, fix rounds 1 to 3 included, applied without conflict, and `lib/`, `tests/test_fly.sh`, `tests/fake/fly` and the design note are byte for byte as in b7b75da; main's `up` has no public-link option (PC11 is not on main), so the Fly driver had nothing to refuse.

## Fix round 4 (2026-12-17, owner-approved the same day; risk high)
A fourth fix round, approved by the owner on 2026-12-17, on the rebased branch (0bee78e). Each new test was shown
failing on 0bee78e and passing after; the design points are in the note's "Fix round 4".
| Finding | Fix | Test |
|---|---|---|
| 1 (money) `rm` could not finish after a partial failure: a second `rm` asked Fly again for the Machine it had deleted, failed, and kept the volume (billed) and the app; the same after a Machine was deleted in Fly's dashboard | a Machine or volume Fly says it does not have counts as deleted (flyctl's words for the Machines API's 404: `machine not found`, `has already been destroyed`, `volume not found`); each one deleted leaves the record (its id and its `made` mark); any other failure still stops `rm`, now with fly's words; a failed listing still deletes nothing, and the metadata check stays. The fake `fly` answers an id it does not have with flyctl's words | `fly_rm_resumes` (test_fly.sh) |
| 2 the image's size, and so the stopped Machine's cost, was a guess ("about 6 GB", "5.6 GB arm64") | measured on 2026-12-17 from the public registry, no Docker run: `ghcr.io/better-ade/computer:0.1.10` on amd64 is 1.92 GB compressed and about 5.3 GB unpacked (its layers streamed through `gunzip` and counted). Fly's 8 GB limit is called a rootfs limit (unpacked); the image is under it either way. `lib/fly-prices.txt`, the README and the note now say about 5.3 GB, about $0.80/month stopped (the README's stopped total about $2.30/month) | `fly_docs` (unchanged: the text only) |
| 3 two `up`s of one name at the same time could both go on and make two apps | after the checks and before the question `up` takes the name by making the computer's folder (`mkdir`, never `-p`); a second `up` is refused there (exit 2, nothing made, no plan shown); a run that ends before its record is written (a no, no terminal, Ctrl-C or TERM, a failure) gives the name back (an `EXIT` trap; `fly_guard`'s INT/TERM/HUP traps are set later and are separate), removing the password only if that run made it | `fly_up_twice` (test_fly.sh) |
| 4 a computer on Fly had no time zone (the Docker path passes it, CT1) | `machine run` gets `--env=TZ=<zone>` from the launcher's `time_zone`; nothing when no zone is known | `fly_time_zone` (test_fly.sh) |
| 5 Python's caches in `image/` went to the builder | `image/.dockerignore` leaves out `__pycache__/` and `*.pyc`, nothing else (flyctl reads `.dockerignore` in the folder it builds, as docker does) | `static_dockerignore` (test_static.sh) |
| 6 the story and the note called the ghcr.io package private | it has been public since PC21: the story's decision and the note say so, and that running a Machine from it is not this story | none (text only) |

The contract (`.ade/context/computer.md`, the Fly section) says what 1, 3 and 4 change, and the CHANGELOG's PC4 entry
names them.

Left, and why:
- A run killed with SIGKILL (or a power cut) between taking the name and writing its record leaves an empty folder
  `~/.config/ade/computers/<name>`; `up` of that name is then refused until it is removed. No trap runs on SIGKILL.

## Fix round 5 (2026-12-17, owner-approved the same day; risk high)
A fifth fix round, approved by the owner on 2026-12-17 (the account check and two tests, nothing more), on 2316acc.
Each new test was shown failing on 2316acc (the race test: under `mkdir -p` in place of `mkdir`) and passing after;
the design points are in the note's "Fix round 5".
| Finding | Fix | Test |
|---|---|---|
| (money) when fly could not list an app's Machines and `fly status` said "Could not find App", `rm` forgot the record and said nothing was made: signed in to another Fly account, which cannot see the app, it forgot an app still billing in the first | `fly_ready` keeps what `fly auth whoami` prints (the account's email address; nothing printed now counts as not signed in, exit 3); `up` records it as the new record key `account` (pattern `FLY_RE_ACCOUNT`, an email address), and stops (exit 3) before taking the name or making anything when whoami prints anything else; in that branch `rm` forgets the record only when its `account` is the one signed in, saying "the Fly account X has no app Y (its create failed, or it was deleted by hand); the local record of N is removed". Another account, or a record with no `account`: exit 1, nothing deleted, the record kept, both accounts named, and "sign in to X, then run rm again". No other command changes | `fly_rm_other_account` (test_fly.sh): up as A, rm as B (with `--yes` and with no terminal), rm of a record with no account, then rm as A deletes everything; rm of an app whose create failed; seven whoami outputs the pattern refuses and an empty one, each stopping `up` with nothing made |
| (test gap) no test started two `up`s of one name at the same moment: `fly_up_twice` stays green when `mkdir` becomes `mkdir -p` | none (round 4's `mkdir` is right) | `fly_up_race` (test_fly.sh): two `up --yes` with no terminal, held at `fly auth whoami` until both arrive (the fake writes a file per run; no fixed sleep); one makes the app (exit 0), the other is refused (exit 2, "another up of it is running", no plan shown), one `apps create` and one `machine run`. Red under `mkdir -p` |

The fake `fly` keeps an account per app (the one signed in when it was made, `$FAKE_FLY_DIR/account`) and answers
"Could not find App" to any other account; `auth whoami` prints the account alone (its token canary moved to
standard error). The contract (`.ade/context/computer.md`, the Fly section: ready, the record, rm) and the CHANGELOG's
PC4 entry say what changed.

Left, and why:
- (round 4) A run killed with SIGKILL (or a power cut) between taking the name and writing its record leaves an empty
  folder `~/.config/ade/computers/<name>`, and the refusal that follows ("already a computer on this machine, or
  another up of it is running") does not name that folder. No trap runs on SIGKILL.
- (round 4) Fly's words for a volume it does not have (`volume not found`) are read in flyctl's source, not seen
  from an account; the owner check settles them.
- (found writing `fly_up_race`) In a home with no `~/.config` yet, two first-ever `up`s at once race in the launcher's
  `safe_dir` (`bin/ade-computer`, shared with the Docker driver): the second exits 1 ("cannot make ~/.config"), with
  nothing made, instead of 2. Not this story's code; the test makes the folders first.
