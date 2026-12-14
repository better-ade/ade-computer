# PC16: current tools in the image, and one computer for many engagements

Status: **Approved** (owner, 2026-12-14: "please make sure we update ade-computer"; "update ade-computer with new versions"; "a ade computer can have multiple
tasks inside so anyone can do multiple engagement with it"). Risk: **medium** (pinned downloads in the image change, as
PC8, PC13 and PC14 did; nothing touches secrets, sign-in or a live system).
Verification: `bash tests/run.sh`. CI's `pull_request` run builds the image (`ADE_COMPUTER_IMAGE_TESTS=1`, amd64). The
reviewer records both.

## Today
The image installs older releases of nine tools and an older Ubuntu 24.04 base (the table below). The README heads its section "Per
project or per task" and says "A computer per project is the default". One computer runs many tasks and holds several
hubs (`ade dispatch`, `ade hub new`, `ade hub use`), so that reads as a limit that does not exist.

## The change
- `image/versions.env`, each with its publisher's own checksum for amd64 and arm64:

| Tool | From | To |
|---|---|---|
| ADE terminal | 0.38.0 | 0.39.1 |
| ade-cli | 0.2.22 | 0.2.23 |
| Node | 24.22.3 | 24.24.0 |
| Bun | 1.3.9 | 1.4.5 |
| Playwright MCP | 0.0.84 | 0.0.87 |
| Gemini CLI | 0.72.1 | 0.73.0 |
| VS Code | 1.147.0 | 1.150.0 |
| DBeaver | 26.2.5 | 26.3.0 |
| Brave | 1.100.62 | 1.101.63 |
| Ubuntu 24.04 base | 9c7f200c | 168a88cc |

  Already current: Claude Code 2.1.332 (stable) and gitleaks 8.30.1.
- `README.md`: a computer holds one engagement or several and runs many tasks. What they share is said beside it.
- `CHANGELOG.md`: lines under "Unreleased". `VERSION` stays: the release (0.1.8) is its own commit.

## Acceptance criteria
1. **pins_current** (`tests/test_static.sh`): the ADE terminal is no older than 0.39.1, ade-cli than 0.2.23 and Brave
   than 1.101.63; every tool has its checksum; and the README names the ade-cli pin.
2. **many_engagements** (`tests/test_static.sh`): the README says one computer holds one engagement or several, says
   what they share, and nowhere says a computer is "per project or per task".
3. **image_ade_current** (`tests/test_image.sh`, CI, amd64): the installed tools report the pins; the rest of the image tests pass on
   the new versions.

## Not in this story
- The release. Moving running computers to the new image.
- An arm64 image run: CI builds amd64.
