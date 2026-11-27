#!/usr/bin/env python3
"""
tools/make_appicon.py - draw the Anixra app icon as a 1024x1024 PNG.

Pure standard library: writes the pixels itself and deflates them into a PNG.
No design tool is needed, and the icon is regenerated in CI (see build-ios.yml)
before XcodeGen runs, so a missing or stale asset never breaks the AppIcon set.

Usage:
  python tools/make_appicon.py Anixra/Resources/Assets.xcassets/AppIcon.appiconset
  python tools/make_appicon.py docs/appicon.png
"""

import math
import struct
import sys
import zlib
from pathlib import Path

SIZE = 1024

# Indigo -> violet gradient, matched to the AccentColor asset.
TOP = (0x6B, 0x5C, 0xE7)
BOTTOM = (0x2E, 0x24, 0x74)


def lerp(a, b, t):
    return a + (b - a) * t


def mix(c1, c2, t):
    return tuple(int(round(lerp(c1[i], c2[i], t))) for i in range(3))


def clamp(v, lo=0.0, hi=1.0):
    return lo if v < lo else hi if v > hi else v


def smoothstep(edge0, edge1, x):
    if edge0 == edge1:
        return 0.0 if x < edge0 else 1.0
    t = clamp((x - edge0) / (edge1 - edge0))
    return t * t * (3 - 2 * t)


def in_triangle(px, py, a, b, c):
    """Barycentric point-in-triangle test."""

    def sign(p1, p2, p3):
        return (p1[0] - p3[0]) * (p2[1] - p3[1]) - (p2[0] - p3[0]) * (p1[1] - p3[1])

    d1 = sign((px, py), a, b)
    d2 = sign((px, py), b, c)
    d3 = sign((px, py), c, a)
    has_neg = d1 < 0 or d2 < 0 or d3 < 0
    has_pos = d1 > 0 or d2 > 0 or d3 > 0
    return not (has_neg and has_pos)


def distance_to_segment(px, py, ax, ay, bx, by):
    dx, dy = bx - ax, by - ay
    length_sq = dx * dx + dy * dy
    if length_sq == 0:
        return math.hypot(px - ax, py - ay)
    t = clamp(((px - ax) * dx + (py - ay) * dy) / length_sq)
    return math.hypot(px - (ax + t * dx), py - (ay + t * dy))


def render():
    cx = SIZE / 2
    rows = []
    # Motif geometry: a play triangle fused with the right stroke of an "A".
    tri_top = (cx + 40, 300)
    tri_bottom = (cx + 40, 724)
    tri_left = (cx - 300, 512)
    # The "A" apex sits left of the triangle so the two read as one mark.
    apex = (cx - 46, 322)
    left_foot = (cx - 330, 706)
    stroke_half = 34.0

    for y in range(SIZE):
        row = bytearray()
        v = y / (SIZE - 1)
        base = mix(TOP, BOTTOM, v ** 0.9)
        for x in range(SIZE):
            u = x / (SIZE - 1)
            color = base
            # Soft light arc in the upper-left: the glassy sheen.
            glow_d = math.hypot(x - SIZE * 0.12, y - SIZE * 0.02) / (SIZE * 0.86)
            sheen = (1.0 - smoothstep(0.0, 1.0, glow_d)) * 0.22
            color = mix(color, (255, 255, 255), sheen)
            # Vignette in the bottom-right corner.
            vig_d = math.hypot(x - SIZE, y - SIZE) / (SIZE * 1.15)
            color = mix(color, (0, 0, 0), smoothstep(0.78, 1.0, vig_d) * 0.30)

            # Play triangle with a 2px anti-aliased edge.
            tri = 1.0 if in_triangle(x, y, tri_top, tri_bottom, tri_left) else 0.0
            if tri == 0.0:
                # Cheap 2x2 supersample on the boundary band for a clean edge.
                samples = 0
                for ox, oy in ((0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75)):
                    if in_triangle(x + ox, y + oy, tri_top, tri_bottom, tri_left):
                        samples += 1
                if samples:
                    tri = samples / 4.0
            if tri > 0:
                # White with a pale-lavender tint toward the tip.
                tip_t = clamp((x - tri_left[0]) / (tri_top[0] - tri_left[0]))
                mark = mix((0xF3, 0xF0, 0xFF), (0xFF, 0xFF, 0xFF), tip_t)
                color = mix(color, mark, tri)

            # "A" strokes: left leg + apex, drawn as thick capsules.
            d = min(
                distance_to_segment(x, y, *apex, *left_foot),
                distance_to_segment(x, y, apex[0], apex[1], apex[0] + 4, apex[1] - 12),
            )
            a_cov = 1.0 - smoothstep(stroke_half - 1.5, stroke_half + 1.5, d)
            if a_cov > 0:
                color = mix(color, (0xFF, 0xFF, 0xFF), a_cov)

            row += bytes((color[0], color[1], color[2], 255))
        rows.append(bytes(row))
    return rows


def write_png(path, rows):
    raw = b"".join(b"\x00" + r for r in rows)

    def chunk(tag, data):
        body = tag + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    png = (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8, 6, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(raw, 9))
        + chunk(b"IEND", b"")
    )
    path.write_bytes(png)


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: make_appicon.py <output .png | AppIcon.appiconset directory>")
    target = Path(sys.argv[1])
    if target.suffix.lower() != ".png":
        target.mkdir(parents=True, exist_ok=True)
        target = target / "AppIcon-1024.png"
    target.parent.mkdir(parents=True, exist_ok=True)
    write_png(target, render())
    print(f"wrote {target}")


if __name__ == "__main__":
    main()
