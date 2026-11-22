#!/usr/bin/env python3
"""Write the iTerm2 Dynamic Profile that matches the kitty configuration.

Usage: tests/generate-iterm-profile.py

Reads dot_config/kitty/current-theme.conf and writes
private_Library/private_Application Support/iTerm2/DynamicProfiles/kitty.json. Every colour is
the kitty byte divided by 255, in the sRGB colour space, so converting back
with round(component * 255) gives the byte again. tests/iterm-palette.py checks
that.
"""
import json
import pathlib
import re

root = pathlib.Path(__file__).resolve().parent.parent
theme = root / "dot_config/kitty/current-theme.conf"
out = root / "private_Library/private_Application Support/iTerm2/DynamicProfiles/kitty.json"

# kitty theme key -> iTerm2 profile key
KEYS = {
    "foreground": "Foreground Color",
    "background": "Background Color",
    "selection_foreground": "Selected Text Color",
    "selection_background": "Selection Color",
    "cursor": "Cursor Color",
    "cursor_text_color": "Cursor Text Color",
}
KEYS.update({"color%d" % n: "Ansi %d Color" % n for n in range(16)})


def parse_theme(path):
    colours = {}
    for line in path.read_text().splitlines():
        m = re.match(r"^\s*(\w+)\s+#([0-9a-fA-F]{6})\s*$", line)
        if m:
            colours[m.group(1)] = m.group(2).lower()
    return colours


def component(byte):
    return byte / 255


def colour(hexstr):
    r, g, b = (int(hexstr[i:i + 2], 16) for i in (0, 2, 4))
    return {
        "Red Component": component(r),
        "Green Component": component(g),
        "Blue Component": component(b),
        "Alpha Component": 1,
        "Color Space": "sRGB",
    }


theme_colours = parse_theme(theme)
profile = {
    "Name": "kitty",
    "Guid": "5B2F7C1E-6D3A-4C52-9E0B-7A14D8C3F6A9",
    # Everything not set here comes from the Default profile.
    "Dynamic Profile Parent Name": "Default",
    "Normal Font": "EnvyCodeRNF 10",
    "Use Non-ASCII Font": False,
    "Silence Bell": True,
    "Cursor Type": 2,
    "Scrollback Lines": 2000,
    "Unlimited Scrollback": False,
    "Transparency": 0,
    # Leave the palette exactly as written: no brightening of bold text, no
    # contrast adjustment, no cursor colour chosen from the text beneath it.
    "Use Bright Bold": False,
    "Minimum Contrast": 0,
    "Smart Cursor Color": False,
    "Cursor Boost": 0,
}
for kitty_key, iterm_key in KEYS.items():
    profile[iterm_key] = colour(theme_colours[kitty_key])

out.parent.mkdir(parents=True, exist_ok=True)
out.write_text(json.dumps({"Profiles": [profile]}, indent=2) + "\n")
print("wrote", out)
