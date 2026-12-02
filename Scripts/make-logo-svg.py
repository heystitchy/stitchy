#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds Stitchy's logo: four interlocking hooks woven into a knot.

Each hook is an arc around one corner lobe that runs into a straight diagonal
toward the centre; the four are rotated 90° apart, and each diagonal stops just
short of its neighbour, which gives the over-and-under weave.

Writes docs/logo/geometry.json (read by Scripts/make-icon.swift) and
docs/logo/stitchy-{mark,mark-mono,icon,icon-animated}.svg plus preview.html.
1024 grid, y down.
"""
import json, math
from pathlib import Path

BLUE, BLACK = "#176BFF", "#111111"
C = 512.0          # centre
D = 118.0          # lobe centre offset from the centre (both axes)
R = 98.0           # lobe radius (stroke centre line)
W = 76.0           # stroke width
GAP = 16.0         # clear space either side of a strand where another passes over it
END_DEG = 135.0    # each arc ends here (y down), where its tangent points across the centre

def rot(p, k):
    a = math.radians(90 * k)
    x, y = p[0] - C, p[1] - C
    return (C + x * math.cos(a) - y * math.sin(a), C + x * math.sin(a) + y * math.cos(a))

def base_strand(theta0, length):
    """The top-left hook: arc around its lobe from theta0 down to END_DEG, then straight on."""
    lx, ly = C - D, C - D
    a1 = math.radians(END_DEG)
    end = (lx + R * math.cos(a1), ly + R * math.sin(a1))
    direction = (math.sin(a1), -math.cos(a1))          # travel direction at the arc's end
    return {"lobe": (lx, ly), "theta0": theta0, "arcEnd": end,
            "lineEnd": (end[0] + direction[0] * length, end[1] + direction[1] * length), "dir": direction}

def line_hit(p, d, q0, q1):
    """Distance t along p + t·d where it meets the line through q0 and q1."""
    ex, ey = q1[0] - q0[0], q1[1] - q0[1]
    den = d[0] * ey - d[1] * ex
    return ((q0[0] - p[0]) * ey - (q0[1] - p[1]) * ex) / den

# Weave rule (same for all four by symmetry): hook k's straight passes over the start
# of hook k-1's arc, and under hook k-1's straight. Each hook therefore runs exactly to
# the centre line of the strands crossing over it, and the gap bands cut it there.
probe = base_strand(0.0, 1000.0)
nxt = {k: rot(probe["arcEnd"], 1) for k in [0]}[0], rot(probe["lineEnd"], 1)        # hook 1's straight
prv = rot(probe["arcEnd"], 3), rot(probe["lineEnd"], 3)                              # hook 3's straight
LENGTH = line_hit(probe["arcEnd"], probe["dir"], *prv)

def arc_point(theta):
    lx, ly = probe["lobe"]
    return (lx + R * math.cos(math.radians(theta)), ly + R * math.sin(math.radians(theta)))

def side(q0, q1, p):
    return (q1[0] - q0[0]) * (p[1] - q0[1]) - (q1[1] - q0[1]) * (p[0] - q0[0])

# Start the arc where it meets hook 1's straight (search back from the top of the lobe).
lo, hi = -90.0, 45.0
s_lo = side(*nxt, arc_point(lo))
for _ in range(80):
    mid = (lo + hi) / 2
    if (side(*nxt, arc_point(mid)) > 0) == (s_lo > 0): lo = mid
    else: hi = mid
THETA0 = (lo + hi) / 2

def strand(k):
    b = base_strand(THETA0, LENGTH)
    r2 = lambda p: tuple(round(v, 2) for v in rot(p, k))
    return {"start": r2(arc_point(THETA0)), "arcEnd": r2(b["arcEnd"]), "lineEnd": r2(b["lineEnd"]),
            "lobe": r2(b["lobe"]), "theta0": round(THETA0 + 90 * k, 3), "theta1": round(END_DEG + 90 * k, 3)}

STRANDS = [strand(k) for k in range(4)]

def local_cut(point, over_k):
    """A short band along strand over_k's straight, centred where it crosses over `point`."""
    a, b = STRANDS[over_k % 4]["arcEnd"], STRANDS[over_k % 4]["lineEnd"]
    dx, dy = b[0] - a[0], b[1] - a[1]; n = math.hypot(dx, dy); dx, dy = dx / n, dy / n
    h = W * 1.6
    return [[round(point[0] - dx * h, 2), round(point[1] - dy * h, 2)], [round(point[0] + dx * h, 2), round(point[1] + dy * h, 2)]]

# Strand k ducks under strand k+1 where its arc starts, and under strand k-1 where its straight ends.
CUTTERS = [[local_cut(STRANDS[k]["start"], k + 1), local_cut(STRANDS[k]["lineEnd"], k - 1)] for k in range(4)]

def path_d(st):
    (sx, sy), (ex, ey), (lx, ly) = st["start"], st["arcEnd"], st["lineEnd"]
    large = 1 if (st["theta0"] - st["theta1"]) % 360 > 180 else 0
    return f"M{sx},{sy} A{R},{R} 0 {large} 0 {ex},{ey} L{lx},{ly}"

root = Path(__file__).resolve().parent.parent / "docs" / "logo"
root.mkdir(parents=True, exist_ok=True)
(root / "geometry.json").write_text(json.dumps(
    {"strands": [dict(st, cutters=CUTTERS[i]) for i, st in enumerate(STRANDS)],
     "radius": R, "width": W, "gap": GAP, "color": BLUE}, indent=1))

def mark(color, animated=False, prefix="m"):
    """Each strand, masked so it disappears (with a gap) under the strands that cross it."""
    out = []
    for i, st in enumerate(STRANDS):
        cut = "".join(f'<line x1="{a[0]}" y1="{a[1]}" x2="{b[0]}" y2="{b[1]}"/>' for a, b in CUTTERS[i])
        out.append(f'<mask id="{prefix}{i}" maskUnits="userSpaceOnUse" x="0" y="0" width="1024" height="1024">'
                   f'<rect width="1024" height="1024" fill="#fff"/>'
                   f'<g stroke="#000" stroke-width="{W + 2 * GAP}" stroke-linecap="butt">{cut}</g></mask>')
        cls = f' class="hook" style="--i:{i}"' if animated else ""
        out.append(f'<path{cls} d="{path_d(st)}" pathLength="1" mask="url(#{prefix}{i})" fill="none" stroke="{color}" stroke-width="{W}" stroke-linecap="butt"/>')
    return "\n  ".join(out)

# Light macOS tile, as in the brand sheet: white to soft grey, fine rim, soft shadow.
TILE_DEFS = """<linearGradient id="tile" x1="0" y1="100" x2="0" y2="924" gradientUnits="userSpaceOnUse">
    <stop offset="0" stop-color="#FFFFFF"/><stop offset="1" stop-color="#EEF1F6"/></linearGradient>
  <filter id="shadow" x="-10%" y="-10%" width="120%" height="125%"><feDropShadow dx="0" dy="10" stdDeviation="14" flood-color="#0B1220" flood-opacity="0.18"/></filter>"""
TILE = """<rect x="100" y="100" width="824" height="824" rx="185" fill="url(#tile)" filter="url(#shadow)"/>
  <rect x="102" y="102" width="820" height="820" rx="183" fill="none" stroke="#D5DAE3" stroke-width="4"/>"""
INSET = 'transform="translate(512 512) scale(1.02) translate(-512 -512)"'   # the mark inside the tile

# Animated: each hook draws itself along its path, one after another, holds, then
# withdraws the same way, and the loop starts again. Nothing pops in or out.
CSS = """<style>
    .hook { stroke-dasharray: 1 1; stroke-dashoffset: 1; animation: weave 6s cubic-bezier(.65,0,.35,1) infinite; animation-delay: calc(var(--i) * .18s); }
    @keyframes weave { 0% { stroke-dashoffset: 1; } 30%, 72% { stroke-dashoffset: 0; } 100% { stroke-dashoffset: -1; } }
    @media (prefers-reduced-motion: reduce) { .hook { animation: none; stroke-dashoffset: 0; } }
  </style>"""

def svg(body, defs="", extra=""):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">\n'
            f'  <title>Stitchy</title>\n  <defs>{defs}</defs>{extra}\n  {body}\n</svg>\n')

for old in root.glob("stitchy-*.svg"): old.unlink()
(root / "stitchy-mark.svg").write_text(svg(mark(BLUE)))
(root / "stitchy-mark-mono.svg").write_text(svg(mark(BLACK, prefix="k")))
(root / "stitchy-icon.svg").write_text(svg(TILE + f"\n  <g {INSET}>\n  " + mark(BLUE) + "\n  </g>", TILE_DEFS))
(root / "stitchy-icon-animated.svg").write_text(svg(TILE + f"\n  <g {INSET}>\n  " + mark(BLUE, True) + "\n  </g>", TILE_DEFS, CSS))
anim = (root / "stitchy-icon-animated.svg").read_text().replace('width="1024" height="1024"', 'width="460" height="460"', 1)
(root / "preview.html").write_text('<!doctype html><meta charset="utf-8"><title>Stitchy logo</title>'
                                   '<body style="margin:0;background:#F5F6F8;display:grid;place-items:center;min-height:100vh">' + anim + '</body>\n')
print("Wrote geometry.json, preview.html and", ", ".join(p.name for p in sorted(root.glob("stitchy-*.svg"))))
