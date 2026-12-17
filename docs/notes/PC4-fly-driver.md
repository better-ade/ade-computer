# PC4 design note: the Fly.io driver

Story: `docs/stories/PC4-fly-driver.md`. Risk: high (the owner's money and Fly.io account). Read on 2026-11-22 from
Fly's own documentation; nothing here was tried against a Fly.io account (that is the owner check).
`fly.io/docs/...` pages now redirect to `docs.fly.io/...`; both addresses are given where they differ.

## What Fly's documentation says

| # | Fact | What the documentation says | Page |
|---|---|---|---|
| 1 | Run a Machine from an image, no `fly.toml` | `fly machine run <image> [command] [flags]`; `<image>` is a prebuilt image or `.` to build the Dockerfile in the working directory. Flags: `-a/--app`, `--org` (owner of a new app), `-r/--region`, `--vm-cpu-kind shared\|performance`, `--vm-cpus`, `--vm-memory` (MB), `--vm-size`, `-v/--volume <vol>:/path`, `-e/--env NAME=VALUE`, `--file-secret /path=SECRET`, `--file-local`, `--file-literal`, `--restart no\|always\|on-failure` (default `always` for `fly m run`), `--autostop`/`--autostart` (only with Fly Proxy services), `-m/--metadata NAME=VALUE`, `-n/--name`, `--rootfs-size`, `--detach`. A command after the image sets `config.init.cmd`. | https://fly.io/docs/flyctl/machine-run/ (docs.fly.io/flyctl/cmd/fly_machine_run), https://fly.io/docs/machines/flyctl/fly-machine-run/ |
| 1 | Create the app first | `fly apps create <app name>` with `--name`, `-o/--org`, `--json`, `--yes`; app names must be globally unique. `fly machine run` asks to create an app it does not find. | https://fly.io/docs/flyctl/apps-create/, https://docs.fly.io/blueprints/using-the-fly-docker-registry |
| 2 | Architecture | Machines are Firecracker microVMs; the example Machine reports `x86_64`; Fly's builders "run on Linux x86_64". The local `ade-computer:dev` is `linux/arm64` (checked with `docker image inspect`), so it cannot be used as it is. | https://fly.io/docs/machines/overview/, https://fly.io/docs/about/pricing/ (App builders), https://docs.fly.io/reference/architecture |
| 2 | Getting a private image there | Each app has `registry.fly.io/<app>`, access scoped per organisation; `fly auth docker` "updates your `~/.docker/config.json` with the required auth token", then `docker push`. `fly machine run .` builds the Dockerfile on Fly's builder and "pushes it to the Fly.io Docker registry where your organization's remote builders can access it". Building and registry storage: "No charge" today. Nothing in the pages read says how a Machine pulls a private image from another registry (such as a private ghcr.io package) with credentials. | https://docs.fly.io/blueprints/using-the-fly-docker-registry, https://fly.io/docs/machines/flyctl/fly-machine-run/, https://fly.io/docs/about/pricing/ |
| 2 | Size limit | "Machines have an **8GB rootfs limit**"; "the image size limit of 8GB. If your image exceeds this limit, the push fails." The 0.1.10 amd64 image is about 5.3 GB unpacked and 1.92 GB compressed (measured on 2026-12-17; see "Fix round 4"): under the limit either way, by about 2.7 GB unpacked. | https://docs.fly.io/getting-started/troubleshooting (Image size limit) |
| 2 | A large rootfs when stopped | "For stopped Machines we charge only for the root file system ... Each 1GB of rootfs for a Machine stopped for 30 days is $0.15." | https://fly.io/docs/about/pricing/, https://fly.io/docs/about/billing/ |
| 3 | No public address | A new app gets a public IPv6 and a shared IPv4 on first `fly deploy` only when it has public services; for apps made with `fly machine` commands "you need to run `fly ips allocate-v6`" (and `allocate-v4 --shared`) to get one. `-p/--port` "defines a network service" for the Fly Proxy. So: `fly apps create` plus `fly machine run` without `-p` allocates nothing. Check: `fly ips list -a <app> --json`. | https://docs.fly.io/networking/services, https://fly.io/docs/flyctl/ips-list/, https://docs.fly.io/launch/deploy (IP addresses) |
| 4 | Reaching a private port | `fly proxy <local:remote> [remote_host]` "Proxies connections to a Fly Machine through a WireGuard tunnel"; `-b/--bind-addr` "(default "127.0.0.1")"; `--quiet`; `--watch-stdin`; by default it connects to the first Machine address from an internal DNS query on the app. | https://fly.io/docs/flyctl/proxy/ |
| 4 | It must listen on the private network | "Your app's service needs to bind to/listen on `fly-local-6pn` to be accessible via its 6PN address." The image's noVNC (websockify) listens on IPv4 `0.0.0.0:6080` only (checked in the local image: IPv6 is refused), so the driver adds a small forwarder from `fly-local-6pn:6080` to `127.0.0.1:6080` in the Machine. | https://docs.fly.io/networking/private-networking |
| 4 | A shell | `fly ssh console -a <app> --machine <id> -u <user> -C <command> --pty --quiet`; `-u` defaults to `root`. `fly ssh issue` certificates authenticate as `[root,fly]` by default. `fly machine exec [id] <command>` runs one command. | https://fly.io/docs/flyctl/ssh-console/, https://docs.fly.io/flyctl/cmd/fly_ssh_issue, https://fly.io/docs/flyctl/machine-exec/ |
| 5 | Secrets off the command line | `fly secrets import`: "Values are read from stdin as NAME=VALUE pairs"; `--stage` sets them without deploying. `fly secrets set NAME=VALUE` takes the value as an argument (not used). `--file-secret /path=SECRET`: "The secret is available in the specified file, and not in an environment variable, on that Machine"; the secret "must be Base64-encoded"; "the data itself is not stored in the Machine config". But also: "Access via fly ssh commands is root access", and app secrets are "available as environment variables at runtime on every Machine". `--file-local` and `--file-literal` store the content in the Machine config (not used). No file mode or owner is documented for these files. | https://fly.io/docs/machines/flyctl/fly-machine-run/ (Place data into files), https://fly.io/docs/flyctl/secrets-import/, https://fly.io/docs/apps/secrets/ |
| 6 | Volumes | `fly volumes create <name> -a <app> -r <region> -s <GB> --scheduled-snapshots=false --yes --json` (size default 1 GB; snapshots on by default, kept 5 days); one volume per Machine, on one server in one region; create it before the Machine, in the same region. `$0.15/GB/month` of provisioned size "including while detached or attached to a stopped Machine". `fly volumes destroy <id> --yes`; an attached volume cannot be destroyed: destroy the Machine first. Snapshots taken before deletion may stay restorable for up to the retention. No ownership is documented for a new volume's root: the driver gives `/home/ade` to uid 1000 at start. | https://fly.io/docs/flyctl/volumes-create/, https://docs.fly.io/volumes/overview, https://docs.fly.io/volumes/volume-manage, https://fly.io/docs/about/pricing/ |
| 7 | Stop, start, destroy, list | `fly machine stop [<id>] -a --timeout`, `fly machine start`, `fly machine destroy --force`, `fly apps destroy <app> --yes` (deletes "Machines, Fly Volumes, IP addresses, secrets, Docker images" and snapshots), `fly machine list -a <app> --json\|--quiet`, `fly apps list -o <org> --json`, `fly volumes list -a <app> --json`. Ours: app name prefix `ade-computer-`, metadata `ade_computer=<name>` on the Machine. States: `created`, `started`, `stopped`, `suspended`, `failed`, ... | https://fly.io/docs/flyctl/machine-stop/, https://fly.io/docs/flyctl/machine-destroy/, https://fly.io/docs/flyctl/apps-destroy/, https://docs.fly.io/apps/delete, https://fly.io/docs/flyctl/machine-list/, https://fly.io/docs/flyctl/apps-list/, https://docs.fly.io/machines/machine-states |
| 8 | Prices on 2026-11-22 (iad, ewr) | shared-cpu-2x with 2GB $13.39/month; additional RAM $6.00/GB/month; performance-2x with 4GB $66.00/month; stopped Machine $0.15/GB/month of rootfs; volume $0.15/GB/month; snapshots $0.08/GB/month (first 10 GB free); dedicated IPv4 $2/month (none used); builders and registry storage no charge. The page's calculator: $8.465e-7 per shared vCPU-second, 0.25 GB RAM included per shared vCPU, $2.316e-6 per GB-second of extra RAM, times a region markup (1 in iad/ewr, up to 1.615 in gru). So shared-cpu-2x with 4GB is $25.40 per 30 days running. | https://fly.io/docs/about/pricing/ |
| 8 | Shared CPUs throttle | shared vCPU: 5 ms per 80 ms period (6.25%) baseline, bursts from a balance of up to 500 s; performance: 100%. | https://docs.fly.io/machines/cpu-performance |
| 9 | Signed in or not | `fly auth whoami` "Show the currently authenticated user" (`--json`). The text it prints when not signed in is not documented; the driver takes a failure, or no output, as not signed in. Signed in, it prints the email address of the account (flyctl's source; fix round 5), which `up` records as the computer's `account` and `rm` compares; the driver prints it only when it is an email address. `fly auth token` is never used. | https://fly.io/docs/flyctl/auth-whoami/, https://docs.fly.io/security/tokens |

## Decisions

- **The image is built by Fly's builder** from this repo's `image/` folder (`fly machine run .` in `image/`): it is
  x86_64 like the Machines, lands only in the app's private `registry.fly.io/<app>`, needs no `docker push`, no
  `fly auth docker` (which writes a token to `~/.docker/config.json`) and no public package. Building is free today.
  `--image REF` takes an image the owner put there themselves. The ghcr.io package (`ghcr.io/better-ade/computer`) is
  not used: when this was written it was private, with no documented way to give a Machine registry credentials; it
  has been public since PC21, and running a Machine from it would be a story of its own. The launcher never pushes or
  signs in to a registry.
- **No public address:** `fly apps create`, then `fly machine run` with no `-p`, no `--autostart`/`--autostop`, no
  services; after the Machine is made the launcher runs `fly ips list --json`, and an address there stops the Machine
  and fails `up`.
- **The desktop:** `fly proxy <free local port>:6080 -a <app> --bind-addr=127.0.0.1 --watch-stdin` ("Watches stdin
  and terminates once it gets closed", https://fly.io/docs/flyctl/proxy/), its standard input a pipe the launcher
  holds; `open` keeps it until Ctrl-C. In the Machine a forwarder (python3, in the image, restarted in a loop)
  listens on `fly-local-6pn:6080` and forwards to noVNC on `127.0.0.1:6080`.
- **Its own private network:** `fly apps create --network=<app>`: "Apps on separate 6PNs can never communicate unless
  explicitly configured to do so", and `fly proxy <local:remote> --app <app>` still reaches Machines on a custom 6PN
  (https://docs.fly.io/networking/custom-private-networks). So only the organisation's members and tokens reach noVNC,
  behind the password.
- **The password:** made as for a local computer (`~/.config/ade/computers/<name>/password`), base64-encoded and sent
  on standard input to `fly secrets import --stage` as `ADE_COMPUTER_PW_B64`; the Machine gets it as a file with
  `--file-secret /run/ade-computer/password=ADE_COMPUTER_PW_B64` and `ADE_COMPUTER_PASSWORD_FILE` naming that path.
  The Machine's start step gives the file to `ade` (mode 0400) and unsets `ADE_COMPUTER_PW_B64` in case Fly also put
  it in the environment. **What stays visible** to someone with access to the Fly app: the secret's name and digest
  (`fly secrets list`), never its value through the API; but anyone who can `fly ssh console` or deploy to the app is
  root in the Machine and can read the file. The Machine config shows the file's path, the secret's name, the start
  command and the metadata, not the password.
- **The shell:** `fly ssh console --user=root --command="su -l ade"` (Fly's SSH certificates name `root` and `fly` by
  default, so the launcher signs in as root and becomes `ade`).
- **Home:** a volume `ade_home` at `/home/ade`, 10 GB by default (`--home-size`), scheduled snapshots off (fewer copies
  of the Claude login; nothing billed for them). The start step gives the volume's root to uid 1000 and copies
  `/etc/skel` into an empty home.
- **Size:** `shared-cpu-2x`, 4096 MB (the local default of 2 CPUs and 4 GB), $25.40 per 30 days running in iad/ewr.
  `--cpu-kind performance` for a desktop that must not throttle ($66.00 for 2 CPUs, 4 GB).
- **Restart:** `--restart=on-failure` (the local `unless-stopped`: a crash restarts it, `stop` keeps it stopped).
- **Names:** app `ade-computer-<name>-<6 random hex>` (app names are global across Fly), Machine name = app name,
  metadata `ade_computer=<name>`. A Fly computer's name: 1 to 31 of a-z, 0-9 and `-`, not ending in `-`, no `--`.
- **Local record:** `~/.config/ade/computers/<name>/fly` (folder 0700, file 0600): `driver`, `app`, `org`, `region`,
  `account` (fix round 5), sizes, `made` (what exists at Fly), `machine` and `volume` ids. Written before anything is created, so a half-made
  computer is listed and removable. No token, no password.
- **Health:** the image's `HEALTHCHECK` is Docker's; on Fly the launcher runs `ade-computer-health` with
  `fly machine exec` until it says `healthy` (10 minutes at most: the first start follows the build).
- **Not on Fly:** `--project`, `--task`, `--ephemeral`, `--from`, `save`, `rm --keep-home`.

## Fix round 2 (2026-11-29, owner-approved that day)
After the adversarial review of 4754b45 the owner approved a second fix round for findings 1, 2, 3 and 5 (details and
tests: the story's "Fix round 2"). The design points it adds:
- **Stopping survives Ctrl-C.** Once `up` must stop a Machine, the stop (and, after an interrupt, the listing that
  finds the Machine) runs as a background job with job control on (`set -m`), so it is in a process group of its own
  and a terminal's Ctrl-C, sent to the foreground group, does not reach `fly`. The launcher waits for it in a loop that
  outlasts interrupts. INT/TERM/HUP keep a handler that prints that the Machine may be running until the stop ends;
  not "ignore", because an ignored signal is inherited and Go programs such as flyctl can take it back with
  `os/signal`. Bash holds a second INT that arrives while its INT trap runs, so in the stop that follows a Ctrl-C a
  second Ctrl-C prints nothing (it is held, not fatal); in the stop after any other failure the line shows.
- **Fly decides whether a Machine exists.** A failed `fly machine list` is not an empty one: after `machine run` it
  is asked again (5 tries); `rm` deletes nothing when it cannot list; the state of a record with no Machine is what
  `fly machine list` says, and `stop`/`up` record a Machine Fly lists that the record missed.
- **A record that cannot be written after the Machine exists** stops it by its id rather than ending `up`.

## Fix round 3 (2026-11-29, owner-approved that day)
After the adversarial review of ddf4d0c the owner approved a third, small fix round for N1, N2 and N3 (details and
tests: the story's "Fix round 3"). The design points it adds:
- **A failed listing deletes nothing at Fly.** `rm` no longer reads the organisation's app list; it asks `fly status
  --app` and forgets the local record only when that fails with "Could not find App". Any other answer: nothing deleted.
- **The background wait is bounded.** A `fly` that reads the terminal is stopped (SIGTTIN) in its own process group,
  so `fly_bg` polls `kill -0` until a `$SECONDS` limit (300 s), then ends the job and returns 124; the caller says the
  Machine may still be running and billed, and how to stop it.
- **Adoption checks ownership.** `fly_owned` (the metadata check `rm` uses) gates `fly_adopt` and the state shown for
  a record with no Machine.

## Fix round 4 (2026-12-17, owner-approved that day)
Six findings (tests: the story's "Fix round 4"). The design points:
- **What Fly says for an id it does not have.** Read in flyctl's source (superfly/flyctl at 654f4859, superfly/fly-go
  at c4501e25), not tried against an account. `fly machine destroy --force <id>` first gets the Machine:
  `internal/command/machine/select.go` wraps the error as `could not get machine <id>: ...` around fly-go's
  `failed to get VM <id>: ...` (`flaps/flaps_machines.go`), around the Machines API's 404 body `machine not found`
  (fly-go's `flaps/flaps_machines_test.go` uses `{"error":"machine not found"}`; flyctl's
  `internal/machine/leasable_machine.go` compares the same text). A Machine still listed as destroyed gives
  `machine <id> has already been destroyed` (`internal/command/machine/destroy.go`). `fly volumes destroy --yes <id>`
  does not get the volume first: `internal/command/volumes/destroy.go` wraps `failed destroying volume: ...` around
  fly-go's `failed to destroy volume <id>: ...` (`flaps/flaps_volumes.go`), and the API's words for a missing volume
  are `volume not found` (flyctl's `internal/build/imgsrc/ensure_builder.go` compares them). `rm` matches only
  `machine not found` or `has already been destroyed` for a Machine and `volume not found` for a volume (any case);
  any other failure (a timeout, a token without access, an app that is gone) still stops `rm`, with fly's words.
- **The record shrinks as `rm` goes.** `fly_unmark` drops the id's line and its `made` mark together, so the record's
  refill (a Machine or volume Fly no longer lists) asks only for what is still there.
- **The name is taken before the question** with `mkdir` on the computer's folder (atomic: one of two runs gets
  it). Its parents are checked as `make_password` checks them. `fly_free` runs at `EXIT` (bash runs it on exit and on
  a fatal INT, TERM or HUP, with `/bin/bash` 3.2 and bash 5.3, checked), and after a no; it does nothing once the
  record exists. `fly_guard` sets INT/TERM/HUP traps only after the record exists, and `open` (the only other `EXIT`
  trap) is another command, so nothing replaces it.
- **The time zone** is the launcher's `time_zone` (TZ when this host knows it, else what `/etc/localtime` links to),
  passed as `--env=TZ=<zone>`, a Machine's environment as the Docker path's `-e TZ=` is the container's.
- **`.dockerignore`:** flyctl reads `.dockerignore` from the folder it builds (`internal/build/imgsrc/archive.go`,
  `readDockerignore`, moby's patterns), so `image/.dockerignore` serves both `docker build image/` and `fly machine
  run .` in `image/`. `image/` has no subfolders, so the two root patterns are enough.
- **The image's size** (2026-12-17), read from the public registry, with no Docker run: `ghcr.io/better-ade/computer:0.1.10`,
  its `linux/amd64` manifest `sha256:4fd17a9f...` (the digest the release run 49705559944 pushed). Its six gzip layers
  are 1,916,966,775 bytes (1.92 GB) compressed, the manifest's sizes; streamed through `gunzip` and counted, they are
  5,339,871,744 bytes (5.34 GB, 4.97 GiB) of tar, which is about what the unpacked root filesystem takes (tar headers
  add a little; a file a later layer replaces is counted twice). The release logs give no size (`tests/run.sh` shows
  `test_image.sh`'s size line only on a failure). Fly's troubleshooting page says "Machines have an 8GB rootfs limit"
  and "If your image exceeds this limit, the push fails", without saying packed or unpacked; "rootfs" reads as
  unpacked, and 5.3 GB is under it either way. Fly bills a stopped Machine's rootfs, "defined by your OCI image ...
  plus a few containerd tweaks" (pricing page), so the stopped cost is about 5.3 x $0.15 = $0.80/month. The 5.6 GB
  of 22 November was that day's local arm64 image; 0.1.10's arm64 layers are 1.85 GB compressed.

## Fix round 5 (2026-12-17, owner-approved that day)
One finding (money): when fly could not list an app's Machines and `fly status` said "Could not find App", `rm`
forgot the local record and said nothing was made. Signed in to another Fly account, which cannot see the app, that
forgot an app still billing in the first. The branch stays (`up` marks the app made before `apps create`, so an app
whose create failed has a record), but it is now for the account that made it only. Tests: the story's "Fix round 5".
- **What `fly auth whoami` prints.** Read in flyctl's source (superfly/flyctl at 654f4859,
  `internal/command/auth/whoami.go`), not tried against an account: its help says it prints "the email address of the
  user, or the identity of the token, that fly is authenticated as", and `runWhoAmI` prints `user.Email` with
  `fmt.Fprintln` (one line) from fly-go's `GetCurrentUser` (fly-go at c4501e25, `resource_user.go`: the GraphQL
  `viewer`'s `email`, for a user and for a token, a Macaroon). `fly_ready` keeps that line (`FLY_WHO`; standard
  error is dropped, as before). Success with nothing printed counts as not signed in (exit 3), for every command.
- **The pattern** `FLY_RE_ACCOUNT`: `^[A-Za-z0-9][A-Za-z0-9._%+-]{0,63}@[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$`,
  checked by `fly_valid` (`LC_ALL=C`, one line, printable characters only). It is an email address as people have
  them: a local part of letters, digits and `._%+-` (64 at most, as RFC 5321), one `@`, a domain of letters, digits,
  dots and hyphens that starts and ends with a letter or digit (253 at most). It starts with a letter or digit, so it
  never reads as an option, and has no space, quote, `=`, `/`, `\`, control character or newline, so the record keeps
  one `key=value` per line and `fly_check` passes it. Quoted local parts and non-ASCII addresses are refused: `up`
  stops before it takes the name or asks (exit 3), so nothing is made that the record could not hold. The account is
  never given to `fly`; it is only compared and printed.
- **The rule in `rm`.** When fly cannot list the Machines and `fly status --app` says "Could not find App", the record
  is forgotten only if its `account` is exactly (case and all) what `fly auth whoami` prints now. Anything else (another
  account, or a record from before this round with no `account`) exits 1, deletes nothing, keeps the record, names
  the account that made it (when known) and the one signed in, and says to sign in to the first and run `rm` again.
  A difference in case only stops `rm`, the safe side. The message on success says what is known: "the Fly account X
  has no app Y (its create failed, or it was deleted by hand); the local record of N is removed", not that nothing
  was made. (Replaced in round 6: `rm` no longer forgets in this branch; `rm --forget` does, when asked.)
- **What did not change.** The other ways `rm` ends without Fly (a record never marked as having made the app), the
  listing that fails without "Could not find App", and the apps-list check before `apps destroy` are as in round 4;
  no other command reads `account`. The fake `fly` now keeps an account per app (the one signed in when it was
  made) and, like Fly, answers "Could not find App" to every other account.

## Fix round 6 (2026-12-17, owner-approved that day: option A)
Round 5's rule in `rm` trusted the record's `account`: when Fly said "Could not find App" and the record's account was
the one signed in, `rm` forgot the record. That equality proves less than it seemed. `up` read `fly auth whoami`
before its question and made the app after it, so a `fly auth login` as B in another terminal while `up` waited made
the app in B under `account=A`; and the same email can stop seeing an app with no switch at all (a `FLY_API_TOKEN`
that sees fewer organisations, a person removed from a shared organisation). Each time a computer still billing was
forgotten. The owner chose: `rm` never forgets a made app's record by itself, and `up` checks the sign-in again after
the yes. Tests: the story's "Fix round 6".
- **`up` reads the account twice.** `fly_ready` keeps the first read (`FLY_WHO`), shown and checked against
  `FLY_RE_ACCOUNT` before the name is taken. After the yes (and after `--yes`), before the password, the record and
  `apps create`, `fly_who_again` reads `fly auth whoami` again: a failure, nothing printed, or anything but the first
  read (exactly, case and all) stops `up` with exit 3, saying both accounts (each only when it is an email address,
  `fly_shown`) and "nothing created". The record is not written yet, so round 4's `EXIT` trap (`fly_free`) gives the
  name back: the folder goes, and no password was made. Only then is `account` written. This closes the window a
  person's question held open; the moment between the second read and `apps create` stays (see the story's "Left").
- **`rm` never forgets a made app by itself.** In the branch where fly cannot list the Machines and `fly status`
  says "Could not find App", `rm` without `--forget` exits 1, deletes nothing and keeps the record. Its one line says
  the account signed in cannot see the app, what the record says about who made it (the account, or that it names
  none), to sign in to that account and run `rm` again, and, if the app is really gone (its create failed, or it was
  deleted by hand), `ade-computer rm <name> --forget`. That holds when the record's account is the one signed in too:
  the same email may see less than it did. `account` is now read only for these messages.
- **`rm --forget`** acts only in that branch: it removes the computer's folder (the record and the password) and runs
  nothing at Fly after `fly status`. It asks first, as `rm` does: "Forget <name>? ... nothing at Fly.io is deleted, and
  if <app> still exists in another account or organisation it costs money until it is deleted there. Type yes:" at
  `/dev/tty`, or `--yes`; with neither, exit 2 and the record kept. After it, it names the app and Fly's dashboard
  (and `fly apps destroy <app>` in the account that has it). When Fly lists the app's Machines, the app exists for
  this account, and `rm --forget` refuses (exit 2, nothing deleted) and says to run `rm` without `--forget`; the same
  when the listing fails but `fly status` finds the app (the task named only the first; the second is the same fact,
  Fly has the app, so it gets the same answer rather than round 3's exit 1 "could not list").
- **The launcher.** `cmd_rm` hands every argument after the name to `fly_rm` for a computer on Fly, as it does
  `--yes`, so `--forget` needed nothing there; for a computer on this machine (or a name with no Fly record) it now
  refuses `--forget` (exit 2) saying it is only for a computer on Fly.io, before Docker is asked anything. The usage
  text names `rm <name> --forget [--yes]` under Fly.
- **What did not change.** A record never marked as having made the app is still removed without Fly (nothing was
  made; `--forget` changes nothing there). The listing that fails without "Could not find App", the metadata check
  and the apps-list check before `apps destroy` are as in round 5. A computer Fly lists is still deleted by `rm` alone.

## Could not confirm from the documentation (the owner check settles them)

- The exact text `fly` prints when not signed in.
- What `fly auth whoami` prints when fly uses a token (`FLY_API_TOKEN`) rather than a login: the token's `email` is
  the server's; if it is not an email address, `up` stops (exit 3) with nothing made.
- The exact text `fly status` prints for an app that does not exist (the driver looks for "Could not find App").
- Whether a Machine runs the image's `USER ade` (the start step works either way: as root it drops to uid 1000 with
  `setpriv`; as `ade` it uses `sudo -n`).
- The owner and mode of a `--file-secret` file (the start step sets them).
- That `fly machine list --json` has a `"state"` field per Machine (the Machines API object has one).
- That an image Fly's builder makes from `image/` is the size of the release's amd64 build (about 5.3 GB unpacked on
  2026-12-17; the limit is 8 GB).
- Whether the flyctl agent keeps its WireGuard session after `fly proxy` ends (the local listener on 127.0.0.1 does
  end; `fly agent stop` ends the agent).
