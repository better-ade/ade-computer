# PC18: the open image, on Docker Hub

Status: **Approved** (owner, "go", 2026-12-14). Asked for on 2026-12-14: "yes please. push it to docker hub", then "One open
image" (the same apps for everyone, one image to build and test). Risk: **high** (publishes to a public registry, with an
access token in CI).
Verification: `bash tests/run.sh`. CI's `pull_request` run builds the image (`ADE_COMPUTER_IMAGE_TESTS=1`, amd64).

## Today
The image is published privately, at `ghcr.io/better-ade/ade-computer`. Three of its programs may not be in a public image:

| Program | Why not |
|---|---|
| Visual Studio Code | Microsoft's licence forbids sharing or publishing it |
| Brave | its terms let a person use it; they do not let us pass it on |
| "Chromium", the agents' browser | it is Google Chrome for Testing, all rights reserved; we found no right to pass it on |

The third was a surprise: Playwright now downloads Google's build on both architectures, where it used to be open Chromium.

## The change
| Out | In | From |
|---|---|---|
| Visual Studio Code | VSCodium 1.143.17232 (MIT): the same editor, with the Open VSX extension shop | VSCodium's GitHub release |
| Brave, and Chrome for Testing | one open Chromium, for the desktop and the agents | ungoogled-chromium's portable build 159.0.8154.58-1 (BSD-3-Clause) |

- Each download is pinned with a sha256 for amd64 and arm64.
- Claude Code leaves the image: a computer downloads it at its pin, checked against its sha256, when it first starts.
- `code` still starts the editor and `chromium` the browser. `brave` is gone. Links open in Chromium.
- A home that already has launchers for Brave or VS Code gets the new ones; a launcher the person removed stays removed.
- VS Code's settings and extensions, and Brave's bookmarks, passwords and sign-ins, are not moved: the README says where
  they are and what to do first.
- A hub's schedule and Telegram chat wait until Claude Code has arrived: without it the chat gives up for good.
- The release builds and tests the image of each architecture on its own kind of machine, with the secret scan, before it
  tags anything. It publishes those tested images as `:<version>` and `:latest`, on Docker Hub and on ghcr.io. A published
  version is never replaced, and an old release never moves `:latest` back. Without the Docker Hub secrets it stops first.
- The launcher and the README use the Docker Hub name, so no sign-in is needed to start a computer.
- `image/third-party.txt`, also in the image, names each bundled program, its licence and its source.

Not included: making this repository public.

## Settled
1. **Which Chromium.** ungoogled-chromium. Tried on arm64 with the pinned Playwright MCP (navigate, snapshot, click,
   evaluate, screenshot) and `ade shot url`: both work, and no browser is downloaded.
2. **Claude Code.** Downloaded at its pin when a computer first starts. Anthropic allows it preinstalled only when the
   publisher has agreed to its Commercial Terms; the owner can choose that later.
3. **The Docker Hub name.** `betterade`: Docker allows only letters and numbers in an account name.

## Acceptance criteria
1. VS Code, Brave and any Google Chrome build are absent from the image: no file, package, menu entry or apt source
   (`image_open_only`, `static_open_only`).
2. The editor and the browser are pinned with a sha256 per architecture (`static_pins`, `pins_current`).
3. `code` and `chromium` start from the menu and a terminal, keeping their sandbox wherever the computer can make one
   (`image_desktop_apps`).
4. An agent opens a page through the Playwright MCP, and `ade shot url` takes a picture, with no browser download
   (`image_agents_browser`).
5. Links open in Chromium (`browser_on_desktop`).
6. An existing home gets the new launchers once, and none points at a removed program (`image_launchers_move`).
7. The release publishes, to both registries, only images that passed the image tests and the secret scan; the Docker Hub
   token is a GitHub secret read from standard input, and only the publish job sees it (`static_release`). A version is
   never replaced and `:latest` never goes back (`publish_new`, `publish_again`, `publish_old`, `publish_stops`).
8. `image/third-party.txt` names every pinned program in `versions.env` (`static_third_party`),
   and the licence files it points to exist (`image_open_only`).
9. A started computer has Claude Code at its pin; the image does not, and the hubs' schedules wait for it
   (`image_claude_first_start`).

## The owner's own steps
- Create the Docker Hub account or organization.
- Make an access token there that can read and write only, and save it and the account name as secrets of this repository
  on GitHub. Never in a chat or a file.

## Verification record
- First CI run, 49216349634 on c932f7a: red. `test_image.sh` 15 passed, 2 failed: a menu entry that VSCodium's own package
  hides was read as ours, and a full stop was read as part of a file's name. Both were faults of the tests.
- Review (high risk: the build's thorough review plus one adversarial pass) found material flaws: a release without the
  Docker Hub secrets would have been tagged and left nothing to pull; the Telegram chat gave up for good while Claude Code
  was still downloading; the arm64 image was published untested, and it was not the tested image that was published; running an
  old release again moved `:latest` back; `--tools` replaced a Chromium that was not ours. The one fix round changed them.
- The run that decides is recorded in `.ade/session.md`.
