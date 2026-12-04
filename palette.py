#!/usr/bin/env python3
"""Holds the configs that can't read palette.json to it, and recolors them for another theme.

    python3 palette.py --check
    python3 palette.py --recolor THEME FILE [PALETTE_JSON]

WezTerm's and the bar's Lua, herdr's TOML and the status line's shell write their colors out. Every color
there must be one of Lilac Moon's (moon in palette.json), and the status line's RGB triples
must match the hex beside them. The Python that paints with the palette reads the file itself.

--recolor prints FILE with each Lilac Moon color swapped for the color of the same name in
THEME (another palette in palette.json, such as arcus), RGB triples included: home.nix links
that in place of the file for an account whose local config names the theme. herdr has no
built-in Moon, so its Rosé Pine base gives way to its "terminal" theme, which follows
WezTerm's (recolored) colors.
"""

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
HEX = re.compile(r"#[0-9a-fA-F]{6}\b")
FILES = [
    "home/.config/wezterm/wezterm.lua",
    "home/.config/herdr/config.toml",
    "home/.claude/statusline.sh",
    "home/.config/sketchybar/lilac.lua",
]
RGB = re.compile(r"rgb (\d+) (\d+) (\d+)\)(\s*#\s*)(#[0-9a-fA-F]{6})")
HERDR_BASE = re.compile(r'^name = "rose-pine"$', re.M)


def load(path: Path = ROOT / "palette.json") -> dict:
    return json.loads(path.read_text())


def check() -> list[str]:
    palettes = load()
    moon = palettes["moon"]
    names = {hex_.lower(): name for name, hex_ in moon.items()}
    errors = []
    if len(names) != len(moon):
        errors.append("palette.json: two of moon's names share a color, so a recolor can't tell them apart")
    for theme in ("arcus",):
        if set(palettes[theme]) != set(moon):
            errors.append(f"palette.json: {theme} must name exactly moon's colors")
    for rel in FILES:
        for n, line in enumerate((ROOT / rel).read_text().splitlines(), 1):
            for hex_ in HEX.findall(line):
                if hex_.lower() not in names:
                    errors.append(f"{rel}:{n}: {hex_} is not a Lilac Moon color (palette.json)")
            if m := RGB.search(line):
                r, g, b, _, hex_ = m.groups()
                if "#%02x%02x%02x" % (int(r), int(g), int(b)) != hex_.lower():
                    errors.append(f"{rel}:{n}: rgb {r} {g} {b} is not {hex_}")
    return errors


def recolor(text: str, theme: str, palettes: dict) -> str:
    moon, other = palettes["moon"], palettes[theme]
    swap = {hex_.lower(): other[name] for name, hex_ in moon.items()}

    def swapped(m: re.Match) -> str:
        if m.group("hex"):
            return swap[m.group("hex").lower()]
        new = swap[m.group(5).lower()]
        r, g, b = (int(new[i : i + 2], 16) for i in (1, 3, 5))
        return f"rgb {r} {g} {b}){m.group(4)}{new}"

    text = re.compile(f"{RGB.pattern}|(?P<hex>{HEX.pattern})").sub(swapped, text)
    return HERDR_BASE.sub('name = "terminal"', text)


if __name__ == "__main__":
    args = sys.argv[1:]
    if args[:1] == ["--recolor"] and len(args) in (3, 4):
        palettes = load(Path(args[3])) if len(args) == 4 else load()
        sys.stdout.write(recolor(Path(args[2]).read_text(), args[1], palettes))
        sys.exit(0)
    if args != ["--check"]:
        sys.exit(__doc__)
    problems = check()
    print("\n".join(problems) or "palette: every color is Lilac Moon's")
    sys.exit(1 if problems else 0)
