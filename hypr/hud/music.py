#!/usr/bin/env python3
"""NOW PLAYING — top pane of the music panel (SUPER + M).

Album art (kitty graphics, blocks elsewhere), track info, progress and
keyboard controls through playerctl. Spotify first, any MPRIS player else.
The visualizer is the real cava, running in the pane below (see hud/hud).
"""

import fcntl
import hashlib
import os
import struct
import sys
import termios
import threading
import time
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))

from lib import S, App, Page, Poller, clip, fmt_duration, run, spawn  # noqa: E402

HERE = os.path.dirname(os.path.realpath(__file__))
HUD = os.path.join(HERE, "hud")
CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME", os.path.expanduser("~/.cache")), "hud")
PLAYERS = "spotify,%any"
SEP = "\x1f"
FIELDS = ["playerName", "status", "artist", "title", "album", "mpris:artUrl", "mpris:length", "position", "volume"]
KITTY = bool(os.environ.get("KITTY_WINDOW_ID")) or os.environ.get("TERM") == "xterm-kitty"
# set by hud/hud: closing must take the whole window (cava pane included)
IN_PANEL = os.environ.get("HUD_PANEL") == "music"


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


class MusicPage(Page):
    HINTS = [("spc", "play"), ("←→", "prev/next"), ("↑↓", "vol"), ("[ ]", "seek"),
             ("s", "shuffle"), ("r", "repeat"), ("o", "spotify"), ("q", "close")]

    def __init__(self, app):
        super().__init__(app)
        self.poll = Poller(player_state, 0.5)
        self.art_url = None
        self.art_path = None
        self.art_out = None  # rendered chafa output for the current hole
        self.art_key = None
        self.art_drawn = False
        self.hole = None
        self.flash = ("", 0.0)

    # ── input
    def close(self):
        if IN_PANEL:
            spawn([HUD, "music"])  # same toggle as SUPER + M: closes kitty and cava
        self.app.quit()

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
            self.close()
        elif k in ("q", "esc"):
            self.close()

    # ── lifecycle
    def leave(self):
        self.poll.stop()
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
        scr.frame(0, 0, w, h, "NOW PLAYING", (st["player"].upper() if st else "OFFLINE"))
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
            scr.put(rx, top + 1, " NO SIGNAL ", S["tagalt"])
            scr.put(rx, top + 3, "no media player running", S["dim"])
            scr.put(rx, top + 4, "[o] launch spotify", S["accent"])
            scr.holes = []
            hx, hy, hw, hh = self.hole
            for i in range(hh):
                noise = "".join("░▒ "[(hash((i, j, int(time.time() * 4))) >> 3) % 3] for j in range(hw))
                scr.put(hx, hy + i, noise, S["line"])
            return

        playing = st["status"] == "Playing"
        label = " ▶ PLAYING " if playing else " ‖ PAUSED " if st["status"] == "Paused" else " ■ STOPPED "
        scr.put(rx, top, label, S["tag"] if playing else S["tagalt"])
        flags = []
        if st["shuffle"] == "On":
            flags.append("SHUF")
        if st["loop"] in ("Track", "Playlist"):
            flags.append("RPT:" + ("1" if st["loop"] == "Track" else "ALL"))
        if flags:
            right = "  ".join(flags)
            scr.put(rx + rw - len(right), top, right, S["accent"])

        scr.put(rx, top + 2, clip(st["title"] or "—", rw), S["accentb"])
        scr.put(rx, top + 3, clip(st["artist"], rw), S["altb"])
        scr.put(rx, top + 4, clip(st["album"], rw), S["dim"])

        # progress
        pos = st["position"] + (time.monotonic() - st["at"] if playing else 0)
        length = st["length"]
        if length:
            pos = min(pos, length)
        left, rt = fmt_duration(pos), fmt_duration(length) if length else "--:--"
        bw = rw - len(left) - len(rt) - 2
        filled = int(bw * (pos / length)) if length else 0
        py = top + 6
        scr.put(rx, py, left, S["base"])
        scr.put(rx + len(left) + 1, py, "━" * filled, S["accent"])
        if filled < bw:
            scr.put(rx + len(left) + 1 + filled, py, "╸" + "─" * (bw - filled - 1), S["line"])
        scr.put(rx + rw - len(rt), py, rt, S["base"])

        # player volume
        vy = py + 2
        if vy <= bottom:
            gw = max(6, rw - 10)
            scr.put(rx, vy, "VOL", S["dim"])
            scr.gauge(rx + 4, vy, gw, st["volume"], S["accent"])
            scr.put(rx + 5 + gw, vy, f"{st['volume'] * 100:3.0f}%", S["base"])

        flash, at = self.flash
        if flash and time.monotonic() - at < 0.8 and vy + 2 <= bottom:
            scr.put(rx, vy + 2, f"» {flash}", S["warn"])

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
    App(fps=15).run(MusicPage)


if __name__ == "__main__":
    main()
