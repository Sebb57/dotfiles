"""Tiny terminal UI toolkit shared by the HUD panels (python stdlib only).

Raw terminal + alternate screen, a cell buffer flushed by diff (no flicker,
and "holes" so a kitty image can live under the UI), key parsing, and a few
drawing helpers. Colors come from ../palette.css.
"""

import os
import re
import select
import shutil
import signal
import subprocess
import sys
import termios
import threading
import time
import tty

# ── theme ────────────────────────────────────────────────────────────────────
# Colors come from ../palette.css (shared with waybar and Hyprland).

PALETTE_FILE = os.path.join(os.path.dirname(os.path.dirname(os.path.realpath(__file__))), "palette.css")

# fallbacks if palette.css is missing or incomplete
_DEFAULTS = {
    "screen": "#11100d", "text": "#ddd0b3", "text_dim": "#8c8271", "rule": "#3f392e",
    "accent": "#e3a93f", "alt": "#d4733a", "ok": "#a3c46a", "warn": "#e3a93f",
    "crit": "#e0583e", "case": "#d8cbae", "ink": "#15130f",
}


def load_palette(path=PALETTE_FILE):
    colors = dict(_DEFAULTS)
    try:
        with open(path) as f:
            for name, hexval in re.findall(r"@define-color\s+(\w+)\s+(#[0-9a-fA-F]{6})", f.read()):
                colors[name] = hexval
    except OSError:
        pass
    return colors


PALETTE = load_palette()

# semantic names used by the panels
THEME = {
    "fg": PALETTE["text"],
    "dim": PALETTE["text_dim"],
    "line": PALETTE["rule"],
    "accent": PALETTE["accent"],
    "alt": PALETTE["alt"],
    "ok": PALETTE["ok"],
    "warn": PALETTE["warn"],
    "crit": PALETTE["crit"],
    "bg": PALETTE["screen"],
    "case": PALETTE["case"],
    "ink": PALETTE["ink"],
}


def _rgb(color):
    h = THEME.get(color, color).lstrip("#")
    return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)


def style(fg=None, bg=None, bold=False, rev=False):
    """SGR escape for a style. No bg keeps kitty's translucent background."""
    parts = ["0"]
    if bold:
        parts.append("1")
    if rev:
        parts.append("7")
    if fg:
        parts.append("38;2;%d;%d;%d" % _rgb(fg))
    if bg:
        parts.append("48;2;%d;%d;%d" % _rgb(bg))
    return "\x1b[" + ";".join(parts) + "m"


S = {
    "base": style("fg"),
    "bold": style("fg", bold=True),
    "dim": style("dim"),
    "line": style("line"),
    "accent": style("accent"),
    "accentb": style("accent", bold=True),
    "alt": style("alt"),
    "altb": style("alt", bold=True),
    "ok": style("ok"),
    "warn": style("warn"),
    "crit": style("crit"),
    # inverted blocks: beige "case" label on the black screen
    "tag": style("ink", "case", bold=True),
    "tagalt": style("ink", "alt", bold=True),
    "sel": style("ink", "case", bold=True),
}


def level(frac, warn=0.6, crit=0.85):
    """ok / warn / crit style for a 0..1 load."""
    if frac >= crit:
        return S["crit"]
    if frac >= warn:
        return S["warn"]
    return S["ok"]


SPARK = "▁▂▃▄▅▆▇█"


def clip(text, width):
    text = str(text)
    if width <= 0:
        return ""
    return text if len(text) <= width else text[: max(0, width - 1)] + "…"


def human_bytes(n):
    for unit in ("B", "K", "M", "G", "T"):
        if abs(n) < 1024 or unit == "T":
            return f"{n:.1f}{unit}" if unit not in ("B", "K") else f"{n:.0f}{unit}"
        n /= 1024
    return f"{n:.1f}T"


def fmt_hm(seconds):
    """1h05 / 33m — for long durations (battery time, uptime)."""
    minutes = max(0, int(seconds)) // 60
    h, m = divmod(minutes, 60)
    return f"{h}h{m:02}" if h else f"{m}m"


def fmt_duration(seconds):
    seconds = max(0, int(seconds))
    h, rem = divmod(seconds, 3600)
    m, s = divmod(rem, 60)
    return f"{h}:{m:02}:{s:02}" if h else f"{m:02}:{s:02}"


# ── processes ────────────────────────────────────────────────────────────────


def run(cmd, timeout=3):
    """Run a command, return stdout ('' on any failure)."""
    try:
        res = subprocess.run(
            cmd,
            shell=isinstance(cmd, str),
            capture_output=True,
            text=True,
            timeout=timeout,
        )
        return res.stdout
    except (OSError, subprocess.SubprocessError):
        return ""


def run_ok(cmd, timeout=15):
    """Run a command, return (ok, combined output)."""
    try:
        res = subprocess.run(
            cmd,
            shell=isinstance(cmd, str),
            capture_output=True,
            text=True,
            timeout=timeout,
        )
        return res.returncode == 0, (res.stdout + res.stderr).strip()
    except (OSError, subprocess.SubprocessError) as e:
        return False, str(e)


def spawn(cmd):
    """Start a program detached from the HUD (it survives the HUD closing)."""
    subprocess.Popen(
        cmd,
        shell=isinstance(cmd, str),
        stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )


class Poller:
    """Calls fn() every `interval` seconds in a thread; latest result in .value."""

    def __init__(self, fn, interval, initial=None):
        self.fn = fn
        self.interval = interval
        self.value = initial
        self._wake = threading.Event()
        self._stopped = False
        threading.Thread(target=self._loop, daemon=True).start()

    def stop(self):
        self._stopped = True
        self._wake.set()

    def _loop(self):
        while not self._stopped:
            try:
                self.value = self.fn()
            except Exception:  # a failing probe must never kill the UI
                pass
            self._wake.wait(self.interval)
            self._wake.clear()

    def poke(self):
        """Refresh now instead of waiting for the next tick."""
        self._wake.set()


class Task:
    """One background action at a time, with a status line for the UI."""

    def __init__(self):
        self.busy = False
        self.status = ""
        self.status_ok = True
        self._status_until = 0.0

    def start(self, label, fn, done=None):
        if self.busy:
            return
        self.busy = True
        self.set_status(label + " …", True, hold=600)

        def work():
            try:
                ok, msg = fn()
            except Exception as e:
                ok, msg = False, str(e)
            self.busy = False
            self.set_status(msg or ("done" if ok else "failed"), ok)
            if done:
                done()

        threading.Thread(target=work, daemon=True).start()

    def set_status(self, text, ok=True, hold=4):
        self.status = text.splitlines()[-1] if text else ""
        self.status_ok = ok
        self._status_until = time.monotonic() + hold

    def current(self):
        if time.monotonic() > self._status_until:
            return ""
        return self.status


# ── keys ─────────────────────────────────────────────────────────────────────

_SEQ = {
    "[A": "up", "[B": "down", "[C": "right", "[D": "left",
    "OA": "up", "OB": "down", "OC": "right", "OD": "left",
    "[H": "home", "[F": "end", "OH": "home", "OF": "end",
    "[5~": "pgup", "[6~": "pgdn", "[Z": "btab", "[3~": "delete",
}
_CSI = re.compile(r"\x1b(\[[0-9;?]*[A-Za-z~]|O[A-Z])")


def parse_keys(data):
    keys = []
    i = 0
    while i < len(data):
        ch = data[i]
        if ch == "\x1b":
            m = _CSI.match(data, i)
            if m:
                seq = m.group(1)
                # drop modifier params: "[1;5C" -> "[C"
                base = re.sub(r"\[[0-9;]+([A-Za-z])", r"[\1", seq)
                keys.append(_SEQ.get(seq, _SEQ.get(base, "")))
                i = m.end()
                continue
            keys.append("esc")
        elif ch in "\r\n":
            keys.append("enter")
        elif ch in "\x7f\x08":
            keys.append("backspace")
        elif ch == "\t":
            keys.append("tab")
        elif ch == " ":
            keys.append("space")
        elif ch == "\x03":
            keys.append("ctrl-c")
        else:
            keys.append(ch)
        i += 1
    return [k for k in keys if k]


# ── screen ───────────────────────────────────────────────────────────────────


class Screen:
    def __init__(self):
        self.holes = []  # (x, y, w, h) never drawn: kitty images live there
        self.resize()

    def resize(self):
        size = shutil.get_terminal_size((80, 24))
        self.w, self.h = size.columns, size.lines
        self.prev = None
        self.clear()

    def invalidate(self):
        self.prev = None

    def clear(self):
        blank = (" ", S["base"])
        self.cells = [[blank] * self.w for _ in range(self.h)]

    def put(self, x, y, text, st=None):
        if not 0 <= y < self.h:
            return
        st = st or S["base"]
        row = self.cells[y]
        for i, ch in enumerate(str(text)):
            cx = x + i
            if cx >= self.w:
                break
            if cx >= 0:
                row[cx] = (ch, st)

    def fill(self, x, y, w, h, ch=" ", st=None):
        for yy in range(y, y + h):
            self.put(x, yy, ch * w, st)

    def frame(self, x, y, w, h, title=None, right=None, st=None):
        st = st or S["line"]
        self.put(x, y, "┌" + "─" * (w - 2) + "┐", st)
        for yy in range(y + 1, y + h - 1):
            self.put(x, yy, "│", st)
            self.put(x + w - 1, yy, "│", st)
        self.put(x, y + h - 1, "└" + "─" * (w - 2) + "┘", st)
        # corner accents
        self.put(x, y, "▛", S["accent"])
        self.put(x + w - 1, y + h - 1, "▟", S["alt"])
        if title:
            self.put(x + 2, y, f" {title} ", S["tag"])
        if right:
            self.put(x + w - len(right) - 4, y, f" {right} ", S["accent"])

    def hline(self, x, y, w, st=None, left="├", right="┤"):
        self.put(x, y, left + "─" * (w - 2) + right, st or S["line"])

    def gauge(self, x, y, w, frac, st=None):
        frac = min(max(frac, 0.0), 1.0)
        full = int(round(frac * w))
        self.put(x, y, "█" * full, st or level(frac))
        self.put(x + full, y, "░" * (w - full), S["line"])

    def spark(self, x, y, values, w, top=100.0, st=None):
        values = list(values)[-w:]
        pad = w - len(values)
        self.put(x, y, "▁" * pad, S["line"])
        line = "".join(SPARK[min(len(SPARK) - 1, max(0, int(v / top * (len(SPARK) - 1) + 0.5)))] for v in values)
        self.put(x + pad, y, line, st or S["accent"])

    def keys_hint(self, x, y, pairs, width):
        """[key] label  [key] label … clipped to width."""
        cx = x
        for k, label in pairs:
            need = len(k) + len(label) + 4
            if cx + need - x > width:
                break
            self.put(cx, y, f"[{k}]", S["accent"])
            self.put(cx + len(k) + 3, y, label, S["dim"])
            cx += need
        return cx

    def _in_hole(self, x, y):
        for hx, hy, hw, hh in self.holes:
            if hx <= x < hx + hw and hy <= y < hy + hh:
                return True
        return False

    def flush(self):
        out = []
        cur = None
        prev = self.prev
        for y in range(self.h):
            row = self.cells[y]
            prow = prev[y] if prev else None
            x = 0
            while x < self.w:
                if (prow is None or row[x] != prow[x]) and not self._in_hole(x, y):
                    out.append(f"\x1b[{y + 1};{x + 1}H")
                    while (
                        x < self.w
                        and (prow is None or row[x] != prow[x])
                        and not self._in_hole(x, y)
                    ):
                        ch, st = row[x]
                        if st != cur:
                            out.append(st)
                            cur = st
                        out.append(ch)
                        x += 1
                else:
                    x += 1
        self.prev = [r[:] for r in self.cells]
        if out:
            sys.stdout.write("".join(out))
            sys.stdout.flush()


# ── app ──────────────────────────────────────────────────────────────────────


class Page:
    title = "HUD"

    def __init__(self, app):
        self.app = app

    def enter(self):
        pass

    def leave(self):
        pass

    def key(self, k):
        pass

    def update(self):
        pass

    def draw(self, scr):
        pass

    def after_flush(self):
        """Hook to write raw escapes (kitty images) after the text pass."""


class App:
    def __init__(self, fps=20):
        self.fps = fps
        self.page = None
        self.running = True
        self.scr = None
        self._resized = False
        self._fd = sys.stdin.fileno()
        self._saved = None

    # terminal state
    def _raw(self):
        tty.setraw(self._fd)
        sys.stdout.write("\x1b[?1049h\x1b[?25l\x1b[?7l\x1b[2J")
        sys.stdout.flush()

    def _restore(self):
        sys.stdout.write("\x1b[0m\x1b[?7h\x1b[?25h\x1b[?1049l")
        sys.stdout.flush()
        if self._saved:
            termios.tcsetattr(self._fd, termios.TCSADRAIN, self._saved)

    def external(self, cmd, env=None):
        """Run an interactive program (htop, nmtui…) in this window, then come back."""
        self._restore()
        try:
            subprocess.call(cmd, shell=isinstance(cmd, str), env=env)
        except OSError:
            pass
        self._raw()
        self.scr.resize()
        self.on_resize()

    def switch(self, page):
        if self.page:
            self.page.leave()
        self.page = page
        self.scr.holes = []
        sys.stdout.write("\x1b[2J")
        self.scr.invalidate()
        page.enter()

    def quit(self):
        self.running = False

    def on_resize(self):
        if self.page and hasattr(self.page, "resized"):
            self.page.resized()

    def run(self, first_page):
        def _exit(*_):
            raise SystemExit(0)

        signal.signal(signal.SIGTERM, _exit)
        signal.signal(signal.SIGHUP, _exit)
        signal.signal(signal.SIGWINCH, lambda *_: setattr(self, "_resized", True))

        self._saved = termios.tcgetattr(self._fd)
        self._raw()
        try:
            self.scr = Screen()
            self.switch(first_page(self) if isinstance(first_page, type) else first_page)
            frame = 1.0 / self.fps
            while self.running:
                if self._resized:
                    self._resized = False
                    self.scr.resize()
                    sys.stdout.write("\x1b[2J")
                    self.on_resize()
                ready, _, _ = select.select([self._fd], [], [], frame)
                if ready:
                    data = os.read(self._fd, 4096).decode(errors="ignore")
                    for k in parse_keys(data):
                        if k == "ctrl-c":
                            self.quit()
                        else:
                            self.page.key(k)
                        if not self.running:
                            break
                if not self.running:
                    break
                self.page.update()
                self.scr.clear()
                self.page.draw(self.scr)
                self.scr.flush()
                self.page.after_flush()
        finally:
            if self.page:
                self.page.leave()
            self._restore()
