# Host it yourself

A computer is yours to run: nothing here is a hosted service.

## Which to pick

| Where | Good for | Start |
|---|---|---|
| This machine, with Docker | trying it, daily work, no cost | [Quick start](../README.md#quick-start) |
| Fly.io | a computer that stays up when your machine is off; costs money | [On Fly.io](../README.md#on-flyio) |
| Your own Ubuntu 24.04 server | hardware you already have; `image/install.sh` installs everything | [Without Docker](../README.md#without-docker) |

`upgrade` and `backup` below are for Fly.io only. On this machine, `ade-computer rm <name> --keep-home` then
`ade-computer up <name>` runs the launcher's image with the same home. On your own server, pull the repo and run
`install.sh` again.

## Who can reach the desktop

Nothing is published to the internet. With Docker the desktop is on this machine's `127.0.0.1` only. On Fly.io the app
has no address and a private network of its own; you, and the members of your Fly organisation, reach it through a
tunnel. On your own server it listens on `127.0.0.1` there: use an SSH tunnel.

Every desktop asks for a password, and VNC checks only its first 8 characters. Do not put the desktop on a public
address.

## What it costs on Fly.io

`up` prints the prices and asks before it makes anything. A running default Machine is about $25.40 per 30 days in iad
or ewr; the volume costs $0.15/GB/month of its size whether the computer runs or not. Details and the date the prices
were read are in the [README](../README.md#on-flyio) and `lib/fly-prices.txt`.

## Upgrade

```
ade-computer upgrade <name>                 # to this launcher's released image (git pull first)
ade-computer upgrade <name> --image <ref>   # to another image
```

It names the old and new image and asks first. The Machine is replaced; the app, the desktop password and the home
volume stay. The computer is down meanwhile.

- **Lost:** what you installed or changed outside `/home/ade`, and settings changed by hand in Fly's dashboard.
- **If it does not finish** (a failed start, Ctrl-C, a closed terminal), the home volume is kept and
  `ade-computer upgrade <name>` finishes it.
- **Going back:** a failed upgrade prints the command with the old image. The home is not converted between versions,
  so an older image may meet a "newer home" and programs may not read what a newer version wrote. Take a backup first.
- A computer made before `up` recorded its image has no old image to name.

## Backup

```
ade-computer backup <name>              # one snapshot of the home volume, now
ade-computer backup <name> --daily      # one every day
ade-computer backup <name> --no-daily   # off again
```

Off unless you turn it on. A snapshot holds the whole home, sign-ins included (the Claude login, keys, project files),
and whoever can reach the volume in your Fly organisation can restore it. Fly keeps it 5 days by default. It costs
$0.08/GB/month of what is stored, the first 10 GB free (Fly's pricing page, read 2026-11-22).

`backup` returns once the snapshot is scheduled. See when it is complete:
`fly volumes snapshots list --app=<app> <volume id>`. Both are in `~/.config/ade/computers/<name>/fly`.

## Restore

There is no restore command. By hand, with `fly`, a snapshot becomes a new volume:

```
fly volumes snapshots list --app=<app> <volume id>
fly volumes create ade_home --app=<app> --region=<region> --snapshot-id <snapshot id> --scheduled-snapshots=false -s <size in GB>
```

Then set `volume=` in `~/.config/ade/computers/<name>/fly` to the new volume's id and run
`ade-computer upgrade <name> --image <current image>`, with the image from the `image=` line of the same file (if it
has none, the one `fly machine list --app=<app>` shows). Restoring must not change the image, and without `--image`
`upgrade` moves the computer to the launcher's released one. The old volume stays, and costs money, until you delete it
or `rm` the computer.

## Delete everything

`ade-computer rm <name>` names the Machine, the volume and the app, asks, and deletes them. Snapshots already taken may
stay at Fly.io until their retention ends. Without the launcher: delete each `ade-computer-...` app in Fly's dashboard
(fly.io/dashboard). On this machine, `ade-computer rm <name>` removes the computer and its home.
