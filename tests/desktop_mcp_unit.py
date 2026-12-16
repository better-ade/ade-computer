"""PC19 without Docker: the parts of image/desktop-mcp.py that decide, with a fake desktop, a fake xdotool and a fake
screenshot. One line per acceptance criterion: `ok   <criterion>_logic` or `FAIL <criterion>_logic: <why>`. The same
criteria run for real in the image (tests/desktop_scenes.py, ADE_COMPUTER_IMAGE_TESTS=1)."""
import base64, importlib.machinery, importlib.util, io, json, os, stat, sys, tempfile, traceback

here = os.path.dirname(os.path.abspath(__file__))
path = os.path.join(here, "..", "image", "desktop-mcp.py")


def load():
    loader = importlib.machinery.SourceFileLoader("desktop_mcp", path)
    mod = importlib.util.module_from_spec(importlib.util.spec_from_loader("desktop_mcp", loader))
    loader.exec_module(mod)
    return mod


m = load()

FAILS = []


class Img:
    """A stand-in for a PIL image: its size, and what was done to it."""
    def __init__(self, size, done=()):
        self.size, self.done = size, list(done)

    def resize(self, size, *_):
        return Img(size, self.done + [("resize", size)])

    def crop(self, box):
        return Img((box[2] - box[0], box[3] - box[1]), self.done + [("crop", box)])

    def save(self, f, fmt):
        f.write(json.dumps({"fmt": fmt, "size": self.size, "done": self.done}).encode())


class Desk:
    """A fake desktop: windows are (app, classes, x0, y0, x1, y1), the topmost first."""
    def __init__(self, size=(1600, 900), wins=(), focus=("xev", ("xev", "Xev"))):
        self.w, self.h = size
        self.wins, self.focus, self.at = list(wins), focus, (10, 10)
        self.opened = None

    def size(self):
        return self.w, self.h

    def pointer(self):
        return self.at

    def app_at(self, x, y):
        for app, classes, x0, y0, x1, y1 in self.wins:
            if x0 <= x < x1 and y0 <= y < y1:
                return app, classes
        return "xfdesktop", ("xfdesktop", "Xfdesktop")

    def focused_app(self):
        if self.focus is None:
            raise m.Refused("no window has the keyboard")
        return self.focus

    def windows(self):
        return [{"app": a, "title": f"{a} window", "hidden": False} for a, *_ in self.wins]

    def keysym_ok(self, name):
        # as XStringToKeysym: a keysym's name, or its number (0x74) or Unicode code point (U0074)
        hexd = "0123456789abcdefABCDEF"
        return (name in {"a", "s", "t", "Return", "Escape", "Tab", "F2", "eacute", "Undo", "Alt_L", "Control_L", "Super_L"}
                or (name[:2] == "0x" and len(name) > 2 and all(c in hexd for c in name[2:]))
                or (name[:1] == "U" and len(name) > 1 and all(c in hexd for c in name[1:])))


class Run:
    """A fake xdotool: records argv and stdin; moves the fake pointer as a mousemove would."""
    def __init__(self, desk, code=0):
        self.calls, self.desk, self.code = [], desk, code

    def __call__(self, argv, input=None, env=None):
        self.calls.append((list(argv), input, dict(env or {})))
        if "mousemove" in argv:
            i = len(argv) - 1 - argv[::-1].index("mousemove")
            self.desk.at = (int(argv[i + 1]), int(argv[i + 2]))
        return self.code


def server(desk=None, state=None, clock=None, idle=300, code=0):
    desk = desk or Desk(wins=[("xev", ("xev", "Xev"), 0, 0, 1600, 900)])
    run = Run(desk, code)
    s = m.Server(desk, run=run, grab=lambda: Img(desk.size()), state=state or tempfile.mkdtemp(),
                 now=clock or (lambda: 1000.0), idle=idle)
    return s, desk, run


def call(s, name, **args):
    r = s.handle({"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": name, "arguments": args}})
    res = r["result"]
    text = " ".join(c.get("text", "") for c in res["content"] if c["type"] == "text")
    return res.get("isError", False), text, res


def shot(s):
    err, text, res = call(s, "screenshot")
    assert not err, f"screenshot refused: {text}"
    img = [c for c in res["content"] if c["type"] == "image"]
    assert img and img[0]["mimeType"] == "image/png", "no PNG image in the answer"
    return json.loads(base64.b64decode(img[0]["data"]))


def test(name):
    def wrap(f):
        try:
            f()
            print(f"ok   {name}_logic")
        except Exception as e:  # noqa: BLE001 - one line per criterion, whatever broke
            FAILS.append(name)
            print(f"FAIL {name}_logic: {e!r}")
            traceback.print_exc(limit=3, file=sys.stdout)
        return f
    return wrap


@test("desktop_tool_only_here")
def _():
    import contextlib
    t = tempfile.mkdtemp()
    m.MARK = os.path.join(t, "no-marker")
    err = io.StringIO()
    with contextlib.redirect_stderr(err):
        try:
            m.main([])
            raise AssertionError("it started without the marker")
        except SystemExit as e:
            assert e.code == 1, f"exit {e.code}, not 1"
    lines = err.getvalue().splitlines()
    assert len(lines) == 1 and "ADE Computer" in lines[0], f"not one clear line: {lines}"
    # the marker is there, the display does not answer: one line, exit 1; DISPLAY says another one, and changes nothing
    open(m.MARK, "w").close()
    opened = []

    class NoX:
        def __init__(self, display):
            opened.append(display)
            raise m.NoDisplay(display)
    m.X11, saved = NoX, m.X11
    os.environ["DISPLAY"] = ":0"
    err = io.StringIO()
    with contextlib.redirect_stderr(err):
        try:
            m.main([])
            raise AssertionError("it started without a display")
        except SystemExit as e:
            assert e.code == 1, f"exit {e.code}, not 1"
    m.X11 = saved
    lines = err.getvalue().splitlines()
    assert len(lines) == 1 and ":1" in lines[0], f"not one line naming :1: {lines}"
    assert opened == [":1"], f"it opened {opened}, not :1 alone"
    # every program it runs is given :1 too, whatever DISPLAY says
    s, desk, run = server()
    shot(s)
    call(s, "click", app="xev", x=5, y=5)
    assert run.calls and all(env.get("DISPLAY") == ":1" for _, _, env in run.calls), "xdotool not given DISPLAY=:1"
    assert m.MARK != "" and m.DISPLAY == ":1"


@test("screenshot_fits")
def _():
    assert m.scaled(1600, 900) == (1429, 804), m.scaled(1600, 900)
    assert m.scaled(2560, 1440) == (1429, 804), m.scaled(2560, 1440)
    assert m.scaled(900, 1600) == (804, 1429), m.scaled(900, 1600)
    assert m.scaled(1024, 768) == (1024, 768), "a small desktop is not left as it is"
    for w, h in ((1600, 900), (2560, 1440), (900, 1600), (3840, 2160), (1920, 1080), (1280, 1024), (3000, 600), (5000, 300)):
        ws, hs = m.scaled(w, h)
        assert max(ws, hs) <= 1568 and ws * hs <= 1_150_000, f"{w}x{h} -> {ws}x{hs} is too big"
        assert abs(ws / hs - w / h) <= max(w / h, h / w) * 2 / min(ws, hs), f"{w}x{h} -> {ws}x{hs} changes shape"
    for size in ((1600, 900), (2560, 1440), (900, 1600)):
        s, desk, run = server(Desk(size))
        got = shot(s)
        assert tuple(got["size"]) == m.scaled(*size) and got["fmt"] == "PNG", f"{size}: the screenshot is {got}"
        # zoom: a part of the last screenshot, at full size; at most the same limits
        err, text, res = call(s, "zoom", x=100, y=50, width=400, height=300)
        assert not err, text
        z = json.loads(base64.b64decode([c for c in res["content"] if c["type"] == "image"][0]["data"]))
        w, h = size
        ws, hs = m.scaled(w, h)
        assert ("resize", m.scaled(*size)) not in z["done"], "zoom scaled the area"
        assert abs(z["size"][0] - 400 * w / ws) <= 2 and abs(z["size"][1] - 300 * h / hs) <= 2, f"zoom gives {z['size']}"
        err, text, _ = call(s, "zoom", x=0, y=0, width=ws, height=hs)
        assert err and "smaller" in text, f"a zoom bigger than the limits is not refused: {text}"
    s, *_ = server()
    err, text, _ = call(s, "zoom", x=0, y=0, width=10, height=10)
    assert err and "screenshot" in text, "zoom before a screenshot is not refused"


@test("click_lands")
def _():
    for size in ((1600, 900), (2560, 1440), (900, 1600)):
        w, h = size
        desk = Desk(size, wins=[("xev", ("xev", "Xev"), 0, 0, w, h)])
        s, desk, run = server(desk)
        shot(s)
        ws, hs = m.scaled(w, h)
        for sx, sy in ((0, 0), (ws - 1, hs - 1), (ws // 3, hs // 2), (517, 311)):
            run.calls.clear()
            err, text, _ = call(s, "click", app="xev", x=sx, y=sy)
            assert not err, text
            argv = run.calls[0][0]
            rx, ry = int(argv[argv.index("mousemove") + 1]), int(argv[argv.index("mousemove") + 2])
            assert abs(rx - sx * w / ws) <= 2 and abs(ry - sy * h / hs) <= 2, f"{size}: ({sx},{sy}) lands at ({rx},{ry})"
            assert argv[0] == m.XDOTOOL and argv[-2:] == ["click", "1"], argv
        run.calls.clear()
        err, text, _ = call(s, "drag", app="xev", x=10, y=20, to_x=300, to_y=200)
        assert not err, text
        argv = run.calls[0][0]
        assert "mousedown" in argv and "mouseup" in argv, argv
        last = len(argv) - 1 - argv[::-1].index("mousemove")
        assert abs(int(argv[last + 1]) - 300 * w / ws) <= 2 and abs(int(argv[last + 2]) - 200 * h / hs) <= 2, argv
        run.calls.clear()
        err, text, _ = call(s, "scroll", app="xev", x=40, y=50, direction="down", amount=3)
        assert not err, text
        argv = run.calls[0][0]
        assert argv[-1] == "5" and "--repeat" in argv and argv[argv.index("--repeat") + 1] == "3", argv
        for bad in ({"x": ws, "y": 0}, {"x": -1, "y": 0}, {"x": 0, "y": hs}, {"x": "1", "y": 1}, {"x": True, "y": 1}):
            run.calls.clear()
            err, text, _ = call(s, "click", app="xev", **bad)
            assert err and not run.calls, f"the spot {bad} is not refused"


@test("act_names_its_app")
def _():
    desk = Desk(wins=[("xev", ("xev", "Xev"), 0, 0, 800, 900), ("otherapp", ("otherapp", "Otherapp"), 800, 0, 1600, 900)],
                focus=("otherapp", ("otherapp", "Otherapp")))
    s, desk, run = server(desk)
    shot(s)
    err, text, _ = call(s, "click", app="xev", x=1000, y=100)
    assert err and "otherapp" in text and not run.calls, f"a click on another app is not refused, naming it: {text}"
    err, text, _ = call(s, "type", app="xev", text="hello")
    assert err and "otherapp" in text and not run.calls, f"typing into another app is not refused: {text}"
    err, text, _ = call(s, "drag", app="xev", x=10, y=10, to_x=1000, to_y=10)
    assert err and "otherapp" in text and not run.calls, f"a drag that ends in another app is not refused: {text}"
    for args in ({}, {"app": ""}, {"app": "  "}, {"app": 7}):
        err, text, _ = call(s, "click", x=10, y=10, **args)
        assert err and "app" in text and not run.calls, f"an act without its app ({args}) is not refused: {text}"
    err, text, _ = call(s, "click", app="XEV", x=10, y=10)
    assert not err and run.calls, f"the app's name in other letters is refused: {text}"
    # a window whose program cannot be told is refused, whatever the act names
    desk.wins.insert(0, ("unknown", (), 0, 0, 100, 100))
    run.calls.clear()
    err, text, _ = call(s, "click", app="unknown", x=10, y=10)
    assert err and not run.calls, f"a window of an unknown program is not refused: {text}"


@test("no_command_windows")
def _():
    # PC23, PC24: the settings windows that take a command, each by program and class, by program alone and by class
    # alone
    settings = [(n, c) for p in ("xfce4-mime-settings", "xfce4-session-settings", "xfce4-settings-manager",
                                 "xfce4-settings-editor", "xfce4-mime-helper")
                for n, c in ((p, (p, p.capitalize())), (p, ()), ("python3.12", (p, p.capitalize())))]
    for app, classes in [("xfce4-terminal", ("xfce4-terminal", "Xfce4-terminal")), ("better-terminal", ()),
                         ("codium", ("vscodium", "VSCodium")), ("putty", ("putty", "Putty")),
                         ("xfce4-appfinder", ("xfce4-appfinder", "Xfce4-appfinder")), ("atril", ("xterm", "XTerm")),
                         ("python3.12", ("better-terminal", "Better-terminal")),
                         ("exo-desktop-item-edit", ("exo-desktop-item-edit", "Exo-desktop-item-edit")),
                         ("xfce4-keyboard-settings", ("xfce4-keyboard-settings", "Xfce4-keyboard-settings"))] + settings:
        desk = Desk(wins=[(app, classes, 0, 0, 1600, 900)], focus=(app, classes))
        s, desk, run = server(desk)
        shot(s)
        for tool, args in (("click", {"x": 5, "y": 5}), ("drag", {"x": 5, "y": 5, "to_x": 9, "to_y": 9}),
                           ("scroll", {"x": 5, "y": 5, "direction": "up"}), ("type", {"text": "touch /tmp/x\n"}),
                           ("key", {"keys": "Return"})):
            err, text, _ = call(s, tool, app=app, **args)
            assert err and "Bash" in text and not run.calls, f"{tool} on {app} {classes} is not refused: {text}"


@test("typed_text_is_private")
def _():
    t = tempfile.mkdtemp()
    s, desk, run = server(state=t)
    shot(s)
    text = '-n "it\'s" $(touch /tmp/pwned) `id` \\ \'q\'\nnaïve café über'
    err, out, _ = call(s, "type", app="xev", text=text)
    assert not err, out
    # xdotool 3.20160805 drops a newline (it finds \r for Return, not \n): each line is typed, Return between them
    t_ = [m.XDOTOOL, "type", "--clearmodifiers", "--file", "-"]
    ret = [m.XDOTOOL, "key", "--clearmodifiers", "Return"]
    first, second = text.split("\n")
    assert [(c[0], c[1]) for c in run.calls] == [(t_, first), (ret, None), (t_, second)], f"xdotool got {[c[:2] for c in run.calls]}"
    assert all("UTF-8" in c[2].get("LC_ALL", "") for c in run.calls), "xdotool is not given a UTF-8 locale"
    run.calls.clear()
    err, out, _ = call(s, "type", app="xev", text="a\r\n\nb\n")
    assert not err and [(c[0], c[1]) for c in run.calls] == [(t_, "a"), (ret, None), (ret, None), (t_, "b"), (ret, None)], \
        f"blank lines and CRLF: xdotool got {[c[:2] for c in run.calls]}"
    # the keyboard moving to another app between lines stops the rest, before the Return
    run.calls.clear()
    focus = iter([("xev", ("xev", "Xev"))] + [("xfce4-terminal", ("xfce4-terminal", "Xfce4-terminal"))] * 3)
    desk.focused_app = lambda: next(focus)
    err, out, _ = call(s, "type", app="xev", text="one\ntwo")
    assert err and "Bash" in out and "3 of 7 characters" in out and "nothing was sent" not in out.lower() \
        and [(c[0], c[1]) for c in run.calls] == [(t_, "one")], \
        f"typing went on in another app: {out} {[c[:2] for c in run.calls]}"
    del desk.focused_app
    log = os.path.join(t, "desktop.log")
    assert stat.S_IMODE(os.stat(log).st_mode) == 0o600, oct(os.stat(log).st_mode)
    body = open(log, encoding="utf-8").read()
    for piece in ("naïve", "pwned", "it's", "café", "$(", "-n"):
        assert piece not in body, f"the log holds the text ({piece!r}): {body}"
    line = next(x for x in body.splitlines() if " type " in x)
    assert " type " in line and "app=xev" in line and f"{len(text)} characters" in line, f"the log line is {line!r}"
    assert line[:4].isdigit() and "T" in line.split()[0], f"no time in {line!r}"
    # a log made by someone else with wider rights is narrowed again
    os.chmod(log, 0o644)
    call(s, "key", app="xev", keys="Return")
    assert stat.S_IMODE(os.stat(log).st_mode) == 0o600, "the log stays readable by others"
    # a refused act logs no key text the agent gave, and an app's name cannot make a line of its own
    before = open(log, encoding="utf-8").read().splitlines()
    for keys in ("hunter2-secret", "a hunter2-secret", "alt+F2 s a", "0x74 hunter2"):
        err, out, _ = call(s, "key", app="xev", keys=keys)
        assert err, f"the keys {keys!r} are not refused"
    forged = "xev\n2026-01-01T00:00:00Z key app=forged \x1b[2J" + "y" * 60
    err, out, _ = call(s, "click", app=forged, x=5, y=5)
    assert err, "a click naming another app is not refused"
    err, out, _ = call(s, "type", app=forged, text="hunter2")
    assert err, "typing naming another app is not refused"
    added = open(log, encoding="utf-8").read().splitlines()[len(before):]
    assert len(added) == 6, f"not one log line per act: {added}"
    for x in added:
        assert "hunter2" not in x and "alt+F2" not in x and "0x74" not in x, f"the log holds the agent's keys: {x!r}"
        assert x[:4].isdigit() and not x.startswith("2026-01-01T"), f"a forged log line: {x!r}"
        assert all(ch.isprintable() for ch in x), f"a control character in the log: {x!r}"
    for x in added[4:]:
        app_field = x.split(" app=", 1)[1]
        assert app_field.startswith("xev2026-01-01T") and len(app_field.split(" refused:")[0]) <= 40, \
            f"app is not cleaned and cut to 40 characters: {x!r}"
    # key: one combination at a time, checked, never anything xdotool would read as an option or a command
    run.calls.clear()
    err, out, _ = call(s, "key", app="xev", keys="Tab ctrl+s")
    assert not err and [c[0] for c in run.calls] == [[m.XDOTOOL, "key", "--clearmodifiers", "Tab"],
                                                       [m.XDOTOOL, "key", "--clearmodifiers", "ctrl+s"]], run.calls
    for bad in ("exec", "-h", "ctrl+exec", "a;b", "type", "", "ctrl++"):
        run.calls.clear()
        err, out, _ = call(s, "key", app="xev", keys=bad)
        assert err and not run.calls, f"the keys {bad!r} are not refused"
    run.calls.clear()
    err, out, _ = call(s, "type", app="xev", text="")
    assert err and not run.calls, "empty text is not refused"
    # a failed xdotool says so, without the text
    s2, desk2, run2 = server(state=t, code=1)
    shot(s2)
    err, out, _ = call(s2, "type", app="xev", text="secret-words")
    assert err and "secret" not in out, f"a failure is not reported, or shows the text: {out}"


XEV, TERM = ("xev", ("xev", "Xev")), ("xfce4-terminal", ("xfce4-terminal", "Xfce4-terminal"))


@test("key_each_combination")
def _():
    # the checks run again before every combination; one that holds ctrl, alt or super ends the act; no raw key codes
    s, desk, run = server()
    shot(s)
    k = lambda c: [m.XDOTOOL, "key", "--clearmodifiers", c]  # noqa: E731
    # the keyboard moves to a terminal after the first combination: the rest is not sent, and the answer says how much was
    focus = iter([XEV] + [TERM] * 5)
    desk.focused_app = lambda: next(focus)
    err, out, _ = call(s, "key", app="xev", keys="a s Return")
    assert err and "Bash" in out and "1 of 3 key combinations" in out and "nothing was sent" not in out.lower() \
        and [c[0] for c in run.calls] == [k("a")], f"keys went on in a terminal: {out} {[c[:2] for c in run.calls]}"
    del desk.focused_app
    # the person moves the mouse after the first combination: the rest is not sent
    run.calls.clear()
    at = desk.at
    moves = iter([at] + [(400, 400)] * 5)
    desk.pointer = lambda: next(moves)
    err, out, _ = call(s, "key", app="xev", keys="a s")
    assert err and "moved" in out and "1 of 2 key combinations" in out and [c[0] for c in run.calls] == [k("a")], \
        f"keys went on after the person moved the mouse: {out} {[c[:2] for c in run.calls]}"
    del desk.pointer
    desk.at = at
    # xdotool fails on the second: the answer says one was sent
    run.calls.clear()
    s.run = lambda argv, input=None, env=None: (run(argv, input, env), 1 if len(run.calls) > 1 else 0)[1]
    err, out, _ = call(s, "key", app="xev", keys="a s Return")
    assert err and "1 of 3 key combinations" in out and len(run.calls) == 2, f"a failure part-way: {out} {[c[:2] for c in run.calls]}"
    s.run = run
    # a combination that holds ctrl, alt or super can open or switch windows: it must be the act's last, else nothing is sent
    for keys in ("alt+F2 t", "alt+Tab a s Return", "ctrl+s Return", "super+a a", "Alt_L a", "Control_L+a a",
                 "Super_L Return", "meta+a a", "CTRL+s a", "shift+ctrl+s a"):
        run.calls.clear()
        err, out, _ = call(s, "key", app="xev", keys=keys)
        assert err and "nothing was sent" in out.lower() and not run.calls, f"keys after ctrl, alt or super are sent: {keys!r} {out}"
    run.calls.clear()
    err, out, _ = call(s, "key", app="xev", keys="a ctrl+s")
    assert not err and [c[0] for c in run.calls] == [k("a"), k("ctrl+s")], f"ctrl+s as the last combination: {out} {[c[:2] for c in run.calls]}"
    run.calls.clear()
    err, out, _ = call(s, "key", app="xev", keys="shift+a Tab Return")
    assert not err and len(run.calls) == 3, f"shift ends an act: {out}"
    # keys are written as names, never as codes
    for bad in ("0x74", "U0074", "ctrl+0x74", "a 0x74", "U20AC", "0X74", "28"):
        run.calls.clear()
        err, out, _ = call(s, "key", app="xev", keys=bad)
        assert err and not run.calls, f"the key code {bad!r} is not refused: {out}"
    run.calls.clear()
    err, out, _ = call(s, "key", app="xev", keys="Undo t")
    assert not err and len(run.calls) == 2, f"a key name that starts with U is refused: {out}"


@test("type_each_line_break")
def _():
    # a line break (\r\n, \r or \n) is a Return and a tab a Tab, each pressed alone, each after the checks again
    s, desk, run = server()
    shot(s)
    t_ = [m.XDOTOOL, "type", "--clearmodifiers", "--file", "-"]
    ret = [m.XDOTOOL, "key", "--clearmodifiers", "Return"]
    tab = [m.XDOTOOL, "key", "--clearmodifiers", "Tab"]
    err, out, _ = call(s, "type", app="xev", text="a\rb\tc\r\n")
    assert not err and [(c[0], c[1]) for c in run.calls] == [(t_, "a"), (ret, None), (t_, "b"), (tab, None), (t_, "c"),
                                                              (ret, None)], f"\\r and \\t: xdotool got {[c[:2] for c in run.calls]}"
    # the keyboard moves to a terminal: no Return or Tab is pressed after it, and the answer says what was typed
    for text, good, calls, said in (("one\ntwo", 1, [(t_, "one")], "the first 3 of 7 characters"),
                                    ("one\rtwo", 1, [(t_, "one")], "the first 3 of 7 characters"),
                                    ("one\ttwo", 1, [(t_, "one")], "the first 3 of 7 characters"),
                                    ("one\r\ntwo", 1, [(t_, "one")], "the first 3 of 8 characters"),
                                    ("one\ntwo", 2, [(t_, "one"), (ret, None)], "the first 4 of 7 characters")):
        run.calls.clear()
        focus = iter([XEV] * good + [TERM] * 5)
        desk.focused_app = lambda: next(focus)
        err, out, _ = call(s, "type", app="xev", text=text)
        assert err and "Bash" in out and said in out and "nothing was sent" not in out.lower() \
            and [(c[0], c[1]) for c in run.calls] == calls, f"{text!r} went on in a terminal: {out} {[c[:2] for c in run.calls]}"
        if (ret, None) in calls:
            assert "1 Return" in out, f"the answer hides the Return that went out: {out}"
    del desk.focused_app
    # the person moves the mouse after the first line: no Return
    run.calls.clear()
    at = desk.at
    moves = iter([at] + [(400, 400)] * 5)
    desk.pointer = lambda: next(moves)
    err, out, _ = call(s, "type", app="xev", text="one\ntwo")
    assert err and "moved" in out and [(c[0], c[1]) for c in run.calls] == [(t_, "one")], f"after a move: {out} {[c[:2] for c in run.calls]}"
    del desk.pointer


@test("person_has_the_mouse")
def _():
    s, desk, run = server()
    err, text, _ = call(s, "click", app="xev", x=5, y=5)
    assert err and "screenshot" in text and not run.calls, f"an act before any screenshot is not refused: {text}"
    shot(s)
    desk.at = (400, 400)
    for tool, args in (("click", {"x": 5, "y": 5}), ("type", {"text": "a"}), ("key", {"keys": "a"}),
                       ("scroll", {"x": 5, "y": 5, "direction": "down"}), ("drag", {"x": 1, "y": 1, "to_x": 5, "to_y": 5})):
        err, text, _ = call(s, tool, app="xev", **args)
        assert err and "moved" in text and not run.calls, f"{tool} after the person moved the mouse is not refused: {text}"
    shot(s)
    err, text, _ = call(s, "click", app="xev", x=5, y=5)
    assert not err, f"after a new screenshot the act is still refused: {text}"
    # its own moves are not the person's
    err, text, _ = call(s, "click", app="xev", x=700, y=300)
    assert not err, f"the tool's own move counts as the person's: {text}"
    # the desktop changed size: a new screenshot first
    desk.w, desk.h = 1024, 768
    err, text, _ = call(s, "click", app="xev", x=5, y=5)
    assert err and "screenshot" in text, f"a click after the desktop changed size is not refused: {text}"


@test("one_agent_at_a_time")
def _():
    t = tempfile.mkdtemp()
    now = [1000.0]
    live = {}
    m.alive = lambda pid: live.get(pid, False)
    a, *_ = server(state=t, clock=lambda: now[0], idle=300)
    b, *_ = server(state=t, clock=lambda: now[0], idle=300)
    a.pid, b.pid = 101, 202
    live.update({101: True, 202: True})
    shot(a)
    for tool in ("screenshot", "windows", "zoom"):
        err, text, _ = call(b, tool, x=0, y=0, width=5, height=5) if tool == "zoom" else call(b, tool)
        assert err and "in use" in text, f"a second session's {tool} is not told the desktop is in use: {text}"
    now[0] += 299
    err, text, _ = call(b, "screenshot")
    assert err and "in use" in text, "the desktop is free before 5 idle minutes"
    shot(a)  # a stays in use
    now[0] += 299
    err, text, _ = call(b, "screenshot")
    assert err and "in use" in text, "a's use did not count"
    now[0] += 2
    shot(b)
    err, text, _ = call(a, "screenshot")
    assert err and "in use" in text, "the first session takes it back while the second uses it"
    # the second ends: the first may go on at once
    b.close()
    shot(a)
    # a holder that is gone (its process ended without a word) does not block
    c, *_ = server(state=t, clock=lambda: now[0], idle=300)
    c.pid = 303
    live[303] = True
    live[101] = False
    shot(c)
    assert stat.S_IMODE(os.stat(os.path.join(t, "desktop.lock")).st_mode) == 0o600, "the lock file is open to others"
    # the holder's idle limit counts, not the limit of the session that asks
    d, *_ = server(state=t, clock=lambda: now[0], idle=300)
    e, *_ = server(state=t, clock=lambda: now[0], idle=1)
    d.pid, e.pid = 404, 505
    live.update({303: False, 404: True, 505: True})
    shot(d)
    now[0] += 5
    err, text, _ = call(e, "screenshot")
    assert err and "in use" in text and "5 idle minutes" in text, f"a session's own idle limit frees the desktop: {text}"
    now[0] += 296
    shot(e)
    # the lock is in the home the system gives this user, whatever HOME says
    import pwd
    home, os.environ["HOME"] = os.environ.get("HOME"), tempfile.mkdtemp()
    try:
        other = load()
    finally:
        os.environ["HOME"] = home
    want = os.path.join(pwd.getpwuid(os.getuid()).pw_dir, ".local", "state", "ade-computer")
    assert other.STATE == want, f"the lock follows HOME: {other.STATE}, not {want}"


@test("mcp_protocol")
def _():
    s, *_ = server()
    r = s.handle({"jsonrpc": "2.0", "id": 1, "method": "initialize",
                  "params": {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "t", "version": "1"}}})
    assert r["result"]["protocolVersion"] == "2025-06-18" and "tools" in r["result"]["capabilities"], r
    assert s.handle({"jsonrpc": "2.0", "method": "notifications/initialized"}) is None
    names = [t["name"] for t in s.handle({"jsonrpc": "2.0", "id": 2, "method": "tools/list"})["result"]["tools"]]
    assert names == ["screenshot", "zoom", "windows", "click", "drag", "scroll", "type", "key"], names
    tools = {t["name"]: t for t in s.handle({"jsonrpc": "2.0", "id": 2, "method": "tools/list"})["result"]["tools"]}
    for n in ("click", "drag", "scroll", "type", "key"):
        assert "app" in tools[n]["inputSchema"]["required"], f"{n} does not require its app"
    assert s.handle({"jsonrpc": "2.0", "id": 3, "method": "ping"})["result"] == {}
    assert s.handle({"jsonrpc": "2.0", "id": 4, "method": "nope"})["error"]["code"] == -32601
    err, text, _ = call(s, "nope")
    assert err, "an unknown tool is not an error"
    err, text, _ = call(s, "windows")
    assert not err and "xev" in text, text
    # a line that is not JSON gets a parse error, and the server goes on
    out = io.StringIO()
    m.serve(s, io.BytesIO(b'not json\n{"jsonrpc":"2.0","id":9,"method":"ping"}\n'), out)
    lines = [json.loads(x) for x in out.getvalue().splitlines()]
    assert lines[0]["error"]["code"] == -32700 and lines[1] == {"jsonrpc": "2.0", "id": 9, "result": {}}, lines
    # params that is not an object: an error (-32602) for that request, and the server goes on, saying nothing on stderr
    import contextlib
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stderr(err):
        m.serve(s, io.BytesIO(b'{"jsonrpc":"2.0","id":5,"method":"tools/call","params":["x"]}\n'
                              b'{"jsonrpc":"2.0","id":6,"method":"initialize","params":"x"}\n'
                              b'{"jsonrpc":"2.0","id":7,"method":"tools/call","params":7}\n'
                              b'{"jsonrpc":"2.0","id":10,"method":"tools/list","params":[]}\n'
                              b'{"jsonrpc":"2.0","id":11,"method":"tools/list","params":0}\n'
                              b'{"jsonrpc":"2.0","id":12,"method":"tools/list","params":false}\n'
                              b'{"jsonrpc":"2.0","id":13,"method":"tools/list","params":""}\n'
                              b'{"jsonrpc":"2.0","method":"notifications/initialized","params":["x"]}\n'
                              b'{"jsonrpc":"2.0","id":8,"method":"ping","params":null}\n'
                              b'{"jsonrpc":"2.0","id":9,"method":"ping"}\n'), out)
    lines = [json.loads(x) for x in out.getvalue().splitlines()]
    assert [(x.get("id"), x.get("error", {}).get("code")) for x in lines[:7]] == \
        [(5, -32602), (6, -32602), (7, -32602), (10, -32602), (11, -32602), (12, -32602), (13, -32602)] \
        and lines[7:] == [{"jsonrpc": "2.0", "id": 8, "result": {}}, {"jsonrpc": "2.0", "id": 9, "result": {}}], \
        f"params that is not an object: {lines}"
    assert not err.getvalue(), f"stderr: {err.getvalue()!r}"


print("ok" if not FAILS else f"FAIL {len(FAILS)}")
sys.exit(1 if FAILS else 0)
