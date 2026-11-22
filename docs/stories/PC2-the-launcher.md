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

## Out of scope
`ade computer` in ade-cli (a later story there, calling this script). Cloud machines. Copying a Claude login into a
computer (the owner signs in inside it).

## Notes for the builder
- Bash 3.2 must run it (the host is often a Mac). Follow ade-cli's style: one file, `set -u`, no eval, every value quoted.
- Names, folders and image references are data: nothing from them may reach Docker as an option.
- Verification command (proposed; the owner approves it): `bash tests/run.sh`.
