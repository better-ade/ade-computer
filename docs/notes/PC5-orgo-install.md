# PC5 design note: installing onto an Orgo computer

Story: `docs/stories/PC5-orgo-install.md` (it quotes the pages of Orgo's documentation this rests on). Contract:
`.ade/context/computer.md`, "Installing onto an Orgo computer (PC5)".

## Why Orgo's CLI and not SSH or the API
- The API needs the key in a header: `ade-computer` would have to read it. Refused.
- Plain SSH needs a host and a port that only the dashboard or the API (with a key) gives. It is the `--by-hand` route.
- The CLI keeps its own credential after `orgo login` and runs a command with `orgo computers bash`. The launcher
  starts it without `ORGO_API_KEY` and `ORGO_API_BASE_URL`, so it can only use that saved login, against Orgo's host.

## What the CLI route costs, and how each is met
- **Five minutes per command.** The install is started detached (`nohup setsid bash run.sh`), `run.sh` writes its
  process id and install.sh's exit status into the folder, and short commands read the log (500 lines at a time) and
  the status until it ends or the wait (an hour) runs out. A run given up is stopped (its process group) and removed.
- **The CLI's exit status is the command's, or its own failure (1 to 5).** Each script ends by printing this run's
  random mark and its status; without that line the command did not finish. The CLI's status only picks the wording.
- **No file copy onto one computer** (`orgo files upload` goes to every running computer of the workspace and to
  Orgo's storage). Each file is base64 inside a quoted here-document of a command, written with `base64 -d`.
- **What arrives may not be what was sent.** `sha256sum` runs there, the comparison runs here, before the start.

## What is data
The computer's id or name: checked against a pattern, then one argument of `orgo`; in no script. The scripts: fixed
text, plus hex made here (the mark, the folder's token), base64, and file names from a fixed list. What comes back:
only lines that start with the mark are read, each value checked against a pattern before it is used or printed.

## From the PC4 review
A failure after the folder exists removes it, or says it may still be there and the command to remove it. A second
run does everything the first does. A bad record in `list` is named and skipped, the rest are shown, exit 1. The
record cannot name anything to act on: this story has no `rm`, `stop` or `open` for an Orgo computer.

## Not tried
Nothing here ran against Orgo. The story lists what its documentation leaves open; the first real run should be on a
throwaway computer.
