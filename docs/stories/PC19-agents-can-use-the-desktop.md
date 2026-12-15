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

## Verification record
None yet.
