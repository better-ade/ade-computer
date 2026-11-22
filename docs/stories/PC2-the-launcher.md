# PC2: the launcher, `ade-computer up <name>`

Status: Ready for development (2026-11-22). Risk: high (it decides what a computer can reach on the owner's machine).
Depends on PC1. Owner's intent (2026-11-22): "use compute to run different projects" and "spawn computers".

## Goal
One script, `bin/ade-computer`, starts and manages computers made from the PC1 image. Each computer is a container
with its own name, home and desktop address. Several run at once, one per project if the owner likes. A computer gets
nothing from the host unless the owner names it.

## Commands
- `up <name> [--project <dir>] [--cpus N] [--memory SIZE] [--image REF]`: start (or restart) a computer and print the
  address of its desktop.
- `list`: every computer, running or stopped, with its project, address and age.
- `open <name>`: print the desktop address and the place the password is kept; with a desktop on the host, open it.
- `shell <name>`: a terminal in the computer as `ade`.
- `stop <name>`, `rm <name> [--keep-home]`.

## Acceptance criteria (`tests/test_launcher.sh` with a fake `docker` on PATH; no Docker needed)
| AC | Criterion | Test |
|---|---|---|
| 1 | `up` runs the container as `ade-computer-<name>` with the home volume `ade-computer-<name>-home`; a name is `[a-z0-9][a-z0-9-]{0,30}` and anything else is refused before Docker is called | `up_names` |
| 2 | The desktop port is published on `127.0.0.1` only, on a free port chosen per computer; never `0.0.0.0`, never the host network | `up_localhost_only` |
| 3 | `up` never passes `--privileged`, the Docker socket, `--pid=host`, `--cap-add`, or a host folder; with `--project <dir>` it shares exactly that folder at `/home/ade/Project/<its name>`, and refuses `/`, the home folder, a parent of the home folder and a folder that does not exist | `up_shares_nothing_unasked` |
| 4 | Each computer gets its own random desktop password, written to `~/.config/ade/computers/<name>/password` (folder 0700, file 0600) and handed to the container as a file, never on the command line or in the environment that `docker inspect` shows | `up_password_file` |
| 5 | `up` on a running computer changes nothing and prints its address; on a stopped one it starts it with the same home | `up_twice` |
| 6 | `list` shows every computer with its state, project and address, and never a password | `list_no_secret` |
| 7 | `rm` asks first and says the home volume and everything in it will be deleted; `--keep-home` keeps the volume; without a terminal it refuses unless `--yes` is given | `rm_asks` |
| 8 | Default limits are set (`--cpus 2`, `--memory 4g`) and the flags change them; a missing Docker, or a Docker that is not running, gives one clear line | `up_limits_and_no_docker` |
| 9 | With real Docker (`ADE_COMPUTER_IMAGE_TESTS=1`): two computers run side by side, each desktop answers on its own localhost port and wants its own password, and `rm` leaves nothing behind | `two_computers_real` |

## Changes found while building (2026-11-22)
- AC4, a Linux host whose user is not uid 1000 (a CI runner is 1001): the container's `ade` (uid 1000) cannot read a
  0600 file owned by another uid. There the file is 0640 and the container gets `--group-add <the user's gid>`; the
  folder stays 0700, so no other user of the machine can reach the file. On macOS (Docker Desktop) and on a Linux host
  whose user is uid 1000 the file is 0600, as written. `up_password_file` checks whichever applies.
- `open`, `shell` and `stop` have no criterion of their own; `list_no_secret` covers `open`, `up_twice` covers `stop` and
  `shell`.
- The owner's two additions of 2026-11-22 ("ade-computer can be used per project or per task." and "option to save
  images.") would take this story past ten criteria, so they are story PC3 (`PC3-task-computers-and-saved-images.md`).
  Per project stays the default shape here.

## Fix round (2026-11-22, the adversarial review)
- AC3: `--project` is checked by identity (`-ef`), not by text, so `/USERS/<name>` no longer passes on macOS; it also
  refuses a folder that is or holds the launcher's store, `~/.ssh`, `~/.docker`, `~/.config`, `~/.gnupg`, `~/.aws`,
  `~/.claude*`, the Docker socket's folder or a system folder, for `$HOME` and the account's recorded home, and a path
  with a control character. The run's arguments are asserted as an exact list.
- AC2: each computer has its own network, `ade-computer-<name>-net`, so computers cannot reach each other. A computer
  can still reach the internet and, on Docker Desktop, services on the host that listen on localhost, including other
  computers' desktop ports: README and contract say so in "What a computer can reach". Closing that route is not built.
- AC4: the password is made from bounded reads (a parent that ignores SIGPIPE made it hang); each folder level the
  launcher uses is checked for a link or a file before anything is made.
- AC5, AC7: `stop`, `rm` and `shell` act only on a computer this launcher made (its folder here, its container's name
  label); a stopped computer given options says it keeps the ones it was made with; a failed `docker run` leaves no
  container or network; `rm`'s question can be answered only at the terminal (no environment override; tested through
  a real pseudo-terminal, and the suite runs the launcher with no controlling terminal, so it behaves the same at a
  terminal and in CI). Labels and paths are printed without control characters.

## Out of scope
`ade computer` in ade-cli (a later story there, calling this script). Cloud machines. Copying a Claude login into a
computer (the owner signs in inside it).

## Notes for the builder
- Bash 3.2 must run it (the host is often a Mac). Follow ade-cli's style: one file, `set -u`, no eval, every value quoted.
- Names, folders and image references are data: nothing from them may reach Docker as an option.
- Verification command (proposed; the owner approves it): `bash tests/run.sh`.
