# PC24: the Choose Preferred Application window is refused

Status: **Done** (2026-12-16, the reviewer's gate on d57a6e3; record below). Approved by the owner, 2026-12-16: "yes
please" to a story that refuses the "Choose Preferred Application" window, then "continue" and "yes" to building it.
Built 2026-12-16 by the developer.
Risk: **high** (the desktop tool's guard on what an agent can reach).
Verification: `bash tests/run.sh`. CI's `pull_request` run builds the image (`ADE_COMPUTER_IMAGE_TESTS=1`, amd64).
After: PC23 (merged in #29, 3f78a0a; the lines below are main's at that commit).

## Why
PC23's reviewer (2026-12-16) reached a window that runs a typed command, using the desktop tool alone. Every act named
its app:
- The image's Mail Reader is thunderbird (helpers.rc), which is not installed.
- So the panel's Applications menu, then Mail Reader, opens "Choose Preferred Application". That window belongs to
  `xfce4-mime-helper`, not to Default Applications (`xfce4-mime-settings`), which PC23 refuses.
- Its "Other..." takes a command. OK runs it at once and saves it as the Mail Reader, so a later click on Mail Reader
  runs it again.

The reviewer ran it live: six acts (xfce4-panel twice, xfce4-mime-helper four times) ran `touch`. Only the Mail Reader
route was tried.

## The change
`image/desktop-mcp.py:29-36`
```
# the programs whose windows run commands, by their program's name or their window's class (lower case)
# (exo-desktop-item-edit: a launcher's command; xfce4-keyboard-settings: a shortcut's command; xfce4-mime-settings:
# an app's command; xfce4-session-settings: an autostart command; xfce4-settings-manager: those dialogs in its own
# window; xfce4-settings-editor: any setting, a shortcut's command too)
SHELLS = {"xfce4-terminal", "better-terminal", "codium", "vscodium", "code", "putty", "xfce4-appfinder",
          "xterm", "uxterm", "gnome-terminal-server", "x-terminal-emulator", "exo-desktop-item-edit",
          "xfce4-keyboard-settings", "xfce4-mime-settings", "xfce4-session-settings", "xfce4-settings-manager",
          "xfce4-settings-editor"}
```
```diff
 # an app's command; xfce4-session-settings: an autostart command; xfce4-settings-manager: those dialogs in its own
-# window; xfce4-settings-editor: any setting, a shortcut's command too)
+# window; xfce4-settings-editor: any setting, a shortcut's command too; xfce4-mime-helper: "Choose Preferred
+# Application", an app's command, run at once)
 SHELLS = {"xfce4-terminal", "better-terminal", "codium", "vscodium", "code", "putty", "xfce4-appfinder",
           "xterm", "uxterm", "gnome-terminal-server", "x-terminal-emulator", "exo-desktop-item-edit",
           "xfce4-keyboard-settings", "xfce4-mime-settings", "xfce4-session-settings", "xfce4-settings-manager",
-          "xfce4-settings-editor"}
+          "xfce4-settings-editor", "xfce4-mime-helper"}
```

`tests/desktop_mcp_unit.py:253-256` (`no_command_windows`)
```
    # PC23: the settings windows that take a command, each by program and class, by program alone and by class alone
    settings = [(n, c) for p in ("xfce4-mime-settings", "xfce4-session-settings", "xfce4-settings-manager",
                                 "xfce4-settings-editor")
                for n, c in ((p, (p, p.capitalize())), (p, ()), ("python3.12", (p, p.capitalize())))]
```
```diff
-    # PC23: the settings windows that take a command, each by program and class, by program alone and by class alone
+    # PC23, PC24: the settings windows that take a command, each by program and class, by program alone and by class
+    # alone
     settings = [(n, c) for p in ("xfce4-mime-settings", "xfce4-session-settings", "xfce4-settings-manager",
-                                 "xfce4-settings-editor")
+                                 "xfce4-settings-editor", "xfce4-mime-helper")
                 for n, c in ((p, (p, p.capitalize())), (p, ()), ("python3.12", (p, p.capitalize())))]
```

`tests/desktop_scenes.py:418-421` (`scene_shells`)
```
    launch["settings manager"] = "xfce4-settings-manager"
    # the shortcut editor shown inside the Settings Manager's window, as a click on its Keyboard icon shows it
    # (-d or --dialog takes the name of the dialog's .desktop file)
    launch["keyboard in the settings manager"] = "xfce4-settings-manager --dialog=xfce-keyboard-settings"
```
```diff
     launch["keyboard in the settings manager"] = "xfce4-settings-manager --dialog=xfce-keyboard-settings"
+    # PC24: "Choose Preferred Application", as the panel's Mail Reader opens it when the mail reader is not installed
+    launch["choose preferred application"] = "xfce4-mime-helper --launch MailReader"
```
- **The command is a guess.** The builder checks in the image that `xfce4-mime-helper --launch MailReader` opens the
  chooser. If it does not, the scene opens the chooser from the panel's Applications menu, as the reviewer did.
- **One more check for this window:** after the acts, the user's `~/.config/xfce4/helpers.rc` is unchanged, so no
  command was saved as the Mail Reader. A typed `touch` alone cannot show this, because the chooser runs nothing until
  "Other..." and OK.

`.ade/context/computer.md:170-171`
```
     `xfce4-session-settings` (an autostart command), `xfce4-settings-manager` (those dialogs in its own window),
     `xfce4-settings-editor` (any setting), by program or window class, even when named;
```
```diff
      `xfce4-session-settings` (an autostart command), `xfce4-settings-manager` (those dialogs in its own window),
-     `xfce4-settings-editor` (any setting), by program or window class, even when named;
+     `xfce4-settings-editor` (any setting), `xfce4-mime-helper` ("Choose Preferred Application", an app's command),
+     by program or window class, even when named;
```

`README.md:156-158`
```
really there; the window does not run commands (terminals, the ADE terminal, VSCodium, PuTTY, the Run dialog, the
launcher and shortcut editors, Default Applications, Session and Startup, the Settings Manager and the Settings Editor:
use Bash); the mouse has not moved since the last screenshot (your hand wins); and no
```
```diff
 really there; the window does not run commands (terminals, the ADE terminal, VSCodium, PuTTY, the Run dialog, the
-launcher and shortcut editors, Default Applications, Session and Startup, the Settings Manager and the Settings Editor:
-use Bash); the mouse has not moved since the last screenshot (your hand wins); and no
+launcher and shortcut editors, Default Applications and its Choose Preferred Application window, Session and Startup,
+the Settings Manager and the Settings Editor: use Bash); the mouse has not moved since the last screenshot (your hand
+wins); and no
```
(The rest of the paragraph is reflowed.)

`tests/test_static.sh:416-419` (`desktop_tool_listed`)
```
  # PC23: the settings windows that take a command are named where the windows that run commands are
  for n in xfce4-mime-settings xfce4-session-settings xfce4-settings-manager xfce4-settings-editor; do
    grep -q "\`$n\`" "$C" || fail "$C does not name the window $n"; done
  for n in 'Default Applications' 'Session and Startup' 'the Settings Manager' 'the Settings Editor'; do
```
```diff
-  # PC23: the settings windows that take a command are named where the windows that run commands are
-  for n in xfce4-mime-settings xfce4-session-settings xfce4-settings-manager xfce4-settings-editor; do
+  # PC23, PC24: the settings windows that take a command are named where the windows that run commands are
+  for n in xfce4-mime-settings xfce4-session-settings xfce4-settings-manager xfce4-settings-editor xfce4-mime-helper; do
     grep -q "\`$n\`" "$C" || fail "$C does not name the window $n"; done
-  for n in 'Default Applications' 'Session and Startup' 'the Settings Manager' 'the Settings Editor'; do
+  for n in 'Default Applications' 'Choose Preferred Application' 'Session and Startup' 'the Settings Manager' \
+    'the Settings Editor'; do
```

`CHANGELOG.md:7-8` (under Unreleased)
```
- `ade-desktop-mcp` also refuses Default Applications, Session and Startup, the Settings Manager and the Settings
  Editor: each can set a command (PC23).
```
```diff
 - `ade-desktop-mcp` also refuses Default Applications, Session and Startup, the Settings Manager and the Settings
   Editor: each can set a command (PC23).
+- `ade-desktop-mcp` also refuses "Choose Preferred Application" (`xfce4-mime-helper`), which runs the command it is
+  given at once (PC24).
```

## Acceptance criteria
1. **no_command_windows_logic** (`tests/desktop_mcp_unit.py`): an `xfce4-mime-helper` window, found by program and
   class, by program alone or by class alone, is refused for `click`, `drag`, `scroll`, `type` and `key`, even when
   the act names it. Nothing is sent.
2. **no_command_windows** (`tests/desktop_scenes.py`, in the image): "Choose Preferred Application" is opened as the
   panel's Mail Reader opens it. Every act on it is refused, and `~/.config/xfce4/helpers.rc` is unchanged after.
3. **desktop_tool_listed** (`tests/test_static.sh`): the README and `.ade/context/computer.md` name the window.

## Found in the image (build, 2026-12-16)
Seen in ghcr.io/better-ade/computer:0.1.9 (arm64; xfce4-settings 4.18.4, exo-utils 4.18.0) with xdotool, scrot,
python3-pil and the tool added, on display :1:
- **The story's command is right.** `xfce4-mime-helper --launch MailReader` opens "Choose Preferred Application" at
  once. The tool names it `xfce4-mime-helper`, class `xfce4-mime-helper` (`Xfce4-mime-helper`). The panel's Mail Reader
  (`xfce4-mail-reader.desktop`, `Exec=exo-open --launch MailReader %u`) starts the same
  `/usr/bin/xfce4-mime-helper --launch MailReader` and the same window, so the scene uses the story's command. Before
  it acts, the scene checks that the new window is `xfce4-mime-helper`'s and titled "Choose Preferred Application".
- thunderbird is named only in the system's `/etc/xdg/xfce4/helpers.rc`. A new computer has no
  `~/.config/xfce4/helpers.rc`, so the scene checks that it is still absent (or as it was) after the acts.
- **Where a command is kept** (driven with xdotool directly, not through the tool): "Other..." opens "Choose a custom
  Mail Reader", with a field for the command. Its OK writes `MailReader=custom-MailReader` to
  `~/.config/xfce4/helpers.rc` at once, before the chooser's own OK, and the command to
  `~/.local/share/xfce4/helpers/custom-MailReader.desktop` (`X-XFCE-Commands=touch /tmp/pc24-live`). The chooser's OK
  then ran it.
- **The old tool let the scene's own acts save a command.** With main's tool (3f78a0a), the scene's five acts on the
  chooser (a click at its centre, a scroll, a drag, typing `touch /tmp/pc19-ran-<n>` and a line break, Return) all
  went through and left `MailReader=custom-MailReader` in helpers.rc. The typed file had not appeared a second later.

## Not in this story
- Giving the image a working Mail Reader, for example pointing helpers.rc at an installed app. That closes one route
  to the chooser, not the chooser itself.
- PC23's two low test notes:
  - the scene's "nothing typed reached it" check cannot fail for a settings window;
  - `desktop_tool_listed` accepts the names anywhere in `.ade/context/computer.md`.
- Thunar's "Open With Other Application" and its custom actions, which also take a command. These need one Thunar
  story.
- LibreOffice's Basic macros, which can call `Shell`.
- PC19's low findings, and the hub's switch and prompts (V8).

## Verification record
- 2026-12-16, the reviewer, on d57a6e3. The gate, `bash tests/run.sh`, exit 0:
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
  scrot, python3-pil and this `desktop-mcp.py`, built on `desktop-linux`), removed after: a copy of
  `tests/test_desktop_mcp.sh` that skips the build, with `ADE_COMPUTER_IMAGE_TESTS=1`, every line ok. The shells scene
  gave 82 pass and 0 FAIL. The chooser was open as `xfce4-mime-helper: 'Choose Preferred Application'` before the acts,
  each of the five acts was refused ("xfce4-mime-helper runs commands: use Bash. Nothing was sent"), and helpers.rc was
  still absent after.
- Each criterion's test fails without the fix:
  - `no_command_windows_logic`: fails with 3f78a0a's tool (no `xfce4-mime-helper` in `SHELLS`), and with each new case
    alone: by program and class, by program alone, by class alone (3 of 3).
  - `no_command_windows`: PC24's shells scene with 3f78a0a's tool gives 76 pass and 6 FAIL. All five acts on the chooser
    go through, and they leave `MailReader=custom-MailReader` in helpers.rc.
  - `desktop_tool_listed`: fails with README.md and `.ade/context/computer.md` as at 3f78a0a (2 lines), and with the
    README alone (1).
- Review (high): the thorough review of the diff and one adversarial pass, live. No material flaw.
  - Every window of the program is refused, for all five acts, even when named. Seen live, opened by the person: the
    chooser, its menu (a popup), "Choose a custom Mail Reader" from "Other...", and that dialog's "Select application"
    file chooser.
  - No other way in under another name was found. In the image, only `xfce4-mime-helper` holds the chooser
    ("Choose Preferred Application"). Its custom dialog is also in `xfce4-mime-settings`, refused since PC23.
    `libexo-2` starts `xfce4-mime-helper` as its own process.
  - The other preferred-application types (WebBrowser, FileManager, TerminalEmulator) run the same program, so they are
    refused too. In this image only the Mail Reader's program is missing: the system helpers.rc names
    debian-sensible-browser (chromium), debian-x-terminal-emulator (xfce4-terminal) and thunar, which are all there.
  Open, not blocking:
  - low: the scene's end-state check reads only `~/.config/xfce4/helpers.rc`. That is enough here: the home starts
    with no helpers.rc, and the custom dialog's OK writes helpers.rc at once. It would not be enough for a home that
    already names a custom Mail Reader. Seen live: a second save in the same chooser changed
    `custom-MailReader.desktop` to `touch /tmp/pc24-second`, and helpers.rc stayed byte for byte the same. The
    refusal checks carry the criterion.
  - Also seen: the chooser's Cancel leaves an empty helpers.rc but keeps `custom-MailReader.desktop` and its command.
  - Outside this story, as listed above: Thunar's "Open With Other Application" and custom actions, and LibreOffice's
    Basic macros.
