#!/usr/bin/env python3
"""SYS//UTILS — keyboard driven utility panel (SUPER + U).

usage: utils.py [sys|top|net|bt|ctrl|cal|power]
"""

import calendar
import datetime
import glob
import os
import re
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))

import sysinfo  # noqa: E402
from lib import (  # noqa: E402
    S, App, Page, Poller, Task, clip, fmt_hm, human_bytes, level, run, run_ok, spawn,
)

HERE = os.path.dirname(os.path.realpath(__file__))
HUD = os.path.join(HERE, "hud")

# nmtui theme (ANSI names map to the palette through the HUD kitty colors)
NEWT_COLORS = (
    "root=lightgray,black;border=brown,black;window=lightgray,black;shadow=black,black;"
    "title=yellow,black;button=black,lightgray;actbutton=black,yellow;"
    "compactbutton=lightgray,black;checkbox=lightgray,black;actcheckbox=black,lightgray;"
    "entry=lightgray,black;disentry=gray,black;label=lightgray,black;listbox=lightgray,black;"
    "actlistbox=black,lightgray;sellistbox=black,lightgray;actsellistbox=black,yellow;"
    "textbox=lightgray,black;acttextbox=black,lightgray;emptyscale=,black;fullscale=,brown;"
    "helpline=lightgray,black;roottext=brown,black"
)


# ── shared chrome ────────────────────────────────────────────────────────────


class Panel(Page):
    """A page inside the SYS//UTILS frame: title, clock, hints, status."""

    name = ""
    hints = [("esc", "back")]

    def __init__(self, app):
        super().__init__(app)
        self.task = Task()

    def chrome(self, scr):
        w, h = scr.w, scr.h
        crumb = "SYS//UTILS" + (f" ▸ {self.name}" if self.name else "")
        scr.frame(0, 0, w, h, crumb, time.strftime("%H:%M:%S"))
        scr.hline(0, h - 3, w)
        end = scr.keys_hint(2, h - 2, self.hints, w - 4)
        status = self.task.current()
        if status:
            st = S["ok"] if self.task.status_ok else S["crit"]
            room = w - 4 - (end - 2) - 2
            if room > 8:
                text = clip(status, room)
                scr.put(w - 2 - len(text), h - 2, text, st)
        return 2, 2, w - 4, h - 6  # content x, y, w, h

    def leave(self):
        poll = getattr(self, "poll", None)
        if poll:
            poll.stop()

    def back(self):
        self.app.switch(MenuPage(self.app))

    def key(self, k):
        if k in ("esc", "backspace", "q"):
            self.back()


class ListMixin:
    """Up/down selection over self.items()."""

    sel = 0

    def move(self, k, count):
        if not count:
            self.sel = 0
            return False
        if k in ("up", "k"):
            self.sel = (self.sel - 1) % count
        elif k in ("down", "j", "tab"):
            self.sel = (self.sel + 1) % count
        elif k in ("home", "g"):
            self.sel = 0
        elif k in ("end", "G"):
            self.sel = count - 1
        else:
            return False
        return True


# ── menu ─────────────────────────────────────────────────────────────────────


class MenuPage(Panel, ListMixin):
    hints = [("↑↓", "select"), ("↵", "open"), ("1-8", "jump"), ("esc", "close")]

    ITEMS = [
        ("SYS", "cpu · ram · temps · fans · battery", "sys"),
        ("TOP", "process monitor (htop)", "top"),
        ("NET", "wifi networks", "net"),
        ("BT", "bluetooth devices", "bt"),
        ("CTRL", "volume · mic · brightness", "ctrl"),
        ("CAL", "clock · calendar", "cal"),
        ("MUSIC", "now playing  (SUPER + M)", "music"),
        ("POWER", "lock · suspend · reboot · shutdown", "power"),
    ]

    def __init__(self, app):
        super().__init__(app)
        self.sampler = SHARED_SAMPLER
        self.sel = getattr(app, "menu_sel", 0)
        if not hasattr(app, "links"):
            app.links = Poller(links_state, 3, {})

    def draw_links(self, scr, x, y, w):
        """One status line: wifi, bluetooth, volume, brightness."""
        st = self.app.links.value
        if not st:
            return
        cx = x
        for label, text, on in st["items"]:
            if cx + len(label) + len(text) + 4 > x + w:
                break
            scr.put(cx, y, label, S["dim"])
            scr.put(cx + len(label) + 1, y, text, S["accent"] if on else S["dim"])
            cx += len(label) + len(text) + 5

    def open(self, idx):
        self.app.menu_sel = idx
        open_page(self.app, self.ITEMS[idx][2])

    def key(self, k):
        if self.move(k, len(self.ITEMS)):
            return
        if k in ("enter", "right", "l", "space"):
            self.open(self.sel)
        elif k.isdigit() and 1 <= int(k) <= len(self.ITEMS):
            self.sel = int(k) - 1
            self.open(self.sel)
        elif k in ("esc", "q"):
            self.app.quit()

    def draw(self, scr):
        x, y, w, h = self.chrome(scr)
        host, kernel = sysinfo.host()
        scr.put(x, y, clip(f"{host.upper()} · LINUX {kernel}", w // 2), S["dim"])

        list_w = min(46, w // 2)
        for i, (label, desc, _) in enumerate(self.ITEMS):
            yy = y + 2 + i
            selected = i == self.sel
            if selected:
                scr.put(x, yy, " " * (list_w - 1), S["sel"])
                scr.put(x, yy, f" ▶ {i + 1}  {label:<6} {clip(desc, list_w - 15)}", S["sel"])
            else:
                scr.put(x + 3, yy, f"{i + 1}", S["dim"])
                scr.put(x + 6, yy, f"{label:<6}", S["accent"])
                scr.put(x + 13, yy, clip(desc, list_w - 15), S["base"])

        # live dashboard on the right
        d = self.sampler.tick()
        if not d:
            return
        dx = x + list_w + 2
        dw = w - list_w - 2
        for yy in range(y, y + h - 2):
            scr.put(dx - 2, yy, "│", S["line"])
        scr.put(x, y + h - 2, "─" * w, S["line"])
        scr.put(dx - 2, y + h - 2, "┴", S["line"])
        self.draw_links(scr, x, y + h - 1, w)
        gw = max(8, dw - 22)
        mem = d["mem"]
        rows = [
            ("CPU", d["cpu"] / 100, f"{d['cpu']:4.0f}%  {d['cpu_temp']:.0f}°C"),
            ("MEM", mem["used"] / mem["total"], f"{human_bytes(mem['used'])}/{human_bytes(mem['total'])}"),
        ]
        bat = d["bat"]
        if bat:
            arrow = {"Charging": "▲", "Discharging": "▼"}.get(bat["status"], "■")
            rows.append(("BAT", bat["capacity"] / 100, f"{bat['capacity']:3d}% {arrow} {bat['watts']:.1f}W"))
        used, total = d["disk"]
        rows.append(("DSK", used / total, f"{human_bytes(used)}/{human_bytes(total)}"))
        for i, (label, frac, text) in enumerate(rows):
            yy = y + 2 + i
            st = level(1 - frac, 0.75, 0.9) if label == "BAT" else level(frac)
            scr.put(dx, yy, label, S["accent"])
            scr.gauge(dx + 4, yy, gw, frac, st)
            scr.put(dx + 5 + gw, yy, clip(text, dw - gw - 5), S["base"])
        yy = y + 3 + len(rows)
        scr.put(dx, yy, "CPU", S["dim"])
        scr.spark(dx + 4, yy, self.sampler.cpu_hist, dw - 4, 100, S["accent"])
        scr.put(dx, yy + 1, "TMP", S["dim"])
        scr.spark(dx + 4, yy + 1, [max(0, t - 30) for t in self.sampler.temp_hist], dw - 4, 70, S["alt"])
        l1, l5, l15, procs = d["load"]
        scr.put(dx, yy + 3, clip(f"UP {fmt_hm(d['uptime'])}   LOAD {l1:.2f} {l5:.2f}   PROCS {procs}", dw), S["dim"])


def links_state():
    items = []
    wifi = None
    for line in run(["nmcli", "-t", "-f", "IN-USE,SIGNAL,SSID", "device", "wifi", "list", "--rescan", "no"]).splitlines():
        parts = _nm_split(line, 3)
        if len(parts) == 3 and parts[0] == "*":
            wifi = f"● {parts[2]} {parts[1]}%"
            break
    items.append(("NET", wifi or "offline", bool(wifi)))
    powered = "Powered: yes" in run(["bluetoothctl", "show"])
    names = list(_bt_devices("Connected").values()) if powered else []
    items.append(("BT", ("● " + ", ".join(names)) if names else ("on" if powered else "off"), bool(names)))
    vol, muted = _vol("@DEFAULT_AUDIO_SINK@")
    items.append(("VOL", f"{vol * 100:.0f}%" + (" muted" if muted else ""), not muted))
    bri = _bright()
    if bri is not None:
        items.append(("BRI", f"{bri * 100:.0f}%", True))
    return {"items": items}


def open_page(app, name):
    if name == "top":
        app.external(["htop"])
        app.switch(MenuPage(app))
    elif name == "music":
        spawn([HUD, "music"])
        app.quit()
    else:
        app.switch(PAGES[name](app))


# ── SYS ──────────────────────────────────────────────────────────────────────


class SysPage(Panel):
    name = "SYS"
    hints = [("esc", "back"), ("t", "htop")]

    def __init__(self, app):
        super().__init__(app)
        self.sampler = SHARED_SAMPLER

    def key(self, k):
        if k == "t":
            open_page(self.app, "top")
        else:
            super().key(k)

    def draw(self, scr):
        x, y, w, h = self.chrome(scr)
        d = self.sampler.tick()
        if not d:
            return
        gw = max(10, w // 3)

        # CPU total + per core
        scr.put(x, y, "CPU", S["accentb"])
        scr.gauge(x + 5, y, gw, d["cpu"] / 100)
        scr.put(x + 6 + gw, y, f"{d['cpu']:5.1f}%  {d['freq']:.2f}GHz  {d['cpu_temp']:.0f}°C", S["bold"])
        scr.put(x + 6 + gw + 28, y, clip(self.sampler.model, w - gw - 34), S["dim"])

        cores = d["cores"]
        cols = max(1, min(4, w // 22))
        cell = w // cols
        cg = cell - 12
        for i, c in enumerate(cores):
            cx = x + (i % cols) * cell
            cy = y + 1 + i // cols
            scr.put(cx, cy, f"{i:02}", S["dim"])
            scr.gauge(cx + 3, cy, cg, c / 100)
            scr.put(cx + 4 + cg, cy, f"{c:3.0f}%", S["base"])
        yy = y + 2 + (len(cores) + cols - 1) // cols
        scr.put(x, yy, "hist", S["dim"])
        scr.spark(x + 5, yy, self.sampler.cpu_hist, w - 5, 100, S["accent"])

        # memory
        yy += 2
        mem = d["mem"]
        frac = mem["used"] / mem["total"]
        scr.put(x, yy, "MEM", S["accentb"])
        scr.gauge(x + 5, yy, gw, frac)
        scr.put(x + 6 + gw, yy, f"{human_bytes(mem['used'])} / {human_bytes(mem['total'])}  ({frac * 100:.0f}%)", S["bold"])
        if mem["swap_total"]:
            sx = x + 6 + gw + 30
            scr.put(sx, yy, f"SWP {human_bytes(mem['swap_used'])}/{human_bytes(mem['swap_total'])}", S["dim"])
        yy += 1
        scr.put(x, yy, "hist", S["dim"])
        scr.spark(x + 5, yy, self.sampler.mem_hist, w - 5, 100, S["alt"])

        # temperatures + fans
        yy += 2
        scr.put(x, yy, "TEMP", S["accentb"])
        cx = x + 5
        for label, val in d["temps"]:
            txt = f"{label} {val:.0f}°"
            if cx + len(txt) + 2 > x + w:
                break
            scr.put(cx, yy, label, S["dim"])
            scr.put(cx + len(label) + 1, yy, f"{val:.0f}°", level(val / 100, 0.7, 0.85))
            cx += len(txt) + 3
        if d["fans"]:
            fan = f"FAN {d['fans'][0]}rpm"
            scr.put(x + w - len(fan), yy, fan, S["base"])
        yy += 1
        scr.put(x, yy, "hist", S["dim"])
        scr.spark(x + 5, yy, [max(0, t - 30) for t in self.sampler.temp_hist], w - 5, 70, S["warn"])

        # battery
        yy += 2
        bat = d["bat"]
        if bat:
            scr.put(x, yy, "BAT", S["accentb"])
            scr.gauge(x + 5, yy, gw, bat["capacity"] / 100, level(1 - bat["capacity"] / 100, 0.75, 0.9))
            info = f"{bat['capacity']}%  {bat['status'].upper()}  {bat['watts']:.1f}W"
            if bat["remaining"]:
                info += f"  {fmt_hm(bat['remaining'])} " + ("to full" if bat["status"] == "Charging" else "left")
            if bat["health"]:
                info += f"  health {bat['health']:.0f}%"
            scr.put(x + 6 + gw, yy, clip(info, w - gw - 6), S["bold"])
            yy += 1

        # disk + system
        used, total = d["disk"]
        scr.put(x, yy, "DSK", S["accentb"])
        scr.gauge(x + 5, yy, gw, used / total)
        scr.put(x + 6 + gw, yy, f"/  {human_bytes(used)} / {human_bytes(total)}", S["bold"])
        yy += 2
        l1, l5, l15, procs = d["load"]
        scr.put(x, yy, clip(f"UP {fmt_hm(d['uptime'])}   LOAD {l1:.2f} {l5:.2f} {l15:.2f}   PROCS {procs}", w), S["dim"])


# ── NET (wifi) ───────────────────────────────────────────────────────────────


def _nm_split(line, n):
    parts = re.split(r"(?<!\\):", line, maxsplit=n - 1)
    return [p.replace("\\:", ":") for p in parts]


def wifi_state(rescan=False):
    radio = run(["nmcli", "radio", "wifi"]).strip()
    nets = {}
    out = run(["nmcli", "-t", "-f", "IN-USE,SIGNAL,SECURITY,SSID", "device", "wifi", "list",
               "--rescan", "yes" if rescan else "no"], timeout=15 if rescan else 4)
    for line in out.splitlines():
        parts = _nm_split(line, 4)
        if len(parts) != 4 or not parts[3]:
            continue
        inuse, signal, sec, ssid = parts
        sig = int(signal or 0)
        prev = nets.get(ssid)
        if not prev or sig > prev["signal"] or inuse == "*":
            nets[ssid] = {"ssid": ssid, "signal": sig, "security": sec,
                          "active": inuse == "*" or (prev or {}).get("active", False)}
    saved = set()
    for line in run(["nmcli", "-t", "-f", "NAME,TYPE", "connection", "show"]).splitlines():
        name, _, typ = line.rpartition(":")
        if typ == "802-11-wireless":
            saved.add(name.replace("\\:", ":"))
    active = None
    for line in run(["nmcli", "-t", "-f", "NAME,TYPE", "connection", "show", "--active"]).splitlines():
        name, _, typ = line.rpartition(":")
        if typ == "802-11-wireless":
            active = name.replace("\\:", ":")
    ordered = sorted(nets.values(), key=lambda n: (not n["active"], -n["signal"]))
    return {"radio": radio == "enabled", "nets": ordered, "saved": saved, "active": active}


class NetPage(Panel, ListMixin):
    name = "NET"
    hints = [("↑↓", "select"), ("↵", "connect"), ("d", "disconnect"), ("r", "rescan"),
             ("w", "wifi on/off"), ("e", "nmtui"), ("esc", "back")]

    def __init__(self, app):
        super().__init__(app)
        self.poll = Poller(wifi_state, 5, {"radio": True, "nets": [], "saved": set(), "active": None})
        self.prompt = None  # ssid waiting for a password
        self.password = ""

    def nets(self):
        return self.poll.value["nets"]

    def connect(self, net, password=None):
        ssid = net["ssid"]
        st = self.poll.value
        if password is not None:
            cmd = ["nmcli", "device", "wifi", "connect", ssid, "password", password]
        elif ssid in st["saved"]:
            cmd = ["nmcli", "connection", "up", "id", ssid]
        else:
            cmd = ["nmcli", "device", "wifi", "connect", ssid]
        self.task.start(f"connecting {ssid}", lambda: run_ok(cmd, timeout=40), self.poll.poke)

    def key(self, k):
        if self.prompt:
            if k == "enter":
                net, pw = self.prompt, self.password
                self.prompt, self.password = None, ""
                self.connect(net, pw)
            elif k == "esc":
                self.prompt, self.password = None, ""
            elif k == "backspace":
                self.password = self.password[:-1]
            elif k == "space":
                self.password += " "
            elif len(k) == 1:
                self.password += k
            return
        nets = self.nets()
        if self.move(k, len(nets)):
            return
        if k in ("enter", "right", "l") and nets:
            net = nets[self.sel]
            sec = net["security"].strip()
            if net["active"]:
                self.task.set_status(f"already on {net['ssid']}")
            elif "802.1X" in sec:
                self.task.set_status("enterprise network: use [e] nmtui", False)
            elif sec and sec != "--" and net["ssid"] not in self.poll.value["saved"]:
                self.prompt = net
            else:
                self.connect(net)
        elif k == "d" and self.poll.value["active"]:
            name = self.poll.value["active"]
            self.task.start(f"disconnecting {name}",
                            lambda: run_ok(["nmcli", "connection", "down", "id", name]), self.poll.poke)
        elif k == "r":
            def rescan():
                self.poll.value = wifi_state(rescan=True)
                return True, f"{len(self.poll.value['nets'])} networks"
            self.task.start("scanning", rescan)
        elif k == "w":
            on = not self.poll.value["radio"]
            self.task.start("wifi " + ("on" if on else "off"),
                            lambda: run_ok(["nmcli", "radio", "wifi", "on" if on else "off"]), self.poll.poke)
        elif k == "e":
            self.app.external(["nmtui"], env={**os.environ, "NEWT_COLORS": NEWT_COLORS})
            self.poll.poke()
        else:
            super().key(k)

    def draw(self, scr):
        x, y, w, h = self.chrome(scr)
        st = self.poll.value
        scr.put(x, y, "WIFI", S["accentb"])
        scr.put(x + 5, y, " ON " if st["radio"] else " OFF ", S["tag"] if st["radio"] else S["tagalt"])
        scr.put(x + 11, y, clip(f"link: {st['active'] or '—'}", w - 12), S["bold"])

        nets = st["nets"]
        self.sel = min(self.sel, max(0, len(nets) - 1))
        rows = h - 4
        top = max(0, self.sel - rows + 1)
        for i, net in enumerate(nets[top:top + rows]):
            idx = top + i
            yy = y + 2 + i
            bars = "".join(c if net["signal"] >= t else "·" for c, t in zip("▂▄▆█", (1, 30, 55, 75)))
            sec = net["security"].strip() or "open"
            saved = "saved" if net["ssid"] in st["saved"] else ""
            mark = "●" if net["active"] else " "
            line = f" {mark} {clip(net['ssid'], w - 34):<{w - 34}} {bars} {net['signal']:3d}%  {clip(sec, 10):<10} {saved}"
            if idx == self.sel:
                scr.put(x, yy, clip(line, w).ljust(w), S["sel"])
            else:
                scr.put(x, yy, clip(line, w), S["ok"] if net["active"] else S["base"])
        if not nets:
            scr.put(x + 2, y + 2, "no networks (r to rescan)" if st["radio"] else "wifi is off (w)", S["dim"])

        if self.prompt:
            py = y + h - 1
            label = f"PASSWORD › {clip(self.prompt['ssid'], 24)} : "
            scr.put(x, py, " " * w, S["base"])
            scr.put(x, py, label, S["altb"])
            scr.put(x + len(label), py, "*" * len(self.password) + "▌", S["accent"])
            scr.put(x + w - 22, py, "[↵] ok  [esc] cancel", S["dim"])


# ── BT ───────────────────────────────────────────────────────────────────────


def _bt_devices(*filt):
    out = {}
    for line in run(["bluetoothctl", "devices", *filt]).splitlines():
        parts = line.split(" ", 2)
        if len(parts) == 3 and parts[0] == "Device":
            out[parts[1]] = parts[2]
    return out


def bt_state():
    show = run(["bluetoothctl", "show"])
    powered = "Powered: yes" in show
    allv = _bt_devices()
    paired = _bt_devices("Paired")
    connected = _bt_devices("Connected")
    devices = []
    for mac, name in allv.items():
        battery = None
        if mac in connected:
            m = re.search(r"Battery Percentage: \S+ \((\d+)\)", run(["bluetoothctl", "info", mac]))
            battery = int(m.group(1)) if m else None
        devices.append({"mac": mac, "name": name, "paired": mac in paired,
                        "connected": mac in connected, "battery": battery})
    devices.sort(key=lambda d: (not d["connected"], not d["paired"], d["name"].lower()))
    return {"powered": powered, "devices": devices}


class BtPage(Panel, ListMixin):
    name = "BT"
    hints = [("↑↓", "select"), ("↵", "connect/disconnect"), ("s", "scan"), ("p", "power"),
             ("b", "blueman"), ("esc", "back")]

    def __init__(self, app):
        super().__init__(app)
        self.poll = Poller(bt_state, 3, {"powered": False, "devices": []})

    def key(self, k):
        devs = self.poll.value["devices"]
        if self.move(k, len(devs)):
            return
        if k in ("enter", "right", "l") and devs:
            d = devs[self.sel]
            mac, name = d["mac"], d["name"]
            if d["connected"]:
                self.task.start(f"disconnecting {name}",
                                lambda: run_ok(["bluetoothctl", "disconnect", mac]), self.poll.poke)
            elif d["paired"]:
                self.task.start(f"connecting {name}",
                                lambda: run_ok(["bluetoothctl", "--timeout", "15", "connect", mac], 20),
                                self.poll.poke)
            else:
                def pair():
                    for cmd in (["pair", mac], ["trust", mac], ["connect", mac]):
                        ok, msg = run_ok(["bluetoothctl", "--timeout", "15", *cmd], 25)
                        if not ok:
                            return False, msg
                    return True, f"{name} paired"
                self.task.start(f"pairing {name}", pair, self.poll.poke)
        elif k == "p":
            on = not self.poll.value["powered"]
            self.task.start("bluetooth " + ("on" if on else "off"),
                            lambda: run_ok(["bluetoothctl", "power", "on" if on else "off"]), self.poll.poke)
        elif k == "s":
            def scan():
                run_ok(["bluetoothctl", "--timeout", "8", "scan", "on"], 12)
                return True, "scan done"
            self.task.start("scanning 8s", scan, self.poll.poke)
        elif k == "b":
            spawn(["blueman-manager"])
            self.app.quit()
        else:
            super().key(k)

    def draw(self, scr):
        x, y, w, h = self.chrome(scr)
        st = self.poll.value
        scr.put(x, y, "BLUETOOTH", S["accentb"])
        scr.put(x + 10, y, " ON " if st["powered"] else " OFF ", S["tag"] if st["powered"] else S["tagalt"])
        devs = st["devices"]
        self.sel = min(self.sel, max(0, len(devs) - 1))
        for i, d in enumerate(devs[: h - 3]):
            yy = y + 2 + i
            if d["connected"]:
                mark, state, stl = "●", "connected", S["ok"]
            elif d["paired"]:
                mark, state, stl = "○", "paired", S["base"]
            else:
                mark, state, stl = "·", "found", S["dim"]
            bat = f"bat {d['battery']}%" if d["battery"] is not None else ""
            line = f" {mark} {clip(d['name'], w - 40):<{w - 40}} {state:<10} {bat:<9} {d['mac']}"
            scr.put(x, yy, clip(line, w).ljust(w) if i == self.sel else clip(line, w),
                    S["sel"] if i == self.sel else stl)
        if not devs:
            scr.put(x + 2, y + 2, "no devices (s to scan)" if st["powered"] else "bluetooth is off (p)", S["dim"])


# ── CTRL (audio + light) ─────────────────────────────────────────────────────


def _vol(target):
    out = run(["wpctl", "get-volume", target])
    m = re.search(r"([\d.]+)", out)
    return (float(m.group(1)) if m else 0.0), "MUTED" in out


def _bright(dev=None):
    cmd = ["brightnessctl", "-m"] + (["-d", dev] if dev else [])
    parts = run(cmd).strip().split(",")
    try:
        return int(parts[2]) / int(parts[4])
    except (IndexError, ValueError, ZeroDivisionError):
        return None


def _sink_name():
    m = re.search(r'node\.description = "([^"]+)"', run(["wpctl", "inspect", "@DEFAULT_AUDIO_SINK@"]))
    return m.group(1) if m else ""


KBD = next(iter(os.path.basename(p) for p in glob.glob("/sys/class/leds/*kbd_backlight*")), None)


def ctrl_state():
    vol, vmute = _vol("@DEFAULT_AUDIO_SINK@")
    mic, mmute = _vol("@DEFAULT_AUDIO_SOURCE@")
    rows = [
        {"id": "vol", "label": "OUTPUT", "value": vol, "max": 1.5, "muted": vmute, "info": _sink_name()},
        {"id": "mic", "label": "MIC", "value": mic, "max": 1.0, "muted": mmute, "info": ""},
    ]
    b = _bright()
    if b is not None:
        rows.append({"id": "screen", "label": "SCREEN", "value": b, "max": 1.0, "muted": False, "info": ""})
    if KBD:
        k = _bright(KBD)
        if k is not None:
            rows.append({"id": "kbd", "label": "KEYBOARD", "value": k, "max": 1.0, "muted": False, "info": ""})
    return rows


class CtrlPage(Panel, ListMixin):
    name = "CTRL"
    hints = [("↑↓", "select"), ("←→", "adjust"), ("m", "mute"), ("o", "pavucontrol"), ("esc", "back")]

    ACTIONS = {
        "vol": ("wpctl set-volume -l 1.5 @DEFAULT_AUDIO_SINK@ 5%+", "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-",
                "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),
        "mic": ("wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SOURCE@ 5%+", "wpctl set-volume @DEFAULT_AUDIO_SOURCE@ 5%-",
                "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),
        "screen": ("brightnessctl set 5%+", "brightnessctl --min-value=1 set 5%-", None),
        "kbd": (f"brightnessctl -d '{KBD}' set +1", f"brightnessctl -d '{KBD}' set 1-", None),
    }

    def __init__(self, app):
        super().__init__(app)
        self.poll = Poller(ctrl_state, 1, [])

    def key(self, k):
        rows = self.poll.value
        if self.move(k, len(rows)):
            return
        if not rows:
            return super().key(k)
        row = rows[self.sel]
        up, down, mute = self.ACTIONS[row["id"]]
        if k in ("right", "l", "+", "="):
            run(up)
        elif k in ("left", "h", "-"):
            run(down)
        elif k in ("m", "space") and mute:
            run(mute)
        elif k == "o":
            spawn(["pavucontrol"])
            self.app.quit()
            return
        else:
            return super().key(k)
        self.poll.poke()

    def draw(self, scr):
        x, y, w, h = self.chrome(scr)
        rows = self.poll.value
        self.sel = min(self.sel, max(0, len(rows) - 1))
        gw = max(10, w - 40)
        for i, r in enumerate(rows):
            yy = y + 1 + i * 3
            sel = i == self.sel
            scr.put(x, yy, (" ▶ " if sel else "   ") + f"{r['label']:<9}", S["sel"] if sel else S["accent"])
            frac = r["value"] / r["max"]
            st = S["dim"] if r["muted"] else (S["accent"] if frac <= 1 / 1.5 + 1e-6 or r["id"] != "vol" else S["warn"])
            scr.gauge(x + 14, yy, gw, frac, st)
            pct = f"{r['value'] * 100:4.0f}%"
            scr.put(x + 15 + gw, yy, pct, S["bold"])
            if r["muted"]:
                scr.put(x + 21 + gw, yy, " MUTED ", S["tagalt"])
            if r["info"]:
                scr.put(x + 14, yy + 1, clip(r["info"], w - 16), S["dim"])


# ── CAL ──────────────────────────────────────────────────────────────────────

DIGITS = {
    "0": ["███", "█ █", "█ █", "█ █", "███"], "1": [" █ ", "██ ", " █ ", " █ ", "███"],
    "2": ["███", "  █", "███", "█  ", "███"], "3": ["███", "  █", "███", "  █", "███"],
    "4": ["█ █", "█ █", "███", "  █", "  █"], "5": ["███", "█  ", "███", "  █", "███"],
    "6": ["███", "█  ", "███", "█ █", "███"], "7": ["███", "  █", "  █", "  █", "  █"],
    "8": ["███", "█ █", "███", "█ █", "███"], "9": ["███", "█ █", "███", "  █", "███"],
    ":": [" ", "▪", " ", "▪", " "],
}


def big_text(scr, x, y, text, st):
    cx = x
    for ch in text:
        glyph = DIGITS.get(ch)
        if not glyph:
            continue
        for row, line in enumerate(glyph):
            scr.put(cx, y + row, line, st)
        cx += len(glyph[0]) + 1
    return cx - x


class CalPage(Panel):
    name = "CAL"
    hints = [("←→", "month"), ("↑↓", "year"), ("t", "today"), ("esc", "back")]

    def __init__(self, app):
        super().__init__(app)
        today = datetime.date.today()
        self.year, self.month = today.year, today.month

    def shift(self, months):
        idx = self.year * 12 + self.month - 1 + months
        self.year, self.month = divmod(idx, 12)
        self.month += 1

    def key(self, k):
        if k in ("right", "l", "n"):
            self.shift(1)
        elif k in ("left", "h", "p"):
            self.shift(-1)
        elif k in ("down", "j"):
            self.shift(12)
        elif k in ("up", "k"):
            self.shift(-12)
        elif k == "t":
            today = datetime.date.today()
            self.year, self.month = today.year, today.month
        else:
            super().key(k)

    def month_grid(self, scr, x, y, year, month):
        today = datetime.date.today()
        title = f"{calendar.month_name[month].upper()} {year}"
        scr.put(x, y, title, S["accentb"])
        scr.put(x, y + 1, "WK " + " ".join(d[:2].upper() for d in calendar.day_abbr), S["dim"])
        for r, week in enumerate(calendar.Calendar().monthdatescalendar(year, month)):
            yy = y + 2 + r
            scr.put(x, yy, f"{week[0].isocalendar()[1]:02} ", S["line"])
            for c, day in enumerate(week):
                cx = x + 3 + c * 3
                if day.month != month:
                    scr.put(cx, yy, f"{day.day:2}", S["line"])
                elif day == today:
                    scr.put(cx, yy, f"{day.day:2}", S["sel"])
                elif c >= 5:
                    scr.put(cx, yy, f"{day.day:2}", S["alt"])
                else:
                    scr.put(cx, yy, f"{day.day:2}", S["base"])

    def draw(self, scr):
        x, y, w, h = self.chrome(scr)
        now = datetime.datetime.now()
        clock = now.strftime("%H:%M:%S")
        cw = big_text(scr, x + 1, y, clock, S["accent"])
        info_x = x + cw + 4
        scr.put(info_x, y + 1, now.strftime("%A").upper(), S["altb"])
        scr.put(info_x, y + 2, now.strftime("%d %B %Y").upper(), S["bold"])
        iso = now.isocalendar()
        scr.put(info_x, y + 3, f"WEEK {iso[1]:02} · DAY {now.timetuple().tm_yday:03}", S["dim"])

        months_fit = max(1, min(3, w // 26))
        start = -1 if months_fit == 3 else 0
        for i in range(months_fit):
            idx = self.year * 12 + self.month - 1 + start + i
            yr, mo = divmod(idx, 12)
            self.month_grid(scr, x + 1 + i * 26, y + 7, yr, mo + 1)


# ── POWER ────────────────────────────────────────────────────────────────────


class PowerPage(Panel, ListMixin):
    name = "POWER"
    hints = [("↑↓", "select"), ("↵", "run"), ("esc", "back")]

    ITEMS = [
        ("LOCK", "hyprlock", False),
        ("SUSPEND", "systemctl suspend", False),
        ("LOGOUT", "hyprctl dispatch 'hl.dsp.exit()'", True),
        ("REBOOT", "systemctl reboot", True),
        ("SHUTDOWN", "systemctl poweroff", True),
    ]

    def __init__(self, app):
        super().__init__(app)
        self.armed = None
        self.armed_at = 0.0

    def key(self, k):
        if self.move(k, len(self.ITEMS)):
            self.armed = None
            return
        if k in ("enter", "right", "l"):
            label, cmd, confirm = self.ITEMS[self.sel]
            if confirm and (self.armed != self.sel or time.monotonic() - self.armed_at > 4):
                self.armed, self.armed_at = self.sel, time.monotonic()
                return
            spawn(cmd)
            self.app.quit()
        else:
            super().key(k)

    def draw(self, scr):
        x, y, w, h = self.chrome(scr)
        if self.armed is not None and time.monotonic() - self.armed_at > 4:
            self.armed = None
        for i, (label, cmd, confirm) in enumerate(self.ITEMS):
            yy = y + 1 + i * 2
            sel = i == self.sel
            danger = confirm and self.armed == i
            st = S["tagalt"] if danger else (S["sel"] if sel else S["accent"])
            scr.put(x, yy, (" ▶ " if sel else "   ") + f"{label:<10}", st)
            scr.put(x + 15, yy, cmd, S["dim"])
            if danger:
                scr.put(x + 15 + len(cmd) + 2, yy, "press ↵ again to confirm", S["altb"])


PAGES = {"sys": SysPage, "net": NetPage, "bt": BtPage, "ctrl": CtrlPage, "cal": CalPage, "power": PowerPage}
SHARED_SAMPLER = sysinfo.Sampler()


def main():
    first = sys.argv[1] if len(sys.argv) > 1 else ""
    app = App(fps=10)
    app.menu_sel = 0

    class Start(Page):
        """Opens the requested page once the terminal is ready."""

        def enter(self):
            names = [item[2] for item in MenuPage.ITEMS]
            if first in names:
                app.menu_sel = names.index(first)
            app.switch(MenuPage(app))
            if first in names:
                open_page(app, first)

    app.run(Start)


if __name__ == "__main__":
    main()
