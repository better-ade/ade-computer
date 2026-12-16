#!/usr/bin/python3 -I
# ade-desktop-mcp (story PC19): a tool server (MCP, one JSON-RPC message per line on stdin and stdout) for the desktop the
# person sees, display :1. Python's own modules, Ubuntu's xdotool and scrot, and Pillow; nothing else.
#   screenshot  the whole desktop, scaled to at most 1568 pixels on the long side and 1.15 megapixels (Claude's smallest
#               image limit: every model sees it unchanged, and a spot in it maps back to the desktop)
#   zoom        an area of the last screenshot at full size, within the same limits
#   windows     the open windows: app and title
#   click, drag, scroll   the mouse, at a spot in the last screenshot
#   type, key   the keyboard, in the window that has the focus
# Four checks before every click, drag, scroll, type or key; a refusal sends nothing:
#   1. it names its app: the app of the window really there (the process that owns it, as the X server knows it), else
#      it is refused and told which app is there. A window whose program cannot be told is refused.
#   2. no windows that run commands: terminals, the ADE terminal, VSCodium, PuTTY, the Run dialog, the launcher and
#      shortcut editors, and the settings windows that take a command (commands belong in Bash, where the hub's
#      guards are), even when the act names them
#   3. the person's hand wins: when the mouse has moved since the last screenshot, a new screenshot first
#   4. one agent session at a time: another is told the desktop is in use until this one has been idle for 5 minutes
#      (ADE_DESKTOP_IDLE seconds, for tests; the holder's own limit, kept in the lock) or has ended
# type and key run checks 1 to 3 again before each part they send: each line, each Return or Tab, each key combination.
# A key combination that holds ctrl, alt or super (it can open or switch windows) ends its act.
# Typed text goes to xdotool on stdin, never in a process's arguments; the log (~/.local/state/ade-computer/desktop.log,
# 0600, in the home the system gives this user) has the time, the tool, the app and the number of characters, never the
# text or the keys, and nothing goes to stderr after the start. It runs only in the image's container
# (/etc/ade-computer-image) and only on :1, whatever DISPLAY says.
import base64, ctypes, ctypes.util, datetime, fcntl, io, json, math, os, pwd, subprocess, sys, tempfile, time

MARK, DISPLAY = "/etc/ade-computer-image", ":1"
XDOTOOL, SCROT = "/usr/bin/xdotool", "/usr/bin/scrot"
# the programs whose windows run commands, by their program's name or their window's class (lower case)
# (exo-desktop-item-edit: a launcher's command; xfce4-keyboard-settings: a shortcut's command; xfce4-mime-settings:
# an app's command; xfce4-session-settings: an autostart command; xfce4-settings-manager: those dialogs in its own
# window; xfce4-settings-editor: any setting, a shortcut's command too; xfce4-mime-helper: "Choose Preferred
# Application", an app's command, run at once)
SHELLS = {"xfce4-terminal", "better-terminal", "codium", "vscodium", "code", "putty", "xfce4-appfinder",
          "xterm", "uxterm", "gnome-terminal-server", "x-terminal-emulator", "exo-desktop-item-edit",
          "xfce4-keyboard-settings", "xfce4-mime-settings", "xfce4-session-settings", "xfce4-settings-manager",
          "xfce4-settings-editor", "xfce4-mime-helper"}
LONG, PIXELS = 1568, 1_150_000
IDLE = 300
# the home the system gives this user, not $HOME: another HOME is not another desktop
STATE = os.path.join(pwd.getpwuid(os.getuid()).pw_dir, ".local", "state", "ade-computer")
VERSIONS = ("2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05")
BUTTONS = {"left": "1", "middle": "2", "right": "3"}
WHEEL = {"up": "4", "down": "5", "left": "6", "right": "7"}
# xdotool's own names for the modifiers (they are no keysyms)
ALIASES = {"ctrl", "control", "alt", "shift", "super", "meta"}
# a combination that holds one of these can open or switch windows (alt+F2, alt+Tab, ctrl+alt+t): it ends a key act
HOLDS = {"ctrl", "control", "alt", "super", "meta", "control_l", "control_r", "alt_l", "alt_r", "super_l", "super_r",
         "meta_l", "meta_r", "hyper_l", "hyper_r"}
HEX = set("0123456789abcdefABCDEF")


class Refused(Exception):
    """An act that is not done; its text is the answer the agent gets, `logged` what the log keeps (no agent's text)."""
    def __init__(self, text, logged=None):
        super().__init__(text)
        self.logged = text if logged is None else logged


def bare(why):
    """A refusal's reason without its "nothing was sent", for an act that sent part of itself."""
    return why.replace(". Nothing was sent", "").replace(": nothing was sent", "")


def printable(text):
    return "".join(ch for ch in text if ch.isprintable())


class NoDisplay(Exception):
    pass


def scale(w, h):
    return min(1.0, LONG / max(w, h), math.sqrt(PIXELS / (w * h)))


def scaled(w, h):
    s = scale(w, h)
    return max(1, int(w * s)), max(1, int(h * s))


def alive(pid):
    """Is pid a running ade-desktop-mcp (and not some later process that got its number)?"""
    try:
        with open(f"/proc/{pid}/cmdline", "rb") as f:
            return b"desktop-mcp" in f.read()
    except OSError:
        return False


def app_of(pid):
    """A process's program: the name of the file it runs, else its own name; None when it cannot be told."""
    if not pid or pid <= 0:
        return None
    try:
        name = os.path.basename(os.readlink(f"/proc/{pid}/exe"))
        return name[:-len(" (deleted)")] if name.endswith(" (deleted)") else name
    except OSError:
        pass
    try:
        with open(f"/proc/{pid}/comm") as f:
            return f.read().strip() or None
    except OSError:
        return None


def run(argv, input=None, env=None):
    """xdotool, with the text (if any) on stdin; what it prints is dropped: it could echo what it was given."""
    try:
        return subprocess.run(argv, input=input, env=env, stdin=None if input is not None else subprocess.DEVNULL,
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, text=True,
                              timeout=30 + len(input or "") // 10).returncode
    except (OSError, subprocess.TimeoutExpired):
        return -1


def env():
    e = {k: v for k, v in os.environ.items() if k in ("HOME", "PATH", "USER", "LOGNAME", "XAUTHORITY")}
    e.update(DISPLAY=DISPLAY, LC_ALL="C.UTF-8")
    return e


def grab():
    """The whole of :1 as a Pillow image (scrot writes it to a folder only this user can read)."""
    from PIL import Image
    with tempfile.TemporaryDirectory(prefix="ade-desktop-") as d:
        f = os.path.join(d, "s.png")
        r = subprocess.run([SCROT, "--silent", f], env=env(), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                           stderr=subprocess.DEVNULL, timeout=30)
        if r.returncode != 0 or not os.path.exists(f):
            raise Refused("the screenshot failed")
        with Image.open(f) as img:
            img.load()
            return img.convert("RGB")


# ---------- the X server, read only (libX11 and libXRes through ctypes) ----------

W = ctypes.c_ulong


class Attrs(ctypes.Structure):
    _fields_ = [("x", ctypes.c_int), ("y", ctypes.c_int), ("width", ctypes.c_int), ("height", ctypes.c_int),
                ("border_width", ctypes.c_int), ("depth", ctypes.c_int), ("visual", ctypes.c_void_p), ("root", W),
                ("c_class", ctypes.c_int), ("bit_gravity", ctypes.c_int), ("win_gravity", ctypes.c_int),
                ("backing_store", ctypes.c_int), ("backing_planes", ctypes.c_ulong), ("backing_pixel", ctypes.c_ulong),
                ("save_under", ctypes.c_int), ("colormap", W), ("map_installed", ctypes.c_int), ("map_state", ctypes.c_int),
                ("all_event_masks", ctypes.c_long), ("your_event_mask", ctypes.c_long),
                ("do_not_propagate_mask", ctypes.c_long), ("override_redirect", ctypes.c_int), ("screen", ctypes.c_void_p)]


class ClientIdSpec(ctypes.Structure):
    _fields_ = [("client", W), ("mask", ctypes.c_uint)]


class ClientIdValue(ctypes.Structure):
    _fields_ = [("spec", ClientIdSpec), ("length", ctypes.c_long), ("value", ctypes.c_void_p)]


ERRTYPE = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_void_p, ctypes.c_void_p)
ERRORS = ERRTYPE(lambda d, e: 0)  # a window that went away between two questions: an answer of nothing, not an exit


class X11:
    """What is on :1: its size, the pointer, the window at a spot, the window with the focus, and who owns them."""
    def __init__(self, display):
        x = ctypes.CDLL(ctypes.util.find_library("X11") or "libX11.so.6")
        P, I, Wp, Ip, Up = ctypes.c_void_p, ctypes.c_int, ctypes.POINTER(W), ctypes.POINTER(ctypes.c_int), ctypes.POINTER(ctypes.c_uint)

        def fn(lib, name, res, *args):
            f = getattr(lib, name)
            f.restype, f.argtypes = res, list(args)
            return f
        self.open = fn(x, "XOpenDisplay", P, ctypes.c_char_p)
        self.d = self.open(display.encode())
        if not self.d:
            raise NoDisplay(display)
        fn(x, "XSetErrorHandler", P, ERRTYPE)(ERRORS)
        self.root = fn(x, "XDefaultRootWindow", W, P)(self.d)
        screen = fn(x, "XDefaultScreen", I, P)(self.d)
        self.width, self.height = fn(x, "XDisplayWidth", I, P, I), fn(x, "XDisplayHeight", I, P, I)
        self.screen = screen
        self.XQueryPointer = fn(x, "XQueryPointer", I, P, W, Wp, Wp, Ip, Ip, Ip, Ip, Up)
        self.XQueryTree = fn(x, "XQueryTree", I, P, W, Wp, Wp, ctypes.POINTER(ctypes.POINTER(W)), Up)
        self.XGetWindowAttributes = fn(x, "XGetWindowAttributes", I, P, W, ctypes.POINTER(Attrs))
        self.XGetInputFocus = fn(x, "XGetInputFocus", I, P, Wp, Ip)
        self.XInternAtom = fn(x, "XInternAtom", W, P, ctypes.c_char_p, I)
        self.XGetWindowProperty = fn(x, "XGetWindowProperty", I, P, W, W, ctypes.c_long, ctypes.c_long, I, W, Wp, Ip,
                                     ctypes.POINTER(ctypes.c_ulong), ctypes.POINTER(ctypes.c_ulong),
                                     ctypes.POINTER(ctypes.POINTER(ctypes.c_ubyte)))
        self.XFree = fn(x, "XFree", I, P)
        self.XStringToKeysym = fn(x, "XStringToKeysym", ctypes.c_ulong, ctypes.c_char_p)
        self.atoms = {}
        # XRes: the X server's own record of which process made a window (a window's _NET_WM_PID is what it says itself)
        self.xres = None
        try:
            r = ctypes.CDLL(ctypes.util.find_library("XRes") or "libXRes.so.1")
            ev, er, ma, mi = ctypes.c_int(), ctypes.c_int(), ctypes.c_int(), ctypes.c_int()
            if (fn(r, "XResQueryExtension", I, P, Ip, Ip)(self.d, ctypes.byref(ev), ctypes.byref(er)) and
                    fn(r, "XResQueryVersion", I, P, Ip, Ip)(self.d, ctypes.byref(ma), ctypes.byref(mi)) and (ma.value, mi.value) >= (1, 2)):
                self.xres = (fn(r, "XResQueryClientIds", I, P, ctypes.c_long, ctypes.POINTER(ClientIdSpec),
                                ctypes.POINTER(ctypes.c_long), ctypes.POINTER(ctypes.POINTER(ClientIdValue))),
                             fn(r, "XResGetClientPid", I, ctypes.POINTER(ClientIdValue)),
                             fn(r, "XResClientIdsDestroy", None, ctypes.c_long, ctypes.POINTER(ClientIdValue)))
        except OSError:
            pass

    def size(self):
        return self.width(self.d, self.screen), self.height(self.d, self.screen)

    def pointer(self):
        r, c = W(), W()
        x, y, wx, wy, mask = ctypes.c_int(), ctypes.c_int(), ctypes.c_int(), ctypes.c_int(), ctypes.c_uint()
        self.XQueryPointer(self.d, self.root, ctypes.byref(r), ctypes.byref(c), ctypes.byref(x), ctypes.byref(y),
                           ctypes.byref(wx), ctypes.byref(wy), ctypes.byref(mask))
        return x.value, y.value

    def atom(self, name):
        if name not in self.atoms:
            self.atoms[name] = self.XInternAtom(self.d, name.encode(), 0)
        return self.atoms[name]

    def tree(self, w):
        """(parent, children bottom to top) of a window; (0, []) when it is gone."""
        root, parent, kids, n = W(), W(), ctypes.POINTER(W)(), ctypes.c_uint()
        if not self.XQueryTree(self.d, w, ctypes.byref(root), ctypes.byref(parent), ctypes.byref(kids), ctypes.byref(n)):
            return 0, []
        out = [kids[i] for i in range(n.value)]
        if kids:
            self.XFree(kids)
        return parent.value, out

    def attrs(self, w):
        a = Attrs()
        return a if self.XGetWindowAttributes(self.d, w, ctypes.byref(a)) else None

    def prop(self, w, name, kind=0):
        """A property's (format, items); (0, []) when it is not there."""
        t, fmt, n, after, data = W(), ctypes.c_int(), ctypes.c_ulong(), ctypes.c_ulong(), ctypes.POINTER(ctypes.c_ubyte)()
        if self.XGetWindowProperty(self.d, w, self.atom(name), 0, 65536, 0, kind, ctypes.byref(t), ctypes.byref(fmt),
                                   ctypes.byref(n), ctypes.byref(after), ctypes.byref(data)) != 0 or not data:
            return 0, []
        try:
            if fmt.value == 8:
                return 8, ctypes.string_at(data, n.value)
            if fmt.value == 32:
                return 32, list(ctypes.cast(data, ctypes.POINTER(ctypes.c_ulong))[:n.value])
            return fmt.value, []
        finally:
            self.XFree(data)

    def managed(self, w):
        return self.prop(w, "WM_STATE")[0] != 0

    def client(self, w):
        """The app's own window in a root window (the window manager's frame holds it), else that window itself."""
        if self.managed(w):
            return w
        todo = self.tree(w)[1]
        for _ in range(3):
            for k in todo:
                if self.managed(k):
                    return k
            todo = [g for k in todo for g in self.tree(k)[1]]
        return w

    def pid(self, w):
        if self.xres:
            query, get_pid, destroy = self.xres
            spec, n, ids = ClientIdSpec(w, 2), ctypes.c_long(), ctypes.POINTER(ClientIdValue)()  # 2: XRES_CLIENT_ID_PID_MASK
            if query(self.d, 1, ctypes.byref(spec), ctypes.byref(n), ctypes.byref(ids)) == 0:
                pids = [get_pid(ctypes.byref(ids[i])) for i in range(n.value)]
                destroy(n, ids)
                pids = [p for p in pids if p > 0]
                if pids:
                    return pids[0]
            return None
        fmt, v = self.prop(w, "_NET_WM_PID")
        return v[0] if fmt == 32 and v else None

    def classes(self, w):
        fmt, v = self.prop(w, "WM_CLASS")
        return tuple(s.decode("utf-8", "replace") for s in v.split(b"\0") if s) if fmt == 8 else ()

    def title(self, w):
        fmt, v = self.prop(w, "_NET_WM_NAME")
        if fmt != 8:
            fmt, v = self.prop(w, "WM_NAME")
        return "".join(ch if ch.isprintable() else " " for ch in v.decode("utf-8", "replace"))[:200] if fmt == 8 else ""

    def who(self, w):
        return app_of(self.pid(w)) or "unknown", self.classes(w)

    def top_at(self, x, y):
        """The topmost window on the desktop that is shown at (x, y)."""
        for w in reversed(self.tree(self.root)[1]):
            a = self.attrs(w)
            if a and a.map_state == 2 and a.c_class == 1 and a.x <= x < a.x + a.width + 2 * a.border_width \
                    and a.y <= y < a.y + a.height + 2 * a.border_width:
                return w
        return None

    def app_at(self, x, y):
        w = self.top_at(x, y)
        return self.who(self.client(w)) if w else ("unknown", ())

    def focused_app(self):
        f, revert = W(), ctypes.c_int()
        self.XGetInputFocus(self.d, ctypes.byref(f), ctypes.byref(revert))
        w = f.value
        if w in (0, 1, self.root):  # None, PointerRoot
            raise Refused("no window has the keyboard: click in the app's window first")
        while True:
            if self.managed(w):
                return self.who(w)
            parent = self.tree(w)[0]
            if parent in (0, self.root):
                return self.who(self.client(w))
            w = parent

    def windows(self):
        fmt, ids = self.prop(self.root, "_NET_CLIENT_LIST_STACKING")
        if fmt != 32:
            ids = [self.client(w) for w in self.tree(self.root)[1] if (self.attrs(w) or Attrs()).map_state == 2]
        out = []
        for w in reversed(ids):
            app, _ = self.who(w)
            a = self.attrs(w)
            out.append({"id": w, "app": app, "title": self.title(w), "hidden": not a or a.map_state != 2})
        return out

    def keysym_ok(self, name):
        return self.XStringToKeysym(name.encode()) != 0


# ---------- the tools ----------

def need_int(args, k, low=None):
    v = args.get(k)
    if not isinstance(v, int) or isinstance(v, bool) or (low is not None and v < low):
        raise Refused(f"{k} must be a whole number" + (f" of at least {low}" if low is not None else ""))
    return v


TOOLS = [
    {"name": "screenshot", "description": "The whole desktop the person sees (display :1), scaled to at most 1568 pixels "
     "on the long side and 1.15 megapixels. Spots for click, drag, scroll and zoom are pixels of the last screenshot.",
     "inputSchema": {"type": "object", "properties": {}}},
    {"name": "zoom", "description": "An area of the last screenshot at the desktop's full size, to read small text.",
     "inputSchema": {"type": "object", "required": ["x", "y", "width", "height"], "properties": {
         "x": {"type": "integer"}, "y": {"type": "integer"}, "width": {"type": "integer"}, "height": {"type": "integer"}}}},
    {"name": "windows", "description": "The open windows, topmost first: app and title.",
     "inputSchema": {"type": "object", "properties": {}}},
    {"name": "click", "description": "Click at a spot of the last screenshot. app: the app whose window is there (as "
     "windows names it); refused when it is another, or a window that runs commands.",
     "inputSchema": {"type": "object", "required": ["app", "x", "y"], "properties": {
         "app": {"type": "string"}, "x": {"type": "integer"}, "y": {"type": "integer"},
         "button": {"type": "string", "enum": list(BUTTONS)}, "double": {"type": "boolean"}}}},
    {"name": "drag", "description": "Press the left button at one spot of the last screenshot and let go at another; both "
     "in app's window.", "inputSchema": {"type": "object", "required": ["app", "x", "y", "to_x", "to_y"], "properties": {
         "app": {"type": "string"}, "x": {"type": "integer"}, "y": {"type": "integer"},
         "to_x": {"type": "integer"}, "to_y": {"type": "integer"}}}},
    {"name": "scroll", "description": "Turn the mouse wheel at a spot of the last screenshot, in app's window.",
     "inputSchema": {"type": "object", "required": ["app", "x", "y", "direction"], "properties": {
         "app": {"type": "string"}, "x": {"type": "integer"}, "y": {"type": "integer"},
         "direction": {"type": "string", "enum": list(WHEEL)}, "amount": {"type": "integer", "minimum": 1, "maximum": 20}}}},
    {"name": "type", "description": "Type text into the window that has the keyboard, which must be app's.",
     "inputSchema": {"type": "object", "required": ["app", "text"], "properties": {
         "app": {"type": "string"}, "text": {"type": "string"}}}},
    {"name": "key", "description": "Press keys in the window that has the keyboard, which must be app's: one or more "
     "combinations with spaces between, like \"ctrl+s\" or \"Tab Tab Return\" (X keysym names, never codes). A "
     "combination that holds ctrl, alt or super must be the last of its act.",
     "inputSchema": {"type": "object", "required": ["app", "keys"], "properties": {
         "app": {"type": "string"}, "keys": {"type": "string"}}}},
]
ACTS = {"click", "drag", "scroll", "type", "key"}


class Server:
    def __init__(self, desk, run=run, grab=grab, state=STATE, now=time.time, idle=IDLE):
        self.desk, self.run, self.grab, self.state, self.now, self.idle = desk, run, grab, state, now, idle
        self.pid = os.getpid()
        self.last = None      # (desktop w, h, screenshot w, h) of the last screenshot
        self.left_at = None   # where the pointer was when the tool last looked or moved it
        self.img = None

    # check 4 and the log
    def _file(self, name, flags):
        os.makedirs(self.state, mode=0o700, exist_ok=True)
        fd = os.open(os.path.join(self.state, name), flags | os.O_CREAT | getattr(os, "O_NOFOLLOW", 0), 0o600)
        os.fchmod(fd, 0o600)
        return fd

    def claim(self):
        fd = self._file("desktop.lock", os.O_RDWR)
        try:
            fcntl.flock(fd, fcntl.LOCK_EX)
            held = os.read(fd, 100).split()
            if len(held) >= 2 and held[0].isdigit():
                pid, at = int(held[0]), float(held[1])
                # the holder's idle limit, not this session's own
                limit = int(held[2]) if len(held) >= 3 and held[2].isdigit() and int(held[2]) > 0 else IDLE
                idle = self.now() - at
                if pid != self.pid and alive(pid) and idle < limit:
                    raise Refused(f"the desktop is in use by another agent session (idle {int(idle)}s): it is free when "
                                  f"that session ends or after {int(limit // 60) or limit} idle "
                                  f"{'minutes' if limit >= 60 else 'seconds'}")
            os.lseek(fd, 0, 0)
            os.ftruncate(fd, 0)
            os.write(fd, f"{self.pid} {self.now()} {int(self.idle)}\n".encode())
        finally:
            os.close(fd)

    def close(self):
        """The session ended: the desktop is free for another at once."""
        try:
            fd = self._file("desktop.lock", os.O_RDWR)
        except OSError:
            return
        try:
            fcntl.flock(fd, fcntl.LOCK_EX)
            held = os.read(fd, 100).split()
            if held and held[0] == str(self.pid).encode():
                os.ftruncate(fd, 0)
        finally:
            os.close(fd)

    def log(self, tool, app, what):
        try:
            fd = self._file("desktop.log", os.O_WRONLY | os.O_APPEND)
            stamp = datetime.datetime.fromtimestamp(self.now(), datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
            # an app's name is the agent's text: no control character or line break, at most 40 characters
            os.write(fd, f"{stamp} {tool} app={printable(app)[:40]} {printable(what)}\n".encode())
            os.close(fd)
        except OSError:
            pass

    # the screenshot and its spots
    def screenshot(self):
        img = self.grab()
        w, h = img.size
        ws, hs = scaled(w, h)
        self.img, self.last, self.left_at = img, (w, h, ws, hs), self.desk.pointer()
        small = img if (ws, hs) == (w, h) else img.resize((ws, hs), 1)  # 1: Pillow's LANCZOS
        return [{"type": "text", "text": f"the desktop at {ws}x{hs} (it is {w}x{h}); spots are pixels of this picture"},
                png(small)]

    def spot(self, args, kx="x", ky="y"):
        w, h, ws, hs = self.last
        x, y = need_int(args, kx), need_int(args, ky)
        if not (0 <= x < ws and 0 <= y < hs):
            raise Refused(f"({x}, {y}) is outside the screenshot ({ws}x{hs})")
        return min(w - 1, round(x * w / ws)), min(h - 1, round(y * h / hs))

    def zoom(self, args):
        if not self.last:
            raise Refused("take a screenshot first: the area is in its pixels")
        w, h, ws, hs = self.last
        x, y, zw, zh = (need_int(args, k, 0) for k in ("x", "y", "width", "height"))
        if zw < 1 or zh < 1 or x + zw > ws or y + zh > hs:
            raise Refused(f"the area must be inside the screenshot ({ws}x{hs})")
        box = (math.floor(x * w / ws), math.floor(y * h / hs), min(w, math.ceil((x + zw) * w / ws)), min(h, math.ceil((y + zh) * h / hs)))
        bw, bh = box[2] - box[0], box[3] - box[1]
        if max(bw, bh) > LONG or bw * bh > PIXELS:
            raise Refused(f"that area is {bw}x{bh} on the desktop: zoom on a smaller one (at most {LONG} on a side and "
                          f"{PIXELS / 1e6:.2f} megapixels)")
        return [{"type": "text", "text": f"the area at full size, {bw}x{bh}"}, png(self.img.crop(box))]

    def windows(self):
        lines = [f"{w['app']}: {w['title']}" + (" (hidden)" if w["hidden"] else "") for w in self.desk.windows()]
        return [{"type": "text", "text": "\n".join(lines) or "no windows"}]

    # checks 1 to 3
    def ready(self):
        if not self.last:
            raise Refused("take a screenshot first")
        if tuple(self.desk.size()) != self.last[:2]:
            raise Refused("the desktop changed size: take a new screenshot")
        if tuple(self.desk.pointer()) != tuple(self.left_at):
            raise Refused("someone moved the mouse: take a new screenshot first")

    @staticmethod
    def named(args):
        app = args.get("app")
        if not isinstance(app, str) or not app.strip():
            raise Refused("say which app the act is for: app is required (its name as windows gives it)")
        return app.strip()

    @staticmethod
    def check(app, there):
        name, classes = there
        if name.lower() in SHELLS or any(c.lower() in SHELLS for c in classes):
            raise Refused(f"{name} runs commands: use Bash. Nothing was sent")
        if name == "unknown":
            raise Refused("the program of that window cannot be told: nothing was sent")
        if name.lower() != app.lower():
            raise Refused(f"that is {name}, not {app}: nothing was sent", logged=f"that is {name}, not the app named: nothing was sent")

    def xdo(self, argv, text=None, after=""):
        if self.run([XDOTOOL, *argv], input=text, env=env()) != 0:
            raise Refused(f"xdotool failed{' after ' + after if after else ''}: the act may be partly done; take a new "
                          "screenshot")

    def again(self, app, done, said):
        """Checks 1 to 3 before each part of a type or key act. done: whether a part went out; said: how much did."""
        try:
            self.ready()
            self.check(app, self.desk.focused_app())
        except Refused as e:
            if not done:
                raise
            raise Refused(f"{said}; the rest were not: {bare(str(e))}", logged=f"{said}; the rest were not: {bare(e.logged)}") from None

    def typing(self, app, text):
        # xdotool 3.20160805 drops a newline (its keymap gives \r for Return), and would press Return for a \r and Tab
        # for a \t unchecked: each run of text is typed, and each line break and tab pressed as its own key; checks 1
        # to 3 run again before every one of them
        done = returns = 0
        try:
            for kind, piece, upto in pieces(text):
                said = f"the first {done} of {len(text)} characters were typed" + \
                    (f", {returns} Return{'s' if returns != 1 else ''} among them" if returns else "")
                self.again(app, done, said)
                if kind == "type":
                    self.xdo(["type", "--clearmodifiers", "--file", "-"], text=piece, after=said if done else "")
                else:
                    self.xdo(["key", "--clearmodifiers", piece], after=said if done else "")
                    returns += piece == "Return"
                done = upto
        finally:
            if done:
                self.log("type", app, f"{len(text)} characters" if done == len(text) else f"{done} of {len(text)} characters")
        return [{"type": "text", "text": "done"}]

    def pressing(self, app, combos):
        # one combination per xdotool call (it would read a command's name in its arguments as a next command), each
        # after checks 1 to 3 again
        sent = 0
        try:
            for c in combos:
                said = f"the first {sent} of {len(combos)} key combinations were sent"
                self.again(app, sent, said)
                self.xdo(["key", "--clearmodifiers", c], after=said if sent else "")
                sent += 1
        finally:
            if sent:
                self.log("key", app, f"{sent} keys" if sent == len(combos) else f"{sent} of {len(combos)} keys")
        return [{"type": "text", "text": "done"}]

    def act(self, name, args):
        app = self.named(args)
        if name == "type":
            text = args.get("text")
            if not isinstance(text, str) or not text or "\0" in text:
                raise Refused("text must be some text")
            return self.typing(app, text)
        if name == "key":
            return self.pressing(app, keys(args.get("keys"), self.desk.keysym_ok))
        self.ready()
        x, y = self.spot(args)
        self.check(app, self.desk.app_at(x, y))
        if name == "click":
            button = args.get("button", "left")
            if button not in BUTTONS:
                raise Refused("button is left, middle or right")
            self.xdo(["mousemove", str(x), str(y), "click", *(["--repeat", "2"] if args.get("double") is True else []), BUTTONS[button]])
            what = f"{button} at {x},{y}"
        elif name == "drag":
            tx, ty = self.spot(args, "to_x", "to_y")
            self.check(app, self.desk.app_at(tx, ty))
            mx, my = (x + tx) // 2, (y + ty) // 2
            self.xdo(["mousemove", str(x), str(y), "mousedown", "1", "sleep", "0.1", "mousemove", str(mx), str(my),
                      "sleep", "0.1", "mousemove", str(tx), str(ty), "sleep", "0.1", "mouseup", "1"])
            what = f"from {x},{y} to {tx},{ty}"
        else:
            direction, amount = args.get("direction"), args.get("amount", 1)
            if direction not in WHEEL:
                raise Refused("direction is up, down, left or right")
            amount = need_int({"amount": amount}, "amount", 1)
            if amount > 20:
                raise Refused("amount is at most 20")
            self.xdo(["mousemove", str(x), str(y), "click", "--repeat", str(amount), "--delay", "50", WHEEL[direction]])
            what = f"{direction} {amount} at {x},{y}"
        self.left_at = self.desk.pointer()
        self.log(name, app, what)
        return [{"type": "text", "text": "done"}]

    def call(self, name, args):
        if name not in {t["name"] for t in TOOLS}:
            raise Refused(f"no tool {name}")
        self.claim()
        if name == "screenshot":
            return self.screenshot()
        if name == "zoom":
            return self.zoom(args)
        if name == "windows":
            return self.windows()
        try:
            return self.act(name, args)
        except Refused as e:
            self.log(name, args.get("app") if isinstance(args.get("app"), str) else "-", f"refused: {e.logged}")
            raise

    def handle(self, msg):
        if not isinstance(msg, dict):
            return {"jsonrpc": "2.0", "id": None, "error": {"code": -32600, "message": "not a request"}}
        mid, method, params = msg.get("id"), msg.get("method"), msg.get("params")
        if params is None:
            params = {}
        if mid is None:
            return None  # a notification
        if not isinstance(params, dict):
            return {"jsonrpc": "2.0", "id": mid, "error": {"code": -32602, "message": "params must be an object"}}
        if method == "initialize":
            v = params.get("protocolVersion")
            return ok(mid, {"protocolVersion": v if v in VERSIONS else "2025-06-18", "capabilities": {"tools": {}},
                            "serverInfo": {"name": "ade-desktop", "version": "1"}})
        if method == "ping":
            return ok(mid, {})
        if method == "tools/list":
            return ok(mid, {"tools": TOOLS})
        if method == "tools/call":
            args = params.get("arguments") or {}
            try:
                content = self.call(params.get("name"), args if isinstance(args, dict) else {})
                return ok(mid, {"content": content, "isError": False})
            except Refused as e:
                return ok(mid, {"content": [{"type": "text", "text": str(e)}], "isError": True})
            except Exception as e:  # noqa: BLE001 - the session goes on; the answer names the kind, not the details
                return ok(mid, {"content": [{"type": "text", "text": f"the desktop tool failed ({type(e).__name__})"}], "isError": True})
        return {"jsonrpc": "2.0", "id": mid, "error": {"code": -32601, "message": f"no method {method}"}}


def keys(value, keysym_ok):
    """The key combinations, each checked: keysyms (or xdotool's modifier names) joined by +, nothing xdotool would read
    as an option or as another of its commands."""
    if not isinstance(value, str) or not value.split():
        raise Refused("keys must be one or more key combinations, like ctrl+s")
    combos = value.split()
    if len(combos) > 50:
        raise Refused("at most 50 key combinations at a time")
    for c in combos:
        parts = c.split("+")
        if not all(p and all(ch.isascii() and (ch.isalnum() or ch == "_") for ch in p) for p in parts):
            raise Refused(f"{c} is not a key combination (X keysym names joined by +, like ctrl+s)",
                          logged="keys that are no key combinations: nothing was sent")
        if any(coded(p) for p in parts):
            raise Refused(f"{c} is a key code: write each key by its name (like t, Return or ctrl+s). Nothing was sent",
                          logged="a key written as a code: nothing was sent")
        if not all(p.lower() in ALIASES or keysym_ok(p) for p in parts):
            raise Refused(f"{c} is not a key combination (X keysym names joined by +, like ctrl+s)",
                          logged="keys that are no key combinations: nothing was sent")
    for c in combos[:-1]:
        if any(p.lower() in HOLDS for p in c.split("+")):
            raise Refused(f"{c} holds ctrl, alt or super, so it can open or switch windows: it must be the last key "
                          "combination of an act; send the rest in another. Nothing was sent",
                          logged="keys after a combination with ctrl, alt or super: nothing was sent")
    return combos


def coded(p):
    """A key written as a number, which no one reading the keys can check: 0x74 (a keysym), U0074 (a code point) or 28
    (xdotool reads a number as a key code)."""
    return p[:2].lower() == "0x" or (p[0] == "U" and len(p) > 1 and set(p[1:]) <= HEX) or (len(p) > 1 and p.isdigit())


def pieces(text):
    """Typed text in the order it is sent: ("type", a run of text), ("key", "Return") for a line break (\r\n, \r or \n)
    and ("key", "Tab") for a tab; each with how many of the text's characters are done after it."""
    out, start, i = [], 0, 0
    while i < len(text):
        if text[i] in "\r\n\t":
            if start < i:
                out.append(("type", text[start:i], i))
            n = 2 if text.startswith("\r\n", i) else 1
            out.append(("key", "Tab" if text[i] == "\t" else "Return", i + n))
            i = start = i + n
        else:
            i += 1
    if start < len(text):
        out.append(("type", text[start:], len(text)))
    return out


def ok(mid, result):
    return {"jsonrpc": "2.0", "id": mid, "result": result}


def png(img):
    buf = io.BytesIO()
    img.save(buf, "PNG")
    return {"type": "image", "data": base64.b64encode(buf.getvalue()).decode(), "mimeType": "image/png"}


def serve(server, inp, out):
    for line in iter(inp.readline, b""):
        if not line.strip():
            continue
        try:
            msg = json.loads(line)
        except ValueError:
            reply = {"jsonrpc": "2.0", "id": None, "error": {"code": -32700, "message": "not JSON"}}
        else:
            reply = server.handle(msg)
        if reply is not None:
            out.write(json.dumps(reply) + "\n")
            out.flush()
    server.close()


def main(argv):
    if not os.path.exists(MARK):
        print(f"ade-desktop-mcp: this runs only in an ADE Computer's container (no {MARK})", file=sys.stderr)
        sys.exit(1)
    try:
        desk = X11(DISPLAY)
    except (NoDisplay, OSError):
        print(f"ade-desktop-mcp: no desktop answers on {DISPLAY}", file=sys.stderr)
        sys.exit(1)
    idle = IDLE
    try:
        idle = max(1, int(os.environ.get("ADE_DESKTOP_IDLE", IDLE)))
    except ValueError:
        pass
    serve(Server(desk, idle=idle), sys.stdin.buffer, sys.stdout)


if __name__ == "__main__":
    main(sys.argv[1:])
