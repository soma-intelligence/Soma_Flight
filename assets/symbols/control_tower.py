"""The control tower symbol of the map's Airports button (SF Symbols has none), as a custom SF Symbol template.

    python3 assets/symbols/control_tower.py

Writes FlightKit Resources/Symbols.xcassets/control.tower.symbolset. The strokes match a semibold SF Symbol.
"""
import json, math, pathlib

OUT = pathlib.Path(__file__).resolve().parents[2] / \
    "Packages/FlightKit/Sources/FlightKit/Resources/Symbols.xcassets/control.tower.symbolset"


def rounded(points, r, dx, dy):
    """A closed polygon with its corners rounded by up to r, moved to (dx, dy)."""
    out, n = [], len(points)
    for i, (x, y) in enumerate(points):
        ends = []
        for px, py in (points[i - 1], points[(i + 1) % n]):
            d = math.hypot(px - x, py - y)
            k = min(r, d / 2) / d
            ends.append((x + (px - x) * k + dx, y + (py - y) * k + dy))
        (ax, ay), (bx, by) = ends
        out.append(f"{'L' if i else 'M'}{ax:.2f} {ay:.2f}Q{x + dx:.2f} {y + dy:.2f} {bx:.2f} {by:.2f}")
    return "".join(out) + "Z"


def box(x, y, w, h):
    return [(x, y), (x + w, y), (x + w, y + h), (x, y + h)]


# In units of the 100 pt template, x from the symbol's centre and y from the baseline. Clockwise is filled,
# counterclockwise is cut out.
SHAPES = [
    (box(-4, -99, 8, 20), 4),                                            # mast
    ([(-43, -85), (43, -85), (30, -46), (-30, -46)], 8),                 # cab
    ([(-31, -76), (-24.5, -55), (-4.5, -55), (-4.5, -76)], 2),           # its two windows
    ([(4.5, -76), (4.5, -55), (24.5, -55), (31, -76)], 2),
    ([(-22, -48), (22, -48), (13, -34), (-13, -34)], 3),                 # the flare under the cab
    ([(-12, -40), (12, -40), (17, 18), (-17, 18)], 2),                   # shaft
    (box(-30, 12, 60, 9), 4.5),                                          # ground
]


def template():
    centre, base = 1684, 1126
    path = "".join(rounded(p, r, centre, base) for p, r in SHAPES)
    lines = "".join(f'<line id="{n}-{s}" x1="263" x2="3036" y1="{y}" y2="{y}" style="fill:none;stroke:#27AAE1;stroke-width:0.5"/>'
                    for s, b in (("S", 696), ("M", 1126), ("L", 1556)) for n, y in (("Baseline", b), ("Capline", b - 70.459)))
    margins = "".join(f'<line id="{side}-margin-Regular-M" x1="{x}" x2="{x}" y1="1030" y2="1150" style="fill:none;stroke:#00AEEF;stroke-width:0.5"/>'
                      for side, x in (("left", centre - 50), ("right", centre + 50)))
    return f'''<?xml version="1.0" encoding="UTF-8"?>
<svg version="1.1" xmlns="http://www.w3.org/2000/svg" width="3300" height="2200">
 <g id="Notes"><rect width="3300" height="2200" style="fill:white"/><text id="template-version" x="3036" y="1933" style="font-family:sans-serif;font-size:13;text-anchor:end">Template v.3.0</text></g>
 <g id="Guides">{lines}{margins}</g>
 <g id="Symbols"><g id="Regular-M"><path d="{path}"/></g></g>
</svg>
'''


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    info = {"author": "xcode", "version": 1}
    (OUT.parent / "Contents.json").write_text(json.dumps({"info": info}, indent=2) + "\n")
    (OUT / "control.tower.svg").write_text(template())
    (OUT / "Contents.json").write_text(json.dumps(
        {"info": info, "symbols": [{"filename": "control.tower.svg", "idiom": "universal"}]}, indent=2) + "\n")
