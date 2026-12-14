# CT1: the computer keeps a hub's schedule and Telegram running

Status: **Approved** (owner, 2026-12-13: "yes please", for story CT1 in ade-brain; this is its ade-computer half). Risk:
**high** (it starts unattended jobs and a kept-running session that answers a chat). Review: thorough plus one
adversarial pass. Verification: `bash tests/run.sh`; CI's run builds the image (`ADE_COMPUTER_IMAGE_TESTS=1`).

## Today
The image runs `tini`, with no systemd and no cron. `bin/schedule install` in a hub inside a computer fails, the Telegram
chat lives only as long as the terminal that started it, and nothing syncs. ade-brain's half gives the hub
`bin/schedule run`, a foreground runner, and records its jobs in `~/.agent-hub/<hub>/schedule/run`. Nothing starts it yet.

## Design
- `image/schedules.sh` (`ade-computer-schedules`) looks for recorded hubs and keeps one runner for each.
- `image/start.sh` keeps it beside the desktop, not as one of the desktop's parts, and waits for it at a stop.
- The launcher passes `TZ`, as the briefing's hour is local time and a container is on UTC.

## Acceptance criteria
1. One runner for each recorded hub, in the hub's folder, its lines in the hub's own log; none for a hub with no record
   (`schedules_one_each`, `image_schedules`).
2. A hub installed after the boot is started (`schedules_later_install`).
3. A runner that ends is tried again after a wait; a moved hub, or a record with no usable folder, starts nothing and does
   not disturb another hub (`schedules_again_after_wait`).
4. A stop sends TERM and ends only after the runners have, within the launcher's 20 seconds (`schedules_stop`,
   `image_schedules`).
5. Never as root (`schedules_never_root`).
6. The end of the schedules does not take the desktop down; they are started again (`schedules_wired`, `image_schedules`).
7. A new computer has the host's time zone; a value that is no zone name is never passed (`up_time_zone`).

## Not in this story
The jobs and their times (ade-brain), a briefing missed while the computer was off, and the pins of ade and the ADE
terminal (the release's own change).
