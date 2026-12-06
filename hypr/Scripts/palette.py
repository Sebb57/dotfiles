#!/usr/bin/env python3
"""Generate ../palette.css from the wallpaper colors (pywal), like hyprlock's accent.

Called by wallpaper.sh after `wal -i`. Keeps the "old computer" layout:
a light case (waybar) with dark ink, a dark screen (HUD panels) with light
text, and forces every pair to stay readable (WCAG contrast) whatever the
wallpaper is.

usage: palette.py [colors.json]     (default ~/.cache/wal/colors.json)
"""

import colorsys
import json
import os
import sys

HERE = os.path.dirname(os.path.realpath(__file__))
OUT = os.path.join(os.path.dirname(HERE), "palette.css")
SRC = os.path.expanduser("~/.cache/wal/colors.json")

# state colors keep their meaning (green / orange / red) on any wallpaper
OK, WARN, CRIT = "#8fc45a", "#e8913a", "#e5533d"


# ── color helpers ────────────────────────────────────────────────────────────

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


# ── mapping ──────────────────────────────────────────────────────────────────

def build(wal):
    special, colors = wal["special"], wal["colors"]
    bg, fg = special["background"], special["foreground"]

    # the case: the light wallpaper tone, made clearly light
    case = fg if luminance(fg) > 0.45 else readable(fg, "#000000", 12)
    ink = readable(mix(bg, "#000000", 0.35), case, 10)
    case_dark = mix(case, ink, 0.22)
    ink_dim = readable(mix(ink, case, 0.4), case, 4.5)

    # the screen: the dark wallpaper tone
    screen = bg
    while luminance(screen) > 0.03:
        screen = mix(screen, "#000000", 0.15)
    text = readable(fg, screen, 9)
    text_dim = readable(mix(text, screen, 0.45), screen, 4.5)
    rule = mix(screen, text, 0.22)

    # accent = color4, like hyprlock; alt = the most colorful other tone
    accent = readable(colors["color4"], screen, 5)
    others = [colors[f"color{i}"] for i in (1, 2, 3, 5, 6)]
    alt_src = max(others, key=lambda c: (saturation(c), luminance(c)))
    alt = readable(alt_src, screen, 4.5)
    # the clock is accent on ink: keep it readable there too
    accent = readable(accent, ink, 5)

    return {
        "case": case, "case_dark": case_dark, "ink": ink, "ink_dim": ink_dim,
        "screen": screen, "text": text, "text_dim": text_dim, "rule": rule,
        "accent": accent, "alt": alt,
        "ok": readable(OK, screen, 4.5), "warn": readable(WARN, screen, 4.5), "crit": readable(CRIT, screen, 4.5),
        "ok_ink": readable(OK, case, 4.5), "warn_ink": readable(WARN, case, 4.5), "crit_ink": readable(CRIT, case, 4.5),
    }


TEMPLATE = """/* Desktop palette — single source of truth.
 *
 * GENERATED from the wallpaper ({wallpaper})
 * by Scripts/palette.py, run by wallpaper.sh: edit the mapping there.
 *
 * Read by: waybar (style.css @import), the HUD panels (hud/lib.py),
 * the HUD kitty windows (hud/hud) and the HUD window borders (conf/hud.lua).
 *
 * Theme: old computer — light case (waybar), dark screen (HUD panels).
 */

/* case: the light plastic (waybar) */
@define-color case      {case};
@define-color case_dark {case_dark};
@define-color ink       {ink};
@define-color ink_dim   {ink_dim};

/* screen: the dark CRT (HUD panels) */
@define-color screen    {screen};
@define-color text      {text};
@define-color text_dim  {text_dim};
@define-color rule      {rule};
@define-color accent    {accent};
@define-color alt       {alt};

/* states on the screen (dark background) */
@define-color ok        {ok};
@define-color warn      {warn};
@define-color crit      {crit};

/* the same states, readable on the case */
@define-color ok_ink    {ok_ink};
@define-color warn_ink  {warn_ink};
@define-color crit_ink  {crit_ink};
"""


def main():
    src = sys.argv[1] if len(sys.argv) > 1 else SRC
    with open(src) as f:
        wal = json.load(f)
    pal = build(wal)
    wallpaper = os.path.basename(wal.get("wallpaper", "?"))
    tmp = OUT + ".tmp"
    with open(tmp, "w") as f:
        f.write(TEMPLATE.format(wallpaper=wallpaper, **pal))
    os.replace(tmp, OUT)
    for name in ("case", "ink", "screen", "text", "accent", "alt"):
        print(f"{name:7} {pal[name]}")


if __name__ == "__main__":
    main()
