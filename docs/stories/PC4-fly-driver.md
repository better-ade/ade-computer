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
- **The image** is pushed to Fly's registry for that app from the local build or pulled from the private package; the
  builder confirms which works without making anything public.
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
