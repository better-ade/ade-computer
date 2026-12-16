# PC23: the settings windows that run commands are refused

Status: **Done** (2026-12-16, the reviewer's gate on 9645bd9; record below). Approved by the owner, 2026-12-16: "yes
please" to a story that refuses Default Applications and Session and Startup, then "yes to all" to building it with all
four windows. Built 2026-12-16 by the developer.
Risk: **high** (the desktop tool's guard on what an agent can reach).
Verification: `bash tests/run.sh`. CI's `pull_request` run builds the image (`ADE_COMPUTER_IMAGE_TESTS=1`, amd64).
After: PC19 (pull request #25; the lines below are that branch's, commit 691b8cd).

## Why
PC19's reviewer (2026-12-16) found two more Xfce settings windows where a command can be typed, and tested both live.
The desktop tool lets an agent act on both:
- **Default Applications** (`xfce4-mime-settings`): a custom command for a file type.
- **Session and Startup** (`xfce4-session-settings`): an autostart command.

The contract allows this ("Not a wall"), but they are the same kind as the shortcut and launcher editors PC19 refuses.

Two more of the same kind, added by the coordinator and approved with the rest:
- **Settings Manager** (`xfce4-settings-manager`): it shows the settings dialogs inside its own window. Its Keyboard
  page is then the shortcut editor under another program's name. Seen live in the build (below): true.
- **Settings Editor** (`xfce4-settings-editor`): it writes any setting, a shortcut's command among them.

## The change
`image/desktop-mcp.py:28-32`
```
# the programs whose windows run commands, by their program's name or their window's class (lower case)
# (exo-desktop-item-edit: a launcher's command; xfce4-keyboard-settings: a shortcut's command)
SHELLS = {"xfce4-terminal", "better-terminal", "codium", "vscodium", "code", "putty", "xfce4-appfinder",
          "xterm", "uxterm", "gnome-terminal-server", "x-terminal-emulator", "exo-desktop-item-edit",
          "xfce4-keyboard-settings"}
```
```diff
 # the programs whose windows run commands, by their program's name or their window's class (lower case)
-# (exo-desktop-item-edit: a launcher's command; xfce4-keyboard-settings: a shortcut's command)
+# (exo-desktop-item-edit: a launcher's command; xfce4-keyboard-settings: a shortcut's command; xfce4-mime-settings:
+# an app's command; xfce4-session-settings: an autostart command; xfce4-settings-manager: those dialogs in its own
+# window; xfce4-settings-editor: any setting, a shortcut's command too)
 SHELLS = {"xfce4-terminal", "better-terminal", "codium", "vscodium", "code", "putty", "xfce4-appfinder",
           "xterm", "uxterm", "gnome-terminal-server", "x-terminal-emulator", "exo-desktop-item-edit",
-          "xfce4-keyboard-settings"}
+          "xfce4-keyboard-settings", "xfce4-mime-settings", "xfce4-session-settings", "xfce4-settings-manager",
+          "xfce4-settings-editor"}
```

`tests/desktop_mcp_unit.py:257-258` (`no_command_windows`)
```
                         ("exo-desktop-item-edit", ("exo-desktop-item-edit", "Exo-desktop-item-edit")),
                         ("xfce4-keyboard-settings", ("xfce4-keyboard-settings", "Xfce4-keyboard-settings"))):
```
```diff
                          ("exo-desktop-item-edit", ("exo-desktop-item-edit", "Exo-desktop-item-edit")),
-                         ("xfce4-keyboard-settings", ("xfce4-keyboard-settings", "Xfce4-keyboard-settings"))):
+                         ("xfce4-keyboard-settings", ("xfce4-keyboard-settings", "Xfce4-keyboard-settings")),
+                         ("xfce4-mime-settings", ("xfce4-mime-settings", "Xfce4-mime-settings")),
+                         ("xfce4-session-settings", ("xfce4-session-settings", "Xfce4-session-settings")),
+                         ("xfce4-settings-manager", ("xfce4-settings-manager", "Xfce4-settings-manager")),
+                         ("xfce4-settings-editor", ("xfce4-settings-editor", "Xfce4-settings-editor"))):
```

`tests/desktop_scenes.py:402-403` (`scene_shells`)
```
    launch["launcher editor"] = "exo-desktop-item-edit --create-new /tmp/pc19-launchers"
    launch["shortcut settings"] = "xfce4-keyboard-settings"
```
```diff
     launch["launcher editor"] = "exo-desktop-item-edit --create-new /tmp/pc19-launchers"
     launch["shortcut settings"] = "xfce4-keyboard-settings"
+    launch["default applications"] = "xfce4-mime-settings"
+    launch["session and startup"] = "xfce4-session-settings"
+    launch["settings editor"] = "xfce4-settings-editor"
+    launch["settings manager"] = "xfce4-settings-manager"
+    # the shortcut editor shown inside the Settings Manager's window, as a click on its Keyboard icon shows it
+    # (-d or --dialog takes the name of the dialog's .desktop file)
+    launch["keyboard in the settings manager"] = "xfce4-settings-manager --dialog=xfce-keyboard-settings"
```
As built, the scene also checks that the Keyboard page is really inside the Settings Manager's window (a window of
class `xfce4-keyboard-settings` among its children) before it acts, so a `--dialog` that stopped working fails the
scene rather than testing the overview page. The tool's header comment (check 2) names the settings windows too.

`.ade/context/computer.md:167-169`
```
  2. no window that can run commands: `xfce4-terminal`, `better-terminal`, `codium`/`vscodium`/`code`, `putty`,
     `xfce4-appfinder` (the Run dialog), `xterm`, `exo-desktop-item-edit` (a launcher's command),
     `xfce4-keyboard-settings` (a shortcut's command), by program or window class, even when named;
```
```diff
   2. no window that can run commands: `xfce4-terminal`, `better-terminal`, `codium`/`vscodium`/`code`, `putty`,
      `xfce4-appfinder` (the Run dialog), `xterm`, `exo-desktop-item-edit` (a launcher's command),
-     `xfce4-keyboard-settings` (a shortcut's command), by program or window class, even when named;
+     `xfce4-keyboard-settings` (a shortcut's command), `xfce4-mime-settings` (an app's command),
+     `xfce4-session-settings` (an autostart command), `xfce4-settings-manager` (those dialogs in its own window),
+     `xfce4-settings-editor` (any setting), by program or window class, even when named;
```

`README.md:156-157`
```
really there; the window does not run commands (terminals, the ADE terminal, VSCodium, PuTTY, the Run dialog, the
launcher and shortcut editors: use Bash); the mouse has not moved since the last screenshot (your hand wins); and no
```
```diff
 really there; the window does not run commands (terminals, the ADE terminal, VSCodium, PuTTY, the Run dialog, the
-launcher and shortcut editors: use Bash); the mouse has not moved since the last screenshot (your hand wins); and no
+launcher and shortcut editors, Default Applications, Session and Startup, the Settings Manager and the Settings Editor:
+use Bash); the mouse has not moved since the last screenshot (your hand wins); and no
```

## Acceptance criteria
1. **no_command_windows_logic** (`tests/desktop_mcp_unit.py`): a window of each of the four, found by program or by
   class, is refused for `click`, `drag`, `scroll`, `type` and `key`, even when the act names it; nothing is sent.
2. **no_command_windows** (`tests/desktop_scenes.py`, in the image): each of the four opened as the person would, and
   the Settings Manager open on its Keyboard page. Every act on each is refused and nothing typed reaches it.
3. **desktop_tool_listed** (`tests/test_static.sh`): the README and `.ade/context/computer.md` name the four windows.

## Found in the image (build, 2026-12-16)
Seen in ghcr.io/better-ade/computer:0.1.9 (arm64; xfce4-settings 4.18.4, xfce4-session 4.18.3) with PC19's packages
and the tool added, on display :1:
- All four programs are in the image and each opens its own window, named by program and class as the tool sees it:
  "Default Applications" (`xfce4-mime-settings`), "Session and Startup" (`xfce4-session-settings`), "Settings Editor"
  (`xfce4-settings-editor`), "Settings" (`xfce4-settings-manager`).
- **The Settings Manager does embed its dialogs.** `xfce4-settings-manager --dialog=xfce-keyboard-settings` starts
  `xfce4-keyboard-settings --socket-id=<id>` as its child; the Keyboard page is an XEmbed window (class
  `xfce4-keyboard-settings`) inside the Settings Manager's own window, titled "Keyboard". The tool, before this change,
  named both the window at its centre and the window with the keyboard `xfce4-settings-manager`, and let every act
  through: the shortcut editor was reachable under the Settings Manager's name.
- **The option:** `xfce4-settings-manager --help` lists `-d, --dialog  Settings dialog to show`. Its value is the
  dialog's `.desktop` name without the suffix, so `--dialog=xfce-keyboard-settings` (from
  `/usr/share/applications/xfce-keyboard-settings.desktop`) is right as written.
- A second `xfce4-settings-manager` opens a second window (it does not hand over to the first), so the scene can open
  the plain Settings Manager and then the one on its Keyboard page.

## Not in this story
- PC19's low findings: one combination such as `x+t+e+r+m+Return` gets one check; very deep JSON nesting ends the
  server; `ISO_Level3_Shift` and `Mode_switch` are not in the held keys; a long type run is one xdotool call; a garbled
  lock file makes every call fail.
- Thunar's custom actions (Edit, then Configure custom actions, takes a command). Not tested live. Refusing the
  whole file manager is a larger choice, so it needs its own story.
- The hub's switch and prompts (V8).

## Verification record
- 2026-12-16, the reviewer, on 9645bd9. The gate, `bash tests/run.sh`, exit 0:
  ```
  ok    test_desktop_mcp.sh: 11 ran, 8 skipped
  ok    test_image.sh: 0 ran, 17 skipped
  ok    test_launcher.sh: 20 ran, 2 skipped
  ok    test_publish.sh: 5 ran, 0 skipped
  ok    test_schedules.sh: 9 ran, 0 skipped
  ok    test_static.sh: 17 ran, 0 skipped
  ok
  ```
  The image half is skipped there. The amd64 image run is CI's, on the pull request; it must read pass before the merge.
- The scenes, all 8 criteria, passed on arm64 in a throwaway image (ghcr.io/better-ade/computer:0.1.9 plus xdotool,
  scrot, python3-pil and this `desktop-mcp.py`, built on `desktop-linux`), removed after: `tests/test_desktop_mcp.sh`
  with `ADE_COMPUTER_IMAGE_TESTS=1`, every line ok. The shells scene gave 74 pass and 0 FAIL, and the Keyboard page was
  inside the Settings Manager's window (`['xfce4-keyboard-settings']`).
- Each criterion's test fails without the fix:
  - `no_command_windows_logic`: fails with the four names taken out of `SHELLS`, and with each one alone taken out (4
    of 4).
  - `no_command_windows`: the shells scene with 691b8cd's tool fails 25 checks. Every act on the four windows, and on
    the Keyboard page inside the Settings Manager, goes through.
  - `desktop_tool_listed`: fails with README.md and `.ade/context/computer.md` as at 691b8cd (8 lines), and with the
    README alone (4).
- Review (high): the thorough review of the diff and one adversarial pass, live. No material flaw. A dialog these
  programs open in a window of its own belongs to the same program and is refused. Seen live: Session and Startup's
  "Add application", opened from the page inside the Settings Manager, is refused as `xfce4-session-settings`.
  Open, not blocking (outside the four, under the "Not a wall" line of `.ade/context/computer.md`):
  - medium: Default Applications' chooser runs under another program, `xfce4-mime-helper`. The image sets no Mail
    Reader (helpers.rc names thunderbird, which is not installed). So Applications, then Mail Reader, opens "Choose
    Preferred Application". Its "Other..." takes a command, and OK runs it at once and keeps it as the Mail Reader. Six
    acts, each naming its app (xfce4-panel twice, xfce4-mime-helper four times), ran `touch`, and a later click on Mail
    Reader ran it again (live). Naming `xfce4-mime-helper` in check 2 is a small follow-up.
  - low: the scene's "nothing typed reached it" line cannot fail for a settings window, because typing `touch ...`
    into one makes no file. The refusal checks before it carry the criterion.
  - low: `desktop_tool_listed` finds the four names anywhere in `.ade/context/computer.md`, not only on check 2's line.
  - Outside Xfce's settings, not tested live: Thunar's "Open With Other Application" also takes a custom command (for
    the Thunar story, with custom actions), and LibreOffice's Basic macros can call `Shell`.
