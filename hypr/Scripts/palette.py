#!/usr/bin/env python3
"""Generate ../palette.css from the pywal colors with readable contrast (run by wallpaper.sh)."""

import colorsys
import json
import os
import sys

HERE = os.path.dirname(os.path.realpath(__file__))
OUT = os.path.join(os.path.dirname(HERE), "palette.css")
SRC = os.path.expanduser("~/.cache/wal/colors.json")
ROFI = os.path.join(os.environ.get("XDG_CONFIG_HOME", os.path.expanduser("~/.config")), "rofi", "colors.rasi")

# state colors keep their meaning on any wallpaper
OK, WARN, CRIT = "#8fc45a", "#e8913a", "#e5533d"


# color helpers

def rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))


def hexc(c):
    return "#%02x%02x%02x" % tuple(round(min(1, max(0, v)) * 255) for v in c)


def mix(a, b, t):
    """a -> b by t (0..1)."""
    return hexc(tuple(x + (y - x) * t for x, y in zip(rgb(a), rgb(b))))


def luminance(c):
    def lin(v):
        return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4
    r, g, b = (lin(v) for v in rgb(c))
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(a, b):
    la, lb = luminance(a), luminance(b)
    hi, lo = max(la, lb), min(la, lb)
    return (hi + 0.05) / (lo + 0.05)


def readable(c, bg, ratio):
    """Push c away from bg (towards white or black) until the contrast is enough."""
    target = "#000000" if luminance(bg) > 0.4 else "#ffffff"
    for step in range(21):
        out = mix(c, target, step / 20)
        if contrast(out, bg) >= ratio:
            return out
    return target


def saturation(c):
    return colorsys.rgb_to_hls(*rgb(c))[2]


# mapping

def build(wal):
    special, colors = wal["special"], wal["colors"]
    bg, fg = special["background"], special["foreground"]

    # case: light tone (waybar)
    case = fg if luminance(fg) > 0.45 else readable(fg, "#000000", 12)
    ink = readable(mix(bg, "#000000", 0.35), case, 10)
    case_dark = mix(case, ink, 0.22)
    ink_dim = readable(mix(ink, case, 0.4), case, 4.5)

    # screen: dark tone (HUD panels)
    screen = bg
    while luminance(screen) > 0.03:
        screen = mix(screen, "#000000", 0.15)
    text = readable(fg, screen, 9)
    text_dim = readable(mix(text, screen, 0.45), screen, 4.5)
    rule = mix(screen, text, 0.22)
    surface = mix(screen, text, 0.08)

    # accent = color4 like hyprlock, alt = most colorful other tone
    accent = readable(colors["color4"], screen, 5)
    others = [colors[f"color{i}"] for i in (1, 2, 3, 5, 6)]
    alt_src = max(others, key=lambda c: (saturation(c), luminance(c)))
    alt = readable(alt_src, screen, 4.5)
    # the clock is accent on ink
    accent = readable(readable(accent, ink, 5), surface, 4.5)

    return {
        "case": case, "case_dark": case_dark, "ink": ink, "ink_dim": ink_dim,
        "screen": screen, "surface": surface, "text": text, "text_dim": text_dim, "rule": rule,
        "accent": accent, "alt": alt,
        "ok": readable(OK, screen, 4.5), "warn": readable(WARN, screen, 4.5), "crit": readable(CRIT, screen, 4.5),
        "ok_ink": readable(OK, case, 4.5), "warn_ink": readable(WARN, case, 4.5), "crit_ink": readable(CRIT, case, 4.5),
    }


TEMPLATE = """/* generated from {wallpaper} by Scripts/palette.py, used by waybar and the HUD */

/* case (waybar) */
@define-color case      {case};
@define-color case_dark {case_dark};
@define-color ink       {ink};
@define-color ink_dim   {ink_dim};

/* screen (HUD panels) */
@define-color screen    {screen};
@define-color text      {text};
@define-color text_dim  {text_dim};
@define-color rule      {rule};
@define-color accent    {accent};
@define-color alt       {alt};

/* states on the screen */
@define-color ok        {ok};
@define-color warn      {warn};
@define-color crit      {crit};

/* states on the case */
@define-color ok_ink    {ok_ink};
@define-color warn_ink  {warn_ink};
@define-color crit_ink  {crit_ink};
"""


ROFI_TEMPLATE = """/* generated from {wallpaper} by hypr/Scripts/palette.py, imported by the rofi themes */
* {{
    pal-bg:      {screen};
    pal-surface: {surface};
    pal-fg:      {text};
    pal-dim:     {text_dim};
    pal-accent:  {accent};
}}
"""


def write(path, text):
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        f.write(text)
    os.replace(tmp, path)


def main():
    src = sys.argv[1] if len(sys.argv) > 1 else SRC
    with open(src) as f:
        wal = json.load(f)
    pal = build(wal)
    wallpaper = os.path.basename(wal.get("wallpaper", "?"))
    write(OUT, TEMPLATE.format(wallpaper=wallpaper, **pal))
    if os.path.isdir(os.path.dirname(ROFI)):
        write(ROFI, ROFI_TEMPLATE.format(wallpaper=wallpaper, **pal))
    for name in ("case", "ink", "screen", "text", "accent", "alt"):
        print(f"{name:7} {pal[name]}")


if __name__ == "__main__":
    main()
