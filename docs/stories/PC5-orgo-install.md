# PC5: install ADE onto an Orgo computer, `ade-computer install --on orgo <computer>`

Status: Ready for development (2026-11-23). Risk: high (it runs commands as root on a machine outside this one, through
another company's sign-in, and sends files of a private repo there). Depends on PC1 (`image/install.sh`) and PC2.

Owner's intent (2026-11-23), in their words: "can we add a fly.io or orgo support - basically directly run a command to
install ade on an orgo".

## Goal
Orgo (orgo.ai) rents cloud Ubuntu desktops. It does not run Docker images, so the image of PC1 is no use there; the
installer inside it is. One command installs ADE onto an Orgo computer the person already made: it copies the install
files of this checkout there, checks them, runs `install.sh --tools` and says where the desktop is. It never creates,
resizes, starts, stops or deletes an Orgo computer.

## What Orgo's documentation says (read 2026-11-23; nothing here was tried against an Orgo account)
- **There is an official CLI**, `orgo` (`curl -fsSL https://orgo.ai/install.sh | bash` or `npm install -g orgo`).
  `orgo login` "Opens your browser, completes a device-code flow, and saves a credential under
  `~/.orgo/credentials.json` (mode `0600`)." `ORGO_API_KEY` in the environment makes the CLI "Use this key directly
  (skips `~/.orgo/credentials.json`)". (docs.orgo.ai/guides/cli)
- **Running a command:** `orgo computers bash agent-1 -c "ls -la"   # shell command (or pipe via stdin)`
  (docs.orgo.ai/guides/cli, "Run commands on a computer"). It calls `POST /computers/{id}/bash`, which answers with
  `output` ("Combined stdout and stderr") and `exit_code` ("The command's exit status, or `-1` when it was killed by a
  signal. A command killed by `timeout` returns `-1`."). "`timeout` ... clamped to 1-300 ... Omitting it entirely
  allows the command 200 seconds ... This is synchronous execution; it does not return a background job ID."
  Commands run "with `HOME=/root`, `DISPLAY=:99`, and `PATH=/usr/local/bin:/usr/bin:/bin`".
  (docs.orgo.ai/api-reference/computers/bash)
- **Five minutes at most per command**, and the install takes longer. Orgo's own migration guide starts a long job
  from the bash endpoint and leaves it running (`tmux new-session -d -s openclaw-gateway "openclaw gateway run"`,
  docs.orgo.ai/guides/migrate), so the install is started detached and asked about with short commands.
- **Copying a file:** `orgo files upload` ("upload caps at 10 MB") goes to the workspace's file storage and "pushes it
  to the computers that are running at that moment" (docs.orgo.ai/api-reference/files/upload): every running computer
  of the workspace would get the private install files, and a copy would stay in Orgo's storage. Not used. The files
  are small (the largest is 18 KB), so each travels inside a `bash` command on stdin, as base64.
- **Plain SSH** exists too: the person pastes a public key in the computer's SSH tab and gets `ssh -p <port>
  root@<host>`; "You log in as `root`, with your key." (docs.orgo.ai/guides/ssh). The host and port are shown in the
  dashboard or read from the API with a key, so it is the by-hand route here, not the automatic one.
- **The user is root** (the two quotes above). `sudo` is not needed; where the user is not root, `sudo -n` is used.
- **Ubuntu version and architecture: not stated.** The docs say only "Orgo launches a Linux Ubuntu computer"
  (docs.orgo.ai/quickstart). So the command asks the computer and stops, before copying anything, unless it is
  Ubuntu 24.04 on amd64 or arm64 (what `install.sh` supports).
- **A computer's page** is `https://www.orgo.ai/computers/{id}`, the id a UUID ("In the dashboard, it is the last
  segment of the computer page's URL", docs.orgo.ai/guides/gemini-computer-use; "Workspaces, computers, files, and
  threads are identified by UUIDs", docs.orgo.ai/api-reference/introduction). A name is "80 characters at most. Must
  be unique within the workspace." (docs.orgo.ai/api-reference/computers/create).
- **Billing:** "A new computer is online in seconds and runs until you stop it." (docs.orgo.ai/llms.txt)
- Read from the CLI's published source (npm `orgo` 2.5.0, MIT), not from a docs page: `computers bash` takes
  `--timeout <seconds>` and exits with the command's `exit_code`; the CLI's own failures exit 1 (refused), 2 (usage),
  3 (not signed in), 4 (payment), 5 (unavailable). Those overlap with a command's own status, so the launcher does not
  trust the CLI's exit status alone: every command it sends ends by printing a line with a random mark of this run and
  its status. No such line means the command did not finish.

## The key
`ade-computer` never reads, prints, stores or logs an Orgo key, and never puts one on a command line. Sign-in is
`orgo login`, the CLI's own; the credential stays in the file the CLI keeps. The launcher starts `orgo` with
`ORGO_API_KEY` and `ORGO_API_BASE_URL` removed from the environment, so a key that happens to be in the person's shell
is not passed on and the saved login cannot be sent to another host. A person who signs in only with `ORGO_API_KEY`
gets "not signed in: run `orgo login`".

## Commands
- `install --on orgo <computer>`: `<computer>` is the computer's id (a UUID, lower case) or its name (1 to 80 of
  letters, digits, `.`, `_` and `-`, starting with a letter or digit; a name with anything else: use its id).
- `install --on orgo <computer> --by-hand`: prints the commands to do the same by hand over plain SSH, with the
  sha256 of each file. It calls nothing.
- `list` also shows the Orgo computers installed through this command.

## Acceptance criteria (`tests/test_orgo.sh` with a fake `orgo` on PATH that records its arguments, environment and stdin; no Orgo account, no network)
| AC | Criterion | Test |
|---|---|---|
| 1 | `install --on orgo <computer>` makes only `orgo computers bash <computer> --timeout <n>` calls, each script on stdin, in this order: connect (Ubuntu 24.04, architecture, root or sudo, desktop), a new folder `/tmp/ade-computer-install.<32 hex>` made 0700 with `mkdir` (it fails if the folder exists), one call per file (`install.sh`, `packages.txt`, `versions.env`, `apps.sh`, `run.sh`), the sha256 check, the detached start of `install.sh --tools` (`--all`, with the desktop's files copied too, only where the computer has no desktop), status checks until it ends, `ade version`, the folder's removal. It prints one line per stage (connect, copy, check, install, verify), then the version, the computer's page and the next step (open it, open a terminal, type `ade`), and that Orgo bills while it runs. The install's own output is kept in `~/.config/ade/computers/orgo.<computer>/install.log` (folder 0700, file 0600). `run.sh` writes the install's exit status where the status checks read it | `install_order`, `runner_status` |
| 2 | A file whose sha256 on the computer differs from this checkout's stops the run before anything is started: no start call is made, the folder is removed, exit 1, and it says nothing was installed | `checksum_stops` |
| 3 | A computer that is not an id or a name of the forms above (a space, `;`, `$(...)`, a leading `-`, a line break, a quote, a `/`, 81 characters) is refused with exit 2 before `orgo` is called; so is `--on` anything but `orgo`. The scripts sent are built only from fixed text, this run's random hex, base64 and sha256 values: the computer's name appears on the command line as one argument and in no script | `hostile_name_refused` |
| 4 | With `ORGO_API_KEY` and `ORGO_API_BASE_URL` set in the caller's environment, no call's arguments, environment or stdin holds the key or the other host; neither do the output, the log or the record; the launcher's code names no credential file | `no_key_anywhere` |
| 5 | A failure is one plain line, what was and was not changed on the computer, and the choices: try again, show the commands to run by hand, stop here (asked at a terminal; printed as commands without one). Not signed in and a missing CLI: exit 3, nothing changed. Not Ubuntu 24.04: stops before copying. `install.sh` ending with a status other than 0, still running after the wait, or leaving a marker `/etc/ade-computer` that is not this version: the folder is removed (a running install is stopped first), the log is kept here, and it says that what `install.sh` installed before stays. Stopped by a signal while the install runs: the same removal, exit 130. `--by-hand` prints the SSH commands and each file's sha256 and calls nothing | `failure_choices` |
| 6 | A second run on the same computer exits 0, uses a new folder, removes it, and leaves one record | `second_run_harmless` |
| 7 | `list` shows a computer installed through this command, from its local record `~/.config/ade/computers/orgo.<computer>/orgo` (0600; the keys `driver`, `computer`, `link`, `version`, `installed` and nothing else), with the state `orgo` and its page, without calling `orgo`; it shows them when Docker is missing too; a record that is not of that form is named on stderr and does not hide the rows after it | `list_orgo` |
| 8 | The README has "Install ADE on an Orgo computer": create a computer in Orgo, sign in to Orgo's CLI, run the command, open the desktop; it says that Orgo bills its computers by the hour and that ADE does not stop them | `readme_orgo` |

## Out of scope
Creating, resizing, starting, stopping or deleting an Orgo computer (a later `--create`). `open`, `shell`, `stop`,
`rm`, `save` for an Orgo computer. Windows, macOS and phone computers. A workspace option (a name that two workspaces
share: use the id). Fly.io (PC4, its own pull request). `ade computer` in ade-cli.

## Notes for the builder
- Bash 3.2; no eval; the Orgo code in `lib/ade-computer-orgo.sh`, loaded only for `install --on orgo` and for `list`
  when an Orgo record exists (the shape PC4 uses for Fly).
- No real Orgo call in tests or by hand. The fake runs the folder, copy, check, status and removal scripts for real,
  inside the test's scratch folder, so their shell is exercised; it answers for connect, start and verify.
- From the PC4 review: a failure after something exists on the far side must undo it or say exactly what is left; a
  second run must check the same things as the first; one bad record must not hide the others in `list`.
- Verification command: `bash tests/run.sh`.

## Not settled by the docs (for the owner; none could be tried without an account)
- That a process started with `nohup setsid ... &` from the bash endpoint outlives the call. The docs show it with
  `tmux new-session -d`; `tmux` is not known to be on every computer, `setsid` (util-linux) is.
- The Ubuntu version and architecture of Orgo's Linux computers. If it is not 24.04 the command stops at connect.
- The size limit of a command sent to the bash endpoint (the largest here is about 24 KB) and of its output (status
  checks ask for at most 500 log lines at a time).
- That a command of several lines with a here-document reaches the computer's bash unchanged through the CLI's
  stdin. A damaged file would be caught by the sha256 check; a damaged script would fail and be reported.
- Whether `--timeout` and the CLI's exit codes stay as in 2.5.0; the mark line makes the launcher independent of them.
- With a name, the direct link to the computer's page needs its id, and the launcher does not look it up (the
  `--json` shape of `orgo computers list` is not documented): it prints `https://www.orgo.ai/` and says to give the id
  for the direct link.
- `install.sh` creates a user `ade`; Orgo's desktop session and terminal are root's. `ade` is in `/usr/local/bin`, so
  typing `ade` in Orgo's terminal runs it as root.
