"""System probes read straight from /proc and /sys (no external tools)."""

import glob
import os
import socket
import time


def _read(path, default=""):
    try:
        with open(path) as f:
            return f.read().strip()
    except OSError:
        return default


def _num(path, default=0):
    try:
        return int(_read(path))
    except ValueError:
        return default


class CPU:
    """Per-core usage from /proc/stat deltas."""

    def __init__(self):
        self._prev = self._snapshot()

    @staticmethod
    def _snapshot():
        snap = {}
        for line in _read("/proc/stat").splitlines():
            if not line.startswith("cpu"):
                break
            name, *vals = line.split()
            vals = list(map(int, vals))
            idle = vals[3] + (vals[4] if len(vals) > 4 else 0)
            snap[name] = (idle, sum(vals))
        return snap

    def sample(self):
        """-> (total %, [core %…])"""
        cur = self._snapshot()
        usage = {}
        for name, (idle, total) in cur.items():
            p_idle, p_total = self._prev.get(name, (idle, total))
            dt = total - p_total
            usage[name] = 0.0 if dt <= 0 else 100.0 * (1 - (idle - p_idle) / dt)
        self._prev = cur
        cores = [usage[k] for k in sorted((k for k in usage if k != "cpu"), key=lambda k: int(k[3:]))]
        return usage.get("cpu", 0.0), cores


def cpu_model():
    for line in _read("/proc/cpuinfo").splitlines():
        if line.startswith("model name"):
            return line.split(":", 1)[1].strip()
    return "cpu"


def cpu_freq_ghz():
    freqs = [_num(p) for p in glob.glob("/sys/devices/system/cpu/cpu[0-9]*/cpufreq/scaling_cur_freq")]
    freqs = [f for f in freqs if f > 0]
    return (sum(freqs) / len(freqs) / 1e6) if freqs else 0.0


def memory():
    info = {}
    for line in _read("/proc/meminfo").splitlines():
        key, _, rest = line.partition(":")
        try:
            info[key] = int(rest.split()[0]) * 1024
        except (IndexError, ValueError):
            pass
    total = info.get("MemTotal", 1)
    avail = info.get("MemAvailable", 0)
    swap_total = info.get("SwapTotal", 0)
    swap_used = swap_total - info.get("SwapFree", 0)
    return {"used": total - avail, "total": total, "swap_used": swap_used, "swap_total": swap_total}


_CHIP_NAMES = {"coretemp": "CPU", "k10temp": "CPU", "nvme": "NVME", "acpitz": "ACPI",
               "thinkpad": "EC", "amdgpu": "GPU", "iwlwifi_1": "WIFI"}


def temperatures():
    """-> list of (label, °C), CPU first."""
    out = []
    for hw in sorted(glob.glob("/sys/class/hwmon/hwmon*")):
        chip = _read(f"{hw}/name")
        short = _CHIP_NAMES.get(chip, chip.split("_")[0].upper()[:6])
        for inp in sorted(glob.glob(f"{hw}/temp*_input")):
            val = _num(inp) / 1000
            if not 0 < val < 150:
                continue
            label = _read(inp.replace("_input", "_label"))
            if chip == "coretemp":
                if not label.startswith("Package"):
                    continue
                label = "CPU"
            elif chip == "nvme":
                if label not in ("Composite", ""):
                    continue
                label = "NVME"
            elif chip == "thinkpad":
                if label not in ("CPU", "GPU"):
                    continue
                label = f"EC.{label}"
            else:
                label = short
            out.append((label, val))
    out.sort(key=lambda t: (t[0] != "CPU", t[0]))
    # dedupe labels (keep first)
    seen, uniq = set(), []
    for label, val in out:
        if label not in seen:
            seen.add(label)
            uniq.append((label, val))
    return uniq


def cpu_temp():
    for label, val in temperatures():
        if label == "CPU":
            return val
    return 0.0


def fans():
    out = []
    for hw in sorted(glob.glob("/sys/class/hwmon/hwmon*")):
        for inp in sorted(glob.glob(f"{hw}/fan*_input")):
            rpm = _num(inp, -1)
            if rpm >= 0:
                out.append(rpm)
    return out


def battery():
    bats = sorted(glob.glob("/sys/class/power_supply/BAT*"))
    if not bats:
        return None
    b = bats[0]
    cap = _num(f"{b}/capacity")
    status = _read(f"{b}/status", "Unknown")
    power = _num(f"{b}/power_now")  # µW
    energy = _num(f"{b}/energy_now")  # µWh
    full = _num(f"{b}/energy_full")
    design = _num(f"{b}/energy_full_design")
    if not power and _num(f"{b}/current_now"):
        power = _num(f"{b}/current_now") * _num(f"{b}/voltage_now") / 1e6
        energy = _num(f"{b}/charge_now") * _num(f"{b}/voltage_now") / 1e6
        full = _num(f"{b}/charge_full") * _num(f"{b}/voltage_now") / 1e6
    remaining = None
    if power > 0:
        if status == "Discharging":
            remaining = energy / power * 3600
        elif status == "Charging" and full:
            remaining = (full - energy) / power * 3600
    return {
        "capacity": cap,
        "status": status,
        "watts": power / 1e6,
        "remaining": remaining,
        "health": (full / design * 100) if design else None,
    }


def disk(path="/"):
    st = os.statvfs(path)
    total = st.f_blocks * st.f_frsize
    free = st.f_bavail * st.f_frsize
    return total - free, total


def load():
    parts = _read("/proc/loadavg").split()
    running, _, total = parts[3].partition("/")
    return float(parts[0]), float(parts[1]), float(parts[2]), int(total)


def uptime():
    return float(_read("/proc/uptime", "0").split()[0])


def host():
    return socket.gethostname(), os.uname().release


class Sampler:
    """Everything the SYS page needs, refreshed together, with history."""

    def __init__(self, history=240):
        self.cpu = CPU()
        self.history = history
        self.cpu_hist = []
        self.mem_hist = []
        self.temp_hist = []
        self.data = {}
        self._last = 0.0
        self.model = cpu_model()

    def tick(self, every=0.5):
        now = time.monotonic()
        if now - self._last < every:
            return self.data
        self._last = now
        total, cores = self.cpu.sample()
        mem = memory()
        temps = temperatures()
        ctemp = next((v for k, v in temps if k == "CPU"), 0.0)
        self.cpu_hist = (self.cpu_hist + [total])[-self.history:]
        self.mem_hist = (self.mem_hist + [100 * mem["used"] / mem["total"]])[-self.history:]
        self.temp_hist = (self.temp_hist + [ctemp])[-self.history:]
        self.data = {
            "cpu": total,
            "cores": cores,
            "freq": cpu_freq_ghz(),
            "mem": mem,
            "temps": temps,
            "cpu_temp": ctemp,
            "fans": fans(),
            "bat": battery(),
            "disk": disk("/"),
            "load": load(),
            "uptime": uptime(),
        }
        return self.data
