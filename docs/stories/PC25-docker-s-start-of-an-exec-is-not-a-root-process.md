# PC25: docker's start of an exec is not counted as a root process

Status: **approved** (the owner, 2026-12-16: "yes please" to writing and building this fix).
Risk: **medium** (tests only, but it narrows the check that no process in the computer runs as root).
Verification: `bash tests/run.sh`. CI's `pull_request` run builds the image (`ADE_COMPUTER_IMAGE_TESTS=1`, amd64).
After: 0.1.10 (#31, 344e9ec).

## Why
The 0.1.10 release run (49705559944) failed once on amd64 in `image_user_and_home`: "processes not of ade: 0
runc:[2:INIT]". A re-run passed. `runc:[2:INIT]` is docker's own start of a `docker exec`: it is root for a moment,
then becomes the program the exec runs. The image's health check runs one every 10 seconds, so the check can see one.

## The change
`tests/test_image.sh:297-299`
```
  bad="$(docker exec "$d" ps -eo uid=,comm= | awk '$1 != 1000')"; [ -z "$bad" ] || fail "processes not of ade: $bad"
  bad="$(docker top "$d" -eo pid,uid 2>&1)" || fail "docker top failed: $bad"
  [ "$(printf '%s\n' "$bad" | awk 'NR > 1 && $2 != 1000' | wc -l | tr -d ' ')" = 0 ] || fail "docker top shows a process that is not uid 1000: $bad"
```
Both checks (inside the computer with `ps`, and from the host with `docker top`) now pass their lines through
`tests/not_ade.awk`, which prints the lines whose uid is not 1000, except a `runc:[...]` program. `docker top` adds the
program's name (`-eo pid,uid,comm`) and keeps the PID column it requires.

Checked on the 0.1.9 image: both commands print nothing for a computer that runs only ade's processes, and both still
print a `sleep` started as root with `docker exec -u 0`.

## Acceptance criteria
1. The filter leaves out `runc:[...]` lines and keeps every other line not of uid 1000 (`not_ade_filter`, test_static.sh).
2. Both of `image_user_and_home`'s process checks use the filter (`not_ade_filter`).
