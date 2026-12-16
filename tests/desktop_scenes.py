"""PC19 in the image: ade-desktop-mcp on a real display :1, driven as an agent's session drives it (MCP over stdin and
stdout). Piped into the computer's python3 by tests/test_desktop_mcp.sh: `python3 - <scene> [args]`. Test windows are
xev (x11-utils), which prints every key and button it gets with the spot on the desktop. One line per check:
`pass <criterion> <what>` or `FAIL <criterion>: <why>`; the shell test turns them into one `ok` per criterion."""
import base64, importlib.machinery, importlib.util, json, os, re, shutil, struct, subprocess, sys, tempfile, threading, time

TOOL = "/usr/local/bin/ade-desktop-mcp"
X = dict(os.environ, DISPLAY=":1")
LONG, PIXELS = 1568, 1_150_000
OUT = tempfile.mkdtemp(prefix="pc19-")


def say(ok, crit, what):
    print(f"pass {crit} {what}" if ok else f"FAIL {crit}: {what}", flush=True)


def module():
    loader = importlib.machinery.SourceFileLoader("desktop_mcp", TOOL)
    spec = importlib.util.spec_from_loader("desktop_mcp", loader)
    m = importlib.util.module_from_spec(spec)
    loader.exec_module(m)
    return m


def scaled(w, h):
    # worked out here again, not taken from the tool: the largest size within both limits, the same shape
    import math
    s = min(1.0, LONG / max(w, h), math.sqrt(PIXELS / (w * h)))
    return int(w * s), int(h * s)


class Client:
    """One agent session: the tool as a child process, spoken to in MCP."""
    def __init__(self, env=None):
        self.err = os.path.join(OUT, f"stderr-{time.time_ns()}")
        self.p = subprocess.Popen([TOOL], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=open(self.err, "w"),
                                  env=env or X, text=True)
        self.n = 0
        r = self.send("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "t", "version": "1"}})
        assert "result" in r, r
        self.p.stdin.write(json.dumps({"jsonrpc": "2.0", "method": "notifications/initialized"}) + "\n")
        self.p.stdin.flush()

    def send(self, method, params):
        self.n += 1
        self.p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": self.n, "method": method, "params": params}) + "\n")
        self.p.stdin.flush()
        while True:
            line = self.p.stdout.readline()
            if not line:
                raise RuntimeError(f"the tool ended: {open(self.err).read()[-300:]}")
            r = json.loads(line)
            if r.get("id") == self.n:
                return r

    def call(self, name, **args):
        res = self.send("tools/call", {"name": name, "arguments": args})["result"]
        text = " ".join(c.get("text", "") for c in res["content"] if c["type"] == "text")
        imgs = [c for c in res["content"] if c["type"] == "image"]
        return bool(res.get("isError")), text, imgs

    def shot(self):
        err, text, imgs = self.call("screenshot")
        if err or not imgs:
            raise RuntimeError(f"the screenshot was refused: {text}")
        return png_size(imgs[0])

    def close(self):
        self.p.stdin.close()
        self.p.wait(10)


def png_size(img):
    data = base64.b64decode(img["data"])
    assert img["mimeType"] == "image/png" and data[:8] == b"\x89PNG\r\n\x1a\n", "not a PNG"
    return struct.unpack(">II", data[16:24])


def sh(*argv, **kw):
    return subprocess.run(list(argv), env=X, capture_output=True, text=True, timeout=kw.pop("timeout", 20), **kw)


def xev(path="/usr/bin/xev", geometry="400x300+100+100", set_pid=False):
    """A test window: a copy of xev (another program name: another app). Returns its process, window and output file."""
    if path != "/usr/bin/xev" and not os.path.exists(path):
        shutil.copy("/usr/bin/xev", path)
        os.chmod(path, 0o755)
    out = os.path.join(OUT, f"{os.path.basename(path)}-{time.time_ns()}.out")
    p = subprocess.Popen(["stdbuf", "-oL", path, "-geometry", geometry, "-event", "button", "-event", "keyboard"],
                         stdout=open(out, "w"), stderr=subprocess.DEVNULL, env=X, start_new_session=True)
    wid = None
    for _ in range(100):
        got = re.search(r"Outer window is (0x[0-9a-f]+)", open(out).read())
        if got and "IsViewable" in sh("xwininfo", "-id", got.group(1)).stdout:
            wid = got.group(1)
            break
        time.sleep(0.1)
    assert wid, f"{path} shows no window"
    if set_pid:
        sh("xprop", "-id", wid, "-f", "_NET_WM_PID", "32c", "-set", "_NET_WM_PID", str(p.pid))
    return p, wid, out


def geometry(wid):
    info = sh("xwininfo", "-id", wid).stdout
    v = {k: int(re.search(rf"{k}:\s+(-?\d+)", info).group(1)) for k in ("Absolute upper-left X", "Absolute upper-left Y", "Width", "Height")}
    return v["Absolute upper-left X"], v["Absolute upper-left Y"], v["Width"], v["Height"]


def activate(wid):
    sh("xdotool", "windowactivate", "--sync", str(int(wid, 16)), timeout=15)
    time.sleep(0.5)


def events(out, kind=None):
    """xev's events, oldest first: (kind, root x, root y, button or keysym)."""
    found = []
    for block in open(out).read().split("\n\n"):
        head = block.strip().split(" ", 1)[0]
        if head not in ("ButtonPress", "ButtonRelease", "KeyPress", "KeyRelease") or (kind and head != kind):
            continue
        root = re.search(r"root:\((-?\d+),(-?\d+)\)", block)
        b = re.search(r"button (\d+)", block)
        k = re.search(r"keysym (0x[0-9a-f]+)", block)
        found.append((head, int(root.group(1)), int(root.group(2)), int(b.group(1)) if b else int(k.group(1), 16) if k else None))
    return found


def typed(out):
    """The text a window got, from its KeyPress keysyms (Latin-1, Unicode keysyms, Return); modifiers are skipped."""
    s = ""
    for _, _, _, ks in events(out, "KeyPress"):
        if 0x20 <= ks <= 0x7e or 0xa0 <= ks <= 0xff:
            s += chr(ks)
        elif ks & 0xff000000 == 0x01000000:
            s += chr(ks & 0xffffff)
        elif ks in (0xff0d, 0xff8d):
            s += "\n"
        elif ks == 0xff09:
            s += "\t"
    return s


def pointer():
    got = re.search(r"x:(\d+) y:(\d+)", sh("xdotool", "getmouselocation").stdout)
    return int(got.group(1)), int(got.group(2))


def to_shot(c, x, y, size):
    """A spot on the desktop as a spot in the last screenshot."""
    (w, h), (ws, hs) = size, scaled(*size)
    return int(x * ws / w), int(y * hs / h)


def desk_size():
    got = re.search(r"dimensions:\s+(\d+)x(\d+)", sh("xdpyinfo", "-display", ":1").stdout)
    return int(got.group(1)), int(got.group(2))


def embedded(x11, w):
    """The window classes inside a window: another program's window shown in it (XEmbed) keeps its own class."""
    found, todo = set(), list(x11.tree(w)[1])
    while todo:
        k = todo.pop()
        found.update(c.lower() for c in x11.classes(k))
        todo += x11.tree(k)[1]
    return sorted(found)


def background(x11, size):
    """A spot on the desktop's background (xfdesktop), with room for a menu below it and to its right if there is one."""
    near = [(gx, gy) for gy in range(150, size[1] // 2, 40) for gx in range(size[0] // 2, size[0] - 250, 60)]
    return next((s for s in near + [(gx, gy) for gy in range(40, size[1], 40) for gx in range(40, size[0], 60)]
                 if x11.app_at(*s)[0] == "xfdesktop"), None)


# ---------- the scenes ----------

def scene_fits(w, h):
    """A light computer: Xvfb alone on :1 at w x h (and another display on :0, which DISPLAY names)."""
    c = Client(env=dict(os.environ, DISPLAY=":0"))
    got = c.shot()
    say(got == scaled(w, h), "desktop_tool_only_here", f"DISPLAY=:0 changes nothing: the screenshot is :1's ({got})")
    ws, hs = got
    ok = max(ws, hs) <= LONG and ws * hs <= PIXELS and abs(ws / hs - w / h) < 0.01 and got == scaled(w, h)
    say(ok, "screenshot_fits", f"{w}x{h} -> {ws}x{hs}")
    err, text, imgs = c.call("zoom", x=100, y=50, width=400, height=300)
    zw, zh = png_size(imgs[0]) if imgs else (0, 0)
    ok = not err and abs(zw - 400 * w / ws) <= 2 and abs(zh - 300 * h / hs) <= 2 and max(zw, zh) <= LONG and zw * zh <= PIXELS
    say(ok, "screenshot_fits", f"{w}x{h}: zoom 400x300 of the screenshot is {zw}x{zh} unscaled ({text})")
    err, text, imgs = c.call("zoom", x=0, y=0, width=ws, height=hs)
    say(err and not imgs if (w, h) != scaled(w, h) else not err, "screenshot_fits", f"{w}x{h}: a zoom on the whole desktop: {text}")
    c.close()


def scene_lands(w, h):
    p, wid, out = xev(geometry=f"{w}x{h}+0+0", set_pid=True)
    c = Client()
    ws, hs = c.shot()
    real = lambda sx, sy: (sx * w / ws, sy * h / hs)  # noqa: E731
    for sx, sy in ((ws // 3, hs // 2), (ws - 3, hs - 3), (ws // 2 + 7, 70)):
        n = len(events(out))
        err, text, _ = c.call("click", app="xev", x=sx, y=sy)
        time.sleep(0.4)
        got = [e for e in events(out)[n:] if e[0] == "ButtonPress"]
        rx, ry = real(sx, sy)
        ok = not err and len(got) == 1 and abs(got[0][1] - rx) <= 2 and abs(got[0][2] - ry) <= 2 and got[0][3] == 1
        say(ok, "click_lands", f"{w}x{h}: click ({sx},{sy}) wants ({rx:.0f},{ry:.0f}), xev got {got} {text if err else ''}")
    n = len(events(out))
    err, text, _ = c.call("drag", app="xev", x=200, y=150, to_x=ws - 200, to_y=hs - 100)
    time.sleep(0.6)
    got = events(out)[n:]
    down = [e for e in got if e[0] == "ButtonPress"]
    up = [e for e in got if e[0] == "ButtonRelease"]
    a, b = real(200, 150), real(ws - 200, hs - 100)
    ok = (not err and len(down) == 1 and len(up) == 1 and abs(down[0][1] - a[0]) <= 2 and abs(down[0][2] - a[1]) <= 2
          and abs(up[0][1] - b[0]) <= 2 and abs(up[0][2] - b[1]) <= 2)
    say(ok, "click_lands", f"{w}x{h}: drag from {a} to {b}, xev got {got} {text if err else ''}")
    n = len(events(out))
    err, text, _ = c.call("scroll", app="xev", x=ws // 2, y=hs // 2, direction="down", amount=2)
    time.sleep(0.6)
    got = [e for e in events(out)[n:] if e[0] == "ButtonPress"]
    r = real(ws // 2, hs // 2)
    ok = not err and len(got) == 2 and all(e[3] == 5 and abs(e[1] - r[0]) <= 2 and abs(e[2] - r[1]) <= 2 for e in got)
    say(ok, "click_lands", f"{w}x{h}: scroll down 2 at {r}, xev got {got} {text if err else ''}")
    c.close()
    p.kill()


def scene_names():
    m = module()
    size = desk_size()
    a, wa, oa = xev(geometry="400x300+60+140")
    b, wb, ob = xev(path="/tmp/otherapp", geometry="400x300+700+140")
    activate(wa)
    activate(wb)
    c = Client()
    c.shot()
    bx, by, bw, bh = geometry(wb)
    spot = to_shot(c, bx + bw // 2, by + bh // 2, size)
    err, text, _ = c.call("click", app="xev", x=spot[0], y=spot[1])
    time.sleep(0.4)
    say(err and "otherapp" in text and not events(ob) and not events(oa), "act_names_its_app",
        f"a click naming xev on otherapp: {text}")
    for args in ({}, {"app": ""}):
        err, text, _ = c.call("click", x=spot[0], y=spot[1], **args)
        say(err and "app" in text and not events(ob), "act_names_its_app", f"a click with app={args.get('app')!r}: {text}")
    err, text, _ = c.call("click", app="otherapp", x=spot[0], y=spot[1])
    time.sleep(0.4)
    say(not err and len(events(ob, "ButtonPress")) == 1, "act_names_its_app", f"a click naming otherapp on it: {text or 'sent'}")
    err, text, _ = c.call("type", app="xev", text="abc")
    time.sleep(0.4)
    say(err and "otherapp" in text and not events(ob, "KeyPress") and not events(oa, "KeyPress"), "act_names_its_app",
        f"typing naming xev while otherapp has the keyboard: {text}")
    # what the window says about itself does not count: otherapp claims xev's process
    sh("xprop", "-id", wb, "-f", "_NET_WM_PID", "32c", "-set", "_NET_WM_PID", str(a.pid))
    n = len(events(ob))
    err, text, _ = c.call("click", app="xev", x=spot[0], y=spot[1])
    time.sleep(0.4)
    say(err and "otherapp" in text and len(events(ob)) == n, "act_names_its_app", f"otherapp claiming xev's pid: {text}")
    # the keyboard moves to otherapp part-way through a key act: the checks run before each combination, so the rest is
    # not sent, and the answer says how many were (none of them reach a window beyond that number)
    activate(wa)
    c.shot()
    na, nb = len(events(oa, "KeyPress")), len(events(ob, "KeyPress"))

    def mover():
        for _ in range(1000):
            if len(events(oa, "KeyPress")) > na:
                sh("xdotool", "windowactivate", "--sync", str(int(wb, 16)), timeout=15)
                return
            time.sleep(0.005)
    th = threading.Thread(target=mover)
    th.start()
    err, text, _ = c.call("key", app="xev", keys=" ".join(["a"] * 50))
    th.join()
    time.sleep(0.5)
    got_a, got_b = len(events(oa, "KeyPress")) - na, len(events(ob, "KeyPress")) - nb
    sent = re.search(r"the first (\d+) of 50 key combinations were sent", text)
    sent = int(sent.group(1)) if sent else -1
    say(err and "otherapp" in text and 1 <= got_a and got_a + got_b <= sent < 50, "act_names_its_app",
        f"the keyboard moved to otherapp part-way: {text}; xev got {got_a} keys, otherapp {got_b}")
    # a menu opened by an app counts as that app: the desktop's own menu (xfdesktop), from a right click on it
    x11 = m.X11(":1")
    spot = background(x11, size)
    if not spot:
        say(False, "act_names_its_app", "no spot on the desktop's background")
    else:
        c.shot()
        s = to_shot(c, *spot, size)
        err, text, _ = c.call("click", app="xfdesktop", x=s[0], y=s[1], button="right")
        time.sleep(1.5)
        px, py = pointer()
        # the menu opens beside the pointer: whichever corner has room
        inside = next(((px + dx, py + dy) for dx, dy in ((30, 20), (-30, 20), (30, -20), (-30, -20))
                       if 0 <= px + dx < size[0] and 0 <= py + dy < size[1] and x11.top_at(px + dx, py + dy)
                       and x11.attrs(x11.top_at(px + dx, py + dy)).override_redirect == 1), (px + 30, py + 20))
        top = x11.top_at(*inside)
        menu = top is not None and x11.attrs(top).override_redirect == 1
        s = to_shot(c, *inside, size)
        err2, text2, _ = c.call("click", app="nobody", x=s[0], y=s[1])
        say(not err and menu and err2 and "xfdesktop" in text2, "act_names_its_app",
            f"the desktop's menu (override-redirect: {menu}) counts as xfdesktop: {text or 'opened'}; {text2}")
        sh("xdotool", "key", "Escape")
    c.close()
    a.kill()
    b.kill()


def scene_typing():
    size = desk_size()
    p, wid, out = xev(geometry="500x300+200+200")
    activate(wid)
    c = Client()
    c.shot()
    text = '-n "it\'s" $(touch /tmp/pc19-pwned) `id` pc19-secret \\ \'q\'\nnaïve café\tüber\rß'
    want = text.replace("\r", "\n")  # a line break is a Return, whichever it is
    hits, stop = [], threading.Event()

    def scan():
        while not stop.is_set():
            for pid in os.listdir("/proc"):
                if pid.isdigit():
                    try:
                        if b"pc19-secret" in open(f"/proc/{pid}/cmdline", "rb").read():
                            hits.append(pid)
                    except OSError:
                        pass
    t = threading.Thread(target=scan)
    t.start()
    err, said, _ = c.call("type", app="xev", text=text)
    time.sleep(1)
    stop.set()
    t.join()
    got = typed(out)
    say(not err and got == want, "typed_text_is_private", f"the window got exactly the text: {got == want} ({said or 'sent'}; got {got!r})")
    say(not hits, "typed_text_is_private", f"the text is in no process's arguments (seen in {sorted(set(hits))})")
    say(not os.path.exists("/tmp/pc19-pwned"), "typed_text_is_private", "nothing in the text ran")
    log = os.path.expanduser("~/.local/state/ade-computer/desktop.log")
    body = open(log, encoding="utf-8").read()
    mode = oct(os.stat(log).st_mode & 0o777)
    line = body.strip().splitlines()[-1]
    ok = (mode == "0o600" and re.match(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d", line) and " type " in line and "app=xev" in line
          and f"{len(text)} characters" in line)
    say(bool(ok), "typed_text_is_private", f"the log ({mode}) says: {line}")
    c.close()
    leaks = [f for f in [log, c.err] + [os.path.join("/tmp/ade-computer", x) for x in os.listdir("/tmp/ade-computer")]
             if os.path.isfile(f) and any(s in open(f, encoding="utf-8", errors="replace").read() for s in ("pc19-secret", "naïve", "$(touch"))]
    say(not leaks, "typed_text_is_private", f"the text is in no log (found in {leaks})")
    p.kill()


def scene_mouse():
    size = desk_size()
    p, wid, out = xev(geometry="400x300+300+200")
    activate(wid)
    x0, y0, w, h = geometry(wid)
    c = Client()
    c.shot()
    s = to_shot(c, x0 + w // 2, y0 + h // 2, size)
    sh("xdotool", "mousemove", "5", "5")  # the person
    err, text, _ = c.call("click", app="xev", x=s[0], y=s[1])
    time.sleep(0.4)
    say(err and "moved" in text and not events(out, "ButtonPress"), "person_has_the_mouse", f"after the person's move: {text}")
    err, text, _ = c.call("type", app="xev", text="x")
    say(err and "moved" in text and not events(out, "KeyPress"), "person_has_the_mouse", f"typing after the person's move: {text}")
    c.shot()
    err, text, _ = c.call("click", app="xev", x=s[0], y=s[1])
    time.sleep(0.4)
    say(not err and len(events(out, "ButtonPress")) == 1, "person_has_the_mouse", f"after a new screenshot: {text or 'sent'}")
    c.close()
    p.kill()


def scene_one():
    env = dict(X, ADE_DESKTOP_IDLE="3")
    a, b = Client(env), Client(env)
    a.shot()
    err, text, _ = b.call("screenshot")
    say(err and "in use" in text, "one_agent_at_a_time", f"a second session: {text}")
    err, text, _ = b.call("windows")
    say(err and "in use" in text, "one_agent_at_a_time", f"a second session's windows: {text}")
    # another HOME is not another desktop, and the holder's idle limit counts, not the asker's
    os.makedirs("/tmp/pc19-home", exist_ok=True)
    c = Client(dict(X, HOME="/tmp/pc19-home", ADE_DESKTOP_IDLE="1"))
    time.sleep(1.5)
    err, text, _ = c.call("screenshot")
    say(err and "in use" in text, "one_agent_at_a_time", f"a session with another HOME and a 1 second idle limit: {text}")
    c.close()
    time.sleep(3.5)
    err, text, _ = b.call("screenshot")
    say(not err, "one_agent_at_a_time", f"after the first was idle: {text}")
    err, text, _ = a.call("screenshot")
    say(err and "in use" in text, "one_agent_at_a_time", f"the first, now the second has it: {text}")
    b.close()
    err, text, _ = a.call("screenshot")
    say(not err, "one_agent_at_a_time", f"when the second ended: {text}")
    a.close()


def scene_shells():
    """The windows that run commands: each opened as the person would, then every act on it is refused."""
    m = module()
    size = desk_size()
    x11 = m.X11(":1")
    launch = {}
    for app in ("xfce4-terminal", "better-terminal", "code", "putty"):
        f = f"/home/ade/Desktop/ade-computer-{app}.desktop"
        launch[app] = re.sub(r" %[A-Za-z]", "", re.search(r"^Exec=(.*)$", open(f).read(), re.M).group(1))
    launch["run dialog"] = "xfce4-appfinder --collapsed"
    os.makedirs("/tmp/pc19-launchers", exist_ok=True)
    launch["launcher editor"] = "exo-desktop-item-edit --create-new /tmp/pc19-launchers"
    launch["shortcut settings"] = "xfce4-keyboard-settings"
    # PC23: the settings windows that take a command, and the Settings Manager
    launch["default applications"] = "xfce4-mime-settings"
    launch["session and startup"] = "xfce4-session-settings"
    launch["settings editor"] = "xfce4-settings-editor"
    launch["settings manager"] = "xfce4-settings-manager"
    # the shortcut editor shown inside the Settings Manager's window, as a click on its Keyboard icon shows it
    # (-d or --dialog takes the name of the dialog's .desktop file)
    launch["keyboard in the settings manager"] = "xfce4-settings-manager --dialog=xfce-keyboard-settings"
    # PC24: "Choose Preferred Application", as the panel's Mail Reader opens it when the mail reader is not installed
    # (the menu's exo-open --launch MailReader starts this); a command chosen there is kept in helpers.rc
    launch["choose preferred application"] = "xfce4-mime-helper --launch MailReader"
    helpers = "/home/ade/.config/xfce4/helpers.rc"
    # the Run dialog's shortcut with keys after it (a review's live run): refused before anything is sent
    spot = background(x11, size)
    if not spot:
        say(False, "no_command_windows", "no spot on the desktop's background")
    else:
        c = Client()
        c.shot()
        s = to_shot(c, *spot, size)
        c.call("click", app="xfdesktop", x=s[0], y=s[1])
        time.sleep(0.5)
        c.shot()
        before = {w["id"] for w in x11.windows()}
        mark = "/tmp/pc19-run-dialog"
        keys = "alt+F2 t o u c h space slash t m p slash p c 1 9 minus r u n minus d i a l o g Return"
        err, text, _ = c.call("key", app=x11.focused_app()[0], keys=keys)
        time.sleep(3)
        opened = [w["app"] for w in x11.windows() if w["id"] not in before and not w["hidden"]]
        say(err and "nothing was sent" in text.lower() and not opened and not os.path.exists(mark), "no_command_windows",
            f"alt+F2 with keys after it: {text}; new windows: {opened}")
        c.close()
    for i, (what, cmd) in enumerate(launch.items()):
        before = {w["id"] for w in x11.windows()}
        kept = open(helpers).read() if os.path.exists(helpers) else None
        subprocess.Popen(["sh", "-c", f"exec {cmd}"], env=X, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         start_new_session=True)
        new = None
        for _ in range(180):
            new = [w for w in x11.windows() if w["id"] not in before and not w["hidden"]]
            if new:
                break
            time.sleep(0.5)
        if not new:
            say(False, "no_command_windows", f"{what} ({cmd}) shows no window in 90 seconds")
            continue
        time.sleep(3)
        wid = hex(new[0]["id"])
        if what == "keyboard in the settings manager":
            inside = []
            for _ in range(20):
                inside = embedded(x11, new[0]["id"])
                if "xfce4-keyboard-settings" in inside:
                    break
                time.sleep(0.5)
            say("xfce4-keyboard-settings" in inside, "no_command_windows",
                f"{what}: the shortcut editor is inside the Settings Manager's window (it holds {inside or 'nothing'})")
        if what == "choose preferred application":
            got = next((w for w in x11.windows() if w["id"] == new[0]["id"]), {})
            say(got.get("app") == "xfce4-mime-helper" and got.get("title") == "Choose Preferred Application",
                "no_command_windows", f"{what}: the window is open ({got.get('app')}: {got.get('title')!r})")
        activate(wid)
        name = x11.focused_app()[0]
        x0, y0, w, h = geometry(wid)
        c = Client()
        c.shot()
        s = to_shot(c, x0 + w // 2, y0 + h // 2, size)
        at = pointer()
        mark = f"/tmp/pc19-ran-{i}"
        for tool, args in (("click", {"x": s[0], "y": s[1]}), ("scroll", {"x": s[0], "y": s[1], "direction": "down"}),
                           ("drag", {"x": s[0], "y": s[1], "to_x": s[0] + 20, "to_y": s[1] + 20}),
                           ("type", {"text": f"touch {mark}\n"}), ("key", {"keys": "Return"})):
            err, text, _ = c.call(tool, app=name, **args)
            say(err and "Bash" in text and pointer() == at, "no_command_windows", f"{what} is {name}: {tool} naming it: {text}")
        time.sleep(1)
        say(not os.path.exists(mark), "no_command_windows", f"{what}: nothing typed reached it")
        if what == "choose preferred application":
            now = open(helpers).read() if os.path.exists(helpers) else None
            say(now == kept, "no_command_windows", f"{what}: {helpers} is unchanged "
                f"({'still absent' if kept is None else 'as before'}; now {'absent' if now is None else repr(now)})")
        c.close()


scenes = {"fits": scene_fits, "lands": scene_lands, "names": scene_names, "typing": scene_typing, "mouse": scene_mouse,
          "one": scene_one, "shells": scene_shells}
try:
    scenes[sys.argv[1]](*[int(a) for a in sys.argv[2:]])
except Exception as e:  # noqa: BLE001 - a broken scene is a failure of what it tests, said in one line
    print(f"FAIL {sys.argv[1]}: the scene broke: {type(e).__name__}: {' '.join(str(e).split())[:400]}", flush=True)
