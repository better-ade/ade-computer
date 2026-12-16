# PC19: agents can see and use the desktop

Status: **Approved** (owner, 2026-12-15: "ade computer use", "yes please", then "looks good continue", as written: the desktop the person sees, and every act asks). Not built.
Risk: **high** (an agent sees the whole desktop and can click in signed-in apps).
Verification: `bash tests/run.sh`. CI's `pull_request` run builds the image (`ADE_COMPUTER_IMAGE_TESTS=1`, amd64).
After: PC18 (pull request #24; the lines below are that branch's, commit 9eeb1e3). Then: V8 in ade-brain, the switch that
gives a hub folder this tool. With PC19 alone, no agent gets it.

## Today
An agent in an ADE Computer has a shell, files and a headless browser. It cannot see the desktop or use an app that has
only a window: LibreOffice's dialogs, DBeaver, a PDF form. The image has no program that takes a screenshot or moves the
mouse.

## The change
One program, `ade-desktop-mcp`: a tool server (MCP, over stdin and stdout) for the desktop the person sees, display `:1`.
Python's standard library plus Ubuntu's own packages; nothing is downloaded from elsewhere.

| Tool | What it does |
|---|---|
| `screenshot` | the whole desktop, scaled to at most 1568 pixels on the long side and 1.15 megapixels |
| `zoom` | one area at full size, to read small text |
| `windows` | the open windows: app and title |
| `click`, `drag`, `scroll` | the mouse, at a spot in the last screenshot |
| `type`, `key` | the keyboard, in the window that has the focus |

Claude's smallest image limit is used, so every model sees the picture unchanged and a click lands where it looked. At the
default 1600x900 a screenshot is 1429x804, about 1,500 tokens.

### Four checks before every click, drag, scroll, type or key
1. **It names its app.** Each call says which app it means (`app: "atril"`). The tool looks at the window that is really
   there and refuses when it is another one. So the permission prompt the person reads is true.
2. **No windows that run commands.** Terminals, the ADE terminal, VSCodium, PuTTY and the Run dialog are refused: commands
   belong in Bash, where the hub's guards are.
3. **The person's hand wins.** When the mouse has moved since the tool last looked, it refuses until a new screenshot.
4. **One agent at a time.** A second session is told the desktop is in use, until the first has been idle for 5 minutes.

### Source and change
`image/packages.txt:85-87` (`[desktop]`)
```
x11-utils
novnc
websockify
```
```diff
 x11-utils
+# the desktop tool for agents (PC19): the mouse and keyboard, screenshots, and scaling them
+xdotool
+scrot
+python3-pil
 novnc
 websockify
```

`image/Dockerfile:7`
```
COPY install.sh packages.txt start.sh health.sh schedules.sh terminal.sh start-here.sh novnc-proxy.py /usr/local/lib/ade-computer/
```
```diff
-COPY install.sh packages.txt start.sh health.sh schedules.sh terminal.sh start-here.sh novnc-proxy.py /usr/local/lib/ade-computer/
+COPY install.sh packages.txt start.sh health.sh schedules.sh terminal.sh start-here.sh novnc-proxy.py desktop-mcp.py /usr/local/lib/ade-computer/
```

`image/install.sh:333-334` (in `install_desktop`)
```
  install -m 755 "$here/start-here.sh" /usr/local/bin/ade-computer-start-here
  install -d /usr/local/share/ade-computer && install -m 644 "$here/novnc-proxy.py" /usr/local/share/ade-computer/novnc-proxy.py
```
```diff
   install -m 755 "$here/start-here.sh" /usr/local/bin/ade-computer-start-here
+  install -m 755 "$here/desktop-mcp.py" /usr/local/bin/ade-desktop-mcp
   install -d /usr/local/share/ade-computer && install -m 644 "$here/novnc-proxy.py" /usr/local/share/ade-computer/novnc-proxy.py
```
(The sketch in the chat put this line in the tools part, `install.sh:160`. It belongs here, with the desktop's own scripts.)

`image/desktop-mcp.py`, new. The part that decides (a sketch, not tested):
```diff
+#!/usr/bin/python3 -I
+MARK, DISPLAY = "/etc/ade-computer-image", ":1"      # only in the image, only its own desktop, whatever DISPLAY says
+SHELLS = {"xfce4-terminal", "better-terminal", "codium", "putty", "xfce4-appfinder"}   # the real names: from the test
+LONG, PIXELS = 1568, 1_150_000
+
+def scale(w, h):
+    return min(1.0, LONG / max(w, h), math.sqrt(PIXELS / (w * h)))
+
+def check(app, spot=None):
+    if pointer() != LEFT_AT:
+        raise Refused("someone moved the mouse: take a new screenshot first")
+    there = app_at(spot) if spot else focused_app()
+    if there in SHELLS:
+        raise Refused(f"{there} runs commands: use Bash")
+    if there != app:
+        raise Refused(f"that is {there}, not {app}")
+
+def type_text(app, text):
+    check(app)
+    run(["xdotool", "type", "--clearmodifiers", "--file", "-"], input=text)   # through stdin: never in a process list
```

## What can go wrong
| Risk | What this story does | What stays |
|---|---|---|
| A page or document on screen tells the agent what to do | V8: every act asks the person | Anthropic scans screenshots for this only when its own computer use tool takes them; here nothing does |
| The agent types into a terminal, or answers its own question there | check 2 | an app can start another program (a file manager, an office macro); the list is not a wall |
| It clicks in an app the person signed in to | the prompt names the app, and the tool checks it | a yes to a wrong click is still a click |
| A screenshot shows a password, or another client's window | V8: only folders the owner names, only on Anthropic | everything visible on the desktop is sent; close it first |
| A window opens between the check and the click | the check runs right before it | a very short gap |
| A program uses the mouse without this tool | nothing new: any program in the computer can do this today | `xdotool` makes it easier; V8 makes Bash ask for it |

The container is still the wall, as `.ade/context/computer.md` says.

## Acceptance criteria (`tests/test_desktop_mcp.sh`, in the image; 9 in `tests/test_static.sh`)
1. **desktop_tool_only_here**: Given no `/etc/ade-computer-image`, or no answer on `:1`, when `ade-desktop-mcp` starts,
   then it says why in one line and exits 1. `DISPLAY` set to something else changes nothing.
2. **screenshot_fits**: Given desktops of 1600x900, 2560x1440 and 900x1600, then a screenshot is at most 1568 pixels on
   the long side and 1.15 megapixels with the same shape, and `zoom` returns an area of at most that size unscaled.
3. **click_lands**: Given a test window, when `click`, `drag` and `scroll` use a spot from the scaled screenshot, then the
   window gets the event within 2 pixels of that spot on the real desktop, at all three sizes.
4. **act_names_its_app**: Given two windows, when an act names the app that is not there, then nothing is sent and the
   answer names the app that is. A missing `app` is refused. A menu opened by an app counts as that app.
5. **no_command_windows**: Given the desktop's terminal, the ADE terminal, VSCodium, PuTTY and the Run dialog open, then
   every act on each is refused, even when it names the app correctly, and nothing reaches the window.
6. **typed_text_is_private**: When text with quotes, `$(...)`, a newline, a leading `-` and non-ASCII letters is typed,
   then the window gets exactly that text; it is in no process's arguments and in no log. The log
   (`~/.local/state/ade-computer/desktop.log`, 0600) has the time, tool, app and number of characters.
7. **person_has_the_mouse**: Given the mouse moved after the last screenshot, then the next act is refused; after a new
   screenshot it works.
8. **one_agent_at_a_time**: Given a session that used the desktop, when a second one calls any tool, then it is told the
   desktop is in use; after 5 idle minutes (shorter in the test), or when the first ends, it works.
9. **desktop_tool_listed**: The three packages are in `[desktop]`, the README has a short section on the tool and what it
   sees, and `.ade/context/computer.md` has the tool's name, its tools and the four checks.

## Not in this story
The hub's switch and the permission prompts (V8). A second, hidden desktop for agents. Plain machines (`install.sh` without
the image) and the Mac. Anthropic's own computer use tool, which needs a direct API call and not a Claude Code session.

## Fix round 1 (the review of PR #25, at fd8af3c)
Each finding has a failing test first. The `_logic` tests are in `tests/desktop_mcp_unit.py`; the others are image
scenes in `tests/desktop_scenes.py`.

| Finding | Fix | Tests |
|---|---|---|
| HIGH-1: one `key` act could reach a terminal or the Run dialog (alt+F2, then the keys of a command) | Checks 1 to 3 run again before every combination. A combination that holds ctrl, alt, super, meta or hyper must be the act's last; otherwise the act is refused before anything is sent (choice: end the act there, not wait and check). Keys written as codes (`0x74`, `U0074`, a bare number) are refused. A part-way stop says how many combinations were sent. | `key_each_combination_logic`; `act_names_its_app` (the keyboard moves part-way through 50 keys) and `no_command_windows` (the alt+F2 act opens nothing) |
| MEDIUM-2: `type` pressed Return before checking, missed a lone `\r`, and could say "the rest was not typed" after a Return | Each line break (`\n`, `\r`, `\r\n`) is pressed as Return and each `\t` as Tab (choice: treat a tab like a line break, not refuse it), each after checks 1 to 3. A part-way stop says how many characters and how many Returns went out. | `type_each_line_break_logic`, `typed_text_is_private_logic` (the old order test changed); `typed_text_is_private` (a `\r` and a `\t` typed into a real window) |
| MEDIUM-3: two more windows run commands | `exo-desktop-item-edit` and `xfce4-keyboard-settings` are in check 2's list | `no_command_windows_logic`; `no_command_windows` (both opened and refused) |
| LOW-4: the lock followed `HOME` and the asker's idle limit | The state folder is the account's home from `pwd`. The lock records the holder's idle limit, and the asker uses it. | `one_agent_at_a_time_logic`; `one_agent_at_a_time` (another `HOME` and a 1 second limit are still told it is in use) |
| LOW-5: a refusal logged the agent's keys, and `app` went to the log as given | Refusals log a reason with no agent text. `app` loses control characters and line breaks, and is cut to 40 characters. | `typed_text_is_private_logic` |
| LOW-6: a `params` that is not an object | JSON-RPC error -32602. The server keeps serving and writes nothing to stderr. | `mcp_protocol_logic` |

What stays: a gap of a few milliseconds between a part's check and its xdotool call (the table above, "A window opens
between the check and the click").

## Verification record
- 2026-12-16, the reviewer, on 2170c74 (after fix round 1). The gate, `bash tests/run.sh`, exit 0:
  ```
  ok    test_desktop_mcp.sh: 11 ran, 8 skipped
  ok    test_image.sh: 0 ran, 17 skipped
  ok    test_launcher.sh: 20 ran, 2 skipped
  ok    test_publish.sh: 5 ran, 0 skipped
  ok    test_schedules.sh: 9 ran, 0 skipped
  ok    test_static.sh: 17 ran, 0 skipped
  ok
  ```
  The image half is skipped there. The amd64 image run is CI's, on the pull request once 2170c74 is pushed; it must
  read pass before the merge. On fd8af3c, CI run 49623689838 was green (test_desktop_mcp.sh 17 ran, 0 skipped).
- The scenes of `tests/desktop_scenes.py`, all 8 criteria, passed on arm64 in a throwaway image (0.1.9 plus xdotool,
  scrot, python3-pil and this `desktop-mcp.py`, the branch's whole image change), removed after.
- Each fix undone in a copy makes its test fail, 12 of 12: the checks per combination, the ctrl/alt/super-last rule,
  codes, `\r`, `\t`, the check before Return, the two windows, the lock's home, the holder's limit, the refusal's text,
  `app` in the log, `params`.
- Review (high): the build's thorough review of the fix and one adversarial pass. No material flaw. Keyboard opened
  inside the Settings Manager reads as `xfce4-settings-manager`, and its command dialog is still refused (live). Open,
  not blocking (the "Not a wall" line of `.ade/context/computer.md`):
  - medium: Default Applications (`xfce4-mime-settings`) takes a custom browser command and the XF86WWW key runs it.
    Five acts, each naming its app, ran `touch` (live). Session and Startup (`xfce4-session-settings`, an autostart
    command) takes acts too. Naming both in check 2 is a small follow-up.
  - low: one combination can hold many keys and Return (`x+t+e+r+m+Return`), checked once; a JSON line nested about
    100,000 deep stops the server (RecursionError; the lock frees); ISO_Level3_Shift and Mode_switch are not in
    `HOLDS` (no binding uses them).
