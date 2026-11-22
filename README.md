# ade-computer

An isolated computer for ADE: a Docker image of an Ubuntu desktop with ADE and everything it needs already installed.
One container is one computer. Run a project in it, watch its desktop in your browser, throw it away when you are done.

Status: the image and the launcher are being built; see `docs/stories/`.

| Part | What it is |
|---|---|
| **Image** | Ubuntu 24.04 with a desktop (seen in the browser, on your own machine only), `ade`, Claude Code, tmux, git, node, bun, python3, a browser for agents |
| **Launcher** | `bin/ade-computer up <name>` starts a computer; `list`, `open`, `shell`, `stop`, `rm` manage them; several can run at once |

What a computer is not given: your home folder, your keys, the Docker socket, or a port anyone else can reach.
A project folder is shared with it only when you name one.

```
bash tests/run.sh             # this repo's own check
```
