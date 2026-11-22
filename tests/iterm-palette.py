#!/usr/bin/env python3
"""Check that the iTerm2 profile carries the kitty palette byte for byte.

Usage: python3 -I tests/iterm-palette.py [THEME] [PROFILE]

Parses the kitty theme and the Dynamic Profile independently of the generator,
converts every profile component back to a byte, and fails on any difference.
It also fails when the theme sets a colour that is neither mapped nor on the
list of colours iTerm2 has no setting for, so a new colour cannot be dropped
without saying so.
"""
import json
import pathlib
import re
import sys

root = pathlib.Path(__file__).resolve().parent.parent
theme_path = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else root / "dot_config/kitty/current-theme.conf"
profile_path = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else root / "private_Library/private_Application Support/iTerm2/DynamicProfiles/kitty.json"

MAPPED = {
    "foreground": "Foreground Color",
    "background": "Background Color",
    "selection_foreground": "Selected Text Color",
    "selection_background": "Selection Color",
    "cursor": "Cursor Color",
    "cursor_text_color": "Cursor Text Color",
}
MAPPED.update({"color%d" % n: "Ansi %d Color" % n for n in range(16)})
# kitty window borders and tab bar: iTerm2 profiles have no setting for them.
NO_EQUIVALENT = {
    "active_border_color", "inactive_border_color",
    "active_tab_background", "active_tab_foreground",
    "inactive_tab_background", "inactive_tab_foreground",
}

failures = 0


def check(ok, name, detail=""):
    global failures
    print(("PASS: " if ok else "FAIL: ") + name)
    if not ok:
        failures += 1
        if detail:
            print("      " + detail)


theme = {}
for line in theme_path.read_text().splitlines():
    m = re.match(r"^\s*(\w+)\s+#([0-9a-fA-F]{6})\s*$", line)
    if m:
        theme[m.group(1)] = bytes.fromhex(m.group(2))

profile = json.loads(profile_path.read_text())["Profiles"][0]

unknown = sorted(set(theme) - set(MAPPED) - NO_EQUIVALENT)
check(not unknown, "every colour the theme sets is mapped or listed as having no equivalent", str(unknown))
check(len(theme) >= 22, "the theme was read (%d colours)" % len(theme))

for kitty_key, iterm_key in MAPPED.items():
    want = theme.get(kitty_key)
    got = profile.get(iterm_key)
    if want is None or got is None:
        check(False, "%s is carried as %s" % (kitty_key, iterm_key), "missing: theme=%r profile=%r" % (want, got))
        continue
    comps = [got["Red Component"], got["Green Component"], got["Blue Component"]]
    back = bytes(round(c * 255) for c in comps)
    exact = all(c == b / 255 for c, b in zip(comps, want))
    check(back == want and exact and got.get("Color Space") == "sRGB" and got.get("Alpha Component") == 1,
          "%s is carried as %s to the byte" % (kitty_key, iterm_key),
          "theme #%s, profile gives #%s in %s" % (want.hex(), back.hex(), got.get("Color Space")))

extra = sorted(k for k, v in profile.items() if isinstance(v, dict) and "Red Component" in v and k not in MAPPED.values())
check(not extra, "the profile sets no colour the theme does not", str(extra))
check(profile.get("Use Bright Bold") is False and profile.get("Minimum Contrast") == 0
      and profile.get("Smart Cursor Color") is False,
      "the profile turns off bright bold, minimum contrast and smart cursor colour")

if failures:
    print("%d case(s) failed" % failures, file=sys.stderr)
    sys.exit(1)
print("all cases passed")
