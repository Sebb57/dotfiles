#!/usr/bin/env python3
"""AUDIO//LINK — floating now-playing panel (SUPER + M).

Album art (kitty graphics, or blocks elsewhere), live cava bars, progress,
and keyboard controls through playerctl. Spotify first, any MPRIS player else.
"""

import fcntl
import hashlib
import os
import struct
import subprocess
import sys
import termios
import threading
import time
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))

from lib import S, SPARK, THEME, App, Page, Poller, clip, fmt_duration, run, spawn, style  # noqa: E402

CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME", os.path.expanduser("~/.cache")), "hud")
PLAYERS = "spotify,%any"
SEP = "\x1f"
FIELDS = ["playerName", "status", "artist", "title", "album", "mpris:artUrl", "mpris:length", "position", "volume"]
KITTY = bool(os.environ.get("KITTY_WINDOW_ID")) or os.environ.get("TERM") == "xterm-kitty"


def ctl(*args):
    return run(["playerctl", "-p", PLAYERS, *args]).strip()


def player_state():
    out = run(["playerctl", "-p", PLAYERS, "metadata", "--format", SEP.join("{{%s}}" % f for f in FIELDS)])
    parts = out.rstrip("\n").split(SEP)
    if len(parts) != len(FIELDS):
        return None
    d = dict(zip(FIELDS, parts))

    def num(v):
        try:
            return float(v)
        except ValueError:
            return 0.0

    return {
        "player": d["playerName"],
        "status": d["status"],
        "artist": d["artist"],
        "title": d["title"],
        "album": d["album"],
        "art": d["mpris:artUrl"],
        "length": num(d["mpris:length"]) / 1e6,
        "position": num(d["position"]) / 1e6,
        "volume": num(d["volume"]),
        "shuffle": ctl("shuffle"),
        "loop": ctl("loop"),
        "at": time.monotonic(),
    }


def fetch_art(url):
    """Download (once) and return a local path for an MPRIS art url."""
    if not url:
        return None
    if url.startswith("file://"):
        return urllib.request.url2pathname(url[7:])
    url = url.replace("https://open.spotify.com/image/", "https://i.scdn.co/image/")
    os.makedirs(os.path.join(CACHE, "art"), exist_ok=True)
    path = os.path.join(CACHE, "art", hashlib.sha1(url.encode()).hexdigest())
    if not os.path.exists(path):
        tmp = path + ".part"
        with urllib.request.urlopen(url, timeout=8) as resp, open(tmp, "wb") as f:
            f.write(resp.read())
        os.replace(tmp, path)
    return path


def cell_ratio():
    """Terminal cell width/height from the pixel size kitty reports."""
    try:
        rows, cols, xpx, ypx = struct.unpack("HHHH", fcntl.ioctl(1, termios.TIOCGWINSZ, b"\0" * 8))
        if xpx and ypx:
            return (xpx / cols) / (ypx / rows)
    except OSError:
        pass
    return 0.5


class Cava:
    """cava in raw ascii mode; .bars holds the latest frame."""

    def __init__(self):
        self.proc = None
        self.bars = []
        self.shape = (0, 0)

    def start(self, count, height):
        if (count, height) == self.shape and self.proc and self.proc.poll() is None:
            return
        self.stop()
        self.shape = (count, height)
        if count <= 0 or height <= 0:
            return
        os.makedirs(CACHE, exist_ok=True)
        conf = os.path.join(CACHE, "cava.conf")
        with open(conf, "w") as f:
            f.write(
                "[general]\n"
                f"bars = {count}\nframerate = 30\nautosens = 1\n"
                "[output]\n"
                "method = raw\nraw_target = /dev/stdout\ndata_format = ascii\n"
                f"ascii_max_range = {height * 8}\nbar_delimiter = 59\nframe_delimiter = 10\n"
                "[smoothing]\nnoise_reduction = 70\n"
            )
        try:
            self.proc = subprocess.Popen(["cava", "-p", conf], stdout=subprocess.PIPE,
                                         stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL, text=True)
        except OSError:
            self.proc = None
            return
        threading.Thread(target=self._read, args=(self.proc,), daemon=True).start()

    def _read(self, proc):
        for line in proc.stdout:
            vals = line.strip().rstrip(";").split(";")
            try:
                self.bars = [int(v) for v in vals if v]
            except ValueError:
                pass

    def stop(self):
        if self.proc and self.proc.poll() is None:
            self.proc.terminate()
            try:
                self.proc.wait(1)
            except subprocess.TimeoutExpired:
                self.proc.kill()
        self.proc = None
        self.bars = []


def lerp_style(a, b, t):
    ca = [int(THEME[a][i:i + 2], 16) for i in (1, 3, 5)]
    cb = [int(THEME[b][i:i + 2], 16) for i in (1, 3, 5)]
    c = [round(x + (y - x) * t) for x, y in zip(ca, cb)]
    return style("#%02x%02x%02x" % tuple(c))


class MusicPage(Page):
    HINTS = [("spc", "play"), ("←→", "prev/next"), ("↑↓", "vol"), ("[ ]", "seek"),
             ("s", "shuffle"), ("r", "repeat"), ("o", "spotify"), ("q", "close")]

    def __init__(self, app):
        super().__init__(app)
        self.poll = Poller(player_state, 0.5)
        self.cava = Cava()
        self.art_url = None
        self.art_path = None
        self.art_out = None  # rendered chafa output for the current hole
        self.art_key = None
        self.art_drawn = False
        self.hole = None
        self.flash = ("", 0.0)

    # ── input
    def key(self, k):
        actions = {
            "space": ("play-pause",), "p": ("play-pause",),
            "right": ("next",), "n": ("next",), "l": ("next",),
            "left": ("previous",), "b": ("previous",), "h": ("previous",),
            "up": ("volume", "0.05+"), "k": ("volume", "0.05+"), "+": ("volume", "0.05+"),
            "down": ("volume", "0.05-"), "j": ("volume", "0.05-"), "-": ("volume", "0.05-"),
            "]": ("position", "10+"), "f": ("position", "10+"),
            "[": ("position", "10-"),
        }
        if k in actions:
            threading.Thread(target=lambda: (ctl(*actions[k]), self.poll.poke()), daemon=True).start()
            self.flash = (actions[k][0].upper(), time.monotonic())
        elif k == "s":
            st = self.poll.value or {}
            ctl("shuffle", "Off" if st.get("shuffle") == "On" else "On")
            self.poll.poke()
        elif k == "r":
            st = self.poll.value or {}
            nxt = {"None": "Playlist", "Playlist": "Track"}.get(st.get("loop"), "None")
            ctl("loop", nxt)
            self.poll.poke()
        elif k == "o":
            spawn(["spotify"])
            self.app.quit()
        elif k in ("q", "esc"):
            self.app.quit()

    # ── lifecycle
    def leave(self):
        self.cava.stop()
        if KITTY:
            sys.stdout.write("\x1b_Ga=d,d=A\x1b\\")
            sys.stdout.flush()

    def resized(self):
        self.art_drawn = False
        self.art_key = None

    def update(self):
        st = self.poll.value
        url = st["art"] if st else None
        if url != self.art_url:
            self.art_url = url
            self.art_path = None
            self.art_key = None
            if url:
                def load(u=url):
                    try:
                        path = fetch_art(u)
                    except Exception:
                        path = None
                    if self.art_url == u:
                        self.art_path = path
                threading.Thread(target=load, daemon=True).start()

    # ── drawing
    def draw(self, scr):
        w, h = scr.w, scr.h
        st = self.poll.value
        scr.frame(0, 0, w, h, "AUDIO//LINK", (st["player"].upper() if st else "OFFLINE"))
        scr.hline(0, h - 3, w)
        scr.keys_hint(2, h - 2, self.HINTS, w - 4)

        top, bottom = 2, h - 4
        art_h = bottom - top + 1
        art_w = min(int(round((art_h - 2) / cell_ratio())) + 2, w // 2 - 2)
        scr.frame(2, top, art_w, art_h, None, None, S["line"])
        self.hole = (3, top + 1, art_w - 2, art_h - 2)
        scr.holes = [self.hole]

        rx = 2 + art_w + 3
        rw = w - rx - 2
        if not st:
            self.cava.stop()
            scr.put(rx, top + 1, " NO SIGNAL ", S["tagm"])
            scr.put(rx, top + 3, "no media player running", S["dim"])
            scr.put(rx, top + 4, "[o] launch spotify", S["cyan"])
            scr.holes = []
            hx, hy, hw, hh = self.hole
            for i in range(hh):
                noise = "".join("░▒ "[(hash((i, j, int(time.time() * 4))) >> 3) % 3] for j in range(hw))
                scr.put(hx, hy + i, noise, S["line"])
            return

        playing = st["status"] == "Playing"
        scr.put(rx, top, " ▶ PLAYING " if playing else " ‖ PAUSED " if st["status"] == "Paused" else " ■ STOPPED ",
                S["tag"] if playing else S["tagm"])
        flags = []
        if st["shuffle"] == "On":
            flags.append("SHUF")
        if st["loop"] in ("Track", "Playlist"):
            flags.append("RPT:" + ("1" if st["loop"] == "Track" else "ALL"))
        vol = f"VOL {st['volume'] * 100:3.0f}%"
        right = "  ".join(flags + [vol])
        scr.put(rx + rw - len(right), top, right, S["cyan"])

        scr.put(rx, top + 2, clip(st["title"] or "—", rw), S["cyanb"])
        scr.put(rx, top + 3, clip(st["artist"], rw), S["magentab"])
        scr.put(rx, top + 4, clip(st["album"], rw), S["dim"])

        pos = st["position"] + (time.monotonic() - st["at"] if playing else 0)
        length = st["length"]
        if length:
            pos = min(pos, length)
        left, rt = fmt_duration(pos), fmt_duration(length) if length else "--:--"
        bw = rw - len(left) - len(rt) - 2
        filled = int(bw * (pos / length)) if length else 0
        scr.put(rx, top + 6, left, S["base"])
        scr.put(rx + len(left) + 1, top + 6, "━" * filled, S["cyan"])
        if filled < bw:
            scr.put(rx + len(left) + 1 + filled, top + 6, "╸" + "─" * (bw - filled - 1), S["line"])
        scr.put(rx + rw - len(rt), top + 6, rt, S["base"])

        flash, at = self.flash
        if flash and time.monotonic() - at < 0.8:
            scr.put(rx, top + 7, f"» {flash}", S["yellow"])

        # cava bars
        vy = top + 8
        vh = bottom - vy + 1
        count = (rw + 1) // 2
        self.cava.start(count, vh)
        bars = self.cava.bars if playing else []
        for row in range(vh):
            yy = bottom - row
            rst = lerp_style("cyan", "magenta", row / max(1, vh - 1))
            line = []
            for i in range(count):
                v = bars[i] if i < len(bars) else 0
                lvl = v - row * 8
                line.append("█" if lvl >= 8 else SPARK[lvl - 1] if lvl > 0 else ("▁" if row == 0 else " "))
            scr.put(rx, yy, " ".join(line), rst if bars else S["line"])

    def after_flush(self):
        if not self.hole or not self.poll.value:
            if self.art_drawn and KITTY:
                sys.stdout.write("\x1b_Ga=d,d=A\x1b\\")
                sys.stdout.flush()
            self.art_drawn = False
            return
        hx, hy, hw, hh = self.hole
        key = (self.art_path, hw, hh)
        if key != self.art_key:
            self.art_key = key
            self.art_out = self.render_art(hw, hh) if self.art_path else None
            self.art_drawn = False
        if self.art_drawn:
            return
        out = ["\x1b_Ga=d,d=A\x1b\\"] if KITTY else []
        # blank the hole, then place the art
        for i in range(hh):
            out.append(f"\x1b[{hy + i + 1};{hx + 1}H\x1b[0m" + " " * hw)
        if self.art_out:
            if KITTY:
                out.append(f"\x1b[{hy + 1};{hx + 1}H" + self.art_out)
            else:
                for i, line in enumerate(self.art_out.splitlines()[:hh]):
                    out.append(f"\x1b[{hy + i + 1};{hx + 1}H" + line)
        else:
            msg = "loading…" if self.art_url else "no art"
            out.append(f"\x1b[{hy + hh // 2 + 1};{hx + max(0, (hw - len(msg)) // 2) + 1}H{S['dim']}{msg}")
        sys.stdout.write("".join(out))
        sys.stdout.flush()
        self.art_drawn = bool(self.art_out)

    def render_art(self, w, h):
        cmd = ["chafa", "--animate", "off", "--polite", "on", "--relative", "on",
               "--align", "mid,mid", "--view-size", f"{w}x{h}", "-s", f"{w}x{h}",
               "--font-ratio", f"{cell_ratio():.3f}"]
        cmd += ["-f", "kitty"] if KITTY else ["-f", "symbols", "--symbols", "block+border+space"]
        out = run(cmd + [self.art_path], timeout=5)
        return out.rstrip("\n") or None


def main():
    App(fps=24).run(MusicPage)


if __name__ == "__main__":
    main()
