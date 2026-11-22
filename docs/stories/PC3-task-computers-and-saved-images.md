# PC3: task computers and saved images

Status: Ready for development (2026-11-22). Risk: high (it decides what is kept on the owner's machine, and a saved image
must never hold a password or a login). Depends on PC2. Split from PC2, which would have passed ten criteria.

Owner's intent (2026-11-22), in their words: "ade-computer can be used per project or per task." and "option to save
images."

## Goal
A computer can be one per project (the default shape, PC2: long-lived, named by the owner, its home kept until `rm`) or
one per task: labelled with its ticket and, if the owner asks, thrown away with its home when it stops. A computer's
installed state can be saved as a local image and new computers started from it, without the home, the password or the
login ever going into the image.

## Commands (added to `bin/ade-computer`)
- `up <name> --task <ref>`: label the computer with a task (a ticket reference); `list` shows it next to the project.
- `up <name> --ephemeral`: a computer for one task. Its home is a fresh volume, removed together with the container by
  `stop` (and by `rm`), with no question, because the owner asked for a throwaway; `up` says so in one line.
- `save <name> [<tag>]`: the computer's installed state as the local image `ade-computer-saved:<tag>` (default tag:
  its name), with `docker commit` (which pauses it, so the copy is consistent).
- `up <new> --from <tag>`: a new computer from a saved image. `images`: the saved images, with size and age.
  `rmi <tag>`: remove one (asks first; `--yes` without a terminal).

## Acceptance criteria (`tests/test_launcher.sh`, the fake `docker`; the last one with real Docker)
| AC | Criterion | Test |
|---|---|---|
| 1 | `up --task <ref>` labels the computer `ade-computer.task=<ref>`; a ref is `[A-Za-z0-9][A-Za-z0-9._#-]{0,63}` and anything else is refused before Docker is called; `list` shows the task and the project | `up_task` |
| 2 | `up --ephemeral` needs a home volume that does not exist yet, labels the computer ephemeral, and says in one line that `stop` or `rm` deletes it with its home without asking; `stop` and `rm` then remove the container, the volume and the password folder with no question; without `--ephemeral` nothing changes (the home is kept until `rm`) | `up_ephemeral` |
| 3 | `save <name> [<tag>]` runs `docker commit` (pausing the computer) to `ade-computer-saved:<tag>`, the tag defaulting to the name; a tag is `[a-z0-9][a-z0-9._-]{0,63}`, anything else refused before Docker; it prints one line saying the home (the Claude login, keys, project files) is not in the saved image | `save_commits` |
| 4 | `save` refuses when the desktop password could be inside the image: the computer was not started by the launcher with the password mounted as a file at `/run/ade-computer/password` inside a tmpfs at `/run/ade-computer` (so not even the file's empty mountpoint lands in its layer), its environment holds `ADE_COMPUTER_PASSWORD`, or `docker diff` shows anything under `/run/ade-computer` or a `vncpw` file in its own layer | `save_refuses_password` |
| 5 | `up <new> --from <tag>` starts a new computer from `ade-computer-saved:<tag>` (refused when that image does not exist, and together with `--image`), with its own home, password and port | `up_from_saved` |
| 6 | `images` lists the saved images with their size and age, and never anything else of Docker's | `images_list` |
| 7 | `rmi <tag>` asks first; without a terminal it refuses unless `--yes` is given; it removes only `ade-computer-saved:<tag>` | `rmi_asks` |
| 8 | Saved images stay on this machine: the launcher never runs `docker push`, `docker login` or a `docker tag` to a registry | `saved_stays_local` |
| 9 | With real Docker (`ADE_COMPUTER_IMAGE_TESTS=1`): a marker file installed outside the home survives `save` and `up --from`; a file written in the home is not in the saved image, whose `/home/ade` holds what the base image's does and nothing more, and which has no password file | `save_real` |

## Found while building (2026-11-22)
- A bind-mounted file's target is created as an empty mountpoint in the container's own layer, and `docker commit`
  keeps it (a 0-byte `/run/ade-computer/password`; no password, but a password file in the image). So from PC3 on the
  launcher mounts a tmpfs at `/run/ade-computer` and binds the password inside it; the saved image then has only the
  empty folder. Computers made by PC2's launcher lack the tmpfs: `save` refuses them and says to `rm --keep-home` and
  `up` again (their home is kept).

## Fix round (2026-11-22, the adversarial review)
- AC2: the ephemeral mark is the file `~/.config/ade/computers/<name>/ephemeral`, beside the password, never a
  container label (a label can come from an image; the mark on this machine cannot); an ephemeral computer runs with
  `--restart no`; `rm <ephemeral> --keep-home` is refused, exit 2 (`up_ephemeral`).
- `stop`, `rm`, `save` and `shell` act only on a computer this launcher made: the container's `ade-computer.name`
  label is that name and its folder is on this machine; anything else is exit 4 and Docker is not told to act
  (`owned_only`).
- AC7: the test-terminal override (`ADE_COMPUTER_TEST_TTY`) is gone, as in PC2: `rm`'s and `rmi`'s question is answered
  only at the terminal; the tests type at a real pseudo-terminal (`rmi_asks`).
- `ADE_COMPUTER_SAVED_REPO` accepts only a name matching `^ade-computer-[a-z0-9-]*saved$`, so `rmi` and `save` can
  never name an image of anyone else's (`saved_repo_names`).
- AC5: `up --from` runs with `--pull never`: a saved image is never fetched from a registry (`up_from_saved`).
- README, "Saved images": the launcher's password hand-off is never in a saved image; an image saved from a computer
  an agent used is only as trusted as that agent (`saved_readme`).

## Out of scope
Pushing saved images anywhere. Cloud computers (later: a second driver behind the same `drv_*` functions; see
`.ade/context/computer.md`). `ade computer` in ade-cli.

## Notes for the builder
- Bash 3.2, one file, `set -u`, no eval; names, tags, refs and folders are data and never reach Docker as an option.
- Verification command: `bash tests/run.sh`.
