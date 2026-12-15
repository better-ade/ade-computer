"""PC19 without Docker: the parts of image/desktop-mcp.py that decide, with a fake desktop, a fake xdotool and a fake
screenshot. One line per acceptance criterion: `ok   <criterion>_logic` or `FAIL <criterion>_logic: <why>`. The same
criteria run for real in the image (tests/desktop_scenes.py, ADE_COMPUTER_IMAGE_TESTS=1)."""
import base64, importlib.machinery, importlib.util, io, json, os, stat, sys, tempfile, traceback

here = os.path.dirname(os.path.abspath(__file__))
path = os.path.join(here, "..", "image", "desktop-mcp.py")
loader = importlib.machinery.SourceFileLoader("desktop_mcp", path)
spec = importlib.util.spec_from_loader("desktop_mcp", loader)
m = importlib.util.module_from_spec(spec)
loader.exec_module(m)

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
        return name in {"a", "s", "Return", "Escape", "Tab", "F2", "eacute"}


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
    for app, classes in (("xfce4-terminal", ("xfce4-terminal", "Xfce4-terminal")), ("better-terminal", ()),
                         ("codium", ("vscodium", "VSCodium")), ("putty", ("putty", "Putty")),
                         ("xfce4-appfinder", ("xfce4-appfinder", "Xfce4-appfinder")), ("atril", ("xterm", "XTerm")),
                         ("python3.12", ("better-terminal", "Better-terminal"))):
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
    assert [(c[0], c[1]) for c in run.calls] == [(t_, first), (ret, None), (t_, second)], f"xdotool got {run.calls}"
    assert all("UTF-8" in c[2].get("LC_ALL", "") for c in run.calls), "xdotool is not given a UTF-8 locale"
    run.calls.clear()
    err, out, _ = call(s, "type", app="xev", text="a\r\n\nb\n")
    assert not err and [(c[0], c[1]) for c in run.calls] == [(t_, "a"), (ret, None), (ret, None), (t_, "b"), (ret, None)], \
        f"blank lines and CRLF: xdotool got {run.calls}"
    # the keyboard moving to another app between lines stops the rest
    run.calls.clear()
    focus = iter([("xev", ("xev", "Xev")), ("xfce4-terminal", ("xfce4-terminal", "Xfce4-terminal"))])
    desk.focused_app = lambda: next(focus)
    err, out, _ = call(s, "type", app="xev", text="one\ntwo")
    assert err and "Bash" in out and "1 of 2 lines" in out and "nothing was sent" not in out.lower() \
        and [(c[0], c[1]) for c in run.calls] == [(t_, "one"), (ret, None)], \
        f"typing went on in another app: {out} {run.calls}"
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
    # key: one combination at a time, checked, never anything xdotool would read as an option or a command
    run.calls.clear()
    err, out, _ = call(s, "key", app="xev", keys="ctrl+s Return")
    assert not err and [c[0] for c in run.calls] == [[m.XDOTOOL, "key", "--clearmodifiers", "ctrl+s"],
                                                       [m.XDOTOOL, "key", "--clearmodifiers", "Return"]], run.calls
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


print("ok" if not FAILS else f"FAIL {len(FAILS)}")
sys.exit(1 if FAILS else 0)
